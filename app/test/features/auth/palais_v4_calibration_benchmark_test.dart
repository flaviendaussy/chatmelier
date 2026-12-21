import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/v3/auto_calibration.dart';
import 'package:chatmelier/features/auth/domain/v3/bradley_terry.dart';
import 'package:chatmelier/features/auth/domain/v3/cold_start_v3.dart';
import 'package:chatmelier/features/auth/domain/v3/critique_jumeau.dart';
import 'package:chatmelier/features/auth/domain/v3/familles_v3.dart';
import 'package:chatmelier/features/auth/domain/v3/modele_palais_v3.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/sommelier/domain/profil_du_vin_de_cave.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Métriques scientifiques de calibration et de discrimination pour évaluer
/// le moteur de Palais (V3 vs V4) en validation Leave-One-Out et Walk-Forward.
class MetriquesPalais {
  final int n;
  final double brier;
  final double logLoss;
  final double ece;
  final double? rocAuc;
  final double? spearmanRho;
  final double maeNote;
  final double tauxReussitePositifs; // % aimés parmi score >= 78
  final int nbPreditsForts;

  const MetriquesPalais({
    required this.n,
    required this.brier,
    required this.logLoss,
    required this.ece,
    required this.rocAuc,
    required this.spearmanRho,
    required this.maeNote,
    required this.tauxReussitePositifs,
    required this.nbPreditsForts,
  });

  @override
  String toString() =>
      'n=$n | Brier=${brier.toStringAsFixed(4)} | LogLoss=${logLoss.toStringAsFixed(4)} | '
      'ECE=${ece.toStringAsFixed(4)} | AUC=${rocAuc?.toStringAsFixed(3) ?? "n/a"} | '
      'Spearman=${spearmanRho?.toStringAsFixed(3) ?? "n/a"} | MAE=${maeNote.toStringAsFixed(2)} | '
      'Hit@78+=${nbPreditsForts == 0 ? "n/a" : "${(tauxReussitePositifs * 100).round()}% ($nbPreditsForts)"}';
}

class _EvalPoint {
  final double prob; // 0..1
  final bool aime;
  final double noteReelle;
  final double notePredite;
  final double confiance;
  final String label;

  const _EvalPoint({
    required this.prob,
    required this.aime,
    required this.noteReelle,
    required this.notePredite,
    required this.confiance,
    required this.label,
  });
}

MetriquesPalais _calculerMetriques(List<_EvalPoint> pts) {
  if (pts.isEmpty) {
    return const MetriquesPalais(
      n: 0,
      brier: 0,
      logLoss: 0,
      ece: 0,
      rocAuc: null,
      spearmanRho: null,
      maeNote: 0,
      tauxReussitePositifs: 0,
      nbPreditsForts: 0,
    );
  }
  final n = pts.length;
  var brierSum = 0.0;
  var llSum = 0.0;
  var maeSum = 0.0;
  var forts = 0;
  var fortsAimes = 0;

  for (final p in pts) {
    final y = p.aime ? 1.0 : 0.0;
    final pr = p.prob.clamp(0.001, 0.999);
    brierSum += (pr - y) * (pr - y);
    llSum += -(y * math.log(pr) + (1.0 - y) * math.log(1.0 - pr));
    maeSum += (p.noteReelle - p.notePredite).abs();
    if (p.prob >= 0.78) {
      forts++;
      if (p.aime) fortsAimes++;
    }
  }

  // ECE sur 5 bins égaux (adapté aux petits/moyens échantillons n = 15..100).
  const nbBins = 5;
  var ece = 0.0;
  for (var b = 0; b < nbBins; b++) {
    final lo = b / nbBins;
    final hi = (b + 1) / nbBins;
    final inBin = [
      for (final p in pts)
        if (p.prob >= lo && (b == nbBins - 1 ? p.prob <= hi : p.prob < hi)) p,
    ];
    if (inBin.isEmpty) continue;
    final avgConf = inBin.fold<double>(0, (s, p) => s + p.prob) / inBin.length;
    final avgAcc = inBin.fold<double>(0, (s, p) => s + (p.aime ? 1.0 : 0.0)) / inBin.length;
    ece += (inBin.length / n) * (avgConf - avgAcc).abs();
  }

  // ROC-AUC (Mann-Whitney U exact avec gestion des ex-aequo).
  final pos = [for (final p in pts) if (p.aime) p.prob];
  final neg = [for (final p in pts) if (!p.aime) p.prob];
  double? auc;
  if (pos.isNotEmpty && neg.isNotEmpty) {
    var wins = 0.0;
    for (final a in pos) {
      for (final b in neg) {
        if (a > b) {
          wins += 1.0;
        } else if ((a - b).abs() < 1e-9) {
          wins += 0.5;
        }
      }
    }
    auc = wins / (pos.length * neg.length);
  }

  // Spearman rho (score prédit vs note réelle).
  double? rho;
  if (n >= 4) {
    rho = _spearman([for (final p in pts) p.prob], [for (final p in pts) p.noteReelle]);
  }

  return MetriquesPalais(
    n: n,
    brier: brierSum / n,
    logLoss: llSum / n,
    ece: ece,
    rocAuc: auc,
    spearmanRho: rho,
    maeNote: maeSum / n,
    tauxReussitePositifs: forts == 0 ? 0.0 : fortsAimes / forts,
    nbPreditsForts: forts,
  );
}

double? _spearman(List<double> x, List<double> y) {
  List<double> ranks(List<double> v) {
    final idx = List<int>.generate(v.length, (i) => i)..sort((a, b) => v[a].compareTo(v[b]));
    final r = List<double>.filled(v.length, 0.0);
    var i = 0;
    while (i < v.length) {
      var j = i;
      while (j + 1 < v.length && (v[idx[j + 1]] - v[idx[i]]).abs() < 1e-9) {
        j++;
      }
      final avg = (i + j) / 2.0 + 1.0;
      for (var k = i; k <= j; k++) {
        r[idx[k]] = avg;
      }
      i = j + 1;
    }
    return r;
  }

  final rx = ranks(x);
  final ry = ranks(y);
  final mx = rx.reduce((a, b) => a + b) / rx.length;
  final my = ry.reduce((a, b) => a + b) / ry.length;
  var num = 0.0;
  var dx2 = 0.0;
  var dy2 = 0.0;
  for (var i = 0; i < rx.length; i++) {
    final a = rx[i] - mx;
    final b = ry[i] - my;
    num += a * b;
    dx2 += a * a;
    dy2 += b * b;
  }
  if (dx2 <= 1e-12 || dy2 <= 1e-12) return null;
  return num / math.sqrt(dx2 * dy2);
}

TastingEntry _entry({
  required String id,
  required String name,
  required String type,
  required double rating,
  required DateTime at,
  String country = 'France',
  String region = 'Bourgogne',
  String? appellation,
  String? producer,
  List<String> grapes = const [],
  String? elevageType,
  int? elevageMois,
  String? barrelAging,
  int vintage = 2021,
  double? alcoholPct,
  String? notesDeLaFiche,
  Map<String, double>? sensoryVector,
  bool isFavorite = false,
}) =>
    TastingEntry(
      id: id,
      wineId: 'w_$id',
      wineName: name,
      producer: producer,
      vintage: vintage,
      region: region,
      country: country,
      appellation: appellation,
      wineType: type,
      cepages: grapes,
      grapes: [for (final g in grapes) Grape(name: g)],
      elevageType: elevageType,
      elevageMois: elevageMois,
      barrelAging: barrelAging,
      alcoholPct: alcoholPct,
      notesDeLaFiche: notesDeLaFiche,
      wineSensoryVector: sensoryVector,
      rating: rating,
      ratingScale: 10,
      isFavorite: isFavorite,
      consumedAt: at,
    );

List<_EvalPoint> _evaluerLoo(
  List<TastingEntry> journal, {
  required double seuilAime,
  List<Bottle> cave = const [],
  DateTime? refDate,
}) {
  final ref = refDate ?? DateTime(2026, 12, 20);
  final out = <_EvalPoint>[];
  for (var i = 0; i < journal.length; i++) {
    final cible = journal[i];
    if (!cible.isUsableForTasteModel || cible.displayRating == null) continue;
    final train = [
      for (var j = 0; j < journal.length; j++)
        if (j != i) journal[j],
    ];
    final m = ModelePalaisV3.entrainer(
      journal: train,
      bouteillesCave: cave,
      maintenant: ref,
    );
    final res = m.evaluerWine(cible.enVin, le: cible.consumedAt);
    if (res == null) continue;
    out.add(_EvalPoint(
      prob: res.score / 100.0,
      aime: cible.displayRating! >= seuilAime,
      noteReelle: cible.displayRating!,
      notePredite: res.notePredite,
      confiance: res.confiance,
      label: '${cible.wineName} (${cible.wineType}, ${cible.appellation ?? cible.region})',
    ));
  }
  return out;
}

List<_EvalPoint> _evaluerWalkForward(
  List<TastingEntry> journalTrie, {
  required double seuilAime,
  int minWarmup = 4,
  List<Bottle> cave = const [],
}) {
  final out = <_EvalPoint>[];
  for (var i = minWarmup; i < journalTrie.length; i++) {
    final cible = journalTrie[i];
    if (!cible.isUsableForTasteModel || cible.displayRating == null) continue;
    final train = journalTrie.sublist(0, i);
    final m = ModelePalaisV3.entrainer(
      journal: train,
      bouteillesCave: cave,
      maintenant: cible.consumedAt,
    );
    final res = m.evaluerWine(cible.enVin, le: cible.consumedAt);
    if (res == null) continue;
    out.add(_EvalPoint(
      prob: res.score / 100.0,
      aime: cible.displayRating! >= seuilAime,
      noteReelle: cible.displayRating!,
      notePredite: res.notePredite,
      confiance: res.confiance,
      label: '${cible.wineName} (${cible.wineType}, ${cible.appellation ?? cible.region})',
    ));
  }
  return out;
}

void main() {
  final refDate = DateTime(2026, 12, 20);

  group('Benchmark scientifique Palais (ECE, Brier, LogLoss, AUC, Spearman)', () {
    test('Persona 1 · Bimodal bois en blanc (adore sans-bois tendu ET Meursault boisé, rejette mou/moyen)', () {
      final journal = <TastingEntry>[
        // Pôle A : Blancs sans bois, très frais, tendus (8.8 - 9.5)
        _entry(id: 'b1', name: 'Chablis 1er Cru Vaillons', type: 'white', appellation: 'Chablis', grapes: ['Chardonnay'], elevageType: 'inox', elevageMois: 8, rating: 9.2, at: refDate.subtract(const Duration(days: 60))),
        _entry(id: 'b2', name: 'Pouilly-Fumé Le Coteau', type: 'white', region: 'Val de Loire', appellation: 'Pouilly-Fumé', grapes: ['Sauvignon Blanc'], elevageType: 'inox', elevageMois: 6, rating: 9.5, at: refDate.subtract(const Duration(days: 55))),
        _entry(id: 'b3', name: 'Sancerre Les Monts Damnés', type: 'white', region: 'Val de Loire', appellation: 'Sancerre', grapes: ['Sauvignon Blanc'], elevageType: 'inox', elevageMois: 6, rating: 8.8, at: refDate.subtract(const Duration(days: 50))),
        _entry(id: 'b4', name: 'Riesling Trocken Mosel', type: 'white', country: 'Allemagne', region: 'Mosel', appellation: 'Mosel', grapes: ['Riesling'], elevageType: 'inox', elevageMois: 6, rating: 8.9, at: refDate.subtract(const Duration(days: 45))),
        // Pôle B : Grands blancs boisés équilibrés (8.7 - 9.3)
        _entry(id: 'b5', name: 'Meursault Les Narvaux', type: 'white', appellation: 'Meursault', grapes: ['Chardonnay'], elevageType: 'barrique', elevageMois: 16, rating: 9.3, at: refDate.subtract(const Duration(days: 40))),
        _entry(id: 'b6', name: 'Puligny-Montrachet Village', type: 'white', appellation: 'Puligny-Montrachet', grapes: ['Chardonnay'], elevageType: 'barrique', elevageMois: 14, rating: 9.0, at: refDate.subtract(const Duration(days: 35))),
        _entry(id: 'b7', name: 'Pessac-Léognan Blanc', type: 'white', region: 'Bordeaux', appellation: 'Pessac-Léognan', grapes: ['Sauvignon Blanc', 'Sémillon'], elevageType: 'barrique', elevageMois: 12, rating: 8.7, at: refDate.subtract(const Duration(days: 30))),
        _entry(id: 'b8', name: 'Rioja Blanco Reserva', type: 'white', country: 'Espagne', region: 'Rioja', appellation: 'Rioja', grapes: ['Viura'], elevageType: 'barrique', elevageMois: 18, rating: 8.8, at: refDate.subtract(const Duration(days: 25))),
        // Rejets : Blancs mous / boisé vanillé sans tension ou entre-deux plat (3.5 - 5.0)
        _entry(id: 'b9', name: 'Chardonnay Californien Vanillé', type: 'white', country: 'États-Unis', region: 'Californie', grapes: ['Chardonnay'], elevageType: 'barrique', elevageMois: 18, alcoholPct: 14.8, sensoryVector: {'acidity': 3.2, 'sweetness': 1.8, 'body': 8.4, 'oak': 8.5, 'evolution': 3.0}, rating: 3.8, at: refDate.subtract(const Duration(days: 20))),
        _entry(id: 'b10', name: 'Pays d\'Oc Chardonnay Boisé Mou', type: 'white', region: 'Languedoc', grapes: ['Chardonnay'], elevageType: 'barrique', elevageMois: 8, sensoryVector: {'acidity': 3.8, 'sweetness': 1.5, 'body': 7.5, 'oak': 6.8, 'evolution': 2.5}, rating: 4.2, at: refDate.subtract(const Duration(days: 15))),
        _entry(id: 'b11', name: 'Viognier Lourd Plat', type: 'white', region: 'Languedoc', grapes: ['Viognier'], elevageType: 'foudre', elevageMois: 8, sensoryVector: {'acidity': 3.5, 'sweetness': 1.8, 'body': 7.8, 'oak': 4.2, 'evolution': 2.5}, rating: 4.5, at: refDate.subtract(const Duration(days: 10))),
        _entry(id: 'b12', name: 'Blanc Générique Mou', type: 'white', region: 'Vin de France', grapes: ['Chardonnay'], elevageType: 'foudre', elevageMois: 6, sensoryVector: {'acidity': 4.2, 'sweetness': 1.4, 'body': 6.0, 'oak': 4.5, 'evolution': 2.0}, rating: 4.8, at: refDate.subtract(const Duration(days: 5))),
      ];
      final m = _calculerMetriques(_evaluerLoo(journal, seuilAime: 7.0, refDate: refDate));
      // ignore: avoid_print
      print('[BENCH P1 Bimodal Bois] $m');
      expect(m.n, 12);
      expect(m.brier, lessThan(0.08));
      expect(m.rocAuc, greaterThanOrEqualTo(0.95));
      // Extraction multimodale : au moins 2 pôles distincts (sans bois vs boisé tendu).
      final complet = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      final poles = complet.polesDeFamille(FamilleV3.blancSec);
      expect(poles.length, greaterThanOrEqualTo(2));
      final minOak = poles.map((p) => p.centre.boise).reduce(math.min);
      final maxOak = poles.map((p) => p.centre.boise).reduce(math.max);
      expect(maxOak - minOak, greaterThanOrEqualTo(4.0));
    });

    test('Persona 2 · Bon acheteur sélectif (moyenne 8,5/10 — un 8,0/10 ne doit pas pénaliser)', () {
      final journal = <TastingEntry>[
        _entry(id: 's1', name: 'Bandol Domaine Tempier', type: 'red', region: 'Provence', appellation: 'Bandol', producer: 'Domaine Tempier', grapes: ['Mourvèdre', 'Grenache'], elevageType: 'foudre', elevageMois: 18, rating: 9.5, at: refDate.subtract(const Duration(days: 90))),
        _entry(id: 's2', name: 'Bandol La Tourtine', type: 'red', region: 'Provence', appellation: 'Bandol', producer: 'Domaine Tempier', grapes: ['Mourvèdre'], elevageType: 'foudre', elevageMois: 18, rating: 9.2, at: refDate.subtract(const Duration(days: 80))),
        _entry(id: 's3', name: 'Côte-Rôtie Jamet', type: 'red', region: 'Vallée du Rhône', appellation: 'Côte-Rôtie', producer: 'Domaine Jamet', grapes: ['Syrah'], elevageType: 'barrique', elevageMois: 22, rating: 9.4, at: refDate.subtract(const Duration(days: 70))),
        _entry(id: 's4', name: 'Châteauneuf-du-Pape Rayas', type: 'red', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape', producer: 'Château Rayas', grapes: ['Grenache'], elevageType: 'foudre', elevageMois: 16, rating: 9.5, at: refDate.subtract(const Duration(days: 60))),
        _entry(id: 's5', name: 'Saint-Joseph Gonon', type: 'red', region: 'Vallée du Rhône', appellation: 'Saint-Joseph', producer: 'Pierre Gonon', grapes: ['Syrah'], elevageType: 'foudre', elevageMois: 14, rating: 8.5, at: refDate.subtract(const Duration(days: 50))),
        _entry(id: 's6', name: 'Cornas Clape', type: 'red', region: 'Vallée du Rhône', appellation: 'Cornas', producer: 'Auguste Clape', grapes: ['Syrah'], elevageType: 'foudre', elevageMois: 22, rating: 8.8, at: refDate.subtract(const Duration(days: 40))),
        _entry(id: 's7', name: 'Crozes-Hermitage Graillot', type: 'red', region: 'Vallée du Rhône', appellation: 'Crozes-Hermitage', producer: 'Alain Graillot', grapes: ['Syrah'], elevageType: 'barrique', elevageMois: 12, rating: 8.0, at: refDate.subtract(const Duration(days: 30))),
        _entry(id: 's8', name: 'Gevrey-Chambertin', type: 'red', region: 'Bourgogne', appellation: 'Gevrey-Chambertin', grapes: ['Pinot Noir'], elevageType: 'barrique', elevageMois: 14, rating: 8.0, at: refDate.subtract(const Duration(days: 25))),
        _entry(id: 's9', name: 'Morgon Côte du Py', type: 'red', region: 'Beaujolais', appellation: 'Morgon', grapes: ['Gamay'], elevageType: 'foudre', elevageMois: 9, rating: 8.0, at: refDate.subtract(const Duration(days: 20))),
        _entry(id: 's10', name: 'Bierzo Mencía', type: 'red', country: 'Espagne', region: 'Bierzo', appellation: 'Bierzo', grapes: ['Mencía'], elevageType: 'barrique', elevageMois: 12, rating: 8.2, at: refDate.subtract(const Duration(days: 15))),
        _entry(id: 's11', name: 'Gigondas Tradition', type: 'red', region: 'Vallée du Rhône', appellation: 'Gigondas', grapes: ['Grenache', 'Syrah'], elevageType: 'foudre', elevageMois: 14, rating: 8.0, at: refDate.subtract(const Duration(days: 10))),
        _entry(id: 's12', name: 'Bordeaux Supérieur Boisé Dur', type: 'red', region: 'Bordeaux', appellation: 'Bordeaux Supérieur', grapes: ['Merlot', 'Cabernet Sauvignon'], elevageType: 'barrique', elevageMois: 16, rating: 5.5, at: refDate.subtract(const Duration(days: 5))),
      ];
      final pts = _evaluerLoo(journal, seuilAime: 7.0, refDate: refDate);
      final m = _calculerMetriques(pts);
      final gevr = pts.firstWhere((p) => p.label.contains('Gevrey'));
      final morg = pts.firstWhere((p) => p.label.contains('Morgon'));
      // ignore: avoid_print
      print('[BENCH P2 Bon Acheteur] $m | Gevrey(8.0)->${(gevr.prob * 100).round()}% | Morgon(8.0)->${(morg.prob * 100).round()}%');
      expect(m.n, 12);
      expect(m.ece, lessThan(0.06));
      expect(gevr.prob, greaterThanOrEqualTo(0.80));
      expect(morg.prob, greaterThanOrEqualTo(0.78));
    });

    test('Persona 3 · Rosés détestés ne contaminent pas les Blancs secs (cas réel Pouilly-Fumé)', () {
      final journal = <TastingEntry>[
        _entry(id: 'r1', name: 'Douro Rosé', type: 'rose', country: 'Portugal', region: 'Douro', grapes: ['Touriga Nacional'], elevageType: 'inox', elevageMois: 4, rating: 3.0, at: refDate.subtract(const Duration(days: 40))),
        _entry(id: 'r2', name: 'Piemonte Rosato', type: 'rose', country: 'Italie', region: 'Piémont', grapes: ['Nebbiolo'], elevageType: 'inox', elevageMois: 4, rating: 1.5, at: refDate.subtract(const Duration(days: 35))),
        _entry(id: 'r3', name: 'Côtes de Provence Rosé Basique', type: 'rose', region: 'Provence', appellation: 'Côtes de Provence', grapes: ['Grenache', 'Cinsault'], elevageType: 'inox', elevageMois: 4, rating: 3.5, at: refDate.subtract(const Duration(days: 30))),
        _entry(id: 'w1', name: 'Saint-Pourçain Blanc', type: 'white', region: 'Val de Loire', appellation: 'Saint-Pourçain', grapes: ['Chardonnay', 'Tressallier'], elevageType: 'inox', elevageMois: 6, rating: 8.5, at: refDate.subtract(const Duration(days: 25))),
        _entry(id: 'w2', name: 'Mosel Riesling', type: 'white', country: 'Allemagne', region: 'Mosel', grapes: ['Riesling'], elevageType: 'foudre', elevageMois: 8, rating: 8.2, at: refDate.subtract(const Duration(days: 20))),
        _entry(id: 'w3', name: 'Rioja Blanco', type: 'white', country: 'Espagne', region: 'Rioja', appellation: 'Rioja', grapes: ['Viura'], elevageType: 'barrique', elevageMois: 8, rating: 8.5, at: refDate.subtract(const Duration(days: 15))),
        _entry(id: 'w4', name: 'Pouilly-Fumé Le Coteau', type: 'white', region: 'Val de Loire', appellation: 'Pouilly-Fumé', grapes: ['Sauvignon Blanc'], elevageType: 'inox', elevageMois: 6, rating: 9.5, at: refDate.subtract(const Duration(days: 5))),
      ];
      final pts = _evaluerLoo(journal, seuilAime: 7.0, refDate: refDate);
      final pf = pts.firstWhere((p) => p.label.contains('Pouilly-Fumé'));
      final m = _calculerMetriques(pts);
      // ignore: avoid_print
      print('[BENCH P3 Rosé vs Blanc] $m | Pouilly-Fumé(9.5)->${(pf.prob * 100).round()}%');
      expect(m.n, 7);
      expect(m.brier, lessThan(0.06));
      expect(m.rocAuc, greaterThanOrEqualTo(0.95));
      expect(pf.prob, greaterThanOrEqualTo(0.78));
    });

    test('Persona 4 · Bois neuf vanillé vs Foudre neutre (Bandol/Rhône adorés vs Barrique neuve toastée rejetée)', () {
      final journal = <TastingEntry>[
        _entry(id: 'f1', name: 'Bandol Rouge Foudre', type: 'red', region: 'Provence', appellation: 'Bandol', grapes: ['Mourvèdre'], elevageType: 'foudre', elevageMois: 18, barrelAging: '18 mois en vieux foudres de chêne neutres', rating: 9.4, at: refDate.subtract(const Duration(days: 60))),
        _entry(id: 'f2', name: 'Châteauneuf-du-Pape Foudre', type: 'red', region: 'Vallée du Rhône', appellation: 'Châteauneuf-du-Pape', grapes: ['Grenache', 'Syrah'], elevageType: 'foudre', elevageMois: 16, barrelAging: '16 mois en foudres anciens', rating: 9.0, at: refDate.subtract(const Duration(days: 50))),
        _entry(id: 'f3', name: 'Barolo Tradizionale', type: 'red', country: 'Italie', region: 'Piémont', appellation: 'Barolo', grapes: ['Nebbiolo'], elevageType: 'foudre', elevageMois: 24, barrelAging: '24 mois en grandi botti de Slavonie', rating: 8.9, at: refDate.subtract(const Duration(days: 40))),
        _entry(id: 'f4', name: 'Côte-Rôtie Vieux Fûts', type: 'red', region: 'Vallée du Rhône', appellation: 'Côte-Rôtie', grapes: ['Syrah'], elevageType: 'barrique', elevageMois: 18, barrelAging: '18 mois en demi-muids et barriques anciennes neutres', rating: 9.1, at: refDate.subtract(const Duration(days: 30))),
        _entry(id: 'n1', name: 'Napa Cabernet Bois Neuf', type: 'red', country: 'États-Unis', region: 'Napa Valley', appellation: 'Napa Valley', grapes: ['Cabernet Sauvignon'], elevageType: 'barrique', elevageMois: 22, barrelAging: '22 mois en barriques neuves 100% chêne américain toasté vanille', rating: 4.0, at: refDate.subtract(const Duration(days: 25))),
        _entry(id: 'n2', name: 'Ribera del Duero Bois Neuf', type: 'red', country: 'Espagne', region: 'Ribera del Duero', appellation: 'Ribera del Duero', grapes: ['Tempranillo'], elevageType: 'barrique', elevageMois: 24, barrelAging: '24 mois en barriques neuves toastées', rating: 4.2, at: refDate.subtract(const Duration(days: 20))),
        _entry(id: 'n3', name: 'Mendoza Malbec Reserve Oak', type: 'red', country: 'Argentine', region: 'Mendoza', grapes: ['Malbec'], elevageType: 'barrique', elevageMois: 18, barrelAging: '18 mois 100% new French oak, vanilla toast', rating: 3.8, at: refDate.subtract(const Duration(days: 15))),
        _entry(id: 'n4', name: 'Bordeaux Garage 100% Bois Neuf', type: 'red', region: 'Bordeaux', appellation: 'Saint-Émilion', grapes: ['Merlot'], elevageType: 'barrique', elevageMois: 20, barrelAging: '20 mois 100% barriques neuves toastées', rating: 4.5, at: refDate.subtract(const Duration(days: 10))),
      ];
      final m = _calculerMetriques(_evaluerLoo(journal, seuilAime: 7.0, refDate: refDate));
      // ignore: avoid_print
      print('[BENCH P4 Bois Neuf vs Foudre] $m');
      expect(m.n, 8);
      expect(m.brier, lessThan(0.07));
      expect(m.rocAuc, greaterThanOrEqualTo(0.95));
      // Vérification directe : vieux fûts neutres vs 100 % barrique neuve américaine.
      final oakVieux = ProfilDuVinDeCave.estimer(journal[3].enVin, annee: 2026).oak;
      final oakNeuf = ProfilDuVinDeCave.estimer(journal[4].enVin, annee: 2026).oak;
      expect(oakVieux, lessThanOrEqualTo(3.8));
      expect(oakNeuf, greaterThanOrEqualTo(8.0));
    });

    test('V4 · Option B certitude : net si fiable, fourchette si Découverte ou Style variable', () {
      Langue.code = 'fr';
      // 1. Voisinage dense et cohérent -> chiffre net sans fourchette.
      final journalCoherent = [
        for (var i = 0; i < 6; i++)
          _entry(
            id: 'c$i',
            name: 'Bandol Tempier $i',
            type: 'red',
            region: 'Provence',
            appellation: 'Bandol',
            grapes: ['Mourvèdre'],
            elevageType: 'foudre',
            elevageMois: 18,
            rating: 9.0 + (i.isEven ? 0.3 : -0.2),
            at: refDate.subtract(Duration(days: 10 + i * 5)),
          ),
      ];
      final mCoh = ModelePalaisV3.entrainer(journal: journalCoherent, maintenant: refDate);
      const bandol = Wine(
        id: 'cand_b',
        name: 'Bandol La Migoua',
        type: 'red',
        country: 'France',
        region: 'Provence',
        appellation: 'Bandol',
        grapes: [Grape(name: 'Mourvèdre')],
        elevageType: 'foudre',
        elevageMois: 18,
        vintage: 2021,
      );
      final eBandol = mCoh.evaluerWine(bandol, le: refDate)!.versExplicationDuScore();
      expect(eBandol.estIncertain, isFalse);
      expect(eBandol.scoreAffiche, isNot(contains('–')));
      expect(eBandol.score, greaterThanOrEqualTo(85));

      // 2. Famille jamais goûtée (Sauternes doux) -> Découverte + fourchette Option B.
      const sauternes = Wine(
        id: 'cand_s',
        name: 'Château Rieussec',
        type: 'dessert',
        country: 'France',
        region: 'Bordeaux',
        appellation: 'Sauternes',
        vintage: 2019,
      );
      final eSaut = mCoh.evaluerWine(sauternes, le: refDate)!.versExplicationDuScore();
      expect(eSaut.estIncertain, isTrue);
      expect(eSaut.scoreAffiche, contains('–'));
      expect(eSaut.badgeFiabilite, 'Découverte');

      // 3. Voisinage contradictoire (3 vins à 9.2 + 3 vins à 3.0 au même endroit) -> Style variable.
      final journalVariable = [
        for (var i = 0; i < 6; i++)
          _entry(
            id: 'v$i',
            name: 'Chardonnay $i',
            type: 'white',
            region: 'Bourgogne',
            grapes: ['Chardonnay'],
            elevageType: 'inox',
            elevageMois: 6,
            rating: i.isEven ? 9.2 : 3.0,
            at: refDate.subtract(Duration(days: 5 + i * 3)),
          ),
      ];
      final mVar = ModelePalaisV3.entrainer(journal: journalVariable, maintenant: refDate);
      final eVar = mVar.evaluerWine(journalVariable.first.enVin, le: refDate)!.versExplicationDuScore();
      expect(eVar.styleVariable, isTrue);
      expect(eVar.estIncertain, isTrue);
      expect(eVar.badgeFiabilite, 'Style variable');
      expect(eVar.scoreAffiche, contains('–'));
    });

    test('V4 · Multimodalité : Cave bimodale, Duels "J\'aime les deux", Aversion bois par famille, Non-pooling bois', () {
      // 1. Cave bimodale (6 Chablis sans bois + 6 Meursault boisés) -> 2 clusters de cave.
      const chablisWine = Wine(
        id: 'w_chab',
        name: 'Chablis 1er Cru',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        appellation: 'Chablis',
        grapes: [Grape(name: 'Chardonnay')],
        elevageType: 'inox',
        elevageMois: 8,
        vintage: 2022,
      );
      const meursaultWine = Wine(
        id: 'w_meur',
        name: 'Meursault Village',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        appellation: 'Meursault',
        grapes: [Grape(name: 'Chardonnay')],
        elevageType: 'barrique',
        elevageMois: 16,
        vintage: 2021,
      );
      final caveBimodale = [
        for (var i = 0; i < 6; i++)
          Bottle(
            id: 'cb$i',
            cellarId: 'c',
            wineId: i.isEven ? 'w_chab' : 'w_meur',
            addedBy: 'u',
            ownerId: 'u',
            createdAt: refDate,
            wine: i.isEven ? chablisWine : meursaultWine,
          ),
      ];
      final priorCave = PriorDeCave.depuisBouteilles(caveBimodale, maintenant: refDate, ownerId: 'u');
      expect(priorCave.clustersParFamille[FamilleV3.blancSec]!.length, greaterThanOrEqualTo(2));

      // 2. Duel "J'aime les deux" entre Chablis et Meursault -> les deux montent, aucun n'est puni !
      final archChab = ColdStartV3.archetypes.firstWhere((a) => a.id == 'arch_chablis');
      final archMeur = ColdStartV3.archetypes.firstWhere((a) => a.id == 'arch_meursault');
      final mDuel = ModelePalaisV3.entrainer(
        comparaisons: [
          ComparaisonV3(
            famille: FamilleV3.blancSec,
            winnerVector: archChab.vecteur,
            loserVector: archMeur.vecteur,
            context: 'onboarding_duel',
            issue: IssueDuel.lesDeux,
            createdAt: refDate,
          ),
        ],
        maintenant: refDate,
      );
      final sChab = mDuel.evaluer(vecteur: archChab.vecteur).score;
      final sMeur = mDuel.evaluer(vecteur: archMeur.vecteur).score;
      expect(sChab, greaterThanOrEqualTo(74));
      expect(sMeur, greaterThanOrEqualTo(74));

      // 3. Aversion bois par famille : 4 rouges boisés adorés lèvent le malus sur les rouges,
      // mais le conservent sur un blanc boisé !
      final rougesBoises = [
        for (var i = 0; i < 4; i++)
          _entry(
            id: 'rb$i',
            name: 'Pauillac $i',
            type: 'red',
            region: 'Bordeaux',
            appellation: 'Pauillac',
            grapes: ['Cabernet Sauvignon'],
            elevageType: 'barrique',
            elevageMois: 18,
            barrelAging: '18 mois 80% barriques neuves',
            rating: 9.2,
            at: refDate.subtract(Duration(days: 5 + i * 5)),
          ),
      ];
      const profilAversionBois = TasteProfile(
        id: 'p',
        name: 'Moi',
        isPrimary: true,
        dislikedCharacteristics: ['Trop boisé'],
      );
      final mAv = ModelePalaisV3.entrainer(profil: profilAversionBois, journal: rougesBoises, maintenant: refDate);
      final resRougeBoise = mAv.evaluerWine(rougesBoises.first.enVin, le: refDate)!;
      final resBlancBoise = mAv.evaluerWine(meursaultWine, le: refDate)!;
      expect(resRougeBoise.raisons.any((r) => r.phrase.contains('boisé')), isFalse);
      expect(resBlancBoise.raisons.any((r) => r.phrase.contains('boisé') && r.points < 0), isTrue);

      // 4. Non-pooling du boisé inter-familles : aimer des rouges boisés ne déplace pas le prior bois des blancs.
      expect(mAv.priorAxe(FamilleV3.blancSec, AxesDuPalais.boise),
          neutreDeFamilleV3(FamilleV3.blancSec, AxesDuPalais.boise));

      // 5. Snapshot obsolète (oak non sûr = 3.0) n'écrase pas une fiche vin enrichie en barrique 16 mois.
      final degSnapshotAncien = TastingEntry(
        id: 'snap1',
        wineId: 'w_snap',
        wineName: 'Bierzo Barrique',
        wineType: 'red',
        country: 'Espagne',
        region: 'Bierzo',
        grapes: const [Grape(name: 'Mencía')],
        elevageType: 'barrique',
        elevageMois: 16,
        rating: 8.5,
        ratingScale: 10,
        consumedAt: refDate,
        wineVectorSnapshot: const {
          'famille': 'rouge',
          'axes': {'oak': 3.0, 'body': 7.0, 'tannin': 6.5, 'acidity': 5.5, 'evolution': 5.0, 'sweetness': 0.3},
          'surs': ['evolution'],
        },
      );
      final vecCorrige = VecteurVinV3.depuisDegustation(degSnapshotAncien)!;
      expect(vecCorrige.boise, greaterThanOrEqualTo(6.0));
    });

    test('V4 Vague 3 · CritiqueJumeau, Contexte (Apéro/Table/Découverte) & Auto-calibration', () {
      Langue.code = 'fr';
      final journalBase = [
        _entry(
          id: 'j1',
          name: 'Meursault Les Narvaux',
          type: 'white',
          appellation: 'Meursault',
          grapes: ['Chardonnay'],
          elevageType: 'barrique',
          elevageMois: 16,
          rating: 7.4,
          at: refDate.subtract(const Duration(days: 20)),
        ),
        _entry(
          id: 'j2',
          name: 'Chablis 1er Cru',
          type: 'white',
          appellation: 'Chablis',
          grapes: ['Chardonnay'],
          elevageType: 'inox',
          elevageMois: 8,
          rating: 7.6,
          at: refDate.subtract(const Duration(days: 15)),
        ),
        _entry(
          id: 'j2b',
          name: 'Bourgogne Blanc Générique',
          type: 'white',
          appellation: 'Bourgogne',
          grapes: ['Chardonnay'],
          elevageType: 'barrique',
          elevageMois: 10,
          rating: 5.8,
          at: refDate.subtract(const Duration(days: 12)),
        ),
        _entry(
          id: 'j3',
          name: 'Pauillac Grand Cru',
          type: 'red',
          region: 'Bordeaux',
          appellation: 'Pauillac',
          grapes: ['Cabernet Sauvignon'],
          elevageType: 'barrique',
          elevageMois: 18,
          rating: 8.8,
          at: refDate.subtract(const Duration(days: 10)),
        ),
      ];

      // 1. Critique Jumeau départage 2 Meursault au profil sensoriel identique.
      const jumeauRvf = AffiniteCritique(
        critique: 'La Revue du vin de France',
        spearmanRho: 0.85,
        vinsCommuns: 10,
      );
      final mJumeau = ModelePalaisV3.entrainer(
        journal: journalBase,
        critiquesJumeaux: const [jumeauRvf],
        maintenant: refDate,
      );
      const meursaultGrand = Wine(
        id: 'm_grand',
        name: 'Meursault Les Perrières',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        appellation: 'Meursault',
        grapes: [Grape(name: 'Chardonnay')],
        elevageType: 'barrique',
        elevageMois: 16,
        vintage: 2021,
        criticScores: [CriticScore(source: 'RVF', score: '96/100')],
      );
      const meursaultModeste = Wine(
        id: 'm_modeste',
        name: 'Meursault Générique',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        appellation: 'Meursault',
        grapes: [Grape(name: 'Chardonnay')],
        elevageType: 'barrique',
        elevageMois: 16,
        vintage: 2021,
        criticScores: [CriticScore(source: 'RVF', score: '83/100')],
      );
      final rGrand = mJumeau.evaluerWine(meursaultGrand, le: refDate)!;
      final rModeste = mJumeau.evaluerWine(meursaultModeste, le: refDate)!;
      expect(rGrand.score, greaterThan(rModeste.score + 5));
      expect(rGrand.raisons.any((r) => r.phrase.contains('critique jumeau')), isTrue);
      // Invariant exact préservé avec CritiqueJumeau :
      expect(rGrand.baseDepart + rGrand.raisons.fold<double>(0, (s, r) => s + r.points), closeTo(rGrand.brut, 1e-9));

      // 2. Contexte Apéro vs À table vs Découverte.
      final chablis = journalBase[1].enVin;
      final pauillac = journalBase[2].enVin;
      final chabApero = mJumeau.evaluerWine(chablis, le: refDate, contexte: ContexteDegustation.aperitif)!;
      final pauApero = mJumeau.evaluerWine(pauillac, le: refDate, contexte: ContexteDegustation.aperitif)!;
      final pauTable = mJumeau.evaluerWine(pauillac, le: refDate, contexte: ContexteDegustation.table)!;
      expect(chabApero.score, greaterThan(pauApero.score));
      expect(pauTable.score, greaterThan(pauApero.score));
      expect(chabApero.raisons.any((r) => r.phrase.contains('apéritif')), isTrue);

      const sauternes = Wine(
        id: 'saut_ucb',
        name: 'Château Climens',
        type: 'dessert',
        country: 'France',
        region: 'Bordeaux',
        appellation: 'Barsac',
        vintage: 2019,
      );
      final sNeutre = mJumeau.evaluerWine(sauternes, le: refDate)!;
      final sDecouv = mJumeau.evaluerWine(sauternes, le: refDate, contexte: ContexteDegustation.decouverte)!;
      expect(sDecouv.score, greaterThan(sNeutre.score));
      expect(sDecouv.raisons.any((r) => r.phrase.contains('découverte')), isTrue);

      // 3. Auto-calibration sur predicted_match_score : corrige un biais optimiste systématique dès n >= 10.
      final journalOptimiste = [
        for (var i = 0; i < 12; i++)
          TastingEntry(
            id: 'ac_$i',
            wineId: 'w_ac_$i',
            wineName: 'Vin $i',
            wineType: 'red',
            region: 'Bordeaux',
            rating: i < 6 ? 8.5 : 5.0,
            ratingScale: 10,
            predictedMatchScore: 90.0, // modèle trop optimiste : prédisait 90 %, aimé 50 %
            consumedAt: refDate.subtract(Duration(days: i + 1)),
          ),
      ];
      final autoCal = AutoCalibrationPalais.calculer(journalOptimiste, seuilAime: 7.0);
      expect(autoCal.estAffichee, isTrue);
      expect(autoCal.estActive, isTrue);
      expect(autoCal.nbRecommandesForts, 12);
      expect(autoCal.nbRecommandesAimes, 6);
      expect(autoCal.tauxReussiteRecommandes, closeTo(0.50, 1e-6));
      expect(autoCal.biaisLogOdds, lessThan(-0.15));
    });

    test('Journal réel local (optionnel via CHATMELIER_LOCAL_JOURNAL_JSON, jamais commité)', () {
      final path = Platform.environment['CHATMELIER_LOCAL_JOURNAL_JSON'];
      if (path == null || path.isEmpty || !File(path).existsSync()) {
        return; // Ignoré proprement en CI / sans fichier local.
      }
      double? asDouble(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
      int? asInt(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

      final rawList = jsonDecode(File(path).readAsStringSync()) as List<dynamic>;
      final journal = <TastingEntry>[];
      for (final item in rawList) {
        final m = Map<String, dynamic>.from(item as Map);
        final rating = asDouble(m['rating']);
        if (rating == null || m['fault'] != null) continue;
        final rawGrapes = m['grapes'];
        final grapes = <Grape>[
          if (rawGrapes is List)
            for (final g in rawGrapes)
              if (Grape.fromJson(g) case final x when x.name.trim().isNotEmpty) x,
        ];
        journal.add(TastingEntry(
          id: m['id'].toString(),
          wineId: (m['wine_id'] ?? '').toString(),
          bottleId: m['bottle_id']?.toString(),
          wineName: m['wine_name']?.toString(),
          producer: m['producer']?.toString(),
          cuveeParcel: m['cuvee_parcel']?.toString(),
          vintage: asInt(m['vintage']),
          wineType: m['wine_type']?.toString(),
          country: m['country']?.toString(),
          region: m['region']?.toString(),
          subRegion: m['sub_region']?.toString(),
          appellation: m['appellation']?.toString(),
          classification: m['classification']?.toString(),
          alcoholPct: asDouble(m['alcohol_pct']),
          grapes: grapes,
          cepages: [for (final g in grapes) g.name],
          notesDeLaFiche: m['wine_tasting_notes']?.toString(),
          barrelAging: m['barrel_aging']?.toString(),
          elevageType: m['elevage_type']?.toString(),
          elevageMois: asInt(m['elevage_months']),
          rating: rating,
          ratingScale: asInt(m['rating_scale']) ?? 10,
          isFavorite: m['is_favorite'] == true,
          isBlind: m['is_blind'] == true,
          tastingNotes: m['tasting_notes']?.toString(),
          foodPaired: m['food_paired']?.toString(),
          sensorySignals: m['sensory_signals'] is Map ? Map<String, dynamic>.from(m['sensory_signals'] as Map) : null,
          predictedMatchScore: asDouble(m['predicted_match_score']),
          wineVectorSnapshot:
              m['wine_vector_snapshot'] is Map ? Map<String, dynamic>.from(m['wine_vector_snapshot'] as Map) : null,
          surpriseReason: m['surprise_reason']?.toString(),
          wineSensoryVector: m['sensory_vector'] is Map
              ? {
                  for (final e in (m['sensory_vector'] as Map).entries)
                    if (asDouble(e.value) case final val?) e.key.toString(): val,
                }
              : null,
          wineStyleTags: m['style_tags'] is List ? [for (final s in m['style_tags'] as List) s.toString()] : const [],
          consumedAt: DateTime.tryParse('${m['consumed_at'] ?? ''}') ?? refDate,
        ));
      }

      final cellarPath = Platform.environment['CHATMELIER_LOCAL_CELLAR_JSON'];
      final cave = <Bottle>[];
      if (cellarPath != null && cellarPath.isNotEmpty && File(cellarPath).existsSync()) {
        final rawCellar = jsonDecode(File(cellarPath).readAsStringSync()) as List<dynamic>;
        for (final item in rawCellar) {
          final m = Map<String, dynamic>.from(item as Map);
          final rawGrapes = m['grapes'];
          final grapes = <Grape>[
            if (rawGrapes is List)
              for (final g in rawGrapes)
                if (Grape.fromJson(g) case final x when x.name.trim().isNotEmpty) x,
          ];
          cave.add(Bottle(
            id: m['id'].toString(),
            cellarId: 'local_cellar',
            wineId: m['wine_id'].toString(),
            addedBy: 'local_owner',
            ownerId: 'local_owner',
            createdAt: refDate,
            quantity: asInt(m['quantity']) ?? 1,
            status: 'in_cellar',
            sourceType: m['source_type']?.toString(),
            wine: Wine(
              id: m['wine_id'].toString(),
              name: (m['wine_name'] ?? '').toString(),
              producer: m['producer']?.toString(),
              cuveeParcel: m['cuvee_parcel']?.toString(),
              vintage: asInt(m['vintage']),
              type: (m['wine_type'] ?? 'red').toString(),
              country: (m['country'] ?? '').toString(),
              region: (m['region'] ?? '').toString(),
              subRegion: m['sub_region']?.toString(),
              appellation: m['appellation']?.toString(),
              classification: m['classification']?.toString(),
              alcoholPct: asDouble(m['alcohol_pct']),
              grapes: grapes,
              barrelAging: m['barrel_aging']?.toString(),
              elevageType: m['elevage_type']?.toString(),
              elevageMois: asInt(m['elevage_months']),
              sensoryVector: m['sensory_vector'] is Map
                  ? {
                      for (final e in (m['sensory_vector'] as Map).entries)
                        if (asDouble(e.value) case final val?) e.key.toString(): val,
                    }
                  : null,
              styleTags: m['style_tags'] is List ? [for (final s in m['style_tags'] as List) s.toString()] : const [],
            ),
          ));
        }
      }

      final looPts = _evaluerLoo(journal, seuilAime: 7.0, cave: cave, refDate: refDate);
      final wfPts = _evaluerWalkForward(journal, seuilAime: 7.0, cave: cave);
      final mLoo = _calculerMetriques(looPts);
      final mWf = _calculerMetriques(wfPts);

      // ignore: avoid_print
      print('[BENCH REAL LOO] $mLoo');
      // ignore: avoid_print
      print('[BENCH REAL WALK-FORWARD] $mWf');

      // Afficher les 6 plus gros écarts LOO pour diagnostic ciblé.
      final sortedMisses = [...looPts]
        ..sort((a, b) => ((b.aime ? 1.0 : 0.0) - b.prob).abs().compareTo(((a.aime ? 1.0 : 0.0) - a.prob).abs()));
      // ignore: avoid_print
      print('[BENCH REAL WORST LOO MISSES]');
      for (final p in sortedMisses.take(8)) {
        // ignore: avoid_print
        print('  ${p.label} | actual=${p.noteReelle}/10 (aime=${p.aime}) | pred=${(p.prob * 100).round()}% | notePred=${p.notePredite} | conf=${(p.confiance * 100).round()}%');
      }

      if (Platform.environment['CHATMELIER_LOCAL_PROFILE_REPORT'] == '1') {
        Langue.code = 'fr';
        final vinsParId = <String, Wine>{
          for (final b in cave)
            if (b.wine != null) b.wine!.id: b.wine!,
          for (final e in journal) e.wineId: e.enVin,
        };
        final critiques = CritiqueJumeau.analyser(journal: journal, vinsParId: vinsParId);
        final modeleComplet = ModelePalaisV3.entrainer(
          journal: journal,
          bouteillesCave: cave,
          critiquesJumeaux: critiques,
          maintenant: refDate,
        );
        // ignore: avoid_print
        print('\n=== PROFIL RÉEL V4 ===');
        // ignore: avoid_print
        print('Calibration: mu=${modeleComplet.calibration.muU.toStringAsFixed(2)}, '
            'seuilAime=${modeleComplet.calibration.seuilAime.toStringAsFixed(2)}, '
            'tauxBase=${(modeleComplet.calibration.tauxAimeBase * 100).round()}%');
        // ignore: avoid_print
        print('AutoCal: suivies=${modeleComplet.autoCalibration.nbPredictionsSuivies}, '
            'forts=${modeleComplet.autoCalibration.nbRecommandesAimes}/${modeleComplet.autoCalibration.nbRecommandesForts}, '
            'active=${modeleComplet.autoCalibration.estActive}');
        // ignore: avoid_print
        print('Critiques jumeaux: ${critiques.where((c) => c.estJumeau).map((c) => "${c.critique} (rho=${c.spearmanRho}, n=${c.vinsCommuns})").toList()}');
        for (final f in FamilleV3.values) {
          final n = modeleComplet.comptesParFamille[f] ?? 0;
          final poles = modeleComplet.polesDeFamille(f);
          final base = (modeleComplet.tauxBasePourFamille(f) * 100).round();
          if (n == 0 && poles.isEmpty) continue;
          // ignore: avoid_print
          print('  Famille ${f.nom} (n=$n, base=$base%): ${poles.length} pôle(s)');
          for (final p in poles) {
            // ignore: avoid_print
            print('    - ${p.libelle} (n=${p.nbVins}, bois=${p.centre.boise.toStringAsFixed(1)}, '
                'fraich=${p.centre.fraicheur.toStringAsFixed(1)}, corps=${p.centre.corps.toStringAsFixed(1)}'
                '${f == FamilleV3.rouge ? ", tan=${p.centre.tanins.toStringAsFixed(1)}" : ""}) '
                'ex: ${p.exemples.join(" · ")}');
          }
        }
        // ignore: avoid_print
        print('\n=== EXEMPLES CONCRETS DE VINS (Classique | Apéro | À table | Découverte) ===');
        final exemples = <Wine>[
          const Wine(id: 'ex1', name: 'Chablis 1er Cru Montée de Tonnerre', producer: 'Domaine Raveneau', type: 'white', country: 'France', region: 'Bourgogne', appellation: 'Chablis', grapes: [Grape(name: 'Chardonnay')], elevageType: 'inox', elevageMois: 10, vintage: 2022),
          const Wine(id: 'ex2', name: 'Meursault Les Narvaux', producer: 'Domaine Vincent Girardin', type: 'white', country: 'France', region: 'Bourgogne', appellation: 'Meursault', grapes: [Grape(name: 'Chardonnay')], elevageType: 'barrique', elevageMois: 16, vintage: 2021),
          const Wine(id: 'ex3', name: 'Napa Valley Rich Chardonnay', producer: 'Rombauer', type: 'white', country: 'États-Unis', region: 'Californie', appellation: 'Carneros', grapes: [Grape(name: 'Chardonnay')], elevageType: 'barrique', elevageMois: 14, barrelAging: '14 mois 100% barriques neuves chêne américain toasté vanille', alcoholPct: 14.7, vintage: 2023),
          const Wine(id: 'ex4', name: 'Sancerre Les Monts Damnés', producer: 'François Cotat', type: 'white', country: 'France', region: 'Val de Loire', appellation: 'Sancerre', grapes: [Grape(name: 'Sauvignon Blanc')], elevageType: 'inox', elevageMois: 8, vintage: 2023),
          const Wine(id: 'ex5', name: 'Bandol Rouge Classique', producer: 'Domaine Tempier', type: 'red', country: 'France', region: 'Provence', appellation: 'Bandol', grapes: [Grape(name: 'Mourvèdre'), Grape(name: 'Grenache')], elevageType: 'foudre', elevageMois: 18, barrelAging: '18 mois en vieux foudres de chêne', vintage: 2021),
          const Wine(id: 'ex6', name: 'Côte-Rôtie Classique', producer: 'Domaine Jamet', type: 'red', country: 'France', region: 'Vallée du Rhône', appellation: 'Côte-Rôtie', grapes: [Grape(name: 'Syrah')], elevageType: 'barrique', elevageMois: 22, barrelAging: '22 mois en demi-muids et vieilles barriques (15% bois neuf)', vintage: 2020),
          const Wine(id: 'ex7', name: 'Napa Cabernet Oak Bomb', producer: 'Caymus', type: 'red', country: 'États-Unis', region: 'Californie', appellation: 'Napa Valley', grapes: [Grape(name: 'Cabernet Sauvignon')], elevageType: 'barrique', elevageMois: 20, barrelAging: '20 mois 100% barriques neuves chêne américain vanille toastée', alcoholPct: 15.2, vintage: 2022),
          const Wine(id: 'ex8', name: 'Côtes de Provence Rosé', producer: 'Château Minuty', type: 'rose', country: 'France', region: 'Provence', appellation: 'Côtes de Provence', grapes: [Grape(name: 'Grenache'), Grape(name: 'Cinsault')], elevageType: 'inox', elevageMois: 4, vintage: 2025),
          const Wine(id: 'ex9', name: 'Rioja Rosado Gran Reserva', producer: 'López de Heredia Viña Tondonia', type: 'rose', country: 'Espagne', region: 'Rioja', appellation: 'Rioja', grapes: [Grape(name: 'Garnacha'), Grape(name: 'Tempranillo')], elevageType: 'barrique', elevageMois: 48, vintage: 2015),
          const Wine(id: 'ex10', name: 'Champagne Extra Brut Blanc de Blancs', producer: 'Agrapart', type: 'sparkling', country: 'France', region: 'Champagne', appellation: 'Champagne', grapes: [Grape(name: 'Chardonnay')], vintage: 2020),
          const Wine(id: 'ex11', name: 'Sauternes 1er Cru Classé', producer: 'Château Rieussec', type: 'dessert', country: 'France', region: 'Bordeaux', appellation: 'Sauternes', grapes: [Grape(name: 'Sémillon'), Grape(name: 'Sauvignon Blanc')], vintage: 2019),
        ];
        for (final w in exemples) {
          final rN = modeleComplet.evaluerWine(w, le: refDate)!;
          final eN = rN.versExplicationDuScore();
          final rA = modeleComplet.evaluerWine(w, le: refDate, contexte: ContexteDegustation.aperitif)!;
          final rT = modeleComplet.evaluerWine(w, le: refDate, contexte: ContexteDegustation.table)!;
          final rD = modeleComplet.evaluerWine(w, le: refDate, contexte: ContexteDegustation.decouverte)!;
          final topR = rN.raisons.take(2).map((r) => '${r.phrase} (${r.points >= 0 ? "+" : ""}${r.points.toStringAsFixed(1)})').join(' ; ');
          // ignore: avoid_print
          print('  ${w.name} (${w.type}) => ${eN.scoreAffiche} [central=${rN.score.round()}%, note~${rN.notePredite}, conf=${(rN.confiance * 100).round()}%, badge=${eN.badgeFiabilite}] '
              '| Apéro=${rA.score.round()}% | Table=${rT.score.round()}% | Découv=${rD.score.round()}% '
              '| Raisons: $topR');
        }
        // Top 5 et Bottom 5 de sa propre cave !
        final scoresCave = <(Bottle, ResultatV3)>[];
        for (final b in cave) {
          final w = b.wine;
          if (w == null) continue;
          final r = modeleComplet.evaluerWine(w, le: refDate);
          if (r != null) scoresCave.add((b, r));
        }
        scoresCave.sort((a, b) => b.$2.score.compareTo(a.$2.score));
        // ignore: avoid_print
        print('\n=== TOP 6 DE TA CAVE (V4) ===');
        for (final (b, r) in scoresCave.take(6)) {
          final e = r.versExplicationDuScore();
          // ignore: avoid_print
          print('  ${b.wine!.name} (${b.wine!.producer ?? ""}, ${b.wine!.vintage ?? ""}, ${b.wine!.type}) => ${e.scoreAffiche} (note~${r.notePredite}, badge=${e.badgeFiabilite})');
        }
        // ignore: avoid_print
        print('\n=== PLUS INCERTAINS / DÉCOUVERTES DE TA CAVE (V4) ===');
        final incertains = [...scoresCave]..sort((a, b) => a.$2.confiance.compareTo(b.$2.confiance));
        for (final (b, r) in incertains.take(6)) {
          final e = r.versExplicationDuScore();
          // ignore: avoid_print
          print('  ${b.wine!.name} (${b.wine!.producer ?? ""}, ${b.wine!.type}) => ${e.scoreAffiche} (central=${r.score.round()}%, conf=${(r.confiance * 100).round()}%, badge=${e.badgeFiabilite})');
        }
      }
      expect(looPts.length, greaterThan(15));
    });
  });
}
