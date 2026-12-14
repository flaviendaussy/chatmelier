#!/usr/bin/env node
// Essais de conformité Lot B (13/12) :
// 1. `suggestionsDeLaRecherche` extrait proprement les requêtes et l'encart Google Search.
// 2. `scan-label`, `taches-ia` (`verifier_apogee`) et `update-wine-values` n'écrivent plus
//    de résultat issu de Google Search dans `public.wines` et ne redistribuent plus `sources_web`.
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, dirname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'

const ici = dirname(fileURLToPath(import.meta.url))
const root = join(ici, '../..')

// 1. Tester `suggestionsDeLaRecherche` tiré directement du bloc partagé
const blocModeles = readFileSync(join(ici, 'bloc_modeles_gemini.ts'), 'utf8')
const fnStart = blocModeles.indexOf('function suggestionsDeLaRecherche')
const fnEnd = blocModeles.indexOf('// <<< Modèles Gemini <<<')
assert.ok(fnStart > 0 && fnEnd > fnStart, 'suggestionsDeLaRecherche introuvable')

const dossier = mkdtempSync(join(tmpdir(), 'lotb-'))
const fichier = join(dossier, 'lotb.mjs')
writeFileSync(fichier, stripTypeScriptTypes(blocModeles.slice(fnStart, fnEnd)) + '\nexport { suggestionsDeLaRecherche }\n')
const { suggestionsDeLaRecherche } = await import(pathToFileURL(fichier).href)
rmSync(dossier, { recursive: true, force: true })

assert.equal(suggestionsDeLaRecherche({}), null)
assert.equal(suggestionsDeLaRecherche({ candidates: [{ groundingMetadata: {} }] }), null)
assert.deepEqual(
  suggestionsDeLaRecherche({
    candidates: [{
      groundingMetadata: {
        webSearchQueries: ['Chateau Margaux 2015 drinking window', '  ', 'Chateau Margaux 2015 drinking window', 'Margaux 2015 apogee'],
        searchEntryPoint: { renderedContent: '<div>Google Search</div>' },
      },
    }],
  }),
  {
    requetes: ['Chateau Margaux 2015 drinking window', 'Margaux 2015 apogee'],
    html: '<div>Google Search</div>',
  },
)

// 2. Garde-fous statiques sur les 3 fonctions edge
const scanLabel = readFileSync(join(root, 'supabase/functions/scan-label/index.ts'), 'utf8')
assert.match(scanLabel, /async function enrichirLeCatalogue[\s\S]{0,400}if \(verifiee\) return/,
  'scan-label: enrichirLeCatalogue doit refuser toute écriture si verifiee===true')
assert.match(scanLabel, /suggestions_google:\s*suggestionsGoogle/,
  'scan-label: doit retourner suggestions_google à l\'appelant')
assert.match(scanLabel, /const venaitDeGoogle = fiche\.is_verified_online === true \|\| fiche\.external_links\?\.apogee_source === 'sources_web'/,
  'scan-label: depuisLeCatalogue ne doit pas redistribuer sources_web')

const tachesIa = readFileSync(join(root, 'supabase/functions/taches-ia/index.ts'), 'utf8')
assert.ok(!tachesIa.includes('garderLaVerification'),
  'taches-ia: garderLaVerification ne doit plus exister (aucune écriture verifier_apogee dans public.wines)')
assert.ok(!tachesIa.includes('verificationRecente'),
  'taches-ia: verificationRecente ne doit plus redistribuer sources_web depuis public.wines')
assert.ok(!tachesIa.includes("from('recits_des_vins')"),
  'taches-ia: recit_source ne doit plus lire ni écrire dans le cache partagé recits_des_vins')
assert.ok(tachesIa.includes(".in('methode', ['catalogue', 'fiche_domaine'])"),
  'taches-ia: cepages_des_vins ne doit servir que catalogue ou fiche_domaine (jamais recherche Google)')
assert.ok(!tachesIa.includes('if (sources.length > 0) await garderLaReponse'),
  'taches-ia: cepages ne doit plus écrire les résultats Google Search dans cepages_des_vins')
assert.ok(tachesIa.includes("from './fiche_domaine.ts'"),
  'taches-ia: cepages doit s\'appuyer sur fiche_domaine.ts (Lot C)')
assert.match(tachesIa, /suggestions_google:\s*suggestionsGoogle/,
  'taches-ia: doit retourner suggestions_google à l\'appelant')

const updateValues = readFileSync(join(root, 'supabase/functions/update-wine-values/index.ts'), 'utf8')
assert.ok(!updateValues.includes('enregistrerLaCote'),
  'update-wine-values: enregistrerLaCote ne doit plus écrire les cotes Google Search dans public.wines')
assert.match(updateValues, /suggestions_google:\s*suggestionsGoogle/,
  'update-wine-values: doit retourner suggestions_google à l\'appelant')

console.log('lot B (conformité Google Search) : tous les essais passent')
