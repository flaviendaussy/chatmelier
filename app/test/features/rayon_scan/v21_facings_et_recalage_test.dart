import 'package:flutter_test/flutter_test.dart';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';

BouteilleEnRayon _bouteille(
  String id,
  String nom, {
  String producteur = '',
  String type = 'red',
  required double y0,
  required double x0,
  required double y1,
  required double x1,
}) =>
    BouteilleEnRayon(
      vin: MenuWine(
        id: id,
        name: nom,
        producer: producteur,
        wineType: type,
      ),
      boite: BoiteBouteille(ymin: y0, xmin: x0, ymax: y1, xmax: x1),
    );

void main() {
  group('V21 — Déduplication des facings supermarché', () {
    test('6 facings Rioja dans la même capture → 1 seule ancre centrée sur x=0.5', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      final xs = [0.40, 0.49, 0.58, 0.67, 0.76, 0.87];
      for (var i = 0; i < xs.length; i++) {
        tracker.integrerVinEnFlux(
          cid,
          _bouteille('r$i', 'Rioja', y0: 0.27, x0: xs[i], y1: 0.46, x1: xs[i] + 0.09),
        );
      }
      tracker.finaliserCaptureFlux(cid, nbVinsRecus: xs.length);

      expect(tracker.ancres, hasLength(1));
      // Le facing le plus proche de x=0.5 est [0.49..0.58] → centre 0.535 (et non 0.915).
      expect(tracker.ancres.first.centre.dx, closeTo(0.535, 0.03));
    });

    test('2 facings identiques Susana Balbo dans la même capture → 1 seule ancre', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(
        cid,
        _bouteille('s1', 'Susana Balbo', producteur: 'Susana Balbo', y0: 0.22, x0: 0.68, y1: 0.41, x1: 0.77),
      );
      tracker.integrerVinEnFlux(
        cid,
        _bouteille('s2', 'Susana Balbo', producteur: 'Susana Balbo', y0: 0.22, x0: 0.78, y1: 0.41, x1: 0.87),
      );
      tracker.finaliserCaptureFlux(cid, nbVinsRecus: 2);

      expect(tracker.ancres, hasLength(1));
      expect(tracker.ancres.first.centre.dx, closeTo(0.725, 0.03));
    });

    test('2 Bandol de producteurs distincts côte à côte restent 2 ancres distinctes', () {
      final tracker = TrackerArRayon();
      final cid = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(
        cid,
        _bouteille('b1', 'Bandol', producteur: 'Domaine Tempier', y0: 0.25, x0: 0.20, y1: 0.50, x1: 0.30),
      );
      tracker.integrerVinEnFlux(
        cid,
        _bouteille('b2', 'Bandol', producteur: 'Château Pradeaux', y0: 0.25, x0: 0.34, y1: 0.50, x1: 0.44),
      );
      tracker.finaliserCaptureFlux(cid, nbVinsRecus: 2);

      expect(tracker.ancres, hasLength(2));
    });
  });

  group('V21 — Garde recalage global sur noms génériques', () {
    test('un Malbec générique relu à dy=-0.50 ne téléporte pas les voisines', () {
      final tracker = TrackerArRayon();
      final cid1 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(
        cid1,
        _bouteille('v1', 'Valpolicella', producteur: 'Bolla', y0: 0.23, x0: 0.03, y1: 0.43, x1: 0.14),
      );
      tracker.integrerVinEnFlux(
        cid1,
        _bouteille('m1', 'Malbec', y0: 0.51, x0: 0.28, y1: 0.68, x1: 0.38),
      );
      tracker.finaliserCaptureFlux(cid1, nbVinsRecus: 2);

      final yBollaAvant = tracker.ancres
          .firstWhere((a) => a.bouteille.vin.name == 'Valpolicella')
          .centre
          .dy;

      final cid2 = tracker.demarrerCaptureZone();
      tracker.integrerVinEnFlux(
        cid2,
        _bouteille('m2', 'Malbec', y0: 0.01, x0: 0.30, y1: 0.16, x1: 0.40),
      );
      tracker.finaliserCaptureFlux(cid2, nbVinsRecus: 1);

      final bollaApres = tracker.ancres
          .where((a) => a.bouteille.vin.name == 'Valpolicella')
          .toList();
      expect(bollaApres, hasLength(1));
      expect(bollaApres.first.centre.dy, closeTo(yBollaAvant, 0.01));
    });
  });
}
