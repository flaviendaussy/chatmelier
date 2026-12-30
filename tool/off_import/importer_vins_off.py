#!/usr/bin/env python3
"""Import propre et dédupliqué de vins de supermarchés FR & UK depuis Open Food Facts (ODbL 1.0).

Source officielle : https://search.openfoodfacts.org/search (licence ODbL 1.0).
Aucune image ni donnée personnelle n'est téléchargée ou stockée.

Usage :
    python3 tool/off_import/importer_vins_off.py \
        --output supabase/migrations/20261230160000_import_vins_openfoodfacts_fr_uk.sql \
        --report
"""

from __future__ import annotations

import argparse
import collections
import html
import json
import pathlib
import random
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

SEARCH_URL = "https://search.openfoodfacts.org/search"
USER_AGENT = "Chatmelier/1.39 (ODbL wine catalog import)"
PAGE_SIZE = 100
REQUEST_PAUSE_S = 0.08
MAX_RETRIES = 4
DEFAULT_MAX_ROWS = 3500

FIELDS = ",".join([
    "code",
    "product_name",
    "product_name_fr",
    "product_name_en",
    "brands",
    "categories",
    "origins",
    "stores",
    "countries",
    "labels",
    "popularity_key",
    "unique_scans_n",
    "quantity",
    "product_quantity_unit",
    "obsolete",
])

QUERIES: list[tuple[str, str, int]] = [
    ("FR rouge", 'categories:"en:red-wines" AND countries:"en:france"', 18),
    ("FR blanc", 'categories:"en:white-wines" AND countries:"en:france"', 10),
    ("FR rosé", 'categories:"en:rose-wines" AND countries:"en:france"', 8),
    ("FR effervescent", 'categories:"en:sparkling-wines" AND countries:"en:france"', 8),
    ("FR champagne", 'categories:"en:champagnes" AND countries:"en:france"', 6),
    ("FR fortifiés", 'categories:"en:fortified-wines" AND countries:"en:france"', 3),
    ("UK tous vins", 'categories:"en:wines" AND countries:"en:united-kingdom"', 8),
    (
        "Enseignes FR/UK",
        'categories:"en:wines" AND ('
        'stores:"Marks & Spencer" OR stores:"Waitrose" OR stores:"Tesco" '
        'OR stores:"Sainsbury" OR stores:"Asda" OR stores:"Morrisons" '
        'OR stores:"Aldi" OR stores:"Lidl" OR stores:"Carrefour" OR stores:"Leclerc"'
        ')',
        6,
    ),
    ("Top scans >= 2", 'categories:"en:wines" AND unique_scans_n:>=2', 12),
]

QUERIES_ELARGIES: list[tuple[str, str, int]] = [
    ("Monde rouge", 'categories:"en:red-wines"', 35),
    ("Monde blanc", 'categories:"en:white-wines"', 19),
    ("Monde rosé", 'categories:"en:rose-wines"', 11),
    ("Monde effervescent", 'categories:"en:sparkling-wines"', 15),
    ("Monde champagne", 'categories:"en:champagnes"', 9),
    ("Monde fortifiés", 'categories:"en:fortified-wines"', 4),
    ("Monde moelleux", 'categories:"en:sweet-wines"', 3),
    (
        "FR hors couleur",
        'categories:"en:wines" AND countries:"en:france" '
        'AND NOT categories:"en:red-wines" '
        'AND NOT categories:"en:white-wines" '
        'AND NOT categories:"en:rose-wines" '
        'AND NOT categories:"en:sparkling-wines"',
        63,
    ),
    ("Italie", 'categories:"en:wines" AND countries:"en:italy"', 33),
    ("Allemagne", 'categories:"en:wines" AND countries:"en:germany"', 19),
    ("Espagne", 'categories:"en:wines" AND countries:"en:spain"', 15),
    ("Suisse", 'categories:"en:wines" AND countries:"en:switzerland"', 12),
    ("Belgique", 'categories:"en:wines" AND countries:"en:belgium"', 9),
    ("Royaume-Uni", 'categories:"en:wines" AND countries:"en:united-kingdom"', 6),
    ("États-Unis", 'categories:"en:wines" AND countries:"en:united-states"', 8),
    ("Australie", 'categories:"en:wines" AND countries:"en:australia"', 3),
    ("Portugal", 'categories:"en:wines" AND countries:"en:portugal"', 1),
    (
        "CL/AR/ZA/NZ",
        'categories:"en:wines" AND ('
        'countries:"en:chile" OR countries:"en:argentina" '
        'OR countries:"en:south-africa" OR countries:"en:new-zealand"'
        ')',
        2,
    ),
    ("Bordeaux", 'categories:"en:bordeaux-wines"', 10),
]

WEIGHT_UNITS = {"g", "kg", "mg", "oz", "lb"}

BLACKLIST_CATEGORY_SUBSTRINGS = (
    "vinegar", "vinaigre", "jam", "confiture", "sauce", "condiment",
    "meat", "cheese", "fromage", "pate", "terrine", "rillettes",
    "mustard", "moutarde", "chocolate", "candy", "biscuit", "bread",
    "oil", "non-alcoholic", "alcohol-free", "sans-alcool", "dealcohol",
    "sangria", "mulled-wine", "vin-chaud", "gluhwein", "cooking-wine",
    "vin-de-cuisine", "mirin", "wine-based-cocktails", "aperitif",
    "vermouth", "cider", "cidre", "beer", "biere", "spirit", "whisky",
    "rum", "vodka", "gin", "liqueur", "juice", "jus", "soda", "syrup",
    "sirop", "ice-cream", "sorbet", "meal", "prepared-meal", "soup",
    "pasta", "fish", "seafood", "snack", "vinegars", "jam-",
    "aceto", "essig", "vinagre", "alkoholfrei", "analcolico", "sin-alcohol",
    "birra", "cerveza", "sidra", "gluehwein", "traubensaft", "apfelwein",
)

# Motifs recherchés sur le texte normalisé (minuscules sans accents).
BLACKLIST_KEYWORDS_RE = re.compile(
    r"(?:^|[^a-z0-9])("
    r"vinaigre|vinegar|confiture|jam|sauce|moutarde|terrine|pate|rillettes|"
    r"saucisson|fromage|chocolat|bonbon|sangria|vin chaud|gluhwein|mulled|"
    r"mirin|vin de cuisine|cooking wine|sans alcool|alcohol free|zero alcohol|"
    r"dealcohol\w*|desalcoolis\w*|bonne nouvelle|pierre zero|nozeco|nosecco|"
    r"belle\s*&\s*co|eisberg|shloer|champomy|cidre|cider|biere|beer|"
    r"whisky|whiskey|rhum|vodka|gin|pastis|vermouth|suze|lillet|pineau|"
    r"aperol|campari|spritz|cocktail|punch|mojito|jus de raisin|grape juice|"
    r"mout de raisin|panache|boeuf bourguignon|coq au vin|fondue|diot|"
    r"moutarde au vin|gelee de vin|sirop|bag in box|cubi|bib|kir\b|"
    r"rice wine|vin de riz|sak[eé]|soju|mead|hydromel|pommeau|floc de gascogne|"
    r"creme de cassis|guignolet|noilly prat|martini bianco|martini rosso|"
    r"dubonnet|byrrh|st raphael|ricard|calvados|cognac|armagnac|marc de|"
    r"eau de vie|chardonnay\s*0|merlot\s*0|rose\s*0|pétillant sans|petillant sans|"
    r"mousseux sans|sparkling grape|raisin petillant|boisson aromatisee|"
    r"aromatise\w*\s+au\s+vin|flavoured wine|flavored wine|wine cooler|"
    r"wine spritzer|bambino|champagne soap|vinaigrette|glaze|reduction|"
    r"grenadine|cranberry|rose\s+pamplemousse|rose\s+peche|rose\s+framboise|"
    r"rose\s+fraise|rose\s+litchi|rose\s+passion|rose\s+cerise|rose\s+mangue|"
    r"rose\s+citron|blanc\s+pamplemousse|blanc\s+peche|rouge\s+grenadine|"
    r"vin\s+pamplemousse|vin\s+peche|vin\s+framboise|fraise\s+grenadine|"
    r"framboise\s+grenadine|"
    r"aceto|essig|vinagre|alkoholfrei\w*|sin\s+alcohol|senza\s+alcol|analcolico|"
    r"zero\s+alcool|birra|cerveza|bier|sidra|apfelwein|traubensaft|mosto|"
    r"gluehwein|sugo|salsa|marmellata|formaggio|salame|wurst|kase|kaese|senf|"
    r"tinto\s+de\s+verano|kalimotxo|lambrusco\s*0|freixenet\s*0|codorniu\s*0|"
    r"prosecco\s*0|martini\s*0|spumante\s+analcolico"
    r")(?:$|[^a-z0-9])"
)

BLACKLIST_PERCENT_ZERO_RE = re.compile(r"(?:^|\s)0(?:[.,]0+)?\s*%")
BLACKLIST_LARGE_FORMAT_RE = re.compile(r"(?:^|[^a-z0-9])(?:3|5|10)\s*l(?:itres?|iters?)?(?:$|[^a-z0-9])")

GENERIQUES_SQL = frozenset({
    "chateau", "domaine", "clos", "maison", "cuvee", "bandol", "bordeaux",
    "bourgogne", "champagne", "chablis", "sancerre", "provence", "alsace",
    "loire", "rhone", "cassis", "rouge", "blanc", "rose", "wine", "vin",
    "red", "white", "aligote", "chardonnay", "sauvignon", "pinot", "merlot",
    "syrah", "grenache", "cabernet", "riesling", "chenin",
    "white wine", "red wine", "rose wine", "vin rouge", "vin blanc", "vin rose",
    "vins rouge", "vins blanc", "vins rose", "vins rouges", "vins blancs", "vins roses",
    "sauvignon blanc", "pinot noir", "pinot gris", "cotes du rhone",
    "bandol rouge", "bandol blanc", "bandol rose", "chilean red", "french red",
    "grand cru", "premier cru", "appellation controlee",
})

# Mots trop génériques pour suffire à eux seuls sans marque ni mot distinctif.
GENERIQUES_ETENDUS = GENERIQUES_SQL | frozenset({
    "aoc", "aop", "igp", "doc", "docg", "igt", "brut", "sec", "demi", "doux",
    "moelleux", "reserve", "reserva", "crianza", "gran", "grande", "selection",
    "cuvee", "tradition", "prestige", "classique", "classic", "premium", "extra",
    "dry", "sweet", "sparkling", "effervescent", "mousseux", "prosecco", "cava",
    "cremant", "cremant de loire", "cremant de bourgogne", "cremant d alsace",
    "chassagne montrachet", "meursault", "puligny montrachet", "saint emilion",
    "st emilion", "saint emilion grand cru", "medoc", "haut medoc", "margaux",
    "pauillac", "saint julien", "saint estephe", "pomerol", "sauternes",
    "graves", "pessac leognan", "beaujolais", "beaujolais villages",
    "morgon", "brouilly", "fleurie", "moulin a vent", "julienas",
    "gigondas", "vacqueyras", "chateauneuf du pape", "crozes hermitage",
    "saint joseph", "cote rotie", "ventoux", "luberon", "tavel",
    "cotes de provence", "corbieres", "minervois", "fitou", "languedoc",
    "saint chinian", "picpoul de pinet", "pic saint loup", "pays d oc",
    "muscadet", "vouvray", "chinon", "saumur", "pouilly fume", "touraine",
    "rioja", "chianti", "barolo", "barbaresco", "valpolicella", "amarone",
    "primitivo", "pinot grigio", "gavi", "soave", "malbec", "shiraz",
    "zinfandel", "cabernet sauvignon", "gewurztraminer", "viognier",
    "porto", "port", "sherry", "vinho verde", "de", "du", "des", "la", "le",
    "les", "d", "l", "et", "en", "au", "aux", "sur", "france", "spain",
    "espagne", "italy", "italie", "argentina", "chile", "chili", "australia",
    "new zealand", "nouvelle zelande", "usa", "california", "californie",
    "vin de france", "table", "bio", "organic", "nature", "sans sulfites",
    "millesime", "vintage", "vieilles vignes", "old vines", "single",
    "estate", "bottled", "original", "special", "collection", "no", "nv",
})

LOWERCASE_PARTICLES = frozenset({
    "de", "du", "des", "la", "le", "les", "et", "en", "sur", "au", "aux", "a", "à", "of", "the", "and", "by", "di", "da", "del", "della", "dei", "delle", "y",
})

KEEP_UPPERCASE = frozenset({
    "AOC", "AOP", "IGP", "DOC", "DOCG", "IGT", "M&S", "VSOP", "XO", "NV", "II", "III", "IV", "VI", "E.", "M.", "J.", "G.H.", "D.O.", "D.O.C.",
})

MDD_KEYWORDS = (
    "carrefour", "reflets de france", "leclerc", "marque repere", "nos regions ont du talent",
    "auchan", "intermarche", "paturages", "monoprix", "systeme u", "super u", "hyper u",
    "u saveurs", "magasins u", "casino", "terre et saveurs", "lidl", "aldi",
    "marks & spencer", "marks and spencer", "marks-spencer", "m&s", "waitrose",
    "tesco", "sainsbury", "asda", "morrisons", "co-op", "franprix", "leader price",
    "picard", "nicolas",
)

EUR_COUNTRIES = {
    "en:france", "en:belgium", "en:spain", "en:italy", "en:germany",
    "en:portugal", "en:netherlands", "en:luxembourg", "en:austria",
    "en:ireland", "en:greece", "en:finland",
}
GBP_COUNTRIES = {"en:united-kingdom"}

DEFAULT_METRICS: dict[str, dict[str, int]] = {
    "red": {"tannins": 6, "acidity": 6, "body": 6, "fruit": 7, "oak": 3, "minerality": 4, "butteriness": 0, "sweetness": 1},
    "white": {"tannins": 0, "acidity": 7, "body": 4, "fruit": 7, "oak": 1, "minerality": 6, "butteriness": 1, "sweetness": 1},
    "rose": {"tannins": 1, "acidity": 7, "body": 3, "fruit": 7, "oak": 0, "minerality": 5, "butteriness": 0, "sweetness": 1},
    "sparkling": {"tannins": 0, "acidity": 8, "body": 4, "fruit": 6, "oak": 0, "minerality": 6, "butteriness": 2, "sweetness": 2},
    "dessert": {"tannins": 0, "acidity": 6, "body": 7, "fruit": 9, "oak": 3, "minerality": 4, "butteriness": 1, "sweetness": 8},
    "fortified": {"tannins": 6, "acidity": 5, "body": 9, "fruit": 9, "oak": 5, "minerality": 3, "butteriness": 0, "sweetness": 8},
}


def _m(tannins: int, acidity: int, body: int, fruit: int, oak: int, minerality: int, butteriness: int, sweetness: int) -> dict[str, int]:
    return {
        "tannins": tannins, "acidity": acidity, "body": body, "fruit": fruit,
        "oak": oak, "minerality": minerality, "butteriness": butteriness, "sweetness": sweetness,
    }


# (motif_normalise, type_defaut_ou_None, appellation, region, pays, cepages, metriques_par_type)
# Les motifs plus spécifiques sont placés AVANT les motifs plus larges.
APPELLATION_RULES: list[tuple[str, str | None, str, str, str, list[str], dict[str, dict[str, int]]]] = [
    ("chateauneuf du pape", "red", "Châteauneuf-du-Pape", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], {"red": _m(7, 5, 8, 8, 5, 5, 0, 1), "white": _m(0, 5, 7, 7, 2, 6, 3, 1)}),
    ("crozes hermitage", "red", "Crozes-Hermitage", "Vallée du Rhône", "France", ["Syrah"], {"red": _m(6, 6, 7, 7, 4, 6, 0, 1), "white": _m(0, 6, 6, 7, 1, 5, 2, 1)}),
    ("hermitage", "red", "Hermitage", "Vallée du Rhône", "France", ["Syrah"], {"red": _m(8, 6, 9, 8, 6, 7, 0, 1), "white": _m(0, 5, 8, 7, 4, 6, 4, 1)}),
    ("cote rotie", "red", "Côte-Rôtie", "Vallée du Rhône", "France", ["Syrah", "Viognier"], {"red": _m(7, 7, 8, 8, 6, 7, 0, 1)}),
    ("saint joseph", "red", "Saint-Joseph", "Vallée du Rhône", "France", ["Syrah"], {"red": _m(6, 6, 7, 7, 4, 6, 0, 1), "white": _m(0, 6, 6, 7, 2, 5, 2, 1)}),
    ("gigondas", "red", "Gigondas", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], {"red": _m(8, 6, 8, 8, 5, 5, 0, 1)}),
    ("vacqueyras", "red", "Vacqueyras", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], {"red": _m(7, 5, 8, 8, 4, 5, 0, 1)}),
    ("costieres de nimes", "red", "Costières de Nîmes", "Vallée du Rhône", "France", ["Grenache", "Syrah"], {"red": _m(6, 5, 6, 7, 2, 4, 0, 1), "rose": _m(1, 7, 3, 7, 0, 5, 0, 1)}),
    ("cotes du rhone villages", "red", "Côtes du Rhône Villages", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], {"red": _m(6, 5, 7, 7, 3, 4, 0, 1)}),
    ("cotes du rhone", "red", "Côtes du Rhône", "Vallée du Rhône", "France", ["Grenache", "Syrah", "Mourvèdre"], {"red": _m(6, 5, 6, 7, 2, 4, 0, 1), "white": _m(0, 5, 6, 7, 1, 5, 2, 1), "rose": _m(1, 6, 3, 7, 0, 5, 0, 1)}),
    ("ventoux", "red", "Ventoux", "Vallée du Rhône", "France", ["Grenache", "Syrah"], {"red": _m(5, 6, 6, 7, 1, 4, 0, 1), "rose": _m(1, 7, 3, 7, 0, 5, 0, 1)}),
    ("luberon", "red", "Luberon", "Vallée du Rhône", "France", ["Grenache", "Syrah"], {"red": _m(5, 6, 5, 7, 1, 4, 0, 1), "rose": _m(1, 7, 3, 7, 0, 5, 0, 1)}),
    ("tavel", "rose", "Tavel", "Vallée du Rhône", "France", ["Grenache", "Cinsault"], {"rose": _m(2, 6, 6, 8, 0, 5, 0, 1)}),
    ("cotes de provence", "rose", "Côtes de Provence", "Provence", "France", ["Grenache", "Cinsault", "Syrah"], {"rose": _m(1, 7, 3, 7, 0, 6, 0, 1), "red": _m(6, 5, 6, 7, 3, 4, 0, 1)}),
    ("bandol", "red", "Bandol", "Provence", "France", ["Mourvèdre", "Grenache", "Cinsault"], {"red": _m(8, 6, 8, 7, 5, 6, 0, 1), "rose": _m(2, 7, 5, 7, 0, 7, 0, 1), "white": _m(0, 6, 5, 6, 1, 7, 1, 1)}),
    ("saint emilion grand cru", "red", "Saint-Émilion Grand Cru", "Bordeaux", "France", ["Merlot", "Cabernet Franc"], {"red": _m(7, 6, 8, 7, 6, 6, 0, 1)}),
    ("saint emilion", "red", "Saint-Émilion", "Bordeaux", "France", ["Merlot", "Cabernet Franc"], {"red": _m(7, 6, 7, 7, 5, 5, 0, 1)}),
    ("pessac leognan", "red", "Pessac-Léognan", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], {"red": _m(7, 6, 7, 6, 6, 7, 0, 1), "white": _m(0, 7, 6, 6, 5, 7, 3, 1)}),
    ("saint estephe", "red", "Saint-Estèphe", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], {"red": _m(8, 7, 8, 6, 6, 6, 0, 1)}),
    ("saint julien", "red", "Saint-Julien", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], {"red": _m(8, 6, 8, 7, 6, 6, 0, 1)}),
    ("pauillac", "red", "Pauillac", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], {"red": _m(9, 7, 8, 6, 7, 6, 0, 1)}),
    ("margaux", "red", "Margaux", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], {"red": _m(7, 6, 7, 7, 6, 6, 0, 1)}),
    ("pomerol", "red", "Pomerol", "Bordeaux", "France", ["Merlot", "Cabernet Franc"], {"red": _m(7, 6, 8, 8, 6, 6, 0, 1)}),
    ("haut medoc", "red", "Haut-Médoc", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], {"red": _m(7, 6, 7, 6, 5, 5, 0, 1)}),
    ("medoc", "red", "Médoc", "Bordeaux", "France", ["Cabernet Sauvignon", "Merlot"], {"red": _m(7, 6, 7, 6, 4, 5, 0, 1)}),
    ("sauternes", "dessert", "Sauternes", "Bordeaux", "France", ["Sémillon", "Sauvignon Blanc"], {"dessert": _m(0, 7, 8, 9, 4, 4, 2, 10)}),
    ("graves", "red", "Graves", "Bordeaux", "France", ["Merlot", "Cabernet Sauvignon"], {"red": _m(7, 6, 7, 6, 4, 6, 0, 1), "white": _m(0, 7, 5, 6, 2, 7, 1, 1)}),
    ("bordeaux superieur", "red", "Bordeaux Supérieur", "Bordeaux", "France", ["Merlot", "Cabernet Sauvignon"], {"red": _m(7, 6, 7, 6, 4, 4, 0, 1)}),
    ("bordeaux", None, "Bordeaux", "Bordeaux", "France", ["Merlot", "Cabernet Sauvignon"], {"red": _m(6, 6, 6, 6, 4, 4, 0, 1), "white": _m(0, 7, 4, 6, 1, 6, 1, 1), "rose": _m(1, 7, 3, 7, 0, 5, 0, 1)}),
    ("chassagne montrachet", "white", "Chassagne-Montrachet", "Bourgogne", "France", ["Chardonnay"], {"white": _m(0, 7, 7, 6, 5, 8, 6, 1), "red": _m(5, 7, 6, 7, 4, 6, 0, 1)}),
    ("puligny montrachet", "white", "Puligny-Montrachet", "Bourgogne", "France", ["Chardonnay"], {"white": _m(0, 8, 6, 6, 5, 9, 5, 1)}),
    ("meursault", "white", "Meursault", "Bourgogne", "France", ["Chardonnay"], {"white": _m(0, 7, 7, 6, 6, 7, 8, 1)}),
    ("chablis", "white", "Chablis", "Bourgogne", "France", ["Chardonnay"], {"white": _m(0, 8, 4, 5, 0, 9, 1, 1)}),
    ("pouilly fuisse", "white", "Pouilly-Fuissé", "Bourgogne", "France", ["Chardonnay"], {"white": _m(0, 7, 6, 7, 4, 7, 5, 1)}),
    ("macon villages", "white", "Mâcon-Villages", "Bourgogne", "France", ["Chardonnay"], {"white": _m(0, 6, 5, 7, 1, 6, 3, 1)}),
    ("macon", "white", "Mâcon", "Bourgogne", "France", ["Chardonnay"], {"white": _m(0, 6, 5, 7, 1, 6, 2, 1)}),
    ("bourgogne aligote", "white", "Bourgogne Aligoté", "Bourgogne", "France", ["Aligoté"], {"white": _m(0, 9, 3, 5, 0, 8, 0, 1)}),
    ("bourgogne", None, "Bourgogne", "Bourgogne", "France", [], {"red": _m(4, 7, 5, 7, 3, 6, 0, 1), "white": _m(0, 7, 5, 6, 2, 7, 3, 1)}),
    ("beaujolais villages", "red", "Beaujolais-Villages", "Beaujolais", "France", ["Gamay"], {"red": _m(3, 7, 4, 8, 1, 5, 0, 1)}),
    ("moulin a vent", "red", "Moulin-à-Vent", "Beaujolais", "France", ["Gamay"], {"red": _m(5, 7, 6, 8, 3, 6, 0, 1)}),
    ("morgon", "red", "Morgon", "Beaujolais", "France", ["Gamay"], {"red": _m(5, 7, 6, 8, 2, 6, 0, 1)}),
    ("fleurie", "red", "Fleurie", "Beaujolais", "France", ["Gamay"], {"red": _m(3, 7, 4, 8, 1, 6, 0, 1)}),
    ("brouilly", "red", "Brouilly", "Beaujolais", "France", ["Gamay"], {"red": _m(3, 7, 5, 8, 1, 5, 0, 1)}),
    ("julienas", "red", "Juliénas", "Beaujolais", "France", ["Gamay"], {"red": _m(4, 7, 5, 8, 2, 5, 0, 1)}),
    ("beaujolais", "red", "Beaujolais", "Beaujolais", "France", ["Gamay"], {"red": _m(2, 7, 4, 8, 0, 4, 0, 1)}),
    ("pouilly fume", "white", "Pouilly-Fumé", "Vallée de la Loire", "France", ["Sauvignon Blanc"], {"white": _m(0, 9, 4, 6, 0, 9, 0, 1)}),
    ("sancerre", "white", "Sancerre", "Vallée de la Loire", "France", ["Sauvignon Blanc"], {"white": _m(0, 9, 4, 6, 0, 9, 0, 1), "red": _m(4, 8, 4, 7, 1, 7, 0, 1), "rose": _m(1, 8, 3, 7, 0, 7, 0, 1)}),
    ("muscadet", "white", "Muscadet", "Vallée de la Loire", "France", ["Melon de Bourgogne"], {"white": _m(0, 9, 3, 4, 0, 9, 1, 1)}),
    ("vouvray", "white", "Vouvray", "Vallée de la Loire", "France", ["Chenin Blanc"], {"white": _m(0, 8, 4, 7, 0, 7, 1, 3), "sparkling": _m(0, 9, 4, 6, 0, 7, 2, 2)}),
    ("chinon", "red", "Chinon", "Vallée de la Loire", "France", ["Cabernet Franc"], {"red": _m(5, 7, 5, 7, 2, 6, 0, 1)}),
    ("saumur champigny", "red", "Saumur-Champigny", "Vallée de la Loire", "France", ["Cabernet Franc"], {"red": _m(5, 7, 5, 7, 1, 6, 0, 1)}),
    ("saumur", None, "Saumur", "Vallée de la Loire", "France", ["Chenin Blanc"], {"white": _m(0, 8, 4, 6, 0, 7, 1, 1), "red": _m(5, 7, 5, 7, 1, 6, 0, 1), "sparkling": _m(0, 8, 4, 6, 0, 7, 2, 2)}),
    ("touraine", None, "Touraine", "Vallée de la Loire", "France", [], {"white": _m(0, 8, 3, 7, 0, 7, 0, 1), "red": _m(4, 7, 4, 7, 0, 5, 0, 1)}),
    ("saint nicolas de bourgueil", "red", "Saint-Nicolas-de-Bourgueil", "Vallée de la Loire", "France", ["Cabernet Franc"], {"red": _m(4, 7, 5, 7, 1, 6, 0, 1)}),
    ("bourgueil", "red", "Bourgueil", "Vallée de la Loire", "France", ["Cabernet Franc"], {"red": _m(5, 7, 5, 7, 1, 6, 0, 1)}),
    ("anjou", None, "Anjou", "Vallée de la Loire", "France", [], {"red": _m(4, 7, 5, 7, 1, 5, 0, 1), "white": _m(0, 8, 4, 6, 0, 7, 0, 2), "rose": _m(1, 7, 3, 7, 0, 4, 0, 4)}),
    ("cremant de bourgogne", "sparkling", "Crémant de Bourgogne", "Bourgogne", "France", ["Pinot Noir", "Chardonnay"], {"sparkling": _m(0, 8, 4, 6, 0, 7, 3, 1)}),
    ("cremant de loire", "sparkling", "Crémant de Loire", "Vallée de la Loire", "France", ["Chenin Blanc", "Chardonnay"], {"sparkling": _m(0, 8, 4, 6, 0, 7, 3, 1)}),
    ("cremant d alsace", "sparkling", "Crémant d'Alsace", "Alsace", "France", ["Pinot Blanc", "Pinot Gris"], {"sparkling": _m(0, 8, 3, 6, 0, 6, 2, 2)}),
    ("cremant de bordeaux", "sparkling", "Crémant de Bordeaux", "Bordeaux", "France", ["Sémillon", "Cabernet Franc"], {"sparkling": _m(0, 8, 3, 6, 0, 6, 2, 2)}),
    ("cremant du jura", "sparkling", "Crémant du Jura", "Jura", "France", ["Chardonnay", "Pinot Noir"], {"sparkling": _m(0, 9, 4, 5, 0, 8, 3, 1)}),
    ("champagne", "sparkling", "Champagne", "Champagne", "France", ["Chardonnay", "Pinot Noir", "Meunier"], {"sparkling": _m(0, 9, 4, 6, 1, 8, 4, 1)}),
    ("blanquette de limoux", "sparkling", "Blanquette de Limoux", "Languedoc", "France", ["Mauzac"], {"sparkling": _m(0, 8, 3, 7, 0, 6, 2, 2)}),
    ("clairette de die", "sparkling", "Clairette de Die", "Vallée du Rhône", "France", ["Muscat", "Clairette"], {"sparkling": _m(0, 6, 3, 9, 0, 4, 0, 7)}),
    ("gewurztraminer", "white", "Alsace", "Alsace", "France", ["Gewurztraminer"], {"white": _m(0, 4, 7, 9, 0, 4, 1, 4)}),
    ("alsace", "white", "Alsace", "Alsace", "France", [], {"white": _m(0, 8, 4, 7, 0, 7, 0, 2)}),
    ("picpoul de pinet", "white", "Picpoul de Pinet", "Languedoc", "France", ["Piquepoul"], {"white": _m(0, 9, 3, 6, 0, 8, 0, 1)}),
    ("pic saint loup", "red", "Pic Saint-Loup", "Languedoc", "France", ["Syrah", "Grenache"], {"red": _m(6, 6, 7, 8, 3, 6, 0, 1)}),
    ("corbieres", "red", "Corbières", "Languedoc", "France", ["Carignan", "Grenache", "Syrah"], {"red": _m(7, 5, 7, 7, 2, 5, 0, 1)}),
    ("minervois", "red", "Minervois", "Languedoc", "France", ["Syrah", "Grenache", "Carignan"], {"red": _m(6, 6, 7, 7, 2, 5, 0, 1)}),
    ("saint chinian", "red", "Saint-Chinian", "Languedoc", "France", ["Syrah", "Grenache", "Mourvèdre"], {"red": _m(6, 6, 7, 7, 2, 5, 0, 1)}),
    ("fitou", "red", "Fitou", "Languedoc", "France", ["Carignan", "Grenache", "Syrah"], {"red": _m(7, 5, 7, 7, 3, 5, 0, 1)}),
    ("languedoc", None, "Languedoc", "Languedoc", "France", [], {"red": _m(6, 5, 6, 7, 2, 4, 0, 1), "white": _m(0, 6, 5, 7, 1, 5, 1, 1), "rose": _m(1, 7, 3, 7, 0, 5, 0, 1)}),
    ("pays d oc", None, "Pays d'Oc", "Languedoc", "France", [], {"red": _m(5, 5, 6, 7, 2, 3, 0, 1), "white": _m(0, 6, 4, 7, 1, 4, 1, 1), "rose": _m(1, 7, 3, 7, 0, 4, 0, 1)}),
    ("cahors", "red", "Cahors", "Sud-Ouest", "France", ["Malbec"], {"red": _m(8, 6, 8, 7, 4, 5, 0, 1)}),
    ("madiran", "red", "Madiran", "Sud-Ouest", "France", ["Tannat"], {"red": _m(9, 6, 9, 7, 5, 5, 0, 1)}),
    ("monbazillac", "dessert", "Monbazillac", "Sud-Ouest", "France", ["Sémillon", "Sauvignon Blanc"], {"dessert": _m(0, 6, 7, 9, 2, 3, 1, 9)}),
    ("bergerac", None, "Bergerac", "Sud-Ouest", "France", ["Merlot", "Cabernet Sauvignon"], {"red": _m(6, 6, 6, 6, 3, 4, 0, 1), "white": _m(0, 7, 4, 6, 0, 5, 0, 2)}),
    ("gaillac", None, "Gaillac", "Sud-Ouest", "France", [], {"red": _m(6, 6, 6, 7, 2, 5, 0, 1), "white": _m(0, 7, 4, 7, 0, 6, 0, 1)}),
    ("jura", None, "Jura", "Jura", "France", [], {"white": _m(0, 8, 5, 5, 2, 8, 2, 1), "red": _m(3, 8, 4, 7, 1, 6, 0, 1)}),
    ("savoie", None, "Savoie", "Savoie", "France", [], {"white": _m(0, 8, 3, 6, 0, 8, 0, 1), "red": _m(4, 7, 4, 7, 0, 6, 0, 1)}),
    ("corse", None, "Corse", "Corse", "France", [], {"red": _m(6, 6, 6, 7, 2, 6, 0, 1), "rose": _m(1, 7, 4, 7, 0, 6, 0, 1)}),
    ("ribera del duero", "red", "Ribera del Duero", "Castille-et-León", "Espagne", ["Tempranillo"], {"red": _m(7, 6, 8, 7, 6, 5, 0, 1)}),
    ("rioja", "red", "Rioja", "Rioja", "Espagne", ["Tempranillo"], {"red": _m(6, 6, 7, 6, 6, 4, 0, 1), "white": _m(0, 6, 5, 6, 3, 5, 2, 1)}),
    ("rias baixas", "white", "Rías Baixas", "Galice", "Espagne", ["Albariño"], {"white": _m(0, 8, 4, 7, 0, 8, 0, 1)}),
    ("albarino", "white", "Rías Baixas", "Galice", "Espagne", ["Albariño"], {"white": _m(0, 8, 4, 7, 0, 8, 0, 1)}),
    ("rueda", "white", "Rueda", "Castille-et-León", "Espagne", ["Verdejo"], {"white": _m(0, 8, 4, 7, 0, 7, 0, 1)}),
    ("cava", "sparkling", "Cava", "Catalogne", "Espagne", ["Macabeo", "Xarel-lo", "Parellada"], {"sparkling": _m(0, 8, 4, 5, 0, 6, 2, 1)}),
    ("amarone", "red", "Amarone della Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], {"red": _m(7, 6, 9, 9, 6, 4, 0, 2)}),
    ("valpolicella", "red", "Valpolicella", "Vénétie", "Italie", ["Corvina", "Rondinella"], {"red": _m(5, 7, 6, 7, 2, 4, 0, 1)}),
    ("prosecco", "sparkling", "Prosecco", "Vénétie", "Italie", ["Glera"], {"sparkling": _m(0, 7, 3, 7, 0, 4, 1, 3)}),
    ("barolo", "red", "Barolo", "Piémont", "Italie", ["Nebbiolo"], {"red": _m(9, 8, 7, 6, 6, 6, 0, 1)}),
    ("barbaresco", "red", "Barbaresco", "Piémont", "Italie", ["Nebbiolo"], {"red": _m(8, 8, 7, 6, 5, 6, 0, 1)}),
    ("barbera", "red", "Barbera", "Piémont", "Italie", ["Barbera"], {"red": _m(4, 8, 6, 8, 2, 5, 0, 1)}),
    ("gavi", "white", "Gavi", "Piémont", "Italie", ["Cortese"], {"white": _m(0, 8, 3, 6, 0, 8, 0, 1)}),
    ("asti", "sparkling", "Asti", "Piémont", "Italie", ["Moscato"], {"sparkling": _m(0, 5, 3, 9, 0, 2, 0, 8)}),
    ("chianti", "red", "Chianti", "Toscane", "Italie", ["Sangiovese"], {"red": _m(6, 7, 5, 6, 3, 5, 0, 1)}),
    ("soave", "white", "Soave", "Vénétie", "Italie", ["Garganega"], {"white": _m(0, 7, 4, 6, 0, 7, 0, 1)}),
    ("primitivo", "red", "Primitivo", "Pouilles", "Italie", ["Primitivo"], {"red": _m(6, 5, 8, 9, 3, 3, 0, 2)}),
    ("negroamaro", "red", "Negroamaro", "Pouilles", "Italie", ["Negroamaro"], {"red": _m(6, 5, 7, 8, 3, 3, 0, 1)}),
    ("pinot grigio", "white", "Pinot Grigio", "Vénétie", "Italie", ["Pinot Grigio"], {"white": _m(0, 7, 3, 6, 0, 6, 0, 1)}),
    ("vinho verde", "white", "Vinho Verde", "Minho", "Portugal", ["Loureiro", "Arinto"], {"white": _m(0, 9, 2, 7, 0, 7, 0, 2)}),
    ("douro", "red", "Douro", "Douro", "Portugal", ["Touriga Nacional", "Touriga Franca"], {"red": _m(7, 6, 8, 8, 4, 5, 0, 1)}),
    ("porto", "fortified", "Porto", "Douro", "Portugal", ["Touriga Nacional", "Touriga Franca"], {"fortified": _m(6, 5, 9, 9, 5, 3, 0, 9)}),
    ("marlborough", "white", "Marlborough", "Marlborough", "Nouvelle-Zélande", ["Sauvignon Blanc"], {"white": _m(0, 9, 4, 8, 0, 7, 0, 1)}),
    ("mendoza", "red", "Mendoza", "Mendoza", "Argentine", ["Malbec"], {"red": _m(6, 5, 7, 8, 4, 3, 0, 1)}),
    ("brunello di montalcino", "red", "Brunello di Montalcino", "Toscane", "Italie", ["Sangiovese"], {"red": _m(8, 7, 8, 7, 6, 6, 0, 1)}),
    ("montepulciano d abruzzo", "red", "Montepulciano d'Abruzzo", "Abruzzes", "Italie", ["Montepulciano"], {"red": _m(6, 6, 7, 8, 3, 4, 0, 1)}),
    ("montepulciano", "red", "Montepulciano", "Italie", "Italie", ["Montepulciano"], {"red": _m(6, 6, 7, 7, 3, 4, 0, 1)}),
    ("nero d avola", "red", "Nero d'Avola", "Sicile", "Italie", ["Nero d'Avola"], {"red": _m(6, 6, 7, 8, 3, 4, 0, 1)}),
    ("franciacorta", "sparkling", "Franciacorta", "Lombardie", "Italie", ["Chardonnay", "Pinot Nero"], {"sparkling": _m(0, 9, 4, 6, 1, 8, 4, 1)}),
    ("lambrusco", "sparkling", "Lambrusco", "Émilie-Romagne", "Italie", ["Lambrusco"], {"sparkling": _m(3, 7, 4, 8, 0, 3, 0, 4)}),
    ("lugana", "white", "Lugana", "Lombardie", "Italie", ["Turbiana"], {"white": _m(0, 8, 4, 6, 0, 8, 1, 1)}),
    ("vermentino", "white", "Vermentino", "Méditerranée", "Italie", ["Vermentino"], {"white": _m(0, 8, 4, 7, 0, 8, 0, 1)}),
    ("mosel", "white", "Mosel", "Moselle", "Allemagne", ["Riesling"], {"white": _m(0, 9, 3, 8, 0, 9, 0, 4)}),
    ("rheingau", "white", "Rheingau", "Rheingau", "Allemagne", ["Riesling"], {"white": _m(0, 9, 4, 7, 0, 9, 0, 2)}),
    ("pfalz", "white", "Pfalz", "Palatinat", "Allemagne", ["Riesling"], {"white": _m(0, 8, 4, 7, 0, 8, 0, 2)}),
    ("spatburgunder", "red", "Spätburgunder", "Allemagne", "Allemagne", ["Pinot Noir"], {"red": _m(4, 7, 5, 8, 2, 5, 0, 1)}),
    ("gruner veltliner", "white", "Grüner Veltliner", "Basse-Autriche", "Autriche", ["Grüner Veltliner"], {"white": _m(0, 8, 4, 6, 0, 8, 0, 1)}),
    ("priorat", "red", "Priorat", "Catalogne", "Espagne", ["Garnacha", "Cariñena"], {"red": _m(8, 6, 9, 8, 6, 7, 0, 1)}),
    ("toro", "red", "Toro", "Castille-et-León", "Espagne", ["Tinta de Toro"], {"red": _m(8, 5, 9, 8, 5, 4, 0, 1)}),
    ("jumilla", "red", "Jumilla", "Murcie", "Espagne", ["Monastrell"], {"red": _m(7, 5, 8, 8, 4, 3, 0, 1)}),
    ("navarra", "red", "Navarra", "Navarre", "Espagne", ["Garnacha", "Tempranillo"], {"red": _m(5, 6, 6, 7, 3, 4, 0, 1)}),
    ("penedes", None, "Penedès", "Catalogne", "Espagne", [], {"red": _m(6, 6, 6, 7, 3, 4, 0, 1), "white": _m(0, 7, 4, 7, 1, 6, 0, 1)}),
    ("barossa", "red", "Barossa Valley", "Australie-Méridionale", "Australie", ["Shiraz"], {"red": _m(8, 5, 9, 9, 6, 3, 0, 2)}),
    ("mclaren vale", "red", "McLaren Vale", "Australie-Méridionale", "Australie", ["Shiraz"], {"red": _m(7, 5, 8, 9, 5, 3, 0, 2)}),
    ("stellenbosch", "red", "Stellenbosch", "Cap-Occidental", "Afrique du Sud", ["Cabernet Sauvignon"], {"red": _m(7, 6, 8, 8, 5, 5, 0, 1)}),
    ("napa valley", "red", "Napa Valley", "Californie", "États-Unis", ["Cabernet Sauvignon"], {"red": _m(8, 5, 9, 9, 7, 3, 0, 2)}),
    ("sonoma", "red", "Sonoma", "Californie", "États-Unis", ["Pinot Noir"], {"red": _m(5, 7, 6, 8, 4, 4, 0, 1)}),
    ("central otago", "red", "Central Otago", "Otago", "Nouvelle-Zélande", ["Pinot Noir"], {"red": _m(5, 7, 6, 8, 3, 6, 0, 1)}),
]

# Règles cépages (appliquées si aucune appellation n'est reconnue, ou pour compléter cépage/type).
GRAPE_RULES: list[tuple[str, str, str, dict[str, int]]] = [
    ("cabernet sauvignon", "red", "Cabernet Sauvignon", _m(8, 6, 7, 7, 4, 4, 0, 1)),
    ("cabernet franc", "red", "Cabernet Franc", _m(5, 7, 5, 7, 2, 6, 0, 1)),
    ("pinot noir", "red", "Pinot Noir", _m(4, 7, 5, 8, 2, 5, 0, 1)),
    ("sauvignon blanc", "white", "Sauvignon Blanc", _m(0, 9, 4, 8, 0, 7, 0, 1)),
    ("chenin blanc", "white", "Chenin Blanc", _m(0, 8, 4, 7, 0, 7, 1, 2)),
    ("pinot blanc", "white", "Pinot Blanc", _m(0, 7, 4, 6, 0, 6, 1, 1)),
    ("pinot gris", "white", "Pinot Gris", _m(0, 6, 5, 7, 0, 5, 1, 2)),
    ("chardonnay", "white", "Chardonnay", _m(0, 6, 5, 7, 2, 5, 3, 1)),
    ("riesling", "white", "Riesling", _m(0, 9, 3, 8, 0, 8, 0, 2)),
    ("viognier", "white", "Viognier", _m(0, 5, 6, 8, 1, 4, 2, 1)),
    ("sauvignon", "white", "Sauvignon Blanc", _m(0, 9, 4, 7, 0, 7, 0, 1)),
    ("merlot", "red", "Merlot", _m(5, 5, 6, 8, 3, 3, 0, 1)),
    ("syrah", "red", "Syrah", _m(7, 6, 7, 8, 3, 5, 0, 1)),
    ("shiraz", "red", "Shiraz", _m(7, 5, 8, 9, 4, 3, 0, 1)),
    ("grenache", "red", "Grenache", _m(5, 5, 6, 8, 1, 4, 0, 1)),
    ("malbec", "red", "Malbec", _m(6, 5, 7, 8, 4, 3, 0, 1)),
    ("zinfandel", "red", "Zinfandel", _m(5, 5, 8, 9, 4, 2, 0, 2)),
    ("gamay", "red", "Gamay", _m(3, 7, 4, 8, 0, 5, 0, 1)),
    ("tempranillo", "red", "Tempranillo", _m(6, 6, 7, 7, 5, 4, 0, 1)),
    ("sangiovese", "red", "Sangiovese", _m(6, 7, 6, 6, 3, 5, 0, 1)),
    ("nebbiolo", "red", "Nebbiolo", _m(9, 8, 7, 6, 5, 6, 0, 1)),
    ("chenin", "white", "Chenin Blanc", _m(0, 8, 4, 7, 0, 7, 1, 2)),
]


def norm(s: str | None) -> str:
    if not s:
        return ""
    decomposed = unicodedata.normalize("NFKD", s)
    ascii_str = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]+", " ", ascii_str.lower()).strip()


def sql_str(s: str | None) -> str:
    if s is None:
        return "NULL"
    cleaned = s.replace("\x00", "").replace("\r", " ").replace("\n", " ").strip()
    if not cleaned:
        return "NULL"
    return "'" + cleaned.replace("'", "''") + "'"


def valider_ean(code: str | None) -> bool:
    if not code or not code.isdigit():
        return False
    n = len(code)
    if n not in (8, 12, 13, 14):
        return False
    if len(set(code)) == 1:
        return False
    # Rejette les suites triviales de type 12345678 ou 8412345678905
    if code in {"01234567", "12345678", "012345678905", "1234567890128"}:
        return False
    if "12345678" in code or "0000000" in code or "9999999" in code:
        return False
    corps = code[:-1]
    check = int(code[-1])
    total = 0
    for idx, ch in enumerate(reversed(corps)):
        weight = 3 if idx % 2 == 0 else 1
        total += int(ch) * weight
    expected = (10 - (total % 10)) % 10
    return expected == check


def est_nom_vin_rayon_fiable(nom: str, producteur: str | None) -> bool:
    """Miroir exact de `public.est_nom_vin_rayon_fiable(nom, producteur)`."""
    v_nom = norm(nom)
    if len(v_nom) < 3 or v_nom.isdigit():
        return False
    if v_nom in GENERIQUES_SQL:
        v_prod = norm(producteur)
        if len(v_prod) < 4 or v_prod == v_nom or v_prod in GENERIQUES_SQL:
            return False
    return True


def _title_case_propre(s: str) -> str:
    letters = [ch for ch in s if ch.isalpha()]
    if not letters:
        return s
    upper_ratio = sum(1 for ch in letters if ch.isupper()) / len(letters)
    if upper_ratio < 0.72:
        return s

    words = s.split()
    out: list[str] = []
    for i, w in enumerate(words):
        wu = w.upper()
        if wu in KEEP_UPPERCASE:
            out.append(wu)
            continue
        # Gère les apostrophes françaises (d', l')
        m = re.match(r"^([DL])['’](.+)$", w, flags=re.IGNORECASE)
        if m:
            prefix = m.group(1).lower() if i > 0 else m.group(1).upper()
            rest = m.group(2).capitalize()
            out.append(f"{prefix}'{rest}")
            continue
        wl = w.lower()
        if i > 0 and wl in LOWERCASE_PARTICLES:
            out.append(wl)
        elif "-" in wl:
            parts = [
                (p.lower() if (j > 0 and p.lower() in LOWERCASE_PARTICLES) else p.capitalize())
                for j, p in enumerate(wl.split("-"))
            ]
            out.append("-".join(parts))
        else:
            out.append(wl.capitalize())
    return " ".join(out)


def nettoyer_marque(brands_raw: Any) -> str | None:
    if not brands_raw:
        return None
    if isinstance(brands_raw, str):
        items = [x.strip() for x in brands_raw.split(",") if x.strip()]
    elif isinstance(brands_raw, list):
        items = [str(x).strip() for x in brands_raw if str(x).strip()]
    else:
        return None

    candidats: list[str] = []
    for raw in items:
        cleaned = html.unescape(raw)
        cleaned = re.sub(r"^(?:xx|en|fr|es|it|de|nl|pt):", "", cleaned, flags=re.IGNORECASE).strip()
        cleaned = re.sub(r"\s+", " ", cleaned)
        cleaned = re.sub(r"^['\"`]+|['\"`]+$", "", cleaned).strip()
        # Retire slugs OFF grossiers (ex. "marks-spencer" → "Marks & Spencer")
        if re.fullmatch(r"[a-z]+-[a-z-]+", cleaned):
            low = cleaned.lower()
            if low == "marks-spencer":
                cleaned = "M&S"
            elif low == "sainsbury-s":
                cleaned = "Sainsbury's"
            else:
                cleaned = cleaned.replace("-", " ").title()
        if len(cleaned) < 2 or cleaned.isdigit():
            continue
        if cleaned.lower() in {"unknown", "inconnu", "sans marque", "none", "null", "generic"}:
            continue
        candidats.append(_title_case_propre(cleaned)[:140])

    if not candidats:
        return None
    # Préfère une marque non purement générique si plusieurs choix.
    for c in candidats:
        if norm(c) not in GENERIQUES_ETENDUS:
            return c
    return candidats[0]


def nettoyer_nom(raw_nom: str) -> str:
    s = html.unescape(raw_nom).replace("\x00", "").replace("\r", " ").replace("\n", " ").strip()
    # Retire mentions promotionnelles / coffret / packaging en fin de titre
    s = re.sub(r"\s*\(\s*coffret\s*\)\s*$", "", s, flags=re.IGNORECASE)
    s = re.sub(r"\s*[-–—]\s*\d{1,2}%\s*$", "", s)
    # Supprime volumes (75 cl, 750ml, 1.5l, 37,5 cl, 0,75 l, etc.)
    s = re.sub(
        r"(?:^|\s)\d+(?:[.,]\d+)?\s*(?:cl|ml|l|litres?|liters?)(?=\s|$|[,;.)])",
        " ",
        s,
        flags=re.IGNORECASE,
    )
    # Supprime degrés alcooliques (12.5% vol, 13%, 13,5°)
    s = re.sub(
        r"(?:^|\s)\d+(?:[.,]\d+)?\s*(?:%|°)\s*(?:vol\.?|alc\.?)?(?=\s|$|[,;.)])",
        " ",
        s,
        flags=re.IGNORECASE,
    )
    # Supprime mentions emballage / origine trop génériques
    s = re.sub(r"\b(?:bouteilles?|btle|btles|bouteille en verre|de france)\b", " ", s, flags=re.IGNORECASE)
    # Supprime les millésimes isolés (1980..2026) : un même EAN-13 couvre plusieurs millésimes en supermarché.
    s = re.sub(r"\b(?:19[89]\d|20[0-2]\d)\b", " ", s)
    # Nettoyage ponctuation de bord / espaces multiples
    s = re.sub(r"\s*[-–—,/|]+\s*$", "", s)
    s = re.sub(r"^\s*[-–—,/|]+\s*", "", s)
    s = re.sub(r"\(\s*\)", "", s)
    s = re.sub(r"\s+", " ", s).strip()
    s = _title_case_propre(s)
    return s[:180]


def _est_ocr_casse(nom_brut: str, nom_propre: str) -> bool:
    if len(nom_propre) > 100:
        return True
    alnum = re.sub(r"[^a-zA-Z0-9]", "", nom_propre)
    if len(alnum) < 3 or alnum.isdigit():
        return True
    if any(sym in nom_brut for sym in ("£", "€", "$", "@", "[", "]", "{", "}", "|")):
        return True
    low = nom_brut.lower()
    if "http" in low or "www." in low:
        return True
    # Dump d'étiquette prix (>= 3 nombres distincts séparés dans le titre brut)
    if len(re.findall(r"\d+(?:[.,]\d+)?", nom_brut)) >= 3:
        return True
    return False


def deduire_type_vin(nom_norm: str, cats: list[str], regle_app: tuple[Any, ...] | None) -> str | None:
    cat_set = {c.lower() for c in cats}

    # Signaux très forts dans le nom (permettent de corriger une catégorie OFF erronée).
    if re.search(r"\b(?:champagne|cremant|prosecco|cava|spumante|brut|blanc de blancs|blanc de noirs|petillant|effervescent|sparkling|mousseux|asti|lambrusco|blanquette|clairette de die)\b", nom_norm):
        if "rose" not in nom_norm or "champagne" in nom_norm or "cremant" in nom_norm or "prosecco" in nom_norm or "cava" in nom_norm:
            return "sparkling"
    if re.search(r"\b(?:porto|port|sherry|jerez|xeres|madere|madeira|marsala|banyuls|rivesaltes|maury|muscat de)\b", nom_norm):
        return "fortified"
    if re.search(r"\b(?:sauternes|monbazillac|loupiac|ste croix du mont|coteaux du layon|moelleux|liquoreux|vendanges tardives|ice wine|eiswein|tokaji|sweet white)\b", nom_norm):
        return "dessert"
    if re.search(r"\b(?:rose|rosato|rosado|blush|pink moscato|white zinfandel|tavel)\b", nom_norm):
        return "rose"

    # Correction explicite des blancs célèbres parfois mal classés en red-wines sur OFF.
    if regle_app is not None and regle_app[1] == "white" and not re.search(r"\b(?:rouge|red|tinto|rosso|pinot noir)\b", nom_norm):
        return "white"
    # Retire "cabernet sauvignon" avant de tester le mot isolé "sauvignon" (qui est blanc sinon !).
    nom_sans_cab_sauv = re.sub(r"\bcab(?:er\w*|ernet)\s+sauvignon\b", "cabernet", nom_norm)
    if re.search(r"\b(?:blanc|white|bianco|blanco|chardonnay|sauvignon blanc|sauvignon|riesling|chenin|pinot grigio|pinot gris|pinot blanc|albarino|verdejo|viognier|muscadet|chablis|sancerre|pouilly fume|pouilly fuisse|meursault|chassagne montrachet|puligny montrachet|gavi|soave|vinho verde|picpoul|gewurztraminer|muscadelle|vermentino|gruner veltliner|torrontes)\b", nom_sans_cab_sauv):
        if not re.search(r"\b(?:rouge|red|tinto|rosso|rose)\b", nom_sans_cab_sauv):
            return "white"
    if re.search(r"\b(?:rouge|red|tinto|rosso|merlot|cabernet|cabernet sauvignon|caber et sauvignon|vincrouge|syrah|shiraz|malbec|pinot noir|grenache|tempranillo|sangiovese|nebbiolo|gamay|zinfandel|primitivo|negroamaro|barolo|barbaresco|chianti|amarone|valpolicella|ripasso|gigondas|vacqueyras|chateauneuf|corbieres|minervois|fitou|cahors|madiran|morgon|brouilly|fleurie|chinon|bourgueil|rioja reserva|rioja crianza|ribera del duero)\b", nom_norm):
        if not re.search(r"\b(?:blanc|white|rose|rosato|rosado)\b", nom_norm):
            return "red"

    # Catégories OFF spécifiques.
    if any(c in cat_set for c in ("en:champagnes", "en:sparkling-wines", "en:prosecco", "en:cava", "en:cremants")):
        return "sparkling"
    if any(c in cat_set for c in ("en:fortified-wines", "en:port-wines", "en:sherry")):
        return "fortified"
    if any(c in cat_set for c in ("en:sweet-wines", "en:dessert-wines")):
        return "dessert"
    if "en:rose-wines" in cat_set or any("rose-wine" in c for c in cat_set):
        return "rose"
    if "en:white-wines" in cat_set or any("white-wine" in c for c in cat_set):
        return "white"
    if "en:red-wines" in cat_set or any("red-wine" in c for c in cat_set):
        return "red"

    if regle_app is not None and regle_app[1] is not None:
        return regle_app[1]
    return None


APPELLATION_RULES_TRIEES = sorted(APPELLATION_RULES, key=lambda r: -len(r[0]))


def trouver_regle_appellation(texte_norm: str) -> tuple[Any, ...] | None:
    padded = f" {texte_norm} "
    for rule in APPELLATION_RULES_TRIEES:
        if f" {rule[0]} " in padded:
            return rule
    return None


def deduire_pays_depuis_origins(origins: Any) -> str | None:
    if not origins:
        return None
    items = origins if isinstance(origins, list) else [str(origins)]
    mapping = {
        "en:france": "France",
        "en:spain": "Espagne",
        "en:italy": "Italie",
        "en:portugal": "Portugal",
        "en:germany": "Allemagne",
        "en:austria": "Autriche",
        "en:argentina": "Argentine",
        "en:chile": "Chili",
        "en:australia": "Australie",
        "en:new-zealand": "Nouvelle-Zélande",
        "en:south-africa": "Afrique du Sud",
        "en:united-states": "États-Unis",
        "en:united-kingdom": "Royaume-Uni",
        "en:greece": "Grèce",
        "en:hungary": "Hongrie",
        "en:romania": "Roumanie",
        "en:switzerland": "Suisse",
    }
    for raw in items:
        key = str(raw).lower().strip()
        if key in mapping:
            return mapping[key]
    return None


def deduire_devise(countries: list[str]) -> str | None:
    cset = {str(c).lower().strip() for c in countries}
    has_eur = bool(cset & EUR_COUNTRIES)
    has_gbp = bool(cset & GBP_COUNTRIES)
    if has_eur and not has_gbp:
        return "EUR"
    if has_gbp and not has_eur:
        return "GBP"
    return None


def est_mdd(producteur: str | None, stores: list[str]) -> bool:
    p = norm(producteur)
    if p:
        for kw in MDD_KEYWORDS:
            kw_n = norm(kw)
            if p == kw_n or p.startswith(kw_n + " ") or (len(kw_n) >= 6 and kw_n in p):
                return True
    # Note : être vendu chez Carrefour/Leclerc ne signifie PAS que le vin est MDD !
    # Seul le nom du producteur / de la gamme MDD (Reflets de France, Tesco Finest, etc.) le prouve.
    return False


def transformer_produit(hit: dict[str, Any]) -> tuple[dict[str, Any] | None, str]:
    """Transforme un produit OFF brut en ligne `catalogue_rayons_communautaire`, ou (None, raison)."""
    if hit.get("obsolete") is True:
        return None, "obsolete"

    code = str(hit.get("code") or "").strip()
    if not valider_ean(code):
        return None, "ean_invalide"

    unit = str(hit.get("product_quantity_unit") or "").lower().strip()
    if unit in WEIGHT_UNITS:
        return None, "unite_poids"

    cats = [str(c).lower().strip() for c in (hit.get("categories") or []) if c]
    if not cats:
        return None, "sans_categorie"
    for c in cats:
        if any(bad in c for bad in BLACKLIST_CATEGORY_SUBSTRINGS):
            return None, "categorie_exclue"

    countries = [str(c).lower().strip() for c in (hit.get("countries") or []) if c]
    est_uk = "en:united-kingdom" in countries and "en:france" not in countries

    if est_uk:
        candidats_nom = [hit.get("product_name_en"), hit.get("product_name"), hit.get("product_name_fr")]
    else:
        candidats_nom = [hit.get("product_name_fr"), hit.get("product_name"), hit.get("product_name_en")]
    nom_brut = next((str(x).strip() for x in candidats_nom if x and str(x).strip()), "")
    if not nom_brut:
        return None, "sans_nom"

    producteur = nettoyer_marque(hit.get("brands"))
    stores = [str(s) for s in (hit.get("stores") or []) if s]

    texte_brut_norm = norm(f"{nom_brut} {producteur or ''}")
    if BLACKLIST_KEYWORDS_RE.search(texte_brut_norm) or BLACKLIST_PERCENT_ZERO_RE.search(nom_brut.lower()):
        return None, "mot_cle_exclu"
    if BLACKLIST_LARGE_FORMAT_RE.search(f"{nom_brut} {hit.get('quantity') or ''}".lower()):
        return None, "grand_format_cubi"

    nom = nettoyer_nom(nom_brut)
    if _est_ocr_casse(nom_brut, nom):
        return None, "nom_invalide_ou_ocr_casse"

    if not est_nom_vin_rayon_fiable(nom, producteur):
        return None, "nom_generique_sql"

    nom_norm = norm(nom)
    prod_norm = norm(producteur)

    # Exige soit une marque/producteur non générique, soit au moins 2 mots significatifs dont 1 distinctif.
    prod_valide = bool(producteur and len(prod_norm) >= 2 and prod_norm not in GENERIQUES_ETENDUS)
    mots_nom = [m for m in nom_norm.split() if len(m) >= 2]
    mots_distinctifs = [m for m in mots_nom if m not in GENERIQUES_ETENDUS]
    if not prod_valide and not (len(mots_nom) >= 2 and len(mots_distinctifs) >= 1):
        return None, "sans_marque_ni_nom_distinctif"

    def _singulier_tag(t: str) -> str:
        t_clean = norm(re.sub(r"^[a-z]{2}:", "", t))
        if t_clean == "champagnes":
            return "champagne"
        if t_clean == "cremants":
            return "cremant"
        if t_clean == "proseccos":
            return "prosecco"
        if t_clean == "cavas":
            return "cava"
        return t_clean

    texte_oeno = f"{nom_norm} {prod_norm} " + " ".join(_singulier_tag(c) for c in cats)
    regle_app = trouver_regle_appellation(f"{nom_norm} {prod_norm}") or trouver_regle_appellation(texte_oeno)

    type_vin = deduire_type_vin(nom_norm, cats, regle_app)
    if type_vin is None:
        return None, "type_vin_inconnu"

    appellation = regle_app[2] if regle_app else None
    region = regle_app[3] if regle_app else None
    pays = regle_app[4] if regle_app else deduire_pays_depuis_origins(hit.get("origins"))
    cepages = list(regle_app[5]) if regle_app else []
    metriques = (regle_app[6].get(type_vin) if regle_app else None) or dict(DEFAULT_METRICS[type_vin])

    # Complète cépages / métriques si pas encore définis.
    padded_nom = f" {nom_norm} "
    if not cepages:
        for motif, _gtype, g_nom, g_metriques in GRAPE_RULES:
            if motif == "sauvignon" and "cabernet" in nom_norm:
                continue
            if f" {motif} " in padded_nom:
                cepages.append(g_nom)
                if not regle_app:
                    metriques = dict(g_metriques)
                break

    if not pays:
        if "en:wines-from-france" in cats:
            pays = "France"
        elif "en:wines-from-spain" in cats:
            pays = "Espagne"
        elif "en:wines-from-italy" in cats:
            pays = "Italie"
        elif "en:wines-from-chile" in cats:
            pays = "Chili"
        elif "en:wines-from-argentina" in cats:
            pays = "Argentine"
        elif "en:wines-from-australia" in cats:
            pays = "Australie"
        elif "en:wines-from-new-zealand" in cats:
            pays = "Nouvelle-Zélande"
        elif "en:wines-from-portugal" in cats:
            pays = "Portugal"

    cle_vin = f"{prod_norm}|{nom_norm}||{type_vin}"[:220]
    if len(cle_vin) < 3:
        return None, "cle_trop_courte"

    scans = hit.get("unique_scans_n")
    popularite = int(scans) if isinstance(scans, (int, float)) and scans > 0 else 0

    row = {
        "cle_vin": cle_vin,
        "nom": nom[:180],
        "producteur": producteur[:140] if producteur else None,
        "type_vin": type_vin,
        "appellation": appellation[:120] if appellation else None,
        "region": region[:100] if region else None,
        "pays": pays[:80] if pays else None,
        "cepages": cepages,
        "metriques": metriques,
        "est_mdd": est_mdd(producteur, stores),
        "devise": deduire_devise(countries),
        "ean13": code,
        "popularite_externe": popularite,
        "pop_key": int(hit.get("popularity_key") or 0),
    }
    return row, "ok"


def _score_qualite(r: dict[str, Any]) -> tuple[int, int, int, int, int]:
    return (
        r["popularite_externe"],
        1 if r["producteur"] else 0,
        1 if r["appellation"] else 0,
        1 if r["pays"] else 0,
        r["pop_key"],
    )


def dedupliquer(rows: list[dict[str, Any]], max_rows: int) -> list[dict[str, Any]]:
    # 1. Dédup par EAN-13
    par_ean: dict[str, dict[str, Any]] = {}
    for r in rows:
        ean = r["ean13"]
        if ean not in par_ean or _score_qualite(r) > _score_qualite(par_ean[ean]):
            par_ean[ean] = r

    # 2. Dédup par cle_vin
    par_cle: dict[str, dict[str, Any]] = {}
    for r in par_ean.values():
        cle = r["cle_vin"]
        if cle not in par_cle or _score_qualite(r) > _score_qualite(par_cle[cle]):
            par_cle[cle] = r

    triees = sorted(par_cle.values(), key=_score_qualite, reverse=True)
    return triees[:max_rows]


def fetch_page(query: str, page: int) -> dict[str, Any]:
    params = urllib.parse.urlencode({
        "q": query,
        "page": page,
        "page_size": PAGE_SIZE,
        "sort_by": "-popularity_key",
        "fields": FIELDS,
    })
    url = f"{SEARCH_URL}?{params}"
    last_err: Exception | None = None
    for attempt in range(MAX_RETRIES):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=25) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            last_err = e
            if e.code in (429, 500, 502, 503, 504):
                time.sleep(1.5 * (2 ** attempt))
                continue
            raise
        except Exception as e:
            last_err = e
            time.sleep(1.5 * (2 ** attempt))
    raise RuntimeError(f"Échec Search-a-licious après {MAX_RETRIES} tentatives ({query} p.{page}) : {last_err}")


def _completude_hit(hit: dict[str, Any]) -> tuple[int, int, int, int]:
    scans = hit.get("unique_scans_n")
    return (
        int(scans) if isinstance(scans, (int, float)) else 0,
        1 if hit.get("brands") else 0,
        1 if (hit.get("product_name_fr") or hit.get("product_name_en") or hit.get("product_name")) else 0,
        len(hit.get("categories") or []),
    )


def collecter_off(queries: list[tuple[str, str, int]] | None = None) -> list[dict[str, Any]]:
    plan = queries if queries is not None else QUERIES
    par_code: dict[str, dict[str, Any]] = {}
    bruts_sans_code = 0
    total_bruts = 0
    for label, q, max_pages in plan:
        nb_label = 0
        for page in range(1, max_pages + 1):
            data = fetch_page(q, page)
            hits = data.get("hits") or []
            if not hits:
                break
            for h in hits:
                total_bruts += 1
                code = str(h.get("code") or "").strip()
                if not code:
                    bruts_sans_code += 1
                    continue
                if code not in par_code or _completude_hit(h) > _completude_hit(par_code[code]):
                    par_code[code] = h
            nb_label += len(hits)
            count = data.get("count") or 0
            if page * PAGE_SIZE >= count:
                break
            time.sleep(REQUEST_PAUSE_S)
        print(f"  [OFF] {label:<20} : {nb_label:>4} bruts récupérés (uniques={len(par_code)})", flush=True)
    print(f"  [OFF] Total brut={total_bruts}, codes uniques={len(par_code)}, sans_code={bruts_sans_code}", flush=True)
    return list(par_code.values())


def generer_sql(rows: list[dict[str, Any]]) -> str:
    lignes: list[str] = [
        "-- Import propre de vins de supermarchés FR & UK avec codes-barres EAN-13.",
        "-- Source des données : Open Food Facts (https://world.openfoodfacts.org)",
        "-- Licence : Open Database License (ODbL 1.0) — https://opendatacommons.org/licenses/odbl/1-0/",
        "-- Aucune image ni donnée personnelle importée. 100 % idempotente.",
        f"-- Générée par tool/off_import/importer_vins_off.py ({len(rows)} références retenues).",
        "",
        "ALTER TABLE public.catalogue_rayons_communautaire",
        "  ADD COLUMN IF NOT EXISTS source_catalogue TEXT NOT NULL DEFAULT 'communaute';",
        "",
        "ALTER TABLE public.catalogue_rayons_communautaire",
        "  ADD COLUMN IF NOT EXISTS popularite_externe INTEGER",
        "  CHECK (popularite_externe IS NULL OR popularite_externe >= 0);",
        "",
        "-- Priorise dans le cache mobile les entrées avec empreinte visuelle ou observations réelles",
        "-- avant les références Open Food Facts jamais observées dans Chatmelier.",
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
        "    CASE WHEN c.vecteur_visuel IS NOT NULL THEN 0 ELSE 1 END ASC,",
        "    CASE",
        "      WHEN c.source_catalogue <> 'openfoodfacts'",
        "        OR c.nb_observations >= 2",
        "        OR c.prix_median IS NOT NULL",
        "      THEN 0 ELSE 1",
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
        "CREATE TEMP TABLE _off_import_tmp (",
        "  cle_vin TEXT NOT NULL,",
        "  nom TEXT NOT NULL,",
        "  producteur TEXT,",
        "  type_vin TEXT NOT NULL,",
        "  appellation TEXT,",
        "  region TEXT,",
        "  pays TEXT,",
        "  cepages JSONB NOT NULL,",
        "  metriques JSONB NOT NULL,",
        "  est_mdd BOOLEAN NOT NULL,",
        "  devise TEXT,",
        "  ean13 TEXT NOT NULL,",
        "  popularite_externe INTEGER NOT NULL",
        ") ON COMMIT DROP;",
        "",
    ]

    batch_size = 200
    for i in range(0, len(rows), batch_size):
        batch = rows[i : i + batch_size]
        lignes.append(
            "INSERT INTO _off_import_tmp ("
            "cle_vin, nom, producteur, type_vin, appellation, region, pays, "
            "cepages, metriques, est_mdd, devise, ean13, popularite_externe"
            ") VALUES"
        )
        vals: list[str] = []
        for r in batch:
            cepages_json = json.dumps(r["cepages"], ensure_ascii=False)
            metriques_json = json.dumps(r["metriques"], ensure_ascii=False, separators=(",", ":"))
            vals.append(
                f"  ({sql_str(r['cle_vin'])}, {sql_str(r['nom'])}, {sql_str(r['producteur'])}, "
                f"{sql_str(r['type_vin'])}, {sql_str(r['appellation'])}, {sql_str(r['region'])}, "
                f"{sql_str(r['pays'])}, {sql_str(cepages_json)}::jsonb, {sql_str(metriques_json)}::jsonb, "
                f"{'TRUE' if r['est_mdd'] else 'FALSE'}, {sql_str(r['devise'])}, "
                f"{sql_str(r['ean13'])}, {int(r['popularite_externe'])})"
            )
        lignes.append(",\n".join(vals) + ";")
        lignes.append("")

    lignes.extend([
        "-- 1. Rattache les codes-barres EAN-13 sur les vins déjà présents sans écraser prix ni vecteurs.",
        "UPDATE public.catalogue_rayons_communautaire c",
        "SET ean13 = s.ean13,",
        "    popularite_externe = GREATEST(COALESCE(c.popularite_externe, 0), s.popularite_externe)",
        "FROM _off_import_tmp s",
        "WHERE c.cle_vin = s.cle_vin",
        "  AND c.ean13 IS NULL",
        "  AND NOT EXISTS (",
        "    SELECT 1 FROM public.catalogue_rayons_communautaire x WHERE x.ean13 = s.ean13",
        "  );",
        "",
        "-- 2. Insère les nouvelles références Open Food Facts (zéro collision EAN-13 ni cle_vin).",
        "INSERT INTO public.catalogue_rayons_communautaire (",
        "  cle_vin, nom, producteur, millesime, type_vin, appellation, region, pays,",
        "  cepages, metriques, est_mdd, devise, nb_observations, ean13,",
        "  source_catalogue, popularite_externe, vu_premiere_fois, vu_derniere_fois",
        ")",
        "SELECT",
        "  s.cle_vin,",
        "  s.nom,",
        "  s.producteur,",
        "  NULL,",
        "  s.type_vin,",
        "  s.appellation,",
        "  s.region,",
        "  s.pays,",
        "  s.cepages,",
        "  s.metriques,",
        "  s.est_mdd,",
        "  s.devise,",
        "  1,",
        "  s.ean13,",
        "  'openfoodfacts',",
        "  s.popularite_externe,",
        "  now(),",
        "  now()",
        "FROM _off_import_tmp s",
        "WHERE public.est_nom_vin_rayon_fiable(s.nom, s.producteur)",
        "  AND NOT EXISTS (",
        "    SELECT 1 FROM public.catalogue_rayons_communautaire x WHERE x.ean13 = s.ean13",
        "  )",
        "ON CONFLICT (cle_vin) DO NOTHING;",
        "",
    ])
    return "\n".join(lignes)


def afficher_rapport(bruts: int, rejets: collections.Counter[str], rows: list[dict[str, Any]]) -> None:
    print(f"\n━━━ Rapport import Open Food Facts ━━━")
    print(f"Produits bruts reçus : {bruts}")
    print("Rejets par raison :")
    for k, v in rejets.most_common():
        print(f"  - {k:<30} : {v}")
    print(f"Total retenu (dédup + cap) : {len(rows)}")

    par_type = collections.Counter(r["type_vin"] for r in rows)
    par_dev = collections.Counter(r["devise"] or "NULL" for r in rows)
    nb_mdd = sum(1 for r in rows if r["est_mdd"])
    nb_app = sum(1 for r in rows if r["appellation"])
    nb_prod = sum(1 for r in rows if r["producteur"])
    print(f"Répartition type_vin : {dict(par_type)}")
    print(f"Répartition devise   : {dict(par_dev)}")
    print(f"MDD : {nb_mdd} | Avec producteur : {nb_prod} | Avec appellation : {nb_app}")

    print("\n── Top 20 vins retenus ──")
    for r in rows[:20]:
        print(f"  {r['ean13']} | {r['type_vin']:<9} | {r['devise'] or '---':<3} | scans={r['popularite_externe']:<3} | {r['producteur'] or '—'} — {r['nom']} ({r['appellation'] or 'sans AOC'})")

    if len(rows) > 20:
        rng = random.Random(42)
        ech = rng.sample(rows[20:], min(20, len(rows) - 20))
        print("\n── 20 vins aléatoires (audit anti-bruit) ──")
        for r in ech:
            print(f"  {r['ean13']} | {r['type_vin']:<9} | {r['devise'] or '---':<3} | scans={r['popularite_externe']:<3} | {r['producteur'] or '—'} — {r['nom']} ({r['appellation'] or 'sans AOC'})")


def generer_batch_sql(rows: list[dict[str, Any]], batch_idx: int, total_batches: int) -> str:
    lignes: list[str] = [
        f"-- Lot Open Food Facts (ODbL 1.0) {batch_idx}/{total_batches} — {len(rows)} références (idempotent).",
        "BEGIN;",
        "CREATE TEMP TABLE _off_import_tmp (",
        "  cle_vin TEXT NOT NULL,",
        "  nom TEXT NOT NULL,",
        "  producteur TEXT,",
        "  type_vin TEXT NOT NULL,",
        "  appellation TEXT,",
        "  region TEXT,",
        "  pays TEXT,",
        "  cepages JSONB NOT NULL,",
        "  metriques JSONB NOT NULL,",
        "  est_mdd BOOLEAN NOT NULL,",
        "  devise TEXT,",
        "  ean13 TEXT NOT NULL,",
        "  popularite_externe INTEGER NOT NULL",
        ") ON COMMIT DROP;",
        "",
        "INSERT INTO _off_import_tmp ("
        "cle_vin, nom, producteur, type_vin, appellation, region, pays, "
        "cepages, metriques, est_mdd, devise, ean13, popularite_externe"
        ") VALUES",
    ]
    vals: list[str] = []
    for r in rows:
        cepages_json = json.dumps(r["cepages"], ensure_ascii=False)
        metriques_json = json.dumps(r["metriques"], ensure_ascii=False, separators=(",", ":"))
        vals.append(
            f"  ({sql_str(r['cle_vin'])}, {sql_str(r['nom'])}, {sql_str(r['producteur'])}, "
            f"{sql_str(r['type_vin'])}, {sql_str(r['appellation'])}, {sql_str(r['region'])}, "
            f"{sql_str(r['pays'])}, {sql_str(cepages_json)}::jsonb, {sql_str(metriques_json)}::jsonb, "
            f"{'TRUE' if r['est_mdd'] else 'FALSE'}, {sql_str(r['devise'])}, "
            f"{sql_str(r['ean13'])}, {int(r['popularite_externe'])})"
        )
    lignes.append(",\n".join(vals) + ";")
    lignes.extend([
        "",
        "UPDATE public.catalogue_rayons_communautaire c",
        "SET ean13 = s.ean13,",
        "    popularite_externe = GREATEST(COALESCE(c.popularite_externe, 0), s.popularite_externe)",
        "FROM _off_import_tmp s",
        "WHERE c.cle_vin = s.cle_vin",
        "  AND c.ean13 IS NULL",
        "  AND NOT EXISTS (",
        "    SELECT 1 FROM public.catalogue_rayons_communautaire x WHERE x.ean13 = s.ean13",
        "  );",
        "",
        "INSERT INTO public.catalogue_rayons_communautaire (",
        "  cle_vin, nom, producteur, millesime, type_vin, appellation, region, pays,",
        "  cepages, metriques, est_mdd, devise, nb_observations, ean13,",
        "  source_catalogue, popularite_externe, vu_premiere_fois, vu_derniere_fois",
        ")",
        "SELECT",
        "  s.cle_vin, s.nom, s.producteur, NULL, s.type_vin, s.appellation, s.region, s.pays,",
        "  s.cepages, s.metriques, s.est_mdd, s.devise, 1, s.ean13,",
        "  'openfoodfacts', s.popularite_externe, now(), now()",
        "FROM _off_import_tmp s",
        "WHERE public.est_nom_vin_rayon_fiable(s.nom, s.producteur)",
        "  AND NOT EXISTS (",
        "    SELECT 1 FROM public.catalogue_rayons_communautaire x WHERE x.ean13 = s.ean13",
        "  )",
        "ON CONFLICT (cle_vin) DO NOTHING;",
        "COMMIT;",
        "",
    ])
    return "\n".join(lignes)


def main() -> int:
    parser = argparse.ArgumentParser(description="Import propre de vins FR/UK/EU depuis Open Food Facts (ODbL).")
    parser.add_argument("--output", help="Chemin de la migration SQL unique à écrire.")
    parser.add_argument("--batches-dir", help="Dossier où écrire des lots SQL autonomes batch_001.sql…")
    parser.add_argument("--batch-size", type=int, default=400, help="Nombre de lignes par lot SQL.")
    parser.add_argument("--mode", choices=["standard", "elargi"], default="standard", help="Jeu de requêtes OFF.")
    parser.add_argument("--max-rows", type=int, default=DEFAULT_MAX_ROWS, help="Nombre max de références retenues.")
    parser.add_argument("--report", action="store_true", help="Afficher le rapport d'audit détaillé.")
    args = parser.parse_args()

    if not args.output and not args.batches_dir:
        parser.error("Spécifier --output et/ou --batches-dir.")

    queries = QUERIES_ELARGIES if args.mode == "elargi" else QUERIES
    print(f"Collecte Open Food Facts (Search-a-licious, mode={args.mode})...", flush=True)
    bruts = collecter_off(queries)

    rejets: collections.Counter[str] = collections.Counter()
    candidats: list[dict[str, Any]] = []
    for hit in bruts:
        row, raison = transformer_produit(hit)
        if row is None:
            rejets[raison] += 1
        else:
            candidats.append(row)

    rows = dedupliquer(candidats, max_rows=args.max_rows)
    if args.report:
        afficher_rapport(len(bruts), rejets, rows)

    if args.output:
        sql = generer_sql(rows)
        out_path = pathlib.Path(args.output)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(sql, encoding="utf-8")
        size_ko = out_path.stat().st_size / 1024
        print(f"\nMigration écrite : {out_path} ({size_ko:.1f} Ko, {len(rows)} lignes)")

    if args.batches_dir:
        bdir = pathlib.Path(args.batches_dir)
        if bdir.exists():
            for old in bdir.glob("batch_*.sql"):
                old.unlink()
        bdir.mkdir(parents=True, exist_ok=True)
        bsz = max(1, args.batch_size)
        nb_batches = (len(rows) + bsz - 1) // bsz
        for idx in range(nb_batches):
            chunk = rows[idx * bsz : (idx + 1) * bsz]
            bpath = bdir / f"batch_{idx + 1:03d}.sql"
            bpath.write_text(generer_batch_sql(chunk, idx + 1, nb_batches), encoding="utf-8")
        total_ko = sum(p.stat().st_size for p in bdir.glob("batch_*.sql")) / 1024
        print(f"Lots écrits : {nb_batches} fichiers dans {bdir} ({total_ko:.1f} Ko au total, {len(rows)} lignes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
