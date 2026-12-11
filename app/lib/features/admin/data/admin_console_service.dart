import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../domain/contexte_de_retour.dart';
import '../domain/admin_console.dart';
import '../domain/capture_de_retour.dart';
import '../domain/console_fondateur.dart';
import 'admin_metrics_service.dart';
import 'admin_personnes_service.dart';
import '../domain/revenus_pub.dart';

/// La console, deuxième version (V2.4 · R9, migration 060) : réglages, retours suivis,
/// économie et erreurs jour par jour, versions installées. Comme le reste de la console :
/// la session de l'administrateur, et des fonctions serveur qui vérifient est_admin().
class AdminConsoleService {
  final SupabaseClient _client;
  AdminConsoleService(this._client);

  Future<ReglagesDeLaConsole> reglages() async =>
      ReglagesDeLaConsole.fromJson(_objet(await _client.rpc('admin_reglages')));

  /// Écrit un réglage d'app_config ; le serveur vérifie sa forme et le journalise.
  Future<void> regler(String cle, Object? valeur) =>
      _client.rpc('admin_regler', params: {'p_cle': cle, 'p_valeur': valeur});

  Future<List<RetourSuivi>> retours(int jours, {bool horsMoi = false}) async =>
      _liste(await _client.rpc('admin_retours', params: parametresDeLaConsole(jours, horsMoi: horsMoi)))
          .map(RetourSuivi.fromJson)
          .toList();

  /// Le contexte d'un retour et les journaux de la même personne juste avant (070).
  Future<ContexteDeRetour?> contexteDuRetour(String id) async {
    final r = await _client.rpc('admin_contexte_du_retour', params: {'p_id': id});
    return r is Map ? ContexteDeRetour.fromJson(Map<String, dynamic>.from(r)) : null;
  }

  /// [note] nulle : la note reste ; vide : elle s'efface.
  Future<void> suivreRetour(String id, StatutDeRetour statut, {String? note}) => _client.rpc(
        'admin_suivre_retour',
        params: {'p_id': id, 'p_statut': statut.code, 'p_note': note},
      );

  Future<DetailEconomique> economie(int jours, {bool inclureTests = false, bool horsMoi = false}) async =>
      DetailEconomique.fromJson(_objet(await _client.rpc('admin_economie_detail',
          params: parametresDeLaConsole(jours, inclureTests: inclureTests, horsMoi: horsMoi))));

  /// Le revenu réel des pubs (migration 065).
  Future<RevenusPub> revenusPub(int jours, {bool inclureTests = false, bool horsMoi = false}) async =>
      RevenusPub.fromJson(_objet(await _client.rpc('admin_revenus_pub',
          params: parametresDeLaConsole(jours, inclureTests: inclureTests, horsMoi: horsMoi))));

  Future<List<JourDErreurs>> erreursParJour(int jours, {bool horsMoi = false}) async =>
      _liste(await _client.rpc('admin_erreurs_par_jour', params: parametresDeLaConsole(jours, horsMoi: horsMoi)))
          .map(JourDErreurs.fromJson)
          .toList();

  /// La période précédente et les dernières 24 h (05/12). Le coût s'y compte comme dans l'économie : les
  /// essais sur émulateur suivent le même interrupteur.
  Future<Tendances> tendances(int jours, {bool horsMoi = false, bool inclureTests = false}) async =>
      Tendances.fromJson(_objet(await _client.rpc('admin_tendances',
          params: parametresDeLaConsole(jours, horsMoi: horsMoi, inclureTests: inclureTests ? true : null))));

  /// L'entonnoir d'activation et les personnes en difficulté (05/12).
  Future<BilanActivation> activation(int jours, {bool horsMoi = false}) async => BilanActivation.fromJson(
      _objet(await _client.rpc('admin_activation', params: parametresDeLaConsole(jours, horsMoi: horsMoi))));

  /// Le cache du catalogue, les sources d'apogée, la recherche et les relais de modèles (05/12).
  Future<SanteCatalogue> santeCatalogue(int jours, {bool inclureTests = false, bool horsMoi = false}) async =>
      SanteCatalogue.fromJson(_objet(await _client.rpc('admin_sante_catalogue',
          params: parametresDeLaConsole(jours, inclureTests: inclureTests, horsMoi: horsMoi))));

  /// Acquitter une erreur, la dire corrigée (en quelle version), ou la rouvrir ([statut] nul).
  Future<void> suivreErreur(String tag, String forme, String? statut,
          {String? versionCorrigee, String? note, String niveau = 'error'}) =>
      _client.rpc('admin_acquitter_erreur', params: {
        'p_tag': tag,
        'p_forme': forme,
        'p_statut': statut ?? 'rouvrir',
        'p_version_corrigee': versionCorrigee,
        'p_note': note,
        // Une erreur et une alerte de même forme se suivent séparément.
        'p_niveau': niveau == 'warning' ? 'warning' : 'error',
      });

  Future<List<Occurrence>> occurrences(String tag, String forme, int jours, {bool horsMoi = false}) async =>
      _liste(await _client.rpc('admin_occurrences',
              params: {'p_tag': tag, 'p_forme': forme, ...parametresDeLaConsole(jours, horsMoi: horsMoi)}))
          .map(Occurrence.fromJson)
          .toList();

  Future<List<VersionInstallee>> versions(int jours) async =>
      _liste(await _client.rpc('admin_versions', params: {'p_jours': jours})).map(VersionInstallee.fromJson).toList();

  /// L'adresse, valable cinq minutes, d'une capture jointe à un retour : la fonction
  /// `sign-feedback-capture` vérifie que l'appelant est administrateur avant de signer.
  /// Une capture d'avant le 22/09 est déjà une adresse : elle s'ouvre telle quelle.
  Future<String?> adresseDeCapture(String chemin) async {
    if (CaptureDeRetour.estUneAdresse(chemin)) return chemin;
    final r = await _client.functions.invoke('sign-feedback-capture', body: {'path': chemin});
    final d = r.data;
    return d is Map ? d['url'] as String? : null;
  }

  static Map<String, dynamic> _objet(dynamic r) => r is Map ? Map<String, dynamic>.from(r) : const {};

  static List<Map<String, dynamic>> _liste(dynamic r) => r is List
      ? [
          for (final e in r)
            if (e is Map) Map<String, dynamic>.from(e)
        ]
      : const [];
}

final adminConsoleServiceProvider = Provider<AdminConsoleService>((ref) {
  return AdminConsoleService(ref.read(supabaseProvider));
});

final adminReglagesProvider = FutureProvider<ReglagesDeLaConsole>((ref) {
  return ref.read(adminConsoleServiceProvider).reglages();
});

/// Les retours se regardent sur trente jours au moins : un retour de la semaine dernière
/// n'est pas résolu parce que la fenêtre a changé.
final adminRetoursProvider = FutureProvider<List<RetourSuivi>>((ref) {
  final jours = ref.watch(adminPeriodeProvider);
  return ref
      .read(adminConsoleServiceProvider)
      .retours(jours < 30 ? 30 : jours, horsMoi: ref.watch(adminExclureAdminsProvider));
});

final adminEconomieDetailProvider = FutureProvider<DetailEconomique>((ref) {
  return ref.read(adminConsoleServiceProvider).economie(
        ref.watch(adminPeriodeProvider),
        inclureTests: ref.watch(adminInclureTestsProvider),
        horsMoi: ref.watch(adminExclureAdminsProvider),
      );
});

final adminRevenusPubProvider = FutureProvider<RevenusPub>((ref) {
  return ref.read(adminConsoleServiceProvider).revenusPub(
        ref.watch(adminPeriodeProvider),
        inclureTests: ref.watch(adminInclureTestsProvider),
        horsMoi: ref.watch(adminExclureAdminsProvider),
      );
});

final adminErreursParJourProvider = FutureProvider<List<JourDErreurs>>((ref) {
  return ref
      .read(adminConsoleServiceProvider)
      .erreursParJour(ref.watch(adminPeriodeProvider), horsMoi: ref.watch(adminExclureAdminsProvider));
});

final adminTendancesProvider = FutureProvider<Tendances>((ref) {
  return ref.read(adminConsoleServiceProvider).tendances(
        ref.watch(adminPeriodeProvider),
        horsMoi: ref.watch(adminExclureAdminsProvider),
        inclureTests: ref.watch(adminInclureTestsProvider),
      );
});

final adminActivationProvider = FutureProvider<BilanActivation>((ref) {
  return ref
      .read(adminConsoleServiceProvider)
      .activation(ref.watch(adminPeriodeProvider), horsMoi: ref.watch(adminExclureAdminsProvider));
});

final adminSanteCatalogueProvider = FutureProvider<SanteCatalogue>((ref) {
  return ref.read(adminConsoleServiceProvider).santeCatalogue(
        ref.watch(adminPeriodeProvider),
        inclureTests: ref.watch(adminInclureTestsProvider),
        horsMoi: ref.watch(adminExclureAdminsProvider),
      );
});

/// Tout relire : le bouton de la barre et le geste « tirer pour actualiser » de la vue d'ensemble.
void actualiserConsole(WidgetRef ref) {
  for (final p in <ProviderOrFamily>[
    adminTableauProvider,
    adminPersonnesProvider,
    adminUsagesProvider,
    adminErreursProvider,
    adminNominatifProvider,
    adminEconomieProvider,
    adminCroissanceProvider,
    adminRetoursProvider,
    adminReglagesProvider,
    adminEconomieDetailProvider,
    adminRevenusPubProvider,
    adminErreursParJourProvider,
    adminVersionsProvider,
    adminTendancesProvider,
    adminActivationProvider,
    adminSanteCatalogueProvider,
    adminOccurrencesProvider,
  ]) {
    ref.invalidate(p);
  }
}

final adminVersionsProvider = FutureProvider<List<VersionInstallee>>((ref) {
  return ref.read(adminConsoleServiceProvider).versions(ref.watch(adminPeriodeProvider));
});

final adminOccurrencesProvider = FutureProvider.family<List<Occurrence>, (String, String)>((ref, cle) {
  return ref
      .read(adminConsoleServiceProvider)
      .occurrences(cle.$1, cle.$2, ref.watch(adminPeriodeProvider), horsMoi: ref.watch(adminExclureAdminsProvider));
});

/// La dépense de l'IA depuis le 1er du mois, tout compris : les essais et les comptes administrateurs
/// coûtent aussi sur la facture de Google (retour du 05/12).
final adminDepenseDuMoisProvider = FutureProvider<DetailEconomique>((ref) {
  final maintenant = DateTime.now();
  return ref.read(adminConsoleServiceProvider).economie(maintenant.day + 1, inclureTests: true, horsMoi: false);
});

/// Le budget mensuel de l'IA que le fondateur se fixe, gardé sur cet appareil (nul tant qu'il n'est pas fixé).
final adminBudgetIaProvider = StateNotifierProvider<BudgetIaMensuel, double?>((ref) => BudgetIaMensuel());

class BudgetIaMensuel extends StateNotifier<double?> {
  BudgetIaMensuel() : super(null) {
    _charger();
  }

  static const cle = 'console_budget_ia_mensuel_eur';

  Future<void> _charger() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getDouble(cle);
    if (mounted) state = v;
  }

  /// Nul ou nul-ou-négatif : le budget est retiré.
  Future<void> fixer(double? euros) async {
    final p = await SharedPreferences.getInstance();
    if (euros == null || euros <= 0) {
      await p.remove(cle);
      state = null;
    } else {
      await p.setDouble(cle, euros);
      state = euros;
    }
  }
}
