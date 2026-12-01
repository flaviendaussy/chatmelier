#!/usr/bin/env python3
"""Vérifie les recherches de vins rapportées de Gemini (formats « chatmelier-vins-1 » et « -2 », et
« chatmelier-appellation-1 », voir ~/Documents/Chatmelier/RECHERCHE_VINS_GEMINI.md).

    python3 tool/vins_connus/verifier_recherche.py [--liens] [dossier ou fichiers…]

Par défaut, le dossier ~/Documents/Chatmelier/recherches_vins/. Accepte un JSON nu, un bloc
```json collé tel quel, plusieurs blocs dans un même fichier (une réponse tronquée puis
continuée), un objet ou un tableau d'objets. Rien n'est écrit : le rapport dit, vin par vin, ce
qui est bon, ce qui manque et ce qui cloche.
"""
import json
import re
import sys
from pathlib import Path

DEPOT = Path(__file__).resolve().parents[2]
MODELE = DEPOT / 'app' / 'lib' / 'features' / 'cellar' / 'domain' / 'vins_connus' / 'vins_connus_modele.dart'
DOSSIER = Path.home() / 'Documents' / 'Chatmelier' / 'recherches_vins'

TYPES = {'rouge', 'blanc', 'rosé', 'effervescent', 'liquoreux', 'muté', 'orange'}
CONTENANTS = {'inox', 'béton', 'barrique', 'foudre', 'amphore', 'œuf', 'bouteille', None}
CONFIANCES = {'haute', 'moyenne', 'basse'}


def cepages_de_la_base():
    texte = MODELE.read_text()
    return {n.replace("\\'", "'") for n in re.findall(r"static const \w+ = '((?:[^'\\]|\\.)*)';", texte)}


def deplier(v):
    """Les objets qui portent un « format », où qu'ils soient : un tableau, ou une enveloppe que
    Gemini a ajoutée de lui-même (« domaines_traites_fiches », « appellation_fiche »…)."""
    if isinstance(v, list):
        for x in v:
            yield from deplier(x)
    elif isinstance(v, dict):
        if 'format' in v:
            yield v
            # L'enveloppe officielle (chatmelier-lot-1) porte ses fiches dans « domaines ».
            if v['format'] == 'chatmelier-lot-1':
                yield from deplier(v.get('domaines') or [])
        else:
            for x in v.values():
                if isinstance(x, (dict, list)):
                    yield from deplier(x)


def objets(texte):
    """Les objets JSON d'un fichier : blocs ```json, sinon le texte entier ; les tableaux
    sont dépliés. Un JSON coupé en deux blocs est recollé."""
    blocs = re.findall(r'```(?:json)?\s*(.*?)```', texte, re.S) or [texte]
    sortie, erreurs = [], []
    for essai in (blocs, [''.join(blocs)]):
        sortie, erreurs = [], []
        for b in essai:
            b = b.strip()
            if not b:
                continue
            try:
                v = json.loads(b)
            except json.JSONDecodeError as e:
                erreurs.append(f'JSON illisible ({e.msg}, ligne {e.lineno})')
                continue
            sortie.extend(deplier(v))
        if not erreurs:
            break
    return sortie, erreurs


def accueil(url):
    """Une page d'accueil : rien après le nom de domaine."""
    return re.sub(r'^https?://[^/]+/?', '', (url or '').strip()) == ''


def statuts(urls):
    """Le code HTTP de chaque adresse (0 : injoignable), en parallèle."""
    import urllib.request
    from concurrent.futures import ThreadPoolExecutor

    def un(u):
        try:
            req = urllib.request.Request(u, headers={'User-Agent': 'Mozilla/5.0'})
            with urllib.request.urlopen(req, timeout=12) as r:
                return u, r.status
        except urllib.error.HTTPError as e:
            return u, e.code
        except Exception:
            return u, 0

    with ThreadPoolExecutor(16) as ex:
        return dict(ex.map(un, sorted(urls)))


def verifier_vin(v, connus, alertes):
    nom = v.get('nom') or '?'
    if v.get('type') not in TYPES:
        alertes.append(f'« {nom} » : type « {v.get("type")} » inconnu')
    cepages = v.get('cepages') or []
    if not cepages:
        alertes.append(f'« {nom} » : aucun cépage')
    total, avec_pct = 0.0, 0
    for c in cepages:
        nc = c.get('cepage')
        if nc not in connus:
            alertes.append(f'« {nom} » : cépage « {nc} » absent de la base (nouveau, ou mal écrit ?)')
        if c.get('pct') is not None:
            total += float(c['pct'])
            avec_pct += 1
        elif c.get('pct_min') is not None and c.get('pct_max') is not None:
            total += (float(c['pct_min']) + float(c['pct_max'])) / 2
            avec_pct += 1
    if avec_pct == len(cepages) and cepages and not 95 <= total <= 105:
        alertes.append(f'« {nom} » : les pourcentages font {total:g} %')
    if avec_pct and not v.get('cepages_millesime') and v.get('cepages_portee') != 'vignoble':
        alertes.append(f'« {nom} » : des proportions sans millésime')
    if not v.get('sources'):
        alertes.append(f'« {nom} » : aucune source — à ne pas intégrer')
    elif v.get('confiance') == 'haute' and avec_pct and all(accueil(s) for s in v['sources']):
        alertes.append(f'« {nom} » : confiance haute, mais la seule source est une page d\'accueil')
    if v.get('confiance') not in CONFIANCES:
        alertes.append(f'« {nom} » : confiance « {v.get("confiance")} » inconnue')
    el = v.get('elevage') or {}
    if el.get('contenant') not in CONTENANTS:
        alertes.append(f'« {nom} » : contenant « {el.get("contenant")} » inconnu')
    # Le format 2 (24/10) : les prix, les notes de la critique.
    for p in v.get('prix') or []:
        if not isinstance(p.get('montant'), (int, float)) or p['montant'] <= 0:
            alertes.append(f'« {nom} » : prix sans montant ({p.get("montant")})')
        if not re.fullmatch(r'[A-Z]{3}', str(p.get('devise') or '')):
            alertes.append(f'« {nom} » : devise « {p.get("devise")} » (attendu EUR, GBP, USD…)')
        if not p.get('source'):
            alertes.append(f'« {nom} » : prix sans source')
    for n in v.get('notes_critiques') or []:
        note, sur = n.get('note'), n.get('sur')
        # Une médaille ou un coup de cœur se dit sans chiffre.
        if note is None and sur is None and n.get('mention'):
            pass
        elif not isinstance(note, (int, float)) or not isinstance(sur, (int, float)) or not 0 <= note <= sur:
            alertes.append(f'« {nom} » : note {note} sur {sur} de « {n.get("critique")} » illisible')
        if not n.get('source'):
            alertes.append(f'« {nom} » : note de « {n.get("critique")} » sans source — à ne pas intégrer')
        if not n.get('millesime'):
            alertes.append(f'« {nom} » : note de « {n.get("critique")} » sans millésime')
    return avec_pct > 0


def main():
    liens = '--liens' in sys.argv
    cibles = [Path(a) for a in sys.argv[1:] if a != '--liens'] or [DOSSIER]
    fichiers = [f for c in cibles for f in (sorted(c.glob('*.json')) + sorted(c.glob('*.md')) + sorted(c.glob('*.txt')) if c.is_dir() else [c])
                if not f.name.upper().startswith('CONSIGNES') and f.name != 'PROGRESSION.json'
                and (f.suffix == '.json' or re.search(r'```json|^\s*[\[{]', f.read_text()))]
    if not fichiers:
        print(f'Aucun fichier dans {", ".join(map(str, cibles))}')
        return
    connus = cepages_de_la_base()
    bilan = {'domaines': 0, 'appellations': 0, 'vins': 0, 'avec_proportions': 0, 'alertes': 0}
    codes = {}
    if liens:
        # Une adresse inventée trahit une réponse de mémoire : le 23/10, les quatre pages des
        # rouges de Tempier citées par Gemini n'existaient pas.
        urls = set()
        for f in fichiers:
            for o in objets(f.read_text())[0]:
                urls.update(s for v in (o.get('vins') or []) for s in (v.get('sources') or []))
        codes = statuts(urls)
        # 403 et 429 : le site refuse les robots ou les rafales, la page existe sans doute.
        mortes = [u for u, c in codes.items() if c not in (200, 403, 429)]
        print(f'Adresses citées : {len(codes)}, dont {len(mortes)} introuvables')
    for f in fichiers:
        print(f'\n━━ {f.name}')
        trouves, erreurs = objets(f.read_text())
        for e in erreurs:
            print(f'  ✗ {e}')
        for o in trouves:
            alertes = []
            fmt = o.get('format')
            if fmt in ('chatmelier-vins-1', 'chatmelier-vins-2'):
                d = o.get('domaine') or {}
                vins = o.get('vins') or []
                bilan['domaines'] += 1
                bilan['vins'] += len(vins)
                proportions = sum(verifier_vin(v, connus, alertes) for v in vins)
                for v in vins:
                    for s in v.get('sources') or []:
                        if codes.get(s, 200) not in (200, 403, 429):
                            alertes.append(f'« {v.get("nom")} » : source introuvable ({codes[s] or "injoignable"}) {s}')
                bilan['avec_proportions'] += proportions
                for di in d.get('distinctions') or []:
                    if not di.get('source'):
                        alertes.append(f'distinction « {di.get("guide")} » sans source')
                    if not di.get('edition'):
                        alertes.append(f'distinction « {di.get("guide")} » sans édition (année)')
                if fmt == 'chatmelier-vins-2' and not d.get('description'):
                    alertes.append('domaine sans description')
                if not d.get('sources'):
                    alertes.append('domaine sans source')
                print(f'  {d.get("nom", "?")} ({d.get("appellation_principale", "?")}) : '
                      f'{len(vins)} vins, {proportions} avec proportions')
            elif fmt == 'chatmelier-appellation-1':
                bilan['appellations'] += 1
                for couleur, liste in (o.get('encepagement_typique') or {}).items():
                    for c in liste:
                        if c.get('cepage') not in connus:
                            alertes.append(f'{couleur} : cépage « {c.get("cepage")} » absent de la base')
                if not o.get('sources'):
                    alertes.append('appellation sans source')
                print(f'  Appellation {o.get("appellation", "?")} : {len(o.get("domaines") or [])} domaines')
            elif fmt == 'chatmelier-lot-1':
                pr = o.get('progression') or {}
                print(f'  Progression {pr.get("appellation", "?")} : {len(pr.get("domaines_faits") or [])} faits, '
                      f'{len(pr.get("domaines_restants") or [])} restants ; {len(o.get("domaines") or [])} fiches dans cette réponse')
                if not o.get('domaines'):
                    alertes.append('enveloppe sans fiche de domaine')
            else:
                alertes.append(f'format « {fmt} » inconnu')
            for a in alertes:
                print(f'    ⚠ {a}')
            bilan['alertes'] += len(alertes)
    print(f'\nBilan : {bilan["domaines"]} domaines, {bilan["appellations"]} appellations, '
          f'{bilan["vins"]} vins dont {bilan["avec_proportions"]} avec proportions ; {bilan["alertes"]} alertes.')


if __name__ == '__main__':
    main()
