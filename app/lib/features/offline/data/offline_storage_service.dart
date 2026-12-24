import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/offline_action.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/cellar.dart';
import '../../cellar/domain/cellar_furniture.dart';
import '../../../shared/services/nettoyage_de_session.dart';

class OfflineStorageService {
  static const String _kSyncQueueKey = 'chatmelier_offline_sync_queue';
  static const String _kCellarsCacheKey = 'chatmelier_cached_cellars';
  static const String _kBottlesPrefix = 'chatmelier_cached_bottles_';
  static const String _kPendingResolutionWinesKey = 'chatmelier_pending_resolution_wines';
  static const String _kLastSelectedCellarIdKey = 'chatmelier_last_selected_cellar_id';
  static const String _kTastingsCacheKey = 'chatmelier_cached_tastings';
  static const String _kRolesCacheKey = 'chatmelier_cached_roles';
  static const String _kFurniturePrefix = 'chatmelier_cached_furniture_';

  final SharedPreferences _prefs;

  OfflineStorageService(this._prefs);

  /// Le compte à qui sont les copies de ce téléphone.
  String? get compteDesCopies => _prefs.getString(NettoyageDeSession.cleCompte);

  // ---------------------------------------------------------------------------
  // Active Cellar Persistence
  // ---------------------------------------------------------------------------

  String? getLastSelectedCellarId() {
    return _prefs.getString(_kLastSelectedCellarIdKey);
  }

  Future<void> saveLastSelectedCellarId(String? cellarId) async {
    if (cellarId == null) {
      await _prefs.remove(_kLastSelectedCellarIdKey);
    } else {
      await _prefs.setString(_kLastSelectedCellarIdKey, cellarId);
    }
  }

  // ---------------------------------------------------------------------------
  // Sync Queue Management
  // ---------------------------------------------------------------------------

  List<OfflineAction> getQueue() {
    final raw = _prefs.getString(_kSyncQueueKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return [
        for (final e in list)
          // Un geste que cette version ne connaît pas n'est pas un ajout de bouteille.
          if (OfflineActionType.values.any((t) => t.name == (e as Map)['type']))
            OfflineAction.fromJson(Map<String, dynamic>.from(e)),
      ];
    } catch (_) {
      return [];
    }
  }

  /// Le compte connecté, pour signer chaque geste mis en file (réglé par `main.dart`).
  static String? Function() compteConnecte = () => null;

  Future<void> enqueueAction(OfflineAction action) async {
    final queue = getQueue();
    queue.add(action.userId == null ? action.copyWith(userId: compteConnecte()) : action);
    await _saveQueue(queue);
  }

  Future<void> queueAction(OfflineAction action) => enqueueAction(action);

  Future<void> removeAction(String actionId) async {
    final queue = getQueue();
    queue.removeWhere((a) => a.id == actionId);
    await _saveQueue(queue);
  }

  Future<void> updateAction(OfflineAction updated) async {
    final queue = getQueue();
    final index = queue.indexWhere((a) => a.id == updated.id);
    if (index != -1) {
      queue[index] = updated;
      await _saveQueue(queue);
    }
  }

  Future<void> clearCompletedActions() async {
    final queue = getQueue();
    queue.removeWhere((a) => a.status == OfflineActionStatus.completed);
    await _saveQueue(queue);
  }

  Future<void> clearFailedActions() async {
    final queue = getQueue();
    queue.removeWhere((a) => a.status == OfflineActionStatus.failed);
    await _saveQueue(queue);
  }

  Future<void> retryFailedActions() async {
    final queue = getQueue();
    for (int i = 0; i < queue.length; i++) {
      if (queue[i].status == OfflineActionStatus.failed) {
        queue[i] = queue[i].copyWith(
          status: OfflineActionStatus.pending,
          clearErrorMessage: true,
          retryCount: 0,
          sansDelai: true,
        );
      }
    }
    await _saveQueue(queue);
  }

  int get pendingActionCount => getQueue().length;

  /// L'action telle qu'elle est maintenant dans la file : un autre geste a pu la compléter
  /// (la note d'une dégustation) ou la corriger (une cave recréée) depuis qu'on l'a lue.
  OfflineAction? actionEnFile(String id) {
    for (final a in getQueue()) {
      if (a.id == id) return a;
    }
    return null;
  }

  Future<void> saveQueue(List<OfflineAction> queue) => _saveQueue(queue);

  Future<void> _saveQueue(List<OfflineAction> queue) async {
    final raw = jsonEncode(queue.map((a) => a.toJson()).toList());
    await _prefs.setString(_kSyncQueueKey, raw);
  }

  // ---------------------------------------------------------------------------
  // Cellars Cache
  // ---------------------------------------------------------------------------

  List<Cellar> getCachedCellars() {
    final raw = _prefs.getString(_kCellarsCacheKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => Cellar.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedCellars(List<Cellar> cellars) async {
    final raw = jsonEncode(
      cellars.map((c) => {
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
      }).toList(),
    );
    await _ecrireSiChange(_kCellarsCacheKey, raw);
  }

  /// Le rôle dans chaque cave : sans lui, une cave partagée en lecture s'ouvrait en « admin ».
  Map<String, String> getCachedRoles() {
    try {
      final lu = jsonDecode(_prefs.getString(_kRolesCacheKey) ?? '{}') as Map;
      return {for (final e in lu.entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return const {};
    }
  }

  Future<void> saveCachedRoles(Map<String, String> roles) => _ecrireSiChange(_kRolesCacheKey, jsonEncode(roles));

  /// Les meubles d'une cave ; `null` si elle n'a jamais été lue ici.
  List<CellarFurniture>? getCachedFurniture(String cellarId) {
    final raw = _prefs.getString('$_kFurniturePrefix$cellarId');
    if (raw == null) return null;
    try {
      return [for (final m in jsonDecode(raw) as List) CellarFurniture.fromJson(Map<String, dynamic>.from(m as Map))];
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedFurniture(String cellarId, List<CellarFurniture> meubles) =>
      _ecrireSiChange('$_kFurniturePrefix$cellarId', jsonEncode([for (final m in meubles) m.toJson()]));

  /// N'écrit que ce qui a changé (V2.5 · E7). Sur Android, chaque écriture réécrit tout le
  /// fichier des préférences (450 Ko le 17/10 : la cave seule en pèse 170) ; la cave, son
  /// journal et ses caves se réenregistraient à chaque rechargement, identiques.
  Future<void> _ecrireSiChange(String cle, String valeur) async {
    if (_prefs.getString(cle) == valeur) return;
    await _prefs.setString(cle, valeur);
  }

  // ---------------------------------------------------------------------------
  // Bottles Cache per Cellar
  // ---------------------------------------------------------------------------

  /// Vrai si cette cave a déjà été lue sur ce téléphone, même vide.
  bool aDesBouteillesGardees(String cellarId) => _prefs.containsKey('$_kBottlesPrefix$cellarId');

  List<Bottle> getCachedBottles(String cellarId) {
    final raw = _prefs.getString('$_kBottlesPrefix$cellarId');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => Bottle.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedBottles(String cellarId, List<Bottle> bottles) async {
    final raw = jsonEncode(bottles.map((b) => b.toJson()).toList());
    await _ecrireSiChange('$_kBottlesPrefix$cellarId', raw);
  }

  /// Apply offline modification directly to cached bottles
  Future<void> applyOfflineConsume(String cellarId, String bottleId) async {
    final bottles = getCachedBottles(cellarId);
    final index = bottles.indexWhere((b) => b.id == bottleId);
    if (index != -1) {
      final current = bottles[index];
      if (current.quantity > 1) {
        final newQty = current.quantity - 1;
        final trimmedSlot = CellarFurniture.trimSlotsForQuantity(current.furnitureSlot, newQty);
        bottles[index] = current.copyWith(
          quantity: newQty,
          furnitureSlot: trimmedSlot,
          effacerEmplacement: trimmedSlot == null,
          effacerOuverture: true,
        );
      } else {
        bottles[index] = current.copyWith(
          status: 'consumed',
          effacerOuverture: true,
        );
      }
      await saveCachedBottles(cellarId, bottles);
    }
  }

  Future<void> applyOfflineAddBottle(String cellarId, Bottle bottle) async {
    final bottles = getCachedBottles(cellarId);
    bottles.insert(0, bottle);
    await saveCachedBottles(cellarId, bottles);
  }

  Future<void> applyOfflineDeleteBottle(String cellarId, String bottleId, {int? quantityToRemove}) async {
    final bottles = getCachedBottles(cellarId);
    final index = bottles.indexWhere((b) => b.id == bottleId);
    if (index != -1) {
      final current = bottles[index];
      if (quantityToRemove != null && quantityToRemove < current.quantity) {
        final newQty = current.quantity - quantityToRemove;
        final trimmedSlot = CellarFurniture.trimSlotsForQuantity(current.furnitureSlot, newQty);
        bottles[index] = current.copyWith(
          quantity: newQty,
          furnitureSlot: trimmedSlot,
          effacerEmplacement: trimmedSlot == null,
        );
      } else {
        bottles.removeAt(index);
      }
      await saveCachedBottles(cellarId, bottles);
    }
  }

  Future<void> applyOfflineUpdateQuantity(String cellarId, String bottleId, int newQuantity) async {
    final bottles = getCachedBottles(cellarId);
    final index = bottles.indexWhere((b) => b.id == bottleId);
    if (index != -1) {
      if (newQuantity <= 0) {
        bottles.removeAt(index);
      } else {
        final current = bottles[index];
        final trimmedSlot = CellarFurniture.trimSlotsForQuantity(current.furnitureSlot, newQuantity);
        bottles[index] = current.copyWith(
          quantity: newQuantity,
          furnitureSlot: trimmedSlot,
          effacerEmplacement: trimmedSlot == null,
        );
      }
      await saveCachedBottles(cellarId, bottles);
    }
  }

  Future<void> applyOfflineUpdateBottle(String bottleId, Map<String, dynamic> updates) async {
    final cellars = getCachedCellars();
    for (final c in cellars) {
      final bottles = getCachedBottles(c.id);
      final index = bottles.indexWhere((b) => b.id == bottleId);
      if (index != -1) {
        final current = bottles[index];
        bottles[index] = current.copyWith(
          quantity: updates.containsKey('quantity')
              ? (updates['quantity'] as num?)?.toInt() ?? current.quantity
              : current.quantity,
          purchasePrice: updates.containsKey('purchase_price')
              ? (updates['purchase_price'] as num?)?.toDouble()
              : current.purchasePrice,
          currency: updates['currency'] is String ? updates['currency'] as String : current.currency,
          purchaseLocation: updates.containsKey('purchase_location') ? updates['purchase_location'] as String? : current.purchaseLocation,
          sourceType: updates.containsKey('source_type') ? updates['source_type'] as String? : current.sourceType,
          sourceDetails: updates.containsKey('source_details') ? updates['source_details'] as String? : current.sourceDetails,
          rack: updates.containsKey('rack') ? updates['rack'] as String? : current.rack,
          shelf: updates.containsKey('shelf') ? updates['shelf'] as String? : current.shelf,
          position: updates.containsKey('position') ? updates['position'] as String? : current.position,
          notes: updates.containsKey('notes') ? updates['notes'] as String? : current.notes,
          fillLevel: updates.containsKey('fill_level')
              ? (updates['fill_level'] as num?)?.toInt() ?? current.fillLevel
              : current.fillLevel,
          furnitureId: updates.containsKey('furniture_id') ? updates['furniture_id'] as String? : current.furnitureId,
          effacerMeuble: updates.containsKey('furniture_id') && updates['furniture_id'] == null,
          furnitureSlot: updates.containsKey('furniture_slot') ? updates['furniture_slot'] as String? : current.furnitureSlot,
          effacerEmplacement: updates.containsKey('furniture_slot') && updates['furniture_slot'] == null,
          effacerOuverture: updates.containsKey('opened_at') && updates['opened_at'] == null,
          openedAt: updates.containsKey('opened_at')
              ? (updates['opened_at'] != null ? DateTime.tryParse(updates['opened_at'].toString()) : null)
              : current.openedAt,
          preservationMode: updates.containsKey('preservation_mode')
              ? updates['preservation_mode']?.toString()
              : current.preservationMode,
        );
        await saveCachedBottles(c.id, bottles);
        break;
      }
    }
  }

  Future<void> applyOfflineMoveBottle({
    required String sourceCellarId,
    required String targetCellarId,
    required String bottleId,
    int quantityToMove = 1,
  }) async {
    final sourceBottles = getCachedBottles(sourceCellarId);
    final index = sourceBottles.indexWhere((b) => b.id == bottleId);
    if (index != -1) {
      final bottle = sourceBottles[index];
      if (quantityToMove >= bottle.quantity) {
        sourceBottles.removeAt(index);
        final movedBottle = bottle.copyWith(cellarId: targetCellarId);
        final targetBottles = getCachedBottles(targetCellarId);
        targetBottles.insert(0, movedBottle);
        await saveCachedBottles(targetCellarId, targetBottles);
      } else {
        sourceBottles[index] = bottle.copyWith(quantity: bottle.quantity - quantityToMove);
        final movedBottle = bottle.copyWith(
          id: '${bottle.id}_moved_${DateTime.now().millisecondsSinceEpoch}',
          cellarId: targetCellarId,
          quantity: quantityToMove,
        );
        final targetBottles = getCachedBottles(targetCellarId);
        targetBottles.insert(0, movedBottle);
        await saveCachedBottles(targetCellarId, targetBottles);
      }
      await saveCachedBottles(sourceCellarId, sourceBottles);
    }
  }

  // ---------------------------------------------------------------------------
  // Pending Vintage / Year Resolutions
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> getPendingResolutionWines() {
    final raw = _prefs.getString(_kPendingResolutionWinesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return List<Map<String, dynamic>>.from(jsonDecode(raw));
    } catch (_) {
      return [];
    }
  }

  Future<void> addPendingResolutionWine(Map<String, dynamic> item) async {
    final list = getPendingResolutionWines();
    list.removeWhere((w) => w['bottle_id'] == item['bottle_id']);
    list.add(item);
    await _prefs.setString(_kPendingResolutionWinesKey, jsonEncode(list));
  }

  Future<void> removePendingResolutionWine(String bottleId) async {
    final list = getPendingResolutionWines();
    list.removeWhere((w) => w['bottle_id'] == bottleId);
    await _prefs.setString(_kPendingResolutionWinesKey, jsonEncode(list));
  }

  // ---------------------------------------------------------------------------
  // Tasting Log Cache
  // ---------------------------------------------------------------------------

  /// Vrai si le journal a déjà été lu sur ce téléphone, même vide.
  bool get aUnJournalGarde => _prefs.containsKey(_kTastingsCacheKey);

  List<Map<String, dynamic>> getCachedTastings() {
    final raw = _prefs.getString(_kTastingsCacheKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedTastings(List<Map<String, dynamic>> tastings) async {
    final raw = jsonEncode(tastings);
    await _ecrireSiChange(_kTastingsCacheKey, raw);
  }

  /// Marque une degustation fabriquee localement, qui n'a pas encore atteint le serveur.
  ///
  /// Sans ce marqueur, la fusion du journal ne peut pas distinguer « jamais synchronisee »
  /// de « supprimee sur le serveur », et conserve donc indefiniment une entree effacee
  /// ailleurs. Verifie sur appareil : une degustation supprimee en base restait affichee.
  /// Les reponses du serveur ne portent jamais cette cle.
  static const String pendingSyncKey = '_pending_sync';

  /// Complète une dégustation du cache (la note arrivée après la ligne) sans la déplacer.
  Future<void> mergeCachedTasting(String id, Map<String, dynamic> complement) async {
    final list = getCachedTastings();
    final i = list.indexWhere((t) => t['id']?.toString() == id);
    if (i == -1) return;
    list[i] = {...list[i], ...complement};
    await saveCachedTastings(list);
  }

  Future<void> addCachedTasting(Map<String, dynamic> tasting) async {
    final list = getCachedTastings();
    final newId = tasting['id']?.toString();
    if (newId != null && newId.isNotEmpty) {
      list.removeWhere((t) => t['id']?.toString() == newId);
    }
    list.insert(0, tasting);
    await saveCachedTastings(list);
  }
}
