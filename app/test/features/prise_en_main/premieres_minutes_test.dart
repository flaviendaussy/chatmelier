// Les cinq premières minutes (Flavien, 02/12 au soir) : âge → connexion → prénom → question d'usage → palais de
// départ → écran d'arrivée adapté, une fenêtre après l'autre ; le guide ensuite, jamais par-dessus le palais ;
// et la proposition du palais n'est marquée faite que si la personne l'a vue.

import 'package:chatmelier/config/navigator_keys.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/presentation/palais_de_depart_sheet.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/features/prise_en_main/domain/usage_de_l_app.dart';
import 'package:chatmelier/features/prise_en_main/presentation/le_saviez_vous.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Palais extends Fake implements TasteProfileService {
  _Palais(this.palais, {this.horsLigne = false});
  final TasteProfile palais;
  final bool horsLigne;

  @override
  Future<TasteProfile> getPrimaryProfile() async {
    if (horsLigne) throw Exception('SocketException');
    return palais;
  }
}

class _Cave extends StateNotifier<String?> implements CurrentCellarNotifier {
  _Cave(super.state);

  @override
  void selectCellar(String? cellarId) => state = cellarId;
}

User _compte() =>
    const User(id: 'u-lea', appMetadata: {}, userMetadata: {'display_name': 'Léa'}, aud: 'authenticated', createdAt: '2026-12-03T08:00:00Z');

const _vierge = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true);
const _vecu = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true, questionnairesCompleted: 4);

void main() {
  setUp(() {
    PriseEnMainAuDemarrage.actifDansLesEssais = true;
    PriseEnMainAuDemarrage.oublierCeLancement();
  });
  tearDown(() => PriseEnMainAuDemarrage.actifDansLesEssais = false);

  Future<(GoRouter, SharedPreferences)> monter(
    WidgetTester t, {
    TasteProfile palais = _vierge,
    bool horsLigne = false,
    List<Bottle> cave = const [],
    Map<String, Object> prefsDeDepart = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefsDeDepart);
    final prefs = await SharedPreferences.getInstance();
    await t.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final routeur = GoRouter(
      navigatorKey: rootNavigatorKey,
      routes: [
        ShellRoute(
          builder: (_, __, enfant) => PriseEnMainAuDemarrage(child: enfant),
          routes: [
            GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('La cave'))),
            GoRoute(path: '/ce-soir', builder: (_, __) => const Scaffold(body: Text('Ce soir'))),
          ],
        ),
      ],
    );
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesInstanceProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWithValue(_compte()),
        tasteProfileServiceProvider.overrideWithValue(_Palais(palais, horsLigne: horsLigne)),
        currentCellarIdProvider.overrideWith((ref) => _Cave('cave')),
        bottlesProvider.overrideWith((ref, id) async => cave),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: routeur,
      ),
    ));
    await t.pumpAndSettle();
    return (routeur, prefs);
  }

  String ou(GoRouter r) => r.routerDelegate.currentConfiguration.uri.path;

  /// Le coordinateur laisse 400 ms à une feuille pour descendre avant d'ouvrir la suivante.
  Future<void> laisser(WidgetTester t) async {
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
  }

  /// Les autres jours, l'astuce attend 2 s : on la laisse passer (coupée).
  Future<void> finir(WidgetTester t) async {
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
  }

  const sansGuideNiAstuce = <String, Object>{'prise_en_main_guide_vu_v1': true, 'prise_en_main_astuces_actives_v1': false};
  final question = find.text('Qu\'est-ce qui vous amène ?');
  final palaisDeDepart = find.text('Dessinez votre palais de départ');
  final guide = find.text('Bienvenue dans Chatmelier');

  testWidgets('un compte neuf : la question, puis le palais, puis le guide — jamais deux à la fois', (t) async {
    final (routeur, prefs) = await monter(t);
    expect(question, findsOneWidget);
    expect(palaisDeDepart, findsNothing);
    expect(guide, findsNothing);
    expect(prefs.getBool(PalaisDeDepartSheet.cleDejaPropose), isNull, reason: 'rien n\'est brûlé avant d\'être vu');

    await t.tap(find.byKey(const ValueKey('usage-dehors')));
    await laisser(t);
    expect(UsageDeLApp.lire(prefs), UsageDeLApp.dehors);
    expect(question, findsNothing);
    expect(palaisDeDepart, findsOneWidget);
    expect(guide, findsNothing);
    expect(prefs.getBool(PalaisDeDepartSheet.cleDejaPropose), isTrue);

    await t.ensureVisible(find.text('Plus tard'));
    await t.pumpAndSettle();
    await t.tap(find.text('Plus tard'));
    await laisser(t);
    expect(palaisDeDepart, findsNothing);
    expect(guide, findsOneWidget);
    expect(ou(routeur), '/ce-soir', reason: 'qui vient surtout au restaurant arrive sur « Ce soir »');
  });

  testWidgets('« J\'ai une cave », cave vide : on arrive sur la cave, qui attend sa première bouteille', (t) async {
    final (routeur, _) = await monter(t);
    await t.tap(find.byKey(const ValueKey('usage-cave')));
    await laisser(t);
    await t.ensureVisible(find.text('Plus tard'));
    await t.pumpAndSettle();
    await t.tap(find.text('Plus tard'));
    await laisser(t);
    expect(ou(routeur), '/');
  });

  testWidgets('« Les deux », cave vide : « Ce soir », comme avant', (t) async {
    final (routeur, _) = await monter(t);
    await t.tap(find.byKey(const ValueKey('usage-les_deux')));
    await laisser(t);
    await t.ensureVisible(find.text('Plus tard'));
    await t.pumpAndSettle();
    await t.tap(find.text('Plus tard'));
    await laisser(t);
    expect(ou(routeur), '/ce-soir');
  });

  testWidgets('un palais qui a vécu : ni question ni palais, et la proposition est close', (t) async {
    final (_, prefs) = await monter(t, palais: _vecu, prefsDeDepart: sansGuideNiAstuce);
    expect(question, findsNothing);
    expect(palaisDeDepart, findsNothing);
    expect(prefs.getBool(PalaisDeDepartSheet.cleDejaPropose), isTrue);
    expect(UsageDeLApp.lire(prefs), isNull);
    await finir(t);
  });

  testWidgets('hors ligne : rien ne s\'ouvre, rien n\'est marqué — on demandera un autre jour', (t) async {
    final (_, prefs) = await monter(t, horsLigne: true, prefsDeDepart: sansGuideNiAstuce);
    expect(question, findsNothing);
    expect(palaisDeDepart, findsNothing);
    expect(prefs.getBool(PalaisDeDepartSheet.cleDejaPropose), isNull);
    expect(UsageDeLApp.lire(prefs), isNull);
    await finir(t);
  });

  testWidgets('refermer la question sans répondre vaut « Les deux » : elle ne revient pas', (t) async {
    final (_, prefs) = await monter(t);
    await t.tapAt(const Offset(200, 40));
    await laisser(t);
    expect(UsageDeLApp.lire(prefs), UsageDeLApp.lesDeux);
    expect(palaisDeDepart, findsOneWidget);
  });

  testWidgets('03/12 : qui avait déjà l\'app (guide vu) n\'a pas la question d\'usage, seulement le palais s\'il est vierge', (t) async {
    final (_, prefs) = await monter(t, prefsDeDepart: const {'prise_en_main_guide_vu_v1': true, 'prise_en_main_astuces_actives_v1': false});
    expect(question, findsNothing);
    expect(palaisDeDepart, findsOneWidget);
    expect(UsageDeLApp.lire(prefs), isNull);
    await t.ensureVisible(find.text('Plus tard'));
    await t.pumpAndSettle();
    await t.tap(find.text('Plus tard'));
    await laisser(t);
    await finir(t);
  });

  testWidgets('03/12 : le palais déjà proposé (un habitué), ni question ni palais', (t) async {
    await monter(t, prefsDeDepart: const {'chatmelier_palais_de_depart_propose': true, ...sansGuideNiAstuce});
    expect(question, findsNothing);
    expect(palaisDeDepart, findsNothing);
    await finir(t);
  });
}
