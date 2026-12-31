// 28/12, un retour : « Je souhaiterais voir la fiche de ce vin », depuis la liste d'envies. Toucher un vin repéré
// ne faisait rien ; seuls les domaines et les appellations s'ouvraient.

import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/envies/domain/fiche_dune_envie.dart';
import 'package:chatmelier/features/envies/presentation/liste_envies_sheet.dart';
import 'package:chatmelier/features/scan/data/historique_consultations.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

EnvieVin _envie({String nom = 'Tempier Bandol', String? producteur, int? millesime, String? couleur}) => EnvieVin(
      id: '1',
      nomLibre: nom,
      producteur: producteur,
      millesime: millesime,
      couleur: couleur,
      region: 'Provence',
      createdAt: DateTime(2026, 12, 20),
    );

ScanResult _lue({String nom = 'Tempier Bandol', String? producteur, int? millesime}) => ScanResult(
      name: nom,
      producer: producteur,
      vintage: millesime,
      wineType: 'red',
      country: 'France',
      region: 'Provence',
      summary: 'Lue au rayon',
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('la fiche déjà lue est reconnue, sans confondre deux millésimes ni deux domaines', () {
    expect(FicheDUneEnvie.dejaLue(_envie(nom: 'tempier  bandol'), [_lue()])?.summary, 'Lue au rayon');
    expect(FicheDUneEnvie.dejaLue(_envie(millesime: 2019), [_lue(millesime: 2020)]), isNull);
    expect(FicheDUneEnvie.dejaLue(_envie(producteur: 'Tempier'), [_lue(producteur: 'Pibarnon')]), isNull);
    expect(FicheDUneEnvie.dejaLue(_envie(nom: ''), [_lue()]), isNull);
  });

  Future<Map<String, dynamic>?> toucher(WidgetTester tester, EnvieVin envie,
      {List<ScanResult> lues = const [], Future<void> Function()? puis}) async {
    Map<String, dynamic>? recu;
    final routeur = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: ListeEnviesSheet())),
      GoRoute(
        path: '/scan/consulter',
        builder: (_, etat) {
          recu = Map<String, dynamic>.from(etat.extra! as Map);
          return const Scaffold(body: Text('fiche ouverte'));
        },
      ),
    ]);
    addTearDown(routeur.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        enviesProvider.overrideWith((_) async => [envie]),
        historiqueConsultationsProvider.overrideWith((_) async => [for (final v in lues) FicheConsultee(v, DateTime(2026, 12, 20))]),
      ],
      child: MaterialApp.router(routerConfig: routeur),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(envie.titreAffiche));
    await tester.pumpAndSettle();
    if (puis != null) await puis();
    return recu;
  }

  testWidgets('un vin déjà lu rouvre sa fiche complète, sans nouvelle lecture', (tester) async {
    final recu = await toucher(tester, _envie(couleur: 'red'), lues: [_lue()]);
    expect(find.text('fiche ouverte'), findsOneWidget);
    expect((recu!['scanResult'] as ScanResult).summary, 'Lue au rayon');
  });

  testWidgets('jamais lu : la fiche avec ce que l\'envie sait', (tester) async {
    final recu = await toucher(tester, _envie(couleur: 'rosé', producteur: 'Tempier', millesime: 2023));
    final fiche = recu!['scanResult'] as ScanResult;
    expect((fiche.name, fiche.producer, fiche.vintage, fiche.wineType, fiche.region), ('Tempier Bandol', 'Tempier', 2023, 'rosé', 'Provence'));
  });

  testWidgets('sans couleur : elle se demande, elle ne s\'invente pas', (tester) async {
    final recu = await toucher(tester, _envie(), puis: () async {
      expect(find.text('fiche ouverte'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('couleur-white')));
      await tester.pumpAndSettle();
    });
    expect(find.text('fiche ouverte'), findsOneWidget);
    expect((recu!['scanResult'] as ScanResult).wineType, 'white');
  });
}
