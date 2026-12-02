#!/usr/bin/env python3
"""Coche « Sign in with Apple » sur l'identifiant de l'app, s'il ne l'est pas (étape A1).

Lancé par `.github/workflows/ios.yml` quand on le demande (`-f activer_apple=true`). Le profil de signature
d'avant devient invalide ; l'étape suivante du build n'en prend que de valides, et en recrée un.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import Apple, ErreurApple, ressource

IDENTIFIANT = os.environ.get('BUNDLE_ID', 'com.chatmelier.chatmelier')


def main():
    apple = Apple()
    # Le filtre d'Apple accepte un début d'identifiant : on garde l'égalité stricte.
    trouves = [b for b in apple.tout('/v1/bundleIds', **{'filter[identifier]': IDENTIFIANT, 'limit': 200})
               if b['attributes']['identifier'] == IDENTIFIANT]
    if len(trouves) != 1:
        sys.exit(f'❌ {len(trouves)} identifiant(s) {IDENTIFIANT} : à cocher à la main (A1).')
    ident = trouves[0]['id']
    deja = {c['attributes']['capabilityType'] for c in apple.tout(f'/v1/bundleIds/{ident}/bundleIdCapabilities')}
    if 'APPLE_ID_AUTH' in deja:
        print('✅ « Sign in with Apple » est déjà coché.')
        return
    try:
        apple('POST', '/v1/bundleIdCapabilities', ressource(
            'bundleIdCapabilities',
            {'capabilityType': 'APPLE_ID_AUTH',
             'settings': [{'key': 'APPLE_ID_AUTH_APP_CONSENT', 'options': [{'key': 'PRIMARY_APP_CONSENT'}]}]},
            bundleId=('bundleIds', ident)))
    except ErreurApple as e:
        sys.exit(f'❌ Apple refuse ({e}) : à cocher à la main, APP_STORE_VOS_ETAPES.md, A1.')
    deja = {c['attributes']['capabilityType'] for c in apple.tout(f'/v1/bundleIds/{ident}/bundleIdCapabilities')}
    if 'APPLE_ID_AUTH' not in deja:
        sys.exit('❌ Apple a répondu sans cocher la case : à faire à la main, A1.')
    print('✅ « Sign in with Apple » vient d’être coché ; les autres capacités restent :', ', '.join(sorted(deja - {'APPLE_ID_AUTH'})))


if __name__ == '__main__':
    main()
