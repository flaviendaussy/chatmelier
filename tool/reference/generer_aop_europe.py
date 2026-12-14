#!/usr/bin/env python3
"""Génère `app/lib/features/cellar/domain/wine_world/aop_europe.g.dart` depuis le jeu
ouvert Candiago et al. (2022, Scientific Data, CC0) + transcriptions latines eAmbrosia (CC BY 4.0).

Usage :
    python3 tool/reference/generer_aop_europe.py

Sources (licences vérifiées le 14/12/2026) :
  - Candiago S., Tscholl S., Bassani L., Fraga H., Egarter Vigl L. (2022),
    « A geospatial inventory of regulatory information for wine protected designations of origin in Europe »,
    Scientific Data 9, 394 (doi:10.1038/s41597-022-01513-0), Figshare collection 10.6084/m9.figshare.c.5877659 — CC0.
  - Commission européenne (DG AGRI), registre eAmbrosia (transcriptions latines BG/GR/CY) — CC BY 4.0.
"""
from __future__ import annotations

import csv
import json
import re
import unicodedata
import urllib.request
from pathlib import Path

DEPOT = Path(__file__).resolve().parents[2]
CACHE = Path.home() / '.cache' / 'chatmelier' / 'candiago'
TRANS_PATH = DEPOT / 'tool' / 'reference' / 'transcriptions_eambrosia.json'
OUT_DART = DEPOT / 'app' / 'lib' / 'features' / 'cellar' / 'domain' / 'wine_world' / 'aop_europe.g.dart'

FIGSHARE_URLS = {
    'PDO_EU_id.csv': 'https://ndownloader.figshare.com/files/35191360',
    'PDO_EU_cat.csv': 'https://ndownloader.figshare.com/files/35191345',
}

PAYS_FR = {
    'AT': 'Autriche',
    'BE': 'Belgique',
    'BG': 'Bulgarie',
    'CY': 'Chypre',
    'CZ': 'République tchèque',
    'DE': 'Allemagne',
    'DK': 'Danemark',
    'ES': 'Espagne',
    'FR': 'France',
    'GB': 'Angleterre',
    'GR': 'Grèce',
    'HR': 'Croatie',
    'HU': 'Hongrie',
    'IT': 'Italie',
    'LU': 'Luxembourg',
    'MT': 'Malte',
    'NL': 'Pays-Bas',
    'PT': 'Portugal',
    'RO': 'Roumanie',
    'SI': 'Slovénie',
    'SK': 'Slovaquie',
}

# Bitmask des catégories officielles UE (aligné avec `AopEuropeenne` dans aop_europe.dart)
CAT_STILL = 1
CAT_SPARKLING = 2
CAT_SWEET = 4
CAT_FORTIFIED = 8

# Normalisation œnologique des noms OIV vers le vocabulaire canonique de Chatmelier.
SYNONYMES_CEPAGES = {
    'pinot nero': 'Pinot Noir',
    'blauer burgunder': 'Pinot Noir',
    'blauer spatburgunder': 'Pinot Noir',
    'spatburgunder': 'Pinot Noir',
    'burgund mare': 'Pinot Noir',
    'pinot bianco': 'Pinot Blanc',
    'weisser burgunder': 'Pinot Blanc',
    'weissburgunder': 'Pinot Blanc',
    'pinot grigio': 'Pinot Gris',
    'grauburgunder': 'Pinot Gris',
    'rulander': 'Pinot Gris',
    'sauvignon': 'Sauvignon Blanc',
    'chenin': 'Chenin Blanc',
    'melon': 'Melon de Bourgogne',
    'fer': 'Fer Servadou',
    'cinsaut': 'Cinsault',
    'cot': 'Malbec',
    'negro amaro': 'Negroamaro',
    'uva di troia': 'Nero di Troia',
    'garnacha tinta': 'Grenache',
    'grenache noir': 'Grenache',
    'lledoner pelut': 'Grenache',
    'grenache blanc': 'Grenache Blanc',
    'garnacha blanca': 'Grenache Blanc',
    'monastrell': 'Mourvèdre',
    'gamza': 'Kadarka',
    'olasz rizling': 'Welschriesling',
    'riesling italico': 'Welschriesling',
    'riesling renano': 'Riesling',
    'weisser riesling': 'Riesling',
    'traminer aromatico': 'Gewurztraminer',
    'gewrztraminer': 'Gewurztraminer',
    'moschato aspro': 'Muscat',
    'moschato alexandreias': 'Muscat',
    'muscat a petits grains blancs': 'Muscat',
    'moscatel de grano menudo': 'Muscat',
    'tamyanka': 'Muscat',
    'tamaioasa romaneasca': 'Muscat',
    'merenzao': 'Trousseau',
    'lemberger': 'Blaufränkisch',
    'kekfrankos': 'Blaufränkisch',
    'cabernet-sauvignon': 'Cabernet Sauvignon',
    'cabernet-franc': 'Cabernet Franc',
    'mueller thurgau': 'Müller-Thurgau',
    'muller-thurgau': 'Müller-Thurgau',
    'tocai friulano': 'Friulano',
    'verdicchio bianco': 'Verdicchio',
    'trebbiano toscano': 'Trebbiano',
    'refosco dal peduncolo rosso': 'Refosco',
    'plavac mali crni': 'Plavac Mali',
    'coda di volpe bianca': 'Coda di Volpe',
    'malvasia bianca di candia': 'Malvasia',
    'malvasia bianca lunga': 'Malvasia',
    'malvasia istriana': 'Malvasia',
    'moscato bianco': 'Muscat',
    'moscato giallo': 'Muscat',
    'semillon': 'Sémillon',
    'aligote': 'Aligoté',
    'mourvedre': 'Mourvèdre',
    'carinena': 'Carignan',
    'mazuelo': 'Carignan',
    'tinta roriz': 'Tempranillo',
    'aragonez': 'Tempranillo',
    'tinto fino': 'Tempranillo',
    'ull de llebre': 'Tempranillo',
    'cencibel': 'Tempranillo',
    'alvarinho': 'Albariño',
    'rolle': 'Vermentino',
    'macabeo': 'Macabeu',
    'viura': 'Macabeu',
    'spanna': 'Nebbiolo',
    'chiavennasca': 'Nebbiolo',
    'brunello': 'Sangiovese',
    'prugnolo gentile': 'Sangiovese',
    'morellino': 'Sangiovese',
    'cannonau': 'Grenache',
    'verduzzo friulano': 'Verduzzo',
    'pignoletto': 'Pignoletto',
    'grechetto gentile': 'Pignoletto',
    'babeasaca neagra': 'Băbească Neagră',
}


def sans_accents(s: str) -> str:
    s = s.replace('ß', 'ss').replace('ẞ', 'SS').replace('ø', 'o').replace('Ø', 'O').replace('ł', 'l').replace('Ł', 'L')
    return unicodedata.normalize('NFKD', s).encode('ascii', 'ignore').decode('ascii').lower().strip()


def nettoyer_nom_cepage(brut: str) -> str:
    s = re.sub(r'\s+', ' ', brut).strip()
    cle = sans_accents(s)
    if cle in SYNONYMES_CEPAGES:
        return SYNONYMES_CEPAGES[cle]
    # Normalise « De / Di / Du / À » en minuscules au milieu des noms OIV Title Case
    s = re.sub(r'\b(De|Di|Du|Des|Dal|Della|Delle|Del|La|Le|À)\b', lambda m: m.group(1).lower(), s)
    if s and s[0].islower():
        s = s[0].upper() + s[1:]
    return s


def assurer_fichiers() -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    for nom, url in FIGSHARE_URLS.items():
        dest = CACHE / nom
        if not dest.exists():
            print(f'Téléchargement {nom} depuis Figshare (CC0)...')
            urllib.request.urlretrieve(url, dest)


def categories_bitmask(cats: set[str]) -> int:
    mask = 0
    for c in cats:
        cl = c.lower()
        if 'liqueur' in cl or 'liquer' in cl:
            mask |= CAT_FORTIFIED
        elif 'raisined' in cl or 'overripe' in cl:
            mask |= CAT_SWEET
        elif 'sparkling' in cl:
            mask |= CAT_SPARKLING
        elif 'wine' in cl or 'must' in cl:
            mask |= CAT_STILL
    return mask or CAT_STILL


def echapper_dart(s: str) -> str:
    return s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$')


def main() -> None:
    assurer_fichiers()
    trans = json.loads(TRANS_PATH.read_text(encoding='utf-8')) if TRANS_PATH.exists() else {}

    with open(CACHE / 'PDO_EU_cat.csv', encoding='utf-8-sig') as f:
        cat_rows = list(csv.DictReader(f))

    by_pdo: dict[str, list[dict[str, str]]] = {}
    for r in cat_rows:
        by_pdo.setdefault(r['PDOid'], []).append(r)

    entrees = []
    avec_cepages_rouge = 0
    avec_cepages_blanc = 0

    for pid in sorted(by_pdo):
        rows = by_pdo[pid]
        r0 = rows[0]
        pays = PAYS_FR.get(r0['Country'], r0['Country'])

        # Noms officiels (séparés par `/` dans Candiago) + transcriptions latines eAmbrosia (BG/GR/CY)
        bruts = [p.strip() for p in r0['PDOnam'].split('/') if p.strip()]
        t_info = trans.get(pid, {})
        latins = [p.strip() for p in (t_info.get('transcriptions') or []) if p and p.strip()]
        eamb_names = [p.strip() for p in (t_info.get('names') or []) if p and p.strip()]

        # Choisir un nom principal lisible en alphabet latin s'il existe
        candidats_noms: list[str] = []
        for n in latins + bruts + eamb_names:
            if n not in candidats_noms:
                candidats_noms.append(n)

        # Mettre en tête le premier nom qui a des lettres latines (sinon le premier nom officiel)
        nom_principal = next((n for n in candidats_noms if re.search(r'[A-Za-z]', sans_accents(n))), candidats_noms[0])
        alias = [n for n in candidats_noms if n != nom_principal and re.search(r'[A-Za-z]', sans_accents(n))]

        # Catégories & rendement maximal minimal (le plus strict si plusieurs catégories)
        cats: set[str] = set()
        rendements: list[float] = []
        reds: list[str] = []
        whites: list[str] = []
        seen_r: set[str] = set()
        seen_w: set[str] = set()

        for r in rows:
            for c in (r['Category_of_wine_product'] or '').split('/'):
                if c.strip():
                    cats.add(c.strip())
            y_hl = (r['Maximum_yield_hl'] or '').strip()
            if y_hl and y_hl.lower() != 'na':
                try:
                    val = float(y_hl)
                    if 5.0 <= val <= 250.0:
                        rendements.append(val)
                except ValueError:
                    pass
            for field in ('Varieties_OIV', 'Varieties_Other'):
                for item in (r[field] or '').split('/'):
                    item = item.strip()
                    if not item or item.lower() == 'na':
                        continue
                    parts = item.rsplit(' ', 1)
                    if len(parts) != 2 or parts[1] not in ('N', 'B', 'Rs', 'G', 'Rg', 'R'):
                        continue
                    gname = nettoyer_nom_cepage(parts[0])
                    col = parts[1]
                    cle = sans_accents(gname)
                    if col in ('N', 'Rg', 'R'):
                        if cle not in seen_r:
                            seen_r.add(cle)
                            reds.append(gname)
                    elif col in ('B', 'G', 'Rs'):
                        if cle not in seen_w:
                            seen_w.add(cle)
                            whites.append(gname)

        # On ne garde les cépages d'une couleur que si l'AOP est focalisée (1 à 5 cépages) :
        # au-delà, Candiago liste par ordre alphabétique des dizaines de variétés accessoires.
        ceps_r = reds if 1 <= len(reds) <= 5 else []
        ceps_w = whites if 1 <= len(whites) <= 5 else []
        if ceps_r:
            avec_cepages_rouge += 1
        if ceps_w:
            avec_cepages_blanc += 1

        rendement_hl = round(min(rendements)) if rendements else None
        entrees.append((pid, nom_principal, alias, pays, categories_bitmask(cats), rendement_hl, ceps_r, ceps_w))

    lignes = [
        '// GÉNÉRÉ par tool/reference/generer_aop_europe.py — ne pas modifier à la main.',
        '//',
        '// Inventaire réglementaire des 1 177 AOP viticoles européennes (EU PDO) :',
        '//   · Candiago S., Tscholl S., Bassani L., Fraga H. & Egarter Vigl L. (2022),',
        '//     « A geospatial inventory of regulatory information for wine protected designations',
        '//     of origin in Europe », Scientific Data 9, 394 (doi:10.1038/s41597-022-01513-0),',
        '//     Figshare 10.6084/m9.figshare.c.5877659 — licence CC0 1.0 (domaine public).',
        '//   · Commission européenne (DG AGRI), registre eAmbrosia (transcriptions latines',
        '//     BG/GR/CY) — licence CC BY 4.0.',
        '//',
        '// En Dart pur (sans Flutter) : compilé aussi dans `ancre_du_vin.js` pour le serveur.',
        "import 'aop_europe.dart';",
        '',
        'const List<AopEuropeenne> aopEuropeennesDonnees = [',
    ]

    for pid, nom, alias, pays, cat_mask, rend, ceps_r, ceps_w in entrees:
        args = [f"'{echapper_dart(pid)}'", f"'{echapper_dart(nom)}'", f"'{echapper_dart(pays)}'"]
        if alias:
            al = ', '.join(f"'{echapper_dart(a)}'" for a in alias)
            args.append(f'alias: [{al}]')
        if cat_mask != CAT_STILL:
            args.append(f'categories: {cat_mask}')
        if rend is not None:
            args.append(f'rendementMaxHl: {rend}')
        if ceps_r:
            cr = ', '.join(f"'{echapper_dart(g)}'" for g in ceps_r)
            args.append(f'cepagesRouge: [{cr}]')
        if ceps_w:
            cw = ', '.join(f"'{echapper_dart(g)}'" for g in ceps_w)
            args.append(f'cepagesBlanc: [{cw}]')
        lignes.append(f"  AopEuropeenne({', '.join(args)}),")

    lignes.append('];')
    lignes.append('')

    OUT_DART.write_text('\n'.join(lignes), encoding='utf-8')
    size_kb = OUT_DART.stat().st_size // 1024
    print(f'Écrit {OUT_DART.relative_to(DEPOT)} : {len(entrees)} AOP UE, {size_kb} Ko '
          f'(cépages focalisés : {avec_cepages_rouge} rouges, {avec_cepages_blanc} blancs)')


if __name__ == '__main__':
    main()
