#!/usr/bin/env python3
"""Le recalcul des apogées depuis GitHub Actions (05/12), sans clé sur un poste.

    python3 tool/ci/recalcul_apogees.py [--apply] [--limite N] [--seulement-sans-source] [--concurrence N]

Le dépôt et ses journaux sont PUBLICS. Ici seulement, dans le runner :
- la clé du service est lue par l'API Management de Supabase avec `SUPABASE_ACCESS_TOKEN` (secret du dépôt) ;
- elle est masquée (`::add-mask::`) avant toute autre chose, ne passe jamais en argument (variable d'environnement
  du seul sous-processus), et toute ligne de sortie est nettoyée de la clé et du jeton ;
- les rapports et le plan restent dans `$RUNNER_TEMP` (jamais d'artefact) ; le résumé de l'étape ne porte que des
  compteurs agrégés (ni prix d'achat, ni identifiant de personne).
"""
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

PROJET = 'fvnybncauhbpsnikzeeq'
SECRETS = []


def taire(texte):
    for secret in SECRETS:
        if len(secret) > 3:
            texte = texte.replace(secret, '•••')
    return texte


def echouer(phrase):
    print(f'❌ {taire(phrase)}', flush=True)
    sys.exit(1)


def cle_du_service(jeton):
    requete = urllib.request.Request(f'https://api.supabase.com/v1/projects/{PROJET}/api-keys?reveal=true',
                                     headers={'Authorization': f'Bearer {jeton}', 'Accept': 'application/json'})
    try:
        with urllib.request.urlopen(requete, timeout=30) as reponse:
            cles = json.loads(reponse.read().decode())
    except urllib.error.HTTPError as e:
        # Le code seulement : le corps d'une erreur ne s'imprime pas.
        echouer(f'clés du projet illisibles (HTTP {e.code}).')
    except Exception as e:  # noqa: BLE001
        echouer(f'clés du projet illisibles ({type(e).__name__}).')
    if not isinstance(cles, list):
        echouer('réponse inattendue de l\'API Management.')
    # Les clés historiques (anon, service_role) sont désactivées depuis le 14/09 : la clé secrète (sb_secret_…)
    # d'abord, l'ancienne seulement à défaut.
    for k in cles:
        if isinstance(k, dict) and k.get('type') == 'secret' and k.get('api_key'):
            return k['api_key']
    for k in cles:
        if isinstance(k, dict) and k.get('name') == 'service_role' and k.get('api_key'):
            return k['api_key']
    echouer('aucune clé service_role dans la réponse.')


def main():
    jeton = os.environ.get('SUPABASE_ACCESS_TOKEN', '')
    if not jeton:
        echouer('SUPABASE_ACCESS_TOKEN manque.')
    SECRETS.append(jeton)
    cle = cle_du_service(jeton)
    # Masquée avant tout : la commande elle-même n'apparaît pas au journal.
    print(f'::add-mask::{cle}', flush=True)
    SECRETS.append(cle)

    sortie = Path(os.environ.get('RUNNER_TEMP') or '/tmp') / 'recalcul_apogees'
    sortie.mkdir(parents=True, exist_ok=True)
    env = {k: v for k, v in os.environ.items() if k != 'SUPABASE_ACCESS_TOKEN'}
    env.update(SUPABASE_URL=f'https://{PROJET}.supabase.co', SUPABASE_SERVICE_ROLE_KEY=cle, PYTHONUNBUFFERED='1')

    if '--nettoyage-lot-b' in sys.argv[1:]:
        args = [a for a in sys.argv[1:] if a != '--nettoyage-lot-b']
        commande = ['node', 'tool/ci/nettoyer_lot_b_prod.mjs', *args]
        processus = subprocess.Popen(commande, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        sorties = []
        for ligne in processus.stdout:
            propre = taire(ligne.rstrip('\n'))
            print(propre, flush=True)
            sorties.append(propre)
        code = processus.wait()
        if os.environ.get('GITHUB_STEP_SUMMARY'):
            with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
                f.write('\n'.join(sorties) + '\n')
        return code

    commande = [sys.executable, 'tool/recalculer_apogees_base.py', '--sortie', str(sortie), *sys.argv[1:]]
    processus = subprocess.Popen(commande, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for ligne in processus.stdout:
        print(taire(ligne.rstrip('\n')), flush=True)
    code = processus.wait()

    resume_lu = sortie / 'resume.json'
    resume = json.loads(resume_lu.read_text()) if resume_lu.exists() else {}
    lignes = ['## Recalcul des apogées', '',
              f'- mode : **{"écriture en production" if resume.get("applique") else "à blanc (rien d écrit)"}**',
              f'- vins millésimés lus : {resume.get("vins_lus", "?")} ; déjà vérifiés et laissés : {resume.get("deja_verifies", 0)}',
              f'- vins uniques évalués : {resume.get("evalues", "?")} (dont {resume.get("verifies_en_ligne", "?")} vérifiés en ligne) ;'
              f' échecs d\'évaluation : {resume.get("echecs_evaluation", "?")}',
              f'- fenêtres changées : {resume.get("fenetres_changees", "?")} ; rejetées (garde-fou) : {resume.get("rejetees", "?")}',
              f'- coût estimé : ~{resume.get("cout_usd", "?")} $']
    if resume.get('applique'):
        lignes.append(f'- lignes de public.wines mises à jour : {resume.get("lignes_mises_a_jour", "?")} ; laissées : '
                      f'{resume.get("lignes_laissees", "?")} ; échecs d\'écriture : {resume.get("echecs_ecriture", "?")}')
    texte = taire('\n'.join(lignes) + '\n')
    print(texte)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
            f.write(texte)
    return code


if __name__ == '__main__':
    sys.exit(main())
