// Lot C (13/12) : lecteur serveur vérifié de pages officielles de domaines viticoles.
// Tourne uniquement en tâche de fond (`EdgeRuntime.waitUntil`) après envoi de la réponse de scan-label.
// Garanties :
//  1. Protection SSRF stricte : HTTPS uniquement, hôte public avec point, rejet IP/localhost/privé/identifiants,
//     et redirections suivies à la main (max 2 sauts) avec re-vérification de chaque destination.
//  2. Respect strict de `robots.txt` (RFC 9309, jokers * et $).
//  3. Vérification d'identité : la page d'accueil doit nommer le producteur, sinon oubliée.
//  4. Faits strictement textuels : cépages (avec % éventuel) et élevage présents dans le texte lu,
//     accompagnés de l'URL canonique officielle. Zéro Google Search : partageable en catalogue commun.

const USER_AGENT = 'ChatmelierBot/1.0 (+https://chatmelier.fr; wine technical sheet verification)'
const TIMEOUT_PAGE_MS = 5_500
const BUDGET_TOTAL_MS = 12_000
const MAX_OCTETS = 250_000
const MAX_REDIRECTIONS = 2

export interface FicheDomaineVerifiee {
  url: string
  verifiee_le: string
  cepages: { name: string; pct: number | null }[]
  elevage: { type: string; mois: number | null } | null
  garde_extrait: string | null
  garde_ans: [number, number] | null
}

const CEPAGES_CONNUS: [string, RegExp][] = [
  ['Cabernet Sauvignon', /\bcabernet[\s-]+sauvignon\b/i],
  ['Cabernet Franc', /\bcabernet[\s-]+franc\b/i],
  ['Merlot', /\bmerlot\b/i],
  ['Petit Verdot', /\bpetit[\s-]+verdot\b/i],
  ['Malbec', /\bmalbec\b/i],
  ['Carménère', /\bcarm[eé]n[eè]re\b/i],
  ['Pinot Noir', /\bpinot[\s-]+noir\b/i],
  ['Pinot Gris', /\bpinot[\s-]+gris\b/i],
  ['Pinot Blanc', /\bpinot[\s-]+blanc\b/i],
  ['Pinot Meunier', /\b(pinot[\s-]+)?meunier\b/i],
  ['Chardonnay', /\bchardonnay\b/i],
  ['Sauvignon Blanc', /(?<!cabernet[\s-]+)\bsauvignon(\s+blanc)?\b/i],
  ['Sémillon', /\bs[eé]millon\b/i],
  ['Muscadelle', /\bmuscadelle\b/i],
  ['Chenin Blanc', /\bchenin(\s+blanc)?\b/i],
  ['Riesling', /\briesling\b/i],
  ['Gewurztraminer', /\bgew[uü]rztraminer\b/i],
  ['Syrah', /\b(syrah|shiraz)\b/i],
  ['Grenache', /\bgrenache(\s+(noir|blanc|gris))?\b/i],
  ['Mourvèdre', /\b(mourv[eè]dre|monastrell|mataro)\b/i],
  ['Cinsault', /\bcinsaul?t\b/i],
  ['Carignan', /\bcarignan\b/i],
  ['Counoise', /\bcounoise\b/i],
  ['Clairette', /\bclairette\b/i],
  ['Bourboulenc', /\bbourboulenc\b/i],
  ['Roussanne', /\broussanne\b/i],
  ['Marsanne', /\bmarsanne\b/i],
  ['Viognier', /\bviognier\b/i],
  ['Gamay', /\bgamay\b/i],
  ['Nebbiolo', /\bnebbiolo\b/i],
  ['Sangiovese', /\bsangiovese\b/i],
  ['Barbera', /\bbarbera\b/i],
  ['Corvina', /\bcorvina\b/i],
  ['Rondinella', /\brondinella\b/i],
  ['Tempranillo', /\b(tempranillo|tinto\s+fino|tinta\s+del\s+pa[ií]s|ull\s+de\s+llebre)\b/i],
  ['Garnacha', /\bgarnacha\b/i],
  ['Graciano', /\bgraciano\b/i],
  ['Mazuelo', /\bmazuelo\b/i],
  ['Viura', /\b(viura|macabeo)\b/i],
  ['Touriga Nacional', /\btouriga\s+nacional\b/i],
  ['Touriga Franca', /\btouriga\s+franca\b/i],
  ['Tinta Roriz', /\btinta\s+roriz\b/i],
  ['Zinfandel', /\bzinfandel\b/i],
  ['Petite Sirah', /\bpetite\s+sirah\b/i],
  ['Grüner Veltliner', /\bgr[uü]ner\s+veltliner\b/i],
  ['Furmint', /\bfurmint\b/i],
]

const ELEVAGES: [string, RegExp][] = [
  ['barrique', /\b(barriques?|f[uû]ts?\s+de\s+ch[eê]ne|pi[eè]ces?\s+de\s+ch[eê]ne|french\s+oak|american\s+oak|oak\s+barrels?|new\s+oak|roble\s+franc[eé]s|roble\s+americano|botti\s+di\s+rovere)\b/i],
  ['foudre', /\b(foudres?|large\s+oak\s+casks?|oak\s+casks?|tonnea[ux]+|grands?\s+f[uû]ts?|botti\s+grandi)\b/i],
  ['amphore', /\b(amphores?|amphorae?|terracotta|terre\s+cuite|qvevri)\b/i],
  ['beton', /\b(cuves?\s+b[eé]ton|concrete\s+(vats?|tanks?|eggs?)|cement\s+tanks?)\b/i],
  ['inox', /\b(cuves?\s+inox|stainless[\s-]+steel)\b/i],
]

// N'accepter que des adresses HTTPS publiques d'un vrai nom de domaine (protection SSRF).
export function estUrlPubliqueSure(raw: unknown): URL | null {
  if (typeof raw !== 'string') return null
  const s = raw.trim()
  if (!s || s.length > 300) return null
  let u: URL
  try {
    u = new URL(s)
  } catch {
    return null
  }
  if (u.protocol !== 'https:') return null
  if (u.username || u.password) return null
  if (u.port && u.port !== '443') return null
  const h = u.hostname.toLowerCase().replace(/\.$/, '')
  if (!h || !h.includes('.') || h.includes(':')) return null
  if (h === 'localhost' || h.endsWith('.localhost') || h.endsWith('.local') || h.endsWith('.internal') || h.endsWith('.arpa')) return null
  // Rejeter toute adresse IPv4 littérale (boucle, métadonnées cloud 169.254.169.254, RFC 1918, etc.)
  if (/^\d+(?:\.\d+){1,3}$/.test(h)) return null
  // Éviter les plateformes agrégatrices / réseaux sociaux qui ne sont pas le site du domaine
  const agregateur = /(^|\.)(vivino\.com|wine-searcher\.com|cellartracker\.com|wikipedia\.org|instagram\.com|facebook\.com|youtube\.com|twitter\.com|x\.com|linkedin\.com|google\.[a-z.]+|amazon\.[a-z.]+)$/i
  if (agregateur.test(h)) return null
  return u
}

function normaliser(s: unknown): string {
  return String(s ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim()
}

function nettoyerHtml(html: string): string {
  return html
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, ' ')
    .replace(/<noscript\b[^>]*>[\s\S]*?<\/noscript>/gi, ' ')
    .replace(/<!--[\s\S]*?-->/g, ' ')
    .replace(/<\/(p|div|li|tr|h[1-6]|br|section|article|dd|dt)>/gi, '\n')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&rsquo;|&#8217;|&#39;/gi, "'")
    .replace(/&ldquo;|&rdquo;|&quot;/gi, '"')
    .replace(/&eacute;/gi, 'é')
    .replace(/&egrave;/gi, 'è')
    .replace(/&ecirc;/gi, 'ê')
    .replace(/&agrave;/gi, 'à')
    .replace(/&ocirc;/gi, 'ô')
    .replace(/&uuml;/gi, 'ü')
    .replace(/[ \t]+/g, ' ')
    .replace(/\n\s*\n+/g, '\n')
    .trim()
}

type RegleRobots = { type: 'allow' | 'disallow'; chemin: string }

export function parserRobotsTxt(contenu: string): RegleRobots[] {
  const regles: RegleRobots[] = []
  let actif = false
  for (const ligneBrute of contenu.split(/\r?\n/)) {
    const ligne = ligneBrute.replace(/#.*$/, '').trim()
    if (!ligne) continue
    const idx = ligne.indexOf(':')
    if (idx < 0) continue
    const cle = ligne.slice(0, idx).trim().toLowerCase()
    const val = ligne.slice(idx + 1).trim()
    if (cle === 'user-agent') {
      const ua = val.toLowerCase()
      actif = ua === '*' || ua.includes('chatmelier')
    } else if (actif && (cle === 'disallow' || cle === 'allow')) {
      if (val) regles.push({ type: cle, chemin: val })
    }
  }
  return regles
}

export function cheminAutoriseParRobots(pathnameEtQuery: string, regles: RegleRobots[]): boolean {
  let meilleur: { type: 'allow' | 'disallow'; len: number } | null = null
  for (const r of regles) {
    const motif = r.chemin
    if (!motif) continue
    const ancreFin = motif.endsWith('$')
    const brut = ancreFin ? motif.slice(0, -1) : motif
    const reStr = '^' + brut
      .replace(/[.+?^${}()|[\]\\]/g, '\\$&')
      .replace(/\*/g, '.*') + (ancreFin ? '$' : '')
    let ok = false
    try {
      ok = new RegExp(reStr).test(pathnameEtQuery)
    } catch {
      continue
    }
    if (ok) {
      const len = motif.length
      if (!meilleur || len > meilleur.len || (len === meilleur.len && r.type === 'allow')) {
        meilleur = { type: r.type, len }
      }
    }
  }
  return !meilleur || meilleur.type === 'allow'
}

export function verifierIdentiteDomaine(texte: string, producer: string): boolean {
  const normTexte = normaliser(texte)
  const stop = new Set([
    'chateau', 'domaine', 'maison', 'clos', 'mas', 'tenuta', 'bodegas', 'bodega', 'weingut',
    'estate', 'winery', 'vineyards', 'vineyard', 'vini', 'wines', 'wine', 'les', 'des', 'de',
    'du', 'la', 'le', 'et', 'di', 'del', 'della', 'da', 'y', 'el', 'los',
  ])
  const mots = normaliser(producer).split(' ').filter((m) => m.length >= 3 && !stop.has(m))
  if (mots.length === 0) return false
  return mots.some((m) => normTexte.includes(m))
}

export function extraireFaitsTextuels(texte: string) {
  const cepages: { name: string; pct: number | null }[] = []
  for (const [nom, re] of CEPAGES_CONNUS) {
    const m = re.exec(texte)
    if (!m) continue
    const pctAvant = /(\d{1,3})\s*%[^%]{0,18}$/.exec(texte.slice(Math.max(0, m.index - 20), m.index))
    const pctApres = /^[^%]{0,18}(\d{1,3})\s*%/.exec(texte.slice(m.index + m[0].length, m.index + m[0].length + 22))
    const pctBrut = pctAvant ? Number(pctAvant[1]) : pctApres ? Number(pctApres[1]) : null
    const pct = pctBrut !== null && pctBrut >= 1 && pctBrut <= 100 ? pctBrut : null
    cepages.push({ name: nom, pct })
  }

  let elevage: { type: string; mois: number | null } | null = null
  for (const [type, re] of ELEVAGES) {
    const m = re.exec(texte)
    if (!m) continue
    const fen = texte.slice(Math.max(0, m.index - 70), Math.min(texte.length, m.index + m[0].length + 70))
    const moisM = /\b(\d{1,2})\s*(?:[àa–-]\s*(\d{1,2})\s*)?(?:mois|months?|meses|mesi)\b/i.exec(fen)
    const mois = moisM
      ? (moisM[2] ? Math.round((Number(moisM[1]) + Number(moisM[2])) / 2) : Number(moisM[1]))
      : null
    elevage = { type, mois: mois !== null && mois >= 1 && mois <= 120 ? mois : null }
    break
  }

  const gardeRe = /([^\n.]{0,80}\b(?:potentiel\s+de\s+garde|garde\s*:?|aging\s+potential|ageing\s+potential|cellaring|drink(?:ing)?\s+(?:window|from|between)|peut\s+se\s+garder|can\s+be\s+cellared|will\s+age\s+for|apog[eé]e)[^\n.]{0,100})/i
  const gm = gardeRe.exec(texte)
  const gardeExtrait = gm ? gm[1].replace(/\s+/g, ' ').trim().slice(0, 180) : null
  let gardeAns: [number, number] | null = null
  if (gardeExtrait) {
    const ansM = /\b(\d{1,2})\s*(?:[àa–-]\s*(\d{1,2})\s*)?(?:ans?|years?|a[nñ]os|anni)\b/i.exec(gardeExtrait)
    if (ansM) {
      const a = Number(ansM[1])
      const b = ansM[2] ? Number(ansM[2]) : a
      if (a >= 1 && b >= a && b <= 80) gardeAns = [a, b]
    }
  }

  return { cepages, elevage, gardeExtrait, gardeAns }
}

function extraireLiensInternes(html: string, baseUrl: string, motsCibles: string[]): string[] {
  const base = new URL(baseUrl)
  const liens = new Map<string, number>()
  const re = /<a\b[^>]*href=["']([^"'#]+)["'][^>]*>([\s\S]*?)<\/a>/gi
  let m: RegExpExecArray | null
  while ((m = re.exec(html)) !== null) {
    const href = m[1].trim()
    if (!href || href.startsWith('mailto:') || href.startsWith('tel:') || href.startsWith('javascript:')) continue
    let u: URL
    try {
      u = new URL(href, base)
    } catch {
      continue
    }
    if (u.protocol !== 'https:' || u.hostname !== base.hostname) continue
    if (/\.(jpg|jpeg|png|webp|svg|gif|mp4|css|js|ico|woff2?|pdf)$/i.test(u.pathname)) continue
    const texteLien = nettoyerHtml(m[2]).slice(0, 120)
    const cible = normaliser(`${u.pathname} ${texteLien}`)
    let score = 0
    for (const mot of motsCibles) {
      if (mot.length >= 3 && cible.includes(mot)) score += 5
    }
    if (/\b(vins?|wines?|cuvees?|nos vins|our wines|range|gamme|collection|vini|vinos|fiche|technical|portfolio|les vins)\b/.test(cible)) {
      score += 2
    }
    if (score > 0 && u.href !== base.href) {
      const prev = liens.get(u.href) ?? -1
      if (score > prev) liens.set(u.href, score)
    }
  }
  return [...liens.entries()].sort((a, b) => b[1] - a[1]).map(([url]) => url)
}

async function fetchSur(
  url: URL,
  fetchImpl: typeof fetch,
  echeanceMs: number,
): Promise<{ res: Response; urlFinale: URL } | null> {
  let courante = url
  for (let hop = 0; hop <= MAX_REDIRECTIONS; hop++) {
    const reste = Math.min(TIMEOUT_PAGE_MS, echeanceMs - Date.now())
    if (reste < 800) return null
    let res: Response
    try {
      res = await fetchImpl(courante.href, {
        headers: { 'User-Agent': USER_AGENT, Accept: 'text/html,application/xhtml+xml;q=0.9' },
        redirect: 'manual',
        signal: AbortSignal.timeout(reste),
      })
    } catch {
      return null
    }
    if (res.status >= 300 && res.status < 400) {
      const loc = res.headers.get('location')
      await res.body?.cancel().catch(() => {})
      if (!loc || hop === MAX_REDIRECTIONS) return null
      let cible: URL
      try {
        cible = new URL(loc, courante)
      } catch {
        return null
      }
      const sure = estUrlPubliqueSure(cible.href)
      if (!sure) return null
      courante = sure
      continue
    }
    return { res, urlFinale: courante }
  }
  return null
}

async function lirePageSure(
  url: URL,
  regles: RegleRobots[],
  fetchImpl: typeof fetch,
  echeanceMs: number,
): Promise<{ url: string; html: string; texte: string } | null> {
  if (!cheminAutoriseParRobots(`${url.pathname}${url.search}`, regles)) return null
  const r = await fetchSur(url, fetchImpl, echeanceMs)
  if (!r || !r.res.ok) {
    await r?.res.body?.cancel().catch(() => {})
    return null
  }
  const ct = (r.res.headers.get('content-type') || '').toLowerCase()
  if (!ct.includes('html') && !ct.includes('text/plain')) {
    await r.res.body?.cancel().catch(() => {})
    return null
  }
  const html = (await r.res.text()).slice(0, MAX_OCTETS)
  return { url: r.urlFinale.href, html, texte: nettoyerHtml(html) }
}

export async function sonderDomaineServeur(
  vin: { name?: string | null; producer?: string | null; cuvee_parcel?: string | null; appellation?: string | null },
  urlBrute: unknown,
  { maxPages = 3, fetchImpl = fetch }: { maxPages?: number; fetchImpl?: typeof fetch } = {},
): Promise<FicheDomaineVerifiee | null> {
  const depart = estUrlPubliqueSure(urlBrute)
  const producteur = (vin.producer ?? '').trim()
  if (!depart || !producteur) return null

  const echeance = Date.now() + BUDGET_TOTAL_MS

  // 1. Lire robots.txt (toujours en mode sûr SSRF)
  let regles: RegleRobots[] = []
  const rRobots = await fetchSur(new URL('/robots.txt', depart.origin), fetchImpl, echeance)
  if (rRobots?.res.ok) {
    try {
      regles = parserRobotsTxt((await rRobots.res.text()).slice(0, 64_000))
    } catch { /* ignore */ }
  } else {
    await rRobots?.res.body?.cancel().catch(() => {})
  }

  // 2. Page d'accueil + contrôle d'identité du domaine
  const accueil = await lirePageSure(depart, regles, fetchImpl, echeance)
  if (!accueil || !verifierIdentiteDomaine(accueil.texte, producteur)) return null

  const stop = new Set([
    'chateau', 'domaine', 'maison', 'grand', 'cru', 'rouge', 'blanc', 'rose', 'vin', 'wine',
    'the', 'les', 'des', 'de', 'du', 'la', 'le',
  ])
  const motsVin = normaliser(`${vin.name ?? ''} ${vin.cuvee_parcel ?? ''} ${vin.appellation ?? ''}`)
    .split(' ')
    .filter((m) => m.length >= 3 && !stop.has(m))

  const visites = new Set<string>([accueil.url])
  const pages = [accueil]
  const candidats = extraireLiensInternes(accueil.html, accueil.url, motsVin)

  for (const lien of candidats) {
    if (pages.length >= maxPages || Date.now() > echeance - 1_500) break
    if (visites.has(lien)) continue
    visites.add(lien)
    const uLien = estUrlPubliqueSure(lien)
    if (!uLien) continue
    const p = await lirePageSure(uLien, regles, fetchImpl, echeance)
    if (!p) continue
    pages.push(p)
  }

  let meilleur: { score: number; url: string; faits: ReturnType<typeof extraireFaitsTextuels> } | null = null
  for (const p of pages) {
    const faits = extraireFaitsTextuels(p.texte)
    if (faits.cepages.length === 0 && !faits.elevage) continue
    const normP = normaliser(p.texte)
    const hitsVin = motsVin.filter((m) => normP.includes(m)).length
    const score = (faits.cepages.length > 0 ? 4 : 0) + (faits.elevage ? 3 : 0) + (faits.gardeExtrait ? 1 : 0) + Math.min(hitsVin, 3)
    if (!meilleur || score > meilleur.score) {
      meilleur = { score, url: p.url, faits }
    }
  }
  if (!meilleur) return null

  return {
    url: meilleur.url,
    verifiee_le: new Date().toISOString().slice(0, 10),
    cepages: meilleur.faits.cepages.slice(0, 8),
    elevage: meilleur.faits.elevage,
    garde_extrait: meilleur.faits.gardeExtrait,
    garde_ans: meilleur.faits.gardeAns,
  }
}
