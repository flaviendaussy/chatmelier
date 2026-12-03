import 'package:chatmelier/features/auth/data/corrections_de_la_carte.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/features/menu_scan/presentation/radar_de_la_table.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le radar de la table (maquette validée le 02/12) : en vue détaillée, un ami assis par l'hôte montre le
/// nuage de ses vins goûtés, que le serveur partage entre amis (migration 20261202050000).
void main() {
  setUp(() => Langue.estFr = true);

  testWidgets('en détail, choisir un ami assis va chercher ses vins goûtés ; un invité de passage, non', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final demandes = <String>[];
    const palais = TasteProfile(id: 'p', name: 'P', isPrimary: true, favoriteTypes: ['Rouge']);
    final convives = [
      GuestProfile.fromTasteProfile(palais, nom: 'Flavien').copie(id: 'moi'),
      GuestProfile.fromTasteProfile(palais, nom: 'Caro').copie(id: 'guest_ami_u-caro'),
      const GuestProfile(id: 'd_arthur', name: 'Arthur', favoriteTypes: ['Rouge']),
      // Venue par le QR : le serveur ne dit pas son compte, son prénom est celui d'une amie de la liste.
      GuestProfile.fromTasteProfile(palais, nom: 'Inès').copie(id: 'd_ines'),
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
        home: Scaffold(body: RadarDeLaTable(convives: convives, idLecteur: 'moi', nomAffiche: (g) => g.name)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(demandes, isEmpty, reason: 'la vue simple n\'a besoin de personne');

    await tester.tap(find.text('Détaillée'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ceux de vos amis'), findsOneWidget, reason: 'seul, son propre nuage');
    // Caro et soi : deux personnes, chacune en plages — aucun nuage, rien à demander.
    await tester.tap(find.byKey(const ValueKey('montrer-guest_ami_u-caro')));
    await tester.pumpAndSettle();
    expect(demandes, isEmpty);
    expect(find.textContaining('deux nuages ne se liraient plus'), findsOneWidget);
    // Caro seule : son nuage.
    await tester.tap(find.byKey(const ValueKey('montrer-moi')));
    await tester.pumpAndSettle();
    expect(demandes, ['u-caro']);

    // Arthur, venu par le QR, n'est pas un ami de la liste : rien. Inès, si (son prénom).
    await tester.tap(find.byKey(const ValueKey('montrer-d_arthur')));
    await tester.tap(find.byKey(const ValueKey('montrer-guest_ami_u-caro')));
    await tester.pumpAndSettle();
    expect(demandes, ['u-caro'], reason: 'un invité de passage n\'a pas de compte connu');
    await tester.tap(find.byKey(const ValueKey('montrer-d_ines')));
    await tester.tap(find.byKey(const ValueKey('montrer-d_arthur')));
    await tester.pumpAndSettle();
    expect(demandes, ['u-caro', 'u-ines']);
  });
}
