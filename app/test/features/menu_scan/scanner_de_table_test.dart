import 'package:chatmelier/features/menu_scan/presentation/join_table_sheet.dart';
import 'package:chatmelier/features/menu_scan/presentation/scanner_de_table.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le QR d'une table, lu depuis « Rejoindre une table » (maquette validée le 02/12).
void main() {
  test('le lien de la page invité, celui de l\'app, ou le code seul', () {
    expect(codeDeTableDepuisQr('https://chatmelier.github.io/table/?t=K7RX4P'), 'K7RX4P');
    expect(codeDeTableDepuisQr('https://chatmelier.github.io/table/?t=k7rx4p&utm_source=x'), 'K7RX4P');
    expect(codeDeTableDepuisQr('https://chatmelier.github.io/table-consensus?table=KYZ3YZ'), 'KYZ3YZ');
    expect(codeDeTableDepuisQr('  kyz3yz '), 'KYZ3YZ');
    expect(codeDeTableDepuisQr('https://chatmelier.github.io/#/table-consensus?table=K7RX4P'), 'K7RX4P', reason: 'derrière le #');
  });

  test('un autre QR n\'est pas une table', () {
    expect(codeDeTableDepuisQr('https://example.com/menu'), isNull);
    expect(codeDeTableDepuisQr('https://chatmelier.github.io/table-consensus?session=TABLE-123&data=abc'), isNull,
        reason: 'une table hors ligne n\'a pas de code serveur');
    expect(codeDeTableDepuisQr('K0RX1P'), isNull, reason: 'ni 0 ni 1 dans l\'alphabet des codes');
    expect(codeDeTableDepuisQr('WIFI:S:Bistrot;T:WPA;P:secret;;'), isNull);
    // 03/12 : un « % » mal formé ne fait plus planter la lecture.
    expect(codeDeTableDepuisQr('https://example.com/?q=100%ZZ'), isNull);
    expect(codeDeTableDepuisQr('https://example.com/#/x?t=%E0%A4%A'), isNull);
  });

  testWidgets('« Rejoindre une table » propose de scanner le QR, puis le code', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        locale: Locale('fr'),
        supportedLocales: [Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: JoinTableSheet()),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey('scanner-le-qr')), findsOneWidget);
    expect(find.text('Scanner le QR de la table'), findsOneWidget);
    expect(find.text('ou tapez le code'), findsOneWidget);
    final bouton = tester.getRect(find.byKey(const ValueKey('scanner-le-qr')));
    final code = tester.getRect(find.byType(TextField).first);
    expect(bouton.top, lessThan(code.top), reason: 'le QR d\'abord, le code ensuite');
  });

  testWidgets('petit écran, clavier ouvert : la feuille défile, sans débordement, et le clavier attend qu\'on le demande',
      (tester) async {
    tester.view.physicalSize = const Size(360, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        locale: Locale('fr'),
        supportedLocales: [Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(size: Size(360, 560), viewInsets: EdgeInsets.only(bottom: 300)),
            child: Padding(padding: EdgeInsets.only(bottom: 300), child: JoinTableSheet()),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsWidgets);
    final champ = tester.widget<TextField>(find.byType(TextField).first);
    expect(champ.autofocus, isFalse);
  });
}
