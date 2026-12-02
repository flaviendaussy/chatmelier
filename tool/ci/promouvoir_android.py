"""Fait passer une version déjà déposée sur la piste interne aux tests fermés, sans redéposer de fichier.

    python3 tool/ci/promouvoir_android.py 90            # vers la piste fermée qui porte la version d'avant
    python3 tool/ci/promouvoir_android.py 90 alpha      # vers une piste nommée

Le même fichier, les mêmes notes de version que sur la piste interne : c'est la « promotion » de la Play
Console. Jamais la production : elle se lance à la main, sur le mot de Flavien. Ne tourne que dans GitHub
Actions (le secret PLAY_SERVICE_ACCOUNT_JSON n'existe que là) ; n'imprime aucun secret ni aucun testeur.
"""
import json
import os
import sys

from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

PAQUET = 'com.chatmelier.chatmelier'
BASE = f'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PAQUET}'
JAMAIS = {'production'}


def arreter(message):
    print(f'❌ {message}')
    sys.exit(1)


def main():
    if not os.environ.get('GITHUB_ACTIONS'):
        arreter('à lancer par GitHub Actions (promouvoir.yml)')
    if len(sys.argv) < 2 or not sys.argv[1].isdigit():
        arreter('usage : promouvoir_android.py <numéro de build> [piste]')
    code = sys.argv[1]
    voulue = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] not in ('', 'auto') else None
    if voulue in JAMAIS:
        arreter('la production ne se lance pas par ce flux')

    infos = json.loads(os.environ['PLAY_SERVICE_ACCOUNT_JSON'])
    cles = service_account.Credentials.from_service_account_info(
        infos, scopes=['https://www.googleapis.com/auth/androidpublisher'])
    session = AuthorizedSession(cles)

    def appel(methode, chemin, corps=None):
        r = session.request(methode, BASE + chemin, json=corps, timeout=60)
        if r.status_code >= 400:
            arreter(f'{methode} {chemin} : HTTP {r.status_code} — {r.text[:300]}')
        return r.json() if r.text else {}

    edition = appel('POST', '/edits')['id']
    pistes = appel('GET', f'/edits/{edition}/tracks').get('tracks', [])

    # La release de la piste interne : son nom et ses notes de version.
    interne = next((p for p in pistes if p['track'] == 'internal'), None)
    source = next((r for r in (interne or {}).get('releases', []) if code in (r.get('versionCodes') or [])), None)
    if not source:
        arreter(f'le build {code} n\'est pas sur la piste interne')

    # La piste d'arrivée : celle qu'on nomme, sinon la seule piste de test (hors interne et production)
    # qui porte déjà une version plus ancienne.
    if voulue:
        cible = voulue
    else:
        candidates = [
            p['track'] for p in pistes
            if p['track'] not in JAMAIS | {'internal'}
            and any(int(c) < int(code) for r in p.get('releases', []) for c in (r.get('versionCodes') or []))
        ]
        if len(candidates) != 1:
            arreter(f'piste des tests fermés introuvable ou ambiguë : {candidates or "aucune"} ; la nommer (piste_android)')
        cible = candidates[0]
    actuelle = next((p for p in pistes if p['track'] == cible), {})
    if any(code in (r.get('versionCodes') or []) for r in actuelle.get('releases', []) if r.get('status') == 'completed'):
        print(f'✅ le build {code} est déjà sur la piste « {cible} »')
        return

    release = {'name': source.get('name') or code, 'versionCodes': [code], 'status': 'completed'}
    if source.get('releaseNotes'):
        release['releaseNotes'] = source['releaseNotes']
    appel('PUT', f'/edits/{edition}/tracks/{cible}', {'track': cible, 'releases': [release]})
    appel('POST', f'/edits/{edition}:commit')
    print(f'✅ {release["name"]} (build {code}) promu de la piste interne vers « {cible} » ; Google l\'examine, '
          'puis les testeurs de cette piste le reçoivent.')


if __name__ == '__main__':
    main()
