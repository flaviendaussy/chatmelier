import 'package:chatmelier/features/auth/data/corrections_de_la_carte.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/presentation/widgets/courbes_de_gout.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/features/menu_scan/presentation/gouts_de_la_table.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Les goûts de la table (24/12) : une courbe par convive, celle d'un ami dessinée par ses vins goûtés, que le
/// serveur partage entre amis (migration 20261202050000) ; en doré, ce qui plaît à tous.
void main() {
  setUp(() => Langue.estFr = true);

  testWidgets('une courbe par convive ; les vins d\'un ami se demandent, pas ceux d\'un invité de passage', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final demandes = <String>[];
    const palais = TasteProfile(id: 'p', name: 'P', isPrimary: true, favoriteTypes: ['Rouge']);
    final convives = [
      GuestProfile.fromTasteProfile(palais, nom: 'Flavien').copie(id: 'moi'),
      GuestProfile.fromTasteProfile(palais, nom: 'Anna').copie(id: 'guest_ami_u-anna'),
      const GuestProfile(id: 'd_arthur', name: 'Arthur', favoriteTypes: ['Rouge']),
      // Venue par le QR : le serveur ne dit pas son compte, son prénom est celui d'une amie de la liste.
      GuestProfile.fromTasteProfile(palais, nom: 'Inès').copie(id: 'd_ines'),
      const GuestProfile(id: 'd_paul', name: 'Paul', neBoitPas: true),
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mesDegustationsProvider.overrideWith((ref) async => const <TastingEntry>[]),
        correctionsDeLaCarteProvider.overrideWith((ref) async => const <String, Map<String, double>>{}),
        tasteProfilesListProvider.overrideWith((ref) async => const [palais]),
        friendsListProvider.overrideWith((ref) async => const [
              Friend(id: 'f1', friendUserId: 'u-ines', displayName: 'Inès', username: 'ines', status: 'accepted', tasteProfile: palais),
            ]),
        vinsGoutesDUnAmiProvider.overrideWith((ref, id) async {
          demandes.add(id);
          return [
            TastingEntry.fromJson({
              'id': 't1', 'wine_id': 'w1', 'rating': 9, 'rating_scale': 10, 'consumed_at': '2026-11-20T20:00:00Z',
              'wines': {'name': 'Morgon', 'wine_type': 'red', 'region': 'Beaujolais', 'grapes': ['Gamay']},
            }),
          ];
        }),
      ],
      child: MaterialApp(
        home: Scaffold(body: GoutsDeLaTable(convives: convives, idLecteur: 'moi', nomAffiche: (g) => g.name)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    List<String> montres() => [for (final j in tester.widget<CourbesDeGout>(find.byType(CourbesDeGout)).jeux) j.nom];
    Color couleurDe(String nom) => tester.widget<CourbesDeGout>(find.byType(CourbesDeGout)).jeux.firstWhere((j) => j.nom == nom).couleur;

    expect(montres(), ['Flavien', 'Anna', 'Arthur', 'Inès'], reason: 'Paul ne boit pas ce soir');
    expect(demandes, unorderedEquals(['u-anna', 'u-ines']), reason: 'un invité de passage n\'a pas de compte connu');
    expect(find.text('plaît à tous'), findsOneWidget);
    expect({for (final n in montres()) couleurDe(n)}, hasLength(4));
    expect(couleurDe('Flavien'), CouleursDesConvives.moi);

    // Cacher quelqu'un ne repeint pas les autres.
    final couleurDInes = couleurDe('Inès');
    await tester.tap(find.byKey(const ValueKey('montrer-guest_ami_u-anna')));
    await tester.tap(find.byKey(const ValueKey('montrer-d_arthur')));
    await tester.pumpAndSettle();
    expect(montres(), ['Flavien', 'Inès']);
    expect(couleurDe('Inès'), couleurDInes);

    // Il reste toujours quelqu'un.
    await tester.tap(find.byKey(const ValueKey('montrer-moi')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('montrer-d_ines')));
    await tester.pumpAndSettle();
    expect(montres(), ['Inès']);
    expect(find.text('plaît à tous'), findsNothing);
  });
}
