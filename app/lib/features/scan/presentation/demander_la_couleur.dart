import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../domain/scan_result.dart';

/// « Rouge, blanc ou rosé ? », quand l'étiquette ne le dit pas.
///
/// Le 23/12, un Bandol blanc a été lu rosé : rien sur l'étiquette ne donnait la couleur, et le scan
/// devait en choisir une (« quand t'es pas sur, demande »).
class DemanderLaCouleur {
  DemanderLaCouleur._();

  /// La couleur touchée ; `null` si la personne ferme ou ne sait pas.
  static Future<String?> montrer(BuildContext context, ScanResult lu, {bool depuisLaRecherche = false}) =>
      showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr('Rouge, blanc ou rosé ?', 'Red, white or rosé?'),
                    textAlign: TextAlign.center,
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                  depuisLaRecherche
                      // Une appellation qui existe en plusieurs couleurs (24/12).
                      ? tr('Quelle couleur de « {vin} » cherchez-vous ?', 'Which colour of “{vin}” are you after?', {'vin': lu.name})
                      : tr('L\'étiquette de « {vin} » ne dit pas sa couleur.', 'The label of “{vin}” doesn\'t say its colour.',
                          {'vin': [lu.name, if (lu.vintage != null) '${lu.vintage}'].join(' ')}),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (final (cle, nom) in [
                      ('red', tr('Rouge', 'Red')),
                      ('white', tr('Blanc', 'White')),
                      ('rosé', tr('Rosé', 'Rosé')),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: OutlinedButton(
                            key: ValueKey('couleur-$cle'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              foregroundColor: Theme.of(ctx).colorScheme.onSurface,
                              side: BorderSide(color: WineTypeBadge.pastille(ctx, cle), width: 1.5),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () => Navigator.of(ctx).pop(cle),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.wine_bar, size: 30, color: WineTypeBadge.pastille(ctx, cle)),
                                const SizedBox(height: 4),
                                Text(nom, style: const TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.onSurfaceVariant),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(tr('Je ne sais pas', 'I don\'t know')),
                ),
              ],
            ),
          ),
        ),
      );
}
