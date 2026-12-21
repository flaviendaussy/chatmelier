import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/carte_des_gouts.dart';
import '../../domain/palais.dart';
import '../../domain/taste_profile.dart';
import '../../domain/v3/familles_v3.dart';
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
                  (v.position, avisDeLaNote(v.note, a.seuil)),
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

  /// La vue simple (maquette du 02/12, généralisée le 03/12) : une forme lisse par personne, le même dessin
  /// pour tous — ni plages, ni pointillés, ni nuage.
  static RadarChartDataset forme(TasteProfile p, String famille, {required String label, required Color color}) {
    final palais = p.palaisPour(famille);
    return RadarChartDataset(
      label: label,
      color: color,
      customValues: [for (final a in AxesDuPalais.duRadar(famille)) palais.valeur(a)],
    );
  }

  /// Jeu de données issu directement d'un [PalaisDeFamille] calculé par le Palais V3
  /// (utile notamment pour les familles dédiées `bulles` et `doux`).
  static RadarChartDataset depuisPalais(
    PalaisDeFamille palais, {
    required String label,
    required Color color,
    bool avecConfiance = true,
  }) {
    final axes = AxesDuPalais.duRadar(palais.famille);
    return RadarChartDataset(
      label: label,
      color: color,
      customValues: [for (final a in axes) palais.valeur(a)],
      confidences: avecConfiance ? [for (final a in axes) palais.confianceDe(a)] : null,
    );
  }

  /// Ce qu'un vin goûté a laissé, au seuil de la personne : plu (point vert), tiède (anneau
  /// ambre), déplu (croix rouge).
  static AvisDuVin avisDeLaNote(double note, double seuil) {
    if (note >= seuil) return AvisDuVin.aPlu;
    if (note >= seuil - 1.5) return AvisDuVin.tiede;
    return AvisDuVin.aDeplu;
  }

  /// Le palais a-t-il des plages tirées des vins goûtés, pour cette famille ?
  static bool aDesPlages(TasteProfile p, String famille) =>
      AxesDuPalais.duRadar(famille).any((a) => (p.zonesPalais[famille]?[a] ?? const []).isNotEmpty);
}

/// « Vue simple | Détaillée » : la même bascule sur chaque radar de l'app (03/12). Simple par défaut.
class ChoixDeLaVue extends StatelessWidget {
  final bool detaillee;
  final ValueChanged<bool> onChanged;

  const ChoixDeLaVue({super.key, required this.detaillee, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget libelle(String texte) =>
        FittedBox(fit: BoxFit.scaleDown, child: Text(texte, maxLines: 1, softWrap: false));
    return SegmentedButton<bool>(
      key: const ValueKey('choix-de-la-vue'),
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        ButtonSegment(value: false, label: libelle(tr('Vue simple', 'Simple'))),
        ButtonSegment(value: true, label: libelle(tr('Détaillée', 'Detailed'))),
      ],
      selected: {detaillee},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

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
