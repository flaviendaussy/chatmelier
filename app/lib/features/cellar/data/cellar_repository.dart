import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../domain/bottle.dart';
import '../domain/cellar.dart';
import '../domain/cellar_furniture.dart';
import '../domain/apogee.dart';
import '../domain/vin_importe.dart';
import '../domain/wine.dart';
import 'lignes_d_import.dart';
import '../../auth/data/compte_complet.dart';
import '../../journal/domain/signaux_de_degustation.dart';
import '../../offline/data/coupure_reseau.dart';
import '../../offline/data/offline_storage_service.dart';
import '../../offline/domain/offline_action.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/toutes_les_lignes.dart';

class CellarRepository {
  final SupabaseClient _client;
  final OfflineStorageService? _offlineStorage;

  CellarRepository(this._client, [this._offlineStorage]);

  // ---------------------------------------------------------------------------
  // Cellars Management
  // ---------------------------------------------------------------------------

  /// La copie du téléphone est-elle celle du compte connecté ? Pendant un changement de compte,
  /// elle est encore à l'autre le temps du rangement (`NettoyageDeSession`).
  bool get _copieDeCeCompte {
    final moi = _client.auth.currentUser?.id;
    return moi != null && _offlineStorage?.compteDesCopies == moi;
  }

  static Map<String, dynamic> _ligneDeCave(Cellar c, String role) => {
        'cellar_id': c.id,
        'role': role,
        'cellars': {
          'id': c.id,
          'name': c.name,
          'nickname': c.nickname,
          'location_name': c.locationName,
          'latitude': c.latitude,
          'longitude': c.longitude,
          'description': c.description,
          'wifi_ssid': c.wifiSsid,
          'radius_meters': c.radiusMeters,
          'owner_id': c.ownerId,
          'created_at': c.createdAt.toIso8601String(),
          'storage_condition': c.storageCondition,
          if (c.storageTempC != null) 'storage_temp_c': c.storageTempC,
        },
      };

  List<Map<String, dynamic>> _cavesGardees() {
    final roles = _offlineStorage?.getCachedRoles() ?? const <String, String>{};
    return [
      for (final c in _offlineStorage?.getCachedCellars() ?? const <Cellar>[]) _ligneDeCave(c, roles[c.id] ?? 'admin'),
    ];
  }

  /// Les caves gardées sur le téléphone ; `null` s'il n'y en a pas pour ce compte.
  List<Map<String, dynamic>>? copieDesCaves() {
    if (!_copieDeCeCompte) return null;
    final gardees = _cavesGardees();
    return gardees.isEmpty ? null : gardees;
  }

  Future<List<Map<String, dynamic>>> getUserCellarsWithRole() async {
    if (_client.auth.currentUser == null) return _cavesGardees();
    try {
      return await cavesDuServeur();
    } catch (e) {
      debugPrint('CellarRepository.getUserCellars error, falling back to cache: $e');
      return _cavesGardees();
    }
  }

  /// Les caves lues au serveur, et gardées. Lève si le serveur ne répond pas.
  Future<List<Map<String, dynamic>>> cavesDuServeur() async {
    final moi = _client.auth.currentUser?.id;
    if (moi == null) return _cavesGardees();
    Future<List<Map<String, dynamic>>> lire() async => List<Map<String, dynamic>>.from(await _client
        .from('cellar_members')
        .select('cellar_id, role, cellars(*)')
        .eq('user_id', moi)
        .order('invited_at')
        .timeout(const Duration(seconds: 12)));

    var list = await lire();
    // Aucune cave : le compte est peut-être né incomplet (30/11). Réparé, on relit.
    if (list.isEmpty && (await CompteComplet.assurer(_client)).caveCreee) list = await lire();

    // Une cave une fois, sous le rôle le plus large.
    final uniqueCellars = <String, Map<String, dynamic>>{};
    for (final item in list) {
      final cMap = item['cellars'] as Map<String, dynamic>?;
      final cId = (cMap != null && cMap['id'] != null) ? cMap['id'].toString() : item['cellar_id']?.toString() ?? '';
      if (cId.isEmpty) continue;
      if (!uniqueCellars.containsKey(cId) || item['role'] == 'admin') uniqueCellars[cId] = item;
    }

    final cellars = [
      for (final item in uniqueCellars.values) Cellar.fromJson(Map<String, dynamic>.from(item['cellars'] as Map)),
    ];
    final provisoires = _cavesProvisoires();
    await _offlineStorage?.saveCachedCellars([...cellars, ...provisoires]);
    await _offlineStorage?.saveCachedRoles({
      for (final e in uniqueCellars.entries) e.key: e.value['role']?.toString() ?? 'admin',
    });
    return [...uniqueCellars.values, for (final c in provisoires) _ligneDeCave(c, 'admin')];
  }

  Future<Cellar> createCellar({
    required String name,
    String? nickname,
    String? locationName,
    String? description,
    double? latitude,
    double? longitude,
    String? wifiSsid,
    int radiusMeters = 300,
    String storageCondition = 'cellar_cool',
    double? storageTempC,
  }) async {
    final user = _client.auth.currentUser;
    final userId = user?.id ?? const Uuid().v4();
    // Choisi avant d'écrire : une réponse perdue ne fait pas deux caves (voir `addBottle`).
    final id = const Uuid().v4();
    final stockageNormalise = Cellar.normaliserStockage(storageCondition);

    Future<Map<String, dynamic>> inserer() => _client.from('cellars').insert({
        'id': id,
        'name': name,
        if (nickname != null) 'nickname': nickname,
        if (locationName != null) 'location_name': locationName,
        if (description != null) 'description': description,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        if (wifiSsid != null) 'wifi_ssid': wifiSsid,
        'radius_meters': radiusMeters,
        'storage_condition': stockageNormalise,
        if (storageTempC != null) 'storage_temp_c': storageTempC,
        'owner_id': userId,
      }).select().single();

    try {
      Map<String, dynamic> res;
      try {
        res = await inserer();
      } on PostgrestException catch (e) {
        // 23503 : le compte n'a pas de profil (Axel, 29/11). On le répare, et on rejoue une fois.
        if (e.code != '23503' || !(await CompteComplet.assurer(_client, forcer: true)).enEtat) rethrow;
        res = await inserer();
      }

      final cellarId = res['id'] as String;

      try {
        await _client.from('cellar_members').insert({
          'cellar_id': cellarId,
          'user_id': userId,
          'role': 'admin',
        });
      } catch (e) {
        AppLogger.debug('CELLAR_REPO', 'Repli : $e');
      }

      final newCellar = Cellar.fromJson(res);

      // Add to local cache
      final cached = _offlineStorage?.getCachedCellars() ?? [];
      cached.add(newCellar);
      await _offlineStorage?.saveCachedCellars(cached);

      return newCellar;
    } catch (e) {
      // Un refus du serveur se dit ; seule une coupure justifie la cave provisoire (V2.5 · Q2).
      if (!estUneCoupureReseau(e)) {
        AppLogger.error('CELLAR_REPO', 'Création de cave refusée par le serveur : $e', e);
        rethrow;
      }
      AppLogger.warning('CELLAR_REPO', 'Cave créée hors ligne, en attente de synchronisation : $e');
      return _caveProvisoire(
        id: id,
        userId: userId,
        name: name,
        nickname: nickname,
        locationName: locationName,
        description: description,
        latitude: latitude,
        longitude: longitude,
        wifiSsid: wifiSsid,
        radiusMeters: radiusMeters,
        storageCondition: stockageNormalise,
        storageTempC: storageTempC,
      );
    }
  }

  /// Une cave qui n'existe encore que sur le téléphone. « temp_ » : la synchronisation reconnaît
  /// ainsi la cave à recréer, et la remplace partout. [siAucune] : si la personne a une cave
  /// entre-temps, les bouteilles y vont, au lieu d'en créer une seconde.
  Future<Cellar> _caveProvisoire({
    String? id,
    required String userId,
    required String name,
    String? nickname,
    String? locationName,
    String? description,
    double? latitude,
    double? longitude,
    String? wifiSsid,
    int radiusMeters = 300,
    String storageCondition = 'cellar_cool',
    double? storageTempC,
    bool siAucune = false,
  }) async {
    final tempId = 'temp_${id ?? const Uuid().v4()}';
    final stockageNormalise = Cellar.normaliserStockage(storageCondition);
    final tempCellar = Cellar(
      id: tempId,
      name: name,
      nickname: nickname,
      locationName: locationName,
      description: description,
      latitude: latitude,
      longitude: longitude,
      wifiSsid: wifiSsid,
      radiusMeters: radiusMeters,
      ownerId: userId,
      createdAt: DateTime.now(),
      storageCondition: stockageNormalise,
      storageTempC: storageTempC,
    );

    final cached = _offlineStorage?.getCachedCellars() ?? [];
    cached.add(tempCellar);
    await _offlineStorage?.saveCachedCellars(cached);

    await _offlineStorage?.enqueueAction(OfflineAction(
      type: OfflineActionType.createCellar,
      cellarId: tempId,
      data: {
        'name': name,
        'nickname': nickname,
        'location_name': locationName,
        'description': description,
        'latitude': latitude,
        'longitude': longitude,
        'wifi_ssid': wifiSsid,
        'radius_meters': radiusMeters,
        'storage_condition': stockageNormalise,
        if (storageTempC != null) 'storage_temp_c': storageTempC,
        if (siAucune) OfflineAction.siAucuneCaveKey: true,
      },
    ));

    return tempCellar;
  }

  /// La cave où ranger une bouteille quand aucune n'est choisie : la première de la personne,
  /// sinon une neuve, sinon une cave provisoire sur le téléphone. Une bouteille qu'on vient de
  /// scanner ne se perd jamais (Axel, 29/11 : « je ne peux pas ajouter de bouteille sans cave »).
  Future<String> caveOuRanger() async {
    for (final c in await getUserCellarsWithRole()) {
      final cave = c['cellars'];
      final id = '${(cave is Map ? cave['id'] : null) ?? c['cellar_id'] ?? ''}';
      if (id.isNotEmpty) return id;
    }
    try {
      return (await createCellar(name: 'Cave Principale')).id;
    } catch (e) {
      if (_offlineStorage == null) rethrow;
      AppLogger.warning('CELLAR_REPO', 'Pas de cave au serveur : la bouteille attend sur le téléphone ($e)');
      return (await _caveProvisoire(userId: _client.auth.currentUser?.id ?? '', name: 'Cave Principale', siAucune: true)).id;
    }
  }

  /// Les caves qui n'existent encore que sur le téléphone : un rechargement ne les efface pas
  /// tant que leur création attend.
  List<Cellar> _cavesProvisoires() {
    final stockage = _offlineStorage;
    if (stockage == null) return const [];
    final attendues = {
      for (final a in stockage.getQueue())
        if (a.type == OfflineActionType.createCellar && a.status != OfflineActionStatus.completed) a.cellarId,
    };
    return stockage.getCachedCellars().where((c) => c.id.startsWith('temp_') && attendues.contains(c.id)).toList();
  }

  Future<void> updateCellar(
    String cellarId, {
    required String name,
    String? nickname,
    String? locationName,
    String? description,
    double? latitude,
    double? longitude,
    String? wifiSsid,
    int? radiusMeters,
    String? storageCondition,
    double? storageTempC,
    Map<String, dynamic>? rawUpdates,
  }) async {
    final cleanName = name.trim().isEmpty ? 'Cave' : name.trim();
    final updates = rawUpdates != null
        ? Map<String, dynamic>.from(rawUpdates)
        : <String, dynamic>{
            'name': cleanName,
            if (nickname != null) 'nickname': nickname,
            if (locationName != null) 'location_name': locationName,
            if (description != null) 'description': description,
            if (latitude != null) 'latitude': latitude,
            if (longitude != null) 'longitude': longitude,
            if (wifiSsid != null) 'wifi_ssid': wifiSsid,
            if (radiusMeters != null) 'radius_meters': radiusMeters,
            if (storageCondition != null) 'storage_condition': Cellar.normaliserStockage(storageCondition),
            if (storageTempC != null) 'storage_temp_c': storageTempC,
          };

    bool updatedRemote = false;

    // Stage 1: Try with full payload
    try {
      await _client.from('cellars').update(updates).eq('id', cellarId);
      updatedRemote = true;
    } catch (e1) {
      debugPrint('updateCellar Stage 1 notice: $e1. Retrying without wifi/radius...');
      
      // Stage 2: Retry without wifi_ssid / radius_meters (which might not exist in remote DB)
      try {
        final safeUpdates = <String, dynamic>{
          'name': cleanName,
          if (nickname != null) 'nickname': nickname,
          if (locationName != null) 'location_name': locationName,
          if (description != null) 'description': description,
          if (latitude != null) 'latitude': latitude,
          if (longitude != null) 'longitude': longitude,
          if (storageCondition != null) 'storage_condition': Cellar.normaliserStockage(storageCondition),
          if (storageTempC != null) 'storage_temp_c': storageTempC,
        };
        await _client.from('cellars').update(safeUpdates).eq('id', cellarId);
        updatedRemote = true;
      } catch (e2) {
        debugPrint('updateCellar Stage 2 notice: $e2. Retrying minimal name update...');
        
        // Stage 3: Retry minimal update with name & nickname
        try {
          await _client.from('cellars').update({
            'name': cleanName,
            if (nickname != null) 'nickname': nickname,
          }).eq('id', cellarId);
          updatedRemote = true;
        } catch (e3) {
          debugPrint('updateCellar Stage 3 notice: $e3. Retrying name only...');
          
          // Stage 4: Retry pure name update
          try {
            await _client.from('cellars').update({
              'name': cleanName,
            }).eq('id', cellarId);
            updatedRemote = true;
          } catch (e4) {
            debugPrint('updateCellar Stage 4 notice: $e4');
          }
        }
      }
    }

    // Always update local cache immediately so UI is 100% updated in 0ms
    final cached = _offlineStorage?.getCachedCellars() ?? [];
    bool found = false;
    final updated = cached.map((c) {
      if (c.id == cellarId) {
        found = true;
        return c.copyWith(
          name: cleanName,
          nickname: nickname,
          locationName: locationName,
          description: description,
          latitude: latitude,
          longitude: longitude,
          wifiSsid: wifiSsid,
          radiusMeters: radiusMeters,
          storageCondition: storageCondition != null ? Cellar.normaliserStockage(storageCondition) : null,
          storageTempC: storageTempC,
        );
      }
      return c;
    }).toList();

    if (!found) {
      updated.add(Cellar(
        id: cellarId,
        name: cleanName,
        nickname: nickname,
        locationName: locationName,
        description: description,
        latitude: latitude,
        longitude: longitude,
        wifiSsid: wifiSsid,
        radiusMeters: radiusMeters ?? 300,
        ownerId: _client.auth.currentUser?.id ?? '',
        createdAt: DateTime.now(),
        storageCondition: Cellar.normaliserStockage(storageCondition),
        storageTempC: storageTempC,
      ));
    }
    await _offlineStorage?.saveCachedCellars(updated);

    if (!updatedRemote) {
      // Enqueue offline action if remote could not be reached
      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.updateCellar,
        cellarId: cellarId,
        data: updates,
      ));
    }
  }

  Future<void> deleteCellar(String cellarId) async {
    try {
      await _client.from('cellars').delete().eq('id', cellarId);

      // Clean local cache
      final cached = _offlineStorage?.getCachedCellars() ?? [];
      cached.removeWhere((c) => c.id == cellarId);
      await _offlineStorage?.saveCachedCellars(cached);
    } catch (e) {
      debugPrint('deleteCellar error: $e');
      final cached = _offlineStorage?.getCachedCellars() ?? [];
      cached.removeWhere((c) => c.id == cellarId);
      await _offlineStorage?.saveCachedCellars(cached);
    }
  }

  Future<void> leaveCellar(String cellarId) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    try {
      await _client
          .from('cellar_members')
          .delete()
          .eq('cellar_id', cellarId)
          .eq('user_id', user.id);

      // Clean local cache
      final cached = _offlineStorage?.getCachedCellars() ?? [];
      cached.removeWhere((c) => c.id == cellarId);
      await _offlineStorage?.saveCachedCellars(cached);
    } catch (e) {
      debugPrint('leaveCellar error: $e');
      final cached = _offlineStorage?.getCachedCellars() ?? [];
      cached.removeWhere((c) => c.id == cellarId);
      await _offlineStorage?.saveCachedCellars(cached);
    }
  }

  // ---------------------------------------------------------------------------
  // Bottles Listing & Retrieval
  // ---------------------------------------------------------------------------

  /// Les bouteilles gardées sur le téléphone ; `null` si cette cave n'y a jamais été lue.
  List<Bottle>? copieDesBouteilles(String cellarId) => _copieDeCeCompte && (_offlineStorage?.aDesBouteillesGardees(cellarId) ?? false)
      ? _offlineStorage!.getCachedBottles(cellarId)
      : null;

  Future<List<Bottle>> getBottles(String cellarId) async {
    try {
      return await bouteillesDuServeur(cellarId);
    } catch (e) {
      debugPrint('CellarRepository.getBottles offline fallback: $e');
      return _offlineStorage?.getCachedBottles(cellarId) ?? [];
    }
  }

  /// Les bouteilles lues au serveur, et gardées. Lève si le serveur ne répond pas.
  Future<List<Bottle>> bouteillesDuServeur(String cellarId) async {
    // Les vins d'un même envoi ont la même heure : l'identifiant les départage d'une page à l'autre.
    final res = await toutesLesLignes((de, a) => _client
        .from('bottles')
        .select('*, wines(*), bottle_photos(storage_path)')
        .eq('cellar_id', cellarId)
        .order('created_at', ascending: false)
        .order('id')
        .range(de, a)
        .timeout(const Duration(seconds: 12)));

    final serverBottles = res.map(Bottle.fromJson).toList();

    // Les bouteilles ajoutées hors ligne restent tant que leur envoi attend, et pas plus : une
    // coupure juste après l'envoi laissait la provisoire à côté de la vraie, pour toujours.
    final attendues = {
      for (final a in _offlineStorage?.getQueue() ?? const <OfflineAction>[])
        if (a.type == OfflineActionType.addBottle && a.status != OfflineActionStatus.completed) a.data['temp_bottle_id'],
    };
    final gardees = _offlineStorage?.getCachedBottles(cellarId) ?? const <Bottle>[];
    final mergedBottles = [
      ...gardees.where((b) => b.id.startsWith('temp_') && attendues.contains(b.id)),
      ...serverBottles,
    ];
    try {
      await _offlineStorage?.saveCachedBottles(cellarId, mergedBottles);
    } catch (e) {
      // Un navigateur garde cinq mégaoctets au plus : une copie qui n'y tient pas n'efface pas ce qui vient d'être lu.
      AppLogger.warning('CELLAR', 'Copie locale non gardée (${mergedBottles.length} bouteilles) : $e');
    }
    return mergedBottles;
  }

  Future<Bottle> getBottleById(String id) async {
    // Check cache first for rapid offline return
    final cellars = _offlineStorage?.getCachedCellars() ?? [];
    Bottle? cachedMatch;
    for (final c in cellars) {
      final cached = _offlineStorage?.getCachedBottles(c.id) ?? [];
      for (final b in cached) {
        if (b.id == id) {
          cachedMatch = b;
          break;
        }
      }
      if (cachedMatch != null) break;
    }

    try {
      final res = await _client
          .from('bottles')
          .select('*, wines(*)')
          .eq('id', id)
          .single()
          .timeout(const Duration(seconds: 10));
      final bottle = Bottle.fromJson(res);
      await _offlineStorage?.applyOfflineUpdateBottle(id, {
        'furniture_id': bottle.furnitureId,
        'furniture_slot': bottle.furnitureSlot,
        'rack': bottle.rack,
        'shelf': bottle.shelf,
        'position': bottle.position,
      });
      return bottle;
    } catch (e) {
      if (cachedMatch != null) return cachedMatch;
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Add Bottle (Online & Offline Buffered)
  // ---------------------------------------------------------------------------

  Future<Bottle> addBottle({
    required String cellarId,
    required String wineName,
    int? vintage,
    String? producer,
    String wineType = 'red',
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? cuveeParcel,
    double? alcoholPct,
    int quantity = 1,
    double? purchasePrice,
    String currency = 'EUR',
    String? purchaseLocation,
    String? purchaseDate,
    String? sourceType,
    String? sourceDetails,
    String? imageUrl,
    String? rack,
    String? shelf,
    String? position,
    String? notes,
    String? tastingNotes,
    String? aiSummary,
    List<String>? foodPairings,
    List<Grape>? grapes,
    int? idealDrinkingStart,
    int? idealDrinkingEnd,
    int? peakDrinkingStart,
    int? peakDrinkingEnd,
    double? estimatedMarketValue,
    String? localPhotoPath,
    String bottleSize = '75cl',
    String? furnitureId,
    String? furnitureSlot,

    /// D'où vient l'apogée et pourquoi (`Apogee.metadonnees`, 04/12), gardé dans `external_links`.
    Map<String, dynamic>? apogee,
    String? elevageType,
    int? elevageMonths,
  }) async {
    final user = _client.auth.currentUser;
    final userId = user?.id ?? const Uuid().v4();
    // Choisis avant d'écrire : si l'envoi aboutit mais que sa réponse se perd, la reprise hors
    // ligne retrouve ce vin et cette bouteille au lieu d'en créer d'autres (audit, 01/12).
    final wineId = const Uuid().v4();
    final bottleId = const Uuid().v4();

    try {
      // Sa cave n'existe encore que sur le téléphone : inutile d'écrire un vin que la bouteille
      // ne suivrait pas.
      if (cellarId.startsWith('temp_')) throw const _CaveEnAttente();

      // 1. Create or match canonical Wine
      final winePayload = <String, dynamic>{
        'id': wineId,
        'name': wineName,
        'vintage': vintage,
        'producer': producer,
        'wine_type': wineType,
        // Ni pays ni région inventés (V2.4 · R1) : la relecture laissait déjà vide ce que le
        // scan ne savait pas, puis l'enregistrement écrivait « France » et « Bordeaux ».
        'country': country,
        'region': region,
        if (subRegion != null) 'sub_region': subRegion,
        if (appellation != null) 'appellation': appellation,
        if (classification != null) 'classification': classification,
        if (cuveeParcel != null) 'cuvee_parcel': cuveeParcel,
        if (alcoholPct != null) 'alcohol_pct': alcoholPct,
        if (imageUrl != null) 'image_url': imageUrl,
        if (imageUrl != null || (apogee?.isNotEmpty ?? false))
          'external_links': {
            if (imageUrl != null) 'image_url': imageUrl,
            ...?apogee,
          },
        if (elevageType != null) 'elevage_type': elevageType,
        if (elevageMonths != null) 'elevage_months': elevageMonths,
        if (tastingNotes != null) 'tasting_notes': tastingNotes,
        if (aiSummary != null) 'ai_summary': aiSummary,
        if (foodPairings != null) 'ai_food_pairings': foodPairings,
        // Les cépages lus au scan : ils n'étaient jamais enregistrés, et un vin ajouté depuis
        // une étiquette entrait en cave sans cépage (relevé le 17/10).
        if (grapes != null && grapes.isNotEmpty) 'grapes': grapes.map((g) => g.toJson()).toList(),
        if (idealDrinkingStart != null) 'ideal_drinking_start': idealDrinkingStart,
        if (idealDrinkingEnd != null) 'ideal_drinking_end': idealDrinkingEnd,
        if (peakDrinkingStart != null) 'peak_drinking_start': peakDrinkingStart,
        if (peakDrinkingEnd != null) 'peak_drinking_end': peakDrinkingEnd,
        if (estimatedMarketValue != null) 'estimated_market_value': estimatedMarketValue,
      };

      try {
        await _client.from('wines').insert(winePayload).select().single();
      } catch (insertErr) {
        if (insertErr.toString().contains('image_url')) {
          final fallbackPayload = Map<String, dynamic>.from(winePayload)..remove('image_url');
          await _client.from('wines').insert(fallbackPayload).select().single();
        } else {
          rethrow;
        }
      }

      // 2. Insert Bottle in cellar
      final bottleInsert = await _client.from('bottles').insert({
        'id': bottleId,
        'cellar_id': cellarId,
        'wine_id': wineId,
        'added_by': userId,
        'owner_id': userId,
        'quantity': quantity,
        'purchase_price': purchasePrice,
        'currency': currency,
        if (purchaseLocation != null) 'purchase_location': purchaseLocation,
        if (purchaseDate != null) 'purchase_date': purchaseDate,
        if (sourceType != null) 'source_type': sourceType,
        if (sourceDetails != null) 'source_details': sourceDetails,
        'rack': rack,
        'shelf': shelf,
        'position': position,
        'notes': notes,
        'status': 'in_cellar',
        'bottle_size': bottleSize,
        if (furnitureId != null) 'furniture_id': furnitureId,
        if (furnitureSlot != null) 'furniture_slot': furnitureSlot,
      }).select('*, wines(*)').single();

      final bottle = Bottle.fromJson(bottleInsert);
      await _offlineStorage?.applyOfflineAddBottle(cellarId, bottle);
      AppLogger.info('CELLAR_REPO', 'Successfully added bottle online: ${bottle.id} ("$wineName")');
      return bottle;
    } catch (e, stack) {
      if (e is! _CaveEnAttente) {
        AppLogger.error('CELLAR_REPO', 'Online addBottle failed: $e, switching to offline buffering', e, stack);
      }

      final tempWineId = 'temp_$wineId';
      final tempBottleId = 'temp_$bottleId';

      final offlineWine = Wine(
        id: tempWineId,
        name: wineName,
        producer: producer,
        vintage: vintage,
        type: wineType,
        country: country ?? '',
        region: region ?? '',
        subRegion: subRegion,
        appellation: appellation,
        classification: classification,
        cuveeParcel: cuveeParcel,
        alcoholPct: alcoholPct,
        imageUrl: imageUrl,
        tastingNotes: tastingNotes,
        summary: aiSummary,
        foodPairings: foodPairings ?? const [],
        drinkStart: idealDrinkingStart,
        drinkEnd: idealDrinkingEnd,
        peakStart: peakDrinkingStart,
        peakEnd: peakDrinkingEnd,
        estimatedMarketValue: estimatedMarketValue,
        grapes: grapes ?? const [],
        elevageType: elevageType,
        elevageMois: elevageMonths,
        liensExternes: {...?apogee},
      );

      final offlineBottle = Bottle(
        id: tempBottleId,
        cellarId: cellarId,
        wineId: tempWineId,
        addedBy: userId,
        ownerId: userId,
        quantity: quantity,
        purchasePrice: purchasePrice,
        currency: currency,
        purchaseLocation: purchaseLocation,
        purchaseDate: purchaseDate != null ? DateTime.tryParse(purchaseDate) : null,
        sourceType: sourceType,
        sourceDetails: sourceDetails,
        rack: rack,
        shelf: shelf,
        position: position,
        notes: notes,
        status: 'in_cellar',
        createdAt: DateTime.now(),
        wine: offlineWine,
        bottleSize: bottleSize,
        furnitureId: furnitureId,
        furnitureSlot: furnitureSlot,
      );

      await _offlineStorage?.applyOfflineAddBottle(cellarId, offlineBottle);

      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.addBottle,
        cellarId: cellarId,
        localPhotoPath: localPhotoPath,
        data: {
          'temp_bottle_id': tempBottleId,
          'temp_wine_id': tempWineId,
          'cellar_id': cellarId,
          'wine_name': wineName,
          'vintage': vintage,
          'producer': producer,
          'wine_type': wineType,
          'country': country,
          'bottle_size': bottleSize,
          if (furnitureId != null) 'furniture_id': furnitureId,
          if (furnitureSlot != null) 'furniture_slot': furnitureSlot,
          'region': region,
          'sub_region': subRegion,
          'appellation': appellation,
          'classification': classification,
          'cuvee_parcel': cuveeParcel,
          'alcohol_pct': alcoholPct,
          'quantity': quantity,
          'purchase_price': purchasePrice,
          'currency': currency,
          if (purchaseLocation != null) 'purchase_location': purchaseLocation,
          if (purchaseDate != null) 'purchase_date': purchaseDate,
          if (sourceType != null) 'source_type': sourceType,
          if (sourceDetails != null) 'source_details': sourceDetails,
          if (grapes != null && grapes.isNotEmpty) 'grapes': grapes.map((g) => g.toJson()).toList(),
          'rack': rack,
          'shelf': shelf,
          'position': position,
          'notes': notes,
          if (tastingNotes != null) 'tasting_notes': tastingNotes,
          if (aiSummary != null) 'ai_summary': aiSummary,
          if (foodPairings != null) 'food_pairings': foodPairings,
          if (idealDrinkingStart != null) 'ideal_drinking_start': idealDrinkingStart,
          if (idealDrinkingEnd != null) 'ideal_drinking_end': idealDrinkingEnd,
          if (peakDrinkingStart != null) 'peak_drinking_start': peakDrinkingStart,
          if (peakDrinkingEnd != null) 'peak_drinking_end': peakDrinkingEnd,
          if (estimatedMarketValue != null) 'estimated_market_value': estimatedMarketValue,
          // D'où vient l'apogée, et l'élevage (05/12) : sans eux, une estimation hors ligne devenait, à la
          // synchronisation, une fenêtre du sommelier.
          if (apogee != null && apogee.isNotEmpty) 'apogee': apogee,
          if (elevageType != null) 'elevage_type': elevageType,
          if (elevageMonths != null) 'elevage_months': elevageMonths,
        },
      ));

      return offlineBottle;
    }
  }

  // ---------------------------------------------------------------------------
  // Une liste importée : des lots entiers (24/12)
  // ---------------------------------------------------------------------------

  static const _delaiDUnLot = Duration(seconds: 25);

  /// Peut-on écrire par lots ? Pas sans compte, ni dans une cave qui n'existe encore que sur le téléphone : là, chaque
  /// vin passe par [addBottle], qui sait attendre.
  bool peutRangerParLots(String cellarId) => _client.auth.currentUser != null && !cellarId.startsWith('temp_');

  /// Range un lot de vins importés en deux requêtes. Lève si le serveur ne l'a pas confirmé : le même lot peut alors
  /// repartir tel quel, ses identifiants ne changent pas et ce qui est déjà entré est laissé tranquille.
  Future<void> rangerUnLot(String cellarId, List<ImportedWineCandidate> lot) async {
    final moi = _client.auth.currentUser!.id;
    await _client
        .from('wines')
        .upsert([for (final v in lot) LignesDImport.fiche(v)], onConflict: 'id', ignoreDuplicates: true).timeout(_delaiDUnLot);
    await _client.from('bottles').upsert([for (final v in lot) LignesDImport.bouteille(v, cave: cellarId, moi: moi)],
        onConflict: 'id', ignoreDuplicates: true).timeout(_delaiDUnLot);
    AppLogger.info('CELLAR_REPO', 'Lot importé : ${lot.length} vins');
  }

  /// Retire d'un coup des bouteilles de la cave (un import raté), et rend celles que le serveur a retirées.
  Future<Set<String>> retirerUnLot(String cellarId, List<String> ids) async {
    final retirees = <String>{};
    for (var i = 0; i < ids.length; i += 100) {
      final lignes = await _client
          .from('bottles')
          .delete()
          .eq('cellar_id', cellarId)
          .inFilter('id', ids.sublist(i, (i + 100).clamp(0, ids.length)))
          .select('id')
          .timeout(_delaiDUnLot);
      retirees.addAll([for (final l in lignes) l['id'].toString()]);
    }
    final gardees = _offlineStorage?.getCachedBottles(cellarId);
    if (gardees != null) {
      await _offlineStorage?.saveCachedBottles(cellarId, [for (final b in gardees) if (!retirees.contains(b.id)) b]);
    }
    AppLogger.info('CELLAR_REPO', 'Lot retiré : ${retirees.length} bouteilles sur ${ids.length}');
    return retirees;
  }

  // ---------------------------------------------------------------------------
  // Check-Out / Consume Bottle (Online & Offline Buffered)
  // ---------------------------------------------------------------------------

  /// Vrai quand la sortie est partie au serveur ; faux quand elle attend dans la file (05/12).
  Future<bool> consumeBottle(
    String bottleId, {
    String? cellarId,
    int? rating,
    String? notes,
    String? foodPaired,
    // « Déguster » (05/12) : l'identifiant de la dégustation (pour la noter plus tard et la relancer), son lieu,
    // ses convives, et le vin (pour la file et le journal hors ligne).
    String? tastingId,
    String? locationName,
    List<String> coTasters = const [],
    Wine? vin,
    double? predictedMatchScore,
    Map<String, dynamic>? wineVectorSnapshot,
  }) async {
    final user = _client.auth.currentUser;
    final userId = user?.id;

    if (cellarId != null) {
      await _offlineStorage?.applyOfflineConsume(cellarId, bottleId);
    }

    try {
      final bottle = await getBottleById(bottleId);
      final snapshot = wineVectorSnapshot ??
          ((vin ?? bottle.wine) != null ? SignauxDeDegustation.snapshotVin(vin ?? bottle.wine!) : null);

      if (bottle.quantity > 1) {
        final newQty = bottle.quantity - 1;
        final trimmedSlot = CellarFurniture.trimSlotsForQuantity(bottle.furnitureSlot, newQty);
        await _client.from('bottles').update({
          'quantity': newQty,
          'opened_at': null,
          'preservation_mode': null,
          if (trimmedSlot != bottle.furnitureSlot) 'furniture_slot': trimmedSlot,
        }).eq('id', bottleId);
      } else {
        await _client.from('bottles').update({
          'status': 'consumed',
          'consumed_at': DateTime.now().toIso8601String(),
          'opened_at': null,
          'preservation_mode': null,
        }).eq('id', bottleId);
      }

      if (userId != null && bottle.wineId.isNotEmpty) {
        final targetCellarId = (cellarId != null && cellarId.isNotEmpty)
            ? cellarId
            : (bottle.cellarId.isNotEmpty ? bottle.cellarId : null);
        final payload = <String, dynamic>{
          if (tastingId != null) 'id': tastingId,
          'wine_id': bottle.wineId,
          'bottle_id': bottle.id,
          'user_id': userId,
          if (targetCellarId != null) 'cellar_id': targetCellarId,
          if (locationName != null) 'location_name': locationName,
          if (coTasters.isNotEmpty) 'co_tasters': coTasters,
          'is_external': false,
          'rating': rating,
          'rating_scale': 10,
          'tasting_notes': notes,
          'food_paired': foodPaired,
          if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
          if (snapshot != null) 'wine_vector_snapshot': snapshot,
          'consumed_at': DateTime.now().toIso8601String(),
        };
        try {
          await _client.from('tasting_log').insert(payload);
        } catch (insertErr) {
          final sansSignaux = SignauxDeDegustation.sansColonnesRecentes(payload);
          if (SignauxDeDegustation.estErreurColonneAbsente(insertErr) &&
              sansSignaux.length < payload.length) {
            await _client.from('tasting_log').insert(sansSignaux);
          } else {
            rethrow;
          }
        }
      }
      return true;
    } catch (e) {
      debugPrint('consumeBottle offline buffering: $e');
      final snapshot = wineVectorSnapshot ?? (vin != null ? SignauxDeDegustation.snapshotVin(vin) : null);
      await _offlineStorage?.enqueueAction(OfflineAction(
        id: tastingId,
        type: OfflineActionType.consumeBottle,
        cellarId: cellarId,
        data: {
          'bottle_id': bottleId,
          'rating': rating,
          'rating_scale': 10,
          'tasting_notes': notes,
          'food_paired': foodPaired,
          if (tastingId != null) 'tasting_id': tastingId,
          if (locationName != null) 'location_name': locationName,
          if (coTasters.isNotEmpty) 'co_tasters': coTasters,
          if (cellarId != null) 'cellar_id': cellarId,
          if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
          if (snapshot != null) 'wine_vector_snapshot': snapshot,
          if (vin != null) ...{
            'wine_id': vin.id,
            'wine_name': vin.name,
            'producer': vin.producer,
            'vintage': vin.vintage,
            'region': vin.region,
            'wine_type': vin.type,
          },
        },
      ));
      // Le journal la montre tout de suite (« À noter »), marquée en attente, comme un vin bu dehors.
      if (tastingId != null && vin != null) {
        await _offlineStorage?.addCachedTasting({
          OfflineStorageService.pendingSyncKey: true,
          'id': tastingId,
          'wine_id': vin.id,
          'bottle_id': bottleId,
          'user_id': userId,
          if (cellarId != null) 'cellar_id': cellarId,
          'rating': rating,
          'rating_scale': 10,
          if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
          if (snapshot != null) 'wine_vector_snapshot': snapshot,
          'location_name': locationName,
          'co_tasters': coTasters,
          'is_external': false,
          'consumed_at': DateTime.now().toIso8601String(),
          'wines': {
            'id': vin.id,
            'name': vin.name,
            'producer': vin.producer,
            'vintage': vin.vintage,
            'region': vin.region,
            'type': vin.type,
          },
        });
      }
      return false;
    }
  }

  /// Marque une bouteille comme entamée (`openedAt != null`) ou efface cet état (`openedAt == null`).
  ///
  /// Met immédiatement à jour le cache hors-ligne ; si le réseau est coupé, empile une action
  /// `updateBottle` rejouée automatiquement au retour en ligne (retourne `true` si synchronisé
  /// sur Supabase, `false` si mis en file hors-ligne).
  Future<bool> marquerBouteilleEntamee(
    String bottleId, {
    required String cellarId,
    required DateTime? openedAt,
    required String? preservationMode,
  }) async {
    final updates = <String, dynamic>{
      'opened_at': openedAt?.toUtc().toIso8601String(),
      'preservation_mode': openedAt == null ? null : preservationMode,
    };
    await _offlineStorage?.applyOfflineUpdateBottle(bottleId, updates);
    try {
      await _client.from('bottles').update(updates).eq('id', bottleId);
      return true;
    } catch (e) {
      if (!estUneCoupureReseau(e)) rethrow;
      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.updateBottle,
        cellarId: cellarId,
        data: {'bottle_id': bottleId, ...updates},
      ));
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Gift Bottle (Full & Partial Split, zero taste learning, zero false push)
  // ---------------------------------------------------------------------------

  /// Prépare les écritures d'un don (complet ou partiel).
  ///
  /// Règle d'or (Cycle 1 · W7) : toute ligne `status: 'gifted'` insérée lors d'un don
  /// partiel **DOIT** avoir `quantity: 0` (pour ne jamais déclencher `activite_cave_ajout`
  /// ni réapparaître dans les écrans filtrant `quantity > 0`) et porter le nombre de
  /// bouteilles offertes dans `gifted_quantity`.
  static ({Map<String, dynamic> majMere, Map<String, dynamic>? ligneCadeau}) preparerDon({
    required Bottle bottle,
    required int quantity,
    required String recipient,
    required DateTime giftedAt,
    String? currentUserId,
    String? splitId,
  }) {
    final quand = giftedAt.toIso8601String();
    final restant = bottle.quantity - quantity;
    if (restant <= 0) {
      return (
        majMere: {
          'quantity': 0,
          'status': 'gifted',
          'gifted_to': recipient,
          'gifted_at': quand,
          'gifted_quantity': quantity,
        },
        ligneCadeau: null,
      );
    }
    final acteur = bottle.addedBy.isNotEmpty ? bottle.addedBy : currentUserId;
    final proprio = bottle.ownerId.isNotEmpty ? bottle.ownerId : currentUserId;
    final trimmedSlot = CellarFurniture.trimSlotsForQuantity(bottle.furnitureSlot, restant);
    return (
      majMere: {
        'quantity': restant,
        if (trimmedSlot != bottle.furnitureSlot) 'furniture_slot': trimmedSlot,
      },
      ligneCadeau: {
        'id': splitId ?? const Uuid().v4(),
        'cellar_id': bottle.cellarId,
        'wine_id': bottle.wineId,
        if (acteur != null && acteur.isNotEmpty) 'added_by': acteur,
        if (proprio != null && proprio.isNotEmpty) 'owner_id': proprio,
        'quantity': 0,
        'status': 'gifted',
        'gifted_to': recipient,
        'gifted_at': quand,
        'gifted_quantity': quantity,
        if (bottle.purchasePrice != null) 'purchase_price': bottle.purchasePrice,
        'currency': bottle.currency,
        if (bottle.purchaseDate != null) 'purchase_date': bottle.purchaseDate!.toIso8601String(),
        if (bottle.purchaseLocation != null) 'purchase_location': bottle.purchaseLocation,
        if (bottle.sourceType != null) 'source_type': bottle.sourceType,
        if (bottle.sourceDetails != null) 'source_details': bottle.sourceDetails,
        'bottle_size': bottle.bottleSize,
        if (bottle.notes != null) 'notes': bottle.notes,
      },
    );
  }

  /// Offre [quantity] exemplaire(s) de [bottle] à [recipient], sans jamais écrire de
  /// dégustation ni modifier le palais. Retourne `true` si enregistré en ligne, `false`
  /// si mis en file hors ligne.
  Future<bool> giftBottle({
    required Bottle bottle,
    required int quantity,
    required String recipient,
    DateTime? giftedAt,
  }) async {
    final quand = giftedAt ?? DateTime.now();
    final userId = _client.auth.currentUser?.id;
    final splitId = const Uuid().v4();
    final (:majMere, :ligneCadeau) = preparerDon(
      bottle: bottle,
      quantity: quantity,
      recipient: recipient,
      giftedAt: quand,
      currentUserId: userId,
      splitId: splitId,
    );

    // Mise à jour immédiate du cache local de la cave.
    if (_offlineStorage != null && bottle.cellarId.isNotEmpty) {
      final cached = _offlineStorage.getCachedBottles(bottle.cellarId);
      final idx = cached.indexWhere((b) => b.id == bottle.id);
      if (idx != -1) {
        if (ligneCadeau == null) {
          cached[idx] = cached[idx].copyWith(
            quantity: 0,
            status: 'gifted',
            giftedTo: recipient,
            giftedAt: quand,
            giftedQuantity: quantity,
          );
        } else {
          cached[idx] = cached[idx].copyWith(quantity: majMere['quantity'] as int);
          cached.add(bottle.copyWith(
            id: splitId,
            quantity: 0,
            status: 'gifted',
            giftedTo: recipient,
            giftedAt: quand,
            giftedQuantity: quantity,
          ));
        }
        await _offlineStorage.saveCachedBottles(bottle.cellarId, cached);
      }
    }

    var mereMiseAJour = false;
    try {
      try {
        await _client.from('bottles').update(majMere).eq('id', bottle.id);
      } catch (e) {
        if (majMere.containsKey('gifted_quantity')) {
          final sansQte = Map<String, dynamic>.from(majMere)..remove('gifted_quantity');
          await _client.from('bottles').update(sansQte).eq('id', bottle.id);
        } else {
          rethrow;
        }
      }
      mereMiseAJour = true;

      if (ligneCadeau != null) {
        try {
          await _client.from('bottles').insert(ligneCadeau);
        } catch (e) {
          if (ligneCadeau.containsKey('gifted_quantity')) {
            final sansQte = Map<String, dynamic>.from(ligneCadeau)..remove('gifted_quantity');
            await _client.from('bottles').insert(sansQte);
          } else {
            rethrow;
          }
        }
      }
      return true;
    } catch (e) {
      AppLogger.warning('CADEAU', 'Écriture distante impossible, mise en file : $e');
      await _offlineStorage?.queueAction(OfflineAction(
        type: OfflineActionType.updateBottle,
        cellarId: bottle.cellarId,
        status: OfflineActionStatus.pending,
        data: {
          'action': 'gift',
          'bottle_id': bottle.id,
          'maj_mere': majMere,
          if (mereMiseAJour) 'mere_deja_maj': true,
          if (ligneCadeau != null) 'ligne_cadeau': ligneCadeau,
        },
        createdAt: quand,
      ));
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Update & Delete
  // ---------------------------------------------------------------------------

  Future<void> updateBottle(
    String bottleId, {
    int? quantity,
    double? purchasePrice,
    String? currency,
    String? purchaseLocation,
    String? rack,
    String? shelf,
    String? position,
    String? notes,
    String? photoUrl,
    int? fillLevel,
    Map<String, dynamic>? rawUpdates,
  }) async {
    final updates = rawUpdates != null
        ? Map<String, dynamic>.from(rawUpdates)
        : <String, dynamic>{
            if (quantity != null) 'quantity': quantity,
            if (purchasePrice != null) 'purchase_price': purchasePrice,
            if (currency != null) 'currency': currency,
            if (purchaseLocation != null) 'purchase_location': purchaseLocation,
            if (rack != null) 'rack': rack,
            if (shelf != null) 'shelf': shelf,
            if (position != null) 'position': position,
            if (notes != null) 'notes': notes,
            if (photoUrl != null) 'photo_url': photoUrl,
            if (fillLevel != null) 'fill_level': fillLevel,
          };

    // `public.bottles` n'a pas de colonne `photo_url` (les photos vivent dans `bottle_photos`
    // et `wines.image_url`). On ne garde `photo_url` que dans le cache local pour éviter un
    // PGRST204 systématique et une action hors-ligne inutile.
    final remoteUpdates = Map<String, dynamic>.from(updates)..remove('photo_url');

    if (updates.containsKey('photo_url') && remoteUpdates.isEmpty) {
      await _offlineStorage?.applyOfflineUpdateBottle(bottleId, updates);
      return;
    }

    try {
      if (remoteUpdates.isNotEmpty) {
        await _client.from('bottles').update(remoteUpdates).eq('id', bottleId);
        await _offlineStorage?.applyOfflineUpdateBottle(bottleId, updates);
      }
    } catch (e) {
      await _offlineStorage?.applyOfflineUpdateBottle(bottleId, updates);
      if (remoteUpdates.isNotEmpty) {
        await _offlineStorage?.enqueueAction(OfflineAction(
          type: OfflineActionType.updateBottle,
          data: {'bottle_id': bottleId, ...remoteUpdates},
        ));
      }
    }
  }

  Future<void> updateWine(
    String wineId, {
    String? name,
    String? producer,
    int? vintage,
    String? wineType,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? cuveeParcel,
    double? alcoholPct,
    int? idealDrinkingStart,
    int? idealDrinkingEnd,
    int? peakDrinkingStart,
    int? peakDrinkingEnd,
    double? estimatedMarketValue,
    String? tastingNotes,
    List<String>? foodPairings,
    List<Grape>? grapes,
    List<String>? userOverrides,
    String? imageUrl,
    Map<String, dynamic>? rawUpdates,
  }) async {
    final updates = rawUpdates != null
        ? Map<String, dynamic>.from(rawUpdates)
        : <String, dynamic>{
            if (name != null) 'name': name,
            if (producer != null) 'producer': producer,
            if (vintage != null) 'vintage': vintage,
            if (wineType != null) 'wine_type': wineType,
            if (country != null) 'country': country,
            if (region != null) 'region': region,
            if (subRegion != null) 'sub_region': subRegion,
            if (appellation != null) 'appellation': appellation,
            if (classification != null) 'classification': classification,
            if (cuveeParcel != null) 'cuvee_parcel': cuveeParcel,
            if (alcoholPct != null) 'alcohol_pct': alcoholPct,
            if (idealDrinkingStart != null) 'ideal_drinking_start': idealDrinkingStart,
            if (idealDrinkingEnd != null) 'ideal_drinking_end': idealDrinkingEnd,
            if (peakDrinkingStart != null) 'peak_drinking_start': peakDrinkingStart,
            if (peakDrinkingEnd != null) 'peak_drinking_end': peakDrinkingEnd,
            if (estimatedMarketValue != null) 'estimated_market_value': estimatedMarketValue,
            if (tastingNotes != null) 'tasting_notes': tastingNotes,
            if (foodPairings != null) 'ai_food_pairings': foodPairings,
            if (grapes != null) 'grapes': grapes.map((g) => g.toJson()).toList(),
            if (userOverrides != null) 'user_overrides': userOverrides,
            if (imageUrl != null) 'image_url': imageUrl,
            // Une seule clé : écrite deux fois, la photo effaçait la liste des champs corrigés à la main.
            if (userOverrides != null || imageUrl != null)
              'external_links': {
                if (userOverrides != null) 'user_overrides': userOverrides,
                if (imageUrl != null) 'image_url': imageUrl,
                // L'apogée écrite à la main fait foi, et le dit (04/12).
                if (userOverrides != null && Apogee.saisieParLaPersonne(userOverrides)) ...{
                  Apogee.cleSource: SourceApogee.utilisateur.cle,
                  Apogee.cleCalculeeLe: DateTime.now().toIso8601String().substring(0, 10),
                },
              },
          };

    try {
      // `external_links` se complète, il ne se remplace pas (04/12) : la photo, la source de la valeur et
      // l'apogée y vivent ensemble.
      if (updates['external_links'] is Map && !wineId.startsWith('temp_')) {
        try {
          final ligne = await _client.from('wines').select('external_links').eq('id', wineId).maybeSingle();
          final avant = ligne?['external_links'];
          if (avant is Map) {
            updates['external_links'] = {...Map<String, dynamic>.from(avant), ...Map<String, dynamic>.from(updates['external_links'] as Map)};
          }
        } catch (_) {/* hors ligne : la mise à jour part telle quelle */}
      }
      if (updates.isNotEmpty) {
        try {
          await _client.from('wines').update(updates).eq('id', wineId);
        } catch (updateErr) {
          if (updateErr.toString().contains('image_url')) {
            final fallbackUpdates = Map<String, dynamic>.from(updates)..remove('image_url');
            if (fallbackUpdates.isNotEmpty) {
              await _client.from('wines').update(fallbackUpdates).eq('id', wineId);
            }
          } else {
            rethrow;
          }
        }
        AppLogger.info('CELLAR_REPO', 'Updated wine $wineId with ${updates.keys.join(", ")}');
      }
    } catch (e) {
      AppLogger.warning('CELLAR_REPO', 'updateWine offline fallback: $e');
      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.updateWine,
        data: {'wine_id': wineId, ...updates},
      ));
    }
  }

  Future<void> deleteBottle(String id) async {
    try {
      await _client.from('bottles').delete().eq('id', id);
    } catch (e) {
      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.deleteBottle,
        data: {'bottle_id': id},
      ));
    }
  }

  /// Permanent hard deletion with clear separation from checkout/consumption
  Future<void> deleteBottlePermanently({
    required String bottleId,
    required String cellarId,
    int? quantityToRemove,
  }) async {
    // 1. Update offline cache immediately
    await _offlineStorage?.applyOfflineDeleteBottle(cellarId, bottleId, quantityToRemove: quantityToRemove);

    try {
      final bottle = await getBottleById(bottleId);
      if (quantityToRemove != null && quantityToRemove < bottle.quantity) {
        await _client.from('bottles').update({
          'quantity': bottle.quantity - quantityToRemove,
        }).eq('id', bottleId);
      } else {
        await _client.from('bottles').delete().eq('id', bottleId);
      }
    } catch (e) {
      debugPrint('deleteBottlePermanently offline fallback: $e');
      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.deleteBottle,
        cellarId: cellarId,
        data: {
          'bottle_id': bottleId,
          'quantity_to_remove': quantityToRemove,
        },
      ));
    }
  }

  /// Add quantity to an existing bottle in cellar
  /// Fusionne [patch] dans `wines.external_links` sans en perdre une clé (04/12) : la photo, la source de la
  /// valeur, les champs corrigés à la main, l'apogée. Une écriture directe de la colonne la remplaçait toute.
  Future<void> fusionnerLiensExternes(String wineId, Map<String, dynamic> patch) async {
    if (patch.isEmpty || wineId.startsWith('temp_')) return;
    final ligne = await _client.from('wines').select('external_links').eq('id', wineId).maybeSingle();
    final avant = ligne?['external_links'];
    // Une clé à nul dans [patch] est retirée (une note ou des sources qui ne valent plus).
    final fusion = {if (avant is Map) ...Map<String, dynamic>.from(avant), ...patch}..removeWhere((_, v) => v == null);
    await _client.from('wines').update({'external_links': fusion}).eq('id', wineId);
  }

  Future<void> addBottleQuantity({
    required String bottleId,
    required String cellarId,
    int quantityToAdd = 1,
  }) async {
    final cached = _offlineStorage?.getCachedBottles(cellarId) ?? [];
    final idx = cached.indexWhere((b) => b.id == bottleId);
    final currentQty = idx != -1 ? cached[idx].quantity : 1;
    final newQty = currentQty + quantityToAdd;
    await _offlineStorage?.applyOfflineUpdateQuantity(cellarId, bottleId, newQty);

    try {
      await _client.from('bottles').update({'quantity': newQty}).eq('id', bottleId);
    } catch (e) {
      debugPrint('addBottleQuantity offline fallback: $e');
      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.updateBottle,
        cellarId: cellarId,
        data: {'bottle_id': bottleId, 'quantity': newQty},
      ));
    }
  }

  /// Set exact quantity for an existing bottle in cellar
  Future<void> updateBottleQuantity(String bottleId, int newQuantity, {String? cellarId}) async {
    String? trimmedSlot;
    var slotChanged = false;
    if (cellarId != null && newQuantity > 0) {
      final cached = _offlineStorage?.getCachedBottles(cellarId) ?? const <Bottle>[];
      final existing = cached.where((b) => b.id == bottleId).firstOrNull;
      if (existing != null) {
        trimmedSlot = CellarFurniture.trimSlotsForQuantity(existing.furnitureSlot, newQuantity);
        slotChanged = trimmedSlot != existing.furnitureSlot;
      }
    }
    if (cellarId != null) {
      await _offlineStorage?.applyOfflineUpdateQuantity(cellarId, bottleId, newQuantity);
    }

    final updates = <String, dynamic>{
      'quantity': newQuantity,
      if (slotChanged) 'furniture_slot': trimmedSlot,
    };

    try {
      await _client.from('bottles').update(updates).eq('id', bottleId);
    } catch (e) {
      debugPrint('updateBottleQuantity offline fallback: $e');
      if (cellarId != null) {
        await _offlineStorage?.enqueueAction(OfflineAction(
          type: OfflineActionType.updateBottle,
          cellarId: cellarId,
          data: {'bottle_id': bottleId, ...updates},
        ));
      }
    }
  }

  /// Move bottle or partial quantity to another cellar
  Future<void> moveBottleToCellar({
    required String bottleId,
    required String sourceCellarId,
    required String targetCellarId,
    int quantityToMove = 1,
  }) async {
    // 1. Update offline cache immediately for instantaneous UI response
    await _offlineStorage?.applyOfflineMoveBottle(
      sourceCellarId: sourceCellarId,
      targetCellarId: targetCellarId,
      bottleId: bottleId,
      quantityToMove: quantityToMove,
    );

    try {
      final bottle = await getBottleById(bottleId);
      final currentUserId = _client.auth.currentUser?.id;
      final addedBy = bottle.addedBy.isNotEmpty ? bottle.addedBy : currentUserId;
      final ownerId = bottle.ownerId.isNotEmpty ? bottle.ownerId : currentUserId;

      if (quantityToMove >= bottle.quantity) {
        // Move entire bottle record to new cellar
        await _client.from('bottles').update({
          'cellar_id': targetCellarId,
        }).eq('id', bottleId);
      } else {
        // Split: reduce source and insert new bottle in target cellar
        await _client.from('bottles').update({
          'quantity': bottle.quantity - quantityToMove,
        }).eq('id', bottleId);

        await _client.from('bottles').insert({
          'cellar_id': targetCellarId,
          'wine_id': bottle.wineId,
          'added_by': addedBy,
          'owner_id': ownerId,
          'quantity': quantityToMove,
          'purchase_price': bottle.purchasePrice,
          'currency': bottle.currency,
          'purchase_location': bottle.purchaseLocation,
          'status': 'in_cellar',
          'notes': bottle.notes,
        });
      }
      AppLogger.info('CELLAR', 'Moved $quantityToMove bottle(s) of "${bottle.wine?.name ?? bottle.wineId}" from $sourceCellarId to $targetCellarId');
    } catch (e) {
      AppLogger.warning('CELLAR', 'moveBottleToCellar offline fallback: $e');
      await _offlineStorage?.enqueueAction(OfflineAction(
        type: OfflineActionType.moveBottle,
        cellarId: sourceCellarId,
        data: {
          'action': 'move',
          'bottle_id': bottleId,
          'source_cellar_id': sourceCellarId,
          'target_cellar_id': targetCellarId,
          'quantity_to_move': quantityToMove,
        },
      ));
    }
  }

  /// Check out / consume multiple bottles
  Future<void> consumeBottles({
    required String bottleId,
    String? cellarId,
    int quantity = 1,
    int rating = 5,
    String? notes,
    String? foodPaired,
  }) async {
    for (int i = 0; i < quantity; i++) {
      await consumeBottle(
        bottleId,
        cellarId: cellarId,
        rating: rating,
        notes: notes,
        foodPaired: foodPaired,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Resolve Missing Vintage
  // ---------------------------------------------------------------------------

  Future<void> resolveMissingVintage({
    required String bottleId,
    required String wineId,
    required int vintage,
  }) async {
    try {
      await _client.from('wines').update({
        'vintage': vintage,
      }).eq('id', wineId);
      await _offlineStorage?.removePendingResolutionWine(bottleId);
    } catch (e) {
      debugPrint('Failed to resolve missing vintage: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Cellar Furniture (Mode Shelves)
  // ---------------------------------------------------------------------------

  /// Les meubles gardés sur le téléphone ; `null` si cette cave n'y a jamais été lue.
  List<CellarFurniture>? copieDesMeubles(String cellarId) =>
      _copieDeCeCompte ? _offlineStorage?.getCachedFurniture(cellarId) : null;

  Future<List<CellarFurniture>> getCellarFurniture(String cellarId) async {
    try {
      return await meublesDuServeur(cellarId);
    } catch (e) {
      AppLogger.warning('CELLAR', 'getCellarFurniture error: $e');
      return _offlineStorage?.getCachedFurniture(cellarId) ?? [];
    }
  }

  /// Les meubles lus au serveur, et gardés : hors ligne, les étagères disparaissaient (22/12).
  Future<List<CellarFurniture>> meublesDuServeur(String cellarId) async {
    final res = await _client
        .from('cellar_furniture')
        .select()
        .eq('cellar_id', cellarId)
        .order('created_at', ascending: true)
        .timeout(const Duration(seconds: 12));
    final meubles = (res as List).map((row) => CellarFurniture.fromJson(row)).toList();
    await _offlineStorage?.saveCachedFurniture(cellarId, meubles);
    return meubles;
  }

  Future<CellarFurniture> createFurniture({
    required String cellarId,
    required String name,
    String shapeType = 'rectangle',
    required int columns,
    required int rows,
    List<List<bool>>? slotsMatrix,
  }) async {
    final matrix = slotsMatrix ?? CellarFurniture.generateMatrix(shapeType: shapeType, columns: columns, rows: rows);
    final row = {
      'cellar_id': cellarId,
      'name': name.trim().isEmpty ? 'Meuble de rangement' : name.trim(),
      'shape_type': shapeType,
      'columns': columns,
      'rows': rows,
      'slots_matrix': matrix,
      'updated_at': DateTime.now().toIso8601String(),
    };
    final res = await _client.from('cellar_furniture').insert(row).select().single();
    return CellarFurniture.fromJson(res);
  }

  Future<void> updateFurniture(CellarFurniture furniture) async {
    try {
      await _client.from('cellar_furniture').update({
        'name': furniture.name,
        'shape_type': furniture.shapeType,
        'columns': furniture.columns,
        'rows': furniture.rows,
        'slots_matrix': furniture.slotsMatrix,
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', furniture.id);
    } catch (e) {
      AppLogger.error('CELLAR', 'updateFurniture error', e);
      rethrow;
    }
  }

  Future<void> deleteFurniture(String furnitureId) async {
    try {
      await _client.from('cellar_furniture').delete().eq('id', furnitureId);
    } catch (e) {
      AppLogger.error('CELLAR', 'deleteFurniture error', e);
      rethrow;
    }
  }

  /// Assigns a bottle to one or more slots in a furniture unit.
  /// Handles collision detection and swap:
  /// - If the target slot is already occupied by [existingOccupantBottleId] and [allowSwap] is true,
  ///   the existing bottle is moved to the target bottle's previous location (or updated slots).
  /// - [displacedBottles] allows updating multiple displaced bottles atomically when placing a
  ///   multi-bottle lot across several rack slots.
  Future<void> assignBottleToSlot({
    required String bottleId,
    required String? furnitureId,
    required String? slot,
    String? previousFurnitureId,
    String? previousSlot,
    String? existingOccupantBottleId,
    bool allowSwap = false,
    Map<String, ({String? furnitureId, String? slot})>? displacedBottles,
  }) async {
    try {
      if (existingOccupantBottleId != null && allowSwap) {
        // Swap existing occupant to previous bottle location
        await _client.from('bottles').update({
          'furniture_id': previousFurnitureId,
          'furniture_slot': previousSlot,
        }).eq('id', existingOccupantBottleId);

        await _offlineStorage?.applyOfflineUpdateBottle(existingOccupantBottleId, {
          'furniture_id': previousFurnitureId,
          'furniture_slot': previousSlot,
        });
      }

      if (displacedBottles != null) {
        for (final entry in displacedBottles.entries) {
          await _client.from('bottles').update({
            'furniture_id': entry.value.furnitureId,
            'furniture_slot': entry.value.slot,
          }).eq('id', entry.key);

          await _offlineStorage?.applyOfflineUpdateBottle(entry.key, {
            'furniture_id': entry.value.furnitureId,
            'furniture_slot': entry.value.slot,
          });
        }
      }

      // Assign target bottle to new slot(s)
      await _client.from('bottles').update({
        'furniture_id': furnitureId,
        'furniture_slot': slot,
      }).eq('id', bottleId);

      await _offlineStorage?.applyOfflineUpdateBottle(bottleId, {
        'furniture_id': furnitureId,
        'furniture_slot': slot,
      });

      AppLogger.info('CELLAR', 'Assigned bottle $bottleId to $furnitureId slot $slot (swap: $allowSwap)');
    } catch (e) {
      AppLogger.error('CELLAR', 'assignBottleToSlot error', e);
      rethrow;
    }
  }
}

/// La cave choisie attend d'exister au serveur : la bouteille l'attend avec elle.
class _CaveEnAttente implements Exception {
  const _CaveEnAttente();
}
