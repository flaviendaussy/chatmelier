import 'package:chatmelier/config/garde_des_routes.dart';
import 'package:chatmelier/features/notifications/data/notification_preferences_service.dart';
import 'package:chatmelier/features/notifications/data/notifications_push.dart';
import 'package:chatmelier/features/notifications/presentation/notification_settings_sheet.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    Langue.code = 'fr';
    SharedPreferences.setMockInitialValues({});
  });

  test('GardeDesRoutes autorise /atlas et réserve /admin/console aux administrateurs', () {
    expect(GardeDesRoutes.destinationDUnPush('/admin/console'), isFalse);
    expect(GardeDesRoutes.destinationDUnPush('/admin/console', estAdmin: true), isTrue);
    expect(GardeDesRoutes.destinationDUnPush('/atlas'), isTrue);
    expect(GardeDesRoutes.destinationDUnPush('https://evil.example', estAdmin: true), isFalse);
  });

  test('NotificationPreferences persiste et sérialise les 3 préférences push admin', () async {
    final sp = await SharedPreferences.getInstance();
    final service = NotificationPreferencesService(sp);

    final def = service.loadPreferences();
    expect(def.adminFeedbackEnabled, isTrue);
    expect(def.adminBugEnabled, isTrue);
    expect(def.adminSignupEnabled, isTrue);

    final maj = def.copyWith(adminBugEnabled: false, adminSignupEnabled: false);
    await service.savePreferences(maj);
    final relu = service.loadPreferences();
    expect(relu.adminFeedbackEnabled, isTrue);
    expect(relu.adminBugEnabled, isFalse);
    expect(relu.adminSignupEnabled, isFalse);

    final mapServeur = NotificationsPush.preferencesDuServeur(relu);
    expect(mapServeur['admin_feedback'], isTrue);
    expect(mapServeur['admin_bug'], isFalse);
    expect(mapServeur['admin_inscription'], isFalse);
  });

  testWidgets('NotificationSettingsSheet masque la section admin aux comptes standards', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [isAdminProvider.overrideWith((_) async => false)],
        child: const MaterialApp(home: Scaffold(body: NotificationSettingsSheet())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ALERTES ADMINISTRATEUR'), findsNothing);
  });

  testWidgets('NotificationSettingsSheet affiche les 3 interrupteurs aux admins', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [isAdminProvider.overrideWith((_) async => true)],
        child: const MaterialApp(home: Scaffold(body: NotificationSettingsSheet())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ALERTES ADMINISTRATEUR'), findsOneWidget);
    expect(find.text('Retours utilisateurs'), findsOneWidget);
    expect(find.text('Erreurs & bugs en production'), findsOneWidget);
    expect(find.text('Nouvelles inscriptions'), findsOneWidget);
  });
}
