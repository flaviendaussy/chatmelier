// Vu sur les captures des magasins (24/12) : dans une carte lue, l'étiquette « Taillé pour vous · 92 % » coupait le nom
// du vin à « Sancerre … », et le prix, en bordeaux sur fond sombre, ne se lisait pas.

import 'dart:math' as math;

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/presentation/enriched_menu_screen.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

double contraste(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

final _carte = ScannedMenu(
  id: 'c',
  restaurantName: 'Le Comptoir',
  scannedAt: DateTime(2026, 12, 24),
  pagePhotoPaths: const [],
  wines: const [
    MenuWine(
      id: '1',
      name: 'Sancerre Les Caillottes',
      producer: 'Domaine du Grand Frêne',
      wineType: 'white',
      vintage: 2023,
      bottlePrice: 42,
      userMatchScore: 92,
      flag: MenuWineFlag(type: MenuWineFlagType.tasteMatch, label: 'Match Profil 92%'),
    ),
    MenuWine(
      id: '2',
      name: 'Chablis Premier Cru Montmains',
      producer: 'Domaine Séverin',
      wineType: 'white',
      vintage: 2021,
      bottlePrice: 58,
      flag: MenuWineFlag(type: MenuWineFlagType.gem, label: 'Vin Pépite'),
    ),
  ],
);

/// Les couleurs de l'application, sans ses polices (elles se téléchargent).
ThemeData _theme(Brightness clarte) =>
    ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8B1E3F), brightness: clarte));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Langue.code = 'fr';
  });

  for (final (nom, theme) in [('sombre', _theme(Brightness.dark)), ('clair', _theme(Brightness.light))]) {
    testWidgets('thème $nom : l\'étiquette ne prend pas la place du nom, et le prix se lit', (t) async {
      t.view.physicalSize = const Size(1080, 2600);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [tasteProfilesListProvider.overrideWith((ref) async => const <TasteProfile>[])],
        child: MaterialApp(
          theme: theme,
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: EnrichedMenuScreen(menu: _carte),
        ),
      ));
      await t.pump(const Duration(milliseconds: 600));

      // L'étiquette passe sous le nom, qui a droit à deux lignes (la police d'essai, plus large que la vraie, interdit de
      // compter les lignes elles-mêmes).
      final chablis = find.text('Chablis Premier Cru Montmains');
      expect(t.widget<Text>(chablis).maxLines, 2);
      expect(t.getRect(find.textContaining('Pépite').last).top, greaterThanOrEqualTo(t.getRect(chablis).bottom));

      final prix = t.widget<Text>(find.textContaining('42').first);
      expect(contraste(prix.style!.color!, theme.colorScheme.surface), greaterThan(4.5), reason: '${prix.data}');

      // Le pourcentage est écrit une seule fois.
      expect(find.textContaining('92'), findsOneWidget);
    });
  }
}
