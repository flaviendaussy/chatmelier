import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../domain/admin_metrics.dart';

/// Les chiffres d'usage, lus par l'administrateur.
///
/// **Aucune clé n'est embarquée.** L'app envoie la session de la personne ; les fonctions
/// SQL vérifient `profiles.is_admin` et décident. C'est la différence exacte avec la
/// console précédente, qui portait un jeton `service_role` en clair dans une page
/// publique : ici, une console volée ne donne rien de plus qu'un compte volé.
class AdminMetricsService {
  final SupabaseClient _client;
  AdminMetricsService(this._client);

  Future<TableauDeBord> tableauDeBord(int jours, {bool horsMoi = false}) async {
    // Trois appels plutôt qu'un : chacun agrège des tables différentes, et les faire
    // ensemble obligerait à une requête que personne ne saurait relire dans six mois.
    final p = parametresDeLaConsole(jours, horsMoi: horsMoi);
    final res = await Future.wait([
      _rpcAvecReessai('admin_resume', p),
      _rpcAvecReessai('admin_metriques_quotidiennes', p),
      _rpcAvecReessai('admin_repartitions', p),
    ]);

    final resume = _premiere(res[0]);
    return TableauDeBord(
      resume: resume == null ? ResumeDUsage.vide : ResumeDUsage.fromJson(resume),
      jours: _liste(res[1]).map(JourDUsage.fromJson).toList(),
      parts: _liste(res[2]).map(Part.fromJson).toList(),
    );
  }

  /// Un timeout Postgres (`57014`) arrive parfois à froid sur la première ouverture : une seconde
  /// tentative bénéficie aussitôt du cache chaud. Toute autre erreur remonte telle quelle.
  Future<dynamic> _rpcAvecReessai(String fn, Map<String, dynamic> params) async {
    try {
      return await _client.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      if (e.code != '57014') rethrow;
      AppLogger.info('ADMIN', '$fn a expiré (57014), nouvelle tentative');
      return await _client.rpc(fn, params: params);
    }
  }

  static List<Map<String, dynamic>> _liste(dynamic r) => r is List
      ? [for (final e in r) if (e is Map) Map<String, dynamic>.from(e)]
      : const [];

  static Map<String, dynamic>? _premiere(dynamic r) {
    final l = _liste(r);
    if (l.isNotEmpty) return l.first;
    return r is Map ? Map<String, dynamic>.from(r) : null;
  }
}

final adminMetricsServiceProvider = Provider<AdminMetricsService>((ref) {
  return AdminMetricsService(ref.read(supabaseProvider));
});

/// La période regardée, en jours.
final adminPeriodeProvider = StateProvider<int>((ref) => 30);

/// « Hors moi » (05/12) : les chiffres sans les comptes administrateurs — mes essais ne gonflent plus rien.
final adminExclureAdminsProvider = StateProvider<bool>((ref) => false);

/// Les paramètres communs des fonctions de la console. `p_exclure_admins` ne part que s'il est vrai : une app
/// à jour reste lisible par un serveur d'avant la migration du 05/12, tant que le filtre n'est pas demandé.
Map<String, dynamic> parametresDeLaConsole(int jours, {bool horsMoi = false, bool? inclureTests}) => {
      'p_jours': jours,
      if (inclureTests != null) 'p_inclure_tests': inclureTests,
      if (horsMoi) 'p_exclure_admins': true,
    };

final adminTableauProvider = FutureProvider<TableauDeBord>((ref) async {
  final jours = ref.watch(adminPeriodeProvider);
  final horsMoi = ref.watch(adminExclureAdminsProvider);
  try {
    return await ref.read(adminMetricsServiceProvider).tableauDeBord(jours, horsMoi: horsMoi);
  } catch (e) {
    // `reserve_admin` est le refus attendu pour un compte ordinaire ; le reste est du
    // réseau. Les deux se disent différemment à l'écran.
    AppLogger.warning('ADMIN', 'Tableau de bord indisponible: $e');
    rethrow;
  }
});
