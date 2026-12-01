// La pub sur iPhone (01/12) : aucun suivi déclaré pour la sortie, « mais faut se souvenir de le
// remettre quand on mettra la pub ». Quatre endroits doivent dire la même chose ; `tool/pub_ios.py`
// les écrit, cet essai refuse qu'ils se contredisent.

import 'dart:io';

import 'package:chatmelier/features/monetization/admob_config.dart';
import 'package:chatmelier/features/monetization/admob_service.dart';
import 'package:chatmelier/features/monetization/domain/reglages_de_la_pub.dart';
import 'package:chatmelier/features/monetization/presentation/annonce_native.dart';
import 'package:chatmelier/features/monetization/pub_compilee.dart';
import 'package:flutter_test/flutter_test.dart';

String lire(String chemin) => File(chemin).readAsStringSync();

void main() {
  const cle = 'NSUserTrackingUsageDescription';

  test('la constante, Info.plist, ses traductions et le manifeste disent la même chose', () {
    final plist = lire('ios/Runner/Info.plist').contains('<key>$cle</key>');
    final manifeste = lire('ios/Runner/PrivacyInfo.xcprivacy');
    final suivi = RegExp(r'<key>NSPrivacyTracking</key>\s*<true/>').hasMatch(manifeste);
    expect(plist, PubCompilee.surIphone, reason: 'Info.plist — `python3 tool/pub_ios.py activer|couper`');
    expect(suivi, PubCompilee.surIphone, reason: 'PrivacyInfo.xcprivacy');
    expect(manifeste.contains('DataTypeAdvertisingData'), PubCompilee.surIphone);
    for (final l in ['en', 'fr', 'es', 'it']) {
      expect(lire('ios/Runner/$l.lproj/InfoPlist.strings').contains(cle), PubCompilee.surIphone, reason: l);
    }
  });

  test('chaque autorisation d\'iOS est traduite en quatre langues', () {
    final cles = RegExp(r'<key>(NS\w+UsageDescription)</key>').allMatches(lire('ios/Runner/Info.plist')).map((m) => m[1]!).toSet();
    expect(cles, contains('NSCameraUsageDescription'));
    final projet = lire('ios/Runner.xcodeproj/project.pbxproj');
    for (final l in ['en', 'fr', 'es', 'it']) {
      final fichier = lire('ios/Runner/$l.lproj/InfoPlist.strings');
      for (final c in cles) {
        expect(fichier, contains('"$c" = "'), reason: '$l : $c');
      }
      expect(projet, contains('path = $l.lproj/InfoPlist.strings'), reason: 'déclaré dans le projet Xcode');
    }
  });

  test('le manifeste de confidentialité est dans l\'app, avec ses motifs (ITMS-91053)', () {
    final projet = lire('ios/Runner.xcodeproj/project.pbxproj');
    expect(RegExp('PrivacyInfo.xcprivacy in Resources').allMatches(projet).length, 2, reason: 'fichier, puis phase Copy Bundle Resources');
    final manifeste = lire('ios/Runner/PrivacyInfo.xcprivacy');
    for (final (api, motif) in [('UserDefaults', 'CA92.1'), ('FileTimestamp', 'C617.1'), ('DiskSpace', 'E174.1'), ('SystemBootTime', '35F9.1')]) {
      expect(manifeste, contains('NSPrivacyAccessedAPICategory$api'));
      expect(manifeste, contains(motif));
    }
    expect(manifeste, contains('DataTypeDeviceID'), reason: 'le jeton des notifications');
  });

  test('les notifications arrivent app fermée, les invitations ouvrent l\'app', () {
    expect(lire('ios/Runner/Info.plist'), matches(RegExp(r'UIBackgroundModes</key>\s*<array>\s*<string>remote-notification')));
    expect(lire('web/.well-known/apple-app-site-association'), contains('/invite*'));
  });

  group('un seul interrupteur', () {
    tearDown(() => ReglagesDeLaPub.actuels = const ReglagesDeLaPub());

    test('coupée depuis la console : rien ne se prépare, rien ne se montre, tout reste ouvert', () async {
      ReglagesDeLaPub.actuels = const ReglagesDeLaPub(videos: false);
      expect(ReglagesDeLaPub.pubActive, isFalse);
      final pub = AdMobService();
      await pub.initialize();
      expect(pub.pret, isFalse);
      expect(await pub.showRewardedAd(onRewardEarned: () {}, onAdDismissed: () {}), isFalse);
      expect(AnnonceNative.apres(11), isFalse);
      expect(await pub.isPrivacyOptionsRequired(), isFalse);
    });

    test('en développement, jamais une vraie pub', () {
      expect(AdMobConfig.useTestAds, isTrue, reason: 'un essai tourne en mode développement');
      expect(AdMobConfig.rewardedAdUnitId, startsWith('ca-app-pub-3940256099942544/'));
      expect(AdMobConfig.uniteNative('ca-app-pub-6095914862192850/1234567890'), startsWith('ca-app-pub-3940256099942544/'));
      expect(AdMobConfig.uniteNative(null), isNull, reason: 'pas de bloc réglé : pas d\'annonce, même d\'essai');
    });
  });
}
