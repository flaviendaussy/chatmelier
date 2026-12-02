// Retour terrain (novembre 2026) : lue avant d'avoir noté, la note de l'autre devient la sienne.

import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/friends/domain/user_notification.dart';
import 'package:chatmelier/features/journal/domain/note_masquee.dart';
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
  final soir = DateTime(2026, 12, 1, 21);

  TastingEntry d({String qui = 'flavien', double? note = 9, List<String> convives = const [], String vin = 'Barolo', DateTime? quand}) => TastingEntry(
      id: '$qui-$vin', userId: qui, wineId: 'w', wineName: vin, producer: 'Vietti', vintage: 2019, wineType: 'red', rating: note,
      tastingNotes: 'immense', coTasters: convives, consumedAt: quand ?? soir);
  UserNotification invitation({String vin = 'Barolo', int millesime = 2019, DateTime? quand}) => UserNotification(
      id: 'i', userId: 'caro', actorId: 'flavien', type: 'invitation_a_noter', title: '', body: '',
      data: {'vin': {'nom': vin, 'producteur': 'Vietti', 'millesime': millesime}}, createdAt: quand ?? soir);
  bool masquee(TastingEntry e, {List<TastingEntry> miennes = const [], List<UserNotification> invitations = const [], DateTime? le}) =>
      NoteMasquee.pour(e, moi: 'caro', prenom: 'Caro', miennes: miennes, invitations: invitations, maintenant: le ?? soir.add(const Duration(hours: 1)));

  test('invitée à noter ce vin, ou nommée parmi les convives : la note de l\'autre attend', () {
    expect(masquee(d(), invitations: [invitation()]), isTrue);
    expect(masquee(d(convives: ['Léa', 'CARO'])), isTrue);
  });

  test('la mienne, une dégustation sans moi, un autre vin, un autre millésime : rien à masquer', () {
    expect(masquee(d(qui: 'caro', convives: ['Caro'])), isFalse);
    expect(masquee(d()), isFalse);
    expect(masquee(d(convives: ['Carole'])), isFalse);
    expect(masquee(d(), invitations: [invitation(vin: 'Chablis')]), isFalse);
    expect(masquee(d(), invitations: [invitation(millesime: 2015)]), isFalse);
    expect(masquee(d(note: null, convives: ['Caro'])), isFalse);
  });

  test('une fois notée par moi, elle se montre ; ma ligne encore sans note ne suffit pas', () {
    expect(masquee(d(convives: ['Caro']), miennes: [d(qui: 'caro', note: 6)]), isFalse);
    expect(masquee(d(convives: ['Caro']), miennes: [d(qui: 'caro', note: null)]), isTrue);
    expect(masquee(d(convives: ['Caro']), miennes: [d(qui: 'caro', note: 6, quand: soir.subtract(const Duration(days: 20)))]), isTrue,
        reason: 'le même vin, bu un autre soir');
  });

  test('deux jours plus tard, on ne cache plus rien', () {
    expect(masquee(d(convives: ['Caro']), le: soir.add(const Duration(hours: 49))), isFalse);
  });

  testWidgets('au journal de la cave : ni la note, ni les mots', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    Future<void> ouvrir(List<TastingEntry> entrees) async {
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          currentUserProvider.overrideWithValue(const User(
              id: 'caro', appMetadata: {}, userMetadata: {'display_name': 'Caro'}, aud: 'authenticated', createdAt: '2026-09-01T00:00:00Z')),
          tastingLogProvider.overrideWith((ref) async => entrees),
          userNotificationsProvider.overrideWith((ref) async => const []),
          friendsListProvider.overrideWith((ref) async => const <Friend>[]),
        ],
        child: const MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: JournalScreen(),
        ),
      ));
      await t.pumpAndSettle();
      final toute = find.byKey(const ValueKey('journal-toute-la-cave'));
      await t.ensureVisible(toute);
      await t.tap(toute);
      await t.pumpAndSettle();
    }

    final recente = DateTime.now().subtract(const Duration(hours: 1));
    await ouvrir([d(qui: 'caro', vin: 'Muscat', quand: recente), d(convives: ['Caro'], quand: recente)]);
    expect(find.text('après la vôtre'), findsOneWidget);
    expect(find.text('"immense"'), findsOneWidget, reason: 'les mots de la sienne (Muscat) seulement');

    await ouvrir([d(qui: 'caro', vin: 'Muscat', quand: recente), d(qui: 'caro', note: 6, quand: recente), d(convives: ['Caro'], quand: recente)]);
    expect(find.text('après la vôtre'), findsNothing);
    expect(find.text('"immense"'), findsNWidgets(3));
  });
}
