import '../../auth/domain/aversion.dart';
import '../../auth/domain/taste_profile.dart';
import '../domain/bottle.dart';
import '../domain/wine.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';

class CellarGapCategory {
  final String title;
  final String status; // 'balanced', 'warning', 'critical'
  final String diagnosis;
  final String sommelierAdvice;
  final List<String> recommendedAppellations;

  const CellarGapCategory({
    required this.title,
    required this.status,
    required this.diagnosis,
    required this.sommelierAdvice,
    required this.recommendedAppellations,
  });
}

class CellarGapAnalysis {
  final int totalBottles;
  final double redRatio;
  final double whiteRatio;
  final double roseRatio;
  final double sparklingRatio;
  final int readyToDrinkCount;
  final int inAgingCount;
  final int pastPeakCount;
  final List<CellarGapCategory> gaps;
  final List<String> shoppingWishlist;

  const CellarGapAnalysis({
    required this.totalBottles,
    required this.redRatio,
    required this.whiteRatio,
    required this.roseRatio,
    required this.sparklingRatio,
    required this.readyToDrinkCount,
    required this.inAgingCount,
    required this.pastPeakCount,
    required this.gaps,
    required this.shoppingWishlist,
  });
}

class CellarGapEngine {
  static final _motsRouge = RegExp(r'\brouge|\breds?\b|\btint|\bross');
  static final _motsBlanc = RegExp(r'\bblanc|\bwhite|\bblanco|\bbianc');
  static final _motsRose = RegExp(r'\broses?\b|\brosad|\brosat');
  static final _motsBulles = RegExp(r'\bbull|\bchamp|\befferv|\bsparkl|\bespum|\bspuman|\bcremant');

  /// Appellations portant un trait sensoriel marqué : filtrées contre les aversions
  /// déclarées pour ne jamais recommander un Barolo à quelqu'un qui fuit les tanins.
  static const Map<String, Set<Aversion>> _traitsDesAppellations = {
    'Barolo': {Aversion.tanins},
    'Pessac-Léognan': {Aversion.tanins, Aversion.boise},
    'Saint-Joseph Rouge': {Aversion.tanins},
    'Chianti Classico': {Aversion.tanins, Aversion.acidite},
    'Crozes-Hermitage': {Aversion.tanins},
    'Corton-Charlemagne': {Aversion.boise},
    'Sancerre Blanc': {Aversion.acidite},
    'Chablis': {Aversion.acidite},
    'Chablis Premier Cru': {Aversion.acidite},
    'Riesling d\'Alsace': {Aversion.acidite},
    'Champagne Blanc de Blancs': {Aversion.acidite},
  };

  static List<String> _filtrerAppellations(
    List<String> candidats,
    Set<Aversion> aversions, {
    List<String> repli = const [],
  }) {
    if (aversions.isEmpty) return candidats;
    bool convient(String app) {
      final traits = _traitsDesAppellations[app];
      if (traits == null) return true;
      return !traits.any(aversions.contains);
    }

    final retenues = [for (final a in candidats) if (convient(a)) a];
    if (retenues.length < candidats.length) {
      for (final r in repli) {
        if (convient(r) && !retenues.contains(r)) retenues.add(r);
        if (retenues.length >= candidats.length) break;
      }
    }
    return retenues;
  }

  static CellarGapAnalysis analyzeCellar(
    List<Bottle> bottles, {
    TasteProfile? profil,
    String? storageCondition,
  }) {
    final available = bottles.where((b) => b.isInCellar && b.quantity > 0).toList();
    final total = available.fold<int>(0, (sum, b) => sum + b.quantity);
    final aversions = profil == null ? const <Aversion>{} : Aversion.lire(profil.dislikedCharacteristics);

    final typesDeclares = [
      for (final t in profil?.favoriteTypes ?? const <String>[])
        if (t.trim().isNotEmpty) sansAccents(t),
    ];
    final aimeRouge = typesDeclares.any(_motsRouge.hasMatch);
    final aimeBlanc = typesDeclares.any(_motsBlanc.hasMatch);
    final aimeRose = typesDeclares.any(_motsRose.hasMatch);
    final aimeBulles = typesDeclares.any(_motsBulles.hasMatch);
    final aDeclareDesCouleurs = aimeRouge || aimeBlanc || aimeRose || aimeBulles;
    final rougeSeulement = aDeclareDesCouleurs && aimeRouge && !aimeBlanc && !aimeRose;
    final blancSeulement = aDeclareDesCouleurs && aimeBlanc && !aimeRouge && !aimeRose;
    final eviteBulles = aDeclareDesCouleurs && !aimeBulles;

    if (total == 0) {
      final candidatsDepart = rougeSeulement
          ? const ['Bourgogne Pinot Noir', 'Côtes-du-Rhône', 'Saint-Joseph Rouge']
          : blancSeulement
              ? const ['Chablis', 'Sancerre Blanc', 'Condrieu']
              : const ['Chablis', 'Bourgogne Pinot Noir', 'Côtes-du-Rhône'];
      final repliDepart = rougeSeulement
          ? const ['Beaujolais Villages', 'Gamay de Touraine', 'Bourgogne Pinot Noir']
          : blancSeulement
              ? const ['Condrieu', 'Côtes-du-Rhône Blanc', 'Pinot Gris d\'Alsace']
              : const ['Condrieu', 'Côtes-du-Rhône Blanc', 'Beaujolais Villages'];
      final recos = _filtrerAppellations(candidatsDepart, aversions, repli: repliDepart);
      final wish = _filtrerAppellations(candidatsDepart, aversions, repli: repliDepart);
      return CellarGapAnalysis(
        totalBottles: 0,
        redRatio: 0,
        whiteRatio: 0,
        roseRatio: 0,
        sparklingRatio: 0,
        readyToDrinkCount: 0,
        inAgingCount: 0,
        pastPeakCount: 0,
        gaps: [
          CellarGapCategory(
            title: tr('Cave Vierge', 'Empty cellar'),
            status: 'warning',
            diagnosis: tr('Votre cave est actuellement vide.', 'Your cellar is empty for now.'),
            sommelierAdvice: tr('Commencez par 3 piliers indispensables : un blanc minéral vif, un rouge soyeux de plaisir et une bouteille de garde.', 'Start with 3 essentials: a crisp mineral white, a silky easy-drinking red and a bottle to age.'),
            recommendedAppellations: recos,
          ),
        ],
        shoppingWishlist: wish,
      );
    }

    int redCount = 0;
    int whiteCount = 0;
    int roseCount = 0;
    int sparklingCount = 0;
    int readyCount = 0;
    int agingCount = 0;
    int pastCount = 0;

    for (final b in available) {
      final w = b.wine;
      if (w == null) continue;
      final type = w.type.toLowerCase();
      final qty = b.quantity;

      if (type.contains('blanc') || type.contains('white')) {
        whiteCount += qty;
      } else if (type.contains('rosé') || type.contains('rose')) {
        roseCount += qty;
      } else if (type.contains('champ') || type.contains('sparkling') || type.contains('efferv')) {
        sparklingCount += qty;
      } else {
        redCount += qty;
      }

      // La maturité de [Wine.windowStatus], le seul calcul de fenêtre de l'app : lue sur
      // les dates brutes de la fiche (souvent absentes, ou corrigées depuis), l'analyse
      // annonçait 25 bouteilles prêtes quand les fiches en montraient plusieurs en garde.
      // La bouteille, pas le vin (04/12) : son format et, sans millésime, sa date d'entrée comptent. Un
      // spiritueux ou un muté oxydatif n'a pas de maturité : il n'est compté nulle part.
      final anneeCourante = DateTime.now().year;
      switch (b.statutEn(anneeCourante, storageCondition: storageCondition)) {
        case DrinkWindowStatus.tooYoung || DrinkWindowStatus.aging:
          agingCount += qty;
        case DrinkWindowStatus.inPeak:
          readyCount += qty;
        case DrinkWindowStatus.drinkSoon || DrinkWindowStatus.pastPeak:
          pastCount += qty;
        case DrinkWindowStatus.notApplicable:
          break;
      }
    }

    final redRatio = redCount / total;
    final whiteRatio = whiteCount / total;
    final roseRatio = roseCount / total;
    final sparklingRatio = sparklingCount / total;

    final gaps = <CellarGapCategory>[];
    final wishlist = <String>[];

    // 1. Diagnostic Équilibre des Couleurs (respectueux des couleurs et aversions déclarées)
    if (redRatio > 0.70 && !rougeSeulement) {
      final recos = _filtrerAppellations(
        const ['Sancerre Blanc', 'Chablis Premier Cru', 'Riesling d\'Alsace'],
        aversions,
        repli: const ['Condrieu', 'Côtes-du-Rhône Blanc', 'Pinot Gris d\'Alsace'],
      );
      gaps.add(CellarGapCategory(
        title: tr('Hégémonie des Rouges', 'Mostly reds'),
        status: 'warning',
        diagnosis: tr('{v1}% de vos bouteilles sont des rouges.', '{v1}% of your bottles are reds.', {'v1': (redRatio * 100).toStringAsFixed(0)}),
        sommelierAdvice: tr('Vous manquez d\'options vives pour les apéritifs spontanés, poissons, volailles crémées ou fromages de chèvre.', 'You\'re short of fresh options for impromptu aperitifs, fish, creamy poultry or goat\'s cheese.'),
        recommendedAppellations: recos,
      ));
      wishlist.addAll(recos.take(2));
    } else if (whiteRatio > 0.70 && !blancSeulement) {
      final recos = _filtrerAppellations(
        const ['Saint-Joseph Rouge', 'Pessac-Léognan', 'Chianti Classico'],
        aversions,
        repli: const ['Bourgogne Pinot Noir', 'Beaujolais Villages', 'Gamay de Touraine'],
      );
      gaps.add(CellarGapCategory(
        title: tr('Manque de Rouges Structurés', 'Short of structured reds'),
        status: 'warning',
        diagnosis: tr('{v1}% de blancs.', '{v1}% whites.', {'v1': (whiteRatio * 100).toStringAsFixed(0)}),
        sommelierAdvice: tr('Pour les viandes grillées ou plats mijotés d\'hiver, vous manquerez de tannins patinés.', 'For grilled meat or winter stews, you\'ll be short of mellow tannins.'),
        recommendedAppellations: recos,
      ));
      wishlist.addAll(recos.take(2));
    }

    if (sparklingCount == 0 && !eviteBulles) {
      final recos = _filtrerAppellations(
        const ['Champagne Blanc de Blancs', 'Crémant de Bourgogne', 'Franciacorta'],
        aversions,
        repli: const ['Crémant de Bourgogne', 'Franciacorta', 'Prosecco Valdobbiadene'],
      );
      gaps.add(CellarGapCategory(
        title: tr('Zéro Effervescent', 'No sparkling wine'),
        status: 'critical',
        diagnosis: tr('Aucune bouteille de bulles recensée en cave.', 'Not a single bottle of bubbles in the cellar.'),
        sommelierAdvice: tr('Un imprévu à fêter ? Avoir au moins 2 bouteilles de bulles prêtes évite l\'achat d\'urgence.', 'Something to celebrate at short notice? Keeping at least 2 bottles of bubbles ready saves a last-minute purchase.'),
        recommendedAppellations: recos,
      ));
      if (recos.isNotEmpty) wishlist.add(recos.first);
    }

    // 2. Diagnostic Maturité / Garde
    if (agingCount > 0 && readyCount < (total * 0.25)) {
      final candidatsPlaisir = blancSeulement
          ? const ['Muscadet Sèvre et Maine', 'Côtes-du-Rhône Blanc', 'Pinot Gris d\'Alsace']
          : ['Beaujolais Villages', 'Côtes-du-Rhône Méridional', tr('Languedoc frais', 'Fresh Languedoc')];
      final repliPlaisir = blancSeulement
          ? const ['Côtes-du-Rhône Blanc', 'Condrieu', 'Chablis']
          : const ['Bourgogne Pinot Noir', 'Beaujolais Villages', 'Gamay de Touraine'];
      final recos = _filtrerAppellations(candidatsPlaisir, aversions, repli: repliPlaisir);
      gaps.add(CellarGapCategory(
        title: tr('Risque d\'Infanticide Oenologique', 'Risk of opening wines too young'),
        status: 'warning',
        diagnosis: tr('Beaucoup de bouteilles en vieillissement, mais très peu prêtes à boire ({readyCount}).', 'Lots of bottles still ageing, but very few ready to drink ({readyCount}).', {'readyCount': readyCount}),
        sommelierAdvice: tr('Vous risquez d\'ouvrir prématurément de grands vins de garde. Rentrez quelques cuvées de plaisir immédiat.', 'You may end up opening great wines too early. Add a few bottles to enjoy now.'),
        recommendedAppellations: recos,
      ));
      if (recos.isNotEmpty) wishlist.add(recos.first);
    }

    if (pastCount > 0) {
      gaps.add(CellarGapCategory(
        title: tr('Bouteilles à boire sans tarder', 'Bottles to drink now'),
        status: 'critical',
        diagnosis: tr('{pastCount} bouteilles arrivent au bout de leur fenêtre, ou l\'ont passée.',
            '{pastCount} bottles are at the end of their window, or past it.', {'pastCount': pastCount}),
        sommelierAdvice: tr('Ouvrez ces bouteilles lors de vos prochains repas pour ne pas perdre leur éclat aromatique.', 'Open them at your next meals before they lose their aromas.'),
        recommendedAppellations: [],
      ));
    }

    // Si la cave est très équilibrée (ou alignée sur les préférences déclarées)
    if (gaps.isEmpty) {
      final candidats = rougeSeulement
          ? const ['Bourgogne Pinot Noir', 'Barolo', 'Beaujolais Villages']
          : blancSeulement
              ? const ['Condrieu', 'Corton-Charlemagne', 'Chablis']
              : const ['Condrieu', 'Barolo', 'Corton-Charlemagne'];
      final recos = _filtrerAppellations(
        candidats,
        aversions,
        repli: rougeSeulement
            ? const ['Bourgogne Pinot Noir', 'Beaujolais Villages', 'Gamay de Touraine']
            : blancSeulement
                ? const ['Condrieu', 'Côtes-du-Rhône Blanc', 'Chablis']
                : const ['Condrieu', 'Bourgogne Pinot Noir', 'Côtes-du-Rhône Blanc'],
      );
      gaps.add(CellarGapCategory(
        title: tr('Cave Harmonieuse & Complète', 'A balanced, complete cellar'),
        status: 'balanced',
        diagnosis: tr('Votre cave présente un équilibre remarquable en styles et en fenêtres de dégustation.', 'Your cellar is remarkably balanced in styles and drinking windows.'),
        sommelierAdvice: tr('Vous êtes paré pour tous les types de repas et célébrations.', 'You\'re ready for any meal or celebration.'),
        recommendedAppellations: recos,
      ));
      wishlist.add(tr('Cuvée coup de cœur ou d\'émotion', 'A bottle you fall for'));
    }

    return CellarGapAnalysis(
      totalBottles: total,
      redRatio: redRatio,
      whiteRatio: whiteRatio,
      roseRatio: roseRatio,
      sparklingRatio: sparklingRatio,
      readyToDrinkCount: readyCount,
      inAgingCount: agingCount,
      pastPeakCount: pastCount,
      gaps: gaps,
      shoppingWishlist: wishlist.toSet().toList(),
    );
  }
}
