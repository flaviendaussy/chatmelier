#!/usr/bin/env python3
"""La liste des domaines déjà traités par Gemini, tirée des réponses rangées dans
~/Documents/Chatmelier/recherches_vins/ (voir RECHERCHE_VINS_GEMINI.md).

    python3 tool/vins_connus/domaines_traites.py

Écrit DOMAINES_TRAITES.txt dans le même dossier : les domaines par appellation (un domaine
traité deux fois n'apparaît qu'une fois, ses vins réunis), les noms voisins à
vérifier, ceux d'une liste de référence pas encore traités (fichiers REFERENCE_<appellation>.txt,
un nom par ligne), et ceux à redemander parce que leurs proportions ne citent qu'une page
d'accueil.
"""
import json
import re
import unicodedata
from datetime import date
from pathlib import Path

DOSSIER = Path.home() / 'Documents' / 'Chatmelier' / 'recherches_vins'
# « cave » et « vignoble » comptent : les Caves d'Azur (coopérative de Sanary) ne sont pas le
# Château d'Azur.
MOTS_VIDES = {'domaine', 'domaines', 'chateau', 'de', 'la', 'le', 'les', 'du', 'des', 'd', 'l', 'et',
              'st', 'saint', 'sainte', 'ste', 'ott'}


def sans_accents(s):
    s = unicodedata.normalize('NFD', s.lower())
    return ''.join(c for c in s if not unicodedata.combining(c)).replace('’', "'")


def mots(s):
    s = re.sub(r"\b[dl]'", ' ', sans_accents(s))
    m = {w for w in re.split(r'[^a-z0-9]+', s) if w and w not in MOTS_VIDES}
    # « dallons » (apostrophe perdue dans une adresse web) vaut « allons ».
    return m | {w[1:] for w in m if w[0] in 'dl' and len(w) > 4}


def voisins(a, b):
    x, y = mots(a), mots(b)
    return bool(x & y) and (x <= y or y <= x)


def cle_de_tri(nom):
    s = sans_accents(nom)
    # Des mots entiers seulement : « Lafran-Veyrolles » garde son « La », « des Baguiers » n'est
    # pas « s Baguiers ».
    prefixe = re.compile(r"^(?:(?:domaines?|chateau|vignobles?|les vignerons|caves?|la|le|les|de|du|des)\s+|[ld]')")
    while True:
        t = prefixe.sub('', s, count=1)
        if t == s:
            return s
        s = t


def accueil(url):
    return re.sub(r'^https?://[^/]+/?', '', (url or '').strip()) == ''


def proportions(v):
    return any(c.get('pct') is not None or c.get('pct_min') is not None for c in (v.get('cepages') or []))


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
    blocs = re.findall(r'```(?:json)?\s*(.*?)```', texte, re.S) or [texte]
    for b in blocs:
        v = json.loads(b)
        yield from deplier(v)


def progressions(v):
    """Les progressions qu'une réponse porte (enveloppe officielle ou maison) : les domaines
    faits et restants qu'elle connaît, y compris ceux qu'elle a découverts en route."""
    if isinstance(v, list):
        for x in v:
            yield from progressions(x)
    elif isinstance(v, dict):
        if isinstance(v.get('progression'), dict):
            yield v['progression']
        for x in v.values():
            if isinstance(x, (dict, list)):
                yield from progressions(x)


def memes_domaines():
    """MEMES_DOMAINES.txt : « nom ≈ nom de référence », un par ligne — une cuvée prise pour un
    domaine, un domaine écrit autrement. Le premier n'est jamais redemandé sous son nom."""
    f = DOSSIER / 'MEMES_DOMAINES.txt'
    if not f.exists():
        return {}
    out = {}
    for l in f.read_text().splitlines():
        if '≈' in l and not l.lstrip().startswith('#'):
            a, b = (x.strip() for x in l.split('≈', 1))
            out[a] = re.sub(r'\s*\(.*\)\s*$', '', b)
    return out


def main():
    # PROGRESSION.json est notre propre sortie, pas une réponse.
    fichiers = sorted((f for f in DOSSIER.glob('*.json') if f.name != 'PROGRESSION.json'), key=lambda p: p.stat().st_mtime)
    doms = {}
    decouverts = {}
    for f in fichiers:
        texte = f.read_text()
        for b in re.findall(r'```(?:json)?\s*(.*?)```', texte, re.S) or [texte]:
            for p in progressions(json.loads(b)):
                app = p.get('appellation') or '?'
                for n in (p.get('domaines_restants') or p.get('targets_restants') or []) + (p.get('domaines_faits') or []):
                    decouverts.setdefault(app, []).append(str(n).strip())
        for o in objets(texte):
            if o.get('format') not in ('chatmelier-vins-1', 'chatmelier-vins-2'):
                continue
            d = o['domaine']
            nom = d['nom'].strip()
            cle = next((k for k in doms if mots(k) == mots(nom)), nom)
            # Un domaine traité deux fois : ses vins réunis, chaque vin dans sa version la plus
            # récente, sauf si elle a perdu les proportions que l'ancienne donnait.
            e = doms.setdefault(cle, {'app': d.get('appellation_principale') or '?', 'noms': set(), 'vins': {},
                                      'format2': False})
            e['noms'].add(nom)
            e['format2'] |= o['format'] == 'chatmelier-vins-2'
            for v in o.get('vins') or []:
                ancien = e['vins'].get(sans_accents(v['nom']))
                if ancien is None or proportions(v) or not proportions(ancien):
                    e['vins'][sans_accents(v['nom'])] = v
    for e in doms.values():
        e['vins'] = list(e['vins'].values())

    total = sum(len(e['vins']) for e in doms.values())
    avec = sum(proportions(v) for e in doms.values() for v in e['vins'])
    L = [f"Domaines déjà traités par Gemini — {len(doms)} domaines, {total} vins ({avec} avec leurs proportions)",
         f"Établi le {date.today().strftime('%d/%m/%Y')} d'après les {len(fichiers)} réponses de recherches_vins/.",
         "Entre parenthèses : vins avec proportions / vins. Un domaine traité deux fois n'apparaît qu'une",
         "fois, ses vins réunis.", ""]
    par_app = {}
    for k in sorted(doms, key=cle_de_tri):
        par_app.setdefault(doms[k]['app'], []).append(k)
    for app in sorted(par_app, key=lambda a: -len(par_app[a])):
        L.append(f"{app.upper()} — {len(par_app[app])} domaines")
        for k in par_app[app]:
            e = doms[k]
            autres = sorted(e['noms'] - {k})
            L.append(f"  - {k} ({sum(proportions(v) for v in e['vins'])}/{len(e['vins'])})"
                     + (f"  [aussi écrit : {', '.join(autres)}]" if autres else ''))
        L.append('')

    ks = sorted(doms, key=cle_de_tri)
    proches = [(a, b) for i, a in enumerate(ks) for b in ks[i + 1:] if voisins(a, b)]
    if proches:
        L.append("PEUT-ÊTRE LE MÊME DOMAINE (vérifié à l'intégration ; inutile de les redemander)")
        L += [f"  - {a}  ≈  {b}" for a, b in proches]
        L.append('')

    for ref in sorted(DOSSIER.glob('REFERENCE_*.txt')):
        appellation = ref.stem.split('_', 1)[1].replace('_', ' ')
        lignes = [l.strip() for l in ref.read_text().splitlines() if l.strip() and not l.startswith('#')]
        manquants = [n for n in lignes if not any(voisins(n, x) for e in doms.values() for x in e['noms'])]
        hors = sorted((k for k, e in doms.items() if sans_accents(e['app']) == sans_accents(appellation)
                       and not any(voisins(n, x) for n in lignes for x in e['noms'])), key=cle_de_tri)
        L.append(f"COMPARAISON AVEC {ref.name} ({len(lignes)} domaines)")
        L.append('  Pas encore traités : ' + (', '.join(manquants) if manquants else 'aucun, la liste est couverte.'))
        if hors:
            L.append("  Traités mais absents de cette liste : " + ', '.join(hors) + '.')
        L.append('')

    # Refait au format 2, un domaine n'est plus à redemander, même si une fiche plus ancienne
    # garde des vins (sous d'autres noms) qui ne citaient qu'une page d'accueil.
    a_redemander = sorted((k for k, e in doms.items()
                           if not e['format2'] and any(proportions(v) and v.get('sources') and all(accueil(s) for s in v['sources'])
                                  for v in e['vins'])), key=cle_de_tri)
    if a_redemander:
        L.append("À REDEMANDER, pour des proportions sourcées et datées (elles ne citent qu'une page d'accueil) :")
        L.append('  ' + ', '.join(a_redemander) + '.')
    (DOSSIER / 'DOMAINES_TRAITES.txt').write_text('\n'.join(L) + '\n')
    print('\n'.join(L))
    ecrire_progression(doms, decouverts, a_redemander)


def ecrire_progression(doms, decouverts, a_redemander):
    """PROGRESSION.json : à coller en début de conversation, après les consignes. Fait = une
    fiche au format 2 ; le reste dans l'ordre de priorité (proportions mal sourcées, puis les
    autres, puis celles sans proportions, puis les domaines découverts mais jamais demandés)."""
    memes = memes_domaines()
    references = {ref.stem.split('_', 1)[1].replace('_', ' '):
                  [l.strip() for l in ref.read_text().splitlines() if l.strip() and not l.startswith('#')]
                  for ref in DOSSIER.glob('REFERENCE_*.txt')}

    def appellation_de(k):
        for app, lignes in references.items():
            if any(voisins(n, x) for n in lignes for x in doms[k]['noms']):
                return app
        return doms[k]['app']

    def connu(nom):
        return any(mots(nom) == mots(x) or voisins(nom, x) for e in doms.values() for x in e['noms'])

    sortie = []
    apps = sorted({appellation_de(k) for k in doms} | set(decouverts), key=lambda a: -sum(appellation_de(k) == a for k in doms))
    for app in apps:
        ks = [k for k in doms if appellation_de(k) == app and k not in memes]
        faits = sorted((k for k in ks if doms[k]['format2']), key=cle_de_tri)
        reste = [k for k in ks if k not in faits]
        sans = [k for k in reste if not any(proportions(v) for v in doms[k]['vins'])]
        restants = (sorted((k for k in reste if k in a_redemander), key=cle_de_tri)
                    + sorted((k for k in reste if k not in a_redemander and k not in sans), key=cle_de_tri)
                    + sorted(sans, key=cle_de_tri))
        nouveaux = []
        for n in decouverts.get(app, []) + references.get(app, []):
            n = re.sub(r'\s*\(.*\)\s*$', '', n)
            if n in memes or connu(n) or any(mots(n) == mots(x) or voisins(n, x) for x in nouveaux):
                continue
            nouveaux.append(n)
        restants += sorted(nouveaux, key=cle_de_tri)
        if not faits and not restants:
            continue
        sortie.append({
            'appellation': app,
            'liste_de_reference': 'annuaire du syndicat des vins de Bandol (vinsdebandol.com) et Maison des Vins de Bandol'
            if app == 'Bandol' else None,
            'domaines_faits': faits,
            'domaines_restants': restants,
            'faits': len(faits),
            'total': len(faits) + len(restants),
            'remarques': [f'« {a} » est {b} : ne pas le traiter à part.' for a, b in memes.items()] or None,
        })
    progression = sortie[0] if len(sortie) == 1 else {'appellations': sortie}
    (DOSSIER / 'PROGRESSION.json').write_text(json.dumps({'progression': progression}, ensure_ascii=False, indent=2) + '\n')
    for p in sortie:
        print(f"PROGRESSION {p['appellation']} : {p['faits']} faits au format 2, {len(p['domaines_restants'])} restants")


if __name__ == '__main__':
    main()
