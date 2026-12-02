// Lot 1.3 (audit, 01/12) : on pouvait bloquer quelqu'un, jamais revenir en arrière.

import 'dart:convert';

import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/presentation/personnes_bloquees_sheet.dart';
import 'package:chatmelier/features/prise_en_main/data/preferences_de_prise_en_main.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<String> appels;
  late bool migration084;
  var bloquees = <Map<String, Object?>>[];

  Future<FriendsRepository> depot() async {
    final c = SupabaseClient('https://test.supabase.co', 'cle', authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
      final chemin = r.url.path.replaceFirst('/rest/v1/', '');
      appels.add('${r.method} $chemin ${r.url.query}');
      http.Response j(Object? o, [int s = 200]) =>
          http.Response.bytes(utf8.encode(jsonEncode(o)), s, headers: {'content-type': 'application/json'}, request: r);
      if (chemin == 'rpc/mes_blocages') {
        return migration084 ? j(bloquees) : j({'code': 'PGRST202', 'message': 'Could not find the function'}, 404);
      }
      if (chemin == 'blocages' && r.method == 'GET') return j([{'bloque': 'bob', 'cree_le': '2026-11-30T10:00:00Z'}]);
      if (chemin == 'blocages') {
        bloquees = [];
        return http.Response('', 204, request: r);
      }
      return j([]);
    }));
    await c.auth.setInitialSession(jsonEncode({
      'access_token': 'jeton', 'token_type': 'bearer',
      'user': {'id': 'moi', 'aud': 'authenticated', 'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{}, 'created_at': '2026-01-01T00:00:00Z'},
    }));
    return FriendsRepository(c);
  }

  setUpAll(() async {
    Langue.definir(const Locale('fr'));
    await initializeDateFormatting('fr');
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appels = [];
    migration084 = true;
    bloquees = [{'personne': 'bob', 'nom': 'Bob', 'depuis': '2026-11-30T10:00:00Z'}];
  });

  test('la liste, par leur nom ; sans la migration, sans leur nom mais débloquables', () async {
    final d = await depot();
    expect((await d.personnesBloquees()).single.nom, 'Bob');
    migration084 = false;
    final sans = (await d.personnesBloquees()).single;
    expect((sans.id, sans.nom), ('bob', null));
  });

  testWidgets('on débloque, après confirmation, et la personne quitte la liste', (tester) async {
    final d = await tester.runAsync(depot);
    await tester.pumpWidget(ProviderScope(
      overrides: [friendsRepositoryProvider.overrideWithValue(d!)],
      child: const MaterialApp(home: Scaffold(body: PersonnesBloqueesSheet())),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Bob'), findsOneWidget);

    await tester.tap(find.text('Débloquer'));
    await tester.pumpAndSettle();
    expect(find.text('Débloquer Bob ?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Débloquer'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(appels.where((a) => a.startsWith('DELETE blocages')).single, contains('bloqueur=eq.moi&bloque=eq.bob'));
    expect(find.text('Vous n\'avez bloqué personne.'), findsOneWidget);
  });

  test('« Le saviez-vous ? » : une fois par semaine, et une horloge changée ne le coupe pas pour toujours', () async {
    expect(await PreferencesDePriseEnMain.astuceDue(), isTrue);
    await PreferencesDePriseEnMain.prochaineAstuce();
    final t = DateTime.now();
    expect(await PreferencesDePriseEnMain.astuceDue(), isFalse);
    expect(await PreferencesDePriseEnMain.astuceDue(maintenant: t.add(const Duration(days: 6, hours: 23))), isFalse);
    expect(await PreferencesDePriseEnMain.astuceDue(maintenant: t.add(const Duration(days: 7, minutes: 1))), isTrue);
    expect(await PreferencesDePriseEnMain.astuceDue(maintenant: t.subtract(const Duration(days: 40))), isTrue);
  });
}
