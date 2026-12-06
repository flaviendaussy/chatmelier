import 'dart:math' as math;

import '../../../shared/utils/langue.dart';
import '../../journal/domain/tasting_entry.dart';
import 'bottle.dart';

/// Tranche d'échéance annuelle pour le graphique d'horizon de garde (Falaise d'apogées).
class EcheanceAnnuelle {
  /// Clé lisible : `'2026'`, `'2027'`, `'2028'`, `'2029+'` (ou `'passées'` si déjà dépassées).
  final String etiquette;
  final int bouteilles;
  final bool estDepassee;

  const EcheanceAnnuelle({
    required this.etiquette,
    required this.bouteilles,
    this.estDepassee = false,
  });
}

/// Résultat d'analyse « Horizon de garde vs Rythme de consommation » (Cycle 3).
class AnalyseHorizonDeGarde {
  /// Nombre de bouteilles ouvertes / dégustées sur les 12 derniers mois (lissé), ou `null` sans historique.
  final double? vitesseAnnuelle;

  /// Bouteilles qui atteignent leur fin de fenêtre d'ici 24 mois (y compris celles déjà passées).
  final int echeances24Mois;

  /// Total des bouteilles suivies ayant une fenêtre de garde (hors spiritueux / mutés oxydatifs).
  final int totalSuivies;

  /// Ratio `echeances24Mois / (2 * vitesseAnnuelle)` quand le rythme est connu.
  final double? ratioSurplus;

  /// Alerte discrète déclenchée UNIQUEMENT si surplus réel (> 1,3× le rythme sur 24 mois et ≥ 4 bouteilles).
  final bool alerteFalaise;

  /// Répartition par horizon (`Passées`, `annee`, `annee+1`, `annee+2`, `annee+3+`).
  final List<EcheanceAnnuelle> tranches;

  const AnalyseHorizonDeGarde({
    required this.vitesseAnnuelle,
    required this.echeances24Mois,
    required this.totalSuivies,
    required this.ratioSurplus,
    required this.alerteFalaise,
    required this.tranches,
  });
}

/// Moteur pur Dart d'anticipation de la « Falaise d'apogées » (Cycle 3 · Cave proactive).
class HorizonDeGarde {
  HorizonDeGarde._();

  static const double seuilRatioSurplus = 1.3;
  static const int seuilMinBouteillesAlerte = 4;

  static AnalyseHorizonDeGarde analyser({
    required List<Bottle> bouteilles,
    required List<TastingEntry> journal,
    String? storageCondition,
    DateTime? maintenant,
  }) {
    final ref = maintenant ?? DateTime.now();
    final annee = ref.year;
    final ilYaUnAn = ref.subtract(const Duration(days: 365));

    // Rythme réel sur 12 mois glissants (hors bouteilles bouchonnées/défectueuses).
    final ouvertesCave12m = journal
        .where((e) => !e.isExternal && e.fault == null && e.consumedAt.isAfter(ilYaUnAn))
        .length;
    final ouvertesTotal12m = journal
        .where((e) => e.fault == null && e.consumedAt.isAfter(ilYaUnAn))
        .length;
    final nb12m = ouvertesCave12m > 0 ? ouvertesCave12m : ouvertesTotal12m;
    final double? vitesse = nb12m > 0 ? math.max(1.0, nb12m.toDouble()) : null;

    var passees = 0;
    var an0 = 0;
    var an1 = 0;
    var an2 = 0;
    var plusTard = 0;
    var totalSuivies = 0;

    for (final b in bouteilles) {
      if (!b.isInCellar || b.quantity <= 0) continue;
      final fenetre = b.fenetreEn(annee, storageCondition: storageCondition);
      if (fenetre == null) continue;
      totalSuivies += b.quantity;
      final fin = fenetre.drinkEnd;
      if (fin < annee) {
        passees += b.quantity;
      } else if (fin == annee) {
        an0 += b.quantity;
      } else if (fin == annee + 1) {
        an1 += b.quantity;
      } else if (fin == annee + 2) {
        an2 += b.quantity;
      } else {
        plusTard += b.quantity;
      }
    }

    final echeances24Mois = passees + an0 + an1;
    final double? ratio = (vitesse != null && vitesse > 0) ? echeances24Mois / (2.0 * vitesse) : null;
    final alerte = ratio != null &&
        echeances24Mois >= seuilMinBouteillesAlerte &&
        ratio > seuilRatioSurplus;

    final tranches = <EcheanceAnnuelle>[
      if (passees > 0)
        EcheanceAnnuelle(
          etiquette: tr('Passées', 'Past'),
          bouteilles: passees,
          estDepassee: true,
        ),
      EcheanceAnnuelle(etiquette: '$annee', bouteilles: an0),
      EcheanceAnnuelle(etiquette: '${annee + 1}', bouteilles: an1),
      EcheanceAnnuelle(etiquette: '${annee + 2}', bouteilles: an2),
      EcheanceAnnuelle(etiquette: '${annee + 3}+', bouteilles: plusTard),
    ];

    return AnalyseHorizonDeGarde(
      vitesseAnnuelle: vitesse,
      echeances24Mois: echeances24Mois,
      totalSuivies: totalSuivies,
      ratioSurplus: ratio,
      alerteFalaise: alerte,
      tranches: tranches,
    );
  }
}

/// Rappel d'évolution sur une même cuvée (caisse de 3/6/12) & garde-fou « Dernière bouteille ».
class RappelEvolutionCuvee {
  final TastingEntry derniereDegustation;
  final int moisEcoules;
  final double? note;
  final String? extraitNote;

  const RappelEvolutionCuvee({
    required this.derniereDegustation,
    required this.moisEcoules,
    required this.note,
    required this.extraitNote,
  });

  /// Phrase prête à afficher sur CheckoutScreen / BottleDetailScreen.
  String get phrase {
    final ans = (moisEcoules / 12).floor();
    final quand = moisEcoules >= 12
        ? (ans == 1
            ? tr('il y a 1 an', '1 yr ago')
            : tr('il y a {a} ans', '{a} yrs ago', {'a': ans}))
        : tr('il y a {m} mois', '{m} mo ago', {'m': moisEcoules});
    final noteTxt = note == null
        ? ''
        : ' — ${note! % 1 == 0 ? note!.toInt() : note!.toStringAsFixed(1)}/10';
    final citation = (extraitNote != null && extraitNote!.isNotEmpty) ? ' (« $extraitNote »)' : '';
    return tr(
      'Dernière dégustation {quand}{note}{citation}. Voyons comment ce vin a évolué !',
      'Last tasted {quand}{note}{citation}. Let\'s see how it has evolved!',
      {'quand': quand, 'note': noteTxt, 'citation': citation},
    );
  }
}

class EvolutionDeCaisse {
  EvolutionDeCaisse._();

  static const int minJoursEvolution = 90;
  static const double seuilNotePrecieuse = 8.5;

  /// Renvoie la dernière dégustation du même `wineId` datant d'au moins [minJours] (90 j),
  /// ou `null` s'il n'y en a aucune (évite le bruit si ouvert la semaine précédente).
  static RappelEvolutionCuvee? dernierEssaiAncien(
    String wineId,
    List<TastingEntry> journal, {
    DateTime? maintenant,
    int minJours = minJoursEvolution,
  }) {
    if (wineId.isEmpty || journal.isEmpty) return null;
    final ref = maintenant ?? DateTime.now();
    TastingEntry? meilleure;

    for (final e in journal) {
      if (e.wineId != wineId) continue;
      if (!e.isUsableForTasteModel) continue;
      final jours = ref.difference(e.consumedAt).inDays;
      if (jours < minJours) continue;
      if (meilleure == null || e.consumedAt.isAfter(meilleure.consumedAt)) {
        meilleure = e;
      }
    }
    if (meilleure == null) return null;

    final mois = math.max(3, (ref.difference(meilleure.consumedAt).inDays / 30).round());
    final rawNote = (meilleure.tastingNotes ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    final extrait = rawNote.isEmpty ? null : (rawNote.length > 70 ? '${rawNote.substring(0, 67)}…' : rawNote);
    return RappelEvolutionCuvee(
      derniereDegustation: meilleure,
      moisEcoules: mois,
      note: meilleure.displayRating,
      extraitNote: extrait,
    );
  }

  /// Vrai lorsqu'on s'apprête à sortir la DERNIÈRE bouteille (`quantity == 1`) d'un vin
  /// marqué favori ou précédemment noté `>= 8,5/10`.
  static bool estDerniereBouteillePrecieuse(
    Bottle bottle, {
    required List<TastingEntry> journal,
    Set<String> favorisIds = const {},
  }) {
    if (!bottle.isInCellar || bottle.quantity != 1) return false;
    if (favorisIds.contains(bottle.wineId)) return true;
    for (final e in journal) {
      if (e.wineId != bottle.wineId || !e.isUsableForTasteModel) continue;
      if (e.isFavorite) return true;
      final note = e.displayRating;
      if (note != null && note >= seuilNotePrecieuse) return true;
    }
    return false;
  }

  /// Renvoie l'historique chronologique des dégustations d'un même vin pour une vue verticale
  /// dans le journal (actif dès ≥ 2 dégustations espacées d'au moins 30 jours).
  static List<TastingEntry> verticalePour(String wineId, List<TastingEntry> journal) {
    final liste = [
      for (final e in journal)
        if (e.wineId == wineId && e.isUsableForTasteModel) e,
    ]..sort((a, b) => a.consumedAt.compareTo(b.consumedAt));
    if (liste.length < 2) return const [];
    final ecart = liste.last.consumedAt.difference(liste.first.consumedAt).inDays;
    return ecart >= 30 ? liste : const [];
  }
}
