import 'dart:io';

import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/domain/user_profile.dart';
import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/cellar_access_request.dart';
import 'package:chatmelier/features/notifications/presentation/notifications_inbox_sheet.dart';
import 'package:chatmelier/shared/utils/message_derreur.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Audit du 01/12 : les amitiés, les notifications et les accès aux caves ne s'écrivent plus que par
/// le serveur (083), et l'annuaire des comptes ne se parcourt plus.
class _Serveur extends Fake implements SupabaseClient {
  final appels = <String, Map<String, dynamic>>{};
  final absentes = <String>{};
  final reponses = <String, Object? Function()>{};

  @override
  GoTrueClient get auth => _Auth();

  @override
  PostgrestFilterBuilder<T> rpc<T>(String fn, {Map<String, dynamic>? params, dynamic get}) {
    appels[fn] = params ?? const {};
    return _Reponse<T>(() {
      if (absentes.contains(fn)) throw const PostgrestException(message: 'Could not find the function', code: 'PGRST202');
      return reponses[fn]?.call() as T;
    });
  }
}

class _Auth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => const User(id: 'moi', appMetadata: {}, userMetadata: {}, aud: '', createdAt: '');
}

class _Reponse<T> extends Fake implements PostgrestFilterBuilder<T> {
  final T Function() _calcul;
  _Reponse(this._calcul);

  @override
  Future<R> then<R>(dynamic Function(T) onValue, {Function? onError}) async => Future.sync(_calcul).then<R>((v) => onValue(v) as R, onError: onError);

  @override
  Future<T> timeout(Duration d, {dynamic onTimeout}) => Future.sync(_calcul);
}

class _Amis extends Fake implements FriendsRepository {
  final gestes = <String>[];

  @override
  Future<void> respondCellarAccess({
    required String requestId,
    required String cellarId,
    required String requesterId,
    required bool accept,
    required String role,
    String? cellarName,
  }) async =>
      gestes.add('répondre $cellarId $role');

  @override
  Future<void> grantCellarAccessDirectly({
    required String cellarId,
    required String friendUserId,
    required String role,
    String? cellarName,
  }) async =>
      gestes.add('accorder $cellarId $role');

  @override
  Future<void> classerLaDemande({required String requestId, required String requesterId, required bool acceptee}) async =>
      gestes.add('classer');
}

class _Caves extends Fake implements CellarRepository {
  @override
  Future<List<Map<String, dynamic>>> getUserCellarsWithRole() async => [
        for (final c in ['London', 'Paris'])
          {
            'cellar_id': c,
            'role': 'admin',
            'cellars': {'id': c, 'name': c},
          },
      ];
}

void main() {
  const cave = '11111111-1111-1111-1111-111111111111';
  const demande = '22222222-2222-2222-2222-222222222222';

  group('le serveur écrit', () {
    test('répondre à une demande : une seule fonction, avec le rôle choisi', () async {
      final s = _Serveur();
      await FriendsRepository(s).respondCellarAccess(requestId: demande, cellarId: cave, requesterId: 'caro', accept: true, role: 'viewer');
      expect(s.appels['repondre_acces_cave'],
          {'p_demandeur': 'caro', 'p_accepter': true, 'p_role': 'viewer', 'p_demande': demande, 'p_cave': cave});
    });

    test('une demande d\'avant la table n\'a pas d\'identifiant valable : il part nul', () async {
      final s = _Serveur();
      await FriendsRepository(s).respondCellarAccess(requestId: 'notif-1', cellarId: '', requesterId: 'caro', accept: false, role: 'none');
      expect(s.appels['repondre_acces_cave']!['p_demande'], isNull);
      expect(s.appels['repondre_acces_cave']!['p_cave'], isNull);
    });

    test('un refus se dit en clair', () async {
      final s = _Serveur()..reponses['accorder_acces_cave'] = () => throw const PostgrestException(message: 'pas_ami', code: 'P0001');
      await expectLater(FriendsRepository(s).grantCellarAccessDirectly(cellarId: cave, friendUserId: 'x', role: 'editor'),
          throwsA(isA<ErreurDite>()));
      s.reponses['request_friend_cellar_access'] = () => throw const PostgrestException(message: 'pas_ami', code: 'P0001');
      await expectLater(
          FriendsRepository(s).requestCellarAccess(ownerId: 'x', requestedRole: 'viewer'), throwsA(isA<ErreurDite>()));
    });

    test('demander un ami et accepter passent par leur fonction, sans repli', () async {
      final s = _Serveur();
      final amis = FriendsRepository(s);
      await amis.sendFriendRequest(const UserProfile(id: 'caro', displayName: 'Caro'));
      await amis.acceptFriendRequest('f1', 'caro');
      expect(s.appels.keys, containsAll(['demander_amitie', 'accepter_amitie']));
      s.absentes.addAll(['demander_amitie', 'accepter_amitie']);
      await expectLater(amis.sendFriendRequest(const UserProfile(id: 'caro', displayName: 'Caro')), throwsA(isA<PostgrestException>()));
    });
  });

  group('le pseudo', () {
    test('le serveur dit oui ou non', () async {
      final s = _Serveur()..reponses['pseudo_disponible'] = () => false;
      expect(await AuthRepository(s).isUsernameAvailable('@Caro'), isFalse);
      expect(s.appels['pseudo_disponible'], {'p_pseudo': 'caro'});
      s.reponses['pseudo_disponible'] = () => true;
      expect(await AuthRepository(s).isUsernameAvailable('caro'), isTrue);
      expect(await AuthRepository(s).isUsernameAvailable('ab'), isFalse, reason: 'trop court');
    });

    test('avant la 083, la recherche de membres dit s\'il est pris', () async {
      final s = _Serveur()..absentes.add('pseudo_disponible');
      s.reponses['chercher_des_membres'] = () => [
            {'id': 'x', 'display_name': 'Caro', 'avatar_url': 'meta://?u=caro'},
          ];
      expect(await AuthRepository(s).isUsernameAvailable('caro'), isFalse);
      expect(await AuthRepository(s).isUsernameAvailable('caroline'), isTrue, reason: 'une ressemblance n\'est pas le même pseudo');
    });

    test('sans réponse, on laisse passer : le serveur refuse un doublon à l\'écriture', () async {
      final s = _Serveur()..reponses['pseudo_disponible'] = () => throw const PostgrestException(message: 'coupé', code: '504');
      expect(await AuthRepository(s).isUsernameAvailable('caro'), isTrue);
    });
  });

  testWidgets('partager ses caves : la cave décochée ne s\'ouvre pas, le rôle choisi l\'emporte', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final amis = _Amis();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        friendsRepositoryProvider.overrideWithValue(amis),
        cellarRepositoryProvider.overrideWithValue(_Caves()),
        pendingIncomingRequestsProvider.overrideWith((ref) async => []),
        userNotificationsProvider.overrideWith((ref) async => []),
        incomingCellarRequestsProvider.overrideWith((ref) async => [
              CellarAccessRequest(
                id: demande,
                cellarId: 'London',
                cellarName: 'London',
                ownerId: 'moi',
                requesterId: 'caro',
                requesterName: 'Caro',
                requesterUsername: 'caro',
                requestedRole: 'editor',
                createdAt: DateTime(2026, 12, 1),
              ),
            ]),
      ],
      child: const MaterialApp(home: Scaffold(body: NotificationsInboxSheet())),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // London, demandée, est décochée ; Paris est cochée, en lecture.
    await tester.tap(find.byIcon(Icons.check).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).at(0));
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Lecteur (Lecture)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(amis.gestes, ['accorder Paris viewer', 'classer']);
  });

  test('plus une écriture directe dans les amitiés, les notifications ou les demandes d\'accès', () {
    final fautes = <String>[];
    final ecriture = RegExp(r"from\('(friendships|user_notifications|cellar_access_requests)'\)\s*\.(insert|upsert)");
    final accepter = RegExp(r"from\('friendships'\)\s*\.update");
    // Une lecture de profils sans identifiant, c'est l'annuaire.
    final annuaire = RegExp(r"from\('profiles'\)\s*\.select\([^)]*\)\s*(;|\.limit)");
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final code = f.readAsStringSync();
      for (final motif in [ecriture, accepter, annuaire]) {
        for (final m in motif.allMatches(code)) {
          fautes.add('${f.path} : ${m.group(0)}');
        }
      }
    }
    expect(fautes, isEmpty);
  });
}
