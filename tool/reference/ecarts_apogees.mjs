#!/usr/bin/env node
// Compare les fenêtres de garde en production (corrections utilisateurs + catalogue) aux règles
// d'ancre_du_vin.js, regroupées par appellation et par domaine. Aucune donnée personnelle (PII).
// Appelé par `./tool/feedback.sh --ecarts-apogees`.
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const ici = dirname(fileURLToPath(import.meta.url))
await import(pathToFileURL(join(ici, '../../supabase/functions/scan-label/ancre_du_vin.js')).href)
const ancre = globalThis.ancreDuVin
if (typeof ancre !== 'function') {
  console.error('❌ globalThis.ancreDuVin introuvable dans ancre_du_vin.js')
  process.exit(1)
}

const fichier = process.argv[2]
if (!fichier) {
  console.error('Usage : node tool/reference/ecarts_apogees.mjs <export_wines.json>')
  process.exit(1)
}

const vins = JSON.parse(readFileSync(fichier, 'utf8') || '[]')
const CHAMPS_APOGEE = new Set([
  'ideal_drinking_start',
  'ideal_drinking_end',
  'peak_drinking_start',
  'peak_drinking_end',
])

const estOverrideApogee = (v) => {
  const s1 = Array.isArray(v.user_overrides) ? v.user_overrides : []
  const s2 = Array.isArray(v.ext_user_overrides) ? v.ext_user_overrides : []
  if ([...s1, ...s2].some((c) => CHAMPS_APOGEE.has(String(c)))) return true
  return v.apogee_source === 'utilisateur'
}

const signer = (n) => (n > 0 ? `+${n.toFixed(1)}` : n.toFixed(1))
const moyenne = (xs) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : 0)

function evaluer(v) {
  if (v.vintage == null || v.ideal_drinking_start == null || v.ideal_drinking_end == null) return null
  const annee = Number(v.vintage)
  const d = Number(v.ideal_drinking_start)
  const f = Number(v.ideal_drinking_end)
  if (!Number.isInteger(annee) || annee < 1900 || annee > 2100) return null
  if (!Number.isInteger(d) || !Number.isInteger(f) || d < 1900 || f < d) return null
  const repJson = ancre(JSON.stringify({
    name: v.name ?? '',
    producer: v.producer ?? null,
    cuvee: v.cuvee_parcel ?? null,
    vintage: annee,
    wine_type: v.wine_type ?? 'red',
    country: v.country ?? null,
    region: v.region ?? null,
    sub_region: v.sub_region ?? null,
    appellation: v.appellation ?? null,
    classification: v.classification ?? null,
  }))
  const rep = JSON.parse(repJson || '{}')
  const fen = rep.fenetre
  if (!fen || !Number.isInteger(fen.debut) || !Number.isInteger(fen.fin)) return null
  return {
    vin: v,
    appellation: (v.appellation || v.sub_region || v.region || '(sans appellation)').trim(),
    domaine: (v.producer || v.name || '(sans domaine)').trim(),
    source: v.apogee_source || '(vide)',
    regleDebut: fen.debut,
    regleFin: fen.fin,
    dDebut: d - fen.debut,
    dFin: f - fen.fin,
    niveau: rep.cuvee ? 'cuvée' : rep.region_garde ? 'catégorie' : 'aucun',
  }
}

const overrides = []
const catalogue = []
const sourcesWeb = []

for (const v of vins) {
  if (v.apogee_source === 'sources_web') sourcesWeb.push(v)
  const ev = evaluer(v)
  if (!ev) continue
  if (estOverrideApogee(v)) overrides.push(ev)
  else catalogue.push(ev)
}

console.log(`=== Écarts d'apogée vs ancre_du_vin.js (${vins.length} vins en catalogue) ===\n`)

// 1. Corrections manuelles d'utilisateurs
console.log(`1. Corrections manuelles d'utilisateurs sur l'apogée : ${overrides.length}`)
if (overrides.length === 0) {
  console.log('   Aucune correction manuelle de fenêtre enregistrée.')
} else {
  const parApp = new Map()
  for (const e of overrides) {
    const k = e.appellation
    if (!parApp.has(k)) parApp.set(k, [])
    parApp.get(k).push(e)
  }
  console.log('   Par appellation :')
  for (const [app, list] of [...parApp.entries()].sort((a, b) => b[1].length - a[1].length)) {
    const md = moyenne(list.map((x) => x.dDebut))
    const mf = moyenne(list.map((x) => x.dFin))
    console.log(`   - ${app} (n=${list.length}) : Δdébut ${signer(md)} an(s), Δfin ${signer(mf)} an(s)`)
    for (const x of list) {
      console.log(`       • ${x.vin.name} ${x.vin.vintage} (${x.vin.wine_type}) : user ${x.vin.ideal_drinking_start}–${x.vin.ideal_drinking_end} vs règle ${x.regleDebut}–${x.regleFin} (${x.niveau})`)
    }
  }
}

// 2. Dérives récurrentes dans le catalogue (IA / sources_web / ancien backfill vs règles actuelles)
console.log(`\n2. Dérives récurrentes du catalogue (n=${catalogue.length} millésimés avec fenêtre, hors corrections user) :`)
const parAppCat = new Map()
for (const e of catalogue) {
  const k = `${e.appellation} [${e.vin.wine_type || '?'}]`
  if (!parAppCat.has(k)) parAppCat.set(k, [])
  parAppCat.get(k).push(e)
}
const derives = [...parAppCat.entries()]
  .map(([k, list]) => ({
    cle: k,
    n: list.length,
    mDebut: moyenne(list.map((x) => x.dDebut)),
    mFin: moyenne(list.map((x) => x.dFin)),
    maxAbsFin: Math.max(...list.map((x) => Math.abs(x.dFin))),
    ex: list.sort((a, b) => Math.abs(b.dFin) - Math.abs(a.dFin))[0],
  }))
  .filter((g) => (g.n >= 2 && (Math.abs(g.mFin) >= 3.0 || Math.abs(g.mDebut) >= 2.5)) || g.maxAbsFin >= 10)
  .sort((a, b) => Math.abs(b.mFin) - Math.abs(a.mFin))

if (derives.length === 0) {
  console.log('   Aucune dérive récurrente notable.')
} else {
  for (const g of derives.slice(0, 20)) {
    const ex = g.ex
    console.log(
      `   - ${g.cle} (n=${g.n}) : moy Δdébut ${signer(g.mDebut)} / Δfin ${signer(g.mFin)} ans` +
      ` — ex. ${ex.vin.name} ${ex.vin.vintage} : base ${ex.vin.ideal_drinking_start}–${ex.vin.ideal_drinking_end} vs règle ${ex.regleDebut}–${ex.regleFin} [${ex.source}]`
    )
  }
}

// 3. Inventaire des fiches `sources_web` (lot B conformité Google Search)
console.log(`\n3. Fiches en catalogue marquées apogee_source='sources_web' (lot B) : ${sourcesWeb.length}`)
for (const v of sourcesWeb) {
  const ev = evaluer(v)
  const regle = ev ? `règle ${ev.regleDebut}–${ev.regleFin} (Δfin ${signer(ev.dFin)})` : 'hors règle / NM'
  console.log(`   - ${v.name} ${v.vintage ?? 'NM'} (${v.appellation || v.region || '?'}) : stocké ${v.ideal_drinking_start ?? '?'}–${v.ideal_drinking_end ?? '?'} | ${regle}`)
}
