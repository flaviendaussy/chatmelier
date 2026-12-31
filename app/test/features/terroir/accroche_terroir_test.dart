import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/terroir/domain/carnet_terroir_resolver.dart';
import 'package:chatmelier/features/terroir/presentation/carnet_terroir_sheet.dart';
import 'package:chatmelier/features/terroir/presentation/widgets/accroche_terroir.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 31/12, Flavien : « si on le surfaçait un peu plus, ça pourrait être un peu plus vu par les utilisateurs ».
Wine _vin(String appellation, String region, String pays, {int? annee, String type = 'red', String? domaine}) => Wine(
    id: appellation, name: appellation, appellation: appellation, region: region, country: pays, vintage: annee, type: type, producer: domaine);

List<FaitDeTerroir> _faits(Wine v) => FaitDeTerroir.pour(v, CarnetTerroirResolver.resoudrePourVin(v)!);

void main() {
  test('le millésime raconté passe devant ; sans lui, l\'histoire du lieu, et la règle en dernier', () {
    final bandol = _faits(_vin('Bandol', 'Provence', 'France', annee: 2003));
    expect(bandol.first.onglet, OngletCarnetTerroir.grandesAnnees);
    expect(bandol.first.titre, startsWith('2003'));
    for (final v in [_vin('Barolo', 'Piémont', 'Italie'), _vin('Chablis', 'Bourgogne', 'France', type: 'white')]) {
      final faits = _faits(v);
      expect(faits.first.titre, 'Son histoire', reason: v.name);
      expect(faits.last.titre, 'La règle de l\'appellation', reason: v.name);
    }
  });

  test('dans sa cave, un autre fait chaque jour, le même toute la journée', () {
    final faits = _faits(_vin('Barolo', 'Piémont', 'Italie'));
    FaitDeTerroir? le(int jour, [int heure = 9]) => FaitDeTerroir.choisir(faits, tournerLe: DateTime(2027, 1, jour, heure));
    expect({for (var j = 1; j <= faits.length; j++) le(j)!.titre}, hasLength(faits.length));
    expect(le(3, 0)!.titre, le(3, 23)!.titre);
    expect(FaitDeTerroir.choisir(const []), isNull);
  });

  Future<void> poser(WidgetTester tester, Wine vin, {double texte = 1}) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(texte)),
          child: Scaffold(body: ListView(children: [AccrocheTerroir(vin: vin, lieu: 'essai')])),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('sans fiche vérifiée, rien ne s\'affiche', (tester) async {
    await poser(tester, _vin('Appellation Imaginaire', 'Nulle Part', 'Atlantide'));
    expect(find.byKey(const ValueKey('accroche-terroir')), findsNothing);
  });

  testWidgets('un toucher ouvre le Carnet sur l\'onglet du fait montré ; le texte tient au double', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await poser(tester, _vin('Bandol', 'Provence', 'France', annee: 2003), texte: 2);
    expect(tester.takeException(), isNull);
    await poser(tester, _vin('Bandol', 'Provence', 'France', annee: 2003));
    await tester.tap(find.byKey(const ValueKey('accroche-terroir')));
    await tester.pumpAndSettle();
    final feuille = tester.widget<CarnetTerroirSheet>(find.byType(CarnetTerroirSheet));
    expect(feuille.ongletInitial, OngletCarnetTerroir.grandesAnnees);
  });
}
