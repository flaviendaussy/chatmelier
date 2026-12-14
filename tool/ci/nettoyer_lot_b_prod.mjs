#!/usr/bin/env node
// Nettoyage production Lot B (13/12), exécuté depuis GitHub Actions (`recalcul-apogees.yml`) :
//  1. Recalcule via `ancre_du_vin.js` toutes les lignes de `public.wines` encore marquées
//     `apogee_source='sources_web'` ou `is_verified_online=true`, et retire toute trace Google Search.
//  2. Purge les entrées issues de Google Search dans `public.cepages_des_vins` (`methode='recherche'`)
//     et `public.recits_des_vins` (entièrement alimentée par Google Search).
// Dépôt et journaux PUBLICS : n'imprime STRICTEMENT que des compteurs agrégés (aucun nom de vin,
// aucun identifiant, aucune donnée personnelle).
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const ici = dirname(fileURLToPath(import.meta.url))
await import(pathToFileURL(join(ici, '../../supabase/functions/scan-label/ancre_du_vin.js')).href)
const ancre = globalThis.ancreDuVin
if (typeof ancre !== 'function') {
  console.error('❌ globalThis.ancreDuVin introuvable')
  process.exit(1)
}

const url = (process.env.SUPABASE_URL || '').replace(/\/$/, '')
const cle = process.env.SUPABASE_SERVICE_ROLE_KEY || ''
const apply = process.argv.includes('--apply')
if (!url || !cle) {
  console.error('❌ SUPABASE_URL ou SUPABASE_SERVICE_ROLE_KEY manquant')
  process.exit(1)
}

const entetes = {
  apikey: cle,
  Authorization: `Bearer ${cle}`,
  'Content-Type': 'application/json',
  Prefer: 'return=representation',
}

async function pg(chemin, opts = {}) {
  const res = await fetch(`${url}/rest/v1/${chemin}`, {
    ...opts,
    headers: { ...entetes, ...(opts.headers || {}) },
    signal: AbortSignal.timeout(25_000),
  })
  if (!res.ok) {
    throw new Error(`PostgREST HTTP ${res.status} sur ${chemin.split('?')[0]}`)
  }
  const txt = await res.text()
  return txt ? JSON.parse(txt) : []
}

// 1. Lire toutes les fiches wines encore marquées sources_web ou is_verified_online
const aNettoyer = await pg(
  'wines?or=(external_links->>apogee_source.eq.sources_web,is_verified_online.eq.true)' +
  '&select=id,name,producer,cuvee_parcel,vintage,wine_type,country,region,sub_region,appellation,classification,external_links',
)

let winesMaj = 0
let winesEchecs = 0
for (const r of aNettoyer) {
  const rep = JSON.parse(ancre(JSON.stringify({
    name: r.name,
    producer: r.producer,
    cuvee: r.cuvee_parcel,
    vintage: r.vintage,
    wine_type: r.wine_type || 'red',
    country: r.country,
    region: r.region,
    sub_region: r.sub_region,
    appellation: r.appellation,
    classification: r.classification,
  })) || '{}')
  const f = rep.fenetre
  const liens = { ...(r.external_links && typeof r.external_links === 'object' ? r.external_links : {}) }
  delete liens.apogee_sources
  delete liens.apogee_note
  delete liens.apogee_confidence
  delete liens.apogee_calculee_le
  if (f) liens.apogee_source = 'estimation_style'
  else delete liens.apogee_source

  const maj = {
    ideal_drinking_start: f ? f.debut : null,
    ideal_drinking_end: f ? f.fin : null,
    peak_drinking_start: f ? f.pic_debut : null,
    peak_drinking_end: f ? f.pic_fin : null,
    is_verified_online: false,
    critic_scores: [],
    sources_verified: [],
    external_links: liens,
  }
  if (apply) {
    try {
      await pg(`wines?id=eq.${encodeURIComponent(r.id)}`, { method: 'PATCH', body: JSON.stringify(maj) })
      winesMaj++
    } catch {
      winesEchecs++
    }
  } else {
    winesMaj++
  }
}

// 2. Compter / purger les entrées Google Search de cepages_des_vins
let cepagesCibles = 0
try {
  const rowsCep = await pg('cepages_des_vins?or=(methode.eq.recherche,and(recherche_faite.eq.true,methode.neq.fiche_domaine))&select=cle')
  cepagesCibles = Array.isArray(rowsCep) ? rowsCep.length : 0
  if (apply && cepagesCibles > 0) {
    await pg('cepages_des_vins?or=(methode.eq.recherche,and(recherche_faite.eq.true,methode.neq.fiche_domaine))', {
      method: 'DELETE',
      headers: { Prefer: 'return=minimal' },
    })
  }
} catch (e) {
  console.warn(`⚠️ cepages_des_vins ignoré (${e instanceof Error ? e.message : 'erreur'})`)
}

// 3. Compter / purger le cache partagé recits_des_vins (alimenté par Google Search)
let recitsCibles = 0
try {
  const rowsRec = await pg('recits_des_vins?select=cle')
  recitsCibles = Array.isArray(rowsRec) ? rowsRec.length : 0
  if (apply && recitsCibles > 0) {
    await pg('recits_des_vins?cle=not.is.null', {
      method: 'DELETE',
      headers: { Prefer: 'return=minimal' },
    })
  }
} catch (e) {
  console.warn(`⚠️ recits_des_vins ignoré (${e instanceof Error ? e.message : 'erreur'})`)
}

console.log(`## Nettoyage Lot B (${apply ? 'écriture en production' : 'essai à blanc'})`)
console.log(`- public.wines sources_web détectées : ${aNettoyer.length} ; recalculées : ${winesMaj} ; échecs : ${winesEchecs}`)
console.log(`- public.cepages_des_vins (recherche Google) : ${cepagesCibles} ${apply ? 'purgée(s)' : 'à purger'}`)
console.log(`- public.recits_des_vins (récits Google) : ${recitsCibles} ${apply ? 'purgée(s)' : 'à purger'}`)

if (winesEchecs > 0) process.exit(1)
