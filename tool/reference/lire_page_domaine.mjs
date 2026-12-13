#!/usr/bin/env node
// Lot C (13/12) : lecteur vérifié de pages officielles de domaines viticoles.
// - Respecte strictement `robots.txt` avant toute lecture de page.
// - Vérifie que la page nomme bien le domaine (sinon rejetée).
// - N'extrait QUE des faits (cépages/assemblage, élevage, mention de garde) présents
//   textuellement dans la page lue, chacun accompagné de son URL canonique et d'un extrait.
// Zéro appel Google Search, zéro dépendance hors Node stdlib.

const USER_AGENT = 'ChatmelierBot/1.0 (+https://chatmelier.fr; wine technical sheet verification)'
const TIMEOUT_MS = 9000

const CEPAGES_CONNUS = [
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
  ['Obaideh', /\bobaideh\b/i],
  ['Merwah', /\bmerwah\b/i],
]

const ELEVAGES = [
  ['barrique', /\b(barriques?|f[uû]ts?\s+de\s+ch[eê]ne|pi[eè]ces?\s+de\s+ch[eê]ne|french\s+oak|american\s+oak|oak\s+barrels?|new\s+oak|barriques?\s+de\s+ch[eê]ne|roble\s+franc[eé]s|roble\s+americano|botti\s+di\s+rovere)\b/i],
  ['foudre', /\b(foudres?|large\s+oak\s+casks?|oak\s+casks?|tonnea[ux]+|grands?\s+f[uû]ts?|botti\s+grandi)\b/i],
  ['amphore', /\b(amphores?|amphorae?|terracotta|terre\s+cuite|qvevri)\b/i],
  ['beton', /\b(cuves?\s+b[eé]ton|concrete\s+(vats?|tanks?|eggs?)|cement\s+tanks?)\b/i],
  ['inox', /\b(cuves?\s+inox|stainless[\s-]+steel)\b/i],
]

export function normaliser(s) {
  return String(s ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim()
}

export function nettoyerHtml(html) {
  return String(html ?? '')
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

export function parserRobotsTxt(contenu) {
  const regles = []
  let actif = false
  for (const ligneBrute of String(contenu ?? '').split(/\r?\n/)) {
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

export function cheminAutoriseParRobots(pathnameEtQuery, regles) {
  let meilleur = null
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

export async function verifierRobotsTxt(origin, fetchImpl = fetch) {
  try {
    const res = await fetchImpl(`${origin}/robots.txt`, {
      headers: { 'User-Agent': USER_AGENT },
      signal: AbortSignal.timeout(TIMEOUT_MS),
    })
    if (!res.ok) return []
    const txt = await res.text()
    return parserRobotsTxt(txt)
  } catch {
    return []
  }
}

export function verifierIdentiteDomaine(texte, producer) {
  const normTexte = normaliser(texte)
  const stop = new Set(['chateau', 'domaine', 'maison', 'clos', 'mas', 'tenuta', 'bodegas', 'bodega', 'weingut', 'estate', 'winery', 'vineyards', 'vineyard', 'vini', 'wines', 'wine', 'les', 'des', 'de', 'du', 'la', 'le', 'et', 'di', 'del', 'della', 'da', 'y', 'el', 'los'])
  const mots = normaliser(producer).split(' ').filter((m) => m.length >= 3 && !stop.has(m))
  if (mots.length === 0) return false
  return mots.some((m) => normTexte.includes(m))
}

export function extraireFaitsVerifies(texte, url) {
  const propre = String(texte ?? '')
  // 1. Cépages (présents textuellement, avec pourcentage adjacent si indiqué)
  const cepages = []
  for (const [nom, re] of CEPAGES_CONNUS) {
    const m = re.exec(propre)
    if (!m) continue
    const fen = propre.slice(Math.max(0, m.index - 22), Math.min(propre.length, m.index + m[0].length + 22))
    const pctAvant = /(\d{1,3})\s*%[^%]{0,18}$/.exec(propre.slice(Math.max(0, m.index - 20), m.index))
    const pctApres = /^[^%]{0,18}(\d{1,3})\s*%/.exec(propre.slice(m.index + m[0].length, m.index + m[0].length + 22))
    const pctBrut = pctAvant ? Number(pctAvant[1]) : pctApres ? Number(pctApres[1]) : null
    const pct = pctBrut !== null && pctBrut >= 1 && pctBrut <= 100 ? pctBrut : null
    cepages.push({ name: nom, pct, extrait: fen.replace(/\s+/g, ' ').trim() })
  }

  // 2. Élevage (contenant + durée en mois si présents textuellement)
  let elevage = null
  for (const [type, re] of ELEVAGES) {
    const m = re.exec(propre)
    if (!m) continue
    const fen = propre.slice(Math.max(0, m.index - 70), Math.min(propre.length, m.index + m[0].length + 70))
    const moisM = /\b(\d{1,2})\s*(?:[àa–-]\s*(\d{1,2})\s*)?(?:mois|months?|meses|mesi)\b/i.exec(fen)
    const mois = moisM
      ? (moisM[2] ? Math.round((Number(moisM[1]) + Number(moisM[2])) / 2) : Number(moisM[1]))
      : null
    elevage = {
      type,
      mois: mois !== null && mois >= 1 && mois <= 120 ? mois : null,
      extrait: fen.replace(/\s+/g, ' ').trim(),
    }
    break
  }

  // 3. Mention de garde / fenêtre d'apogée textuelle
  const gardeRe = /([^\n.]{0,90}\b(?:potentiel\s+de\s+garde|garde\s*:?|aging\s+potential|ageing\s+potential|cellaring|drink(?:ing)?\s+(?:window|from|between)|peut\s+se\s+garder|se\s+conservera|can\s+be\s+cellared|will\s+age\s+for|apog[eé]e)[^\n.]{0,110})/i
  const gm = gardeRe.exec(propre)
  let garde = null
  if (gm) {
    const ext = gm[1].replace(/\s+/g, ' ').trim()
    const bornes = /\b(20\d{2})\s*[–—-]\s*(20\d{2})\b/.exec(ext)
    const ans = /\b(\d{1,2})\s*(?:[àa–-]\s*(\d{1,2})\s*)?(?:ans?|years?|a[nñ]os|anni)\b/i.exec(ext)
    garde = {
      extrait: ext,
      fenetre_chiffree: bornes ? [Number(bornes[1]), Number(bornes[2])] : null,
      duree_ans: ans ? [Number(ans[1]), ans[2] ? Number(ans[2]) : Number(ans[1])] : null,
    }
  }

  return {
    source_url: url,
    cepages,
    elevage,
    garde,
  }
}

export function extraireLiensInternes(html, baseUrl, motsCibles) {
  const base = new URL(baseUrl)
  const liens = new Map()
  const re = /<a\b[^>]*href=["']([^"'#]+)["'][^>]*>([\s\S]*?)<\/a>/gi
  let m
  while ((m = re.exec(html)) !== null) {
    const href = m[1].trim()
    if (!href || href.startsWith('mailto:') || href.startsWith('tel:') || href.startsWith('javascript:')) continue
    let u
    try {
      u = new URL(href, base)
    } catch {
      continue
    }
    if (u.hostname !== base.hostname) continue
    if (/\.(jpg|jpeg|png|webp|svg|gif|mp4|css|js|ico|woff2?)$/i.test(u.pathname)) continue
    const texteLien = nettoyerHtml(m[2]).slice(0, 120)
    const cible = normaliser(`${u.pathname} ${texteLien}`)
    let score = 0
    for (const mot of motsCibles) {
      if (mot.length >= 3 && cible.includes(mot)) score += 5
    }
    if (/\b(vins?|wines?|cuvees?|nos vins|our wines|range|gamme|collection|vini|vinos|fiche|technical|portfolio|les vins)\b/.test(cible)) {
      score += 2
    }
    if (/\.pdf$/i.test(u.pathname)) score -= 3 // HTML privilégié en v1
    if (score > 0 && u.href !== base.href) {
      const prev = liens.get(u.href) ?? -1
      if (score > prev) liens.set(u.href, score)
    }
  }
  return [...liens.entries()]
    .sort((a, b) => b[1] - a[1])
    .map(([url]) => url)
}

async function lirePage(url, regles, fetchImpl = fetch) {
  const u = new URL(url)
  if (!cheminAutoriseParRobots(`${u.pathname}${u.search}`, regles)) {
    return { ok: false, bloqueRobots: true, url }
  }
  try {
    const res = await fetchImpl(url, {
      headers: { 'User-Agent': USER_AGENT, Accept: 'text/html,application/xhtml+xml;q=0.9' },
      redirect: 'follow',
      signal: AbortSignal.timeout(TIMEOUT_MS),
    })
    if (!res.ok) return { ok: false, status: res.status, url }
    const ct = (res.headers.get('content-type') || '').toLowerCase()
    if (!ct.includes('html') && !ct.includes('text/plain')) {
      await res.body?.cancel().catch(() => {})
      return { ok: false, nonHtml: true, url }
    }
    const html = (await res.text()).slice(0, 350_000)
    return { ok: true, url: res.url || url, html, texte: nettoyerHtml(html) }
  } catch (e) {
    return { ok: false, erreur: e instanceof Error ? e.message : String(e), url }
  }
}

export async function sonderDomaine(vin, urlSite, { maxPages = 4, fetchImpl = fetch } = {}) {
  const depart = new URL(urlSite)
  const regles = await verifierRobotsTxt(depart.origin, fetchImpl)
  const accueil = await lirePage(depart.href, regles, fetchImpl)
  if (!accueil.ok) {
    return {
      ok: false,
      bloque_robots: accueil.bloqueRobots === true,
      raison: accueil.bloqueRobots ? 'robots_txt' : (accueil.erreur ?? `http_${accueil.status ?? 'err'}`),
      pages_lues: 0,
    }
  }

  const identiteOk = verifierIdentiteDomaine(accueil.texte, vin.producer || vin.name)
  if (!identiteOk) {
    return { ok: false, identite_ok: false, raison: 'identite_non_confirmee', pages_lues: 1 }
  }

  const stop = new Set(['chateau', 'domaine', 'maison', 'grand', 'cru', 'rouge', 'blanc', 'rose', 'vin', 'wine', 'the', 'les', 'des', 'de', 'du', 'la', 'le'])
  const motsVin = normaliser(`${vin.name ?? ''} ${vin.cuvee ?? ''} ${vin.appellation ?? ''}`)
    .split(' ')
    .filter((m) => m.length >= 3 && !stop.has(m))

  const visites = new Set([accueil.url])
  const pages = [accueil]
  const candidats = extraireLiensInternes(accueil.html, accueil.url, motsVin)

  for (const lien of candidats) {
    if (pages.length >= maxPages) break
    if (visites.has(lien)) continue
    visites.add(lien)
    const p = await lirePage(lien, regles, fetchImpl)
    if (!p.ok) continue
    pages.push(p)
    // Si on vient d'ouvrir une page index "Nos vins", ajouter ses sous-liens ciblant la cuvée
    if (pages.length < maxPages) {
      for (const sous of extraireLiensInternes(p.html, p.url, motsVin).slice(0, 3)) {
        if (!visites.has(sous) && !candidats.includes(sous)) candidats.push(sous)
      }
    }
  }

  // Choisir la meilleure page (celle qui porte le plus de faits vérifiés + correspondance cuvée)
  let meilleur = null
  for (const p of pages) {
    const faits = extraireFaitsVerifies(p.texte, p.url)
    const normP = normaliser(p.texte)
    const hitsVin = motsVin.filter((m) => normP.includes(m)).length
    const score = (faits.cepages.length > 0 ? 4 : 0) + (faits.elevage ? 3 : 0) + (faits.garde ? 2 : 0) + Math.min(hitsVin, 3)
    if (!meilleur || score > meilleur.score) {
      meilleur = { score, faits, hitsVin }
    }
  }

  return {
    ok: true,
    identite_ok: true,
    pages_lues: pages.length,
    page_cuvee_trouvee: (meilleur?.hitsVin ?? 0) > 0 && pages.length > 1,
    faits: meilleur.faits,
  }
}

if (process.argv[1]?.endsWith('lire_page_domaine.mjs') && process.argv[2] && process.argv[3]) {
  const res = await sonderDomaine({ name: process.argv[3], producer: process.argv[4] || process.argv[3] }, process.argv[2])
  console.log(JSON.stringify(res, null, 2))
}
