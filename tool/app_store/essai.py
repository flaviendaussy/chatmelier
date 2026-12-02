#!/usr/bin/env python3
"""Essaie `fiche.py` et `activer_apple.py` contre un faux App Store Connect, sans réseau ni secret.

    python3 tool/app_store/essai.py

Le faux serveur vérifie chaque jeton (signature ES256 comprise, avec openssl), tient les ressources en mémoire,
refuse ce qu'Apple refuse (plus de dix captures, un champ inconnu, une somme fausse), et compte les écritures.
"""
import base64, hashlib, json, os, pathlib, re, subprocess, sys, tempfile, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ICI = pathlib.Path(__file__).resolve().parent
tmp = pathlib.Path(tempfile.mkdtemp())
subprocess.run(['openssl', 'ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', tmp / 'k.pem'], check=True)
subprocess.run(['openssl', 'pkcs8', '-topk8', '-nocrypt', '-in', tmp / 'k.pem', '-out', tmp / 'k.p8'], check=True)
subprocess.run(['openssl', 'ec', '-in', tmp / 'k.pem', '-pubout', '-out', tmp / 'k.pub'], check=True, capture_output=True)

R, ECRITURES, ENVOIS, compteur = {}, [], {}, [0]
CHAMPS = {'appInfoLocalizations': {'locale', 'name', 'subtitle', 'privacyPolicyUrl'}, 'appStoreVersions': {'versionString', 'copyright', 'releaseType', 'platform'},
          'appStoreVersionLocalizations': {'locale', 'description', 'keywords', 'promotionalText', 'supportUrl', 'marketingUrl'},
          'appScreenshotSets': {'screenshotDisplayType'}, 'appScreenshots': {'fileName', 'fileSize', 'uploaded', 'sourceFileChecksum'},
          'appStoreReviewDetails': {'notes'}, 'bundleIdCapabilities': {'capabilityType', 'settings'}, 'appInfos': set()}
panne = {'chemin': None, 'code': 409, 'fois': 0}
jetons_vus = set()


def neuf(type_, attributs, **liens):
    compteur[0] += 1
    i = f'{type_[:4]}{compteur[0]}'
    R[(type_, i)] = {'type': type_, 'id': i, 'attributes': dict(attributs), 'liens': dict(liens)}
    return i


def de(type_, **liens):
    return [r for (t, _), r in R.items() if t == type_ and all(r['liens'].get(k) == v for k, v in liens.items())]


def jeton_bon(entete):
    if not entete or not entete.startswith('Bearer '):
        return False
    t = entete[7:]
    if t in jetons_vus:
        return True
    d64 = lambda x: base64.urlsafe_b64decode(x + '=' * (-len(x) % 4))
    tete, corps, sig = t.split('.')
    h, c, s = json.loads(d64(tete)), json.loads(d64(corps)), d64(sig)
    assert h == {'alg': 'ES256', 'kid': 'CLE123', 'typ': 'JWT'} and c['aud'] == 'appstoreconnect-v1' and c['iss'] == 'EMETTEUR', (h, c)
    assert c['exp'] - c['iat'] <= 1200 and len(s) == 64
    entier = lambda b: (lambda x: b'\x02' + bytes([len(x)]) + x)((b'\0' if b.lstrip(b'\0')[:1] >= b'\x80' else b'') + b.lstrip(b'\0'))
    der = entier(s[:32]) + entier(s[32:])
    (tmp / 'sig').write_bytes(b'\x30' + bytes([len(der)]) + der)
    r = subprocess.run(['openssl', 'dgst', '-sha256', '-verify', tmp / 'k.pub', '-signature', tmp / 'sig'], input=f'{tete}.{corps}'.encode(), capture_output=True)
    if r.returncode == 0:
        jetons_vus.add(t)
    return r.returncode == 0


class Faux(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def rep(self, code, corps=None):
        b = json.dumps(corps).encode() if corps is not None else b''
        self.send_response(code); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)

    def err(self, code, quoi, detail):
        self.rep(code, {'errors': [{'code': quoi, 'detail': detail}]})

    def faire(self):
        n = int(self.headers.get('Content-Length') or 0); corps = self.rfile.read(n) if n else b''
        chemin, m = self.path.split('?')[0], self.command
        if chemin.startswith('/envoi/'):
            assert self.headers.get('Authorization') is None, 'le jeton ne doit pas partir vers le stockage'
            assert self.headers.get('X-Apple') == 'oui'
            ident, debut = chemin.split('/')[2:]
            ENVOIS.setdefault(ident, {})[int(debut)] = corps
            return self.rep(200)
        if not jeton_bon(self.headers.get('Authorization')):
            return self.err(401, 'NOT_AUTHORIZED', 'jeton refusé')
        if m != 'GET':
            ECRITURES.append((m, chemin))
        if panne['chemin'] and panne['chemin'] in f'{m} {chemin}' and panne['fois'] > 0:
            panne['fois'] -= 1
            return self.err(panne['code'], 'PANNE', 'refus simulé')
        p = chemin.strip('/').split('/')[1:]
        if m == 'GET':
            if len(p) == 1:
                return self.rep(200, {'data': de(p[0])})
            parent, sous = (p[0], p[1]), p[2] if len(p) > 2 else None
            if sous is None:
                r = R.get(parent)
                if r and r['type'] == 'appScreenshots' and r['attributes'].get('uploaded'):
                    r['attributes']['assetDeliveryState'] = {'state': 'COMPLETE'}
                return self.rep(200, {'data': r}) if r else self.err(404, 'NOT_FOUND', '')
            if sous == 'appStoreReviewDetail':
                d = de('appStoreReviewDetails', appStoreVersion=p[1])
                return self.rep(200, {'data': d[0] if d else None})
            cle = {'appInfos': 'app', 'appStoreVersions': 'app', 'bundleIdCapabilities': 'bundleId', 'appInfoLocalizations': 'appInfo',
                   'appStoreVersionLocalizations': 'appStoreVersion', 'appScreenshotSets': 'appStoreVersionLocalization', 'appScreenshots': 'appScreenshotSet'}[sous]
            l = de(sous, **{cle: p[1]})
            if sous == 'appScreenshots':
                l.sort(key=lambda r: r.get('rang', 999))
            # Deux pages, comme Apple : la suite est une adresse complète.
            q = re.search(r'curseur=1', self.path)
            if sous == 'appStoreVersionLocalizations' and len(l) > 2:
                if q: return self.rep(200, {'data': l[2:], 'links': {}})
                return self.rep(200, {'data': l[:2], 'links': {'next': f'http://127.0.0.1:{PORT}{chemin}?curseur=1'}})
            return self.rep(200, {'data': l})
        if m == 'DELETE':
            R.pop((p[0], p[1])); return self.rep(204)
        d = json.loads(corps)['data']
        if len(p) == 4 and p[2] == 'relationships':
            if p[3] == 'appScreenshots':
                for rang, x in enumerate(d): R[('appScreenshots', x['id'])]['rang'] = rang
            else: R[(p[0], p[1])]['liens'][p[3]] = d['id']
            return self.rep(204)
        at = d.get('attributes') or {}
        inconnus = set(at) - CHAMPS[d['type']]
        if inconnus or d['type'] != p[0]:
            return self.err(409, 'ENTITY_ERROR.ATTRIBUTE.UNKNOWN', f'{d["type"]} : {inconnus}')
        if any(len(str(at.get(k, ''))) > n for k, n in (('subtitle', 30), ('keywords', 100), ('promotionalText', 170), ('description', 4000))):
            return self.err(409, 'ENTITY_ERROR.ATTRIBUTE.INVALID.TOO_LONG', 'trop long')
        liens = {k: v['data']['id'] for k, v in (d.get('relationships') or {}).items()}
        if m == 'PATCH':
            assert d.get('id') == p[1], 'identifiant du corps'
            r = R[(p[0], p[1])]
            if p[0] == 'appScreenshots':
                recu = b''.join(v for _, v in sorted(ENVOIS.get(p[1], {}).items()))
                if at.get('uploaded') and (len(recu) != r['attributes']['fileSize'] or hashlib.md5(recu).hexdigest() != at['sourceFileChecksum']):
                    return self.err(409, 'CHECKSUM', f'{len(recu)} octets reçus')
            if p[0] == 'appStoreReviewDetails' and not {**r['attributes'], **at}.get('contactPhone'):
                return self.err(409, 'ENTITY_ERROR.ATTRIBUTE.REQUIRED', "You must provide a value for the attribute 'contactPhone'")
            r['attributes'].update(at); r['liens'].update(liens)
            return self.rep(200, {'data': r})
        if p[0] in ('appInfoLocalizations', 'appStoreVersionLocalizations') and any(x['attributes']['locale'] == at['locale'] for x in de(p[0], **liens)):
            return self.err(409, 'ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE', at['locale'])
        if p[0] == 'appScreenshots' and len(de('appScreenshots', **liens)) >= 10:
            return self.err(409, 'STATE_ERROR', 'dix captures au plus')
        if p[0] == 'appStoreVersions': at = {**at, 'appVersionState': 'PREPARE_FOR_SUBMISSION'}
        i = neuf(p[0], at, **liens); r = R[(p[0], i)]
        if p[0] == 'appScreenshots':
            milieu = at['fileSize'] // 2
            r['attributes']['uploadOperations'] = [
                {'method': 'PUT', 'url': f'http://127.0.0.1:{PORT}/envoi/{i}/{o}', 'offset': o, 'length': l, 'requestHeaders': [{'name': 'X-Apple', 'value': 'oui'}]}
                for o, l in ((0, milieu), (milieu, at['fileSize'] - milieu))]
        return self.rep(201, {'data': r})
    do_GET = do_POST = do_PATCH = do_DELETE = do_PUT = faire


serveur = ThreadingHTTPServer(('127.0.0.1', 0), Faux); PORT = serveur.server_port
threading.Thread(target=serveur.serve_forever, daemon=True).start()
ENV = {**os.environ, 'ASC_BASE': f'http://127.0.0.1:{PORT}', 'ASC_ATTENTE': '0.01', 'APP_STORE_CONNECT_ISSUER_ID': 'EMETTEUR',
       'APP_STORE_CONNECT_KEY_IDENTIFIER': 'CLE123', 'APP_STORE_CONNECT_PRIVATE_KEY': (tmp / 'k.p8').read_text()}


def lancer(script, *args, **env):
    ECRITURES.clear()
    r = subprocess.run([sys.executable, ICI / script, *map(str, args)], env={**ENV, **env}, capture_output=True, text=True)
    assert 'Traceback' not in r.stderr, r.stderr
    for secret in ('PRIVATE KEY', 'Bearer', '/envoi/'):
        assert secret not in r.stdout + r.stderr, f'imprimé : {secret}'
    return r


def captures_en_place(r):
    return sum(1 for l in r.stdout.splitlines() if 'captures' in l and 'déjà en place' in l)


def verifie(nom, condition, detail=''):
    print(('  ✓ ' if condition else '  ✗ ') + nom + ('' if condition else f'  → {detail}'))
    if not condition: sys.exit(1)


# ── activer_apple ────────────────────────────────────────────────────────────
bon = neuf('bundleIds', {'identifier': 'com.chatmelier.chatmelier'}); neuf('bundleIds', {'identifier': 'com.chatmelier.chatmelier.autre'})
neuf('bundleIdCapabilities', {'capabilityType': 'PUSH_NOTIFICATIONS'}, bundleId=bon)
r = lancer('activer_apple.py'); verifie('la capacité est cochée, sur le bon identifiant', r.returncode == 0 and len(de('bundleIdCapabilities', bundleId=bon)) == 2, r.stdout + r.stderr)
reglage = [x['attributes'].get('settings') for x in de('bundleIdCapabilities', bundleId=bon) if x['attributes']['capabilityType'] == 'APPLE_ID_AUTH'][0]
verifie('« Enable as a primary App ID »', reglage[0]['options'][0]['key'] == 'PRIMARY_APP_CONSENT')
r = lancer('activer_apple.py'); verifie('relancé : rien n’est écrit', r.returncode == 0 and not ECRITURES, r.stdout)
r = lancer('activer_apple.py', APP_STORE_CONNECT_PRIVATE_KEY=ENV['APP_STORE_CONNECT_PRIVATE_KEY'].replace('\n', '\\n')); verifie('clé collée sur une ligne : lue', r.returncode == 0, r.stdout + r.stderr)

# ── fiche ────────────────────────────────────────────────────────────────────
app = neuf('apps', {'bundleId': 'com.chatmelier.chatmelier', 'name': 'Chatmelier', 'primaryLocale': 'fr-FR'})
info = neuf('appInfos', {'state': 'PREPARE_FOR_SUBMISSION'}, app=app)
v = neuf('appStoreVersions', {'versionString': '1.0', 'appVersionState': 'PREPARE_FOR_SUBMISSION'}, app=app)
for l in ('fr-FR', 'en-US'):
    neuf('appInfoLocalizations', {'locale': l, 'name': 'Chatmelier'}, appInfo=info); neuf('appStoreVersionLocalizations', {'locale': l}, appStoreVersion=v)
depot = tmp / 'depot'; (depot / 'tool/app_store').mkdir(parents=True); (depot / 'app').mkdir()
for f in ('api.py', 'fiche.py', 'fiche.json'): (depot / 'tool/app_store' / f).write_bytes((ICI / f).read_bytes())
(depot / 'app/pubspec.yaml').write_text('name: x\nversion: 1.16.0+89\n')
for d in ('iphone_6.9', 'iphone_6.3'):
    for l in ('fr', 'en', 'es', 'it'):
        (tmp / 'captures' / d / l).mkdir(parents=True)
        for k in range(1, 9): (tmp / 'captures' / d / l / f'{k}_x.png').write_bytes(os.urandom(900 + k))
fiche = lambda *a: lancer(depot / 'tool/app_store/fiche.py', '--captures', tmp / 'captures', *a)
r = fiche(); verifie('build absent : tout le reste est fait, et le bilan le dit', r.returncode == 1 and '1 à reprendre' in r.stdout and 'build 89' in r.stdout, r.stdout + r.stderr)
locales = sorted(x['attributes']['locale'] for x in de('appStoreVersionLocalizations', appStoreVersion=v))
verifie('cinq localisations (les quatre, plus en-US déjà là)', locales == ['en-GB', 'en-US', 'es-ES', 'fr-FR', 'it'], locales)
t = {x['attributes']['locale']: x['attributes'] for x in de('appStoreVersionLocalizations', appStoreVersion=v)}
verifie('chaque langue a son texte ; en-US a l’anglais', t['en-US']['description'] == t['en-GB']['description'] and t['fr-FR']['description'].startswith("Chatmelier, c'est") and t['it']['keywords'].startswith('vino'))
verifie('sous-titres', sorted(x['attributes'].get('subtitle', '') for x in de('appInfoLocalizations', appInfo=info))[0].startswith('A sommelier'))
ens = de('appScreenshotSets'); verifie('dix ensembles de captures, huit images chacun, dans l’ordre', len(ens) == 10 and all(
    [x['attributes']['fileName'] for x in sorted(de('appScreenshots', appScreenshotSet=e['id']), key=lambda x: x['rang'])] == [f'{k}_x.png' for k in range(1, 9)] for e in ens))
verifie('version 1.16.0, publication manuelle', R[('appStoreVersions', v)]['attributes']['versionString'] == '1.16.0' and R[('appStoreVersions', v)]['attributes']['releaseType'] == 'MANUAL')
verifie('catégories', R[('appInfos', info)]['liens'].get('primaryCategory') == 'FOOD_AND_DRINK' and R[('appInfos', info)]['liens'].get('secondaryCategory') == 'LIFESTYLE')
verifie('notes pour l’examinateur', 'Guideline 1.2' in de('appStoreReviewDetails', appStoreVersion=v)[0]['attributes']['notes'])
neuf('builds', {'version': '89', 'processingState': 'VALID'})
r = fiche(); verifie('relancé, build arrivé : tout est vert, aucune capture renvoyée', r.returncode == 0 and captures_en_place(r) == 10 and 'notes pour l’examinateur : déjà en place' in r.stdout and not any('appScreenshots' in c for _, c in ECRITURES), r.stdout)
verifie('le build 89 est choisi', R[('appStoreVersions', v)]['liens'].get('build', '').startswith('buil'))
(tmp / 'captures/iphone_6.9/fr/1_x.png').write_bytes(os.urandom(777))
r = fiche(); verifie('une image changée : ce seul ensemble est renvoyé, et reste à huit', r.returncode == 0 and captures_en_place(r) == 9 and all(len(de('appScreenshots', appScreenshotSet=e['id'])) == 8 for e in ens), r.stdout)
panne.update(chemin='PATCH /v1/appInfos/', code=409, fois=1)
r = fiche(); verifie('un refus d’Apple n’arrête pas le reste', r.returncode == 1 and 'refus simulé' in r.stdout and 'build 89 choisi' in r.stdout, r.stdout)
panne.update(chemin='PATCH /v1/appInfos/', code=503, fois=2)
r = fiche(); verifie('une panne passagère est rejouée', r.returncode == 0, r.stdout)
R[('appStoreVersions', v)]['attributes']['appVersionState'] = 'WAITING_FOR_REVIEW'
r = fiche(); verifie('déjà chez l’examinateur : rien n’est écrit', r.returncode != 0 and not ECRITURES, r.stdout + r.stderr)
R[('appStoreVersions', v)]['attributes']['appVersionState'] = 'READY_FOR_DISTRIBUTION'
R[('appInfos', info)]['attributes']['state'] = 'READY_FOR_DISTRIBUTION'; neuf('appInfos', {'state': 'PREPARE_FOR_SUBMISSION'}, app=app)
r = fiche(); verifie('version d’avant déjà en vente : une nouvelle version est ouverte', len(de('appStoreVersions', app=app)) == 2, r.stdout)
print('✅ app_store : tout est passé')
