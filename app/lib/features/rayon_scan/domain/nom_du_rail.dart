import '../data/ocr_ar_service.dart';
import 'identite_bouteille_ar.dart';
import 'nom_sur_etiquette.dart';
import 'prix_de_rail.dart';

/// Le nom du vin, tel que le magasin l'a imprimé sur l'étiquette de prix : « Nero d'Avola Sicilia ».
///
/// C'est le texte le plus net du rayon, et le seul nom qu'ont beaucoup de vins de grande surface. Mais l'étiquette dit
/// aussi le pays, la contenance, et ce que le magasin pense du goût.
class NomDuRail {
  /// Le nom, mots bien écrits seulement ; vide si rien de sûr.
  final String nom;
  final String? pays;

  /// Ce que ce nom dit de la couleur, ou ce qu'on en sait : un « Rioja » tout court est rouge.
  final String? couleur;
  final MotsDuVin mots;

  const NomDuRail._(this.nom, this.pays, this.couleur, this.mots);

  // ── Ce qui n'est pas un nom ───────────────────────────────────────────────────

  /// « Dry, Red Fruits & Spiced Notes » : un goût, pas un nom.
  static bool estUnGout(String ligne) {
    final mots = MotsDuVin.normaliser(ligne).split(' ');
    final n = mots.where(_decrit).length;
    return n >= 2 || n == 1 && (mots.length <= 2 || ligne.contains(RegExp('[&,]')));
  }

  /// « Spicy » n'est pas une maison : rien d'autre que du goût.
  static bool nEstQueDuGout(String? nom) {
    final mots = MotsDuVin.normaliser(nom).split(' ').where((m) => m.length >= 3);
    return mots.isNotEmpty && mots.every(_decrit);
  }

  static bool _decrit(String m) =>
      _gouts.contains(m) ||
      m.length >= 5 && _gouts.any((g) => g.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(g, m));

  static const Set<String> _gouts = {
    'dry', 'rich', 'smooth', 'fruity', 'crisp', 'light', 'deep', 'dark', 'ripe', 'spicy', 'spice', 'spiced', 'floral',
    'earthy', 'dried', 'fruit', 'fruits', 'cherry', 'cherries', 'plum', 'berry', 'berries', 'strawberry', 'raspberry',
    'blackberry', 'citrus', 'lemon', 'peach', 'apple', 'grapefruit', 'passionfruit', 'herbal', 'herby', 'oaky', 'mocha',
    'coffee', 'chocolate', 'vanilla', 'pepper', 'smoky', 'tannins', 'intense', 'bodied', 'notes', 'finish', 'aromas',
    'fresh', 'zesty', 'elegant', 'rounded', 'cassis', 'sweet', 'soft', 'juicy', 'mellow', 'refreshing', 'velvety',
    'sec', 'fruite', 'fruitee', 'aromes', 'epice', 'epices', 'souple', 'charpente', 'leger', 'puissant',
  };

  /// Les lignes qui nomment le vin, sans les prix, la contenance ni le goût.
  static List<LigneOcrAr> lignesDuNom(Iterable<LigneOcrAr> lignes) => [
        for (final l in lignes)
          if (PrixDuRail.sansMontants(l.texte) case final t when RegExp('[A-Za-zÀ-ÿ]{3}').hasMatch(t) && !estUnGout(t)) l,
      ];

  // ── Le nom ────────────────────────────────────────────────────────────────────

  /// [etiquette] : ce qui est écrit sur la bouteille elle-même. Un mot que l'application ne connaît pas n'est gardé que
  /// s'il y est aussi, ou à côté d'un mot qui y est.
  factory NomDuRail(Iterable<LigneOcrAr> lignes, {required String etiquette}) {
    final surLaBouteille = MotsDuVin.normaliser(etiquette);
    final dessus = surLaBouteille.split(' ').toSet();
    final gardes = <String>[];
    String? pays;
    // « Breath of », sur sa ligne, attend la suivante : elle dira si c'est bien un nom.
    var enAttente = const <String>[];
    for (final l in lignesDuNom(lignes)) {
      final bruts = [
        for (final b in PrixDuRail.sansMontants(l.texte).split(RegExp(r'\s+')))
          if (b.replaceAll(_bords, '') case final b when b.isNotEmpty) b,
      ];
      if (_paysDe(bruts) case final p?) {
        pays ??= p.pays;
        bruts.removeRange(0, p.mots);
      }
      var bons = 0, longs = 0, nomme = false;
      final mots = <({String brut, String? bon, bool liaison})>[];
      for (final brut in bruts) {
        final m = MotsDuVin.normaliser(brut);
        if (m.isEmpty || _contenance.hasMatch(m)) continue;
        if (_liaisons.contains(m)) {
          mots.add((brut: m, bon: null, liaison: true));
          continue;
        }
        longs += m.length >= 3 ? 1 : 0;
        // « d'Avola » : le mot, sans sa liaison.
        final coeur = m.split(' ').where((x) => !_liaisons.contains(x)).join(' ');
        final connu = MotsDuVin.leMotConnu(coeur);
        final ecrit = coeur.length >= 4 && coeur.split(' ').every((x) => dessus.any((d) => _proches(d, x)));
        final bon = connu == coeur || connu == null && ecrit ? _joli(brut) : connu == null ? null : _joli(connu);
        if (bon != null) bons++;
        nomme = nomme || ecrit && connu == null;
        mots.add((brut: brut, bon: bon, liaison: false));
      }
      // Une ligne mal lue n'apporte que du bruit.
      if (bons == 0 || bons * 2 < longs) {
        final coupee = mots.length > 1 && mots.last.liaison && mots.every((m) => m.liaison || _unMot.hasMatch(m.brut));
        enAttente = coupee ? [for (final m in mots) m.liaison ? m.brut : _joli(m.brut)] : const [];
        continue;
      }
      if (nomme) gardes.addAll(enAttente);
      enAttente = const [];
      final deLaLigne = [
        for (final m in mots)
          if (m.liaison) m.brut else if (m.bon ?? (nomme && _unMot.hasMatch(m.brut) ? _joli(m.brut) : null) case final b?) b,
      ];
      while (deLaLigne.isNotEmpty && _liaisons.contains(deLaLigne.first)) {
        deLaLigne.removeAt(0);
      }
      while (deLaLigne.isNotEmpty && _liaisons.contains(deLaLigne.last)) {
        deLaLigne.removeLast();
      }
      gardes.addAll(deLaLigne.where((m) => _liaisons.contains(m) || !gardes.contains(m)));
    }
    var nom = gardes.join(' ');
    // La moitié d'un nom en dit un autre : « Sauvignon » est blanc, « Cabernet Sauvignon » est rouge.
    if (RegExp(r'\bCabernet\b').hasMatch(nom) && !RegExp('Sauvignon|Franc').hasMatch(nom) && surLaBouteille.contains(RegExp('cabernet ?sau'))) {
      nom = nom.replaceFirst('Cabernet', 'Cabernet Sauvignon');
    }
    if (nom == 'Sauvignon') nom = '';
    final mots = MotsDuVin(MotsDuVin.normaliser(nom));
    // « Reserva », « Rosé » ou « Sicilia » tout seul ne nomme rien.
    final nomme = mots.cepages.isNotEmpty ||
        mots.propres.isNotEmpty ||
        mots.lieuxPrecis.isNotEmpty && nom.contains(' ');
    return NomDuRail._(nomme ? nom : '', pays, mots.couleur ?? _couleurDHabitude(nom), mots);
  }

  static final RegExp _bords = RegExp(r"^[^\wÀ-ÿ]+|[^\wÀ-ÿ]+$");
  static final RegExp _contenance = RegExp(r'^\d+ ?(cl|ct|c|l|el|ml|e)?$');
  static final RegExp _unMot = RegExp(r"^[A-Za-zÀ-ÿ'’-]{3,}$");

  static const Set<String> _liaisons = {
    'de', 'du', 'des', 'di', 'del', 'della', 'delle', 'd', 'l', 'of', 'the', 'y', 'e', 'et', 'and', 'la', 'le', 'les', 'el',
  };

  static bool _proches(String a, String b) =>
      a == b || a.length >= 4 && b.length >= 4 && a.length + b.length >= 9 && IdentiteBouteilleAr.distanceEditionAuPlus1(a, b);

  /// « MERLOT » s'écrit « Merlot », et « D'AVOLA » « d'Avola ».
  static String _joli(String m) {
    if (RegExp(r"^[dDlL]['’].").hasMatch(m)) return '${m[0].toLowerCase()}${m[1]}${_joli(m.substring(2))}';
    final bas = m.length > 3 && m == m.toUpperCase() ? m.toLowerCase() : m;
    return bas[0].toUpperCase() + bas.substring(1);
  }

  // ── Le pays ───────────────────────────────────────────────────────────────────

  static ({String pays, int mots})? _paysDe(List<String> bruts) {
    if (bruts.isEmpty) return null;
    final a = MotsDuVin.normaliser(bruts.first), b = bruts.length < 2 ? '' : MotsDuVin.normaliser(bruts[1]);
    if (b.startsWith('a') && b.length >= 3 && (a == 'south' || _proches(a, 'south'))) return (pays: 'Afrique du Sud', mots: 2);
    if (a == 'new' && b.startsWith('z')) return (pays: 'Nouvelle-Zélande', mots: 2);
    if (_pays[a] case final p?) return (pays: p, mots: 1);
    // Seul sur sa ligne, le pays se reconnaît même mal lu : « Ttaly ».
    if (bruts.length > 1 || a.length < 4) return null;
    final proches = {
      for (final p in _pays.entries)
        if (p.key.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(p.key, a)) p.value,
    };
    return proches.length == 1 ? (pays: proches.first, mots: 1) : null;
  }

  static const Map<String, String> _pays = {
    'france': 'France', 'italy': 'Italie', 'italia': 'Italie', 'italie': 'Italie', 'spain': 'Espagne',
    'espana': 'Espagne', 'espagne': 'Espagne', 'portugal': 'Portugal', 'chile': 'Chili', 'chili': 'Chili',
    'argentina': 'Argentine', 'argentine': 'Argentine', 'australia': 'Australie', 'australie': 'Australie',
    'germany': 'Allemagne', 'allemagne': 'Allemagne', 'california': 'États-Unis', 'hungary': 'Hongrie',
    'romania': 'Roumanie', 'greece': 'Grèce', 'austria': 'Autriche',
  };

  // ── La couleur ────────────────────────────────────────────────────────────────

  /// Ces noms, sans autre mot, disent le rouge ou le blanc : le magasin écrit « Rioja Blanco » ou « Bordeaux Rosé »
  /// quand c'en est un autre.
  static String? _couleurDHabitude(String nom) {
    final t = ' ${MotsDuVin.normaliser(nom)} ';
    if (_rouges.any((m) => t.contains(' $m '))) return 'red';
    return _blancs.any((m) => t.contains(' $m ')) ? 'white' : null;
  }

  static const List<String> _rouges = [
    'rioja', 'crianza', 'reserva', 'ribera del duero', 'toro', 'priorat', 'carinena', 'navarra', 'valdepenas', 'jumilla',
    'bordeaux', 'medoc', 'haut medoc', 'margaux', 'pauillac', 'saint julien', 'saint estephe', 'st emilion',
    'saint emilion', 'pomerol', 'fronsac', 'beaujolais', 'fleurie', 'morgon', 'brouilly', 'moulin a vent', 'julienas',
    'cotes du rhone', 'chateauneuf du pape', 'gigondas', 'vacqueyras', 'cairanne', 'crozes hermitage', 'cornas',
    'cahors', 'madiran', 'fitou', 'corbieres', 'minervois', 'faugeres', 'saint chinian', 'pic saint loup', 'chinon',
    'bourgueil', 'chianti', 'montepulciano', 'valpolicella', 'amarone', 'barolo', 'barbaresco', 'bardolino', 'brunello',
  ];
  static const List<String> _blancs = [
    'chablis', 'sancerre', 'pouilly fume', 'pouilly fuisse', 'macon villages', 'muscadet', 'vouvray', 'entre deux mers',
    'soave', 'gavi', 'frascati', 'vinho verde', 'rueda', 'rias baixas', 'jurancon', 'picpoul de pinet',
  ];
}
