import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:chatmelier/features/rayon_scan/data/cache_collectif_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/boite_noire_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/empreinte_etiquette.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';

void main() {
  group('V20 — Hygiène catalogue générique', () {
    test('rejette les noms de cépages/appellations seuls sans producteur', () {
      const generiques = [
        'Malbec',
        'Shiraz',
        'Rioja',
        'Chianti',
        'Chianti Riserva',
        'Pinot Grigio',
        'Prosecco',
        'Cava',
        'Valpolicella',
        'Primitivo',
        'Cabernet Sauvignon',
        'Châteauneuf-du-Pape',
        'Côtes de Provence',
      ];
      for (final nom in generiques) {
        expect(
          EmpreinteEtiquette.estIdentiteFiable(nom: nom),
          isFalse,
          reason: '$nom sans producteur doit être rejeté',
        );
        expect(
          EmpreinteEtiquette.estIdentiteFiable(nom: nom, producteur: nom),
          isFalse,
          reason: '$nom avec producteur identique doit être rejeté',
        );
      }
    });

    test('accepte un cépage ou une appellation avec un vrai producteur', () {
      expect(
        EmpreinteEtiquette.estIdentiteFiable(nom: 'Malbec', producteur: 'Catena Zapata'),
        isTrue,
      );
      expect(
        EmpreinteEtiquette.estIdentiteFiable(nom: 'Malbec', producteur: 'Trivento'),
        isTrue,
      );
      expect(
        EmpreinteEtiquette.estIdentiteFiable(nom: 'Rioja', producteur: 'Marqués de Riscal'),
        isTrue,
      );
      expect(
        EmpreinteEtiquette.estIdentiteFiable(nom: 'Pinot Grigio', producteur: 'Santa Margherita'),
        isTrue,
      );
    });
  });

  group('V20 — Compacité Boîte noire AR', () {
    test('cadence à 100 ms et plafonne à 340 grilles', () {
      expect(BoiteNoireAr.intervalleGrilleMs, 100);
      expect(BoiteNoireAr.maxGrillesOptiques, 340);

      final bn = BoiteNoireAr();
      bn.demarrer(screenW: 390, screenH: 844);
      final g = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);

      bn.noterGrilleOptique(g, tMs: 0, respecterCadence: true);
      bn.noterGrilleOptique(g, tMs: 50, respecterCadence: true);
      bn.noterGrilleOptique(g, tMs: 99, respecterCadence: true);
      bn.noterGrilleOptique(g, tMs: 100, respecterCadence: true);
      expect(bn.nbGrillesOptiques, 2);

      for (var i = 2; i < 400; i++) {
        bn.noterGrilleOptique(g, tMs: i * 120, respecterCadence: true);
      }
      expect(bn.nbGrillesOptiques, BoiteNoireAr.maxGrillesOptiques);
    });
  });

  group('V20 — Seuil de resync complète CacheCollectifRayon', () {
    test('seuilSyncComplete vaut 200 et ignore les génériques en entrée locale', () {
      expect(CacheCollectifRayon.seuilSyncComplete, 200);
      final eBruit = EntreeCacheVisuelRayon.fromJson({
        'c': '|malbec||red',
        'n': 'Malbec',
        't': 'red',
      });
      expect(eBruit, isNotNull);
      expect(
        EmpreinteEtiquette.estIdentiteFiable(nom: eBruit!.nom, producteur: eBruit.producteur),
        isFalse,
      );
    });
  });
}
