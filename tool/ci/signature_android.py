#!/usr/bin/env python3
"""La signature Android du flux `.github/workflows/android.yml` : poser la clé, la vérifier, l'effacer.

    signature_android.py poser      upload-keystore.jks et key.properties, depuis les secrets de l'environnement
    signature_android.py verifier   l'AAB est signé par cette clé, et ne porte aucune clé inattendue
    signature_android.py effacer    les deux fichiers (à appeler quoi qu'il arrive)
    signature_android.py play       le secret du Play Store est-il bien le JSON d'un compte de service ?

Rien de secret ne s'imprime : les journaux du dépôt sont publics.
"""
import base64
import binascii
import json
import os
import pathlib
import re
import subprocess
import sys
import zipfile

ANDROID = pathlib.Path(__file__).resolve().parents[2] / 'app' / 'android'
CLE, REGLAGES = ANDROID / 'app' / 'upload-keystore.jks', ANDROID / 'key.properties'
AAB = ANDROID.parent / 'build/app/outputs/bundle/release/app-release.aab'


def secret(nom):
    valeur = os.environ.get(nom, '')
    if not valeur.strip():
        sys.exit(f'❌ le secret {nom} est vide ou absent.')
    return valeur


def echapper(v):
    """Une valeur de fichier .properties : la barre oblique inverse et les espaces de tête y ont un sens."""
    v = v.replace('\\', '\\\\')
    return '\\' + v if v[:1] in (' ', '\t') else v


def keytool(*args):
    return subprocess.run(['keytool', *args], capture_output=True, text=True, env={**os.environ, 'LC_ALL': 'C.UTF-8'})


def empreinte(texte):
    m = re.search(r'SHA256:\s*([0-9A-F:]{95})', texte)
    return m.group(1) if m else None


def poser():
    try:
        octets = base64.b64decode(re.sub(r'\s', '', secret('ANDROID_KEYSTORE_BASE64')), validate=True)
    except (binascii.Error, ValueError):
        sys.exit('❌ ANDROID_KEYSTORE_BASE64 n’est pas du base64 valide.')
    mots = {n: secret(n).rstrip('\r\n') for n in ('ANDROID_KEYSTORE_PASSWORD', 'ANDROID_KEY_PASSWORD', 'ANDROID_KEY_ALIAS')}
    for f in (CLE, REGLAGES):
        f.unlink(missing_ok=True)
    ancien = os.umask(0o077)
    try:
        CLE.write_bytes(octets)
        REGLAGES.write_text('\n'.join((
            f"storePassword={echapper(mots['ANDROID_KEYSTORE_PASSWORD'])}",
            f"keyPassword={echapper(mots['ANDROID_KEY_PASSWORD'])}",
            f"keyAlias={echapper(mots['ANDROID_KEY_ALIAS'])}",
            f'storeFile={CLE.name}', '')), encoding='utf-8')
    finally:
        os.umask(ancien)
    os.environ['MOT'] = mots['ANDROID_KEYSTORE_PASSWORD']
    r = keytool('-list', '-keystore', str(CLE), '-storepass:env', 'MOT', '-alias', mots['ANDROID_KEY_ALIAS'])
    if r.returncode:
        raison = 'le mot de passe du magasin' if 'password' in r.stdout.lower() + r.stderr.lower() else 'l’alias'
        sys.exit(f'❌ la clé ne s’ouvre pas : vérifier {raison} (ou le fichier lui-même).')
    print(f'Clé posée ({len(octets)} octets) et ouverte.')


def verifier():
    if not AAB.is_file():
        sys.exit('❌ pas d’AAB.')
    mot = secret('ANDROID_KEYSTORE_PASSWORD').rstrip('\r\n')
    os.environ['MOT'] = mot
    attendue = empreinte(keytool('-list', '-v', '-keystore', str(CLE), '-storepass:env', 'MOT', '-alias',
                                 secret('ANDROID_KEY_ALIAS').rstrip('\r\n')).stdout)
    trouvee = empreinte(keytool('-printcert', '-jarfile', str(AAB)).stdout)
    if not attendue or attendue != trouvee:
        sys.exit('❌ l’AAB n’est pas signé par la clé de publication.')
    # Une seule clé Google a le droit d'être là : l'identifiant Firebase de l'app, public par nature.
    permises = {os.environ.get('FIREBASE_ANDROID_API_KEY', '').strip()}
    with zipfile.ZipFile(AAB) as z:
        for nom in z.namelist():
            if not nom.endswith(('libapp.so', '.dex', 'resources.pb')):
                continue
            octets = z.read(nom)
            etrangeres = {c.decode() for c in re.findall(rb'AIza[0-9A-Za-z_-]{35}', octets)} - permises
            if etrangeres:
                sys.exit(f'❌ {nom} porte une clé Google inattendue ({len(etrangeres)}). Rien ne part.')
            if re.search(rb'-----BEGIN [A-Z ]*PRIVATE KEY-----|sb_secret_[A-Za-z0-9]{16}|eyJ[A-Za-z0-9_-]{30,}\.[A-Za-z0-9_-]{40,}\.', octets):
                sys.exit(f'❌ {nom} porte ce qui ressemble à un secret. Rien ne part.')
    print(f'✅ AAB signé par la clé de publication, {AAB.stat().st_size // 1024 // 1024} Mo, aucune clé inattendue.')


def play():
    """Avant de construire : un mauvais secret ne se découvrait qu'après vingt minutes, et l'action citait son début
    dans le journal, qui est public. On n'en dit que la forme."""
    brut = secret('PLAY_SERVICE_ACCOUNT_JSON').strip()
    try:
        lu = json.loads(brut)
    except ValueError:
        sys.exit('❌ PLAY_SERVICE_ACCOUNT_JSON n’est pas du JSON : il faut tout le contenu du fichier .json du compte de '
                 'service (il commence par « { » et contient « "type": "service_account" »).')
    manque = [c for c in ('type', 'client_email', 'private_key') if not lu.get(c)] if isinstance(lu, dict) else ['tout']
    if manque or lu.get('type') != 'service_account':
        sys.exit(f"❌ PLAY_SERVICE_ACCOUNT_JSON est du JSON, mais pas celui d'un compte de service (manque : {', '.join(manque) or 'type'}).")
    print('Compte de service du Play Store : bien formé.')


def effacer():
    for f in (CLE, REGLAGES):
        if f.exists():
            f.write_bytes(b'\0' * f.stat().st_size)
            f.unlink()
    print('Clé et réglages de signature effacés.')


if __name__ == '__main__':
    gestes = {'poser': poser, 'verifier': verifier, 'effacer': effacer, 'play': play}
    if sys.argv[1:] and sys.argv[1] in gestes:
        # Ce script écrit et efface la clé : jamais sur l'ordinateur de Flavien, où elle est la seule copie locale.
        if os.environ.get('GITHUB_ACTIONS') != 'true':
            sys.exit('❌ seulement dans GitHub Actions.')
        gestes[sys.argv[1]]()
    else:
        sys.exit(__doc__)
