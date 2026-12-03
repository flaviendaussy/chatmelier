// « Je ne veux pas de comptes sans nom » (Flavien, 01/12). Axel s'était inscrit par e-mail, avait
// fermé l'écran du pseudo, et son compte n'avait ni nom ni profil.

import 'package:chatmelier/features/auth/data/auth_repository.dart';
import 'package:chatmelier/features/auth/presentation/porte_du_nom.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Depot extends AuthRepository {
  _Depot(super.client, {this.auServeur, this.panne = false, this.horsLigne = false});

  String? auServeur;
  bool panne;
  final bool horsLigne;
  var deconnexions = 0;

  @override
  Future<String?> nomAuServeur(String userId) async {
    if (horsLigne) throw Exception('SocketException');
    return auServeur;
  }

  @override
  Future<void> enregistrerLeNom(String nom) async {
    if (panne) throw const PostgrestException(message: 'refus', code: '42501');
    auServeur = nom;
  }

  @override
  Future<void> signOut() async => deconnexions++;
}

User _compte({Map<String, dynamic> meta = const {}, bool anonyme = false}) => User(
    id: 'u-axel', appMetadata: const {}, userMetadata: meta, aud: 'authenticated', createdAt: '2026-11-29T15:05:00Z', isAnonymous: anonyme);

void main() {
  Future<_Depot> monter(WidgetTester t, {User? compte, String? auServeur, bool panne = false, bool horsLigne = false}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final depot = _Depot(SupabaseClient('https://t.supabase.co', 'c', authOptions: const AuthClientOptions(autoRefreshToken: false)),
        auServeur: auServeur, panne: panne, horsLigne: horsLigne);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesInstanceProvider.overrideWithValue(prefs),
        authRepositoryProvider.overrideWithValue(depot),
        currentUserProvider.overrideWithValue(compte),
      ],
      child: MaterialApp(
        builder: (_, child) => PorteDuNom(child: child!),
        home: const Scaffold(body: Text('La cave')),
      ),
    ));
    await t.pumpAndSettle();
    return depot;
  }

  final porte = find.byKey(const Key('porte_du_nom'));
  Future<void> saisir(WidgetTester t, String nom) async {
    await t.enterText(find.byKey(const Key('porte_du_nom_champ')), nom);
    await t.tap(find.byKey(const Key('porte_du_nom_continuer')));
    await t.pumpAndSettle();
  }

  testWidgets('un compte sans profil (Axel) ne passe pas sans donner son nom', (t) async {
    final depot = await monter(t, compte: _compte());
    expect(porte, findsOneWidget);
    expect(find.text('La cave').hitTestable(), findsNothing);
    await saisir(t, 'Axel');
    expect(depot.auServeur, 'Axel');
    expect(porte, findsNothing);
    expect(find.text('La cave').hitTestable(), findsOneWidget);
  });

  testWidgets('le nom neutre du serveur ne suffit pas', (t) async {
    await monter(t, compte: _compte(), auServeur: 'Amateur de Vin');
    expect(porte, findsOneWidget);
  });

  testWidgets('ni vide, ni une lettre, ni des chiffres, ni une adresse, ni le nom neutre', (t) async {
    final depot = await monter(t, compte: _compte());
    for (final n in ['', 'A', '42', 'axel@exemple.fr', 'Amateur de vin']) {
      await saisir(t, n);
      expect(porte, findsOneWidget, reason: '« $n » ne doit pas passer');
    }
    expect(depot.auServeur, isNull);
  });

  testWidgets('une panne se dit, et on reste', (t) async {
    final depot = await monter(t, compte: _compte(), panne: true);
    await saisir(t, 'Axel');
    expect(find.textContaining('n\'a pas pu être enregistré'), findsOneWidget);
    expect(porte, findsOneWidget);
    depot.panne = false;
    await saisir(t, 'Axel');
    expect(porte, findsNothing);
  });

  testWidgets('le prénom donné par Google est proposé, pas le nom entier', (t) async {
    await monter(t, compte: _compte(meta: {'name': 'Axel Dupont'}));
    expect(t.widget<TextField>(find.byKey(const Key('porte_du_nom_champ'))).controller!.text, 'Axel');
  });

  testWidgets('ce n\'est pas mon compte : on peut sortir', (t) async {
    final depot = await monter(t, compte: _compte());
    await t.tap(find.text('Ce n\'est pas mon compte'));
    await t.pumpAndSettle();
    expect(depot.deconnexions, 1);
  });

  testWidgets('personne d\'autre n\'est retenu', (t) async {
    await monter(t, compte: _compte(meta: {'display_name': 'Caro'}));
    expect(porte, findsNothing, reason: 'un nom dans le compte');
    await monter(t, compte: _compte(), auServeur: 'Lety');
    expect(porte, findsNothing, reason: 'un nom au serveur');
    await monter(t, compte: _compte(anonyme: true));
    expect(porte, findsNothing, reason: 'un invité du QR');
    await monter(t, compte: null);
    expect(porte, findsNothing, reason: 'personne de connecté');
    await monter(t, compte: _compte(), horsLigne: true);
    expect(porte, findsNothing, reason: 'hors ligne : on ne sait pas, on ne retient pas');
  });

  testWidgets('l\'app ne se monte qu\'après le prénom : rien ne tourne derrière l\'écran du nom', (t) async {
    // Le 03/12 : montée derrière l'écran (Offstage), la cave proposait le palais de départ dans le vide et
    // marquait la proposition faite. Elle ne se monte plus qu'une fois le nom donné, et une seule fois.
    var montages = 0;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final depot = _Depot(SupabaseClient('https://t.supabase.co', 'c', authOptions: const AuthClientOptions(autoRefreshToken: false)));
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesInstanceProvider.overrideWithValue(prefs),
        authRepositoryProvider.overrideWithValue(depot),
        currentUserProvider.overrideWithValue(_compte()),
      ],
      child: MaterialApp(
        builder: (_, child) => PorteDuNom(child: child!),
        home: Scaffold(body: _Compteur(() => montages++)),
      ),
    ));
    expect(find.byKey(const Key('porte_du_nom_attente')), findsOneWidget, reason: 'le temps de la question au serveur');
    await t.pumpAndSettle();
    expect(porte, findsOneWidget);
    expect(montages, 0);
    await saisir(t, 'Axel');
    expect(porte, findsNothing);
    expect(montages, 1);
  });

  testWidgets('un nom déjà connu du téléphone : l\'app tout de suite, sans écran d\'attente', (t) async {
    SharedPreferences.setMockInitialValues({'user_profile_name_u-axel': 'Axel'});
    final prefs = await SharedPreferences.getInstance();
    final depot = _Depot(SupabaseClient('https://t.supabase.co', 'c', authOptions: const AuthClientOptions(autoRefreshToken: false)));
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesInstanceProvider.overrideWithValue(prefs),
        authRepositoryProvider.overrideWithValue(depot),
        currentUserProvider.overrideWithValue(_compte()),
      ],
      child: MaterialApp(
        builder: (_, child) => PorteDuNom(child: child!),
        home: const Scaffold(body: Text('La cave')),
      ),
    ));
    expect(find.text('La cave'), findsOneWidget);
    expect(find.byKey(const Key('porte_du_nom_attente')), findsNothing);
  });
}

class _Compteur extends StatefulWidget {
  final VoidCallback auMontage;
  const _Compteur(this.auMontage);
  @override
  State<_Compteur> createState() => _CompteurState();
}

class _CompteurState extends State<_Compteur> {
  @override
  void initState() {
    super.initState();
    widget.auMontage();
  }

  @override
  Widget build(BuildContext context) => const Text('La cave');
}
