import '../../../shared/utils/sans_accents.dart';
import 'bottle_size.dart';

/// Ce qu'une case d'une liste de cave veut dire : une année, un prix, une couleur, un format… (24/12).
///
/// Chaque amateur a ses abréviations. Ici, on ne lit que ce qu'on reconnaît ; le reste rend `null`, et la ligne
/// est montrée en doute plutôt que devinée.
class ValeursDeListe {
  ValeursDeListe._();

  static final _horsDesMots = RegExp(r'[^a-z0-9]+');

  /// En mots simples : minuscules, sans accents ni ponctuation.
  static String mots(String? brut) => brut == null ? '' : sansAccents(brut).replaceAll(_horsDesMots, ' ').trim();

  // ─────────────────────────── L'année ───────────────────────────

  static final _annee = RegExp(r'(?<!\d)(1[89]\d{2}|20\d{2})(?!\d)');
  static final _deuxChiffres = RegExp(r"^['’]?(\d{2})$");

  /// Le millésime d'une case : « 2015 », « 01/09/2015 », « '98 », « 05 ». Nul pour « NV », « SA », vide, ou une année
  /// à venir.
  static int? annee(String brut, {int? cetteAnnee, bool abregee = true}) {
    final an = cetteAnnee ?? DateTime.now().year;
    final longue = _annee.firstMatch(brut);
    if (longue != null) {
      final a = int.parse(longue.group(1)!);
      return a <= an ? a : null;
    }
    final courte = abregee ? _deuxChiffres.firstMatch(brut.trim()) : null;
    if (courte == null) return null;
    final a = int.parse(courte.group(1)!);
    return a <= an % 100 ? 2000 + a : 1900 + a;
  }

  /// « NV », « non millésimé », « s.a. » : la personne dit qu'il n'y en a pas.
  static bool sansMillesime(String brut) =>
      const {'', 'nv', 'nm', 'sa', 's a', 'n v', 'n m', 'non millesime', 'sans annee', 'sans millesime', 'ns', '0', 'na', 'n a', 'mv', '1001'}
          .contains(mots(brut));

  /// L'année écrite dans un nom, et le nom sans elle : « Château Latour 2005 (Pauillac) ».
  static ({String nom, int? annee}) anneeDansLeNom(String nom, {int? cetteAnnee}) {
    final trouvees = _annee.allMatches(nom).toList();
    if (trouvees.isEmpty) return (nom: nom, annee: null);
    final m = trouvees.last;
    final a = int.parse(m.group(1)!);
    if (a > (cetteAnnee ?? DateTime.now().year)) return (nom: nom, annee: null);
    final reste = _sansBords('${nom.substring(0, m.start)} ${nom.substring(m.end)}'.replaceAll(RegExp(r'\(\s*\)|\[\s*\]'), ' '));
    // « 1955 » seul est le nom d'une cuvée, pas un millésime sans vin.
    return reste.isEmpty ? (nom: nom, annee: null) : (nom: reste, annee: a);
  }

  static String _sansBords(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s,;:/\-–—•·]+|[\s,;:/\-–—•·]+$'), '').trim();

  // ─────────────────────────── Les nombres ───────────────────────────

  /// Combien de bouteilles : « 3 », « 6 bt », « x2 », « - » (plus aucune). Nul si la case n'en dit rien.
  static int? quantite(String brut) {
    final s = brut.trim();
    if (const {'-', '–', '—', '/'}.contains(s)) return 0;
    if (RegExp(r'^-\s*\d').hasMatch(s)) return 0;
    final m = RegExp(r'^\D{0,12}?(\d{1,4})(?:[.,](\d+))?').firstMatch(s);
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    return (m.group(2) != null && int.parse(m.group(2)!) > 0 ? n + 1 : n).clamp(0, 999);
  }

  static final _monnaies = [
    (RegExp(r'€|\beur', caseSensitive: false), 'EUR'),
    (RegExp(r'£|\bgbp\b', caseSensitive: false), 'GBP'),
    (RegExp(r'\b(chf|sfr|fr\.?\s*s)\b', caseSensitive: false), 'CHF'),
    (RegExp(r'\b(cad|ca\$)|c\$', caseSensitive: false), 'CAD'),
    (RegExp(r'\$|\busd\b', caseSensitive: false), 'USD'),
  ];

  /// La monnaie que nomme une case ou un titre de colonne ; nulle si elle n'en dit rien.
  static String? monnaie(String brut) {
    for (final (motif, code) in _monnaies) {
      if (motif.hasMatch(brut)) return code;
    }
    return null;
  }

  /// Un prix écrit à la française ou à l'anglaise : « 1 250,00 € », « 1,250.00 », « 12.5 ».
  static double? prix(String brut) {
    final s = brut.replaceAll(RegExp(r'[^0-9.,\-]'), '');
    if (!RegExp(r'\d').hasMatch(s)) return null;
    final virgule = s.lastIndexOf(','), point = s.lastIndexOf('.');
    String net;
    if (virgule >= 0 && point >= 0) {
      net = virgule > point ? s.replaceAll('.', '').replaceAll(',', '.') : s.replaceAll(',', '');
    } else if (virgule >= 0) {
      final milliers = RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(s);
      net = milliers ? s.replaceAll(',', '') : s.replaceAll(',', '.');
    } else {
      // « 1.250 € » écrit à la main est mille deux cent cinquante ; « 12.125 », calculé par le tableur, douze et quelque.
      final milliers = RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s) && brut.trim() != s;
      net = milliers ? s.replaceAll('.', '') : s;
    }
    final v = double.tryParse(net);
    return v == null || v <= 0 || v > 1000000 ? null : double.parse(v.toStringAsFixed(2));
  }

  /// Un degré d'alcool : « 13,5 % », ou 0,135 quand la case est en pourcentage.
  static double? degre(String brut) {
    final v = double.tryParse(brut.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), ''));
    if (v == null) return null;
    final d = v < 1 ? v * 100 : v;
    return d >= 4 && d <= 75 ? double.parse(d.toStringAsFixed(1)) : null;
  }

  static const _mois = {
    'jan': 1, 'fev': 2, 'feb': 2, 'mar': 3, 'avr': 4, 'apr': 4, 'mai': 5, 'may': 5, 'juin': 6, 'jun': 6, 'juil': 7, //
    'jul': 7, 'aou': 8, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// Un jour précis, en « 2019-03-12 ». Une année ou un mois seuls rendent `null` : on ne leur invente pas un jour.
  static String? date(String brut) {
    final s = brut.trim();
    String? jour(int a, int m, int j) {
      final annee = a < 100 ? (a > 70 ? 1900 + a : 2000 + a) : a;
      if (annee < 1900 || annee > 2100 || m < 1 || m > 12 || j < 1 || j > 31) return null;
      return '$annee-${'$m'.padLeft(2, '0')}-${'$j'.padLeft(2, '0')}';
    }

    final iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(s);
    if (iso != null) return jour(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
    final jma = RegExp(r'^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{2,4})$').firstMatch(s);
    if (jma != null) {
      final a = int.parse(jma[1]!), b = int.parse(jma[2]!), an = int.parse(jma[3]!);
      return b > 12 ? jour(an, a, b) : jour(an, b, a); // « 03/25/2019 » : à l'américaine
    }
    final enLettres = RegExp(r'^(\d{1,2})(?:er)?[ -]+([a-z]+)[a-z.]*[ -]+(\d{4})$').firstMatch(mots(s));
    if (enLettres != null) {
      final nom = enLettres[2]!;
      final m = _mois[nom.substring(0, nom.length.clamp(0, 4))] ?? _mois[nom.substring(0, nom.length.clamp(0, 3))];
      if (m != null) return jour(int.parse(enLettres[3]!), m, int.parse(enLettres[1]!));
    }
    return null;
  }

  /// La garde d'une case : « 2025-2035 », « à partir de 2028 », « avant 2030 ». Une seule année sans rien d'autre ne
  /// dit pas si c'est un début ou une fin : rien.
  static ({int? debut, int? fin}) garde(String brut) {
    final annees = [
      for (final m in RegExp(r'(?<!\d)(19\d{2}|20\d{2}|21\d{2})(?!\d)').allMatches(brut)) int.parse(m.group(1)!),
    ];
    if (annees.length >= 2) return annees[1] >= annees[0] ? (debut: annees[0], fin: annees[1]) : (debut: null, fin: null);
    if (annees.length == 1) {
      final m = mots(brut);
      if (RegExp(r'\b(avant|jusqu|max|before|by|until|fin)\b').hasMatch(m) || brut.trim().startsWith('<')) {
        return (debut: null, fin: annees.single);
      }
      if (RegExp(r'\b(partir|des|apres|depuis|from|after|debut)\b').hasMatch(m) || RegExp(r'^>|\+$').hasMatch(brut.trim())) {
        return (debut: annees.single, fin: null);
      }
    }
    return (debut: null, fin: null);
  }

  // ─────────────────────────── La couleur ───────────────────────────

  static final _couleurs = <(RegExp, String)>[
    (RegExp(r'\b(whisk(e)?y|bourbon|scotch)\b'), 'whisky'),
    (RegExp(r'\b(rhum|rum|ron)\b'), 'rhum'),
    (RegExp(r'\bgin\b'), 'gin'),
    (RegExp(r'\bvodka\b'), 'vodka'),
    (RegExp(r'\b(cognac|armagnac|calvados|brandy)\b'), 'cognac'),
    (RegExp(r'\b(spiritueux|spirits?|eau de vie|alcool fort)\b'), 'spirit'),
    (RegExp(r'\b(champagnes?|effervescents?|eff|petillants?|mousseux|bulles?|cremants?|cava|prosecco|sparkling|spumante|espumoso|sekt)\b'),
        'sparkling'),
    (RegExp(r'\b(portos?|vdn|vins? doux naturels?|mutes?|fortified|sherry|xeres|jerez|madere|madeira|marsala|vin de liqueur|generoso)\b'),
        'fortified'),
    (RegExp(r'\b(liquoreux|liq|moelleux|moel|doux|sweet|dessert|dolce|dulce|vendanges? tardives?|vt|sgn)\b'), 'dessert'),
    (RegExp(r'\b(roses?|rosado|rosato|rse|vin gris)\b'), 'rosé'),
    (RegExp(r'\b(oranges?|maceration)\b'), 'orange'),
    (RegExp(r'\b(blancs?|blanches?|blc|white|bianco|blanco|weiss|vin jaune|jaune)\b'), 'white'),
    (RegExp(r'\b(rouges?|rge|rg|red|rosso|tinto|rot)\b'), 'red'),
  ];
  static const _lettres = {
    'r': 'red', 'n': 'red', 't': 'red', 'b': 'white', 'w': 'white', 'bl': 'white', 'rs': 'rosé', 'ros': 'rosé', 'ro': 'rosé', //
    'e': 'sparkling', 'c': 'sparkling', 'ch': 'sparkling', 'p': 'sparkling', 'l': 'dessert', 'm': 'dessert', 'd': 'dessert',
  };

  /// La couleur qu'écrit une case, dans les mots de l'app (`red`, `rosé`, `dessert`…). Les lettres seules (« R », « B »)
  /// ne valent que dans une colonne de couleurs : [lettres].
  static String? couleur(String brut, {bool lettres = false}) {
    final m = mots(brut);
    if (m.isEmpty) return null;
    if (lettres && _lettres[m] != null) return _lettres[m];
    for (final (motif, code) in _couleurs) {
      if (motif.hasMatch(m)) return code;
    }
    return null;
  }

  // ─────────────────────────── Le format ───────────────────────────

  static const _litresParNom = {
    'magnum': 1.5, 'mag': 1.5, 'mg': 1.5, 'mgn': 1.5, 'double magnum': 3.0, 'dmg': 3.0, 'dble magnum': 3.0, 'jeroboam': 3.0, //
    'jero': 3.0, 'rehoboam': 4.5, 'mathusalem': 6.0, 'methuselah': 6.0, 'imperiale': 6.0, 'imperial': 6.0, 'salmanazar': 9.0,
    'balthazar': 12.0, 'nabuchodonosor': 15.0, 'demi': 0.375, 'demie': 0.375, 'demi bouteille': 0.375, 'demi bt': 0.375, 'half': 0.375,
    'half bottle': 0.375, '1 2': 0.375, '1 2 bouteille': 0.375, 'fillette': 0.375, 'clavelin': 0.62, 'bouteille': 0.75, 'bt': 0.75,
    'btl': 0.75, 'blle': 0.75, 'bout': 0.75, 'standard': 0.75, 'bottle': 0.75, 'b': 0.75,
  };
  static final _volume = RegExp(r'(\d+(?:[.,]\d+)?)\s*(cl|ml|l|litres?|liters?)?(?![a-z0-9])', caseSensitive: false);

  /// Le format d'une case, dans le code de l'app (« 75cl », « 1.5L »). Nul si elle ne dit pas un volume. Hors d'une
  /// colonne de formats ([nomme]), un nombre seul n'en est pas un : « 2 mag. » fait deux magnums, pas deux litres.
  static String? format(String brut, {bool nomme = false}) {
    final m = mots(brut);
    if (m.isEmpty) return null;
    if (_litresParNom[m] case final l?) return BottleSize.fromLiters(l).code;
    final v = _volume.firstMatch(brut.trim());
    // Un nombre sans unité n'est un volume que s'il est seul : « 6 bouteilles » en est six.
    if (v != null && (v.group(2) != null || (!nomme && v.group(0)!.trim() == brut.trim()))) {
      final n = double.parse(v.group(1)!.replaceAll(',', '.'));
      final litres = switch (v.group(2)?.toLowerCase()) {
        'cl' => n / 100,
        'ml' => n / 1000,
        String() => n,
        // Sans unité : 0,75 et 1,5 sont des litres, 37,5 à 300 des centilitres, 375 et au-delà des millilitres.
        null => n <= 18 ? n : n < 370 ? n / 100 : n / 1000,
      };
      if (litres >= 0.02 && litres <= 30) return BottleSize.fromLiters(litres).code;
    }
    for (final e in _nomsDeFormat) {
      if (e.$1.hasMatch(m)) return BottleSize.fromLiters(e.$2).code;
    }
    return null;
  }

  static final _nomsDeFormat = [
    for (final e in (_litresParNom.entries.where((e) => e.key.length >= 3 && e.value != 0.75).toList()..sort((a, b) => b.key.length - a.key.length)))
      (RegExp('\\b${e.key}s?\\b'), e.value),
  ];

  static final _formatDansUnNom = RegExp(
      r'\(?\s*\b((?:double[\s-])?magnums?|j[ée]roboams?|mathusalems?|imp[ée]riales?|demi[\s-]bouteilles?|\d+(?:[.,]\d+)?\s?(?:cl|ml|l|litres?))\b\s*\)?',
      caseSensitive: false);

  /// Le format écrit dans un nom (« Tempier Magnum », « Roulot 150 cl »), et le nom sans lui.
  static ({String nom, String? format}) formatDansLeNom(String nom) {
    final m = _formatDansUnNom.firstMatch(nom);
    final code = m == null ? null : format(m.group(1)!);
    if (m == null || code == null) return (nom: nom, format: null);
    final reste = _sansBords('${nom.substring(0, m.start)} ${nom.substring(m.end).replaceFirst(m.start == 0 ? _de : '', '')}');
    return reste.isEmpty ? (nom: nom, format: null) : (nom: reste, format: code);
  }

  /// « 6 bouteilles », « 3 bt », « 6 botellas » : ce qu'on écrit après le nombre, dans les quatre langues de l'app.
  static const unites = r'(?:bouteilles?|bottles?|botellas?|bottigli[ae]|blles?|btles?|btls?|bts?|bout)(?![\p{L}\d])\.?';
  static const formats = r'(?:(?:double[\s-])?magnums?|mag|j[ée]roboams?|mathusalems?|imp[ée]riales?|demi[\s-]bouteilles?|demies?)(?![\p{L}\d])';

  /// En petites lettres : De Ladoucette et D'Arenberg gardent leur nom.
  static final _de = RegExp(r"^\s*(?:(?:de|di|of|DE)\s+|d['’]\s*)");
  static final _nombreAuDebut = RegExp(
      '^\\s*(?:(\\d{1,3})(?:x|\\s*[×*]|\\s*x(?!\\p{L})|\\s*($unites|(?=$formats)))|[x×]\\s*(\\d{1,3})(?!\\d))\\s*',
      caseSensitive: false,
      unicode: true);
  static final _nombreALaFin = RegExp(
      '(?:(?:(?<=\\d)|[\\s,:(–-]+)x|[\\s,:(–-]*×)\\s*(\\d{1,3})\\)?\\s*\$|[\\s,:(–-]+(\\d{1,3})\\s*(?:$unites|($formats))\\)?\\s*\$',
      caseSensitive: false,
      unicode: true);
  static final _apresLAnnee = RegExp(r'(?<!\d)((?:1[89]|20)\d{2})[\s,;:(–-]+(\d{1,2})\)?\s*$');
  static final _seulEntreParentheses = RegExp(r'\(\s*([1-9])\s*\)\s*$');

  /// Le nombre de bouteilles écrit dans un nom (« 3 x Latour », « Latour (6 bouteilles) », « Latour 2005 : 6 »), et le
  /// nom sans lui.
  static ({String nom, int? quantite}) quantiteDansLeNom(String nom) {
    final debut = _nombreAuDebut.firstMatch(nom);
    if (debut != null && debut.end < nom.length) {
      final suite = nom.substring(debut.end);
      return (nom: _sansBords(debut.group(2) == null ? suite : suite.replaceFirst(_de, '')), quantite: int.parse(debut.group(1) ?? debut.group(3)!));
    }
    final fin = _nombreALaFin.firstMatch(nom);
    if (fin != null && fin.start > 0) {
      // « 2 magnums » : le format reste, pour être lu à son tour.
      return (nom: _sansBords('${nom.substring(0, fin.start)} ${fin.group(3) ?? ''}'), quantite: int.parse(fin.group(1) ?? fin.group(2)!));
    }
    // Un nombre seul après l'année, s'il reste celui d'un amateur : 95 serait une note, ou un prix.
    final apres = _apresLAnnee.firstMatch(nom);
    if (apres != null && apres.start > 0 && int.parse(apres.group(2)!) <= 48) {
      return (nom: _sansBords('${nom.substring(0, apres.start)} ${apres.group(1)}'), quantite: int.parse(apres.group(2)!));
    }
    final seul = _seulEntreParentheses.firstMatch(nom);
    if (seul != null && seul.start > 0) return (nom: _sansBords(nom.substring(0, seul.start)), quantite: int.parse(seul.group(1)!));
    return (nom: nom, quantite: null);
  }

  static final _prixDansUnNom = RegExp(r'[\s,;:(–-]*(?:à\s+)?((?:\d{1,3}(?:[ \u00A0.]\d{3})+|\d+)(?:[.,]\d{1,2})?\s*(?:€|£|\$|euros?\b|eur\b|chf\b))(?:\s*(?:/|la|par)\s*(?:bouteille|bt|btl))?\)?', caseSensitive: false);
  static final _degreDansUnNom = RegExp(r'[\s,;:(–-]*\b\d{1,2}(?:[.,]\d{1,2})?\s*%(?:\s*vol\.?)?\)?', caseSensitive: false);

  /// Le prix écrit dans un nom (« Talbot 2005, 45 € »), et le nom sans lui, ni son degré (« 13,5 % »).
  static ({String nom, String? prix}) prixDansLeNom(String nom) {
    final m = _prixDansUnNom.firstMatch(nom);
    final sansPrix = m == null ? nom : '${nom.substring(0, m.start)} ${nom.substring(m.end)}';
    final reste = _sansBords(sansPrix.replaceAll(_degreDansUnNom, ' '));
    return reste.isEmpty ? (nom: nom, prix: null) : (nom: m == null && reste.length >= nom.trim().length ? nom : reste, prix: m?.group(1));
  }

  static final _anneeAbregee = RegExp(r"(?<![\p{L}\d.,°])(['’]?)(\d{2})\s*$", unicode: true);

  /// « Latour 96 », « Meyney '05 » : l'année en deux chiffres à la fin d'un nom. Entre 10 et 59, le nombre peut dire autre
  /// chose (« Lot 17 ») : il faut son apostrophe, ou une liste qui les écrit toutes ainsi ([habitude]).
  static ({String nom, int? annee}) anneeAbregeeALaFin(String nom, {int? cetteAnnee, bool habitude = false}) {
    final m = _anneeAbregee.firstMatch(nom);
    if (m == null || m.start == 0) return (nom: nom, annee: null);
    final n = int.parse(m.group(2)!);
    if (!habitude && m.group(1)!.isEmpty && n >= 10 && n < 60) return (nom: nom, annee: null);
    final reste = _sansBords(nom.substring(0, m.start));
    return reste.isEmpty ? (nom: nom, annee: null) : (nom: reste, annee: ValeursDeListe.annee(m.group(2)!, cetteAnnee: cetteAnnee));
  }

  // ─────────────────────────── Les noms ───────────────────────────

  static final _abreviations = <(RegExp, String)>[
    (RegExp(r'^(ch\.?|ch[âa]t\.?|cht\.?|chx\.?)\s+', caseSensitive: false), 'Château '),
    // Dom Pérignon et Dom Ruinart étaient des moines, pas des domaines.
    (RegExp(r'^(dom\.|dom(?!\s+(?:p[ée]rignon|ruinart))|dne\.?|dme\.?|doma\.)\s+', caseSensitive: false), 'Domaine '),
    (RegExp(r'^chateau\s+'), 'Château '),
  ];
  static const _petitsMots = {
    'de', 'du', 'des', 'la', 'le', 'les', 'et', 'en', 'au', 'aux', 'sur', 'sous', 'a', 'di', 'del', 'della', 'delle', 'dei', //
    'da', 'do', 'dos', 'das', 'y', 'e', 'von', 'vom', 'der', 'die', 'el', 'los', 'las', 'of', 'the', 'and', 'lès', 'lez', 'il',
  };
  static final _romain = RegExp(r'^[IVX]+$');
  static final _mot = RegExp(r"[\p{L}\p{N}.]+", unicode: true);

  /// Un nom tel qu'on l'écrirait sur une fiche : « CH. D'ISSAN » → « Château d'Issan ». Un nom déjà en minuscules ne
  /// change que ses abréviations.
  static String nom(String brut) {
    var s = brut.trim().replaceAll(RegExp(r'\s+'), ' ');
    final crie = s.length > 3 && s == s.toUpperCase() && s != s.toLowerCase();
    if (crie) s = _enTitre(s);
    for (final (motif, mot) in _abreviations) {
      if (motif.hasMatch(s)) {
        s = s.replaceFirst(motif, mot);
        break;
      }
    }
    return s;
  }

  static String _enTitre(String s) {
    var premier = true;
    return s.replaceAllMapped(_mot, (m) {
      final mot = m.group(0)!;
      final bas = mot.toLowerCase();
      final suit = m.end < s.length ? s[m.end] : '';
      final debut = premier;
      premier = false;
      // « D'ISSAN », « L'EVANGILE » : la lettre seule devant une apostrophe reste petite, sauf en tête.
      if (mot.length == 1 && (suit == "'" || suit == '’')) return debut ? mot : bas;
      if (_romain.hasMatch(mot) && mot.length > 1) return mot;
      if (!debut && _petitsMots.contains(bas)) return bas;
      if (!RegExp(r'[AEIOUYÀÂÄÉÈÊËÎÏÔÖÙÛÜŒÆ]').hasMatch(mot)) return mot; // GSM, TBA : un sigle
      return mot[0] + bas.substring(1);
    });
  }
}
