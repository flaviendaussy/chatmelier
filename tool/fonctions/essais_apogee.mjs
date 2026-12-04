// Essais du bloc serveur de l'apogée (04/12) : `node tool/fonctions/essais_apogee.mjs`.
// Le bloc n'exporte rien (il est recopié dans les fonctions) : on le charge tel quel, avec `lireObjetJson`
// tiré de taches-ia, dans un module temporaire dont on retire les types.
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, dirname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'

const ici = dirname(fileURLToPath(import.meta.url))
const bloc = readFileSync(join(ici, 'bloc_apogee.ts'), 'utf8')
const taches = readFileSync(join(ici, '../../supabase/functions/taches-ia/index.ts'), 'utf8')
const debut = taches.indexOf('/** L\'objet JSON d\'une réponse')
const fin = taches.indexOf('function lireJson(')
assert.ok(debut > 0 && fin > debut, 'lireObjetJson introuvable dans taches-ia')
const source = bloc + '\n' + taches.slice(debut, fin) +
  '\nexport { validerFenetre, estUnVinAEnjeu, apogeeSansFenetre, metadonneesApogee, apogeeCepages, elevageMoisLu, apogeeTexte, lireObjetJson, fenetreDeFicheInvalide }\n'
const dossier = mkdtempSync(join(tmpdir(), 'apogee-'))
const fichier = join(dossier, 'bloc.mjs')
writeFileSync(fichier, stripTypeScriptTypes(source))
const m = await import(pathToFileURL(fichier).href)
rmSync(dossier, { recursive: true, force: true })

const A = 2026
const enjeu = (v, prix = null) => m.estUnVinAEnjeu({ wine_type: 'red', ...v }, prix, A)

// Vin à enjeu : icônes et prix avant les vins de pays ; faux amis écartés.
assert.equal(enjeu({ name: 'Sassicaia', vintage: 2022, appellation: 'Bolgheri Sassicaia', classification: 'IGT Toscana' }), true)
assert.equal(enjeu({ name: 'Masseto', vintage: 2022, appellation: 'IGT Toscana' }), true)
assert.equal(enjeu({ name: 'Tignanello', vintage: 2022, appellation: 'IGT Toscana' }, 120), true)
assert.equal(enjeu({ name: 'Grange des Pères', vintage: 2022, appellation: "IGP Pays d'Hérault" }, 60), true)
assert.equal(enjeu({ name: 'Bandol rosé', vintage: 2024, wine_type: 'rosé', appellation: 'Bandol' }, 28), true)
assert.equal(enjeu({ name: 'Crozes-Hermitage', vintage: 2023, appellation: 'Crozes-Hermitage' }, 13), false)
assert.equal(enjeu({ name: 'Château Truc', vintage: 2023, appellation: 'Saint-Émilion Grand Cru' }, 15), false)
assert.equal(enjeu({ name: 'Château Truc', vintage: 2023, appellation: 'Saint-Émilion Grand Cru Classé' }), true)
assert.equal(enjeu({ name: 'Clos Blanc', vintage: 2024, wine_type: 'white', appellation: 'Côtes de Provence', classification: 'Cru Classé' }), false)
assert.equal(enjeu({ name: 'Vermouth Rouge', vintage: 2019, wine_type: 'vermouth' }), false)
assert.equal(enjeu({ name: 'Hermitage', vintage: 2023, appellation: 'Hermitage' }), true)
assert.equal(enjeu({ name: 'Rosé', vintage: 2024, wine_type: 'rosé', appellation: 'Côtes de Provence' }, 12), false)
assert.equal(enjeu({ name: 'Taylor', vintage: 2022, wine_type: 'fortified', appellation: 'Porto Vintage' }), true)

// Sans fenêtre : apostrophes typographiques, tirets, vermouth, porto.
assert.equal(m.apogeeSansFenetre({ name: 'Banyuls Hors d’Âge', vintage: 2010, wine_type: 'fortified' }), true)
assert.equal(m.apogeeSansFenetre({ name: 'Porto Tawny 20-year-old', vintage: 2004, wine_type: 'porto' }), true)
assert.equal(m.apogeeSansFenetre({ name: 'Vermouth', vintage: 2019, wine_type: 'vermouth' }), true)
assert.equal(m.apogeeSansFenetre({ name: 'Château de la Tuilerie', vintage: 2015, wine_type: 'sweet', appellation: 'Sauternes' }), false)
assert.equal(m.apogeeTexte('d’Âge'), "d'age")

// Validation de la fenêtre.
const musar = { name: 'Château Musar', vintage: 2001, wine_type: 'red' }
assert.deepEqual(m.validerFenetre(musar, { ideal_drinking_start: 2009, ideal_drinking_end: 2043 }),
  { ideal_drinking_start: 2009, ideal_drinking_end: 2043, peak_drinking_start: 2021, peak_drinking_end: 2031 })
assert.equal(m.validerFenetre(musar, { ideal_drinking_start: 4, ideal_drinking_end: 8 }).ideal_drinking_start, null)
assert.equal(m.fenetreDeFicheInvalide({ ...musar, ideal_drinking_start: 1999, ideal_drinking_end: 2010 }), true)

// Métadonnées : la garde d'un sans-millésime seulement pour un vrai sans-millésime ; les vraies sources d'abord.
assert.equal(m.metadonneesApogee({ garde_nm_ans: 4 }, 'ia_sommelier', undefined, { name: 'Brut', wine_type: 'sparkling' }).garde_nm_ans, 4)
assert.equal(m.metadonneesApogee({ garde_nm_ans: 4 }, 'ia_sommelier', undefined, { name: 'Tawny', wine_type: 'fortified' }).garde_nm_ans, undefined)
assert.equal(m.metadonneesApogee({ garde_nm_ans: 4 }, 'ia_sommelier', undefined, musar).garde_nm_ans, undefined)
assert.deepEqual(m.metadonneesApogee({ sources_verified: ['dit'] }, 'sources_web', ['lu']).apogee_sources, ['lu'])

// Cépages et élevage propres.
assert.deepEqual(m.apogeeCepages(['Merlot', { name: 'Cabernet', pct: 40 }, null, { name: '' }]),
  [{ name: 'Merlot', pct: null }, { name: 'Cabernet', pct: 40 }])
assert.equal(m.elevageMoisLu(18), 18)
assert.equal(m.elevageMoisLu(700), null)
assert.equal(m.elevageMoisLu(true), null)

// Une réponse groundée préfixée d'une note « [1] ».
assert.deepEqual(m.lireObjetJson('Selon [1] et [2] :\n{"ideal_drinking_start": 2009, "ideal_drinking_end": 2043,}'),
  { ideal_drinking_start: 2009, ideal_drinking_end: 2043 })
assert.deepEqual(m.lireObjetJson('```json\n{"a": [1, 2]}\n```'), { a: [1, 2] })
assert.throws(() => m.lireObjetJson('[1] rien ici'))

console.log('bloc de l\'apogée : conforme')
