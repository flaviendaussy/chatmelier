// La revue du 05/12 : le « Quiz sommelier » complète SA dégustation (jamais celle d'un autre membre de la cave),
// et « À noter » ne montre que les siennes, sans note.

import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() => Langue.code = 'fr');

  TastingEntry d(String id, String qui, String vin, {double? note}) => TastingEntry(
      id: id, userId: qui, wineId: 'w$id', wineName: vin, wineType: 'red', rating: note, consumedAt: DateTime.now().subtract(const Duration(days: 1)));

  Future<void> ouvrir(WidgetTester t, List<TastingEntry> entrees) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(
            const User(id: 'caro', appMetadata: {}, userMetadata: {}, aud: 'authenticated', createdAt: '2026-09-01T00:00:00Z')),
        tastingLogProvider.overrideWith((ref) async => entrees),
        friendsListProvider.overrideWith((ref) async => [
              Friend.fromJson(const {
                'id': 'a1',
                'friend_id': 'flavien',
                'display_name': 'Flavien',
                'username': 'flavien',
                'status': 'accepted',
              }),
            ]),
      ],
      child: const MaterialApp(
        locale: Locale('fr'),
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: JournalScreen(),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('le Quiz sommelier : sur ses dégustations, jamais sur celles d\'un autre membre', (t) async {
    await ouvrir(t, [d('1', 'caro', 'Muscat', note: 8), d('2', 'flavien', 'Côtes du Rhône', note: 7)]);
    expect(find.text('Quiz sommelier'), findsOneWidget, reason: 'la sienne');
    final toute = find.byKey(const ValueKey('journal-toute-la-cave'));
    await t.ensureVisible(toute);
    await t.tap(toute);
    await t.pumpAndSettle();
    expect(find.textContaining('Côtes du Rhône'), findsWidgets);
    expect(find.text('Quiz sommelier'), findsOneWidget, reason: 'toujours une seule : celle de Flavien n\'en a pas');
  });

  testWidgets('« À noter » : les siennes sans note, pas celles des autres', (t) async {
    await ouvrir(t, [d('1', 'caro', 'Muscat'), d('2', 'flavien', 'Côtes du Rhône'), d('3', 'caro', 'Cornas', note: 9)]);
    expect(find.byKey(const ValueKey('bandeau-a-noter')), findsOneWidget);
    expect(find.text('À noter (1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('noter-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('noter-2')), findsNothing);
    expect(find.byKey(const ValueKey('noter-3')), findsNothing);
  });
}
