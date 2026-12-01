import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/carte_des_gouts.dart';
import '../../domain/palais.dart';
import '../../domain/taste_profile.dart';
import 'wine_taste_radar_chart.dart';

/// Le palais d'une famille sur le radar (V2.6 · P2) : cinq axes, et ce qu'on sait de chacun.
///
/// Le radar d'une personne en avait huit, toutes couleurs confondues : il disait « moyen »
/// de qui aime les blancs légers et les rouges puissants.
class RadarDuPalais {
  RadarDuPalais._();

  static List<String> libelles(String famille) => [for (final a in AxesDuPalais.duRadar(famille)) AxesDuPalais.nom(a)];

  /// [avecConfiance] : trait plein là où le palais est observé, pointillés là où il est
  /// deviné. À plusieurs sur un même radar, on s'en passe : il ne se lirait plus. Les
  /// plages qui plaisent suivent la même règle.
  ///
  /// [carte] : la carte des goûts de la famille (son propre palais, tiré du journal). Dès
  /// qu'un vin y est noté, le radar devient un nuage : sombre là où les vins ont moins plu,
  /// doré là où on les adore, pâle là où rien ne le dit ; les vins goûtés s'y placent
  /// (28/10).
  static RadarChartDataset jeu(
    TasteProfile p,
    String famille, {
    required String label,
    required Color color,
    bool isVisible = true,
    bool avecConfiance = true,
    Map<String, AxeDeLaCarte>? carte,
  }) {
    final palais = p.palaisPour(famille);
    final axes = AxesDuPalais.duRadar(famille);
    final plages = [for (final a in axes) palais.zones[a] ?? const <Plage>[]];
    final deLaCarte = [for (final a in axes) carte?[a]];
    final avecVins = deLaCarte.any((a) => a != null && a.vins.isNotEmpty);
    List<DensiteDAxe?>? densites;
    if (avecVins) {
      final presents = [for (final a in deLaCarte) if (a != null) a];
      final nuage = CarteDesGouts.plaisirsDuNuage(presents);
      densites = [
        for (final a in deLaCarte)
          if (a == null)
            null
          else
            DensiteDAxe(
              plaisir: nuage[presents.indexOf(a)],
              presence: a.presence,
              // Du plus ancien au plus récent : les quarante derniers restent des points.
              vins: [
                for (final v in [...a.vins]
                  ..sort((x, y) => (x.quand ?? DateTime(0)).compareTo(y.quand ?? DateTime(0))))
                  (v.position, couleurDeLaNote(v.note, a.seuil)),
              ],
            ),
      ];
    }
    return RadarChartDataset(
      label: label,
      color: color,
      isVisible: isVisible,
      customValues: [for (final a in axes) palais.valeur(a)],
      confidences: avecConfiance ? [for (final a in axes) palais.confianceDe(a)] : null,
      plages: avecConfiance && plages.any((z) => z.isNotEmpty) ? plages : null,
      densites: avecConfiance ? densites : null,
    );
  }

  /// La couleur d'un vin goûté : vert s'il a plu (au seuil de la personne), ambre s'il l'a
  /// laissée tiède, rouge s'il lui a déplu.
  static Color couleurDeLaNote(double note, double seuil) {
    if (note >= seuil) return const Color(0xFF43A047);
    if (note >= seuil - 1.5) return const Color(0xFFFFB300);
    return const Color(0xFFE53935);
  }

  /// Le palais a-t-il des plages tirées des vins goûtés, pour cette famille ?
  static bool aDesPlages(TasteProfile p, String famille) =>
      AxesDuPalais.duRadar(famille).any((a) => (p.zonesPalais[famille]?[a] ?? const []).isNotEmpty);
}

/// Rouges ou blancs : la famille dont on regarde le palais.
class ChoixDeFamille extends StatelessWidget {
  final String famille;
  final ValueChanged<String> onChanged;

  const ChoixDeFamille({super.key, required this.famille, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget libelle(String texte) =>
        FittedBox(fit: BoxFit.scaleDown, child: Text(texte, maxLines: 1, softWrap: false));
    return SegmentedButton<String>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        ButtonSegment(value: FamillesDeVins.rouge, label: libelle(tr('Rouges', 'Reds'))),
        ButtonSegment(value: FamillesDeVins.blanc, label: libelle(FamillesDeVins.nom(FamillesDeVins.blanc))),
      ],
      selected: {famille},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}
