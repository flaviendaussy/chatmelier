// 28/12 : la bulle du sommelier recouvrait « Noter un vin » dans le journal, sur un téléphone.

import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/shared/widgets/bulle_chat_sommelier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final largeur in const [320.0, 412.0]) {
    testWidgets('à $largeur px, « Noter un vin » et la bulle ne se recouvrent pas', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(largeur, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [tastingLogProvider.overrideWith((_) async => const <TastingEntry>[])],
        child: const MaterialApp(home: Scaffold(body: JournalScreen(), floatingActionButton: BoutonBulleChatA2())),
      ));
      await tester.pump(const Duration(seconds: 1));
      final noter = tester.getRect(find.byType(FloatingActionButton));
      final bulle = tester.getRect(find.byKey(const Key('bulle_chat_sommelier_a2')));
      expect(noter.overlaps(bulle), isFalse, reason: '$noter et $bulle');
      expect(noter.left, greaterThanOrEqualTo(0));
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
