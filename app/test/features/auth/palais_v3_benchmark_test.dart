import 'dart:math' as math;

import 'package:chatmelier/features/auth/domain/aversion.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/v3/bradley_terry.dart';
import 'package:chatmelier/features/auth/domain/v3/calibration_utilisateur.dart';
import 'package:chatmelier/features/auth/domain/v3/cold_start_v3.dart';
import 'package:chatmelier/features/auth/domain/v3/consensus_nash.dart';
import 'package:chatmelier/features/auth/domain/v3/critique_jumeau.dart';
import 'package:chatmelier/features/auth/domain/v3/familles_v3.dart';
import 'package:chatmelier/features/auth/domain/v3/modele_palais_v3.dart';
import 'package:chatmelier/features/auth/domain/v3/signatures_stylistiques.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final refDate = DateTime(2026, 12, 1);

  tearDown(() => Langue.code = 'fr');

  TastingEntry entry({
    required String id,
    required String name,
    String wineType = 'red',
    String? producer,
    String? region,
    String? appellation,
    int? vintage = 2021,
    List<String> cepages = const [],
    double? rating = 8.0,
    bool isBlind = false,
    bool isFavorite = false,
    String? fault,
    String? surpriseReason,
    double? alcoholPct,
    DateTime? consumedAt,
    Map<String, dynamic>? sensorySignals,
    Map<String, double>? axesSnapshot,
    String? familleSnapshot,
    String? notes,
  }) {
    return TastingEntry(
      id: id,
      wineId: 'wine_$id',
      wineName: name,
      producer: producer,
      vintage: vintage,
      region: region,
      appellation: appellation,
      wineType: wineType,
      cepages: cepages,
      alcoholPct: alcoholPct,
      rating: rating,
      ratingScale: 10,
      isBlind: isBlind,
      isFavorite: isFavorite,
      fault: fault,
      surpriseReason: surpriseReason,
      tastingNotes: notes,
      consumedAt: consumedAt ?? refDate,
      sensorySignals: sensorySignals,
      wineVectorSnapshot: axesSnapshot == null
          ? null
          : {
              'famille': familleSnapshot ?? (wineType == 'red' ? 'rouge' : 'blanc_sec'),
              'axes': axesSnapshot,
            },
    );
  }

  MenuWine menuWine({
    required String id,
    required String name,
    String producer = 'Domaine',
    String wineType = 'white',
    String? region,
    String? appellation,
    List<String> grapes = const [],
    double acidity = 6.0,
    double sweetness = 1.0,
    double body = 5.5,
    double tannins = 0.0,
    double oak = 3.0,
    double butteriness = 0.0,
    int? vintage = 2022,
    double? alcoholPct,
    List<String> styleTags = const [],
    List<String> tags = const [],
  }) {
    return MenuWine(
      id: id,
      name: name,
      producer: producer,
      vintage: vintage,
      wineType: wineType,
      region: region,
      appellation: appellation,
      grapes: grapes,
      alcoholPct: alcoholPct,
      styleTags: styleTags,
      tags: tags,
      metrics: MenuWineRadarMetrics(
        tannins: tannins,
        acidity: acidity,
        body: body,
        oak: oak,
        sweetness: sweetness,
        butteriness: butteriness,
      ),
    );
  }

  group('1. Familles V3 & Partial Pooling', () {
    test('T1 · classification des 4 familles et exclusion des spiritueux', () {
      expect(familleV3De('white', appellation: 'Champagne', nom: 'Blanc de Blancs'), FamilleV3.bulles);
      expect(familleV3De('sparkling', nom: 'Crémant de Loire'), FamilleV3.bulles);
      expect(familleV3De('white', appellation: 'Sauternes', nom: 'Château Rieussec'), FamilleV3.doux);
      expect(familleV3De('fortified', appellation: 'Banyuls', nom: 'Rimage'), FamilleV3.doux);
      expect(familleV3De('white', appellation: 'Chablis', nom: 'Chablis 1er Cru'), FamilleV3.blancSec);
      expect(familleV3De('rose', appellation: 'Côtes de Provence'), FamilleV3.rose);
      expect(familleV3De('red', appellation: 'Pauillac'), FamilleV3.rouge);
      expect(familleV3De('whisky', nom: 'Lagavulin 16'), isNull);
      expect(familleV3De('spirit', nom: 'Gin'), isNull);
    });

    test('T2 · Sauternes adorés (9,5/10) n\'abîment pas le profil des Chablis secs', () {
      final journal = [
        for (var i = 0; i < 5; i++)
          entry(
            id: 'saut_$i',
            name: 'Château Sauternes $i',
            wineType: 'dessert',
            appellation: 'Sauternes',
            region: 'Bordeaux',
            rating: 9.5,
            familleSnapshot: 'doux',
            axesSnapshot: const {
              'acidity': 6.5,
              'sweetness': 8.8,
              'body': 8.0,
              'oak': 5.0,
              'evolution': 6.0,
            },
          ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      expect(modele.comptesParFamille[FamilleV3.doux], 5);
      expect(modele.comptesParFamille[FamilleV3.blancSec], 0);
      // La douceur n'est jamais partagée : le prior douceur de blancSec reste sec (1.0).
      expect(modele.priorAxe(FamilleV3.blancSec, AxesDuPalais.douceur), 1.0);

      final chablis = menuWine(
        id: 'chablis',
        name: 'Chablis Premier Cru',
        wineType: 'white',
        appellation: 'Chablis',
        acidity: 8.5,
        sweetness: 0.5,
        body: 4.5,
        oak: 1.5,
      );
      final res = modele.evaluerMenuWine(chablis, le: refDate)!;
      expect(res.score, greaterThanOrEqualTo(68));
    });

    test('T3 · partial pooling : alpha exact sur axes transversaux, jamais sur tanins/douceur', () {
      expect(PartialPoolingV3.alpha(0), closeTo(0.35, 1e-6));
      expect(PartialPoolingV3.alpha(1), closeTo(0.233333, 1e-4));
      expect(PartialPoolingV3.alpha(2), closeTo(0.116667, 1e-4));
      expect(PartialPoolingV3.alpha(3), 0.0);
      expect(PartialPoolingV3.alpha(10), 0.0);

      // Axe transversal (fraîcheur) sur bulles à n_f = 0 avec moyenne globale 8.0 :
      final priorFrais = PartialPoolingV3.priorPour(
        famille: FamilleV3.bulles,
        axe: AxesDuPalais.fraicheur,
        nFamille: 0,
        moyenneGlobaleAutresFamilles: 9.0,
      );
      expect(priorFrais, closeTo(0.65 * 7.8 + 0.35 * 9.0, 1e-6));

      // Douceur et tanins : jamais partagés même à n_f = 0 !
      expect(
        PartialPoolingV3.priorPour(
          famille: FamilleV3.blancSec,
          axe: AxesDuPalais.douceur,
          nFamille: 0,
          moyenneGlobaleAutresFamilles: 9.0,
        ),
        neutreDeFamilleV3(FamilleV3.blancSec, AxesDuPalais.douceur),
      );
      expect(
        PartialPoolingV3.priorPour(
          famille: FamilleV3.rouge,
          axe: AxesDuPalais.tanins,
          nFamille: 0,
          moyenneGlobaleAutresFamilles: 9.0,
        ),
        neutreDeFamilleV3(FamilleV3.rouge, AxesDuPalais.tanins),
      );
    });

    test('T4 · ongletsVisibles débloque Bulles et Doux à partir de 2 dégustations', () {
      expect(ongletsVisibles(const {FamilleV3.rouge: 5, FamilleV3.bulles: 1, FamilleV3.doux: 0}),
          [FamilleV3.rouge, FamilleV3.blancSec]);
      expect(ongletsVisibles(const {FamilleV3.bulles: 2, FamilleV3.doux: 1}),
          [FamilleV3.rouge, FamilleV3.blancSec, FamilleV3.bulles]);
      expect(ongletsVisibles(const {FamilleV3.bulles: 2, FamilleV3.doux: 3}),
          [FamilleV3.rouge, FamilleV3.blancSec, FamilleV3.bulles, FamilleV3.doux]);
    });
  });

  group('2. Calibration personnelle & Pondération', () {
    test('T5 · noteur sévère (moy 6,2) vs noteur généreux (moy 8,6) : z-scores cohérents', () {
      final journalSevere = [
        for (var i = 0; i < 12; i++) entry(id: 's$i', name: 'Vin $i', rating: i.isEven ? 5.6 : 6.8),
      ];
      final journalGenereux = [
        for (var i = 0; i < 12; i++) entry(id: 'g$i', name: 'Vin $i', rating: i.isEven ? 8.2 : 9.0),
      ];
      final calSevere = CalibrationUtilisateur.calculer(journalSevere);
      final calGenereux = CalibrationUtilisateur.calculer(journalGenereux);

      expect(calSevere.muU, lessThan(6.6));
      expect(calGenereux.muU, greaterThan(8.0));
      // Un 7,5/10 est un très bon vin chez le sévère, et décevant chez le généreux !
      expect(calSevere.zScore(7.5), greaterThan(0.8));
      expect(calGenereux.zScore(7.5), lessThan(-0.5));
    });

    test('T6 · poids temporel (540j), aveugle, favori/racheter, plat conflictuel et surprise', () {
      final base = entry(id: 'b', name: 'Base', consumedAt: refDate);
      final vieux = entry(id: 'v', name: 'Vieux', consumedAt: refDate.subtract(const Duration(days: 540)));
      final aveugle = entry(id: 'a', name: 'Aveugle', isBlind: true, consumedAt: refDate);
      final fav = entry(id: 'f', name: 'Fav', isFavorite: true, consumedAt: refDate);
      final platCrash = entry(
        id: 'p',
        name: 'Plat',
        sensorySignals: const {'accord_plat': 'clashing'},
        consumedAt: refDate,
      );
      final surprisePrix = entry(
        id: 'sp',
        name: 'Prix',
        surpriseReason: 'contexte_prix',
        consumedAt: refDate,
      );

      expect(CalibrationUtilisateur.poidsObservation(base, maintenant: refDate), closeTo(1.0, 1e-6));
      expect(CalibrationUtilisateur.poidsObservation(vieux, maintenant: refDate), closeTo(0.5, 1e-4));
      expect(CalibrationUtilisateur.poidsObservation(aveugle, maintenant: refDate), closeTo(1.30, 1e-6));
      expect(CalibrationUtilisateur.poidsObservation(fav, maintenant: refDate), closeTo(1.25, 1e-6));
      expect(CalibrationUtilisateur.poidsObservation(platCrash, maintenant: refDate), closeTo(0.45, 1e-6));
      expect(CalibrationUtilisateur.poidsObservation(surprisePrix, maintenant: refDate), closeTo(0.35, 1e-6));

      // `racheter == 'yes'` relève le z-score à au moins +0,8.
      final cal = CalibrationUtilisateur.calculer([base]);
      final rachat = entry(id: 'r', name: 'Rachat', rating: 7.0, sensorySignals: const {'racheter': 'yes'});
      expect(cal.zScorePour(rachat), greaterThanOrEqualTo(0.8));
    });

    test('T7 · les bouteilles bouchonnées (fault != null) sont exclues du modèle', () {
      final journal = [
        entry(id: 'ok', name: 'Meursault', wineType: 'white', rating: 9.0),
        entry(id: 'bouchon', name: 'Meursault', wineType: 'white', rating: 1.0, fault: 'cork'),
      ];
      final cal = CalibrationUtilisateur.calculer(journal);
      expect(cal.nombreNotes, 1);
      final m = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      expect(m.nbVraiesDegustations, 1);
    });

    test('T8 · rétraction bayésienne évite la variance nulle sur notes identiques', () {
      final journal = [
        for (var i = 0; i < 6; i++) entry(id: 'id_$i', name: 'Vin $i', rating: 8.0),
      ];
      final cal = CalibrationUtilisateur.calculer(journal);
      expect(cal.sigmaU, greaterThan(0.5));
      expect(cal.zScore(8.0).isFinite, isTrue);
    });
  });

  group('3. Noyau RBF conjoint 6D, 4 interactions & contre-exemples JAR', () {
    test('T9 · Meursault tendu boisé (9) + Chardonnay mou boisé (4) → Puligny >= 80 %, Cal <= 55 %', () {
      final journal = [
        entry(
          id: 'm1',
          name: 'Meursault Les Narvaux',
          wineType: 'white',
          region: 'Bourgogne',
          appellation: 'Meursault',
          cepages: const ['Chardonnay'],
          rating: 9.0,
          familleSnapshot: 'blanc_sec',
          axesSnapshot: const {'acidity': 7.8, 'sweetness': 1.0, 'body': 6.8, 'oak': 7.2, 'evolution': 4.0},
        ),
        entry(
          id: 'c1',
          name: 'Chardonnay Californie',
          wineType: 'white',
          region: 'Californie',
          cepages: const ['Chardonnay'],
          rating: 4.0,
          familleSnapshot: 'blanc_sec',
          axesSnapshot: const {'acidity': 3.2, 'sweetness': 1.8, 'body': 8.2, 'oak': 8.2, 'evolution': 2.5},
        ),
      ];

      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);

      final puligny = menuWine(
        id: 'puligny',
        name: 'Puligny-Montrachet',
        wineType: 'white',
        region: 'Bourgogne',
        appellation: 'Puligny-Montrachet',
        grapes: const ['Chardonnay'],
        acidity: 8.0,
        sweetness: 0.8,
        body: 6.6,
        oak: 7.0,
      );
      final cali = menuWine(
        id: 'cali',
        name: 'Napa Rich Chardonnay',
        wineType: 'white',
        region: 'Californie',
        grapes: const ['Chardonnay'],
        vintage: 2024,
        acidity: 3.2,
        sweetness: 1.8,
        body: 8.2,
        oak: 8.2,
      );

      final resPuligny = modele.evaluerMenuWine(puligny, le: refDate)!;
      final resCali = modele.evaluerMenuWine(cali, le: refDate)!;

      expect(resPuligny.score, greaterThanOrEqualTo(80.0));
      expect(resCali.score, lessThanOrEqualTo(55.0));
      expect(resPuligny.raisons.any((r) => r.phrase.contains('Meursault')), isTrue);
    });

    test('T10 · invariant exact d\'explicabilité : 70 + sum(raisons) == brut', () {
      final journal = [
        entry(
          id: 'sj1',
          name: 'Saint-Joseph',
          vintage: 2021,
          wineType: 'red',
          region: 'Rhône',
          appellation: 'Saint-Joseph',
          producer: 'Domaine Gonon',
          cepages: const ['Syrah'],
          rating: 9.0,
          familleSnapshot: 'rouge',
          axesSnapshot: const {'acidity': 6.8, 'sweetness': 0.5, 'body': 7.0, 'tannin': 6.5, 'oak': 5.0, 'evolution': 4.0},
        ),
        entry(
          id: 'sj2',
          name: 'Saint-Joseph',
          vintage: 2020,
          wineType: 'red',
          region: 'Rhône',
          appellation: 'Saint-Joseph',
          producer: 'Domaine Gonon',
          cepages: const ['Syrah'],
          rating: 8.8,
          familleSnapshot: 'rouge',
          axesSnapshot: const {'acidity': 6.7, 'sweetness': 0.5, 'body': 7.1, 'tannin': 6.6, 'oak': 5.0, 'evolution': 4.5},
        ),
      ];
      const profil = TasteProfile(
        id: 'p',
        name: 'Moi',
        isPrimary: true,
        dislikedCharacteristics: ['Trop sucré'],
      );
      final modele = ModelePalaisV3.entrainer(profil: profil, journal: journal, maintenant: refDate);
      final candidat = menuWine(
        id: 'cr',
        name: 'Côte-Rôtie',
        producer: 'Domaine Gonon',
        wineType: 'red',
        region: 'Rhône',
        appellation: 'Côte-Rôtie',
        grapes: const ['Syrah'],
        acidity: 6.6,
        sweetness: 0.5,
        body: 7.2,
        tannins: 6.8,
        oak: 5.2,
      );
      final res = modele.evaluerMenuWine(candidat, le: refDate)!;
      final somme = res.baseDepart + res.raisons.fold<double>(0.0, (s, r) => s + r.points);
      expect(somme, closeTo(res.brut, 1e-9));
      expect(res.score, res.brut.clamp(ModelePalaisV3.plancher, ModelePalaisV3.plafond).roundToDouble());
      expect(res.raisons.any((r) => r.phrase.contains('Saint-Joseph')), isTrue);
    });

    test('T11 · 4 termes d\'équilibre (sucre_mou, bois_lourd, tanin_vert, corps_mou)', () {
      final blancMou = VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 2.5,
        douceur: 7.0,
        corps: 8.5,
        boise: 8.5,
        evolution: 1.5,
      );
      final t = ModelePalaisV3.termesEquilibre(blancMou);
      expect(t[0], greaterThan(0.25)); // sucre_mou
      expect(t[1], greaterThan(0.35)); // bois_lourd
      expect(t[2], 0.0); // tanin_vert : rouge uniquement
      expect(t[3], greaterThan(0.20)); // corps_mou

      final rougeVert = VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 6.0,
        douceur: 0.5,
        corps: 7.5,
        tanins: 9.0,
        boise: 4.0,
        evolution: 1.0,
      );
      final tr = ModelePalaisV3.termesEquilibre(rougeVert);
      expect(tr[2], greaterThan(0.4)); // tanin_vert actif sur rouge jeune tannique

      // Apprentissage d'une sensibilité négative beta_1 sur bois_lourd :
      final journal = [
        for (var i = 0; i < 4; i++)
          entry(
            id: 'bl_$i',
            name: 'Chardonnay lourd $i',
            wineType: 'white',
            rating: 4.0,
            familleSnapshot: 'blanc_sec',
            axesSnapshot: const {'acidity': 2.5, 'sweetness': 1.5, 'body': 7.5, 'oak': 8.8, 'evolution': 2.0},
          ),
        for (var i = 0; i < 4; i++)
          entry(
            id: 'bt_$i',
            name: 'Meursault tendu $i',
            wineType: 'white',
            rating: 9.0,
            familleSnapshot: 'blanc_sec',
            axesSnapshot: const {'acidity': 7.8, 'sweetness': 0.8, 'body': 6.8, 'oak': 7.2, 'evolution': 4.0},
          ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      expect(modele.betasEquilibre[1], lessThan(0.0));
    });

    test('T12 · contre-exemples virtuels JAR (trop / pas_assez / juste) déplacent le goût', () {
      final sansJar = ModelePalaisV3.entrainer(
        journal: [
          entry(
            id: 'j1',
            name: 'Cahors',
            wineType: 'red',
            rating: 6.5,
            familleSnapshot: 'rouge',
            axesSnapshot: const {'acidity': 5.5, 'sweetness': 0.5, 'body': 7.5, 'tannin': 8.5, 'oak': 5.0, 'evolution': 3.5},
          ),
        ],
        maintenant: refDate,
      );
      final avecTropTanins = ModelePalaisV3.entrainer(
        journal: [
          entry(
            id: 'j1',
            name: 'Cahors',
            wineType: 'red',
            rating: 6.5,
            familleSnapshot: 'rouge',
            axesSnapshot: const {'acidity': 5.5, 'sweetness': 0.5, 'body': 7.5, 'tannin': 8.5, 'oak': 5.0, 'evolution': 3.5},
            sensorySignals: const {
              'v': 1,
              'jugements': {'tannin': 'trop'},
            },
          ),
        ],
        maintenant: refDate,
      );

      final tresTannique = VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 5.5,
        douceur: 0.5,
        corps: 7.5,
        tanins: 8.6,
        boise: 5.0,
        evolution: 3.5,
      );
      final moinsTannique = VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 5.5,
        douceur: 0.5,
        corps: 7.5,
        tanins: 6.5,
        boise: 5.0,
        evolution: 3.5,
      );

      expect(avecTropTanins.evaluer(vecteur: tresTannique).brut,
          lessThan(sansJar.evaluer(vecteur: tresTannique).brut));
      expect(avecTropTanins.evaluer(vecteur: moinsTannique).brut,
          greaterThan(avecTropTanins.evaluer(vecteur: tresTannique).brut));
    });

    test('T13 · estSurprise détecte les forts écarts (>= 2,2 pts) et reste silencieux sinon', () {
      const r = ResultatV3(score: 84, brut: 84, notePredite: 8.3, confiance: 0.7, raisons: []);
      expect(r.estSurprise(5.0), isTrue);
      expect(r.estSurprise(8.0), isFalse);
    });
  });

  group('4. Beta-Binomial (7 signatures, cépages, régions, producteurs)', () {
    test('T14 · 1 mauvais Pinot Noir (3,5/10) après 8 bons Bourgognes ne détruit pas le cépage', () {
      final journal = [
        for (var i = 0; i < 8; i++)
          entry(
            id: 'pn_$i',
            name: 'Gevrey-Chambertin $i',
            wineType: 'red',
            region: 'Bourgogne',
            cepages: const ['Pinot Noir'],
            rating: 8.7,
            familleSnapshot: 'rouge',
            axesSnapshot: const {'acidity': 7.2, 'sweetness': 0.5, 'body': 5.2, 'tannin': 4.8, 'oak': 4.5, 'evolution': 5.0},
          ),
        entry(
          id: 'pn_bad',
          name: 'Pinot Noir décevant',
          wineType: 'red',
          region: 'Bourgogne',
          cepages: const ['Pinot Noir'],
          rating: 3.5,
          familleSnapshot: 'rouge',
          axesSnapshot: const {'acidity': 4.0, 'sweetness': 1.5, 'body': 3.0, 'tannin': 3.0, 'oak': 7.5, 'evolution': 2.0},
        ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      final candidat = menuWine(
        id: 'volnay',
        name: 'Volnay',
        wineType: 'red',
        region: 'Bourgogne',
        grapes: const ['Pinot Noir'],
        acidity: 7.2,
        sweetness: 0.5,
        body: 5.0,
        tannins: 4.5,
        oak: 4.2,
      );
      final res = modele.evaluerMenuWine(candidat, le: refDate)!;
      final raisonPinot = res.raisons.where((r) => r.phrase.contains('Pinot Noir')).firstOrNull;
      expect(raisonPinot, isNotNull);
      expect(raisonPinot!.points, greaterThan(0.0));
      expect(res.score, greaterThanOrEqualTo(78.0));
    });

    test('T15 · extraction et pondération des 7 signatures stylistiques clivantes', () {
      expect(
        SignatureStylistique.depuisVinDeCarte(menuWine(id: '1', name: 'Sancerre', grapes: const ['Sauvignon Blanc'])),
        containsAll([SignatureStylistique.herbaceVegetal, SignatureStylistique.salinMineral]),
      );
      expect(
        SignatureStylistique.depuisVinDeCarte(menuWine(id: '2', name: 'Côte-Rôtie', wineType: 'red', grapes: const ['Syrah'])),
        contains(SignatureStylistique.epicePoivre),
      );
      expect(
        SignatureStylistique.depuisVinDeCarte(menuWine(id: '3', name: 'Meursault', butteriness: 7.5)),
        contains(SignatureStylistique.beurreLacte),
      );
      expect(
        SignatureStylistique.depuisVinDeCarte(menuWine(id: '4', name: 'Condrieu', grapes: const ['Viognier'])),
        contains(SignatureStylistique.floralParfume),
      );
      expect(
        SignatureStylistique.depuisVinDeCarte(menuWine(id: '5', name: 'Vin Orange Nature sans soufre')),
        contains(SignatureStylistique.natureSauvage),
      );
      expect(
        SignatureStylistique.depuisVinDeCarte(
          menuWine(id: '6', name: 'Vieux Barolo', wineType: 'red', tags: const ['sous-bois', 'truffe']),
          evolutionSur10: 8.0,
        ),
        contains(SignatureStylistique.tertiaireSousbois),
      );

      // L'utilisateur adore les blancs salins-minéraux et déteste le floral parfumé :
      final journal = [
        for (var i = 0; i < 4; i++)
          entry(
            id: 'sal_$i',
            name: 'Chablis $i',
            wineType: 'white',
            appellation: 'Chablis',
            rating: 9.0,
            familleSnapshot: 'blanc_sec',
            axesSnapshot: const {'acidity': 8.2, 'sweetness': 0.6, 'body': 4.8, 'oak': 1.5, 'evolution': 3.5},
          ),
        for (var i = 0; i < 4; i++)
          entry(
            id: 'flo_$i',
            name: 'Gewurztraminer $i',
            wineType: 'white',
            cepages: const ['Gewurztraminer'],
            rating: 4.5,
            familleSnapshot: 'blanc_sec',
            axesSnapshot: const {'acidity': 5.0, 'sweetness': 2.5, 'body': 6.5, 'oak': 1.5, 'evolution': 3.0},
          ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      final vecCommun = VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 6.5,
        douceur: 1.0,
        corps: 5.5,
        boise: 2.0,
        evolution: 3.0,
      );
      final rSalin = modele.evaluer(vecteur: vecCommun, signatures: const {SignatureStylistique.salinMineral});
      final rFloral = modele.evaluer(vecteur: vecCommun, signatures: const {SignatureStylistique.floralParfume});
      expect(rSalin.brut, greaterThan(rFloral.brut + 3.0));
    });

    test('T16 · producteur Beta-Binomial inactif à 1 bouteille (N < 1,5), actif dès 2 bouteilles', () {
      final unSeul = ModelePalaisV3.entrainer(
        journal: [
          entry(id: 'p1', name: 'Cuvée A', producer: 'Domaine Roulot', wineType: 'white', rating: 9.5),
        ],
        maintenant: refDate,
      );
      final deux = ModelePalaisV3.entrainer(
        journal: [
          entry(id: 'p1', name: 'Cuvée A', producer: 'Domaine Roulot', wineType: 'white', rating: 9.5),
          entry(id: 'p2', name: 'Cuvée B', producer: 'Domaine Roulot', wineType: 'white', rating: 9.2),
        ],
        maintenant: refDate,
      );
      final vec = VecteurVinV3.depuisAxes(famille: FamilleV3.blancSec);
      expect(unSeul.evaluer(vecteur: vec, producteur: 'Domaine Roulot').raisons.any((r) => r.phrase.contains('Roulot')), isFalse);
      expect(deux.evaluer(vecteur: vec, producteur: 'Domaine Roulot').raisons.any((r) => r.phrase.contains('Roulot')), isTrue);
    });
  });

  group('5. Aversions progressives réversibles', () {
    test('T17 · 4 Barolos adorés (9/10) guérissent progressivement l\'aversion aux tanins', () {
      const profilAvecAversion = TasteProfile(
        id: 'moi',
        name: 'Moi',
        isPrimary: true,
        dislikedCharacteristics: ['Tanins trop râpeux'],
      );
      final sansContradiction = ModelePalaisV3.entrainer(
        profil: profilAvecAversion,
        journal: const [],
        maintenant: refDate,
      );
      final apres4Barolos = ModelePalaisV3.entrainer(
        profil: profilAvecAversion,
        journal: [
          for (var i = 0; i < 4; i++)
            entry(
              id: 'bar_$i',
              name: 'Barolo Riserva $i',
              wineType: 'red',
              region: 'Piémont',
              appellation: 'Barolo',
              cepages: const ['Nebbiolo'],
              rating: 9.2,
              familleSnapshot: 'rouge',
              axesSnapshot: const {'acidity': 8.0, 'sweetness': 0.4, 'body': 7.8, 'tannin': 8.8, 'oak': 5.0, 'evolution': 7.0},
            ),
        ],
        maintenant: refDate,
      );

      final attAvant = sansContradiction.aversions[Aversion.tanins]!;
      final attApres = apres4Barolos.aversions[Aversion.tanins]!;
      expect(attAvant.facteurAttenuation, 1.0);
      expect(attAvant.proposerAssouplissement, isFalse);
      expect(attApres.contradictions, greaterThanOrEqualTo(3.5));
      // Nettement contredite (≥ 3) : elle ne compte plus du tout (12/12).
      expect(attApres.facteurAttenuation, 0.0);
      expect(attApres.proposerAssouplissement, isTrue);
      expect(apres4Barolos.aversionsAAssouplir, hasLength(1));

      final cinquiemeBarolo = menuWine(
        id: 'bar5',
        name: 'Barolo Cannubi',
        wineType: 'red',
        region: 'Piémont',
        appellation: 'Barolo',
        grapes: const ['Nebbiolo'],
        acidity: 8.0,
        sweetness: 0.4,
        body: 7.8,
        tannins: 8.8,
        oak: 5.0,
      );
      final scoreAvant = sansContradiction.evaluerMenuWine(cinquiemeBarolo, le: refDate)!.score;
      final scoreApres = apres4Barolos.evaluerMenuWine(cinquiemeBarolo, le: refDate)!.score;
      expect(scoreApres, greaterThan(scoreAvant + 20.0));
    });

    test('T18 · aversion alcool s\'appuie sur le titre alcoométrique réel', () {
      const profil = TasteProfile(
        id: 'moi',
        name: 'Moi',
        isPrimary: true,
        dislikedCharacteristics: ['Vins trop alcoolisés'],
      );
      final modele = ModelePalaisV3.entrainer(profil: profil, maintenant: refDate);
      final leger = menuWine(id: 'l', name: 'Gamay', wineType: 'red', tannins: 3, alcoholPct: 12.5);
      final fort = menuWine(id: 'f', name: 'Amarone', wineType: 'red', tannins: 3, alcoholPct: 15.5);
      expect(modele.evaluerMenuWine(fort)!.brut, lessThan(modele.evaluerMenuWine(leger)!.brut - 10.0));
    });
  });

  group('6. Cold Start V3 & Bradley-Terry actif', () {
    test('T19 · acquisition active ne répète aucune paire et réduit les variances', () {
      var bt = ModeleBradleyTerry.initial();
      final rouges = ColdStartV3.archetypesPourFamille(FamilleV3.rouge);
      expect(rouges, hasLength(8));
      expect(ColdStartV3.archetypes, hasLength(16));

      final posees = <String>{};
      final traceVar0 = bt.variances.fold<double>(0.0, (s, v) => s + v);
      for (var step = 0; step < 5; step++) {
        final paire = bt.choisirProchainDuel<ArchetypeVinV3>(
          rouges,
          (a) => a.vecteur,
          pairesDejaPosees: posees,
          idDe: (a) => a.id,
        );
        expect(paire, isNotNull);
        final cle = ModeleBradleyTerry.cleDePaire(paire!.$1.id, paire.$2.id);
        expect(posees.add(cle), isTrue, reason: 'aucune paire ne doit être posée deux fois');
        // Choisir systématiquement le vin le plus tannique.
        final gagnant = paire.$1.vecteur.tanins >= paire.$2.vecteur.tanins ? paire.$1 : paire.$2;
        final perdant = identical(gagnant, paire.$1) ? paire.$2 : paire.$1;
        bt = bt.mettreAJour(gagnant.vecteur, perdant.vecteur);
      }
      final traceVarFin = bt.variances.fold<double>(0.0, (s, v) => s + v);
      expect(traceVarFin, lessThan(traceVar0));
      expect(bt.nbDuels, 5);
    });

    test('T20 · convergence Bradley-Terry : 5 duels vers les rouges puissants favorisent Pauillac vs Fleurie', () {
      final rouges = ColdStartV3.archetypesPourFamille(FamilleV3.rouge);
      var bt = ModeleBradleyTerry.initial();
      final comps = <ComparaisonV3>[];
      final posees = <String>{};

      for (var i = 0; i < 5; i++) {
        final p = bt.choisirProchainDuel<ArchetypeVinV3>(
          rouges,
          (a) => a.vecteur,
          pairesDejaPosees: posees,
          idDe: (a) => a.id,
        )!;
        posees.add(ModeleBradleyTerry.cleDePaire(p.$1.id, p.$2.id));
        final g = (p.$1.vecteur.tanins + p.$1.vecteur.corps) >= (p.$2.vecteur.tanins + p.$2.vecteur.corps) ? p.$1 : p.$2;
        final l = identical(g, p.$1) ? p.$2 : p.$1;
        bt = bt.mettreAJour(g.vecteur, l.vecteur);
        comps.add(ComparaisonV3(
          famille: FamilleV3.rouge,
          winnerVector: g.vecteur,
          loserVector: l.vecteur,
          context: 'onboarding_duel',
          createdAt: refDate,
        ));
      }

      final depart = bt.versPalaisDeDepart(FamilleV3.rouge);
      expect(depart[AxesDuPalais.tanins]!, greaterThan(5.3));

      final modele = ModelePalaisV3.entrainer(comparaisons: comps, maintenant: refDate);
      final pauillac = rouges.firstWhere((a) => a.id == 'arch_pauillac').vecteur;
      final fleurie = rouges.firstWhere((a) => a.id == 'arch_fleurie').vecteur;
      expect(modele.evaluer(vecteur: pauillac).score, greaterThan(modele.evaluer(vecteur: fleurie).score));
    });

    test('T21 · 3 repères boissons débutant : bornés à m=1,5, non bloquants, effacés dès 3 dégustations', () {
      const rep = ReperesBoissons(
        cafeChocolat: ReponseCafeChocolat.rejette,
        agrumesPoire: ReponseAgrumesPoire.agrumes,
        cidreThe: ReponseCidreThe.secBrut,
      );
      expect(rep.poidsEffectif(0), closeTo(1.5, 1e-6));
      expect(rep.poidsEffectif(1), closeTo(1.0, 1e-6));
      expect(rep.poidsEffectif(2), closeTo(0.5, 1e-6));
      expect(rep.poidsEffectif(3), 0.0);
      expect(rep.soupconAversionTanins, 0.4);
      expect(rep.priorAxes(FamilleV3.rouge)[AxesDuPalais.tanins], 3.0);
      expect(rep.priorAxes(FamilleV3.blancSec)[AxesDuPalais.fraicheur], 7.0);
      expect(rep.priorAxes(FamilleV3.blancSec)[AxesDuPalais.douceur], 1.0);

      // À 0 dégustation, un rouge souple devance un rouge très tannique (sans bloquer ce dernier sous 50).
      final m0 = ModelePalaisV3.entrainer(reperesBoissons: rep, maintenant: refDate);
      final souple = ColdStartV3.archetypes.firstWhere((a) => a.id == 'arch_fleurie').vecteur;
      final tannique = ColdStartV3.archetypes.firstWhere((a) => a.id == 'arch_barolo').vecteur;
      expect(m0.evaluer(vecteur: souple).score, greaterThan(m0.evaluer(vecteur: tannique).score));
      expect(m0.evaluer(vecteur: tannique).score, greaterThanOrEqualTo(55));
    });

    test('T22 · PriorDeCave exige >= 4 bouteilles non-cadeaux et exclut strictement les cadeaux', () {
      Wine vin(String id, String nom) => Wine(
            id: id,
            name: nom,
            type: 'red',
            country: 'France',
            region: 'Bourgogne',
            appellation: 'Gevrey-Chambertin',
            grapes: const [Grape(name: 'Pinot Noir')],
          );

      Bottle btl(String id, Wine w, {int qty = 1, String? sourceType}) => Bottle(
            id: id,
            cellarId: 'c1',
            wineId: w.id,
            addedBy: 'u1',
            ownerId: 'u1',
            quantity: qty,
            status: 'in_cellar',
            sourceType: sourceType,
            createdAt: refDate,
            wine: w,
          );

      // 6 bouteilles offertes en cadeau → prior inactif !
      final queDesCadeaux = PriorDeCave.depuisBouteilles([
        btl('b1', vin('w1', 'Pauillac'), qty: 6, sourceType: 'gift'),
      ]);
      expect(queDesCadeaux.actif, isFalse);

      // 4 bouteilles achetées → prior actif !
      final achetees = PriorDeCave.depuisBouteilles([
        btl('b2', vin('w2', 'Gevrey'), qty: 2, sourceType: 'purchase'),
        btl('b3', vin('w3', 'Volnay'), qty: 2, sourceType: 'purchase'),
        btl('b4', vin('w4', 'Barolo'), qty: 6, sourceType: 'gift'),
      ]);
      expect(achetees.actif, isTrue);
      expect(achetees.nbBouteillesEligibles, 4);

      // Recherche VinsConnus pour ancrage rapide.
      final ancres = ColdStartV3.rechercherVinsAncres('Margaux');
      expect(ancres, isNotEmpty);
    });
  });

  group('7. Critique Jumeau (Spearman)', () {
    test('T23 · normalisation des notes critiques et alias de guides', () {
      expect(CritiqueJumeau.normaliserNoteCritique('92/100'), 92.0);
      expect(CritiqueJumeau.normaliserNoteCritique('92-94 pts'), 93.0);
      expect(CritiqueJumeau.normaliserNoteCritique('17.5/20'), 87.5);
      expect(CritiqueJumeau.normaliserNoteCritique('4.2/5'), closeTo(84.0, 1e-6));
      expect(CritiqueJumeau.normaliserNoteCritique('3 étoiles'), 100.0);
      expect(CritiqueJumeau.normaliserNomCritique('RP'), 'Robert Parker · Wine Advocate');
      expect(CritiqueJumeau.normaliserNomCritique('RVF'), 'La Revue du vin de France');
    });

    test('T24 · identifie le critique jumeau (n >= 5, rho >= 0,45) et ignore < 5 vins', () {
      final notesUser = [6.0, 7.0, 7.5, 8.5, 9.5];
      final notesRvf = ['14/20', '15.5/20', '16.5/20', '18/20', '19.5/20']; // corrélation +1.0
      final notesInverse = ['98/100', '95/100', '93/100', '90/100', '86/100']; // corrélation -1.0

      final journal = <TastingEntry>[];
      final vins = <String, Wine>{};
      for (var i = 0; i < 5; i++) {
        journal.add(entry(id: 'c$i', name: 'Vin $i', rating: notesUser[i]));
        vins['wine_c$i'] = Wine(
          id: 'wine_c$i',
          name: 'Vin $i',
          type: 'red',
          country: 'France',
          region: 'Bourgogne',
          criticScores: [
            CriticScore(source: 'RVF', score: notesRvf[i]),
            CriticScore(source: 'James Suckling', score: notesInverse[i]),
            if (i < 4) const CriticScore(source: 'Decanter', score: '95/100'),
          ],
        );
      }

      final affinites = CritiqueJumeau.analyser(journal: journal, vinsParId: vins);
      expect(affinites, hasLength(2)); // Decanter exclu car 4 < 5 vins communs
      expect(affinites.first.critique, 'La Revue du vin de France');
      expect(affinites.first.spearmanRho, closeTo(1.0, 1e-3));
      expect(affinites.first.estJumeau, isTrue);
      expect(affinites.last.critique, 'James Suckling');
      expect(affinites.last.spearmanRho, closeTo(-1.0, 1e-3));
      expect(affinites.last.estJumeau, isFalse);
    });
  });

  group('8. Consensus Nash & meilleurePaire Pareto', () {
    test('T25 · table polarisée (2 Pauillac + 2 Chablis) hors top-12 mono → paire (Pauillac, Chablis) trouvée', () {
      // 14 vins tièdes de compromis (tous ~60) en haut du classement mono-bouteille,
      // puis Pauillac (rang 15) et Chablis (rang 16) très polarisés !
      final classement = <MenuTableMatchResult>[
        for (var i = 0; i < 14; i++)
          MenuTableMatchResult(
            menuWine: menuWine(id: 'tiede_$i', name: 'Compromis $i', wineType: i.isEven ? 'red' : 'white'),
            harmonyScore: 60.0 - i * 0.2,
            consensusRationale: '',
            guestScores: const {'p1': 61, 'p2': 60, 'c1': 60, 'c2': 59},
          ),
        MenuTableMatchResult(
          menuWine: menuWine(id: 'pauillac', name: 'Pauillac', wineType: 'red'),
          harmonyScore: 51.0,
          consensusRationale: '',
          guestScores: const {'p1': 94, 'p2': 92, 'c1': 35, 'c2': 38},
        ),
        MenuTableMatchResult(
          menuWine: menuWine(id: 'chablis', name: 'Chablis', wineType: 'white'),
          harmonyScore: 50.5,
          consensusRationale: '',
          guestScores: const {'p1': 36, 'p2': 38, 'c1': 93, 'c2': 91},
        ),
      ];

      final paire = MenuTableMatcherEngine.meilleurePaire(classement, candidats: 12);
      expect(paire, isNotNull);
      expect(paire!.couverts, 4);
      final noms = {paire.premiere.menuWine.name, paire.seconde.menuWine.name};
      expect(noms, {'Pauillac', 'Chablis'});
    });

    test('T26 · normalisation intra-convive rééquilibre sévère vs généreux et protège l\'aversion forte', () {
      final ids = ['w1', 'w2', 'w3', 'w4', 'w5'];
      final bruts = {
        'w1': {'severe': 72.0, 'genereux': 82.0},
        'w2': {'severe': 65.0, 'genereux': 85.0},
        'w3': {'severe': 58.0, 'genereux': 88.0},
        'w4': {'severe': 52.0, 'genereux': 91.0},
        'w5': {'severe': 30.0, 'genereux': 95.0}, // rejet franc chez sévère
      };
      final norm = ConsensusNash.normaliserParConvive(
        wineIds: ids,
        brutsParVin: bruts,
        aversionsFortes: const {('w5', 'severe')},
      );
      // Le meilleur vin de 'severe' (w1, percentile 100 %) remonte à 0.5*72 + 0.5*100 = 86.
      expect(norm['w1']!['severe'], closeTo(86.0, 1e-6));
      // Le vin rejeté (w5) reste strictement plafonné (<= 35), jamais gonflé.
      expect(norm['w5']!['severe'], lessThanOrEqualTo(35.0));
    });

    test('T27 · moyenne généralisée (p = -0,5) pénalise plus fort qu\'un convive soit sacrifié', () {
      final sacrifie = ConsensusNash.moyenneGeneralisee(const [90.0, 90.0, 20.0]);
      final equilibre = ConsensusNash.moyenneGeneralisee(const [70.0, 70.0, 60.0]);
      // Même moyenne arithmétique (~66.7), mais la moyenne généralisée préfère nettement l'équilibre !
      expect(equilibre, greaterThan(sacrifie + 8.0));
    });
  });

  group('9. Backtesting synthétique : MAE V3 < MAE V2.6 sur profils avec interactions', () {
    test('T28 · sur un profil sensible à l\'interaction boisé×acidité, MAE V3 bat nettement MAE V2.6', () {
      // Vérité terrain (fonction latente avec interaction forte) :
      // L'utilisateur adore les blancs vifs (boisés OU non boisés), mais déteste les blancs
      // boisés mous (bois > 6 ET acidité < 4,5) ! Un modèle additif V2.6 moyen sur l'axe boisé
      // ne peut pas séparer Meursault tendu et Chardonnay californien mou.
      double noteReelle(double acidity, double oak, double body) {
        final boisLourd = math.max(0.0, (oak - 5.0) / 5.0) * math.max(0.0, (5.5 - acidity) / 5.5);
        final tension = (acidity - 5.0) * 0.45;
        return (7.5 + tension - 6.5 * boisLourd - 0.1 * (body - 6.0).abs()).clamp(2.5, 9.8);
      }

      // 12 dégustations d'entraînement couvrant les 3 styles.
      final specsTrain = <(String, double, double, double)>[
        ('Meursault 1', 7.8, 7.2, 6.8),
        ('Puligny 1', 8.2, 6.8, 6.5),
        ('Chassagne 1', 7.5, 7.0, 7.0),
        ('Chablis 1', 8.8, 1.5, 4.5),
        ('Sancerre 1', 8.5, 1.2, 4.2),
        ('Riesling 1', 9.0, 1.0, 4.8),
        ('Calif Chard 1', 3.0, 8.5, 8.2),
        ('Calif Chard 2', 3.4, 8.2, 8.0),
        ('Aussie Chard 1', 3.2, 8.0, 7.8),
        ('Mâcon riche 1', 3.8, 7.5, 7.5),
        ('Corton 1', 7.9, 7.6, 7.2),
        ('Napa Butter 1', 2.8, 8.8, 8.5),
      ];

      final journal = [
        for (var i = 0; i < specsTrain.length; i++)
          entry(
            id: 'tr_$i',
            name: specsTrain[i].$1,
            wineType: 'white',
            cepages: const ['Chardonnay'],
            rating: noteReelle(specsTrain[i].$2, specsTrain[i].$3, specsTrain[i].$4),
            familleSnapshot: 'blanc_sec',
            axesSnapshot: {
              'acidity': specsTrain[i].$2,
              'sweetness': 1.0,
              'body': specsTrain[i].$4,
              'oak': specsTrain[i].$3,
              'evolution': 3.5,
            },
          ),
      ];

      // Profil V2.6 moyen appris sur ces mêmes vins aimés (moyenne boisé ~ 4.6, acidité ~ 8.1, corps ~ 5.8).
      const profilV2 = TasteProfile(
        id: 'v2',
        name: 'V2',
        isPrimary: true,
        questionnairesCompleted: 12,
        palais: {
          'blanc': {
            'acidity': 0.81,
            'sweetness': 0.10,
            'body': 0.58,
            'oak': 0.46,
            'evolution': 0.35,
          },
        },
        observationsPalais: {
          'blanc': {'acidity': 12, 'sweetness': 12, 'body': 12, 'oak': 12, 'evolution': 12},
        },
      );

      final modeleV3 = ModelePalaisV3.entrainer(
        profil: profilV2,
        journal: journal,
        maintenant: refDate,
      );

      // 8 vins de test hors-échantillon (4 tendus boisés + 4 mous boisés).
      final specsTest = <(String, double, double, double)>[
        ('Test Puligny A', 8.0, 7.4, 6.8),
        ('Test Meursault B', 7.6, 7.5, 7.0),
        ('Test Montrachet C', 8.2, 7.8, 7.2),
        ('Test Chablis GC', 8.7, 2.0, 5.0),
        ('Test Cal Mou A', 3.1, 8.6, 8.2),
        ('Test Cal Mou B', 3.5, 8.0, 8.0),
        ('Test Cal Mou C', 2.9, 8.4, 8.4),
        ('Test Cal Mou D', 3.6, 7.8, 7.6),
      ];

      var erreurV3 = 0.0;
      var erreurV2 = 0.0;
      for (var i = 0; i < specsTest.length; i++) {
        final s = specsTest[i];
        final truth = noteReelle(s.$2, s.$3, s.$4);
        final w = menuWine(
          id: 'te_$i',
          name: s.$1,
          wineType: 'white',
          grapes: const ['Chardonnay'],
          acidity: s.$2,
          sweetness: 1.0,
          body: s.$4,
          oak: s.$3,
        );
        final predV3 = modeleV3.evaluerMenuWine(w, le: refDate)!.notePredite;
        final scoreV2 = ExplicationDuScore.expliquer(w, profilV2)!.score;
        final predV2 = (scoreV2 / 10.0).clamp(1.0, 10.0);

        erreurV3 += (predV3 - truth).abs();
        erreurV2 += (predV2 - truth).abs();
      }
      final maeV3 = erreurV3 / specsTest.length;
      final maeV2 = erreurV2 / specsTest.length;
      expect(maeV3, lessThan(maeV2), reason: 'MAE V3 ($maeV3) doit battre MAE V2.6 ($maeV2)');
    });
  });

  group('10. Non-régression audit P0/P1 Palais V3', () {
    test('T29 · P0-15 : un 8/10 avec 2 remarques JAR "trop" reste aimé et préfère son jumeau moins boisé', () {
      final journal = [
        entry(
          id: 'bon_boise',
          name: 'Pauillac Boisé',
          wineType: 'red',
          rating: 8.5,
          familleSnapshot: 'rouge',
          axesSnapshot: const {'acidity': 6.0, 'sweetness': 0.5, 'body': 7.5, 'tannin': 8.0, 'oak': 8.0, 'evolution': 3.5},
          sensorySignals: const {
            'v': 1,
            'jugements': {'oak': 'trop', 'tannin': 'trop'},
          },
        ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      final memeVin = menuWine(
        id: 'same',
        name: 'Pauillac Boisé',
        wineType: 'red',
        acidity: 6.0,
        sweetness: 0.5,
        body: 7.5,
        tannins: 8.0,
        oak: 8.0,
      );
      final moinsBoise = menuWine(
        id: 'softer',
        name: 'Pauillac Moins Boisé',
        wineType: 'red',
        acidity: 6.0,
        sweetness: 0.5,
        body: 7.5,
        tannins: 6.0,
        oak: 5.5,
      );
      final resMeme = modele.evaluerMenuWine(memeVin, le: refDate)!;
      final resSofter = modele.evaluerMenuWine(moinsBoise, le: refDate)!;
      // Pas d'inversion de signe : le 8,5/10 reste bien aimé.
      expect(resMeme.score, greaterThanOrEqualTo(72.0));
      // Le gradient JAR oriente clairement vers moins boisé / moins tannique !
      expect(resSofter.score, greaterThan(resMeme.score));
    });

    test('T30 · P0-15 : un 2/10 avec 3 remarques "juste" reste mal noté et 1 vin avec 4 JAR ne sature pas confiance', () {
      final journal = [
        entry(
          id: 'mauvais',
          name: 'Vin Décevant',
          wineType: 'red',
          rating: 2.0,
          familleSnapshot: 'rouge',
          axesSnapshot: const {'acidity': 5.0, 'sweetness': 0.5, 'body': 5.0, 'tannin': 5.0, 'oak': 4.0, 'evolution': 2.0},
          sensorySignals: const {
            'v': 1,
            'jugements': {'acidity': 'juste', 'tannin': 'juste', 'body': 'juste', 'oak': 'juste'},
          },
        ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      final modeleSansJuste = ModelePalaisV3.entrainer(
        journal: [
          entry(
            id: 'mauvais',
            name: 'Vin Décevant',
            wineType: 'red',
            rating: 2.0,
            familleSnapshot: 'rouge',
            axesSnapshot: const {'acidity': 5.0, 'sweetness': 0.5, 'body': 5.0, 'tannin': 5.0, 'oak': 4.0, 'evolution': 2.0},
          ),
        ],
        maintenant: refDate,
      );
      final meme = menuWine(
        id: 'same_bad',
        name: 'Vin Décevant',
        wineType: 'red',
        acidity: 5.0,
        sweetness: 0.5,
        body: 5.0,
        tannins: 5.0,
        oak: 4.0,
      );
      final res = modele.evaluerMenuWine(meme, le: refDate)!;
      final resSansJuste = modeleSansJuste.evaluerMenuWine(meme, le: refDate)!;
      // Les marques 'juste' ne tirent JAMAIS un vin détesté (2/10) vers le haut.
      expect(res.score, lessThanOrEqualTo(60.0));
      expect(res.score, closeTo(resSansJuste.score, 1e-6));
      // 1 seule dégustation ne doit jamais donner une confiance quasi-certaine (> 0.6).
      expect(res.confiance, lessThan(0.6));
    });

    test('T31 · P0-16 : un TasteProfile V2 pollué par Sauternes ne contamine pas Chablis en V3', () {
      const profilV2Pollue = TasteProfile(
        id: 'v2p',
        name: 'Moi',
        isPrimary: true,
        questionnairesCompleted: 5,
        palais: {
          'blanc': {'sweetness': 0.90, 'acidity': 0.55, 'body': 0.80, 'oak': 0.50, 'evolution': 0.50},
        },
        observationsPalais: {
          'blanc': {'sweetness': 5, 'acidity': 5, 'body': 5, 'oak': 5, 'evolution': 5},
        },
      );
      final journal = [
        for (var i = 0; i < 4; i++)
          entry(
            id: 'saut_$i',
            name: 'Sauternes $i',
            wineType: 'dessert',
            appellation: 'Sauternes',
            rating: 9.5,
            familleSnapshot: 'doux',
            axesSnapshot: const {'acidity': 6.5, 'sweetness': 9.0, 'body': 8.0, 'oak': 5.0, 'evolution': 5.0},
          ),
      ];
      final modele = ModelePalaisV3.entrainer(profil: profilV2Pollue, journal: journal, maintenant: refDate);
      final chablis = menuWine(
        id: 'chablis_sec',
        name: 'Chablis 1er Cru',
        wineType: 'white',
        appellation: 'Chablis',
        acidity: 8.5,
        sweetness: 0.5,
        body: 4.5,
        oak: 1.5,
      );
      final res = modele.evaluerMenuWine(chablis, le: refDate)!;
      expect(res.score, greaterThanOrEqualTo(68.0));
    });

    test('T32 · P0-17 : signatures stylistiques sans faux positifs (Rosé, sans malo, VDN) et rappel biodynam/pyrazin', () {
      final roseProvence = menuWine(
        id: 'rose1',
        name: 'Côtes de Provence',
        wineType: 'rose',
        region: 'Provence',
        grapes: const ['Grenache', 'Cinsault'],
      );
      expect(SignatureStylistique.depuisVinDeCarte(roseProvence), isNot(contains(SignatureStylistique.floralParfume)));

      const chablisSansMalo = Wine(
        id: 'w-sm',
        name: 'Chablis Vieilles Vignes',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        tastingNotes: 'Élevé sur lies, sans fermentation malolactique, très droit.',
      );
      expect(SignatureStylistique.depuisVin(chablisSansMalo), isNot(contains(SignatureStylistique.beurreLacte)));

      const banyulsVdn = Wine(
        id: 'w-vdn',
        name: 'Banyuls Rimage',
        type: 'fortified',
        country: 'France',
        region: 'Roussillon',
        tastingNotes: 'Vin Doux Naturel sur le fruit noir.',
      );
      expect(SignatureStylistique.depuisVin(banyulsVdn), isNot(contains(SignatureStylistique.natureSauvage)));

      const bioCabFranc = Wine(
        id: 'w-bio',
        name: 'Saumur-Champigny',
        type: 'red',
        country: 'France',
        region: 'Loire',
        tastingNotes: 'Domaine en biodynamie, fines notes de pyrazines et poivron mûr.',
      );
      final sigs = SignatureStylistique.depuisVin(bioCabFranc);
      expect(sigs, contains(SignatureStylistique.natureSauvage));
      expect(sigs, contains(SignatureStylistique.herbaceVegetal));
    });

    test('T33 · P0-8 : CritiqueJumeau ne confond pas Wine Magazine avec Antonio Galloni (ag)', () {
      expect(CritiqueJumeau.normaliserNomCritique('Wine Magazine'), isNot('Vinous'));
      expect(CritiqueJumeau.normaliserNomCritique('ag'), 'Vinous');
      expect(CritiqueJumeau.normaliserNomCritique('Antonio Galloni'), 'Vinous');
    });

    test('T34 · P0-9 : ConsensusNash ne gonfle jamais un vin rejeté (uBrut=15) au-dessus de son score brut', () {
      final norm = ConsensusNash.normaliserParConvive(
        wineIds: const ['w1', 'w2'],
        brutsParVin: const {
          'w1': {'g1': 15.0, 'g2': 90.0},
          'w2': {'g1': 12.0, 'g2': 80.0},
        },
        aversionsFortes: const {('w1', 'g1')},
      );
      // Même en rang #1 de g1, w1 ne doit JAMAIS dépasser uBrut = 15 ni 35.
      expect(norm['w1']!['g1'], lessThanOrEqualTo(15.0));
    });

    test('T35 · P0-4 : PriorDeCave isole les bouteilles par ownerId en cave partagée', () {
      Bottle b(String id, String owner, String type) => Bottle(
            id: id,
            cellarId: 'shared',
            wineId: 'w_$id',
            addedBy: owner,
            ownerId: owner,
            quantity: 6,
            createdAt: refDate,
            wine: Wine(id: 'w_$id', name: 'Vin $id', type: type, country: 'France', region: 'Bordeaux'),
          );
      final priorU1 = PriorDeCave.depuisBouteilles(
        [b('1', 'u1', 'white'), b('2', 'u2', 'red')],
        ownerId: 'u1',
      );
      expect(priorU1.nbBouteillesEligibles, 6);
      expect(priorU1.comptesParFamille[FamilleV3.blancSec], 6);
      expect(priorU1.comptesParFamille[FamilleV3.rouge] ?? 0, 0);
    });

    test('T36 · Côte-Rôtie 100 % Syrah ne se dit jamais « Proche de Bandol » (Flavien, 13/12)', () {
      final journal = [
        entry(
          id: 'bandol',
          name: 'Bandol Pour Lulu',
          region: 'Provence',
          appellation: 'Bandol',
          vintage: 2017,
          cepages: const ['Mourvèdre', 'Grenache', 'Cinsault'],
          rating: 9.5,
        ),
        entry(
          id: 'cdr',
          name: 'Côtes du Rhône',
          region: 'Vallée du Rhône',
          appellation: 'Côtes du Rhône',
          vintage: 2024,
          cepages: const ['Grenache', 'Syrah'],
          rating: 9.0,
        ),
        entry(
          id: 'beaujolais',
          name: 'Beaujolais Villages',
          region: 'Beaujolais',
          appellation: 'Beaujolais-Villages',
          vintage: 2024,
          cepages: const ['Gamay'],
          rating: 5.5,
        ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      const corpsDuLoup = Wine(
        id: 'corps-du-loup',
        name: 'Corps du Loup',
        producer: 'Domaine du Corps du Loup',
        vintage: 2022,
        type: 'red',
        country: 'France',
        region: 'Vallée du Rhône',
        appellation: 'Côte-Rôtie',
        grapes: [Grape(name: 'Syrah', pct: 100)],
      );

      final res = modele.evaluerWine(corpsDuLoup, le: refDate)!;
      final toutesRaisons = res.raisons.map((r) => r.phrase).join(' | ');
      expect(res.score, greaterThanOrEqualTo(78), reason: 'le profil reste structuré et cohérent avec ses goûts');
      expect(toutesRaisons, isNot(contains('Bandol')),
          reason: 'une Côte-Rôtie 100 % Syrah ne doit jamais être décrite comme proche d\'un Bandol (Mourvèdre, Provence)');
    });

    test('T37 · une Côte-Rôtie cite en priorité une Syrah septentrionale (Saint-Joseph) plutôt qu\'un Bandol', () {
      final journal = [
        entry(
          id: 'bandol',
          name: 'Bandol Pour Lulu',
          region: 'Provence',
          appellation: 'Bandol',
          vintage: 2017,
          cepages: const ['Mourvèdre'],
          rating: 9.5,
        ),
        entry(
          id: 'stj',
          name: 'Saint-Joseph Les Granits',
          region: 'Vallée du Rhône',
          appellation: 'Saint-Joseph',
          vintage: 2021,
          cepages: const ['Syrah'],
          rating: 9.0,
        ),
        entry(
          id: 'bordeaux',
          name: 'Saint-Estèphe',
          region: 'Bordeaux',
          appellation: 'Saint-Estèphe',
          vintage: 2019,
          cepages: const ['Cabernet Sauvignon'],
          rating: 5.5,
        ),
      ];
      final modele = ModelePalaisV3.entrainer(journal: journal, maintenant: refDate);
      const coteRotie = Wine(
        id: 'cr',
        name: 'Côte-Rôtie Brune et Blonde',
        vintage: 2021,
        type: 'red',
        country: 'France',
        region: 'Vallée du Rhône',
        appellation: 'Côte-Rôtie',
        grapes: [Grape(name: 'Syrah', pct: 100)],
      );

      final res = modele.evaluerWine(coteRotie, le: refDate)!;
      final toutesRaisons = res.raisons.map((r) => r.phrase).join(' | ');
      expect(toutesRaisons, contains('Saint-Joseph'));
      expect(toutesRaisons, isNot(contains('Bandol')));
    });
  });
}
