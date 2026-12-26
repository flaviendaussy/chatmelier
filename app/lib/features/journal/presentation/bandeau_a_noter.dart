import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/langue.dart';
import '../data/degustations_ignorees_store.dart';
import '../domain/tasting_entry.dart';
import 'journal_screen.dart';
import 'tasting_questionnaire_sheet.dart';

/// Noter une dégustation déjà au journal (05/12) : le questionnaire la complète, sans en écrire une seconde.
Future<void> noterLaDegustation(BuildContext context, WidgetRef ref, TastingEntry e) async {
  await TastingQuestionnaireSheet.show(
    context,
    wineName: e.wineName ?? tr('Vin dégusté', 'Tasted wine'),
    vintage: e.vintage,
    producer: e.producer,
    region: e.region,
    wineType: e.wineType,
    wineGrapes: e.cepages.isEmpty ? null : e.cepages,
    wineId: e.wineId,
    tastingLogId: e.id,
    // La bouteille de la cave, s'il y en a une : sa relance s'éteint aussi (le questionnaire ne la décompte pas
    // une seconde fois : la dégustation est déjà au journal).
    bottleId: e.bottleId,
    lieu: e.locationName,
    // Les notes déjà écrites restent.
    notesDeja: e.tastingNotes,
    dejaAuJournal: true,
  );
  ref.invalidate(tastingLogProvider);
  ref.invalidate(mesDegustationsProvider);
}

/// « À noter (N) » en tête du journal : les vins retenus pour plus tard, en carrousel.
class BandeauANoter extends ConsumerWidget {
  final List<TastingEntry> aNoter;
  const BandeauANoter({super.key, required this.aNoter});

  static const _ambre = Color(0xFFE65100);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (aNoter.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    return Column(
      key: const ValueKey('bandeau-a-noter'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Text(tr('À noter ({n})', 'To rate ({n})', {'n': aNoter.length}),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold, color: _ambre)),
        ),
        SizedBox(
          // Un nom sur deux lignes, la date et le bouton, à toute taille de texte (122 px à 1,0, 138 à 1,3).
          height: 68 + MediaQuery.textScalerOf(context).scale(54),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: aNoter.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final e = aNoter[i];
              final photo = (e.photoUrl ?? '').startsWith('http') ? e.photoUrl : null;
              final quand = '${e.consumedAt.day.toString().padLeft(2, '0')}/${e.consumedAt.month.toString().padLeft(2, '0')}';
              return Container(
                width: 260,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _ambre.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _ambre.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 48,
                        height: 78,
                        child: photo != null
                            ? Image.network(photo, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.wine_bar))
                            : Container(color: _ambre.withValues(alpha: 0.12), child: const Icon(Icons.wine_bar, color: _ambre)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  [e.wineName ?? tr('Vin dégusté', 'Tasted wine'), if (e.vintage != null) '${e.vintage}'].join(' '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                ),
                              ),
                              InkWell(
                                key: ValueKey('ignorer-a-noter-${e.id}'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () async {
                                  HapticFeedback.selectionClick();
                                  await ref.read(degustationsIgnoreesANoterProvider.notifier).ignorer(e.id);
                                  if (!context.mounted) return;
                                  final messenger = ScaffoldMessenger.of(context);
                                  messenger.hideCurrentSnackBar();
                                  messenger.showSnackBar(
                                    SnackBar(
                                      persist: false,
                                      content: Text(tr('Retiré de « À noter »', 'Removed from “To rate”')),
                                      action: SnackBarAction(
                                        label: tr('Annuler', 'Undo'),
                                        onPressed: () {
                                          ref.read(degustationsIgnoreesANoterProvider.notifier).retablir(e.id);
                                        },
                                      ),
                                    ),
                                  );
                                },
                                child: Tooltip(
                                  message: tr('Ne pas noter', 'Don\'t rate'),
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                                    child: Icon(Icons.close_rounded, size: 17, color: gris),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            [quand, if ((e.locationName ?? '').isNotEmpty) e.locationName!].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: gris),
                          ),
                          const Spacer(),
                          SizedBox(
                            height: 30,
                            child: FilledButton(
                              key: ValueKey('noter-${e.id}'),
                              style: FilledButton.styleFrom(
                                backgroundColor: _ambre,
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => noterLaDegustation(context, ref, e),
                              child: Text(tr('Noter', 'Rate'), style: const TextStyle(fontSize: 12.5)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
