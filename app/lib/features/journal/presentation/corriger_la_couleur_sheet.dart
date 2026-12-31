import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../recherche/domain/recherche_de_vin.dart';

/// « Quelle est sa couleur ? » : la couleur d'un vin bu, corrigée depuis le journal (28/12).
class CorrigerLaCouleurSheet extends StatelessWidget {
  final String vin;

  /// La couleur écrite sur la fiche, comme l'app écrit le type d'un vin.
  final String? actuelle;

  const CorrigerLaCouleurSheet({super.key, required this.vin, this.actuelle});

  /// Le type choisi (`red`, `rosé`, `dessert`…) ; `null` si la personne ferme ou garde la même.
  static Future<String?> demander(BuildContext context, {required String vin, String? actuelle}) => showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => CorrigerLaCouleurSheet(vin: vin, actuelle: actuelle),
      );

  /// Un vin a une couleur à corriger ; un whisky, non.
  static bool concerne(String? type) {
    final c = VinsConnus.couleurDe(type);
    return c == null || _couleurs.contains(c);
  }

  static const _couleurs = ['red', 'white', 'rose', 'sparkling', 'sweet', 'orange', 'fortified'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deja = VinsConnus.couleurDe(actuelle);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Quelle est sa couleur ?', 'What colour is it?'),
                textAlign: TextAlign.center, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(vin, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _couleurs)
                  ChoiceChip(
                    key: ValueKey('corriger-couleur-$c'),
                    avatar: Icon(Icons.wine_bar, size: 18, color: WineTypeBadge.pastille(context, RechercheDeVin.typeDeCouleur(c))),
                    label: Text(RechercheDeVin.libelleDeCouleur(c)),
                    selected: c == deja,
                    showCheckmark: false,
                    onSelected: (_) => Navigator.of(context).pop(c == deja ? null : RechercheDeVin.typeDeCouleur(c)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
