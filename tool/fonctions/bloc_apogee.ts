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
])
const APOGEE_OXYDATIF = /\b(tawny|colheita|madere|madeira|sercial|verdelho|bual|boal|malmsey|sherry|xeres|jerez|fino|manzanilla|amontillado|oloroso|palo cortado|pedro ximenez|marsala|rancio|hors d'age|ambre|tuile|vermouth|vermut|pineau des charentes|floc de gascogne|macvin|ratafia|\d{2} (ans|year|years|anos|anni)( old)?)\b/
const APOGEE_VIN_DE_PAYS = /\b(igp|igt|vdp|vin de pays|vin de france|vdf|vino de la tierra|landwein|vin de table|table wine|vino da tavola)\b/
const APOGEE_GRAND_TERROIR = /\b(cru classe|grand cru|1er cru|premier cru|premier grand cru|barolo|barbaresco|brunello|hermitage|cote rotie|cote-rotie|cornas|chateauneuf du pape|chateauneuf-du-pape|sauternes|barsac|tokaj|tokaji|trockenbeerenauslese|beerenauslese|vintage port|gran reserva|champagne)\b/
// Les domaines de garde que le nom seul désigne (le reste passe par le classement ou l'appellation).
const APOGEE_ICONES = /\b(musar|petrus|latour|lafite|mouton rothschild|haut brion|haut-brion|cheval blanc|ausone|yquem|romanee conti|romanee-conti|vega sicilia|pingus|sassicaia|masseto|monfortino|penfolds grange|hill of grace|opus one|screaming eagle|krug|dom perignon|tondonia|rayas|chave|egon muller|scharzhofberger)\b/

function apogeeTexte(v: unknown): string {
  return String(v ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
}

function apogeeTexteDuVin(vin: any): string {
  return apogeeTexte([vin?.name, vin?.producer, vin?.cuvee_parcel, vin?.appellation, vin?.classification, vin?.region,
    vin?.sub_region, vin?.wine_type].filter(Boolean).join(' '))
}

// 'red' | 'white' | 'rose' | 'sparkling' | 'sweet' | 'fortified' | 'orange', comme `AgingReference.couleurDe`.
function apogeeCouleur(type: unknown): string {
  const t = apogeeTexte(type)
  if (/fortifi|mute|vdn/.test(t)) return 'fortified'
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
  if (apogeeMillesime(vin) === null) return true
  const type = apogeeTexte(vin?.wine_type).trim()
  if (APOGEE_TYPES_SPIRITUEUX.has(type)) return true
  const couleur = apogeeCouleur(type)
  return (couleur === 'fortified' || couleur === 'sweet') && APOGEE_OXYDATIF.test(apogeeTexteDuVin(vin))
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
  if (couleur === 'rose' || APOGEE_VIN_DE_PAYS.test(texte)) return false
  if (annee - millesime >= 5) return true
  const valeur = prix ?? (Number(vin?.estimated_market_value) || null)
  if (valeur !== null && valeur >= 25) return true
  if (APOGEE_GRAND_TERROIR.test(texte) || APOGEE_ICONES.test(texte)) return true
  if (couleur === 'red' && /\bbandol\b/.test(texte)) return true
  return /\bribera del duero\b/.test(texte) && /\breserva\b/.test(texte)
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

// Ce que `wines.external_links` garde de l'apogée.
function metadonneesApogee(r: any, source: 'sources_web' | 'ia_sommelier'): Record<string, unknown> {
  const m: Record<string, unknown> = { apogee_source: source, apogee_calculee_le: new Date().toISOString().slice(0, 10) }
  if (['haute', 'moyenne', 'faible'].includes(r?.apogee_confidence)) m.apogee_confidence = r.apogee_confidence
  if (typeof r?.apogee_note === 'string' && r.apogee_note.trim()) m.apogee_note = r.apogee_note.trim().slice(0, 240)
  const sources = Array.isArray(r?.apogee_sources) ? r.apogee_sources : Array.isArray(r?.sources_verified) ? r.sources_verified : []
  const propres = sources.filter((s: unknown) => typeof s === 'string' && s.trim()).slice(0, 8)
  if (source === 'sources_web' && propres.length > 0) m.apogee_sources = propres
  const garde = Number.parseInt(String(r?.garde_nm_ans ?? ''), 10)
  if (Number.isInteger(garde) && garde >= 1) m.garde_nm_ans = Math.min(garde, 10)
  return m
}

// Un contenant d'élevage reconnu, ou null.
function elevageLu(v: unknown): string | null {
  const t = apogeeTexte(v).trim()
  return ['inox', 'beton', 'barrique', 'foudre', 'amphore', 'oeuf', 'bouteille'].includes(t) ? t : null
}
// <<< Apogée <<<
