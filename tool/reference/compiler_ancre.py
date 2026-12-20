#!/usr/bin/env python3
"""Compile `AncreDuVin` (Dart pur) en JavaScript pour les fonctions du serveur (11/12).

    python3 tool/reference/compiler_ancre.py

Le serveur reçoit le même code que l'app : la base des appellations et des cuvées (`vins_connus`), les
régions et les domaines (`WineWorld`), l'estimation de garde (`EstimationLocale`). Une seule
implémentation des règles, jamais deux (voir `apogee_backfill.dart`, « Pourquoi pas une migration SQL »).

L'en-tête du fichier produit porte l'empreinte des sources Dart : `test/outils/ancre_du_vin_js_test.dart`
échoue quand la base change sans que ce script ait été relancé. Le compilateur est `dart`, ou `$DART`.
"""
import hashlib
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

DEPOT = Path(__file__).resolve().parents[2]
APP = DEPOT / 'app'
ENTREE = 'tool/ancre_js.dart'  # le point d'entrée JavaScript, qui importe lib/…/ancre_du_vin.dart
CIBLES = [
    DEPOT / 'supabase' / 'functions' / 'scan-label' / 'ancre_du_vin.js',
    DEPOT / 'supabase' / 'functions' / 'taches-ia' / 'ancre_du_vin.js',
]
IMPORT = re.compile(r"^\s*(?:import|export)\s+'([^']+)'", re.M)


def sources() -> list[str]:
    """Les fichiers de `lib/` que l'entrée importe, de proche en proche, chemins relatifs à `app/`."""
    vus: set[str] = set()
    pile = [ENTREE]
    while pile:
        f = pile.pop()
        if f in vus:
            continue
        vus.add(f)
        for i in IMPORT.findall((APP / f).read_text(encoding='utf-8')):
            if i.startswith('dart:'):
                continue
            if i.startswith('package:chatmelier/'):
                pile.append('lib/' + i[len('package:chatmelier/'):])
            elif i.startswith('package:'):
                sys.exit(f'{f} importe {i} : la base doit rester en Dart pur pour se compiler en JavaScript')
            else:
                pile.append(os.path.normpath(os.path.join(os.path.dirname(f), i)))
    return sorted(vus)


def empreinte(fichiers: list[str]) -> str:
    h = hashlib.sha256()
    for f in fichiers:
        h.update(f.encode() + b'\n' + (APP / f).read_bytes() + b'\n')
    return h.hexdigest()


def main() -> None:
    fichiers = sources()
    dart = os.environ.get('DART', 'dart')
    with tempfile.TemporaryDirectory() as tmp:
        sortie = Path(tmp) / 'ancre.js'
        subprocess.run([dart, 'compile', 'js', '-O2', '--no-source-maps', '-o', str(sortie), ENTREE],
                       cwd=APP, check=True, stdout=subprocess.DEVNULL)
        js = sortie.read_text(encoding='utf-8')
    entete = (
        '// GÉNÉRÉ par tool/reference/compiler_ancre.py depuis app/lib/features/cellar/domain/ancre_du_vin.dart'
        ' : ne pas modifier à la main.\n'
        '// Pose globalThis.ancreDuVin(json) → json : les repères de la base de Chatmelier pour un vin lu.\n'
        f'// empreinte des sources : {empreinte(fichiers)} ({len(fichiers)} fichiers)\n'
    )
    for cible in CIBLES:
        cible.write_text(entete + js, encoding='utf-8')
        print(f'{cible.relative_to(DEPOT)} : {len(js) // 1024} Ko, {len(fichiers)} sources')


if __name__ == '__main__':
    main()
