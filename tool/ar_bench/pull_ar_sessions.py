#!/usr/bin/env python3
"""Récupération autonome des archives « Boîte noire AR » depuis Supabase Storage.

Bucket privé : ``ar-debug-sessions``.
Aucun secret n'est stocké dans le dépôt : les identifiants sont lus depuis
``~/.chatmelier/ar_storage.env`` (chmod 600) ou les variables d'environnement
``SUPABASE_URL`` / ``SUPABASE_SECRET_KEY`` (ou ``SUPABASE_SERVICE_ROLE_KEY``).

Exemples :
  python3 tool/ar_bench/pull_ar_sessions.py --init
  python3 tool/ar_bench/pull_ar_sessions.py --list
  python3 tool/ar_bench/pull_ar_sessions.py --audit
  python3 tool/ar_bench/pull_ar_sessions.py --purge-days 14
"""

from __future__ import annotations

import argparse
import json
import os
import stat
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

BUCKET = "ar-debug-sessions"
DEFAULT_OUT = Path.home() / "Documents" / "Chatmelier" / "ar_sessions"
ENV_DIR = Path.home() / ".chatmelier"
ENV_FILE = ENV_DIR / "ar_storage.env"


def _charger_env(chemin: Path) -> dict[str, str]:
    valeurs: dict[str, str] = {}
    if not chemin.exists():
        return valeurs
    try:
        mode = stat.S_IMODE(chemin.stat().st_mode)
        if mode & 0o077:
            print(
                f"AVERTISSEMENT : permissions trop larges sur {chemin} ({oct(mode)}). "
                f"Lance : chmod 600 {chemin}",
                file=sys.stderr,
            )
    except OSError:
        pass
    for ligne in chemin.read_text(encoding="utf-8").splitlines():
        brute = ligne.strip()
        if not brute or brute.startswith("#") or "=" not in brute:
            continue
        cle, val = brute.split("=", 1)
        cle = cle.strip()
        val = val.strip().strip('"').strip("'")
        if cle:
            valeurs[cle] = val
    return valeurs


def _lire_identifiants() -> tuple[str, str]:
    fichier = _charger_env(ENV_FILE)
    url = (os.environ.get("SUPABASE_URL") or fichier.get("SUPABASE_URL") or "").rstrip("/")
    cle = (
        os.environ.get("SUPABASE_SECRET_KEY")
        or os.environ.get("SUPABASE_SERVICE_ROLE_KEY")
        or fichier.get("SUPABASE_SECRET_KEY")
        or fichier.get("SUPABASE_SERVICE_ROLE_KEY")
        or ""
    ).strip()
    if not url or not cle:
        print(
            f"Identifiants manquants ({ENV_FILE} ou variables SUPABASE_URL / "
            "SUPABASE_SECRET_KEY).\n"
            "Lance `python3 tool/ar_bench/pull_ar_sessions.py --init` pour les instructions.",
            file=sys.stderr,
        )
        sys.exit(2)
    return url, cle


def _req(
    method: str,
    full_url: str,
    cle: str,
    payload: dict[str, Any] | None = None,
) -> bytes:
    headers = {"apikey": cle}
    # Les nouvelles clés opaques `sb_secret_...` s'envoient uniquement via `apikey`
    # (sans `Authorization: Bearer`, réservé aux JWT legacy `service_role`).
    if not cle.startswith("sb_secret_"):
        headers["Authorization"] = f"Bearer {cle}"
    data: bytes | None = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(full_url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.read()
    except urllib.error.HTTPError as err:
        detail = err.read().decode("utf-8", errors="replace")[:400]
        raise RuntimeError(f"HTTP {err.code} sur {full_url}: {detail}") from err


def _lister_prefixe(url: str, cle: str, prefix: str = "") -> list[dict[str, Any]]:
    endpoint = f"{url}/storage/v1/object/list/{BUCKET}"
    bruts = json.loads(
        _req(
            "POST",
            endpoint,
            cle,
            {
                "prefix": prefix,
                "limit": 100,
                "offset": 0,
                "sortBy": {"column": "name", "order": "asc"},
            },
        ).decode("utf-8")
    )
    return bruts if isinstance(bruts, list) else []


def _lister_zips(url: str, cle: str) -> list[dict[str, Any]]:
    resultats: list[dict[str, Any]] = []
    racine = _lister_prefixe(url, cle, "")
    for item in racine:
        nom = str(item.get("name") or "").strip("/")
        if not nom:
            continue
        if item.get("id") is None:
            # Préfixe dossier (<user_id>/)
            for enfant in _lister_prefixe(url, cle, nom):
                enom = str(enfant.get("name") or "").strip()
                if enfant.get("id") is not None and enom.lower().endswith(".zip"):
                    meta = enfant.get("metadata") or {}
                    resultats.append(
                        {
                            "path": f"{nom}/{enom}",
                            "name": enom,
                            "prefix": nom,
                            "size": int(meta.get("size") or 0),
                            "updated_at": str(enfant.get("updated_at") or enfant.get("created_at") or ""),
                        }
                    )
        elif nom.lower().endswith(".zip"):
            meta = item.get("metadata") or {}
            resultats.append(
                {
                    "path": nom,
                    "name": nom,
                    "prefix": "",
                    "size": int(meta.get("size") or 0),
                    "updated_at": str(item.get("updated_at") or item.get("created_at") or ""),
                }
            )
    resultats.sort(key=lambda x: x["updated_at"], reverse=True)
    return resultats


def _telecharger(url: str, cle: str, chemin_distant: str) -> bytes:
    encoded = urllib.parse.quote(chemin_distant, safe="/")
    return _req("GET", f"{url}/storage/v1/object/{BUCKET}/{encoded}", cle)


def _supprimer(url: str, cle: str, chemin_distant: str) -> None:
    encoded = urllib.parse.quote(chemin_distant, safe="/")
    _req("DELETE", f"{url}/storage/v1/object/{BUCKET}/{encoded}", cle)


def _purger_expires(url: str, cle: str, jours: int) -> None:
    brut = _req(
        "POST",
        f"{url}/rest/v1/rpc/admin_purger_ar_debug_expires",
        cle,
        {"p_jours": jours},
    )
    texte = brut.decode("utf-8", errors="replace").strip()
    print(f"Purge > {jours} jours effectuée : {texte or 'OK'}")


def _destination_locale(out_dir: Path, entry: dict[str, Any]) -> Path:
    cible = out_dir / entry["name"]
    if not cible.exists():
        return cible
    # Si le fichier existant a déjà la même taille, on le considère déjà téléchargé.
    if entry["size"] > 0 and cible.stat().st_size == entry["size"]:
        return cible
    if entry["prefix"]:
        court = entry["prefix"].split("-")[0][:8]
        return out_dir / f"{court}_{entry['name']}"
    return cible


def _afficher_init() -> None:
    ENV_DIR.mkdir(parents=True, exist_ok=True)
    os.chmod(ENV_DIR, 0o700)
    print(
        "Répertoire prêt (0700). Crée le fichier hors dépôt avec ces 3 lignes :\n\n"
        f"  cat > {ENV_FILE} <<'EOF'\n"
        "  SUPABASE_URL=https://fvnybncauhbpsnikzeeq.supabase.co\n"
        "  SUPABASE_SECRET_KEY=COLLE_TA_CLE_SB_SECRET_ICI\n"
        "  EOF\n"
        f"  chmod 600 {ENV_FILE}\n"
    )


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Télécharge automatiquement les zips Boîte noire AR depuis Supabase Storage."
    )
    parser.add_argument("--init", action="store_true", help="Prépare ~/.chatmelier et affiche la commande d'init.")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Dossier local de destination (hors dépôt).")
    parser.add_argument("--list", action="store_true", help="Liste les archives distantes sans télécharger.")
    parser.add_argument("--audit", action="store_true", help="Lance bench_ar.py audit après téléchargement.")
    parser.add_argument("--purge-days", type=int, default=None, help="Purge les archives distantes de plus de N jours.")
    parser.add_argument(
        "--delete-after-pull",
        action="store_true",
        help="Supprime du bucket chaque archive après vérification de son écriture locale.",
    )
    args = parser.parse_args()

    if args.init:
        _afficher_init()
        return 0

    url, cle = _lire_identifiants()

    if args.purge_days is not None:
        if args.purge_days < 1:
            print("--purge-days doit être >= 1", file=sys.stderr)
            return 2
        _purger_expires(url, cle, args.purge_days)
        if not args.list and not args.audit:
            return 0

    zips = _lister_zips(url, cle)
    if args.list:
        if not zips:
            print("Aucune archive .zip dans ar-debug-sessions.")
            return 0
        for z in zips:
            mo = z["size"] / (1024 * 1024)
            print(f"{z['updated_at'][:19]:19s}  {mo:5.1f} Mo  {z['path']}")
        print(f"Total : {len(zips)} archive(s).")
        return 0

    args.out.mkdir(parents=True, exist_ok=True)
    telecharges = 0
    ignores = 0
    for z in zips:
        dest = _destination_locale(args.out, z)
        if dest.exists() and (z["size"] == 0 or dest.stat().st_size == z["size"]):
            ignores += 1
            continue
        contenu = _telecharger(url, cle, z["path"])
        dest.write_bytes(contenu)
        telecharges += 1
        mo = len(contenu) / (1024 * 1024)
        print(f"Téléchargé : {dest.name} ({mo:.1f} Mo)")
        if args.delete_after_pull and dest.stat().st_size == len(contenu):
            _supprimer(url, cle, z["path"])
            print(f"  Supprimé du bucket : {z['path']}")

    print(f"Terminé : {telecharges} téléchargée(s), {ignores} déjà présente(s), {len(zips)} au total.")

    if args.audit:
        script_bench = Path(__file__).resolve().parent / "bench_ar.py"
        if not script_bench.exists():
            print(f"Introuvable : {script_bench}", file=sys.stderr)
            return 1
        res = subprocess.run([sys.executable, str(script_bench), "audit"], check=False)
        return res.returncode

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
