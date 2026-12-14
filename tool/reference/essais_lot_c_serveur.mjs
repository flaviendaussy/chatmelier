#!/usr/bin/env node
// Essais unitaires serveur Lot C (13/12) : SSRF, robots.txt, identité, extraction textuelle,
// et branchement dans `supabase/functions/scan-label/index.ts`. Zéro réseau.
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, dirname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'

const ici = dirname(fileURLToPath(import.meta.url))
const root = join(ici, '../..')
const srcTs = readFileSync(join(root, 'supabase/functions/scan-label/fiche_domaine.ts'), 'utf8')

const dossier = mkdtempSync(join(tmpdir(), 'lotc-srv-'))
const fichier = join(dossier, 'fiche_domaine.mjs')
writeFileSync(fichier, stripTypeScriptTypes(srcTs))
const m = await import(pathToFileURL(fichier).href)
rmSync(dossier, { recursive: true, force: true })

// 1. Défense SSRF stricte
for (const mauvaise of [
  '',
  'http://www.pibarnon.com/',
  'https://127.0.0.1/',
  'https://169.254.169.254/latest/meta-data/',
  'https://10.0.0.1/vins',
  'https://192.168.1.1/',
  'https://localhost/vins',
  'https://db.internal/vins',
  'https://[::1]/',
  'https://user:pass@www.pibarnon.com/',
  'https://www.pibarnon.com:8443/',
  'https://www.vivino.com/wines/123',
  'https://www.wine-searcher.com/find/margaux',
]) {
  assert.equal(m.estUrlPubliqueSure(mauvaise), null, `aurait dû rejeter : ${mauvaise}`)
}
assert.ok(m.estUrlPubliqueSure('https://www.pibarnon.com/'), 'URL officielle HTTPS acceptée')

// 2. Redirection vers un hôte privé bloquée
const fakeRedirectSsrf = async (url) => {
  if (String(url).endsWith('/robots.txt')) return new Response('', { status: 404 })
  return new Response(null, { status: 302, headers: { location: 'http://169.254.169.254/latest/meta-data/' } })
}
assert.equal(
  await m.sonderDomaineServeur({ name: 'Test', producer: 'Domaine Test' }, 'https://domaine-test.example/', { fetchImpl: fakeRedirectSsrf }),
  null,
)

// 3. Parcours nominal (robots.txt respecté + identité vérifiée + faits textuels)
const fakeEstate = async (url) => {
  const u = String(url)
  if (u.endsWith('/robots.txt')) {
    return new Response('User-agent: *\nDisallow: /*?add-to-cart=\nDisallow: /prive/\n', { status: 200 })
  }
  if (u === 'https://www.chateau-exemple.fr/') {
    return new Response(
      '<html><body><h1>Château Exemple</h1><a href="/prive/admin">Admin</a><a href="/vins/grand-vin">Grand Vin</a></body></html>',
      { status: 200, headers: { 'content-type': 'text/html' } },
    )
  }
  if (u === 'https://www.chateau-exemple.fr/vins/grand-vin') {
    return new Response(
      '<html><body><h1>Château Exemple — Grand Vin</h1><p>Assemblage : 75% Cabernet Sauvignon, 25% Merlot. Élevage 18 mois en barriques de chêne français. Potentiel de garde : 15 à 25 ans.</p></body></html>',
      { status: 200, headers: { 'content-type': 'text/html' } },
    )
  }
  return new Response('Not found', { status: 404 })
}
const fiche = await m.sonderDomaineServeur(
  { name: 'Grand Vin', producer: 'Château Exemple', appellation: 'Margaux' },
  'https://www.chateau-exemple.fr/',
  { fetchImpl: fakeEstate },
)
assert.ok(fiche, 'fiche domaine attendue')
assert.equal(fiche.url, 'https://www.chateau-exemple.fr/vins/grand-vin')
assert.deepEqual(fiche.cepages, [{ name: 'Cabernet Sauvignon', pct: 75 }, { name: 'Merlot', pct: 25 }])
assert.deepEqual(fiche.elevage, { type: 'barrique', mois: 18 })
assert.match(fiche.garde_extrait ?? '', /Potentiel de garde/)

// 4. Vérification du branchement dans scan-label/index.ts et de la synchro avec taches-ia
const scanLabel = readFileSync(join(root, 'supabase/functions/scan-label/index.ts'), 'utf8')
assert.ok(scanLabel.includes("from './fiche_domaine.ts'"), 'scan-label doit importer fiche_domaine.ts')
assert.ok(scanLabel.includes('"domaine_url"'), 'enrichPrompt doit demander domaine_url')
assert.ok(scanLabel.includes('verifierFicheDomainePourCatalogue'), 'enrichirLeCatalogue doit lancer la vérification domaine en tâche de fond')
const tachesFiche = readFileSync(join(root, 'supabase/functions/taches-ia/fiche_domaine.ts'), 'utf8')
assert.equal(tachesFiche, srcTs, 'taches-ia/fiche_domaine.ts doit être identique à scan-label/fiche_domaine.ts')

console.log('lot C serveur (SSRF, robots.txt, faits vérifiés, scan-label) : tous les essais passent')
