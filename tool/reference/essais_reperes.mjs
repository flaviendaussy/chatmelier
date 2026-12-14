// Essais des repères de la base dans scan-label (11/12) : `node tool/reference/essais_reperes.mjs`.
// Le bloc « Repères de la base » est tiré tel quel de la fonction (sans ses types), avec le module compilé
// qu'elle charge : ce qui est essayé ici est ce qui tourne en production.
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, dirname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'

const ici = dirname(fileURLToPath(import.meta.url))
const fonction = join(ici, '../../supabase/functions/scan-label')
const code = readFileSync(join(fonction, 'index.ts'), 'utf8')
const debut = code.indexOf('// >>> Repères de la base >>>')
const fin = code.indexOf('// <<< Repères de la base <<<')
assert.ok(debut > 0 && fin > debut, 'bloc des repères introuvable dans scan-label')
assert.ok(code.includes("import './ancre_du_vin.js'"), 'scan-label doit charger le module compilé')

const dossier = mkdtempSync(join(tmpdir(), 'reperes-'))
const fichier = join(dossier, 'bloc.mjs')
const blocApogee = readFileSync(join(ici, '../fonctions/bloc_apogee.ts'), 'utf8')
writeFileSync(fichier, stripTypeScriptTypes(blocApogee + '\n' + code.slice(debut, fin)) +
  '\nexport { reperesDeLaBase, texteDesReperes, niveauDesReperes }\n')
const m = await import(pathToFileURL(fichier).href)
rmSync(dossier, { recursive: true, force: true })

// Sans le module : rien, sans erreur.
assert.deepEqual(m.reperesDeLaBase({ name: 'Château de Pibarnon' }), {})
assert.equal(m.texteDesReperes({}), '')
assert.equal(m.niveauDesReperes({}), 'aucun')

await import(pathToFileURL(join(fonction, 'ancre_du_vin.js')).href)
assert.equal(typeof globalThis.ancreDuVin, 'function')

// Un domaine connu : ses cépages, son élevage imposé, sa fenêtre à lui.
const pibarnon = m.reperesDeLaBase({
  name: 'Château de Pibarnon', producer: 'Château de Pibarnon', vintage: 2019, wine_type: 'red', country: 'France',
  region: 'Provence', appellation: 'Bandol', alcohol_pct: 14.5, purchase_price: 32,
})
assert.equal(pibarnon.cuvee, 'Château de Pibarnon')
assert.equal(m.niveauDesReperes(pibarnon), 'cuvée')
const consigne = m.texteDesReperes(pibarnon)
assert.match(consigne, /^Reference from the Chatmelier wine base/)
assert.match(consigne, /Grape varieties of this wine: Mourvèdre, Grenache/)
assert.match(consigne, /large oak casks, 18 months \(minimum set by the appellation rules\)/)
assert.match(consigne, /Drinking window from our rules: 2023–2039, peak 2027–2034 \(for this estate, a classic vintage\)/)
assert.match(consigne, /give that reason in "apogee_note"/)

// Un inconnu d'une appellation générique : les cépages possibles de l'appellation, une fenêtre de catégorie.
const cdr = m.reperesDeLaBase({ name: 'Les Cigales', producer: 'Mas des Cigales', vintage: 2022, wine_type: 'red',
  country: 'France', region: 'Rhône', appellation: 'Côtes du Rhône' })
assert.equal(m.niveauDesReperes(cdr), 'catégorie')
assert.match(m.texteDesReperes(cdr), /Grape varieties allowed or usual in this appellation for this colour: Grenache/)
assert.match(m.texteDesReperes(cdr), /for this category, standard rank, a classic vintage/)

// Un millésime précoce se dit ; un vin sans millésime n'a pas de fenêtre ; un spiritueux, rien.
assert.match(m.texteDesReperes(m.reperesDeLaBase({ name: 'Château Potensac', vintage: 2011, wine_type: 'red',
  country: 'France', region: 'Bordeaux', appellation: 'Médoc' })), /an early-drinking vintage/)
const sansMillesime = m.reperesDeLaBase({ name: 'Brut Réserve', wine_type: 'sparkling', appellation: 'Champagne' })
assert.equal(sansMillesime.fenetre, undefined)
assert.doesNotMatch(m.texteDesReperes(sansMillesime), /Drinking window/)
assert.deepEqual(m.reperesDeLaBase({ name: 'Ricard Pastis de Marseille', wine_type: 'spirit' }), {})

// Une grappa di Barolo n'est pas un Barolo ; un muté oxydatif garde ses cépages, pas de fenêtre.
assert.deepEqual(m.reperesDeLaBase({ name: 'Grappa di Barolo', wine_type: 'grappa', vintage: 2015, country: 'Italy',
  appellation: 'Barolo' }), {})
assert.deepEqual(m.reperesDeLaBase({ name: 'Bas-Armagnac', wine_type: 'eau-de-vie', vintage: 1985 }), {})
const colheita = m.reperesDeLaBase({ name: 'Colheita', producer: 'Niepoort', vintage: 2005, wine_type: 'fortified',
  country: 'Portugal', region: 'Douro', appellation: 'Porto' })
assert.equal(colheita.fenetre, undefined)

// Une appellation regroupée dans la base : son voisin n'est jamais nommé comme l'appellation du vin.
const rosso = m.reperesDeLaBase({ name: 'Rosso di Montalcino', producer: 'Il Poggione', vintage: 2021, wine_type: 'red',
  country: 'Italy', region: 'Toscana', appellation: 'Rosso di Montalcino' })
assert.doesNotMatch(m.texteDesReperes(rosso), /Appellation: Brunello/)
assert.match(m.texteDesReperes(rosso), /Sangiovese/)

// Une fenêtre de catégorie laisse le sommelier suivre ce qu'il sait du domaine (banc du 11/12) ; celle d'un
// domaine connu le tient. L'élevage d'usage n'est jamais présenté comme celui de la bouteille.
const brand = m.texteDesReperes(m.reperesDeLaBase({ name: 'Riesling Grand Cru Brand', producer: 'Domaine Zind-Humbrecht',
  vintage: 2018, wine_type: 'white', country: 'France', region: 'Alsace', appellation: 'Alsace Grand Cru Brand' }))
assert.match(brand, /not for this estate: if you know this estate or cuvée well, follow what you know/)
const consignePibarnon = m.texteDesReperes(m.reperesDeLaBase({ name: 'Château de Pibarnon', producer: 'Château de Pibarnon',
  vintage: 2019, wine_type: 'red', country: 'France', region: 'Provence', appellation: 'Bandol' }))
assert.match(consignePibarnon, /Keep the drinking window close to it/)
assert.doesNotMatch(consignePibarnon, /not for this estate/)
assert.match(consignePibarnon, /Typical, not known for this bottle/)

// Inventaire AOP européennes (Candiago 2022 CC0 + eAmbrosia) : une AOP UE hors régions calibrées
// reçoit son identifiant officiel, son rendement maximal et ses cépages focalisés.
const roannaise = m.reperesDeLaBase({ name: 'Domaine Sérol', appellation: 'Côte Roannaise', country: 'France',
  wine_type: 'red', vintage: 2022 })
assert.equal(roannaise.aop_eu_id, 'PDO-FR-A0201')
assert.equal(m.niveauDesReperes(roannaise), 'appellation')
assert.match(m.texteDesReperes(roannaise), /Official EU PDO appellation: Côte Roannaise \(PDO-FR-A0201, max legal yield 66 hl\/ha\)/)
assert.match(m.texteDesReperes(roannaise), /Gamay/)

// Une lecture abîmée ne casse rien.
assert.deepEqual(m.reperesDeLaBase(null), {})
assert.deepEqual(m.reperesDeLaBase({ name: { injecte: true }, vintage: 'deux mille' }), {})

console.log('repères de la base : tous les essais passent')
