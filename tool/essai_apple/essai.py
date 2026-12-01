#!/usr/bin/env python3
"""Essai de `revoquer-apple` dans l'edge runtime local, contre un faux Apple et un faux Supabase.

    python3 tool/essai_apple/essai.py

Personne d'autre que le titulaire de l'identité Apple ne révoque : compte anonyme, compte sans
identité Apple, jeton d'une autre personne, jeton mal signé, code d'une autre personne. Des clés
jetables ; rien ne sort de la machine (sauf les bibliothèques, depuis esm.sh).
"""
import base64
import json
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, padding, rsa
from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature

DEPOT = Path(__file__).resolve().parents[2]
FAUX, FONCTION, NOM = 9878, 9125, 'essai-revoquer-apple'
CLIENT = 'com.chatmelier.chatmelier'
rsa_apple, rsa_autre, ec_app = rsa.generate_private_key(65537, 2048), rsa.generate_private_key(65537, 2048), ec.generate_private_key(ec.SECP256R1())
journal = []


def b64(o):
    return base64.urlsafe_b64encode(o if isinstance(o, bytes) else json.dumps(o).encode()).rstrip(b'=').decode()


def jeton_apple(sub, cle=rsa_apple, aud=CLIENT, iss='https://appleid.apple.com', expire=600):
    corps = f"{b64({'alg': 'RS256', 'kid': 'k1'})}.{b64({'iss': iss, 'aud': aud, 'sub': sub, 'iat': int(time.time()), 'exp': int(time.time()) + expire})}"
    return f"{corps}.{b64(cle.sign(corps.encode(), padding.PKCS1v15(), hashes.SHA256()))}"


def session(sub):
    return f"{b64({'alg': 'HS256'})}.{b64({'sub': sub, 'role': 'authenticated'})}.c2ln"


PERSONNES = {
    'apple': {'id': 'u-apple', 'is_anonymous': False, 'identities': [{'provider': 'apple', 'id': '001.abc', 'identity_data': {'sub': '001.abc'}}]},
    'google': {'id': 'u-google', 'is_anonymous': False, 'identities': [{'provider': 'google', 'id': '1', 'identity_data': {'sub': '1'}}]},
    'anonyme': {'id': 'u-anonyme', 'is_anonymous': True, 'identities': []},
}


class Gestion(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def rendre(self, statut, corps=None):
        d = b'' if corps is None else json.dumps(corps).encode()
        self.send_response(statut)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(d)))
        self.end_headers()
        self.wfile.write(d)

    def do_GET(self):
        if self.path == '/auth/v1/user':
            try:
                charge = (self.headers.get('Authorization') or '').split(' ')[1].split('.')[1]
                return self.rendre(200, PERSONNES[json.loads(base64.urlsafe_b64decode(charge + '==='))['sub']])
            except Exception:
                return self.rendre(401, {'message': 'invalid'})
        if self.path == '/auth/keys':
            n = rsa_apple.public_key().public_numbers()
            return self.rendre(200, {'keys': [{'kty': 'RSA', 'kid': 'k1', 'use': 'sig', 'alg': 'RS256',
                                              'n': b64(n.n.to_bytes(256, 'big')), 'e': b64(n.e.to_bytes(3, 'big'))}]})
        return self.rendre(404)

    def do_POST(self):
        champs = {k: v[0] for k, v in parse_qs(self.rfile.read(int(self.headers.get('Content-Length') or 0)).decode()).items()}
        # Le secret du client est signé de la clé de l'app, pour Apple.
        tete, charge, sig = champs['client_secret'].split('.')
        s = base64.urlsafe_b64decode(sig + '===')
        ec_app.public_key().verify(encode_dss_signature(int.from_bytes(s[:32], 'big'), int.from_bytes(s[32:], 'big')),
                                   f'{tete}.{charge}'.encode(), ec.ECDSA(hashes.SHA256()))
        c = json.loads(base64.urlsafe_b64decode(charge + '==='))
        assert c['aud'] == 'https://appleid.apple.com' and c['iss'] == 'EQUIPE1234' and c['sub'] == CLIENT
        journal.append((self.path, champs.get('code') or champs.get('token')))
        if self.path == '/auth/token':
            if champs['code'] == 'code-refuse-par-apple':
                return self.rendre(400, {'error': 'invalid_grant', 'secret_interne': 'a ne pas montrer'})
            sub = '999.xyz' if 'autre' in champs['code'] else '001.abc'
            return self.rendre(200, {'access_token': 'a', 'refresh_token': f'r-{sub}', 'id_token': jeton_apple(sub)})
        if self.path == '/auth/revoke':
            return self.rendre(200)
        return self.rendre(404)


def appel(qui, corps):
    r = urllib.request.Request(f'http://127.0.0.1:{FONCTION}/', method='POST', data=json.dumps(corps).encode(),
                               headers={'Content-Type': 'application/json', **({'Authorization': f'Bearer {session(qui)}'} if qui else {})})
    try:
        with urllib.request.urlopen(r, timeout=30) as f:
            return f.status, f.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()


def ok(quoi, obtenu, statut, mot, appels):
    vus, journal[:] = list(journal), []
    bon = obtenu[0] == statut and mot in obtenu[1] and [a for a, _ in vus] == appels and 'secret_interne' not in obtenu[1]
    print('✅' if bon else '❌', quoi, '' if bon else f'— obtenu {obtenu}, appels {vus}')
    if not bon:
        sys.exit(1)


serveur = ThreadingHTTPServer(('127.0.0.1', FAUX), Gestion)
threading.Thread(target=serveur.serve_forever, daemon=True).start()
cle = ec_app.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()).decode()
subprocess.run(['docker', 'rm', '-f', NOM], capture_output=True)
subprocess.run(['docker', 'run', '-d', '--name', NOM, '--network', 'host', '-v', f'{DEPOT}/supabase/functions:/home/deno/functions:ro',
                '-e', f'SUPABASE_URL=http://127.0.0.1:{FAUX}', '-e', 'SUPABASE_ANON_KEY=cle', '-e', f'APPLE_BASE_URL=http://127.0.0.1:{FAUX}',
                '-e', 'APPLE_TEAM_ID=EQUIPE1234', '-e', 'APPLE_KEY_ID=CLE1234567', '-e', 'APPLE_PRIVATE_KEY=' + cle.replace('\n', '\\n'),
                'public.ecr.aws/supabase/edge-runtime:v1.74.3', 'start', '--main-service', '/home/deno/functions/revoquer-apple', '--port', str(FONCTION)],
               check=True, capture_output=True)
try:
    for _ in range(90):
        try:
            urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{FONCTION}/', method='OPTIONS'), timeout=3)
            break
        except urllib.error.HTTPError:
            break
        except Exception:
            time.sleep(1)
    bon = {'code': 'code-apple-001', 'identite': jeton_apple('001.abc')}
    ok('sans session : refusé', appel(None, bon), 401, 'connexion_requise', [])
    ok('une session anonyme : refusée', appel('anonyme', bon), 401, 'connexion_requise', [])
    ok('un compte sans identité Apple : refusé', appel('google', bon), 403, 'sans_identite_apple', [])
    ok('sans code : refusé', appel('apple', {'identite': jeton_apple('001.abc')}), 400, 'code_manquant', [])
    ok('le jeton d\'une autre personne : refusé, le code n\'est pas usé', appel('apple', {**bon, 'identite': jeton_apple('999.xyz')}), 403, 'autre_identite_apple', [])
    ok('un jeton qu\'Apple n\'a pas signé : refusé', appel('apple', {**bon, 'identite': jeton_apple('001.abc', cle=rsa_autre)}), 403, 'identite_invalide', [])
    ok('un jeton pour une autre app : refusé', appel('apple', {**bon, 'identite': jeton_apple('001.abc', aud='autre.app')}), 403, 'identite_invalide', [])
    ok('un jeton périmé : refusé', appel('apple', {**bon, 'identite': jeton_apple('001.abc', expire=-60)}), 403, 'identite_invalide', [])
    ok('le code d\'une autre personne : rien n\'est révoqué', appel('apple', {'code': 'code-autre-999'}), 403, 'autre_identite_apple', ['/auth/token'])
    ok('un code refusé par Apple : sans le détail', appel('apple', {**bon, 'code': 'code-refuse-par-apple'}), 502, 'echange_refuse', ['/auth/token'])
    ok('la bonne personne : révoquée', appel('apple', bon), 200, '"ok":true', ['/auth/token', '/auth/revoke'])
    print('✅ revoquer-apple : tout est passé')
finally:
    subprocess.run(['docker', 'rm', '-f', NOM], capture_output=True)
