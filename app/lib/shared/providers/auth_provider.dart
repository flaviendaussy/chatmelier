import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../features/auth/data/auth_repository.dart';
import 'supabase_provider.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(supabaseProvider));
});

final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges;
});

final currentUserProvider = Provider<User?>((ref) {
  final authState = ref.watch(authStateProvider);
  return authState.value?.session?.user ?? ref.watch(supabaseProvider).auth.currentUser;
});

/// L'identifiant de la personne connectée ; nul sans compte (ou sans serveur, dans un essai).
///
/// La cave et le journal le suivent : un autre compte sur ce téléphone, et ils se relisent.
final monIdentifiantProvider = Provider<String?>((ref) {
  try {
    return ref.watch(currentUserProvider)?.id;
  } catch (_) {
    return null;
  }
});

/// Statut administrateur, **décidé par le serveur**.
///
/// Lit `profiles.is_admin`, une colonne que l'utilisateur peut lire mais jamais écrire
/// (triggers `protect_is_admin` — migration 029). Remplace l'ancien test client
/// `kDebugMode || email.contains('flavien')`, qui accordait les privilèges admin à
/// quiconque s'inscrivait avec une adresse contenant « flavien ».
///
/// Ferme par défaut : toute erreur, absence de session ou profil manquant donne `false`.
final isAdminProvider = FutureProvider<bool>((ref) async {
  final userId = ref.watch(monIdentifiantProvider);
  if (userId == null) return false;

  try {
    final row = await ref
        .watch(supabaseProvider)
        .from('profiles')
        .select('is_admin')
        .eq('id', userId)
        .maybeSingle();
    return row?['is_admin'] == true;
  } catch (_) {
    // Colonne absente (migration 029 non appliquée), hors ligne, RLS : on ferme.
    return false;
  }
});

/// Catalogue des fonctionnalités bêta offertes/retirables par utilisateur depuis la console admin.
class FonctionnaliteBeta {
  static const String scanRayon = 'scan_rayon';
  static const String boiteNoireAr = 'boite_noire_ar';

  /// Lu par le serveur seul (`consommer_quota_ia`, migration 20261230210000) : l'app n'a rien à vérifier.
  static const String sansLimite = 'sans_limite';

  static const List<({String code, String titre, String description})> toutes = [
    (
      code: scanRayon,
      titre: 'Scan de rayon (Supermarché & AR)',
      description: 'Accès aux modes Photo rayon, Allée AR en direct et Meuble Virtuel.',
    ),
    (
      code: boiteNoireAr,
      titre: 'Boîte noire AR (bouton REC)',
      description: 'Permet d\'enregistrer images + télémétrie AR pour diagnostiquer un appareil.',
    ),
    (
      code: sansLimite,
      titre: 'Sans limite par jour',
      description: 'Scans et questions à l\'IA sans limite quotidienne, comme l\'administrateur. N\'ouvre pas la console.',
    ),
  ];
}

/// Fonctionnalités bêta accordées à l'utilisateur connecté via la console admin (`acces_fonctionnalites`).
/// Ferme par défaut sur `{}` si hors ligne ou migration non appliquée.
final mesFonctionnalitesBetaProvider = FutureProvider<Set<String>>((ref) async {
  final userId = ref.watch(monIdentifiantProvider);
  if (userId == null) return const <String>{};
  try {
    final rows = await ref
        .watch(supabaseProvider)
        .from('acces_fonctionnalites')
        .select('fonctionnalite')
        .eq('user_id', userId);
    return {
      for (final r in rows)
        if (r['fonctionnalite'] is String && (r['fonctionnalite'] as String).isNotEmpty)
          r['fonctionnalite'] as String,
    };
  } catch (_) {
    return const <String>{};
  }
});

/// Vrai si l'utilisateur est administrateur OU dispose de la fonctionnalité [code] accordée par un admin.
final aAccesFonctionnaliteProvider = FutureProvider.family<bool, String>((ref, code) async {
  final admin = await ref.watch(isAdminProvider.future).catchError((_) => false);
  if (admin) return true;
  final beta = await ref.watch(mesFonctionnalitesBetaProvider.future).catchError((_) => const <String>{});
  return beta.contains(code);
});

/// Accès au module Scan de rayon (administrateurs + testeurs autorisés depuis la console).
final accesScanRayonProvider = FutureProvider<bool>((ref) async {
  return ref.watch(aAccesFonctionnaliteProvider(FonctionnaliteBeta.scanRayon).future);
});

/// Accès au bouton d'enregistrement debug « Boîte noire AR » (administrateurs + testeurs choisis).
final accesBoiteNoireArProvider = FutureProvider<bool>((ref) async {
  return ref.watch(aAccesFonctionnaliteProvider(FonctionnaliteBeta.boiteNoireAr).future);
});
