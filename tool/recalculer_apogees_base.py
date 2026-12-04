#!/usr/bin/env python3
"""Réévalue l'apogée de tous les vins millésimés de `public.wines` (refonte du 04/12).

Rien n'est écrit sans `--apply`. Trois façons de le lancer, dans cet ordre :

    python3 tool/recalculer_apogees_base.py --estimer            # compte, classe, chiffre : aucun appel à l'IA
    python3 tool/recalculer_apogees_base.py                      # à blanc (défaut) : appelle le nouveau pipeline,
                                                                 # écrit le rapport ancien → nouveau et le plan
    python3 tool/recalculer_apogees_base.py --apply --depuis PLAN.json   # écrit exactement le plan relu

`--apply` sans `--depuis` rappelle le pipeline et écrit aussitôt : à éviter, on valide d'abord le rapport.

Ce qu'il fait
  * lit tous les vins millésimés, sauf les spiritueux, liqueurs et mutés oxydatifs, et sauf ceux dont la
    personne a écrit l'apogée (`user_overrides`, colonne ou `external_links`) — jamais touchés ;
  * les regroupe par vin unique (producteur, nom, cuvée, millésime, type) : un appel par vin ;
  * « vin à enjeu » (cinq ans d'âge, 25 € connus, grand terroir, domaine de garde) → tâche `verifier_apogee`
    (recherche Google sur les sources œnologiques) ; sinon `enrichir_fiche` (sommelier, température 0,15) ;
  * valide chaque fenêtre (années réelles, rien avant la vendange, rangée, vie physique) ;
  * à blanc : rapport Markdown + CSV + plan JSON hors du dépôt (il contient des données de production) ;
  * avec `--apply` : met à jour TOUTES les lignes du groupe (doublons `decrite_par_serveur` vrai et faux) :
    les quatre années, les cépages et l'élevage s'ils manquent, et dans `external_links` (fusionné, jamais
    remplacé) `apogee_source`, `apogee_confidence`, `apogee_note`, `apogee_sources`, `apogee_calculee_le`.

Accès (variables d'environnement, jamais affichées)
  SUPABASE_URL                 l'adresse du projet
  SUPABASE_SERVICE_ROLE_KEY    la clé du service : lecture, appel de `taches-ia` sans quota, écriture
  (pour `--estimer` seul, SUPABASE_ANON_KEY suffit : le catalogue se lit publiquement)

Les règles sont celles de l'app (`app/lib/features/cellar/domain/apogee.dart`) et du bloc serveur
(`tool/fonctions/bloc_apogee.ts`) ; `--essais` les vérifie sur des cas connus.
"""
import argparse
import csv
import datetime as dt
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.request
from pathlib import Path

ANNEE = dt.date.today().year
CHAMPS = ['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end']
COLONNES = ('id,name,producer,cuvee_parcel,vintage,wine_type,country,region,sub_region,appellation,classification,'
            'alcohol_pct,grapes,ideal_drinking_start,ideal_drinking_end,peak_drinking_start,peak_drinking_end,'
            'external_links,user_overrides,elevage_type,elevage_months,estimated_market_value,decrite_par_serveur')

# Prix indicatifs (à ajuster) : Gemini Flash, en dollars par million de jetons ; une requête de recherche au-delà
# des 5 000 offertes par mois.
PRIX_ENTREE = 0.30
PRIX_SORTIE = 2.50
PRIX_REQUETE = 0.014
JETONS_TYPIQUES = {'enrichir_fiche': (900, 900), 'verifier_apogee': (1500, 1400)}

# ─── Les règles, comme dans l'app et le bloc serveur ─────────────────────────────────────────────────────

SPIRITUEUX = {'spirit', 'spiritueux', 'liqueur', 'whisky', 'whiskey', 'bourbon', 'scotch', 'gin', 'rum', 'rhum', 'vodka',
              'tequila', 'mezcal', 'cognac', 'armagnac', 'calvados', 'grappa', 'eau-de-vie', 'eau de vie', 'pisco',
              'brandy', 'aperitif', 'bitter'}
OXYDATIF = re.compile(r"\b(tawny|colheita|madere|madeira|sercial|verdelho|bual|boal|malmsey|sherry|xeres|jerez|fino|"
                      r"manzanilla|amontillado|oloroso|palo cortado|pedro ximenez|marsala|rancio|hors d'age|ambre|tuile|"
                      r"vermouth|vermut|pineau des charentes|floc de gascogne|macvin|ratafia|\d{2} (ans|year|years|anos|anni)( old)?)\b")
VIN_DE_PAYS = re.compile(r'\b(igp|igt|vdp|vin de pays|vin de france|vdf|vino de la tierra|landwein|vin de table|table wine|vino da tavola)\b')
GRAND_TERROIR = re.compile(r'\b(cru classe|grand cru|1er cru|premier cru|premier grand cru|barolo|barbaresco|brunello|hermitage|'
                           r'cote rotie|cote-rotie|cornas|chateauneuf du pape|chateauneuf-du-pape|sauternes|barsac|tokaj|tokaji|'
                           r'trockenbeerenauslese|beerenauslese|vintage port|gran reserva|champagne)\b')
ICONES = re.compile(r'\b(musar|petrus|latour|lafite|mouton rothschild|haut brion|haut-brion|cheval blanc|ausone|yquem|'
                    r'romanee conti|romanee-conti|vega sicilia|pingus|sassicaia|masseto|monfortino|penfolds grange|hill of grace|'
                    r'opus one|screaming eagle|krug|dom perignon|tondonia|rayas|chave|egon muller|scharzhofberger)\b')


def sans_accents(t):
    return ''.join(c for c in unicodedata.normalize('NFD', str(t or '')) if unicodedata.category(c) != 'Mn').lower()


def texte_du_vin(v):
    return sans_accents(' '.join(str(v.get(k) or '') for k in
                                 ('name', 'producer', 'cuvee_parcel', 'appellation', 'classification', 'region', 'sub_region', 'wine_type')))


def couleur(type_):
    t = sans_accents(type_)
    if re.search(r'fortifi|mute|vdn', t):
        return 'fortified'
    if re.search(r'moelleux|liquoreux|sweet|dessert', t):
        return 'sweet'
    if re.search(r'bulle|sparkl|effervesc', t):
        return 'sparkling'
    if 'orange' in t:
        return 'orange'
    if 'ros' in t:
        return 'rose'
    if 'blanc' in t or 'white' in t:
        return 'white'
    return 'red'


def millesime(v):
    m = v.get('vintage')
    return m if isinstance(m, int) and m >= 1900 else None


def sans_fenetre(v):
    if millesime(v) is None:
        return True
    t = sans_accents(v.get('wine_type')).strip()
    if t in SPIRITUEUX:
        return True
    return couleur(t) in ('fortified', 'sweet') and bool(OXYDATIF.search(texte_du_vin(v)))


def max_physique(v):
    c = couleur(v.get('wine_type'))
    texte = sans_accents(f"{v.get('appellation') or ''} {v.get('classification') or ''}")
    boise = v.get('elevage_type') in ('barrique', 'foudre')
    if c == 'rose':
        return 25 if boise else 10
    if c == 'white':
        return 15 if VIN_DE_PAYS.search(texte) else 60
    return {'sparkling': 35, 'orange': 30, 'sweet': 100, 'fortified': 100}.get(c, 75)


def annee_de(x):
    try:
        return int(x)
    except (TypeError, ValueError):
        return None


def valider_fenetre(v, r):
    """Les quatre années de [r] pour le vin [v], rangées, ou None si elles ne tiennent pas."""
    if sans_fenetre(v):
        return None
    m = millesime(v)
    debut, fin = annee_de(r.get('ideal_drinking_start')), annee_de(r.get('ideal_drinking_end'))
    p1, p2 = annee_de(r.get('peak_drinking_start')), annee_de(r.get('peak_drinking_end'))
    if debut is None or fin is None:
        return None
    if any(a is not None and a < 1900 for a in (debut, fin, p1, p2)):
        return None
    if debut < m or fin < debut or fin - m < 1 or fin - m > max_physique(v):
        return None
    if (p1 is not None and p1 < m) or (p2 is not None and p2 < m):
        return None
    duree = fin - debut
    arrondi = lambda x: int(x + 0.5)  # comme Dart et JavaScript, pas l'arrondi bancaire de Python  # noqa: E731
    pic1 = min(max(p1 if p1 is not None else debut + arrondi(duree * 0.35), debut), fin)
    pic2 = min(max(p2 if p2 is not None else debut + arrondi(duree * 0.65), pic1), fin)
    return {'ideal_drinking_start': debut, 'ideal_drinking_end': fin, 'peak_drinking_start': pic1, 'peak_drinking_end': pic2}


def est_un_vin_a_enjeu(v, prix=None, annee=ANNEE):
    m = millesime(v)
    if m is None or sans_fenetre(v):
        return False
    texte = texte_du_vin(v)
    c = couleur(v.get('wine_type'))
    if c == 'rose' or VIN_DE_PAYS.search(texte):
        return False
    if annee - m >= 5:
        return True
    valeur = prix if prix is not None else v.get('estimated_market_value')
    if valeur is not None and float(valeur) >= 25:
        return True
    if GRAND_TERROIR.search(texte) or ICONES.search(texte):
        return True
    if c == 'red' and re.search(r'\bbandol\b', texte):
        return True
    return bool(re.search(r'\bribera del duero\b', texte) and re.search(r'\breserva\b', texte))


def apogee_saisie(v):
    champs = []
    for brut in (v.get('user_overrides'), (v.get('external_links') or {}).get('user_overrides')):
        if isinstance(brut, list):
            champs += [str(x) for x in brut]
    return any(c in CHAMPS for c in champs)


def metadonnees(r, source):
    m = {'apogee_source': source, 'apogee_calculee_le': dt.date.today().isoformat()}
    if r.get('apogee_confidence') in ('haute', 'moyenne', 'faible'):
        m['apogee_confidence'] = r['apogee_confidence']
    note = r.get('apogee_note')
    if isinstance(note, str) and note.strip():
        m['apogee_note'] = note.strip()[:240]
    sources = r.get('apogee_sources') or r.get('sources_verified') or []
    sources = [s for s in sources if isinstance(s, str) and s.strip()][:8]
    if source == 'sources_web' and sources:
        m['apogee_sources'] = sources
    return m


def elevage_lu(x):
    t = sans_accents(x).strip()
    return t if t in ('inox', 'beton', 'barrique', 'foudre', 'amphore', 'oeuf', 'bouteille') else None


# ─── La base et la fonction ──────────────────────────────────────────────────────────────────────────────

def acces(estimer):
    url = (os.environ.get('SUPABASE_URL') or '').rstrip('/')
    cle = os.environ.get('SUPABASE_SERVICE_ROLE_KEY') or (os.environ.get('SUPABASE_ANON_KEY') if estimer else None)
    if not url or not cle:
        raise SystemExit('Il faut SUPABASE_URL et SUPABASE_SERVICE_ROLE_KEY (SUPABASE_ANON_KEY suffit pour --estimer).')
    return url, cle


def requete(methode, url, cle, corps=None, entetes=None, delai=90):
    donnees = None if corps is None else json.dumps(corps).encode()
    r = urllib.request.Request(url, data=donnees, method=methode, headers={
        'apikey': cle, 'Authorization': f'Bearer {cle}', 'Content-Type': 'application/json', **(entetes or {})})
    try:
        with urllib.request.urlopen(r, timeout=delai) as rep:
            texte = rep.read().decode()
            return json.loads(texte) if texte else None
    except urllib.error.HTTPError as e:
        # Le corps de l'erreur, jamais la clé.
        raise RuntimeError(f'{methode} {url.split("?")[0]} → {e.code} {e.read().decode()[:200]}') from None


def lire_les_vins(url, cle):
    vins, debut, pas = [], 0, 1000
    while True:
        lot = requete('GET', f'{url}/rest/v1/wines?select={COLONNES}&vintage=not.is.null&order=id', cle,
                      entetes={'Range-Unit': 'items', 'Range': f'{debut}-{debut + pas - 1}'})
        vins += lot or []
        if not lot or len(lot) < pas:
            return vins
        debut += pas


def cle_du_vin(v):
    return tuple(sans_accents(v.get(k) or '').strip() for k in ('producer', 'name', 'cuvee_parcel')) + (
        millesime(v), couleur(v.get('wine_type')))


def identite(v, prix):
    i = {'nom': v.get('name'), 'producteur': v.get('producer'), 'millesime': millesime(v), 'pays': v.get('country'),
         'region': v.get('region'), 'sous_region': v.get('sub_region'), 'appellation': v.get('appellation'),
         'classification': v.get('classification'), 'type': v.get('wine_type'), 'cuvee': v.get('cuvee_parcel'),
         'annee_en_cours': ANNEE, 'langue': 'fr'}
    if isinstance(v.get('alcohol_pct'), (int, float)):
        i['alcool'] = float(v['alcohol_pct'])
    if prix:
        i['prix_achat'] = float(prix)
    return {k: x for k, x in i.items() if x not in (None, '')}


def appeler(url, cle, tache, v, prix, garder):
    corps = {'tache': tache, **identite(v, prix)}
    if tache == 'enrichir_fiche':
        corps['recherche'] = False
    else:
        corps['garder'] = garder
    for essai in range(3):
        try:
            return requete('POST', f'{url}/functions/v1/taches-ia', cle, corps, delai=120)
        except (RuntimeError, urllib.error.URLError, TimeoutError) as e:
            if essai == 2:
                raise
            print(f'  … nouvel essai ({e})', file=sys.stderr)
            time.sleep(5 * (essai + 1))


def cout(rep, tache):
    total = 0.0
    for c in (rep or {}).get('couts') or []:
        u = c.get('usageMetadata') or {}
        total += (u.get('promptTokenCount') or 0) / 1e6 * PRIX_ENTREE
        total += ((u.get('candidatesTokenCount') or 0) + (u.get('thoughtsTokenCount') or 0)) / 1e6 * PRIX_SORTIE
        total += (c.get('requetes') or 0) * PRIX_REQUETE
    if total == 0:
        e, s = JETONS_TYPIQUES[tache]
        total = e / 1e6 * PRIX_ENTREE + s / 1e6 * PRIX_SORTIE + (PRIX_REQUETE * 2 if tache == 'verifier_apogee' else 0)
    return total


def fenetre_txt(f):
    if not f or f.get('ideal_drinking_start') is None:
        return '—'
    return f"{f['ideal_drinking_start']}–{f['ideal_drinking_end']} (pic {f.get('peak_drinking_start')}–{f.get('peak_drinking_end')})"


# ─── Le programme ────────────────────────────────────────────────────────────────────────────────────────

def groupes_a_traiter(vins):
    gardes = {'saisies': 0, 'sans_fenetre': 0}
    groupes = {}
    for v in vins:
        if apogee_saisie(v):
            gardes['saisies'] += 1
            continue
        if sans_fenetre(v):
            gardes['sans_fenetre'] += 1
            continue
        groupes.setdefault(cle_du_vin(v), []).append(v)
    return groupes, gardes


def representant(lignes):
    """La ligne la plus riche du groupe : celle du serveur d'abord, puis la plus renseignée."""
    return max(lignes, key=lambda v: (v.get('decrite_par_serveur') is True, sum(1 for x in v.values() if x not in (None, '', [], {}))))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--estimer', action='store_true', help='compter et chiffrer, sans appeler l\'IA')
    p.add_argument('--dry-run', action='store_true', help='à blanc (le défaut)')
    p.add_argument('--apply', action='store_true', help='écrire dans public.wines')
    p.add_argument('--depuis', help='un plan JSON écrit par un passage à blanc (avec --apply)')
    p.add_argument('--limite', type=int, default=0, help='ne traiter que les N premiers vins (essai)')
    p.add_argument('--sortie', default=str(Path.home() / 'Documents' / 'Chatmelier' / 'recalcul_apogees'),
                   help='dossier du rapport (hors du dépôt : il contient des données de production)')
    p.add_argument('--essais', action='store_true', help='vérifier les règles sur des cas connus, puis sortir')
    a = p.parse_args()
    if a.essais:
        return essais()
    if a.apply and a.dry_run:
        raise SystemExit('--apply et --dry-run s\'excluent.')

    if a.apply and a.depuis:
        url, cle = acces(False)
        plan = json.loads(Path(a.depuis).read_text())
        return appliquer(url, cle, plan['vins'])

    url, cle = acces(a.estimer)
    vins = lire_les_vins(url, cle)
    groupes, gardes = groupes_a_traiter(vins)
    cles = sorted(groupes, key=lambda k: tuple(str(x) for x in k))
    if a.limite:
        cles = cles[:a.limite]
    taches = {k: ('verifier_apogee' if est_un_vin_a_enjeu(representant(groupes[k])) else 'enrichir_fiche') for k in cles}
    print(f'{len(vins)} vins millésimés lus ; {gardes["saisies"]} à l\'apogée saisie (jamais touchés) ; '
          f'{gardes["sans_fenetre"]} sans apogée (spiritueux, mutés oxydatifs) ; {len(cles)} vins uniques à évaluer : '
          f'{sum(1 for t in taches.values() if t == "verifier_apogee")} vérifiés en ligne, '
          f'{sum(1 for t in taches.values() if t == "enrichir_fiche")} par le sommelier.')
    if a.estimer:
        total = sum(cout(None, t) for t in taches.values())
        print(f'Coût estimé : ~{total:.2f} $ (prix indicatifs en tête du script).')
        return 0

    plan, lignes_rapport, total = [], [], 0.0
    for i, k in enumerate(cles, 1):
        lignes = groupes[k]
        v = representant(lignes)
        tache = taches[k]
        try:
            rep = appeler(url, cle, tache, v, None, garder=False)
        except Exception as e:  # noqa: BLE001 — un vin en échec n'arrête pas le lot
            print(f'[{i}/{len(cles)}] {v.get("name")} {millesime(v)} : échec ({e})', file=sys.stderr)
            continue
        total += cout(rep, tache)
        r = (rep or {}).get('resultat') or {}
        nouvelle = valider_fenetre(v, r)
        source = 'sources_web' if tache == 'verifier_apogee' and rep.get('recherche') is True else 'ia_sommelier'
        meta = metadonnees({**r, 'apogee_sources': [s.get('url') for s in rep.get('sources') or [] if isinstance(s, dict)]}, source)
        ancienne = {c: v.get(c) for c in CHAMPS}
        plan.append({
            'ids': [x['id'] for x in lignes], 'nom': v.get('name'), 'producteur': v.get('producer'), 'millesime': millesime(v),
            'tache': tache, 'ancienne': ancienne, 'nouvelle': nouvelle, 'meta': meta,
            'grapes': r.get('grapes') if isinstance(r.get('grapes'), list) else None,
            'elevage_type': elevage_lu(r.get('elevage_type')),
            'elevage_months': r.get('elevage_months') if isinstance(r.get('elevage_months'), int) else None,
        })
        lignes_rapport.append([v.get('producer') or '', v.get('name') or '', v.get('cuvee_parcel') or '', millesime(v),
                               v.get('wine_type') or '', len(lignes), tache, fenetre_txt(ancienne), fenetre_txt(nouvelle),
                               source if nouvelle else 'rejetée', meta.get('apogee_confidence', ''), meta.get('apogee_note', '')])
        print(f'[{i}/{len(cles)}] {v.get("name")} {millesime(v)} : {fenetre_txt(ancienne)} → {fenetre_txt(nouvelle)}')

    dossier = Path(a.sortie).expanduser()
    dossier.mkdir(parents=True, exist_ok=True)
    horodatage = dt.datetime.now().strftime('%Y%m%d_%H%M')
    (dossier / f'plan_{horodatage}.json').write_text(json.dumps({'cree_le': horodatage, 'vins': plan}, ensure_ascii=False, indent=1))
    with open(dossier / f'rapport_{horodatage}.csv', 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['producteur', 'nom', 'cuvee', 'millesime', 'type', 'lignes', 'tache', 'ancienne', 'nouvelle', 'source', 'confiance', 'note'])
        w.writerows(lignes_rapport)
    changees = sum(1 for x in plan if x['nouvelle'] and any(x['nouvelle'][c] != x['ancienne'][c] for c in CHAMPS))
    md = [f'# Recalcul des apogées — {horodatage} (à blanc)', '',
          f'- {len(plan)} vins évalués, {changees} fenêtres changées, {sum(1 for x in plan if not x["nouvelle"])} rejetées ;',
          f'- coût mesuré : ~{total:.2f} $ ;', f'- pour écrire : `python3 tool/recalculer_apogees_base.py --apply --depuis {dossier / f"plan_{horodatage}.json"}`', '',
          '| Vin | Millésime | Tâche | Ancienne | Nouvelle | Confiance | Note |', '|---|---|---|---|---|---|---|']
    md += [f'| {l[0]} {l[1]} {l[2]} | {l[3]} | {l[6]} | {l[7]} | {l[8]} | {l[10]} | {l[11]} |' for l in lignes_rapport]
    (dossier / f'rapport_{horodatage}.md').write_text('\n'.join(md) + '\n')
    print(f'\nRapport : {dossier / f"rapport_{horodatage}.md"}\nPlan    : {dossier / f"plan_{horodatage}.json"}\n'
          f'Coût mesuré : ~{total:.2f} $. Rien n\'a été écrit.')
    if a.apply:
        return appliquer(url, cle, plan)
    return 0


def appliquer(url, cle, plan):
    """Écrit le plan : toutes les lignes de chaque vin, `external_links` fusionné, jamais une apogée saisie."""
    ecrites = 0
    for x in plan:
        if not x.get('nouvelle'):
            continue
        for id_ in x['ids']:
            ligne = requete('GET', f'{url}/rest/v1/wines?select=external_links,user_overrides,grapes,elevage_type,elevage_months&id=eq.{id_}', cle)
            if not ligne:
                continue
            ligne = ligne[0]
            if apogee_saisie(ligne):
                continue  # saisie entre-temps : sacrée
            maj = dict(x['nouvelle'])
            maj['external_links'] = {**(ligne.get('external_links') or {}), **x['meta']}
            if x.get('grapes') and not ligne.get('grapes'):
                maj['grapes'] = x['grapes']
            if x.get('elevage_type') and not ligne.get('elevage_type'):
                maj['elevage_type'] = x['elevage_type']
            if x.get('elevage_months') is not None and ligne.get('elevage_months') is None:
                maj['elevage_months'] = x['elevage_months']
            requete('PATCH', f'{url}/rest/v1/wines?id=eq.{id_}', cle, maj, entetes={'Prefer': 'return=minimal'})
            ecrites += 1
    print(f'{ecrites} lignes de public.wines mises à jour.')
    return 0


def essais():
    """Les règles sur des cas connus (les mêmes que le banc d'essai de l'app)."""
    musar = {'name': 'Château Musar', 'vintage': 2001, 'wine_type': 'red', 'country': 'Liban'}
    assert est_un_vin_a_enjeu(musar, annee=2026)
    assert est_un_vin_a_enjeu({'name': 'Barolo', 'vintage': 2022, 'wine_type': 'red', 'appellation': 'Barolo'}, annee=2026)
    assert est_un_vin_a_enjeu({'name': 'Cuvée', 'vintage': 2023, 'wine_type': 'red'}, prix=40, annee=2026)
    assert not est_un_vin_a_enjeu({'name': 'Rosé', 'vintage': 2024, 'wine_type': 'rosé', 'appellation': 'Côtes de Provence'}, prix=12, annee=2026)
    assert not est_un_vin_a_enjeu({'name': 'Glou', 'vintage': 2024, 'wine_type': 'red', 'appellation': 'Vin de France'}, annee=2026)
    assert sans_fenetre({'name': 'Porto Tawny 10 ans', 'vintage': 2014, 'wine_type': 'fortified'})
    assert sans_fenetre({'name': 'Balblair', 'vintage': 2012, 'wine_type': 'whisky'})
    assert sans_fenetre({'name': 'Champagne Brut', 'vintage': None, 'wine_type': 'sparkling'})
    assert not sans_fenetre({'name': "Taylor's Vintage Port", 'vintage': 2017, 'wine_type': 'fortified'})
    assert valider_fenetre(musar, {'ideal_drinking_start': 2009, 'ideal_drinking_end': 2043}) == {
        'ideal_drinking_start': 2009, 'ideal_drinking_end': 2043, 'peak_drinking_start': 2021, 'peak_drinking_end': 2031}
    assert valider_fenetre(musar, {'ideal_drinking_start': 4, 'ideal_drinking_end': 8}) is None
    assert valider_fenetre(musar, {'ideal_drinking_start': 1999, 'ideal_drinking_end': 2010}) is None
    rose = {'name': 'Rosé', 'vintage': 2023, 'wine_type': 'rosé'}
    assert valider_fenetre(rose, {'ideal_drinking_start': 2024, 'ideal_drinking_end': 2040}) is None
    assert valider_fenetre({'name': 'X', 'vintage': 2018, 'wine_type': 'red'},
                           {'ideal_drinking_start': 2020, 'ideal_drinking_end': 2030, 'peak_drinking_start': 2035, 'peak_drinking_end': 2025}) == {
        'ideal_drinking_start': 2020, 'ideal_drinking_end': 2030, 'peak_drinking_start': 2030, 'peak_drinking_end': 2030}
    assert apogee_saisie({'external_links': {'user_overrides': ['ideal_drinking_end']}})
    assert apogee_saisie({'user_overrides': ['peak_drinking_start']})
    assert not apogee_saisie({'user_overrides': ['name']})
    assert cle_du_vin({'producer': 'Château Musar', 'name': 'Rouge', 'vintage': 2001, 'wine_type': 'red'}) == \
        cle_du_vin({'producer': 'CHATEAU MUSAR ', 'name': 'rouge', 'vintage': 2001, 'wine_type': 'Rouge'})
    m = metadonnees({'apogee_confidence': 'haute', 'apogee_note': 'Garde du domaine.', 'sources_verified': ['https://a']}, 'sources_web')
    assert m['apogee_source'] == 'sources_web' and m['apogee_sources'] == ['https://a'] and m['apogee_confidence'] == 'haute'
    print('règles de l\'apogée : conformes')
    return 0


if __name__ == '__main__':
    sys.exit(main())
