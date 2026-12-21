import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../domain/v3/bradley_terry.dart';
import '../domain/v3/cold_start_v3.dart';

/// Persistance locale (SharedPreferences) + synchronisation Supabase (`public.tasting_comparisons`)
/// avec file d'attente hors-ligne (ne perd jamais les duels enregistrés hors réseau) et isolation
/// stricte par identifiant utilisateur.
class TastingComparisonsRepository {
  final SupabaseClient? _supabase;
  final String? _userId;

  TastingComparisonsRepository(this._supabase, {String? userId}) : _userId = userId;

  static const cleCachePrefix = 'chatmelier_tasting_comparisons_v3_';
  static const clePendingPrefix = 'chatmelier_tasting_comparisons_pending_v3_';
  static const cleBoissonsPrefix = 'chatmelier_reperes_boissons_v3_';

  String? get _resolvedUserId => _userId ?? _supabase?.auth.currentUser?.id;
  String get _uid => _resolvedUserId ?? 'local';
  String get _cleCache => '$cleCachePrefix$_uid';
  String get _clePending => '$clePendingPrefix$_uid';
  String get _cleBoissons => '$cleBoissonsPrefix$_uid';

  Future<List<ComparaisonV3>> _lireListe(String cle) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(cle);
      if (brut == null || brut.isEmpty) return const [];
      final decoded = jsonDecode(brut);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map)
            if (ComparaisonV3.fromJson(Map<String, dynamic>.from(item)) case final c?) c,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _ecrireListe(String cle, List<ComparaisonV3> liste) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (liste.isEmpty) {
        await prefs.remove(cle);
      } else {
        await prefs.setString(cle, jsonEncode([for (final c in liste) c.toJson()]));
      }
    } catch (_) {}
  }

  Future<bool> _pousserVersServeur(SupabaseClient client, String userId, List<ComparaisonV3> lot) async {
    if (lot.isEmpty) return true;
    try {
      final rows = [
        for (final c in lot)
          {
            'user_id': userId,
            'famille': c.famille.cleSqlCompat,
            if (c.winnerWineId != null) 'winner_wine_id': c.winnerWineId,
            if (c.loserWineId != null) 'loser_wine_id': c.loserWineId,
            'winner_vector': c.winnerVectorJson,
            'loser_vector': c.loserVector.toJson(),
            'context': c.context,
            'weight': double.parse(c.weight.clamp(0.05, 3.0).toStringAsFixed(2)),
            'created_at': c.createdAt.toUtc().toIso8601String(),
          },
      ];
      await client.from('tasting_comparisons').insert(rows);
      return true;
    } catch (e) {
      AppLogger.warning('PALAIS_V3', 'Sync tasting_comparisons différée (gardée en file locale): $e');
      return false;
    }
  }

  /// Charge les comparaisons de l'utilisateur connecté (rejoue d'abord la file hors-ligne,
  /// puis lit les [limite] comparaisons les plus récentes dans l'ordre chronologique).
  Future<List<ComparaisonV3>> lister({int limite = 200}) async {
    final client = _supabase;
    final userId = _resolvedUserId;
    final pending = await _lireListe(_clePending);
    if (client == null || userId == null) {
      final local = await _lireListe(_cleCache);
      return [...local, ...pending];
    }

    var restantsPending = pending;
    if (pending.isNotEmpty) {
      final ok = await _pousserVersServeur(client, userId, pending);
      if (ok) {
        restantsPending = const [];
        await _ecrireListe(_clePending, const []);
      }
    }

    try {
      // Tri décroissant + limit puis inversion : conserve toujours les duels LES PLUS RÉCENTS.
      final rows = await client
          .from('tasting_comparisons')
          .select('id, famille, winner_wine_id, loser_wine_id, winner_vector, loser_vector, context, weight, created_at')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(limite);

      final distant = <ComparaisonV3>[
        for (final row in rows)
          if (ComparaisonV3.fromJson(Map<String, dynamic>.from(row)) case final c?) c,
      ].reversed.toList();
      final complet = [...distant, ...restantsPending];
      await _ecrireListe(_cleCache, distant);
      return complet;
    } catch (e) {
      AppLogger.warning('PALAIS_V3', 'Lecture tasting_comparisons hors-ligne/repli: $e');
      final local = await _lireListe(_cleCache);
      return [...local, ...restantsPending];
    }
  }

  /// Enregistre une comparaison relative (cache local immédiat + envoi Supabase ou file d'attente).
  Future<void> enregistrer(ComparaisonV3 comparaison) => enregistrerLot([comparaison]);

  /// Enregistre un lot de comparaisons relatives (ex. fin d'une série de duels Bradley-Terry).
  Future<void> enregistrerLot(List<ComparaisonV3> comparaisons) async {
    if (comparaisons.isEmpty) return;

    final client = _supabase;
    final userId = _resolvedUserId;
    if (client != null && userId != null) {
      final ok = await _pousserVersServeur(client, userId, comparaisons);
      if (ok) {
        final actuelles = await _lireListe(_cleCache);
        await _ecrireListe(_cleCache, [...actuelles, ...comparaisons]);
        return;
      }
    }

    // Hors-ligne ou erreur réseau : conserver dans la file pending pour synchro au prochain `lister()`.
    final pending = await _lireListe(_clePending);
    await _ecrireListe(_clePending, [...pending, ...comparaisons]);
  }

  /// Efface toutes les comparaisons (ex. réinitialisation du palais).
  Future<void> effacerTout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cleCache);
      await prefs.remove(_clePending);
      await prefs.remove(_cleBoissons);
    } catch (_) {}

    final client = _supabase;
    final userId = _resolvedUserId;
    if (client == null || userId == null) return;
    try {
      await client.from('tasting_comparisons').delete().eq('user_id', userId);
    } catch (e) {
      AppLogger.warning('PALAIS_V3', 'Effacement tasting_comparisons serveur ignoré: $e');
    }
  }

  /// Lit les 3 repères boissons débutant mémorisés localement.
  Future<ReperesBoissons?> lireReperesBoissons() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(_cleBoissons);
      if (brut == null || brut.isEmpty) return null;
      final decoded = jsonDecode(brut);
      if (decoded is! Map) return null;
      return ReperesBoissons.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  /// Sauvegarde les 3 repères boissons débutant.
  Future<void> enregistrerReperesBoissons(ReperesBoissons? reperes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (reperes == null || !reperes.estRenseigne) {
        await prefs.remove(_cleBoissons);
      } else {
        await prefs.setString(_cleBoissons, jsonEncode(reperes.toJson()));
      }
    } catch (_) {}
  }
}

final tastingComparisonsRepositoryProvider = Provider<TastingComparisonsRepository>((ref) {
  final userId = ref.watch(monIdentifiantProvider);
  SupabaseClient? client;
  try {
    client = ref.watch(supabaseProvider);
  } catch (_) {
    client = null;
  }
  return TastingComparisonsRepository(client, userId: userId);
});
