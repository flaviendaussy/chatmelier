import 'dart:convert';

import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('une session anonyme ou absente n\'interroge jamais friendships, notifications ou demandes de cave', () async {
    final appels = <Uri>[];
    final client = SupabaseClient(
      'https://test.supabase.co',
      'cle-publique-de-test',
      httpClient: MockClient((req) async {
        appels.add(req.url);
        return http.Response('{"code":"42501","message":"permission denied"}', 403, request: req);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

    final repo = FriendsRepository(client);

    // Sans session
    expect(await repo.getFriends(), isEmpty);
    expect(await repo.getPendingIncomingRequests(), isEmpty);
    expect(await repo.getPendingOutgoingRequests(), isEmpty);
    expect(await repo.getIncomingCellarRequests(), isEmpty);
    expect(await repo.getUserNotifications(), isEmpty);
    expect(appels, isEmpty);

    // Avec une session anonyme (invité sur une table)
    await client.auth.setInitialSession(jsonEncode({
      'access_token': 'jeton-anon',
      'token_type': 'bearer',
      'user': {
        'id': '99999999-9999-4999-8999-999999999999',
        'aud': 'authenticated',
        'is_anonymous': true,
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-12-12T00:00:00Z',
      },
    }));

    expect(await repo.getFriends(), isEmpty);
    expect(await repo.getPendingIncomingRequests(), isEmpty);
    expect(await repo.getPendingOutgoingRequests(), isEmpty);
    expect(await repo.getIncomingCellarRequests(), isEmpty);
    expect(await repo.getUserNotifications(), isEmpty);
    expect(appels, isEmpty);
  });
}
