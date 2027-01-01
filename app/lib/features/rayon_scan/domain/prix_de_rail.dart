import 'dart:math' as math;

enum RoleDuMontant { prix, remise, ancien, lot, auLitre }

/// Un montant écrit sur une étiquette de rayon, tel que le téléphone le lit vraiment.
///
/// Sur une étiquette électronique, les centimes sont minuscules et perchés : « £28.60 » se lit « E2860 », « E286 » ou
/// « E28 ». Mesuré sur de vraies photos : quand la virgule est lue, le prix est juste ; sans elle, les livres le sont
/// presque toujours, les centimes une fois sur six ne le sont pas.
class Montant {
  /// Sa place dans la ligne, en caractères.
  final int debut, fin;
  final String chiffres;

  /// La virgule a été lue.
  final bool net;
  final RoleDuMontant role;
  final String? devise;

  /// « £ » ou « € », même lu comme une lettre.
  final bool symbole;

  const Montant._(this.debut, this.fin, this.chiffres, this.net, this.role, this.devise, this.symbole);

  /// La partie entière et les centimes. Sans virgule, deux lectures sont parfois possibles (« E97 » : £97, ou £9.7x dont
  /// un chiffre s'est perdu) : [niveau], le prix courant du rayon, tranche ; sans lui, `null`.
  ({int entier, int? centimes})? valeur({double? niveau}) {
    final n = chiffres.length, v = int.parse(chiffres);
    if (net) return (entier: v ~/ 100, centimes: v % 100);
    bool petit() => niveau != null && niveau < 25;
    bool grand() => niveau != null && niveau >= 25;
    switch (n) {
      case 1:
        return v >= 4 ? (entier: v, centimes: null) : null;
      case 2:
        if (v < 10) return null;
        if (v < 40 || grand()) return (entier: v, centimes: null);
        return petit() && v >= 70 ? (entier: v ~/ 10, centimes: null) : null;
      case 3:
        if (v < 100) return null;
        // « £120 » bien lu vaut peut-être cent vingt ; « E122 », mal lu, a perdu un chiffre.
        if (v < 400 && devise != null && (niveau == null || niveau >= 60)) return niveau == null ? null : (entier: v, centimes: null);
        if (v < 400 || grand()) return (entier: v ~/ 10, centimes: null);
        return petit() || _centimesCourants.contains(v % 100) ? (entier: v ~/ 100, centimes: v % 100) : null;
      case 4:
        return v < 1000 ? null : (entier: v ~/ 100, centimes: v % 100);
      default:
        return null;
    }
  }

  static const Set<int> _centimesCourants = {0, 25, 49, 50, 75, 79, 85, 89, 90, 95, 99};

  static const String _s = r'(£|€|\$|chf|§)';
  static const String _pasUneMesure = r'(?!\s*(?:%|°|cl|ml|l\b|kg|g\b))';
  static final List<(RegExp, int, int?, int?, bool)> _formes = [
    // L'expression, puis les groupes de l'entier, des centimes et du symbole, et si la virgule est lue.
    (RegExp('$_s\\s?(\\d{1,3})\\s?[.,·]\\s?(\\d{2})(?!\\d)', caseSensitive: false), 2, 3, 1, true),
    (RegExp('(?<![\\d.,])(\\d{1,3})\\s?[.,·]\\s?(\\d{2})\\s?$_s', caseSensitive: false), 1, 2, 3, true),
    (RegExp('(?<![\\d.,])(\\d{1,3})\\s?(€)\\s?(\\d{2})(?![\\d.,])$_pasUneMesure', caseSensitive: false), 1, 3, 2, true),
    (RegExp('(£|§)\\s?(\\d{1,3})\\s(\\d{2})(?![\\d.,]|\\s*(?:for|pour))$_pasUneMesure', caseSensitive: false), 2, 3, 1, false),
    (RegExp('$_s\\s?(\\d{1,6})(?!\\d)$_pasUneMesure', caseSensitive: false), 2, null, 1, false),
    (RegExp('(?<![\\d.,])(\\d{1,4})\\s?(€|chf)', caseSensitive: false), 1, null, 2, false),
  ];
  static final RegExp _sansSymbole =
      RegExp('(?<![\\d.,])(\\d{1,3})[.,]\\s?(\\d{2})(?![\\d.,])$_pasUneMesure', caseSensitive: false);

  /// Un mot qui commence comme un « £ » mal lu, et n'est fait que de chiffres, bien ou mal lus.
  static final RegExp _malLu = RegExp(r'^[(\[|]?([£€$EFfSLl])([\dOoSsBIlZzTt|]*[.,·]?[\dOoSsBIlZzTt|]*)[)\]|?*:;.,]*$');
  static const Map<String, String> _chiffresMalLus = {
    'O': '0', 'o': '0', 'I': '1', 'l': '1', '|': '1', 'T': '1', 't': '1', 'Z': '2', 'z': '2', 'S': '5', 's': '5', //
    'B': '8',
  };
  static final RegExp _enPromo = RegExp(r'\b(?:s?a?ve|only|was|now)\b', caseSensitive: false);

  /// La ligne, avec ses chiffres et ses symboles remis d'aplomb, caractère pour caractère. « § » : un symbole dont on ne
  /// sait pas lequel c'était.
  static String _daplomb(String ligne) {
    final promo = _enPromo.hasMatch(ligne);
    return ligne.splitMapJoin(RegExp(r'\S+'), onMatch: (x) {
      final mot = x[0]!, m = _malLu.firstMatch(mot);
      if (m == null) return mot;
      final reste = m[2]!;
      final vrais = reste.replaceAll(RegExp(r'\D'), '').length;
      // « ETT » n'est « £11 » que derrière « Save £3 ».
      if (vrais == 0 && !(promo && RegExp(r'^[TIl|]{2}$').hasMatch(reste))) return mot;
      // « S07 » et « L1 » ne sont pas des prix ; « SI780 » et « L8.50 » en sont.
      if ('SLl'.contains(m[1]!) && vrais < 3) return mot;
      final debut = mot.indexOf(m[1]!);
      final b = StringBuffer(mot.substring(0, debut))
        ..write('£€\$'.contains(m[1]!) ? m[1] : '§')
        ..write(reste.split('').map((c) => _chiffresMalLus[c] ?? c).join());
      return b.toString() + ' ' * (mot.length - b.length);
    });
  }

  static final RegExp _apresRemise = RegExp(r'(?:\b(?:s?a?ve|save\s?up\s?to|remise|économisez|economisez)|-|−)\s*$', caseSensitive: false);
  static final RegExp _apresAncien = RegExp(r'\b(?:was|avant|au lieu de|antes|prima)\s*$', caseSensitive: false);
  static final RegExp _apresLot = RegExp(r'\b(?:\d|two|three|deux|trois)\s*(?:for|pour|por|per)\s*$', caseSensitive: false);

  /// « 1L = £6.65 », tel qu'il est vraiment lu : « 1L-£652 », « IL=£ 6.65 », « 1kg = ».
  static final RegExp _apresUnLitre =
      RegExp(r'(?:^|\s)[1IlT|]\s?(?:[lL]|kg|litre|[I|1](?=\s?[-=~:]))\s?[-=~:—–*]{0,2}\s*[£€$§EFCB]?\s*$');

  /// Un prix tout seul sur sa ligne, sans symbole : « 4.99 ». C'est ainsi que l'écrivent Lidl et bien d'autres.
  static final RegExp _nu = RegExp(r'^\W*(\d{1,3})\s?[.,]\s?(\d{2})\W*$');
  static bool estNu(String ligne) => _nu.hasMatch(ligne) && !ligne.contains('%');
  static final RegExp _auLitre =
      RegExp(r'^\s*(?:/|\bper|\ble|\bau|\bpar|\bal)\s*(?:l\b|lt\b|lit|75\s*cl|70\s*cl|10\s*cl|100\s*ml)', caseSensitive: false);

  /// Tous les montants d'une ligne, de gauche à droite. [surLeRail] : deux décimales y sont un prix, même sans symbole.
  static List<Montant> dans(String ligne, {bool surLeRail = false}) {
    // « .6,99 » : une poussière devant le prix.
    final t = _daplomb(estNu(ligne) ? ligne.replaceFirstMapped(RegExp(r"^[.,:;'\s-]+"), (m) => ' ' * m[0]!.length) : ligne);
    final pris = List<bool>.filled(t.length + 1, false);
    final out = <Montant>[];
    void ajouter(RegExpMatch m, String entier, String centimes, String? symbole, bool net) {
      if (pris.getRange(m.start, m.end).any((x) => x)) return;
      pris.fillRange(m.start, m.end, true);
      final avant = t.substring(0, m.start), apres = t.substring(m.end);
      out.add(Montant._(
        m.start,
        m.end,
        '$entier$centimes',
        net,
        _auLitre.hasMatch(apres) || _apresUnLitre.hasMatch(avant)
            ? RoleDuMontant.auLitre
            : _apresRemise.hasMatch(avant)
                ? RoleDuMontant.remise
                : _apresAncien.hasMatch(avant)
                    ? RoleDuMontant.ancien
                    : _apresLot.hasMatch(avant)
                        ? RoleDuMontant.lot
                        : RoleDuMontant.prix,
        switch (symbole?.toLowerCase()) { '£' => 'GBP', '€' => 'EUR', 'chf' => 'CHF', r'$' => 'USD', _ => null },
        symbole != null,
      ));
    }

    for (final (exp, entier, centimes, symbole, net) in _formes) {
      for (final m in exp.allMatches(t)) {
        ajouter(m, m[entier]!, centimes == null ? '' : m[centimes]!, symbole == null ? null : m[symbole], net);
      }
    }
    if (surLeRail) {
      for (final m in _sansSymbole.allMatches(t)) {
        ajouter(m, m[1]!, m[2]!, null, true);
      }
    }
    return out..sort((a, b) => a.debut.compareTo(b.debut));
  }
}

/// Ce que dit une étiquette de prix.
class PrixDuRail {
  final double? prix;

  /// La virgule a été lue. Sinon la partie entière est juste, et les centimes restent à confirmer par une autre photo.
  final bool sur;

  /// Les centimes ont été lus, même sans leur virgule.
  final bool centimes;
  final double? ancien;

  /// « Save £3 ».
  final double? remise;

  /// « -25% », « Clubcard Price ».
  final String? mention;

  /// « 2 for £18 ».
  final String? lot;
  final String? devise;

  const PrixDuRail({
    this.prix,
    this.sur = false,
    this.centimes = false,
    this.ancien,
    this.remise,
    this.mention,
    this.lot,
    this.devise,
  });

  /// Le même prix, mais l'étiquette n'est peut-être pas celle de cette bouteille.
  PrixDuRail get douteux =>
      PrixDuRail(prix: prix, centimes: centimes, ancien: ancien, remise: remise, mention: mention, lot: lot, devise: devise);

  static final RegExp _carteDeFidelite =
      RegExp(r'\b(?:clubcard|nectar|sparks)(?:\s+(?:price|offer)s?)?\b|\bhalf\s+price\b', caseSensitive: false);

  /// La ligne sans ses montants : ce qui reste est le nom du vin.
  static String sansMontants(String ligne) {
    final sansLot = ligne.replaceAll(_lot, ' ').replaceAll(_pourcent, ' ');
    final b = StringBuffer();
    var i = 0;
    for (final m in Montant.dans(sansLot, surLeRail: true)) {
      b.write('${sansLot.substring(i, m.debut)} ');
      i = m.fin;
    }
    return '$b${sansLot.substring(i)}'.trim();
  }

  static final RegExp _lot = RegExp(
    r'\b(?:(?:any\s+)?\d\s*(?:for|pour)\s*(?:(?:[£€$]|chf)\s*)?\d{1,3}(?:[.,]\d{1,2})?(?:\s*(?:€|£|\$|chf))?|buy\s+\d+\s+save\s+\d+%)',
    caseSensitive: false,
  );
  static final RegExp _pourcent = RegExp(r'(?:\bs?a?ve|-|−)\s*(\d{2})\d?\s*%', caseSensitive: false);
  static final RegExp _ecrite = RegExp(r'£|€|\bchf\b', caseSensitive: false);

  /// [lignes] : les lignes d'une même étiquette, avec leur hauteur ; plusieurs lectures du même montant sont permises.
  /// [niveau] : le prix courant du rayon, pour départager « £97 » et « £9.7x ».
  factory PrixDuRail.lire(Iterable<({String texte, double hauteur})> lignes, {double? niveau}) {
    final prix = <({Montant m, double h})>[];
    double? remise, ancien;
    String? pourcent, carte, lot, devise;
    for (final l in lignes) {
      lot ??= _lot.firstMatch(l.texte)?[0]?.trim();
      if (_pourcent.firstMatch(l.texte) case final m?) pourcent ??= '-${m[1]}%';
      carte ??= _carteDeFidelite.firstMatch(l.texte)?[0];
      devise ??= switch (_ecrite.firstMatch(l.texte)?[0]?.toLowerCase()) {
        '£' => 'GBP', '€' => 'EUR', 'chf' => 'CHF', _ => null, //
      };
      final sansLot = l.texte.replaceAllMapped(_lot, (m) => ' ' * m[0]!.length);
      for (final m in Montant.dans(sansLot, surLeRail: true)) {
        switch (m.role) {
          case RoleDuMontant.prix:
            prix.add((m: m, h: l.hauteur));
          case RoleDuMontant.remise:
            remise ??= _economie(m);
          case RoleDuMontant.ancien:
            ancien ??= _somme(m);
          case RoleDuMontant.lot || RoleDuMontant.auLitre:
            break;
        }
      }
    }
    // « £9.99 » en petit, c'est ce qui reste du prix au litre quand la ligne est coupée : le grand « 4.99 » est le prix.
    final haut = prix.fold(0.0, (h, p) => math.max(h, p.h));
    final avecSymbole = prix.where((p) => p.m.symbole && p.h >= 0.6 * haut).toList();
    final v = _lePrix(avecSymbole.isEmpty ? prix : avecSymbole, niveau);
    if (v == null) return PrixDuRail(mention: pourcent ?? carte, lot: lot, devise: devise);
    // Un montant plus petit d'écriture, mais plus cher : l'ancien prix.
    ancien ??= [
      for (final p in prix)
        if (p.m.net && p.h < 0.95 * v.hauteur && _somme(p.m)! > v.prix) _somme(p.m)!,
    ].fold<double?>(null, (a, b) => a == null ? b : math.min(a, b));
    // On n'économise pas plus que le prix restant : c'est un chiffre mal lu.
    if (remise != null && remise > v.prix) remise = null;
    if (ancien == null && v.sur && remise != null) ancien = v.prix + remise;
    return PrixDuRail(
      prix: v.prix,
      sur: v.sur,
      centimes: v.centimes,
      ancien: ancien != null && ancien > v.prix && ancien < 4 * v.prix ? ancien : null,
      remise: remise,
      mention: pourcent ?? carte,
      lot: lot,
      devise: devise,
    );
  }

  /// « Save £3 », « Save £150 » (le point s'est perdu).
  static double? _economie(Montant m) {
    final v = int.parse(m.chiffres);
    return m.net || m.chiffres.length == 3 ? v / 100 : m.chiffres.length < 3 && v > 0 ? v.toDouble() : null;
  }

  static double? _somme(Montant m) {
    final v = m.valeur(niveau: 5);
    return v == null ? double.tryParse(m.chiffres) : v.entier + (v.centimes ?? 0) / 100;
  }

  /// Le montant écrit en plus grand ; parmi ses lectures, celle où la virgule est lue, sinon la plus complète et la plus
  /// répétée : un chiffre se perd bien plus souvent qu'il ne s'invente.
  static ({double prix, bool sur, bool centimes, double hauteur})? _lePrix(List<({Montant m, double h})> lus, double? niveau) {
    final bons = [
      for (final p in lus)
        if (p.m.valeur(niveau: niveau) case final v?)
          if (v.entier >= 2 && v.entier < 5000) (p: p, v: v),
    ];
    if (bons.isEmpty) return null;
    final h = bons.map((b) => b.p.h).reduce(math.max);
    final grands = bons.where((b) => b.p.h >= 0.6 * h).toList();
    final nets = grands.where((b) => b.p.m.net).toList();
    final candidats = nets.isEmpty ? grands : nets;
    final long = candidats.map((b) => b.p.m.chiffres.length).reduce(math.max);
    final votes = <(int, int?), int>{};
    for (final b in candidats) {
      if (nets.isEmpty && b.p.m.chiffres.length < long) continue;
      votes.update((b.v.entier, b.v.centimes), (n) => n + 1, ifAbsent: () => 1);
    }
    final max = votes.values.reduce(math.max);
    final gagnants = [for (final e in votes.entries) if (e.value == max) e.key];
    // Deux prix aussi bien lus l'un que l'autre : le moins cher est celui d'aujourd'hui, sauf si aucun n'est sûr.
    final g = nets.isEmpty ? gagnants.first : gagnants.reduce((a, b) => a.$1 * 100 + (a.$2 ?? 0) <= b.$1 * 100 + (b.$2 ?? 0) ? a : b);
    return (prix: g.$1 + (g.$2 ?? 0) / 100, sur: nets.isNotEmpty, centimes: g.$2 != null, hauteur: h);
  }
}
