// « Confirm email » sera activé chez Supabase après la 89 : l'inscription par mot de passe ne rend
// alors plus de session. L'écran disait « Bienvenue » et renvoyait à la connexion, sans un mot.

import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/presentation/register_screen.dart';
import 'package:chatmelier/features/auth/presentation/saisie_du_code.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Depot extends AuthRepository {
  _Depot(this.reponse)
      : super(SupabaseClient('https://t.supabase.co', 'c', authOptions: const AuthClientOptions(autoRefreshToken: false)));

  final AuthResponse reponse;
  var renvois = 0;

  @override
  Future<AuthResponse> signUp(String email, String password, String displayName, {String? username}) async => reponse;

  @override
  Future<void> renvoyerLaConfirmation(String email) async => renvois++;
}

User _compte({List<UserIdentity>? identites}) => User(
    id: 'u', appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '2026-12-01T00:00:00Z', identities: identites);

void main() {
  Future<_Depot> sInscrire(WidgetTester t, AuthResponse reponse) async {
    await t.binding.setSurfaceSize(const Size(480, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final depot = _Depot(reponse);
    final routeur = GoRouter(initialLocation: '/register', routes: [
      GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      GoRoute(path: '/login', builder: (_, __) => const Scaffold(body: Text('Connexion'))),
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Accueil'))),
    ]);
    await t.pumpWidget(ProviderScope(
      overrides: [authRepositoryProvider.overrideWithValue(depot)],
      child: MaterialApp.router(routerConfig: routeur),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Je préfère un mot de passe'));
    await t.pumpAndSettle();
    final champs = find.byType(TextField);
    await t.enterText(champs.at(0), 'axel@exemple.fr');
    await t.enterText(champs.at(1), 'Axel');
    await t.enterText(champs.at(2), 'un-mot-de-passe');
    await t.tap(find.byType(FilledButton).first);
    await t.pumpAndSettle();
    return depot;
  }

  testWidgets('sans session : on dit de confirmer l\'adresse, avec le code et le renvoi', (t) async {
    final depot = await sInscrire(
        t, AuthResponse(user: _compte(identites: [
          const UserIdentity(id: '1', userId: 'u', identityData: {}, identityId: '1', provider: 'email', createdAt: null, lastSignInAt: null),
        ])));
    expect(find.text('Confirmez votre adresse'), findsOneWidget);
    expect(find.textContaining('axel@exemple.fr'), findsOneWidget);
    expect(find.byType(SaisieDuCode), findsOneWidget);
    expect(find.text('Connexion'), findsNothing);
    await t.tap(find.text('Renvoyer l\'e-mail'));
    await t.pumpAndSettle();
    expect(depot.renvois, 1);
    expect(find.textContaining('E-mail renvoyé'), findsOneWidget);
  });

  testWidgets('une adresse déjà inscrite (compte sans identité) propose de se connecter', (t) async {
    await sInscrire(t, AuthResponse(user: _compte(identites: const [])));
    expect(find.text('Compte déjà existant'), findsOneWidget);
    expect(find.text('Confirmez votre adresse'), findsNothing);
  });
}
