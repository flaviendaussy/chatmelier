import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../auth/domain/wine_taste_radar.dart';
import 'aging_reference.dart';
import 'wine.dart';
import 'wine_service_advisor.dart';
import '../../../shared/utils/langue.dart';

class AgingSnapshot {
  final int additionalYears;
  final int targetYear;
  final WineTasteRadarMetrics simulatedRadar;
  final String phaseName; // 'Jeunesse fougueuse', 'Maturité montante', 'Pleine Apogée', 'Déclin noble'
  final Color robeColor;
  final String robeDescription;
  final String primaryAromas;
  final String tertiaryAromas;
  final String palateTexture;
  final double peakSatisfactionPercent; // 0 to 100%

  const AgingSnapshot({
    required this.additionalYears,
    required this.targetYear,
    required this.simulatedRadar,
    required this.phaseName,
    required this.robeColor,
    required this.robeDescription,
    required this.primaryAromas,
    required this.tertiaryAromas,
    required this.palateTexture,
    required this.peakSatisfactionPercent,
  });
}

class AgingSimulatorEngine {
  /// Simule l'évolution d'un vin sur un horizon de 0 à 15 ans (refait le 04/12).
  ///
  /// Tout se lit sur la fenêtre que la fiche affiche ([fenetre], sinon `Wine.fenetreEffective`) et sur
  /// l'ÂGE RÉEL du vin à l'année simulée, pas sur les années ajoutées : un Pauillac 1982 regardé
  /// aujourd'hui (+0) est tuilé, tertiaire, aux tanins fondus — il était décrit « robe pourpre, tanins
  /// mordants ». Les phases sont celles de la courbe : avant l'apogée, l'apogée, la maturité noble, le
  /// déclin. Robe, arômes et texture distinguent rouge, blanc, rosé, effervescent, liquoreux et muté.
  static AgingSnapshot simulateAging({
    required Wine wine,
    required int additionalYears,
    WineDrinkingWindowData? fenetre,
    int? annee,
  }) {
    final currentYear = annee ?? DateTime.now().year;
    final f = fenetre ?? (annee == null ? wine.fenetreEffective : wine.fenetreEn(currentYear));
    final targetYear = currentYear + additionalYears;
    final vintage = f.vintage;
    final totalAgeAtSim = math.max(0, targetYear - vintage);

    // La maturité : 0 à la vendange, 1 à la fin de l'apogée, au-delà ensuite.
    final finDuPic = math.max(1, f.peakEnd - vintage);
    final m = totalAgeAtSim / finDuPic;
    // Les courbes du radar sont réglées sur une garde type de dix ans à la fin de l'apogée.
    final x = m * 10;

    final famille = switch (AgingReference.couleurDe(wine.type)) {
      'red' => _Famille.rouge,
      'rose' => _Famille.rose,
      'sparkling' => _Famille.bulles,
      'sweet' => _Famille.liquoreux,
      'fortified' => _Famille.mute,
      'orange' => _Famille.orange,
      _ => _Famille.blanc,
    };
    final tannique = famille == _Famille.rouge || famille == _Famille.mute;
    // Un vin orange a des tanins de macération, légers (05/12).
    final tanninsLegers = famille == _Famille.orange;

    // 1. Le radar, déformé selon la maturité.
    final simTannin = tannique
        ? (7.5 * math.exp(-0.06 * x)).clamp(2.0, 10.0)
        : tanninsLegers
            ? (3.5 * math.exp(-0.06 * x)).clamp(1.0, 5.0)
            : 0.0;
    final simFreshFruit = (8.0 * math.exp(-0.08 * x)).clamp(1.5, 10.0);
    final simRipeFruit = (4.0 + 3.5 * math.sin((x / 15).clamp(0.0, 1.0) * math.pi)).clamp(2.0, 8.5);
    final simTertiary = (1.5 + (8.0 / (1.0 + math.exp(-0.35 * (x - 6))))).clamp(1.5, 9.5);
    final simAcidity = (6.5 * math.exp(-0.015 * x)).clamp(3.5, 8.5);
    final simBody = (7.0 * math.exp(-0.02 * x)).clamp(4.0, 9.0);
    final simulatedRadar = WineTasteRadarMetrics(
      tannin: double.parse(simTannin.toStringAsFixed(1)),
      body: double.parse(simBody.toStringAsFixed(1)),
      oak: double.parse((5.0 * math.exp(-0.03 * x)).toStringAsFixed(1)),
      ripeFruit: double.parse(simRipeFruit.toStringAsFixed(1)),
      spice: double.parse(simTertiary.toStringAsFixed(1)),
      freshFruit: double.parse(simFreshFruit.toStringAsFixed(1)),
      minerality: double.parse((5.5 * math.exp(-0.01 * x)).toStringAsFixed(1)),
      acidity: double.parse(simAcidity.toStringAsFixed(1)),
    );

    // 2. La phase et le plaisir, sur les années de la courbe.
    String phaseName;
    double satisfaction;
    if (targetYear < f.peakStart) {
      final ouverture = math.max(1, f.peakStart - vintage);
      phaseName = targetYear < f.drinkStart
          ? tr('Jeunesse fougueuse (En développement)', 'Lively youth (still developing)')
          : tr('Maturité montante', 'Rising maturity');
      satisfaction = 65.0 + (totalAgeAtSim / ouverture) * 25.0;
    } else if (targetYear <= f.peakEnd) {
      phaseName = tr('Pleine Apogée (Plateau idéal)', 'At its peak (ideal plateau)');
      final duree = math.max(1, f.peakEnd - f.peakStart);
      satisfaction = 95.0 + (5.0 * math.sin(((targetYear - f.peakStart) / duree) * math.pi));
    } else if (targetYear <= f.drinkEnd) {
      phaseName = tr('Maturité noble & Tertiaire', 'Noble maturity & tertiary notes');
      final duree = math.max(1, f.drinkEnd - f.peakEnd);
      satisfaction = 88.0 - ((targetYear - f.peakEnd) / duree) * 25.0;
    } else {
      phaseName = tr('Déclin oenologique (Passé d\'apogée)', 'Declining (past its peak)');
      satisfaction = 45.0;
    }

    // 3. La robe, l'âge réel du vin et sa famille.
    final stade = m < 0.35 ? 0 : (m < 1.0 ? 1 : 2);
    final (Color robeColor, String robeDesc) = switch ((famille, stade)) {
      (_Famille.rouge, 0) => (const Color(0xFF6B0E23), tr('Robe pourpre sombre, frange violacée éclatante', 'Dark purple with a bright violet rim')),
      (_Famille.rouge, 1) => (const Color(0xFF8B1E3F), tr('Grenat profond avec un disque rubis chatoyant', 'Deep garnet with a shimmering ruby rim')),
      (_Famille.rouge, _) => (const Color(0xFF793822), tr('Teinte tuilée, reflets brique et acajou élégants', 'Brick-tinted, with elegant brick and mahogany glints')),
      (_Famille.mute, 0) => (const Color(0xFF4A0A1E), tr('Robe noire d\'encre, frange pourpre', 'Inky black with a purple rim')),
      (_Famille.mute, 1) => (const Color(0xFF7A1530), tr('Rubis profond, disque grenat', 'Deep ruby with a garnet rim')),
      (_Famille.mute, _) => (const Color(0xFF8A4A2A), tr('Rubis tuilé, frange ambrée', 'Brick-edged ruby with an amber rim')),
      (_Famille.rose, 0) => (const Color(0xFFF8C8C0), tr('Rose pâle, reflets saumonés', 'Pale pink with salmon glints')),
      (_Famille.rose, 1) => (const Color(0xFFEFA98A), tr('Pelure d\'oignon lumineuse', 'Bright onion-skin hue')),
      (_Famille.rose, _) => (const Color(0xFFD9895A), tr('Orangé ambré, reflets cuivrés', 'Amber orange with copper glints')),
      (_Famille.bulles, 0) => (const Color(0xFFF3EBC0), tr('Or pâle, bulles fines et vives', 'Pale gold, fine lively bubbles')),
      (_Famille.bulles, 1) => (const Color(0xFFF2D98A), tr('Or soutenu, mousse crémeuse', 'Deeper gold, creamy mousse')),
      (_Famille.bulles, _) => (const Color(0xFFE0B04A), tr('Or ambré, bulle fondue et discrète', 'Amber gold, soft and discreet bubbles')),
      (_Famille.liquoreux, 0) => (const Color(0xFFFFD54F), tr('Or jaune lumineux', 'Bright yellow gold')),
      (_Famille.liquoreux, 1) => (const Color(0xFFFFB300), tr('Or profond aux reflets ambrés', 'Deep gold with amber glints')),
      (_Famille.liquoreux, _) => (const Color(0xFFB8651B), tr('Ambre cuivré, presque acajou', 'Coppery amber, almost mahogany')),
      (_Famille.orange, 0) => (const Color(0xFFE8A85C), tr('Orange ambré, reflets dorés', 'Amber orange with golden glints')),
      (_Famille.orange, 1) => (const Color(0xFFD9893A), tr('Ambre cuivré, reflets orangés', 'Coppery amber with orange glints')),
      (_Famille.orange, _) => (const Color(0xFFB8651B), tr('Ambre profond, presque thé', 'Deep amber, almost tea-coloured')),
      (_Famille.blanc, 0) => (const Color(0xFFE8F5E9), tr('Or pâle brillant aux reflets argentés', 'Bright pale gold with silver glints')),
      (_Famille.blanc, 1) => (const Color(0xFFFFD54F), tr('Or paille lumineux, belle brillance', 'Luminous straw gold, lovely brilliance')),
      (_Famille.blanc, _) => (const Color(0xFFFFB300), tr('Or cuivré intense aux nuances de topaze', 'Deep coppery gold with topaz hints')),
    };

    // 4. Arômes et bouche.
    final blancOuBulles = famille == _Famille.blanc || famille == _Famille.bulles || famille == _Famille.rose;
    final (String primary, String tertiary, String palate) = famille == _Famille.orange
        ? switch (stade) {
            0 => (
                tr('Écorce d\'orange, abricot sec, fleurs séchées', 'Orange peel, dried apricot, dried flowers'),
                tr('Thé noir naissant, épices douces', 'Early black tea, sweet spice'),
                tr('Tanins fins de macération, belle tension', 'Fine skin-contact tannins, lovely tension'),
              ),
            1 => (
                tr('Orange confite, coing, noix', 'Candied orange, quince, walnut'),
                tr('Thé fumé, cannelle, cire', 'Smoked tea, cinnamon, beeswax'),
                tr('Texture ample, tanins fondus et salivants', 'Broad texture, melted, mouth-watering tannins'),
              ),
            _ => (
                tr('Fruits secs, écorce confite', 'Dried fruit, candied peel'),
                tr('Thé, épices, notes oxydatives', 'Tea, spice, oxidative notes'),
                tr('Matière patinée, finale longue et sèche', 'Mellow texture, a long dry finish'),
              ),
          }
        : switch (stade) {
      0 => (
          famille == _Famille.liquoreux
              ? tr('Abricot, mangue, fleur d\'acacia', 'Apricot, mango, acacia blossom')
              : blancOuBulles
                  ? tr('Citron jaune, pomme croquante, pêche de vigne', 'Lemon, crisp apple, vine peach')
                  : tr('Cassis éclatant, cerise noire fraîche, framboise', 'Bright blackcurrant, fresh black cherry, raspberry'),
          tr('Encore très discret, pointe discrète de vanille', 'Still very discreet, a hint of vanilla'),
          tannique
              ? tr('Tanins vifs et mordants, belle tension athlétique', 'Lively, grippy tannins, athletic tension')
              : famille == _Famille.liquoreux
                  ? tr('Sucre éclatant porté par une belle acidité', 'Bright sweetness carried by lovely acidity')
                  : tr('Vive, droite, tranchante et désaltérante', 'Lively, straight, sharp and refreshing'),
        ),
      1 => (
          famille == _Famille.liquoreux
              ? tr('Abricot confit, coing, écorce d\'orange', 'Candied apricot, quince, orange peel')
              : blancOuBulles
                  ? tr('Poire beurrée, abricot sec, zestes confits', 'Buttery pear, dried apricot, candied zest')
                  : tr('Cerise noire compotée, coulis de mûre, pruneau', 'Stewed black cherry, blackberry coulis, prune'),
          blancOuBulles || famille == _Famille.liquoreux
              ? tr('Miel d\'acacia, amande grillée, noisette', 'Acacia honey, toasted almond, hazelnut')
              : tr('Sous-bois naissant, tabac blond, épices douces', 'Early forest floor, blond tobacco, sweet spice'),
          tannique
              ? tr('Tanins soyeux et fondus, velouté de texture superbe', 'Silky, melted tannins, a superb velvety texture')
              : tr('Rondeur onctueuse soutenue par une minéralité patinée', 'Luscious roundness held up by mellow minerality'),
        ),
      _ => (
          famille == _Famille.liquoreux
              ? tr('Marmelade, figue sèche, safran', 'Marmalade, dried fig, saffron')
              : blancOuBulles
                  ? tr('Coing, pâte de fruits, écorce d\'orange', 'Quince, fruit jellies, orange peel')
                  : tr('Figue sèche, pruneau d\'Agen, cerise à l\'eau-de-vie', 'Dried fig, Agen prune, brandied cherry'),
          blancOuBulles || famille == _Famille.liquoreux
              ? tr('Cire d\'abeille, truffe blanche, pain d\'épices', 'Beeswax, white truffle, gingerbread')
              : tr('Truffe noire, cuir noble, boîte à cigares, humus', 'Black truffle, fine leather, cigar box, humus'),
          tannique
              ? tr('Toucher de velours absolu, tanins dissous dans l\'alcool', 'Pure velvet, tannins melted into the wine')
              : tr('Matière patinée, finale longue et saline', 'Mellow texture, a long saline finish'),
        ),
    };

    return AgingSnapshot(
      additionalYears: additionalYears,
      targetYear: targetYear,
      simulatedRadar: simulatedRadar,
      phaseName: phaseName,
      robeColor: robeColor,
      robeDescription: robeDesc,
      primaryAromas: primary,
      tertiaryAromas: tertiary,
      palateTexture: palate,
      peakSatisfactionPercent: double.parse(satisfaction.clamp(20.0, 100.0).toStringAsFixed(0)),
    );
  }
}

enum _Famille { rouge, blanc, rose, bulles, liquoreux, mute, orange }
