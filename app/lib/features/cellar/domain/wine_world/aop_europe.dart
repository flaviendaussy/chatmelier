import '../../../../shared/utils/sans_accents.dart';
import 'aop_europe.g.dart';
import 'wine_world.dart';

/// Une Appellation d'Origine Protégée viticole de l'Union européenne (EU PDO).
///
/// Données issues de l'inventaire réglementaire ouvert de Candiago et al. (2022, *Scientific Data*,
/// licence CC0 1.0) complété par les transcriptions latines officielles du registre eAmbrosia
/// (Commission européenne, licence CC BY 4.0).
///
/// Cette table complète [WineWorld] et `VinsConnus` sans jamais les supplanter : nos règles
/// calibrées à la main passent toujours en premier, et `AopEurope` couvre les ~700 AOP européennes
/// supplémentaires (1 177 au total) avec leurs identifiants officiels, pays, catégories, rendements
/// maximaux et cépages lorsqu'ils sont focalisés (1 à 5 variétés par couleur).
class AopEuropeenne {
  static const int catTranquille = 1;
  static const int catEffervescent = 2;
  static const int catDoux = 4;
  static const int catMute = 8;

  /// Identifiant officiel du registre européen eAmbrosia (ex. `PDO-FR-A0147`).
  final String pdoId;

  /// Nom officiel principal en alphabet latin.
  final String nom;

  /// Pays normalisé en français (`France`, `Italie`, `Espagne`, `Autriche`…).
  final String pays;

  /// Variantes officielles (multilingues ou synonymes du cahier des charges).
  final List<String> alias;

  /// Masque binaire des catégories autorisées ([catTranquille], [catEffervescent], [catDoux], [catMute]).
  final int categories;

  /// Rendement maximal officiel du cahier des charges en hl/ha, ou nul s'il n'est pas fixé.
  final int? rendementMaxHl;

  /// Cépages rouges autorisés, uniquement quand le cahier des charges est focalisé (1 à 5 cépages).
  final List<String> cepagesRouge;

  /// Cépages blancs autorisés, uniquement quand le cahier des charges est focalisé (1 à 5 cépages).
  final List<String> cepagesBlanc;

  const AopEuropeenne(
    this.pdoId,
    this.nom,
    this.pays, {
    this.alias = const [],
    this.categories = catTranquille,
    this.rendementMaxHl,
    this.cepagesRouge = const [],
    this.cepagesBlanc = const [],
  });

  bool get estEffervescentSeulement => (categories & catEffervescent) != 0 && (categories & catTranquille) == 0;
  bool get estDouxSeulement => (categories & catDoux) != 0 && (categories & catTranquille) == 0;
  bool get estMuteSeulement => (categories & catMute) != 0 && (categories & catTranquille) == 0;

  /// Adresse publique de la fiche sur le registre officiel européen eAmbrosia.
  String get urlEAmbrosia => 'https://ec.europa.eu/agriculture/eambrosia/geographical-indications-register/details/$pdoId';

  /// Cépages focalisés pour une couleur (`'red'`, `'rose'`, `'white'`, `'orange'`, `'sparkling'`, `'sweet'`, `'fortified'`).
  List<String> cepagesPour(String? couleur) {
    switch (couleur) {
      case 'red' || 'rose':
        return cepagesRouge;
      case 'white' || 'orange':
        return cepagesBlanc;
      case 'sparkling' || 'sweet' || 'fortified':
        if (cepagesBlanc.isNotEmpty && cepagesRouge.isEmpty) return cepagesBlanc;
        if (cepagesRouge.isNotEmpty && cepagesBlanc.isEmpty) return cepagesRouge;
        return const [];
      default:
        if (cepagesRouge.isNotEmpty && cepagesBlanc.isEmpty) return cepagesRouge;
        if (cepagesBlanc.isNotEmpty && cepagesRouge.isEmpty) return cepagesBlanc;
        return const [];
    }
  }
}

/// Index rapide en Dart pur des 1 177 AOP viticoles européennes.
class AopEurope {
  AopEurope._();

  static const List<AopEuropeenne> toutes = aopEuropeennesDonnees;

  static final _horsDesMots = RegExp(r'[^a-z0-9]+');

  static String _norm(String? s) {
    if (s == null || s.isEmpty) return '';
    return sansAccents(s).replaceAll(_horsDesMots, ' ').trim();
  }

  /// Mots courts ou courants qu'on n'accepte PAS en recherche libre dans un nom de cuvée
  /// (ils restent reconnus quand ils figurent dans le champ `appellation` avec le bon pays).
  static const Set<String> _ambigusEnNomLibre = {
    'palette', 'rosette', 'corse', 'capri', 'ischia', 'nizza', 'toro', 'rueda', 'cava',
    'duras', 'blaye', 'tavel', 'alba', 'asti', 'wien', 'tirol', 'est', 'val', 'monte',
    'porto', 'brut', 'sec', 'doux', 'rosso', 'bianco', 'rosato', 'classico', 'superiore',
    'riserva', 'reserva', 'crianza', 'gran', 'tours', 'paris', 'lyon', 'nice', 'roma',
    'elba', 'etna', 'lodi', 'salzburg', 'sachsen', 'mosel', 'nahe', 'ahr', 'saale',
    'cangas', 'ucles', 'yeste', 'bullas', 'yecla', 'almansa', 'cari', 'lago', 'douro',
    'dao', 'pico', 'tavora', 'varosa', 'beira', 'sakar', 'melnik', 'varna', 'plovdiv',
    'sliven', 'yambol', 'vidin', 'tokaj', 'eger', 'sopron', 'villany', 'badacsony',
    'nemea', 'naoussa', 'patras', 'rhodes', 'samos', 'limnos', 'paros', 'pefki', 'pego',
    'gozo', 'malta', 'limburg', 'maas', 'hageland', 'heuvelland',
  };

  static String _motCle(String nomNorme) {
    var meilleur = '';
    for (final m in nomNorme.split(' ')) {
      if (m.length > meilleur.length) meilleur = m;
    }
    return meilleur;
  }

  static final Map<String, List<(_AopIndexee, String)>> _parMot = () {
    final m = <String, List<(_AopIndexee, String)>>{};
    for (final aop in toutes) {
      final noms = <String>{
        if (_norm(aop.nom) case final n when n.length >= 3) n,
        for (final al in aop.alias)
          if (_norm(al) case final n when n.length >= 3) n,
      }.toList();
      final idx = _AopIndexee(aop, noms);
      for (final n in noms) {
        (m[_motCle(n)] ??= []).add((idx, n));
      }
    }
    return m;
  }();

  static final Map<String, AopEuropeenne?> _memoTrouver = {};
  static final Map<String, String?> _memoPays = {};
  static const _memoMax = 4000;

  static V _memoise<V>(Map<String, V> memo, String cle, V Function() calcul) {
    if (memo.containsKey(cle)) return memo[cle] as V;
    final v = calcul();
    if (memo.length >= _memoMax) memo.clear();
    memo[cle] = v;
    return v;
  }

  /// Cherche l'AOP européenne officielle correspondant à cette fiche.
  ///
  /// Le champ `appellation` est testé en premier (y compris pour les noms courts comme « Palette »
  /// ou « Wien », sous contrôle du pays) ; `nom` et `region` ne sont retenus ensuite que sur des
  /// dénominations suffisamment distinctives (≥ 7 caractères et non ambiguës) pour éviter tout faux
  /// positif sur des noms de cuvées.
  static AopEuropeenne? trouver({
    String? appellation,
    String? nom,
    String? region,
    String? pays,
  }) {
    final cle = '${_norm(appellation)}|${_norm(nom)}|${_norm(region)}|${_norm(pays)}';
    return _memoise(_memoTrouver, cle, () {
      final parApp = _chercherDans(_norm(appellation), pays, strictNomLibre: false);
      if (parApp != null) return parApp;
      final parNom = _chercherDans(_norm(nom), pays, strictNomLibre: true);
      if (parNom != null) return parNom;
      return _chercherDans(_norm(region), pays, strictNomLibre: true);
    });
  }

  static AopEuropeenne? _chercherDans(String texte, String? pays, {required bool strictNomLibre}) {
    if (texte.length < 3) return null;
    final t = ' $texte ';
    AopEuropeenne? meilleure;
    var meilleureLongueur = 0;
    for (final mot in texte.split(' ').toSet()) {
      for (final (idx, cible) in _parMot[mot] ?? const <(_AopIndexee, String)>[]) {
        if (cible.length <= meilleureLongueur) continue;
        if (strictNomLibre && (cible.length < 7 || _ambigusEnNomLibre.contains(cible))) continue;
        if (!t.contains(' $cible ')) continue;
        if (!WineWorld.memePays(idx.aop.pays, pays)) continue;
        meilleure = idx.aop;
        meilleureLongueur = cible.length;
      }
    }
    return meilleure;
  }

  /// Le pays d'une AOP européenne quand son nom ne laisse aucun doute (un seul pays correspondant).
  static String? paysDe({String? appellation, String? region}) {
    final cle = '${_norm(appellation)}|${_norm(region)}';
    return _memoise(_memoPays, cle, () {
      for (final champ in [appellation, region]) {
        final texte = _norm(champ);
        if (texte.length < 3) continue;
        final t = ' $texte ';
        final paysTrouves = <String>{};
        var maxLen = 0;
        for (final mot in texte.split(' ').toSet()) {
          for (final (idx, cible) in _parMot[mot] ?? const <(_AopIndexee, String)>[]) {
            if (!t.contains(' $cible ')) continue;
            if (cible.length > maxLen) {
              maxLen = cible.length;
              paysTrouves
                ..clear()
                ..add(idx.aop.pays);
            } else if (cible.length == maxLen) {
              paysTrouves.add(idx.aop.pays);
            }
          }
        }
        if (paysTrouves.length == 1) return paysTrouves.single;
        if (paysTrouves.length > 1) return null;
      }
      return null;
    });
  }

  /// L'appellation officielle lue mot à mot dans [nom] (dans son pays), ou nulle.
  static String? appellationLueDans(String? nom, {String? pays}) {
    final aop = _chercherDans(_norm(nom), pays, strictNomLibre: true);
    return aop?.nom;
  }

  /// Cépages structurés de longue garde (utilisés pour affiner [profilDeGarde] sur les AOP UE
  /// hors régions calibrées à la main).
  static const Set<String> _cepagesRougesGarde = {
    'nebbiolo', 'tannat', 'mourvedre', 'monastrell', 'cabernet sauvignon', 'syrah',
    'aglianico', 'sagrantino', 'xinomavro', 'baga', 'sangiovese', 'touriga nacional',
    'tempranillo', 'malbec', 'petit verdot', 'blaufrankisch', 'kekfrankos', 'saperavi',
  };
  static const Set<String> _cepagesRougesPrimeurs = {
    'gamay', 'dolcetto', 'cinsault', 'poulsard', 'schiava', 'lambrusco', 'brachetto',
    'grolleau', 'frappato', 'grignolino',
  };
  static const Set<String> _cepagesBlancsGarde = {
    'riesling', 'chenin blanc', 'chenin', 'savagnin', 'furmint', 'assyrtiko',
    'petit manseng', 'semillon', 'chardonnay', 'marsanne', 'roussanne',
    'gruner veltliner', 'carricante', 'verdicchio', 'fiano', 'timorasso', 'encruzado',
  };

  /// Fenêtre de garde prudente et objective pour une AOP UE hors de nos régions calibrées à la main,
  /// pilotée par la catégorie réglementaire officielle, le rendement maximal et l'encépagement.
  static AgingProfile profilDeGarde(AopEuropeenne aop, String couleur) {
    final id = 'aop_${aop.pdoId.toLowerCase()}_$couleur';
    final lib = '${aop.nom} (${aop.pays})';
    if (couleur == 'fortified' || aop.estMuteSeulement) {
      return AgingProfile(id: id, libelle: lib, debut: 2, picDebut: 4, picFin: 14, fin: 22);
    }
    if (couleur == 'sweet' || aop.estDouxSeulement) {
      return AgingProfile(id: id, libelle: lib, debut: 1, picDebut: 3, picFin: 10, fin: 16);
    }
    if (couleur == 'sparkling' || aop.estEffervescentSeulement) {
      return AgingProfile(id: id, libelle: lib, debut: 0, picDebut: 1, picFin: 4, fin: 6);
    }
    if (couleur == 'rose') {
      return AgingProfile(id: id, libelle: lib, debut: 0, picDebut: 0, picFin: 2, fin: 3);
    }
    final rend = aop.rendementMaxHl;
    if (couleur == 'white' || couleur == 'orange') {
      final blancs = aop.cepagesBlanc.map(_norm).toSet();
      final deGarde = blancs.any(_cepagesBlancsGarde.contains);
      if ((rend != null && rend <= 50) || (deGarde && (rend == null || rend <= 60))) {
        return AgingProfile(id: id, libelle: lib, debut: 1, picDebut: 2, picFin: 6, fin: 10);
      }
      return AgingProfile(id: id, libelle: lib, debut: 0, picDebut: 1, picFin: 3, fin: 5);
    }
    // Rouge AOP : un rendement strict (<= 45 hl/ha) ou un cépage tannique de garde signe un potentiel accru.
    final rouges = aop.cepagesRouge.map(_norm).toSet();
    final rougeDeGarde = rouges.any(_cepagesRougesGarde.contains);
    final rougePrimeur = rouges.isNotEmpty && rouges.every(_cepagesRougesPrimeurs.contains);
    if (rougePrimeur) {
      return AgingProfile(id: id, libelle: lib, debut: 0, picDebut: 1, picFin: 4, fin: 6);
    }
    if ((rend != null && rend <= 45) && rougeDeGarde) {
      return AgingProfile(id: id, libelle: lib, debut: 2, picDebut: 5, picFin: 11, fin: 15);
    }
    if ((rend != null && rend <= 45) || (rougeDeGarde && (rend == null || rend <= 60))) {
      return AgingProfile(id: id, libelle: lib, debut: 2, picDebut: 4, picFin: 9, fin: 13);
    }
    if (rend != null && rend > 65) {
      return AgingProfile(id: id, libelle: lib, debut: 0, picDebut: 1, picFin: 4, fin: 6);
    }
    return AgingProfile(id: id, libelle: lib, debut: 1, picDebut: 2, picFin: 6, fin: 9);
  }
}

class _AopIndexee {
  final AopEuropeenne aop;
  final List<String> noms;
  const _AopIndexee(this.aop, this.noms);
}
