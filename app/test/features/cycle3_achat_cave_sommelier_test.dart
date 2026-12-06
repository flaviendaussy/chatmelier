import 'dart:ui';

import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/bouteille_ouverte.dart';
import 'package:chatmelier/features/cellar/domain/cellar.dart';
import 'package:chatmelier/features/cellar/domain/horizon_de_garde.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';
import 'package:chatmelier/features/cellar/presentation/import_facture_sheet.dart';
import 'package:chatmelier/features/chat/data/chat_service.dart';
import 'package:chatmelier/features/chat/domain/actions_du_sommelier.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/journal/domain/questionnaire_de_degustation.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/menu_scan/domain/indice_prix_marge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/sommelier/domain/wine_thermal_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Wine _vin({
  String id = 'w-1',
  String name = 'Château Lynch-Bages',
  String? producer = 'Château Lynch-Bages',
  int? vintage = 2016,
  String type = 'red',
  String country = 'France',
  String region = 'Bordeaux',
  String? appellation = 'Pauillac',
  List<Grape> grapes = const [],
  int? drinkStart,
  int? peakStart,
  int? peakEnd,
  int? drinkEnd,
}) =>
    Wine(
      id: id,
      name: name,
      producer: producer,
      vintage: vintage,
      type: type,
      country: country,
      region: region,
      appellation: appellation,
      grapes: grapes,
      drinkStart: drinkStart,
      peakStart: peakStart,
      peakEnd: peakEnd,
      drinkEnd: drinkEnd,
    );

Bottle _bouteille({
  String id = 'b-1',
  String wineId = 'w-1',
  Wine? wine,
  int quantity = 1,
  String status = 'in_cellar',
  DateTime? openedAt,
  String? preservationMode,
  int? drinkStart,
  int? peakStart,
  int? peakEnd,
  int? drinkEnd,
}) =>
    Bottle(
      id: id,
      cellarId: 'c-1',
      wineId: wineId,
      addedBy: 'u-1',
      ownerId: 'u-1',
      createdAt: DateTime.utc(2025, 1, 1),
      wine: wine ??
          _vin(
            id: wineId,
            drinkStart: drinkStart,
            peakStart: peakStart,
            peakEnd: peakEnd,
            drinkEnd: drinkEnd,
          ),
      quantity: quantity,
      status: status,
      openedAt: openedAt,
      preservationMode: preservationMode,
    );

TastingEntry _degustation({
  String id = 't-1',
  String wineId = 'w-1',
  double? rating = 8.0,
  bool isFavorite = false,
  String? fault,
  String? tastingNotes,
  bool isExternal = false,
  required DateTime consumedAt,
}) =>
    TastingEntry(
      id: id,
      wineId: wineId,
      rating: rating,
      ratingScale: 10,
      isFavorite: isFavorite,
      fault: fault,
      tastingNotes: tastingNotes,
      isExternal: isExternal,
      consumedAt: consumedAt,
    );

void main() {
  setUp(() => Langue.definir(const Locale('fr')));

  // ---------------------------------------------------------------------------
  // 1. Liste d'envies (EnvieVin & CorrespondanceEnvie)
  // ---------------------------------------------------------------------------
  group('EnvieVin & CorrespondanceEnvie', () {
    final now = DateTime.utc(2026, 6, 15);

    test('sérialisation JSON aller-retour et copyWith(effacerAchat: true)', () {
      final envie = EnvieVin(
        id: 'e-1',
        wineId: 'w-rayas',
        nomLibre: 'Châteauneuf-du-Pape Réservé',
        producteur: 'Château Rayas',
        millesime: 2015,
        couleur: 'red',
        region: 'Rhône',
        source: 'resto',
        note: 'Superbe sur un carré d\'agneau',
        prixCible: 180,
        devise: 'EUR',
        acheteLe: now,
        createdAt: now,
      );

      final relu = EnvieVin.fromJson(envie.toJson(userId: 'u-1'));
      expect(relu.id, 'e-1');
      expect(relu.wineId, 'w-rayas');
      expect(relu.nomLibre, 'Châteauneuf-du-Pape Réservé');
      expect(relu.producteur, 'Château Rayas');
      expect(relu.millesime, 2015);
      expect(relu.source, 'resto');
      expect(relu.prixCible, 180);
      expect(relu.estAchete, isTrue);
      expect(relu.titreAffiche, 'Châteauneuf-du-Pape Réservé 2015');

      final reactivee = relu.copyWith(effacerAchat: true);
      expect(reactivee.estAchete, isFalse);
      expect(reactivee.acheteLe, isNull);
    });

    test('correspondance exacte par wineId prioritaire', () {
      final envie = EnvieVin(
        id: 'e-id',
        wineId: 'w-42',
        nomLibre: 'Un nom libre différent',
        createdAt: now,
      );
      final vin = _vin(id: 'w-42', name: 'Meursault Perrières', producer: 'Coche-Dury');
      expect(CorrespondanceEnvie.pourVin(vin, [envie])?.id, 'e-id');
    });

    test('correspondance floue insensible aux accents et aux mots génériques', () {
      final envie = EnvieVin(
        id: 'e-rayas',
        nomLibre: 'Château Rayas',
        producteur: 'Emmanuel Reynaud',
        millesime: 2016,
        createdAt: now,
      );
      final vin = _vin(
        id: 'w-autre',
        name: 'Chateau Rayas Reserve',
        producer: 'Reynaud',
        vintage: 2016,
      );
      expect(CorrespondanceEnvie.pourVin(vin, [envie])?.id, 'e-rayas');
    });

    test('rejette deux millésimes distincts et les envies déjà achetées', () {
      final envie2016 = EnvieVin(
        id: 'e-16',
        nomLibre: 'Pavillon Rouge',
        producteur: 'Château Margaux',
        millesime: 2016,
        createdAt: now,
      );
      final envieAchetee = EnvieVin(
        id: 'e-done',
        nomLibre: 'Pavillon Rouge',
        producteur: 'Château Margaux',
        millesime: 2019,
        acheteLe: now,
        createdAt: now,
      );

      final vin2019 = _vin(
        id: 'w-19',
        name: 'Pavillon Rouge',
        producer: 'Château Margaux',
        vintage: 2019,
      );
      expect(CorrespondanceEnvie.pourVin(vin2019, [envie2016, envieAchetee]), isNull);
    });

    test('zéro faux positif entre vins sans rapport portant des mots génériques', () {
      final envie = EnvieVin(
        id: 'e-margaux',
        nomLibre: 'Château Margaux Grand Cru',
        createdAt: now,
      );
      final autre = _vin(
        id: 'w-latour',
        name: 'Château Latour Grand Cru',
        producer: 'Domaine de Latour',
        vintage: 2016,
      );
      expect(CorrespondanceEnvie.pourVin(autre, [envie]), isNull);
    });

    test('pourVinDeCarte repère une envie sur une carte de restaurant', () {
      final envie = EnvieVin(
        id: 'e-tache',
        nomLibre: 'La Tâche',
        producteur: 'Domaine de la Romanée-Conti',
        millesime: 2017,
        source: 'chat',
        createdAt: now,
      );
      const menuWine = MenuWine(
        id: 'm-1',
        name: 'La Tache Grand Cru',
        producer: 'Romanee-Conti',
        vintage: 2017,
        wineType: 'red',
        bottlePrice: 4200,
      );
      expect(CorrespondanceEnvie.pourVinDeCarte(menuWine, [envie])?.id, 'e-tache');
    });
  });

  // ---------------------------------------------------------------------------
  // 2. Indice de prix & coefficient de marge restaurant
  // ---------------------------------------------------------------------------
  group('PrixCommunautaire & IndicePrixMarge', () {
    test('exige n >= 5, masque p25/p75 si n < 10 et rejette médiane invalide', () {
      expect(PrixCommunautaire.fromJson(null), isNull);
      expect(PrixCommunautaire.fromJson({'mediane': 40, 'n': 4, 'devise': 'EUR'}), isNull);
      expect(PrixCommunautaire.fromJson({'mediane': 0, 'n': 8, 'devise': 'EUR'}), isNull);

      final valide5 = PrixCommunautaire.fromJson({
        'mediane': 24,
        'p25': null,
        'p75': null,
        'n': 5,
        'devise': 'EUR',
      });
      expect(valide5, isNotNull);
      expect(valide5!.estFiable, isTrue);
      expect(valide5.mediane, 24);
      expect(valide5.p25, isNull);
      expect(valide5.p75, isNull);

      final valide10 = PrixCommunautaire.fromJson({
        'mediane': 24,
        'p25': 20,
        'p75': 28,
        'n': 10,
        'devise': 'EUR',
      });
      expect(valide10, isNotNull);
      expect(valide10!.p25, 20);
      expect(valide10.p75, 28);
    });

    test('calcule les trois paliers honnête / classique / élevé + alerteForte > 3,8 + formatage locale', () {
      const caviste = PrixCommunautaire(mediane: 25, p25: 22, p75: 28, n: 10, devise: 'EUR');

      final honnete = IndicePrixMarge.evaluer(prixCarte: 55, deviseCarte: 'EUR', prixCaviste: caviste)!;
      expect(honnete.coefficient, 2.2);
      expect(honnete.verdict, VerdictMarge.honnete);
      expect(honnete.alerteForte, isFalse);
      expect(honnete.resume, contains('2,20'));
      expect(honnete.resume, contains('honnête'));

      Langue.definir(const Locale('en'));
      expect(honnete.resume, contains('2.20'));
      Langue.definir(const Locale('fr'));

      final classique = IndicePrixMarge.evaluer(prixCarte: 75, deviseCarte: 'EUR', prixCaviste: caviste)!;
      expect(classique.coefficient, 3.0);
      expect(classique.verdict, VerdictMarge.normal);
      expect(classique.alerteForte, isFalse);

      final eleveSansAlerteForte = IndicePrixMarge.evaluer(prixCarte: 90, deviseCarte: 'EUR', prixCaviste: caviste)!;
      expect(eleveSansAlerteForte.coefficient, 3.6);
      expect(eleveSansAlerteForte.verdict, VerdictMarge.eleve);
      expect(eleveSansAlerteForte.alerteForte, isFalse);

      final excessif = IndicePrixMarge.evaluer(prixCarte: 110, deviseCarte: 'EUR', prixCaviste: caviste)!;
      expect(excessif.coefficient, 4.4);
      expect(excessif.verdict, VerdictMarge.eleve);
      expect(excessif.alerteForte, isTrue);
    });

    test('renvoie null si devises diffèrent/absentes, n < 5, ou contenance != 75 cl', () {
      const cavisteEur = PrixCommunautaire(mediane: 30, n: 6, devise: 'EUR');
      expect(
        IndicePrixMarge.evaluer(prixCarte: 90, deviseCarte: 'USD', prixCaviste: cavisteEur),
        isNull,
      );
      expect(
        IndicePrixMarge.evaluer(prixCarte: 90, deviseCarte: null, prixCaviste: cavisteEur),
        isNull,
      );
      // Magnum 1500 ml ou demi-bouteille 375 ml : jamais comparé à une médiane 75 cl !
      expect(
        IndicePrixMarge.evaluer(prixCarte: 180, deviseCarte: 'EUR', contenanceMl: 1500, prixCaviste: cavisteEur),
        isNull,
      );
      expect(
        IndicePrixMarge.evaluer(prixCarte: 45, deviseCarte: 'EUR', contenanceMl: 375, prixCaviste: cavisteEur),
        isNull,
      );
      expect(
        IndicePrixMarge.evaluer(prixCarte: 90, deviseCarte: 'EUR', contenanceMl: 750, prixCaviste: cavisteEur),
        isNotNull,
      );

      const peuFiable = PrixCommunautaire(mediane: 30, n: 4, devise: 'EUR');
      expect(
        IndicePrixMarge.evaluer(prixCarte: 90, deviseCarte: 'EUR', prixCaviste: peuFiable),
        isNull,
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 3. Conditions de stockage, température initiale & fenêtre de garde
  // ---------------------------------------------------------------------------
  group('Stockage de la cave, thermocourbe & fenêtre de garde', () {
    test('Cellar normalise storage_condition et expose temperatureStockageEffective', () {
      final parDefaut = Cellar.fromJson({'id': 'c1', 'name': 'Cave', 'owner_id': 'u1'});
      expect(parDefaut.storageCondition, 'cellar_cool');
      expect(parDefaut.temperatureStockageEffective, 12.0);

      final frigo = Cellar.fromJson({
        'id': 'c2',
        'name': 'Armoire',
        'owner_id': 'u1',
        'storage_condition': 'wine_fridge',
      });
      expect(frigo.temperatureStockageEffective, 13.0);

      final appart = Cellar.fromJson({
        'id': 'c3',
        'name': 'Salon',
        'owner_id': 'u1',
        'storage_condition': 'apartment',
      });
      expect(appart.temperatureStockageEffective, 20.0);

      final mesure = Cellar.fromJson({
        'id': 'c4',
        'name': 'Cave mesurée',
        'owner_id': 'u1',
        'storage_condition': 'apartment',
        'storage_temp_c': 15.5,
      });
      expect(mesure.temperatureStockageEffective, 15.5);

      final inconnu = Cellar.fromJson({
        'id': 'c5',
        'name': 'Inconnu',
        'owner_id': 'u1',
        'storage_condition': 'sauna',
      });
      expect(inconnu.storageCondition, 'cellar_cool');
    });

    test('WineThermalEngine.temperatureInitialePourCave utilise la condition de la cave', () {
      expect(WineThermalEngine.temperatureInitialePourCave(null), 12.0);
      expect(
        WineThermalEngine.temperatureInitialePourCave(
          Cellar(
            id: 'c1',
            name: 'Appart',
            ownerId: 'u1',
            createdAt: DateTime.utc(2025),
            storageCondition: 'apartment',
          ),
        ),
        20.0,
      );
      expect(
        WineThermalEngine.temperatureInitialePourCave(
          Cellar(
            id: 'c2',
            name: 'Armoire',
            ownerId: 'u1',
            createdAt: DateTime.utc(2025),
            storageCondition: 'wine_fridge',
            storageTempC: 11.5,
          ),
        ),
        11.5,
      );
    });

    test('fenetrePourStockage comprime la garde en appartement mais respecte les fenêtres utilisateur', () {
      const fenetreStyle = WineDrinkingWindowData(
        vintage: 2018,
        drinkStart: 2022,
        peakStart: 2028,
        peakEnd: 2034,
        drinkEnd: 2042,
        maxYear: 2045,
        agingPotentialText: 'Longue garde',
        source: SourceApogee.estimationStyle,
      );
      final enCave = fenetreStyle.fenetrePourStockage('cellar_cool');
      final enAppart = fenetreStyle.fenetrePourStockage('apartment');
      expect(enCave.drinkEnd, 2042);
      expect(enAppart.drinkEnd, lessThan(2042));
      expect(enAppart.peakEnd, lessThanOrEqualTo(2034));

      const fenetreUtilisateur = WineDrinkingWindowData(
        vintage: 2018,
        drinkStart: 2022,
        peakStart: 2028,
        peakEnd: 2034,
        drinkEnd: 2042,
        maxYear: 2045,
        agingPotentialText: 'Saisie manuelle',
        source: SourceApogee.utilisateur,
      );
      expect(fenetreUtilisateur.fenetrePourStockage('apartment').drinkEnd, 2042);

      final b = _bouteille(
        wine: _vin(vintage: 2018, drinkStart: 2023, peakStart: 2028, peakEnd: 2033, drinkEnd: 2040),
      );
      final fCave = b.fenetreEn(2026, storageCondition: 'cellar_cool')!;
      final fAppart = b.fenetreEn(2026, storageCondition: 'apartment')!;
      expect(fAppart.drinkEnd, lessThan(fCave.drinkEnd));
    });
  });

  // ---------------------------------------------------------------------------
  // 4. Bouteilles entamées (compte à rebours de fraîcheur)
  // ---------------------------------------------------------------------------
  group('BouteilleOuverte', () {
    test('durées conseillées par style de vin et mode de conservation', () {
      final champagne = _vin(name: 'Dom Pérignon', type: 'sparkling', region: 'Champagne');
      expect(BouteilleOuverte.dureeConseilleeJours(champagne, preservationMode: 'cork'), 2);
      expect(BouteilleOuverte.dureeConseilleeJours(champagne, preservationMode: 'vacuvin'), 2);
      expect(BouteilleOuverte.dureeConseilleeJours(champagne, preservationMode: 'coravin'), 2);

      final blanc = _vin(name: 'Chablis 1er Cru', type: 'white', region: 'Bourgogne');
      expect(BouteilleOuverte.dureeConseilleeJours(blanc, preservationMode: 'cork'), 3);
      expect(BouteilleOuverte.dureeConseilleeJours(blanc, preservationMode: 'vacuvin'), 5);
      expect(BouteilleOuverte.dureeConseilleeJours(blanc, preservationMode: 'coravin'), 30);

      final pinot = _vin(
        name: 'Gevrey-Chambertin',
        type: 'red',
        region: 'Bourgogne',
        grapes: const [Grape(name: 'Pinot Noir', pct: 100)],
      );
      expect(BouteilleOuverte.dureeConseilleeJours(pinot, preservationMode: 'cork'), 3);
      expect(BouteilleOuverte.dureeConseilleeJours(pinot, preservationMode: 'vacuvin'), 5);

      final pauillac = _vin(
        name: 'Château Pichon Baron',
        type: 'red',
        region: 'Bordeaux',
        appellation: 'Pauillac',
        grapes: const [Grape(name: 'Cabernet Sauvignon', pct: 80)],
      );
      expect(BouteilleOuverte.dureeConseilleeJours(pauillac, preservationMode: 'cork'), 5);
      expect(BouteilleOuverte.dureeConseilleeJours(pauillac, preservationMode: 'vacuvin'), 7);
      expect(BouteilleOuverte.dureeConseilleeJours(pauillac, preservationMode: 'coravin'), 30);

      final porto = _vin(name: 'Taylor\'s Vintage Port', type: 'fortified', country: 'Portugal', region: 'Douro');
      expect(BouteilleOuverte.dureeConseilleeJours(porto, preservationMode: 'cork'), 14);
      expect(BouteilleOuverte.dureeConseilleeJours(porto, preservationMode: 'vacuvin'), 16);
      expect(BouteilleOuverte.dureeConseilleeJours(porto, preservationMode: 'coravin'), 30);
    });

    test('evaluer & listerEntamees trient de la plus urgente à la moins urgente', () {
      final now = DateTime.utc(2026, 6, 15, 20);
      final nonEntamee = _bouteille(id: 'b0');
      final blancHier = _bouteille(
        id: 'b-blanc',
        wine: _vin(id: 'w-b', name: 'Sancerre', type: 'white'),
        openedAt: now.subtract(const Duration(days: 3)), // 3-3 = 0 j (urgent, à finir aujourd'hui)
        preservationMode: 'cork',
      );
      final bullesExpiree = _bouteille(
        id: 'b-bulles',
        wine: _vin(id: 'w-sp', name: 'Krug', type: 'sparkling'),
        openedAt: now.subtract(const Duration(days: 4)), // 2-4 = -2 j (expirée)
        preservationMode: 'cork',
      );
      final rougeCoravin = _bouteille(
        id: 'b-coravin',
        wine: _vin(id: 'w-r', name: 'Pauillac', type: 'red'),
        openedAt: now.subtract(const Duration(days: 2)), // 30-2 = 28 j
        preservationMode: 'coravin',
      );

      expect(BouteilleOuverte.evaluer(nonEntamee, maintenant: now), isNull);

      final liste = BouteilleOuverte.listerEntamees(
        [nonEntamee, rougeCoravin, blancHier, bullesExpiree],
        maintenant: now,
      );
      expect(liste.map((e) => e.bouteille.id).toList(), ['b-bulles', 'b-blanc', 'b-coravin']);
      expect(liste[0].estExpiree, isTrue);
      expect(liste[0].estUrgente, isTrue);
      expect(liste[1].joursRestants, 0);
      expect(liste[1].estUrgente, isTrue);
      expect(liste[1].libelleCourt, contains('aujourd\'hui'));
      expect(liste[2].estUrgente, isFalse);
      expect(liste[2].joursRestants, 28);
    });
  });

  // ---------------------------------------------------------------------------
  // 5. Horizon de garde (Falaise d'apogées) & Évolution de caisse
  // ---------------------------------------------------------------------------
  group('HorizonDeGarde & EvolutionDeCaisse', () {
    final now = DateTime.utc(2026, 6, 15);

    test('alerteFalaise activée uniquement si surplus > 1,3× ET ≥ 4 bouteilles sous 24 mois', () {
      // Rythme : 4 bouteilles/an -> capacité 24 mois = 8.
      final journal = [
        for (var i = 0; i < 4; i++)
          _degustation(id: 't$i', consumedAt: now.subtract(Duration(days: 30 * (i + 1)))),
        // Ancienne dégustation (> 365 j) ignorée du rythme 12m :
        _degustation(id: 't-old', consumedAt: now.subtract(const Duration(days: 420))),
      ];

      // 12 bouteilles finissant en 2026-2027 -> ratio = 12 / 8 = 1.5 > 1.3 -> alerte TRUE
      final caveFalaise = [
        _bouteille(id: 'b1', quantity: 6, drinkStart: 2020, peakStart: 2023, peakEnd: 2025, drinkEnd: 2026),
        _bouteille(id: 'b2', quantity: 6, drinkStart: 2021, peakStart: 2024, peakEnd: 2026, drinkEnd: 2027),
        _bouteille(id: 'b3', quantity: 6, drinkStart: 2025, peakStart: 2029, peakEnd: 2032, drinkEnd: 2034),
      ];
      final resAlerte = HorizonDeGarde.analyser(
        bouteilles: caveFalaise,
        journal: journal,
        maintenant: now,
      );
      expect(resAlerte.vitesseAnnuelle, 4.0);
      expect(resAlerte.echeances24Mois, 12);
      expect(resAlerte.totalSuivies, 18);
      expect(resAlerte.ratioSurplus, closeTo(1.5, 0.01));
      expect(resAlerte.alerteFalaise, isTrue);

      // Cave équilibrée (6 bouteilles sur 24m -> ratio 0.75 <= 1.3 -> alerte FALSE)
      final caveEquilibree = [
        _bouteille(id: 'b1', quantity: 6, drinkStart: 2021, peakStart: 2024, peakEnd: 2026, drinkEnd: 2027),
      ];
      final resOk = HorizonDeGarde.analyser(
        bouteilles: caveEquilibree,
        journal: journal,
        maintenant: now,
      );
      expect(resOk.alerteFalaise, isFalse);

      // Moins de 4 bouteilles (3 bouteilles, rythme 1/an -> ratio 1.5 mais < 4 -> alerte FALSE)
      final petiteCave = [
        _bouteille(id: 'b1', quantity: 3, drinkStart: 2021, peakStart: 2024, peakEnd: 2025, drinkEnd: 2026),
      ];
      final resPetite = HorizonDeGarde.analyser(
        bouteilles: petiteCave,
        journal: [_degustation(id: 't0', consumedAt: now.subtract(const Duration(days: 20)))],
        maintenant: now,
      );
      expect(resPetite.alerteFalaise, isFalse);
    });

    test('le stockage en appartement avance des échéances dans la fenêtre 24 mois', () {
      // Fenêtre IA 2020..2029 (fin = 2029 > 2027 en cave fraîche, mais comprimée <= 2027 en appartement)
      final vinGarde = _vin(
        id: 'w-g',
        vintage: 2016,
        drinkStart: 2020,
        peakStart: 2024,
        peakEnd: 2027,
        drinkEnd: 2029,
      );
      final cave = [_bouteille(id: 'bg', wineId: 'w-g', wine: vinGarde, quantity: 6)];

      final enCave = HorizonDeGarde.analyser(
        bouteilles: cave,
        journal: const [],
        storageCondition: 'cellar_cool',
        maintenant: now,
      );
      final enAppart = HorizonDeGarde.analyser(
        bouteilles: cave,
        journal: const [],
        storageCondition: 'apartment',
        maintenant: now,
      );
      expect(enCave.echeances24Mois, 0);
      expect(enAppart.echeances24Mois, greaterThan(0));
    });

    test('EvolutionDeCaisse.dernierEssaiAncien exige ≥ 90 jours et ignore les défauts', () {
      final journal = [
        _degustation(
          id: 't-recent',
          wineId: 'w-1',
          rating: 9.0,
          consumedAt: now.subtract(const Duration(days: 20)),
        ),
        _degustation(
          id: 't-bouchonne',
          wineId: 'w-1',
          rating: 2.0,
          fault: 'cork',
          consumedAt: now.subtract(const Duration(days: 150)),
        ),
        _degustation(
          id: 't-valide',
          wineId: 'w-1',
          rating: 8.5,
          tastingNotes: 'Encore un peu serré en finale, mérite un an de cave',
          consumedAt: now.subtract(const Duration(days: 380)),
        ),
      ];

      final rappel = EvolutionDeCaisse.dernierEssaiAncien('w-1', journal, maintenant: now);
      expect(rappel, isNotNull);
      expect(rappel!.derniereDegustation.id, 't-valide');
      expect(rappel.note, 8.5);
      expect(rappel.phrase, contains('8.5/10'));
      expect(rappel.phrase, contains('serré'));
    });

    test('estDerniereBouteillePrecieuse protège uniquement la dernière bouteille aimée ou favorite', () {
      final journalAime = [
        _degustation(id: 't1', wineId: 'w-1', rating: 9.0, consumedAt: now.subtract(const Duration(days: 100))),
      ];
      final journalMoyen = [
        _degustation(id: 't2', wineId: 'w-1', rating: 6.5, consumedAt: now.subtract(const Duration(days: 100))),
      ];

      expect(
        EvolutionDeCaisse.estDerniereBouteillePrecieuse(_bouteille(quantity: 1), journal: journalAime),
        isTrue,
      );
      expect(
        EvolutionDeCaisse.estDerniereBouteillePrecieuse(_bouteille(quantity: 2), journal: journalAime),
        isFalse,
      );
      expect(
        EvolutionDeCaisse.estDerniereBouteillePrecieuse(_bouteille(quantity: 1), journal: journalMoyen),
        isFalse,
      );
      expect(
        EvolutionDeCaisse.estDerniereBouteillePrecieuse(
          _bouteille(quantity: 1),
          journal: journalMoyen,
          favorisIds: {'w-1'},
        ),
        isTrue,
      );
    });

    test('verticalePour exige au moins 2 dégustations espacées de ≥ 30 jours', () {
      final rapprochees = [
        _degustation(id: 't1', wineId: 'w-1', consumedAt: now.subtract(const Duration(days: 10))),
        _degustation(id: 't2', wineId: 'w-1', consumedAt: now.subtract(const Duration(days: 2))),
      ];
      expect(EvolutionDeCaisse.verticalePour('w-1', rapprochees), isEmpty);

      final espacees = [
        _degustation(id: 't2', wineId: 'w-1', consumedAt: now.subtract(const Duration(days: 10))),
        _degustation(id: 't1', wineId: 'w-1', consumedAt: now.subtract(const Duration(days: 180))),
      ];
      final verticale = EvolutionDeCaisse.verticalePour('w-1', espacees);
      expect(verticale.map((e) => e.id).toList(), ['t1', 't2']);
    });
  });

  // ---------------------------------------------------------------------------
  // 6. Actions 1-tap du Sommelier IA 2.0 & Import de facture
  // ---------------------------------------------------------------------------
  group('ActionsDuSommelier & LigneDeFacture', () {
    test('extraire isole les balises valides, gère les accolades imbriquées et nettoie le texte', () {
      const brut = '''
Je vous conseille ce Meursault 2020 avec votre bar rôti.

[ACTION: {"type": "ajouter_envie", "label": "Ajouter Meursault 2020", "payload": {"nom": "Meursault \\"Les Narvaux\\"", "millesime": 2020, "meta": {"note": "sec"}}}]
[ACTION: {"type": "preparer_service", "label": "Préparer le service", "payload": {"temp": 12}}]
[ACTION: {"type": "supprimer_cave", "label": "Interdit", "payload": {}}]
[ACTION: {json casse !!!}]
''';

      final res = ActionsDuSommelier.extraire(brut);
      expect(res.textePropre, 'Je vous conseille ce Meursault 2020 avec votre bar rôti.');
      expect(res.actions.length, 2);
      expect(res.actions[0].type, 'ajouter_envie');
      expect(res.actions[0].label, 'Ajouter Meursault 2020');
      expect(res.actions[0].payload['millesime'], 2020);
      expect(res.actions[1].type, 'preparer_service');
    });

    test('LigneDeFacture.fromJson applique bornes de quantité et valeurs par défaut', () {
      final l1 = LigneDeFacture.fromJson({
        'name': '  Côte-Rôtie Brune et Blonde  ',
        'producer': 'E. Guigal',
        'vintage': 2019,
        'quantity': 6,
        'unit_price': 52.5,
        'currency': 'EUR',
        'wine_type': 'red',
      });
      expect(l1.name, 'Côte-Rôtie Brune et Blonde');
      expect(l1.quantity, 6);
      expect(l1.unitPrice, 52.5);
      expect(l1.selectionnee, isTrue);

      final bornee = LigneDeFacture.fromJson({'name': 'Test', 'quantity': 999});
      expect(bornee.quantity, 200);

      final zero = LigneDeFacture.fromJson({'name': 'Test', 'quantity': 0});
      expect(zero.quantity, 1);

      // Pays optionnel (jamais France par défaut) et validation stricte YYYY-MM-DD de purchase_date :
      final italien = LigneDeFacture.fromJson({
        'name': 'Barolo Cannubi',
        'country': 'Italie',
        'purchase_date': '2026-05-12',
      });
      expect(italien.country, 'Italie');
      expect(italien.purchaseDate, '2026-05-12');

      final dateInvalide = LigneDeFacture.fromJson({
        'name': 'Riesling',
        'purchase_date': '12/05/2026',
      });
      expect(dateInvalide.country, isNull);
      expect(dateInvalide.purchaseDate, isNull);
    });

    test('ActionsDuSommelier masque un tag incomplet en fin de streaming et préserve la prose sans crochet', () {
      final streamPartiel = ActionsDuSommelier.extraire(
        'Je recommande ce Meursault.\n[ACTION: {"type": "ajouter_envie", "label": "Meursault',
      );
      expect(streamPartiel.textePropre, 'Je recommande ce Meursault.');
      expect(streamPartiel.actions, isEmpty);

      final sansCrochet = ActionsDuSommelier.extraire(
        'Note : [ACTION: {"type": "ajouter_envie", "label": "X"} puis une phrase normale [avec parenthèse].',
      );
      expect(sansCrochet.actions.length, 1);
      expect(sansCrochet.textePropre, contains('puis une phrase normale [avec parenthèse].'));
    });

    test('ChatService.sanitizeCustomerFacingText préserve les UUIDs dans [ACTION:] et [WINE_CARD:]', () {
      const uuid = '123e4567-e89b-12d3-a456-426614174000';
      const brut = 'Voici votre bouteille (ref $uuid).\n'
          '[WINE_CARD: {"id": "$uuid", "name": "Pauillac"}]\n'
          '[ACTION: {"type": "preparer_service", "label": "Service", "payload": {"bottle_id": "$uuid"}}]';
      final nettoye = ChatService.sanitizeCustomerFacingText(brut);
      expect(nettoye, contains('[WINE_CARD: {"id": "$uuid", "name": "Pauillac"}]'));
      expect(nettoye, contains('"bottle_id": "$uuid"'));
      // L'UUID exposé dans la prose est retiré :
      expect(nettoye.split('\n').first, isNot(contains(uuid)));
    });

    test('bouteilleApresDegustation efface opened_at et preservation_mode en sortie partielle et totale', () {
      final quand = DateTime.utc(2026, 6, 15);
      final partielle = bouteilleApresDegustation(quantite: 3, bues: 1, quand: quand);
      expect(partielle['quantity'], 2);
      expect(partielle.containsKey('opened_at'), isTrue);
      expect(partielle['opened_at'], isNull);
      expect(partielle['preservation_mode'], isNull);

      final totale = bouteilleApresDegustation(quantite: 1, bues: 1, quand: quand);
      expect(totale['status'], 'consumed');
      expect(totale['opened_at'], isNull);
      expect(totale['preservation_mode'], isNull);
    });

    test('EnviesRepository conserve la file hors-ligne, borne les champs et isole par utilisateur', () async {
      SharedPreferences.setMockInitialValues({});
      final repoA = EnviesRepository(null, userId: 'user-a');
      final repoB = EnviesRepository(null, userId: 'user-b');

      final ajoutee = await repoA.ajouter(
        nomLibre: 'Meursault Perrières',
        millesime: 9999, // hors bornes CHECK -> mis à null
        source: 'inconnu', // normalisé -> 'manuel'
      );
      expect(ajoutee.millesime, isNull);
      expect(ajoutee.source, 'manuel');

      expect((await repoA.lister()).map((e) => e.id), [ajoutee.id]);
      expect(await repoB.lister(), isEmpty);

      await repoA.marquerAchete(ajoutee.id, achete: true);
      expect((await repoA.lister()).first.estAchete, isTrue);

      await repoA.supprimer(ajoutee.id);
      expect(await repoA.lister(), isEmpty);
    });
  });
}
