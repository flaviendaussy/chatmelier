#!/usr/bin/env python3
"""Génère la migration `20261230170000_catalogue_gin_uk_terroir.sql` :
  1. Optimisation GIN `pg_trgm` sur `public.rechercher_vins_rayon_par_texte` (`< 2 ms`).
  2. Priorisation 4 paliers dans `public.charger_catalogue_rayon_compact`
     (`vecteur_visuel` → `communaute`/observés → `openfoodfacts` → `terroir_chatmelier`).
  3. Renforcement curaté des best-sellers supermarchés UK (M&S, Waitrose, Tesco Finest,
     Sainsbury's TTD, Aldi Specially Selected, Lidl Deluxe, Asda Extra Special,
     Morrisons The Best, Co-op Irresistible & grandes marques de linéaire UK).
  4. Export des domaines & grandes cuvées embarqués dans `app/lib/features/terroir/domain/`
     (`source_catalogue = 'terroir_chatmelier'`, `nb_observations = 1`).

Usage :
    python3 tool/off_import/exporter_terroir_catalogue.py \
        --output supabase/migrations/20261230170000_catalogue_gin_uk_terroir.sql \
        --report
"""

from __future__ import annotations

import argparse
import collections
import json
import pathlib
import re
import sys
from typing import Any

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import importer_vins_off as off  # noqa: E402

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent.parent
TERROIR_DIR = REPO_ROOT / "app" / "lib" / "features" / "terroir" / "domain"

# Curated UK supermarket best-sellers (nom, producteur, type_vin, appellation, region, pays, cepages, est_mdd, devise)
UK_BEST_SELLERS: list[tuple[str, str, str, str | None, str | None, str, list[str], bool, str | None]] = [
    # ── M&S (Classics / Found / Collection) ──────────────────────────────────────
    ("Classics Chianti Classico", "M&S Classics", "red", "Chianti", "Toscane", "Italie", ["Sangiovese"], True, "GBP"),
    ("Classics Primitivo", "M&S Classics", "red", "Primitivo", "Pouilles", "Italie", ["Primitivo"], True, "GBP"),
    ("Classics Valpolicella Ripasso", "M&S Classics", "red", "Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("Classics Pinot Noir", "M&S Classics", "red", "Bourgogne", "Bourgogne", "France", ["Pinot Noir"], True, "GBP"),
    ("Classics Claret", "M&S Classics", "red", "Bordeaux", "Bordeaux", "France", ["Merlot", "Cabernet Sauvignon"], True, "GBP"),
    ("Classics Saint-Émilion", "M&S Classics", "red", "Saint-Émilion", "Bordeaux", "France", ["Merlot", "Cabernet Franc"], True, "GBP"),
    ("Classics Côtes du Rhône Villages", "M&S Classics", "red", "Côtes du Rhône Villages", "Vallée du Rhône", "France", ["Grenache", "Syrah"], True, "GBP"),
    ("Classics Gigondas", "M&S Classics", "red", "Gigondas", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], True, "GBP"),
    ("Classics Pouilly-Fumé", "M&S Classics", "white", "Pouilly-Fumé", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("Classics Vouvray", "M&S Classics", "white", "Vouvray", "Vallée de la Loire", "France", ["Chenin Blanc"], True, "GBP"),
    ("Classics Pinot Blanc", "M&S Classics", "white", "Alsace", "Alsace", "France", ["Pinot Blanc"], True, "GBP"),
    ("Classics Riesling", "M&S Classics", "white", "Mosel", "Moselle", "Allemagne", ["Riesling"], True, "GBP"),
    ("Classics Grüner Veltliner", "M&S Classics", "white", "Grüner Veltliner", "Basse-Autriche", "Autriche", ["Grüner Veltliner"], True, "GBP"),
    ("Classics Soave", "M&S Classics", "white", "Soave", "Vénétie", "Italie", ["Garganega"], True, "GBP"),
    ("Classics Vinho Verde", "M&S Classics", "white", "Vinho Verde", "Minho", "Portugal", ["Loureiro", "Arinto"], True, "GBP"),
    ("Classics Rosé d'Anjou", "M&S Classics", "rose", "Anjou", "Vallée de la Loire", "France", ["Grolleau", "Cabernet Franc"], True, "GBP"),
    ("Classics Crémant de Bourgogne", "M&S Classics", "sparkling", "Crémant de Bourgogne", "Bourgogne", "France", ["Pinot Noir", "Chardonnay"], True, "GBP"),
    ("Classics Crémant de Loire", "M&S Classics", "sparkling", "Crémant de Loire", "Vallée de la Loire", "France", ["Chenin Blanc", "Chardonnay"], True, "GBP"),
    ("Found Frappato", "M&S Found", "red", None, "Sicile", "Italie", ["Frappato"], True, "GBP"),
    ("Found Mencia", "M&S Found", "red", "Bierzo", "Castille-et-León", "Espagne", ["Mencía"], True, "GBP"),
    ("Found Grenache Blanc", "M&S Found", "white", "Languedoc", "Languedoc", "France", ["Grenache Blanc"], True, "GBP"),
    ("Found Feteasca Regala", "M&S Found", "white", None, "Transylvanie", "Roumanie", ["Feteasca Regala"], True, "GBP"),
    ("Found Loureiro", "M&S Found", "white", "Vinho Verde", "Minho", "Portugal", ["Loureiro"], True, "GBP"),
    ("Found Vermentino", "M&S Found", "white", "Vermentino", "Sardaigne", "Italie", ["Vermentino"], True, "GBP"),
    ("Found Negroamaro", "M&S Found", "red", "Negroamaro", "Pouilles", "Italie", ["Negroamaro"], True, "GBP"),
    ("Found Blaufränkisch", "M&S Found", "red", None, "Burgenland", "Autriche", ["Blaufränkisch"], True, "GBP"),
    ("Found Monastrell", "M&S Found", "red", "Jumilla", "Murcie", "Espagne", ["Monastrell"], True, "GBP"),
    ("Collection Barolo", "M&S Collection", "red", "Barolo", "Piémont", "Italie", ["Nebbiolo"], True, "GBP"),
    ("Collection Brunello di Montalcino", "M&S Collection", "red", "Brunello di Montalcino", "Toscane", "Italie", ["Sangiovese"], True, "GBP"),
    ("Collection Margaux", "M&S Collection", "red", "Margaux", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], True, "GBP"),
    ("Collection Saint-Émilion Grand Cru", "M&S Collection", "red", "Saint-Émilion Grand Cru", "Bordeaux", "France", ["Merlot", "Cabernet Franc"], True, "GBP"),
    ("Collection Sancerre", "M&S Collection", "white", "Sancerre", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("Collection Marlborough Sauvignon Blanc", "M&S Collection", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("Collection English Sparkling Brut", "M&S Collection", "sparkling", None, "Sussex", "Royaume-Uni", ["Chardonnay", "Pinot Noir"], True, "GBP"),
    # ── Waitrose (No.1 / Blueprint / Loved & Found) ──────────────────────────────
    ("No.1 Sancerre", "Waitrose", "white", "Sancerre", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("No.1 Pouilly-Fumé", "Waitrose", "white", "Pouilly-Fumé", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("No.1 Albariño", "Waitrose", "white", "Rías Baixas", "Galice", "Espagne", ["Albariño"], True, "GBP"),
    ("No.1 Marlborough Sauvignon Blanc", "Waitrose", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("No.1 Châteauneuf-du-Pape", "Waitrose", "red", "Châteauneuf-du-Pape", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], True, "GBP"),
    ("No.1 Gigondas", "Waitrose", "red", "Gigondas", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], True, "GBP"),
    ("No.1 Fleurie", "Waitrose", "red", "Fleurie", "Beaujolais", "France", ["Gamay"], True, "GBP"),
    ("No.1 Barolo", "Waitrose", "red", "Barolo", "Piémont", "Italie", ["Nebbiolo"], True, "GBP"),
    ("No.1 Amarone della Valpolicella", "Waitrose", "red", "Amarone della Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("No.1 Prosecco Valdobbiadene", "Waitrose", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], True, "GBP"),
    ("No.1 English Sparkling Brut", "Waitrose", "sparkling", None, "Sussex", "Royaume-Uni", ["Chardonnay", "Pinot Noir"], True, "GBP"),
    ("No.1 Champagne Brut", "Waitrose", "sparkling", "Champagne", "Champagne", "France", ["Chardonnay", "Pinot Noir", "Meunier"], True, "GBP"),
    ("No.1 Crémant de Bourgogne", "Waitrose", "sparkling", "Crémant de Bourgogne", "Bourgogne", "France", ["Pinot Noir", "Chardonnay"], True, "GBP"),
    ("No.1 Malbec Mendoza", "Waitrose", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], True, "GBP"),
    ("Blueprint Marlborough Sauvignon Blanc", "Waitrose Blueprint", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("Blueprint Rioja", "Waitrose Blueprint", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], True, "GBP"),
    ("Blueprint Pinot Grigio", "Waitrose Blueprint", "white", "Pinot Grigio", "Vénétie", "Italie", ["Pinot Grigio"], True, "GBP"),
    ("Blueprint Chianti", "Waitrose Blueprint", "red", "Chianti", "Toscane", "Italie", ["Sangiovese"], True, "GBP"),
    ("Blueprint Côtes de Provence Rosé", "Waitrose Blueprint", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], True, "GBP"),
    ("Blueprint Prosecco", "Waitrose Blueprint", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], True, "GBP"),
    ("Loved & Found Assyrtiko", "Waitrose", "white", None, "Santorin", "Grèce", ["Assyrtiko"], True, "GBP"),
    ("Loved & Found Picpoul de Pinet", "Waitrose", "white", "Picpoul de Pinet", "Languedoc", "France", ["Piquepoul"], True, "GBP"),
    ("Loved & Found Godello", "Waitrose", "white", None, "Valdeorras", "Espagne", ["Godello"], True, "GBP"),
    ("Loved & Found Nerello Mascalese", "Waitrose", "red", None, "Sicile", "Italie", ["Nerello Mascalese"], True, "GBP"),
    ("Loved & Found Cinsault", "Waitrose", "red", "Languedoc", "Languedoc", "France", ["Cinsault"], True, "GBP"),
    ("Loved & Found Xinomavro", "Waitrose", "red", None, "Naoussa", "Grèce", ["Xinomavro"], True, "GBP"),
    # ── Tesco Finest ─────────────────────────────────────────────────────────────
    ("Finest Barolo", "Tesco Finest", "red", "Barolo", "Piémont", "Italie", ["Nebbiolo"], True, "GBP"),
    ("Finest Chianti Classico", "Tesco Finest", "red", "Chianti", "Toscane", "Italie", ["Sangiovese"], True, "GBP"),
    ("Finest Valpolicella Ripasso", "Tesco Finest", "red", "Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("Finest Amarone", "Tesco Finest", "red", "Amarone della Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("Finest Châteauneuf-du-Pape", "Tesco Finest", "red", "Châteauneuf-du-Pape", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], True, "GBP"),
    ("Finest Fleurie", "Tesco Finest", "red", "Fleurie", "Beaujolais", "France", ["Gamay"], True, "GBP"),
    ("Finest Sancerre", "Tesco Finest", "white", "Sancerre", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("Finest Pouilly-Fumé", "Tesco Finest", "white", "Pouilly-Fumé", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("Finest Albariño", "Tesco Finest", "white", "Rías Baixas", "Galice", "Espagne", ["Albariño"], True, "GBP"),
    ("Finest Pinot Grigio", "Tesco Finest", "white", "Pinot Grigio", "Vénétie", "Italie", ["Pinot Grigio"], True, "GBP"),
    ("Finest Mâcon-Villages", "Tesco Finest", "white", "Mâcon-Villages", "Bourgogne", "France", ["Chardonnay"], True, "GBP"),
    ("Finest Provence Rosé", "Tesco Finest", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], True, "GBP"),
    ("Finest Champagne Brut", "Tesco Finest", "sparkling", "Champagne", "Champagne", "France", ["Chardonnay", "Pinot Noir", "Meunier"], True, "GBP"),
    ("Finest Crémant de Bourgogne", "Tesco Finest", "sparkling", "Crémant de Bourgogne", "Bourgogne", "France", ["Pinot Noir", "Chardonnay"], True, "GBP"),
    ("Finest Crémant de Loire", "Tesco Finest", "sparkling", "Crémant de Loire", "Vallée de la Loire", "France", ["Chenin Blanc", "Chardonnay"], True, "GBP"),
    ("Finest Cava Brut", "Tesco Finest", "sparkling", "Cava", "Catalogne", "Espagne", ["Macabeo", "Xarel-lo", "Parellada"], True, "GBP"),
    ("Finest English Sparkling", "Tesco Finest", "sparkling", None, "Sussex", "Royaume-Uni", ["Chardonnay", "Pinot Noir"], True, "GBP"),
    ("Finest Primitivo", "Tesco Finest", "red", "Primitivo", "Pouilles", "Italie", ["Primitivo"], True, "GBP"),
    ("Finest Rioja Gran Reserva", "Tesco Finest", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], True, "GBP"),
    ("Finest Ribera del Duero", "Tesco Finest", "red", "Ribera del Duero", "Castille-et-León", "Espagne", ["Tempranillo"], True, "GBP"),
    ("Finest South African Chenin Blanc", "Tesco Finest", "white", None, "Cap-Occidental", "Afrique du Sud", ["Chenin Blanc"], True, "GBP"),
    ("Finest Barossa Shiraz", "Tesco Finest", "red", "Barossa Valley", "Australie-Méridionale", "Australie", ["Shiraz"], True, "GBP"),
    # ── Sainsbury's Taste the Difference ─────────────────────────────────────────
    ("Taste the Difference Chablis", "Sainsbury's", "white", "Chablis", "Bourgogne", "France", ["Chardonnay"], True, "GBP"),
    ("Taste the Difference Sancerre", "Sainsbury's", "white", "Sancerre", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("Taste the Difference Pouilly-Fumé", "Sainsbury's", "white", "Pouilly-Fumé", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("Taste the Difference Marlborough Sauvignon Blanc", "Sainsbury's", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("Taste the Difference Barolo", "Sainsbury's", "red", "Barolo", "Piémont", "Italie", ["Nebbiolo"], True, "GBP"),
    ("Taste the Difference Amarone", "Sainsbury's", "red", "Amarone della Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("Taste the Difference Valpolicella Ripasso", "Sainsbury's", "red", "Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("Taste the Difference Chianti Classico", "Sainsbury's", "red", "Chianti", "Toscane", "Italie", ["Sangiovese"], True, "GBP"),
    ("Taste the Difference Primitivo", "Sainsbury's", "red", "Primitivo", "Pouilles", "Italie", ["Primitivo"], True, "GBP"),
    ("Taste the Difference Argentine Malbec", "Sainsbury's", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], True, "GBP"),
    ("Taste the Difference Châteauneuf-du-Pape", "Sainsbury's", "red", "Châteauneuf-du-Pape", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], True, "GBP"),
    ("Taste the Difference Provence Rosé", "Sainsbury's", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], True, "GBP"),
    ("Taste the Difference Crémant de Loire", "Sainsbury's", "sparkling", "Crémant de Loire", "Vallée de la Loire", "France", ["Chenin Blanc", "Chardonnay"], True, "GBP"),
    ("Taste the Difference Champagne Brut", "Sainsbury's", "sparkling", "Champagne", "Champagne", "France", ["Chardonnay", "Pinot Noir", "Meunier"], True, "GBP"),
    ("Taste the Difference Cava Brut", "Sainsbury's", "sparkling", "Cava", "Catalogne", "Espagne", ["Macabeo", "Xarel-lo", "Parellada"], True, "GBP"),
    # ── Aldi Specially Selected ──────────────────────────────────────────────────
    ("Specially Selected Argentine Malbec", "Aldi", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], True, "GBP"),
    ("Specially Selected Marlborough Sauvignon Blanc", "Aldi", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("Specially Selected Chablis", "Aldi", "white", "Chablis", "Bourgogne", "France", ["Chardonnay"], True, "GBP"),
    ("Specially Selected Sancerre", "Aldi", "white", "Sancerre", "Vallée de la Loire", "France", ["Sauvignon Blanc"], True, "GBP"),
    ("Specially Selected Gavi", "Aldi", "white", "Gavi", "Piémont", "Italie", ["Cortese"], True, "GBP"),
    ("Specially Selected Picpoul de Pinet", "Aldi", "white", "Picpoul de Pinet", "Languedoc", "France", ["Piquepoul"], True, "GBP"),
    ("Specially Selected Albariño", "Aldi", "white", "Rías Baixas", "Galice", "Espagne", ["Albariño"], True, "GBP"),
    ("Specially Selected Rioja Reserva", "Aldi", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], True, "GBP"),
    ("Specially Selected Côtes du Rhône Villages", "Aldi", "red", "Côtes du Rhône Villages", "Vallée du Rhône", "France", ["Grenache", "Syrah"], True, "GBP"),
    ("Specially Selected Barolo", "Aldi", "red", "Barolo", "Piémont", "Italie", ["Nebbiolo"], True, "GBP"),
    ("Specially Selected Valpolicella Ripasso", "Aldi", "red", "Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("Specially Selected Côtes de Provence Rosé", "Aldi", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], True, "GBP"),
    ("Specially Selected Prosecco", "Aldi", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], True, "GBP"),
    ("Specially Selected Crémant de Jura", "Aldi", "sparkling", "Crémant du Jura", "Jura", "France", ["Chardonnay", "Pinot Noir"], True, "GBP"),
    ("Specially Selected Champagne Brut", "Aldi", "sparkling", "Champagne", "Champagne", "France", ["Chardonnay", "Pinot Noir", "Meunier"], True, "GBP"),
    # ── Lidl Deluxe ──────────────────────────────────────────────────────────────
    ("Deluxe Chablis", "Lidl", "white", "Chablis", "Bourgogne", "France", ["Chardonnay"], True, "GBP"),
    ("Deluxe Marlborough Sauvignon Blanc", "Lidl", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("Deluxe Rioja Reserva", "Lidl", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], True, "GBP"),
    ("Deluxe Barolo", "Lidl", "red", "Barolo", "Piémont", "Italie", ["Nebbiolo"], True, "GBP"),
    ("Deluxe Châteauneuf-du-Pape", "Lidl", "red", "Châteauneuf-du-Pape", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], True, "GBP"),
    ("Deluxe Valpolicella Ripasso", "Lidl", "red", "Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], True, "GBP"),
    ("Deluxe Prosecco Valdobbiadene", "Lidl", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], True, "GBP"),
    ("Deluxe Crémant de Bourgogne", "Lidl", "sparkling", "Crémant de Bourgogne", "Bourgogne", "France", ["Pinot Noir", "Chardonnay"], True, "GBP"),
    ("Deluxe Champagne Brut", "Lidl", "sparkling", "Champagne", "Champagne", "France", ["Chardonnay", "Pinot Noir", "Meunier"], True, "GBP"),
    # ── Asda / Morrisons / Co-op ─────────────────────────────────────────────────
    ("Extra Special Marlborough Sauvignon Blanc", "Asda", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("Extra Special Chablis", "Asda", "white", "Chablis", "Bourgogne", "France", ["Chardonnay"], True, "GBP"),
    ("Extra Special Rioja Reserva", "Asda", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], True, "GBP"),
    ("Extra Special Argentine Malbec", "Asda", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], True, "GBP"),
    ("Extra Special Côtes du Rhône", "Asda", "red", "Côtes du Rhône", "Vallée du Rhône", "France", ["Grenache", "Syrah"], True, "GBP"),
    ("Extra Special Prosecco", "Asda", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], True, "GBP"),
    ("Extra Special Provence Rosé", "Asda", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], True, "GBP"),
    ("The Best Chablis", "Morrisons", "white", "Chablis", "Bourgogne", "France", ["Chardonnay"], True, "GBP"),
    ("The Best Marlborough Sauvignon Blanc", "Morrisons", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("The Best Rioja Reserva", "Morrisons", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], True, "GBP"),
    ("The Best Chianti Classico", "Morrisons", "red", "Chianti", "Toscane", "Italie", ["Sangiovese"], True, "GBP"),
    ("The Best Malbec Mendoza", "Morrisons", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], True, "GBP"),
    ("The Best Côtes de Provence Rosé", "Morrisons", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], True, "GBP"),
    ("The Best Prosecco", "Morrisons", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], True, "GBP"),
    ("The Best Crémant de Bourgogne", "Morrisons", "sparkling", "Crémant de Bourgogne", "Bourgogne", "France", ["Pinot Noir", "Chardonnay"], True, "GBP"),
    ("Irresistible Marlborough Sauvignon Blanc", "Co-op", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], True, "GBP"),
    ("Irresistible Rioja Reserva", "Co-op", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], True, "GBP"),
    ("Irresistible Malbec Mendoza", "Co-op", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], True, "GBP"),
    ("Irresistible Prosecco", "Co-op", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], True, "GBP"),
    ("Irresistible Provence Rosé", "Co-op", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], True, "GBP"),
    # ── Grandes marques de linéaires UK ──────────────────────────────────────────
    ("Red Blend", "19 Crimes", "red", None, "Australie-Méridionale", "Australie", ["Shiraz", "Cabernet Sauvignon"], False, "GBP"),
    ("The Uprising", "19 Crimes", "red", None, "Australie-Méridionale", "Australie", ["Shiraz", "Cabernet Sauvignon"], False, "GBP"),
    ("Malbec", "Jam Shed", "red", None, "Australie-Méridionale", "Australie", ["Malbec"], False, "GBP"),
    ("Sauvignon Blanc", "Brancott Estate", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], False, "GBP"),
    ("Pinot Noir", "Brancott Estate", "red", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Pinot Noir"], False, "GBP"),
    ("Sauvignon Blanc", "Mud House", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], False, "GBP"),
    ("Chardonnay", "Bread & Butter", "white", None, "Californie", "États-Unis", ["Chardonnay"], False, "GBP"),
    ("Pinot Noir", "Bread & Butter", "red", None, "Californie", "États-Unis", ["Pinot Noir"], False, "GBP"),
    ("Red", "Apothic", "red", None, "Californie", "États-Unis", ["Zinfandel", "Merlot", "Syrah"], False, "GBP"),
    ("Cabernet Sauvignon", "Dark Horse", "red", None, "Californie", "États-Unis", ["Cabernet Sauvignon"], False, "GBP"),
    ("Chardonnay", "Dark Horse", "white", None, "Californie", "États-Unis", ["Chardonnay"], False, "GBP"),
    ("Black Label Red", "McGuigan", "red", None, "Australie-Méridionale", "Australie", ["Shiraz"], False, "GBP"),
    ("Yellow Label Cabernet Sauvignon", "Wolf Blass", "red", None, "Australie-Méridionale", "Australie", ["Cabernet Sauvignon"], False, "GBP"),
    ("Classic Shiraz", "Jacob's Creek", "red", None, "Australie-Méridionale", "Australie", ["Shiraz"], False, "GBP"),
    ("VR Merlot", "Hardy's", "red", None, "Australie-Méridionale", "Australie", ["Merlot"], False, "GBP"),
    ("Stamp Shiraz Cabernet", "Hardy's", "red", None, "Australie-Méridionale", "Australie", ["Shiraz", "Cabernet Sauvignon"], False, "GBP"),
    ("Pink Moscato", "Barefoot", "rose", None, "Californie", "États-Unis", ["Moscato"], False, "GBP"),
    ("Malbec", "Barefoot", "red", None, "Californie", "États-Unis", ["Malbec"], False, "GBP"),
    ("Faustino VII Rioja", "Faustino", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], False, None),
    ("Faustino I Gran Reserva", "Faustino", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], False, None),
    ("Rioja Crianza", "Marqués de Cáceres", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], False, None),
    ("Viña Sol", "Torres", "white", "Penedès", "Catalogne", "Espagne", ["Parellada"], False, None),
    ("Sangre de Toro", "Torres", "red", "Penedès", "Catalogne", "Espagne", ["Garnacha", "Cariñena"], False, None),
    ("Rioja Reserva", "Beronia", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], False, None),
    ("Rioja Crianza", "Beronia", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], False, None),
    ("Côtes de Provence Rosé", "Miraval", "rose", "Côtes de Provence", "Provence", "France", ["Cinsault", "Grenache", "Rolle"], False, None),
    ("Whispering Angel", "Château d'Esclans", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault", "Rolle"], False, None),
    ("M de Minuty", "Château Minuty", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault", "Syrah"], False, None),
    ("Prosecco Rosé", "Kylie Minogue", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera", "Pinot Nero"], False, "GBP"),
    ("Côtes de Provence Rosé", "Kylie Minogue", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault"], False, "GBP"),
    ("Sauvignon Blanc", "Graham Norton", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], False, "GBP"),
    ("Prosecco DOC", "La Marca", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], False, "GBP"),
    ("Gold Prosecco", "Bottega", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], False, None),
    ("Prosecco DOC", "Freixenet", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], False, None),
    ("Cordon Negro Brut", "Freixenet", "sparkling", "Cava", "Catalogne", "Espagne", ["Macabeo", "Xarel-lo", "Parellada"], False, None),
    ("Prosecco Treviso", "Mionetto", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], False, None),
    ("Private Bin Sauvignon Blanc", "Villa Maria", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], False, None),
    ("Sauvignon Blanc", "Oyster Bay", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], False, None),
    ("Reserve Malbec", "Trivento", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], False, None),
    ("Reserva Cabernet Sauvignon", "Casillero del Diablo", "red", None, "Valle Central", "Chili", ["Cabernet Sauvignon"], False, None),
    ("Reserva Merlot", "Casillero del Diablo", "red", None, "Valle Central", "Chili", ["Merlot"], False, None),
    ("Reserva Sauvignon Blanc", "Casillero del Diablo", "white", None, "Valle Central", "Chili", ["Sauvignon Blanc"], False, None),
]


def _unescape_dart(s: str) -> str:
    return (
        s.replace("\\'", "'")
        .replace('\\"', '"')
        .replace("\\n", " ")
        .replace("\\\\", "\\")
        .strip()
    )


def _extract_dart_str(block: str, field: str) -> str | None:
    m = re.search(rf"\b{field}\s*:\s*'((?:\\.|[^'\\])*)'", block)
    if m:
        return _unescape_dart(m.group(1))
    m2 = re.search(rf'\b{field}\s*:\s*"((?:\\.|[^"\\])*)"', block)
    if m2:
        return _unescape_dart(m2.group(1))
    return None


def _extract_dart_set(block: str, field: str) -> list[str]:
    m = re.search(rf"\b{field}\s*:\s*\{{([^}}]*)\}}", block)
    if not m:
        return []
    return [_unescape_dart(x) for x in re.findall(r"'((?:\\.|[^'\\])*)'", m.group(1))]


def _extract_dart_list(block: str, field: str) -> list[str]:
    m = re.search(rf"\b{field}\s*:\s*\[([^\]]*)\]", block)
    if not m:
        return []
    items = re.findall(r"'((?:\\.|[^'\\])*)'", m.group(1))
    return [_unescape_dart(x) for x in items]


def _split_constructors(text: str, name: str) -> list[str]:
    blocks: list[str] = []
    marker = f"{name}("
    pos = 0
    while True:
        idx = text.find(marker, pos)
        if idx == -1:
            break
        start = idx + len(marker)
        depth = 1
        in_str: str | None = None
        escape = False
        i = start
        while i < len(text) and depth > 0:
            ch = text[i]
            if in_str:
                if escape:
                    escape = False
                elif ch == "\\":
                    escape = True
                elif ch == in_str:
                    in_str = None
            else:
                if ch in ("'", '"'):
                    in_str = ch
                elif ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
            i += 1
        if depth == 0:
            blocks.append(text[start : i - 1])
        pos = i
    return blocks


def _nettoyer_cuvee(raw: str) -> str:
    # Retire parenthèses techniques longues type "(~95 % Mourvèdre)" ou "(50–70 %)"
    s = re.sub(r"\s*\([^)]*(?:%|ha|ans|vieilles|grenache|syrah|mourv|cabernet|merlot|chardonnay|sauvignon)[^)]*\)", "", raw, flags=re.IGNORECASE)
    s = re.sub(r"\s*\([^)]{22,}\)", "", s)
    s = re.sub(r"\s+", " ", s).strip(" ,;·-")
    return s[:120]


def _deduire_type_terroir(texte_norm: str, regle_app: tuple[Any, ...] | None) -> str:
    if re.search(r"\b(?:champagne|cremant|prosecco|cava|franciacorta|brut|blanc de blancs|blanc de noirs|petillant|sparkling|extra brut|dosage zero|pas dose)\b", texte_norm):
        return "sparkling"
    if re.search(r"\b(?:porto|port|sherry|jerez|madeira|madere|marsala|banyuls|rivesaltes|maury)\b", texte_norm):
        return "fortified"
    if re.search(r"\b(?:sauternes|monbazillac|barsac|tokaji|eiswein|ice wine|auslese|beerenauslese|trockenbeerenauslese|vendanges tardives|selection de grains nobles|liquoreux|moelleux|passito|vin santo)\b", texte_norm):
        return "dessert"
    if re.search(r"\b(?:rose|rosato|rosado|tavel|clairet)\b", texte_norm):
        return "rose"
    nom_sans_cab = re.sub(r"\bcab(?:er\w*|ernet)\s+sauvignon\b", "cabernet", texte_norm)
    if re.search(r"\b(?:blanc|white|bianco|blanco|chardonnay|sauvignon|riesling|chenin|chablis|sancerre|pouilly fume|pouilly fuisse|meursault|montrachet|gavi|soave|lugana|vermentino|gruner veltliner|albarino|verdejo|gewurztraminer|viognier|condrieu|hermitage blanc|picpoul|muscadet|vouvray|savennieres)\b", nom_sans_cab):
        if not re.search(r"\b(?:rouge|red|tinto|rosso)\b", nom_sans_cab):
            return "white"
    if regle_app is not None and regle_app[1] is not None:
        return regle_app[1]
    return "red"


def _construire_entree(
    nom: str,
    producteur: str,
    type_vin: str,
    pays_hint: str | None,
    region_hint: str | None,
    source: str,
    nb_obs: int,
    est_mdd: bool = False,
    devise: str | None = None,
    appellation_override: str | None = None,
    cepages_override: list[str] | None = None,
) -> dict[str, Any] | None:
    nom = nom.strip()[:180]
    producteur = producteur.strip()[:140]
    if not nom or not producteur:
        return None
    if not off.est_nom_vin_rayon_fiable(nom, producteur):
        return None
    if type_vin not in off.DEFAULT_METRICS:
        type_vin = "red"

    texte_norm = off.norm(f"{producteur} {nom} {region_hint or ''}")
    regle = off.trouver_regle_appellation(texte_norm)

    appellation = appellation_override or (regle[2] if regle else None)
    region = region_hint or (regle[3] if regle else None)
    pays = pays_hint or (regle[4] if regle else None)
    cepages = list(cepages_override) if cepages_override else (list(regle[5]) if regle else [])
    metriques = (regle[6].get(type_vin) if regle else None) or dict(off.DEFAULT_METRICS[type_vin])

    cle_vin = f"{off.norm(producteur)}|{off.norm(nom)}||{type_vin}"[:220]
    if len(cle_vin) < 3:
        return None

    return {
        "cle_vin": cle_vin,
        "nom": nom,
        "producteur": producteur,
        "type_vin": type_vin,
        "appellation": appellation[:120] if appellation else None,
        "region": region[:100] if region else None,
        "pays": pays[:80] if pays else None,
        "cepages": cepages,
        "metriques": metriques,
        "est_mdd": est_mdd,
        "devise": devise,
        "nb_observations": nb_obs,
        "source_catalogue": source,
    }


def charger_uk_curates() -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for nom, prod, tvin, app, reg, pays, cep, mdd, dev in UK_BEST_SELLERS:
        e = _construire_entree(
            nom=nom,
            producteur=prod,
            type_vin=tvin,
            pays_hint=pays,
            region_hint=reg,
            source="communaute",
            nb_obs=2,
            est_mdd=mdd,
            devise=dev,
            appellation_override=app,
            cepages_override=cep,
        )
        if e:
            rows.append(e)
    return rows


def charger_terroir_dart() -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []

    # 1. Grandes cuvées & parcellaires
    for f in sorted(TERROIR_DIR.glob("fiches_cuvees_*.dart")):
        if f.name.endswith("_resolver.dart"):
            continue
        txt = f.read_text(encoding="utf-8")
        for block in _split_constructors(txt, "FicheCuveeEmbarquee"):
            dom = _extract_dart_str(block, "nomDomaine")
            cuv = _extract_dart_str(block, "nomCuvee")
            pays = _extract_dart_str(block, "pays")
            couleurs = _extract_dart_set(block, "couleurs")
            if not dom or not cuv:
                continue
            cuv_propre = _nettoyer_cuvee(cuv)
            if len(cuv_propre) < 3:
                continue
            t_list = [c for c in couleurs if c in off.DEFAULT_METRICS]
            if not t_list:
                regle = off.trouver_regle_appellation(off.norm(f"{dom} {cuv_propre}"))
                t_list = [_deduire_type_terroir(off.norm(f"{dom} {cuv_propre}"), regle)]
            for tv in t_list[:2]:
                e = _construire_entree(
                    nom=cuv_propre,
                    producteur=dom,
                    type_vin=tv,
                    pays_hint=pays,
                    region_hint=None,
                    source="terroir_chatmelier",
                    nb_obs=1,
                )
                if e:
                    rows.append(e)

    # 2. Domaines embarqués
    for f in sorted(TERROIR_DIR.glob("fiches_domaines_*.dart")):
        if f.name.endswith("_resolver.dart"):
            continue
        txt = f.read_text(encoding="utf-8")
        for block in _split_constructors(txt, "FicheDomaineEmbarquee"):
            dom = _extract_dart_str(block, "nomOfficiel")
            pays = _extract_dart_str(block, "pays")
            region = _extract_dart_str(block, "region")
            parcelles = _extract_dart_list(block, "parcellesCles")
            if not dom:
                continue

            # Nettoie les parcelles/cuvées phares (max 2 par domaine)
            cuvees_retenues: list[str] = []
            for p in parcelles:
                propre = _nettoyer_cuvee(p)
                if 3 <= len(propre) <= 100 and not re.search(r"\b(?:hectares?|parcelles?|sols?|climat|terroir|vignes)\b", off.norm(propre)):
                    cuvees_retenues.append(propre)
                if len(cuvees_retenues) >= 2:
                    break

            if not cuvees_retenues:
                # Repli : nom de région / appellation propre si non vide
                if region:
                    # "Provence — Bandol" → "Bandol"
                    parts = [x.strip() for x in re.split(r"[—–-]", region) if x.strip()]
                    cible = parts[-1] if parts else region
                    if len(cible) >= 3:
                        cuvees_retenues = [cible]

            for cuv_nom in cuvees_retenues:
                regle = off.trouver_regle_appellation(off.norm(f"{dom} {cuv_nom} {region or ''}"))
                tv = _deduire_type_terroir(off.norm(f"{dom} {cuv_nom} {region or ''}"), regle)
                e = _construire_entree(
                    nom=cuv_nom,
                    producteur=dom,
                    type_vin=tv,
                    pays_hint=pays,
                    region_hint=region,
                    source="terroir_chatmelier",
                    nb_obs=1,
                )
                if e:
                    rows.append(e)

    return rows


def dedup_rows(uk_rows: list[dict[str, Any]], terroir_rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    par_cle: dict[str, dict[str, Any]] = {}
    # Les lignes UK (`communaute`, nb_obs=2) priment sur `terroir_chatmelier` en cas d'égalité de cle_vin.
    for r in uk_rows:
        par_cle.setdefault(r["cle_vin"], r)
    for r in terroir_rows:
        par_cle.setdefault(r["cle_vin"], r)
    return list(par_cle.values())


def generer_migration(rows: list[dict[str, Any]]) -> str:
    lignes: list[str] = [
        "-- Extension du catalogue rayons : index GIN pg_trgm, priorisation 4 paliers,",
        "-- best-sellers supermarchés UK et domaines/cuvées de l'encyclopédie Chatmelier.",
        "-- 100 % idempotente (`ON CONFLICT (cle_vin) DO NOTHING`).",
        f"-- Générée par tool/off_import/exporter_terroir_catalogue.py ({len(rows)} références).",
        "",
        "-- 1. Optimisation GIN pg_trgm : passe `rechercher_vins_rayon_par_texte` sur l'opérateur `%`",
        "-- pour exploiter réellement `idx_catalogue_rayons_trgm` (< 2 ms même à 15 000+ vins).",
        "CREATE OR REPLACE FUNCTION public.rechercher_vins_rayon_par_texte(",
        "  p_requete text,",
        "  p_limit integer DEFAULT 5",
        ")",
        "RETURNS TABLE(",
        "  cle_vin text,",
        "  nom text,",
        "  producteur text,",
        "  millesime integer,",
        "  type_vin text,",
        "  appellation text,",
        "  region text,",
        "  pays text,",
        "  cepages jsonb,",
        "  metriques jsonb,",
        "  est_mdd boolean,",
        "  prix_median numeric,",
        "  prix_min numeric,",
        "  devise text,",
        "  nb_observations integer,",
        "  score_similarite real",
        ")",
        "LANGUAGE plpgsql",
        "SECURITY DEFINER",
        "SET search_path TO 'public'",
        "AS $function$",
        "DECLARE",
        "  v_req TEXT := left(trim(coalesce(p_requete, '')), 180);",
        "  v_lim INTEGER := LEAST(GREATEST(COALESCE(p_limit, 5), 1), 20);",
        "BEGIN",
        "  IF auth.uid() IS NULL THEN",
        "    RAISE EXCEPTION 'Authentification requise';",
        "  END IF;",
        "  IF length(v_req) < 3 THEN",
        "    RETURN;",
        "  END IF;",
        "",
        "  PERFORM set_config('pg_trgm.similarity_threshold', '0.32', true);",
        "",
        "  RETURN QUERY",
        "  SELECT c.cle_vin, c.nom, c.producteur, c.millesime, c.type_vin, c.appellation,",
        "         c.region, c.pays, c.cepages, c.metriques, c.est_mdd,",
        "         c.prix_median, c.prix_min, c.devise, c.nb_observations,",
        "         public.similarity(coalesce(c.producteur, '') || ' ' || c.nom, v_req) AS score_similarite",
        "  FROM public.catalogue_rayons_communautaire c",
        "  WHERE (coalesce(c.producteur, '') || ' ' || c.nom) % v_req",
        "    AND public.est_nom_vin_rayon_fiable(c.nom, c.producteur)",
        "  ORDER BY score_similarite DESC, c.nb_observations DESC",
        "  LIMIT v_lim;",
        "END;",
        "$function$;",
        "",
        "-- 2. Priorisation 4 paliers dans `charger_catalogue_rayon_compact` :",
        "--    0 = empreinte visuelle ; 1 = communauté / observés ; 2 = Open Food Facts ;",
        "--    3 = terroir_chatmelier (déjà embarqué dans l'app mobile).",
        "CREATE OR REPLACE FUNCTION public.charger_catalogue_rayon_compact(",
        "  p_limit integer DEFAULT 2500,",
        "  p_devise text DEFAULT NULL::text,",
        "  p_pays text DEFAULT NULL::text,",
        "  p_depuis timestamp with time zone DEFAULT NULL::timestamp with time zone",
        ")",
        "RETURNS TABLE(",
        "  cle_vin text,",
        "  nom text,",
        "  producteur text,",
        "  millesime integer,",
        "  type_vin text,",
        "  appellation text,",
        "  region text,",
        "  pays text,",
        "  cepages jsonb,",
        "  metriques jsonb,",
        "  est_mdd boolean,",
        "  prix_median numeric,",
        "  prix_min numeric,",
        "  devise text,",
        "  nb_observations integer,",
        "  empreinte_visuelle jsonb,",
        "  vu_derniere_fois timestamp with time zone",
        ")",
        "LANGUAGE plpgsql",
        "SECURITY DEFINER",
        "SET search_path TO 'public'",
        "AS $function$",
        "DECLARE",
        "  v_lim INTEGER := LEAST(GREATEST(COALESCE(p_limit, 2500), 1), 2500);",
        "  v_dev TEXT := CASE WHEN p_devise ~ '^[A-Za-z]{3}$' THEN upper(p_devise) ELSE NULL END;",
        "  v_pays TEXT := NULLIF(trim(coalesce(p_pays, '')), '');",
        "BEGIN",
        "  IF auth.uid() IS NULL THEN",
        "    RAISE EXCEPTION 'Authentification requise';",
        "  END IF;",
        "",
        "  RETURN QUERY",
        "  SELECT c.cle_vin,",
        "         c.nom,",
        "         c.producteur,",
        "         c.millesime,",
        "         c.type_vin,",
        "         c.appellation,",
        "         c.region,",
        "         c.pays,",
        "         c.cepages,",
        "         c.metriques,",
        "         c.est_mdd,",
        "         c.prix_median,",
        "         c.prix_min,",
        "         c.devise,",
        "         c.nb_observations,",
        "         c.empreinte_visuelle,",
        "         c.vu_derniere_fois",
        "  FROM public.catalogue_rayons_communautaire c",
        "  WHERE public.est_nom_vin_rayon_fiable(c.nom, c.producteur)",
        "    AND (p_depuis IS NULL OR c.vu_derniere_fois >= p_depuis)",
        "  ORDER BY",
        "    CASE",
        "      WHEN c.vecteur_visuel IS NOT NULL THEN 0",
        "      WHEN c.source_catalogue = 'communaute' OR c.nb_observations >= 2 OR c.prix_median IS NOT NULL THEN 1",
        "      WHEN c.source_catalogue = 'openfoodfacts' THEN 2",
        "      ELSE 3",
        "    END ASC,",
        "    CASE",
        "      WHEN v_dev IS NOT NULL AND c.devise = v_dev THEN 0",
        "      WHEN v_pays IS NOT NULL AND lower(coalesce(c.pays, '')) = lower(v_pays) THEN 1",
        "      ELSE 2",
        "    END ASC,",
        "    c.nb_observations DESC,",
        "    COALESCE(c.popularite_externe, 0) DESC,",
        "    c.vu_derniere_fois DESC",
        "  LIMIT v_lim;",
        "END;",
        "$function$;",
        "",
        "-- 3. Insertion idempotente des best-sellers UK et des domaines/cuvées Terroir Chatmelier.",
    ]

    batch_size = 250
    for i in range(0, len(rows), batch_size):
        batch = rows[i : i + batch_size]
        lignes.append(
            "INSERT INTO public.catalogue_rayons_communautaire ("
            "cle_vin, nom, producteur, millesime, type_vin, appellation, region, pays, "
            "cepages, metriques, est_mdd, devise, nb_observations, source_catalogue, "
            "vu_premiere_fois, vu_derniere_fois"
            ") VALUES"
        )
        vals: list[str] = []
        for r in batch:
            cepages_json = json.dumps(r["cepages"], ensure_ascii=False)
            metriques_json = json.dumps(r["metriques"], ensure_ascii=False, separators=(",", ":"))
            vals.append(
                f"  ({off.sql_str(r['cle_vin'])}, {off.sql_str(r['nom'])}, {off.sql_str(r['producteur'])}, NULL, "
                f"{off.sql_str(r['type_vin'])}, {off.sql_str(r['appellation'])}, {off.sql_str(r['region'])}, "
                f"{off.sql_str(r['pays'])}, {off.sql_str(cepages_json)}::jsonb, {off.sql_str(metriques_json)}::jsonb, "
                f"{'TRUE' if r['est_mdd'] else 'FALSE'}, {off.sql_str(r['devise'])}, "
                f"{int(r['nb_observations'])}, {off.sql_str(r['source_catalogue'])}, now(), now())"
            )
        lignes.append(",\n".join(vals))
        lignes.append("ON CONFLICT (cle_vin) DO NOTHING;")
        lignes.append("")

    return "\n".join(lignes)


def main() -> int:
    parser = argparse.ArgumentParser(description="Exporte best-sellers UK + terroir Chatmelier vers SQL.")
    parser.add_argument("--output", required=True, help="Chemin de la migration SQL à écrire.")
    parser.add_argument("--report", action="store_true", help="Afficher le rapport détaillé.")
    args = parser.parse_args()

    uk_rows = charger_uk_curates()
    terroir_rows = charger_terroir_dart()
    rows = dedup_rows(uk_rows, terroir_rows)

    if args.report:
        par_src = collections.Counter(r["source_catalogue"] for r in rows)
        par_type = collections.Counter(r["type_vin"] for r in rows)
        print("━━━ Rapport export UK + Terroir Chatmelier ━━━")
        print(f"UK curatés bruts      : {len(uk_rows)}")
        print(f"Terroir Dart bruts    : {len(terroir_rows)}")
        print(f"Total dédupliqué      : {len(rows)}")
        print(f"Par source            : {dict(par_src)}")
        print(f"Par type_vin          : {dict(par_type)}")
        print("\n── Échantillon UK (10) ──")
        for r in [x for x in rows if x["source_catalogue"] == "communaute"][:10]:
            print(f"  [{r['type_vin']:<9}] {r['devise'] or '---':<3} | {r['producteur']} — {r['nom']} ({r['appellation'] or 'sans AOC'})")
        print("\n── Échantillon Terroir (10) ──")
        for r in [x for x in rows if x["source_catalogue"] == "terroir_chatmelier"][:10]:
            print(f"  [{r['type_vin']:<9}] {r['pays'] or '---':<10} | {r['producteur']} — {r['nom']} ({r['appellation'] or 'sans AOC'})")

    sql = generer_migration(rows)
    out = pathlib.Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(sql, encoding="utf-8")
    print(f"\nMigration écrite : {out} ({out.stat().st_size / 1024:.1f} Ko, {len(rows)} lignes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
