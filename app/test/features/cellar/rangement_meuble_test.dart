import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/cellar/data/dernier_meuble_utilise.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/cellar.dart';
import 'package:chatmelier/features/cellar/domain/cellar_furniture.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/presentation/shelf_grid_view_sheet.dart';
import 'package:chatmelier/features/cellar/presentation/widgets/furniture_graphic_card.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/services/nettoyage_de_session.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FauxCellarRepository extends Fake implements CellarRepository {
  final List<Map<String, dynamic>> appels = [];

  @override
  Future<void> assignBottleToSlot({
    required String bottleId,
    required String? furnitureId,
    required String? slot,
    String? previousFurnitureId,
    String? previousSlot,
    String? existingOccupantBottleId,
    bool allowSwap = false,
    Map<String, ({String? furnitureId, String? slot})>? displacedBottles,
  }) async {
    appels.add({
      'bottleId': bottleId,
      'furnitureId': furnitureId,
      'slot': slot,
      'previousFurnitureId': previousFurnitureId,
      'previousSlot': previousSlot,
      'existingOccupantBottleId': existingOccupantBottleId,
      'allowSwap': allowSwap,
      'displacedBottles': displacedBottles,
    });
  }
}

CellarFurniture _meuble(String id, String nom, {int cols = 3, int rows = 3}) => CellarFurniture(
      id: id,
      cellarId: 'cave-1',
      name: nom,
      columns: cols,
      rows: rows,
      slotsMatrix: CellarFurniture.generateMatrix(shapeType: 'rectangle', columns: cols, rows: rows),
    );

Bottle _bouteille({
  String id = 'b-1',
  String nom = 'Château Chêne-Vieux',
  int quantity = 2,
  String? furnitureId,
  String? furnitureSlot,
}) =>
    Bottle(
      id: id,
      cellarId: 'cave-1',
      wineId: 'w-1',
      addedBy: 'u-1',
      ownerId: 'u-1',
      quantity: quantity,
      furnitureId: furnitureId,
      furnitureSlot: furnitureSlot,
      createdAt: DateTime(2026, 12, 12),
      wine: Wine(id: 'w-1', name: nom, type: 'red', country: 'France', region: 'Bordeaux', vintage: 2019),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DernierMeubleUtilise.reinitialiserMemoire();
    Langue.code = 'fr';
  });

  group('DernierMeubleUtilise (retour du 12/12 : mémoriser le dernier meuble)', () {
    test('persiste par cave et survit à la réinitialisation mémoire', () async {
      await DernierMeubleUtilise.enregistrer('cave-1', 'rack-cuisine');
      await DernierMeubleUtilise.enregistrer('cave-2', 'cave-sous-sol');

      expect(DernierMeubleUtilise.memoire('cave-1'), 'rack-cuisine');
      DernierMeubleUtilise.reinitialiserMemoire();
      expect(DernierMeubleUtilise.memoire('cave-1'), isNull);

      expect(await DernierMeubleUtilise.lire('cave-1'), 'rack-cuisine');
      expect(await DernierMeubleUtilise.lire('cave-2'), 'cave-sous-sol');
    });

    test('priorise le meuble de la bouteille, puis le dernier utilisé, puis le premier meuble', () {
      final meubles = [_meuble('ilot', 'Meuble Îlot'), _meuble('rack', 'Rack Cuisine')];

      expect(
        DernierMeubleUtilise.choisir(initialFurnitureId: 'ilot', dernierUtilise: 'rack', meubles: meubles),
        'ilot',
      );
      expect(
        DernierMeubleUtilise.choisir(initialFurnitureId: null, dernierUtilise: 'rack', meubles: meubles),
        'rack',
      );
      expect(
        DernierMeubleUtilise.choisir(initialFurnitureId: null, dernierUtilise: 'supprime', meubles: meubles),
        'ilot',
      );
      expect(DernierMeubleUtilise.choisir(meubles: const []), isNull);
    });

    test('la clé est incluse dans NettoyageDeSession.clesDuCompte', () {
      expect(NettoyageDeSession.clesDuCompte, contains(DernierMeubleUtilise.cle));
    });
  });

  group('Multi-emplacements en casier (retour du 12/12 : ranger 2 bouteilles)', () {
    test('parseSlots, formatSlots, removeSlot, replaceSlot et describeSlotCode', () {
      expect(CellarFurniture.parseSlots(null), isEmpty);
      expect(CellarFurniture.parseSlots('a8, b8 , A8'), orderedEquals(['A8', 'B8']));
      expect(CellarFurniture.parseSlots('Étagère 2'), orderedEquals(['Étagère 2']));

      expect(CellarFurniture.formatSlots(['a8', 'B8', 'a8']), 'A8, B8');
      expect(CellarFurniture.formatSlots(['a8']), 'A8');
      expect(CellarFurniture.formatSlots(const []), isNull);

      expect(CellarFurniture.removeSlot('A8, B8', 'a8'), 'B8');
      expect(CellarFurniture.removeSlot('A8', 'A8'), isNull);

      expect(CellarFurniture.replaceSlot('A8, B8', 'B8', 'C8'), 'A8, C8');
      expect(CellarFurniture.replaceSlot('A8, B8', 'B8', null), 'A8');

      expect(CellarFurniture.describeSlotCode('A8'), 'A8 (1ère colonne, 8e rangée)');
      expect(CellarFurniture.describeSlotCode('A8, B8'), 'A8, B8');
    });

    test('trimSlotsForQuantity libère un casier quand la quantité diminue', () {
      expect(CellarFurniture.trimSlotsForQuantity('A8, B8', 2), 'A8, B8');
      expect(CellarFurniture.trimSlotsForQuantity('A8, B8', 1), 'A8');
      expect(CellarFurniture.trimSlotsForQuantity('A8, B8, C8', 2), 'A8, B8');
      expect(CellarFurniture.trimSlotsForQuantity('Étagère 2', 1), 'Étagère 2');
      expect(CellarFurniture.trimSlotsForQuantity('A8, B8', 0), isNull);
    });

    test('preparerDon libère le casier en trop lors d\'un don partiel', () {
      final b = _bouteille(quantity: 2, furnitureId: 'rack', furnitureSlot: 'A8, B8');
      final don = CellarRepository.preparerDon(
        bottle: b,
        quantity: 1,
        recipient: 'Axel',
        giftedAt: DateTime(2026, 12, 12),
      );
      expect(don.majMere['quantity'], 1);
      expect(don.majMere['furniture_slot'], 'A8');
    });

    test('OfflineStorageService efface meuble/emplacement à null et libère un casier à la consommation', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = OfflineStorageService(prefs);
      await storage.saveCachedCellars([
        Cellar(id: 'cave-1', name: 'Cave', ownerId: 'u-1', createdAt: DateTime(2026, 12, 12)),
      ]);
      await storage.saveCachedBottles('cave-1', [
        _bouteille(id: 'b-1', quantity: 2, furnitureId: 'rack', furnitureSlot: 'A8, B8'),
      ]);

      await storage.applyOfflineConsume('cave-1', 'b-1');
      var b = storage.getCachedBottles('cave-1').single;
      expect(b.quantity, 1);
      expect(b.furnitureSlot, 'A8');

      await storage.applyOfflineUpdateBottle('b-1', {'furniture_id': null, 'furniture_slot': null});
      b = storage.getCachedBottles('cave-1').single;
      expect(b.furnitureId, isNull);
      expect(b.furnitureSlot, isNull);
    });

    testWidgets('ShelfGridViewSheet rouvre sur le dernier meuble utilisé', (tester) async {
      final meubles = [_meuble('ilot', 'Meuble Îlot'), _meuble('rack', 'Rack Cuisine')];
      await DernierMeubleUtilise.enregistrer('cave-1', 'rack');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cellarFurnitureProvider('cave-1').overrideWith((_) async => meubles),
            bottlesProvider('cave-1').overrideWith((_) async => const []),
          ],
          child: const MaterialApp(
            locale: Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: ShelfGridViewSheet(cellarId: 'cave-1'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Rack Cuisine (3x3)'), findsOneWidget);
    });

    testWidgets('ShelfGridViewSheet permet de ranger 2 bouteilles dans 2 casiers (A1, B1)', (tester) async {
      final meubles = [_meuble('rack', 'Rack Cuisine', cols: 3, rows: 2)];
      final bouteille = _bouteille(id: 'b-2', quantity: 2, furnitureId: 'rack', furnitureSlot: 'A1');
      final fauxRepo = _FauxCellarRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cellarFurnitureProvider('cave-1').overrideWith((_) async => meubles),
            bottlesProvider('cave-1').overrideWith((_) async => [bouteille]),
            cellarRepositoryProvider.overrideWithValue(fauxRepo),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: ShelfGridViewSheet(
                cellarId: 'cave-1',
                initialFurnitureId: 'rack',
                bottleToPlace: bouteille,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // A1 est déjà présélectionné (1/2)
      expect(find.text('Enregistrer (1/2)'), findsOneWidget);

      // On touche B1 pour placer la 2e bouteille
      await tester.tap(find.text('B1'));
      await tester.pump();

      expect(find.text('Enregistrer (2/2)'), findsOneWidget);
      expect(find.text('A1, B1'), findsOneWidget);

      // On valide l'enregistrement
      await tester.tap(find.text('Enregistrer (2/2)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(fauxRepo.appels, hasLength(1));
      expect(fauxRepo.appels.single['bottleId'], 'b-2');
      expect(fauxRepo.appels.single['furnitureId'], 'rack');
      expect(fauxRepo.appels.single['slot'], 'A1, B1');
      expect(DernierMeubleUtilise.memoire('cave-1'), 'rack');
    });

    testWidgets('FurnitureGraphicCard affiche 1/2 rangée puis met en évidence les 2 casiers (A1, B1)', (tester) async {
      final meubles = [_meuble('rack', 'Rack Cuisine', cols: 3, rows: 2)];
      final unePlace = _bouteille(id: 'b-3', quantity: 2, furnitureId: 'rack', furnitureSlot: 'A1');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cellarFurnitureProvider('cave-1').overrideWith((_) async => meubles),
            bottlesProvider('cave-1').overrideWith((_) async => [unePlace]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: FurnitureGraphicCard(bottle: unePlace)),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('1/2 rangée'), findsOneWidget);
      expect(find.text('Ranger (1/2)'), findsOneWidget);
      expect(find.byIcon(Icons.wine_bar), findsOneWidget);

      final deuxPlaces = _bouteille(id: 'b-3', quantity: 2, furnitureId: 'rack', furnitureSlot: 'A1, B1');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cellarFurnitureProvider('cave-1').overrideWith((_) async => meubles),
            bottlesProvider('cave-1').overrideWith((_) async => [deuxPlaces]),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: FurnitureGraphicCard(bottle: deuxPlaces)),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('A1, B1  •  2/2 rangées'), findsOneWidget);
      expect(find.text('Déplacer'), findsOneWidget);
      expect(find.byIcon(Icons.wine_bar), findsNWidgets(2));
    });
  });
}
