import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Gestion du thème léger saisonnier de Noël (15 décembre → 6 janvier) :
/// logo chameau Père Noël (bonnet + barbe), icône festive et flocons dorés discrets.
class SaisonFestive {
  SaisonFestive._();

  static const String _prefKey = 'chatmelier_theme_saisonnier_actif';

  /// Surcharge optionnelle pour les tests (nulle en production).
  static DateTime? horlogeTest;

  /// Vrai pendant la période des fêtes de Noël (du 15 décembre au 6 janvier inclus).
  static bool estPeriodeNoel([DateTime? date]) {
    final d = date ?? horlogeTest ?? DateTime.now();
    if (d.month == 12 && d.day >= 15) return true;
    if (d.month == 1 && d.day <= 6) return true;
    return false;
  }

  /// Chemin du logo transparent Chatmelier selon la saison active.
  static String logoTransparent({required bool noel, int taille = 128}) {
    if (!noel) {
      return switch (taille) {
        <= 64 => 'assets/images/logo_transparent_64.png',
        <= 128 => 'assets/images/logo_transparent_128.png',
        <= 256 => 'assets/images/logo_transparent_256.png',
        _ => 'assets/images/logo_transparent.png',
      };
    }
    return switch (taille) {
      <= 64 => 'assets/images/logo_noel_64.png',
      <= 128 => 'assets/images/logo_noel_128.png',
      _ => 'assets/images/logo_noel_transparent.png',
    };
  }

  /// Chemin de l'icône carrée Chatmelier (navigation desktop/tablette, splash, à-propos).
  static String iconeApp({required bool noel}) =>
      noel ? 'assets/icons/app_icon_noel_512.png' : 'assets/icons/app_icon_512.png';

  static Future<bool> lirePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> ecrirePreference(bool actif) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, actif);
    } catch (_) {}
  }
}

class SaisonFestiveNotifier extends StateNotifier<bool> {
  SaisonFestiveNotifier() : super(true) {
    _charger();
  }

  Future<void> _charger() async {
    final val = await SaisonFestive.lirePreference();
    if (mounted) state = val;
  }

  Future<void> definir(bool actif) async {
    state = actif;
    await SaisonFestive.ecrirePreference(actif);
  }
}

/// Préférence utilisateur (activée par défaut : habillage léger de Noël en décembre).
final saisonFestivePreferenceProvider = StateNotifierProvider<SaisonFestiveNotifier, bool>(
  (_) => SaisonFestiveNotifier(),
);

/// Vrai lorsque le thème léger Noël doit effectivement s'afficher (période + préférence).
final estNoelActifProvider = Provider<bool>((ref) {
  final pref = ref.watch(saisonFestivePreferenceProvider);
  return pref && SaisonFestive.estPeriodeNoel();
});
