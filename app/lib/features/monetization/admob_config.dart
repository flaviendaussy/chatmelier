import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';

import 'pub_compilee.dart';

/// Centralized configuration for Google Mobile Ads (AdMob).
/// Defaulted to official Google sample test unit IDs to protect developer accounts
/// from invalid traffic suspensions during development and testing.
class AdMobConfig {
  /// Les pubs d'essai de Google, d'office en développement : une vraie pub touchée sur un
  /// téléphone de test est un « trafic invalide », et peut coûter le compte AdMob.
  static bool useTestAds = kDebugMode;

  /// Whether to fallback to the internal mock/sponsor video player when AdMob is unavailable.
  /// Set to false per user preference: only real AdMob ads or nothing (no fake ads).
  static bool fallbackToMockVideo = false;

  // --- Official Google AdMob Sample Test IDs ---
  // https://developers.google.com/admob/android/test-ads#sample_ad_units
  static const String testAndroidRewardedUnitId =
      'ca-app-pub-3940256099942544/5224354917';
  static const String testIosRewardedUnitId =
      'ca-app-pub-3940256099942544/1712485313';

  // --- Production IDs (Configured with user's AdMob Ad Unit) ---
  static String? productionAndroidRewardedUnitId =
      'ca-app-pub-6095914862192850/1740903138';
  /// Set this once you create the iOS app and rewarded ad unit in the AdMob console
  static String? productionIosRewardedUnitId = 'ca-app-pub-6095914862192850/7899946327';

  /// Les téléphones de test, même en version publiée : leurs identifiants AdMob, séparés par des
  /// virgules, dans `--dart-define=ADMOB_TEST_DEVICES=…` (l'identifiant s'affiche dans le journal
  /// du téléphone à la première pub).
  static List<String> testDeviceIds = [
    for (final id in const String.fromEnvironment('ADMOB_TEST_DEVICES').split(','))
      if (id.trim().isNotEmpty) id.trim(),
  ];

  static const String testAndroidNativeUnitId = 'ca-app-pub-3940256099942544/2247696110';
  static const String testIosNativeUnitId = 'ca-app-pub-3940256099942544/3986624511';

  /// Le bloc natif à charger : celui d'essai en développement, celui de la console sinon.
  static String? uniteNative(String? production) {
    if (production == null || !useTestAds) return production;
    try {
      return Platform.isIOS ? testIosNativeUnitId : testAndroidNativeUnitId;
    } catch (_) {
      return null;
    }
  }

  /// La pub est possible sur cet appareil : Android ou iPhone, et compilée pour lui
  /// ([PubCompilee]). Jamais sur le web.
  static bool get isPlatformSupported {
    if (kIsWeb) return false;
    try {
      return (Platform.isAndroid && PubCompilee.surAndroid) || (Platform.isIOS && PubCompilee.surIphone);
    } catch (_) {
      return false;
    }
  }

  /// Returns the appropriate Rewarded Ad Unit ID for the current platform and mode.
  static String get rewardedAdUnitId {
    if (kIsWeb) return '';

    try {
      if (Platform.isIOS) {
        if (!useTestAds &&
            productionIosRewardedUnitId != null &&
            productionIosRewardedUnitId!.isNotEmpty) {
          return productionIosRewardedUnitId!;
        }
        return useTestAds ? testIosRewardedUnitId : '';
      }
    } catch (_) {}

    // Default to Android ad unit
    if (!useTestAds &&
        productionAndroidRewardedUnitId != null &&
        productionAndroidRewardedUnitId!.isNotEmpty) {
      return productionAndroidRewardedUnitId!;
    }
    // En production, pas d'unité : pas de pub, jamais une pub d'essai chez de vrais utilisateurs.
    return useTestAds ? testAndroidRewardedUnitId : '';
  }

  // --- Official Google AdMob App Open Test IDs ---
  // https://developers.google.com/admob/android/test-ads#sample_ad_units
  static const String testAndroidAppOpenUnitId =
      'ca-app-pub-3940256099942544/9257395921';
  static const String testIosAppOpenUnitId =
      'ca-app-pub-3940256099942544/5575463023';

  // --- Production IDs for App Open Ads ---
  static String? productionAndroidAppOpenUnitId =
      'ca-app-pub-6095914862192850/1658916157';
  static String? productionIosAppOpenUnitId;

  /// Returns the appropriate App Open Ad Unit ID for the current platform and mode.
  static String get appOpenAdUnitId {
    if (kIsWeb) return '';

    try {
      if (Platform.isIOS) {
        if (!useTestAds &&
            productionIosAppOpenUnitId != null &&
            productionIosAppOpenUnitId!.isNotEmpty) {
          return productionIosAppOpenUnitId!;
        }
        // En production, pas d'identifiant iOS : pas de pub, plutôt qu'une pub d'essai de
        // Google montrée à de vrais utilisateurs (28/10 : l'iPhone n'a pas d'unité d'ouverture).
        return useTestAds ? testIosAppOpenUnitId : '';
      }
    } catch (_) {}

    // Default to Android ad unit
    if (!useTestAds &&
        productionAndroidAppOpenUnitId != null &&
        productionAndroidAppOpenUnitId!.isNotEmpty) {
      return productionAndroidAppOpenUnitId!;
    }
    return useTestAds ? testAndroidAppOpenUnitId : '';
  }
}
