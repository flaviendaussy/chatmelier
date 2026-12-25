import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/utils/langue.dart';
import '../data/recent_menus_store.dart';
import '../domain/carte_du_lieu.dart';
import '../domain/menu_wine.dart';
import 'carte_du_lieu_vue.dart';

/// Les cartes qu'on rouvre sans les rescanner : les siennes, et celles des autres membres à deux pas.
///
/// Sous les boutons de la photo depuis le 24/12 : sur « Ce soir » elles prenaient deux lignes à elles seules, avant
/// même qu'on ait dit qu'il s'agissait d'une carte.
class CartesDejaLues extends ConsumerWidget {
  const CartesDejaLues({super.key});

  /// « 14 vins · hier · sans rescanner »
  static String detail(ScannedMenu c) => c.wines.length == 1
      ? tr('1 vin · {age} · sans rescanner', '1 wine · {age} · no rescan needed', {'age': CarteDuLieu.age(c.scannedAt)})
      : tr('{wines_length} vins · {age} · sans rescanner', '{wines_length} wines · {age} · no rescan needed',
          {'wines_length': c.wines.length, 'age': CarteDuLieu.age(c.scannedAt)});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentes = (ref.watch(recentMenusProvider).valueOrNull ?? const <ScannedMenu>[]).take(RecentMenusStore.maximum);
    final couleur = Theme.of(context).brightness == Brightness.dark ? Colors.teal.shade200 : Colors.teal.shade700;
    Widget ligne(Key cle, IconData icone, String titre, String sousTitre, VoidCallback onTap) => ListTile(
          key: cle,
          dense: true,
          leading: Icon(icone, color: couleur),
          title: Text(titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          subtitle: Text(sousTitre),
          trailing: const Icon(Icons.chevron_right, size: 18),
          onTap: onTap,
        );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final c in recentes)
            ligne(ValueKey('carte-recente-${c.id}'), Icons.history_rounded, c.restaurantName, detail(c),
                () => context.push('/scan/menu/result', extra: c)),
          ligne(
            const ValueKey('cartes-autour-de-moi'),
            Icons.near_me_outlined,
            tr('Les cartes autour de moi', 'Menus around me'),
            tr('Déjà scannées par d\'autres membres : sans rescanner', 'Already scanned by other members: no rescan needed'),
            () async {
              final choisie = await CartesAutourDeMoiSheet.show(context);
              if (choisie != null && context.mounted) await ouvrirLaCarteDuLieu(context, ref, choisie);
            },
          ),
        ],
      ),
    );
  }
}
