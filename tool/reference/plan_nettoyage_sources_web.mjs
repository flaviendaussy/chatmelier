#!/usr/bin/env node
// Génère en lecture seule le plan SQL prêt à relire (option A, lot B) pour recalculer les
// fiches `public.wines` encore marquées `apogee_source = 'sources_web'` avec `ancre_du_vin.js`
// et retirer toute trace issue de Google Search (`sources_web`, `apogee_sources`, `is_verified_online`).
// Ne modifie RIEN en base : affiche le tableau avant/après et le SQL à valider par Flavien.
import { execFileSync } from 'node:child_process'
import { writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const ici = dirname(fileURLToPath(import.meta.url))
const root = join(ici, '../..')
await import(pathToFileURL(join(root, 'supabase/functions/scan-label/ancre_du_vin.js')).href)
const ancre = globalThis.ancreDuVin

const sql = `SELECT coalesce(json_agg(x), '[]') FROM (
  SELECT id, name, producer, cuvee_parcel, vintage, wine_type,
         country, region, sub_region, appellation, classification,
         ideal_drinking_start, ideal_drinking_end, peak_drinking_start, peak_drinking_end,
         decrite_par_serveur, created_by IS NOT NULL AS a_un_auteur,
         external_links
  FROM public.wines
  WHERE external_links->>'apogee_source' = 'sources_web'
     OR is_verified_online = true
  ORDER BY name, vintage
) x;`

const raw = execFileSync(join(root, 'tool/feedback.sh'), ['--sql', sql], { encoding: 'utf8' })
// psql découpe parfois les longues lignes avec " +\n " ; on recolle proprement.
const colle = raw.replace(/\s*\+\r?\n\s*/g, '')
const i1 = colle.indexOf('[')
const i2 = colle.lastIndexOf(']')
const rows = i1 >= 0 && i2 > i1 ? JSON.parse(colle.slice(i1, i2 + 1)) : []

const outSql = [
  '-- Plan de nettoyage Lot B (option A : recalcul par règles ancre_du_vin.js)',
  `-- Généré le ${new Date().toISOString().slice(0, 10)} à partir de ${rows.length} fiche(s) sources_web.`,
  '-- À exécuter dans le SQL Editor uniquement après validation explicite de Flavien.',
  'BEGIN;',
  '',
]

console.log(`=== Plan de recalcul Lot B (${rows.length} fiches sources_web) ===`)
for (const r of rows) {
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
  const avant = `${r.ideal_drinking_start ?? '?'}–${r.ideal_drinking_end ?? '?'}`
  const apres = f ? `${f.debut}–${f.fin} (pic ${f.pic_debut}–${f.pic_fin})` : 'NULL (sans fenêtre)'
  const dFin = f && r.ideal_drinking_end ? f.fin - r.ideal_drinking_end : 0
  console.log(`  - ${r.name} ${r.vintage ?? 'NM'} (${r.appellation || r.region || '?'}) : ${avant} -> ${apres} (Δfin ${dFin >= 0 ? '+' : ''}${dFin})`)

  const setFenetre = f
    ? `ideal_drinking_start = ${f.debut}, ideal_drinking_end = ${f.fin}, peak_drinking_start = ${f.pic_debut}, peak_drinking_end = ${f.pic_fin}`
    : `ideal_drinking_start = NULL, ideal_drinking_end = NULL, peak_drinking_start = NULL, peak_drinking_end = NULL`
  const nouvelleSource = f ? 'estimation_style' : null
  const setLiens = nouvelleSource
    ? `((coalesce(external_links, '{}'::jsonb) - 'apogee_sources' - 'apogee_note' - 'apogee_confidence' - 'apogee_calculee_le') || jsonb_build_object('apogee_source', 'estimation_style'))`
    : `(coalesce(external_links, '{}'::jsonb) - 'apogee_source' - 'apogee_sources' - 'apogee_note' - 'apogee_confidence' - 'apogee_calculee_le')`

  outSql.push(`-- ${r.name} ${r.vintage ?? 'NM'} (${r.appellation || r.region || '?'}) : ${avant} -> ${apres}`)
  outSql.push(`UPDATE public.wines SET ${setFenetre}, is_verified_online = false, critic_scores = '[]'::jsonb, sources_verified = '[]'::jsonb, external_links = ${setLiens} WHERE id = '${r.id}';`)
  outSql.push('')
}
outSql.push('COMMIT;')

const dest = process.argv[2]
if (dest) {
  writeFileSync(dest, outSql.join('\n') + '\n')
  console.log(`\nSQL écrit (non exécuté) : ${dest}`)
}
