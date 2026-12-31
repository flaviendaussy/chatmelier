// 28/12 : les onglets des Courbes de goût étaient lents. « À découvrir » cherchait les domaines de cinq cents
// terroirs pour en montrer dix-huit, à chaque affichage et avant de dessiner quoi que ce soit ; et les vins d'un
// ami repartaient au serveur à chaque passage sur un onglet.

import 'package:chatmelier/features/auth/data/palais_v3_provider.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/decouverte_terroirs_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/v3/modele_palais_v3.dart';
import 'package:chatmelier/features/auth/presentation/taste_profile_radar_screen.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

TasteProfile _palais(String id, {bool moi = false, double tanins = 0.7}) => TasteProfile(
      id: id,
      name: moi ? 'Moi' : 'Ami',
      isPrimary: moi,
      friendUserId: moi ? null : id,
      avgAcidityPreference: 0.7,
      avgTanninPreference: tanins,
      avgBodyPreference: 0.7,
      avgOakPreference: 0.3,
    );

final _journal = [
  for (final (i, nom) in ['Bandol', 'Gigondas', 'Barolo', 'Rioja'].indexed)
    TastingEntry(
      id: 't$i',
      wineId: 'w$i',
      wineName: nom,
      appellation: nom,
      wineType: 'red',
      country: 'France',
      grapes: const [Grape(name: 'Mourvèdre')],
      rating: 8.5,
      ratingScale: 10,
      consumedAt: DateTime(2026, 12, 1 + i),
    ),
];

void main() {
  test('changer de pays ou de couleur ne réévalue pas ; changer de palais, si', () {
    final a = _palais('a', moi: true);
    ResultatDecouverte calcul(TasteProfile p, {String? pays}) => DecouverteTerroirsService.calculer(
        palais: p, modeleV3: null, journal: _journal, cave: const [], envies: const [], filtrePays: pays);

    calcul(a, pays: 'Portugal');
    expect(DecouverteTerroirsService.dejaEvalue(a, null), isFalse, reason: 'un pays seulement');
    final tous = calcul(a);
    expect(DecouverteTerroirsService.dejaEvalue(a, null), isTrue);

    final b = _palais('b', moi: true, tanins: 0.1);
    expect(DecouverteTerroirsService.dejaEvalue(b, null), isFalse);
    final autres = calcul(b);
    double? note(ResultatDecouverte r) => r.recommandations.firstWhere((x) => x.couleur == 'red').score;
    expect(note(autres), isNot(note(tous)), reason: 'les notes d\'un palais ne servent pas à un autre');
    expect([for (final r in calcul(a).recommandations) (r.fiche.id, r.score)], [for (final r in tous.recommandations) (r.fiche.id, r.score)]);
  });

  testWidgets('l\'onglet s\'ouvre avant le calcul, et les vins d\'un ami ne se relisent pas', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // Large : la police des essais est bien plus large que la vraie.
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.4;
    addTearDown(tester.view.reset);
    final moi = _palais('moi', moi: true, tanins: 0.65);
    var lectures = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tasteProfilesListProvider.overrideWith((_) async => [moi, _palais('ami')]),
        mesDegustationsProvider.overrideWith((_) async => _journal),
        tastingLogProvider.overrideWith((_) async => _journal),
        bouteillesDeMesCavesProvider.overrideWith((_) async => const <Bottle>[]),
        bottlesProvider.overrideWith((_, __) async => const <Bottle>[]),
        enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
        palaisDesAmisProvider.overrideWith((_) async => const <TasteProfile>[]),
        modelePalaisV3Provider.overrideWithValue(ModelePalaisV3.entrainer(journal: _journal, profil: moi)),
        vinsGoutesDUnAmiProvider.overrideWith((_, ami) async {
          lectures++;
          return _journal;
        }),
      ],
      child: const MaterialApp(home: Scaffold(body: TasteProfileRadarScreen())),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('À découvrir'));
    await tester.pump();
    expect(find.byKey(const ValueKey('decouvrir-en-cours')), findsOneWidget, reason: 'dessiné avant de calculer');
    await tester.pump();
    expect(find.byKey(const ValueKey('onglet-a-decouvrir')), findsOneWidget);
    await tester.pumpAndSettle();

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Comparaison'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('À découvrir'));
      await tester.pump();
      expect(find.byKey(const ValueKey('onglet-a-decouvrir')), findsOneWidget, reason: 'déjà calculé : tout de suite');
      await tester.pumpAndSettle();
    }
    expect(lectures, 1);
  });
}
