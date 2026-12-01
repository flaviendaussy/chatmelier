#!/usr/bin/env python3
"""Le déploiement Supabase de `.github/workflows/supabase-deploy.yml`, étape par étape.

    supabase_deploiement.py plan                  essai à blanc, et refus de tout ce qui n'est pas « à venir »
    supabase_deploiement.py pousser               applique ce plan, puis vérifie que l'historique l'a retenu
    supabase_deploiement.py controler [--bloquant]   l'état de la base (tool/ci/controle_de_la_base.sql)
    supabase_deploiement.py fonctions all|a,b     déploie, puis vérifie : active, verify_jwt, démarre

Depuis la racine du dépôt, projet lié (`supabase link`). Le mot de passe et le jeton viennent de l'environnement
(SUPABASE_DB_PASSWORD, SUPABASE_ACCESS_TOKEN) et ne s'impriment jamais : les journaux du dépôt sont publics.

L'HISTORIQUE. La base retient les migrations qu'un `db push` a envoyées (`supabase_migrations.schema_migrations`). Neuf
très anciennes y sont, posées ainsi en août 2026 ; toutes les autres jusqu'à la 080 ont été collées à la main, et n'y sont
pas. La CLI refuse de pousser quand l'historique cite une migration absente de `supabase/migrations/` : on en remet une
copie, le temps de l'exécution seulement, pour celles-là et elles seules. Déjà dans l'historique, elles ne se rejouent
pas ; et rien n'est écrit dans l'historique de la production pour le « réparer ».
"""
import json
import os
import pathlib
import re
import shlex
import subprocess
import sys
import time
import urllib.error
import urllib.request

RACINE = pathlib.Path(__file__).resolve().parents[2]
MIGRATIONS = RACINE / 'supabase' / 'migrations'
ARCHIVE = RACINE / 'supabase' / 'migrations_archive'
FONCTIONS = RACINE / 'supabase' / 'functions'
MORTES = {'generate-embedding', 'visual-match'}  # l'app ne les appelle plus : on ne les redéploie pas
PLACEE = '_deja_dans_l_historique.sql'

SUPABASE = shlex.split(os.environ.get('SUPABASE', 'supabase'))
CIBLE = os.environ.get('CIBLE', '--remote')
PROJET = os.environ.get('PROJET', '')
MOT_DE_PASSE = os.environ.get('SUPABASE_DB_PASSWORD', '')


def taire(texte):
    for secret in (MOT_DE_PASSE, os.environ.get('SUPABASE_ACCESS_TOKEN', '')):
        if len(secret) > 3:
            texte = texte.replace(secret, '•••')
    return re.sub(r'(postgres(?:ql)?://[^:@/\s]+):[^@\s]+@', r'\1:•••@', texte)


def echouer(phrase):
    print(f'❌ {phrase}')
    resumer(f'\n❌ **{phrase}**\n')
    sys.exit(1)


def resumer(texte):
    fichier = os.environ.get('GITHUB_STEP_SUMMARY')
    if fichier:
        with open(fichier, 'a', encoding='utf-8') as f:
            f.write(texte + '\n')


def cli(*args, cible=True, secret=False, texte=False):
    """Une commande de la CLI ; rend son JSON (ou vrai, avec [texte], en laissant sa sortie s'afficher)."""
    commande = [*SUPABASE, *args, '--agent', 'no']
    if cible:
        commande.append(CIBLE)
    if secret and MOT_DE_PASSE:
        commande += ['--password', MOT_DE_PASSE]
    if not texte:
        commande += ['--output-format', 'json']
    r = subprocess.run(commande, cwd=RACINE, capture_output=True, text=True)
    if texte:
        print(taire(r.stdout + r.stderr).rstrip(), flush=True)
        if r.returncode:
            echouer(f"« supabase {' '.join(args[:2])} » a échoué (code {r.returncode}).")
        return True
    lu = {}
    # Selon la commande, la CLI écrit son JSON sur une ligne ou sur plusieurs.
    for brut in (r.stdout.strip(), r.stdout.strip().split('\n')[-1]):
        try:
            lu = json.loads(brut)
            break
        except ValueError:
            continue
    erreur = lu if isinstance(lu, dict) and lu.get('_tag') == 'Error' else {}
    if r.returncode or erreur:
        detail = (erreur.get('error') or {}).get('message')
        print(taire(r.stderr)[-1500:])
        echouer(f"« supabase {' '.join(args[:2])} » : {taire(detail or 'échec sans message')} (code {r.returncode}).")
    return lu


def version(nom):
    return nom.split('_')[0]


def a_nous():
    """Les migrations du dépôt, sans celles qu'on a placées pour l'historique."""
    return {f.name for f in MIGRATIONS.glob('*.sql') if not f.name.endswith(PLACEE)}


def historique():
    lu = cli('migration', 'list', secret=True)
    if 'migrations' not in lu:
        echouer('la CLI ne rend plus la liste des migrations sous la forme attendue : rien n’a été fait.')
    return lu['migrations']


def placer(liste):
    """Une copie, pour ce passage, de ce que l'historique cite et que le dépôt n'a plus dans `migrations/`."""
    placees = []
    for m in liste:
        v = m.get('remote') or ''
        if not v or m.get('local'):
            continue
        if not re.fullmatch(r'\d{1,20}', v):
            echouer(f'l’historique cite une version inattendue ({v!r}).')
        (MIGRATIONS / f'{v}{PLACEE}').write_text(
            '-- Déjà dans l’historique de la base : présente pour la CLI, jamais rejouée, jamais versée au dépôt.\n', encoding='utf-8')
        placees.append(v)
    return placees


def planifier():
    nous = a_nous()
    archivees = {version(f.name) for f in ARCHIVE.glob('*.sql')}
    if {version(n) for n in nous} & archivees:
        echouer('une migration est à la fois dans l’archive et dans supabase/migrations/.')
    liste = historique()
    placees = placer(liste)
    connues = {m['remote'] for m in liste if m.get('remote')}
    attendues = sorted(n for n in nous if version(n) not in connues)
    lu = cli('db', 'push', '--dry-run', '--include-all', '--skip-vault', '--yes', secret=True)
    if lu.get('dryRun') is not True or not isinstance(lu.get('migrations'), list):
        echouer('la CLI ne rend plus son essai à blanc sous la forme attendue : rien n’a été fait.')
    prevues = sorted(pathlib.PurePath(m).name for m in lu['migrations'])
    interdites = [m for m in prevues if version(m) in archivees or m.endswith(PLACEE)]
    if interdites:
        echouer(f"le plan rejouerait des migrations déjà en production : {', '.join(interdites)}. Rien n’a été fait.")
    if prevues != attendues:
        echouer(f'le plan de la CLI ({prevues}) n’est pas celui du dépôt ({attendues}). Rien n’a été fait.')
    if lu.get('seeds') or lu.get('roles'):
        echouer('le plan toucherait aussi aux données d’essai ou aux rôles. Rien n’a été fait.')
    return prevues, placees, len(connues)


def plan():
    prevues, placees, n = planifier()
    print(f"Historique de la base : {n} migration(s)" + (f", dont {len(placees)} archivée(s) ({placees[0]} à {placees[-1]})" if placees else ''))
    print('À appliquer :' if prevues else 'Rien à appliquer : la base est à jour.')
    for m in prevues:
        print('  •', m)
    resumer('### Migrations à appliquer\n' + ('\n'.join(f'- `{m}`' for m in prevues) if prevues else 'Aucune : la base est à jour.'))


def pousser():
    prevues, _, _ = planifier()
    if not prevues:
        print('Rien à appliquer : la base est à jour.')
        resumer('\nBase déjà à jour : rien n’a été appliqué.')
        return
    cli('db', 'push', '--include-all', '--skip-vault', '--yes', secret=True, texte=True)
    connues = {m['remote'] for m in historique() if m.get('remote')}
    manquent = [m for m in prevues if version(m) not in connues]
    if manquent:
        echouer(f"après l'envoi, l'historique ne retient pas : {', '.join(manquent)}.")
    print(f'✅ {len(prevues)} migration(s) appliquée(s) et retenue(s).')
    resumer('\n### Appliquées\n' + '\n'.join(f'- ✅ `{m}`' for m in prevues))


def lignes(lu):
    """Les lignes d'un `db query`, sous l'une des formes que la CLI leur donne."""
    if isinstance(lu, list):
        return lu
    for cle in ('rows', 'result', 'data'):
        if isinstance(lu.get(cle), list):
            return lu[cle]
    return []


def controler(bloquant):
    lu = lignes(cli('db', 'query', '--read-only', '-f', 'tool/ci/controle_de_la_base.sql'))
    if not lu:
        echouer('le contrôle de la base n’a rien rendu.')
    resumer('\n### État de la base\n| Point | État |\n|---|---|')
    mauvais = 0
    for l in lu:
        point, etat = str(l.get('point')), str(l.get('etat'))
        mauvais += etat != 'tout est en place'
        print(f'{point:<36} {etat}')
        resumer(f'| {point} | {etat} |')
    print(f'{len(lu) - mauvais} point(s) sur {len(lu)} en place.')
    if mauvais and bloquant:
        echouer(f'{mauvais} point(s) à regarder après le déploiement.')


def verify_jwt():
    """Ce que dit supabase/config.toml, fonction par fonction."""
    reglages, courante = {}, None
    for ligne in (RACINE / 'supabase' / 'config.toml').read_text(encoding='utf-8').splitlines():
        m = re.match(r'\s*\[(.+?)\]', ligne)
        if m:
            f = re.fullmatch(r'functions\.([a-z0-9-]+)', m.group(1))
            courante = f.group(1) if f else None
        elif courante and (v := re.match(r'\s*verify_jwt\s*=\s*(true|false)', ligne)):
            reglages[courante] = v.group(1) == 'true'
    return reglages


def demarre(nom):
    """La fonction répond-elle ? OPTIONS passe avant la vérification du jeton, et la fait démarrer."""
    for essai in range(4):
        try:
            demande = urllib.request.Request(f'https://{PROJET}.supabase.co/functions/v1/{nom}', method='OPTIONS',
                                             headers={'Origin': 'https://chatmelier.github.io', 'Access-Control-Request-Method': 'POST'})
            with urllib.request.urlopen(demande, timeout=25) as r:
                return r.status
        except urllib.error.HTTPError as e:
            if e.code < 500 and e.code != 404:
                return e.code
            etat = e.code
        except OSError:
            etat = 0
        time.sleep(4 * (essai + 1))
    return etat


def deployer(voulues):
    actives = sorted(d.name for d in FONCTIONS.iterdir() if (d / 'index.ts').is_file() and d.name != '_shared' and d.name not in MORTES)
    demandees = actives if voulues.strip() == 'all' else [f.strip() for f in voulues.split(',') if f.strip()]
    inconnues = [f for f in demandees if f not in actives]
    if inconnues:
        echouer(f"fonction(s) inconnue(s) : {', '.join(inconnues)}. Actives : {', '.join(actives)}.")
    reglages = verify_jwt()
    sans = [f for f in demandees if f not in reglages]
    if sans:
        echouer(f"verify_jwt n'est pas écrit dans supabase/config.toml pour : {', '.join(sans)}.")
    for f in demandees:
        print(f'▸ {f} (verify_jwt = {str(reglages[f]).lower()})', flush=True)
        cli('functions', 'deploy', f, '--use-api', '--yes', f'--remote={PROJET}', cible=False, texte=True)
    lu = cli('functions', 'list', f'--remote={PROJET}', cible=False)
    distantes = {f.get('slug') or f.get('name'): f for f in (lu.get('functions') if isinstance(lu, dict) else lu) or []}
    resumer('\n### Fonctions\n| Fonction | Version | verify_jwt | Répond |\n|---|---|---|---|')
    mauvaises = []
    for f in demandees:
        d = distantes.get(f) or {}
        jeton = d.get('verify_jwt', d.get('verifyJwt'))
        statut = demarre(f)
        bon = str(d.get('status', '')).upper() == 'ACTIVE' and jeton is reglages[f] and statut and statut < 500 and statut != 404
        if not bon:
            mauvaises.append(f)
        print(f"{'✅' if bon else '❌'} {f:<24} v{d.get('version', '?')} {d.get('status', 'absente')} verify_jwt={jeton} réponse={statut}")
        resumer(f"| {'✅' if bon else '❌'} {f} | {d.get('version', '?')} | {jeton} | {statut} |")
    if mauvaises:
        echouer(f"à regarder : {', '.join(mauvaises)}.")


if __name__ == '__main__':
    geste = sys.argv[1] if len(sys.argv) > 1 else ''
    if geste == 'plan':
        plan()
    elif geste == 'pousser':
        pousser()
    elif geste == 'controler':
        controler('--bloquant' in sys.argv)
    elif geste == 'fonctions' and len(sys.argv) > 2:
        deployer(sys.argv[2])
    else:
        sys.exit(__doc__)
