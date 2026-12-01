import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../cellar/data/favorite_wines_service.dart';
import '../../cellar/domain/bottle.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart' show mesDegustationsProvider;
import '../../journal/presentation/tasting_entry_detail_screen.dart';
import '../domain/vin_favori.dart';

/// Les favoris de la personne : goûtés et en cave, ensemble.
final vinsFavorisProvider = Provider<List<VinFavori>>((ref) => VinFavori.dresser(
      ref.watch(favoriteWineIdsProvider),
      journal: ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[],
      bouteilles: ref.watch(bouteillesDeMesCavesProvider).valueOrNull ?? const <Bottle>[],
    ));

/// « Mes favoris », dans le profil (Caro, 24/10 : une catégorie Favoris, et plus de poids).
class MesFavorisScreen extends ConsumerStatefulWidget {
  const MesFavorisScreen({super.key});

  static void ouvrir(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MesFavorisScreen()));

  @override
  ConsumerState<MesFavorisScreen> createState() => _MesFavorisScreenState();
}

class _MesFavorisScreenState extends ConsumerState<MesFavorisScreen> {
  static const _rose = Color(0xFFE91E63);

  @override
  void initState() {
    super.initState();
    Usage.trace('favoris');
  }

  void _retirer(VinFavori v) {
    final favoris = ref.read(favoriteWineIdsProvider.notifier);
    for (final c in v.cles) {
      favoris.toggleFavorite(c);
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('{vin} n\'est plus dans vos favoris.', '{vin} is no longer in your favourites.', {'vin': v.titre})),
      action: SnackBarAction(
        label: tr('Annuler', 'Undo'),
        onPressed: () {
          for (final c in v.cles) {
            favoris.toggleFavorite(c);
          }
        },
      ),
      persist: false,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vins = ref.watch(vinsFavorisProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Mes favoris', 'My favourites'))),
      body: vins.isEmpty
          ? EmptyState(
              icon: Icons.favorite_border,
              title: tr('Pas encore de favori', 'No favourites yet'),
              subtitle: tr('Touchez le cœur d\'un vin, dans votre cave ou votre journal : il se range ici, et pèse plus dans votre palais.',
                  'Tap a wine\'s heart, in your cellar or your journal: it shows up here, and weighs more in your palate.'),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: vins.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      tr('Un favori noté pèse une fois et demie dans votre carte des goûts.',
                          'A rated favourite weighs one and a half times in your taste map.'),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  );
                }
                final v = vins[i - 1];
                final detail = [
                  if ((v.producteur ?? '').isNotEmpty) v.producteur!,
                  if ((v.lieu ?? '').isNotEmpty) v.lieu!,
                ].join(' · ');
                final etat = [
                  if (v.note != null) '★ ${v.note! % 1 == 0 ? v.note!.toInt() : v.note!.toStringAsFixed(1)}/10',
                  if (v.enCave > 0) tr('{n} en cave', '{n} in the cellar', {'n': v.enCave}),
                ].join(' · ');
                return Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(v.titre, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text([detail, etat].where((s) => s.isNotEmpty).join('\n')),
                    isThreeLine: detail.isNotEmpty && etat.isNotEmpty,
                    trailing: v.cles.isEmpty
                        ? const Icon(Icons.favorite, color: _rose)
                        : IconButton(
                            icon: const Icon(Icons.favorite, color: _rose),
                            tooltip: tr('Retirer des favoris', 'Remove from favourites'),
                            onPressed: () => _retirer(v),
                          ),
                    onTap: () {
                      final d = v.degustation;
                      if (d != null) {
                        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TastingEntryDetailScreen(entry: d)));
                      } else if (v.bouteilleId != null) {
                        context.push('/cellar/${v.bouteilleId}');
                      }
                    },
                  ),
                );
              },
            ),
    );
  }
}
