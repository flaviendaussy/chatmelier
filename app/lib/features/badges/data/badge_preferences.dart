import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Préférence d'affichage des badges (opt-out complet demandé le 12/12).
///
/// Lorsque l'utilisateur choisit « Ne plus voir les badges » (depuis une récompense ou les
/// réglages du profil), ni la carte sous les courbes de goût ni les fenêtres de déblocage n'apparaissent.
/// L'option reste réversible à tout moment dans Profil → Paramètres.
class BadgePreferences {
  BadgePreferences._();

  static const cleVisibles = 'chatmelier_badges_enabled_v1';

  static Future<bool> sontVisibles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(cleVisibles) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> definirVisibles(bool visibles) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(cleVisibles, visibles);
    } catch (_) {}
  }
}

final badgesVisiblesProvider = StateNotifierProvider<BadgesVisiblesNotifier, bool>((ref) {
  return BadgesVisiblesNotifier();
});

class BadgesVisiblesNotifier extends StateNotifier<bool> {
  BadgesVisiblesNotifier({bool initial = true}) : super(initial) {
    _charger();
  }

  Future<void> _charger() async {
    final visibles = await BadgePreferences.sontVisibles();
    if (mounted) state = visibles;
  }

  Future<void> definir(bool visibles) async {
    state = visibles;
    await BadgePreferences.definirVisibles(visibles);
  }
}
