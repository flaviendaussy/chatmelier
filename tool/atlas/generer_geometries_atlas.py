#!/usr/bin/env python3
"""Génère les géométries vectorielles hors-ligne de « Mon Atlas » (Chatmelier).

Sources 100 % ouvertes (CC0 / CC BY 4.0) lues depuis le cache local hors dépôt :
  - Natural Earth 110m Countries (CC0) : ~/.cache/chatmelier/atlas/ne_110m_countries.geojson
  - Candiago et al. 2022 EU_PDO.gpkg + PDO_EU_id.csv (CC0) : ~/.cache/chatmelier/candiago/
  - Transcriptions latines officielles eAmbrosia (CC BY 4.0) : tool/reference/transcriptions_eambrosia.json

Sorties dans app/assets/data/ :
  - atlas_monde.json       : ~175 pays (hors Antarctique), noms FR/EN/ES/IT, continents, polygones ×100.
  - atlas_aop_eu.json.gz   : 1 177 AOP européennes réelles reprojetées EPSG:3035 → WGS84, simplifiées, ×1000.
"""

from __future__ import annotations

import csv
import gzip
import json
import math
import os
import sqlite3
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE_ATLAS = Path.home() / '.cache' / 'chatmelier' / 'atlas'
CACHE_CANDIAGO = Path.home() / '.cache' / 'chatmelier' / 'candiago'
OUT_DIR = ROOT / 'app' / 'assets' / 'data'

# ─── Inverse EPSG:3035 (ETRS89-LAEA, GRS80) → WGS84 (lon, lat en degrés) ─────────
# Référence : Snyder (1987), Map Projections — A Working Manual, pp. 187–188.
_A = 6378137.0
_INV_F = 298.257222101
_F = 1.0 / _INV_F
_E2 = 2 * _F - _F * _F
_E = math.sqrt(_E2)
_FE = 4321000.0
_FN = 3210000.0
_LON0 = math.radians(10.0)
_LAT0 = math.radians(52.0)


def _q_func(phi: float) -> float:
    s = math.sin(phi)
    return (1.0 - _E2) * (s / (1.0 - _E2 * s * s) - (1.0 / (2.0 * _E)) * math.log((1.0 - _E * s) / (1.0 + _E * s)))


_QP = _q_func(math.pi / 2.0)
_Q0 = _q_func(_LAT0)
_BETA0 = math.asin(_Q0 / _QP)
_RQ = _A * math.sqrt(_QP / 2.0)
_M0 = math.cos(_LAT0) / math.sqrt(1.0 - _E2 * math.sin(_LAT0) ** 2)
_D = (_A * _M0) / (_RQ * math.cos(_BETA0))

# Coefficients série inverse authalic β → géodésique φ (Snyder 3-18)
_C1 = _E2 / 3.0 + 31.0 * (_E2 ** 2) / 180.0 + 517.0 * (_E2 ** 3) / 5040.0
_C2 = 23.0 * (_E2 ** 2) / 360.0 + 251.0 * (_E2 ** 3) / 3780.0
_C3 = 761.0 * (_E2 ** 3) / 45360.0


def epsg3035_to_wgs84(x: float, y: float) -> tuple[float, float]:
    dx = (x - _FE) / _D
    dy = (y - _FN) * _D
    rho = math.hypot(dx, dy)
    if rho < 1e-9:
        return (math.degrees(_LON0), math.degrees(_LAT0))
    ce = 2.0 * math.asin(min(1.0, rho / (2.0 * _RQ)))
    sin_ce, cos_ce = math.sin(ce), math.cos(ce)
    sin_b0, cos_b0 = math.sin(_BETA0), math.cos(_BETA0)
    beta = math.asin(max(-1.0, min(1.0, cos_ce * sin_b0 + (dy * sin_ce * cos_b0) / rho)))
    phi = beta + _C1 * math.sin(2.0 * beta) + _C2 * math.sin(4.0 * beta) + _C3 * math.sin(6.0 * beta)
    lam = _LON0 + math.atan2(dx * sin_ce, rho * cos_b0 * cos_ce - dy * sin_b0 * sin_ce)
    return (math.degrees(lam), math.degrees(phi))


# ─── Parseur GeoPackage Standard Binary (GPKG + WKB Polygon/MultiPolygon) ────────
def _parse_wkb_rings(buf: memoryview, offset: int) -> tuple[list[list[tuple[float, float]]], int]:
    byte_order = buf[offset]
    endian = '<' if byte_order == 1 else '>'
    geom_type = struct.unpack_from(endian + 'I', buf, offset + 1)[0]
    pos = offset + 5
    base_type = geom_type % 1000
    has_z = (geom_type // 1000) in (1, 3) or bool(geom_type & 0x80000000)
    has_m = (geom_type // 1000) in (2, 3) or bool(geom_type & 0x40000000)
    if geom_type & 0x20000000:  # EWKB SRID
        pos += 4
    dim = 2 + (1 if has_z else 0) + (1 if has_m else 0)
    pt_fmt = endian + ('d' * dim)
    pt_size = 8 * dim

    if base_type == 3:  # Polygon (on garde seulement l'anneau extérieur — index 0)
        num_rings = struct.unpack_from(endian + 'I', buf, pos)[0]
        pos += 4
        rings: list[list[tuple[float, float]]] = []
        for r_idx in range(num_rings):
            n_pts = struct.unpack_from(endian + 'I', buf, pos)[0]
            pos += 4
            if r_idx == 0:
                pts = []
                for _ in range(n_pts):
                    vals = struct.unpack_from(pt_fmt, buf, pos)
                    pts.append((vals[0], vals[1]))
                    pos += pt_size
                rings.append(pts)
            else:
                pos += n_pts * pt_size
        return rings, pos
    elif base_type == 6:  # MultiPolygon
        num_geoms = struct.unpack_from(endian + 'I', buf, pos)[0]
        pos += 4
        all_rings: list[list[tuple[float, float]]] = []
        for _ in range(num_geoms):
            sub_rings, pos = _parse_wkb_rings(buf, pos)
            all_rings.extend(sub_rings)
        return all_rings, pos
    else:
        raise ValueError(f'Type WKB non géré : {geom_type}')


def parse_gpkg_rings(blob: bytes) -> list[list[tuple[float, float]]]:
    mv = memoryview(blob)
    if bytes(mv[:2]) != b'GP':
        raise ValueError('En-tête GeoPackage invalide')
    flags = mv[3]
    env_ind = (flags >> 1) & 0x07
    env_sizes = {0: 0, 1: 32, 2: 48, 3: 48, 4: 64}
    offset = 8 + env_sizes[env_ind]
    rings, _ = _parse_wkb_rings(mv, offset)
    return rings


# ─── Simplification Ramer-Douglas-Peucker + aire signée ──────────────────────────
def ring_area(pts: list[tuple[float, float]]) -> float:
    a = 0.0
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        a += x1 * y2 - x2 * y1
    return abs(a) * 0.5


def rdp(pts: list[tuple[float, float]], eps: float) -> list[tuple[float, float]]:
    if len(pts) <= 3:
        return pts
    # Version itérative (évite toute limite de récursion sur les grandes AOP).
    keep = [False] * len(pts)
    keep[0] = True
    keep[-1] = True
    stack = [(0, len(pts) - 1)]
    eps2 = eps * eps
    while stack:
        a, b = stack.pop()
        if b - a <= 1:
            continue
        x1, y1 = pts[a]
        x2, y2 = pts[b]
        dx, dy = x2 - x1, y2 - y1
        len2 = dx * dx + dy * dy
        max_d2 = -1.0
        idx = a
        for i in range(a + 1, b):
            px, py = pts[i]
            if len2 < 1e-18:
                d2 = (px - x1) ** 2 + (py - y1) ** 2
            else:
                t = max(0.0, min(1.0, ((px - x1) * dx + (py - y1) * dy) / len2))
                proj_x = x1 + t * dx
                proj_y = y1 + t * dy
                d2 = (px - proj_x) ** 2 + (py - proj_y) ** 2
            if d2 > max_d2:
                max_d2 = d2
                idx = i
        if max_d2 > eps2:
            keep[idx] = True
            stack.append((a, idx))
            stack.append((idx, b))
    return [pts[i] for i in range(len(pts)) if keep[i]]


def simplify_closed_ring(pts: list[tuple[float, float]], eps: float, scale: int) -> list[int]:
    if len(pts) < 4:
        return []
    # Couper au point le plus éloigné du premier pour simplifier proprement une boucle fermée.
    x0, y0 = pts[0]
    far = max(range(1, len(pts) - 1), key=lambda i: (pts[i][0] - x0) ** 2 + (pts[i][1] - y0) ** 2)
    h1 = rdp(pts[: far + 1], eps)
    h2 = rdp(pts[far:], eps)
    merged = h1[:-1] + h2[:-1]
    out: list[int] = []
    prev_x = prev_y = None
    for x, y in merged:
        qx = int(round(x * scale))
        qy = int(round(y * scale))
        if qx == prev_x and qy == prev_y:
            continue
        out.append(qx)
        out.append(qy)
        prev_x, prev_y = qx, qy
    if len(out) >= 4 and out[0] == out[-2] and out[1] == out[-1]:
        out = out[:-2]
    return out if len(out) >= 6 else []


def ring_centroid(flat: list[int], scale: float) -> tuple[float, float]:
    n = len(flat) // 2
    sx = sum(flat[2 * i] for i in range(n)) / (n * scale)
    sy = sum(flat[2 * i + 1] for i in range(n)) / (n * scale)
    return (round(sx, 3), round(sy, 3))


# ─── 1. Pays du monde (Natural Earth 110m CC0) ──────────────────────────────────
_CONTINENT_MAP = {
    'Europe': 'europe',
    'North America': 'amerique_nord',
    'South America': 'amerique_sud',
    'Africa': 'afrique',
    'Asia': 'asie',
    'Oceania': 'oceanie',
}


def build_world() -> None:
    src = CACHE_ATLAS / 'ne_110m_countries.geojson'
    data = json.load(src.open(encoding='utf-8'))
    countries = []
    for feat in data['features']:
        pr = feat['properties']
        cont_raw = pr.get('CONTINENT', '')
        if cont_raw == 'Antarctica':
            continue
        continent = _CONTINENT_MAP.get(cont_raw)
        if not continent:
            continue
        iso = pr.get('ISO_A2')
        if not iso or iso == '-99':
            iso = pr.get('ISO_A2_EH')
        if not iso or iso == '-99':
            adm3 = pr.get('ADM0_A3', '')
            iso = {'FRA': 'FR', 'NOR': 'NO', 'KOS': 'XK', 'SOL': 'SO', 'CYN': 'CY'}.get(adm3, adm3[:2])
        geom = feat['geometry']
        raw_rings: list[list[tuple[float, float]]] = []
        if geom['type'] == 'Polygon':
            raw_rings.append([(c[0], c[1]) for c in geom['coordinates'][0]])
        elif geom['type'] == 'MultiPolygon':
            for poly in geom['coordinates']:
                raw_rings.append([(c[0], c[1]) for c in poly[0]])
        # Séparer la Guyane française de la France métropolitaine (elle apparaît comme GF en Amérique du Sud)
        if iso == 'FR':
            metro = [r for r in raw_rings if sum(p[0] for p in r) / len(r) > -20]
            guyane = [r for r in raw_rings if sum(p[0] for p in r) / len(r) <= -20]
            raw_rings = metro
            if guyane:
                g_rings = [simplify_closed_ring(r, 0.15, 100) for r in guyane]
                g_rings = [r for r in g_rings if r]
                if g_rings:
                    cx, cy = ring_centroid(g_rings[0], 100.0)
                    countries.append({
                        'c': 'GF', 'k': 'amerique_sud',
                        'fr': 'Guyane française', 'en': 'French Guiana',
                        'cx': cx, 'cy': cy, 'r': g_rings,
                    })

        # Trier par aire décroissante pour que le centre tombe sur le territoire principal.
        raw_rings.sort(key=ring_area, reverse=True)
        q_rings = []
        for r in raw_rings:
            q = simplify_closed_ring(r, 0.12, 100)
            if q:
                q_rings.append(q)
        if not q_rings:
            continue
        cx, cy = ring_centroid(q_rings[0], 100.0)
        countries.append({
            'c': iso,
            'k': continent,
            'fr': pr.get('NAME_FR') or pr.get('NAME') or iso,
            'en': pr.get('NAME_EN') or pr.get('NAME') or iso,
            'cx': cx,
            'cy': cy,
            'r': q_rings,
        })

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / 'atlas_monde.json'
    payload = {'v': 1, 'countries': countries}
    out_path.write_text(json.dumps(payload, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    print(f'atlas_monde.json : {len(countries)} pays, {out_path.stat().st_size / 1024:.1f} Ko')


# ─── 2. Les 1 177 AOP européennes réelles (Candiago 2022 CC0) ───────────────────
def build_eu_pdos() -> None:
    trans_path = ROOT / 'tool' / 'reference' / 'transcriptions_eambrosia.json'
    trans = json.load(trans_path.open(encoding='utf-8')) if trans_path.exists() else {}

    meta: dict[str, tuple[str, str]] = {}
    with (CACHE_CANDIAGO / 'PDO_EU_id.csv').open(encoding='utf-8-sig') as f:
        for row in csv.DictReader(f):
            pid = (row.get('PDOid') or '').strip()
            name = (row.get('PDOnam') or '').strip()
            cc = (row.get('Country') or '').strip().upper()
            if not pid:
                continue
            if pid in trans and trans[pid].get('latin'):
                name = trans[pid]['latin']
            # Normaliser GR (Candiago utilise parfois EL pour Grèce)
            if cc == 'EL':
                cc = 'GR'
            meta[pid] = (name, cc)

    con = sqlite3.connect(str(CACHE_CANDIAGO / 'EU_PDO.gpkg'))
    pdos = []
    checks: dict[str, tuple[float, float]] = {}

    for pid, blob in con.execute('SELECT PDOid, Shape FROM EU_PDO ORDER BY PDOid'):
        if not blob or pid not in meta:
            continue
        name, cc = meta[pid]
        raw_rings_m = parse_gpkg_rings(blob)
        # Reprojeter + calculer aire en degrés²
        reproj: list[tuple[float, list[tuple[float, float]]]] = []
        for rm in raw_rings_m:
            # Pré-filtrage rapide tous les N points en mètres pour les très gros polygones (> 5 000 pts)
            pts_wgs = [epsg3035_to_wgs84(x, y) for x, y in rm]
            a = ring_area(pts_wgs)
            if a > 1e-6:
                reproj.append((a, pts_wgs))
        if not reproj:
            continue
        reproj.sort(key=lambda t: t[0], reverse=True)
        # Garder les 3 plus grands polygones au plus (ceux d'au moins 8 % de l'aire principale)
        main_a = reproj[0][0]
        kept = [pts for a, pts in reproj[:4] if a >= main_a * 0.06]
        # Tolérance adaptative : plus fine pour les petites AOP (Côte de Nuits, Pauillac), plus douce pour les immenses
        eps = 0.008 if main_a < 0.05 else (0.015 if main_a < 0.4 else 0.028)
        q_rings = []
        for pts in kept:
            q = simplify_closed_ring(pts, eps, 1000)
            if not q and len(pts) >= 4:
                q = simplify_closed_ring(pts, eps * 0.25, 1000)
            if q:
                q_rings.append(q)
        if not q_rings:
            continue

        all_x = [r[2 * i] for r in q_rings for i in range(len(r) // 2)]
        all_y = [r[2 * i + 1] for r in q_rings for i in range(len(r) // 2)]
        cx, cy = ring_centroid(q_rings[0], 1000.0)
        bb = [min(all_x), min(all_y), max(all_x), max(all_y)]

        if name in ('Châteauneuf-du-Pape', 'Pauillac', 'Barolo', 'Champagne', 'Chianti Classico'):
            checks[name] = (cx, cy)

        pdos.append({
            'id': pid,
            'n': name,
            'cc': cc,
            'cx': int(round(cx * 1000)),
            'cy': int(round(cy * 1000)),
            'bb': bb,
            'r': q_rings,
        })

    out_gz = OUT_DIR / 'atlas_aop_eu.json.gz'
    raw_bytes = json.dumps({'v': 1, 'pdos': pdos}, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    with gzip.open(out_gz, 'wb', compresslevel=9) as f:
        f.write(raw_bytes)
    print(
        f'atlas_aop_eu.json.gz : {len(pdos)} AOP, '
        f'{len(raw_bytes) / 1024:.1f} Ko brut → {out_gz.stat().st_size / 1024:.1f} Ko gzippé'
    )
    print('Vérification coordonnées reprojetées (lon, lat) :')
    for k, v in sorted(checks.items()):
        print(f'  {k}: lon={v[0]:.3f}, lat={v[1]:.3f}')


if __name__ == '__main__':
    build_world()
    build_eu_pdos()
