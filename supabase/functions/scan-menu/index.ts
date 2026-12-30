import { serve } from 'https://deno.land/std@0.177.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.0'

// Fichier autonome : il se déploie d'un seul fichier depuis l'éditeur du Dashboard.

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-chatmelier-client',
}

function reponse(obj: unknown, status = 200, entetes: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(obj), { status, headers: { ...corsHeaders, ...entetes, 'Content-Type': 'application/json' } })
}

// Remplaçable pour les essais en local contre un faux serveur ; Google en production.
const GEMINI_BASE = Deno.env.get('GEMINI_BASE_URL') ?? 'https://generativelanguage.googleapis.com'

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

async function lireConfig(supabase: any, cles: string[]): Promise<Record<string, any>> {
  const config: Record<string, any> = {}
  try {
    const { data } = await supabase.from('app_config').select('cle, valeur').in('cle', cles)
    for (const ligne of data ?? []) config[ligne.cle] = ligne.valeur
  } catch (_) { /* configuration absente : valeurs par défaut */ }
  return config
}

// ─── Modèles ─────────────────────────────────────────────────────────────────────
// Le modèle se règle dans app_config.modeles_ia.scan_carte (nom exact choisi par le banc
// d'essai), sans redéploiement. Par défaut : le plus récent Flash stable.
const REGLAGE_PAR_DEFAUT: Reglage = { modele: 'flash', reflexion: 'minimal' }

// Un modèle bloqué ne doit pas consommer tout le budget de la fonction (150 s) : au-delà
// de ce délai on passe au suivant. Une page dense se lit en 15 à 25 s.
const DELAI_PAR_MODELE_MS = 75_000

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


// ─── La carte, en format court ───────────────────────────────────────────────────
// Le modèle rendait 19 clés longues par vin, commentaires compris : l'essentiel de la
// sortie, facturée cinq fois l'entrée. Il rend maintenant des clés courtes, des métriques
// entières et des codes de goût ; le serveur reconstruit le JSON que l'app connaît, si bien
// que la version installée ne voit aucune différence. Le « prix de détail estimé » n'est
// plus demandé : il était inventé.
type Langue = 'fr' | 'en' | 'es' | 'it'

const GOUTS: Record<string, Record<Langue, string>> = {
  mineral: { fr: 'minéral', en: 'mineral', es: 'mineral', it: 'minerale' },
  buttery: { fr: 'beurré', en: 'buttery', es: 'mantecoso', it: 'burroso' },
  tannic: { fr: 'tannique', en: 'tannic', es: 'tánico', it: 'tannico' },
  fruity: { fr: 'fruité', en: 'fruity', es: 'afrutado', it: 'fruttato' },
  light: { fr: 'léger', en: 'light', es: 'ligero', it: 'leggero' },
  bold: { fr: 'puissant', en: 'bold', es: 'potente', it: 'potente' },
  oaky: { fr: 'boisé', en: 'oaky', es: 'con madera', it: 'legnoso' },
  floral: { fr: 'floral', en: 'floral', es: 'floral', it: 'floreale' },
  spicy: { fr: 'épicé', en: 'spicy', es: 'especiado', it: 'speziato' },
  fresh: { fr: 'frais', en: 'fresh', es: 'fresco', it: 'fresco' },
  round: { fr: 'rond', en: 'round', es: 'redondo', it: 'rotondo' },
  savory: { fr: 'gourmand', en: 'savory', es: 'sabroso', it: 'goloso' },
}
const TYPES: Record<string, string> = {
  r: 'red',
  red: 'red',
  rouge: 'red',
  w: 'white',
  white: 'white',
  blanc: 'white',
  p: 'rose',
  rose: 'rose',
  'rosé': 'rose',
  s: 'sparkling',
  sparkling: 'sparkling',
  effervescent: 'sparkling',
  d: 'dessert',
  dessert: 'dessert',
  sweet: 'dessert',
  f: 'fortified',
  fortified: 'fortified',
}
const NOMS_DE_LANGUE: Record<Langue, string> = { fr: 'French', en: 'English', es: 'Spanish', it: 'Italian' }

function langueDe(code: unknown): Langue {
  const c = String(code ?? 'fr').toLowerCase()
  if (c.startsWith('fr')) return 'fr'
  if (c.startsWith('es')) return 'es'
  if (c.startsWith('it')) return 'it'
  return 'en'
}

// L'ardoise d'un bar à vins (V2.3 · J4) : même lecture que la carte, mais les prix d'une
// ardoise sont le plus souvent au verre, et l'écriture à la main.
// Le rayon d'un supermarché ou caviste (V1/V2) et sa variante rapide Loupe AR live (V3).
type Mode = 'carte' | 'ardoise' | 'rayon' | 'rayon_ar' | 'rayon_ar_ocr'

function modeDe(v: unknown): Mode {
  const s = String(v ?? '').toLowerCase()
  if (s === 'ardoise') return 'ardoise'
  if (s === 'rayon_ar_ocr') return 'rayon_ar_ocr'
  if (s === 'rayon_ar') return 'rayon_ar'
  if (s === 'rayon') return 'rayon'
  return 'carte'
}

type BandeRayon = { photoIndex: number; y0: number; y1: number; x0: number; x1: number }

function bandesDe(v: unknown, nbImages: number): BandeRayon[] {
  const defaut = (i: number): BandeRayon => ({ photoIndex: i, y0: 0, y1: 1, x0: 0, x1: 1 })
  if (!Array.isArray(v)) return Array.from({ length: nbImages }, (_, i) => defaut(i))
  return Array.from({ length: nbImages }, (_, i) => {
    const b = v[i]
    if (!b || typeof b !== 'object') return defaut(i)
    const clamp01 = (x: unknown, fb: number) => {
      const n = nombre(x)
      return n === null ? fb : Math.max(0, Math.min(1, n))
    }
    const y0 = clamp01((b as any).y0, 0)
    const y1 = Math.max(y0 + 0.01, clamp01((b as any).y1, 1))
    const x0 = clamp01((b as any).x0, 0)
    const x1 = Math.max(x0 + 0.01, clamp01((b as any).x1, 1))
    const pIdx = Number.isInteger((b as any).photoIndex) && (b as any).photoIndex >= 0 ? (b as any).photoIndex : 0
    return { photoIndex: pIdx, y0, y1, x0, x1 }
  })
}

function consigneRayon(langue: Langue): string {
  const l = NOMS_DE_LANGUE[langue]
  return `You are Chatmelier, an expert sommelier reading a horizontal strip of a supermarket or wine shop shelf.
CRITICAL COMPLETENESS RULE: Scan EVERY shelf visible in this image exhaustively from the FAR LEFT edge to the FAR RIGHT edge. Never stop halfway across a shelf and never skip the lower shelf of the strip.
Read front bottle labels AND printed shelf descriptions / "Fine Wine" cards next to or below bottles (even when bottles are lying flat or have security tags on the neck).
Merge identical side-by-side bottles (multiple facings of the exact same wine & vintage) into ONE single entry and set "fc" to the number of facings.
PRICE TAGS ARE ESSENTIAL: Look directly beneath each bottle (or on the card below it) for the small electronic/printed price tag (e.g. "£14.65", "Save £3.50 · Was £18.00", "Save 25%", "€12.90"). Put the CURRENT price in "b", the original crossed-out / "Was" price in "ob", and the short promo text in "pr" (e.g. "-25%", "Save £3.50"). Only omit "b" if the price tag is genuinely cropped out or unreadable.
WINE COLOR & IDENTITY ACCURACY (CRITICAL):
- NEVER invent or guess a producer/estate name from a monogram or partially read letters (e.g. never invent "Weingut" or "Domain X"). If the producer is not clearly printed or genuinely known, omit "p" rather than guessing.
- Determine "t" (wine color) carefully: do NOT assume white from a white paper label and do NOT assume red from dark green/brown glass (Burgundy, Provence, Rhône, Loire and Vinho Verde whites/rosés/reds often share dark glass or pale labels). Check EVERY clue: explicit words/grapes on label (Blanc/Aligoté/Chardonnay/Alvarinho/Sauvignon/Riesling -> "w"; Rosé/Rosato -> "p"; Rouge/Pinot Noir/Gamay/Syrah/Grenache/Merlot/Malbec -> "r"; Champagne/Crémant/Prosecco/Brut -> "s"), liquid tint through clear glass, and known cuvée colors (e.g. multi-color estates like Château de Saint-Martin or Fixin).
SPEED RULE (STRICT): To respond as fast as possible, OMIT any optional key whose value is null, 0, empty string, empty array, or default ("fc": 1). Only include keys that carry non-empty information.

Return STRICTLY one compact JSON object:
{"r": store name ONLY if clearly printed on shelf signage,
 "c": ISO 4217 currency ("EUR", "GBP", "USD", "CHF"...) from price tags,
 "ex": 1 ONLY if this shelf is a fine-wine selection with rare or prestigious domains,
 "v": [one object per distinct wine, ordered left-to-right, top-to-bottom]}

Each wine object (required: "n", "t", "bb", "m"; include others ONLY if non-null/non-zero):
"n": official wine or cuvée name (as readable on label or shelf card)
"p": producer / domaine / château / house
"y": vintage as an integer (omit if NV or unreadable)
"t": type, one letter: r red, w white, p rosé, s sparkling, d dessert, f fortified
"a": appellation
"rg": broad region, in French (Bordeaux, Bourgogne, Vallée du Rhône, Loire, Alsace, Champagne, Toscane, Rioja, Douro...)
"co": country, in French (France, Italie, Espagne, Portugal...)
"g": grape varieties array (omit if unknown)
"b": current bottle shelf price (number)
"ob": original non-discounted bottle price if on promo (number)
"pr": short promo mention as printed (e.g. "-25%", "Save £3.50", "2+1")
"mp": multi-buy promo string ONLY if clearly printed on shelf tag (e.g. "2+1", "-25% x6", "3 for £20")
"cert": "bio" | "biodynamie" | "hve" ONLY if clearly printed on label/shelf tag (AB, Euroleaf, Demeter, Biodyvin, Organic, Bio, HVE)
"ml": bottle volume in ml ONLY if different from 750 (375, 500, 1500...)
"fc": integer number of identical side-by-side bottles merged (ONLY if > 1)
"mdd": 1 ONLY if clearly a supermarket own-brand / private label (Waitrose No.1, Carrefour Sélection, M&S Found, Monoprix Gourmet, Tesco Finest, Aldi Specially Selected)
"bb": [ymin, xmin, ymax, xmax] bounding box (integers 0..1000) tightly framing ONLY ONE single front bottle (center bottle if merged facings — NEVER span multiple bottles or neighboring wines)
"m": 8 integers 0..10: tannins (0 for white/rosé/sparkling), acidity, body, fruit, oak, minerality, butteriness, sweetness
"tg": up to 2 codes among mineral, buttery, tannic, fruity, light, bold, oaky, floral, spicy, fresh, round, savory
"ge": 1 for a true find on this shelf, 2 for an exceptional one (omit if 0)
"gr": ONLY if ge > 0, why in ${l} (max 7 words)
"de": 1 for a real bargain / strong promo, 2 for an exceptional bargain (omit if 0)
"dr": ONLY if de > 0, why in ${l} (max 7 words)
"sc": ONLY if ge > 0 or de > 0, crisp 7-word sommelier note in ${l}

Optionally add "u": [[ymin, xmin, ymax, xmax], ...] ONLY for visible bottles whose label is genuinely unreadable, glared or cut off (max 15).
Never invent a wine, a vintage, or a price that is not visible. Skip completely blurry or hidden bottles.
Do not add any other key.`
}

function consigneRayonAr(): string {
  return `You are Chatmelier reading a live-AR viewfinder snapshot of wine bottles on a shelf.
Be ULTRA-FAST and ACCURATE: IGNORE beers, ciders, sodas, and spirits. Focus on the 8 to 10 clearest distinct WINE bottles nearest the center (merge identical side-by-side facings into 1 entry with "fc"). Read small shelf price tags directly below each bottle ("b" current price, "ob" original price if promo, "pr" short promo badge like "-25%" or "Save £3").
COLOR & IDENTITY RULE: Never invent a producer from a monogram or substitute a famous producer (e.g. Tempier, Pibarnon) when the printed text is partial or differs (omit "p" if unsure). NEVER guess or hallucinate a vintage: omit "y" unless all 4 digits are clearly legible on the label. Verify wine color "t" carefully from printed words/grapes (Blanc/Aligoté/Alvarinho/Chardonnay->"w", Rosé->"p", Rouge/Gamay/Pinot Noir/Syrah->"r", Brut/Champagne/Crémant->"s"), liquid tint, and cuvée identity — never assume white just from a white label or red just from dark glass.
SPEED RULE (STRICT): OMIT every optional key whose value is null, 0, empty, or "fc": 1. Never output null fields or prose keys.
Return STRICTLY compact JSON (ALWAYS emit "c" FIRST before "v"):
{"c": ISO 4217 currency ("EUR","GBP","USD"...), "v": [
  {"n": wine name, "p": producer, "y": vintage int, "t": "r"|"w"|"p"|"s"|"d"|"f",
   "a": appellation, "rg": French region, "co": French country, "g": [grapes],
   "b": current price number, "ob": original price if promo, "pr": promo text,
   "mp": multi-buy promo (e.g. "2+1", "-25% x6") if printed,
   "cert": "bio"|"biodynamie"|"hve" ONLY if clearly printed on label/tag,
   "ml": volume ml ONLY if != 750 (375, 500, 1500...),
   "fc": facing count if > 1, "mdd": 1 if store own-brand,
   "bb": [ymin, xmin, ymax, xmax] ints 0..1000 tightly framing ONLY ONE single front bottle (NEVER span multiple bottles),
   "m": [tannins, acidity, body, fruit, oak, minerality, butteriness, sweetness] ints 0..10}
], "u": [[ymin, xmin, ymax, xmax], ...]}
Include "u" ONLY for visible bottles whose label is unreadable/glared/partially hidden (omit "u" if none). Never invent a wine or price.`
}

function consigneRayonArOcr(colonnesJson: string): string {
  return `You are Chatmelier, an expert sommelier identifying wine bottles from on-device OCR text extracted per bottle column on a supermarket shelf.
Input columns (JSON): ${colonnesJson}
Each entry has: "i" (column index), "t" (raw OCR text from the label), optional "y" (4-digit year), optional "p" (shelf price), optional "col" (color clue).
RULES:
- Ignore beers, ciders, sodas, spirits, food tags, or unreadable noise (omit them from both "v" and "un").
- NEVER invent or substitute a famous producer (e.g. Tempier, Pibarnon) if the OCR text does not support it. NEVER guess a vintage absent from the OCR text.
- If a column clearly looks like wine text but is too fragmented/cursive/ambiguous to identify reliably, put its integer index "i" in "un" (do NOT guess it in "v").
- For every identifiable wine column, emit one object in "v" referencing its exact "i". Omit optional keys if null/empty.
Return STRICTLY compact JSON:
{"c": ISO 4217 currency if detectable ("EUR","GBP","USD","CHF"), "v": [
  {"i": int, "n": wine name, "p": producer, "y": vintage int, "t": "r"|"w"|"p"|"s"|"d"|"f",
   "a": appellation, "rg": French region, "co": French country, "g": [grapes],
   "b": price number, "mdd": 1 if store own-brand,
   "m": [tannins, acidity, body, fruit, oak, minerality, butteriness, sweetness] ints 0..10}
], "un": [int indices of ambiguous wine columns]}`
}

function consigne(langue: Langue, mode: Mode = 'carte', lieux: string[] = []): string {
  if (mode === 'rayon_ar') return consigneRayonAr()
  if (mode === 'rayon') return consigneRayon(langue)
  const l = NOMS_DE_LANGUE[langue]
  // Le mot qui suit le prix à l'écran (« 7 €/verre ») : dans la langue de la personne.
  const verre = langue === 'fr' ? 'verre' : langue === 'es' ? 'copa' : langue === 'it' ? 'calice' : 'glass'
  const ouverture = mode === 'ardoise'
    ? `You are Chatmelier, a sommelier reading the by-the-glass board of a wine bar (a chalkboard, a slate or a short printed list).
You are given one or several photos of the board. Extract EVERY wine written on it.
On such a board, a single price next to a wine is a GLASS price unless the board clearly says it is for the bottle: put it in "gl" (with the format if written, e.g. ["12cl", 7], else ["${verre}", 7]) and leave "b" null. Use "b" only for prices marked as bottle prices.
The writing may be by hand: keep what you can read, and never invent a wine or a price.
`
    : `You are Chatmelier, a sommelier reading a restaurant wine list.
You are given one or several photos of the pages of the wine list. Extract EVERY wine listed across all pages.
`
  return `${ouverture}
Return STRICTLY one JSON object, with these short keys:
{"r": restaurant name if printed on the pages, else null,${lieux.length > 0 ? `
 "lr": the exact name from NEARBY PLACES that the pages print (in a header, a logo, a footer or an address), else null,` : ''}
 "c": ISO 4217 code of the prices ("EUR", "GBP", "USD", "CHF"...) from the symbols on the list, or from its country and language; null only if no price is shown,
 "ex": 1 if the list itself is exceptional (deep in cult, rare or mature bottles), else 0,
 "v": [one object per wine]}

Each wine object:
"n": official wine or cuvée name, as printed
"p": producer (domaine, château, house), or null
"y": vintage as an integer, or null if non-vintage
"t": type, one letter: r red, w white, p rosé, s sparkling, d dessert, f fortified
"a": appellation, or null
"rg": broad region, in French (Bordeaux, Bourgogne, Vallée du Rhône, Loire, Alsace, Champagne, Toscane...)
"co": country, in French (France, Italie, Espagne...)
"g": grape varieties, array of strings (typical ones for the appellation if not printed; [] if the appellation is unknown)
"b": bottle price as printed (number), or null
"ml": volume in millilitres of the bottle priced in "b", when the list shows one other than 750 (187 or 200 for a small bottle on a plane or a train, 375 for a half bottle, 500, 1500 for a magnum), else null. A small bottle is a bottle: its price goes in "b" with its "ml", never in "gl"
"gl": glass prices as [[format, price]], e.g. [["12cl", 8]], or []
"m": 8 integers from 0 to 10, in this order: tannins (0 for white, rosé, sparkling), acidity, body, fruit, oak, minerality, butteriness, sweetness
"tg": up to 3 codes among mineral, buttery, tannic, fruity, light, bold, oaky, floral, spicy, fresh, round, savory
"sc": one short sentence in ${l} (at most 14 words) on the style and when to drink it
"fp": 3 restaurant dishes in ${l}, at most 4 words each
"ge": gem: 0 for almost every wine, 1 for a true find of this list, 2 for an exceptional one (see Gems)
"gr": if ge is above 0, why, in ${l}, at most 8 words; else ""
"de": bargain: 0 for almost every wine, 1 for a clear bargain on this list, 2 for an exceptional one (see Bargains)
"dr": if de is above 0, why, in ${l}, at most 8 words; else ""

Gems are rare. A gem is the bottle a sommelier would point at on THIS list: a cult or hard-to-find cuvée, a producer far above the level of the rest of the list, a mature vintage rarely offered. A famous appellation, a well-known house or a good producer is not enough. Most lists have no gem: mark at most two, unless the list itself is exceptional ("ex": 1), and even then about one wine in ten. When in doubt, 0.
Bargains are rare too: a bottle priced clearly below what it usually costs on a restaurant list. Never without a printed price, and never a small or half bottle for being cheap. Most lists have none or one: mark at most three.

Never guess: for a wine you do not know, leave "p", "a", "rg" and "co" null rather than deducing them from the language of the list, a word or a style.${lieux.length > 0 ? `
NEARBY PLACES (names from a map, not read on the list): ${lieux.map((n) => JSON.stringify(n)).join(', ')}. Choose one for "lr" only if the pages clearly print its name; never because it seems likely.` : ''}
Do not add any other key. Do not invent wines that are not on the pages.`
}

// Les noms des lieux proches (V2.5 · F9), jamais la position : la carte dit-elle d'où elle
// vient ? « donne aussi à gemini la liste des lieux proches […] afin de voir s'il est certain
// que la carte vient de l'un d'entre eux, pour pouvoir donner un titre à la carte »
// (Flavien, 15/10).
function lieuxProches(v: unknown): string[] {
  if (!Array.isArray(v)) return []
  return v.filter((n) => typeof n === 'string' && n.trim()).map((n: string) => n.trim().slice(0, 80)).slice(0, 20)
}

// Le lieu que le modèle reconnaît sur la carte, s'il est l'un de ceux qu'on lui a donnés.
function lieuReconnu(lr: unknown, lieux: string[]): string | null {
  if (typeof lr !== 'string' || !lr.trim()) return null
  const cherche = lr.trim().toLowerCase()
  return lieux.find((n) => n.toLowerCase() === cherche) ?? null
}

function nombre(v: unknown): number | null {
  const n = typeof v === 'number' ? v : typeof v === 'string' ? parseFloat(v.replace(',', '.')) : NaN
  return Number.isFinite(n) ? n : null
}

// La contenance d'une bouteille qui n'est pas de 75 cl, en millilitres (13/10 : les
// mignonnettes de 187 ml d'un vol passaient pour des bouteilles, et leur verre pour un
// cinquième de leur prix). Filet de sécurité : « 1,5 » se lit en litres, « 37,5 » en
// centilitres ; 75 cl ne se dit pas, c'est la bouteille ordinaire.
function contenance(v: unknown): number | null {
  let n = nombre(v)
  if (n === null || n <= 0) return null
  if (n < 10) n *= 1000
  else if (n < 100) n *= 10
  // 18,75 cl font 187,5 ml : l'étiquette dit « 187 ml ».
  n = Math.floor(n + 0.01)
  return n >= 50 && n <= 15000 && n !== 750 ? n : null
}

// Une pépite ou un bon plan ne veut rien dire s'il est partout (V2.3 · K9 : le banc du 02/10
// en comptait jusqu'à 26 sur 28 vins). Le modèle note chaque vin (0, 1 ou 2) ; on garde les
// mieux notés, à rang égal dans l'ordre de la carte, et jamais sans raison écrite.
function niveauDe(note: unknown, raison: unknown): number {
  if (typeof raison !== 'string' || !raison.trim()) return 0
  const n = note === true ? 1 : nombre(note) ?? 0
  return Math.max(0, Math.min(2, Math.round(n)))
}

function lesMieuxNotes(niveaux: number[], plafond: number): Set<number> {
  return new Set(niveaux
    .map((niveau, i) => ({ niveau, i }))
    .filter((x) => x.niveau > 0)
    .sort((a, b) => b.niveau - a.niveau || a.i - b.i)
    .slice(0, plafond)
    .map((x) => x.i))
}

// Deux pépites au plus ; sur une carte exceptionnelle, environ un vin sur dix, cinq au plus.
// Deux bons plans au plus sur une courte carte, trois sur une longue ; jamais sans prix.
function plafondDesPepites(nombreDeVins: number, exceptionnelle: boolean): number {
  return exceptionnelle ? Math.min(5, Math.max(2, Math.round(nombreDeVins / 10))) : 2
}

function plafondDesBonsPlans(nombreDeVins: number): number {
  return nombreDeVins < 12 ? 2 : 3
}

function boiteReprojetee(bb: unknown, bande?: BandeRayon): { ymin: number; xmin: number; ymax: number; xmax: number } | null {
  if (!Array.isArray(bb) || bb.length !== 4) return null
  const nums = bb.map(nombre)
  if (nums.some((n) => n === null)) return null
  // Gemini renvoie [ymin, xmin, ymax, xmax] en 0..1000 (ou parfois 0..1)
  const echelle = Math.max(...(nums as number[])) > 1.5 ? 1000 : 1
  const [rY0, rX0, rY1, rX1] = (nums as number[]).map((n) => Math.max(0, Math.min(1, n / echelle)))
  const yMinLoc = Math.min(rY0, rY1)
  const yMaxLoc = Math.max(rY0, rY1)
  const xMinLoc = Math.min(rX0, rX1)
  const xMaxLoc = Math.max(xMinLoc, Math.max(rX0, rX1))
  if (yMaxLoc - yMinLoc < 0.01 || xMaxLoc - xMinLoc < 0.005) return null
  if (!bande) return { ymin: yMinLoc, xmin: xMinLoc, ymax: yMaxLoc, xmax: xMaxLoc }
  const h = bande.y1 - bande.y0
  const l = bande.x1 - bande.x0
  return {
    ymin: Math.max(0, Math.min(1, bande.y0 + yMinLoc * h)),
    xmin: Math.max(0, Math.min(1, bande.x0 + xMinLoc * l)),
    ymax: Math.max(0, Math.min(1, bande.y0 + yMaxLoc * h)),
    xmax: Math.max(0, Math.min(1, bande.x0 + xMaxLoc * l)),
  }
}

function deplier(court: any, langue: Langue, lieux: string[] = [], bande?: BandeRayon): any {
  // Le modèle a répondu dans l'ancien format : on le rend tel quel.
  if (court && Array.isArray(court.wines)) return court
  const vins = (Array.isArray(court?.v) ? court.v : []).filter((w: any) => w && typeof w.n === 'string' && w.n.trim())
  const aUnPrix = (w: any) => nombre(w.b) !== null || (Array.isArray(w.gl) && w.gl.some((x: any) => Array.isArray(x) && nombre(x[1]) !== null))
  const pepites = lesMieuxNotes(vins.map((w: any) => niveauDe(w.ge, w.gr)),
    plafondDesPepites(vins.length, court?.ex === 1 || court?.ex === true))
  const bonsPlans = lesMieuxNotes(vins.map((w: any) => (aUnPrix(w) ? niveauDe(w.de, w.dr) : 0)),
    plafondDesBonsPlans(vins.length))
  return {
    restaurant_name: typeof court?.r === 'string' && court.r.trim() ? court.r.trim() : null,
    lieu_reconnu: lieuReconnu(court?.lr, lieux),
    currency: typeof court?.c === 'string' && /^[A-Z]{3}$/.test(court.c) ? court.c : null,
    wines: vins.map((w: any, i: number) => {
      const m = Array.isArray(w.m) ? w.m.map((x: unknown) => Math.max(0, Math.min(10, nombre(x) ?? 5))) : []
      const type = TYPES[String(w.t ?? '').toLowerCase()] ?? 'red'
      const blancOuBulles = type !== 'red'
      const millesime = Number.isInteger(w.y) ? w.y : null
      const prixBouteille = nombre(w.b)
      const prixOriginal = nombre(w.ob)
      const boite = boiteReprojetee(w.bb, bande)
      const facings = Number.isInteger(w.fc) && w.fc >= 1 && w.fc <= 20 ? w.fc : 1
      return {
        // Le millésime recopié à la fin du nom (« Camins del Priorat 2021 ») s'afficherait deux fois.
        name: millesime ? w.n.trim().replace(new RegExp(`[\\s,–—-]+${millesime}$`), '') || w.n.trim() : w.n.trim(),
        producer: w.p ?? null,
        vintage: millesime,
        wine_type: type,
        appellation: w.a ?? null,
        region: w.rg ?? null,
        country: w.co ?? null,
        grapes: Array.isArray(w.g) ? w.g.filter((x: unknown) => typeof x === 'string') : [],
        bottle_price: prixBouteille,
        bottle_ml: prixBouteille !== null ? contenance(w.ml) : null,
        glass_prices: Array.isArray(w.gl)
          ? w.gl.filter((x: any) => Array.isArray(x) && nombre(x[1]) !== null)
              .map((x: any) => ({ format: String(x[0] ?? ''), price: nombre(x[1]) }))
          : [],
        metrics: {
          tannins: blancOuBulles ? 0.0 : (m[0] ?? 5),
          acidity: m[1] ?? 5,
          body: m[2] ?? 5,
          fruit: m[3] ?? 5,
          oak: m[4] ?? 3,
          minerality: m[5] ?? 5,
          butteriness: m[6] ?? 0,
          sweetness: m[7] ?? 1,
        },
        tags: (Array.isArray(w.tg) ? w.tg : [])
          .map((t: unknown) => GOUTS[String(t).toLowerCase()]?.[langue])
          .filter((t: unknown) => !!t),
        sommelier_comment: typeof w.sc === 'string' ? w.sc : '',
        food_pairings: Array.isArray(w.fp) ? w.fp.filter((x: unknown) => typeof x === 'string').slice(0, 3) : [],
        is_gem: pepites.has(i),
        gem_reason: pepites.has(i) ? w.gr.trim() : null,
        is_deal: bonsPlans.has(i),
        deal_reason: bonsPlans.has(i) ? w.dr.trim() : null,
        estimated_retail_price: null,
        ...(prixOriginal !== null && (prixBouteille === null || prixOriginal > prixBouteille)
          ? { original_price: prixOriginal }
          : {}),
        ...(typeof w.pr === 'string' && w.pr.trim() ? { promo_label: w.pr.trim().slice(0, 40) } : {}),
        ...(typeof w.mp === 'string' && w.mp.trim() ? { promo_lot: w.mp.trim().slice(0, 32) } : {}),
        ...((() => {
          const certRaw = typeof w.cert === 'string' ? w.cert.trim().toLowerCase() : ''
          if (certRaw === 'bio' || certRaw === 'biodynamie' || certRaw === 'hve') return { certification_bio: certRaw }
          return {}
        })()),
        ...(boite ? { box_2d: boite, photo_index: bande?.photoIndex ?? 0 } : (bande ? { photo_index: bande.photoIndex } : {})),
        ...(facings > 1 ? { facings } : {}),
        ...(w.mdd === 1 || w.mdd === true ? { is_private_label: true } : {}),
      }
    }),
    unreadable_boxes: (Array.isArray(court?.u) ? court.u : [])
      .map((bb: unknown) => boiteReprojetee(bb, bande))
      .filter((b: any) => b !== null)
      .slice(0, 20),
  }
}

// ─── Mémoire collective anonymisée des rayons (Rayon WOW V4) ────────────────────
// Zéro donnée personnelle (ni user_id, ni GPS, ni photo). Enrichit chaque bouteille avec
// le prix médian constaté ailleurs + les métadonnées déjà vérifiées, puis enregistre les
// nouvelles observations pour accélérer et fiabiliser les prochains utilisateurs.
function cleVinRayon(w: any): string {
  const clean = (s: unknown) =>
    String(s ?? '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, ' ')
      .trim()
  const p = clean(w?.producer)
  const n = clean(w?.name)
  const y = Number.isInteger(w?.vintage) ? String(w.vintage) : ''
  const t = String(w?.wine_type ?? 'red').toLowerCase().trim()
  return `${p}|${n}|${y}|${t}`.slice(0, 220)
}

async function enrichirEtMemoriserRayon(vins: any[], devise: string | null): Promise<any[]> {
  if (!Array.isArray(vins) || vins.length === 0) return vins
  const srvUrl = Deno.env.get('SUPABASE_URL') ?? ''
  const srvKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
  if (!srvUrl || !srvKey) return vins
  try {
    const serveur = createClient(srvUrl, srvKey)
    const cles = Array.from(new Set(vins.map(cleVinRayon).filter((c) => c.length >= 3))).slice(0, 80)
    if (cles.length === 0) return vins

    const { data: connus } = await serveur
      .from('catalogue_rayons_communautaire')
      .select('cle_vin, appellation, region, pays, cepages, metriques, prix_median, prix_min, devise, nb_observations')
      .in('cle_vin', cles)

    const parCle = new Map<string, any>()
    for (const row of connus ?? []) parCle.set(row.cle_vin, row)

    const enrichis = vins.map((w) => {
      const cle = cleVinRayon(w)
      const c = parCle.get(cle)
      if (!c) return { ...w, cle_vin: cle }
      const memeDevise = !devise || !c.devise || c.devise === devise
      return {
        ...w,
        cle_vin: cle,
        appellation: w.appellation ?? c.appellation ?? null,
        region: w.region ?? c.region ?? null,
        country: w.country ?? c.pays ?? null,
        grapes: Array.isArray(w.grapes) && w.grapes.length > 0 ? w.grapes : (Array.isArray(c.cepages) ? c.cepages : []),
        ...(memeDevise && typeof c.prix_median === 'number'
          ? {
              prix_constate_median: c.prix_median,
              prix_constate_min: typeof c.prix_min === 'number' ? c.prix_min : c.prix_median,
              nb_observations_comm: Number(c.nb_observations ?? 1),
            }
          : {}),
      }
    })

    // Garde anti-pollution du catalogue collectif : ignore les noms trop courts, producteurs factices
    // ou noms génériques seuls / égaux au producteur (« Barolo / Barolo », « Asti / Asti »…).
    const nomsGeneriquesServeur = new Set([
      'chateau', 'domaine', 'clos', 'maison', 'cuvee', 'bandol', 'bordeaux',
      'bourgogne', 'champagne', 'chablis', 'sancerre', 'provence', 'alsace',
      'loire', 'rhone', 'cassis', 'rouge', 'blanc', 'rose', 'wine', 'vin',
      'red', 'white', 'aligote', 'chardonnay', 'sauvignon', 'pinot', 'merlot',
      'syrah', 'grenache', 'cabernet', 'riesling', 'chenin',
      'white wine', 'red wine', 'rose wine', 'vin rouge', 'vin blanc', 'vin rose',
      'sauvignon blanc', 'pinot noir', 'pinot gris', 'cotes du rhone',
      'bandol rouge', 'bandol blanc', 'bandol rose', 'chilean red', 'french red',
      'grand cru', 'premier cru', 'appellation controlee',
      'malbec', 'shiraz', 'rioja', 'chianti', 'chianti riserva', 'pinot grigio',
      'prosecco', 'cava', 'valpolicella', 'primitivo', 'tempranillo', 'zinfandel',
      'viognier', 'gewurztraminer', 'muscadet', 'sauternes', 'barolo', 'barbaresco',
      'amarone', 'cabernet sauvignon', 'vinho verde', 'albarino', 'gavi', 'soave',
      'chateauneuf du pape', 'cotes du rhone villages', 'cotes de provence',
      'margaux', 'asti', 'blanquette de limoux',
    ])
    const normServeur = (s: unknown) =>
      String(s ?? '')
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, ' ')
        .trim()
    const estBruit = (w: any): boolean => {
      const nom = String(w?.name ?? '').trim()
      if (nom.length < 3) return true
      const prod = String(w?.producer ?? '').trim().toLowerCase()
      if (prod.includes('weingut / domain') || prod === 'unknown' || prod === 'inconnu') return true
      const nomNorm = normServeur(nom)
      const prodNorm = normServeur(w?.producer)
      if (nomsGeneriquesServeur.has(nomNorm) && (!prodNorm || prodNorm === nomNorm)) return true
      return false
    }

    // Mise à jour asynchrone non bloquante du catalogue collectif (zéro PII).
    const upserts = new Map<string, any>()
    for (const w of enrichis) {
      if (estBruit(w)) continue
      const cle = w.cle_vin
      if (!cle || cle.length < 3 || upserts.has(cle)) continue
      const ancien = parCle.get(cle)
      const estFormatStandard = w.bottle_ml == null || w.bottle_ml === 750
      const prix = estFormatStandard && typeof w.bottle_price === 'number' && w.bottle_price > 0 && w.bottle_price <= 100000
        ? Math.round(w.bottle_price * 100) / 100
        : null
      const memeDevise = !ancien?.devise || !devise || ancien.devise === devise
      const prixMed = prix !== null
        ? (ancien?.prix_median && memeDevise ? Math.round((ancien.prix_median * 0.7 + prix * 0.3) * 100) / 100 : prix)
        : (ancien?.prix_median ?? null)
      const prixMin = prix !== null
        ? (ancien?.prix_min && memeDevise ? Math.min(ancien.prix_min, prix) : prix)
        : (ancien?.prix_min ?? null)
      const prixMax = prix !== null
        ? (ancien?.prix_max && memeDevise ? Math.max(ancien.prix_max, prix) : prix)
        : (ancien?.prix_max ?? null)
      upserts.set(cle, {
        cle_vin: cle,
        nom: String(w.name ?? '').slice(0, 180),
        producteur: w.producer ? String(w.producer).slice(0, 140) : (ancien?.producteur ?? null),
        millesime: Number.isInteger(w.vintage) && w.vintage >= 1900 && w.vintage <= 2035 ? w.vintage : null,
        type_vin: ['red', 'white', 'rose', 'sparkling', 'dessert', 'fortified'].includes(w.wine_type) ? w.wine_type : 'red',
        appellation: w.appellation ? String(w.appellation).slice(0, 120) : (ancien?.appellation ?? null),
        region: w.region ? String(w.region).slice(0, 100) : (ancien?.region ?? null),
        pays: w.country ? String(w.country).slice(0, 80) : (ancien?.pays ?? null),
        cepages: Array.isArray(w.grapes) && w.grapes.length > 0 ? w.grapes : (ancien?.cepages ?? []),
        metriques: w.metrics ?? ancien?.metriques ?? null,
        est_mdd: w.is_private_label === true,
        prix_median: prixMed,
        prix_min: prixMin,
        prix_max: prixMax,
        devise: devise ?? ancien?.devise ?? null,
        nb_observations: Number(ancien?.nb_observations ?? 0) + 1,
        vu_derniere_fois: new Date().toISOString(),
      })
    }
    if (upserts.size > 0) {
      await serveur.from('catalogue_rayons_communautaire').upsert(Array.from(upserts.values()), { onConflict: 'cle_vin' })
    }
    return enrichis
  } catch (e) {
    console.warn('Mémoire collective rayon ignorée :', e instanceof Error ? e.message : e)
    return vins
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
    const config = await lireConfig(supabase, ['modeles_ia', 'ia_session_obligatoire'])
    const { refus, personne } = await garderIA(req, supabase, 'scan_carte', config.ia_session_obligatoire !== false, { compter: false, parMinute: 20 })
    if (refus) return refus

    // Douze Mo d'images font seize Mo de base64 : au-delà, la requête ne se lit même pas.
    const { corps: body, refus: corpsRefuse } = await lireLeCorps(req, 17_000_000)
    if (corpsRefuse) return corpsRefuse
    const { imageBase64, imagesBase64, languageCode = 'fr' } = body
    const mode = modeDe(body.mode)
    const lieux = lieuxProches(body.lieux_proches)

    // Mode OCR-First texte-only (~600 octets, zéro image JPEG) pour la Loupe AR sur 4G intérieure faible.
    if (mode === 'rayon_ar_ocr') {
      const brutes = Array.isArray(body.colonnes) ? body.colonnes : []
      type ColonneOcr = { i: number; t: string; y?: number; p?: number; col?: string; v?: number[]; bb: [number, number, number, number] }
      const colonnes: ColonneOcr[] = []
      const parIdx = new Map<number, ColonneOcr>()
      for (const raw of brutes.slice(0, 12)) {
        if (!raw || typeof raw !== 'object') continue
        const idx = Number((raw as any).i)
        const txt = String((raw as any).t ?? '').trim().slice(0, 300)
        const bbRaw = (raw as any).bb
        if (!Number.isInteger(idx) || txt.length < 2 || !Array.isArray(bbRaw) || bbRaw.length !== 4) continue
        const nums = bbRaw.map((x: unknown) => Math.max(0, Math.min(1, Number(x))))
        if (nums.some((n: number) => !Number.isFinite(n))) continue
        const y = Number((raw as any).y)
        const p = Number((raw as any).p)
        const colStr = typeof (raw as any).col === 'string' && (raw as any).col.trim() ? String((raw as any).col).trim().slice(0, 12) : undefined
        const vRaw = (raw as any).v
        const vecVisuel = Array.isArray(vRaw) && vRaw.length === 48 && vRaw.every((x: unknown) => Number.isFinite(Number(x)))
          ? vRaw.map((x: unknown) => Number(x))
          : undefined
        const entry: ColonneOcr = {
          i: idx,
          t: txt,
          ...(Number.isInteger(y) && y >= 1950 && y <= 2029 ? { y } : {}),
          ...(Number.isFinite(p) && p >= 2 && p <= 5000 ? { p } : {}),
          ...(colStr ? { col: colStr } : {}),
          ...(vecVisuel ? { v: vecVisuel } : {}),
          bb: [nums[0], nums[1], nums[2], nums[3]],
        }
        colonnes.push(entry)
        parIdx.set(idx, entry)
      }
      const debutOcr = Date.now()
      const colonnesPourIa = colonnes.slice(0, 10)
      // AR V14 : Pré-résolution serveur 0 € via `pg_trgm` avant tout appel Gemini.
      const stopwordsTrgm = new Set([
        'chateau', 'domaine', 'domaines', 'clos', 'maison', 'vin', 'vins', 'wine', 'wines',
        'grand', 'grands', 'cru', 'premier', 'appellation', 'controlee', 'protegee',
        'aop', 'aoc', 'igp', 'doc', 'docg', 'rouge', 'blanc', 'rose', 'red', 'white',
        'cuvee', 'reserve', 'selection', 'brut', 'sec', 'france', 'les', 'des', 'une',
        'saint', 'sainte', 'vieilles', 'vignes', 'estate', 'bottled', 'famille',
      ])
      const normTrgm = (s: unknown) =>
        String(s ?? '')
          .normalize('NFD')
          .replace(/[\u0300-\u036f]/g, '')
          .toLowerCase()
          .replace(/[^a-z0-9]+/g, ' ')
          .trim()
      const jetonsDistinctifsTrgm = (s: unknown) =>
        normTrgm(s)
          .split(' ')
          .filter((t) => t.length >= 4 && !stopwordsTrgm.has(t) && !/^\d+$/.test(t))
      const couleurCompatible = (indice: string | undefined, typeDb: unknown): boolean => {
        if (!indice) return true
        const c = normTrgm(indice)
        const t = normTrgm(typeDb)
        if (!c || !t) return true
        if ((c === 'white' && t === 'red') || (c === 'red' && t === 'white')) return false
        if ((c === 'white' && t === 'rose') || (c === 'red' && t === 'sparkling')) return false
        return true
      }

      const vinsDb: any[] = []
      const colonnesRestantes: ColonneOcr[] = []
      let deviseDb: string | null = null
      const lookupsTrgm = await Promise.allSettled(
        colonnesPourIa.map(async (col) => {
          const { data, error } = await supabase.rpc('rechercher_vins_rayon_par_texte', {
            p_requete: col.t,
            p_limit: 3,
          })
          if (error || !Array.isArray(data) || data.length === 0) return { col, hit: null }
          const top = data[0]
          const scoreTop = Number(top?.score_similarite ?? 0)
          const scoreSecond = data[1] ? Number(data[1]?.score_similarite ?? 0) : 0
          const margeOk = !data[1] || (scoreTop - scoreSecond) >= 0.08
          const jetonsOcr = new Set(jetonsDistinctifsTrgm(col.t))
          const jetonsCand = jetonsDistinctifsTrgm(`${top?.producteur ?? ''} ${top?.nom ?? ''}`)
          const aJetonCommun = jetonsCand.some((t) => jetonsOcr.has(t))
          const couleurOk = couleurCompatible(col.col, top?.type_vin)
          if (scoreTop >= 0.58 && margeOk && aJetonCommun && couleurOk) {
            return { col, hit: top, source: 'db_trgm' as const }
          }
          // AR V15 : Fusion hybride `pg_trgm` (0,42..0,58) + `pgvector` HNSW (score_visuel >= 0,89).
          if (col.v) {
            const jetonsOcrSet = jetonsOcr
            const candidatsTexte = data.filter((cand: any) => {
              const s = Number(cand?.score_similarite ?? 0)
              if (s < 0.42) return false
              if (!couleurCompatible(col.col, cand?.type_vin)) return false
              const jc = jetonsDistinctifsTrgm(`${cand?.producteur ?? ''} ${cand?.nom ?? ''}`)
              return jc.some((t) => jetonsOcrSet.has(t))
            })
            if (candidatsTexte.length > 0) {
              try {
                const { data: vecData, error: vecErr } = await supabase.rpc('rechercher_vins_rayon_par_vecteur', {
                  p_vecteur: col.v,
                  p_limit: 5,
                  p_seuil: 0.86,
                })
                if (!vecErr && Array.isArray(vecData) && vecData.length > 0) {
                  const vecParCle = new Map<string, number>()
                  for (const vh of vecData) {
                    const cle = String(vh?.cle_vin ?? '')
                    const sv = Number(vh?.score_visuel ?? 0)
                    if (cle && sv >= 0.89) vecParCle.set(cle, sv)
                  }
                  const matchHybride = candidatsTexte.find((cand: any) =>
                    vecParCle.has(String(cand?.cle_vin ?? '')),
                  )
                  if (matchHybride) {
                    return { col, hit: matchHybride, source: 'db_hybrid' as const }
                  }
                }
              } catch (_) {
                // Repli silencieux vers Gemini si la recherche vectorielle échoue.
              }
            }
          }
          return { col, hit: null, source: null }
        }),
      )
      for (const r of lookupsTrgm) {
        if (r.status !== 'fulfilled') continue
        const { col, hit, source } = r.value
        if (!hit) {
          colonnesRestantes.push(col)
          continue
        }
        const dev = typeof hit.devise === 'string' && /^[A-Z]{3}$/.test(hit.devise.trim())
          ? hit.devise.trim()
          : null
        if (!deviseDb && dev) deviseDb = dev
        const mRaw = hit.metriques && typeof hit.metriques === 'object' ? hit.metriques : {}
        const typeVin = String(hit.type_vin ?? 'red').toLowerCase()
        const blancOuBulles = typeVin === 'white' || typeVin === 'sparkling'
        vinsDb.push({
          id: crypto.randomUUID(),
          name: String(hit.nom ?? '').trim(),
          producer: String(hit.producteur ?? '').trim(),
          vintage: col.y ?? (Number.isInteger(hit.millesime) ? hit.millesime : null),
          wine_type: typeVin,
          appellation: hit.appellation ?? null,
          region: hit.region ?? null,
          country: hit.pays ?? null,
          grapes: Array.isArray(hit.cepages) ? hit.cepages : [],
          bottle_price: col.p ?? (typeof hit.prix_median === 'number' ? hit.prix_median : null),
          bottle_ml: 750,
          glass_prices: [],
          metrics: {
            tannins: blancOuBulles ? 0 : (Number(mRaw.tannins) || 5),
            acidity: Number(mRaw.acidity) || 5,
            body: Number(mRaw.body) || 5,
            fruit: Number(mRaw.fruit) || 5,
            oak: Number(mRaw.oak) || 3,
            minerality: Number(mRaw.minerality) || 5,
            butteriness: Number(mRaw.butteriness) || 0,
            sweetness: Number(mRaw.sweetness) || 1,
          },
          tags: [],
          sommelier_comment: '',
          food_pairings: [],
          is_gem: false,
          gem_reason: null,
          is_deal: false,
          deal_reason: null,
          estimated_retail_price: null,
          ...(hit.est_mdd === true ? { is_private_label: true } : {}),
          cle_vin: hit.cle_vin,
          ...(typeof hit.prix_median === 'number' ? { prix_constate_median: hit.prix_median } : {}),
          ...(typeof hit.prix_min === 'number' ? { prix_constate_min: hit.prix_min } : {}),
          ...(typeof hit.nb_observations === 'number' ? { nb_observations_comm: hit.nb_observations } : {}),
          source: source ?? 'db_trgm',
          box_2d: [col.bb[0], col.bb[1], col.bb[2], col.bb[3]],
          photo_index: 0,
        })
      }

      // 0 appel Gemini, 0 € si toutes les colonnes ont été identifiées avec certitude par `pg_trgm` / `pgvector` !
      if (colonnesRestantes.length === 0 && vinsDb.length > 0) {
        return reponse({
          currency: deviseDb,
          wines: vinsDb,
          unresolved_indices: [],
          modele: 'pg_trgm_vector',
          duree_ms: Date.now() - debutOcr,
          couts: [],
        })
      }

      const quotaAtteint = personne ? await compterAuQuota(supabase, 'scan_rayon_ar') : null
      if (quotaAtteint) return quotaAtteint

      const apiKey = Deno.env.get('GEMINI_API_KEY')
      if (!apiKey) return reponse({ error: 'erreur_serveur' }, 503)

      const rOcr = config.modeles_ia?.scan_rayon_ar
      const reglageOcr: Reglage = rOcr && typeof rOcr.modele === 'string'
        ? { modele: rOcr.modele, reflexion: typeof rOcr.reflexion === 'string' ? rOcr.reflexion : 'minimal' }
        : { modele: 'flash-lite', reflexion: 'minimal' }
      const langueOcr = langueDe(languageCode)
      const ciblesIa = colonnesRestantes.length > 0 ? colonnesRestantes : colonnesPourIa
      const colsCompact = JSON.stringify(
        ciblesIa.map((c) => ({
          i: c.i,
          t: c.t,
          ...(c.y !== undefined ? { y: c.y } : {}),
          ...(c.p !== undefined ? { p: c.p } : {}),
          ...(c.col ? { col: c.col } : {}),
        })),
      )
      const appel = await appelerGemini(apiKey, reglageOcr, (niveau) => ({
        contents: [{ role: 'user', parts: [{ text: consigneRayonArOcr(colsCompact) }] }],
        generationConfig: {
          responseMimeType: 'application/json',
          temperature: 0.1,
          maxOutputTokens: 1600,
          ...(niveau ? { thinkingConfig: { thinkingLevel: niveau } } : {}),
        },
      }), 12_000, (data) => {
        try { lireJson(texteDeLaReponse(data)); return true } catch { return false }
      })

      const resultat = lireJson(texteDeLaReponse(appel.data) || '{}')
      const rawVins = Array.isArray(resultat?.v) ? resultat.v : []
      const deviseOcr = (typeof resultat?.c === 'string' && /^[A-Z]{3}$/.test(resultat.c.trim())
        ? resultat.c.trim()
        : null) ?? deviseDb
      const deplie = deplier({ c: deviseOcr, v: rawVins }, langueOcr, [])
      const vinsAvecBoite = (Array.isArray(deplie.wines) ? deplie.wines : []).map((w: any, k: number) => {
        const srcIdx = Number(rawVins[k]?.i)
        const col = Number.isInteger(srcIdx) ? parIdx.get(srcIdx) : undefined
        if (!col) return null
        return {
          ...w,
          vintage: w.vintage ?? col.y ?? null,
          bottle_price: w.bottle_price ?? col.p ?? null,
          box_2d: [col.bb[0], col.bb[1], col.bb[2], col.bb[3]],
          photo_index: 0,
        }
      }).filter((w: any) => w !== null)
      const vinsEnrichis = await enrichirEtMemoriserRayon(vinsAvecBoite, deviseOcr)
      const unresolved = (Array.isArray(resultat?.un) ? resultat.un : [])
        .map((x: unknown) => Number(x))
        .filter((n: number) => Number.isInteger(n) && parIdx.has(n))
        .slice(0, 6)

      return reponse({
        currency: deviseOcr,
        wines: [...vinsDb, ...vinsEnrichis],
        unresolved_indices: Array.from(new Set(unresolved)),
        modele: appel.modele,
        duree_ms: Date.now() - debutOcr,
        couts: [{
          fonction: 'rayon_ar_ocr',
          modele: appel.modele,
          usageMetadata: appel.data.usageMetadata ?? null,
        }],
      })
    }

    const { parts: imageParts, refus: imageRefusee } = imagesPourGemini(
      Array.isArray(imagesBase64) && imagesBase64.length > 0 ? imagesBase64 : [imageBase64], 6)
    if (imageRefusee) return imageRefusee
    if (imageParts.length === 0) return reponse({ error: 'Aucune image valide fournie' }, 400)
    const fonctionQuota = mode === 'rayon_ar' ? 'scan_rayon_ar' : 'scan_carte'
    const quotaAtteint = personne ? await compterAuQuota(supabase, fonctionQuota) : null
    if (quotaAtteint) return quotaAtteint

    const apiKey = Deno.env.get('GEMINI_API_KEY')
    if (!apiKey) return reponse({ error: 'erreur_serveur' }, 503)

    // V1/V2 `rayon` utilise `scan_rayon` depuis `app_config.modeles_ia` (repli `flash` / `low` pour une lecture
    // précise des étiquettes, couleurs et prix). V3/V5 `rayon_ar` (latence critique en magasin)
    // utilise `scan_rayon_ar` (par défaut `flash-lite` / `minimal` : 1re bulle en ~1,2–2 s, zéro 400).
    const estRayon = mode === 'rayon' || mode === 'rayon_ar'
    const r = mode === 'rayon_ar'
      ? config.modeles_ia?.scan_rayon_ar
      : (mode === 'rayon' ? config.modeles_ia?.scan_rayon : config.modeles_ia?.scan_carte)
    const defautModele = mode === 'rayon_ar'
      ? 'flash-lite'
      : REGLAGE_PAR_DEFAUT.modele
    const reflexionParDefaut = mode === 'rayon_ar'
      ? 'minimal'
      : (mode === 'rayon' ? 'low' : REGLAGE_PAR_DEFAUT.reflexion)
    const reflexionChoisie = typeof r?.reflexion === 'string' ? r.reflexion : reflexionParDefaut
    const reglage: Reglage = r && typeof r.modele === 'string'
      ? { modele: r.modele, reflexion: reflexionChoisie }
      : { modele: defautModele, reflexion: reflexionParDefaut }

    const langue = langueDe(languageCode)

    // Mode « rayon » (V1/V2 : jusqu'à 6 bandes en parallèle, SSE bande par bande) et « rayon_ar » (V3/V5 : SSE bouteille par bouteille).
    if (estRayon) {
      const bandes = bandesDe(body.bandes, imageParts.length)
      const promptRayon = mode === 'rayon_ar' ? consigneRayonAr() : consigneRayon(langue)
      const maxTokens = mode === 'rayon_ar' ? 2400 : 8192
      const fonctionCout = mode === 'rayon_ar' ? 'rayon_ar_vision' : 'rayon_scan_vision'
      const veutStream = mode === 'rayon' && body.stream === true
      const veutStreamAr = mode === 'rayon_ar' && body.stream === true

      const lireUneBande = async (part: any, idx: number) => {
        const appel = await appelerGemini(apiKey, reglage, (niveau) => ({
          contents: [{ role: 'user', parts: [part, { text: promptRayon }] }],
          generationConfig: {
            responseMimeType: 'application/json',
            temperature: 0.1,
            maxOutputTokens: maxTokens,
            ...(niveau ? { thinkingConfig: { thinkingLevel: niveau } } : {}),
          },
        }), DELAI_PAR_MODELE_MS, (data) => {
          try { lireJson(texteDeLaReponse(data)); return true } catch { return false }
        })
        const resultat = lireJson(texteDeLaReponse(appel.data) || '{}')
        const deplie = deplier(resultat, langue, [], bandes[idx])
        const deviseBande = typeof deplie.currency === 'string' && deplie.currency.trim() ? deplie.currency : null
        const vinsEnrichis = await enrichirEtMemoriserRayon(Array.isArray(deplie.wines) ? deplie.wines : [], deviseBande)
        return {
          idx,
          deplie: { ...deplie, wines: vinsEnrichis },
          modele: appel.modele,
          reflexion: appel.reflexion,
          usage: appel.data.usageMetadata ?? null,
        }
      }

      // Streaming SSE temps réel bouteille par bouteille pour la Loupe AR Live (`streamGenerateContent?alt=sse`) :
      // la 1re bouteille s'affiche dès ~1,0–1,6 s au lieu d'attendre toute la zone.
      if (veutStreamAr) {
        const enc = new TextEncoder()
        const stream = new ReadableStream({
          async start(controller) {
            // Padding initial 2 Ko pour forcer Cloudflare/Envoy à vider le tampon SSE dès le 1er paquet.
            try { controller.enqueue(enc.encode(`:${' '.repeat(2048)}\n\n`)) } catch (_) {}
            const envoyer = (obj: unknown) => {
              try { controller.enqueue(enc.encode(`data: ${JSON.stringify(obj)}\n\n`)) } catch (_) {}
            }
            const part = imageParts[0]
            const bande0 = bandes[0]
            const famille = estUneFamille(reglage.modele)
            const candidats = famille ? await modelesDeRelais(apiKey, reglage.modele, new Set()) : [reglage.modele]
            let modeleChoisi = candidats[0] ?? reglage.modele
            let reflexionUtilisee: string | null = reglage.reflexion
            let usageFinal: any = null
            let deviseDetectee: string | null = null
            const vinsEmis: any[] = []
            let texteComplet = ''
            let streameOk = false

            const debutStream = Date.now()
            let premierVinMs: number | null = null
            const demandeCle = `${modeleChoisi}|${reglage.reflexion ?? 'aucun'}`
            if (niveauxRetenus.has(demandeCle)) {
              reflexionUtilisee = niveauxRetenus.get(demandeCle)!
            }

            // Extracteur incrémental des objets `{...}` dans `"v":[ ... ]` au fil des tokens Gemini.
            let dansTableauV = false
            let profondeurObjet = 0
            let dansChaine = false
            let echappe = false
            let debutObjet = -1
            let curseurScan = 0

            const traiterObjetsComplets = () => {
              if (!deviseDetectee) {
                const mc = /"c"\s*:\s*"([A-Z]{3})"/.exec(texteComplet)
                if (mc) deviseDetectee = mc[1]
              }
              if (!dansTableauV) {
                const mv = /"v"\s*:\s*\[/.exec(texteComplet)
                if (!mv) return
                dansTableauV = true
                curseurScan = mv.index + mv[0].length
              }
              for (let i = curseurScan; i < texteComplet.length; i++) {
                const ch = texteComplet[i]
                if (dansChaine) {
                  if (echappe) {
                    echappe = false
                  } else if (ch === '\\') {
                    echappe = true
                  } else if (ch === '"') {
                    dansChaine = false
                  }
                  continue
                }
                if (ch === '"') {
                  dansChaine = true
                  continue
                }
                if (ch === '{') {
                  if (profondeurObjet === 0) debutObjet = i
                  profondeurObjet++
                } else if (ch === '}') {
                  profondeurObjet--
                  if (profondeurObjet === 0 && debutObjet !== -1) {
                    const brutObj = texteComplet.slice(debutObjet, i + 1)
                    debutObjet = -1
                    try {
                      const wObj = JSON.parse(brutObj)
                      const deplieUn = deplier({ c: deviseDetectee, v: [wObj] }, langue, [], bande0)
                      const vin = Array.isArray(deplieUn.wines) ? deplieUn.wines[0] : null
                      if (vin) {
                        const vinAvecCle = { ...vin, cle_vin: cleVinRayon(vin) }
                        if (premierVinMs === null) premierVinMs = Date.now() - debutStream
                        vinsEmis.push(vinAvecCle)
                        envoyer({ type: 'vin', wine: vinAvecCle, currency: deviseDetectee })
                      }
                    } catch (_) {}
                  }
                } else if (ch === ']' && profondeurObjet === 0) {
                  curseurScan = i + 1
                  return
                }
              }
              curseurScan = texteComplet.length
            }

            const essayerStream = async (modele: string, niveau: string | null) => {
              const res = await fetch(`${GEMINI_BASE}/v1beta/models/${modele}:streamGenerateContent?alt=sse`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
                body: JSON.stringify({
                  contents: [{ role: 'user', parts: [part, { text: promptRayon }] }],
                  generationConfig: {
                    responseMimeType: 'application/json',
                    temperature: 0.1,
                    maxOutputTokens: maxTokens,
                    ...(niveau ? { thinkingConfig: { thinkingLevel: niveau } } : {}),
                  },
                }),
                signal: AbortSignal.timeout(DELAI_PAR_MODELE_MS),
              })
              if (!res.ok || !res.body) {
                const txt = await res.text().catch(() => '')
                return { ok: false, status: res.status, texte: txt }
              }
              const reader = res.body.getReader()
              const dec = new TextDecoder()
              let buf = ''
              while (true) {
                const { done, value } = await reader.read()
                if (done) break
                buf += dec.decode(value, { stream: true })
                const lignes = buf.split('\n')
                buf = lignes.pop() ?? ''
                for (const ligne of lignes) {
                  const trim = ligne.trim()
                  if (!trim.startsWith('data:')) continue
                  const charge = trim.slice(5).trim()
                  if (!charge || charge === '[DONE]') continue
                  try {
                    const chunk = JSON.parse(charge)
                    if (typeof chunk.modelVersion === 'string' && chunk.modelVersion) {
                      modeleChoisi = chunk.modelVersion.replace(/^models\//, '')
                    }
                    if (chunk.usageMetadata) usageFinal = chunk.usageMetadata
                    const partsChunk = chunk?.candidates?.[0]?.content?.parts ?? []
                    for (const p of partsChunk) {
                      if (!p?.thought && typeof p?.text === 'string') {
                        texteComplet += p.text
                      }
                    }
                    traiterObjetsComplets()
                  } catch (_) {}
                }
              }
              return { ok: true, status: 200, texte: '' }
            }

            let premierStatus = 0
            let premierEchec = false
            try {
              const r1 = await essayerStream(modeleChoisi, reflexionUtilisee)
              if (r1.ok) {
                streameOk = true
                niveauxRetenus.set(demandeCle, reflexionUtilisee)
              } else if (r1.status === 400 && reflexionUtilisee !== null && /thinking/i.test(r1.texte)) {
                reflexionUtilisee = niveauAuDessus(reflexionUtilisee) ?? null
                const r2 = await essayerStream(modeleChoisi, reflexionUtilisee)
                streameOk = r2.ok
                if (r2.ok) niveauxRetenus.set(demandeCle, reflexionUtilisee)
              } else {
                premierStatus = r1.status
                premierEchec = true
                if (r1.status === 404) modelesIntrouvables.set(modeleChoisi, Date.now())
              }
            } catch (_) {
              premierEchec = true
              streameOk = false
            }

            if (!streameOk && premierEchec && vinsEmis.length === 0 && (premierStatus === 0 || premierStatus === 404 || premierStatus === 429 || premierStatus === 503)) {
              try {
                const relais = await modelesDeRelais(apiKey, reglage.modele, new Set([modeleChoisi]))
                const modeleRelais = relais[0]
                if (modeleRelais && !estIntrouvable(modeleRelais)) {
                  modeleChoisi = modeleRelais
                  texteComplet = ''
                  deviseDetectee = null
                  dansTableauV = false
                  profondeurObjet = 0
                  dansChaine = false
                  echappe = false
                  debutObjet = -1
                  curseurScan = 0
                  const cleRelais = `${modeleRelais}|${reglage.reflexion ?? 'aucun'}`
                  reflexionUtilisee = niveauxRetenus.has(cleRelais) ? niveauxRetenus.get(cleRelais)! : reglage.reflexion
                  const rRelais = await essayerStream(modeleRelais, reflexionUtilisee)
                  if (rRelais.ok) {
                    streameOk = true
                    niveauxRetenus.set(cleRelais, reflexionUtilisee)
                  } else if (rRelais.status === 404) {
                    modelesIntrouvables.set(modeleRelais, Date.now())
                  }
                }
              } catch (_) {
                streameOk = false
              }
            }

            let unreadableBoxes: any[] = []
            if (streameOk && texteComplet.trim()) {
              try {
                const complet = lireJson(texteComplet)
                const deplieComplet = deplier(complet, langue, [], bande0)
                if (!deviseDetectee && deplieComplet.currency) deviseDetectee = deplieComplet.currency
                if (Array.isArray(deplieComplet.unreadable_boxes)) {
                  unreadableBoxes = deplieComplet.unreadable_boxes
                }
                if (vinsEmis.length === 0 && Array.isArray(deplieComplet.wines)) {
                  for (const w of deplieComplet.wines) {
                    const wCle = { ...w, cle_vin: cleVinRayon(w) }
                    vinsEmis.push(wCle)
                    envoyer({ type: 'vin', wine: wCle, currency: deviseDetectee })
                  }
                }
                // Enrichit/mémorise en mémoire collective en fin de trame sans bloquer la 1re bouteille,
                // puis diffuse les prix constatés collectifs au client AR avant `fin`.
                if (vinsEmis.length > 0) {
                  const enrichis = await enrichirEtMemoriserRayon(vinsEmis, deviseDetectee).catch(() => vinsEmis)
                  const majComm = enrichis
                    .filter((w: any) => typeof w?.cle_vin === 'string' && typeof w?.prix_constate_median === 'number')
                    .map((w: any) => ({
                      cle_vin: w.cle_vin,
                      prix_constate_median: w.prix_constate_median,
                      prix_constate_min: w.prix_constate_min ?? w.prix_constate_median,
                      nb_observations_comm: w.nb_observations_comm ?? 1,
                    }))
                  if (majComm.length > 0) {
                    envoyer({ type: 'enrichissement', items: majComm })
                  }
                }
              } catch (_) {}
            } else {
              // Repli propre vers l'appel complet multi-relais si le stream n'a pas abouti.
              try {
                const res = await lireUneBande(part, 0)
                modeleChoisi = res.modele
                reflexionUtilisee = res.reflexion
                usageFinal = res.usage
                deviseDetectee = res.deplie.currency ?? null
                unreadableBoxes = Array.isArray(res.deplie.unreadable_boxes) ? res.deplie.unreadable_boxes : []
                for (const w of (Array.isArray(res.deplie.wines) ? res.deplie.wines : [])) {
                  const wCle = { ...w, cle_vin: cleVinRayon(w) }
                  vinsEmis.push(wCle)
                  envoyer({ type: 'vin', wine: wCle, currency: deviseDetectee })
                }
              } catch (err) {
                envoyer({ type: 'erreur', error: err instanceof Error ? err.message : 'rayon_illisible' })
                controller.close()
                return
              }
            }

            let coutsFinaux: any[] = [{
              fonction: fonctionCout,
              modele: modeleChoisi,
              usageMetadata: usageFinal,
              recherche: false,
              reflexion: reflexionUtilisee,
            }]
            if (personne?.id) {
              try {
                const serveur = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '')
                if (await coutsParLeServeur(serveur)) {
                  const u = usageFinal ?? {}
                  const { data, error } = await serveur.rpc('noter_couts_ia', {
                    p_user: personne.id,
                    p_client: clientDe(req),
                    p_couts: [{
                      fonction: fonctionCout,
                      modele: String(modeleChoisi).slice(0, 80),
                      entree: jetonsEntiers(u.promptTokenCount),
                      sortie: jetonsEntiers(u.candidatesTokenCount) + jetonsEntiers(u.thoughtsTokenCount),
                      recherche: false,
                      requetes: 0,
                    }],
                  })
                  if (!error && Array.isArray(data) && data.length === 1) {
                    coutsFinaux = [{ ...coutsFinaux[0], id: data[0] }]
                  }
                }
              } catch (_) {}
            }

            envoyer({
              type: 'fin',
              currency: deviseDetectee,
              unreadable_boxes: unreadableBoxes,
              mode,
              modele: modeleChoisi,
              reflexion: reflexionUtilisee,
              ttfb_ms: premierVinMs,
              duree_serveur_ms: Date.now() - debutStream,
              couts: coutsFinaux,
            })
            controller.close()
          },
        })
        return new Response(stream, {
          status: 200,
          headers: {
            ...corsHeaders,
            'Content-Type': 'text/event-stream; charset=utf-8',
            'Cache-Control': 'no-cache, no-transform',
            'X-Accel-Buffering': 'no',
            'Connection': 'keep-alive',
          },
        })
      }

      if (veutStream) {
        const enc = new TextEncoder()
        const stream = new ReadableStream({
          async start(controller) {
            try { controller.enqueue(enc.encode(`:${' '.repeat(2048)}\n\n`)) } catch (_) {}
            const envoyer = (obj: unknown) => {
              try { controller.enqueue(enc.encode(`data: ${JSON.stringify(obj)}\n\n`)) } catch (_) {}
            }
            const reussis: any[] = []
            await Promise.allSettled(imageParts.map(async (part, idx) => {
              try {
                const res = await lireUneBande(part, idx)
                reussis.push(res)
                envoyer({
                  type: 'bande',
                  index: idx,
                  bandes_lues: reussis.length,
                  bandes_totales: imageParts.length,
                  restaurant_name: res.deplie.restaurant_name ?? null,
                  currency: res.deplie.currency ?? null,
                  wines: res.deplie.wines,
                  modele: res.modele,
                })
              } catch (err) {
                envoyer({ type: 'erreur_bande', index: idx, message: err instanceof Error ? err.message : 'bande_illisible' })
              }
            }))

            if (reussis.length === 0) {
              envoyer({ type: 'erreur', error: 'lecture_illisible' })
              controller.close()
              return
            }

            const couts = reussis.map((x) => ({
              fonction: fonctionCout,
              modele: x.modele,
              usageMetadata: x.usage,
              recherche: false,
              reflexion: x.reflexion,
            }))
            let coutsFinaux = couts
            // Enregistre les coûts serveur même en mode SSE (non JSON) et attache `id` pour éviter tout doublon client.
            if (personne?.id) {
              try {
                const serveur = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '')
                if (await coutsParLeServeur(serveur)) {
                  const lignes = couts.map((c: any) => {
                    const u = c?.usageMetadata ?? {}
                    return {
                      fonction: String(c?.fonction ?? 'ia').slice(0, 60),
                      modele: String(c?.modele ?? 'inconnu').slice(0, 80),
                      entree: jetonsEntiers(u.promptTokenCount),
                      sortie: jetonsEntiers(u.candidatesTokenCount) + jetonsEntiers(u.thoughtsTokenCount),
                      recherche: false,
                      requetes: 0,
                    }
                  })
                  const { data, error } = await serveur.rpc('noter_couts_ia', { p_user: personne.id, p_client: clientDe(req), p_couts: lignes })
                  if (!error && Array.isArray(data) && data.length === couts.length) {
                    coutsFinaux = couts.map((c: any, i: number) => ({ ...c, id: data[i] }))
                  }
                }
              } catch (_) {}
            }
            envoyer({
              type: 'fin',
              bandes_lues: reussis.length,
              bandes_totales: imageParts.length,
              mode,
              modele: reussis[0].modele,
              couts: coutsFinaux,
            })
            controller.close()
          },
        })
        return new Response(stream, {
          status: 200,
          headers: {
            ...corsHeaders,
            'Content-Type': 'text/event-stream; charset=utf-8',
            'Cache-Control': 'no-cache, no-transform',
            'X-Accel-Buffering': 'no',
            'Connection': 'keep-alive',
          },
        })
      }

      const appels = await Promise.allSettled(imageParts.map((part, idx) => lireUneBande(part, idx)))
      const reussis = appels
        .filter((a): a is PromiseFulfilledResult<any> => a.status === 'fulfilled')
        .map((a) => a.value)
      if (reussis.length === 0) {
        const premiere = appels.find((a): a is PromiseRejectedResult => a.status === 'rejected')
        throw new ErreurDeLecture(premiere?.reason instanceof Error ? premiere.reason.message : 'rayon_illisible')
      }
      const vins = reussis.flatMap((x) => Array.isArray(x.deplie.wines) ? x.deplie.wines : [])
      const masques = reussis.flatMap((x) => Array.isArray(x.deplie.unreadable_boxes) ? x.deplie.unreadable_boxes : [])
      const nomMagasin = reussis.map((x) => x.deplie.restaurant_name).find((s) => typeof s === 'string' && s.trim()) ?? null
      const devise = reussis.map((x) => x.deplie.currency).find((s) => typeof s === 'string' && s.trim()) ?? null
      const couts = reussis.map((x) => ({
        fonction: fonctionCout,
        modele: x.modele,
        usageMetadata: x.usage,
        recherche: false,
        reflexion: x.reflexion,
      }))
      return reponse({
        restaurant_name: nomMagasin,
        lieu_reconnu: null,
        currency: devise,
        wines: vins,
        unreadable_boxes: masques,
        bandes_lues: reussis.length,
        bandes_totales: imageParts.length,
        mode,
        modele: reussis[0].modele,
        usageMetadata: reussis[0].usage,
        couts,
      })
    }

    const contents = [{ role: 'user', parts: [...imageParts, { text: consigne(langue, mode, lieux) }] }]
    const appel = await appelerGemini(apiKey, reglage, (niveau) => ({
      contents,
      generationConfig: {
        responseMimeType: 'application/json',
        ...(niveau ? { thinkingConfig: { thinkingLevel: niveau } } : {}),
      },
    }), DELAI_PAR_MODELE_MS, (data) => {
      // Un JSON malformé (05/10, 16h30) passe au modèle suivant au lieu d'échouer.
      try { lireJson(texteDeLaReponse(data)); return true } catch { return false }
    }).catch((e) => { throw new ErreurDeLecture(e instanceof Error ? e.message : String(e)) })
    const resultat = lireJson(texteDeLaReponse(appel.data) || '{}')
    const { modele, reflexion } = appel
    const usage = appel.data.usageMetadata ?? null

    // `modele`, `usageMetadata` et `couts` : le client journalise quel modèle a lu la carte et
    // comptabilise le coût réel de l'appel.
    return reponse({
      ...deplier(resultat, langue, lieux),
      mode,
      modele,
      usageMetadata: usage,
      couts: [{ fonction: 'menu_scan_vision', modele, usageMetadata: usage, recherche: false, reflexion }],
    })
  } catch (error: any) {
    console.error('Scan menu error:', error)
    // Une cause nommée, que l'app traduit en message clair (05/10).
    const lecture = error instanceof ErreurDeLecture
    return reponse({ error: lecture ? 'lecture_illisible' : 'erreur_serveur' }, lecture ? 502 : 500)
  }
}))

class ErreurDeLecture extends Error {}
