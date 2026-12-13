import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Compte les étiquettes scannées par ce compte sur ce téléphone (pour les badges « Œil de Lynx »).
/// Clé isolée par compte dans `NettoyageDeSession.clesDuCompte`.
class CompteurDeScans {
  CompteurDeScans._();

  static const cle = 'chatmelier_scanned_labels_count_v1';

  static Future<int> lire() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(cle) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<int> incrementer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = (prefs.getInt(cle) ?? 0) + 1;
      await prefs.setInt(cle, next);
      return next;
    } catch (_) {
      return 0;
    }
  }
}

final compteurDeScansProvider = StateNotifierProvider<CompteurDeScansNotifier, int>((ref) {
  return CompteurDeScansNotifier();
});

class CompteurDeScansNotifier extends StateNotifier<int> {
  CompteurDeScansNotifier() : super(0) {
    _charger();
  }

  Future<void> _charger() async {
    final val = await CompteurDeScans.lire();
    if (mounted) state = val;
  }

  Future<void> noterUnScan() async {
    final next = await CompteurDeScans.incrementer();
    if (mounted) state = next;
  }
}
