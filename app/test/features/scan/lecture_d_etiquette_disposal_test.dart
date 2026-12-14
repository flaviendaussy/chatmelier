import 'dart:io';

import 'package:chatmelier/features/badges/data/compteur_de_scans.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Régression crash prod 13/12 (`SCAN_LECTURE` : « Cannot use "ref" after the widget was disposed ») :
/// `LectureDEtiquette.lire` ne doit jamais appeler `ref.read` après un `await` réseau ou vidéo.
void main() {
  test('LectureDEtiquette capture ses providers avant le bloc try/await (zéro ref.read après await)', () {
    final source = File('lib/features/scan/presentation/lecture_d_etiquette.dart').readAsStringSync();
    final tryIdx = source.indexOf('try {');
    expect(tryIdx, greaterThan(0));
    final apresTry = source.substring(tryIdx);
    expect(
      RegExp(r'\bref\.(read|watch|listen|invalidate)\b').hasMatch(apresTry),
      isFalse,
      reason: 'tout accès à WidgetRef après await peut jeter si l\'écran a été quitté pendant l\'analyse',
    );
  });

  test('CompteurDeScansNotifier.noterUnScan reste sûr une fois capturé avant await', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = CompteurDeScansNotifier();
    await notifier.noterUnScan();
    expect(notifier.state, 1);
    notifier.dispose();
    // Même après dispose du notifier, l'appel ne jette pas.
    await notifier.noterUnScan();
  });
}
