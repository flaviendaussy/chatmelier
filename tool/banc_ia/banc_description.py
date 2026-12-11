#!/usr/bin/env python3
"""Banc de la description d'étiquette (11/12) : le code en production contre les repères de la base.

    python3 tool/banc_ia/banc_description.py ~/chatmelier-banc-description
    python3 tool/banc_ia/banc_description.py ~/chatmelier-banc-description --avant origin/master --repetitions 2

Lance deux fois `scan-label` dans l'edge runtime local, contre le VRAI Gemini (la clé est lue dans
l'environnement de la personne qui lance le banc, jamais affichée ni écrite) :
  - « production » : les fonctions de `--avant` (par défaut origin/master, ce qui est déployé) ; la
    description d'un vin à enjeu y monte en réflexion « medium » pour une recherche qui n'a jamais lieu ;
  - « repères » : les fonctions de l'arbre de travail ; la description reste en « low », avec les repères
    de la base de Chatmelier (appellation, cuvée, cépages, élevage, fenêtre de nos règles).
Chaque vin de `vins_description.json` (des vins publics, aucun vin d'utilisateur) est décrit
`--repetitions` fois par variante, par l'étape `description` de la vraie fonction : la suite signée qu'elle
attend est forgée ici avec la clé factice du conteneur.

Le rapport (`rapport.md`) chiffre la durée, le coût réel (jetons au prix de `tarifs_ia`), la stabilité (le
même vin décrit deux fois reçoit-il la même garde ?), l'écart à la fenêtre de nos règles, les cépages hors
repères ; puis vin par vin, les fenêtres et les cépages des deux variantes, à relire en sommelier.
Coût d'un passage complet (24 vins × 2 × 2) : environ 2 €.
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
import statistics
import subprocess
import sys
import tarfile
import tempfile
import time
import unicodedata
import urllib.request
import uuid
from pathlib import Path

ICI = Path(__file__).resolve().parent
DEPOT = ICI.parent.parent
sys.path.insert(0, str(ICI))
from banc import appeler, masquer  # noqa: E402  (même port, même masquage de la clé)

PORT = 9123
PERSONNE = '00000000-0000-0000-0000-00000000a11c'  # l'utilisateur du faux Supabase (mode « banc »)
CLE_FACTICE = 'factice'  # SUPABASE_SERVICE_ROLE_KEY du conteneur : la clé des suites signées


def b64url(octets: bytes) -> str:
    return base64.urlsafe_b64encode(octets).decode().rstrip('=')


def suite_pour(lue: dict) -> str:
    """La suite signée qu'une lecture rendrait (même charge, même HMAC que `signerLaSuite`)."""
    contenu = {'lue': lue, 'sub': PERSONNE, 'jti': str(uuid.uuid4()), 'exp': int(time.time() * 1000) + 600_000}
    charge = b64url(json.dumps(contenu, ensure_ascii=False).encode())
    cle = f'scan-label/suite/{CLE_FACTICE}'.encode()
    return f'{charge}.{b64url(hmac.new(cle, charge.encode(), hashlib.sha256).digest())}'


def fonctions_de(ref: str, dossier: Path) -> Path:
    """Les fonctions telles qu'elles sont dans `ref` (git archive), sans toucher à l'arbre de travail."""
    archive = dossier / 'avant.tar'
    with open(archive, 'wb') as f:
        subprocess.run(['git', 'archive', ref, 'supabase/functions'], cwd=DEPOT, check=True, stdout=f)
    with tarfile.open(archive) as t:
        t.extractall(dossier, filter='data')
    return dossier / 'supabase' / 'functions'


def lancer(fonctions: Path, reglages: dict, journal: Path):
    env = dict(os.environ, FAUX_MODELES_IA=json.dumps(reglages))
    faux = subprocess.Popen([sys.executable, str(ICI / 'faux_serveur.py'), 'banc', str(journal)], env=env)
    subprocess.run(['docker', 'rm', '-f', 'edge-banc'], capture_output=True)
    subprocess.run([
        'docker', 'run', '-d', '--name', 'edge-banc', '--network', 'host',
        '-v', f'{fonctions}:/home/deno/functions:ro',
        '-e', 'SUPABASE_URL=http://127.0.0.1:8765', '-e', 'SUPABASE_ANON_KEY=factice',
        '-e', f'SUPABASE_SERVICE_ROLE_KEY={CLE_FACTICE}',
        # La clé vient de l'environnement (docker -e NOM sans valeur la recopie) : jamais écrite ici.
        '-e', 'GEMINI_API_KEY', '-e', 'GEMINI_BASE_URL',
        'public.ecr.aws/supabase/edge-runtime:v1.74.3', 'start',
        '--main-service', '/home/deno/functions/scan-label', '--port', str(PORT),
    ], check=True, capture_output=True, env=os.environ)
    for _ in range(60):
        try:
            urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{PORT}/', method='OPTIONS'), timeout=1)
            break
        except Exception:
            time.sleep(0.5)
    return faux


def arreter(faux, journal_fonction: Path, entete: str):
    logs = subprocess.run(['docker', 'logs', 'edge-banc'], capture_output=True, text=True)
    with open(journal_fonction, 'a') as f:
        f.write(f'=== {entete} ===\n{masquer(logs.stdout + logs.stderr)}\n')
    subprocess.run(['docker', 'rm', '-f', 'edge-banc'], capture_output=True)
    faux.terminate()


def reperes_de(vins: list) -> list:
    """Les repères de la base pour chaque vin, par le module compilé que le serveur charge."""
    js = DEPOT / 'supabase' / 'functions' / 'scan-label' / 'ancre_du_vin.js'
    code = (f"const fs = await import('node:fs'); await import({json.dumps(js.as_uri())});"
            "const v = JSON.parse(fs.readFileSync(0, 'utf8'));"
            "console.log(JSON.stringify(v.map((x) => JSON.parse(globalThis.ancreDuVin(JSON.stringify(x))))))")
    r = subprocess.run(['node', '--input-type=module', '-e', code], input=json.dumps(vins), capture_output=True,
                       text=True, check=True)
    return json.loads(r.stdout)


def norme(t) -> str:
    t = unicodedata.normalize('NFKD', str(t or '')).encode('ascii', 'ignore').decode().lower()
    return ' '.join(t.replace('-', ' ').split())


def cout_eur(couts: list, prix_entree: float, prix_sortie: float) -> float:
    usd = 0.0
    for c in couts or []:
        u = c.get('usageMetadata') or {}
        usd += (u.get('promptTokenCount') or 0) * prix_entree / 1e6
        usd += ((u.get('candidatesTokenCount') or 0) + (u.get('thoughtsTokenCount') or 0)) * prix_sortie / 1e6
        if c.get('recherche'):
            usd += 0.014 * max(int(c.get('requetes') or 0), 1)
    return usd * 0.92


def fenetre(rep: dict):
    d, f = rep.get('ideal_drinking_start'), rep.get('ideal_drinking_end')
    return (d, f, rep.get('peak_drinking_start'), rep.get('peak_drinking_end')) if d and f else None


def reprendre(chemin: Path):
    """Une réponse déjà obtenue (relancer le banc reprend où il s'est arrêté), ou None : absente, vide, en erreur."""
    try:
        rep = json.loads(chemin.read_text())
    except (OSError, ValueError):
        return None
    return rep if isinstance(rep, dict) and rep.get('tasting_notes') and not rep.get('error') else None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('dossier', type=Path)
    ap.add_argument('--avant', default='origin/master', help='le code en production (une référence git)')
    ap.add_argument('--repetitions', type=int, default=2)
    ap.add_argument('--modele', default='gemini-4-hydrogen', help='le modèle de la description (production : 02/12)')
    ap.add_argument('--prix-entree', type=float, default=1.50, help='$ par million de jetons (tarifs_ia)')
    ap.add_argument('--prix-sortie', type=float, default=7.50)
    ap.add_argument('--vins', type=Path, default=ICI / 'vins_description.json')
    ap.add_argument('--choisis', help='les numéros des vins, par ex. 0-14,21-23 (défaut : tous)')
    a = ap.parse_args()
    if not os.environ.get('GEMINI_API_KEY') and not os.environ.get('GEMINI_BASE_URL'):
        sys.exit('GEMINI_API_KEY absente de l\'environnement : le banc appelle le vrai Gemini.')
    a.dossier.mkdir(parents=True, exist_ok=True)
    tous = json.loads(a.vins.read_text())
    numeros = list(range(len(tous)))
    if a.choisis:
        numeros = sorted({n for bout in a.choisis.split(',') for n in
                          (range(int(bout.split('-')[0]), int(bout.split('-')[1]) + 1) if '-' in bout else [int(bout)])})
    # Les numéros restent ceux de la liste complète : ils nomment les réponses, qu'une reprise retrouve.
    vins = [tous[n] for n in numeros]
    reperes = reperes_de(vins)
    reglages = {'scan_etiquette_description': {'modele': a.modele, 'reflexion': 'low'}}
    resultats = {}
    fichier_durees = a.dossier / 'durees.json'
    durees = json.loads(fichier_durees.read_text()) if fichier_durees.exists() else {}
    with tempfile.TemporaryDirectory() as tmp:
        variantes = [('production', fonctions_de(a.avant, Path(tmp))), ('repères', DEPOT / 'supabase' / 'functions')]
        for nom, fonctions in variantes:
            faux = lancer(fonctions, reglages, a.dossier / f'journal_{norme(nom)}.jsonl')
            resultats[nom] = []
            try:
                precedent = None  # l'heure d'écriture de la réponse d'avant : les appels se suivent un par un
                for i, vin in zip(numeros, vins):
                    essais = []
                    for k in range(a.repetitions):
                        chemin = a.dossier / 'reponses' / norme(nom).replace(' ', '_') / f'{i:02d}_{k}.json'
                        cle = str(chemin.relative_to(a.dossier))
                        deja = reprendre(chemin)
                        if deja is not None:
                            # Reprise après une interruption : la réponse est payée, on la garde. Sa durée vient du
                            # fichier des durées, sinon de l'écart avec la réponse d'avant (banc du 11/12, avant ce fichier).
                            rep, erreur = deja, None
                            ecrite = chemin.stat().st_mtime
                            if precedent is None:
                                avant = chemin.with_name(f'{i:02d}_{k - 1}.json' if k else f'{i - 1:02d}_{a.repetitions - 1}.json')
                                precedent = avant.stat().st_mtime if avant.exists() else None
                            duree = durees.get(cle) or (ecrite - precedent if precedent else float('nan'))
                            precedent = ecrite
                        else:
                            rep, duree, erreur = appeler({'etape': 'description', 'suite': suite_pour(vin), 'languageCode': 'fr'})
                            chemin.parent.mkdir(parents=True, exist_ok=True)
                            chemin.write_text(masquer(json.dumps(rep, ensure_ascii=False, indent=1)))
                            precedent = chemin.stat().st_mtime
                            if not erreur:
                                durees[cle] = round(duree, 1)
                                fichier_durees.write_text(json.dumps(durees, indent=1))
                        essais.append({'duree': round(duree, 1), 'erreur': erreur, 'fenetre': fenetre(rep),
                                       'cepages': [g.get('name') for g in rep.get('grapes') or [] if isinstance(g, dict)],
                                       'note': rep.get('apogee_note'), 'etapes': rep.get('etapes'),
                                       'cout': cout_eur(rep.get('couts'), a.prix_entree, a.prix_sortie)})
                        print(f'{nom:<10} {vin["name"][:34]:<34} #{k + 1} {duree:5.1f} s  {essais[-1]["fenetre"]}  '
                              f'{(rep.get("etapes") or {}).get("description", erreur or "")}', flush=True)
                    resultats[nom].append(essais)
            finally:
                arreter(faux, a.dossier / 'journal_fonctions.txt', nom)
    (a.dossier / 'rapport.json').write_text(json.dumps({'vins': vins, 'reperes': reperes, 'resultats': resultats},
                                                       ensure_ascii=False, indent=1))
    ecrire_rapport(a.dossier, vins, reperes, resultats)
    print(f'\nRapport : {a.dossier / "rapport.md"}')


def ecrire_rapport(dossier: Path, vins: list, reperes: list, resultats: dict):
    lignes = ['# Banc de la description d\'étiquette', '',
              '| Variante | Durée médiane | Coût moyen | Recherches faites | Écart entre deux passages | Écart à nos règles | Cépages hors repères |',
              '|---|---|---|---|---|---|---|']
    for nom, par_vin in resultats.items():
        essais = [e for v in par_vin for e in v]
        durees = [e['duree'] for e in essais if not e['erreur']]
        cherches = sum(1 for e in essais if 'avec recherche' in str((e['etapes'] or {}).get('description', '')))
        stab, ecart, hors, n_cep = [], [], 0, 0
        for v, r in zip(par_vin, reperes):
            f = [e['fenetre'] for e in v if e['fenetre']]
            if len(f) >= 2:
                stab.append(max(abs(x - y) for x, y in zip(f[0][:2], f[1][:2])))
            ref = r.get('fenetre')
            for x in f:
                if ref:
                    ecart.append((abs(x[0] - ref['debut']) + abs(x[1] - ref['fin'])) / 2)
            permis = {norme(c) for c in r.get('cepages') or []}
            for e in v:
                for c in e['cepages']:
                    if permis:
                        n_cep += 1
                        hors += norme(c) not in permis
        moy = lambda xs: f'{statistics.mean(xs):.1f}' if xs else '—'  # noqa: E731
        lignes.append(f'| {nom} | {statistics.median(durees):.1f} s | {statistics.mean(e["cout"] for e in essais):.4f} € | '
                      f'{cherches}/{len(essais)} | {moy(stab)} ans | {moy(ecart)} ans | {hors}/{n_cep} |'
                      if durees else f'| {nom} | échec | | | | | |')
    lignes += ['', '« Écart entre deux passages » : le plus grand déplacement du début ou de la fin entre deux descriptions du '
               'même vin. « Écart à nos règles » : la distance moyenne (début, fin) à la fenêtre des repères.', '',
               '## Vin par vin', '', '| Vin | Nos règles | Production | Repères | Cépages (production → repères) |', '|---|---|---|---|---|']
    noms = list(resultats)

    def fen(e):
        f = e['fenetre']
        return f'{f[0]}–{f[1]}' if f else '—'

    for i, vin in enumerate(vins):
        ref = reperes[i].get('fenetre')
        regle = f'{ref["debut"]}–{ref["fin"]}' if ref else '—'
        cols = [' / '.join(fen(e) for e in resultats[n][i]) for n in noms]
        cep = ' → '.join(', '.join(resultats[n][i][0]['cepages'][:4]) or '—' for n in noms)
        lignes.append(f'| {vin["name"]} {vin.get("vintage", "")} | {regle} | {" | ".join(cols)} | {cep} |')
    lignes += ['', '## Ce que dit le sommelier quand il s\'écarte de nos règles (repères)', '']
    for i, vin in enumerate(vins):
        e = resultats[noms[-1]][i][0]
        ref = reperes[i].get('fenetre')
        if ref and e['fenetre'] and (abs(e['fenetre'][0] - ref['debut']) + abs(e['fenetre'][1] - ref['fin'])) / 2 >= 4:
            lignes.append(f'- **{vin["name"]} {vin.get("vintage", "")}** : {fen(e)} contre {ref["debut"]}–{ref["fin"]} — {e["note"]}')
    (dossier / 'rapport.md').write_text('\n'.join(lignes) + '\n')


if __name__ == '__main__':
    main()
