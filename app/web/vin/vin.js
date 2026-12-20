// Page web légère pour un vin partagé par un ami (https://chatmelier.github.io/vin/?d=...)
// Zéro dépendance, décodage instantané côté navigateur, bascule 1-clic vers la webapp ou les stores.

const CFG = window.CHATMELIER_CONFIG || {};
const API = (CFG.supabaseUrl || '').replace(/\/$/, '');
const CLE = CFG.supabaseKey || '';
const PLAY_STORE = 'https://play.google.com/store/apps/details?id=com.chatmelier.chatmelier';
let APP_STORE = null;

const LANGUE = (() => {
  const forcee = new URLSearchParams(location.search).get('lang');
  for (const l of [forcee, ...(navigator.languages || [navigator.language || 'en'])].filter(Boolean)) {
    const c = String(l).slice(0, 2).toLowerCase();
    if (c === 'fr' || c === 'en' || c === 'es' || c === 'it') return c;
  }
  return 'en';
})();
document.documentElement.lang = LANGUE;

const TEXTES = {
  fr: {
    titrePage: 'Chatmelier — Vin partagé',
    recommandePar: 'Recommandé par {nom}',
    recommandeAmi: 'Recommandé par un ami',
    enregistrerEnvie: 'Enregistrer dans mes envies (Webapp)',
    ouvrirApp: 'Ouvrir dans l\'app Chatmelier',
    telechargerTitre: 'Pas encore Chatmelier ?',
    telechargerDesc: 'Gérez votre cave, notez vos dégustations, explorez votre Atlas viticole et gardez toutes vos envies de vin au même endroit.',
    googlePlay: 'Télécharger sur Android',
    appStore: 'Télécharger sur iPhone',
    appStoreBientot: 'iPhone : disponible via la Webapp',
    webappLien: 'Utiliser la Webapp gratuite',
    prixIndicatif: 'Prix indicatif : ≈ {p} {c}',
    invalideTitre: 'Lien de vin incomplet',
    invalideDesc: 'Ce lien semble tronqué ou invalide. Demandez à votre ami de vous le renvoyer depuis Chatmelier.',
    allerWebapp: 'Découvrir Chatmelier',
    moderation: 'L\'abus d\'alcool est dangereux pour la santé. À consommer avec modération.',
    types: { red: 'Rouge', white: 'Blanc', rose: 'Rosé', sparkling: 'Effervescent', sweet: 'Liquoreux', fortified: 'Muté', orange: 'Orange' },
  },
  en: {
    titrePage: 'Chatmelier — Shared wine',
    recommandePar: 'Recommended by {nom}',
    recommandeAmi: 'Recommended by a friend',
    enregistrerEnvie: 'Save to my wishlist (Webapp)',
    ouvrirApp: 'Open in Chatmelier app',
    telechargerTitre: 'Don\'t have Chatmelier yet?',
    telechargerDesc: 'Manage your cellar, log tastings, explore your wine Atlas and keep your wishlist synced everywhere.',
    googlePlay: 'Get it on Android',
    appStore: 'Download for iPhone',
    appStoreBientot: 'iPhone: available on the Webapp',
    webappLien: 'Use the free Webapp',
    prixIndicatif: 'Estimated price: ≈ {p} {c}',
    invalideTitre: 'Incomplete wine link',
    invalideDesc: 'This link looks broken or incomplete. Ask your friend to share it again from Chatmelier.',
    allerWebapp: 'Discover Chatmelier',
    moderation: 'Please enjoy responsibly.',
    types: { red: 'Red', white: 'White', rose: 'Rosé', sparkling: 'Sparkling', sweet: 'Sweet', fortified: 'Fortified', orange: 'Orange' },
  },
  es: {
    titrePage: 'Chatmelier — Vino compartido',
    recommandePar: 'Recomendado por {nom}',
    recommandeAmi: 'Recomendado por un amigo',
    enregistrerEnvie: 'Guardar en mis deseos (Webapp)',
    ouvrirApp: 'Abrir en la app Chatmelier',
    telechargerTitre: '¿Aún no tienes Chatmelier?',
    telechargerDesc: 'Gestiona tu bodega, guarda tus catas, explora tu Atlas vitícola y mantén tu lista de deseos sincronizada.',
    googlePlay: 'Descargar en Android',
    appStore: 'Descargar para iPhone',
    appStoreBientot: 'iPhone: disponible en la Webapp',
    webappLien: 'Usar la Webapp gratuita',
    prixIndicatif: 'Precio orientativo: ≈ {p} {c}',
    invalideTitre: 'Enlace incompleto',
    invalideDesc: 'Este enlace parece incompleto o no válido. Pide a tu amigo que lo comparta de nuevo desde Chatmelier.',
    allerWebapp: 'Descubrir Chatmelier',
    moderation: 'Disfruta con responsabilidad.',
    types: { red: 'Tinto', white: 'Blanco', rose: 'Rosado', sparkling: 'Espumoso', sweet: 'Dulce', fortified: 'Generoso', orange: 'Naranja' },
  },
  it: {
    titrePage: 'Chatmelier — Vino condiviso',
    recommandePar: 'Consigliato da {nom}',
    recommandeAmi: 'Consigliato da un amico',
    enregistrerEnvie: 'Salva nella lista desideri (Webapp)',
    ouvrirApp: 'Apri nell\'app Chatmelier',
    telechargerTitre: 'Non hai ancora Chatmelier?',
    telechargerDesc: 'Gestisci la tua cantina, annota le degustazioni, esplora il tuo Atlante del vino e sincronizza i tuoi desideri.',
    googlePlay: 'Scarica per Android',
    appStore: 'Scarica per iPhone',
    appStoreBientot: 'iPhone: disponibile sulla Webapp',
    webappLien: 'Usa la Webapp gratuita',
    prixIndicatif: 'Prezzo indicativo: ≈ {p} {c}',
    invalideTitre: 'Link non valido',
    invalideDesc: 'Questo link sembra incompleto o scaduto. Chiedi al tuo amico di condividerlo di nuovo da Chatmelier.',
    allerWebapp: 'Scopri Chatmelier',
    moderation: 'Bevi responsabilmente.',
    types: { red: 'Rosso', white: 'Bianco', rose: 'Rosato', sparkling: 'Spumante', sweet: 'Dolce', fortified: 'Liquoroso', orange: 'Orange' },
  },
};

const T = TEXTES[LANGUE] || TEXTES.en;
function t(cle, vars = {}) {
  let s = T[cle] || TEXTES.en[cle] || cle;
  for (const [k, v] of Object.entries(vars)) s = s.replaceAll(`{${k}}`, String(v));
  return s;
}

function el(tag, attrs = {}, ...children) {
  const node = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v == null || v === false) continue;
    if (k === 'class') node.className = v;
    else node.setAttribute(k, String(v));
  }
  for (const ch of children.flat()) {
    if (ch == null || ch === false) continue;
    node.appendChild(typeof ch === 'string' ? document.createTextNode(ch) : ch);
  }
  return node;
}

function decoderPayload(raw) {
  if (!raw || raw.length > 2400) return null;
  try {
    const clean = raw.trim().replace(/-/g, '+').replace(/_/g, '/');
    const pad = clean.length % 4 === 0 ? '' : '='.repeat(4 - (clean.length % 4));
    const bin = atob(clean + pad);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    const json = JSON.parse(new TextDecoder('utf-8').decode(bytes));
    if (!json || typeof json !== 'object' || typeof json.n !== 'string' || !json.n.trim()) return null;
    return {
      nom: json.n.trim().slice(0, 120),
      producteur: typeof json.p === 'string' ? json.p.trim().slice(0, 100) : null,
      millesime: Number.isInteger(json.y) && json.y >= 1850 && json.y <= 2100 ? json.y : null,
      type: typeof json.t === 'string' ? json.t.toLowerCase() : 'red',
      appellation: typeof json.a === 'string' ? json.a.trim().slice(0, 80) : null,
      region: typeof json.r === 'string' ? json.r.trim().slice(0, 80) : null,
      pays: typeof json.c === 'string' ? json.c.trim().slice(0, 60) : null,
      cepages: Array.isArray(json.g) ? json.g.filter((x) => typeof x === 'string' && x.trim()).slice(0, 5) : [],
      note: typeof json.s === 'number' && json.s >= 0 && json.s <= 10 ? json.s : null,
      message: typeof json.m === 'string' ? json.m.trim().slice(0, 240) : null,
      prix: typeof json.pr === 'number' && json.pr >= 0 && json.pr <= 100000 ? json.pr : null,
      devise: typeof json.cur === 'string' ? json.cur.trim().toUpperCase().slice(0, 6) : 'EUR',
      partagePar: typeof json.by === 'string' ? json.by.trim().slice(0, 40) : null,
    };
  } catch {
    return null;
  }
}

async function lireLienAppStore() {
  if (!API || !CLE) return;
  try {
    const signal = typeof AbortSignal.timeout === 'function' ? AbortSignal.timeout(2500) : undefined;
    const r = await fetch(`${API}/rest/v1/app_config?select=valeur&cle=eq.liens_stores`, {
      headers: { apikey: CLE },
      signal,
    });
    const lien = (await r.json())?.[0]?.valeur?.app_store;
    if (typeof lien === 'string' && lien.startsWith('https://apps.apple.com/')) {
      APP_STORE = lien;
    }
  } catch {
    // silencieux
  }
}

function formaterNote(n) {
  const s = n.toFixed(1);
  return LANGUE === 'en' ? s : s.replace('.', ',');
}

function rendre() {
  const app = document.getElementById('app');
  if (!app) return;
  app.innerHTML = '';

  const params = new URLSearchParams(location.search);
  const rawData = params.get('d');
  const vin = decoderPayload(rawData);

  if (!vin) {
    document.title = t('titrePage');
    app.appendChild(
      el('section', { class: 'carte' },
        el('h1', {}, t('invalideTitre')),
        el('p', { class: 'discret' }, t('invalideDesc')),
        el('div', { class: 'actions' },
          el('a', { class: 'btn principal', href: '../' }, t('allerWebapp')),
        ),
      ),
    );
    return;
  }

  const titre = vin.millesime ? `${vin.nom} ${vin.millesime}` : vin.nom;
  document.title = `${titre} — Chatmelier`;

  const origine = [...new Set([vin.appellation, vin.region, vin.pays].filter(Boolean))].join(' · ');
  const typeCle = T.types[vin.type] ? vin.type : 'red';
  const webappUrl = `../#/vin?d=${encodeURIComponent(rawData)}&auto=1`;
  const deepLinkUrl = `chatmelier://app/vin?d=${encodeURIComponent(rawData)}`;

  const badgeTexte = vin.partagePar ? t('recommandePar', { nom: vin.partagePar }) : t('recommandeAmi');
  app.appendChild(el('div', { class: 'badge-ami' }, '🍷 ', badgeTexte));

  // Carte du vin
  app.appendChild(
    el('section', { class: 'carte' },
      el('div', { class: 'ligne-haut' },
        el('span', { class: `puce-type ${typeCle}` }, T.types[typeCle]),
        vin.millesime ? el('span', { class: 'millesime' }, String(vin.millesime)) : null,
        vin.note != null ? el('span', { class: 'note' }, `★ ${formaterNote(vin.note)}/10`) : null,
      ),
      el('h1', {}, vin.nom),
      vin.producteur ? el('p', { class: 'producteur' }, vin.producteur) : null,
      origine ? el('p', { class: 'origine' }, `📍 ${origine}`) : null,
      vin.cepages.length
        ? el('div', { class: 'cepages' }, vin.cepages.map((g) => el('span', { class: 'cepage' }, g)))
        : null,
      vin.prix != null
        ? el('p', { class: 'discret' }, t('prixIndicatif', { p: Math.round(vin.prix), c: vin.devise }))
        : null,
      vin.message ? el('blockquote', { class: 'citation' }, `« ${vin.message} »`) : null,
    ),
  );

  // Actions principales (Webapp + ouverture app installée)
  const ua = navigator.userAgent || '';
  const estMobile = /Android|iPhone|iPad|iPod/i.test(ua);
  app.appendChild(
    el('div', { class: 'actions' },
      el('a', { class: 'btn principal', href: webappUrl }, '🔖 ', t('enregistrerEnvie')),
      estMobile ? el('a', { class: 'btn secondaire', href: deepLinkUrl }, '📱 ', t('ouvrirApp')) : null,
    ),
  );

  // Bloc téléchargement pour les amis sans l'app
  const boutonIos = APP_STORE
    ? el('a', { class: 'btn discret-btn', href: APP_STORE, rel: 'noopener' }, '🍎 ', t('appStore'))
    : el('a', { class: 'btn discret-btn', href: webappUrl }, '🌐 ', t('appStoreBientot'));

  app.appendChild(
    el('section', { class: 'carte telechargement' },
      el('h2', { class: 'titre-bloc' }, t('telechargerTitre')),
      el('p', { class: 'discret' }, t('telechargerDesc')),
      el('div', { class: 'stores' },
        el('a', {
          class: 'btn discret-btn',
          href: `${PLAY_STORE}&referrer=utm_source%3Dvin_partage`,
          rel: 'noopener',
        }, '🤖 ', t('googlePlay')),
        boutonIos,
      ),
    ),
  );

  app.appendChild(el('p', { class: 'pied' }, t('moderation')));
}

rendre();
lireLienAppStore().then(() => { if (APP_STORE) rendre(); });
