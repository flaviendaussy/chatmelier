#!/usr/bin/env python3
"""Dépose la fiche de l'App Store : textes, catégories, captures, build, notes pour l'examinateur.

    python3 tool/app_store/fiche.py --captures <dossier>     (lancé par .github/workflows/fiche.yml)

Ne soumet rien, ne publie rien, ne touche ni aux prix, ni aux pays, ni à la confidentialité, ni à l'âge, ni au
compte de démonstration : ces réponses sont à Flavien. Se relance sans risque : ce qui est déjà en place ne bouge
pas (les captures se comparent par leur empreinte). Une étape qui échoue n'arrête pas les autres ; le bilan les dit.
"""
import argparse, hashlib, json, os, pathlib, sys, time, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import Apple, ErreurApple, ressource

ICI = pathlib.Path(__file__).resolve().parent
MODIFIABLE = {'PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'}
TAILLES = {'iphone_6.9': 'APP_IPHONE_67', 'iphone_6.3': 'APP_IPHONE_61'}
LIMITES = {'sous_titre': 30, 'promo': 170, 'mots_cles': 100, 'description': 4000}


class Bilan:
    def __init__(self):
        self.faits, self.rates = [], []

    def etape(self, nom, geste):
        try:
            detail = geste()
        except ErreurApple as e:
            self.rates.append(f'{nom} — {e}')
            print(f'❌ {nom} : {e}', flush=True)
            return None
        self.faits.append(nom)
        print(f'✅ {nom}' + (f' : {detail}' if isinstance(detail, str) else ''), flush=True)
        return detail


def langue(locale):
    return locale.split('-')[0]


def verifier(fiche):
    for l, t in fiche['langues'].items():
        for champ, n in LIMITES.items():
            if len(t[champ]) > n:
                sys.exit(f'{l} · {champ} : {len(t[champ])} caractères pour {n}.')
    if len(fiche['notes']) > 4000:
        sys.exit('Les notes pour l’examinateur dépassent 4000 caractères.')


def etat_version(v):
    return v['attributes'].get('appVersionState') or v['attributes'].get('appStoreState')


def locales_voulues(fiche, existantes):
    """Les quatre langues, plus toute variante déjà présente (« en-US » reçoit l'anglais)."""
    return sorted({t['locale'] for t in fiche['langues'].values()} | {l for l in existantes if langue(l) in fiche['langues']})


def deposer_captures(apple, loc_version, dossier_langue, type_ecran):
    fichiers = sorted(dossier_langue.glob('*.png'))
    if not 1 <= len(fichiers) <= 10:
        raise ErreurApple(0, [{'code': 'CAPTURES', 'detail': f'{len(fichiers)} image(s) dans {dossier_langue}'}])
    sommes = {f: hashlib.md5(f.read_bytes()).hexdigest() for f in fichiers}
    ensembles = [s for s in apple.tout(f'/v1/appStoreVersionLocalizations/{loc_version}/appScreenshotSets', limit=50)
                 if s['attributes']['screenshotDisplayType'] == type_ecran]
    if ensembles:
        ensemble = ensembles[0]['id']
    else:
        ensemble = apple('POST', '/v1/appScreenshotSets', ressource(
            'appScreenshotSets', {'screenshotDisplayType': type_ecran},
            appStoreVersionLocalization=('appStoreVersionLocalizations', loc_version)))['data']['id']
    la = apple.tout(f'/v1/appScreenshotSets/{ensemble}/appScreenshots', limit=50)
    if [s['attributes'].get('sourceFileChecksum') for s in la] == [sommes[f] for f in fichiers] and all(
            (s['attributes'].get('assetDeliveryState') or {}).get('state') in ('COMPLETE', 'UPLOAD_COMPLETE') for s in la):
        return 'déjà en place'
    # Les nouvelles d'abord : si l'envoi casse en route, les anciennes sont encore là. Dix au plus par
    # ensemble, en comptant les anciennes : on ne retire d'avance que ce qui gênerait.
    trop = max(0, len(la) + len(fichiers) - 10)
    for s in la[:trop]:
        apple('DELETE', f"/v1/appScreenshots/{s['id']}")
    neuves = []
    for f in fichiers:
        octets = f.read_bytes()
        r = apple('POST', '/v1/appScreenshots', ressource(
            'appScreenshots', {'fileName': f.name, 'fileSize': len(octets)},
            appScreenshotSet=('appScreenshotSets', ensemble)))['data']
        for op in r['attributes']['uploadOperations']:
            morceau = octets[op['offset']:op['offset'] + op['length']]
            envoi = urllib.request.Request(op['url'], data=morceau, method=op['method'],
                                           headers={h['name']: h['value'] for h in op.get('requestHeaders') or []})
            for essai in range(4):
                try:
                    with urllib.request.urlopen(envoi, timeout=120):
                        break
                except OSError as e:
                    if essai == 3:
                        # L'adresse d'envoi est signée : on ne l'imprime pas.
                        raise ErreurApple(0, [{'code': 'ENVOI', 'detail': f'{f.name} : {type(e).__name__}'}]) from None
                    time.sleep(float(os.environ.get('ASC_ATTENTE', 2)) * 2 ** essai)
        apple('PATCH', f"/v1/appScreenshots/{r['id']}", ressource(
            'appScreenshots', {'uploaded': True, 'sourceFileChecksum': sommes[f]}, id_=r['id']))
        neuves.append(r['id'])
    for s in la[trop:]:
        apple('DELETE', f"/v1/appScreenshots/{s['id']}")
    attente = float(os.environ.get('ASC_ATTENTE', 2))
    for ident in neuves:
        for _ in range(90):
            etat = apple('GET', f'/v1/appScreenshots/{ident}')['data']['attributes'].get('assetDeliveryState') or {}
            if etat.get('state') == 'COMPLETE':
                break
            if etat.get('state') == 'FAILED':
                raise ErreurApple(0, [{'code': 'CAPTURE', 'detail': str(etat.get('errors'))}])
            time.sleep(attente)
        else:
            raise ErreurApple(0, [{'code': 'CAPTURE', 'detail': 'Apple n’a pas fini de traiter une image : relancer plus tard.'}])
    apple('PATCH', f'/v1/appScreenshotSets/{ensemble}/relationships/appScreenshots',
          [{'type': 'appScreenshots', 'id': i} for i in neuves])
    return f'{len(neuves)} images'


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--captures', help='dossier qui contient iphone_6.9/<langue>/ et iphone_6.3/<langue>/')
    a.add_argument('--sans-textes', action='store_true')
    a.add_argument('--build', default=None, help='numéro du build à choisir (par défaut : celui de app/pubspec.yaml)')
    a.add_argument('--sans-build', action='store_true', help='ne pas choisir le build (pas encore traité par Apple)')
    o = a.parse_args()
    fiche = json.loads((ICI / 'fiche.json').read_text())
    verifier(fiche)
    version, build = (ICI.parents[1] / 'app/pubspec.yaml').read_text().split('\nversion: ')[1].split()[0].split('+')
    build = o.build or build
    apple, b = Apple(), Bilan()

    apps = [x for x in apple.tout('/v1/apps', **{'filter[bundleId]': fiche['identifiant'], 'limit': 50})
            if x['attributes']['bundleId'] == fiche['identifiant']]
    if len(apps) != 1:
        sys.exit(f"❌ {len(apps)} app(s) {fiche['identifiant']} visibles avec cette clé.")
    app = apps[0]['id']
    print(f"App {apps[0]['attributes']['name']} · langue principale {apps[0]['attributes']['primaryLocale']} · {version} ({build})")

    # La version d'abord : si elle est déjà chez l'examinateur, on ne touche à rien.
    versions = apple.tout(f'/v1/apps/{app}/appStoreVersions', **{'filter[platform]': 'IOS', 'limit': 50})
    en_cours = [v for v in versions if etat_version(v) in ('WAITING_FOR_REVIEW', 'IN_REVIEW', 'READY_FOR_REVIEW', 'PENDING_APPLE_RELEASE',
                                                           'PENDING_DEVELOPER_RELEASE', 'PROCESSING_FOR_DISTRIBUTION')]
    if en_cours:
        sys.exit(f"⏸️  La version {en_cours[0]['attributes']['versionString']} est « {etat_version(en_cours[0])} » : rien n'a été modifié.")
    ouvertes = [v for v in versions if etat_version(v) in MODIFIABLE]
    champs = {'versionString': version, 'copyright': fiche['copyright'], 'releaseType': 'MANUAL'}
    if ouvertes:
        v = ouvertes[0]['id']
        b.etape(f'version {version}, publication manuelle', lambda: apple('PATCH', f'/v1/appStoreVersions/{v}', ressource('appStoreVersions', champs, id_=v)) and None)
    else:
        v = apple('POST', '/v1/appStoreVersions', ressource('appStoreVersions', {**champs, 'platform': 'IOS'}, app=('apps', app)))['data']['id']
        print(f'✅ version {version} créée')

    textes = {t['locale']: t for t in fiche['langues'].values()}
    def texte(locale):
        return textes.get(locale) or fiche['langues'][langue(locale)]

    if not o.sans_textes:
        infos = apple.tout(f'/v1/apps/{app}/appInfos')
        info = next((i for i in infos if (i['attributes'].get('state') or i['attributes'].get('appStoreState')) in MODIFIABLE), None)
        if info is None:
            b.rates.append('informations sur l’app : aucune fiche modifiable')
        else:
            i = info['id']
            b.etape('catégories', lambda: apple('PATCH', f'/v1/appInfos/{i}', ressource(
                'appInfos', id_=i, primaryCategory=('appCategories', fiche['categorie']),
                secondaryCategory=('appCategories', fiche['categorie_2']))) and None)
            la = {l['attributes']['locale']: l['id'] for l in apple.tout(f'/v1/appInfos/{i}/appInfoLocalizations', limit=50)}
            for locale in locales_voulues(fiche, la):
                t = texte(locale)
                at = {'subtitle': t['sous_titre'], 'privacyPolicyUrl': fiche['confidentialite']}
                def geste(locale=locale, at=at):
                    if locale in la:
                        apple('PATCH', f'/v1/appInfoLocalizations/{la[locale]}', ressource('appInfoLocalizations', at, id_=la[locale]))
                    else:
                        apple('POST', '/v1/appInfoLocalizations', ressource(
                            'appInfoLocalizations', {**at, 'locale': locale, 'name': fiche['nom']}, appInfo=('appInfos', i)))
                b.etape(f'{locale} · sous-titre', geste)

    def locs():
        return {l['attributes']['locale']: l['id'] for l in apple.tout(f'/v1/appStoreVersions/{v}/appStoreVersionLocalizations', limit=50)}
    la_v = locs()
    for locale in locales_voulues(fiche, la_v):
        t = texte(locale)
        at = {'description': t['description'], 'keywords': t['mots_cles'], 'promotionalText': t['promo'],
              'supportUrl': fiche['assistance'], 'marketingUrl': fiche['site']}
        if locale not in la_v or not o.sans_textes:
            def geste(locale=locale, at=at):
                if locale in la_v:
                    apple('PATCH', f'/v1/appStoreVersionLocalizations/{la_v[locale]}', ressource('appStoreVersionLocalizations', at, id_=la_v[locale]))
                else:
                    apple('POST', '/v1/appStoreVersionLocalizations', ressource(
                        'appStoreVersionLocalizations', {**at, 'locale': locale}, appStoreVersion=('appStoreVersions', v)))
            b.etape(f'{locale} · description, mots-clés, texte promotionnel, adresses', geste)

    if o.captures:
        la_v = locs()
        for locale in locales_voulues(fiche, la_v):
            for dossier, ecran in TAILLES.items():
                if locale in la_v:
                    b.etape(f'{locale} · captures {dossier}', lambda locale=locale, dossier=dossier, ecran=ecran: deposer_captures(
                        apple, la_v[locale], pathlib.Path(o.captures) / dossier / langue(locale), ecran))

    if not o.sans_textes:
        def notes():
            try:
                d = apple('GET', f'/v1/appStoreVersions/{v}/appStoreReviewDetail').get('data')
            except ErreurApple as e:
                if e.statut != 404:
                    raise
                d = None
            if d and (d.get('attributes') or {}).get('notes') == fiche['notes']:
                return 'déjà en place'
            if d:
                # Une fois créée, Apple ne la modifie qu'avec les coordonnées de contact (les vôtres), qu'on ne dépose pas.
                apple('PATCH', f"/v1/appStoreReviewDetails/{d['id']}", ressource('appStoreReviewDetails', {'notes': fiche['notes']}, id_=d['id']))
            else:
                apple('POST', '/v1/appStoreReviewDetails', ressource(
                    'appStoreReviewDetails', {'notes': fiche['notes']}, appStoreVersion=('appStoreVersions', v)))
        b.etape('notes pour l’examinateur', notes)

    def choisir_build():
        trouves = apple.tout('/v1/builds', **{'filter[app]': app, 'filter[version]': build,
                                              'filter[preReleaseVersion.version]': version, 'limit': 10})
        prets = [x for x in trouves if x['attributes']['processingState'] == 'VALID' and not x['attributes'].get('expired')]
        if not prets:
            raise ErreurApple(0, [{'code': 'BUILD', 'detail': f'le build {build} n’est pas (encore) prêt chez Apple'}])
        apple('PATCH', f'/v1/appStoreVersions/{v}/relationships/build', {'type': 'builds', 'id': prets[0]['id']})
    if not o.sans_build:
        b.etape(f'build {build} choisi', choisir_build)

    print(f'\n{len(b.faits)} étapes faites, {len(b.rates)} à reprendre.')
    for r in b.rates:
        print('  •', r)
    print('\nReste à la main, dans App Store Connect : le statut commerçant, la classification par âge, le prix et les pays, la '
          'confidentialité, le compte de démonstration, vos coordonnées et la pièce jointe, puis « Ajouter pour vérification ».')
    sys.exit(1 if b.rates else 0)


if __name__ == '__main__':
    main()
