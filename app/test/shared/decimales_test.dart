import 'dart:io';

import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

/// « 7.5/10 » s'écrivait encore à côté de « Note attendue : ~8,0/10 » (24/12) : la virgule de la langue passe par
/// [aUneDecimale] et [auPlusUneDecimale], jamais par `toStringAsFixed` à la main.
void main() {
  tearDown(() => Langue.code = 'fr');

  test('une décimale suit la langue, et disparaît quand elle ne dit rien', () {
    for (final code in ['fr', 'es', 'it']) {
      Langue.code = code;
      expect(aUneDecimale(7.5), '7,5');
      expect(aUneDecimale(8), '8,0');
      expect(auPlusUneDecimale(7.5), '7,5');
      expect(auPlusUneDecimale(8.0), '8');
      expect(auPlusUneDecimale(-3.25), anyOf('-3,3', '-3,2'));
    }
    Langue.code = 'en';
    expect(aUneDecimale(7.5), '7.5');
    expect(auPlusUneDecimale(7.5), '7.5');
    expect(auPlusUneDecimale(10), '10');
  });

  test('aucun écran n\'écrit une note, un degré ou une distance avec un point', () {
    // La console du fondateur, les journaux techniques, le contexte envoyé à l'IA et les traces rangées en base.
    const aPart = [
      'features/admin/',
      'ai_cost_estimator_screen.dart',
      'label_image_optimizer.dart',
      'chat_service.dart',
      'taste_profile_service.dart',
    ];
    final motif = RegExp(r'toStringAsFixed\([12]\)\}? ?(/ ?10|%|°C|km\b)');
    final fautifs = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !aPart.any(f.path.contains))
          for (final (n, ligne) in f.readAsLinesSync().indexed)
            if (motif.hasMatch(ligne) && !ligne.contains('AppLogger')) '${f.path}:${n + 1}',
    ];
    expect(fautifs, isEmpty);
  });
}
