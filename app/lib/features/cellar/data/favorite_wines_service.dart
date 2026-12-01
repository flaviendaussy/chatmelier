import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';

/// Les vins favoris (le cœur), et leur copie au serveur (Caro, 24/10 ; migration 083).
///
/// Ils ne vivaient que sur le téléphone : réinstaller l'app les perdait. Chacun garde les siens ;
/// un geste fait hors ligne attend, et part à la prochaine occasion. Sans la table (083 pas encore
/// collée), tout marche comme avant, sur le téléphone seul.
class FavoriteWinesNotifier extends StateNotifier<Set<String>> {
  static const storageKey = 'chatmelier_favorite_wine_ids';

  /// Les gestes pas encore partis : identifiant → favori ou non.
  static const cleEnAttente = 'chatmelier_favoris_en_attente';

  /// Le compte dont les favoris du téléphone ont déjà été versés au serveur.
  static const cleVerses = 'chatmelier_favoris_verses';

  final SupabaseClient? client;
  final String? moi;

  FavoriteWinesNotifier({this.client, this.moi}) : super({}) {
    pret = _charger();
  }

  /// La première lecture (téléphone, puis serveur).
  late final Future<void> pret;

  Future<void> _charger() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state = (prefs.getStringList(storageKey) ?? const []).toSet();
    } catch (e) {
      AppLogger.debug('CELLAR', 'Repli : $e');
    }
    await synchroniser();
  }

  Map<String, bool> _enAttente(SharedPreferences prefs) {
    try {
      final brut = jsonDecode(prefs.getString(cleEnAttente) ?? '{}');
      return brut is Map ? {for (final e in brut.entries) '${e.key}': e.value == true} : {};
    } catch (_) {
      return {};
    }
  }

  static bool _tableAbsente(Object e) {
    final t = e.toString();
    return t.contains('PGRST205') || t.contains('42P01') || (t.contains('vins_favoris') && t.contains('Could not find'));
  }

  /// Envoie ce qui attend, puis reprend ce que le serveur garde.
  Future<void> synchroniser() async {
    final c = client;
    final m = moi;
    if (c == null || m == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final attente = _enAttente(prefs);
      // La première fois pour ce compte : les cœurs déjà sur le téléphone y montent.
      if (prefs.getString(cleVerses) == null) {
        for (final id in state) {
          attente.putIfAbsent(id, () => true);
        }
      }
      final ajouts = [for (final e in attente.entries) if (e.value) e.key];
      final retraits = [for (final e in attente.entries) if (!e.value) e.key];
      if (ajouts.isNotEmpty) {
        await c.from('vins_favoris').upsert([for (final id in ajouts) {'user_id': m, 'cle': id}], onConflict: 'user_id,cle');
      }
      if (retraits.isNotEmpty) await c.from('vins_favoris').delete().eq('user_id', m).inFilter('cle', retraits);
      final lus = await c.from('vins_favoris').select('cle').eq('user_id', m);
      // Un cœur touché pendant l'échange compte encore.
      final depuis = _enAttente(prefs)..removeWhere((id, v) => attente[id] == v);
      final tous = {for (final l in lus) '${l['cle']}'};
      for (final e in depuis.entries) {
        e.value ? tous.add(e.key) : tous.remove(e.key);
      }
      await prefs.setString(cleEnAttente, jsonEncode(depuis));
      await prefs.setString(cleVerses, m);
      await prefs.setStringList(storageKey, tous.toList());
      if (mounted) state = tous;
    } catch (e) {
      if (!_tableAbsente(e)) AppLogger.info('FAVORIS', 'Favoris non synchronisés : $e');
    }
  }

  Future<void> toggleFavorite(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return;

    final next = Set<String>.from(state);
    final favori = !next.remove(cleanId);
    if (favori) next.add(cleanId);
    state = next;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(storageKey, next.toList());
      if (moi != null) {
        await prefs.setString(cleEnAttente, jsonEncode({..._enAttente(prefs), cleanId: favori}));
        unawaited(synchroniser());
      }
    } catch (e) {
      AppLogger.debug('CELLAR', 'Repli : $e');
    }
  }

  bool isFavorite(String id) => state.contains(id.trim());
}

final favoriteWineIdsProvider =
    StateNotifierProvider<FavoriteWinesNotifier, Set<String>>((ref) {
  SupabaseClient? client;
  String? moi;
  try {
    client = ref.watch(supabaseProvider);
    // Un invité du QR n'a pas de favoris à garder.
    final compte = ref.watch(currentUserProvider.select((u) => (u == null || u.isAnonymous) ? null : u.id));
    moi = compte;
  } catch (_) {
    // Sans serveur (essais, page de présentation) : sur le téléphone seul.
  }
  return FavoriteWinesNotifier(client: client, moi: moi);
});

/// ❤️ Heart toggle button widget for marking wines as favorites
class FavoriteHeartButton extends ConsumerWidget {
  final String wineOrBottleId;
  final double size;
  final Color? activeColor;
  final Color? inactiveColor;
  final VoidCallback? onToggled;

  const FavoriteHeartButton({
    super.key,
    required this.wineOrBottleId,
    this.size = 22,
    this.activeColor = const Color(0xFFE91E63),
    this.inactiveColor,
    this.onToggled,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFav = ref.watch(favoriteWineIdsProvider).contains(wineOrBottleId.trim());

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          ref.read(favoriteWineIdsProvider.notifier).toggleFavorite(wineOrBottleId);
          onToggled?.call();
        },
        child: Padding(
          padding: const EdgeInsets.all(6.0),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
            child: Icon(
              isFav ? Icons.favorite : Icons.favorite_border,
              key: ValueKey<bool>(isFav),
              size: size,
              color: isFav ? (activeColor ?? const Color(0xFFE91E63)) : (inactiveColor ?? Colors.white.withValues(alpha: 0.8)),
            ),
          ),
        ),
      ),
    );
  }
}
