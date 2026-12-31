// La Loupe AR seule, devant le faux rayon de l'émulateur et avec un faux serveur : tool/ar_bench/emulateur/LISEZMOI.md.
import 'package:chatmelier/config/constants.dart';
import 'package:chatmelier/features/rayon_scan/data/camera_android_rayon_absente.dart'
    if (dart.library.io) 'package:chatmelier/features/rayon_scan/data/camera_android_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_augmente_screen.dart';
import 'package:chatmelier/features/rayon_scan/presentation/rayon_capture_screen.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installerCameraAndroidRayon();
  await Supabase.initialize(url: AppConstants.supabaseUrl, publishableKey: AppConstants.supabaseAnonKey);
  runApp(ProviderScope(
    overrides: [accesBoiteNoireArProvider.overrideWith((ref) => true)],
    child: MaterialApp.router(
      locale: const Locale('fr'),
      localizationsDelegates: kAppLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => const RayonCaptureScreen()),
        GoRoute(path: '/scan/rayon/result', builder: (_, s) => RayonAugmenteScreen(rayon: s.extra! as RayonScanne)),
      ]),
    ),
  ));
}
