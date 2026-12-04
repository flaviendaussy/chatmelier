#!/usr/bin/env python3
"""Recopie les blocs communs dans chaque fonction (V2.3 · K8, audit du 01/12).

Le déploiement par le Dashboard Supabase demande un fichier unique par fonction : les blocs de
tool/fonctions/ sont donc recopiés entre leurs marqueurs dans supabase/functions/<nom>/index.ts.
Un test de l'app vérifie que les copies sont à jour (test/outils/blocs_des_fonctions_test.dart).

    python3 tool/fonctions/synchroniser.py            # recopie
    python3 tool/fonctions/synchroniser.py --verifier # échoue si une copie diffère
"""
import sys
from pathlib import Path

DEPOT = Path(__file__).resolve().parents[2]
ICI = DEPOT / 'tool' / 'fonctions'
BLOCS = [
    ('bloc_modeles_gemini.ts', '// >>> Modèles Gemini', '// <<< Modèles Gemini <<<',
     ['chat', 'menu-chat', 'scan-label', 'scan-menu', 'taches-ia', 'update-wine-values']),
    ('bloc_garde_ia.ts', '// >>> Garde IA', '// <<< Garde IA <<<',
     ['chat', 'menu-chat', 'scan-label', 'scan-menu', 'taches-ia', 'update-wine-values']),
    # La fenêtre de garde (04/12) : validation, vin à enjeu, consignes.
    ('bloc_apogee.ts', '// >>> Apogée', '// <<< Apogée <<<',
     ['chat', 'scan-label', 'taches-ia']),
]


def remplacer(texte, nouveau, debut_de_bloc, fin_de_bloc, nom):
    debut, fin = texte.find(debut_de_bloc), texte.find(fin_de_bloc)
    if debut < 0 or fin < 0:
        raise SystemExit(f'{nom} : marqueurs du bloc « {debut_de_bloc[7:]} » introuvables')
    return texte[:debut] + nouveau + texte[fin + len(fin_de_bloc):]


def main():
    verifier = '--verifier' in sys.argv
    ecarts = []
    for source, debut, fin, fonctions in BLOCS:
        nouveau = (ICI / source).read_text().strip('\n')
        for nom in fonctions:
            chemin = DEPOT / 'supabase' / 'functions' / nom / 'index.ts'
            texte = chemin.read_text()
            a_jour = remplacer(texte, nouveau, debut, fin, nom)
            if a_jour != texte:
                ecarts.append(f'{nom} ({source})')
                if not verifier:
                    chemin.write_text(a_jour)
    if verifier and ecarts:
        raise SystemExit('copies à mettre à jour : ' + ', '.join(ecarts))
    print('à jour' if not ecarts else ('recopié dans : ' + ', '.join(ecarts)))


if __name__ == '__main__':
    main()
