#!/usr/bin/env python3
"""Télécharger les captures jointes aux retours (« secouer pour commenter »), pour les regarder (10/12).

    python3 tool/capture.py                 # les captures des 10 derniers retours
    python3 tool/capture.py --recents 30    # des 30 derniers
    python3 tool/capture.py 8f2c1a 4b9e…    # des retours dont l'identifiant commence ainsi
    python3 tool/capture.py --depuis 2026-12-01

Les captures vivent dans le bucket PRIVÉ `feedback` : seule la console (session administrateur) les signe.
Ici, sur le poste de Flavien seulement :
- le jeton d'accès personnel Supabase est lu dans ~/.config/chatmelier/supabase_token (rangé par Flavien,
  droits 600) ;
- la clé secrète du projet est obtenue EN MÉMOIRE par l'API Management, jamais écrite ni affichée ;
- les images vont dans ~/.cache/chatmelier/captures/ (droits 700), avec un index (date, identifiant court,
  commentaire) — jamais dans le dépôt.
Une erreur n'affiche que son code HTTP.
"""
import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

PROJET = 'fvnybncauhbpsnikzeeq'
URL = f'https://{PROJET}.supabase.co'
JETON = Path.home() / '.config' / 'chatmelier' / 'supabase_token'
SORTIE = Path.home() / '.cache' / 'chatmelier' / 'captures'


def echouer(phrase):
    sys.exit(f'❌ {phrase}')


def http(url, entetes, delai=60):
    requete = urllib.request.Request(url, headers=entetes)
    try:
        with urllib.request.urlopen(requete, timeout=delai) as reponse:
            return reponse.read(), reponse.headers.get('Content-Type', '')
    except urllib.error.HTTPError as e:
        raise RuntimeError(f'HTTP {e.code}') from None
    except urllib.error.URLError as e:
        raise RuntimeError(f'réseau ({type(e.reason).__name__})') from None


def cle_secrete():
    if not JETON.exists() or not JETON.read_text().strip():
        echouer(f'jeton absent : le ranger dans {JETON} (droits 600), voir PLAN_retours_2026-12-09.md.')
    if JETON.stat().st_mode & 0o077:
        echouer(f'{JETON} est lisible par d\'autres : chmod 600 {JETON}')
    jeton = JETON.read_text().strip()
    try:
        brut, _ = http(f'https://api.supabase.com/v1/projects/{PROJET}/api-keys?reveal=true',
                       {'Authorization': f'Bearer {jeton}', 'Accept': 'application/json'})
    except RuntimeError as e:
        echouer(f'clés du projet illisibles ({e}) : jeton expiré ou révoqué ?')
    for k in json.loads(brut.decode()):
        if isinstance(k, dict) and k.get('type') == 'secret' and k.get('api_key'):
            return k['api_key']
    echouer('aucune clé secrète dans la réponse de l\'API Management.')


def retours(cle, args):
    filtre = ['tag=eq.USER_FEEDBACK', 'select=id,created_at,message', 'order=created_at.desc']
    if args.depuis:
        filtre.append(f'created_at=gte.{urllib.parse.quote(args.depuis)}')
    if not args.ids:
        filtre.append(f'limit={args.recents}')
    else:
        filtre.append('limit=500')
    brut, _ = http(f'{URL}/rest/v1/app_diagnostic_logs?{"&".join(filtre)}', {'apikey': cle})
    lignes = json.loads(brut.decode())
    if args.ids:
        lignes = [r for r in lignes if any(str(r['id']).startswith(i) for i in args.ids)]
    return lignes


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('ids', nargs='*', help='début des identifiants de retours')
    p.add_argument('--recents', type=int, default=10)
    p.add_argument('--depuis', help='AAAA-MM-JJ')
    args = p.parse_args()

    cle = cle_secrete()
    SORTIE.mkdir(parents=True, exist_ok=True)
    os.chmod(SORTIE, 0o700)
    index = []
    for r in retours(cle, args):
        message = r.get('message') or ''
        chemin = (re.search(r'\| Capture: ([^ |]+)', message) or [None, None])[1]
        commentaire = (re.search(r'Commentaire: (.*?) \| Capture:', message) or [None, message])[1]
        quand = str(r.get('created_at', ''))[:16].replace('T', ' ')
        court = str(r['id'])[:8]
        if not chemin or chemin == 'aucune':
            index.append(f'{quand}\t{court}\t(sans capture)\t{commentaire[:200]}')
            continue
        try:
            if chemin.startswith('http'):
                image, type_ = http(chemin, {})
            else:
                image, type_ = http(f'{URL}/storage/v1/object/feedback/{urllib.parse.quote(chemin)}', {'apikey': cle, 'Authorization': f'Bearer {cle}'})
        except RuntimeError as e:
            index.append(f'{quand}\t{court}\t(capture illisible : {e})\t{commentaire[:200]}')
            continue
        ext = 'png' if 'png' in type_ else 'jpg'
        fichier = SORTIE / f'{quand[:10]}_{quand[11:].replace(":", "")}_{court}.{ext}'
        fichier.write_bytes(image)
        os.chmod(fichier, 0o600)
        index.append(f'{quand}\t{court}\t{fichier}\t{commentaire[:200]}')
    (SORTIE / 'index.tsv').write_text('\n'.join(index) + '\n')
    os.chmod(SORTIE / 'index.tsv', 0o600)
    print('\n'.join(index))
    print(f'\n{sum(1 for x in index if str(SORTIE) in x)} capture(s) dans {SORTIE}')


if __name__ == '__main__':
    main()
