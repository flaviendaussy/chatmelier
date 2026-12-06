import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../domain/offline_action.dart';
import 'coupure_reseau.dart';
import 'offline_storage_service.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/cellar.dart';
import '../../auth/data/compte_complet.dart';
import '../../journal/domain/signaux_de_degustation.dart';
import '../../../config/constants.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/app_logger.dart';

class SyncResult {
  final int totalProcessed;
  final int succeeded;
  final int failed;
  final List<String> errors;
  final List<Map<String, dynamic>> winesNeedingVintage;

  const SyncResult({
    required this.totalProcessed,
    required this.succeeded,
    required this.failed,
    required this.errors,
    required this.winesNeedingVintage,
  });
}

/// Le geste dépend d'un autre qui n'est pas encore parti (sa cave, sa bouteille) : il attend
/// son tour. Ce n'est pas un échec, il ne compte pas dans les essais.
class _Attend implements Exception {
  final String pourquoi;
  const _Attend(this.pourquoi);
  @override
  String toString() => 'Exception: $pourquoi';
}

class SyncService {
  final SupabaseClient _supabase;
  final OfflineStorageService _offlineStorage;
  final bool _enrichir;
  final FonctionsIa _ia;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  /// Les caves créées hors ligne puis recréées sur le serveur : (identifiant provisoire,
  /// identifiant réel). La cave sélectionnée les suit (V2.5 · Q2).
  static final _cavesRecreees = StreamController<(String, String)>.broadcast();
  static Stream<(String, String)> get cavesRecreees => _cavesRecreees.stream;

  SyncService({
    required SupabaseClient supabase,
    required OfflineStorageService offlineStorage,
    bool enrichir = true,
    FonctionsIa? ia,
  })  : _supabase = supabase,
        _offlineStorage = offlineStorage,
        _enrichir = enrichir,
        _ia = ia ?? FonctionsIa(supabase);

  /// Check whether we currently have internet access to Supabase
  Future<bool> checkOnlineStatus() async {
    try {
      final res = await http.get(
        Uri.parse('${AppConstants.supabaseUrl}/rest/v1/'),
        headers: {'apikey': AppConstants.supabaseAnonKey},
      ).timeout(const Duration(seconds: 4));
      return res.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  /// Reste-t-il un geste à envoyer d'office ? Ceux que le serveur refuse se représentent de
  /// moins en moins souvent ([OfflineAction.delaiAvantReprise]), et ceux d'un autre compte
  /// attendent le leur.
  bool resteAEnvoyer() {
    final moi = _supabase.auth.currentUser?.id;
    final maintenant = DateTime.now();
    return _offlineStorage.getQueue().any((a) =>
        a.status != OfflineActionStatus.completed &&
        (a.userId == null || a.userId == moi) &&
        (a.reprendreApres == null || !a.reprendreApres!.isAfter(maintenant)));
  }

  /// Envoie ce qui attend. [automatique] : de lui-même, sans qu'on l'ait demandé ; les gestes que
  /// le serveur a refusés respectent alors leur délai. À la demande (« Réessayer »), tout part.
  Future<SyncResult> processPendingActions({bool automatique = false}) async {
    if (_isSyncing) {
      return const SyncResult(
        totalProcessed: 0,
        succeeded: 0,
        failed: 0,
        errors: ['Synchronisation déjà en cours'],
        winesNeedingVintage: [],
      );
    }

    final isOnline = await checkOnlineStatus();
    if (!isOnline) {
      return const SyncResult(
        totalProcessed: 0,
        succeeded: 0,
        failed: 0,
        errors: ['Appareil hors ligne — vérifiez votre connexion'],
        winesNeedingVintage: [],
      );
    }

    final user = _supabase.auth.currentUser;
    if (user == null) {
      return const SyncResult(
        totalProcessed: 0,
        succeeded: 0,
        failed: 0,
        errors: ['Utilisateur non connecté — connectez-vous pour synchroniser votre cave'],
        winesNeedingVintage: [],
      );
    }

    _isSyncing = true;
    int succeeded = 0;
    int failed = 0;
    final errors = <String>[];
    final winesNeedingVintage = <Map<String, dynamic>>[];

    final queue = _offlineStorage.getQueue();

    try {
      for (final enAttente in queue) {
        // Relue à son tour : une cave recréée plus tôt dans ce passage a pu changer son
        // identifiant (V2.5 · Q2). La copie de la file prise au départ gardait l'ancien.
        final action = _offlineStorage.getQueue().firstWhere((a) => a.id == enAttente.id, orElse: () => enAttente);
        if (action.status == OfflineActionStatus.completed) continue;
        // Le geste d'un autre compte attend le sien : il n'entre pas dans celui-ci.
        if (action.userId != null && action.userId != user.id) continue;
        if (automatique && action.reprendreApres != null && action.reprendreApres!.isAfter(DateTime.now())) continue;

        try {
          await _offlineStorage.updateAction(
            action.copyWith(status: OfflineActionStatus.syncing),
          );

          switch (action.type) {
            case OfflineActionType.addBottle:
              final needingVintage = await _syncAddBottle(action);
              if (needingVintage != null) {
                winesNeedingVintage.add(needingVintage);
              }
              break;

            case OfflineActionType.consumeBottle:
              await _syncConsumeBottle(action);
              break;

            case OfflineActionType.updateBottle:
              await _syncUpdateBottle(action);
              break;

            case OfflineActionType.updateWine:
              await _syncUpdateWine(action);
              break;

            case OfflineActionType.deleteBottle:
              await _syncDeleteBottle(action);
              break;

            case OfflineActionType.createCellar:
              await _syncCreateCellar(action);
              break;

            case OfflineActionType.updateCellar:
              await _syncUpdateCellar(action);
              break;

            case OfflineActionType.moveBottle:
              await _syncMoveBottle(action);
              break;

            case OfflineActionType.updateTasting:
              await _syncUpdateTasting(action);
              break;

            case OfflineActionType.deleteTasting:
              await _syncDeleteTasting(action);
              break;
          }

          // Relue : écrire la copie d'avant effaçait ce qui s'y était ajouté pendant l'envoi.
          await _offlineStorage.updateAction(
            (_offlineStorage.actionEnFile(action.id) ?? action).copyWith(status: OfflineActionStatus.completed),
          );
          succeeded++;
        } on _Attend catch (e) {
          failed++;
          errors.add('$e');
          AppLogger.info('OFFLINE_SYNC', 'Action ${action.type.name} en attente : ${e.pourquoi}');
          await _offlineStorage.updateAction((_offlineStorage.actionEnFile(action.id) ?? action)
              .copyWith(status: OfflineActionStatus.pending, errorMessage: '$e'));
        } catch (e, stack) {
          failed++;
          final errorMsg = e.toString();
          errors.add(errorMsg);
          AppLogger.error('OFFLINE_SYNC', 'Action ${action.type.name} (id: ${action.id}) en échec: $errorMsg', e, stack);
          // Relire l'action : la synchronisation a pu y inscrire une étape déjà faite
          // (bouteille décomptée) qu'il ne faut pas écraser avec la version d'avant.
          final aJour = _offlineStorage.actionEnFile(action.id) ?? action;
          // Une coupure n'est pas un refus : elle ne compte pas, et n'espace rien.
          final coupure = estUneCoupureReseau(e);
          final echecs = aJour.retryCount + (coupure ? 0 : 1);
          await _offlineStorage.updateAction(
            aJour.copyWith(
              status: OfflineActionStatus.failed,
              errorMessage: errorMsg,
              retryCount: echecs,
              reprendreApres: coupure ? null : DateTime.now().add(OfflineAction.delaiAvantReprise(echecs)),
            ),
          );
        }
      }

      await _offlineStorage.clearCompletedActions();
    } finally {
      _isSyncing = false;
    }

    return SyncResult(
      totalProcessed: queue.length,
      succeeded: succeeded,
      failed: failed,
      errors: errors,
      winesNeedingVintage: winesNeedingVintage,
    );
  }

  // ---------------------------------------------------------------------------
  // Action Handlers
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _syncAddBottle(OfflineAction action) async {
    final user = _supabase.auth.currentUser;
    final userId = user?.id;
    if (userId == null) {
      throw Exception('Utilisateur non connecté pour synchroniser la bouteille.');
    }

    final data = action.data;
    String? cellarId = action.cellarId ?? data['cellar_id']?.toString();

    // Une bouteille d'une cave encore provisoire attend que sa cave existe sur le serveur :
    // la ranger dans la première cave venue la perdait de vue (V2.5 · Q2).
    final caveAttendue = cellarId;
    if (caveAttendue != null &&
        caveAttendue.startsWith('temp_') &&
        _offlineStorage.getQueue().any((a) =>
            a.type == OfflineActionType.createCellar && a.cellarId == caveAttendue && a.status != OfflineActionStatus.completed)) {
      throw const _Attend('La cave de cette bouteille n\'est pas encore créée sur le serveur : elle partira avec elle à la prochaine synchronisation.');
    }

    // If cellarId is temporary or invalid, resolve the user's primary/active cellar in Supabase
    if (cellarId == null || cellarId.isEmpty || cellarId.startsWith('temp_')) {
      final cellarsRes = await _supabase
          .from('cellars')
          .select('id')
          .eq('owner_id', userId)
          .limit(1);
      if (cellarsRes.isNotEmpty) {
        cellarId = cellarsRes.first['id'] as String;
      } else {
        final memberRes = await _supabase
            .from('cellar_members')
            .select('cellar_id')
            .eq('user_id', userId)
            .limit(1);
        if (memberRes.isNotEmpty) {
          cellarId = memberRes.first['cellar_id'] as String;
        } else {
          // Un compte sans cave est un compte né incomplet (30/11) : on le répare, et on relit.
          await CompteComplet.assurer(_supabase, forcer: true);
          final reparee = await _supabase.from('cellars').select('id').eq('owner_id', userId).limit(1);
          if (reparee.isEmpty) throw Exception('Aucune cave valide trouvée sur le serveur pour cette bouteille.');
          cellarId = reparee.first['id'] as String;
        }
      }
    }

    String wineName = data['wine_name'] as String? ?? 'Vin Sans Nom';
    int? vintage = (data['vintage'] as num?)?.toInt() ?? int.tryParse(data['vintage']?.toString() ?? '');
    String? producer = data['producer'] as String?;
    String wineType = data['wine_type'] as String? ?? 'red';
    String? country = data['country'] as String?;
    String? region = data['region'] as String?;
    String? appellation = data['appellation'] as String?;
    String? notes = data['notes'] as String?;
    int quantity = (data['quantity'] as num?)?.toInt() ?? 1;
    double? purchasePrice = (data['purchase_price'] as num?)?.toDouble();
    String currency = data['currency'] as String? ?? 'EUR';
    String? rack = data['rack'] as String?;
    String? shelf = data['shelf'] as String?;
    String? position = data['position'] as String?;
    String? subRegion = data['sub_region'] as String?;
    String? classification = data['classification'] as String?;
    String? cuveeParcel = data['cuvee_parcel'] as String?;
    double? alcoholPct = (data['alcohol_pct'] as num?)?.toDouble();
    String? aiSummary = data['ai_summary'] as String?;
    List<dynamic>? foodPairings = data['food_pairings'] as List<dynamic>?;
    int? idealDrinkingStart = (data['ideal_drinking_start'] as num?)?.toInt();
    int? idealDrinkingEnd = (data['ideal_drinking_end'] as num?)?.toInt();
    int? peakDrinkingStart = (data['peak_drinking_start'] as num?)?.toInt();
    int? peakDrinkingEnd = (data['peak_drinking_end'] as num?)?.toInt();
    double? estimatedMarketValue = (data['estimated_market_value'] as num?)?.toDouble();
    List<dynamic>? grapes = data['grapes'] as List<dynamic>?;

    // If added offline without full info, attempt Gemini enrichment
    bool needsVintageResolution = false;
    if (vintage == null || region == null || region.isEmpty) {
      try {
        final enriched = await _enrichirLeVin(wineName, vintage);
        // « Non reconnu » : le vin garde ce que la personne a saisi, rien de plus (R1).
        if (enriched != null && enriched['reconnu'] != false) {
          wineName = enriched['name'] as String? ?? wineName;
          producer = enriched['producer'] as String? ?? producer;
          vintage = vintage ?? enriched['vintage'] as int?;
          country = country ?? enriched['country'] as String?;
          region = region ?? enriched['region'] as String?;
          appellation = appellation ?? enriched['appellation'] as String?;
          wineType = enriched['wine_type'] as String? ?? wineType;
        }
      } catch (e) {
        debugPrint('Gemini enrichment failed during sync: $e');
      }

      if (vintage == null) {
        needsVintageResolution = true;
      }
    }

    // 1. Check or Insert Wine
    String? wineId = data['wine_id']?.toString();
    if (wineId != null && !wineId.startsWith('temp_')) {
      final existing = await _supabase.from('wines').select('id').eq('id', wineId).maybeSingle();
      if (existing == null) {
        wineId = null;
      }
    } else {
      wineId = null;
    }

    // Les identifiants se décident ici, une fois pour toutes : si la réponse du serveur se perd,
    // l'envoi suivant retrouve le vin et la bouteille au lieu d'en créer d'autres (audit, 01/12).
    final idDuVin = OfflineAction.idReel(data['temp_wine_id']?.toString()) ?? _identifiantStable(action, 'vin');
    final idDeLaBouteille =
        OfflineAction.idReel(data['temp_bottle_id']?.toString()) ?? _identifiantStable(action, 'bouteille');

    if (wineId == null) {
      wineId = idDuVin;
      await _insererUneFois('wines', {
        'id': idDuVin,
        'name': wineName,
        'vintage': vintage,
        'producer': producer,
        'wine_type': wineType,
        // Inconnu reste vide : « France, Bordeaux » par défaut entrait au catalogue partagé (R1).
        'country': country,
        'region': region,
        if (subRegion != null) 'sub_region': subRegion,
        if (appellation != null) 'appellation': appellation,
        if (classification != null) 'classification': classification,
        if (cuveeParcel != null) 'cuvee_parcel': cuveeParcel,
        if (alcoholPct != null) 'alcohol_pct': alcoholPct,
        if (data['tasting_notes'] != null) 'tasting_notes': data['tasting_notes'] as String,
        if (aiSummary != null) 'ai_summary': aiSummary,
        if (foodPairings != null) 'ai_food_pairings': foodPairings,
        if (idealDrinkingStart != null) 'ideal_drinking_start': idealDrinkingStart,
        if (idealDrinkingEnd != null) 'ideal_drinking_end': idealDrinkingEnd,
        if (peakDrinkingStart != null) 'peak_drinking_start': peakDrinkingStart,
        if (peakDrinkingEnd != null) 'peak_drinking_end': peakDrinkingEnd,
        if (estimatedMarketValue != null) 'estimated_market_value': estimatedMarketValue,
        if (grapes != null && grapes.isNotEmpty) 'grapes': grapes,
        // L'apogée garde sa source, l'élevage le sien (05/12).
        if (data['apogee'] is Map && (data['apogee'] as Map).isNotEmpty)
          'external_links': Map<String, dynamic>.from(data['apogee'] as Map),
        if (data['elevage_type'] is String) 'elevage_type': data['elevage_type'],
        if (data['elevage_months'] is int && (data['elevage_months'] as int) >= 0 && (data['elevage_months'] as int) <= 600)
          'elevage_months': data['elevage_months'],
      });
    }

    // 2. Insert Bottle
    final bottleInsert = await _insererUneFois('bottles', {
      'id': idDeLaBouteille,
      'cellar_id': cellarId,
      'wine_id': wineId,
      'added_by': userId,
      'owner_id': userId,
      'quantity': quantity,
      'purchase_price': purchasePrice,
      'currency': currency,
      // Le lieu d'achat, le format et la place dans le meuble se perdaient en route (01/12).
      if (data['purchase_location'] != null) 'purchase_location': data['purchase_location'],
      if (data['purchase_date'] != null) 'purchase_date': data['purchase_date'],
      if (data['source_type'] != null) 'source_type': data['source_type'],
      if (data['source_details'] != null) 'source_details': data['source_details'],
      if (data['bottle_size'] != null) 'bottle_size': data['bottle_size'],
      if (data['furniture_id'] != null) 'furniture_id': data['furniture_id'],
      if (data['furniture_slot'] != null) 'furniture_slot': data['furniture_slot'],
      'rack': rack,
      'shelf': shelf,
      'position': position,
      'notes': notes,
      'status': 'in_cellar',
    }, colonnes: '*, wines(*)');

    final bottle = Bottle.fromJson(bottleInsert);

    // Ce qu'on a fait de cette bouteille en attendant (la boire, la déplacer, la noter) la suit.
    await _remplacerLaBouteilleProvisoire(
      bouteille: (data['temp_bottle_id']?.toString(), bottle.id),
      vin: (data['temp_wine_id']?.toString(), wineId),
    );

    // 3. Deferred photo upload if local photo was queued
    if (!kIsWeb && action.localPhotoPath != null && action.localPhotoPath!.isNotEmpty) {
      try {
        final photoFile = File(action.localPhotoPath!);
        if (await photoFile.exists()) {
          final rawExt = photoFile.path.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          final fileExt = ['jpg', 'jpeg', 'png', 'webp'].contains(rawExt) ? (rawExt == 'jpeg' ? 'jpg' : rawExt) : 'jpg';
          final fileName = '$userId/${bottle.id}_${DateTime.now().millisecondsSinceEpoch}.$fileExt';
          final bytes = await photoFile.readAsBytes();
          await _supabase.storage.from('labels').uploadBinary(
            fileName,
            bytes,
            fileOptions: FileOptions(
              contentType: fileExt == 'png' ? 'image/png' : 'image/jpeg',
              upsert: true,
            ),
          );
          final publicUrl = _supabase.storage.from('labels').getPublicUrl(fileName);
          await _supabase.from('bottle_photos').insert({
            'bottle_id': bottle.id,
            'storage_path': publicUrl,
            'photo_type': 'front',
          });
        }
      } catch (photoErr) {
        debugPrint('Deferred photo upload notice: $photoErr');
      }
    }

    // Replace temporary offline bottle with synced real bottle in local cache
    final cached = _offlineStorage.getCachedBottles(cellarId);
    final tempId = action.data['temp_bottle_id'] as String?;
    if (tempId != null) {
      cached.removeWhere((b) => b.id == tempId);
    }
    cached.removeWhere((b) => b.id == bottle.id);
    cached.insert(0, bottle);
    await _offlineStorage.saveCachedBottles(cellarId, cached);

    if (needsVintageResolution) {
      final item = {
        'bottle_id': bottle.id,
        'wine_id': wineId,
        'wine_name': wineName,
        'producer': producer,
        'cellar_id': cellarId,
      };
      await _offlineStorage.addPendingResolutionWine(item);
      return item;
    }

    return null;
  }

  /// Un identifiant propre à ce geste, le même à chaque envoi.
  static String _identifiantStable(OfflineAction action, String quoi) =>
      const Uuid().v5(Namespace.url.value, 'chatmelier:$quoi:${action.id}');

  /// Insère une ligne dont l'app a choisi l'identifiant. Si elle y est déjà — l'envoi d'avant a
  /// abouti, sa réponse s'est perdue —, on la relit.
  Future<Map<String, dynamic>> _insererUneFois(String table, Map<String, dynamic> ligne, {String colonnes = '*'}) async {
    try {
      return await _supabase.from(table).insert(ligne).select(colonnes).single();
    } on PostgrestException catch (e) {
      if (!_estDoublonDeCle(e)) rethrow;
      final deja = await _supabase.from(table).select(colonnes).eq('id', ligne['id'] as Object).maybeSingle();
      if (deja == null) rethrow;
      AppLogger.info('OFFLINE_SYNC', 'Déjà sur le serveur ($table) : la réponse du premier envoi s\'était perdue');
      return deja;
    }
  }

  /// La bouteille et le vin provisoires, remplacés par les vrais dans les gestes en attente et dans
  /// le journal affiché. Boire ou noter une bouteille ajoutée hors ligne se perdait : son
  /// identifiant provisoire ne disait rien au serveur, et le geste passait pour fait.
  Future<void> _remplacerLaBouteilleProvisoire({required (String?, String) bouteille, required (String?, String) vin}) async {
    final remplacements = {
      if (bouteille.$1 != null) bouteille.$1!: bouteille.$2,
      if (vin.$1 != null) vin.$1!: vin.$2,
    };
    if (remplacements.isEmpty) return;
    final file = _offlineStorage.getQueue();
    var modifiee = false;
    for (var i = 0; i < file.length; i++) {
      if (file[i].type == OfflineActionType.addBottle) continue;
      final donnees = Map<String, dynamic>.from(file[i].data);
      var touchee = false;
      for (final cle in const ['bottle_id', 'wine_id']) {
        final reel = remplacements[donnees[cle]?.toString()];
        if (reel != null) {
          donnees[cle] = reel;
          touchee = true;
        }
      }
      if (touchee) {
        file[i] = file[i].copyWith(data: donnees);
        modifiee = true;
      }
    }
    if (modifiee) await _offlineStorage.saveQueue(file);

    final journal = _offlineStorage.getCachedTastings();
    var touche = false;
    for (final t in journal) {
      for (final cle in const ['bottle_id', 'wine_id']) {
        final reel = remplacements[t[cle]?.toString()];
        if (reel != null) {
          t[cle] = reel;
          touche = true;
        }
      }
    }
    if (touche) await _offlineStorage.saveCachedTastings(journal);
  }

  /// La bouteille provisoire [id] attend-elle encore de partir ?
  bool _bouteilleEnAttente(String id) => _offlineStorage.getQueue().any((a) =>
      a.type == OfflineActionType.addBottle &&
      a.data['temp_bottle_id'] == id &&
      a.status != OfflineActionStatus.completed);

  void _attendreLaBouteille(String? id) {
    if (id != null && id.startsWith('temp_') && _bouteilleEnAttente(id)) {
      throw const _Attend('Cette bouteille n\'est pas encore sur le serveur : ce geste partira après elle.');
    }
  }

  /// Ce que le questionnaire guidé et les signaux Cycle 1 ajoutent à une sortie de cave :
  /// la cave, l'échelle, le défaut, l'aveugle, les signaux sensoriels et la prédiction.
  Map<String, dynamic> _signauxDeDegustation(Map<String, dynamic> data) => {
        if (_isValidUuid(data['cellar_id']?.toString())) 'cellar_id': data['cellar_id'],
        if (data['rating_scale'] != null) 'rating_scale': data['rating_scale'],
        if (data['fault'] != null) 'fault': data['fault'],
        if (data['is_blind'] == true) 'is_blind': true,
        if (data['sensory_signals'] != null) 'sensory_signals': data['sensory_signals'],
        if (data['predicted_match_score'] != null) 'predicted_match_score': data['predicted_match_score'],
        if (data['wine_vector_snapshot'] != null) 'wine_vector_snapshot': data['wine_vector_snapshot'],
        if (data['surprise_reason'] != null) 'surprise_reason': data['surprise_reason'],
      };

  Future<void> _syncConsumeBottle(OfflineAction action) async {
    final user = _supabase.auth.currentUser;
    final userId = user?.id;
    if (userId == null) {
      throw Exception('Utilisateur non connecté pour synchroniser la dégustation.');
    }

    final data = action.data;
    final rawBottleId = data['bottle_id']?.toString();
    _attendreLaBouteille(rawBottleId);
    // Une bouteille provisoire que plus rien n'annonce (elle a été retirée de la file) : la
    // dégustation a eu lieu. On l'écrit avec son vin, comme une dégustation hors cave.
    final orpheline = rawBottleId != null &&
        rawBottleId.startsWith('temp_') &&
        !_isValidUuid(data['wine_id']?.toString());
    final isExternal = data['is_external'] == true || rawBottleId == null || rawBottleId.isEmpty || orpheline;
    // Pas de note inventée : une dégustation sans note reste sans note.
    final rating = (data['rating'] as num?)?.toDouble();
    final notes = data['notes'] as String? ?? data['tasting_notes'] as String?;
    final foodPaired = data['food_paired'] as String?;
    final occasion = data['occasion'] as String? ?? (isExternal ? 'Dégustation hors cave' : 'Dégustation');
    final coTasters = data['co_tasters'] as List<dynamic>? ?? [];
    final locationName = data['location_name'] as String?;
    final photoUrl = data['photo_url'] as String?;

    if (isExternal) {
      // 1. External tasting without physical cellar bottle
      //
      // Le dialogue de dégustation externe génère l'identifiant du vin AVANT de l'insérer.
      // Si cet insert a échoué (le 16/09 : colonne `type` au lieu de `wine_type`), l'action
      // arrive ici avec un UUID valide… qui n'existe pas en base. L'ancien code ne recréait
      // le vin que pour un identifiant vide ou `temp_` : la dégustation butait alors sur la
      // clé étrangère à chaque synchronisation. C'est ainsi que le Margaux a été perdu.
      // On recrée donc le vin manquant, sous SON identifiant, et on laisse l'échec remonter :
      // une action qui n'a pas abouti doit rester dans la file, pas être déclarée terminée.
      String? wineId = data['wine_id']?.toString();
      final wineName = data['wine_name']?.toString() ?? 'Vin dégusté';
      final producer = data['producer']?.toString();
      final vintage = (data['vintage'] as num?)?.toInt() ?? int.tryParse(data['vintage']?.toString() ?? '');
      final wineType = data['wine_type']?.toString() ?? data['type']?.toString() ?? 'red';
      final region = data['region']?.toString() ?? 'Autre';
      final wineRow = <String, dynamic>{
        'name': wineName,
        'producer': producer,
        'vintage': vintage,
        'wine_type': wineType,
        'region': region,
        'image_url': photoUrl,
        if (data['country'] != null) 'country': data['country'],
        if (data['grapes'] is List) 'grapes': data['grapes'],
        // La fiche d'un vin retenu au scan sans réseau (05/12, « Déguster ») : appellation, notes, garde…
        if (data['fiche'] is Map) ...Map<String, dynamic>.from(data['fiche'] as Map),
      };

      if (!_isValidUuid(wineId)) wineId = _identifiantStable(action, 'vin');
      final existing = await _supabase.from('wines').select('id').eq('id', wineId!).maybeSingle();
      if (existing == null) {
        await _insererUneFois('wines', {'id': wineId, ...wineRow}, colonnes: 'id');
      }

      {
        final payload = <String, dynamic>{
          if (_isValidUuid(action.id)) 'id': action.id,
          'wine_id': wineId,
          'user_id': userId,
          'rating': rating,
          'occasion': occasion,
          'food_paired': foodPaired,
          'tasting_notes': notes,
          'photo_url': photoUrl,
          'co_tasters': coTasters,
          'location_name': locationName,
          'is_external': true,
          // La note et le défaut que le questionnaire a ajoutés pendant que la ligne
          // attendait le réseau (22/10).
          if (data['rating_scale'] != null) 'rating_scale': data['rating_scale'],
          if (data['fault'] != null) 'fault': data['fault'],
          if (data['is_blind'] == true) 'is_blind': true,
          if (data['sensory_signals'] != null) 'sensory_signals': data['sensory_signals'],
          if (data['predicted_match_score'] != null) 'predicted_match_score': data['predicted_match_score'],
          if (data['wine_vector_snapshot'] != null) 'wine_vector_snapshot': data['wine_vector_snapshot'],
          if (data['surprise_reason'] != null) 'surprise_reason': data['surprise_reason'],
          'consumed_at': action.createdAt.toIso8601String(),
        };
        final fallback = <String, dynamic>{
          ...payload,
          'id': action.id,
          'wines': {
            'id': wineId,
            'name': data['wine_name'] ?? 'Vin dégusté',
            'vintage': data['vintage'],
            'region': data['region'],
            'country': data['country'],
            'appellation': data['appellation'],
            'type': wineType,
          },
        };
        await _resilientInsertTastingLog(payload, localFallback: fallback, rethrowOnFailure: true);
      }
      return;
    }

    // 2. Cellar bottle consumption
    final bottleId = rawBottleId;
    if (bottleId.startsWith('temp_')) {
      // Offline temporary bottle: record tasting log directly if wine_id is valid
      final wineId = data['wine_id']?.toString();
      if (wineId != null && !wineId.startsWith('temp_')) {
        final payload = <String, dynamic>{
          if (_isValidUuid(action.id)) 'id': action.id,
          'wine_id': wineId,
          'user_id': userId,
          'rating': rating,
          'occasion': occasion,
          'food_paired': foodPaired,
          'tasting_notes': notes,
          'photo_url': photoUrl,
          'co_tasters': coTasters,
          'location_name': locationName,
          'is_external': false,
          ..._signauxDeDegustation(data),
          'consumed_at': action.createdAt.toIso8601String(),
        };
        final fallback = <String, dynamic>{
          ...payload,
          'id': action.id,
          'wines': {
            'id': wineId,
            'name': data['wine_name'] ?? 'Vin dégusté',
            'vintage': data['vintage'],
            'region': data['region'],
            'country': data['country'],
            'appellation': data['appellation'],
            'type': data['type'] ?? data['wine_type'],
          },
        };
        await _resilientInsertTastingLog(payload, localFallback: fallback, rethrowOnFailure: true);
      }
      return;
    }

    // Remote UUID bottle
    final bottleRes = await _supabase
        .from('bottles')
        .select('*, wines(*)')
        .eq('id', bottleId)
        .maybeSingle();

    if (bottleRes != null) {
      // Le décompte n'est pas idempotent : s'il a déjà eu lieu lors d'une tentative
      // précédente (dégustation refusée ensuite), on ne le refait pas. La marque est écrite
      // dans l'action AVANT l'insert de la dégustation, pour survivre à son échec.
      if (data[OfflineAction.bouteilleDecompteeKey] != true) {
        final currentQuantity = (bottleRes['quantity'] as num?)?.toInt() ?? 1;
        final consumeCount = (data['quantity'] as num?)?.toInt() ?? 1;

        if (currentQuantity > consumeCount) {
          await _supabase.from('bottles').update({
            'quantity': currentQuantity - consumeCount,
            'opened_at': null,
            'preservation_mode': null,
          }).eq('id', bottleId);
        } else {
          await _supabase.from('bottles').update({
            'quantity': 0,
            'status': 'consumed',
            'consumed_at': DateTime.now().toIso8601String(),
            'opened_at': null,
            'preservation_mode': null,
          }).eq('id', bottleId);
        }
        final enFile = _offlineStorage.actionEnFile(action.id) ?? action;
        await _offlineStorage.updateAction(enFile.copyWith(
          data: {...enFile.data, OfflineAction.bouteilleDecompteeKey: true},
        ));
      }
      // Sa dégustation a été supprimée du journal avant de partir : la bouteille est sortie, c'est tout.
      if (data[OfflineAction.sansDegustationKey] == true) return;

      final wineId = bottleRes['wine_id']?.toString() ?? data['wine_id']?.toString();
      if (wineId != null) {
        final payload = <String, dynamic>{
          if (_isValidUuid(action.id)) 'id': action.id,
          'wine_id': wineId,
          'bottle_id': bottleId,
          'user_id': userId,
          'rating': rating,
          'occasion': occasion,
          'food_paired': foodPaired,
          'tasting_notes': notes,
          'photo_url': photoUrl,
          'co_tasters': coTasters,
          'location_name': locationName,
          if ((data['cellar_id'] ?? action.cellarId) != null) 'cellar_id': data['cellar_id'] ?? action.cellarId,
          if (_isValidUuid((data['bottle_owner_id'] ?? bottleRes['owner_id'])?.toString()))
            'bottle_owner_id': (data['bottle_owner_id'] ?? bottleRes['owner_id'])?.toString(),
          'bottle_owner_name': data['bottle_owner_name'],
          'is_external': false,
          ..._signauxDeDegustation(data),
          'consumed_at': action.createdAt.toIso8601String(),
        };
        final fallback = <String, dynamic>{
          ...payload,
          'id': action.id,
          'wines': bottleRes['wines'] ?? {
            'id': wineId,
            'name': data['wine_name'] ?? 'Vin dégusté',
            'vintage': data['vintage'],
            'region': data['region'],
            'country': data['country'],
            'appellation': data['appellation'],
            'type': data['type'] ?? data['wine_type'],
          },
        };
        await _resilientInsertTastingLog(payload, localFallback: fallback, rethrowOnFailure: true);
      }
    } else {
      // Bottle might have already been marked consumed remotely
      if (data[OfflineAction.sansDegustationKey] == true) return;
      final wineId = data['wine_id']?.toString();
      if (wineId != null && !wineId.startsWith('temp_')) {
        final payload = <String, dynamic>{
          if (_isValidUuid(action.id)) 'id': action.id,
          'wine_id': wineId,
          'bottle_id': bottleId,
          'user_id': userId,
          'rating': rating,
          'occasion': occasion,
          'food_paired': foodPaired,
          'tasting_notes': notes,
          'photo_url': photoUrl,
          'co_tasters': coTasters,
          'location_name': locationName,
          if (_isValidUuid(data['bottle_owner_id']?.toString()))
            'bottle_owner_id': data['bottle_owner_id'].toString(),
          'bottle_owner_name': data['bottle_owner_name'],
          'is_external': false,
          ..._signauxDeDegustation(data),
          'consumed_at': action.createdAt.toIso8601String(),
        };
        final fallback = <String, dynamic>{
          ...payload,
          'id': action.id,
          'wines': {
            'id': wineId,
            'name': data['wine_name'] ?? 'Vin dégusté',
            'vintage': data['vintage'],
            'region': data['region'],
            'country': data['country'],
            'appellation': data['appellation'],
            'type': data['type'] ?? data['wine_type'],
          },
        };
        await _resilientInsertTastingLog(payload, localFallback: fallback, rethrowOnFailure: true);
      }
    }
  }

  /// Écrit une dégustation en base, en dégradant le schéma si des colonnes manquent.
  ///
  /// Avec [rethrowOnFailure], un échec complet remonte à la boucle de synchronisation,
  /// qui garde l'action en file et la retentera. Sans lui, l'action était déclarée
  /// « terminée » et la dégustation ne survivait que dans le cache local — jusqu'à la
  /// prochaine réinstallation.
  ///
  /// L'identifiant de l'action sert d'identifiant à la dégustation : une nouvelle
  /// tentative après une réponse perdue bute sur la clé primaire (23505) au lieu de créer
  /// un doublon, et on relit alors la ligne déjà écrite.
  Future<Map<String, dynamic>?> _resilientInsertTastingLog(
    Map<String, dynamic> payload, {
    Map<String, dynamic>? localFallback,
    bool rethrowOnFailure = false,
  }) async {
    // 1. Core fields guaranteed to exist in Supabase schema:
    final corePayload = <String, dynamic>{
      if (payload['id'] != null) 'id': payload['id'],
      'wine_id': payload['wine_id'],
      'user_id': payload['user_id'],
      'rating': payload['rating'],
      if (payload['bottle_id'] != null && _isValidUuid(payload['bottle_id'].toString()))
        'bottle_id': payload['bottle_id'],
      if (payload['cellar_id'] != null && _isValidUuid(payload['cellar_id'].toString()))
        'cellar_id': payload['cellar_id'],
      if (payload['occasion'] != null) 'occasion': payload['occasion'],
      if (payload['food_paired'] != null) 'food_paired': payload['food_paired'],
      if (payload['tasting_notes'] != null) 'tasting_notes': payload['tasting_notes'],
      if (payload['photo_url'] != null) 'photo_url': payload['photo_url'],
      if (payload['consumed_at'] != null) 'consumed_at': payload['consumed_at'],
    };

    Map<String, dynamic>? inserted;
    Object? lastError;
    try {
      // Attempt 1: full payload with extended fields
      inserted = await _supabase
          .from('tasting_log')
          .insert(payload)
          .select('*, wines(*)')
          .maybeSingle();
    } on PostgrestException catch (e) {
      if (_estDoublonDeCle(e) && payload['id'] != null) {
        // Déjà écrite lors d'une tentative précédente dont la réponse s'est perdue.
        inserted = await _supabase
            .from('tasting_log')
            .select('*, wines(*)')
            .eq('id', payload['id'].toString())
            .maybeSingle();
      } else {
        inserted = await _insertCoreTastingLog(payload, corePayload, e);
        if (inserted == null) lastError = e;
      }
    } catch (e) {
      inserted = await _insertCoreTastingLog(payload, corePayload, e);
      if (inserted == null) lastError = e;
    }

    // Always update local cache so user sees it in Journal
    // Seule la reponse du serveur vaut « synchronisee » ; les deux replis sont locaux.
    final cacheEntry = inserted ??
        {...(localFallback ?? payload), OfflineStorageService.pendingSyncKey: true};
    await _offlineStorage.addCachedTasting(cacheEntry);

    if (inserted == null && rethrowOnFailure) {
      throw Exception('Dégustation non écrite en base, gardée en file : ${lastError ?? 'réponse vide'}');
    }
    return inserted;
  }

  /// Violation de clé primaire (23505). Avec `maybeSingle()`, postgrest-dart remplace le
  /// code SQL par le statut HTTP (409) et garde le JSON d'origine dans le message : c'est
  /// exactement ce qu'on lit dans le journal du 16/09 (« code: 409 » pour une 23503).
  static bool _estDoublonDeCle(PostgrestException e) =>
      e.code == '23505' || (e.code == '409' && e.message.contains('"23505"'));

  /// Replis de schéma de [_resilientInsertTastingLog] : sans les 4 colonnes Cycle 1, puis
  /// colonnes de base, puis note ramenée sur 5 pour une base non migrée.
  Future<Map<String, dynamic>?> _insertCoreTastingLog(
    Map<String, dynamic> fullPayload,
    Map<String, dynamic> corePayload,
    Object firstError,
  ) async {
    AppLogger.warning('SYNC_SERVICE', 'Full tasting_log insert failed ($firstError), falling back...');
    final sansRecents = SignauxDeDegustation.sansColonnesRecentes(fullPayload);
    if (SignauxDeDegustation.estErreurColonneAbsente(firstError) &&
        sansRecents.length < fullPayload.length) {
      try {
        return await _supabase
            .from('tasting_log')
            .insert(sansRecents)
            .select('*, wines(*)')
            .maybeSingle();
      } catch (_) {}
    }
    try {
      // Attempt 2: core columns only
      return await _supabase
          .from('tasting_log')
          .insert(corePayload)
          .select('*, wines(*)')
          .maybeSingle();
    } catch (e2) {
      // Attempt 3: rating scale normalization if rating check constraint fails (0..5 vs 0..10)
      final ratingVal = (corePayload['rating'] as num?)?.toDouble();
      final demiNote = {
        ...corePayload,
        'rating': ratingVal == null ? null : (ratingVal / 2.0).clamp(0.0, 5.0),
      };
      try {
        return await _supabase
            .from('tasting_log')
            .insert(demiNote)
            .select('*, wines(*)')
            .maybeSingle();
      } catch (e3) {
        AppLogger.error('SYNC_SERVICE', 'All tasting_log insert attempts failed: $e3');
        return null;
      }
    }
  }

  Future<void> _syncUpdateBottle(OfflineAction action) async {
    final data = action.data;
    if (data['action'] == 'move') {
      await _syncMoveBottle(action);
      return;
    }
    if (data['action'] == 'gift') {
      await _syncGiftBottle(action);
      return;
    }
    final bottleId = data['bottle_id']?.toString();
    _attendreLaBouteille(bottleId);
    if (bottleId == null || bottleId.startsWith('temp_')) {
      if (data.containsKey('wine_id') && !data['wine_id'].toString().startsWith('temp_')) {
        await _syncUpdateWine(action);
      }
      return;
    }
    final updates = Map<String, dynamic>.from(data)..remove('bottle_id');
    if (updates.containsKey('quantity')) {
      updates['quantity'] = (updates['quantity'] as num?)?.toInt();
    }
    if (updates.containsKey('purchase_price')) {
      updates['purchase_price'] = (updates['purchase_price'] as num?)?.toDouble();
    }
    if (updates.containsKey('fill_level')) {
      updates['fill_level'] = (updates['fill_level'] as num?)?.toInt();
    }
    if (updates.isNotEmpty) {
      await _executeResilientUpdate('bottles', bottleId, updates);
    }
  }

  Future<void> _syncMoveBottle(OfflineAction action) async {
    final data = action.data;
    final bottleId = data['bottle_id']?.toString();
    final targetCellarId = (data['target_cellar_id'] ?? action.cellarId)?.toString();
    final quantityToMove = (data['quantity_to_move'] as num?)?.toInt() ?? 1;

    if (bottleId == null || targetCellarId == null) return;
    _attendreLaBouteille(bottleId);
    if (bottleId.startsWith('temp_') || targetCellarId.startsWith('temp_')) return;

    final bottleRes = await _supabase
        .from('bottles')
        .select('*, wines(*)')
        .eq('id', bottleId)
        .maybeSingle();

    if (bottleRes == null) return;
    final currentQty = (bottleRes['quantity'] as num?)?.toInt() ?? 1;
    final user = _supabase.auth.currentUser;

    if (quantityToMove >= currentQty) {
      await _supabase.from('bottles').update({
        'cellar_id': targetCellarId,
      }).eq('id', bottleId);
    } else {
      await _supabase.from('bottles').update({
        'quantity': currentQty - quantityToMove,
      }).eq('id', bottleId);

      await _supabase.from('bottles').insert({
        'cellar_id': targetCellarId,
        'wine_id': bottleRes['wine_id'],
        'added_by': bottleRes['added_by'] ?? user?.id,
        'owner_id': bottleRes['owner_id'] ?? user?.id,
        'quantity': quantityToMove,
        'purchase_price': bottleRes['purchase_price'],
        'currency': bottleRes['currency'] ?? 'EUR',
        'purchase_location': bottleRes['purchase_location'],
        'status': 'in_cellar',
        'notes': bottleRes['notes'],
      });
    }
  }

  Future<void> _syncGiftBottle(OfflineAction action) async {
    final data = action.data;
    final bottleId = data['bottle_id']?.toString();
    _attendreLaBouteille(bottleId);
    if (bottleId == null || bottleId.startsWith('temp_')) return;

    if (data['mere_deja_maj'] != true && data['maj_mere'] is Map) {
      final majMere = Map<String, dynamic>.from(data['maj_mere'] as Map);
      await _executeResilientUpdate('bottles', bottleId, majMere);
      final enFile = _offlineStorage.actionEnFile(action.id) ?? action;
      await _offlineStorage.updateAction(enFile.copyWith(
        data: {...enFile.data, 'mere_deja_maj': true},
      ));
    }

    if (data['ligne_cadeau'] is Map) {
      final ligne = Map<String, dynamic>.from(data['ligne_cadeau'] as Map);
      try {
        await _supabase.from('bottles').insert(ligne);
      } on PostgrestException catch (e) {
        if (_estDoublonDeCle(e)) return;
        if (ligne.containsKey('gifted_quantity')) {
          final sansQte = Map<String, dynamic>.from(ligne)..remove('gifted_quantity');
          try {
            await _supabase.from('bottles').insert(sansQte);
          } on PostgrestException catch (e2) {
            if (!_estDoublonDeCle(e2)) rethrow;
          }
        } else {
          rethrow;
        }
      }
    }
  }

  Future<void> _syncUpdateTasting(OfflineAction action) async {
    final updates = Map<String, dynamic>.from(action.data);
    final id = updates.remove('tasting_id')?.toString();
    if (id == null || id.isEmpty) return;
    // La dégustation attend encore : sans sa ligne, la mise à jour ne toucherait rien et
    // passerait pour faite. Le complément entre dans la ligne qui attend.
    final ligne = _offlineStorage.actionEnFile(id);
    if (ligne != null && ligne.type == OfflineActionType.consumeBottle && ligne.status != OfflineActionStatus.completed) {
      await _offlineStorage.updateAction(ligne.copyWith(data: {...ligne.data, ...updates}));
      return;
    }
    await _executeResilientUpdate('tasting_log', id, updates);
  }

  Future<void> _syncDeleteTasting(OfflineAction action) async {
    final id = action.data['tasting_id']?.toString();
    if (!_isValidUuid(id)) return;
    await _supabase.from('tasting_log').delete().eq('id', id!);
  }

  Future<void> _syncUpdateWine(OfflineAction action) async {
    final data = action.data;
    final wineId = data['wine_id']?.toString();
    if (wineId != null &&
        wineId.startsWith('temp_') &&
        _offlineStorage.getQueue().any((a) =>
            a.type == OfflineActionType.addBottle &&
            a.data['temp_wine_id'] == wineId &&
            a.status != OfflineActionStatus.completed)) {
      throw const _Attend('Ce vin n\'est pas encore sur le serveur : ce geste partira après lui.');
    }
    if (wineId == null || wineId.startsWith('temp_')) return;
    final updates = Map<String, dynamic>.from(data)
      ..remove('wine_id')
      ..remove('bottle_id');
    if (updates.isNotEmpty) {
      await _executeResilientUpdate('wines', wineId, updates);
    }
  }

  /// Executes an update on a Supabase table defensively. If PostgREST returns a PGRST204
  /// (column not in schema cache), it strips the unmapped column and retries cleanly
  /// so that offline action queues are never permanently blocked by schema variations.
  Future<void> _executeResilientUpdate(
    String table,
    String id,
    Map<String, dynamic> updates,
  ) async {
    if (updates.isEmpty) return;
    final currentUpdates = Map<String, dynamic>.from(updates);

    while (currentUpdates.isNotEmpty) {
      try {
        await _supabase.from(table).update(currentUpdates).eq('id', id);
        return;
      } catch (e) {
        final errStr = e.toString();
        if (errStr.contains('PGRST204') ||
            errStr.contains('Could not find the') ||
            errStr.contains('column of')) {
          final match = RegExp(r"Could not find the '([^']+)' column").firstMatch(errStr);
          if (match != null) {
            final col = match.group(1);
            if (col != null && currentUpdates.containsKey(col)) {
              AppLogger.warning(
                'OFFLINE_SYNC',
                'Suppression automatique du champ "$col" non présent dans le schéma "$table" lors du sync: $errStr',
              );
              currentUpdates.remove(col);
              continue;
            }
          }
        }
        rethrow;
      }
    }
  }

  Future<void> _syncDeleteBottle(OfflineAction action) async {
    final bottleId = action.data['bottle_id']?.toString();
    _attendreLaBouteille(bottleId);
    if (bottleId == null || bottleId.startsWith('temp_')) return;

    final quantityToRemove = (action.data['quantity_to_remove'] as num?)?.toInt();
    if (quantityToRemove != null && quantityToRemove > 0) {
      final bottleRes = await _supabase.from('bottles').select('quantity').eq('id', bottleId).maybeSingle();
      if (bottleRes != null) {
        final currentQty = (bottleRes['quantity'] as num?)?.toInt() ?? 1;
        if (currentQty > quantityToRemove) {
          await _supabase.from('bottles').update({'quantity': currentQty - quantityToRemove}).eq('id', bottleId);
          return;
        }
      }
    }
    await _supabase.from('bottles').delete().eq('id', bottleId);
  }

  Future<void> _syncCreateCellar(OfflineAction action) async {
    final user = _supabase.auth.currentUser;
    final userId = user?.id;
    if (userId == null) return;

    final data = action.data;
    // Créée faute d'en avoir une : si la personne en a une maintenant, ses bouteilles y vont.
    if (data[OfflineAction.siAucuneCaveKey] == true && action.cellarId != null) {
      final lignes = await _supabase.from('cellars').select().eq('owner_id', userId).order('created_at').limit(1);
      if (lignes.isNotEmpty) {
        await _remplacerLaCaveProvisoire(action.cellarId!, lignes.first['id'] as String, lignes.first);
        return;
      }
    }
    final idReel = OfflineAction.idReel(action.cellarId);
    Future<Map<String, dynamic>> inserer() => _insererUneFois('cellars', {
      'id': idReel ?? _identifiantStable(action, 'cave'),
      'name': data['name'],
      'nickname': data['nickname'],
      'location_name': data['location_name'],
      'description': data['description'],
      // Le lieu de la cave voyage avec elle (il restait sur le téléphone, V2.5 · Q2).
      if (data['latitude'] != null) 'latitude': data['latitude'],
      if (data['longitude'] != null) 'longitude': data['longitude'],
      if (data['wifi_ssid'] != null) 'wifi_ssid': data['wifi_ssid'],
      if (data['radius_meters'] != null) 'radius_meters': data['radius_meters'],
      if (data['storage_condition'] != null) 'storage_condition': data['storage_condition'],
      if (data['storage_temp_c'] != null) 'storage_temp_c': data['storage_temp_c'],
      'owner_id': userId,
    });
    Map<String, dynamic> res;
    try {
      res = await inserer();
    } on PostgrestException catch (e) {
      // 23503 : le compte n'a pas de profil. On le répare, et on rejoue une fois (Axel, 29/11).
      if (e.code != '23503' || !(await CompteComplet.assurer(_supabase, forcer: true)).enEtat) rethrow;
      res = await inserer();
    }

    final newCellarId = res['id'] as String;
    final oldTempId = action.cellarId;

    try {
      await _supabase.from('cellar_members').insert({
        'cellar_id': newCellarId,
        'user_id': userId,
        'role': 'admin',
      });
    } catch (e) {
        AppLogger.debug('OFFLINE_SYNC', 'Repli : $e');
      }

    if (oldTempId != null && oldTempId != newCellarId) {
      await _remplacerLaCaveProvisoire(oldTempId, newCellarId, res);
    }
  }

  /// La cave provisoire remplacée partout par la vraie (V2.5 · Q2) : dans les actions en
  /// attente (identifiant et données ; l'ancien remappage calculait les données sans les
  /// garder, et n'attendait que des « temp_ » que la création n'écrivait pas), dans le cache
  /// des caves et de leurs bouteilles, et dans la cave sélectionnée.
  Future<void> _remplacerLaCaveProvisoire(String provisoire, String reelle, Map<String, dynamic> ligne) async {
    final file = _offlineStorage.getQueue();
    var modifiee = false;
    for (var i = 0; i < file.length; i++) {
      final a = file[i];
      final donnees = Map<String, dynamic>.from(a.data);
      var touchee = a.cellarId == provisoire;
      for (final cle in const ['cellar_id', 'target_cellar_id']) {
        if (donnees[cle] == provisoire) {
          donnees[cle] = reelle;
          touchee = true;
        }
      }
      if (touchee) {
        file[i] = a.copyWith(cellarId: a.cellarId == provisoire ? reelle : a.cellarId, data: donnees);
        modifiee = true;
      }
    }
    if (modifiee) await _offlineStorage.saveQueue(file);

    final caves = _offlineStorage.getCachedCellars();
    final position = caves.indexWhere((c) => c.id == provisoire);
    if (position >= 0) {
      caves[position] = Cellar.fromJson(ligne);
      await _offlineStorage.saveCachedCellars(caves);
    }
    final bouteilles = _offlineStorage.getCachedBottles(provisoire);
    if (bouteilles.isNotEmpty) {
      await _offlineStorage.saveCachedBottles(reelle, [
        for (final b in bouteilles) Bottle.fromJson({...b.toJson(), 'cellar_id': reelle}),
      ]);
      await _offlineStorage.saveCachedBottles(provisoire, const []);
    }
    if (_offlineStorage.getLastSelectedCellarId() == provisoire) {
      await _offlineStorage.saveLastSelectedCellarId(reelle);
    }
    _cavesRecreees.add((provisoire, reelle));
    AppLogger.info('OFFLINE_SYNC', 'Cave créée hors ligne, recréée sur le serveur');
  }

  // ---------------------------------------------------------------------------
  // La fiche d'un vin saisi hors ligne, par le sommelier du serveur (V2.3 · C2)
  // ---------------------------------------------------------------------------

  /// Depuis le retrait de la clé embarquée (14/09), ce complément ne tournait plus du tout :
  /// il passe désormais par la fonction `taches-ia`. Sans réponse, le vin garde ce que la
  /// personne a saisi.
  Future<Map<String, dynamic>?> _enrichirLeVin(String wineName, int? vintage) async {
    if (!_enrichir) return null;
    final r = await _ia.appeler('taches-ia', {
      'tache': 'fiche_texte',
      'nom': wineName,
      if (vintage != null) 'millesime': vintage,
    }, delai: const Duration(seconds: 30), enFond: true);
    final resultat = r.ok ? r.donnees!['resultat'] : null;
    if (resultat is Map) return Map<String, dynamic>.from(resultat);
    AppLogger.info('SYNC_AI', 'Fiche du vin hors ligne non complétée (${r.erreur ?? 'réponse vide'})');
    return null;
  }

  Future<void> _syncUpdateCellar(OfflineAction action) async {
    final cellarId = action.cellarId;
    if (cellarId == null) return;
    try {
      await _supabase.from('cellars').update(action.data).eq('id', cellarId);
    } catch (_) {
      final safe = Map<String, dynamic>.from(action.data);
      safe.remove('wifi_ssid');
      safe.remove('radius_meters');
      try {
        await _supabase.from('cellars').update(safe).eq('id', cellarId);
      } catch (_) {
        if (safe.containsKey('name')) {
          await _supabase.from('cellars').update({'name': safe['name']}).eq('id', cellarId);
        }
      }
    }
  }

  bool _isValidUuid(String? id) {
    if (id == null || id.isEmpty) return false;
    final uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    return uuidRegex.hasMatch(id);
  }
}
