import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../providers/supabase_provider.dart';
import '../utils/app_logger.dart';

/// Le lien de l'App Store (29/10), en un seul endroit.
///
/// L'app n'y existe qu'une fois publiée : son lien se lit dans `app_config.liens_stores`
/// (`{"app_store": "https://apps.apple.com/app/id…"}`), posé le jour de la sortie, sans
/// nouvelle version. Sans lui, l'iPhone garde son « bientôt ». Le Play Store, lui, porte
/// d'où vient la personne : `Croissance.lienPlayStore`.
class LiensDesStores {
  LiensDesStores._();

  static String? _appStore;
  static bool _lu = false;

  /// Le lien de l'App Store, ou nul tant que l'app n'y est pas. Lu une fois par session.
  static Future<String?> appStore(SupabaseClient client) async {
    if (_lu) return _appStore;
    try {
      final ligne = await client
          .from('app_config')
          .select('valeur')
          .eq('cle', 'liens_stores')
          .maybeSingle()
          .timeout(const Duration(seconds: 6));
      final lien = (ligne?['valeur'] as Map?)?['app_store'];
      _appStore = lien is String && lien.startsWith('https://apps.apple.com/') ? lien : null;
      _lu = true;
    } catch (e) {
      AppLogger.info('CROISSANCE', 'Lien de l\'App Store illisible : $e');
    }
    return _appStore;
  }
}

final lienAppStoreProvider = FutureProvider<String?>((ref) => LiensDesStores.appStore(ref.read(supabaseProvider)));
