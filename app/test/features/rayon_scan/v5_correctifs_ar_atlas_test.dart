import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:chatmelier/features/atlas/domain/atlas_aggregator.dart';
import 'package:chatmelier/features/cellar/domain/terroir_geo_data.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/menu_scan/domain/cellar_bridge.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/tuileur_photo_rayon.dart';
import 'package:chatmelier/shared/utils/pays.dart';

BouteilleEnRayon _bouteille(
  String id,
  String nom, {
  String prod = '',
  String type = 'white',
  int? vintage,
  double? prix,
  required BoiteBouteille boite,
}) {
  return BouteilleEnRayon(
    vin: MenuWine(
      id: id,
      name: nom,
      producer: prod,
      vintage: vintage,
      wineType: type,
      bottlePrice: prix,
    ),
    boite: boite,
  );
}

Uint8List _grilleTexturee({int decalX = 0, int decalY = 0}) {
  final out = Uint8List(TrackerArRayon.grilleW * TrackerArRayon.grilleH);
  for (var y = 0; y < TrackerArRayon.grilleH; y++) {
    for (var x = 0; x < TrackerArRayon.grilleW; x++) {
      final sx = x - decalX;
      final sy = y - decalY;
      // Motifs lisses multi-échelles (bouteilles + étiquettes réalistes pour corrélation NCC)
      final wave = 128 +
          58 * math.sin(sx * 0.24) * math.cos(sy * 0.17) +
          42 * math.cos((sx + sy) * 0.13) +
          24 * math.sin(sx * 0.41 - sy * 0.29);
      out[y * TrackerArRayon.grilleW + x] = wave.round().clamp(0, 255);
    }
  }
  return out;
}

void main() {
  group('TuileurPhotoRayon — tuilage adaptatif et déduplication spatiale', () {
    test('garde 1 seule image entière quand une seule étagère est au centre (table/mur vides)', () {
      final im = img.Image(width: 1200, height: 2200);
      img.fill(im, color: img.ColorRgb8(210, 205, 198));
      // Bouteilles riches en détails uniquement dans la bande centrale [38%..62%]
      for (var y = 840; y < 1360; y += 6) {
        for (var x = 150; x < 1050; x += 6) {
          final v = ((x * 7 + y * 13) % 2 == 0) ? 20 : 235;
          im.setPixelRgb(x, y, v, v, v);
        }
      }
      final plan = TuileurPhotoRayon.planDeBandesAdaptatif(im, maxBandes: 3);
      expect(plan.length, 1);
      expect(plan.first, (0.0, 1.0));
    });

    test('conserve un découpage multi-bandes sur un vrai rayon rempli de haut en bas', () {
      final im = img.Image(width: 1500, height: 2600);
      for (var y = 0; y < im.height; y++) {
        for (var x = 0; x < im.width; x++) {
          final v = ((x ~/ 8 + y ~/ 8) % 2 == 0) ? 25 : 230;
          im.setPixelRgb(x, y, v, v, v);
        }
      }
      final plan = TuileurPhotoRayon.planDeBandesAdaptatif(im, maxBandes: 3);
      expect(plan.length, greaterThanOrEqualTo(2));
    });

    test('fusionne 2 détections sur la même bouteille même si les noms diffèrent (cas Fixin)', () {
      final b1 = _bouteille(
        'b1',
        'Fixin',
        prod: '',
        type: 'white',
        boite: const BoiteBouteille(ymin: 0.36, xmin: 0.78, ymax: 0.52, xmax: 0.88),
      );
      final b2 = _bouteille(
        'b2',
        "Fixin Blanc d'Argile",
        prod: 'Domaine Huguenot',
        type: 'white',
        vintage: 2022,
        boite: const BoiteBouteille(ymin: 0.44, xmin: 0.77, ymax: 0.66, xmax: 0.89),
      );

      final res = TuileurPhotoRayon.dedupliquer([b1, b2]);
      expect(res.length, 1);
      expect(res.first.vin.producer, 'Domaine Huguenot');
    });
  });

  group('TrackerArRayon — stabilité main levée, glissement et zéro fantôme', () {
    test('atteint estStable malgré le micro-tremblement naturel main levée', () {
      final tracker = TrackerArRayon();
      final g0 = _grilleTexturee();
      var t = DateTime(2026, 12, 26, 18, 0, 0);

      EtatSuiviAr? dernier;
      for (var i = 0; i < 6; i++) {
        // Micro-tremblement gyro 0,15 rad/s (bien sous le seuil de rotation volontaire 0,42 rad/s)
        tracker.integrerGyroscope(omegaX: 0.12, omegaY: -0.10, maintenant: t);
        dernier = tracker.traiterTrameOptique(g0, t);
        t = t.add(const Duration(milliseconds: 70));
      }
      expect(dernier, isNotNull);
      expect(dernier!.estStable, isTrue);
    });

    test('libère zoneCentraleDejaCouverte dès qu\'on se décale de ~32 % vers de nouvelles bouteilles', () {
      final tracker = TrackerArRayon();
      final id = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(id, [
        _bouteille(
          'w1',
          "Perles d'Or",
          prod: 'Thevenot-Le Brun',
          boite: const BoiteBouteille(ymin: 0.45, xmin: 0.25, ymax: 0.85, xmax: 0.38),
        ),
      ]);
      expect(tracker.zoneCentraleDejaCouverte(), isTrue);

      // Décale la scène vers la droite (utilisateur pivote à gauche pour voir 2 nouvelles bouteilles)
      final g0 = _grilleTexturee(decalX: 0);
      var t = DateTime(2026, 12, 26, 18, 1, 0);
      tracker.traiterTrameOptique(g0, t);
      for (var k = 1; k <= 4; k++) {
        t = t.add(const Duration(milliseconds: 80));
        tracker.traiterTrameOptique(_grilleTexturee(decalX: k * 9), t);
      }
      expect(tracker.zoneCentraleDejaCouverte(), isFalse);
    });

    test('le même vin relu plus haut ne fait pas de doublon, et la carte garde sa voisine à sa place', () {
      final tracker = TrackerArRayon();
      final id1 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(id1, [
        _bouteille(
          'p1',
          "Perles d'Or",
          prod: 'Domaine Thevenot-Le Brun',
          type: 'white',
          boite: const BoiteBouteille(ymin: 0.86, xmin: 0.20, ymax: 1.18, xmax: 0.32),
        ),
        _bouteille(
          'p2',
          'QM Alvarinho',
          prod: 'Quintas de Melgaço',
          type: 'white',
          boite: const BoiteBouteille(ymin: 0.84, xmin: 0.36, ymax: 1.16, xmax: 0.48),
        ),
      ]);
      expect(tracker.ancres.length, 2);

      // Nouvelle lecture de Perles d'Or à sa vraie position (dy = -0,42 plus haut !)
      final id2 = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(id2, [
        _bouteille(
          'p1_new',
          "Perles d'Or",
          prod: 'Domaine Thevenot-Le Brun',
          type: 'white',
          boite: const BoiteBouteille(ymin: 0.44, xmin: 0.20, ymax: 0.76, xmax: 0.32),
        ),
      ]);

      // 1. Zéro doublon de Perles d'Or
      expect(tracker.ancres.length, 2);
      // 2. La carte ne dérive plus : relire un vin ailleurs ne déplace pas les autres.
      final qm = tracker.ancres.firstWhere((a) => a.bouteille.vin.name == 'QM Alvarinho');
      expect(qm.ymin, closeTo(0.84, 0.01));
      final perles = tracker.ancres.firstWhere((a) => a.bouteille.vin.name == "Perles d'Or");
      expect(perles.ymin, closeTo(0.44, 0.01));
    });

    test('ne fusionne pas deux couleurs différentes de la même cuvée côte à côte', () {
      final tracker = TrackerArRayon();
      final id = tracker.demarrerCaptureZone();
      tracker.integrerResultatCapture(id, [
        _bouteille(
          'c1',
          'Comtesse de Saint Martin',
          prod: 'Château de Saint-Martin',
          type: 'rose',
          vintage: 2024,
          boite: const BoiteBouteille(ymin: 0.45, xmin: 0.48, ymax: 0.85, xmax: 0.60),
        ),
        _bouteille(
          'c2',
          'Comtesse de Saint Martin',
          prod: 'Château de Saint-Martin',
          type: 'white',
          vintage: 2021,
          boite: const BoiteBouteille(ymin: 0.45, xmin: 0.62, ymax: 0.85, xmax: 0.74),
        ),
      ]);
      expect(tracker.ancres.length, 2);
    });
  });

  group('CellarBridgeEngine — respect strict de la couleur', () {
    test('ne lie pas un vin lu rouge à une bouteille blanche de même nom en cave', () {
      const contexte = ContexteDeCave(
        cave: [
          VinDeMaCave(
            nom: 'Comtesse de Saint Martin',
            producteur: 'Château de Saint-Martin',
            millesime: 2021,
            couleur: 'white',
          ),
        ],
      );
      const vinRouge = MenuWine(
        id: 'v_r',
        name: 'Comtesse de Saint Martin',
        producer: 'Château de Saint-Martin',
        vintage: 2021,
        wineType: 'red',
      );
      const vinBlanc = MenuWine(
        id: 'v_w',
        name: 'Comtesse de Saint Martin',
        producer: 'Château de Saint-Martin',
        vintage: 2021,
        wineType: 'white',
      );

      final lies = CellarBridgeEngine.lier(const [vinRouge, vinBlanc], contexte);
      expect(lies[0].pontDeCave, isNull);
      expect(lies[1].pontDeCave?.type, TypeDeLien.enCave);
    });
  });

  group('Pays & Mon Atlas — codes ISO-2 et zoom Argentine', () {
    test('Pays.nom résout les codes ISO-2 comme AR, FR, GB-SCT', () {
      expect(Pays.code('AR'), 'AR');
      expect(Pays.nom('AR', 'fr'), 'Argentine');
      expect(Pays.nom('AR', 'en'), 'Argentina');
      expect(Pays.nom('FR', 'fr'), 'France');
      expect(Pays.nom('GB-SCT', 'fr'), 'Écosse');
    });

    test('El Esteco (Salta, Argentine) reste visible au niveau AOP avec nom Argentine', () {
      final geo = TerroirGeoResolver.trouver(
        country: 'Argentine',
        region: 'Salta',
        appellation: 'Cafayate',
        producer: 'El Esteco',
        wineName: 'Don David',
      );
      expect(geo?.id, 'argentina_salta');

      final snap = AtlasAggregator.construire(
        bottles: const [],
        tastings: [
          TastingEntry(
            id: 't1',
            wineId: 'w_ar',
            consumedAt: DateTime(2026, 12, 1),
            rating: 7.5,
            wineName: 'Don David Malbec',
            producer: 'El Esteco',
            country: 'Argentine',
            region: 'Salta',
            wineType: 'red',
          ),
        ],
      );

      expect(snap.pays['AR']?.nom, 'Argentine');
      expect(snap.appellations.containsKey('geo:argentina_salta'), isTrue);
      expect(snap.polygonesHorsEu.containsKey('geo:argentina_salta'), isTrue);
    });

    test('un vin hors Europe avec région connue sans fiche TerroirGeo crée quand même une AOP de repli', () {
      final snap = AtlasAggregator.construire(
        bottles: const [],
        tastings: [
          TastingEntry(
            id: 't2',
            wineId: 'w_cl',
            consumedAt: DateTime(2026, 12, 2),
            rating: 8.0,
            wineName: 'Reserva Especial',
            producer: 'Vina Casablanca',
            country: 'Chili',
            region: 'Casablanca Valley',
            appellation: 'Casablanca',
            wineType: 'white',
          ),
        ],
      );
      expect(snap.pays['CL']?.nom, 'Chili');
      expect(snap.appellations.isNotEmpty, isTrue);
      expect(snap.polygonesHorsEu.isNotEmpty, isTrue);
    });
  });
}
