import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/presentation/palais_de_depart_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Palais extends Fake implements TasteProfileService {
  final TasteProfile palais;
  _Palais(this.palais);

  @override
  Future<TasteProfile> getPrimaryProfile() async => palais;
}

/// Retour du 07/12 : « vu que le mien est déjà établi, ça devrait m'avertir ».
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> monter(WidgetTester tester, TasteProfile palais) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [tasteProfileServiceProvider.overrideWithValue(_Palais(palais))],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => PalaisDeDepartSheet.montrer(context), child: const Text('affiner')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('affiner'));
    await tester.pumpAndSettle();
  }

  test('établi à partir de trois vins notés', () {
    expect(PalaisDeDepartSheet.estEtabli(const TasteProfile(id: 'a', name: 'A', questionnairesCompleted: 2)), isFalse);
    expect(PalaisDeDepartSheet.estEtabli(const TasteProfile(id: 'a', name: 'A', questionnairesCompleted: 3)), isTrue);
  });

  testWidgets('un palais établi : on prévient, et Annuler ne touche à rien', (tester) async {
    await monter(tester, const TasteProfile(id: 'moi', name: 'Moi', isPrimary: true, questionnairesCompleted: 12));
    expect(find.byKey(const ValueKey('avertir-palais-etabli')), findsOneWidget);
    expect(find.textContaining('12'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('palais-etabli-annuler')));
    await tester.pumpAndSettle();
    expect(find.byType(PalaisDeDepartSheet), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PalaisDeDepartSheet.cleDejaPropose), isNull, reason: 'rien n\'a été proposé');
  });

  testWidgets('un palais neuf : pas d\'avertissement', (tester) async {
    await monter(tester, const TasteProfile(id: 'moi', name: 'Moi', isPrimary: true));
    expect(find.byKey(const ValueKey('avertir-palais-etabli')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PalaisDeDepartSheet.cleDejaPropose), isTrue, reason: 'la feuille a été montrée');
  });
}
