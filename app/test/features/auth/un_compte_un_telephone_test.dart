// Audit du 01/12 : sur un même téléphone, le compte suivant voyait la cave du précédent et
// synchronisait ses bouteilles dans la sienne. Et une suppression de compte effaçait les photos
// avant de savoir si le serveur acceptait.

import 'dart:convert';

import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/data/palais_distant.dart';
import 'package:chatmelier/features/cellar/data/cellar_repository.dart';
import 'package:chatmelier/features/cellar/data/favorite_wines_service.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/features/offline/data/sync_service.dart';
import 'package:chatmelier/features/offline/domain/offline_action.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/providers/oublier_le_compte.dart';
import 'package:chatmelier/shared/services/nettoyage_de_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _a = '11111111-1111-4111-8111-111111111111', _b = '22222222-2222-4222-8222-222222222222';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object> telephoneDe(String qui) => {
        'chatmelier_cached_cellars': '[{"id":"c-$qui","name":"Cave de $qui","owner_id":"$qui","created_at":"2026-01-01T00:00:00Z"}]',
        'chatmelier_cached_bottles_c-$qui': '[{"id":"b"}]',
        'chatmelier_cached_tastings': '[{"id":"t-$qui"}]',
        'chatmelier_offline_sync_queue': jsonEncode([
          OfflineAction(id: 'geste-$qui', type: OfflineActionType.addBottle, userId: qui, data: const {'wine_name': 'X'}).toJson()
        ]),
        'chatmelier_taste_profiles_v2': '[{"id":"palais-$qui"}]',
        'chatmelier_corrections_carte_v1': '{"v":{"oak":3.0}}',
        'chatmelier_custom_places_v1': '[{"name":"Chez $qui"}]',
        'chatmelier_recent_menus_v1': '[{"id":"carte-$qui"}]',
        'chatmelier_favorite_wine_ids': <String>['w-$qui'],
        'chatmelier_is_premium_mode': true,
        'chatmelier_age_legal_v1': true,
        'user_selected_locale': 'fr',
        'chatmelier_cepages_trouves_v1': '{}',
        'user_profile_name_$qui': 'Nom de $qui',
      };

  Future<SharedPreferences> telephone(Map<String, Object> v) async {
    SharedPreferences.setMockInitialValues(v);
    return SharedPreferences.getInstance();
  }

  group('le rangement', () {
    test('à la déconnexion, plus rien du compte ; le reste du téléphone ne bouge pas', () async {
      final p = await telephone(telephoneDe(_a));
      await NettoyageDeSession.auCompte(p, _a);
      await NettoyageDeSession.fermer(p, _a);
      for (final cle in [...NettoyageDeSession.clesDuCompte, 'chatmelier_cached_cellars', 'chatmelier_cached_bottles_c-$_a', 'chatmelier_cached_tastings']) {
        expect(p.containsKey(cle), isFalse, reason: cle);
      }
      expect(p.getBool('chatmelier_age_legal_v1'), isTrue, reason: 'l\'âge déclaré est celui du téléphone');
      expect(p.getString('user_selected_locale'), 'fr');
      expect(p.containsKey('chatmelier_cepages_trouves_v1'), isTrue, reason: 'ce qu\'on sait des vins n\'est à personne');
    });

    test('il revient : sa file et ses lieux l\'attendaient, sans la cave en copie', () async {
      final p = await telephone(telephoneDe(_a));
      await NettoyageDeSession.auCompte(p, _a);
      await NettoyageDeSession.fermer(p, _a);
      await NettoyageDeSession.auCompte(p, _a);
      expect(OfflineStorageService(p).getQueue().single.id, 'geste-$_a');
      expect(p.getString('chatmelier_custom_places_v1'), contains('Chez $_a'));
      expect(p.getStringList('chatmelier_favorite_wine_ids'), ['w-$_a']);
      expect(p.getBool('chatmelier_is_premium_mode'), isTrue);
      expect(p.containsKey('chatmelier_cached_cellars'), isFalse, reason: 'elle se relit au serveur');
    });

    test('un autre compte arrive sans déconnexion : il ne voit rien du premier, et chacun retrouve le sien', () async {
      final p = await telephone(telephoneDe(_a));
      await NettoyageDeSession.auCompte(p, _a);
      var signales = 0;
      final abo = NettoyageDeSession.nettoyages.listen((_) => signales++);
      expect(await NettoyageDeSession.auCompte(p, _b), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(signales, 1);
      expect(OfflineStorageService(p).getQueue(), isEmpty);
      expect(OfflineStorageService(p).getCachedCellars(), isEmpty);
      expect(p.containsKey('chatmelier_taste_profiles_v2'), isFalse);
      await p.setString('chatmelier_custom_places_v1', '[{"name":"Chez B"}]');
      await NettoyageDeSession.auCompte(p, _a);
      expect(p.getString('chatmelier_custom_places_v1'), contains('Chez $_a'));
      await abo.cancel();
    });

    test('le même compte au lancement suivant : rien ne bouge', () async {
      final p = await telephone(telephoneDe(_a));
      await NettoyageDeSession.auCompte(p, _a);
      expect(await NettoyageDeSession.auCompte(p, _a), isFalse);
      expect(p.containsKey('chatmelier_cached_cellars'), isTrue);
    });

    test('un téléphone d\'avant la 89, déjà connecté : rien n\'est perdu à la mise à jour', () async {
      final p = await telephone(telephoneDe(_a));
      expect(await NettoyageDeSession.auCompte(p, _a), isFalse);
      expect(OfflineStorageService(p).getQueue(), hasLength(1));
      expect(p.getString('chatmelier_taste_profiles_v2'), contains('palais-$_a'));
    });

    test('supprimer son compte ne laisse rien, coffre compris', () async {
      final p = await telephone(telephoneDe(_a));
      await NettoyageDeSession.auCompte(p, _a);
      await NettoyageDeSession.oublier(p, _a);
      expect(p.getKeys().where((k) => k.contains(_a)), isEmpty);
      await NettoyageDeSession.auCompte(p, _a);
      expect(p.containsKey('chatmelier_custom_places_v1'), isFalse);
    });

    test('les écrans oublient ce qu\'ils avaient lu', () async {
      final p = await telephone({'chatmelier_last_selected_cellar_id': 'c-$_a'});
      final c = ProviderContainer(overrides: [sharedPreferencesInstanceProvider.overrideWithValue(p)]);
      addTearDown(c.dispose);
      expect(c.read(currentCellarIdProvider), 'c-$_a');
      oublierLeCompte(c);
      expect(c.read(currentCellarIdProvider), isNull);
      expect(c.read(favoriteWineIdsProvider), isEmpty);
    });
  });

  group('la file', () {
    test('chaque geste porte son auteur', () async {
      final p = await telephone({});
      OfflineStorageService.compteConnecte = () => _a;
      addTearDown(() => OfflineStorageService.compteConnecte = () => null);
      final s = OfflineStorageService(p);
      await s.enqueueAction(OfflineAction(type: OfflineActionType.addBottle, data: const {}));
      expect(s.getQueue().single.userId, _a);
      expect(OfflineAction.fromJson(s.getQueue().single.toJson()).userId, _a);
    });

    test('le geste d\'un autre compte n\'entre jamais dans celui-ci, et n\'est pas perdu', () async {
      final p = await telephone({});
      final s = OfflineStorageService(p);
      final insertions = <String>[];
      final client = SupabaseClient('https://t.supabase.co', 'c',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async {
            if (req.method == 'POST') insertions.add(req.url.path);
            return http.Response('[]', 200, headers: {'content-type': 'application/json'}, request: req);
          }));
      await client.auth.setInitialSession(jsonEncode({
        'access_token': 'j', 'token_type': 'bearer',
        'user': {'id': _b, 'aud': 'authenticated', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-09-01T00:00:00Z'},
      }));
      await s.enqueueAction(OfflineAction(type: OfflineActionType.addBottle, userId: _a, cellarId: 'c', data: const {'wine_name': 'X', 'vintage': 2019, 'region': 'R'}));
      final r = await SyncService(supabase: client, offlineStorage: s, enrichir: false).processPendingActions();
      expect(insertions, isEmpty);
      expect(r.failed, 0);
      expect(s.getQueue().single.status, OfflineActionStatus.pending);
    });
  });

  group('supprimer son compte', () {
    final gestes = <String>[];
    var refusDuServeur = false;

    Future<_Depot> depot({bool apple = true, Object? panneApple, int statutRevocation = 200}) async {
      gestes.clear();
      final client = SupabaseClient('https://t.supabase.co', 'c',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async {
            http.Response r(Object? c, [int s = 200]) => http.Response(jsonEncode(c), s, headers: {'content-type': 'application/json'}, request: req);
            final p = req.url.path;
            if (p.endsWith('/revoquer-apple')) {
              gestes.add('apple');
              return r({'ok': statutRevocation == 200}, statutRevocation);
            }
            if (p.endsWith('/rpc/delete_user_account')) {
              if (refusDuServeur) return r({'code': 'P0001', 'message': 'non'}, 400);
              gestes.add('compte');
              return r(null);
            }
            if (p.contains('/storage/v1/object/list/')) {
              gestes.add('liste ${p.split('/').last}');
              return r([]);
            }
            return r({});
          }));
      await client.auth.setInitialSession(jsonEncode({
        'access_token': 'j', 'token_type': 'bearer',
        'user': {
          'id': _a, 'aud': 'authenticated', 'app_metadata': {'providers': [apple ? 'apple' : 'email']}, 'user_metadata': {},
          'created_at': '2026-09-01T00:00:00Z',
        },
      }));
      return _Depot(client, panneApple);
    }

    setUp(() {
      refusDuServeur = false;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('Apple, puis le serveur, puis les fichiers (avatars compris), puis le téléphone', () async {
      final p = await telephone(telephoneDe(_a));
      final d = await depot();
      await d.deleteAccount();
      expect(gestes.take(2), ['apple', 'compte']);
      expect(gestes.skip(2), containsAll(['liste labels', 'liste avatars', 'liste feedback']));
      expect(p.containsKey('chatmelier_cached_cellars'), isFalse);
      expect(p.getKeys().where((k) => k.contains(_a)), isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });

    test('la fenêtre d\'Apple refermée : rien n\'est supprimé', () async {
      final p = await telephone(telephoneDe(_a));
      final d = await depot(panneApple: const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.canceled, message: ''));
      await expectLater(d.deleteAccount(), throwsA(isA<SuppressionAbandonnee>()));
      expect(gestes, isEmpty);
      expect(p.containsKey('chatmelier_cached_cellars'), isTrue);
      debugDefaultTargetPlatformOverride = null;
    });

    test('la révocation échoue : on peut réessayer, ou supprimer quand même', () async {
      await telephone({});
      final d = await depot(statutRevocation: 503);
      await expectLater(d.deleteAccount(), throwsA(isA<RevocationAppleImpossible>()));
      expect(gestes, ['apple']);
      await d.deleteAccount(sansRevocationApple: true);
      expect(gestes.contains('compte'), isTrue);
      debugDefaultTargetPlatformOverride = null;
    });

    test('le serveur refuse : les photos et le téléphone sont intacts', () async {
      final p = await telephone(telephoneDe(_a));
      refusDuServeur = true;
      final d = await depot(apple: false);
      await expectLater(d.deleteAccount(), throwsA(isA<PostgrestException>()));
      expect(gestes, isEmpty);
      expect(p.containsKey('chatmelier_cached_cellars'), isTrue);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  test('un compte sans Apple n\'a rien à révoquer', () async {
    await telephone({});
    final client = SupabaseClient('https://t.supabase.co', 'c', authOptions: const AuthClientOptions(autoRefreshToken: false));
    await expectLater(AuthRepository(client).deleteAccount(), throwsA(isA<StateError>()));
  });

  test('le palais parti au serveur quitte le téléphone à la déconnexion', () async {
    final p = await telephone(telephoneDe(_a));
    await PalaisDistant.oublierIci(p);
    expect(p.containsKey('chatmelier_taste_profiles_v2'), isFalse);
    expect(p.containsKey('chatmelier_corrections_carte_v1'), isFalse);
  });

  test('la cave d\'un autre compte n\'est plus rendue sans session', () async {
    final p = await telephone(telephoneDe(_a));
    await NettoyageDeSession.auCompte(p, _a);
    await NettoyageDeSession.fermer(p, _a);
    final client = SupabaseClient('https://t.supabase.co', 'c', authOptions: const AuthClientOptions(autoRefreshToken: false));
    expect(await CellarRepository(client, OfflineStorageService(p)).getUserCellarsWithRole(), isEmpty);
  });
}

class _Depot extends AuthRepository {
  _Depot(super.client, this.panne);
  final Object? panne;

  @override
  Future<({String code, String? jeton})> confirmerAvecApple() async {
    if (panne != null) throw panne!;
    return (code: 'code-a-usage-unique', jeton: 'identite');
  }
}
