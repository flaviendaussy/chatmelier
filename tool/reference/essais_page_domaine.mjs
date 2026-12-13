#!/usr/bin/env node
// Essais unitaires du lecteur de fiches domaines (Lot C, 13/12) — zéro réseau.
import assert from 'node:assert/strict'
import {
  parserRobotsTxt,
  cheminAutoriseParRobots,
  verifierIdentiteDomaine,
  extraireFaitsVerifies,
  sonderDomaine,
} from './lire_page_domaine.mjs'

// 1. Respect de robots.txt (y compris jokers RFC 9309 : /*.swf$, /*?add-to-cart=)
const regles = parserRobotsTxt(`
User-agent: *
Disallow: /private/
Disallow: /search
Disallow: /*.swf$
Disallow: /*?add-to-cart=
Allow: /private/wines/
`)
assert.equal(cheminAutoriseParRobots('/', regles), true)
assert.equal(cheminAutoriseParRobots('/vins/bandol', regles), true)
assert.equal(cheminAutoriseParRobots('/tour.swf', regles), false)
assert.equal(cheminAutoriseParRobots('/shop/?add-to-cart=42', regles), false)
assert.equal(cheminAutoriseParRobots('/search?q=bandol', regles), false)
assert.equal(cheminAutoriseParRobots('/private/admin', regles), false)
assert.equal(cheminAutoriseParRobots('/private/wines/cuvee', regles), true)

// 1bis. Faux positifs cépages (côté/Côtes ne doit jamais devenir Malbec ; Cabernet Sauvignon ne donne pas Sauvignon Blanc)
const fauxPos = extraireFaitsVerifies(
  'À côté des Côtes de Provence : 85% Cabernet Sauvignon, 15% Cabernet Franc.',
  'https://exemple.fr/vin',
)
assert.deepEqual(
  fauxPos.cepages.map((c) => c.name),
  ['Cabernet Sauvignon', 'Cabernet Franc'],
)

// 2. Vérification d'identité du domaine
assert.equal(verifierIdentiteDomaine('Bienvenue au Domaine Tempier à Bandol', 'Domaine Tempier'), true)
assert.equal(verifierIdentiteDomaine('Site garé à vendre — acheter ce nom de domaine', 'Domaine Tempier'), false)

// 3. Extraction strictement textuelle (cépages + %, élevage + mois, mention de garde)
const texte = `
Château de Pibarnon — Bandol Rouge 2019
Assemblage : 90% Mourvèdre, 10% Grenache.
Élevage de 20 mois en foudres de chêne.
Potentiel de garde : 15 à 25 ans (2024–2044).
`
const faits = extraireFaitsVerifies(texte, 'https://www.pibarnon.com/vins/rouge')
assert.equal(faits.source_url, 'https://www.pibarnon.com/vins/rouge')
assert.deepEqual(
  faits.cepages.map((c) => [c.name, c.pct]),
  [['Grenache', 10], ['Mourvèdre', 90]],
)
assert.equal(faits.elevage.type, 'foudre')
assert.equal(faits.elevage.mois, 20)
assert.deepEqual(faits.garde.fenetre_chiffree, [2024, 2044])
assert.deepEqual(faits.garde.duree_ans, [15, 25])

// 4. Sonde complète avec faux fetch (bloque /interdit via robots.txt, suit /vins/cuvee)
const fakeFetch = async (url) => {
  const u = String(url)
  if (u.endsWith('/robots.txt')) {
    return new Response('User-agent: *\nDisallow: /interdit/\n', { status: 200 })
  }
  if (u === 'https://domaine-test.example/') {
    return new Response(
      '<html><body><h1>Domaine Test</h1><a href="/interdit/secret">Secret</a><a href="/vins/cuvee-or">Cuvée Or</a></body></html>',
      { status: 200, headers: { 'content-type': 'text/html' } },
    )
  }
  if (u === 'https://domaine-test.example/vins/cuvee-or') {
    return new Response(
      '<html><body><h1>Domaine Test — Cuvée Or</h1><p>80% Syrah, 20% Viognier. Élevage 18 mois en barriques de chêne français. Potentiel de garde : 10 à 15 ans.</p></body></html>',
      { status: 200, headers: { 'content-type': 'text/html' } },
    )
  }
  return new Response('Not found', { status: 404 })
}

const r = await sonderDomaine(
  { name: 'Cuvée Or', producer: 'Domaine Test', appellation: 'Côte-Rôtie' },
  'https://domaine-test.example/',
  { fetchImpl: fakeFetch },
)
assert.equal(r.ok, true)
assert.equal(r.identite_ok, true)
assert.equal(r.pages_lues, 2)
assert.equal(r.faits.source_url, 'https://domaine-test.example/vins/cuvee-or')
assert.deepEqual(r.faits.cepages.map((c) => [c.name, c.pct]), [['Syrah', 80], ['Viognier', 20]])
assert.equal(r.faits.elevage.type, 'barrique')
assert.equal(r.faits.elevage.mois, 18)
assert.deepEqual(r.faits.garde.duree_ans, [10, 15])

console.log('lot C (lecteur page domaine) : tous les essais passent')
