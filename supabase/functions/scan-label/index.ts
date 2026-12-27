import { serve } from 'https://deno.land/std@0.177.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.0'
// Les repères de la base de Chatmelier (11/12) : le code Dart de l'app, compilé en JavaScript par
// `tool/reference/compiler_ancre.py`. Il pose `globalThis.ancreDuVin`.
import './ancre_du_vin.js'
// Lot C (13/12) : vérification en tâche de fond de la fiche officielle du domaine (cépages/élevage).
import { sonderDomaineServeur, estUrlPubliqueSure } from './fiche_domaine.ts'

// Sans `_shared/` (l'import inutilisé de rate_limit.ts faisait échouer le déploiement par le Dashboard).
// Depuis le 11/12, le dossier porte aussi `ancre_du_vin.js`, importé ci-dessous : le déploiement passe par
// la CLI (supabase-deploy.yml), qui l'emporte avec index.ts.

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-chatmelier-client',
}

// Remplaçable pour les essais en local contre un faux serveur ; Google en production.
const GEMINI_BASE = Deno.env.get('GEMINI_BASE_URL') ?? 'https://generativelanguage.googleapis.com'

// Le modèle de chaque tâche se règle dans app_config.modeles_ia (nom exact choisi par le
// banc d'essai), sans redéploiement (V2.3). Par défaut : le plus récent Flash stable.
const REGLAGES_PAR_DEFAUT: Record<string, Reglage> = {
  // Lire une étiquette ne demande pas de réfléchir : le 29/09, 552 des 663 jetons de sortie
  // de la lecture étaient de la réflexion, facturée au prix de la sortie.
  scan_etiquette_lecture: { modele: 'flash', reflexion: 'minimal' },
  scan_etiquette_description: { modele: 'flash', reflexion: 'low' },
}

// Un modèle bloqué ne doit pas consommer tout le budget de la fonction : au-delà, on
// passe au suivant (même leçon que scan-menu, 29/09). La recherche Google allonge
// l'appel, d'où un délai plus large quand elle est active.
const DELAI_LECTURE_MS = 25_000
const DELAI_RECHERCHE_MS = 40_000

interface AppelGemini {
  resultat: any
  modele: string
  usage: unknown
  // Vrai seulement si Gemini a réellement lancé des recherches : la présence de l'outil
  // dans la requête ne garantit pas qu'il s'en soit servi.
  recherche: boolean
  requetes: number
  reflexion: string | null
  // La réponse ne se lisait pas en JSON : l'appel est payé quand même, il se compte.
  illisible: boolean
  suggestions?: { requetes: string[]; html: string | null } | null
}

function lireJson(raw: string): any {
  let texte = raw
  if (texte.includes('```json')) texte = texte.split('```json')[1].split('```')[0].trim()
  else if (texte.includes('```')) texte = texte.split('```')[1].split('```')[0].trim()
  try {
    return JSON.parse(texte)
  } catch {
    const repare = texte.replace(/,\s*([\}\]])/g, '$1')
    const debut = repare.indexOf('{')
    const fin = repare.lastIndexOf('}')
    if (debut !== -1 && fin > debut) return JSON.parse(repare.substring(debut, fin + 1))
    throw new Error('Réponse non JSON')
  }
}

// >>> Modèles Gemini : bloc commun aux fonctions (source : tool/fonctions/bloc_modeles_gemini.ts) >>>
// Recopié dans chaque fonction par `python3 tool/fonctions/synchroniser.py` : le déploiement
// par le Dashboard demande un fichier unique. Ne pas le modifier ici, mais dans la source.
//
// Aucun numéro de version de Gemini n'est écrit dans ce code (V2.3 · K8). Le réglage d'une
// tâche vient de app_config.modeles_ia : soit un nom exact (« gemini-3.1-flash-lite »),
// choisi par le banc d'essai, soit une famille (« flash », « flash-lite », « pro ») : le plus
// récent modèle stable de cette famille que Google publie. Si le modèle réglé échoue (retiré,
// saturé), le plus récent de sa famille prend le relais, puis celui de l'autre famille, trois
// modèles au plus. Un niveau de réflexion refusé par un modèle monte d'un cran. Gemini 3.9,
// 4.0… arrivent sans toucher au code : le banc les essaie d'office, et une ligne de
// app_config les adopte.
//
// Un modèle que Google ne connaît plus (404 : retiré, ou nom mal écrit dans app_config) est
// écarté six heures sans être rappelé à chaque requête, et signalé au journal des erreurs de
// la console (« IA_MODELE ») : le relais sert, mais le réglage est à changer.

type Reglage = { modele: string; reflexion: string | null }
type AppelReussi = { data: any; modele: string; reflexion: string | null }

const FAMILLES_GEMINI = ['flash-lite', 'flash', 'pro']
const NIVEAUX_DE_REFLEXION = ['minimal', 'low', 'medium', 'high']
const MODELES_ESSAYES_AU_PLUS = 3
const SIX_HEURES = 6 * 3600_000
let catalogueDesModeles: { quand: number; modeles: string[] } | null = null
// Le niveau qu'un modèle a accepté, pour un niveau demandé : « modèle|niveau demandé » →
// niveau servi. Clé sur le modèle seul jusqu'au 23/10 : le premier niveau qui passait
// restait collé au modèle, quel que soit le réglage — « minimal » réglé dans la console
// servait « low » tant que l'instance vivait, et une tâche en « low » imposait son niveau aux
// autres tâches du même modèle (essai en production du 23/10).
const niveauxRetenus = new Map<string, string | null>()
const modelesIntrouvables = new Map<string, number>()

function estIntrouvable(modele: string): boolean {
  const quand = modelesIntrouvables.get(modele)
  return quand !== undefined && Date.now() - quand < SIX_HEURES
}

function familleDe(nom: string): string {
  return FAMILLES_GEMINI.find((f) => nom === f || nom.includes(`-${f}`)) ?? 'flash'
}

function versionDe(nom: string): number[] {
  const m = /^gemini-(\d+(?:\.\d+)*)-/.exec(nom)
  return m ? m[1].split('.').map(Number) : []
}

function plusRecentDabord(a: string, b: string): number {
  const va = versionDe(a)
  const vb = versionDe(b)
  for (let i = 0; i < Math.max(va.length, vb.length); i++) {
    const d = (vb[i] ?? 0) - (va[i] ?? 0)
    if (d !== 0) return d
  }
  return 0
}

// Stable : « gemini-<version>-<famille> », sans préversion, ni date, ni variante (tts, live…).
function estUnModeleStable(nom: string): boolean {
  return /^gemini-\d+(?:\.\d+)*-(flash-lite|flash|pro)$/.test(nom)
}

// Une famille (« flash ») se résout par la liste ; un nom (« gemini-… ») se prend tel quel.
function estUneFamille(reglage: string): boolean {
  return FAMILLES_GEMINI.includes(reglage)
}

async function modelesStables(apiKey: string): Promise<string[]> {
  if (catalogueDesModeles && Date.now() - catalogueDesModeles.quand < SIX_HEURES) return catalogueDesModeles.modeles
  try {
    const res = await fetch(`${GEMINI_BASE}/v1beta/models?pageSize=1000`, {
      headers: { 'x-goog-api-key': apiKey },
      signal: AbortSignal.timeout(5_000),
    })
    if (!res.ok) throw new Error(`liste des modèles : ${res.status}`)
    const data = await res.json()
    const modeles = (Array.isArray(data.models) ? data.models : [])
      .filter((m: any) => Array.isArray(m.supportedGenerationMethods) && m.supportedGenerationMethods.includes('generateContent'))
      .map((m: any) => String(m.name ?? '').replace(/^models\//, ''))
      .filter(estUnModeleStable)
      .sort(plusRecentDabord)
    catalogueDesModeles = { quand: Date.now(), modeles }
    return modeles
  } catch (e) {
    console.warn('Liste des modèles indisponible :', e instanceof Error ? e.message : e)
    return []
  }
}

// Les relais, du plus proche au plus lointain : le plus récent de la famille, puis celui de
// l'autre famille ; sans liste, l'alias « -latest » que Google tient à jour.
async function modelesDeRelais(apiKey: string, reglage: string, dejaEssayes: Set<string>): Promise<string[]> {
  const famille = familleDe(reglage)
  const autre = famille === 'flash-lite' ? 'flash' : 'flash-lite'
  const stables = await modelesStables(apiKey)
  const libre = (m: string) => !dejaEssayes.has(m) && !estIntrouvable(m)
  const premier = (f: string) => stables.find((m) => familleDe(m) === f && libre(m))
  const relais = [premier(famille), premier(autre)].filter((m): m is string => !!m)
  if (relais.length > 0) return relais
  return [`gemini-${famille}-latest`].filter(libre)
}

// Le cran de réflexion au-dessus ; après « high », sans réglage ; sans réglage, plus rien.
function niveauAuDessus(niveau: string | null): string | null | undefined {
  if (niveau === null) return undefined
  const i = NIVEAUX_DE_REFLEXION.indexOf(niveau)
  return i >= 0 && i < NIVEAUX_DE_REFLEXION.length - 1 ? NIVEAUX_DE_REFLEXION[i + 1] : null
}

// Appelle Gemini pour une tâche : le modèle réglé, puis ses relais. `corpsPour(niveau)`
// construit le corps de la requête (niveau nul : sans thinkingConfig). `utilisable(data)`,
// s'il est donné, écarte une réponse vide ou illisible : le modèle suivant prend la main.
// Le modèle rendu est celui que Google a réellement servi (modelVersion), pour le tarif.
async function appelerGemini(
  apiKey: string,
  reglage: Reglage,
  corpsPour: (niveau: string | null) => Record<string, unknown>,
  delaiMs: number,
  utilisable?: (data: any) => boolean,
  // Une échéance de l'appelant (la cote, 02/12) : passée, l'appel en cours s'arrête et aucun relais ne part.
  annuler?: AbortSignal,
): Promise<AppelReussi> {
  const essayes = new Set<string>()
  const introuvables: string[] = []
  let appels = 0
  let derniereErreur: unknown = null
  const famille = estUneFamille(reglage.modele)
  const candidats = famille ? await modelesDeRelais(apiKey, reglage.modele, essayes) : [reglage.modele]
  let relaisAjoutes = famille
  for (let i = 0; appels < MODELES_ESSAYES_AU_PLUS; i++) {
    if (i === candidats.length) {
      if (relaisAjoutes) break
      relaisAjoutes = true
      candidats.push(...(await modelesDeRelais(apiKey, reglage.modele, essayes)))
      if (i === candidats.length) break
    }
    if (annuler?.aborted) throw new Error('délai')
    const modele = candidats[i]
    essayes.add(modele)
    // Déjà introuvable dans cette instance : le relais, sans rappeler Google.
    if (estIntrouvable(modele)) continue
    appels++
    const demande = `${modele}|${reglage.reflexion ?? 'aucun'}`
    let niveau: string | null | undefined = niveauxRetenus.has(demande) ? niveauxRetenus.get(demande)! : reglage.reflexion
    while (niveau !== undefined) {
      try {
        const res = await fetch(`${GEMINI_BASE}/v1beta/models/${modele}:generateContent`, {
          method: 'POST',
          // La clé voyage dans l'en-tête, pas dans l'adresse : un message d'erreur réseau cite l'adresse.
          headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
          body: JSON.stringify(corpsPour(niveau)),
          signal: annuler ? AbortSignal.any([AbortSignal.timeout(delaiMs), annuler]) : AbortSignal.timeout(delaiMs),
        })
        if (res.ok) {
          const data = await res.json()
          if (utilisable && !utilisable(data)) {
            console.warn(`Model ${modele} : réponse vide ou illisible`)
            derniereErreur = new Error(`Model ${modele} : réponse vide`)
            niveau = undefined
            continue
          }
          niveauxRetenus.set(demande, niveau)
          const servi = typeof data.modelVersion === 'string' && data.modelVersion
            ? data.modelVersion.replace(/^models\//, '')
            : modele
          await signalerDesModelesIntrouvables(introuvables, servi)
          return { data, modele: servi, reflexion: niveau }
        }
        const texte = await res.text()
        console.warn(`Model ${modele} (réflexion ${niveau ?? 'par défaut'}) returned ${res.status}: ${texte.slice(0, 300)}`)
        derniereErreur = new Error(`Model ${modele} error (${res.status})`)
        if (res.status === 404) {
          modelesIntrouvables.set(modele, Date.now())
          introuvables.push(modele)
        }
        // Un niveau de réflexion refusé : le cran au-dessus, puis sans réglage.
        niveau = res.status === 400 && niveau !== null && /thinking/i.test(texte) ? niveauAuDessus(niveau) : undefined
      } catch (e) {
        if (annuler?.aborted) throw new Error('délai')
        console.warn(`Model ${modele} failed:`, e instanceof Error ? e.message : e)
        derniereErreur = e
        niveau = undefined
      }
    }
  }
  await signalerDesModelesIntrouvables(introuvables, null)
  throw derniereErreur || new Error('All Gemini models failed')
}

// Une ligne au journal des erreurs de la console (admin_erreurs, tag IA_MODELE) : une fois
// par modèle et par instance, puisqu'il est ensuite écarté. Rien de personnel n'y figure.
async function signalerDesModelesIntrouvables(introuvables: string[], servi: string | null): Promise<void> {
  const url = Deno.env.get('SUPABASE_URL')
  const cle = Deno.env.get('SUPABASE_ANON_KEY')
  if (introuvables.length === 0 || !url || !cle) return
  const message = `Modèle réglé introuvable chez Google (retiré, ou mal écrit dans app_config.modeles_ia) : ${introuvables.join(', ')}. ` +
    (servi ? `Le relais ${servi} a répondu. ` : 'Aucun relais n\'a répondu. ') +
    'Relancer le banc d\'essai et appliquer sa ligne SQL.'
  try {
    const { error } = await createClient(url, cle, { auth: { persistSession: false } })
      .from('app_diagnostic_logs')
      .insert({ tag: 'IA_MODELE', level: servi ? 'warning' : 'error', message, platform: 'serveur',
                metadata: { introuvables, servi } })
      .abortSignal(AbortSignal.timeout(3_000))
    if (error) console.warn('Signalement non écrit :', error.message)
  } catch (e) {
    console.warn('Signalement non écrit :', e instanceof Error ? e.message : e)
  }
}

// Le texte d'une réponse, sans les pensées du modèle.
function texteDeLaReponse(data: any): string {
  return data?.candidates?.[0]?.content?.parts?.filter((p: any) => !p.thought).map((p: any) => p.text ?? '').join('') ?? ''
}
// Une recherche Google a-t-elle eu lieu, et combien de requêtes ? Gemini 3.x les liste dans
// `groundingMetadata.webSearchQueries` ; Gemini 4 peut ne remplir que les sources lues
// (`groundingChunks`, `groundingSupports`) ou l'encart de recherche (`searchEntryPoint`) : la cote
// jetait une réponse sourcée en la croyant tirée de mémoire (02/12). Une seule trace suffit.
function requetesDeRecherche(data: any): number {
  const g = data?.candidates?.[0]?.groundingMetadata
  if (!g || typeof g !== 'object') return 0
  const requetes = Array.isArray(g.webSearchQueries) ? g.webSearchQueries.length : 0
  if (requetes > 0) return requetes
  const traces = (Array.isArray(g.groundingChunks) && g.groundingChunks.length > 0) ||
    (Array.isArray(g.groundingSupports) && g.groundingSupports.length > 0) ||
    typeof g.searchEntryPoint?.renderedContent === 'string'
  return traces ? 1 : 0
}

// Suggestions de recherche Google à afficher à l'utilisateur qui a lancé la requête (conditions Gemini API,
// lot B 13/12) : requêtes suivies et encart HTML éventuel. Ne sont jamais stockées en catalogue partagé.
function suggestionsDeLaRecherche(data: any): { requetes: string[]; html: string | null } | null {
  const g = data?.candidates?.[0]?.groundingMetadata
  if (!g || typeof g !== 'object') return null
  const requetes = Array.isArray(g.webSearchQueries)
    ? [...new Set(g.webSearchQueries.map((q: unknown) => typeof q === 'string' ? q.trim() : '').filter((q: string) => q.length > 0))].slice(0, 6)
    : []
  const html = typeof g.searchEntryPoint?.renderedContent === 'string' && g.searchEntryPoint.renderedContent.trim()
    ? g.searchEntryPoint.renderedContent.trim()
    : null
  if (requetes.length === 0 && !html) return null
  return { requetes, html }
}
// <<< Modèles Gemini <<<

// La lecture ou la description d'une étiquette, avec ou sans recherche Google.
async function appelerPourLaFiche(
  apiKey: string, contents: any[], reglage: Reglage, avecRecherche = false, temperature?: number,
): Promise<AppelGemini> {
  const appel = await appelerGemini(apiKey, reglage, (niveau) => {
    const generationConfig: Record<string, unknown> = {}
    // 0,15 pour une description structurée (04/12) : à 1, deux scans du même vin ne donnaient pas la
    // même garde.
    if (temperature !== undefined) generationConfig.temperature = temperature
    // L'outil de recherche et la sortie JSON imposée ne se combinent pas : avec la
    // recherche, on lit le JSON dans le texte.
    if (!avecRecherche) generationConfig.responseMimeType = 'application/json'
    if (niveau) generationConfig.thinkingConfig = { thinkingLevel: niveau }
    const corps: Record<string, unknown> = { contents, generationConfig }
    if (avecRecherche) corps.tools = [{ google_search: {} }]
    return corps
  }, avecRecherche ? DELAI_RECHERCHE_MS : DELAI_LECTURE_MS)
  const n = requetesDeRecherche(appel.data)
  let resultat: any = {}
  let illisible = false
  try {
    resultat = lireJson(texteDeLaReponse(appel.data) || '{}')
  } catch (_) {
    illisible = true
  }
  return {
    resultat,
    illisible,
    modele: appel.modele,
    usage: appel.data.usageMetadata ?? null,
    recherche: avecRecherche && n > 0,
    requetes: n,
    reflexion: appel.reflexion,
    suggestions: avecRecherche && n > 0 ? suggestionsDeLaRecherche(appel.data) : null,
  }
}

// >>> Garde IA : bloc commun aux fonctions (source : tool/fonctions/bloc_garde_ia.ts) >>>
// Recopié dans chaque fonction par `python3 tool/fonctions/synchroniser.py` : le déploiement
// par le Dashboard demande un fichier unique. Ne pas le modifier ici, mais dans la source.
//
// Tout échoue FERMÉ (audit du 01/12). Sans session : refus, sauf si
// app_config.ia_session_obligatoire vaut explicitement `false` ; un réglage illisible vaut
// « obligatoire ». Un quota que la base ne peut pas compter arrête l'appel (503) : avant, une
// panne de la base rendait l'IA gratuite et sans limite. Une image est jugée sur ses octets,
// jamais sur le type qu'annonce l'appelant. Une erreur interne reste au journal de la fonction.

type Personne = { id: string; anonyme: boolean }

const IMAGE_MAX_OCTETS = 5 * 1024 * 1024
const IMAGES_MAX_OCTETS = 12 * 1024 * 1024
const requetesParAdresse = new Map<string, { n: number; jusqua: number }>()

function reponseDeGarde(obj: unknown, statut: number, entetes: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(obj), { status: statut, headers: { ...corsHeaders, ...entetes, 'Content-Type': 'application/json' } })
}

/** La personne de la session (un compte, ou la session anonyme que l'app ouvre), ou nul. */
async function personneDe(supabase: any): Promise<Personne | null> {
  try {
    const { data } = await supabase.auth.getUser()
    const u = data?.user
    return typeof u?.id === 'string' ? { id: u.id, anonyme: u.is_anonymous === true } : null
  } catch (_) {
    return null // jeton absent, expiré, ou clé publique seule
  }
}

/** Compte un appel dans le quota du jour : nul s'il est permis, sinon le refus à rendre. */
async function compterAuQuota(supabase: any, fonction: string): Promise<Response | null> {
  for (let essai = 0; essai < 2; essai++) {
    try {
      const { data, error } = await supabase.rpc('consommer_quota_ia', { p_fonction: fonction })
      if (!error && data?.autorise === true) return null
      if (!error && data?.autorise === false && data.raison === 'limite') {
        return reponseDeGarde({ error: 'limite_du_jour', limite: data.limite, anonyme: data.anonyme === true }, 429)
      }
      if (!error && data?.autorise === false && data.raison === 'sans_session') {
        return reponseDeGarde({ error: 'session_requise' }, 401)
      }
      console.error(`Quota illisible (${fonction}) :`, error?.message ?? JSON.stringify(data))
    } catch (e) {
      console.error(`Quota illisible (${fonction}) :`, e instanceof Error ? e.message : e)
    }
    if (essai === 0) await new Promise((r) => setTimeout(r, 250))
  }
  return reponseDeGarde({ error: 'quota_indisponible' }, 503, { 'Retry-After': '5' })
}

/**
 * La session, puis le quota (sauf `compter: false` : la fonction le compte elle-même, une fois la
 * requête jugée valable). Sans session permise (réglage explicite), une limite par adresse.
 */
async function garderIA(
  req: Request, supabase: any, fonction: string, sessionObligatoire: boolean, { compter = true, parMinute = 10 } = {},
): Promise<{ refus: Response | null; personne: Personne | null }> {
  const personne = await personneDe(supabase)
  if (personne) personnesDesRequetes.set(req, personne.id)
  if (personne) return { refus: compter ? await compterAuQuota(supabase, fonction) : null, personne }
  if (sessionObligatoire) return { refus: reponseDeGarde({ error: 'session_requise' }, 401), personne: null }
  const adresse = `${fonction}:${(req.headers.get('x-forwarded-for') ?? 'anon').split(',')[0].trim()}`
  const maintenant = Date.now()
  const vu = requetesParAdresse.get(adresse)
  if (!vu || maintenant >= vu.jusqua) {
    requetesParAdresse.set(adresse, { n: 1, jusqua: maintenant + 60_000 })
    return { refus: null, personne: null }
  }
  vu.n++
  if (vu.n <= parMinute) return { refus: null, personne: null }
  return {
    refus: reponseDeGarde({ error: 'trop_de_requetes' }, 429, { 'Retry-After': String(Math.ceil((vu.jusqua - maintenant) / 1000)) }),
    personne: null,
  }
}

/** Le type d'une image en base64, lu dans ses premiers octets, ou nul (ni JPEG, ni PNG, ni WebP). */
function typeDeLImage(b64: string): string | null {
  let debut = ''
  try { debut = atob(b64.slice(0, 16)) } catch (_) { return null }
  if (debut.startsWith('\xff\xd8\xff')) return 'image/jpeg'
  if (debut.startsWith('\x89PNG')) return 'image/png'
  if (debut.startsWith('RIFF') && debut.slice(8, 12) === 'WEBP') return 'image/webp'
  return null
}

/** Les images d'une requête, prêtes pour Gemini, ou le refus à rendre. */
function imagesPourGemini(images: unknown[], auPlus: number): { parts: any[]; refus: Response | null } {
  const parts: any[] = []
  let total = 0
  for (const brute of images.slice(0, auPlus)) {
    if (typeof brute !== 'string' || brute.length === 0) continue
    const data = brute.startsWith('data:') ? brute.slice(brute.indexOf(',') + 1) : brute
    const octets = Math.floor(data.length * 3 / 4)
    total += octets
    if (octets > IMAGE_MAX_OCTETS || total > IMAGES_MAX_OCTETS) {
      return { parts: [], refus: reponseDeGarde({ error: 'image_trop_lourde' }, 413) }
    }
    const mimeType = typeDeLImage(data)
    if (!mimeType) return { parts: [], refus: reponseDeGarde({ error: 'image_refusee' }, 415) }
    parts.push({ inlineData: { data, mimeType } })
  }
  return { parts, refus: null }
}

/** Le corps d'une requête, sans charger une charge démesurée : un JSON, ou le refus à rendre. */
async function lireLeCorps(req: Request, octetsMax: number): Promise<{ corps: any; refus: Response | null }> {
  const annonce = Number(req.headers.get('content-length') ?? 0)
  if (annonce > octetsMax) return { corps: null, refus: reponseDeGarde({ error: 'requete_trop_lourde' }, 413) }
  try {
    const brut = await req.text()
    if (brut.length > octetsMax) return { corps: null, refus: reponseDeGarde({ error: 'requete_trop_lourde' }, 413) }
    const corps = JSON.parse(brut)
    if (corps && typeof corps === 'object' && !Array.isArray(corps)) return { corps, refus: null }
  } catch (_) { /* illisible */ }
  return { corps: null, refus: reponseDeGarde({ error: 'requete_illisible' }, 400) }
}
// Les coûts écrits par le serveur (audit 1.2, migration 20261202040000). L'app les écrivait seule :
// une app qui ne les envoie pas (ancienne, coupée, trafiquée) laissait l'IA sans facture. Quand
// `app_config.couts_par_le_serveur` vaut `true`, chaque réponse qui porte des `couts` les écrit
// d'abord dans `ai_cost_events`, au prix de `tarifs_ia`, et rend leur `id` : l'app 1.17 garde
// l'événement pour ses statistiques sans le renvoyer (et la table refuse un `event_id` en double).
// Éteint tant que des 1.16 tournent : elles écriraient chaque appel une seconde fois.
const personnesDesRequetes = new WeakMap<Request, string>()
let reglageDesCouts: { actif: boolean; jusqua: number } | null = null

async function coutsParLeServeur(serveur: any): Promise<boolean> {
  if (reglageDesCouts && Date.now() < reglageDesCouts.jusqua) return reglageDesCouts.actif
  let actif = false
  try {
    const { data } = await serveur.from('app_config').select('valeur').eq('cle', 'couts_par_le_serveur').maybeSingle()
    actif = data?.valeur === true
  } catch (_) { /* illisible : l'app écrit, comme avant */ }
  reglageDesCouts = { actif, jusqua: Date.now() + 60_000 }
  return actif
}

/** Ce que l'app dit d'elle (`x-chatmelier-client` : « android/1.17.0+90/release »), nettoyé. */
function clientDe(req: Request): { plateforme: string; version: string | null; build: string } {
  const [p, v, b] = (req.headers.get('x-chatmelier-client') ?? '').split('/')
  return {
    // Les valeurs que la table accepte (`ai_cost_events_platform_check`).
    plateforme: ['android', 'ios', 'web'].includes(p) ? p : 'other',
    version: /^\d{1,3}\.\d{1,3}\.\d{1,3}\+\d{1,5}$/.test(v ?? '') ? v : null,
    build: ['release', 'debug', 'profile'].includes(b) ? b : 'release',
  }
}

// Un nom propre au bloc : taches-ia a déjà son `entier`, et deux déclarations empêchaient la fonction de démarrer.
const jetonsEntiers = (n: unknown) => (typeof n === 'number' && Number.isFinite(n) && n > 0 ? Math.round(n) : 0)

/** Le gestionnaire d'une fonction, dont chaque réponse porteuse de `couts` les fait écrire. */
function avecLesCouts(traiter: (req: Request) => Promise<Response>): (req: Request) => Promise<Response> {
  return async (req) => noterLesCouts(req, await traiter(req))
}

async function noterLesCouts(req: Request, reponse: Response): Promise<Response> {
  const userId = personnesDesRequetes.get(req)
  if (!userId || !reponse.ok || !(reponse.headers.get('Content-Type') ?? '').includes('application/json')) return reponse
  try {
    const serveur = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '')
    if (!(await coutsParLeServeur(serveur))) return reponse
    const corps = await reponse.clone().json()
    const couts = corps?.couts
    if (!Array.isArray(couts) || couts.length === 0) return reponse
    const lignes = couts.map((c: any) => {
      const u = c?.usageMetadata ?? {}
      return {
        fonction: String(c?.fonction ?? 'ia').slice(0, 60),
        modele: String(c?.modele ?? 'inconnu').slice(0, 80),
        entree: jetonsEntiers(u.promptTokenCount),
        // Comme l'app : la réflexion se paie au prix de la sortie.
        sortie: jetonsEntiers(u.candidatesTokenCount) + jetonsEntiers(u.thoughtsTokenCount),
        recherche: c?.recherche === true,
        requetes: jetonsEntiers(c?.requetes),
      }
    })
    const { data, error } = await serveur.rpc('noter_couts_ia', { p_user: userId, p_client: clientDe(req), p_couts: lignes })
    if (error || !Array.isArray(data) || data.length !== couts.length) {
      console.warn('Coûts non écrits par le serveur :', error?.message ?? 'réponse inattendue')
      return reponse
    }
    corps.couts = couts.map((c: any, i: number) => ({ ...c, id: data[i] }))
    return new Response(JSON.stringify(corps), { status: reponse.status, headers: reponse.headers })
  } catch (e) {
    console.warn('Coûts non écrits par le serveur :', e instanceof Error ? e.message : e)
    return reponse
  }
}
// <<< Garde IA <<<

// >>> Apogée : bloc commun aux fonctions (source : tool/fonctions/bloc_apogee.ts) >>>
// Recopié dans chaque fonction par `python3 tool/fonctions/synchroniser.py` : le déploiement
// par le Dashboard demande un fichier unique. Ne pas le modifier ici, mais dans la source.
//
// La fenêtre de garde d'un vin (refonte du 04/12). Les mêmes règles que l'app (`apogee.dart`) :
// - aucune fenêtre pour un vin sans millésime, un spiritueux, une liqueur, un muté oxydatif ;
// - une fenêtre se valide avant d'être écrite : des années réelles (≥ 1900), rien avant la vendange,
//   une fin après le début, au moins un an de vie, pas plus que ce que la couleur permet physiquement,
//   et des bornes rangées (millésime ≤ début ≤ pic ≤ fin du pic ≤ fin) ;
// - la recherche Google ne part d'elle-même que pour un « vin à enjeu ».

const APOGEE_PREMIERE_ANNEE = 1900
const APOGEE_TYPES_SPIRITUEUX = new Set([
  'spirit', 'spiritueux', 'liqueur', 'whisky', 'whiskey', 'bourbon', 'scotch', 'gin', 'rum', 'rhum', 'vodka', 'tequila',
  'mezcal', 'cognac', 'armagnac', 'calvados', 'grappa', 'eau-de-vie', 'eau de vie', 'pisco', 'brandy', 'aperitif', 'bitter',
  'vermouth',
])
const APOGEE_OXYDATIF = /\b(tawny|colheita|madere|madeira|sercial|verdelho|bual|boal|malmsey|sherry|xeres|jerez|fino|manzanilla|amontillado|oloroso|palo cortado|pedro ximenez|marsala|rancio|hors d'age|ambre|tuile|vermouth|vermut|pineau des charentes|floc de gascogne|macvin|ratafia)\b|\b\d{2}[\s-]*(ans|years?|anos|años|anni)([\s-]*old)?\b/
const APOGEE_VIN_DE_PAYS = /\b(igp|igt|vdp|vin de pays|vin de france|vdf|vino de la tierra|landwein|vin de table|table wine|vino da tavola)\b/
// Sans « hermitage », « grand cru » ni « cru classé » : traités à part (Crozes-Hermitage, l'AOC Saint-Émilion
// grand cru, les crus classés de Provence en blanc et rosé ne sont pas des vins de garde).
const APOGEE_GRAND_TERROIR = /\b(1er cru|premier cru|premier grand cru|grand cru classe|barolo|barbaresco|brunello|cote rotie|cote-rotie|cornas|chateauneuf du pape|chateauneuf-du-pape|sauternes|barsac|tokaj|tokaji|trockenbeerenauslese|beerenauslese|vintage port|porto vintage|gran reserva|champagne)\b/
// Les domaines de garde que le nom seul désigne (le reste passe par le classement ou l'appellation).
const APOGEE_ICONES = /\b(musar|petrus|latour|lafite|mouton rothschild|haut brion|haut-brion|cheval blanc|ausone|yquem|romanee conti|romanee-conti|vega sicilia|pingus|sassicaia|masseto|monfortino|penfolds grange|hill of grace|opus one|screaming eagle|krug|dom perignon|tondonia|rayas|chave|egon muller|scharzhofberger)\b/

function apogeeTexte(v: unknown): string {
  // Échappements, pas de caractères combinants bruts ; les apostrophes typographiques deviennent droites
  // (« Banyuls Hors d’Âge »).
  return String(v ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[\u2019\u02bc`]/g, "'").toLowerCase()
}

function apogeeTexteDuVin(vin: any): string {
  return apogeeTexte([vin?.name, vin?.producer, vin?.cuvee_parcel, vin?.appellation, vin?.classification, vin?.region,
    vin?.sub_region, vin?.wine_type].filter(Boolean).join(' '))
}

// 'red' | 'white' | 'rose' | 'sparkling' | 'sweet' | 'fortified' | 'orange', comme `AgingReference.couleurDe`.
function apogeeCouleur(type: unknown): string {
  const t = apogeeTexte(type)
  if (/fortifi|mute|vdn|porto|sherry/.test(t)) return 'fortified'
  if (/moelleux|liquoreux|sweet|dessert/.test(t)) return 'sweet'
  if (/bulle|sparkl|effervesc/.test(t)) return 'sparkling'
  if (t.includes('orange')) return 'orange'
  if (t.includes('ros')) return 'rose'
  if (t.includes('blanc') || t.includes('white')) return 'white'
  return 'red'
}

function apogeeMillesime(vin: any): number | null {
  const v = Number(vin?.vintage)
  return Number.isInteger(v) && v >= APOGEE_PREMIERE_ANNEE ? v : null
}

// Pas d'apogée à attendre : sans millésime, spiritueux, liqueur, muté oxydatif.
function apogeeSansFenetre(vin: any): boolean {
  return apogeeMillesime(vin) === null || apogeeSpiritueuxOuOxydatif(vin)
}

// La plus longue vie qu'un vin de cette couleur puisse avoir : un garde-fou physique, pas une moyenne.
function apogeeMaxPhysique(vin: any): number {
  const couleur = apogeeCouleur(vin?.wine_type)
  const texte = apogeeTexte(`${vin?.appellation ?? ''} ${vin?.classification ?? ''}`)
  const boise = vin?.elevage_type === 'barrique' || vin?.elevage_type === 'foudre'
  if (couleur === 'rose') return boise ? 25 : 10
  if (couleur === 'white') return APOGEE_VIN_DE_PAYS.test(texte) ? 15 : 60
  if (couleur === 'sparkling') return 35
  if (couleur === 'orange') return 30
  if (couleur === 'sweet' || couleur === 'fortified') return 100
  return 75
}

type FenetreApogee = {
  ideal_drinking_start: number | null
  ideal_drinking_end: number | null
  peak_drinking_start: number | null
  peak_drinking_end: number | null
}

const APOGEE_VIDE: FenetreApogee = {
  ideal_drinking_start: null, ideal_drinking_end: null, peak_drinking_start: null, peak_drinking_end: null,
}

function apogeeAnnee(v: unknown): number | null {
  const n = typeof v === 'number' ? v : Number.parseInt(String(v ?? ''), 10)
  return Number.isInteger(n) ? n : null
}

// La fenêtre de [r] pour le vin [vin], validée et rangée ; quatre nuls si elle n'en est pas une.
function validerFenetre(vin: any, r: any): FenetreApogee {
  if (apogeeSansFenetre(vin)) return { ...APOGEE_VIDE }
  const millesime = apogeeMillesime(vin)!
  const debut = apogeeAnnee(r?.ideal_drinking_start)
  const fin = apogeeAnnee(r?.ideal_drinking_end)
  const p1 = apogeeAnnee(r?.peak_drinking_start)
  const p2 = apogeeAnnee(r?.peak_drinking_end)
  if (debut === null || fin === null) return { ...APOGEE_VIDE }
  for (const a of [debut, fin, p1, p2]) if (a !== null && a < APOGEE_PREMIERE_ANNEE) return { ...APOGEE_VIDE }
  if (debut < millesime || fin < debut || fin - millesime < 1 || fin - millesime > apogeeMaxPhysique(vin)) return { ...APOGEE_VIDE }
  if ((p1 !== null && p1 < millesime) || (p2 !== null && p2 < millesime)) return { ...APOGEE_VIDE }
  const duree = fin - debut
  const pic1 = Math.min(Math.max(p1 ?? debut + Math.round(duree * 0.35), debut), fin)
  const pic2 = Math.min(Math.max(p2 ?? debut + Math.round(duree * 0.65), pic1), fin)
  return { ideal_drinking_start: debut, ideal_drinking_end: fin, peak_drinking_start: pic1, peak_drinking_end: pic2 }
}

// Une fiche du catalogue dont la fenêtre est absurde (« 4–8 », avant la vendange, ou des années sur un vin
// sans millésime) : elle ne vaut pas une description, et peut être remplacée.
function fenetreDeFicheInvalide(f: any): boolean {
  if (!f) return false
  const annees = [f.ideal_drinking_start, f.ideal_drinking_end, f.peak_drinking_start, f.peak_drinking_end]
    .map(apogeeAnnee).filter((a) => a !== null) as number[]
  if (annees.length === 0) return false
  if (apogeeSansFenetre(f)) return true
  const v = validerFenetre(f, f)
  return v.ideal_drinking_start === null
}

// Faut-il vérifier cette apogée en ligne sans qu'on le demande ? Un vin millésimé (ni spiritueux, ni muté
// oxydatif), ni rosé ni vin de pays, qui en vaut la peine : cinq ans d'âge ou plus, un prix connu d'au
// moins 25 €, ou un grand terroir, un classement, un domaine de garde.
function estUnVinAEnjeu(vin: any, prix: number | null, annee: number): boolean {
  const millesime = apogeeMillesime(vin)
  if (millesime === null || apogeeSansFenetre(vin)) return false
  const texte = apogeeTexteDuVin(vin)
  const couleur = apogeeCouleur(vin?.wine_type)
  // Les icônes et le prix d'abord (04/12) : Sassicaia, Masseto, Tignanello (IGT), la Grange des Pères ou
  // Trévallon (IGP), un Bandol rosé à 25 € en valent la peine.
  if (APOGEE_ICONES.test(texte)) return true
  const valeur = prix ?? (Number(vin?.estimated_market_value) || null)
  if (valeur !== null && valeur >= 25) return true
  if (couleur === 'rose' || APOGEE_VIN_DE_PAYS.test(texte)) return false
  if (annee - millesime >= 5) return true
  if (apogeeGrandTerroir(texte, couleur)) return true
  if (couleur === 'red' && /\bbandol\b/.test(texte)) return true
  return /\bribera del duero\b/.test(texte) && /\breserva\b/.test(texte)
}

// Un grand terroir, un classement, une mention de garde — sans les faux amis.
function apogeeGrandTerroir(texte: string, couleur: string): boolean {
  if (APOGEE_GRAND_TERROIR.test(texte)) return true
  // L'Hermitage, pas le Crozes-Hermitage.
  if (/\bhermitage\b/.test(texte.replace(/crozes[\s-]+hermitage/g, ' '))) return true
  // Un grand cru, mais pas l'appellation « Saint-Émilion grand cru » (sans classement).
  if (/\bgrand cru\b/.test(texte.replace(/saint[\s-]+emilion[\s-]+grand[\s-]+cru(?![\s-]+classe)/g, ' '))) return true
  // Un cru classé, sauf un blanc ou un rosé de Côtes de Provence.
  const provence = /provence/.test(texte) && (couleur === 'white' || couleur === 'rose')
  return !provence && /\bcru classe\b/.test(texte)
}

// Les consignes de la fenêtre, communes à toutes les descriptions (anglais : la langue des consignes).
function rubriqueApogee(annee: number, langue: string): string {
  return `DRINKING WINDOW — four calendar years (4 digits), strictly defined:
- "ideal_drinking_start": the first year the wine becomes enjoyable, counting its real release delay (e.g. Château Musar is released about 7 years after harvest, Rioja Gran Reserva about 5, Barolo about 4, vintage Champagne 5 to 8).
- "peak_drinking_start" and "peak_drinking_end": the plateau of optimal drinking.
- "ideal_drinking_end": the last year before a marked decline.
- Mandatory order: vintage <= ideal_drinking_start <= peak_drinking_start <= peak_drinking_end <= ideal_drinking_end.
- All four are null for a non-vintage wine, a spirit or liqueur, or an oxidative fortified wine (Tawny, Madeira, Sherry, Marsala). For a non-vintage wine, give only "garde_nm_ans": how many years (1 to 10) it keeps after purchase.
- Judge the real standing of THIS producer and cuvée: a supermarket, négociant, IGP or vin de pays, second wine or fruity entry cuvée is not a wine for long ageing; an iconic estate (such as Château Musar) is not a generic wine of its region. Take the climatic quality of the vintage into account.
- "apogee_confidence": "haute", "moyenne" or "faible"; "apogee_note": one short sentence ${langue} saying why (vintage, élevage, release delay, the estate's ageing record).
- Also give "grapes" ([{"name": string, "pct": number | null}]), "elevage_type" (one of inox, beton, barrique, foudre, amphore, oeuf, bouteille, or null) and "elevage_months" (number or null).
The current year is ${annee}.`
}

// Ce que `wines.external_links` garde de l'apogée. [sourcesWeb] : les pages que la recherche a vraiment lues
// (groundingMetadata), préférées à ce que la réponse dit avoir lu. [vin] : la garde d'un vin sans millésime ne
// se garde que pour un vrai sans-millésime (ni spiritueux, ni muté oxydatif).
function metadonneesApogee(r: any, source: 'sources_web' | 'ia_sommelier', sourcesWeb?: string[], vin?: any): Record<string, unknown> {
  const m: Record<string, unknown> = { apogee_source: source, apogee_calculee_le: new Date().toISOString().slice(0, 10) }
  if (['haute', 'moyenne', 'faible'].includes(r?.apogee_confidence)) m.apogee_confidence = r.apogee_confidence
  if (typeof r?.apogee_note === 'string' && r.apogee_note.trim()) m.apogee_note = r.apogee_note.trim().slice(0, 240)
  const brutes = Array.isArray(sourcesWeb) && sourcesWeb.length > 0 ? sourcesWeb
    : Array.isArray(r?.apogee_sources) ? r.apogee_sources : Array.isArray(r?.sources_verified) ? r.sources_verified : []
  const propres = brutes.filter((s: unknown) => typeof s === 'string' && s.trim()).map((s: string) => s.trim().slice(0, 200)).slice(0, 8)
  if (source === 'sources_web' && propres.length > 0) m.apogee_sources = propres
  const garde = Number.parseInt(String(r?.garde_nm_ans ?? ''), 10)
  const vraiSansMillesime = !vin || (apogeeMillesime(vin) === null && !apogeeSpiritueuxOuOxydatif(vin))
  if (vraiSansMillesime && Number.isInteger(garde) && garde >= 1) m.garde_nm_ans = Math.min(garde, 10)
  return m
}

// Un spiritueux, une liqueur, un muté oxydatif (qu'il ait un millésime ou non).
function apogeeSpiritueuxOuOxydatif(vin: any): boolean {
  const type = apogeeTexte(vin?.wine_type).trim()
  if (APOGEE_TYPES_SPIRITUEUX.has(type)) return true
  const couleur = apogeeCouleur(type)
  return (couleur === 'fortified' || couleur === 'sweet') && APOGEE_OXYDATIF.test(apogeeTexteDuVin(vin))
}

// Des cépages propres ([{name, pct}]), quelle que soit la forme reçue (chaînes ou objets).
function apogeeCepages(v: unknown): { name: string; pct: number | null }[] {
  if (!Array.isArray(v)) return []
  const sortie: { name: string; pct: number | null }[] = []
  for (const g of v.slice(0, 12)) {
    const nom = typeof g === 'string' ? g : (g && typeof g === 'object' ? String((g as any).name ?? '') : '')
    if (!nom.trim()) continue
    const pct = g && typeof g === 'object' && Number.isFinite(Number((g as any).pct)) ? Number((g as any).pct) : null
    sortie.push({ name: nom.trim().slice(0, 60), pct: pct !== null && pct >= 0 && pct <= 100 ? pct : null })
  }
  return sortie
}

// Une durée d'élevage tenable (la contrainte CHECK de la 034 : 0 à 600 mois), ou null.
function elevageMoisLu(v: unknown): number | null {
  return Number.isInteger(v) && (v as number) >= 0 && (v as number) <= 600 ? (v as number) : null
}

// Un contenant d'élevage reconnu, ou null.
function elevageLu(v: unknown): string | null {
  const t = apogeeTexte(v).trim()
  return ['inox', 'beton', 'barrique', 'foudre', 'amphore', 'oeuf', 'bouteille'].includes(t) ? t : null
}
// <<< Apogée <<<

// Avec la recherche, une réflexion « medium » : en « low », le modèle ne lance presque jamais Google (04/12).
function reglageDeLaDescription(r: Reglage, avecRecherche: boolean): Reglage {
  return avecRecherche && (r.reflexion === null || r.reflexion === 'minimal' || r.reflexion === 'low') ? { ...r, reflexion: 'medium' } : r
}

function reponse(obj: unknown, status = 200, entetes: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(obj), { status, headers: { ...corsHeaders, ...entetes, 'Content-Type': 'application/json' } })
}

// Une fiche du catalogue suffit si elle dit l'essentiel : de quoi le vin est fait, ce
// qu'on y sent, et quand le boire. Une fiche saisie à la main sans notes ne suffit pas.
// Une fenêtre absurde (« 4–8 », avant la vendange, des années sur un vin sans millésime) ne suffit pas
// (04/12) : la fiche se redécrit, et sa fenêtre se remplace.
function ficheRiche(f: any): boolean {
  if (!f) return false
  if (fenetreDeFicheInvalide(f)) return false
  const cepages = Array.isArray(f.grapes) ? f.grapes.length : 0
  // Un vin sans millésime, un spiritueux, un muté oxydatif n'ont pas de fenêtre à avoir (04/12) : sans cela,
  // ils manquaient le catalogue à chaque scan.
  return !!(f.tasting_notes && String(f.tasting_notes).trim().length > 20) &&
    cepages > 0 &&
    (apogeeSansFenetre(f) || f.peak_drinking_start != null || f.ideal_drinking_start != null)
}

/** Une apogée écrite par une personne sur cette fiche (la colonne, les liens, la source). */
function apogeeSaisieSur(f: any): boolean {
  const saisies = [...(Array.isArray(f?.user_overrides) ? f.user_overrides : []),
    ...(Array.isArray(f?.external_links?.user_overrides) ? f.external_links.user_overrides : [])]
  return f?.external_links?.apogee_source === 'utilisateur' ||
    saisies.some((c: unknown) => ['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end'].includes(String(c)))
}

function vide(v: unknown): boolean {
  if (v === null || v === undefined) return true
  if (typeof v === 'string') return v.trim() === ''
  if (Array.isArray(v)) return v.length === 0
  return false
}

// Une valeur de marché n'est gardée que si une vraie recherche l'a trouvée, avec sa source.
// Sans recherche, le modèle l'inventait, et elle s'affichait comme une cote (30/09).
function valeurSourcee(enrichi: any, verifiee: boolean): { valeur: number | null; source: string | null } {
  const v = Number(enrichi?.estimated_market_value)
  const source = typeof enrichi?.valeur_source === 'string' && /^https?:\/\//.test(enrichi.valeur_source)
    ? enrichi.valeur_source : null
  if (!verifiee || !source || !Number.isFinite(v) || v <= 0) return { valeur: null, source: null }
  return { valeur: v, source }
}

// Le catalogue apprend de chaque description, une seule fois par vin (V2.3 · B1). La fiche
// du serveur (`decrite_par_serveur`) est complétée champ vide par champ vide, jamais
// réécrite ; les fiches des utilisateurs ne sont pas touchées. Sans la migration 052 (colonne
// absente), l'écriture échoue en silence et rien d'autre ne change.
async function enrichirLeCatalogue(ficheTrouvee: any, lue: any, enrichi: any, verifiee: boolean, valeur: { valeur: number | null; source: string | null }) {
  // Lot B (13/12, conformité conditions Gemini API / Grounding with Google Search) :
  // un résultat issu de la recherche Google appartient uniquement à l'utilisateur qui a fait
  // la requête et ne doit jamais être mis en cache ni stocké dans le catalogue partagé.
  if (verifiee) return
  const cle = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!cle || !lue?.name || !enrichi || vide(enrichi.tasting_notes)) return
  const serveur = createClient(Deno.env.get('SUPABASE_URL') ?? '', cle, { auth: { persistSession: false } })
  const description: Record<string, unknown> = {
    name: lue.name,
    producer: lue.producer ?? null,
    cuvee_parcel: lue.cuvee_parcel ?? null,
    vintage: lue.vintage ?? null,
    wine_type: lue.wine_type ?? null,
    country: lue.country ?? null,
    region: lue.region ?? null,
    sub_region: lue.sub_region ?? null,
    appellation: lue.appellation ?? null,
    classification: lue.classification ?? null,
    alcohol_pct: lue.alcohol_pct ?? null,
    grapes: apogeeCepages(enrichi.grapes),
    tasting_notes: enrichi.tasting_notes ?? null,
    ideal_drinking_start: enrichi.ideal_drinking_start ?? null,
    ideal_drinking_end: enrichi.ideal_drinking_end ?? null,
    peak_drinking_start: enrichi.peak_drinking_start ?? null,
    peak_drinking_end: enrichi.peak_drinking_end ?? null,
    ai_summary: enrichi.ai_summary ?? null,
    ai_food_pairings: Array.isArray(enrichi.food_pairings) ? enrichi.food_pairings : [],
    elevage_type: elevageLu(enrichi.elevage_type),
    elevage_months: elevageMoisLu(enrichi.elevage_months),
  }
  // D'où vient la fenêtre et pourquoi (04/12), à côté de la source de la valeur.
  const apogee = description.ideal_drinking_start !== null || enrichi.garde_nm_ans != null
    ? metadonneesApogee(enrichi, verifiee ? 'sources_web' : 'ia_sommelier', undefined, lue)
    : {}
  if (verifiee) {
    description.critic_scores = Array.isArray(enrichi.critic_scores) ? enrichi.critic_scores : []
    description.sources_verified = Array.isArray(enrichi.sources_verified) ? enrichi.sources_verified : []
    description.is_verified_online = true
  }
  if (valeur.valeur !== null) {
    description.estimated_market_value = valeur.valeur
    description.estimated_value_currency = 'EUR'
    description.last_valuation_date = new Date().toISOString()
  }
  const liens = { ...(valeur.valeur !== null ? { valeur_source: valeur.source } : {}), ...apogee }
  if (Object.keys(liens).length > 0) description.external_links = liens
  try {
    if (ficheTrouvee?.decrite_par_serveur === true) {
      const complement: Record<string, unknown> = {}
      const FENETRE = ['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end']
      for (const [k, v] of Object.entries(description)) {
        // La fenêtre ne se complète jamais colonne par colonne : un pic neuf sur d'anciennes bornes la casserait.
        if (k === 'external_links' || FENETRE.includes(k)) continue
        if (!vide(v) && vide(ficheTrouvee[k])) complement[k] = v
      }
      // Les quatre années, ensemble (04/12) : posées si la fiche n'en avait aucune ; remplacées si les siennes
      // sont absurdes, ou si une recherche vient de les vérifier et que les siennes ne l'étaient pas ; vidées
      // si la fiche n'a pas à en avoir (sans millésime, spiritueux, muté oxydatif). Jamais une apogée saisie.
      const sienne = ficheTrouvee.external_links?.apogee_source
      const saisie = apogeeSaisieSur(ficheTrouvee)
      const aucune = FENETRE.every((k) => ficheTrouvee[k] == null)
      const invalide = fenetreDeFicheInvalide(ficheTrouvee)
      const neuve = description.ideal_drinking_start !== null
      const remplacer = !saisie && neuve && (aucune || invalide || (verifiee && sienne !== 'sources_web'))
      if (remplacer) {
        for (const k of FENETRE) complement[k] = description[k]
      } else if (!saisie && invalide && apogeeSansFenetre(ficheTrouvee)) {
        for (const k of FENETRE) complement[k] = null
      }
      const liensVides = !ficheTrouvee.external_links || Object.keys(ficheTrouvee.external_links).length === 0
      if (Object.keys(liens).length > 0 && (liensVides || remplacer || vide(ficheTrouvee.ideal_drinking_start))) {
        complement.external_links = { ...(ficheTrouvee.external_links ?? {}), ...liens }
      }
      if (saisie && complement.external_links) delete complement.external_links
      if (Object.keys(complement).length > 0) {
        const { error } = await serveur.from('wines').update(complement).eq('id', ficheTrouvee.id)
        if (error) console.warn('Catalogue : complément refusé :', error.message)
      }
      const liensCourants = (complement.external_links as Record<string, unknown> | undefined) ?? ficheTrouvee.external_links ?? {}
      await verifierFicheDomainePourCatalogue(serveur, ficheTrouvee.id, lue, liensCourants, { ...ficheTrouvee, ...complement }, enrichi.domaine_url)
    } else {
      const { data: creee, error } = await serveur
        .from('wines')
        .insert({ ...description, decrite_par_serveur: true, created_by: null })
        .select('id, grapes, elevage_type, elevage_months, external_links')
        .maybeSingle()
      if (error) console.warn('Catalogue : fiche serveur refusée :', error.message)
      else if (creee?.id) {
        await verifierFicheDomainePourCatalogue(serveur, creee.id, lue, creee.external_links ?? {}, creee, enrichi.domaine_url)
      }
    }
  } catch (e) {
    console.warn('Catalogue indisponible :', e)
  }
}

// Lot C (13/12) : enrichit la fiche partagée du catalogue depuis le site officiel du domaine
// (respect robots.txt, défense SSRF, identité vérifiée, faits présents textuellement).
async function verifierFicheDomainePourCatalogue(
  serveur: any,
  ficheId: string,
  lue: any,
  liensActuels: Record<string, unknown>,
  ficheActuelle: any,
  domaineUrl: unknown,
): Promise<void> {
  if (!ficheId || !lue?.producer || apogeeSpiritueuxOuOxydatif(lue)) return
  if ((liensActuels as any)?.fiche_domaine?.verifiee_le) return
  if (!estUrlPubliqueSure(domaineUrl)) return
  try {
    const fd = await sonderDomaineServeur(lue, domaineUrl)
    if (!fd) return
    const maj: Record<string, unknown> = {
      external_links: { ...(liensActuels ?? {}), fiche_domaine: fd },
    }
    if (vide(ficheActuelle?.grapes) && fd.cepages.length > 0) maj.grapes = fd.cepages
    if (vide(ficheActuelle?.elevage_type) && fd.elevage?.type) maj.elevage_type = fd.elevage.type
    if (ficheActuelle?.elevage_months == null && fd.elevage?.mois != null) maj.elevage_months = fd.elevage.mois
    // Si le site officiel du domaine annonce une durée de garde chiffrée (ex. « 15 à 25 ans ») et que la
    // fiche catalogue n'a pas encore de fenêtre valide (ni saisie utilisateur), on la renseigne proprement.
    const millesime = apogeeMillesime(lue)
    const saisie = apogeeSaisieSur(ficheActuelle)
    if (!saisie && millesime !== null && Array.isArray(fd.garde_ans) && fd.garde_ans.length === 2 &&
        (vide(ficheActuelle?.ideal_drinking_start) || ficheActuelle?.external_links?.apogee_source === 'estimation_style')) {
      const [gMin, gMax] = fd.garde_ans
      const d = millesime + Math.max(0, Math.min(gMin, Math.round(gMin * 0.5)))
      const f = millesime + gMax
      const p1 = millesime + Math.min(gMin, gMax)
      const p2 = millesime + Math.round((Math.min(gMin, gMax) + gMax) / 2)
      const val = validerFenetre({ ...lue, elevage_type: maj.elevage_type ?? ficheActuelle?.elevage_type }, {
        ideal_drinking_start: d, ideal_drinking_end: f, peak_drinking_start: p1, peak_drinking_end: p2,
      })
      if (val.ideal_drinking_start !== null) {
        Object.assign(maj, val)
        maj.external_links = {
          ...(maj.external_links as Record<string, unknown>),
          apogee_source: 'ia_sommelier',
          apogee_confidence: 'haute',
          apogee_note: `Garde indiquée sur la fiche officielle du domaine (${gMin}–${gMax} ans).`,
          apogee_calculee_le: new Date().toISOString().slice(0, 10),
        }
      }
    }
    const { error } = await serveur.from('wines').update(maj).eq('id', ficheId)
    if (error) console.warn('Catalogue (lot C) : fiche domaine non enregistrée :', error.message)
  } catch (e) {
    console.warn('Catalogue (lot C) indisponible :', e instanceof Error ? e.message : e)
  }
}

// ─── En deux temps (23/10) ─────────────────────────────────────────────────────────
// Lire l'étiquette prend cinq secondes ; la décrire, dix de plus. Les versions de l'app
// d'avant la 88 attendaient les deux : quinze secondes (médiane d'octobre), vingt et une au
// 90e centile. Avec `etape: 'lecture'`, la fonction rend le vin lu dès qu'il l'est (ou la
// fiche entière si le catalogue la connaît), avec une « suite » signée ; l'app la renvoie
// aussitôt avec `etape: 'description'` pour le reste. Mêmes consignes, mêmes modèles : la
// même fiche, plus tôt. La suite est signée par le serveur et ne vit que dix minutes : sans
// elle, la description serait un générateur de texte gratuit, hors quota. Depuis le 01/12, elle
// n'appartient qu'à la personne qui a lu l'étiquette (`sub`), ne sert qu'une fois (`jti`), et un
// vin que le catalogue décrit déjà ne se redécrit pas.

function enBase64Url(octets: Uint8Array): string {
  let b = ''
  for (const o of octets) b += String.fromCharCode(o)
  return btoa(b).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

// Par morceaux : `String.fromCharCode(...octets)` débordait la pile sur une photo entière.
function enBase64(octets: Uint8Array): string {
  let b = ''
  for (let i = 0; i < octets.length; i += 0x8000) b += String.fromCharCode(...octets.subarray(i, i + 0x8000))
  return btoa(b)
}

function depuisBase64Url(t: string): Uint8Array {
  const b = atob(t.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((t.length + 3) % 4))
  return Uint8Array.from(b, (c) => c.charCodeAt(0))
}

async function cleDeLaSuite(): Promise<CryptoKey | null> {
  const secret = Deno.env.get('SCAN_SUITE_HMAC_SECRET') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!secret) return null
  return await crypto.subtle.importKey('raw', new TextEncoder().encode(`scan-label/suite/${secret}`),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify'])
}

const DUREE_DE_LA_SUITE_MS = 10 * 60_000

async function signerLaSuite(lue: unknown, personne: string): Promise<string | null> {
  const cle = await cleDeLaSuite()
  if (!cle) return null
  const contenu = { lue, sub: personne, jti: crypto.randomUUID(), exp: Date.now() + DUREE_DE_LA_SUITE_MS }
  const charge = enBase64Url(new TextEncoder().encode(JSON.stringify(contenu)))
  const signature = new Uint8Array(await crypto.subtle.sign('HMAC', cle, new TextEncoder().encode(charge)))
  return `${charge}.${enBase64Url(signature)}`
}

/** La suite, ou nul : signature fausse, d'une autre personne, expirée ou illisible. */
async function lireLaSuite(jeton: unknown, personne: string): Promise<{ lue: any; jti: string } | null> {
  if (typeof jeton !== 'string' || jeton.length > 12_000) return null
  const [charge, signature] = jeton.split('.')
  if (!charge || !signature) return null
  const cle = await cleDeLaSuite()
  if (!cle) return null
  try {
    const bonne = await crypto.subtle.verify('HMAC', cle, depuisBase64Url(signature), new TextEncoder().encode(charge))
    if (!bonne) return null
    const contenu = JSON.parse(new TextDecoder().decode(depuisBase64Url(charge)))
    if (typeof contenu?.exp !== 'number' || contenu.exp < Date.now() || !contenu.lue?.name) return null
    if (contenu.sub !== personne || typeof contenu.jti !== 'string') return null
    return { lue: contenu.lue, jti: contenu.jti }
  } catch (_) {
    return null
  }
}

// Une suite ne sert qu'une fois. La base le retient (`consommer_suite_de_scan`, 083), pour toutes
// les instances ; sans cette fonction, l'instance le retient seule.
const suitesServies = new Map<string, number>()

async function suiteNeuve(jti: string, personne: string): Promise<boolean> {
  const maintenant = Date.now()
  for (const [j, exp] of suitesServies) if (exp < maintenant) suitesServies.delete(j)
  if (suitesServies.has(jti)) return false
  suitesServies.set(jti, maintenant + DUREE_DE_LA_SUITE_MS)
  const cle = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!cle) return true
  const { data, error } = await createClient(Deno.env.get('SUPABASE_URL') ?? '', cle, { auth: { persistSession: false } })
    .rpc('consommer_suite_de_scan', { p_jti: jti, p_user: personne })
  if (!error) return data === true
  if (error.code === 'PGRST202') return true // 083 pas encore collée
  console.error('Suite non vérifiée :', error.message)
  return false
}

// Ce qui peut attendre la réponse (écrire au catalogue) part après elle quand le runtime le
// permet : la personne n'a pas à attendre l'écriture d'une fiche qu'elle a déjà.
function apresLaReponse(tache: Promise<unknown>): Promise<unknown> {
  const runtime = (globalThis as any).EdgeRuntime
  if (runtime && typeof runtime.waitUntil === 'function') {
    runtime.waitUntil(tache)
    return Promise.resolve()
  }
  return tache
}

const COULEURS_DEMANDEES = ['red', 'white', 'rosé']
const sansAccent = (t: unknown) => String(t ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim()

// Une couleur de vin tranquille que l'étiquette ne dit pas. Le modèle dit sur quoi il s'appuie, la règle est
// ici : un rouge se reconnaît à travers le verre, un vin pâle non. Le Bandol blanc du 23/12 était en verre
// clair, doré sous la lampe, et lu rosé.
function couleurADemander(lu: any): boolean {
  if (typeof lu?.name !== 'string' || lu.name.trim() === '') return false
  const couleur = sansAccent(lu.wine_type)
  if (!COULEURS_DEMANDEES.some((c) => sansAccent(c) === couleur)) return false
  return lu.wine_type_evidence === 'guess' || (lu.wine_type_evidence === 'glass' && couleur !== 'red')
}

// La fiche du catalogue, s'il en a une, pour ce vin lu.
async function ficheDuCatalogue(supabase: any, lue: any): Promise<any> {
  const { data: lignes } = await supabase.rpc('find_cached_wine', {
    p_producer: lue.producer ?? null,
    p_name: lue.name,
    p_vintage: lue.vintage ?? null,
    p_cuvee: lue.cuvee_parcel ?? null,
  })
  return Array.isArray(lignes) ? lignes[0] : null
}

// La réponse tirée d'une fiche riche du catalogue : rien à payer de plus.
function depuisLeCatalogue(extracted: any, fiche: any, couts: any[], etapes: Record<string, string>): Record<string, unknown> {
  // Lot B (13/12) : ne jamais redistribuer un résultat de recherche Google stocké par le passé
  // (`sources_web` / `is_verified_online`) dans le catalogue partagé. Si une ancienne fiche porte
  // encore `sources_web`, on substitue la fenêtre calculée par nos règles maison (`reperesDeLaBase`).
  const venaitDeGoogle = fiche.is_verified_online === true || fiche.external_links?.apogee_source === 'sources_web'
  // Les nuls explicites de la lecture n'effacent pas la fiche avant de valider sa fenêtre.
  const lusNonNuls = Object.fromEntries(Object.entries(extracted ?? {}).filter(([, v]) => v !== null && v !== undefined && v !== ''))
  const contexteVin = { ...fiche, ...lusNonNuls, vintage: extracted.vintage ?? fiche.vintage }
  const rep = venaitDeGoogle ? reperesDeLaBase(contexteVin) : {}
  const fenetreCatalogue = venaitDeGoogle
    ? (rep.fenetre
      ? validerFenetre(contexteVin, {
          ideal_drinking_start: rep.fenetre.debut,
          ideal_drinking_end: rep.fenetre.fin,
          peak_drinking_start: rep.fenetre.pic_debut,
          peak_drinking_end: rep.fenetre.pic_fin,
        })
      : { ideal_drinking_start: null, ideal_drinking_end: null, peak_drinking_start: null, peak_drinking_end: null })
    : validerFenetre(contexteVin, fiche)
  return {
    ...extracted,
    region: extracted.region || fiche.region,
    sub_region: extracted.sub_region ?? fiche.sub_region,
    appellation: extracted.appellation ?? fiche.appellation,
    classification: extracted.classification ?? fiche.classification,
    alcohol_pct: extracted.alcohol_pct ?? fiche.alcohol_pct,
    grapes: fiche.grapes,
    tasting_notes: fiche.tasting_notes,
    food_pairings: fiche.ai_food_pairings ?? [],
    ...fenetreCatalogue,
    // Ce que le catalogue sait de la fenêtre (04/12), sans redistribuer `sources_web`.
    apogee_source: venaitDeGoogle ? (fenetreCatalogue.ideal_drinking_start != null ? 'estimation_style' : null) : (fiche.external_links?.apogee_source ?? null),
    apogee_sources: [],
    apogee_confidence: venaitDeGoogle ? null : (fiche.external_links?.apogee_confidence ?? null),
    apogee_note: venaitDeGoogle ? null : (fiche.external_links?.apogee_note ?? null),
    garde_nm_ans: fiche.external_links?.garde_nm_ans ?? null,
    elevage_type: fiche.elevage_type ?? null,
    elevage_months: fiche.elevage_months ?? null,
    ai_summary: fiche.ai_summary,
    // Une valeur de marché issue de Google Search ne se redistribue plus au catalogue partagé.
    estimated_market_value: null,
    estimated_value_currency: fiche.estimated_value_currency ?? 'EUR',
    last_valuation_date: null,
    critic_scores: [],
    sources_verified: [],
    is_verified_online: false,
    fiche_domaine: fiche.external_links?.fiche_domaine ?? null,
    from_cache: true,
    complete: true,
    couts,
    etapes: { ...etapes, catalogue: 'trouvé', description: 'catalogue' },
  }
}

// 3. Vin inconnu (ou fiche pauvre) : on le décrit. Avec la recherche Google si Flavien
//    l'a activée (app_config.scan_etiquette_recherche) : pour les modèles 3.x, les 5 000
//    premières requêtes du mois sont offertes, puis 0,014 $ chacune.
// >>> Repères de la base >>>
// Ce que la base de Chatmelier sait du vin lu (11/12) : l'appellation, la cuvée si elle est connue, les
// cépages, l'élevage, la fenêtre de garde de nos règles. Le sommelier part de là au lieu de deviner : la
// description tient en « low » (0,01 € et ~14 s, contre 0,03 € et 24–28 s en « medium »), et le même vin
// reçoit la même garde d'un scan à l'autre. Ce sont des repères dans la consigne, jamais une enveloppe qui
// réécrit la réponse : celle du 04/12 cassait une trentaine de bonnes fenêtres sur 37.
type Reperes = {
  appellation?: string; groupe_d_appellation?: string; appellation_generique?: boolean; cuvee?: string; domaine?: string
  aop_eu_id?: string; aop_eu_nom?: string; aop_eu_rendement_max_hl?: number
  gi_hors_ue_id?: string; gi_hors_ue_nom?: string; gi_hors_ue_type?: string
  cepages_de_la_cuvee?: boolean
  cepages?: string[]; elevage?: { contenant: string; mois: number; impose: boolean }
  fenetre?: { debut: number; fin: number; pic_debut: number; pic_fin: number }
  fenetre_par?: string; rang?: string; millesime?: string; region_de_garde?: string
}

function reperesDeLaBase(lu: any): Reperes {
  const calcul = (globalThis as any).ancreDuVin
  if (typeof calcul !== 'function' || !lu || typeof lu !== 'object') return {}
  // Un spiritueux, une liqueur : rien (une grappa di Barolo n'est pas un Barolo). Les règles du bloc de
  // l'apogée, les mêmes que pour la fenêtre écrite.
  if (APOGEE_TYPES_SPIRITUEUX.has(apogeeTexte(lu.wine_type).trim())) return {}
  try {
    const entree: Record<string, unknown> = {}
    for (const cle of ['name', 'producer', 'cuvee_parcel', 'vintage', 'wine_type', 'country', 'region', 'sub_region',
      'appellation', 'classification']) entree[cle] = lu[cle] ?? null
    const r = JSON.parse(calcul(JSON.stringify(entree)))
    if (!r || typeof r !== 'object' || Array.isArray(r)) return {}
    // Un muté oxydatif (colheita, madère, rivesaltes ambré) n'a pas de fenêtre à attendre : ses cépages
    // restent, sa garde part.
    if (apogeeSansFenetre(lu)) {
      for (const cle of ['fenetre', 'fenetre_par', 'rang', 'millesime', 'region_de_garde']) delete r[cle]
    }
    return r
  } catch (_) {
    return {}
  }
}

const REPERES_ELEVAGE: Record<string, string> = {
  inox: 'stainless steel', beton: 'concrete', barrique: 'small oak barrels', foudre: 'large oak casks',
  amphore: 'amphora', oeuf: 'concrete egg', bouteille: 'bottle',
}
const REPERES_RANG: Record<string, string> = {
  entree: 'entry-level', standard: 'standard', superieur: 'superior', premierCru: 'premier cru or riserva level',
  sommet: 'top of the appellation',
}
const REPERES_MILLESIME: Record<string, string> = {
  precoce: 'an early-drinking vintage', classique: 'a classic vintage', grande_garde: 'a long-ageing vintage',
}

/** Les repères en une consigne pour le modèle ; vide quand la base ne sait rien. */
function texteDesReperes(r: Reperes): string {
  const lignes: string[] = []
  if (r.appellation) {
    lignes.push(`- Appellation: ${r.appellation}${r.appellation_generique ? ' (broad regional appellation)' : ''}`)
  } else if (r.aop_eu_nom) {
    const rend = r.aop_eu_rendement_max_hl ? `, max legal yield ${r.aop_eu_rendement_max_hl} hl/ha` : ''
    lignes.push(`- Official EU PDO appellation: ${r.aop_eu_nom} (${r.aop_eu_id ?? 'EU PDO'}${rend})`)
  } else if (r.gi_hors_ue_nom) {
    lignes.push(`- Official wine GI (${r.gi_hors_ue_type ?? 'GI'}): ${r.gi_hors_ue_nom} (${r.gi_hors_ue_id ?? ''})`)
  }
  if (r.cuvee) lignes.push(`- Known wine: ${r.cuvee}${r.domaine ? ` (${r.domaine})` : ''}`)
  if (r.cepages?.length) {
    lignes.push(r.cepages_de_la_cuvee
      ? `- Grape varieties of this wine: ${r.cepages.join(', ')}`
      : `- Grape varieties allowed or usual in this appellation for this colour: ${r.cepages.join(', ')}`)
  }
  if (r.elevage) {
    lignes.push(`- Usual ageing in this appellation: ${REPERES_ELEVAGE[r.elevage.contenant] ?? r.elevage.contenant}, ` +
      `${r.elevage.mois} months` + (r.elevage.impose ? ' (minimum set by the appellation rules)' : '') +
      '. Typical, not known for this bottle: never state it as this wine\'s ageing unless you know it')
  }
  if (r.fenetre) {
    const pour = r.fenetre_par === 'domaine' ? 'for this estate' : `for this category, ${REPERES_RANG[r.rang ?? ''] ?? 'standard'} rank`
    lignes.push(`- Drinking window from our rules: ${r.fenetre.debut}–${r.fenetre.fin}, peak ${r.fenetre.pic_debut}–${r.fenetre.pic_fin}` +
      ` (${pour}, ${REPERES_MILLESIME[r.millesime ?? ''] ?? 'a classic vintage'})`)
  }
  if (lignes.length === 0) return ''
  return `Reference from the Chatmelier wine base (appellation rules and known estates; reliable for the category, not specific to this bottle):
${lignes.join('\n')}
Start from this reference. Keep the grape varieties consistent with it unless you know this wine's own blend. ${
    r.fenetre && r.fenetre_par !== 'domaine'
      // Banc du 11/12 : une fenêtre de catégorie tenait trop le sommelier (Riesling Grand Cru Brand de Zind-Humbrecht
      // ramené à 2035 quand le domaine annonce 2043 et plus). Elle ne connaît que l'appellation et le rang.
      ? `The drinking window is the typical one for the appellation and rank, not for this estate: if you know this estate or cuvée well, follow what you know of it; otherwise stay close to it. Either way, give the reason for any difference in "apogee_note".`
      : `Keep the drinking window close to it; move away only for a reason specific to this estate, cuvée or vintage, and give that reason in "apogee_note".`}`
}

/** Ce que les repères ont apporté, pour le journal `SCAN_AI` : la cuvée, l'appellation, ou rien. */
function niveauDesReperes(r: Reperes): string {
  return r.cuvee ? 'cuvée' : ((r.appellation || r.groupe_d_appellation || r.aop_eu_id || r.gi_hors_ue_id) && !r.appellation_generique) ? 'appellation'
    : r.fenetre || r.cepages?.length ? 'catégorie' : 'aucun'
}
// <<< Repères de la base <<<

async function decrireLeVin(
  apiKey: string, extracted: any, fiche: any, avecRecherche: boolean, langue: string, reglage: Reglage,
  couts: any[], etapes: Record<string, string>,
): Promise<Record<string, unknown>> {
  // Toute l'identité lue (04/12) : sans l'appellation, la classification ou le type, le modèle estimait la
  // garde d'un vin générique de la région.
  const annee = new Date().getFullYear()
  const identite = `Producer: ${extracted.producer || 'Unknown'}
Name: ${extracted.name}
Cuvée/Parcel: ${extracted.cuvee_parcel || 'not stated'}
Vintage: ${extracted.vintage ? extracted.vintage : 'not read on the label'}
Wine type: ${extracted.wine_type || 'not stated'}
Country: ${extracted.country || 'Unknown'}
Region: ${extracted.region || 'Unknown'}
Sub-region: ${extracted.sub_region || 'not stated'}
Appellation: ${extracted.appellation || 'not stated'}
Classification: ${extracted.classification || 'not stated'}
Alcohol: ${extracted.alcohol_pct ? `${extracted.alcohol_pct} %` : 'not stated'}${Number(extracted.purchase_price) > 0 ? `\nPurchase price: ${extracted.purchase_price} EUR` : ''}
Current year: ${annee}`
  // Les repères de la base (11/12) : ce que nos règles savent du vin, avant qu'il soit décrit.
  const reperes = reperesDeLaBase(extracted)
  etapes.reperes = niveauDesReperes(reperes)
  const consigneDesReperes = texteDesReperes(reperes)
  // Une source qu'on n'a pas lue ne se cite pas (12/12) : « jusqu'à 15 ans selon le producteur » sur un Ksara,
  // « le producteur recommande 18 mois » sur un vin que personne ne connaît, sans aucune recherche.
  const consigneDesSources = avecRecherche
    ? 'Attribute a figure or an opinion to the producer, a critic or a guide only when a search result in this answer shows it; otherwise write it as your own estimate.'
    : 'You have no source here: never attribute a figure or an opinion to the producer, a critic or a guide ("according to the producer", "the estate says"); write it as your own estimate.'
  const identiteEtReperes = [identite, consigneDesReperes, consigneDesSources].filter(Boolean).join('\n')
  const rubrique = rubriqueApogee(annee, `in ${langue}`)

  // Sans recherche, on ne demande ni notes de critiques, ni sources, ni valeur de marché :
  // le modèle les inventait (29/09 pour les critiques, 30/09 pour la valeur).
  const enrichPrompt = avecRecherche
    ? `Search the web for this specific wine and extract factual data from trusted sources (producer site, Guide Hachette, RVF, Wine Spectator, Decanter, Jancis Robinson).
${identiteEtReperes}
Write "tasting_notes", "food_pairings" and "ai_summary" in ${langue}; "ai_summary" names the grape varieties.
"producer", "appellation", "region" and "country" are those the sources you found give for THIS wine; null when no source states them.
${rubrique}
For the drinking window, prefer what oenological sources say about THIS wine and vintage (the estate, CellarTracker, Jancis Robinson, RVF, Decanter, Wine Spectator, Guide Hachette).
Return strictly a valid JSON object, and nothing else:
{
  "producer": string | null,
  "appellation": string | null,
  "region": string | null,
  "country": string | null,
  "tasting_notes": string,
  "grapes": [{"name": string, "pct": number | null}],
  "ideal_drinking_start": number | null,
  "ideal_drinking_end": number | null,
  "peak_drinking_start": number | null,
  "peak_drinking_end": number | null,
  "apogee_confidence": "haute" | "moyenne" | "faible",
  "apogee_note": string,
  "garde_nm_ans": number | null,
  "elevage_type": string | null,
  "elevage_months": number | null,
  "food_pairings": [string],
  "ai_summary": string,
  "estimated_market_value": number | null,
  "valeur_source": string | null,
  "estimated_value_currency": "EUR",
  "critic_scores": [{"source": string, "score": string, "reviewer": string | null, "year": number | null, "notes": string | null}],
  "sources_verified": [string]
}
"estimated_market_value" is a typical current retail price in EUR that you found on a merchant or auction page; "valeur_source" is the URL of that page. Leave both null if you did not find one.
Only include a critic score or a source you actually found. Leave arrays empty rather than guessing.`
    : `Describe this wine as a sommelier would, from general knowledge of its appellation, producer and vintage.
${identiteEtReperes}
If you are unsure about a value, give the typical value for the appellation rather than a precise-looking guess.
Write "tasting_notes", "food_pairings" and "ai_summary" in ${langue}; "ai_summary" names the grape varieties.
${rubrique}
Return strictly a valid JSON object matching this schema:
{
  "tasting_notes": string,
  "grapes": [{"name": string, "pct": number | null}],
  "ideal_drinking_start": number | null,
  "ideal_drinking_end": number | null,
  "peak_drinking_start": number | null,
  "peak_drinking_end": number | null,
  "apogee_confidence": "haute" | "moyenne" | "faible",
  "apogee_note": string,
  "garde_nm_ans": number | null,
  "elevage_type": string | null,
  "elevage_months": number | null,
  "food_pairings": [string],
  "ai_summary": string,
  "domaine_url": string | null
}
"domaine_url" is the official HTTPS homepage URL of the producer/estate ONLY if well-known and certain (never an aggregator like Vivino or Wine-Searcher); otherwise null.`

  let enriched: any = {}
  let verifiee = false
  let suggestionsGoogle: { requetes: string[]; html: string | null } | null = null
  try {
    const description = await appelerPourLaFiche(apiKey, [{ role: 'user', parts: [{ text: enrichPrompt }] }],
      reglage, avecRecherche, 0.15)
    enriched = description.illisible ? {} : description.resultat
    verifiee = description.recherche && !description.illisible
    suggestionsGoogle = verifiee ? (description.suggestions ?? null) : null
    couts.push({
      fonction: 'scan_enrichment', modele: description.modele, usageMetadata: description.usage,
      recherche: description.recherche, requetes: description.requetes, reflexion: description.reflexion,
    })
    etapes.description = description.illisible ? 'réponse illisible'
      : description.recherche ? `avec recherche (${description.requetes})`
      : avecRecherche ? 'recherche demandée, non faite' : 'sans recherche'
  } catch (enrichErr: any) {
    etapes.description = 'échec'
    console.warn('Enrichment step warning:', enrichErr)
  }

  // Ce que les sources disent de l'origine et du domaine complète la lecture, sans jamais
  // la remplacer (V2.4 · R1) ; sans recherche, rien de tel n'est demandé.
  const { producer: pTrouve, appellation: aTrouvee, region: rTrouvee, country: cTrouve, ...descriptionDuVin } =
    enriched ?? {}
  const trouve: Record<string, unknown> = { producer: pTrouve, appellation: aTrouvee, region: rTrouvee, country: cTrouve }
  const lue: any = { ...extracted }
  if (verifiee) {
    for (const [cle, v] of Object.entries(trouve)) {
      if (vide(lue[cle]) && typeof v === 'string' && v.trim()) lue[cle] = v.trim()
    }
  }

  // La fenêtre validée avant d'aller où que ce soit (04/12) : rangée, physiquement tenable, et nulle sur un
  // vin sans millésime, un spiritueux ou un muté oxydatif.
  Object.assign(descriptionDuVin, validerFenetre({ ...lue, elevage_type: elevageLu(descriptionDuVin.elevage_type) }, descriptionDuVin))
  descriptionDuVin.elevage_type = elevageLu(descriptionDuVin.elevage_type)
  descriptionDuVin.elevage_months = elevageMoisLu(descriptionDuVin.elevage_months)
  if (Array.isArray(descriptionDuVin.grapes)) descriptionDuVin.grapes = apogeeCepages(descriptionDuVin.grapes)
  const apogee = descriptionDuVin.ideal_drinking_start !== null || descriptionDuVin.garde_nm_ans != null
    ? metadonneesApogee(descriptionDuVin, verifiee ? 'sources_web' : 'ia_sommelier', undefined, lue)
    : {}

  const valeur = valeurSourcee(enriched, verifiee)
  await apresLaReponse(enrichirLeCatalogue(fiche, lue, descriptionDuVin, verifiee, valeur))

  const { valeur_source: _source, domaine_url: _domaineUrl, ...enrichedSansSource } = descriptionDuVin
  return {
    ...lue,
    ...enrichedSansSource,
    ...apogee,
    estimated_market_value: valeur.valeur,
    estimated_value_currency: 'EUR',
    valeur_source: valeur.source,
    critic_scores: verifiee ? (enriched.critic_scores ?? []) : [],
    sources_verified: verifiee ? (enriched.sources_verified ?? []) : [],
    is_verified_online: verifiee,
    suggestions_google: suggestionsGoogle,
    last_valuation_date: valeur.valeur !== null ? new Date().toISOString() : null,
    from_cache: false,
    complete: true,
    couts,
    etapes,
  }
}

serve(avecLesCouts(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  try {
    const supabase = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } },
    )

    // Réglages : la recherche Google (048), les modèles et la session obligatoire (V2.3).
    // Plus de recherche d'elle-même pour un vin à enjeu (11/12) : en 45 jours, elle n'a jamais eu lieu (le
    // modèle ne cherchait pas, même en « medium », payé trois fois plus cher), et les conditions de Google
    // interdisent de stocker un résultat cherché dans le catalogue partagé. Les repères de la base
    // (`reperesDeLaBase`) la remplacent, en « low ».
    let avecRecherche = false
    let sessionObligatoire = true
    const reglages: Record<string, Reglage> = { ...REGLAGES_PAR_DEFAUT }
    try {
      const { data } = await supabase.from('app_config').select('cle, valeur')
        .in('cle', ['scan_etiquette_recherche', 'modeles_ia', 'ia_session_obligatoire'])
      for (const ligne of data ?? []) {
        if (ligne.cle === 'scan_etiquette_recherche') avecRecherche = ligne.valeur === true
        if (ligne.cle === 'ia_session_obligatoire') sessionObligatoire = ligne.valeur !== false
        if (ligne.cle === 'modeles_ia' && ligne.valeur && typeof ligne.valeur === 'object') {
          for (const tache of Object.keys(REGLAGES_PAR_DEFAUT)) {
            const r = (ligne.valeur as any)[tache]
            if (r && typeof r.modele === 'string') {
              reglages[tache] = { modele: r.modele, reflexion: typeof r.reflexion === 'string' ? r.reflexion : reglages[tache].reflexion }
            }
          }
        }
      }
    } catch (_) { /* configuration absente : valeurs par défaut, pas de recherche */ }

    // La session d'abord, avant de lire une photo de plusieurs mégaoctets.
    const { refus, personne } = await garderIA(req, supabase, 'scan_etiquette', sessionObligatoire, { compter: false })
    if (refus) return refus

    // Deux images de cinq Mo au plus, en base64.
    const { corps: body, refus: corpsRefuse } = await lireLeCorps(req, 14_000_000)
    if (corpsRefuse) return corpsRefuse
    const etape = body.etape === 'lecture' || body.etape === 'description' ? body.etape : 'tout'
    // Langue des notes et des accords. Les versions de l'app antérieures à la V2.3 ne
    // l'envoyaient pas : le français, langue de la grande majorité des comptes.
    const codeLangue = String(body.languageCode ?? 'fr').toLowerCase()
    const langue = codeLangue.startsWith('fr') ? 'French' : codeLangue.startsWith('es') ? 'Spanish'
      : codeLangue.startsWith('it') ? 'Italian' : 'English'

    // La suite d'une lecture : la description seule, sans quota de plus — la lecture l'a
    // compté — mais seulement avec la suite signée qu'elle a rendue à cette personne, une fois.
    if (etape === 'description') {
      if (!personne) return reponse({ error: 'session_requise' }, 401)
      const suite = await lireLaSuite(body.suite, personne.id)
      if (!suite) return reponse({ error: 'suite_invalide' }, 403)
      // La couleur que la personne a donnée, quand l'étiquette ne la disait pas : seule chose qui change
      // dans la suite signée, et dans une liste fermée.
      const couleurDite = COULEURS_DEMANDEES.includes(body.couleur) ? body.couleur as string : null
      if (couleurDite) suite.lue.wine_type = couleurDite
      const cleGemini = Deno.env.get('GEMINI_API_KEY')
      if (!cleGemini) return reponse({ error: 'service_indisponible' }, 503)
      const etapesDeLaSuite: Record<string, string> = { lecture: 'faite', catalogue: 'absent', description: 'non faite' }
      let ficheConnue: any = null
      try {
        ficheConnue = await ficheDuCatalogue(supabase, suite.lue)
        // Le même nom dans l'autre couleur est un autre vin.
        if (couleurDite && ficheConnue?.wine_type && sansAccent(ficheConnue.wine_type) !== sansAccent(couleurDite)) ficheConnue = null
        if (ficheConnue) etapesDeLaSuite.catalogue = 'fiche pauvre'
      } catch (_) {
        etapesDeLaSuite.catalogue = 'indisponible'
      }
      // Décrit entre-temps (par un autre scan, ou par un premier envoi dont la réponse s'est perdue) :
      // la fiche du catalogue, sans rien repayer.
      if (ficheRiche(ficheConnue)) return reponse(depuisLeCatalogue(suite.lue, ficheConnue, [], etapesDeLaSuite))
      if (!(await suiteNeuve(suite.jti, personne.id))) return reponse({ error: 'suite_deja_servie' }, 409)
      return reponse(await decrireLeVin(cleGemini, suite.lue, ficheConnue, avecRecherche, langue,
        reglageDeLaDescription(reglages.scan_etiquette_description, avecRecherche), [], etapesDeLaSuite))
    }

    const { photoUrls, imageBase64, forceRefresh = false } = body

    const aLire: string[] = []
    if (typeof imageBase64 === 'string' && imageBase64) aLire.push(imageBase64)
    if (Array.isArray(photoUrls)) {
      // Les photos du dépôt se lisent avec les droits de la personne : seulement les siennes.
      for (const url of photoUrls.slice(0, 2)) {
        if (typeof url !== 'string') continue
        const { data, error } = await supabase.storage.from('labels').download(url)
        if (error || !data || data.size > IMAGE_MAX_OCTETS) continue
        aLire.push(enBase64(new Uint8Array(await data.arrayBuffer())))
      }
    }
    const { parts: imageParts, refus: imageRefusee } = imagesPourGemini(aLire, 2)
    if (imageRefusee) return imageRefusee
    if (imageParts.length === 0) return reponse({ error: 'No valid image provided (imageBase64 or photoUrls required)' }, 400)
    const quotaAtteint = personne ? await compterAuQuota(supabase, 'scan_etiquette') : null
    if (quotaAtteint) return quotaAtteint

    const apiKey = Deno.env.get('GEMINI_API_KEY')
    if (!apiKey) return reponse({ error: 'service_indisponible' }, 503)

    // Chaque appel payant est rendu au client, qui l'enregistre dans ai_cost_events (P1) :
    // sans cela, les scans d'étiquette échappaient à la mesure.
    const couts: any[] = []

    // 1. Lire l'étiquette.
    const extractPrompt = `Read this wine bottle label very carefully.
Extract the exact Producer/Estate name, Wine Name, Vintage (Year as integer or null), Specific Cuvée or Parcel (e.g. 'Les Clos', 'Vieilles Vignes', 'Clos des Goisses' if present), Wine Type, Country, Region, Sub-region, Appellation, Classification and Alcohol percentage (%).
Return strictly a valid JSON object matching this schema:
{
  "producer": string,
  "name": string,
  "vintage": number | null,
  "cuvee_parcel": string | null,
  "wine_type": "red" | "white" | "rosé" | "sparkling" | "dessert" | "fortified" | "orange" | "liqueur" | "spirit" | "grappa" | "eau-de-vie" | "whisky" | "gin" | "rum" | "vodka" | "tequila" | "cognac" | "vermouth",
  "wine_type_evidence": "label" | "single_colour" | "glass" | "guess",
  "country": string | null,
  "region": string | null,
  "sub_region": string | null,
  "appellation": string | null,
  "classification": string | null,
  "alcohol_pct": number | null
}
Spirits, grappas, digestifs and herbal liqueurs (Grappa, Marc, Bénédictine, Chartreuse, Cointreau, Amaretto, Gin, Rum, Whisky, Vodka, Pastis…) take their spirit type, or "liqueur" / "spirit": never red, white, fortified or dessert. "fortified" is only for true fortified wines (Port, Sherry, Banyuls, Madeira, Marsala).
"wine_type_evidence" says what "wine_type" rests on: "label" when words on the label give the colour or the type; "single_colour" when the appellation allows one colour only, or this exact cuvée exists in one colour only (Bandol, Chinon or Côtes de Provence allow several); "glass" when you only see the wine through the bottle; "guess" otherwise. Prefer "guess" when in doubt.
Never guess. Copy what the label shows. For country, region and appellation, use what the label states, or your certain knowledge of this exact producer; otherwise null. Never deduce them from the language of the label or the style of the wine.`
    const lecture = await appelerPourLaFiche(apiKey, [{ role: 'user', parts: [...imageParts, { text: extractPrompt }] }],
      reglages.scan_etiquette_lecture)
    couts.push({ fonction: 'scan_vision', modele: lecture.modele, usageMetadata: lecture.usage, recherche: false, reflexion: lecture.reflexion })
    if (lecture.illisible) throw new Error('Lecture de l\'étiquette illisible')
    const extracted = lecture.resultat
    const couleurIncertaine = couleurADemander(extracted)
    if (extracted) delete extracted.wine_type_evidence

    // Ce que chaque étape a fait, rendu à l'app qui l'écrit au journal (17/10) : le 16/10,
    // un vin est revenu presque vide sans que rien ne dise pourquoi.
    const etapes: Record<string, string> = {
      lecture: extracted?.name ? 'ok' : 'sans nom',
      catalogue: 'non consulté',
      description: 'non faite',
    }

    // Un blanc lu rosé parce que l'étiquette n'en disait rien (La Rouvière, 23/12 : « quand t'es pas sur,
    // demande ») : l'app pose la question avant la description, qui se paie une fois et sur la bonne
    // couleur. Avant le catalogue aussi : il ne connaît peut-être que l'autre couleur de ce vin. Seulement
    // pour les versions qui savent demander ; les autres gardent la meilleure estimation.
    if (etape === 'lecture' && body.demandeCouleur === true && couleurIncertaine && personne) {
      const suite = await signerLaSuite(extracted, personne.id)
      if (suite) {
        etapes.lecture = 'ok, couleur à demander'
        return reponse({ ...extracted, couleur_incertaine: true, from_cache: false, complete: false, suite, couts, etapes: { ...etapes, description: 'à suivre' } })
      }
    }

    // 2. Le catalogue d'abord : un vin déjà décrit ne se redécrit pas. C'est une économie,
    //    et c'est surtout la cohérence — deux personnes qui scannent le même vin lisent la
    //    même fenêtre de garde, au lieu de deux inventions différentes.
    let fiche: any = null
    if (extracted?.name) {
      try {
        fiche = await ficheDuCatalogue(supabase, extracted)
        etapes.catalogue = !fiche ? 'absent' : ficheRiche(fiche) ? 'trouvé' : 'fiche pauvre'
        if (!forceRefresh && ficheRiche(fiche)) {
          return reponse(depuisLeCatalogue(extracted, fiche, couts, etapes))
        }
      } catch (e) {
        etapes.catalogue = 'indisponible'
        console.warn('find_cached_wine indisponible, on enrichit :', e)
      }
    }

    // Lu, et à décrire : avec `etape: 'lecture'`, le vin lu part tout de suite, avec sa
    // suite signée ; la description viendra au second appel. Si l'étiquette est vide (aucun
    // nom lisible — photo blanche, floue ou hors sujet), inutile d'émettre une suite qui
    // serait rejetée en 403 `suite_invalide` par `lireLaSuite`.
    if (etape === 'lecture' && personne) {
      const nomLu = typeof extracted?.name === 'string' ? extracted.name.trim() : ''
      if (!nomLu) {
        return reponse({ ...extracted, from_cache: false, complete: true, couts, etapes: { ...etapes, description: 'ignorée (étiquette vide)' } })
      }
      const suite = await signerLaSuite(extracted, personne.id)
      if (suite) {
        return reponse({ ...extracted, from_cache: false, complete: false, suite, couts, etapes: { ...etapes, description: 'à suivre' } })
      }
    }

    return reponse(await decrireLeVin(apiKey, extracted, fiche, avecRecherche, langue,
      reglageDeLaDescription(reglages.scan_etiquette_description, avecRecherche), couts, etapes))
  } catch (error) {
    console.error('scan-label :', error)
    return reponse({ error: 'erreur_serveur' }, 500)
  }
}))
