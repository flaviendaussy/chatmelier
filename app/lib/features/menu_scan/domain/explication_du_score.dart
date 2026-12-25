import '../../auth/domain/aversion.dart';
import '../../auth/domain/palais.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/domain/v3/auto_calibration.dart';
import '../../auth/domain/v3/modele_palais_v3.dart';
import '../../cellar/domain/type_de_vin.dart';
import '../../cellar/domain/wine.dart';
import '../../sommelier/domain/profil_du_vin.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import 'carte_de_la_cave.dart';
import 'menu_wine.dart';

/// Une raison du pourcentage « pour vous » : ce qu'elle dit, et ce qu'elle a pesé.
class RaisonDuScore {
  final String phrase;
  final double points;
  const RaisonDuScore(this.phrase, this.points);
}

/// Pourquoi un vin de la carte vous va, ou non (V2.5 · F1).
///
/// 13/10, Flavien : « ça m'affiche "taillé pour vous". je devrais pouvoir cliquer sur chaque
/// vin pour savoir pourquoi un vin est taillé pour moi ou pas ». L'explication est le calcul
/// lui-même, pas un récit après coup : chaque raison est un terme de la somme, et le
/// pourcentage affiché en est le total. Une raison qu'on ne pourrait pas compter ne
/// s'affiche pas.
class ExplicationDuScore {
  /// Tout vin part de là ; les raisons l'éloignent ou le rapprochent de vos goûts.
  static const depart = 70.0;
  static const plancher = 35.0;
  static const plafond = 99.0;

  /// Le seuil de « Taillé pour vous », celui du drapeau de la carte.
  static const seuilTaillePourVous = 78.0;

  /// Le pourcentage, borné et arrondi.
  final double score;

  /// La somme avant bornes : au-delà du plafond ou en deçà du plancher, le pourcentage est ramené.
  final double brut;

  /// Les raisons, de la plus lourde à la plus légère ; celles qui ne pèsent rien n'y sont pas.
  final List<RaisonDuScore> raisons;

  /// Base de départ réelle du calcul (70 % en V2, taux calibré de la famille en Palais V4).
  final double baseDepart;

  /// Fiabilité globale dans `[0, 1]` (épistémique + aléatoire). Nulle en V2.
  final double? confiance;

  /// Borne basse de la fourchette crédible (Option B, 5..99), nulle en V2.
  final double? scoreMin;

  /// Borne haute de la fourchette crédible (Option B, 5..99), nulle en V2.
  final double? scoreMax;

  /// Note attendue sur 10 (Palais V4), nulle en V2.
  final double? notePredite;

  /// Désaccord local des notes dans ce style (incertitude aléatoire, >= 0).
  final double? incertitudeAleatoire;

  /// Nombre effectif de vins proches renseignant la prédiction.
  final int? nbVinsProches;

  /// Libellé du pôle de plaisir multimodal qui correspond le mieux (si pertinent).
  final String? libellePole;

  const ExplicationDuScore({
    required this.score,
    required this.brut,
    required this.raisons,
    this.baseDepart = depart,
    this.confiance,
    this.scoreMin,
    this.scoreMax,
    this.notePredite,
    this.incertitudeAleatoire,
    this.nbVinsProches,
    this.libellePole,
  });

  bool get borne => brut != score && (brut > plafond || brut < plancher);

  /// Vrai quand le style a des notes très contrastées dans le journal (incertitude aléatoire).
  bool get styleVariable => (incertitudeAleatoire ?? 0.0) >= 0.90 && (nbVinsProches ?? 0) >= 2;

  /// Option B : affiche une fourchette quand la fiabilité est faible, le style variable, ou la fourchette large.
  bool get estIncertain =>
      confiance != null &&
      scoreMin != null &&
      scoreMax != null &&
      (confiance! < 0.55 || styleVariable || (scoreMax! - scoreMin!) >= 16.0);

  /// Pourcentage affiché selon l'Option B : chiffre net si fiable (« 86 % »),
  /// fourchette crédible si incertain (« 58–78 % »).
  String get scoreAffiche {
    if (estIncertain) {
      final lo = scoreMin!.round();
      final hi = scoreMax!.round();
      if (hi > lo) {
        return tr('{min}–{max} %', '{min}–{max}%', {'min': lo, 'max': hi});
      }
    }
    return tr('{p} %', '{p}%', {'p': score.round()});
  }

  /// Courte étiquette de fiabilité (uniquement quand elle apporte une nuance utile).
  String? get badgeFiabilite {
    final c = confiance;
    if (c == null) return null;
    if (styleVariable) return tr('Style variable', 'Mixed history');
    if (estIncertain) {
      return (nbVinsProches ?? 0) == 0
          ? tr('Découverte', 'Discovery')
          : tr('Peu de repères', 'Early estimate');
    }
    if (c >= 0.75) return tr('Fiabilité élevée', 'High confidence');
    return tr('Fiabilité moyenne', 'Moderate confidence');
  }

  /// Phrase de fiabilité complète pour la feuille de détail.
  String? get detailFiabilite {
    final c = confiance;
    if (c == null) return null;
    final n = nbVinsProches ?? 0;
    if (styleVariable) {
      return tr(
        'Style irrégulier dans votre journal ({n} vins proches avec des avis partagés).',
        'Mixed ratings in your journal ({n} nearby wines with varying scores).',
        {'n': n},
      );
    }
    if (estIncertain) {
      if (n == 0) {
        return tr(
          'Piste à explorer : aucun vin vraiment proche goûté pour l\'instant.',
          'Discovery pick: no closely matching wine tasted yet.',
        );
      }
      if (n == 1) {
        return tr('Estimation prudente : un seul vin proche goûté dans ce style.', 'Early estimate: only one nearby wine tasted in this style.');
      }
      return tr(
        'Estimation prudente : encore peu de repères proches ({n} vins) dans ce style.',
        'Early estimate: still few nearby references ({n} wines) in this style.',
        {'n': n},
      );
    }
    if (c >= 0.75) {
      return tr(
        'Fiabilité élevée, appuyée sur {n} dégustations proches.',
        'High confidence, backed by {n} closely matching tastings.',
        {'n': n < 1 ? 1 : n},
      );
    }
    return tr(
      'Fiabilité correcte ({n} vins proches) : se précisera encore avec vos prochaines notes.',
      'Moderate confidence ({n} nearby wines): will sharpen with upcoming tastings.',
      {'n': n < 1 ? 1 : n},
    );
  }

  /// Le verdict en quelques mots, du même seuil que le drapeau « Taillé pour vous ».
  static String verdict(double score) {
    if (score >= seuilTaillePourVous) return tr('Taillé pour vous', 'Made for you');
    if (score >= 65) return tr('Proche de vos goûts', 'Close to your taste');
    if (score >= 50) return tr('Un peu loin de vos goûts', 'A little far from your taste');
    return tr('Loin de vos goûts', 'Far from your taste');
  }

  /// La ligne sous le pourcentage. 08/12, Caro devant « Proche de vos goûts — Des tanins marqués, que vous
  /// n'aimez pas » : « la phrase ne fait pas sens ». Le verdict est suivi de la plus lourde des raisons qui vont
  /// dans son sens ; la plus lourde des raisons contraires, si elle pèse (3 points ou plus), vient à part —
  /// un bémol sous un verdict favorable, un atout sous un verdict défavorable.
  ({String phrase, RaisonDuScore? contraire}) get enBref {
    final favorable = score >= 65;
    bool dansLeSens(RaisonDuScore r) => favorable ? r.points > 0 : r.points < 0;
    RaisonDuScore? laPlusLourde(Iterable<RaisonDuScore> rs) =>
        rs.fold<RaisonDuScore?>(null, (m, r) => m == null || r.points.abs() > m.points.abs() ? r : m);
    final pour = laPlusLourde(raisons.where(dansLeSens));
    final contre = laPlusLourde(raisons.where((r) => !dansLeSens(r) && r.points.abs() >= 3));
    final v = verdict(score);
    return (phrase: pour == null ? v : '$v — ${pour.phrase}', contraire: contre);
  }

  /// Le calcul pour un [Wine] de cave ou du journal : point d'entrée unique partagé entre
  /// Solo, Consulter, RAG, accords mets-vins et prédiction enregistrée au journal.
  /// Retourne `null` pour un spiritueux/non-vin ou un palais trop peu renseigné.
  static ExplicationDuScore? pourUnVin(Wine vin, TasteProfile? profil, {int? annee}) {
    if (profil == null || !profil.isWellProvided) return null;
    if (!TypeDeVin.estUnVin(vin.type)) return null;
    return expliquer(CarteDeLaCave.depuisLeVin(vin, id: vin.id, annee: annee), profil);
  }

  /// Score prédit (35..99) pour [vin] avant apprentissage de la dégustation, ou `null`.
  static double? scorePreditPourVin(Wine vin, TasteProfile? profil, {int? annee}) =>
      pourUnVin(vin, profil, annee: annee)?.score;

  /// Évaluation unifiée Palais V4 sur un [MenuWine] dès que [modeleV3] dispose de signaux V3/V4
  /// (journal, duels, repères boissons ou prior cave), avec repli transparent sur [expliquer] sinon.
  static ExplicationDuScore? expliquerAvecModele(
    MenuWine wine,
    TasteProfile? profile,
    ModelePalaisV3? modeleV3, {
    ContexteDegustation contexte = ContexteDegustation.neutre,
  }) {
    if (modeleV3 != null && modeleV3.aDesSignauxV3) {
      final res = modeleV3.evaluerMenuWine(wine, contexte: contexte);
      if (res != null) return res.versExplicationDuScore();
    }
    return expliquer(wine, profile);
  }

  /// Évaluation unifiée Palais V4 sur un [Wine] (y compris vins mutés : Porto, Sherry, VDN),
  /// avec repli transparent sur [pourUnVin].
  static ExplicationDuScore? pourUnVinAvecModele(
    Wine vin,
    TasteProfile? profil,
    ModelePalaisV3? modeleV3, {
    int? annee,
    ContexteDegustation contexte = ContexteDegustation.neutre,
  }) {
    if (modeleV3 != null && modeleV3.aDesSignauxV3) {
      final res = modeleV3.evaluerWine(
        vin,
        le: annee != null ? DateTime(annee, 6, 1) : null,
        contexte: contexte,
      );
      if (res != null) return res.versExplicationDuScore();
    }
    if (!TypeDeVin.estUnVin(vin.type)) return null;
    return pourUnVin(vin, profil, annee: annee);
  }

  /// Score prédit (35..99) par Palais V3 (repli V2) pour [vin] avant apprentissage.
  static double? scorePreditAvecModele(
    Wine vin,
    TasteProfile? profil,
    ModelePalaisV3? modeleV3, {
    int? annee,
  }) =>
      pourUnVinAvecModele(vin, profil, modeleV3, annee: annee)?.score;

  /// Première région favorite reconnue dans la région ou l'appellation du vin ; nulle sinon.
  static String? correspondRegion(MenuWine wine, List<String> favoriteRegions) {
    final region = (wine.region ?? '').toLowerCase();
    final appellation = (wine.appellation ?? '').toLowerCase();
    if (region.isEmpty && appellation.isEmpty) return null;
    for (final r in favoriteRegions) {
      final propre = r.trim();
      if (propre.isEmpty) continue;
      final cle = propre.toLowerCase();
      if (region.contains(cle) || appellation.contains(cle)) return propre;
    }
    return null;
  }

  /// Premier cépage favori reconnu dans ceux du vin ; nul sinon.
  static String? correspondCepage(MenuWine wine, List<String> favoriteGrapes) {
    if (wine.grapes.isEmpty) return null;
    for (final g in favoriteGrapes) {
      final propre = g.trim();
      if (propre.isEmpty) continue;
      final cle = propre.toLowerCase();
      if (wine.grapes.any((wg) => wg.toLowerCase().contains(cle))) return propre;
    }
    return null;
  }

  /// Le calcul de `MenuWineMatchCalculator`, raison par raison. Nul quand le palais n'est
  /// pas assez renseigné pour juger : on ne devine pas un accord.
  static ExplicationDuScore? expliquer(MenuWine wine, TasteProfile? profile) {
    if (profile == null || !profile.isWellProvided) return null;
    final raisons = <RaisonDuScore>[];
    var score = depart;
    void compter(double points, String phrase) {
      score += points;
      raisons.add(RaisonDuScore(phrase, points));
    }

    // Une préférence vide (« ») contenait tout vin : chaque vin gagnait la région ou le
    // cépage « préféré ». Elle ne compte plus.
    List<String> remplies(List<String> l) => [for (final x in l) if (x.trim().isNotEmpty) x];

    // 1. La couleur.
    final types = [for (final t in remplies(profile.favoriteTypes)) sansAccents(t)];
    if (types.isNotEmpty) {
      final aimee = _couleurAimee(wine, types);
      if (aimee != null) {
        compter(4.0, aimee);
      } else if (types.any(_ditUneCouleur)) {
        // « Vins nature » seul ne dit aucune couleur : il n'en exclut aucune.
        compter(-10.0, tr('Pas dans vos couleurs préférées', 'Not one of your favourite styles'));
      }
    }

    // 2. La région ou l'appellation.
    final regionAimee = correspondRegion(wine, profile.favoriteRegions);
    if (regionAimee != null) {
      compter(4.0, tr('{region}, l\'une de vos régions préférées', '{region}, one of your favourite regions',
          {'region': regionAimee}));
    }

    // 3. Le cépage.
    final cepageAime = correspondCepage(wine, profile.favoriteGrapes);
    if (cepageAime != null) {
      compter(4.0, tr('{cepage}, l\'un de vos cépages préférés', '{cepage}, one of your favourite grapes',
          {'cepage': cepageAime}));
    }

    // 4. Ce que vous n'aimez pas.
    // Progressif (02/12) : rien jusqu'au confort, puis jusqu'au plafond (Aversion.partReveillee).
    final aversions = Aversion.lire(profile.dislikedCharacteristics);
    void malus(Aversion a, double v, double plafond, String franc, String nuance) {
      if (!aversions.contains(a)) return;
      final part = a.partDansLeVin(v, rouge: wine.isRed);
      final points = ((-plafond * part) * 2).round() / 2;
      if (points <= -0.5) compter(points, Aversion.nuance(part) ? nuance : franc);
    }
    malus(Aversion.tanins, wine.metrics.tannins, 25, tr('Des tanins marqués, que vous n\'aimez pas', 'Firm tannins, which you don\'t like'),
        tr('Un peu de tanins, que vous n\'aimez pas', 'Some tannins, which you don\'t like'));
    malus(Aversion.boise, wine.metrics.oak, 25, tr('Un boisé marqué, que vous n\'aimez pas', 'Pronounced oak, which you don\'t like'),
        tr('Un peu de boisé, que vous n\'aimez pas', 'A touch of oak, which you don\'t like'));
    malus(Aversion.acidite, wine.metrics.acidity, 20, tr('Une acidité vive, que vous n\'aimez pas', 'Sharp acidity, which you don\'t like'),
        tr('Une certaine fraîcheur, que vous n\'aimez pas trop', 'Some freshness, which you don\'t much like'));
    malus(Aversion.douceur, ProfilDuVin.douceurDeLaCarte(wine), 20, tr('Du sucre, que vous n\'aimez pas', 'Sweetness, which you don\'t like'),
        tr('Une pointe de sucre, que vous n\'aimez pas', 'A hint of sweetness, which you don\'t like'));
    if (aversions.contains(Aversion.alcool) && wine.alcoholPct != null) {
      final part = Aversion.partPourAlcool(wine.alcoholPct);
      final points = ((-15 * part) * 2).round() / 2;
      if (points <= -0.5) {
        compter(
          points,
          Aversion.nuance(part)
              ? tr('Un titre alcoolique un peu élevé, que vous n\'aimez pas trop',
                  'A slightly high alcohol level, which you don\'t much like')
              : tr('Un vin généreux en alcool, que vous n\'aimez pas',
                  'High alcohol, which you don\'t like'),
        );
      }
    }

    // 5. Le palais de la famille du vin, axe par axe (V2.6 · P5) : un rouge se compare au
    // palais des rouges, un blanc à celui des blancs — douceur, fraîcheur, corps, tanins,
    // boisé, évolution. Proche, des points ; loin, on en perd. Un axe dont on ne sait rien
    // ne dit rien ; un axe deviné pèse un tiers, un axe bien établi plein, comme à table.
    // La phrase dit l'écart tel qu'il est, le poids dit ce qu'il coûte : un vin « un peu plus
    // corsé que ce que vous aimez » peut encore gagner un point.
    final famille = TasteProfile.familleDe(wine.wineType);
    if (famille != null) {
      final palais = profile.palaisPour(famille);
      final vin = ProfilDuVin.deLaCarte(wine);
      for (final axe in AxesDuPalais.de(famille)) {
        final v = vin.sur10(axe);
        if (v == null || !palais.connait(axe)) continue;
        // L'écart à ce qui plaît : au point préféré, ou aux plages que la carte des goûts a
        // tirées des vins goûtés (un vin très boisé peut plaire à qui préfère le peu boisé).
        final signe = palais.ecartA(axe, v);
        final ecart = signe.abs();
        final confiance = palais.confianceDe(axe);
        final poids = (0.35 + 0.65 * confiance) * (_poidsDesAxes[axe] ?? 1.0);
        // La douceur se sent par paliers : de sec à demi-sec, deux points sur dix changent
        // de vin.
        final sensible = ecart * (axe == AxesDuPalais.douceur ? 1.6 : 1.0);
        var points = (2.0 * poids * (2.5 - sensible)).clamp(-12.0, 5.0);
        // Un axe seulement deviné peut écarter un vin, pas le rapprocher : ne rien savoir ne
        // doit pas flatter (V2.3 · K5).
        if (confiance == 0 && points > 0.5) points = 0.5;
        // Dans une plage qui plaît, un axe ne retire jamais de points : la phrase dirait « comme vous
        // les aimez » en en enlevant (audit du 01/12).
        final plait = palais.plait(axe, v);
        if (plait && points < 0) points = 0;
        // Hors des plages qui plaisent, quand la carte des goûts en a tiré, l'axe coûte toujours,
        // et d'autant plus que le vin s'en éloigne : « un peu plus vif que ce que vous aimez »
        // rapportait un point, et un Barolo restait à 74 % pour qui aime les rouges souples
        // (point du lot 0, § 8). Sans plage, la tolérance autour du point préféré demeure.
        if (!plait && (palais.zones[axe]?.isNotEmpty ?? false)) {
          final horsDesPlages = (-2.0 * poids * sensible).clamp(-12.0, 0.0);
          if (horsDesPlages < points) points = horsDesPlages;
        }
        // Au demi-point : un écart qui ne pèse presque rien ne s'affiche pas, et le total
        // reste la somme de ce qui s'affiche.
        points = (points * 2).round() / 2;
        // Dans une plage qui plaît, le vin est « comme vous l'aimez », même loin du point
        // préféré : c'est ce que la carte des goûts a vu.
        if (points != 0) compter(points, _phraseDeLAxe(axe, plait ? 0 : ecart, signe > 0));
      }
    }

    // Une même raison ne s'affiche qu'une fois, avec son poids total.
    final parPhrase = <String, double>{};
    for (final r in raisons) {
      parPhrase[r.phrase] = (parPhrase[r.phrase] ?? 0) + r.points;
    }
    final fusionnees = [
      for (final x in parPhrase.entries)
        if (x.value != 0) RaisonDuScore(x.key, x.value),
    ]..sort((a, b) => b.points.abs().compareTo(a.points.abs()));

    return ExplicationDuScore(
      score: score.clamp(plancher, plafond).roundToDouble(),
      brut: score,
      raisons: fusionnees,
    );
  }

  /// Ce que pèse chaque axe dans le pourcentage : la douceur et les tanins partagent le
  /// plus les gens ; l'élevage et l'âge, moins.
  static const Map<String, double> _poidsDesAxes = {
    AxesDuPalais.douceur: 1.2,
    AxesDuPalais.tanins: 1.1,
    AxesDuPalais.corps: 1.0,
    AxesDuPalais.fraicheur: 1.0,
    AxesDuPalais.boise: 0.8,
    AxesDuPalais.evolution: 0.7,
  };

  /// L'écart d'un vin à vos goûts sur un axe, en une phrase : proche, un peu, plus, bien plus.
  static String _phraseDeLAxe(String axe, double ecart, bool plus) {
    final bande = ecart <= 1.5 ? 0 : (ecart <= 3 ? 1 : (ecart < 5 ? 2 : 3));
    return switch ((axe, bande, plus)) {
      (AxesDuPalais.tanins, 0, _) => tr('Des tanins comme vous les aimez', 'Tannins the way you like them'),
      (AxesDuPalais.tanins, 1, true) => tr('Un peu plus tannique que ce que vous aimez', 'A little more tannic than you like'),
      (AxesDuPalais.tanins, 1, false) => tr('Un peu moins tannique que ce que vous aimez', 'A little less tannic than you like'),
      (AxesDuPalais.tanins, 2, true) => tr('Plus tannique que ce que vous aimez', 'More tannic than you like'),
      (AxesDuPalais.tanins, 2, false) => tr('Moins tannique que ce que vous aimez', 'Less tannic than you like'),
      (AxesDuPalais.tanins, _, true) => tr('Bien plus tannique que ce que vous aimez', 'Much more tannic than you like'),
      (AxesDuPalais.tanins, _, false) => tr('Bien moins tannique que ce que vous aimez', 'Much less tannic than you like'),
      (AxesDuPalais.corps, 0, _) => tr('Un corps comme vous l\'aimez', 'Body the way you like it'),
      (AxesDuPalais.corps, 1, true) => tr('Un peu plus corsé que ce que vous aimez', 'A little fuller-bodied than you like'),
      (AxesDuPalais.corps, 1, false) => tr('Un peu plus léger que ce que vous aimez', 'A little lighter than you like'),
      (AxesDuPalais.corps, 2, true) => tr('Plus corsé que ce que vous aimez', 'Fuller-bodied than you like'),
      (AxesDuPalais.corps, 2, false) => tr('Plus léger que ce que vous aimez', 'Lighter than you like'),
      (AxesDuPalais.corps, _, true) => tr('Bien plus corsé que ce que vous aimez', 'Much fuller-bodied than you like'),
      (AxesDuPalais.corps, _, false) => tr('Bien plus léger que ce que vous aimez', 'Much lighter than you like'),
      (AxesDuPalais.fraicheur, 0, _) => tr('Une fraîcheur comme vous l\'aimez', 'Freshness the way you like it'),
      (AxesDuPalais.fraicheur, 1, true) => tr('Un peu plus vif que ce que vous aimez', 'A little crisper than you like'),
      (AxesDuPalais.fraicheur, 1, false) => tr('Un peu plus rond que ce que vous aimez', 'A little softer than you like'),
      (AxesDuPalais.fraicheur, 2, true) => tr('Plus vif que ce que vous aimez', 'Crisper than you like'),
      (AxesDuPalais.fraicheur, 2, false) => tr('Plus rond que ce que vous aimez', 'Softer than you like'),
      (AxesDuPalais.fraicheur, _, true) => tr('Bien plus vif que ce que vous aimez', 'Much crisper than you like'),
      (AxesDuPalais.fraicheur, _, false) => tr('Bien plus rond que ce que vous aimez', 'Much softer than you like'),
      (AxesDuPalais.douceur, 0, _) => tr('Une douceur comme vous l\'aimez', 'Sweetness the way you like it'),
      (AxesDuPalais.douceur, 1, true) => tr('Un peu plus doux que ce que vous aimez', 'A little sweeter than you like'),
      (AxesDuPalais.douceur, 1, false) => tr('Un peu plus sec que ce que vous aimez', 'A little drier than you like'),
      (AxesDuPalais.douceur, 2, true) => tr('Plus doux que ce que vous aimez', 'Sweeter than you like'),
      (AxesDuPalais.douceur, 2, false) => tr('Plus sec que ce que vous aimez', 'Drier than you like'),
      (AxesDuPalais.douceur, _, true) => tr('Bien plus doux que ce que vous aimez', 'Much sweeter than you like'),
      (AxesDuPalais.douceur, _, false) => tr('Bien plus sec que ce que vous aimez', 'Much drier than you like'),
      (AxesDuPalais.boise, 0, _) => tr('Un boisé comme vous l\'aimez', 'Oak the way you like it'),
      (AxesDuPalais.boise, 1, true) => tr('Un peu plus boisé que ce que vous aimez', 'A little oakier than you like'),
      (AxesDuPalais.boise, 1, false) => tr('Un peu moins boisé que ce que vous aimez', 'A little less oaky than you like'),
      (AxesDuPalais.boise, 2, true) => tr('Plus boisé que ce que vous aimez', 'Oakier than you like'),
      (AxesDuPalais.boise, 2, false) => tr('Moins boisé que ce que vous aimez', 'Less oaky than you like'),
      (AxesDuPalais.boise, _, true) => tr('Bien plus boisé que ce que vous aimez', 'Much oakier than you like'),
      (AxesDuPalais.boise, _, false) => tr('Bien moins boisé que ce que vous aimez', 'Much less oaky than you like'),
      (AxesDuPalais.evolution, 0, _) => tr('À l\'âge où vous l\'aimez', 'At the age you like'),
      (AxesDuPalais.evolution, 1, true) => tr('Un peu plus évolué que ce que vous aimez', 'A little more mature than you like'),
      (AxesDuPalais.evolution, 1, false) => tr('Un peu plus jeune que ce que vous aimez', 'A little younger than you like'),
      (AxesDuPalais.evolution, 2, true) => tr('Plus évolué que ce que vous aimez', 'More mature than you like'),
      (AxesDuPalais.evolution, 2, false) => tr('Plus jeune que ce que vous aimez', 'Younger than you like'),
      (AxesDuPalais.evolution, _, true) => tr('Bien plus évolué que ce que vous aimez', 'Much more mature than you like'),
      (AxesDuPalais.evolution, _, false) => tr('Bien plus jeune que ce que vous aimez', 'Much younger than you like'),
      _ => AxesDuPalais.nom(axe),
    };
  }

  /// Les styles préférés viennent de l'éditeur (« Blanc sec minéral & tendu »), du palais de départ
  /// (« Rouge ») ou d'une autre langue : on les lit sans accents, en français, anglais, espagnol, italien.
  static final _rouges = RegExp(r'\brouge|\breds?\b|\btint|\bross');
  static final _blancs = RegExp(r'\bblanc|\bwhite|\bblanco|\bbianc');
  static final _roses = RegExp(r'\broses?\b|\brosad|\brosat');
  static final _bulles = RegExp(r'\bbull|\bchamp|\befferv|\bsparkl|\bespum|\bspuman|\bcremant');
  static final _doux = RegExp(r'\bmoelleu|\bliquoreu|\bsweet|\bdessert|\bdulce|\bdolc');
  static final _nature = RegExp(r'\bnature|\bnatural|\bbiodyn');

  static bool _ditUneCouleur(String t) =>
      [_rouges, _blancs, _roses, _bulles, _doux].any((m) => m.hasMatch(t));

  /// La couleur ou le style du vin parmi les préférés, dits comme une raison ; nulle sinon.
  static String? _couleurAimee(MenuWine wine, Iterable<String> types) {
    final vinDoux = wine.wineType.toLowerCase().contains('dessert') || wine.metrics.sweetness >= 5;
    final enClair = sansAccents('${wine.name} ${wine.tags.join(' ')} ${wine.sommelierComment ?? ''}');
    final vinNature = _nature.hasMatch(enClair) || enClair.contains('sans soufre') || enClair.contains('sans sulfite');
    for (final t in types) {
      if (wine.isRed && _rouges.hasMatch(t)) return tr('Vous aimez les rouges', 'You like reds');
      if (wine.isRose && _roses.hasMatch(t)) return tr('Vous aimez les rosés', 'You like rosés');
      if (wine.isSparkling && _bulles.hasMatch(t)) return tr('Vous aimez les bulles', 'You like sparkling wines');
      // « Moelleux » : les vins doux, quelle que soit leur couleur, et eux seuls.
      if (vinDoux && _doux.hasMatch(t)) return tr('Vous aimez les vins doux', 'You like sweet wines');
      if (wine.isWhite && _blancs.hasMatch(t)) return tr('Vous aimez les blancs', 'You like whites');
      if (vinNature && _nature.hasMatch(t)) return tr('Vous aimez les vins nature', 'You like natural wines');
    }
    return null;
  }
}
