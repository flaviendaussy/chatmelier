#!/usr/bin/env python3
"""Un appel réel à Gemini (Argon, réflexion « high », recherche Google) pour la recherche d'un
ou de plusieurs domaines, avec ce qu'il a coûté — et ce que coûterait toute la liste.

    python3 tool/vins_connus/essai_argon.py "Domaine Tempier (Bandol)"
    python3 tool/vins_connus/essai_argon.py --niveau medium "Château Pradeaux (Bandol)"

La clé est demandée au clavier, sans écho ni trace dans l'historique (ou lue dans
GEMINI_API_KEY si elle y est déjà). Elle ne s'écrit nulle part. Les consignes sont celles de
~/Documents/Chatmelier/recherches_vins/CONSIGNES_GEMINI.txt ; la réponse y est rangée
(argon_<domaine>.json), prête pour verifier_recherche.py.
"""
import argparse
import getpass
import json
import os
import re
import sys
import time
import unicodedata
import urllib.request
from datetime import date
from pathlib import Path

DOSSIER = Path.home() / 'Documents' / 'Chatmelier' / 'recherches_vins'

# Tarifs publiés par Google (ai.google.dev/gemini-api/docs/pricing, relus le 24/10/2026), en
# dollars par million de jetons. La réflexion est facturée comme la sortie. Ce qui est lu par la
# recherche (toolUsePromptTokenCount) l'est comme l'entrée.
TARIFS = {
    'gemini-4-argon': {'jusquau_30_11': (2.00, 10.00), 'des_le_1_12': (4.00, 20.00)},
}
RECHERCHE_USD = 14 / 1000          # au-delà de 5 000 recherches gratuites par mois
RECHERCHES_GRATUITES_PAR_MOIS = 5000
DOMAINES_A_FAIRE = 68              # A_REDEMANDER.txt, 24/10


def appeler(cle, modele, niveau, texte):
    corps = {
        'contents': [{'role': 'user', 'parts': [{'text': texte}]}],
        'generationConfig': {'thinkingConfig': {'thinkingLevel': niveau}},
        'tools': [{'google_search': {}}],
    }
    req = urllib.request.Request(
        f'https://generativelanguage.googleapis.com/v1beta/models/{modele}:generateContent',
        data=json.dumps(corps).encode(),
        headers={'Content-Type': 'application/json', 'x-goog-api-key': cle},
    )
    debut = time.time()
    with urllib.request.urlopen(req, timeout=900) as r:
        return json.loads(r.read()), time.time() - debut


def main():
    p = argparse.ArgumentParser()
    p.add_argument('domaines', nargs='+', help='« Domaine Tempier (Bandol) » ; plusieurs = un seul message')
    p.add_argument('--modele', default='gemini-4-argon')
    p.add_argument('--niveau', default='high', help='minimal | low | medium | high')
    a = p.parse_args()

    consignes = (DOSSIER / 'CONSIGNES_GEMINI.txt').read_text()
    liste = ' ; '.join(a.domaines)
    demande = (f'Donne au format chatmelier-vins-2, un objet par domaine dans un tableau JSON, ces domaines '
               f'et tous leurs vins actuels : {liste}.')
    cle = os.environ.get('GEMINI_API_KEY') or getpass.getpass('Clé Gemini (rien ne s\'affiche) : ')
    try:
        data, duree = appeler(cle, a.modele, a.niveau, consignes + '\n\n' + demande)
    except urllib.error.HTTPError as e:
        sys.exit(f'Refusé par Google ({e.code}) : {e.read().decode()[:600]}')
    finally:
        cle = None

    cand = (data.get('candidates') or [{}])[0]
    texte = ''.join(part.get('text', '') for part in (cand.get('content') or {}).get('parts') or [])
    u = data.get('usageMetadata') or {}
    requetes = (cand.get('groundingMetadata') or {}).get('webSearchQueries') or []
    entree = u.get('promptTokenCount', 0) + u.get('toolUsePromptTokenCount', 0)
    sortie = u.get('candidatesTokenCount', 0) + u.get('thoughtsTokenCount', 0)

    nom = unicodedata.normalize('NFD', a.domaines[0].lower())
    nom = re.sub(r'[^a-z0-9]+', '_', ''.join(c for c in nom if not unicodedata.combining(c))).strip('_')[:40]
    fichier = DOSSIER / f'argon_{nom}_{date.today().isoformat()}.json'
    fichier.write_text(texte)

    print(f'{a.modele}, réflexion « {a.niveau} », {len(a.domaines)} domaine(s), {duree:.0f} s')
    print(f'  entrée   : {u.get("promptTokenCount", 0):>7} jetons (consignes + demande)'
          f' + {u.get("toolUsePromptTokenCount", 0)} lus par la recherche')
    print(f'  sortie   : {u.get("candidatesTokenCount", 0):>7} jetons de réponse + {u.get("thoughtsTokenCount", 0)} de réflexion')
    print(f'  recherche: {len(requetes)} requêtes Google')
    print(f'  réponse rangée dans {fichier}')
    n = len(a.domaines)
    for periode, (pe, ps) in TARIFS.get(a.modele, {}).items():
        jetons = entree / 1e6 * pe + sortie / 1e6 * ps
        tout = jetons / n * DOMAINES_A_FAIRE
        recherches = len(requetes) / n * DOMAINES_A_FAIRE
        payantes = max(0, recherches - RECHERCHES_GRATUITES_PAR_MOIS)
        print(f'  {periode.replace("_", " ")} : cet appel {jetons:.3f} $ (hors recherches) ;'
              f' les {DOMAINES_A_FAIRE} domaines ≈ {tout:.2f} $ + {recherches:.0f} recherches'
              f' ({"gratuites" if payantes == 0 else f"{payantes * RECHERCHE_USD:.2f} $"})')


if __name__ == '__main__':
    main()
