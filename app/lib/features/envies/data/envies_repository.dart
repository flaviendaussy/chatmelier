import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../domain/envie_vin.dart';
import '../../../shared/utils/usage.dart';

/// Persistance locale + synchronisation Supabase (`public.envies_vins`) avec file d'attente
/// hors-ligne (les ajouts, achats et suppressions faits hors réseau sont rejoués au retour
/// en ligne sans jamais être écrasés) et isolation stricte par utilisateur.
class EnviesRepository {
  final SupabaseClient? _supabase;
  final String? _userId;

  EnviesRepository(this._supabase, {String? userId}) : _userId = userId;

  static const cleCachePrefix = 'chatmelier_envies_vins_v1_';
  static const clePendingPrefix = 'chatmelier_envies_vins_pending_v1_';
  static const _sourcesValides = {
    'resto', 'consulter', 'angle_mort', 'chat', 'manuel', 'decouverte', 'atlas', 'terroir',
  };
  static final _uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

  String? get _resolvedUserId => _userId ?? _supabase?.auth.currentUser?.id;
  String get _uid => _resolvedUserId ?? 'local';
  String get _cleCache => '$cleCachePrefix$_uid';
  String get _clePending => '$clePendingPrefix$_uid';

  static String _tronquer(String? v, int max) {
    final t = (v ?? '').trim();
    return t.length <= max ? t : t.substring(0, max);
  }

  static String? _tronquerOpt(String? v, int max) {
    final t = _tronquer(v, max);
    return t.isEmpty ? null : t;
  }

  Future<List<EnvieVin>> _lireCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(_cleCache);
      if (brut == null || brut.isEmpty) return const [];
      final decoded = jsonDecode(brut);
      if (decoded is! List) return const [];
      return [
        for (final x in decoded)
          if (x is Map) EnvieVin.fromJson(Map<String, dynamic>.from(x)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _ecrireCache(List<EnvieVin> liste) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cleCache, jsonEncode([for (final e in liste) e.toJson()]));
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _lirePending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(_clePending);
      if (brut == null || brut.isEmpty) return const [];
      final decoded = jsonDecode(brut);
      if (decoded is! List) return const [];
      return [for (final x in decoded) if (x is Map) Map<String, dynamic>.from(x)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _ecrirePending(List<Map<String, dynamic>> ops) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (ops.isEmpty) {
        await prefs.remove(_clePending);
      } else {
        await prefs.setString(_clePending, jsonEncode(ops));
      }
    } catch (_) {}
  }

  Future<void> _enfilerOp(Map<String, dynamic> op) async {
    final ops = List<Map<String, dynamic>>.from(await _lirePending());
    ops.add(op);
    await _ecrirePending(ops);
  }

  /// Rejoue les opérations hors-ligne sur Supabase ; renvoie celles qui n'ont pas encore pu passer.
  Future<List<Map<String, dynamic>>> _viderPending(SupabaseClient client, String userId) async {
    final ops = await _lirePending();
    if (ops.isEmpty) return const [];
    final restants = <Map<String, dynamic>>[];
    for (final op in ops) {
      try {
        final type = op['op']?.toString();
        if (type == 'add' && op['envie'] is Map) {
          final e = EnvieVin.fromJson(Map<String, dynamic>.from(op['envie'] as Map));
          await client.from('envies_vins').upsert(e.toJson(userId: userId), onConflict: 'id');
        } else if (type == 'toggle') {
          final id = op['id']?.toString();
          if (id != null && id.isNotEmpty) {
            await client
                .from('envies_vins')
                .update({'achete_le': op['achete_le']})
                .eq('id', id)
                .eq('user_id', userId);
          }
        } else if (type == 'delete') {
          final id = op['id']?.toString();
          if (id != null && id.isNotEmpty) {
            await client.from('envies_vins').delete().eq('id', id).eq('user_id', userId);
          }
        }
      } catch (e) {
        AppLogger.warning('ENVIES', 'Opération en attente non encore synchronisée : $e');
        restants.add(op);
      }
    }
    await _ecrirePending(restants);
    return restants;
  }

  List<EnvieVin> _appliquerPending(List<EnvieVin> base, List<Map<String, dynamic>> ops) {
    var liste = List<EnvieVin>.from(base);
    for (final op in ops) {
      final type = op['op']?.toString();
      if (type == 'add' && op['envie'] is Map) {
        final e = EnvieVin.fromJson(Map<String, dynamic>.from(op['envie'] as Map));
        if (!liste.any((x) => x.id == e.id)) liste.insert(0, e);
      } else if (type == 'toggle') {
        final id = op['id']?.toString();
        final raw = op['achete_le']?.toString();
        final dt = raw != null ? DateTime.tryParse(raw) : null;
        liste = [
          for (final e in liste)
            if (e.id == id) e.copyWith(acheteLe: dt, effacerAchat: dt == null) else e,
        ];
      } else if (type == 'delete') {
        final id = op['id']?.toString();
        liste = [for (final e in liste) if (e.id != id) e];
      }
    }
    return liste;
  }

  Future<List<EnvieVin>> lister() async {
    final client = _supabase;
    final userId = _resolvedUserId;
    if (client == null || userId == null) return _lireCache();

    final restants = await _viderPending(client, userId);

    try {
      final rows = await client
          .from('envies_vins')
          .select('*')
          .eq('user_id', userId)
          .order('created_at', ascending: false);
      final serveur = [for (final r in rows) EnvieVin.fromJson(Map<String, dynamic>.from(r))];
      final fusion = _appliquerPending(serveur, restants);
      await _ecrireCache(fusion);
      return fusion;
    } catch (e) {
      AppLogger.warning('ENVIES', 'Lecture envies_vins repli local : $e');
      return _lireCache();
    }
  }

  Future<EnvieVin> ajouter({
    String? wineId,
    TypeEnvie typeEnvie = TypeEnvie.vin,
    String? terroirId,
    String? domaineId,
    String? pays,
    required String nomLibre,
    String? producteur,
    int? millesime,
    String? couleur,
    String? region,
    String source = 'manuel',
    String? note,
    double? prixCible,
    String devise = 'EUR',
  }) async {
    Usage.trace('envie_ajoutee');
    final id = const Uuid().v4();
    final validWineId = (wineId != null && _uuidRegex.hasMatch(wineId)) ? wineId : null;
    final cleanNom = _tronquer(nomLibre, 200);
    final validMillesime = (typeEnvie == TypeEnvie.vin && millesime != null && millesime >= 1850 && millesime <= 2100)
        ? millesime
        : null;
    final validPrix = (prixCible != null && prixCible >= 0 && prixCible <= 100000) ? prixCible : null;
    final cleanDevise = devise.trim().toUpperCase();
    final validDevise = (cleanDevise.length >= 3 && cleanDevise.length <= 6) ? cleanDevise : 'EUR';
    final validSource = _sourcesValides.contains(source) ? source : 'manuel';

    final envie = EnvieVin(
      id: id,
      wineId: validWineId,
      typeEnvie: typeEnvie,
      terroirId: _tronquerOpt(terroirId, 120),
      domaineId: _tronquerOpt(domaineId, 120),
      pays: _tronquerOpt(pays, 80),
      nomLibre: cleanNom,
      producteur: _tronquerOpt(producteur, 160),
      millesime: validMillesime,
      couleur: _tronquerOpt(couleur, 40),
      region: _tronquerOpt(region, 120),
      source: validSource,
      note: _tronquerOpt(note, 1000),
      prixCible: validPrix,
      devise: validDevise,
      createdAt: DateTime.now(),
    );

    final actuelles = await _lireCache();
    await _ecrireCache([envie, ...actuelles]);

    final client = _supabase;
    final userId = _resolvedUserId;
    if (client != null && userId != null) {
      try {
        await client.from('envies_vins').insert(envie.toJson(userId: userId));
      } catch (e) {
        AppLogger.warning('ENVIES', 'Sync envies_vins différée (mise en file locale) : $e');
        await _enfilerOp({'op': 'add', 'envie': envie.toJson()});
      }
    } else {
      await _enfilerOp({'op': 'add', 'envie': envie.toJson()});
    }
    return envie;
  }

  Future<void> marquerAchete(String id, {bool achete = true}) async {
    final quand = achete ? DateTime.now() : null;
    final actuelles = await _lireCache();
    final maj = [
      for (final e in actuelles)
        if (e.id == id) e.copyWith(acheteLe: quand, effacerAchat: !achete) else e,
    ];
    await _ecrireCache(maj);

    final iso = quand?.toUtc().toIso8601String();
    final client = _supabase;
    final userId = _resolvedUserId;
    if (client != null && userId != null) {
      try {
        await client
            .from('envies_vins')
            .update({'achete_le': iso})
            .eq('id', id)
            .eq('user_id', userId);
      } catch (e) {
        AppLogger.warning('ENVIES', 'Mise à jour achete_le différée (file locale) : $e');
        await _enfilerOp({'op': 'toggle', 'id': id, 'achete_le': iso});
      }
    } else {
      await _enfilerOp({'op': 'toggle', 'id': id, 'achete_le': iso});
    }
  }

  Future<void> supprimer(String id) async {
    final actuelles = await _lireCache();
    await _ecrireCache([for (final e in actuelles) if (e.id != id) e]);

    final client = _supabase;
    final userId = _resolvedUserId;
    if (client != null && userId != null) {
      try {
        await client.from('envies_vins').delete().eq('id', id).eq('user_id', userId);
      } catch (e) {
        AppLogger.warning('ENVIES', 'Suppression envie différée (file locale) : $e');
        await _enfilerOp({'op': 'delete', 'id': id});
      }
    } else {
      await _enfilerOp({'op': 'delete', 'id': id});
    }
  }
}

final enviesRepositoryProvider = Provider<EnviesRepository>((ref) {
  final userId = ref.watch(monIdentifiantProvider);
  SupabaseClient? client;
  try {
    client = ref.watch(supabaseProvider);
  } catch (_) {
    client = null;
  }
  return EnviesRepository(client, userId: userId);
});

final enviesProvider = FutureProvider<List<EnvieVin>>((ref) {
  ref.watch(monIdentifiantProvider);
  return ref.watch(enviesRepositoryProvider).lister();
});
