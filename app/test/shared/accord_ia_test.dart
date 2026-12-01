import 'dart:async';

import 'package:chatmelier/config/navigator_keys.dart';
import 'package:chatmelier/features/menu_scan/data/menu_scan_service.dart';
import 'package:chatmelier/features/menu_scan/data/wine_knowledge_cache_service.dart';
import 'package:chatmelier/shared/services/accord_ia.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/utils/message_derreur.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App Store, règle 5.1.2(i) : rien ne part à une IA tierce sans un accord explicite, donné dans
/// l'app après avoir dit ce qui part et à qui.
void main() {
  var envois = 0;
  String? compte = 'axel';

  FonctionsIa ia() => FonctionsIa.pourEssai((f, c) async {
        envois++;
        return {'reply': 'bonjour'};
      });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Langue.code = 'fr';
    envois = 0;
    compte = 'axel';
    AccordIa.compteCourant = () => compte;
  });

  Future<void> monter(WidgetTester t, {Widget? corps}) =>
      t.pumpWidget(MaterialApp(navigatorKey: rootNavigatorKey, home: Scaffold(body: corps ?? const SizedBox())));

  /// Sur iPhone ; la plateforme est remise avant la fin de l'essai, comme le harnais l'exige.
  void surIphone(String nom, Future<void> Function(WidgetTester t) essai) => testWidgets(nom, (t) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          await essai(t);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

  testWidgets('ailleurs que sur iPhone, rien n\'est demandé et tout part', (t) async {
    await monter(t);
    final r = await ia().appeler('chat', {});
    await t.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(r.ok, isTrue);
    expect(envois, 1);
  });

  surIphone('la question vient avant le premier envoi, dit ce qui part et à qui', (t) async {
    await monter(t);
    final appel = ia().appeler('chat', {});
    await t.pumpAndSettle();

    expect(envois, 0, reason: 'rien ne part tant que la personne n\'a pas répondu');
    expect(find.textContaining('Google'), findsWidgets);
    expect(find.textContaining('Gemini'), findsOneWidget);
    expect(find.textContaining('photos d\'étiquettes'), findsOneWidget);
    expect(find.textContaining('vos questions, et ce que vous tapez'), findsOneWidget);
    expect(find.textContaining('votre palais'), findsOneWidget);
    expect(find.textContaining('goûts de vos amis'), findsOneWidget);
    expect(find.text('Politique de confidentialité'), findsOneWidget);

    await t.tap(find.text('J\'accepte'));
    await t.pumpAndSettle();
    expect((await appel).ok, isTrue);
    expect(envois, 1);

    // Donné une fois : plus de question.
    expect((await ia().appeler('taches-ia', {})).ok, isTrue);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(envois, 2);
  });

  surIphone('« Pas maintenant » : rien ne part, l\'app le dit, et la question reviendra', (t) async {
    await monter(t);
    final appel = ia().appeler('chat', {});
    await t.pumpAndSettle();
    await t.tap(find.text('Pas maintenant'));
    await t.pumpAndSettle();

    final r = await appel;
    expect(r.ok, isFalse);
    expect(r.sansAccord, isTrue);
    expect(r.aDire, AccordIa.refus);
    expect(envois, 0);

    final encore = ia().appeler('chat', {});
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('J\'accepte'));
    await t.pumpAndSettle();
    expect((await encore).ok, isTrue);
  });

  surIphone('toucher à côté ne vaut ni oui ni non', (t) async {
    await monter(t);
    unawaited(ia().appeler('chat', {}));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(envois, 0);
    await t.tap(find.text('Pas maintenant'));
    await t.pumpAndSettle();
  });

  surIphone('une question qui disparaît de l\'écran ne bloque pas les appels suivants', (t) async {
    await monter(t);
    final appel = ia().appeler('chat', {});
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect((await appel).sansAccord, isTrue);

    await monter(t);
    final encore = ia().appeler('chat', {});
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'la question se repose au geste suivant');
    await t.tap(find.text('J\'accepte'));
    await t.pumpAndSettle();
    expect((await encore).ok, isTrue);
  });

  surIphone('un travail que personne n\'attend ne pose pas la question et ne part pas', (t) async {
    await monter(t);
    final r = await ia().appeler('taches-ia', {'tache': 'traduire_fiche'}, enFond: true);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(r.sansAccord, isTrue);
    expect(envois, 0);
  });

  surIphone('les pages d\'une carte partent ensemble : une seule question', (t) async {
    await monter(t);
    final appels = [for (var i = 0; i < 4; i++) ia().appeler('scan-menu', {'page': i})];
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('J\'accepte'));
    await t.pumpAndSettle();
    expect((await Future.wait(appels)).every((r) => r.ok), isTrue);
    expect(envois, 4);
  });

  surIphone('l\'accord est à un compte : un autre, sur le même téléphone, donne le sien', (t) async {
    await monter(t);
    unawaited(ia().appeler('chat', {}));
    await t.pumpAndSettle();
    await t.tap(find.text('J\'accepte'));
    await t.pumpAndSettle();
    expect(await AccordIa.donne(), isTrue);

    compte = 'caro';
    expect(await AccordIa.donne(), isFalse);
    compte = 'axel';
    expect(await AccordIa.donne(), isTrue);
  });

  surIphone('le réglage du profil le donne et le retire', (t) async {
    await monter(t, corps: const ReglageDeLAccordIa());
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);

    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    await t.tap(find.text('J\'accepte'));
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);

    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
    final r = await ia().appeler('taches-ia', {}, enFond: true);
    expect(r.sansAccord, isTrue);
  });

  for (final langue in Langue.supportees) {
    surIphone('tient sur le plus petit iPhone, en gros caractères ($langue)', (t) async {
      t.view.physicalSize = const Size(640, 1136);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      Langue.code = langue;
      await t.pumpWidget(MaterialApp(
        navigatorKey: rootNavigatorKey,
        theme: ThemeData.dark(),
        builder: (c, enfant) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.6)), child: enfant!),
        home: const Scaffold(body: SizedBox()),
      ));
      unawaited(ia().appeler('chat', {}));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      // Les deux réponses se touchent sans avoir à deviner qu'il faut faire défiler.
      final oui = find.byType(FilledButton);
      expect(oui.hitTestable(), findsOneWidget);
      expect(find.widgetWithText(TextButton, tr('Pas maintenant', 'Not now')).hitTestable(), findsOneWidget);
      if (langue != 'fr') expect(find.textContaining('intelligence artificielle'), findsNothing, reason: langue);
      await t.tap(oui);
      await t.pumpAndSettle();
      expect(envois, 1);
    });
  }

  testWidgets('le réglage n\'existe pas où l\'accord n\'est pas demandé', (t) async {
    await monter(t, corps: const ReglageDeLAccordIa());
    await t.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNothing);
  });

  surIphone('une carte sans accord : refusée avant tout, avec la phrase qui le dit', (t) async {
    await monter(t);
    Object? erreur;
    unawaited(MenuScanService(WineKnowledgeCacheService()).analyzeMenuPages(imagePaths: const ['absente.jpg']).then((_) {}, onError: (Object e) => erreur = e));
    await t.pumpAndSettle();
    await t.tap(find.text('Pas maintenant'));
    await t.pumpAndSettle();
    expect(erreur, isA<ErreurDite>().having((e) => e.phrase, 'phrase', AccordIa.refus));
  });
}
