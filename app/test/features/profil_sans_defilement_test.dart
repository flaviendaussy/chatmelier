import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:chatmelier/features/auth/presentation/profile_screen.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/domain/user_profile.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/l10n/app_localizations.dart';

class MockAuthRepository implements AuthRepository {
  @override
  Stream<sb.AuthState> get authStateChanges => const Stream.empty();

  @override
  Future<UserProfile?> getProfile(String userId) async {
    return const UserProfile(
      id: 'test_user',
      displayName: 'Sommelier Testeur',
      username: 'sommelier_expert',
      phoneNumber: '+33612345678',
      defaultCurrency: 'EUR',
    );
  }

  @override
  Future<void> updateProfile({
    required String displayName,
    String? username,
    String? phoneNumber,
    String? email,
    String? avatarUrl,
    String? defaultCurrency,
    Map<String, dynamic>? tasteProfileData,
  }) async {}

  @override
  Future<bool> isUsernameAvailable(String username, {String? excludeUserId}) async => true;

  @override
  Future<void> deleteAccount({bool sansRevocationApple = false}) async {}

  @override
  Future<void> signOut() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ProfileScreen Zero-Scroll Structure & Tab Switching Tests', () {
    // 24/12 : trois vins notés d'un geste dessinent déjà les courbes ; le profil les disait encore « devinées ».
    for (final (notes, phrase) in [
      (0, 'Je ne connais pas encore votre palais'),
      (6, 'Dessinées par les vins que vous avez notés.'),
    ]) {
      testWidgets('sous les courbes, avec $notes vins notés : « $phrase »', (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({'chatmelier_last_selected_cellar_id': 'cellar_1'});
        final prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(ProviderScope(
          overrides: [
            sharedPreferencesInstanceProvider.overrideWithValue(prefs),
            offlineStorageServiceProvider.overrideWithValue(OfflineStorageService(prefs)),
            authRepositoryProvider.overrideWithValue(MockAuthRepository()),
            currentUserProvider.overrideWithValue(const sb.User(
                id: 'test_user',
                appMetadata: {},
                userMetadata: {'display_name': 'Sommelier Testeur'},
                aud: 'authenticated',
                createdAt: '2026-01-01')),
            userCellarsProvider.overrideWith((ref) async => [
                  {'cellar_id': 'cellar_1', 'cellars': {'name': 'Cave Principale'}, 'role': 'owner'}
                ]),
            unreadNotificationsCountProvider.overrideWith((ref) => 0),
            mesDegustationsProvider.overrideWith((ref) async => [
                  for (var i = 0; i < notes; i++)
                    TastingEntry.fromJson({
                      'id': 't$i',
                      'wine_id': 'w$i',
                      'rating': 8.5,
                      'rating_scale': 10,
                      'consumed_at': '2026-11-0${i + 1}T20:00:00Z',
                      'wines': {
                        'name': 'Morgon', 'wine_type': 'red', 'region': 'Beaujolais', 'country': 'France', 'appellation': 'Morgon',
                        'grapes': ['Gamay'], 'vintage': 2020 + i % 3,
                      },
                    }),
                ]),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('fr'),
            home: ProfileScreen(),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.textContaining(phrase, findRichText: true), findsOneWidget);
      });
    }

    testWidgets('ProfileScreen renders 4 tabs and allows instant zero-scroll access to settings',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'chatmelier_last_selected_cellar_id': 'cellar_1',
      });
      final prefs = await SharedPreferences.getInstance();
      final mockAuth = MockAuthRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesInstanceProvider.overrideWithValue(prefs),
            offlineStorageServiceProvider.overrideWithValue(OfflineStorageService(prefs)),
            authRepositoryProvider.overrideWithValue(mockAuth),
            currentUserProvider.overrideWithValue(
              const sb.User(
                id: 'test_user',
                appMetadata: {},
                userMetadata: {'display_name': 'Sommelier Testeur'},
                aud: 'authenticated',
                createdAt: '2026-01-01',
              ),
            ),
            userCellarsProvider.overrideWith((ref) async => [
                  {'cellar_id': 'cellar_1', 'cellars': {'name': 'Cave Principale'}, 'role': 'owner'}
                ]),
            unreadNotificationsCountProvider.overrideWith((ref) => 0),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('fr'),
            home: ProfileScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Header and 4 Tabs
      expect(find.text('Sommelier Testeur'), findsOneWidget);
      expect(find.text('@sommelier_expert'), findsOneWidget);
      expect(find.text('Palais'), findsOneWidget);
      expect(find.text('Réglages'), findsOneWidget);
      expect(find.text('Outils'), findsOneWidget);
      expect(find.text('Compte'), findsOneWidget);

      // Tab 0 montre les courbes de goût.
      expect(find.text('Courbes de goût'), findsOneWidget);

      // Switch to Tab 1: Réglages
      await tester.tap(find.text('Réglages'));
      await tester.pumpAndSettle();

      // Immediately visible without scrolling!
      expect(find.text('Langue de l\'application'), findsOneWidget);
      expect(find.text('Devise par défaut'), findsOneWidget);
      expect(find.text('Ambiance / Thème'), findsOneWidget);
      expect(find.textContaining('Notifications & Alertes'), findsOneWidget);

      // Switch to Tab 2: Outils
      await tester.tap(find.text('Outils'));
      await tester.pumpAndSettle();

      // Les amis ne sont plus un outil (03/12) : ils sont sous le palais et sur « Ce soir ».
      expect(find.textContaining('Mes Amis & Cartes des Goûts'), findsNothing);
      expect(find.textContaining('Équilibre de ma cave'), findsOneWidget);
      expect(find.textContaining('Exporter ma cave'), findsOneWidget);

      // Switch to Tab 3: Compte
      await tester.tap(find.text('Compte'));
      await tester.pumpAndSettle();

      expect(find.text('Nom d\'affichage'), findsOneWidget);
      // Plus de numéro de téléphone (03/12, RGPD).
      expect(find.text('Numéro de téléphone'), findsNothing);
      expect(find.text('Politique de Confidentialité'), findsOneWidget);
      expect(find.text('Conditions Générales d\'Utilisation'), findsOneWidget);
      expect(find.text('Se déconnecter'), findsOneWidget);
      expect(find.text('Supprimer mon compte'), findsOneWidget);
    });
  });
}
