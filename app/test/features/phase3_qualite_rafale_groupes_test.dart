import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/friends/data/groupes_convives_store.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/features/scan/presentation/scan_rafale_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/utils/phone_dial_code.dart';
import 'package:chatmelier/shared/widgets/bottle_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3 — Indicatif téléphonique (bounding boxes)', () {
    test('attribue correctement les grandes villes françaises et voisines européennes', () {
      expect(PhoneDialCodeHelper.matchBoundingBox(48.8566, 2.3522)?.isoCode, 'FR'); // Paris
      expect(PhoneDialCodeHelper.matchBoundingBox(45.7640, 4.8357)?.isoCode, 'FR'); // Lyon
      expect(PhoneDialCodeHelper.matchBoundingBox(43.2965, 5.3698)?.isoCode, 'FR'); // Marseille
      expect(PhoneDialCodeHelper.matchBoundingBox(44.8378, -0.5792)?.isoCode, 'FR'); // Bordeaux
      expect(PhoneDialCodeHelper.matchBoundingBox(43.7102, 7.2620)?.isoCode, 'FR'); // Nice
      expect(PhoneDialCodeHelper.matchBoundingBox(50.6292, 3.0573)?.isoCode, 'FR'); // Lille

      expect(PhoneDialCodeHelper.matchBoundingBox(51.5074, -0.1278)?.isoCode, 'GB'); // Londres
      expect(PhoneDialCodeHelper.matchBoundingBox(41.3851, 2.1734)?.isoCode, 'ES'); // Barcelone
      expect(PhoneDialCodeHelper.matchBoundingBox(50.8503, 4.3517)?.isoCode, 'BE'); // Bruxelles
      expect(PhoneDialCodeHelper.matchBoundingBox(45.0703, 7.6869)?.isoCode, 'IT'); // Turin
      expect(PhoneDialCodeHelper.matchBoundingBox(47.3769, 8.5417)?.isoCode, 'CH'); // Zurich
      expect(PhoneDialCodeHelper.matchBoundingBox(46.2044, 6.1432)?.isoCode, 'CH'); // Genève != FR
      expect(PhoneDialCodeHelper.matchBoundingBox(38.7223, -9.1393)?.isoCode, 'PT'); // Lisbonne
    });
  });

  group('Phase 3 — BottleCard NM · 2026 (plus de doubles parenthèses)', () {
    testWidgets('affiche NM · 2026 sans double parenthèse pour un vin sans millésime', (tester) async {
      final bottle = Bottle(
        id: 'b1',
        cellarId: 'c1',
        wineId: 'w1',
        ownerId: 'u1',
        addedBy: 'u1',
        quantity: 1,
        status: 'in_cellar',
        purchaseDate: DateTime(2026, 5, 1),
        createdAt: DateTime(2026, 5, 1),
        wine: const Wine(
          id: 'w1',
          name: 'Champagne Brut Réserve',
          producer: 'Maison X',
          type: 'sparkling',
          country: 'France',
          region: 'Champagne',
        ),
      );

      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(width: 220, height: 320, child: BottleCard(bottle: bottle)),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('NM · 2026'), findsOneWidget);
      expect(find.textContaining('(NM (2026))'), findsNothing);
    });
  });

  group('Phase 3 — Groupes de convives mémorisés', () {
    test('enregistre, persiste, remplace par nom et supprime', () async {
      SharedPreferences.setMockInitialValues({});
      final n1 = GroupesConvivesNotifier(autoCharger: false);
      final g = await n1.enregistrerGroupe(
        nom: 'Parents',
        membresIds: const ['u1', 'u2'],
        nomsMembres: const ['Maman', 'Papa'],
      );
      expect(g, isNotNull);
      expect(n1.state, hasLength(1));

      // Remplace si même nom (insensible à la casse)
      await n1.enregistrerGroupe(
        nom: 'parents',
        membresIds: const ['u1', 'u2', 'u3'],
        nomsMembres: const ['Maman', 'Papa', 'Sœur'],
      );
      expect(n1.state, hasLength(1));
      expect(n1.state.first.membresIds, hasLength(3));

      // Recharge dans une nouvelle instance depuis SharedPreferences
      final n2 = GroupesConvivesNotifier(autoCharger: false);
      await n2.charger();
      expect(n2.state, hasLength(1));
      expect(n2.state.first.nom, 'parents');

      await n2.supprimerGroupe(n2.state.first.id);
      expect(n2.state, isEmpty);
    });
  });

  group('Phase 3 — ScanRafaleScreen', () {
    testWidgets('affiche les boutons caméra et galerie et se démonte proprement', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesInstanceProvider.overrideWithValue(prefs),
          userCellarsProvider.overrideWith((_) async => const []),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ScanRafaleScreen(),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rafale_camera')), findsOneWidget);
      expect(find.byKey(const Key('rafale_galerie')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
