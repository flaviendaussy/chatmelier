import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../domain/admin_croissance.dart';
import '../domain/admin_economie.dart';
import '../domain/admin_personnes.dart';
import 'admin_metrics_service.dart';

/// La console, personne par personne (migration 044).
///
/// Même principe que les agrégats : aucune clé embarquée, la session de l'administrateur
/// et des fonctions serveur qui vérifient `profiles.is_admin`.
class AdminPersonnesService {
  final SupabaseClient _client;
  AdminPersonnesService(this._client);

  Future<bool> nominatif() async => (await _client.rpc('admin_nominatif')) == true;

  Future<List<Personne>> personnes(int jours, {bool horsMoi = false}) async =>
      _liste(await _client.rpc('admin_personnes', params: parametresDeLaConsole(jours, horsMoi: horsMoi)))
          .map(Personne.fromJson)
          .toList();

  Future<List<EvenementDuFil>> fil(String userId, int jours) async => _liste(
          await _client.rpc('admin_fil_personne', params: {'p_user_id': userId, 'p_jours': jours}))
      .map(EvenementDuFil.fromJson)
      .toList();

  Future<List<MessageDeConversation>> conversations(String userId, int jours) async => _liste(
          await _client.rpc('admin_conversations', params: {'p_user_id': userId, 'p_jours': jours}))
      .map(MessageDeConversation.fromJson)
      .toList();

  Future<List<ErreurGroupee>> erreurs(int jours, {bool horsMoi = false}) async =>
      _liste(await _client.rpc('admin_erreurs', params: parametresDeLaConsole(jours, horsMoi: horsMoi)))
          .map(ErreurGroupee.fromJson)
          .toList();

  Future<List<Usage>> usages(int jours, {bool horsMoi = false}) async =>
      _liste(await _client.rpc('admin_usages', params: parametresDeLaConsole(jours, horsMoi: horsMoi)))
          .map(Usage.fromJson)
          .toList();

  /// Coûts IA, revenu pub estimé et ratio (migration 047).
  Future<BilanEconomique> economie(int jours, {bool inclureTests = false, bool horsMoi = false}) async {
    final r = await _client.rpc('admin_economie',
        params: parametresDeLaConsole(jours, inclureTests: inclureTests, horsMoi: horsMoi));
    return BilanEconomique.fromJson(r is Map ? Map<String, dynamic>.from(r) : const {});
  }

  /// Du web à l'app : invités, clics, installations par source, coût IA du web (053).
  Future<BilanCroissance> croissance(int jours) async {
    final r = await _client.rpc('admin_croissance', params: {'p_jours': jours});
    return BilanCroissance.fromJson(r is Map ? Map<String, dynamic>.from(r) : const {});
  }

  /// Fonctionnalités bêta actuellement offertes à [userId].
  Future<Set<String>> fonctionnalitesDe(String userId) async {
    final r = await _client.rpc('admin_fonctionnalites_personne', params: {'p_user_id': userId});
    if (r is List) {
      return {for (final x in r) if (x is String && x.isNotEmpty) x};
    }
    return const <String>{};
  }

  /// Offre ou retire la fonctionnalité [code] à [userId] et renvoie l'ensemble mis à jour.
  Future<Set<String>> definirFonctionnalite(String userId, String code, {required bool actif}) async {
    final r = await _client.rpc('admin_definir_fonctionnalite', params: {
      'p_user_id': userId,
      'p_fonctionnalite': code,
      'p_actif': actif,
    });
    if (r is List) {
      return {for (final x in r) if (x is String && x.isNotEmpty) x};
    }
    return const <String>{};
  }

  static List<Map<String, dynamic>> _liste(dynamic r) => r is List
      ? [for (final e in r) if (e is Map) Map<String, dynamic>.from(e)]
      : const [];
}

final adminPersonnesServiceProvider = Provider<AdminPersonnesService>((ref) {
  return AdminPersonnesService(ref.read(supabaseProvider));
});

final adminNominatifProvider = FutureProvider<bool>((ref) {
  return ref.read(adminPersonnesServiceProvider).nominatif();
});

final adminPersonnesProvider = FutureProvider<List<Personne>>((ref) {
  return ref
      .read(adminPersonnesServiceProvider)
      .personnes(ref.watch(adminPeriodeProvider), horsMoi: ref.watch(adminExclureAdminsProvider));
});

final adminErreursProvider = FutureProvider<List<ErreurGroupee>>((ref) {
  return ref
      .read(adminPersonnesServiceProvider)
      .erreurs(ref.watch(adminPeriodeProvider), horsMoi: ref.watch(adminExclureAdminsProvider));
});

final adminUsagesProvider = FutureProvider<List<Usage>>((ref) {
  return ref
      .read(adminPersonnesServiceProvider)
      .usages(ref.watch(adminPeriodeProvider), horsMoi: ref.watch(adminExclureAdminsProvider));
});

final adminFilProvider = FutureProvider.family<List<EvenementDuFil>, String>((ref, userId) {
  return ref.read(adminPersonnesServiceProvider).fil(userId, ref.watch(adminPeriodeProvider));
});

/// Les conversations se regardent sur trois mois au moins : une question de juin éclaire
/// souvent celle de septembre.
final adminConversationsProvider = FutureProvider.family<List<MessageDeConversation>, String>((ref, userId) {
  final jours = ref.watch(adminPeriodeProvider);
  return ref.read(adminPersonnesServiceProvider).conversations(userId, jours < 90 ? 90 : jours);
});

/// La console compte-t-elle les essais sur émulateur (builds profile et debug) ?
final adminInclureTestsProvider = StateProvider<bool>((ref) => false);

final adminEconomieProvider = FutureProvider<BilanEconomique>((ref) {
  return ref.read(adminPersonnesServiceProvider).economie(
        ref.watch(adminPeriodeProvider),
        inclureTests: ref.watch(adminInclureTestsProvider),
        horsMoi: ref.watch(adminExclureAdminsProvider),
      );
});

final adminCroissanceProvider = FutureProvider<BilanCroissance>((ref) {
  return ref.read(adminPersonnesServiceProvider).croissance(ref.watch(adminPeriodeProvider));
});

final adminFonctionnalitesPersonneProvider = FutureProvider.family<Set<String>, String>((ref, userId) {
  return ref.read(adminPersonnesServiceProvider).fonctionnalitesDe(userId);
});
