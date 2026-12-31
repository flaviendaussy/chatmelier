import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../cellar/domain/wine.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import '../../offline/data/offline_storage_service.dart';
import '../../offline/domain/offline_action.dart';
import '../../offline/presentation/sync_provider.dart';
import '../domain/signaux_de_degustation.dart';
import '../domain/tasting_questionnaire_result.dart';

/// Un vin bu hors de sa cave, tel qu'on le retient.
class VinBuDehors {
  final String nom;
  final String? producteur;
  final int? millesime;
  final String? region;

  /// Le pays, s'il est lu sur l'étiquette ou saisi : jamais deviné (V2.4 · R1).
  final String? pays;

  /// `red`, `white`, `rose`, `sparkling`… comme la colonne `wine_type`.
  final String couleur;

  /// Les cépages quand on les sait (la carte, l'étiquette) : la fiche du vin les garde.
  final List<String> cepages;

  /// Nulle tant que la personne n'a pas noté : on n'invente pas un avis.
  final double? note;

  /// Date de la dégustation (par défaut maintenant ; conservée lors d'un import historique Vivino).
  final DateTime? dateDegustation;
  final String? lieu;
  final String? plat;
  final String? notes;
  final String? photoUrl;
  final List<String> convives;

  /// Faux à une table : chaque convive note sur son propre téléphone, et ses goûts ne
  /// doivent pas entrer dans un profil local à son nom chez quelqu'un d'autre.
  final bool convivesApprennent;
  final bool coupDeCoeur;

  // Niveau « Gorgée », facultatif.
  final String? texture;
  final String? fruit;
  final String? racheter;

  /// Le « pour vous » de la personne principale (V2.6 · P6) : axe → `trop`, `juste` ou
  /// `pas_assez`. Il est à elle : les convives nommés ne le reçoivent pas.
  final Map<String, String> jugements;

  // La fiche du vin telle que le scan l'a lue (05/12, « Déguster ») : la ligne `wines` garde la richesse de
  // l'étiquette, et la dégustation montre la vraie courbe de garde. Tout est facultatif.
  final String? appellation;
  final String? sousRegion;
  final String? classification;
  final String? cuvee;
  final double? alcool;
  final String? notesDeLaFiche;
  final String? resume;
  final List<String> accords;
  final int? debutGarde;
  final int? finGarde;
  final int? debutApogee;
  final int? finApogee;
  final String? elevageType;
  final int? elevageMois;

  /// Les métadonnées de l'apogée (`Apogee.metadonnees`), écrites dans `external_links`.
  final Map<String, dynamic>? metaApogee;

  /// Les cépages avec leur part, quand la lecture la donne : préférés à [cepages] pour la fiche.
  final List<Grape> grapes;

  /// Les élevages que la base accepte (`wines_elevage_type_check`).
  static const elevagesConnus = {'inox', 'beton', 'barrique', 'foudre', 'amphore', 'oeuf', 'bouteille'};

  /// Les cépages tels que la colonne `grapes` les garde.
  List<Map<String, dynamic>> get cepagesDeLaFiche => grapes.isNotEmpty
      ? [for (final g in grapes) g.toJson()]
      : [for (final c in cepages) {'name': c, 'pct': null}];

  const VinBuDehors({
    required this.nom,
    this.producteur,
    this.millesime,
    this.region,
    this.pays,
    this.couleur = 'red',
    this.cepages = const [],
    this.note,
    this.dateDegustation,
    this.lieu,
    this.plat,
    this.notes,
    this.photoUrl,
    this.convives = const [],
    this.convivesApprennent = false,
    this.coupDeCoeur = false,
    this.texture,
    this.fruit,
    this.racheter,
    this.jugements = const {},
    this.appellation,
    this.sousRegion,
    this.classification,
    this.cuvee,
    this.alcool,
    this.notesDeLaFiche,
    this.resume,
    this.accords = const [],
    this.debutGarde,
    this.finGarde,
    this.debutApogee,
    this.finApogee,
    this.elevageType,
    this.elevageMois,
    this.metaApogee,
    this.grapes = const [],
  });

  /// Les colonnes de `wines` que la fiche du scan remplit, sans les vides.
  Map<String, dynamic> get colonnesDeLaFiche {
    String? texte(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
    return {
      if (texte(appellation) != null) 'appellation': texte(appellation),
      if (texte(sousRegion) != null) 'sub_region': texte(sousRegion),
      if (texte(classification) != null) 'classification': texte(classification),
      if (texte(cuvee) != null) 'cuvee_parcel': texte(cuvee),
      if (alcool != null) 'alcohol_pct': alcool,
      if (texte(notesDeLaFiche) != null) 'tasting_notes': texte(notesDeLaFiche),
      if (texte(resume) != null) 'ai_summary': texte(resume),
      if (accords.isNotEmpty) 'ai_food_pairings': accords,
      if (debutGarde != null) 'ideal_drinking_start': debutGarde,
      if (finGarde != null) 'ideal_drinking_end': finGarde,
      if (debutApogee != null) 'peak_drinking_start': debutApogee,
      if (finApogee != null) 'peak_drinking_end': finApogee,
      if (elevagesConnus.contains(texte(elevageType)?.toLowerCase())) 'elevage_type': texte(elevageType)!.toLowerCase(),
      if (elevageMois != null && elevageMois! >= 0 && elevageMois! <= 600) 'elevage_months': elevageMois,
      if (metaApogee != null && metaApogee!.isNotEmpty) 'external_links': metaApogee,
    };
  }

  bool get aUneGorgee => texture != null || fruit != null || racheter != null || jugements.isNotEmpty;
}

/// Enregistrer un vin bu dehors : la base commune à « Déguster ailleurs » et à la fin de
/// soirée d'une table (V2.3 · E2), sortie du dialogue où elle vivait.
///
/// La fiche du vin, la dégustation (avec ses replis pour les bases restées en retard), la
/// file hors ligne si le réseau manque, le cache local pour un affichage immédiat, puis le
/// palais : le principal et chaque convive nommé.
class DegustationRapide {
  final SupabaseClient _supabase;
  final OfflineStorageService _horsLigne;
  final TasteProfileService _gout;

  DegustationRapide(this._supabase, this._horsLigne, this._gout);

  /// L'identifiant de la dégustation, celui de la fiche du vin, et si elle est partie au serveur.
  Future<({String id, String wineId, bool enLigne})> enregistrer(VinBuDehors v) async {
    final user = _supabase.auth.currentUser;
    final wineId = const Uuid().v4();
    final tastingId = const Uuid().v4();
    final fiche = v.colonnesDeLaFiche;
    final lieu = (v.lieu ?? '').trim();
    final plat = (v.plat ?? '').trim();
    final notes = (v.notes ?? '').trim();
    final producteur = (v.producteur ?? '').trim();
    final region = (v.region ?? '').trim();
    final pays = (v.pays ?? '').trim();
    final occasion = lieu.isNotEmpty ? lieu : 'Dégustation hors cave';
    final maintenant = (v.dateDegustation ?? DateTime.now()).toUtc().toIso8601String();
    final vinComplet = _vinDe(v, wineId: wineId, region: region, pays: pays, producteur: producteur);
    final sensorySignals = SignauxDeDegustation.depuisGorgee(
      texture: v.texture,
      fruit: v.fruit,
      racheter: v.racheter,
      jugements: v.jugements,
    );
    final wineVectorSnapshot = SignauxDeDegustation.snapshotVin(vinComplet);
    double? predictedMatchScore;
    try {
      final principal = await _gout.getPrimaryProfile();
      predictedMatchScore = ExplicationDuScore.scorePreditPourVin(vinComplet, principal);
    } catch (_) {}

    var enLigne = false;
    if (user != null) {
      // La colonne s'appelle `wine_type`. Avec `type`, l'insert échouait à chaque fois
      // (PGRST204), la dégustation butait ensuite sur la clé étrangère, et elle finissait
      // dans une file que la synchronisation ne savait pas vider : le Margaux du 16/09.
      var vinCree = false;
      try {
        await _supabase.from('wines').insert({
          'id': wineId,
          'name': v.nom,
          'producer': producteur.isNotEmpty ? producteur : null,
          'vintage': v.millesime,
          'wine_type': v.couleur,
          'region': region.isNotEmpty ? region : 'Autre',
          if (pays.isNotEmpty) 'country': pays,
          if (v.cepages.isNotEmpty || v.grapes.isNotEmpty) 'grapes': v.cepagesDeLaFiche,
          'image_url': v.photoUrl,
          ...fiche,
        });
        vinCree = true;
      } catch (e) {
        AppLogger.warning('EXTERNAL_TASTING', 'Could not insert standalone wine, queueing the tasting: $e');
      }

      // Sans le vin, la clé étrangère refuse la dégustation à coup sûr : elle va
      // directement à la file, qui recréera le vin sous le même identifiant.
      if (vinCree) {
        final complet = {
          'id': tastingId,
          'wine_id': wineId,
          'user_id': user.id,
          'rating': v.note,
          'occasion': occasion,
          'food_paired': plat.isNotEmpty ? plat : null,
          'tasting_notes': notes.isNotEmpty ? notes : null,
          'photo_url': v.photoUrl,
          'co_tasters': v.convives,
          'location_name': lieu.isNotEmpty ? lieu : null,
          'is_external': true,
          'rating_scale': 10,
          'is_favorite': v.coupDeCoeur,
          if (sensorySignals != null) 'sensory_signals': sensorySignals,
          if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
          if (wineVectorSnapshot != null) 'wine_vector_snapshot': wineVectorSnapshot,
          'consumed_at': maintenant,
        };
        // Les replis suivent l'histoire du schéma : sans les 4 colonnes Cycle 1, puis sans
        // les colonnes récentes, puis l'ancienne échelle sur 5 (migration 027 jamais
        // appliquée), en divisant sans marquer l'échelle — la relecture la déduit de son absence.
        final essais = <Map<String, dynamic>>[
          complet,
          SignauxDeDegustation.sansColonnesRecentes(complet),
          {
            for (final k in ['id', 'wine_id', 'user_id', 'rating', 'occasion', 'food_paired', 'tasting_notes',
                'photo_url', 'rating_scale', 'consumed_at'])
              k: complet[k],
          },
          {
            for (final k in ['id', 'wine_id', 'user_id', 'occasion', 'food_paired', 'tasting_notes', 'photo_url',
                'consumed_at'])
              k: complet[k],
            'rating': v.note == null ? null : (v.note! / 2.0).clamp(0.0, 5.0),
          },
        ];
        for (var i = 0; i < essais.length && !enLigne; i++) {
          try {
            await _supabase.from('tasting_log').insert(essais[i]);
            enLigne = true;
          } catch (e) {
            AppLogger.warning('EXTERNAL_TASTING',
                i < essais.length - 1 ? 'tasting_log refusé ($e), essai suivant' : 'Could not save online, queueing offline: $e');
          }
        }
      }
    }

    if (!enLigne) {
      await _horsLigne.queueAction(OfflineAction(
        id: tastingId,
        type: OfflineActionType.consumeBottle,
        status: OfflineActionStatus.pending,
        data: {
          'tasting_id': tastingId,
          'wine_id': wineId,
          'wine_name': v.nom,
          'producer': producteur,
          'vintage': v.millesime,
          'region': region,
          if (pays.isNotEmpty) 'country': pays,
          'wine_type': v.couleur,
          'rating': v.note,
          'occasion': lieu,
          'food_paired': plat,
          'tasting_notes': notes,
          'photo_url': v.photoUrl,
          'co_tasters': v.convives,
          'location_name': lieu.isNotEmpty ? lieu : null,
          'is_external': true,
          'rating_scale': 10,
          'is_favorite': v.coupDeCoeur,
          if (sensorySignals != null) 'sensory_signals': sensorySignals,
          if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
          if (wineVectorSnapshot != null) 'wine_vector_snapshot': wineVectorSnapshot,
          if (v.cepages.isNotEmpty || v.grapes.isNotEmpty) 'grapes': v.cepagesDeLaFiche,
          // La fiche du scan suit la file : la synchronisation l'écrit avec le vin (05/12).
          if (fiche.isNotEmpty) 'fiche': fiche,
        },
        createdAt: DateTime.now(),
      ));
    }

    await _horsLigne.addCachedTasting({
      // Marque tant qu'elle n'est pas partie : voir OfflineStorageService.pendingSyncKey.
      if (!enLigne) OfflineStorageService.pendingSyncKey: true,
      'id': tastingId,
      'wine_id': wineId,
      'user_id': user?.id,
      'rating': v.note,
      'occasion': occasion,
      'food_paired': plat.isNotEmpty ? plat : null,
      'tasting_notes': notes.isNotEmpty ? notes : null,
      'photo_url': v.photoUrl,
      'co_tasters': v.convives,
      'location_name': lieu.isNotEmpty ? lieu : null,
      'is_external': true,
      'rating_scale': 10,
      'is_favorite': v.coupDeCoeur,
      if (sensorySignals != null) 'sensory_signals': sensorySignals,
      if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
      if (wineVectorSnapshot != null) 'wine_vector_snapshot': wineVectorSnapshot,
      'consumed_at': maintenant,
      'wines': {
        'id': wineId,
        'name': v.nom,
        'producer': producteur.isNotEmpty ? producteur : null,
        'vintage': v.millesime,
        'type': v.couleur,
        'region': region.isNotEmpty ? region : 'Autre',
        if (pays.isNotEmpty) 'country': pays,
        'image_url': v.photoUrl,
        if (v.cepages.isNotEmpty || v.grapes.isNotEmpty) 'grapes': v.cepagesDeLaFiche,
        ...fiche,
      },
    });

    await _apprendre(v, vin: vinComplet, tastingId: tastingId, region: region);
    return (id: tastingId, wineId: wineId, enLigne: enLigne);
  }

  /// Complète une dégustation déjà écrite : la note, le défaut, les arômes que le
  /// questionnaire a recueillis après coup (`complementDuJournal`).
  ///
  /// Si la ligne attend encore le réseau dans la file, le complément y entre : une mise à
  /// jour partie avant elle ne trouverait rien à modifier. Sinon, en ligne, et à défaut une
  /// action de la file. Le cache suit tout de suite, pour que le journal affiche la note.
  Future<void> completer(String tastingId, Map<String, dynamic> complement) async {
    if (complement.isEmpty) return;
    try {
      await _horsLigne.mergeCachedTasting(tastingId, complement);
    } catch (e) {
      AppLogger.warning('EXTERNAL_TASTING', 'Cache non complété : $e');
    }
    final enAttente = _horsLigne
        .getQueue()
        .where((a) =>
            a.id == tastingId && a.type == OfflineActionType.consumeBottle && a.status != OfflineActionStatus.completed)
        .firstOrNull;
    // Elle part en ce moment : y écrire ne changerait rien à l'envoi en cours, et la note se
    // perdait quand l'action se terminait. Le complément suit dans la file.
    if (enAttente != null && enAttente.status == OfflineActionStatus.syncing) {
      await _horsLigne.queueAction(OfflineAction(
        type: OfflineActionType.updateTasting,
        data: {'tasting_id': tastingId, ...complement},
      ));
      AppLogger.info('EXTERNAL_TASTING', 'Note mise en file : la dégustation est en train de partir');
      return;
    }
    if (enAttente != null) {
      await _horsLigne.updateAction(enAttente.copyWith(data: {...enAttente.data, ...complement}));
      AppLogger.info('EXTERNAL_TASTING', 'Note ajoutée à la dégustation en attente de réseau');
      return;
    }
    try {
      await _supabase.from('tasting_log').update(complement).eq('id', tastingId);
      AppLogger.info('EXTERNAL_TASTING', 'Dégustation complétée (note ${complement['rating'] ?? '—'})');
    } catch (e) {
      final repli = SignauxDeDegustation.sansColonnesRecentes(complement);
      if (SignauxDeDegustation.estErreurColonneAbsente(e) &&
          repli.length < complement.length &&
          repli.isNotEmpty) {
        try {
          await _supabase.from('tasting_log').update(repli).eq('id', tastingId);
          AppLogger.info('EXTERNAL_TASTING', 'Dégustation complétée sans colonnes récentes');
          return;
        } catch (_) {}
      }
      AppLogger.warning('EXTERNAL_TASTING', 'Note mise en file : $e');
      await _horsLigne.queueAction(OfflineAction(
        type: OfflineActionType.updateTasting,
        status: OfflineActionStatus.pending,
        data: {'tasting_id': tastingId, ...complement},
        createdAt: DateTime.now(),
      ));
    }
  }

  /// La même dégustation, notée autrement (« changer », au comptoir) : sa ligne et le palais suivent. L'enregistrer
  /// de nouveau mettait le vin deux fois au journal.
  Future<void> renoter(String tastingId, VinBuDehors v) async {
    final note = v.note;
    if (note == null) return;
    final signaux = SignauxDeDegustation.depuisGorgee(
      texture: v.texture,
      fruit: v.fruit,
      racheter: v.racheter,
      jugements: v.jugements,
    );
    await completer(tastingId, {'rating': note, 'rating_scale': 10, if (signaux != null) 'sensory_signals': signaux});
    await _gout.corrigerLaNote(
      tastingId: tastingId,
      vin: _vinDe(v,
          wineId: tastingId,
          region: (v.region ?? '').trim(),
          pays: (v.pays ?? '').trim(),
          producteur: (v.producteur ?? '').trim()),
      note: note,
    );
  }

  static Wine _vinDe(
    VinBuDehors v, {
    required String wineId,
    required String region,
    required String pays,
    required String producteur,
  }) {
    final cepagesObjets = v.grapes.isNotEmpty
        ? v.grapes
        : [for (final c in v.cepages) if (c.trim().isNotEmpty) Grape(name: c.trim())];
    return Wine(
      id: wineId,
      name: v.nom,
      producer: producteur,
      vintage: v.millesime,
      region: region,
      // Le pays lu ou saisi, sinon aucun : « France » écrit d'office comptait le vin
      // marocain de Camille (07/10) parmi les vins français de son palais.
      country: pays,
      type: v.couleur,
      imageUrl: v.photoUrl,
      grapes: cepagesObjets,
      appellation: v.appellation,
      subRegion: v.sousRegion,
      classification: v.classification,
      cuveeParcel: v.cuvee,
      alcoholPct: v.alcool,
      tastingNotes: v.notesDeLaFiche,
      summary: v.resume,
      foodPairings: v.accords,
      drinkStart: v.debutGarde,
      drinkEnd: v.finGarde,
      peakStart: v.debutApogee,
      peakEnd: v.finApogee,
      elevageType: v.elevageType,
      elevageMois: v.elevageMois,
    );
  }

  /// Le palais du principal seul (sans jamais contaminer les profils des convives qui n'ont
  /// pas répondu eux-mêmes). Sans note, rien à apprendre.
  Future<void> _apprendre(
    VinBuDehors v, {
    required Wine vin,
    required String tastingId,
    required String region,
  }) async {
    final note = v.note;
    if (note == null) return;
    try {
      final cepagesNoms = [for (final g in vin.grapes) if (g.name.trim().isNotEmpty) g.name.trim()];
      // Avec une gorgée, le même chemin que le questionnaire complet : les micro-touches
      // sont câblées sur les axes du profil. Sans elle, le chemin court, qui n'apprend que
      // la région et le cépage. Les deux incrémentent le compteur : jamais les deux.
      Future<void> apprendre(String profileId, String profileName) async {
        if (!v.aUneGorgee) {
          return _gout.recordTastingExperience(nameOrId: profileId, wine: vin, rating: note, tastingId: tastingId);
        }
        return _gout.applyQuestionnaireResult(
          result: TastingQuestionnaireResult(
            noteOutOf10: note,
            // La gorgée ne mesure ni les arômes ni la bouche : on ne prétend pas le
            // contraire. Les champs restent nuls ou vides plutôt que neutres.
            perceivedAromas: const {},
            aromaIntensity: 0.5,
            acidity: null,
            body: null,
            length: 0.5,
            wouldBuyAgain: v.racheter ?? 'maybe',
            // La gorgée ne demande pas le moment : on ne le suppose pas (V2.6).
            idealMoment: '',
            whatLikedMost: const {},
            whatDislikedMost: const {},
            mouthfeelTexture: v.texture,
            fruitProfile: v.fruit,
            jugements: v.jugements,
            isExpressMode: true,
            profileId: profileId,
            profileName: profileName,
          ),
          wineRegion: region.isNotEmpty && region != 'Autre' ? region : null,
          wineGrapes: cepagesNoms.isEmpty ? null : cepagesNoms,
          wineType: v.couleur,
          tastingId: tastingId,
          wineName: v.nom,
          // Le vin entier : cépages, appellation, élevage, degré, apogée et millésime.
          vin: vin,
        );
      }

      final principal = await _gout.getPrimaryProfile();
      await apprendre(principal.id, principal.name);
    } catch (e) {
      AppLogger.warning('EXTERNAL_TASTING', 'Palais non mis à jour : $e');
    }
  }
}

final degustationRapideProvider = Provider<DegustationRapide>((ref) => DegustationRapide(
      ref.read(supabaseProvider),
      ref.read(offlineStorageServiceProvider),
      ref.read(tasteProfileServiceProvider),
    ));
