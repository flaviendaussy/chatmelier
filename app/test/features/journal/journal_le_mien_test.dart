// Caro, 06/11 : « pas la note de Flavien ». Le journal montre les siennes ; « Toute la cave » montre
// celles des autres membres, à leur nom, et on ne peut pas les supprimer.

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

  TastingEntry d(String id, String qui, String vin) =>
      TastingEntry(id: id, userId: qui, wineId: 'w$id', wineName: vin, wineType: 'red', rating: 8, consumedAt: DateTime(2026, 11, 6));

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

  final toute = find.byKey(const ValueKey('journal-toute-la-cave'));

  testWidgets('les siennes par défaut, celles de la cave à la demande', (t) async {
    await ouvrir(t, [d('1', 'caro', 'Muscat'), d('2', 'flavien', 'Côtes du Rhône')]);
    expect(find.textContaining('Muscat'), findsOneWidget);
    expect(find.textContaining('Côtes du Rhône'), findsNothing);
    await t.ensureVisible(toute);
    await t.tap(toute);
    await t.pumpAndSettle();
    expect(find.textContaining('Côtes du Rhône'), findsOneWidget);
    expect(find.text('👤 Flavien'), findsOneWidget);
    final carte = find.ancestor(of: find.textContaining('Côtes du Rhône'), matching: find.byType(Dismissible));
    expect(t.widget<Dismissible>(carte).direction, DismissDirection.none);
    final mienne = find.ancestor(of: find.textContaining('Muscat'), matching: find.byType(Dismissible));
    expect(t.widget<Dismissible>(mienne).direction, DismissDirection.endToStart);
  });

  testWidgets('seul dans sa cave : pas de pastille « Toute la cave »', (t) async {
    await ouvrir(t, [d('1', 'caro', 'Muscat')]);
    expect(toute, findsNothing);
    expect(find.textContaining('Muscat'), findsOneWidget);
  });

  testWidgets('rien à soi, mais des notes dans la cave : on peut les voir', (t) async {
    await ouvrir(t, [d('2', 'flavien', 'Côtes du Rhône')]);
    await t.ensureVisible(toute);
    await t.tap(toute);
    await t.pumpAndSettle();
    expect(find.textContaining('Côtes du Rhône'), findsOneWidget);
  });
}
