import 'dart:io';

import 'package:chatmelier/features/config/version_disponible.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit du 01/12 : une app publiée ne bloque personne pour une version, et n'envoie jamais un
/// iPhone vers TestFlight. Reste une proposition, refusable, vers les vrais magasins.
void main() {
  const v71 = VersionDisponible(build: 71);

  test('le numéro de build se lit après le « + »', () {
    expect(numeroDeBuild('1.4.0+70'), 70);
    expect(numeroDeBuild('1.2.0'), isNull);
    expect(numeroDeBuild('dev'), isNull);
  });

  test('on ne propose que ce qui est sûr', () {
    expect(plusRecenteDisponible('1.4.0+70', v71), isTrue);
    expect(plusRecenteDisponible('1.4.0+71', v71), isFalse);
    expect(plusRecenteDisponible('1.4.0+70', null), isFalse, reason: 'hors ligne : on ne dit rien');
    expect(plusRecenteDisponible('dev', v71), isFalse, reason: 'build de développement');
    expect(plusRecenteDisponible('1.4.0+70', const VersionDisponible(build: 0)), isFalse);
  });

  test('l\'iPhone attend sa version ET le vrai lien de l\'App Store', () {
    Map<String, dynamic> reglage({int? ios, String? lienIos}) => {
          'build': 77,
          'lien': 'https://play.google.com/store/apps/details?id=x',
          if (ios != null) 'build_ios': ios,
          if (lienIos != null) 'lien_ios': lienIos,
        };
    const magasin = 'https://apps.apple.com/app/id1234567890';
    expect(plusRecenteDisponible('1.6.0+75', VersionDisponible.depuis(reglage()), iphone: true), isFalse);
    expect(plusRecenteDisponible('1.6.0+75', VersionDisponible.depuis(reglage(ios: 76)), iphone: true), isFalse,
        reason: 'pas de lien de l\'App Store : rien à proposer');
    final deuxMagasins = VersionDisponible.depuis(reglage(ios: 76), appStore: magasin)!;
    expect(plusRecenteDisponible('1.6.0+76', deuxMagasins), isTrue, reason: 'Android : 77');
    expect(plusRecenteDisponible('1.6.0+76', deuxMagasins, iphone: true), isFalse, reason: 'iPhone : 76 suffit');
    expect(plusRecenteDisponible('1.6.0+75', deuxMagasins, iphone: true), isTrue);
    expect(deuxMagasins.lienPour(iphone: true), magasin);
    expect(deuxMagasins.lienPour(iphone: false), startsWith('https://play.google.com'));
    // Le réglage de la phase de test (TestFlight) ne sert plus : le vrai lien, ou rien.
    final testFlight = VersionDisponible.depuis(reglage(ios: 76, lienIos: 'itms-beta://'))!;
    expect(testFlight.lienPour(iphone: true), isNull);
    expect(plusRecenteDisponible('1.6.0+75', testFlight, iphone: true), isFalse);
    expect(VersionDisponible.depuis(reglage(ios: 76, lienIos: 'itms-beta://'), appStore: magasin)!.lienPour(iphone: true), magasin);
  });

  test('le réglage se lit dans app_config ; un lien étrange devient celui du Play Store', () {
    final v = VersionDisponible.depuis({'build': 71, 'lien': 'https://x', 'message': 'Mettez à jour'});
    expect(v?.build, 71);
    expect(v?.lien, VersionDisponible.playStore);
    expect(VersionDisponible.depuis({'build': 'soixante'}), isNull);
    expect(VersionDisponible.depuis(null), isNull);
  });

  test('plus rien dans l\'app ne bloque une version, ni ne nomme TestFlight', () {
    final fautes = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final code = f.readAsStringSync();
      for (final mot in ['GardeDeVersion', 'itms-beta']) {
        if (code.contains(mot)) fautes.add('${f.path} : $mot');
      }
    }
    expect(fautes, isEmpty);
  });
}
