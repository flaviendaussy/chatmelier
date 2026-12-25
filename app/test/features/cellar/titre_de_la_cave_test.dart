import 'dart:io';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/cellar_furniture.dart';
import 'package:chatmelier/features/cellar/presentation/cellar_screen.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/cellar_access_request.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:chatmelier/features/friends/domain/user_notification.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/providers/supabase_provider.dart';
import 'package:chatmelier/shared/theme/saison_festive.dart';
import 'package:chatmelier/shared/widgets/decor_noel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MaCave extends CurrentCellarNotifier {
  _MaCave(super.s) {
    super.state = 'cave';
  }
}

/// 24/12 : cinq boutons dans la barre de la cave, le chameau de Noël devant le nom, et il ne restait que « Ma C… »
/// sur un téléphone de 412 px — « Ma… » toute l'année sur un téléphone de 360.
void main() {
  tearDown(() => SaisonFestive.horlogeTest = null);

  /// La barre de la cave [nom] sur un téléphone de [largeur] px ; faux quand Roboto manque.
  Future<bool> monter(WidgetTester tester, double largeur, {String nom = 'Ma Cave', required DateTime jour}) async {
    // Les vraies mesures de Roboto, la police d'Android : celle des essais est carrée.
    final polices = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    if (!File('$polices/Roboto-Bold.ttf').existsSync()) {
      markTestSkipped('Roboto introuvable dans le SDK Flutter');
      return false;
    }
    await tester.runAsync(() async {
      final roboto = FontLoader('Roboto');
      for (final f in ['Roboto-Regular.ttf', 'Roboto-Bold.ttf', 'Roboto-Medium.ttf']) {
        roboto.addFont(Future.value(ByteData.view(File('$polices/$f').readAsBytesSync().buffer)));
      }
      await roboto.load();
    });
    SaisonFestive.horlogeTest = jour;
    tester.view.physicalSize = Size(largeur, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'prise_en_main_astuces_actives_v1': false});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      key: ValueKey('$largeur $nom $jour'),
      overrides: [
        supabaseProvider.overrideWithValue(
            SupabaseClient('http://127.0.0.1:9', 'cle-factice', authOptions: const AuthClientOptions(autoRefreshToken: false))),
        sharedPreferencesInstanceProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWithValue(null),
        monIdentifiantProvider.overrideWithValue(null),
        isOnlineProvider.overrideWith((ref) => true),
        currentCellarIdProvider.overrideWith((ref) => _MaCave(ref.watch(offlineStorageServiceProvider))),
        userCellarsProvider.overrideWith((ref) async => [
              {
                'role': 'owner',
                'cellars': {'id': 'cave', 'name': nom, 'owner_id': 'u', 'created_at': '2026-01-01T00:00:00Z'},
              },
            ]),
        bottlesProvider.overrideWith((ref, id) async => const <Bottle>[]),
        cellarFurnitureProvider.overrideWith((ref, id) async => const <CellarFurniture>[]),
        apogeeBackfillProvider.overrideWith((ref) async => 0),
        elevageBackfillProvider.overrideWith((ref) async => 0),
        cellarGrapeSyncProvider.overrideWith((ref) async {}),
        pendingIncomingRequestsProvider.overrideWith((ref) async => const <Friend>[]),
        incomingCellarRequestsProvider.overrideWith((ref) async => const <CellarAccessRequest>[]),
        userNotificationsProvider.overrideWith((ref) async => const <UserNotification>[]),
      ],
      child: MaterialApp(theme: ThemeData(fontFamily: 'Roboto'), home: const CellarScreen()),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return true;
  }

  Finder titre(String nom) => find.descendant(of: find.byType(AppBar), matching: find.text(nom));
  bool coupe(WidgetTester tester, String nom) => tester.renderObject<RenderParagraph>(titre(nom)).didExceedMaxLines;
  final chameau = find.descendant(of: find.byType(AppBar), matching: find.byType(ChatmelierSeasonalLogo));

  Future<void> finir(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('« Ma Cave » se lit en entier, du plus petit téléphone au plus grand', (tester) async {
    for (final largeur in [360.0, 375.0, 393.0, 412.0, 430.0]) {
      if (!await monter(tester, largeur, jour: DateTime(2026, 10, 1))) return;
      expect(titre('Ma Cave'), findsOneWidget);
      expect(coupe(tester, 'Ma Cave'), isFalse, reason: 'à $largeur px');
      expect(tester.takeException(), isNull, reason: 'à $largeur px');
    }
    await finir(tester);
  });

  testWidgets('à Noël, le chameau ne se montre que s\'il laisse la place du nom', (tester) async {
    final noel = DateTime(2026, 12, 24);
    for (final largeur in [360.0, 393.0, 412.0]) {
      if (!await monter(tester, largeur, jour: noel)) return;
      expect(coupe(tester, 'Ma Cave'), isFalse, reason: 'à $largeur px');
    }
    // Sur un Pixel, les deux tiennent.
    expect(chameau, findsOneWidget);

    // Un nom long prend toute la place.
    await monter(tester, 412, nom: 'Cave de la maison de campagne', jour: noel);
    expect(titre('Cave de la maison de campagne'), findsOneWidget);
    expect(chameau, findsNothing);
    await finir(tester);
  });
}
