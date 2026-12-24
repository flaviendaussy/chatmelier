import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../data/verres_de_la_soiree_store.dart';
import '../domain/menu_wine.dart';
import 'mes_verres_sheet.dart';

/// « Je prends celui-ci », là où l'on vient de se décider : l'aide au choix et le comparatif.
///
/// Le 22/12, une personne a choisi son vin avec « Aide au choix », n'a trouvé aucun moyen de le dire, et a
/// photographié la bouteille. Le vin rejoint « Mes verres », d'où il se note sans rien ressaisir.
class JePrendsCeluiCi extends ConsumerWidget {
  final MenuWine vin;
  final CarteDeLaSoiree carte;

  const JePrendsCeluiCi({super.key, required this.vin, required this.carte});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pris = ref.watch(verresDeLaSoireeProvider(carte)).contient(vin.id);
    final couleur = accentLisible(context, const Color(0xFF8B1E3F));
    final forme = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    void basculer() {
      HapticFeedback.selectionClick();
      if (!pris) Usage.trace('je_prends_celui_ci');
      ref.read(verresDeLaSoireeProvider(carte).notifier).basculer(vin);
    }

    if (!pris) {
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: ValueKey('je-prends-${vin.id}'),
          style: OutlinedButton.styleFrom(
            foregroundColor: couleur,
            side: BorderSide(color: couleur),
            minimumSize: const Size.fromHeight(44),
            shape: forme,
          ),
          onPressed: basculer,
          icon: const Icon(Icons.wine_bar_outlined, size: 18),
          label: Text(tr('Je prends celui-ci', 'I\'ll have this one')),
        ),
      );
    }
    return Row(
      children: [
        TextButton.icon(
          key: ValueKey('je-prends-${vin.id}'),
          style: TextButton.styleFrom(foregroundColor: couleur, minimumSize: const Size(44, 44)),
          onPressed: basculer,
          icon: const Icon(Icons.check_circle, size: 18),
          label: Text(tr('Mon verre', 'My glass')),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            key: ValueKey('le-noter-${vin.id}'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B1E3F),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(44),
              shape: forme,
            ),
            onPressed: () => MesVerresSheet.show(context, carte),
            child: Text(tr('Le déguster et le noter', 'Taste and rate it')),
          ),
        ),
      ],
    );
  }
}
