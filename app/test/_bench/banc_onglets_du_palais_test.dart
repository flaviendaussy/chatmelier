// Banc : combien coûte chacun des quatre onglets des Courbes de goût, et d'où vient ce coût (signalé le 28/12).
// Les durées sont celles du mode débogage : elles se comparent entre elles, pas à un téléphone.
//
//     flutter test test/_bench/banc_onglets_du_palais_test.dart

import 'package:chatmelier/features/auth/data/palais_v3_provider.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/carte_des_gouts.dart';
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

const _vins = [
  ('Bandol', 'Bandol', 'Provence', 'France', 'red', 'Mourvèdre'),
  ('Chablis', 'Chablis', 'Bourgogne', 'France', 'white', 'Chardonnay'),
  ('Barolo', 'Barolo', 'Piémont', 'Italie', 'red', 'Nebbiolo'),
  ('Sancerre', 'Sancerre', 'Loire', 'France', 'white', 'Sauvignon Blanc'),
  ('Rioja', 'Rioja', 'Rioja', 'Espagne', 'red', 'Tempranillo'),
  ('Tavel', 'Tavel', 'Rhône', 'France', 'rosé', 'Grenache'),
  ('Champagne', 'Champagne', 'Champagne', 'France', 'sparkling', 'Pinot Noir'),
  ('Margaux', 'Margaux', 'Bordeaux', 'France', 'red', 'Cabernet Sauvignon'),
];

Wine _vin(int i) {
  final v = _vins[i % _vins.length];
  return Wine(id: 'w$i', name: '${v.$1} n° $i', producer: 'Domaine $i', appellation: v.$2, region: v.$3, country: v.$4,
      type: v.$5, vintage: 2010 + i % 12, grapes: [Grape(name: v.$6)], drinkStart: 2018, drinkEnd: 2034);
}

List<TastingEntry> _journal(int n, String prefixe) => [
      for (var i = 0; i < n; i++)
        TastingEntry(id: '$prefixe$i', wineId: 'w$i', wineName: _vin(i).name, producer: _vin(i).producer, vintage: _vin(i).vintage,
            appellation: _vin(i).appellation, region: _vin(i).region, country: _vin(i).country, wineType: _vin(i).type,
            grapes: _vin(i).grapes, rating: 5 + (i * 7 % 10) / 2, ratingScale: 10, consumedAt: DateTime(2026, 1 + i % 12, 1 + i % 28)),
    ];

TasteProfile _profil(String id, String nom, {bool moi = false}) => TasteProfile(
      id: id, name: nom, isPrimary: moi, friendUserId: moi ? null : id,
      avgAcidityPreference: 0.7, avgTanninPreference: 0.7, avgBodyPreference: 0.7, avgOakPreference: 0.4,
      favoriteGrapes: const ['Mourvèdre', 'Chardonnay'], favoriteRegions: const ['Provence', 'Bourgogne']);

/// Un journal, une cave et un profil de taille réelle.
(List<TastingEntry>, List<Bottle>, TasteProfile) jeu() => (
      _journal(60, 't'),
      [
        for (var i = 0; i < 100; i++)
          Bottle(id: 'b$i', wineId: 'w$i', cellarId: 'c', wine: _vin(i), addedBy: 'moi', ownerId: 'moi', createdAt: DateTime(2026)),
      ],
      _profil('moi', 'Moi', moi: true),
    );

int _chrono(void Function() f, {int fois = 5}) {
  f();
  final c = Stopwatch()..start();
  for (var i = 0; i < fois; i++) {
    f();
  }
  return c.elapsedMicroseconds ~/ fois;
}

void main() {
  testWidgets('les quatre onglets', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.4;
    addTearDown(tester.view.reset);
    final (journal, cave, moi) = jeu();
    final profils = [moi, for (final i in [1, 2, 3]) _profil('ami:$i', 'Ami $i')];
    var lecturesDAmis = 0;
    final modele = ModelePalaisV3.entrainer(journal: journal, profil: moi, bouteillesCave: cave);

    // ignore: avoid_print
    void dire(String quoi, int us) => print('${quoi.padRight(48)} ${(us / 1000).toStringAsFixed(1).padLeft(8)} ms');
    dire('ModelePalaisV3.entrainer', _chrono(() => ModelePalaisV3.entrainer(journal: journal, profil: moi, bouteillesCave: cave)));
    dire('CarteDesGouts.pour (60 vins)', _chrono(() => CarteDesGouts.pour(moi, 'rouge', journal)));
    dire('DecouverteTerroirsService.calculer', _chrono(() => DecouverteTerroirsService.calculer(
        palais: moi, modeleV3: modele, journal: journal, cave: cave, envies: const [], idsMasques: const {}), fois: 3));

    await tester.pumpWidget(ProviderScope(
      overrides: [
        tasteProfilesListProvider.overrideWith((_) async => profils),
        mesDegustationsProvider.overrideWith((_) async => journal),
        tastingLogProvider.overrideWith((_) async => journal),
        bouteillesDeMesCavesProvider.overrideWith((_) async => cave),
        bottlesProvider.overrideWith((_, __) async => cave),
        enviesProvider.overrideWith((_) async => const <EnvieVin>[]),
        palaisDesAmisProvider.overrideWith((_) async => const <TasteProfile>[]),
        modelePalaisV3Provider.overrideWithValue(modele),
        vinsGoutesDUnAmiProvider.overrideWith((_, ami) async {
          lecturesDAmis++;
          return _journal(30, ami);
        }),
      ],
      child: const MaterialApp(home: Scaffold(body: TasteProfileRadarScreen())),
    ));
    await tester.pumpAndSettle();

    for (var tour = 1; tour <= 3; tour++) {
      for (final nom in ['Together', 'Comparison', 'Discover', 'Individual']) {
        final fr = {'Together': 'Ensemble', 'Comparison': 'Comparaison', 'Discover': 'À découvrir', 'Individual': 'Individuel'}[nom]!;
        final bouton = find.text(fr).evaluate().isNotEmpty ? find.text(fr) : find.text(nom);
        final c = Stopwatch()..start();
        await tester.tap(bouton.first);
        await tester.pump();
        final premiere = c.elapsedMicroseconds;
        c.reset();
        var images = 0;
        while (tester.binding.hasScheduledFrame && images < 60) {
          await tester.pump(const Duration(milliseconds: 16));
          images++;
        }
        dire('tour $tour · $fr : première image', premiere);
        dire('          puis $images images, chacune', images == 0 ? 0 : c.elapsedMicroseconds ~/ images);
      }
    }
    // ignore: avoid_print
    print('lectures des vins des amis sur le serveur : $lecturesDAmis (3 amis)');
    tester.takeException();
  });
}
