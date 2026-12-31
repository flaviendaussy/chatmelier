// Les notes de vins (Flavien, 31/12) : « je veux juste des notes sur 10, oublie complètement les emojis », au
// curseur, « comme dans le reste ». Le même partout, au demi-point, et rien de posé d'avance.
import 'dart:io';

import 'package:chatmelier/features/journal/domain/tasting_questionnaire_result.dart';
import 'package:chatmelier/features/menu_scan/domain/fin_de_soiree.dart';
import 'package:chatmelier/features/menu_scan/presentation/note_d_un_geste_sheet.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/shared/widgets/note_sur_dix.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/noter.dart';

void main() {
  setUp(() => Langue.code = 'fr');

  Future<List<double>> poser(WidgetTester tester, {double? depart}) async {
    final donnees = <double>[];
    double? note = depart;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, maj) => NoteSurDix(
            note: note,
            onNote: (n) => maj(() {
              note = n;
              donnees.add(n);
            }),
          ),
        ),
      ),
    ));
    return donnees;
  }

  testWidgets('rien de posé d\'avance ; le doigt se pose, et la note se lit au demi-point', (tester) async {
    final donnees = await poser(tester);
    expect(find.text('— / 10'), findsOneWidget);
    expect(find.text('Touchez le curseur pour noter'), findsOneWidget);

    await noterAuCurseur(tester, 8);
    expect(find.text('8 / 10'), findsOneWidget);
    expect(find.text('Touchez le curseur pour noter'), findsNothing);
    await noterAuCurseur(tester, 8.5);
    expect(find.text('8,5 / 10'), findsOneWidget);
    expect(donnees, [8, 8.5]);
  });

  testWidgets('le curseur qui attend au milieu : le toucher sans le bouger donne bien cette note', (tester) async {
    // À la sortie de cave, donner exactement la note de départ demandait de s'en éloigner puis d'y revenir.
    final donnees = await poser(tester);
    await tester.tap(curseurDeNote);
    await tester.pump();
    expect(donnees, [5.5]);
    expect(find.text('5,5 / 10'), findsOneWidget);
  });

  testWidgets('en glissant d\'un bout à l\'autre : de 1 à 10, sans en sortir', (tester) async {
    final donnees = await poser(tester, depart: 8);
    final r = tester.getRect(curseurDeNote);
    await tester.timedDragFrom(Offset(r.left + 30, r.center.dy), Offset(r.width * 1.5, 0), const Duration(milliseconds: 500));
    await tester.pump();
    expect(donnees.first, 1);
    expect(donnees.last, 10);
    expect(donnees.every((n) => n * 2 == (n * 2).roundToDouble()), isTrue, reason: 'toujours au demi-point : $donnees');
  });

  testWidgets('au lecteur d\'écran : « 7,5 sur 10 », et « Non noté » tant que rien n\'est donné', (tester) async {
    final semantique = tester.ensureSemantics();
    SemanticsNode lu() => find.semantics.byFlag(SemanticsFlag.isSlider).evaluate().single;
    await poser(tester, depart: 7.5);
    expect((lu().value, lu().increasedValue, lu().decreasedValue), ('7,5 sur 10', '8 sur 10', '7 sur 10'));
    await tester.pumpWidget(const SizedBox());
    await poser(tester);
    expect(lu().value, 'Non noté');
    semantique.dispose();
  });

  testWidgets('la feuille de la table ne bouge pas sous le doigt', (tester) async {
    // « Vous en reprendriez ? » n'arrivait qu'avec la note : la feuille grandissait, le curseur remontait de 90 points.
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        home: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            child: NoteDUnGesteSheet(vin: VinChoisi(cle: 'b', nom: 'Barolo', millesime: 2019, couleur: 'red'), restaurant: 'Chez Zoé'),
          ),
        ),
      ),
    ));
    await tester.pump();
    final avant = tester.getRect(curseurDeNote);
    ElevatedButton enregistrer() => tester.widget(find.byWidgetPredicate((w) => w is ElevatedButton));
    expect(enregistrer().onPressed, isNull);
    await noterAuCurseur(tester, 6.5);
    expect(find.text('6,5 / 10'), findsOneWidget);
    expect(tester.getRect(curseurDeNote), avant);
    expect(enregistrer().onPressed, isNotNull);
  });

  test('une version d\'avant relit encore un visage, déduit de la note', () {
    TastingQuestionnaireResult r(double note) => TastingQuestionnaireResult.fromJson({'note': note, 'emoji_impression': 0});
    expect([2.5, 4.5, 6.5, 8.0, 9.5].map((n) => r(n).toJson()['emoji_impression']), [0, 1, 2, 3, 4]);
    expect(r(9.5).noteOutOf10, 9.5, reason: 'le visage reçu ne change rien à la note');
  });

  test('ni visage ni pouce autour d\'un vin : dans l\'app, ses textes et la page des invités', () {
    // Les visages et les gestes de la main. Restent le singe de la dégustation à l'aveugle et le « chut » d'un nez
    // discret : ils ne notent rien.
    final motif = RegExp('[\u{1F600}-\u{1F647}\u{1F910}-\u{1F923}\u{1F925}-\u{1F92F}\u{1F970}-\u{1F97A}\u{1F44C}-\u{1F44F}\u{1F91D}]', unicode: true);
    final trouves = <String>[];
    for (final racine in ['lib', 'web/table']) {
      for (final f in Directory(racine).listSync(recursive: true).whereType<File>()) {
        if (!RegExp(r'\.(dart|arb|js|css|html)$').hasMatch(f.path)) continue;
        for (final (i, ligne) in f.readAsLinesSync().indexed) {
          if (motif.hasMatch(ligne) && !ligne.contains('🤫')) trouves.add('${f.path}:${i + 1} ${ligne.trim()}');
        }
      }
    }
    expect(trouves, isEmpty);
  });

  test('la page des invités dit les notes comme l\'app', () {
    final js = File('web/table/table.js').readAsStringSync();
    for (final cle in ['prefere', 'prefereDegustation', 'daccord', 'divise']) {
      expect(RegExp('^    $cle: .*\\{vin\\} \\(\\{notes\\}\\)', multiLine: true).allMatches(js), hasLength(4), reason: '$cle, dans les quatre langues');
    }
    expect(js, contains("type: 'range', min: 1, max: 10, step: 0.5"), reason: 'le même curseur que dans l\'app');
    for (final cle in ['sur10', 'glissezPourNoter']) {
      expect(RegExp('^    $cle: ', multiLine: true).allMatches(js), hasLength(4), reason: '$cle, dans les quatre langues');
    }
  });
}
