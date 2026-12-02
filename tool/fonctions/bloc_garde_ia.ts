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
