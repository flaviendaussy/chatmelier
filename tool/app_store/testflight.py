"""Donne un build déjà envoyé aux testeurs externes de TestFlight (« promouvoir la 90 »).

    python3 tool/app_store/testflight.py 90

Attend qu'Apple ait traité le build (jusqu'à 30 min), l'ajoute à chaque groupe externe de l'app, écrit
« Ce qu'il faut tester » (les notes du Play Store, en français et en anglais) et le soumet à l'examen bêta
d'Apple. Rien vers l'App Store. N'imprime ni secret ni adresse de testeur. Clés : les mêmes secrets que
fiche.py (APP_STORE_CONNECT_*).
"""
import pathlib
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from api import Apple, ErreurApple, ressource  # noqa: E402

IDENTIFIANT = 'com.chatmelier.chatmelier'
DEPOT = pathlib.Path(__file__).resolve().parents[2]


def arreter(message, code=1):
    print(f'❌ {message}')
    sys.exit(code)


def a_tester():
    fr = (DEPOT / 'app/android/whatsnew/whatsnew-fr-FR').read_text(encoding='utf-8').strip()
    en = (DEPOT / 'app/android/whatsnew/whatsnew-en-GB').read_text(encoding='utf-8').strip()
    return {'fr-FR': fr, 'en-US': en}


def main():
    if len(sys.argv) < 2 or not sys.argv[1].isdigit():
        arreter('usage : testflight.py <numéro de build>')
    numero = sys.argv[1]
    apple = Apple()
    apps = [x for x in apple.tout('/v1/apps', **{'filter[bundleId]': IDENTIFIANT, 'limit': 50})
            if x['attributes']['bundleId'] == IDENTIFIANT]
    if not apps:
        arreter('app introuvable sur App Store Connect')
    app = apps[0]['id']

    # 1. Le build, traité par Apple.
    build = None
    for _ in range(60):
        trouves = apple.tout('/v1/builds', **{'filter[app]': app, 'filter[version]': numero, 'limit': 10})
        if trouves:
            build = trouves[0]
            etat = build['attributes'].get('processingState')
            if etat == 'VALID':
                break
            if etat in ('FAILED', 'INVALID'):
                arreter(f'Apple a refusé le build {numero} ({etat})')
        print(f'… build {numero} : {build["attributes"].get("processingState") if build else "pas encore visible"}, nouvel essai dans 30 s')
        time.sleep(30)
    else:
        arreter(f'build {numero} toujours pas prêt après 30 minutes')
    print(f'✓ build {numero} traité par Apple')

    # 2. Les groupes externes.
    groupes = [g for g in apple.tout(f'/v1/apps/{app}/betaGroups', limit=50) if not g['attributes'].get('isInternalGroup')]
    if not groupes:
        arreter('aucun groupe de testeurs externes dans TestFlight : en créer un (TestFlight → Tests externes → +)', 2)
    for g in groupes:
        try:
            apple('POST', f'/v1/betaGroups/{g["id"]}/relationships/builds', [{'type': 'builds', 'id': build['id']}])
        except ErreurApple as e:
            if e.args and e.args[0] != 409:
                raise
        print(f'✓ build {numero} ajouté au groupe « {g["attributes"].get("name")} »')

    # 3. Ce qu'il faut tester.
    existantes = {x['attributes'].get('locale'): x['id'] for x in apple.tout(f'/v1/builds/{build["id"]}/betaBuildLocalizations')}
    for langue, texte in a_tester().items():
        try:
            if langue in existantes:
                apple('PATCH', f'/v1/betaBuildLocalizations/{existantes[langue]}',
                      ressource('betaBuildLocalizations', {'whatsNew': texte}, id_=existantes[langue]))
            else:
                apple('POST', '/v1/betaBuildLocalizations',
                      ressource('betaBuildLocalizations', {'locale': langue, 'whatsNew': texte}, build=('builds', build['id'])))
            print(f'✓ « Ce qu\'il faut tester » ({langue})')
        except ErreurApple as e:
            print(f'⚠️ « Ce qu\'il faut tester » ({langue}) non posé : {e}')

    # 4. L'examen bêta d'Apple.
    try:
        apple('POST', '/v1/betaAppReviewSubmissions', ressource('betaAppReviewSubmissions', build=('builds', build['id'])))
        print('✓ soumis à l\'examen bêta d\'Apple')
    except ErreurApple as e:
        if not (e.args and e.args[0] == 409):
            arreter(f'soumission à l\'examen bêta refusée : {e}')
        print('✓ déjà soumis à l\'examen bêta')
    etat = (apple('GET', f'/v1/builds/{build["id"]}/betaAppReviewSubmission').get('data') or {}).get('attributes', {}).get('betaReviewState')
    print(f'✅ build {numero} donné aux testeurs externes ; examen bêta : {etat or "inconnu"}. Ils le reçoivent dès qu\'Apple l\'accepte.')


if __name__ == '__main__':
    main()
