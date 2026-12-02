"""L'API App Store Connect, sans dépendance : le jeton ES256 est signé par openssl.

Les trois secrets viennent de l'environnement (secrets du dépôt, jamais un fichier du dépôt) :
APP_STORE_CONNECT_ISSUER_ID, APP_STORE_CONNECT_KEY_IDENTIFIER, APP_STORE_CONNECT_PRIVATE_KEY.
Rien de secret n'est imprimé : ni le jeton, ni les en-têtes, ni les adresses d'envoi signées.
"""
import base64, json, os, subprocess, tempfile, time, urllib.error, urllib.parse, urllib.request

BASE = os.environ.get('ASC_BASE', 'https://api.appstoreconnect.apple.com')


class ErreurApple(Exception):
    def __init__(self, statut, erreurs):
        self.statut, self.erreurs = statut, erreurs
        super().__init__(' ; '.join(f"{e.get('code', '?')} : {e.get('detail') or e.get('title') or ''}" for e in erreurs)
                         or f'HTTP {statut}')


def _b64(octets):
    return base64.urlsafe_b64encode(octets).rstrip(b'=').decode()


def _signature_brute(der):
    """ES256 veut r‖s sur 64 octets ; openssl rend une suite DER de deux entiers."""
    assert der[0] == 0x30
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    morceaux = []
    for _ in range(2):
        assert der[i] == 0x02
        n = der[i + 1]
        morceaux.append(der[i + 2:i + 2 + n].lstrip(b'\0').rjust(32, b'\0'))
        i += 2 + n
    return b''.join(morceaux)


class Apple:
    def __init__(self):
        self.emetteur = os.environ['APP_STORE_CONNECT_ISSUER_ID'].strip()
        self.cle_id = os.environ['APP_STORE_CONNECT_KEY_IDENTIFIER'].strip()
        # Un secret collé peut porter des « \n » écrits en toutes lettres.
        self._cle = os.environ['APP_STORE_CONNECT_PRIVATE_KEY'].strip().replace('\\n', '\n') + '\n'
        self._jeton, self._jusqua = None, 0

    def _jeton_valide(self):
        if time.time() > self._jusqua - 120:
            maintenant = int(time.time())
            tete = _b64(json.dumps({'alg': 'ES256', 'kid': self.cle_id, 'typ': 'JWT'}).encode())
            corps = _b64(json.dumps({'iss': self.emetteur, 'iat': maintenant - 30, 'exp': maintenant + 1080,
                                     'aud': 'appstoreconnect-v1'}).encode())
            a_signer = f'{tete}.{corps}'.encode()
            with tempfile.NamedTemporaryFile('w', suffix='.p8') as f:
                os.chmod(f.name, 0o600)
                f.write(self._cle)
                f.flush()
                r = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', f.name], input=a_signer, capture_output=True)
            if r.returncode:
                raise SystemExit("La clé APP_STORE_CONNECT_PRIVATE_KEY n'est pas lisible par openssl.")
            self._jeton = f'{a_signer.decode()}.{_b64(_signature_brute(r.stdout))}'
            self._jusqua = maintenant + 1080
        return self._jeton

    def __call__(self, methode, chemin, corps=None, **filtres):
        if filtres:
            chemin += '?' + urllib.parse.urlencode(filtres)
        url = chemin if chemin.startswith('http') else BASE + chemin
        donnees = None if corps is None else json.dumps({'data': corps}).encode()
        for essai in range(5):
            demande = urllib.request.Request(url, data=donnees, method=methode, headers={
                'Authorization': f'Bearer {self._jeton_valide()}', 'Content-Type': 'application/json'})
            try:
                with urllib.request.urlopen(demande, timeout=60) as rep:
                    texte = rep.read()
                    return json.loads(texte) if texte else {}
            except urllib.error.HTTPError as e:
                # 429 et 5xx passent ; le reste est une réponse.
                if e.code in (429, 500, 502, 503, 504) and essai < 4 and methode in ('GET', 'PATCH', 'DELETE'):
                    time.sleep(float(os.environ.get('ASC_ATTENTE', 2)) * 2 ** essai)
                    continue
                try:
                    erreurs = json.loads(e.read()).get('errors', [])
                except ValueError:
                    erreurs = []
                raise ErreurApple(e.code, erreurs) from None
            except urllib.error.URLError as e:
                if essai == 4 or methode == 'POST':
                    raise ErreurApple(0, [{'code': 'RESEAU', 'detail': str(e.reason)}]) from None
                time.sleep(float(os.environ.get('ASC_ATTENTE', 2)) * 2 ** essai)

    def tout(self, chemin, **filtres):
        """Toutes les pages d'une liste."""
        page, resultat = self('GET', chemin, **filtres), []
        while True:
            resultat += page.get('data') or []
            suite = (page.get('links') or {}).get('next')
            if not suite:
                return resultat
            page = self('GET', suite)


def ressource(type_, attributs=None, id_=None, **liens):
    r = {'type': type_}
    if id_:
        r['id'] = id_
    if attributs:
        r['attributes'] = attributs
    if liens:
        r['relationships'] = {nom: {'data': {'type': t, 'id': i}} for nom, (t, i) in liens.items()}
    return r
