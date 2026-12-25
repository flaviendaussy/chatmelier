import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/palais.dart';
import '../../domain/v3/familles_v3.dart';

/// Rouges, blancs — et dynamiquement Rosés / Bulles / Doux dès ≥ 2 dégustations (Palais V4).
class ChoixDeFamille extends StatelessWidget {
  final String famille;
  final ValueChanged<String> onChanged;

  /// Familles V3/V4 supplémentaires débloquées (`rose`, `bulles`, `doux`). Vide : 2 onglets classiques.
  final List<FamilleV3>? famillesV3;

  const ChoixDeFamille({
    super.key,
    required this.famille,
    required this.onChanged,
    this.famillesV3,
  });

  @override
  Widget build(BuildContext context) {
    Widget libelle(String texte) =>
        FittedBox(fit: BoxFit.scaleDown, child: Text(texte, maxLines: 1, softWrap: false));
    final extras = famillesV3
            ?.where((f) => f == FamilleV3.rose || f == FamilleV3.bulles || f == FamilleV3.doux)
            .toList() ??
        const [];
    final aExtras = extras.isNotEmpty;
    final segments = <ButtonSegment<String>>[
      ButtonSegment(value: FamillesDeVins.rouge, label: libelle(tr('Rouges', 'Reds'))),
      ButtonSegment(
        value: FamillesDeVins.blanc,
        label: libelle(aExtras ? FamilleV3.blancSec.nomCourt : FamillesDeVins.nom(FamillesDeVins.blanc)),
      ),
      for (final f in extras) ButtonSegment(value: f.cleSql, label: libelle(f.nomCourt)),
    ];
    final selection = segments.any((s) => s.value == famille) ? famille : FamillesDeVins.rouge;
    return SegmentedButton<String>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: segments,
      selected: {selection},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}
