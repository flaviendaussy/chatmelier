// L'export de la cave (Flavien, 03/12) : un échec se dit, et la fenêtre reste ouverte pour réessayer — elle
// se fermait en silence. Sous `flutter test`, le dossier temporaire du téléphone n'existe pas : l'export échoue.
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/presentation/cellar_export_dialog.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Cave extends StateNotifier<String?> implements CurrentCellarNotifier {
  _Cave(super.state);

  @override
  void selectCellar(String? cellarId) => state = cellarId;
}

void main() {
  testWidgets('un export qui échoue le dit, et la fenêtre reste ouverte', (t) async {
    final bouteille = Bottle(
      id: 'b',
      cellarId: 'cave',
      wineId: 'w',
      addedBy: 'u',
      ownerId: 'u',
      createdAt: DateTime(2026, 12, 3),
      wine: const Wine(id: 'w', name: 'Bandol', type: 'red', country: 'France', region: 'Provence'),
    );
    await t.pumpWidget(ProviderScope(
      overrides: [
        currentCellarIdProvider.overrideWith((ref) => _Cave('cave')),
        bottlesProvider.overrideWith((ref, id) async => [bouteille]),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        home: Scaffold(
          body: Builder(builder: (c) => TextButton(onPressed: () => CellarExportDialog.show(c, 'Ma cave'), child: const Text('exporter'))),
        ),
      ),
    ));
    await t.tap(find.text('exporter'));
    await t.pumpAndSettle();
    await t.tap(find.text('Export Tableur (CSV / Excel)'));
    // L'export attend de vrais appels au téléphone (absents ici) : on leur laisse le temps d'échouer.
    for (var i = 0; i < 10 && find.textContaining('L\'export n\'a pas pu être préparé').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('L\'export n\'a pas pu être préparé'), findsOneWidget);
    expect(find.text('Export Tableur (CSV / Excel)'), findsOneWidget, reason: 'la fenêtre reste ouverte');
  });
}
