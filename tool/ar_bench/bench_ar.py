#!/usr/bin/env python3
"""Banc d'essai AR hors-ligne Chatmelier (pull ADB, rejeu déterministe, deltas, lecteur HTML5).

Les enregistrements réels sont toujours stockés HORS du dépôt Git public, par défaut dans :
  ~/Documents/Chatmelier/ar_sessions/

Exemples :
  python3 tool/ar_bench/bench_ar.py pull
  python3 tool/ar_bench/bench_ar.py run --save-baseline
  python3 tool/ar_bench/bench_ar.py run
  python3 tool/ar_bench/bench_ar.py render chatmelier_ar_debug_2026-12-27T23-39-18 --out /tmp/compare.html
"""

from __future__ import annotations

import argparse
import base64
import html
import json
import os
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path
from typing import Any

DEFAULT_SESSIONS_DIR = Path.home() / "Documents" / "Chatmelier" / "ar_sessions"
# ar_debug jusqu'à la 1.42.0 ; ar_seances depuis, et seulement celles qui n'ont pas pu partir.
REMOTE_AR_DEBUG_DIR = "/sdcard/Android/data/com.chatmelier.chatmelier/cache/ar_*"
REPO_ROOT = Path(__file__).resolve().parents[2]
APP_DIR = REPO_ROOT / "app"

# (clé dans agregat, libellé, sens : 'min' = plus bas est mieux, 'max' = plus haut est mieux, unité)
METRICS_SPEC = [
    ("re_scan_err_median_pct", "Err. rescan médiane", "min", "%"),
    ("re_scan_err_p95_pct", "Err. rescan p95", "min", "%"),
    ("re_scan_iou_median", "IoU rescan médiane", "max", ""),
    ("duplicate_frame_rate", "Taux doublons", "min", "%"),
    ("bloated_box_frames", "Trames boîte gonflée", "min", ""),
    ("max_box_w", "Largeur max boîte", "min", ""),
    ("max_box_h", "Hauteur max boîte", "min", ""),
    ("offscreen_leak_rate", "Fuites hors-champ", "min", "%"),
    ("anchor_jitter_pct", "Gigue (stable)", "min", "%"),
    ("inliers_median", "Inliers médian", "max", ""),
    ("suivi_valide_pct", "Suivi valide", "max", "%"),
    ("fov_span_max", "Dérive FOV max", "min", " rad"),
    # Mesures de la V22 : le vrai doublon (même vin, même prix, même rangée), la vraie dérive
    # (identité fiable relue par une autre capture) et la part des ancres restées sur leur étiquette.
    ("dup_rangee_rate", "Doublons de rangée", "min", "%"),
    ("re_scan_fiable_median_pct", "Dérive (vins fiables)", "min", "%"),
    ("ancres_calees_pct", "Ancres sur l'étiquette", "max", "%"),
    ("ancres_visibles_moy", "Ancres visibles moy.", "max", ""),
    # Fidélité du rejeu : écart entre la bulle affichée par le téléphone et la même bulle rejouée.
    ("ecart_au_direct_pct", "Écart au téléphone", "min", "%"),
    ("nb_evictions", "Évictions", "min", ""),
    ("nb_reloc_slam", "Boucles refermées", "max", ""),
    ("premier_pret_ms", "Premier instant prêt", "min", " ms"),
    ("pret_apres_vide_ms", "Prêt après scan vide", "min", " ms"),
]

# Ce qui ne doit reculer sur AUCUNE session (la moyenne cache une session qui se dégrade).
METRIQUES_PAR_SESSION = [
    ("re_scan_err_median_pct", "min", 0.5),
    ("re_scan_fiable_median_pct", "min", 0.5),
    ("dup_rangee_rate", "min", 0.2),
    ("bloated_box_frames", "min", 0),
    ("offscreen_leak_rate", "min", 0.5),
    ("anchor_jitter_pct", "min", 0.05),
    ("inliers_median", "max", 0),
    ("suivi_valide_pct", "max", 0.3),
    ("stable_pct", "max", 0.5),
    ("ancres_calees_pct", "max", 1.0),
    ("fov_span", "min", 0.01),
]


def _find_adb() -> str | None:
    adb = shutil.which("adb")
    if adb:
        return adb
    candidat = Path.home() / "Android" / "Sdk" / "platform-tools" / "adb"
    return str(candidat) if candidat.exists() else None


def _inspect_zip_brief(zip_path: Path) -> str:
    try:
        with zipfile.ZipFile(zip_path) as zf:
            t = json.loads(zf.read("telemetry.json"))
            fmt = t.get("format") or t.get("meta", {}).get("format") or 1
            duree = (t.get("duree_ms") or 0) / 1000.0
            has_gyro = "gyro.bin" in zf.namelist()
            has_grids = "grids.bin" in zf.namelist()
            taille_ko = zip_path.stat().st_size / 1024.0
            return f"v{fmt} | {duree:.1f}s | {taille_ko:.0f} Ko | gyro={int(has_gyro)} grids={int(has_grids)}"
    except Exception as exc:
        return f"illisible ({exc})"


def cmd_pull(args: argparse.Namespace) -> int:
    adb = _find_adb()
    if not adb:
        print("adb introuvable.", file=sys.stderr)
        return 1
    sessions_dir = Path(args.sessions_dir).expanduser()
    sessions_dir.mkdir(parents=True, exist_ok=True)

    res = subprocess.run(
        [adb, "shell", f"ls -1 {REMOTE_AR_DEBUG_DIR}/*.zip 2>/dev/null || true"],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        print(f"Erreur adb shell : {res.stderr.strip()}", file=sys.stderr)
        return res.returncode

    distant_files = [l.strip() for l in res.stdout.splitlines() if l.strip().endswith(".zip")]
    if not distant_files:
        print(f"Aucun .zip dans {REMOTE_AR_DEBUG_DIR}.")
        return 0

    nb_nouveaux = 0
    for remote in distant_files:
        nom = Path(remote).name
        dest = sessions_dir / nom
        if dest.exists() and not args.force:
            print(f"  [déjà là] {nom} ({_inspect_zip_brief(dest)})")
            continue
        p = subprocess.run([adb, "pull", remote, str(dest)], capture_output=True, text=True)
        if p.returncode != 0:
            print(f"  [erreur]  {nom} : {p.stderr.strip()}", file=sys.stderr)
            continue
        nb_nouveaux += 1
        print(f"  [copié]   {nom} ({_inspect_zip_brief(dest)})")
    print(f"Terminé : {nb_nouveaux} nouveau(x) fichier(s) dans {sessions_dir}")
    return 0


def _print_deltas(current: dict[str, Any], baseline: dict[str, Any] | None) -> None:
    ag = current.get("agregat", {})
    base_ag = (baseline or {}).get("agregat", {})
    print("\n━━━ Tableau de bord AR (agrégat sur", current.get("nb_sessions", 0), "session(s)) ━━━")
    for key, label, sens, unit in METRICS_SPEC:
        cur_v = ag.get(key)
        if cur_v is None:
            continue
        if baseline and key in base_ag:
            base_v = base_ag[key]
            diff = cur_v - base_v
            if abs(diff) < 1e-6:
                badge = " ="
            elif (sens == "min" and diff < 0) or (sens == "max" and diff > 0):
                badge = "✅"
            else:
                badge = "❌"
            sign = "+" if diff > 0 else ""
            print(f"  {badge} {label:<24} {cur_v:>8}{unit:<5}  (ref {base_v}{unit}, Δ {sign}{diff:.3f}{unit})")
        else:
            print(f"     {label:<24} {cur_v:>8}{unit}")

    print("\nPar session :")
    for s in current.get("sessions", []):
        k = s.get("kpis", {})
        lv = s.get("live_vs_replay", {})
        print(
            f"  • {s['session']} (v{s['format']}, {s['duree_ms']/1000:.1f}s) : "
            f"ancres live≤{lv.get('live_max_ancres', 0)}→replay={k.get('nb_ancres_final', 0)} | "
            f"maxW {lv.get('live_max_box_w', 0)}→{k.get('max_box_w', 0)} | "
            f"maxH {lv.get('live_max_box_h', 0)}→{k.get('max_box_h', 0)} | "
            f"dup {lv.get('live_duplicate_frame_rate', 0)}%→{k.get('duplicate_frame_rate', 0)}% | "
            f"rescan={k.get('re_scan_err_median_pct', 0)}% | "
            f"fovSpan={k.get('fov_span', 0)}"
        )


def _print_regressions(current: dict[str, Any], baseline: dict[str, Any]) -> None:
    ref = {s["session"]: s.get("kpis", {}) for s in baseline.get("sessions", [])}
    lignes = []
    for s in current.get("sessions", []):
        avant = ref.get(s["session"])
        if not avant:
            continue
        for key, sens, tolerance in METRIQUES_PAR_SESSION:
            a, b = avant.get(key), s.get("kpis", {}).get(key)
            if a is None or b is None:
                continue
            recul = (b - a) if sens == "min" else (a - b)
            if recul > tolerance + 1e-9:
                lignes.append(f"  ❌ {s['session'][-19:]} : {key} {a} → {b}")
    print("\nRégressions par session :" if lignes else "\nAucune régression par session ✅")
    for ligne in lignes:
        print(ligne)


def cmd_run(args: argparse.Namespace) -> int:
    sessions_dir = Path(args.sessions_dir).expanduser()
    out_dir = Path(args.out_dir).expanduser() if args.out_dir else sessions_dir / "_out"
    out_dir.mkdir(parents=True, exist_ok=True)

    env = os.environ.copy()
    flutter_bin = Path.home() / "snap" / "flutter" / "common" / "flutter" / "bin"
    if flutter_bin.exists():
        env["PATH"] = f"{flutter_bin}:{env.get('PATH', '')}"
    env["CHATMELIER_AR_SESSIONS_DIR"] = str(sessions_dir)
    env["CHATMELIER_AR_OUT_DIR"] = str(out_dir)
    if args.zip:
        env["CHATMELIER_AR_ZIP"] = str(Path(args.zip).expanduser().resolve())

    cmd = ["flutter", "test", "--run-skipped", "--tags", "bench", "test/_bench/banc_ar_replay_test.dart"]
    res = subprocess.run(cmd, cwd=str(APP_DIR), env=env)
    if res.returncode != 0:
        return res.returncode

    scorecard_path = out_dir / "scorecard.json"
    if not scorecard_path.exists():
        print("scorecard.json non produit.", file=sys.stderr)
        return 1

    baseline_path = out_dir / "baseline.json"
    current = json.loads(scorecard_path.read_text(encoding="utf-8"))
    baseline = json.loads(baseline_path.read_text(encoding="utf-8")) if baseline_path.exists() else None
    _print_deltas(current, baseline)
    if baseline:
        _print_regressions(current, baseline)

    if args.save_baseline:
        shutil.copyfile(scorecard_path, baseline_path)
        print(f"\nBaseline enregistrée : {baseline_path}")
    return 0


def _build_html_player(replay: dict[str, Any], zip_path: Path) -> str:
    frames_out: list[dict[str, Any]] = []
    with zipfile.ZipFile(zip_path) as zf:
        noms = set(zf.namelist())
        for fr in replay.get("frames", []):
            f_name = fr.get("file")
            data_uri = ""
            if f_name and f_name in noms:
                b64 = base64.b64encode(zf.read(f_name)).decode("ascii")
                data_uri = f"data:image/jpeg;base64,{b64}"
            frames_out.append({**fr, "img": data_uri})

    payload = {
        "session": replay.get("session", zip_path.stem),
        "format": replay.get("format", 1),
        "duree_ms": replay.get("duree_ms", 0),
        "ratio_preview": replay.get("meta", {}).get("ratio_preview"),
        "kpis": replay.get("kpis", {}),
        "live_vs_replay": replay.get("live_vs_replay", {}),
        "frames": frames_out,
    }
    json_str = json.dumps(payload, ensure_ascii=False).replace("</", "<\\/")
    title = html.escape(f"Banc AR — {payload['session']}")

    return f"""<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title>
<style>
  :root {{
    --bg: #0f1116; --panel: #181c24; --border: #2a303d; --text: #eef1f6;
    --muted: #93a0b5; --accent: #c94b5b; --ok: #2ecc71; --warn: #f1c40f;
  }}
  * {{ box-sizing: border-box; }}
  body {{ margin: 0; font-family: system-ui, -apple-system, sans-serif; background: var(--bg); color: var(--text); }}
  header {{ display: flex; justify-content: space-between; align-items: center; padding: 14px 20px; border-bottom: 1px solid var(--border); background: var(--panel); flex-wrap: wrap; gap: 10px; }}
  header h1 {{ margin: 0; font-size: 16px; font-weight: 600; }}
  .badge {{ font-size: 12px; padding: 3px 8px; border-radius: 999px; background: #262c3a; color: var(--muted); }}
  main {{ max-width: 1300px; margin: 0 auto; padding: 16px 20px; }}
  .kpis {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 10px; margin-bottom: 16px; }}
  .kpi {{ background: var(--panel); border: 1px solid var(--border); border-radius: 10px; padding: 10px 12px; }}
  .kpi .lbl {{ font-size: 11px; color: var(--muted); text-transform: uppercase; letter-spacing: .04em; }}
  .kpi .val {{ font-size: 19px; font-weight: 700; margin-top: 4px; }}
  .kpi .sub {{ font-size: 11px; color: var(--muted); margin-top: 2px; }}
  .views {{ display: grid; grid-template-columns: 1fr 1fr; gap: 16px; }}
  .views.single {{ grid-template-columns: 1fr; max-width: 560px; margin: 0 auto; }}
  .card {{ background: var(--panel); border: 1px solid var(--border); border-radius: 12px; overflow: hidden; }}
  .card-head {{ display: flex; justify-content: space-between; padding: 10px 14px; font-size: 13px; font-weight: 600; border-bottom: 1px solid var(--border); }}
  .stage-wrap {{ background: #000; display: flex; justify-content: center; align-items: center; padding: 6px; }}
  .stage {{ position: relative; height: min(68vh, 640px); max-width: 100%; aspect-ratio: 9/16; background: #000; overflow: hidden; margin: 0 auto; }}
  .stage img {{ position: absolute; inset: 0; width: 100%; height: 100%; object-fit: fill; display: block; }}
  .stage canvas {{ position: absolute; inset: 0; width: 100%; height: 100%; pointer-events: none; }}
  .v1-warn {{ background: rgba(241,196,15,0.12); border: 1px solid rgba(241,196,15,0.45); color: #f6dd79; border-radius: 10px; padding: 10px 14px; font-size: 13px; margin-bottom: 14px; display: none; }}
  .controls {{ margin-top: 14px; background: var(--panel); border: 1px solid var(--border); border-radius: 12px; padding: 12px 14px; display: flex; flex-direction: column; gap: 10px; }}
  .row {{ display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }}
  button, select {{ background: #262c3a; color: var(--text); border: 1px solid var(--border); border-radius: 8px; padding: 7px 12px; font-size: 13px; cursor: pointer; }}
  button:hover {{ background: #323a4c; }}
  button.active {{ background: var(--accent); border-color: var(--accent); }}
  input[type=range] {{ flex: 1; min-width: 180px; accent-color: var(--accent); }}
  .telemetry {{ margin-top: 14px; background: var(--panel); border: 1px solid var(--border); border-radius: 12px; padding: 12px 14px; }}
  .telemetry canvas {{ width: 100%; height: 110px; display: block; }}
  label.chk {{ font-size: 12px; color: var(--muted); display: inline-flex; align-items: center; gap: 5px; cursor: pointer; }}
  @media (max-width: 820px) {{ .views {{ grid-template-columns: 1fr; }} }}
</style>
</head>
<body>
<header>
  <div>
    <h1 id="title">Banc d'essai AR</h1>
    <div id="subtitle" class="badge" style="margin-top:4px;display:inline-block"></div>
  </div>
  <div class="row">
    <label class="chk"><input type="checkbox" id="chkContours" checked> Contours</label>
    <label class="chk"><input type="checkbox" id="chkBoxes" checked> Boîtes</label>
    <label class="chk"><input type="checkbox" id="chkPills" checked> Pastilles</label>
    <button id="btnSplit" class="active">Côte à côte</button>
    <button id="btnSingle">Rejeu seul</button>
  </div>
</header>
<main>
  <div id="v1Warn" class="v1-warn">
    Archive <strong>V1</strong> sans gyroscope (0 échantillon) ni grilles optiques 15 Hz (~1 image/s seulement) : entre deux scans IA, le moteur ne peut pas suivre les mouvements rapides comme en conditions réelles. Les archives <strong>V2</strong> (dès <code>v1.39+</code>) lèvent totalement cette limite.
  </div>
  <section class="kpis" id="kpis"></section>
  <section class="views" id="views">
    <div class="card" id="cardLive">
      <div class="card-head"><span>Live enregistré sur le téléphone</span><span id="liveStat" class="badge">0</span></div>
      <div class="stage-wrap"><div class="stage" id="stageLive"><img id="imgLive" alt="Live"><canvas id="cvsLive"></canvas></div></div>
    </div>
    <div class="card" id="cardReplay">
      <div class="card-head"><span>Rejeu moteur actuel (TrackerArRayon)</span><span id="replayStat" class="badge">0</span></div>
      <div class="stage-wrap"><div class="stage" id="stageReplay"><img id="imgReplay" alt="Replay"><canvas id="cvsReplay"></canvas></div></div>
    </div>
  </section>
  <section class="controls">
    <div class="row">
      <button id="btnPlay">▶ Lecture</button>
      <button id="btnPrev">←</button>
      <input type="range" id="scrubber" min="0" max="0" value="0">
      <button id="btnNext">→</button>
      <select id="speed">
        <option value="0.25">0.25×</option>
        <option value="0.5">0.5×</option>
        <option value="1" selected>1×</option>
        <option value="2">2×</option>
      </select>
      <span id="frameInfo" class="badge">0 / 0</span>
    </div>
  </section>
  <section class="telemetry">
    <div style="font-size:12px;color:var(--muted);margin-bottom:6px">Télémétrie (vert : ancres rejouées · gris : live · jaune : inliers)</div>
    <canvas id="chart"></canvas>
  </section>
</main>
<script>
const DATA = {json_str};
const frames = DATA.frames || [];
let idx = 0, playing = false, timer = null;

document.getElementById('title').textContent = `Banc d'essai AR — ${{DATA.session}}`;
document.getElementById('subtitle').textContent = `Format v${{DATA.format}} · ${{(DATA.duree_ms/1000).toFixed(1)}}s · ${{frames.length}} aperçus · ${{DATA.kpis.nb_trames_optiques}} trames optiques · ${{DATA.kpis.nb_samples_gyro}} gyro`;
if ((DATA.format || 1) < 2) {{
  document.getElementById('v1Warn').style.display = 'block';
}}
function applyRatio(r) {{
  if (!r || !isFinite(r) || r <= 0) return;
  document.getElementById('stageLive').style.aspectRatio = String(r);
  document.getElementById('stageReplay').style.aspectRatio = String(r);
}}
applyRatio(DATA.ratio_preview || (9 / 16));

const kpiDefs = [
  ['Ancres (live → replay)', `${{DATA.live_vs_replay.live_max_ancres}} → ${{DATA.kpis.nb_ancres_final}}`, ''],
  ['Max W / H (live)', `${{DATA.live_vs_replay.live_max_box_w}} / ${{DATA.live_vs_replay.live_max_box_h}}`, 'Avant'],
  ['Max W / H (replay)', `${{DATA.kpis.max_box_w}} / ${{DATA.kpis.max_box_h}}`, `${{DATA.kpis.bloated_box_frames}} trames gonflées`],
  ['Doublons', `${{DATA.live_vs_replay.live_duplicate_frame_rate}}% → ${{DATA.kpis.duplicate_frame_rate}}%`, 'live → replay'],
  ['Err. rescan méd.', `${{DATA.kpis.re_scan_err_median_pct}}%`, `p95: ${{DATA.kpis.re_scan_err_p95_pct}}% (n=${{DATA.kpis.nb_rescan_obs}})`],
  ['Inliers / FOV span', `${{DATA.kpis.inliers_median}} / ${{DATA.kpis.fov_span}}`, `suivi valide ${{DATA.kpis.suivi_valide_pct}}%`],
];
const kpiBox = document.getElementById('kpis');
for (const [l, v, s] of kpiDefs) {{
  const d = document.createElement('div');
  d.className = 'kpi';
  d.innerHTML = `<div class="lbl">${{l}}</div><div class="val">${{v}}</div><div class="sub">${{s}}</div>`;
  kpiBox.appendChild(d);
}}

const scrubber = document.getElementById('scrubber');
scrubber.max = Math.max(0, frames.length - 1);

function wineColor(ty) {{
  const t = (ty || 'red').toLowerCase();
  if (t.includes('white') || t.includes('blanc')) return '#e8d084';
  if (t.includes('rose') || t.includes('rosé')) return '#f09bb4';
  if (t.includes('spark') || t.includes('champ')) return '#9ed2f2';
  return '#c94b5b';
}}

function drawOverlay(cvs, ancres, contours, isLive) {{
  const rect = cvs.getBoundingClientRect();
  const dpr = window.devicePixelRatio || 1;
  cvs.width = Math.max(1, Math.round(rect.width * dpr));
  cvs.height = Math.max(1, Math.round(rect.height * dpr));
  const ctx = cvs.getContext('2d');
  ctx.scale(dpr, dpr);
  const W = rect.width, H = rect.height;
  ctx.clearRect(0, 0, W, H);

  if (!isLive && document.getElementById('chkContours').checked) {{
    ctx.strokeStyle = 'rgba(255,255,255,0.28)';
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 3]);
    for (const c of (contours || [])) {{
      const [y0, x0, y1, x1] = c;
      ctx.strokeRect(x0 * W, y0 * H, (x1 - x0) * W, (y1 - y0) * H);
    }}
    ctx.setLineDash([]);
  }}

  const showBoxes = document.getElementById('chkBoxes').checked;
  const showPills = document.getElementById('chkPills').checked;
  for (const a of (ancres || [])) {{
    const bb = a.bb;
    if (!bb || bb.length !== 4) continue;
    const [y0, x0, y1, x1] = bb;
    const col = isLive ? '#e07a5f' : wineColor(a.ty);
    if (showBoxes) {{
      ctx.strokeStyle = col;
      ctx.lineWidth = 2;
      ctx.fillStyle = isLive ? 'rgba(224,122,95,0.12)' : 'rgba(255,255,255,0.08)';
      ctx.fillRect(x0 * W, y0 * H, (x1 - x0) * W, (y1 - y0) * H);
      ctx.strokeRect(x0 * W, y0 * H, (x1 - x0) * W, (y1 - y0) * H);
    }}
    if (showPills) {{
      const cx = Math.max(46, Math.min(W - 46, ((x0 + x1) / 2) * W));
      const cy = Math.max(18, Math.min(H - 18, (y0 + (y1 - y0) * 0.45) * H));
      const label = (a.n || '?').slice(0, 18);
      ctx.font = '600 11px system-ui, sans-serif';
      const tw = ctx.measureText(label).width;
      const pw = tw + 22, ph = 20;
      ctx.fillStyle = 'rgba(18,21,28,0.88)';
      ctx.beginPath();
      ctx.roundRect(cx - pw / 2, cy - ph / 2, pw, ph, 10);
      ctx.fill();
      ctx.strokeStyle = 'rgba(255,255,255,0.22)';
      ctx.lineWidth = 1;
      ctx.stroke();
      ctx.fillStyle = col;
      ctx.beginPath();
      ctx.arc(cx - pw / 2 + 9, cy, 4, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#fff';
      ctx.textBaseline = 'middle';
      ctx.fillText(label, cx - pw / 2 + 17, cy + 0.5);
    }}
  }}
}}

function drawChart() {{
  const cvs = document.getElementById('chart');
  const rect = cvs.getBoundingClientRect();
  const dpr = window.devicePixelRatio || 1;
  cvs.width = Math.max(1, Math.round(rect.width * dpr));
  cvs.height = Math.max(1, Math.round(rect.height * dpr));
  const ctx = cvs.getContext('2d');
  ctx.scale(dpr, dpr);
  const W = rect.width, H = rect.height;
  ctx.clearRect(0, 0, W, H);
  if (!frames.length) return;
  const maxY = Math.max(10, ...frames.map(f => Math.max((f.live_ancres||[]).length, (f.replay_ancres||[]).length, f.inliers||0)));
  const plot = (vals, color) => {{
    ctx.strokeStyle = color; ctx.lineWidth = 2; ctx.beginPath();
    vals.forEach((v, i) => {{
      const x = (frames.length === 1 ? 0.5 : i / (frames.length - 1)) * (W - 8) + 4;
      const y = H - 8 - (v / maxY) * (H - 16);
      if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
    }});
    ctx.stroke();
  }};
  plot(frames.map(f => (f.live_ancres||[]).length), '#93a0b5');
  plot(frames.map(f => f.inliers||0), '#f1c40f');
  plot(frames.map(f => (f.replay_ancres||[]).length), '#2ecc71');
  const px = (frames.length === 1 ? 0.5 : idx / (frames.length - 1)) * (W - 8) + 4;
  ctx.strokeStyle = '#c94b5b'; ctx.lineWidth = 1.5;
  ctx.beginPath(); ctx.moveTo(px, 0); ctx.lineTo(px, H); ctx.stroke();
}}

const imgL = document.getElementById('imgLive');
const imgR = document.getElementById('imgReplay');
imgL.onload = () => {{
  if (imgL.naturalWidth > 0 && imgL.naturalHeight > 0) {{
    applyRatio(imgL.naturalWidth / imgL.naturalHeight);
  }}
  if (frames[idx]) {{
    drawOverlay(document.getElementById('cvsLive'), frames[idx].live_ancres, [], true);
    drawOverlay(document.getElementById('cvsReplay'), frames[idx].replay_ancres, frames[idx].contours, false);
  }}
}};
imgR.onload = () => {{
  if (frames[idx]) {{
    drawOverlay(document.getElementById('cvsReplay'), frames[idx].replay_ancres, frames[idx].contours, false);
  }}
}};
function render() {{
  if (!frames.length) return;
  const fr = frames[idx];
  if (fr.img) {{ imgL.src = fr.img; imgR.src = fr.img; }}
  document.getElementById('liveStat').textContent = `${{(fr.live_ancres||[]).length}} ancres`;
  document.getElementById('replayStat').textContent = `${{(fr.replay_ancres||[]).length}} ancres · inliers=${{fr.inliers}} · fov=${{fr.fov_h}}`;
  document.getElementById('frameInfo').textContent = `${{idx + 1}} / ${{frames.length}} · ${{(fr.t_ms/1000).toFixed(2)}}s`;
  scrubber.value = idx;
  drawOverlay(document.getElementById('cvsLive'), fr.live_ancres, [], true);
  drawOverlay(document.getElementById('cvsReplay'), fr.replay_ancres, fr.contours, false);
  drawChart();
}}

function step(delta) {{
  if (!frames.length) return;
  idx = (idx + delta + frames.length) % frames.length;
  render();
}}
function scheduleNext() {{
  if (!playing) return;
  const speed = parseFloat(document.getElementById('speed').value) || 1;
  const dt = (idx < frames.length - 1) ? Math.max(80, frames[idx+1].t_ms - frames[idx].t_ms) : 600;
  timer = setTimeout(() => {{ step(1); scheduleNext(); }}, Math.max(50, dt / speed));
}}
function togglePlay() {{
  playing = !playing;
  document.getElementById('btnPlay').textContent = playing ? '⏸ Pause' : '▶ Lecture';
  if (timer) {{ clearTimeout(timer); timer = null; }}
  if (playing) scheduleNext();
}}

document.getElementById('btnPlay').onclick = togglePlay;
document.getElementById('btnPrev').onclick = () => step(-1);
document.getElementById('btnNext').onclick = () => step(1);
scrubber.oninput = (e) => {{ idx = parseInt(e.target.value, 10) || 0; render(); }};
['chkContours','chkBoxes','chkPills'].forEach(id => document.getElementById(id).onchange = render);
document.getElementById('btnSplit').onclick = () => {{
  document.getElementById('views').classList.remove('single');
  document.getElementById('cardLive').style.display = '';
  document.getElementById('btnSplit').classList.add('active');
  document.getElementById('btnSingle').classList.remove('active');
  render();
}};
document.getElementById('btnSingle').onclick = () => {{
  document.getElementById('views').classList.add('single');
  document.getElementById('cardLive').style.display = 'none';
  document.getElementById('btnSingle').classList.add('active');
  document.getElementById('btnSplit').classList.remove('active');
  render();
}};
window.addEventListener('resize', render);
window.addEventListener('keydown', (e) => {{
  if (e.code === 'Space') {{ e.preventDefault(); togglePlay(); }}
  else if (e.code === 'ArrowLeft') step(-1);
  else if (e.code === 'ArrowRight') step(1);
}});
render();
</script>
</body>
</html>
"""


def cmd_render(args: argparse.Namespace) -> int:
    sessions_dir = Path(args.sessions_dir).expanduser()
    out_dir = Path(args.out_dir).expanduser() if args.out_dir else sessions_dir / "_out"

    stem = args.session
    if not stem:
        replays = sorted(out_dir.glob("*.replay.json"))
        if not replays:
            print(f"Aucun .replay.json dans {out_dir}. Lance d'abord 'bench_ar.py run'.", file=sys.stderr)
            return 1
        replay_path = replays[-1]
        stem = replay_path.name.replace(".replay.json", "")
    else:
        stem = stem.replace(".zip", "").replace(".replay.json", "")
        replay_path = out_dir / f"{stem}.replay.json"

    zip_path = sessions_dir / f"{stem}.zip"
    if not replay_path.exists():
        print(f"Trace introuvable : {replay_path}", file=sys.stderr)
        return 1
    if not zip_path.exists():
        print(f"Archive introuvable : {zip_path}", file=sys.stderr)
        return 1

    replay = json.loads(replay_path.read_text(encoding="utf-8"))
    html_str = _build_html_player(replay, zip_path)
    out_html = Path(args.out).expanduser() if args.out else out_dir / f"{stem}_avant_apres.html"
    out_html.parent.mkdir(parents=True, exist_ok=True)
    out_html.write_text(html_str, encoding="utf-8")
    print(f"Lecteur HTML5 généré : {out_html} ({out_html.stat().st_size / 1024:.0f} Ko)")
    return 0


def cmd_audit(args: argparse.Namespace) -> int:
    sessions_dir = Path(args.sessions_dir).expanduser()
    zips = sorted(sessions_dir.glob("*.zip"))
    if not zips:
        print(f"Aucun .zip dans {sessions_dir}.")
        return 0

    print(f"\n━━━ Audit flywheel AR ({len(zips)} session(s) dans {sessions_dir}) ━━━")
    tot_scans = 0
    tot_erreurs = 0
    tot_slam = 0
    tot_neuraux_passes = 0
    tot_hits_locaux = 0
    voies_glob: dict[str, int] = {}
    durees_glob: list[float] = []

    for zp in zips:
        try:
            with zipfile.ZipFile(zp) as zf:
                t = json.loads(zf.read("telemetry.json"))
        except Exception as exc:
            print(f"  • {zp.name} : illisible ({exc})")
            continue

        fmt = t.get("format") or t.get("meta", {}).get("format") or 1
        duree_s = (t.get("duree_ms") or 0) / 1000.0
        events = t.get("events") or t.get("evenements") or []
        voies: dict[str, int] = {}
        modeles: dict[str, int] = {}
        evictions: dict[str, int] = {}
        bloqueurs: dict[str, int] = {}
        db_hits = 0
        durees: list[float] = []
        erreurs = 0
        ocr_passes = 0
        ocr_lignes = 0
        hits_locaux = 0
        max_neuraux = 0
        reloc_slam = 0

        for ev in events:
            if not isinstance(ev, dict):
                continue
            typ = ev.get("type")
            if typ == "scan_ia":
                phase = ev.get("phase")
                voie = str(ev.get("voie") or "vision_sse")
                if phase == "envoi":
                    voies[voie] = voies.get(voie, 0) + 1
                    voies_glob[voie] = voies_glob.get(voie, 0) + 1
                    tot_scans += 1
                elif phase == "fin":
                    d = ev.get("duree_ms")
                    if isinstance(d, (int, float)) and d > 0:
                        durees.append(float(d))
                        durees_glob.append(float(d))
                    mod = ev.get("modele")
                    if isinstance(mod, str) and mod:
                        modeles[mod] = modeles.get(mod, 0) + 1
                    db_hits += int(ev.get("nb_db_hits") or 0)
                elif phase == "erreur":
                    erreurs += 1
                    tot_erreurs += 1
            elif typ == "ocr_local":
                ocr_passes += 1
                ocr_lignes += int(ev.get("nb_lignes") or 0)
                hits_locaux += int(ev.get("nb_matchs") or 0)
                tot_hits_locaux += int(ev.get("nb_matchs") or 0)
                if "nb_neuraux" in ev and ev.get("nb_neuraux") is not None:
                    tot_neuraux_passes += 1
                    max_neuraux = max(max_neuraux, int(ev.get("nb_neuraux") or 0))
            elif typ == "reloc_slam":
                reloc_slam += 1
                tot_slam += 1
            elif typ == "eviction_ancre":
                rsn = str(ev.get("raison") or "inconnu")
                evictions[rsn] = evictions.get(rsn, 0) + 1
            elif typ == "ncc":
                blq = ev.get("blq")
                if isinstance(blq, str) and blq:
                    bloqueurs[blq] = bloqueurs.get(blq, 0) + 1

        med_ms = sorted(durees)[len(durees) // 2] if durees else 0.0
        max_ms = max(durees) if durees else 0.0
        voies_txt = ", ".join(f"{k}={v}" for k, v in sorted(voies.items())) or "aucun"
        extra_parts = []
        if modeles or db_hits:
            mod_txt = ", ".join(f"{k}:{v}" for k, v in sorted(modeles.items())) or "-"
            extra_parts.append(f"modeles=[{mod_txt}] dbHits={db_hits}")
        if evictions:
            ev_txt = ", ".join(f"{k}:{v}" for k, v in sorted(evictions.items()))
            extra_parts.append(f"evict=[{ev_txt}]")
        if bloqueurs:
            tot_b = sum(bloqueurs.values()) or 1
            blq_txt = ", ".join(f"{k}:{round(v * 100 / tot_b)}%" for k, v in sorted(bloqueurs.items(), key=lambda x: -x[1]))
            extra_parts.append(f"blq=[{blq_txt}]")
        extra_str = (" | " + " | ".join(extra_parts)) if extra_parts else ""
        print(
            f"  • {zp.stem} (v{fmt}, {duree_s:.1f}s) : voies=[{voies_txt}] | "
            f"RTT med={med_ms:.0f}ms max={max_ms:.0f}ms | err={erreurs} | "
            f"ocr={ocr_passes} ({ocr_lignes} lig, {hits_locaux} hits, maxNeur={max_neuraux}) | "
            f"slam={reloc_slam}{extra_str}"
        )

    taux_err = (tot_erreurs / tot_scans * 100.0) if tot_scans else 0.0
    med_g = sorted(durees_glob)[len(durees_glob) // 2] if durees_glob else 0.0
    print("\nSynthèse globale :")
    print(f"  • Appels IA : {tot_scans} ({', '.join(f'{k}={v}' for k, v in sorted(voies_glob.items())) or '-'})")
    print(f"  • Taux d'erreur/timeout réseau : {taux_err:.1f}% | RTT médiane : {med_g:.0f} ms")
    print(f"  • Hits locaux OCR+DB : {tot_hits_locaux} | Passes avec détecteur neural : {tot_neuraux_passes} | Loop closures SLAM : {tot_slam}")
    return 0


def cmd_export_dataset(args: argparse.Namespace) -> int:
    sessions_dir = Path(args.sessions_dir).expanduser()
    out_dir = Path(args.out).expanduser().resolve()
    repo_root = REPO_ROOT.resolve()
    if out_dir == repo_root or repo_root in out_dir.parents:
        print(
            f"Refus de sécurité : --out ({out_dir}) ne doit PAS être à l'intérieur du dépôt Git public ({repo_root}).",
            file=sys.stderr,
        )
        return 2

    zips = sorted(sessions_dir.glob("*.zip"))
    if not zips:
        print(f"Aucun .zip dans {sessions_dir}.")
        return 0

    images_dir = out_dir / "images"
    labels_dir = out_dir / "labels"
    images_dir.mkdir(parents=True, exist_ok=True)
    labels_dir.mkdir(parents=True, exist_ok=True)

    manifest: list[dict[str, Any]] = []
    nb_boxes = 0

    for zp in zips:
        try:
            with zipfile.ZipFile(zp) as zf:
                t = json.loads(zf.read("telemetry.json"))
                frames_meta = t.get("frames") or t.get("images") or []
                for idx, fm in enumerate(frames_meta):
                    if not isinstance(fm, dict):
                        continue
                    ancres = fm.get("ancres") or []
                    boxes_valides = []
                    wines_meta = []
                    for a in ancres:
                        if not isinstance(a, dict):
                            continue
                        bb = a.get("bb")
                        if not isinstance(bb, list) or len(bb) != 4:
                            continue
                        y0, x0, y1, x1 = (max(0.0, min(1.0, float(v))) for v in bb)
                        w = x1 - x0
                        h = y1 - y0
                        if w < 0.02 or h < 0.04:
                            continue
                        cx = x0 + w * 0.5
                        cy = y0 + h * 0.5
                        boxes_valides.append(f"0 {cx:.6f} {cy:.6f} {w:.6f} {h:.6f}")
                        wines_meta.append({
                            "name": a.get("n", ""),
                            "producer": a.get("p", ""),
                            "vintage": a.get("m"),
                            "wine_type": a.get("ty", ""),
                            "bbox_yxyx": [y0, x0, y1, x1],
                        })
                    if not boxes_valides:
                        continue
                    nom_img = fm.get("fichier") or fm.get("file") or ""
                    if not nom_img or nom_img not in zf.namelist():
                        continue
                    stem_out = f"{zp.stem}_f{idx:03d}"
                    (images_dir / f"{stem_out}.jpg").write_bytes(zf.read(nom_img))
                    (labels_dir / f"{stem_out}.txt").write_text("\n".join(boxes_valides) + "\n", encoding="utf-8")
                    nb_boxes += len(boxes_valides)
                    manifest.append({
                        "image": f"images/{stem_out}.jpg",
                        "label": f"labels/{stem_out}.txt",
                        "session": zp.stem,
                        "wines": wines_meta,
                    })
        except Exception as exc:
            print(f"  [ignoré] {zp.name} : {exc}", file=sys.stderr)

    (out_dir / "dataset.json").write_text(
        json.dumps({"nb_images": len(manifest), "nb_boxes": nb_boxes, "items": manifest}, indent=2, ensure_ascii=False),
        encoding="utf-8",
    )
    print(f"Dataset YOLO/COCO exporté hors dépôt : {out_dir} ({len(manifest)} image(s), {nb_boxes} boîte(s) annotée(s))")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Banc d'essai AR hors-ligne Chatmelier")
    parser.add_argument("--sessions-dir", default=str(DEFAULT_SESSIONS_DIR), help="Dossier local des .zip (hors Git)")
    parser.add_argument("--out-dir", default="", help="Dossier de sortie scorecard/traces")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_pull = sub.add_parser("pull", help="Rapatrie les .zip depuis le téléphone Android via ADB")
    p_pull.add_argument("--force", action="store_true", help="Écrase les fichiers déjà présents")
    p_pull.set_defaults(func=cmd_pull)

    p_run = sub.add_parser("run", help="Rejoue toutes les sessions et calcule les KPIs")
    p_run.add_argument("--save-baseline", action="store_true", help="Enregistre le résultat comme référence")
    p_run.add_argument("--zip", default="", help="Rejoue uniquement ce .zip")
    p_run.set_defaults(func=cmd_run)

    p_render = sub.add_parser("render", help="Génère un lecteur HTML5 autonome Avant/Après")
    p_render.add_argument("session", nargs="?", default="", help="Nom de la session (sans .zip)")
    p_render.add_argument("--out", default="", help="Chemin du fichier HTML de sortie")
    p_render.set_defaults(func=cmd_render)

    p_audit = sub.add_parser("audit", help="Audite toutes les sessions AR (voies IA, RTT, OCR, SLAM)")
    p_audit.set_defaults(func=cmd_audit)

    p_export = sub.add_parser("export-dataset", help="Exporte un dataset YOLO/COCO annoté HORS du dépôt public")
    p_export.add_argument("--out", default=str(Path.home() / "Documents" / "Chatmelier" / "ar_dataset"), help="Dossier de sortie (hors repo)")
    p_export.set_defaults(func=cmd_export_dataset)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
