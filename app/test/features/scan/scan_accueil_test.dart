// Axel, 29/11 : « la page juste avant le scan s'affiche de façon furtive ». Et trois des huit
// premiers scans de nouveaux venus photographiaient une étiquette par le bouton de la carte.

import 'package:chatmelier/features/menu_scan/presentation/etiquette_plutot_que_carte.dart';
import 'package:chatmelier/features/scan/presentation/scan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('pendant que la caméra s\'ouvre : du noir ; les autres chemins seulement si elle tarde', (t) async {
    // Une caméra qui ne répond pas : l'énumération reste en suspens.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/camera'), (_) => Future<Object?>.delayed(const Duration(seconds: 30)));
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/camera'), null));
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: ScanScreen())));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Préparation'), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
    await t.pump(const Duration(milliseconds: 1200));
    expect(find.byType(ElevatedButton), findsOneWidget);
    expect(find.byIcon(Icons.photo_library_outlined), findsOneWidget);
    await t.pump(const Duration(seconds: 40));
  });

  test('un vin au plus, une photo, pas une ardoise', () {
    bool p(int vins, int pages, {bool ardoise = false}) => EtiquettePlutotQueCarte.aProposer(vins: vins, pages: pages, ardoise: ardoise);
    expect(p(1, 1), isTrue);
    expect(p(0, 1), isTrue);
    expect(p(2, 1), isFalse);
    expect(p(1, 2), isFalse, reason: 'deux pages : une carte');
    expect(p(1, 1, ardoise: true), isFalse);
  });

  testWidgets('« C\'est une étiquette ? » : les deux réponses', (t) async {
    final reponses = <bool>[];
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => reponses.add(await EtiquettePlutotQueCarte.demander(c, 'Bandol 2019')),
          child: const Text('lire'),
        ),
      ),
    ));
    await t.tap(find.text('lire'));
    await t.pumpAndSettle();
    expect(find.textContaining('Bandol 2019'), findsOneWidget);
    await t.tap(find.text('Oui, une bouteille'));
    await t.pumpAndSettle();
    await t.tap(find.text('lire'));
    await t.pumpAndSettle();
    await t.tap(find.text('Non, une carte'));
    await t.pumpAndSettle();
    expect(reponses, [true, false]);
  });
}
