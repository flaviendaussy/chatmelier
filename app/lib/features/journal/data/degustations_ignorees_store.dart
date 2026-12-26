import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/providers/auth_provider.dart';

/// Persiste localement (par compte) les identifiants de dégustations retirées de la zone
/// « À noter » du journal : le vin reste dans l'historique du journal, mais ne relance plus.
class DegustationsIgnoreesNotifier extends AsyncNotifier<Set<String>> {
  static String _cle(String? userId) => 'degustations_a_noter_ignorees:${userId ?? 'local'}';

  @override
  Future<Set<String>> build() async {
    final userId = ref.watch(monIdentifiantProvider);
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_cle(userId)) ?? const <String>[]).toSet();
  }

  Future<void> ignorer(String tastingId) async {
    final courant = Set<String>.from(state.valueOrNull ?? await future);
    if (!courant.add(tastingId)) return;
    state = AsyncData(Set.unmodifiable(courant));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cle(ref.read(monIdentifiantProvider)), courant.toList());
  }

  Future<void> retablir(String tastingId) async {
    final courant = Set<String>.from(state.valueOrNull ?? await future);
    if (!courant.remove(tastingId)) return;
    state = AsyncData(Set.unmodifiable(courant));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cle(ref.read(monIdentifiantProvider)), courant.toList());
  }
}

final degustationsIgnoreesANoterProvider =
    AsyncNotifierProvider<DegustationsIgnoreesNotifier, Set<String>>(DegustationsIgnoreesNotifier.new);
