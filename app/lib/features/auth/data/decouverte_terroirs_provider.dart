import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/providers/auth_provider.dart';

/// Persistance locale légère des appellations masquées (« Pas intéressé ») dans « À découvrir ».
class DecouvertesMasqueesNotifier extends StateNotifier<Set<String>> {
  final String _uid;
  static const _prefix = 'chatmelier_decouvertes_masquees_v1_';

  DecouvertesMasqueesNotifier(this._uid) : super(const {}) {
    _charger();
  }

  String get _cle => '$_prefix$_uid';

  Future<void> _charger() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final liste = prefs.getStringList(_cle);
      if (liste != null && mounted) {
        state = liste.toSet();
      }
    } catch (_) {}
  }

  Future<void> masquer(String cleMasquage) async {
    final maj = {...state, cleMasquage};
    state = maj;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_cle, maj.toList());
    } catch (_) {}
  }

  Future<void> reinitialiser() async {
    state = const {};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cle);
    } catch (_) {}
  }
}

final decouvertesMasqueesProvider =
    StateNotifierProvider<DecouvertesMasqueesNotifier, Set<String>>((ref) {
  final uid = ref.watch(monIdentifiantProvider) ?? 'local';
  return DecouvertesMasqueesNotifier(uid);
});
