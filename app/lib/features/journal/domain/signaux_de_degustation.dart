import '../../cellar/domain/wine.dart';
import '../../sommelier/domain/profil_du_vin.dart';
import 'tasting_questionnaire_result.dart';

/// Contrat JSON versionné pour les signaux sensoriels persistés dans `tasting_log`
/// (`sensory_signals`, `wine_vector_snapshot`) — fondation du Palais V3 (Cycle 1 · W3).
///
/// Toutes les fonctions sont pures et déterministes : elles n'inventent jamais un axe non
/// mesuré, figent l'estimation du vin au jour de la dégustation (avant toute évolution future
/// du moteur), et sérialisent des clés stables et triées.
class SignauxDeDegustation {
  SignauxDeDegustation._();

  static const int version = 1;

  /// Colonnes ajoutées par la migration `20261207100000_signaux_degustation_et_cadeau.sql`.
  /// Permettent un repli propre (`PGRST204`) si l'app parle à une base pas encore migrée.
  static const List<String> colonnesRecentes = [
    'sensory_signals',
    'predicted_match_score',
    'wine_vector_snapshot',
    'surprise_reason',
  ];

  static double _r2(double v) => double.parse(v.toStringAsFixed(2));

  /// Sérialise un [TastingQuestionnaireResult] pour `tasting_log.sensory_signals`.
  /// Seuls les axes réellement mesurés (non nuls) figurent dans `mesures`.
  static Map<String, dynamic> depuisQuestionnaire(TastingQuestionnaireResult r) {
    final mesures = <String, double>{
      if (r.acidity != null) 'acidity': _r2(r.acidity!),
      if (r.tannins != null) 'tannins': _r2(r.tannins!),
      if (r.body != null) 'body': _r2(r.body!),
      if (r.oak != null) 'oak': _r2(r.oak!),
      if (r.mineralite != null) 'mineralite': _r2(r.mineralite!),
      if (r.effervescence != null) 'effervescence': _r2(r.effervescence!),
    };
    return {
      'v': version,
      'express': r.isExpressMode,
      if (r.jugements.isNotEmpty) 'jugements': Map<String, String>.from(r.jugements),
      'mesures': mesures,
      if (r.perceivedAromas.isNotEmpty) 'aromes': (r.perceivedAromas.toList()..sort()),
      if (r.customAromas.isNotEmpty) 'aromes_libres': List<String>.from(r.customAromas),
      if (r.whatLikedMost.isNotEmpty) 'aime': (r.whatLikedMost.toList()..sort()),
      if (r.whatDislikedMost.isNotEmpty) 'aime_pas': (r.whatDislikedMost.toList()..sort()),
      if (r.wouldBuyAgain.isNotEmpty) 'racheter': r.wouldBuyAgain,
      if (r.foodPairingSynergy != null && r.foodPairingSynergy!.isNotEmpty) 'accord_plat': r.foodPairingSynergy,
      if (r.idealMoment.isNotEmpty) 'moment': r.idealMoment,
      if (r.mouthfeelTexture != null && r.mouthfeelTexture!.isNotEmpty) 'texture': r.mouthfeelTexture,
      if (r.fruitProfile != null && r.fruitProfile!.isNotEmpty) 'fruit': r.fruitProfile,
    };
  }

  /// Sérialise la gorgée rapide d'une dégustation hors-cave (texture, fruit, rachat,
  /// jugements directionnels). Retourne `null` si aucun signal de gorgée n'a été saisi.
  static Map<String, dynamic>? depuisGorgee({
    String? texture,
    String? fruit,
    String? racheter,
    Map<String, String> jugements = const {},
  }) {
    final t = texture?.trim();
    final f = fruit?.trim();
    final r = racheter?.trim();
    final aTexture = t != null && t.isNotEmpty;
    final aFruit = f != null && f.isNotEmpty;
    final aRachat = r != null && r.isNotEmpty;
    if (!aTexture && !aFruit && !aRachat && jugements.isEmpty) return null;
    return {
      'v': version,
      'express': true,
      if (jugements.isNotEmpty) 'jugements': Map<String, String>.from(jugements),
      'mesures': const <String, double>{},
      if (aRachat) 'racheter': r,
      if (aTexture) 'texture': t,
      if (aFruit) 'fruit': f,
    };
  }

  /// Le chemin inverse de [depuisQuestionnaire] et [depuisGorgee] : ce que la personne avait dit du vin,
  /// relu de sa dégustation. `null` si elle n'avait rien dit.
  static TastingQuestionnaireResult? versQuestionnaire(
    Map<String, dynamic>? signaux, {
    required double note,
    required String profileId,
    required String profileName,
  }) {
    if (signaux == null || signaux.isEmpty) return null;
    Set<String> ensemble(String cle) => {
          if (signaux[cle] case final List<dynamic> l) for (final e in l) '$e',
        };
    double? mesure(String cle) => switch (signaux['mesures']) {
          final Map<dynamic, dynamic> m when m[cle] is num => (m[cle] as num).toDouble(),
          _ => null,
        };
    return TastingQuestionnaireResult(
      emojiImpression: 2,
      noteOutOf10: note,
      perceivedAromas: ensemble('aromes'),
      aromaIntensity: 0.5,
      acidity: mesure('acidity'),
      tannins: mesure('tannins'),
      body: mesure('body'),
      oak: mesure('oak'),
      mineralite: mesure('mineralite'),
      effervescence: mesure('effervescence'),
      length: 0.5,
      wouldBuyAgain: signaux['racheter']?.toString() ?? '',
      idealMoment: signaux['moment']?.toString() ?? '',
      whatLikedMost: ensemble('aime'),
      whatDislikedMost: ensemble('aime_pas'),
      jugements: {
        if (signaux['jugements'] case final Map<dynamic, dynamic> j) for (final e in j.entries) '${e.key}': '${e.value}',
      },
      mouthfeelTexture: signaux['texture']?.toString(),
      fruitProfile: signaux['fruit']?.toString(),
      isExpressMode: signaux['express'] == true,
      profileId: profileId,
      profileName: profileName,
    );
  }

  /// Figement du profil estimé du vin au jour de la dégustation (0..10 par axe + famille).
  /// Retourne `null` pour un spiritueux / non-vin sans famille de palais.
  static Map<String, dynamic>? snapshotVin(Wine vin, {DateTime? le}) {
    final p = ProfilDuVin.deLaCave(vin, le: le);
    if (p.famille == null) return null;
    return {
      'famille': p.famille,
      'axes': {
        for (final e in p.valeurs.entries) e.key: _r2(e.value * 10),
      },
      if (p.surs.isNotEmpty) 'surs': (p.surs.toList()..sort()),
    };
  }

  /// Vrai uniquement si l'erreur PostgREST/Postgres signale une colonne pas encore migrée
  /// (`PGRST204` / `42703` / `does not exist`), afin de ne jamais masquer une vraie contrainte.
  static bool estErreurColonneAbsente(Object erreur) {
    final s = erreur.toString();
    return s.contains('PGRST204') ||
        s.contains('42703') ||
        (s.contains('column') && s.contains('does not exist')) ||
        (s.contains('Could not find') &&
            colonnesRecentes.any((col) => s.contains(col)));
  }

  /// Retourne une copie de [payload] sans les 4 colonnes de la migration Cycle 1
  /// (pour un repli propre sur une base pas encore migrée).
  static Map<String, dynamic> sansColonnesRecentes(Map<String, dynamic> payload) {
    final copie = Map<String, dynamic>.from(payload);
    for (final col in colonnesRecentes) {
      copie.remove(col);
    }
    return copie;
  }
}
