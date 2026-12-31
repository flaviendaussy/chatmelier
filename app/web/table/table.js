// La page invité légère (V2.3 · F2) : rejoindre une table Chatmelier depuis un navigateur.
//
// Sans dépendance : quelques appels `fetch` à l'API Supabase remplacent supabase-js
// (~110 Ko), pour une page qui pèse quelques dizaines de kilo-octets au lieu des 16,5 Mo
// de l'app Flutter. L'hôte calcule le classement et le publie (F1, `lire_etat_table`) :
// cette page n'a rien à recalculer, donc rien à dupliquer du moteur de consensus.
//
// Le code de la table voyage dans `?t=` et non `?code=` : le client Supabase prendrait un
// `code` pour un retour de connexion OAuth.

const CFG = window.CHATMELIER_CONFIG || {};
const API = (CFG.supabaseUrl || '').replace(/\/$/, '');
const CLE = CFG.supabaseKey || '';
const PLAY_STORE = 'https://play.google.com/store/apps/details?id=com.chatmelier.chatmelier';

// L'App Store, dès que l'app y est (29/10) : `app_config.liens_stores.app_store`, posé le jour
// de la sortie. Tant qu'il manque, l'iPhone garde son « bientôt ».
let APP_STORE = null;
// La page ne l'attend jamais, et trois secondes au plus (audit 1.3) : vrai s'il est arrivé.
async function lireLienAppStore() {
  try {
    const signal = typeof AbortSignal.timeout === 'function' ? AbortSignal.timeout(3000) : undefined;
    const r = await fetch(`${API}/rest/v1/app_config?select=valeur&cle=eq.liens_stores`, { headers: { apikey: CLE }, signal });
    const lien = (await r.json())?.[0]?.valeur?.app_store;
    if (typeof lien === 'string' && lien.startsWith('https://apps.apple.com/')) { APP_STORE = lien; return true; }
  } catch { /* rien : l'iPhone garde son « bientôt » */ }
  return false;
}

// ---------------------------------------------------------------------------
// Langue : celle du navigateur, parmi celles de l'app.
// ---------------------------------------------------------------------------
const LANGUE = (() => {
  // `?lang=es` force une langue : pour relire une traduction sans changer de navigateur.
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
    ageTitre: 'Chatmelier parle de vin',
    ageAide: 'Il est réservé aux personnes qui ont l\'âge légal de boire de l\'alcool dans leur pays.',
    ageOui: 'J\'ai l\'âge légal',
    ageNon: 'Je ne l\'ai pas',
    ageRefus: 'Chatmelier est réservé aux personnes qui ont l\'âge légal de boire de l\'alcool. Il vous attendra.',
    ageRevenir: 'Revenir',
    moderation: 'L\'abus d\'alcool est dangereux pour la santé. À consommer avec modération.',
    codeTitre: 'Rejoindre une table',
    codeAide: 'Le code à six caractères affiché sur le téléphone de l\'hôte.',
    codeOk: 'Rejoindre',
    introuvable: 'Cette table est introuvable ou terminée. Vérifiez le code auprès de l\'hôte.',
    reseau: 'Pas de réseau pour l\'instant : réessayez dans un moment.',
    tropDeConnexions: 'Trop de nouvelles connexions depuis ce réseau (Wi-Fi d\'hôtel, d\'avion…) : réessayez dans quelques minutes, ou en 4G.',
    serveurIndisponible: 'Le serveur n\'a pas répondu ({cause}) : réessayez dans un moment.',
    reessayer: 'Réessayer',
    titrePage: 'Chatmelier — À table',
    tableDe: 'Table {code} — {restaurant}',
    tableSeule: 'Table {code}',
    aTable: 'À table',
    auComptoir: 'Au comptoir',
    vosGoutsAideComptoir: 'Facultatif : vos goûts s\'affichent à côté de votre prénom.',
    rejoindreComptoir: 'Rejoindre le comptoir avec mes goûts',
    assisComptoir: 'Vous êtes au comptoir, {nom}.',
    personne: 'Personne n\'est encore assis.',
    nePasBoire: 'ne boit pas',
    prenom: 'Votre prénom',
    vosGouts: 'Vos goûts, en vingt secondes',
    vosGoutsAide: 'Facultatif : la table en tiendra compte pour choisir la bouteille.',
    couleurs: 'Couleurs que vous aimez',
    aversions: 'Ce que vous n\'aimez pas',
    rejoindre: 'Rejoindre la table avec mes goûts',
    justeMonPrenom: 'Juste mon prénom — je préciserai plus tard',
    jeNeBoisPas: 'Je ne bois pas ce soir',
    assis: 'Vous êtes à table, {nom}.',
    assisSansGouts: 'Sans préférences : le classement ne tient pas compte de vos goûts.',
    assisSansBoire: 'Vous ne buvez pas ce soir : les bouteilles se choisissent pour les autres.',
    modifier: 'Préciser mes goûts',
    podiumTitre: 'Les trois bouteilles qui vont le mieux à la table',
    podiumAttente: 'L\'hôte prépare le classement : il apparaîtra ici dès qu\'il l\'aura publié.',
    accord: '{n} % d\'accord',
    enDirect: 'En direct',
    leChoix: 'Le choix de la table',
    leChoixCave: 'La bouteille de la table',
    budget: 'Budget',
    piedInvite: 'L\'hôte valide la bouteille ; vous la noterez ensuite.',
    autresChoix: 'Autres choix ({n})',
    vous: '(vous)',
    nouveau: 'Nouveau',
    arrive: '{nom} vient d\'arriver à table',
    ceSoirOnBoit: 'Ce soir, on boit',
    ceSoirOnOuvre: 'Ce soir, on ouvre',
    noterCeVin: 'Noter ce vin',
    mesGouts: 'Mes goûts et mon plat',
    nePasBoireLigne: 'Ne boit pas ce soir',
    retourTable: 'Retour à la table',
    liquoreux: 'Liquoreux',
    devineUn: '≈ : palais encore deviné, {liste}. Ses accords restent prudents et se précisent à chaque vin noté.',
    devinePlusieurs: '≈ : palais encore devinés, {liste}. Leurs accords restent prudents et se précisent à chaque vin noté.',
    connuA: '{nom} (connu à {pct} %)',
    deuxBouteilles: 'À deux bouteilles',
    choixTitre: 'Ce soir, la table a choisi',
    noter: 'Le noter d\'un geste',
    noterTitre: '{vin}, ce soir',
    noterAide: 'Un geste suffit : votre palais en tiendra compte.',
    noterAideSansCompte: 'Un geste suffit : la note reste sur ce téléphone.',
    reprendriez: 'Vous en reprendriez ?',
    oui: 'Oui', peutEtre: 'Peut-être', non: 'Non',
    racheter: { yes: 'Je le reprendrais.', maybe: 'Je le reprendrais peut-être.', no: 'Je ne le reprendrais pas.' },
    enregistrer: 'Enregistrer',
    noteEchec: 'La note n\'a pas pu être enregistrée : réessayez.',
    garderTitre: 'Garder cette soirée',
    garderAide: 'Vos goûts et vos notes de ce soir vous attendent 30 jours. Gardez-les avec un code, à saisir dans l\'app : Ce soir → Rejoindre une table → « J\'ai un code de reprise ».',
    garderBouton: 'Obtenir mon code de reprise',
    codeReprise: 'Votre code de reprise',
    installer: 'Installer l\'app',
    iphone: 'L\'app arrive bientôt sur iPhone. D\'ici là, gardez votre soirée avec le code de reprise.',
    garderSansCompte: 'Vos goûts et vos notes de ce soir restent sur ce téléphone. Pour les garder dans votre journal, installez l\'app et créez votre compte.',
    iphoneSansCompte: 'L\'app arrive bientôt sur iPhone.',
    connexionPerdue: 'Connexion perdue avec la table.',
    versionComplete: 'Vous avez un compte Chatmelier ? Ouvrir la version complète',
    comptoirTitre: 'Les verres de l\'ardoise',
    comptoirAide: 'Notez chaque verre d\'un geste : à la fin, on saura qui a aimé quoi.',
    aLaDegustation: 'À la dégustation',
    rejoindreDegustation: 'Rejoindre la dégustation avec mes goûts',
    degustationTitre: 'Les vins à déguster',
    notesCacheesAide: 'Notez chaque vin d\'un geste. Personne ne voit les notes des autres : l\'hôte les révèle à la fin.',
    prefereDegustation: 'Le préféré de la table : {vin} ({notes}).',
    daccord: 'Celui qui met tout le monde d\'accord : {vin} ({notes}).',
    quiAimeQuoi: 'Qui a aimé quoi',
    prefere: 'Le préféré du comptoir : {vin} ({notes}).',
    divise: 'Celui qui divise : {vin} ({notes}).',
    chacun: 'Le préféré de chacun : {liste}.',
    changer: 'changer',
    sur10: '{n} sur 10',
    glissezPourNoter: 'Touchez le curseur pour noter',
    couleursNoms: { Rouge: 'Rouge', Blanc: 'Blanc', 'Rosé': 'Rosé', Bulles: 'Bulles' },
    aversionsNoms: { tanin: 'Tanins durs', 'boisé': 'Boisé marqué', acide: 'Acidité vive', 'sucré': 'Vins sucrés' },
    // Les cinq curseurs de l'app (V2.6), chacun entre ses deux bouts.
    // Le lexique sous les curseurs, en sensations de tous les jours (03/12) : le même que dans l'app.
    motsDuGout: "Que veulent dire ces mots ?",
    lexique: [["Sec ou doux", "Le sucre qu'on sent sur la langue. Sec : pas plus qu'un thé sans sucre. Doux : comme une compote, ou du miel."], ["Rond ou vif", "Ce qui fait saliver. Vif : comme un zeste de citron ou une pomme verte. Rond : doux et coulant, comme une poire bien mûre."], ["Léger ou puissant", "Le poids en bouche. Léger : comme du lait écrémé. Puissant : comme de la crème entière."], ["Tanins", "Ce qui assèche la bouche et accroche les gencives. Souples : à peine. Fermes : comme un thé trop infusé."], ["Boisé", "Ce que donne le fût de chêne : vanille, pain grillé, toasté, un peu de fumé — comme une brioche dorée."]],
    curseurs: [['sweetness', 'Sec', 'Doux'], ['acidity', 'Rond', 'Vif'], ['body', 'Léger', 'Puissant'], ['tannin', 'Tanins souples', 'Tanins fermes'], ['oak', 'Sans bois', 'Boisé']],
    votrePlat: 'Ce que vous mangez (le plus proche)',
    platsNoms: { viande: '🥩 Viande rouge', poisson: '🐟 Poisson, fruits de mer', volaille: '🍗 Volaille, porc, veau', fromage: '🧀 Fromages', pates: '🍝 Pâtes, risotto, pizza', dessert: '🍰 Dessert' },
  },
  en: {
    ageTitre: 'Chatmelier is about wine',
    ageAide: 'It is for people of legal drinking age in their country.',
    ageOui: 'I am of legal drinking age',
    ageNon: 'I am not',
    ageRefus: 'Chatmelier is for people of legal drinking age. It will wait for you.',
    ageRevenir: 'Back',
    moderation: 'Alcohol abuse is dangerous for your health. Drink responsibly.',
    codeTitre: 'Join a table',
    codeAide: 'The six-character code shown on the host\'s phone.',
    codeOk: 'Join',
    introuvable: 'This table can\'t be found or has ended. Check the code with the host.',
    reseau: 'No network right now: try again in a moment.',
    tropDeConnexions: 'Too many new connections from this network (hotel or plane Wi-Fi…): try again in a few minutes, or on mobile data.',
    serveurIndisponible: 'The server didn\'t answer ({cause}): try again in a moment.',
    reessayer: 'Try again',
    titrePage: 'Chatmelier — At the table',
    tableDe: 'Table {code} — {restaurant}',
    tableSeule: 'Table {code}',
    aTable: 'At the table',
    auComptoir: 'At the bar',
    vosGoutsAideComptoir: 'Optional: your taste shows next to your name.',
    rejoindreComptoir: 'Join the bar with my taste',
    assisComptoir: 'You\'re at the bar, {nom}.',
    personne: 'Nobody has sat down yet.',
    nePasBoire: 'not drinking',
    prenom: 'Your first name',
    vosGouts: 'Your taste, in twenty seconds',
    vosGoutsAide: 'Optional: the table will take it into account when choosing the bottle.',
    couleurs: 'Colours you enjoy',
    aversions: 'What you dislike',
    rejoindre: 'Join the table with my taste',
    justeMonPrenom: 'Just my name — I\'ll add my taste later',
    jeNeBoisPas: 'I\'m not drinking tonight',
    assis: 'You\'re at the table, {nom}.',
    assisSansGouts: 'No preferences given: the ranking ignores your taste.',
    assisSansBoire: 'You\'re not drinking tonight: the bottles are chosen for the others.',
    modifier: 'Describe my taste',
    podiumTitre: 'The three bottles that suit the table best',
    podiumAttente: 'The host is preparing the ranking: it will show up here once published.',
    accord: '{n}% match',
    enDirect: 'Live',
    leChoix: 'The table\'s choice',
    leChoixCave: 'The table\'s bottle',
    budget: 'Budget',
    piedInvite: 'The host confirms the bottle; you\'ll rate it afterwards.',
    autresChoix: 'Other choices ({n})',
    vous: '(you)',
    nouveau: 'New',
    arrive: '{nom} just joined the table',
    ceSoirOnBoit: 'Tonight we drink',
    ceSoirOnOuvre: 'Tonight we open',
    noterCeVin: 'Rate this wine',
    mesGouts: 'My tastes and my dish',
    nePasBoireLigne: 'Not drinking tonight',
    retourTable: 'Back to the table',
    liquoreux: 'Sweet',
    devineUn: '≈: palate still guessed, {liste}. Its matches stay cautious and sharpen with every wine rated.',
    devinePlusieurs: '≈: palates still guessed, {liste}. Their matches stay cautious and sharpen with every wine rated.',
    connuA: '{nom} ({pct}% known)',
    deuxBouteilles: 'With two bottles',
    choixTitre: 'Tonight, the table chose',
    noter: 'Rate it in one tap',
    noterTitre: '{vin}, tonight',
    noterAide: 'One tap is enough: your palate will learn from it.',
    noterAideSansCompte: 'One tap is enough: the rating stays on this phone.',
    reprendriez: 'Would you have it again?',
    oui: 'Yes', peutEtre: 'Maybe', non: 'No',
    racheter: { yes: 'I would have it again.', maybe: 'I might have it again.', no: 'I would not have it again.' },
    enregistrer: 'Save',
    noteEchec: 'The rating could not be saved: try again.',
    garderTitre: 'Keep this evening',
    garderAide: 'Your taste and tonight\'s ratings are kept for 30 days. Keep them with a code, to enter in the app: Tonight → Join a table → “I have a recovery code”.',
    garderBouton: 'Get my recovery code',
    codeReprise: 'Your recovery code',
    installer: 'Install the app',
    iphone: 'The iPhone app is coming soon. Until then, keep your evening with the recovery code.',
    garderSansCompte: 'Your taste and tonight\'s ratings stay on this phone. To keep them in your journal, install the app and create your account.',
    iphoneSansCompte: 'The iPhone app is coming soon.',
    connexionPerdue: 'Lost the connection to the table.',
    versionComplete: 'Have a Chatmelier account? Open the full version',
    comptoirTitre: 'The glasses on the board',
    comptoirAide: 'Rate each glass in one tap: at the end, we\'ll know who liked what.',
    aLaDegustation: 'At the tasting',
    rejoindreDegustation: 'Join the tasting with my taste',
    degustationTitre: 'The wines to taste',
    notesCacheesAide: 'Rate each wine in one tap. Nobody sees the others\' ratings: the host reveals them at the end.',
    prefereDegustation: 'The table\'s favourite: {vin} ({notes}).',
    daccord: 'The one everyone agrees on: {vin} ({notes}).',
    quiAimeQuoi: 'Who liked what',
    prefere: 'The bar\'s favourite: {vin} ({notes}).',
    divise: 'The one that divides: {vin} ({notes}).',
    chacun: 'Everyone\'s favourite: {liste}.',
    changer: 'change',
    sur10: '{n} out of 10',
    glissezPourNoter: 'Move the slider to rate',
    couleursNoms: { Rouge: 'Red', Blanc: 'White', 'Rosé': 'Rosé', Bulles: 'Sparkling' },
    aversionsNoms: { tanin: 'Firm tannins', 'boisé': 'Heavy oak', acide: 'Sharp acidity', 'sucré': 'Sweet wines' },
    // Les cinq curseurs de l'app (V2.6), chacun entre ses deux bouts.
    // Le lexique sous les curseurs, en sensations de tous les jours (03/12) : le même que dans l'app.
    motsDuGout: "What do these words mean?",
    lexique: [["Dry or sweet", "The sugar you taste on your tongue. Dry: no more than unsweetened tea. Sweet: like stewed apples, or honey."], ["Soft or crisp", "What makes your mouth water. Crisp: like lemon zest or a green apple. Soft: smooth and mellow, like a ripe pear."], ["Light or full", "The weight in your mouth. Light: like skimmed milk. Full: like double cream."], ["Tannins", "What dries your mouth and grips your gums. Soft: barely. Firm: like over-brewed tea."], ["Oak", "What the oak barrel gives: vanilla, toast, a hint of smoke — like a golden brioche."]],
    curseurs: [['sweetness', 'Dry', 'Sweet'], ['acidity', 'Soft', 'Crisp'], ['body', 'Light', 'Full'], ['tannin', 'Soft tannins', 'Firm tannins'], ['oak', 'Unoaked', 'Oaky']],
    votrePlat: 'What you\'re eating (closest match)',
    platsNoms: { viande: '🥩 Red meat', poisson: '🐟 Fish, seafood', volaille: '🍗 Poultry, pork, veal', fromage: '🧀 Cheese', pates: '🍝 Pasta, risotto, pizza', dessert: '🍰 Dessert' },
  },
  es: {
    ageTitre: 'Chatmelier habla de vino',
    ageAide: 'Está reservado a las personas que tienen la edad legal para beber alcohol en su país.',
    ageOui: 'Tengo la edad legal',
    ageNon: 'No la tengo',
    ageRefus: 'Chatmelier está reservado a las personas que tienen la edad legal para beber alcohol. Te esperará.',
    ageRevenir: 'Volver',
    moderation: 'El abuso de alcohol es peligroso para la salud. Consúmelo con moderación.',
    codeTitre: 'Unirse a una mesa',
    codeAide: 'El código de seis caracteres que aparece en el teléfono del anfitrión.',
    codeOk: 'Unirse',
    introuvable: 'No se encuentra esta mesa o ya ha terminado. Comprueba el código con el anfitrión.',
    reseau: 'Sin red por ahora: inténtalo de nuevo en un momento.',
    tropDeConnexions: 'Demasiadas conexiones nuevas desde esta red (wifi de hotel, de avión…): inténtalo de nuevo en unos minutos, o con datos móviles.',
    serveurIndisponible: 'El servidor no ha respondido ({cause}): inténtalo de nuevo en un momento.',
    reessayer: 'Reintentar',
    titrePage: 'Chatmelier — En la mesa',
    tableDe: 'Mesa {code} — {restaurant}',
    tableSeule: 'Mesa {code}',
    aTable: 'En la mesa',
    auComptoir: 'En la barra',
    vosGoutsAideComptoir: 'Opcional: tus gustos aparecen junto a tu nombre.',
    rejoindreComptoir: 'Unirme a la barra con mis gustos',
    assisComptoir: 'Estás en la barra, {nom}.',
    personne: 'Todavía no se ha sentado nadie.',
    nePasBoire: 'no bebe',
    prenom: 'Tu nombre',
    vosGouts: 'Tus gustos, en veinte segundos',
    vosGoutsAide: 'Opcional: la mesa los tendrá en cuenta para elegir la botella.',
    couleurs: 'Colores que te gustan',
    aversions: 'Lo que no te gusta',
    rejoindre: 'Unirme a la mesa con mis gustos',
    justeMonPrenom: 'Solo mi nombre — ya diré mis gustos',
    jeNeBoisPas: 'Esta noche no bebo',
    assis: 'Estás en la mesa, {nom}.',
    assisSansGouts: 'Sin preferencias: la clasificación no tiene en cuenta tus gustos.',
    assisSansBoire: 'Esta noche no bebes: las botellas se eligen para los demás.',
    modifier: 'Indicar mis gustos',
    podiumTitre: 'Las tres botellas que mejor van a la mesa',
    podiumAttente: 'El anfitrión prepara la clasificación: aparecerá aquí en cuanto la publique.',
    accord: '{n} % de acuerdo',
    enDirect: 'En directo',
    leChoix: 'La elección de la mesa',
    leChoixCave: 'La botella de la mesa',
    budget: 'Presupuesto',
    piedInvite: 'El anfitrión confirma la botella; la valorarás después.',
    autresChoix: 'Otras opciones ({n})',
    vous: '(tú)',
    nouveau: 'Nuevo',
    arrive: '{nom} acaba de llegar a la mesa',
    ceSoirOnBoit: 'Esta noche bebemos',
    ceSoirOnOuvre: 'Esta noche abrimos',
    noterCeVin: 'Valorar este vino',
    mesGouts: 'Mis gustos y mi plato',
    nePasBoireLigne: 'No bebe esta noche',
    retourTable: 'Volver a la mesa',
    liquoreux: 'Dulce',
    devineUn: '≈: paladar aún estimado, {liste}. Sus afinidades siguen siendo prudentes y se afinan con cada vino valorado.',
    devinePlusieurs: '≈: paladares aún estimados, {liste}. Sus afinidades siguen siendo prudentes y se afinan con cada vino valorado.',
    connuA: '{nom} (conocido al {pct} %)',
    deuxBouteilles: 'Con dos botellas',
    choixTitre: 'Esta noche, la mesa eligió',
    noter: 'Anotarlo con un gesto',
    noterTitre: '{vin}, esta noche',
    noterAide: 'Un gesto basta: tu paladar lo tendrá en cuenta.',
    noterAideSansCompte: 'Un gesto basta: la nota se queda en este teléfono.',
    reprendriez: '¿Repetirías?',
    oui: 'Sí', peutEtre: 'Quizás', non: 'No',
    racheter: { yes: 'Lo repetiría.', maybe: 'Quizás lo repetiría.', no: 'No lo repetiría.' },
    enregistrer: 'Guardar',
    noteEchec: 'No se pudo guardar la nota: inténtalo de nuevo.',
    garderTitre: 'Guardar esta velada',
    garderAide: 'Tus gustos y tus notas de esta noche se guardan 30 días. Consérvalos con un código, para introducir en la app: Esta noche → Unirse a una mesa → «Tengo un código de recuperación».',
    garderBouton: 'Obtener mi código de recuperación',
    codeReprise: 'Tu código de recuperación',
    installer: 'Instalar la app',
    iphone: 'La app llegará pronto al iPhone. Mientras tanto, guarda tu velada con el código de recuperación.',
    garderSansCompte: 'Tus gustos y tus notas de esta noche se quedan en este teléfono. Para guardarlos en tu diario, instala la app y crea tu cuenta.',
    iphoneSansCompte: 'La app llegará pronto al iPhone.',
    connexionPerdue: 'Se perdió la conexión con la mesa.',
    versionComplete: '¿Tienes una cuenta de Chatmelier? Abrir la versión completa',
    comptoirTitre: 'Las copas de la pizarra',
    comptoirAide: 'Puntúa cada copa con un gesto: al final sabremos a quién le gustó qué.',
    aLaDegustation: 'En la cata',
    rejoindreDegustation: 'Unirme a la cata con mis gustos',
    degustationTitre: 'Los vinos de la cata',
    notesCacheesAide: 'Puntúa cada vino con un gesto. Nadie ve las notas de los demás: el anfitrión las revela al final.',
    prefereDegustation: 'El favorito de la mesa: {vin} ({notes}).',
    daccord: 'El que pone a todos de acuerdo: {vin} ({notes}).',
    quiAimeQuoi: 'A quién le gustó qué',
    prefere: 'El favorito de la barra: {vin} ({notes}).',
    divise: 'El que divide: {vin} ({notes}).',
    chacun: 'El favorito de cada uno: {liste}.',
    changer: 'cambiar',
    sur10: '{n} sobre 10',
    glissezPourNoter: 'Toca el cursor para puntuar',
    couleursNoms: { Rouge: 'Tinto', Blanc: 'Blanco', 'Rosé': 'Rosado', Bulles: 'Espumoso' },
    aversionsNoms: { tanin: 'Taninos duros', 'boisé': 'Madera marcada', acide: 'Acidez viva', 'sucré': 'Vinos dulces' },
    // Les cinq curseurs de l'app (V2.6), chacun entre ses deux bouts.
    // Le lexique sous les curseurs, en sensations de tous les jours (03/12) : le même que dans l'app.
    motsDuGout: "¿Qué quieren decir estas palabras?",
    lexique: [["Seco o dulce", "El azúcar que notas en la lengua. Seco: como un té sin azúcar. Dulce: como una compota, o miel."], ["Redondo o vivo", "Lo que te hace salivar. Vivo: como la piel de limón o una manzana verde. Redondo: suave y untuoso, como una pera madura."], ["Ligero o potente", "El peso en la boca. Ligero: como la leche desnatada. Potente: como la nata."], ["Taninos", "Lo que seca la boca y se agarra a las encías. Suaves: apenas. Firmes: como un té demasiado reposado."], ["Madera", "Lo que da la barrica de roble: vainilla, pan tostado, un toque ahumado, como un bollo dorado."]],
    curseurs: [['sweetness', 'Seco', 'Dulce'], ['acidity', 'Redondo', 'Vivo'], ['body', 'Ligero', 'Potente'], ['tannin', 'Taninos suaves', 'Taninos firmes'], ['oak', 'Sin madera', 'Madera']],
    votrePlat: 'Lo que vas a comer (lo más parecido)',
    platsNoms: { viande: '🥩 Carne roja', poisson: '🐟 Pescado, marisco', volaille: '🍗 Ave, cerdo, ternera', fromage: '🧀 Quesos', pates: '🍝 Pasta, risotto, pizza', dessert: '🍰 Postre' },
  },
  it: {
    ageTitre: 'Chatmelier parla di vino',
    ageAide: 'È riservato a chi ha l\'età legale per bere alcolici nel proprio Paese.',
    ageOui: 'Ho l\'età legale',
    ageNon: 'Non ce l\'ho',
    ageRefus: 'Chatmelier è riservato a chi ha l\'età legale per bere alcolici. Ti aspetterà.',
    ageRevenir: 'Indietro',
    moderation: 'L\'abuso di alcol è pericoloso per la salute. Bevi responsabilmente.',
    codeTitre: 'Unisciti a un tavolo',
    codeAide: 'Il codice di sei caratteri mostrato sul telefono di chi ospita.',
    codeOk: 'Unisciti',
    introuvable: 'Questo tavolo non esiste o è terminato. Controlla il codice con chi ospita.',
    reseau: 'Nessuna rete per ora: riprova tra un momento.',
    tropDeConnexions: 'Troppe nuove connessioni da questa rete (wifi d\'hotel, d\'aereo…): riprova tra qualche minuto, o con i dati mobili.',
    serveurIndisponible: 'Il server non ha risposto ({cause}): riprova tra un momento.',
    reessayer: 'Riprova',
    titrePage: 'Chatmelier — A tavola',
    tableDe: 'Tavolo {code} — {restaurant}',
    tableSeule: 'Tavolo {code}',
    aTable: 'A tavola',
    auComptoir: 'Al bancone',
    vosGoutsAideComptoir: 'Facoltativo: i tuoi gusti compaiono accanto al tuo nome.',
    rejoindreComptoir: 'Unisciti al bancone con i miei gusti',
    assisComptoir: 'Sei al bancone, {nom}.',
    personne: 'Non si è ancora seduto nessuno.',
    nePasBoire: 'non beve',
    prenom: 'Il tuo nome',
    vosGouts: 'I tuoi gusti, in venti secondi',
    vosGoutsAide: 'Facoltativo: il tavolo ne terrà conto per scegliere la bottiglia.',
    couleurs: 'I colori che ami',
    aversions: 'Quello che non ti piace',
    rejoindre: 'Unisciti al tavolo con i miei gusti',
    justeMonPrenom: 'Solo il mio nome — i gusti li dirò dopo',
    jeNeBoisPas: 'Stasera non bevo',
    assis: 'Sei a tavola, {nom}.',
    assisSansGouts: 'Nessuna preferenza: la classifica non tiene conto dei tuoi gusti.',
    assisSansBoire: 'Stasera non bevi: le bottiglie si scelgono per gli altri.',
    modifier: 'Indica i miei gusti',
    podiumTitre: 'Le tre bottiglie più adatte al tavolo',
    podiumAttente: 'Chi ospita sta preparando la classifica: comparirà qui appena pubblicata.',
    accord: '{n}% di affinità',
    enDirect: 'In diretta',
    leChoix: 'La scelta del tavolo',
    leChoixCave: 'La bottiglia del tavolo',
    budget: 'Budget',
    piedInvite: 'Chi ospita conferma la bottiglia; la valuterai dopo.',
    autresChoix: 'Altre scelte ({n})',
    vous: '(tu)',
    nouveau: 'Nuovo',
    arrive: 'Nuovo arrivo a tavola: {nom}',
    ceSoirOnBoit: 'Stasera beviamo',
    ceSoirOnOuvre: 'Stasera apriamo',
    noterCeVin: 'Vota questo vino',
    mesGouts: 'I miei gusti e il mio piatto',
    nePasBoireLigne: 'Stasera non beve',
    retourTable: 'Torna al tavolo',
    liquoreux: 'Dolce',
    devineUn: '≈: palato ancora stimato, {liste}. Le sue affinità restano prudenti e si precisano a ogni vino votato.',
    devinePlusieurs: '≈: palati ancora stimati, {liste}. Le loro affinità restano prudenti e si precisano a ogni vino votato.',
    connuA: '{nom} (conosciuto al {pct}%)',
    deuxBouteilles: 'Con due bottiglie',
    choixTitre: 'Stasera il tavolo ha scelto',
    noter: 'Votalo con un gesto',
    noterTitre: '{vin}, stasera',
    noterAide: 'Basta un gesto: il tuo palato ne terrà conto.',
    noterAideSansCompte: 'Basta un gesto: il voto resta su questo telefono.',
    reprendriez: 'Lo riprenderesti?',
    oui: 'Sì', peutEtre: 'Forse', non: 'No',
    racheter: { yes: 'Lo riprenderei.', maybe: 'Forse lo riprenderei.', no: 'Non lo riprenderei.' },
    enregistrer: 'Salva',
    noteEchec: 'Non è stato possibile salvare il voto: riprova.',
    garderTitre: 'Conserva questa serata',
    garderAide: 'I tuoi gusti e i voti di stasera ti aspettano per 30 giorni. Conservali con un codice da inserire nell\'app: Stasera → Unisciti a un tavolo → «Ho un codice di recupero».',
    garderBouton: 'Ottieni il mio codice di recupero',
    codeReprise: 'Il tuo codice di recupero',
    installer: 'Installa l\'app',
    iphone: 'L\'app arriverà presto su iPhone. Nel frattempo, conserva la serata con il codice di recupero.',
    garderSansCompte: 'I tuoi gusti e i voti di stasera restano su questo telefono. Per conservarli nel tuo diario, installa l\'app e crea il tuo account.',
    iphoneSansCompte: 'L\'app arriverà presto su iPhone.',
    connexionPerdue: 'Connessione con il tavolo persa.',
    versionComplete: 'Hai un account Chatmelier? Apri la versione completa',
    comptoirTitre: 'I calici della lavagna',
    comptoirAide: 'Vota ogni calice con un gesto: alla fine sapremo a chi è piaciuto cosa.',
    aLaDegustation: 'Alla degustazione',
    rejoindreDegustation: 'Unisciti alla degustazione con i miei gusti',
    degustationTitre: 'I vini da degustare',
    notesCacheesAide: 'Vota ogni vino con un gesto. Nessuno vede i voti degli altri: chi ospita li rivela alla fine.',
    prefereDegustation: 'Il preferito della tavola: {vin} ({notes}).',
    daccord: 'Quello che mette tutti d\'accordo: {vin} ({notes}).',
    quiAimeQuoi: 'A chi è piaciuto cosa',
    prefere: 'Il preferito del bancone: {vin} ({notes}).',
    divise: 'Quello che divide: {vin} ({notes}).',
    chacun: 'Il preferito di ciascuno: {liste}.',
    changer: 'cambia',
    sur10: '{n} su 10',
    glissezPourNoter: 'Tocca il cursore per votare',
    couleursNoms: { Rouge: 'Rosso', Blanc: 'Bianco', 'Rosé': 'Rosato', Bulles: 'Bollicine' },
    aversionsNoms: { tanin: 'Tannini duri', 'boisé': 'Legno marcato', acide: 'Acidità spiccata', 'sucré': 'Vini dolci' },
    // Les cinq curseurs de l'app (V2.6), chacun entre ses deux bouts.
    // Le lexique sous les curseurs, en sensations de tous les jours (03/12) : le même que dans l'app.
    motsDuGout: "Cosa vogliono dire queste parole?",
    lexique: [["Secco o dolce", "Lo zucchero che senti sulla lingua. Secco: come un tè senza zucchero. Dolce: come una composta, o il miele."], ["Morbido o vivace", "Ciò che fa salivare. Vivace: come la scorza di limone o una mela verde. Morbido: dolce e scorrevole, come una pera matura."], ["Leggero o potente", "Il peso in bocca. Leggero: come il latte scremato. Potente: come la panna."], ["Tannini", "Ciò che asciuga la bocca e si aggrappa alle gengive. Morbidi: appena. Decisi: come un tè lasciato in infusione troppo a lungo."], ["Legno", "Ciò che dà la botte di rovere: vaniglia, pane tostato, un tocco affumicato, come una brioche dorata."]],
    curseurs: [['sweetness', 'Secco', 'Dolce'], ['acidity', 'Morbido', 'Vivace'], ['body', 'Leggero', 'Potente'], ['tannin', 'Tannini morbidi', 'Tannini decisi'], ['oak', 'Senza legno', 'Legno']],
    votrePlat: 'Cosa mangi (il più vicino)',
    platsNoms: { viande: '🥩 Carne rossa', poisson: '🐟 Pesce, frutti di mare', volaille: '🍗 Pollame, maiale, vitello', fromage: '🧀 Formaggi', pates: '🍝 Pasta, risotto, pizza', dessert: '🍰 Dolce' },
  },
};
const T = TEXTES[LANGUE];
document.title = T.titrePage;

/** Un texte de la langue, avec ses {marques} remplies. */
function t(cle, valeurs = {}) {
  const brut = T[cle] ?? TEXTES.en[cle] ?? cle;
  return String(brut).replace(/\{(\w+)\}/g, (_, k) => (k in valeurs ? String(valeurs[k]) : `{${k}}`));
}

// Les archétypes sont rangés en français (la valeur du moteur de consensus) et lus dans la
// langue du lecteur.
const ARCHETYPES = {
  'Curieux & Éclectique': { en: 'Curious & eclectic', es: 'Curioso y ecléctico', it: 'Curioso ed eclettico' },
  // Les étiquettes de l'app : un hôte peut les porter, un invité doit les lire dans sa langue.
  'Amateur de Grands Rouges Puissants': { en: 'Lover of big, powerful reds', es: 'Amante de los grandes tintos potentes', it: 'Amante dei grandi rossi potenti' },
  'Adepte de Minéralité & Fraîcheur Droite': { en: 'Mineral & crisp lover', es: 'Adepto de la mineralidad y el frescor recto', it: 'Fan di mineralità e freschezza dritta' },
  'Palais Friand & Fruit Croquant': { en: 'Crunchy-fruit lover', es: 'Paladar goloso y de fruta crujiente', it: 'Palato goloso e frutto croccante' },
  'Amateur de Vins Épicés & Singuliers': { en: 'Spicy & singular wines lover', es: 'Amante de los vinos especiados y singulares', it: 'Amante dei vini speziati e singolari' },
  'Amateur de Rouges': { en: 'Red wine lover', es: 'Amante de los tintos', it: 'Amante dei rossi' },
  'Amateur de Blancs': { en: 'White wine lover', es: 'Amante de los blancos', it: 'Amante dei bianchi' },
  'Amateur de Rosés': { en: 'Rosé lover', es: 'Amante de los rosados', it: 'Amante dei rosati' },
  'Amateur de Bulles': { en: 'Sparkling wine lover', es: 'Amante de los espumosos', it: 'Amante delle bollicine' },
  'Grands Rouges Puissants': { en: 'Big, powerful reds', es: 'Grandes tintos potentes', it: 'Grandi rossi potenti' },
  'Blancs Minéraux & Tendus': { en: 'Taut, mineral whites', es: 'Blancos minerales y tensos', it: 'Bianchi minerali e tesi' },
  'Rouges Fruits Croquants': { en: 'Crunchy fruity reds', es: 'Tintos de fruta crujiente', it: 'Rossi dal frutto croccante' },
  'Blancs tendres ou doux': { en: 'Off-dry and sweet whites', es: 'Blancos semisecos o dulces', it: 'Bianchi amabili o dolci' },
  'Aversion aux tanins durs': { en: 'Dislikes firm tannins', es: 'Aversión a los taninos duros', it: 'Avversione ai tannini duri' },
  'Sans préférences déclarées': { en: 'No stated preferences', es: 'Sin preferencias indicadas', it: 'Nessuna preferenza indicata' },
  'Ne boit pas ce soir': { en: 'Not drinking tonight', es: 'No bebe esta noche', it: 'Stasera non beve' },
};
// Dans les deux sens (03/12) : la clé française, ou un libellé déjà traduit par l'app d'un convive.
const VERS_LA_CLE = new Map(Object.entries(ARCHETYPES).flatMap(([cle, tr]) => Object.values(tr).map((v) => [v, cle])));
const archetypeLu = (a) => {
  const cle = ARCHETYPES[a] ? a : (VERS_LA_CLE.get(a) ?? a);
  return LANGUE === 'fr' ? cle : (ARCHETYPES[cle]?.[LANGUE] ?? a);
};

// ---------------------------------------------------------------------------
// Session anonyme, ouverte au premier geste (rejoindre), gardée dans ce navigateur.
// ---------------------------------------------------------------------------
const CLE_SESSION = 'chatmelier.table.session.v1';

function lireSession() {
  try { return JSON.parse(localStorage.getItem(CLE_SESSION) || 'null'); } catch { return null; }
}
function garderSession(s) {
  try { localStorage.setItem(CLE_SESSION, JSON.stringify(s)); } catch { /* navigation privée */ }
}

function depuisReponseAuth(r) {
  return {
    access_token: r.access_token,
    refresh_token: r.refresh_token,
    expires_at: r.expires_at || Math.floor(Date.now() / 1000) + (r.expires_in || 3600),
    user_id: r.user?.id,
  };
}

async function auth(chemin, corps) {
  const res = await fetch(`${API}/auth/v1/${chemin}`, {
    method: 'POST',
    headers: { apikey: CLE, 'Content-Type': 'application/json' },
    body: JSON.stringify(corps),
  });
  if (!res.ok) {
    let code = '';
    try { code = (await res.json())?.error_code || ''; } catch { /* corps illisible */ }
    throw new Error(`auth ${res.status}${code ? ` ${code}` : ''}`);
  }
  return depuisReponseAuth(await res.json());
}

// Les connexions anonymes peuvent être coupées côté Supabase (relevé le 09/10 : refusées
// depuis au moins le 29/09, et tout invité arrivé sur un navigateur neuf restait à la
// porte). La page rejoint alors la table avec la clé publique, ce que join_table_session
// accepte ; seul ce qui demande un compte (journal, code de reprise, mesure) se tait. Le
// refus est retenu six heures, pour ne pas redemander à chaque geste.
const CLE_SANS_SESSION = 'chatmelier.table.sans-session.v1';
class SansSession extends Error {}
function sessionsRefusees() {
  try { return Date.now() < Number(localStorage.getItem(CLE_SANS_SESSION) || 0); } catch { return false; }
}
function retenirLeRefus() {
  try { localStorage.setItem(CLE_SANS_SESSION, String(Date.now() + 6 * 3600 * 1000)); } catch { /* navigation privée */ }
}

/** Une session valide, anonyme au besoin. */
async function session() {
  let s = lireSession();
  const maintenant = Math.floor(Date.now() / 1000);
  if (s && s.expires_at - 60 > maintenant) return s;
  if (s?.refresh_token) {
    try {
      s = await auth('token?grant_type=refresh_token', { refresh_token: s.refresh_token });
      garderSession(s);
      return s;
    } catch { /* jeton périmé : nouvelle session */ }
  }
  if (sessionsRefusees()) throw new SansSession('sans_session');
  try {
    s = await auth('signup', { data: {} });
  } catch (e) {
    const message = String(e?.message);
    // 422 : sessions anonymes coupées ; 400 : refusées (réglage, captcha) — retenu six heures.
    // 429 : trop de connexions depuis ce réseau (Wi-Fi d'hôtel) — pour cette fois. La table se
    // rejoint quand même, avec la clé publique (audit 1.3).
    if (/^auth (422|400)/.test(message)) {
      retenirLeRefus();
      throw new SansSession('sans_session');
    }
    if (/^auth 429/.test(message)) throw new SansSession('sans_session');
    throw e;
  }
  garderSession(s);
  return s;
}

class ErreurServeur extends Error {
  constructor(statut, message) { super(message); this.statut = statut; }
}

/** Appelle une fonction SQL. `connecte` : avec la session de l'invité. */
async function rpc(fonction, parametres = {}, { connecte = false } = {}) {
  // La clé publique (sb_publishable_…) n'est pas un jeton : seule une session va en « Bearer ».
  let jeton = null;
  if (connecte) {
    try {
      jeton = (await session()).access_token;
    } catch (e) {
      if (!(e instanceof SansSession)) throw e;
    }
  }
  const res = await fetch(`${API}/rest/v1/rpc/${fonction}`, {
    method: 'POST',
    headers: { apikey: CLE, 'Content-Type': 'application/json', ...(jeton ? { Authorization: `Bearer ${jeton}` } : {}) },
    body: JSON.stringify(parametres),
  });
  const texte = await res.text();
  if (!res.ok) throw new ErreurServeur(res.status, texte);
  return texte ? JSON.parse(texte) : null;
}

/**
 * Pourquoi la page n'a pas pu rejoindre ou lire la table, en clair, et dans les journaux
 * de la console (05/10 : Gianpaolo voyait « pas de réseau », et rien n'était écrit nulle part).
 */
function causeDe(e) {
  const message = String(e?.message || e || '');
  if (message.includes('table_introuvable')) return { erreur: 'introuvable', detail: null };
  if (/^auth 429/.test(message)) return { erreur: 'tropDeConnexions', detail: 'auth 429' };
  if (/^auth \d+/.test(message)) return { erreur: 'serveurIndisponible', detail: message };
  if (e instanceof ErreurServeur) return { erreur: 'serveurIndisponible', detail: `HTTP ${e.statut}` };
  return { erreur: 'reseau', detail: message.slice(0, 120) || null };
}

function noterLEchec(etape, e, cause) {
  // Clé publique seule : la page peut journaliser même sans session (politique d'insertion anon).
  fetch(`${API}/rest/v1/app_diagnostic_logs`, {
    method: 'POST',
    headers: { apikey: CLE, 'Content-Type': 'application/json', Prefer: 'return=minimal' },
    body: JSON.stringify({
      tag: 'TABLE_WEB', level: 'warning', platform: 'web', app_version: 'page-table-1',
      message: `${etape} impossible (${etat.code || 'sans code'}) : ${cause.erreur}${cause.detail ? ` — ${cause.detail}` : ''}`,
      error_details: String(e?.message || e || '').slice(0, 500),
      metadata: { langue: LANGUE, en_ligne: navigator.onLine },
    }),
  }).catch(() => { /* sans réseau, rien ne part : c'est justement le cas à décrire */ });
}

async function inserer(table, ligne) {
  const s = await session();
  const res = await fetch(`${API}/rest/v1/${table}`, {
    method: 'POST',
    headers: {
      apikey: CLE,
      Authorization: `Bearer ${s.access_token}`,
      'Content-Type': 'application/json',
      Prefer: 'return=minimal',
    },
    body: JSON.stringify(ligne),
  });
  if (!res.ok) throw new ErreurServeur(res.status, await res.text());
}

/** Faux quand la ligne n'est pas à cette session (son compte anonyme a changé) : il faut alors l'écrire. */
async function renoterAuJournal(id, note) {
  const s = await session();
  const res = await fetch(`${API}/rest/v1/tasting_log?id=eq.${encodeURIComponent(id)}&select=id`, {
    method: 'PATCH',
    headers: {
      apikey: CLE,
      Authorization: `Bearer ${s.access_token}`,
      'Content-Type': 'application/json',
      Prefer: 'return=representation',
    },
    body: JSON.stringify({ rating: note, rating_scale: 10 }),
  });
  if (!res.ok) throw new ErreurServeur(res.status, await res.text());
  return (await res.json()).length > 0;
}

/** Ce qui mène un invité web jusqu'à l'app (J6), sans donnée personnelle. */
function noterEvenement(type) {
  if (sessionsRefusees()) return;
  inserer('evenements_croissance', {
    type, source: 'page_invite', table_code: etat.code, plateforme: 'web', app_version: 'page-table-1',
  }).catch(() => { /* la mesure ne bloque jamais la soirée */ });
}

// ---------------------------------------------------------------------------
// L'état de la page
// ---------------------------------------------------------------------------
const params = new URLSearchParams(location.search);
const etat = {
  // Les actions réseau en cours, par groupe de boutons (03/12) : le verrou survit au sondage des 6 s, qui
  // redessine l'écran et créait des boutons neufs, déverrouillés.
  enCours: new Set(),
  code: (params.get('t') || params.get('table') || '').trim().toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6),
  restaurant: '',
  convives: [],
  resultat: null,
  choix: [],
  erreur: null,
  detail: null,
  modeProfil: false,
  // Les points de départ de l'app (PalaisSaisi.departs) ; seul un curseur touché dit quelque chose.
  palais: { sweetness: 1.5, acidity: 5.5, body: 5, tannin: 5, oak: 3 },
  touches: new Set(),
  couleurs: new Set(),
  aversions: new Set(),
  // Ce qu'il mange ce soir (R4) : une seule catégorie, ou rien.
  plat: null,
  noteEnCours: null,
  // Au comptoir : la note réglée et pas encore enregistrée, par vin ; et la dernière fois qu'un curseur a bougé.
  notesEnCours: {},
  curseurTouche: 0,
  curseurTenu: false,
  codeReprise: null,
  connexionPerdue: false,
  sansCarte: false,
  menu: null,
  prenomSaisi: '',
  empreinte: null,
  empreinteDuChoix: null,
  // « Autres choix » ouverts : ils le restent d'un dessin à l'autre.
  autresOuverts: false,
  // Les arrivées (02/12) : les prénoms déjà lus (null avant la première lecture), l'heure de chaque
  // arrivée, le bandeau, et la bouteille montrée en dernier (pour animer son changement).
  connus: null,
  arrivees: new Map(),
  minuteursDArrivee: [],
  annonce: null,
  dernierHeros: null,
};

const CLE_NOM = () => `chatmelier.table.${etat.code}.nom`;
const CLE_MODE = () => `chatmelier.table.${etat.code}.mode`;
const CLE_NOTES = () => `chatmelier.table.${etat.code}.notes`;
const CLE_PROFIL = () => `chatmelier.table.${etat.code}.profil`;
const lire = (cle, defaut) => { try { return JSON.parse(localStorage.getItem(cle)) ?? defaut; } catch { return defaut; } };
const ecrire = (cle, v) => { try { localStorage.setItem(cle, JSON.stringify(v)); } catch { /* rien */ } };

// ---------------------------------------------------------------------------
// Le petit DOM : des éléments construits, jamais du HTML assemblé avec des données
// (les prénoms et les noms de vins viennent d'ailleurs).
// ---------------------------------------------------------------------------
function el(balise, attributs = {}, ...enfants) {
  const n = document.createElement(balise);
  for (const [k, v] of Object.entries(attributs)) {
    if (v === undefined || v === null || v === false) continue;
    if (k.startsWith('on')) n.addEventListener(k.slice(2), v);
    else if (k === 'class') n.className = v;
    else n.setAttribute(k, v === true ? '' : String(v));
  }
  for (const e of enfants.flat()) {
    if (e === null || e === undefined || e === false) continue;
    n.append(e instanceof Node ? e : document.createTextNode(String(e)));
  }
  return n;
}

// Une action réseau à la fois par bouton (03/12) : verrouillé, un anneau doré, et le verrou tombe à la fin
// (même en erreur). Zéro double envoi, zéro clic mort.
async function avecAttente(bouton, action, groupe = null) {
  if (bouton?.getAttribute('aria-busy') === 'true') return undefined;
  if (groupe && etat.enCours.has(groupe)) return undefined;
  if (groupe) {
    etat.enCours.add(groupe);
    // Tout le groupe se verrouille (« Enregistrer » d'un verre, les trois façons de s'asseoir) ; seul le
    // bouton touché porte l'anneau.
    document.querySelectorAll('[data-groupe]').forEach((b) => { if (b.dataset.groupe === groupe) b.disabled = true; });
  }
  if (bouton) { bouton.setAttribute('aria-busy', 'true'); bouton.disabled = true; }
  try {
    return await action();
  } finally {
    if (groupe) {
      etat.enCours.delete(groupe);
      document.querySelectorAll('[data-groupe]').forEach((b) => { if (b.dataset.groupe === groupe && b !== bouton) b.disabled = false; });
    }
    if (bouton?.isConnected) { bouton.removeAttribute('aria-busy'); bouton.disabled = false; }
  }
}

// Un bouton d'un groupe, créé verrouillé si le groupe travaille encore (un sondage l'a redessiné).
const occupe = (groupe) => etat.enCours.has(groupe);

const racine = document.getElementById('app');
function afficher(...blocs) {
  racine.replaceChildren(...blocs.flat().filter(Boolean), el('p', { class: 'moderation' }, t('moderation')));
}

// La porte de l'âge, avant tout vin, comme dans l'app (audit 1.3) : la réponse reste sur ce navigateur.
const CLE_AGE = 'chatmelier.table.age.v1';
function ecranAge() {
  const refuse = lire(CLE_AGE, null) === 'non';
  afficher(el('section', { class: 'carte' },
    el('h1', {}, t('ageTitre')),
    el('p', {}, t(refuse ? 'ageRefus' : 'ageAide')),
    refuse
      ? el('button', { class: 'lien', onclick: () => { ecrire(CLE_AGE, null); rendre(); } }, t('ageRevenir'))
      : [el('button', { class: 'principal', onclick: () => { ecrire(CLE_AGE, 'oui'); rendre(); } }, t('ageOui')),
        el('button', { class: 'lien', onclick: () => { ecrire(CLE_AGE, 'non'); rendre(); } }, t('ageNon'))]));
}
function remplacer(id, noeud) { document.getElementById(id)?.replaceWith(noeud); }

// ---------------------------------------------------------------------------
// Les écrans
// ---------------------------------------------------------------------------
function ecranCode() {
  const champ = el('input', { type: 'text', class: 'code', maxlength: 6, autocomplete: 'off', 'aria-label': t('codeTitre') });
  const aller = () => {
    const c = champ.value.trim().toUpperCase();
    if (c.length === 6) location.search = `?t=${encodeURIComponent(c)}`;
  };
  champ.addEventListener('keydown', (e) => { if (e.key === 'Enter') aller(); });
  afficher(
    el('h1', {}, t('codeTitre')),
    el('section', { class: 'carte' }, el('p', { class: 'discret' }, t('codeAide')), champ,
      el('button', { class: 'principal', onclick: aller }, t('codeOk'))),
  );
}

function ecranErreur() {
  afficher(
    el('h1', {}, t('codeTitre')),
    el('section', { class: 'carte' },
      el('p', {}, etat.erreur === 'introuvable' ? t('introuvable')
        : etat.erreur === 'tropDeConnexions' ? t('tropDeConnexions')
        : etat.erreur === 'serveurIndisponible' ? t('serveurIndisponible', { cause: etat.detail || '?' })
        : t('reseau')),
      el('button', { class: 'secondaire', onclick: () => location.reload() }, t('reessayer'))),
  );
}

// ---------------------------------------------------------------------------
// La table en quatre temps (maquette validée par Flavien le 02/12) : le même écran que l'app.
// Le choix de la table en haut, « À table (n) », puis « Ce soir, on boit » une fois la bouteille prise.
// ---------------------------------------------------------------------------
const COULEURS_DU_JOURNAL = { red: 'Rouge', white: 'Blanc', rose: 'Rosé', sparkling: 'Bulles', dessert: 'Liquoreux' };

function blocAnnonce() {
  return el('div', { id: 'annonce', role: 'status' },
    etat.annonce ? el('div', { class: 'arrivee-bandeau' }, el('span', { 'aria-hidden': 'true' }, '👋'), etat.annonce) : null);
}

/** Un convive arrive : bandeau ~3 s et vibration, halo doré ~1,5 s, « Nouveau » ~4 s. */
function annoncerLArrivee(nom) {
  etat.arrivees.set(nom.toLowerCase(), Date.now());
  etat.annonce = t('arrive', { nom });
  // Le navigateur ne vibre qu'après un premier toucher de la page : sans lui, on ne demande pas.
  try { if (navigator.userActivation?.hasBeenActive !== false) navigator.vibrate?.(80); } catch { /* refusé : rien */ }
  for (const m of etat.minuteursDArrivee) clearTimeout(m);
  etat.minuteursDArrivee = [1500, 3000, 4000].map((ms) => setTimeout(() => {
    if (ms === 3000) etat.annonce = null;
    redessinerLaTable();
  }, ms));
}

/** Seulement le bandeau et « À table » : ni le formulaire en cours, ni les « Autres choix » ouverts (03/12). */
function redessinerLaTable() {
  remplacer('annonce', blocAnnonce());
  remplacer('convives', blocATable());
}

function blocATable() {
  const moi = (lire(CLE_NOM(), '') || '').toLowerCase();
  const maintenant = Date.now();
  return el('section', { class: 'carte', id: 'convives' },
    el('h2', {}, `${t(estUnComptoir() ? motDuComptoir('auComptoir', 'aLaDegustation') : 'aTable')} (${etat.convives.length})`),
    etat.convives.length === 0
      ? el('p', { class: 'discret' }, t('personne'))
      : el('div', { class: 'lignes' }, etat.convives.map((c) => {
          const estMoi = moi !== '' && c.nom.toLowerCase() === moi;
          const depuis = maintenant - (etat.arrivees.get(c.nom.toLowerCase()) ?? -Infinity);
          const plat = c.plat && T.platsNoms[c.plat] ? T.platsNoms[c.plat].split(' ')[0] : '·';
          const contenu = [
            el('span', { class: 'avatar', 'aria-hidden': 'true' }, c.nom.slice(0, 1).toUpperCase()),
            el('span', { class: 'qui' },
              el('span', { class: 'nom-convive' }, c.nom, estMoi ? ` ${t('vous')}` : '',
                depuis < 4000 ? el('span', { class: 'nouveau' }, t('nouveau')) : null),
              el('small', {}, c.neBoitPas ? t('nePasBoireLigne') : (c.archetype ? archetypeLu(c.archetype) : ''))),
            el('span', { class: 'plat', 'aria-hidden': 'true' }, plat),
          ];
          const classe = `ligne-convive${estMoi ? ' moi' : ''}${depuis < 1500 ? ' halo' : ''}${depuis < 600 ? ' entree' : ''}`;
          // Sa propre ligne ouvre « Mes goûts et mon plat ».
          return estMoi
            ? el('button', { class: classe, title: t('mesGouts'), onclick: () => { etat.modeProfil = true; rendre(); } }, contenu)
            : el('div', { class: classe }, contenu);
        })),
  );
}

function detailsDuVin(v) {
  const cle = COULEURS_DU_JOURNAL[v.couleur];
  const couleur = cle === 'Liquoreux' ? t('liquoreux') : (T.couleursNoms[cle] || null);
  return [couleur, v.producteur].filter(Boolean).join(' · ');
}

/** Le choix de la table : la bouteille que l'hôte a calculée et publiée, les autres repliées. */
function blocLeChoix() {
  const moi = lire(CLE_NOM(), '');
  const podium = etat.resultat?.podium || [];
  const cave = etat.menu?.cave === true;
  if (podium.length === 0) {
    return el('div', { id: 'podium', class: 'pile' },
      el('section', { class: 'carte' }, el('h2', {}, t(cave ? 'leChoixCave' : 'leChoix')), el('p', { class: 'discret' }, t('podiumAttente'))));
  }
  const [heros, ...autres] = podium;
  const change = etat.dernierHeros !== null && etat.dernierHeros !== heros.cle;
  etat.dernierHeros = heros.cle;
  const paire = etat.resultat.paire
    ? el('section', { class: 'carte or' },
        el('h2', {}, `🍷🍷 ${t('deuxBouteilles')}`), el('p', {}, etat.resultat.paire.phrases?.[LANGUE] || etat.resultat.paire.phrase))
    : null;
  const vin = (v, grand) => [
    el('div', { class: 'titre' },
      el('span', { class: grand ? 'nom grand' : 'nom' }, `${v.nom}${v.millesime && !String(v.nom).includes(String(v.millesime)) ? ` ${v.millesime}` : ''}`),
      v.prix ? el('span', { class: 'prix' }, v.prix) : null),
    detailsDuVin(v) ? el('span', { class: 'discret' }, detailsDuVin(v)) : null,
    el('span', { class: 'accord' }, t('accord', { n: v.accord })),
    el('p', {}, v.raisons?.[LANGUE] || v.raison || ''),
    el('div', { class: 'scores' }, Object.entries(v.scores || {}).map(([nom, s]) => el('span', {
      class: `score${nom === moi ? ' moi' : ''}`,
    }, `${nom} `, el('b', {}, `${s}`)))),
  ];
  const n = autres.length + (paire ? 1 : 0);
  const budget = typeof etat.resultat?.budget === 'string' && etat.resultat.budget.trim() ? etat.resultat.budget.trim() : null;
  return el('div', { id: 'podium', class: 'pile' },
    el('div', {},
      el('div', { class: 'titre' },
        el('p', { class: 'surtitre' }, t(cave ? 'leChoixCave' : 'leChoix')),
        budget ? el('span', { class: 'accord' }, `${t('budget')} ${budget}`) : null),
      el('section', { class: `carte or vin heros${change ? ' change' : ''}` }, vin(heros, true),
        el('p', { class: 'pied' }, t('piedInvite')))),
    n ? el('details', { class: 'autres', open: etat.autresOuverts, ontoggle: (e) => { etat.autresOuverts = e.currentTarget.open; } },
      el('summary', {}, t('autresChoix', { n })),
      el('div', { class: 'pile' }, autres.map((v) => el('section', { class: 'carte vin' }, vin(v, false))), paire)) : null,
  );
}

/**
 * La courbe de goût que raconte un curseur, en SVG (comme dans l'app, `CourbeDeGout.depuisLePalais`) : plus c'est
 * haut, plus on aime. Pâle tant qu'on n'a pas touché le curseur.
 */
function courbeDeGout(prefere, dit) {
  const ns = 'http://www.w3.org/2000/svg';
  const [l, h] = [100, 24];
  const [sommet, pente] = dit ? [1.25, 0.8] : [0.55, 0.45];
  const brutes = Array.from({ length: 41 }, (_, k) => 1 / (1 + Math.exp(-(sommet - pente * Math.abs(k / 4 - prefere)) / 0.6)));
  const points = brutes.map((_, k) => {
    // Le même lissage que l'app : un sommet arrondi, pas une pointe.
    let [somme, total] = [0, 0];
    [1, 4, 6, 4, 1].forEach((poids, d) => {
      const v = brutes[k + d - 2];
      if (v !== undefined) { somme += poids * v; total += poids; }
    });
    return `${(l * k / 40).toFixed(1)},${(h - 1 - (somme / total) * (h - 3)).toFixed(1)}`;
  }).join(' ');
  const svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('viewBox', `0 0 ${l} ${h}`);
  svg.setAttribute('preserveAspectRatio', 'none');
  svg.setAttribute('class', 'courbe');
  svg.setAttribute('aria-hidden', 'true');
  const aire = document.createElementNS(ns, 'polygon');
  aire.setAttribute('points', `0,${h} ${points} ${l},${h}`);
  aire.setAttribute('fill', '#D4AF37');
  aire.setAttribute('fill-opacity', dit ? '0.38' : '0.10');
  const trait = document.createElementNS(ns, 'polyline');
  trait.setAttribute('points', points);
  trait.setAttribute('fill', 'none');
  trait.setAttribute('stroke', '#D4AF37');
  trait.setAttribute('stroke-opacity', dit ? '1' : '0.45');
  trait.setAttribute('stroke-width', '2');
  trait.setAttribute('vector-effect', 'non-scaling-stroke');
  svg.append(aire, trait);
  return svg;
}

// Comme `PalaisSaisi.archetype` dans l'app : la clé en français, lue dans la langue de chacun.
function archetype() {
  const p = etat.palais;
  if (etat.aversions.has('tanin')) return 'Aversion aux tanins durs';
  if (p.sweetness >= 4) return 'Blancs tendres ou doux';
  if (p.tannin >= 7 && p.body >= 6) return 'Grands Rouges Puissants';
  const rougesSeuls = etat.couleurs.size === 1 && etat.couleurs.has('Rouge');
  if (p.acidity >= 7 && p.body <= 4.5 && !rougesSeuls) return 'Blancs Minéraux & Tendus';
  if (p.acidity >= 6.5 && p.tannin <= 4.5 && p.body <= 5.5) return 'Rouges Fruits Croquants';
  return 'Curieux & Éclectique';
}

// Le palais par famille, comme l'envoie l'app (`PalaisSaisi.palaisParFamille`) : un axe dit compte
// pleinement, un axe tu reste inconnu, à la valeur neutre de la famille (`AxesDuPalais.neutre`).
const AXES_DE = { rouge: ['acidity', 'sweetness', 'body', 'tannin', 'oak', 'evolution'], blanc: ['acidity', 'sweetness', 'body', 'oak', 'evolution'] };
const NEUTRES = {
  rouge: { sweetness: 0.5, body: 6, acidity: 5, tannin: 5, oak: 3.5, evolution: 4 },
  blanc: { sweetness: 1.5, body: 4.5, acidity: 6, tannin: 5, oak: 3.5, evolution: 4 },
};
function palaisParFamille(dits) {
  const sortie = {};
  for (const f of ['rouge', 'blanc']) {
    const connus = AXES_DE[f].filter((a) => a in dits);
    sortie[f] = {
      valeurs: Object.fromEntries(AXES_DE[f].map((a) => [a, a in dits ? dits[a] : NEUTRES[f][a]])),
      confiance: Object.fromEntries(connus.map((a) => [a, 1])),
      ...(connus.length ? { connus } : {}),
    };
  }
  return sortie;
}

// Revenue modifier ses goûts, une invitée retrouve ses curseurs tels qu'elle les avait dits.
function reprendreLesCurseurs() {
  const palais = lire(CLE_PROFIL(), null)?.palais;
  for (const f of ['rouge', 'blanc']) {
    for (const a of palais?.[f]?.connus || []) {
      const v = Number(palais[f].valeurs?.[a]);
      if (a in etat.palais && Number.isFinite(v)) { etat.palais[a] = v; etat.touches.add(a); }
    }
  }
}

/** Le profil envoyé à la table, au format que lit l'app (`GuestProfile.fromJson`). */
function profil(nom, { sansPreferences = false, neBoitPas = false } = {}) {
  const p = etat.palais;
  const dits = sansPreferences ? null : Object.fromEntries([...etat.touches].map((a) => [a, p[a]]));
  return {
    name: nom,
    archetype: neBoitPas ? 'Ne boit pas ce soir' : (sansPreferences ? 'Sans préférences déclarées' : archetype()),
    favorite_types: sansPreferences ? [] : [...etat.couleurs],
    favorite_grapes: [],
    disliked: sansPreferences ? [] : [...etat.aversions],
    ...(sansPreferences ? { sans_preferences: true } : {}),
    ...(neBoitPas ? { ne_boit_pas: true } : {}),
    // Son plat pèse sur son vote (R4) ; sans vin ce soir, il n'a rien à départager.
    ...(etat.plat && !neBoitPas ? { plat: etat.plat } : {}),
    // Le radar des versions d'avant, pour un hôte dont l'app ne lit pas encore les palais par famille.
    radar: { tannin: p.tannin, body: p.body, oak: p.oak, ripe_fruit: 5, spice: 4, fresh_fruit: 5, minerality: 5, acidity: p.acidity },
    // Seuls les curseurs touchés (comme dans l'app depuis la 1.12) : ne rien dire n'est pas aimer le milieu.
    ...(dits && Object.keys(dits).length ? { palais: palaisParFamille(dits) } : {}),
  };
}

/** Un prénom libre à cette table : « Caro (2) » plutôt que d'écraser la Caro déjà assise. */
function nomLibre(nom) {
  const dejaMoi = (lire(CLE_NOM(), '') || '').toLowerCase();
  const pris = (n) => etat.convives.some((c) => c.nom.toLowerCase() === n.toLowerCase() && c.nom.toLowerCase() !== dejaMoi);
  if (!pris(nom)) return nom;
  let i = 2;
  while (pris(`${nom} (${i})`)) i++;
  return `${nom} (${i})`;
}

async function rejoindre(options) {
  const assis = lire(CLE_NOM(), '');
  const champ = document.getElementById('prenom');
  const saisi = (champ?.value || etat.prenomSaisi || assis || '').trim() || (LANGUE === 'fr' ? 'Invité' : LANGUE === 'es' ? 'Invitado' : LANGUE === 'it' ? 'Ospite' : 'Guest');
  const nom = assis || nomLibre(saisi);
  try {
    const envoye = { ...profil(nom, options), verres: lire(CLE_PROFIL(), {})?.verres || {} };
    const r = await rpc('join_table_session', { p_code: etat.code, p_guest_name: nom, p_profile: envoye }, { connecte: true });
    const ligne = Array.isArray(r) ? r[0] : r;
    if (ligne?.restaurant_name) etat.restaurant = ligne.restaurant_name;
    if (ligne?.menu) etat.menu = ligne.menu;
    ecrire(CLE_PROFIL(), envoye);
    if (!assis) noterEvenement('invite_web_arrivee');
    ecrire(CLE_NOM(), nom);
    ecrire(CLE_MODE(), options?.neBoitPas ? 'sans_boire' : options?.sansPreferences ? 'sans_gouts' : 'gouts');
    etat.modeProfil = false;
    await rafraichir();
    rendre();
    window.scrollTo({ top: 0 });
  } catch (e) {
    const cause = causeDe(e);
    etat.erreur = cause.erreur;
    etat.detail = cause.detail;
    noterLEchec('Jointure', e, cause);
    rendre();
  }
}

function blocProfil() {
  const assis = lire(CLE_NOM(), '');
  // Les cinq curseurs de l'app, en mots de tous les jours ; seul celui qu'on touche est dit.
  const curseurs = T.curseurs.map(([axe, gauche, droite]) => {
    let courbe = courbeDeGout(etat.palais[axe], etat.touches.has(axe));
    const champ = el('input', {
      type: 'range', min: 0, max: 10, step: 0.5, value: etat.palais[axe], 'aria-label': `${gauche} – ${droite}`,
      oninput: (e) => {
        etat.palais[axe] = Number(e.target.value);
        etat.touches.add(axe);
        const suivante = courbeDeGout(etat.palais[axe], true);
        courbe.replaceWith(suivante);
        courbe = suivante;
      },
    });
    return el('div', { class: 'curseur' }, courbe, champ, el('div', { class: 'ligne' }, el('span', {}, gauche), el('span', {}, droite)));
  });
  const puces = (ensemble, noms) => el('div', { class: 'puces' }, Object.entries(noms).map(([cle, libelle]) => el('button', {
    class: 'puce', 'aria-pressed': ensemble.has(cle) ? 'true' : 'false',
    onclick: (e) => { ensemble.has(cle) ? ensemble.delete(cle) : ensemble.add(cle); e.currentTarget.setAttribute('aria-pressed', ensemble.has(cle) ? 'true' : 'false'); },
  }, libelle)));
  return el('section', { class: 'carte' },
    assis ? null : el('label', { for: 'prenom' }, t('prenom')),
    assis ? null : el('input', {
      id: 'prenom', type: 'text', maxlength: 30, autocomplete: 'given-name', value: etat.prenomSaisi,
      oninput: (e) => { etat.prenomSaisi = e.target.value; },
    }),
    el('h2', {}, t(assis ? 'mesGouts' : 'vosGouts')),
    el('p', { class: 'discret' }, t(estUnComptoir() ? 'vosGoutsAideComptoir' : 'vosGoutsAide')),
    curseurs,
    el('details', { class: 'autres lexique' },
      el('summary', {}, T.motsDuGout),
      T.lexique.map(([mot, exemple]) => el('p', { class: 'discret' }, el('strong', {}, mot), ' — ', exemple))),
    el('label', {}, t('couleurs')), puces(etat.couleurs, T.couleursNoms),
    el('label', {}, t('aversions')), puces(etat.aversions, T.aversionsNoms),
    estUnComptoir() ? null : el('label', {}, t('votrePlat')),
    estUnComptoir() ? null : el('div', { class: 'puces' }, Object.entries(T.platsNoms).map(([cle, libelle]) => el('button', {
      class: 'puce', 'aria-pressed': etat.plat === cle ? 'true' : 'false',
      onclick: (e) => {
        etat.plat = etat.plat === cle ? null : cle;
        e.currentTarget.parentElement.querySelectorAll('.puce').forEach((b) => b.setAttribute('aria-pressed', 'false'));
        if (etat.plat) e.currentTarget.setAttribute('aria-pressed', 'true');
      },
    }, libelle))),
    el('button', { class: 'principal', 'data-groupe': 'profil', disabled: occupe('profil'), onclick: (e) => avecAttente(e.currentTarget, () => rejoindre({}), 'profil') }, t(estUnComptoir() ? motDuComptoir('rejoindreComptoir', 'rejoindreDegustation') : 'rejoindre')),
    assis ? null : el('button', { class: 'lien', 'data-groupe': 'profil', disabled: occupe('profil'), onclick: (e) => avecAttente(e.currentTarget, () => rejoindre({ sansPreferences: true }), 'profil') }, t('justeMonPrenom')),
    lire(CLE_MODE(), '') === 'sans_boire' ? null
      : el('button', { class: 'lien', 'data-groupe': 'profil', disabled: occupe('profil'), onclick: (e) => avecAttente(e.currentTarget, () => rejoindre({ sansPreferences: true, neBoitPas: true }), 'profil') }, t('jeNeBoisPas')),
  );
}

// Une note se donne au curseur et se lit sur 10 (31/12) : le même que `NoteSurDix` dans l'app.
const chiffre = (n) => new Intl.NumberFormat(LANGUE, { maximumFractionDigits: 1 }).format(n);
const surDix = (n) => `${n === null ? '—' : chiffre(n)} / 10`;

/** Pâle et « — / 10 » tant que personne n'y a touché ; le toucher suffit, même sans le déplacer. */
function curseurDeNote({ vin, note, onNote }) {
  const valeur = el('output', {}, surDix(note));
  const aide = el('span', { hidden: note !== null }, t('glissezPourNoter'));
  const boite = el('div', { class: `curseur note-sur-dix${note === null ? ' sans-note' : ''}` });
  let bouge = false;
  const prendre = (champ) => {
    etat.curseurTouche = Date.now();
    const n = Number(champ.value);
    champ.setAttribute('aria-valuetext', t('sur10', { n: chiffre(n) }));
    valeur.textContent = surDix(n);
    aide.hidden = true;
    boite.classList.remove('sans-note');
    onNote(n);
  };
  boite.append(valeur,
    el('input', {
      type: 'range', min: 1, max: 10, step: 0.5, value: note ?? 5.5,
      'aria-label': vin, 'aria-valuetext': note === null ? t('glissezPourNoter') : t('sur10', { n: chiffre(note) }),
      onpointerdown: () => { bouge = false; etat.curseurTenu = true; etat.curseurTouche = Date.now(); },
      oninput: (e) => { bouge = true; prendre(e.target); },
      onclick: (e) => {
        if (bouge) return;
        // Sur iPhone, toucher la barre ne déplace pas toujours le curseur : on le pose sous le doigt (8 px, son rayon).
        const r = e.target.getBoundingClientRect();
        if (e.detail !== 0 && r.width > 16) e.target.value = 1 + 9 * (e.clientX - r.left - 8) / (r.width - 16);
        prendre(e.target);
      },
    }),
    el('div', { class: 'ligne' }, el('small', {}, '1'), el('small', {}, aide), el('small', {}, '10')));
  return boite;
}
for (const fin of ['pointerup', 'pointercancel']) {
  window.addEventListener(fin, () => { if (etat.curseurTenu) { etat.curseurTenu = false; etat.curseurTouche = Date.now(); } });
}

function blocChoix({ lectureSeule = false } = {}) {
  // Toujours un emplacement (03/12) : le sondage y redessine « Ce soir, on boit » sous les yeux de qui n'est
  // pas encore assis, dès que l'hôte prend la bouteille.
  if (!etat.choix.length) return lectureSeule ? el('div', { id: 'choix', hidden: true }) : null;
  const sansBoire = lire(CLE_MODE(), '') === 'sans_boire';
  const notes = lire(CLE_NOTES(), {});
  return el('section', { class: 'carte or ce-soir', id: lectureSeule ? 'choix' : null },
    el('p', { class: 'surtitre' }, t(etat.menu?.cave === true ? 'ceSoirOnOuvre' : 'ceSoirOnBoit')),
    etat.choix.map((v, i) => {
      const libelle = `${v.nom}${v.millesime && !String(v.nom).includes(String(v.millesime)) ? ` ${v.millesime}` : ''}`;
      if (sansBoire || lectureSeule) return el('p', { class: i === 0 ? 'nom grand' : 'nom' }, libelle);
      if (notes[v.cle] !== undefined) {
        return el('p', { class: 'nom' }, `${libelle} — ${surDix(notes[v.cle])}`);
      }
      if (etat.noteEnCours?.cle !== v.cle) {
        return el('div', { class: 'vin' }, el('span', { class: i === 0 ? 'nom grand' : 'nom' }, libelle),
          el('button', { class: i === 0 ? 'principal' : 'secondaire', onclick: () => { etat.noteEnCours = { cle: v.cle, note: null, racheter: null }; rendre(); } }, t('noterCeVin')));
      }
      const n = etat.noteEnCours;
      const enregistrer = el('button', {
        class: 'principal', disabled: n.note === null || n.envoi === true, 'aria-busy': n.envoi ? 'true' : null,
        onclick: (e) => avecAttente(e.currentTarget, () => enregistrerLaNote(v, n.note, n.racheter)),
      }, t('enregistrer'));
      const reprendriez = el('div', { class: 'pile-serree' }, el('label', {}, t('reprendriez')),
        el('div', { class: 'puces' }, [['yes', t('oui')], ['maybe', t('peutEtre')], ['no', t('non')]].map(([cle, lib]) => el('button', {
          class: 'puce', 'aria-pressed': n.racheter === cle ? 'true' : 'false', onclick: () => { n.racheter = n.racheter === cle ? null : cle; rendre(); },
        }, lib))));
      return el('div', { class: 'vin' },
        el('span', { class: 'nom' }, t('noterTitre', { vin: libelle })),
        el('p', { class: 'discret' }, t(sessionsRefusees() ? 'noterAideSansCompte' : 'noterAide')),
        curseurDeNote({ vin: libelle, note: n.note, onNote: (note) => { n.note = note; enregistrer.disabled = false; } }),
        reprendriez,
        enregistrer,
      );
    }),
  );
}

/**
 * La bouteille notée entre au journal de l'invité, comme une dégustation hors cave.
 * « Vous en reprendriez ? » n'a pas de colonne : la réponse devient la note de dégustation,
 * que l'invité relira dans son journal s'il garde sa soirée. Un verre renoté (`cle`) corrige sa ligne : en écrire
 * une autre mettait le vin deux fois au journal.
 */
const CLE_JOURNAL = () => `chatmelier.table.${etat.code}.journal`;
async function enregistrerAuJournal(vin, note, racheter, cle = null) {
  const s = await session();
  const deja = cle === null ? null : lire(CLE_JOURNAL(), {})[cle];
  if (deja && await renoterAuJournal(deja, note)) return;
  const wineId = crypto.randomUUID();
  const id = crypto.randomUUID();
  await inserer('wines', {
    id: wineId, name: vin.nom, producer: vin.producteur || null, vintage: vin.millesime || null,
    wine_type: vin.couleur || 'red', region: 'Autre',
  });
  const moi = lire(CLE_NOM(), '');
  await inserer('tasting_log', {
    id, wine_id: wineId, user_id: s.user_id, rating: note,
    occasion: etat.restaurant || 'Restaurant', location_name: etat.restaurant || null,
    co_tasters: etat.convives.map((c) => c.nom).filter((n) => n !== moi),
    tasting_notes: racheter ? T.racheter[racheter] : null,
    is_external: true, rating_scale: 10, consumed_at: new Date().toISOString(),
  });
  if (cle !== null) ecrire(CLE_JOURNAL(), { ...lire(CLE_JOURNAL(), {}), [cle]: id });
}

async function enregistrerLaNote(vin, note, racheter) {
  if (etat.noteEnCours?.envoi) return;
  if (etat.noteEnCours) etat.noteEnCours.envoi = true;
  rendre();
  try {
    await enregistrerAuJournal(vin, note, racheter);
    noterEvenement('invite_web_note');
  } catch (e) {
    // Sans compte possible, la note reste sur ce téléphone (blocGarder le dit).
    if (!(e instanceof SansSession)) {
      if (etat.noteEnCours) etat.noteEnCours.envoi = false;
      rendre();
      alert(t('noteEchec'));
      return;
    }
  }
  const notes = lire(CLE_NOTES(), {});
  notes[vin.cle] = note;
  ecrire(CLE_NOTES(), notes);
  etat.noteEnCours = null;
  rendre();
}

function blocGarder() {
  const ios = /iPhone|iPad|iPod/i.test(navigator.userAgent);
  const referrer = encodeURIComponent(`utm_source=page_invite&utm_campaign=${etat.code}`);
  const installer = el('a', {
    class: 'secondaire', href: ios && APP_STORE ? APP_STORE : `${PLAY_STORE}&referrer=${referrer}`, rel: 'noopener',
    onclick: () => noterEvenement('clic_installer'),
    style: 'display:block;text-align:center;text-decoration:none;padding:12px;border-radius:12px;border:1px solid var(--or);color:var(--or)',
  }, t('installer'));
  if (sessionsRefusees()) {
    return el('section', { class: 'carte' },
      el('h2', {}, t('garderTitre')),
      el('p', { class: 'discret' }, t('garderSansCompte')),
      ios && !APP_STORE ? el('p', { class: 'discret' }, t('iphoneSansCompte')) : installer,
    );
  }
  return el('section', { class: 'carte' },
    el('h2', {}, t('garderTitre')),
    el('p', { class: 'discret' }, t('garderAide')),
    (etat.codeReprise ||= codeDejaObtenu())
      ? [el('label', {}, t('codeReprise')), el('p', { class: 'code-reprise' }, etat.codeReprise)]
      : el('button', { class: 'principal', 'data-groupe': 'code', disabled: occupe('code'), onclick: (e) => avecAttente(e.currentTarget, obtenirUnCode, 'code') }, t('garderBouton')),
    ios && !APP_STORE ? el('p', { class: 'discret' }, t('iphone')) : installer,
  );
}

// Le code vaut pour le compte anonyme de ce navigateur, quelle que soit la table : il reste
// affiché d'une visite à l'autre plutôt que d'en tirer un nouveau.
const CLE_REPRISE = 'chatmelier.table.reprise.v1';
function codeDejaObtenu() {
  const r = lire(CLE_REPRISE, null);
  return r && r.user && r.user === lireSession()?.user_id && Date.now() < r.jusquA ? r.code : null;
}

async function obtenirUnCode() {
  try {
    await session();
  } catch (e) {
    // Pas de compte possible : la section le dit, sans code à promettre.
    if (e instanceof SansSession) return rendre();
  }
  try {
    etat.codeReprise = await rpc('creer_code_de_reprise', {}, { connecte: true });
    ecrire(CLE_REPRISE, { code: etat.codeReprise, user: lireSession()?.user_id, jusquA: Date.now() + 30 * 86400000 });
    noterEvenement('soiree_gardee');
  } catch {
    etat.codeReprise = null;
    alert(t('reseau'));
  }
  rendre();
}

// ---------------------------------------------------------------------------
// Le comptoir à plusieurs (V2.3 · J4) : autour d'une ardoise, chacun note chaque verre.
// ---------------------------------------------------------------------------
const estUnComptoir = () => etat.menu?.ardoise === true;
// Une dégustation à plusieurs (31/12) : le comptoir, chez l'hôte. Les notes des autres se cachent jusqu'à ce qu'il
// les révèle (`GuestProfile.revele`, porté par sa place).
const estUneDegustation = () => etat.menu?.notes_cachees === true;
const notesVisibles = () => !estUneDegustation() || etat.convives.some((c) => c.revele);
const motDuComptoir = (comptoir, degustation) => (estUneDegustation() ? degustation : comptoir);
// La clé de `MenuWine.cacheKey` : la même chez l'hôte et chez chaque invité.
const cleDuVin = (w) => `${String(w.name || '').trim().toLowerCase()}__${String(w.producer || '').trim().toLowerCase()}__${w.vintage ?? 0}__${String(w.wine_type || '').trim().toLowerCase()}`;
// Un nom qui porte déjà son millésime (« Morgon 2022 ») ne le répète pas (03/12).
const nomDuVin = (w) => `${w.name}${w.vintage && !String(w.name || '').includes(String(w.vintage)) ? ` ${w.vintage}` : ''}`;

function prixDuVerre(w) {
  const g = Array.isArray(w.glass_prices) ? w.glass_prices[0] : null;
  const devise = etat.menu?.currency;
  const f = (p) => (devise ? new Intl.NumberFormat(LANGUE, { style: 'currency', currency: devise, maximumFractionDigits: p % 1 ? 2 : 0 }).format(p) : String(p));
  if (g && g.price > 0) return `${f(g.price)}/${g.format}`;
  return w.bottle_price > 0 ? f(w.bottle_price) : '';
}

/** Prénom → note, pour chaque verre ; mes notes viennent d'ici, celles des autres du serveur. */
function notesDuComptoir() {
  const moi = lire(CLE_NOM(), '');
  const mesVerres = lire(CLE_PROFIL(), {})?.verres || {};
  const parVin = {};
  for (const w of etat.menu?.wines || []) {
    const cle = cleDuVin(w);
    const notes = {};
    for (const c of etat.convives) {
      if (c.neBoitPas || c.nom === moi) continue;
      const n = Number(c.verres?.[cle]);
      if (Number.isFinite(n)) notes[c.nom] = n;
    }
    if (moi && Number.isFinite(Number(mesVerres[cle]))) notes[moi] = Number(mesVerres[cle]);
    parVin[cle] = notes;
  }
  return parVin;
}

/** Le bilan, comme `BilanDuComptoir.phrases` dans l'app. */
function bilanDuComptoir(parVin) {
  const vins = (etat.menu?.wines || []).map((w) => ({ w, notes: parVin[cleDuVin(w)] || {} }))
    .filter((v) => Object.keys(v.notes).length > 0);
  const moyenne = (v) => { const n = Object.values(v.notes); return n.reduce((a, b) => a + b, 0) / n.length; };
  const ecart = (v) => { const n = Object.values(v.notes); return n.length < 2 ? 0 : Math.max(...n) - Math.min(...n); };
  const detail = (v) => Object.entries(v.notes).sort((a, b) => b[1] - a[1]).map(([nom, n]) => `${nom} ${chiffre(n)}`).join(' · ');
  // Comme `BilanDuComptoir._reconcilie` : aimé de chacun, sans grand écart.
  const reconcilie = (v) => Object.values(v.notes).length >= 2 && ecart(v) <= 1.5 && Object.values(v.notes).every((n) => n >= 7.5);
  let prefere = null;
  for (const v of vins) {
    if (Object.keys(v.notes).length < 2) continue;
    if (!prefere || moyenne(v) > moyenne(prefere) || (moyenne(v) === moyenne(prefere) && Object.keys(v.notes).length > Object.keys(prefere.notes).length)) prefere = v;
  }
  let divise = null;
  for (const v of vins) if (ecart(v) >= 4 && (!divise || ecart(v) > ecart(divise))) divise = v;
  const chacun = {};
  for (const v of vins) for (const [nom, n] of Object.entries(v.notes)) if (!chacun[nom] || n > chacun[nom].n) chacun[nom] = { v, n };
  return [
    prefere ? t(motDuComptoir('prefere', reconcilie(prefere) ? 'daccord' : 'prefereDegustation'), { vin: nomDuVin(prefere.w), notes: detail(prefere) }) : null,
    divise && divise !== prefere ? t('divise', { vin: nomDuVin(divise.w), notes: detail(divise) }) : null,
    Object.keys(chacun).length >= 2
      ? t('chacun', { liste: Object.entries(chacun).map(([nom, { v }]) => `${nom}, ${nomDuVin(v.w)}`).join(' · ') })
      : null,
  ].filter(Boolean);
}

function blocComptoir() {
  const parVin = notesDuComptoir();
  const moi = lire(CLE_NOM(), '');
  const visibles = notesVisibles();
  const bilan = visibles ? bilanDuComptoir(parVin) : [];
  return [
    bilan.length ? el('section', { class: 'carte or' }, el('h2', {}, t('quiAimeQuoi')), bilan.map((p) => el('p', {}, p))) : null,
    el('section', { class: 'carte' },
      el('h2', {}, t(motDuComptoir('comptoirTitre', 'degustationTitre'))),
      el('p', { class: 'discret' }, t(visibles ? 'comptoirAide' : 'notesCacheesAide')),
      (etat.menu?.wines || []).map((w) => {
        const cle = cleDuVin(w);
        const notes = parVin[cle] || {};
        const miens = notes[moi];
        const autres = Object.entries(notes).filter(([nom]) => nom !== moi);
        const enCours = etat.verreEnCours === cle;
        const essai = etat.notesEnCours[cle] ?? miens ?? null;
        const groupe = `verre:${cle}`;
        const enregistrer = el('button', {
          class: 'principal', 'data-groupe': groupe, hidden: essai === null, disabled: occupe(groupe),
          onclick: (e) => avecAttente(e.currentTarget, () => noterUnVerre(w, etat.notesEnCours[cle] ?? miens), groupe),
        }, t('enregistrer'));
        return el('article', { class: 'vin' },
          el('div', { class: 'titre' }, el('span', { class: 'nom' }, nomDuVin(w)), el('span', { class: 'prix' }, prixDuVerre(w))),
          w.producer ? el('span', { class: 'discret' }, w.producer) : null,
          autres.length ? el('div', { class: 'scores' }, autres.map(([nom, n]) => el('span', { class: 'score' }, visibles ? `${nom} ${chiffre(n)}` : `✓ ${nom}`))) : null,
          miens !== undefined && !enCours
            ? el('button', { class: 'lien', onclick: () => { etat.verreEnCours = cle; rendre(); } }, `${surDix(miens)} · ${t('changer')}`)
            : [curseurDeNote({ vin: nomDuVin(w), note: essai, onNote: (n) => { etat.notesEnCours[cle] = n; enregistrer.hidden = false; } }), enregistrer],
        );
      }),
    ),
  ];
}

/** Un verre noté : au journal de l'invité, et dans son profil à table pour les autres. */
async function noterUnVerre(w, note) {
  try {
    try {
      await enregistrerAuJournal({ nom: w.name, producteur: w.producer, millesime: w.vintage, couleur: w.wine_type || 'red' }, note, null, cleDuVin(w));
    } catch (e) {
      // Sans compte possible, pas de journal : la note part quand même à la table.
      if (!(e instanceof SansSession)) throw e;
    }
    const profilEnvoye = lire(CLE_PROFIL(), null) || profil(lire(CLE_NOM(), '') || 'Invité', { sansPreferences: true });
    const avecLaNote = { ...profilEnvoye, verres: { ...(profilEnvoye.verres || {}), [cleDuVin(w)]: note } };
    await rpc('join_table_session', { p_code: etat.code, p_guest_name: lire(CLE_NOM(), ''), p_profile: avecLaNote }, { connecte: true });
    ecrire(CLE_PROFIL(), avecLaNote);
    etat.verreEnCours = null;
    delete etat.notesEnCours[cleDuVin(w)];
    noterEvenement('invite_web_note');
    rendre();
    await rafraichir().catch(() => {});
  } catch {
    alert(t('noteEchec'));
  }
}

/**
 * La version complète (l'app Flutter sur le web) : pour se connecter à son compte, ou
 * départager la table au matchmaker. Elle reste en secours de cette page.
 */
function lienVersionComplete() {
  return el('p', { class: 'discret', style: 'text-align:center' },
    el('a', { href: `../table-consensus?table=${encodeURIComponent(etat.code)}`, style: 'color:inherit' }, t('versionComplete')));
}

function rendre() {
  if (lire(CLE_AGE, null) !== 'oui') return ecranAge();
  if (!etat.code) return ecranCode();
  if (etat.erreur) return ecranErreur();
  const assis = lire(CLE_NOM(), '');
  const mode = lire(CLE_MODE(), '');
  // Le lieu, puis « Table K7RX4P » et la pastille « En direct » tant que la table répond.
  const entete = el('div', { class: 'tete-table' },
    el('h1', {}, etat.restaurant || t('tableSeule', { code: etat.code })),
    el('p', { class: 'sous-titre' },
      etat.restaurant ? el('span', {}, t('tableSeule', { code: etat.code })) : null,
      etat.connexionPerdue ? null : el('span', { class: 'en-direct' }, el('i', { 'aria-hidden': 'true' }), t('enDirect'))));
  const bandeau = etat.connexionPerdue ? el('div', { class: 'bandeau' }, t('connexionPerdue'),
    el('button', { class: 'lien', onclick: () => { sondage.reprendre(); } }, t('reessayer'))) : null;
  if (!assis || etat.modeProfil) {
    // Pas encore assis : s'asseoir d'abord. Assis, « Mes goûts et mon plat » (sa ligne à table).
    return afficher(entete, bandeau, blocAnnonce(),
      assis ? el('button', { class: 'lien', onclick: () => { etat.modeProfil = false; rendre(); } }, `← ${t('retourTable')}`) : null,
      assis || estUnComptoir() ? null : blocChoix({ lectureSeule: true }),
      blocProfil(),
      assis || estUnComptoir() ? null : blocLeChoix(),
      blocATable(),
      assis ? null : lienVersionComplete());
  }
  afficher(
    entete,
    bandeau,
    blocAnnonce(),
    estUnComptoir() ? blocComptoir() : (etat.choix.length ? blocChoix() : blocLeChoix()),
    blocATable(),
    // Sans préférences, le classement ne tient pas compte de ses goûts : on le dit, d'un lien pour les donner.
    mode === 'sans_gouts' && !estUnComptoir()
      ? el('p', { class: 'discret' }, t('assisSansGouts'), ' ',
          el('button', { class: 'lien', onclick: () => { etat.modeProfil = true; rendre(); } }, t('modifier')))
      : null,
    blocGarder(),
    lienVersionComplete(),
  );
}

// ---------------------------------------------------------------------------
// Le sondage de la table : espacé quand le réseau manque, en pause en arrière-plan.
// ---------------------------------------------------------------------------
async function rafraichir() {
  const [carte, convives, etatTable] = await Promise.all([
    // `lire_carte_de_table` (054) ne sert qu'au nom du restaurant : sans elle, la page le
    // lit au moment de rejoindre. Une table inconnue se signale par la liste des convives.
    etat.restaurant || etat.sansCarte ? null : rpc('lire_carte_de_table', { p_code: etat.code }).catch((e) => {
      if (e instanceof ErreurServeur && e.statut === 404) etat.sansCarte = true;
      return null;
    }),
    rpc('read_table_session_guests', { p_code: etat.code }),
    // Absente tant que la migration 057 n'est pas appliquée : la page reste utilisable.
    rpc('lire_etat_table', { p_code: etat.code }).catch(() => null),
  ]);
  if (carte !== null) {
    const ligne = Array.isArray(carte) ? carte[0] : carte;
    if (!ligne) throw new ErreurServeur(404, 'table_introuvable');
    etat.restaurant = ligne.restaurant_name || ligne.menu?.restaurant_name || 'Restaurant';
    if (ligne.menu) etat.menu = ligne.menu;
  }
  etat.convives = (convives || []).map((g) => ({
    nom: g.guest_name,
    archetype: g.profile?.archetype || '',
    neBoitPas: g.profile?.ne_boit_pas === true,
    revele: g.profile?.revele === true,
    plat: typeof g.profile?.plat === 'string' ? g.profile.plat : null,
    verres: g.profile?.verres && typeof g.profile.verres === 'object' ? g.profile.verres : {},
  }));
  // Un prénom jamais vu (après la première lecture) vient d'arriver ; soi-même, on le sait déjà.
  const moi = (lire(CLE_NOM(), '') || '').toLowerCase();
  const lus = etat.convives.map((c) => c.nom.toLowerCase());
  if (etat.connus) {
    for (const c of etat.convives) {
      const cle = c.nom.toLowerCase();
      if (!etat.connus.has(cle) && cle !== moi) annoncerLArrivee(c.nom);
    }
  }
  etat.connus = new Set([...(etat.connus || []), ...lus]);
  const e = Array.isArray(etatTable) ? etatTable[0] : etatTable;
  etat.resultat = e?.resultat || null;
  etat.choix = Array.isArray(e?.choix) ? e.choix : [];

  const empreinte = JSON.stringify([etat.restaurant, etat.convives, etat.resultat, etat.choix, Boolean(etat.menu)]);
  if (empreinte === etat.empreinte) return;
  // Un curseur est sous le doigt : redessiner le lui arracherait. Le sondage suivant s'en charge.
  if (Date.now() - etat.curseurTouche < (etat.curseurTenu ? 20000 : 1500)) return;
  // Seuls les convives ont changé (une arrivée, un plat) : le bandeau et « À table », pas tout l'écran (03/12).
  const empreinteDuChoix = JSON.stringify([etat.restaurant, etat.resultat, etat.choix, Boolean(etat.menu)]);
  // Pas au comptoir (03/12) : les notes des autres et « Qui a aimé quoi » vivent dans les convives, et
  // le raccourci les figeait.
  const seulementLesConvives = etat.empreinte !== null && empreinteDuChoix === etat.empreinteDuChoix && !estUnComptoir();
  etat.empreinte = empreinte;
  etat.empreinteDuChoix = empreinteDuChoix;
  if (seulementLesConvives) return redessinerLaTable();
  if (!lire(CLE_NOM(), '') || etat.modeProfil) {
    // Le formulaire ne bouge pas sous les doigts de l'invité : seuls la table et le podium.
    remplacer('annonce', blocAnnonce());
    if (estUnComptoir()) return remplacer('convives', blocATable());
    if (!lire(CLE_NOM(), '')) remplacer('choix', blocChoix({ lectureSeule: true }));
    remplacer('convives', blocATable());
    remplacer('podium', blocLeChoix());
  } else {
    rendre();
  }
}

const sondage = {
  delais: [6000, 12000, 24000, 60000],
  echecs: 0,
  minuteur: null,
  async tour() {
    clearTimeout(this.minuteur);
    if (document.hidden) return;
    try {
      await rafraichir();
      if (this.echecs >= 5 || etat.connexionPerdue) { etat.connexionPerdue = false; rendre(); }
      this.echecs = 0;
    } catch (e) {
      if (String(e.message || '').includes('table_introuvable')) { etat.erreur = 'introuvable'; return rendre(); }
      this.echecs++;
      if (this.echecs === 5) { etat.connexionPerdue = true; rendre(); }
    }
    this.minuteur = setTimeout(() => this.tour(), this.delais[Math.min(this.echecs, this.delais.length - 1)]);
  },
  reprendre() { this.echecs = 0; etat.connexionPerdue = false; this.tour(); },
};
document.addEventListener('visibilitychange', () => { if (!document.hidden) sondage.tour(); });

// ---------------------------------------------------------------------------
async function demarrer() {
  if (!API || !CLE) { etat.erreur = 'reseau'; return rendre(); }
  // Arrivé après l'affichage, le lien se montre, sauf sous les doigts de quelqu'un qui écrit.
  lireLienAppStore().then((arrive) => { if (arrive && document.activeElement?.tagName !== 'INPUT') rendre(); });
  if (!etat.code) return rendre();
  reprendreLesCurseurs();
  try {
    await rafraichir();
    rendre();
  } catch (e) {
    const cause = causeDe(e);
    etat.erreur = cause.erreur;
    etat.detail = cause.detail;
    noterLEchec('Lecture de la table', e, cause);
    return rendre();
  }
  sondage.minuteur = setTimeout(() => sondage.tour(), sondage.delais[0]);
}

demarrer();
