import 'dart:ui';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/scene_ar.dart';

/// Une main devant un rayon : elle glisse à [vitesse] largeurs d'écran par seconde, une image tous les quinzièmes.
class _Main {
  final TrackerArRayon tracker = TrackerArRayon();
  DateTime heure = DateTime.utc(2027);
  double x = 0;
  late EtatSuiviAr etat;
  static const _photo = Rect.fromLTRB(-0.167, 0, 1.167, 1);

  void aller(double vitesse, int ms, {bool Function(EtatSuiviAr)? jusqua}) {
    for (var t = 0; t < ms; t += 66) {
      heure = heure.add(const Duration(milliseconds: 66));
      x += vitesse * 120 * 0.066;
      etat = tracker.traiterTrameOptique(sceneAr(decalageX: -x.round()), heure);
      if (jusqua?.call(etat) ?? false) return;
    }
  }

  bool get veutUnePhoto => (etat.estStable || etat.enPassant) && !etat.zoneCouranteCouverte;

  /// Une photo de ce que montre l'écran, lue aussitôt.
  int photographier() {
    final id = tracker.demarrerCaptureZone(cadre: _photo);
    tracker
      ..patienter(250, maintenant: heure)
      ..finaliserCaptureFlux(id, nbVinsRecus: 5, maintenant: heure);
    return id;
  }
}

/// Un vin dont l'étiquette est au milieu de [x], en largeurs d'écran.
BouteilleEnRayon _vin(String domaine, String nom, double x, {double large = 0.16, int facings = 1, double haut = 0.5}) =>
    BouteilleEnRayon(
      vin: MenuWine(id: '$domaine $nom $x', name: nom, producer: domaine, wineType: 'red'),
      boite: BoiteBouteille(xmin: x - large / 2, ymin: 0.3, xmax: x + large / 2, ymax: 0.3 + haut),
      nbFacings: facings,
    );

void main() {
  group('La photo montre plus large que l’écran', () {
    for (final lue in [true, false]) {
      test('un vin ${lue ? 'lu' : 'vu'} dans sa marge garde sa bulle quand on y arrive', () {
        final m = _Main()..aller(0, 900);
        final parties = <String>[];
        m.tracker.onEvictionAncre = (nom, raison, _) => parties.add('$nom : $raison');
        final id = m.photographier();
        m.tracker.integrerVinEnFlux(id, _vin('Domaine Perrival', 'Bandol', 1.06),
            etiquette: lue ? const Offset(1.06, 0.55) : null);
        m
          ..aller(0.3, 1500)
          ..aller(0, 4000);
        expect(parties, isEmpty);
        expect(m.tracker.ancres.single.estVisible, isTrue);
        expect(m.tracker.ancres.single.centreEtiquette.dx, closeTo(1.06 - m.x / 120, 0.03));
      });
    }
  });

  for (final bord in [0.05, 0.95]) {
    test('à ${bord < 0.5 ? 'gauche' : 'droite'}, une bouteille hors de l’écran ne prend pas la bulle de sa voisine', () {
      final m = _Main()..aller(0, 900);
      final id = m.photographier();
      final dehors = bord < 0.5 ? bord - 0.11 : bord + 0.11;
      for (final (d, x) in [('Domaine Perrival', bord), ('Maison Lutrand', dehors)]) {
        m.tracker.integrerVinEnFlux(id, _vin(d, 'Bandol', x, large: 0.11, haut: 0.2), etiquette: Offset(x, 0.4));
      }
      expect({for (final a in m.tracker.ancres) a.bouteille.vin.producer: a.centreEtiquette.dx.toStringAsFixed(2)},
          {'Domaine Perrival': bord.toStringAsFixed(2), 'Maison Lutrand': dehors.toStringAsFixed(2)});
    });
  }

  group('Le même vin à deux endroits du rayon', () {
    int bulles(double x, {bool lue = true, String domaine = 'Domaine Perrival', int facings = 1}) {
      final m = _Main()..aller(0, 900);
      final id = m.photographier();
      for (final (d, c) in [('Domaine Perrival', 0.2), (domaine, x)]) {
        m.tracker.integrerVinEnFlux(id, _vin(d, 'Bandol', c, large: 0.1, facings: facings),
            etiquette: lue ? Offset(c, 0.55) : null);
      }
      return m.tracker.ancres.length;
    }

    test('deux étiquettes lues, loin l’une de l’autre : deux bulles', () => expect(bulles(0.5), 2));
    test('deux bouteilles côte à côte : une seule', () => expect(bulles(0.31), 1));
    test('les deux bouts d’une même rangée : une seule', () => expect(bulles(0.5, facings: 3), 1));
    test('l’IA qui les place à peu près parle de la même', () => expect(bulles(0.5, lue: false), 1));
    test('deux maisons voisines de la même appellation : deux bulles',
        () => expect(bulles(0.31, domaine: 'Maison Lutrand'), 2));

    // Trois bouteilles qui se touchent ; celle du milieu s'est mal lue.
    List<String> rangee({String? milieu, bool enRoute = false, int? annee, double? prix}) {
      final m = _Main()..aller(0, 900);
      final id = m.photographier();
      if (enRoute) {
        final boite = _vin('', '', 0.31, large: 0.1).boite!;
        m.tracker.marquerALire(id, [(boite: boite, etiquette: const Offset(0.31, 0.55))]);
      }
      void lire(String domaine, double x, {int? annee, double? prix}) {
        final b = _vin(domaine, 'Bandol', x, large: 0.1);
        m.tracker.integrerVinEnFlux(id, b.copyWith(vin: b.vin.copyWith(vintage: annee, bottlePrice: prix)),
            etiquette: Offset(x, 0.55));
      }

      if (milieu != null) lire(milieu, 0.31);
      lire('Domaine Perrival', 0.2, annee: annee == null ? null : 2018, prix: prix == null ? null : 12);
      lire('Domaine Perrival', 0.41, annee: annee, prix: prix);
      return [for (final a in m.tracker.ancres) a.bouteille.vin.producer]..sort();
    }

    test('la bouteille du milieu pas reconnue : la rangée n’a qu’une bulle', () => expect(rangee(), hasLength(1)));
    test('un autre vin au milieu : chacun garde la sienne',
        () => expect(rangee(milieu: 'Maison Lutrand'), ['Domaine Perrival', 'Domaine Perrival', 'Maison Lutrand']));
    test('celle du milieu attend encore son nom : on ne réunit rien', () => expect(rangee(enRoute: true), hasLength(2)));
    test('deux années, ou deux prix : deux vins', () {
      expect(rangee(annee: 2020), hasLength(2));
      expect(rangee(prix: 19), hasLength(2));
      expect(rangee(annee: 2018, prix: 12), hasLength(1));
    });
    test('celle qui reste apprend le prix et l’année que l’autre avait lus', () {
      final m = _Main()..aller(0, 900);
      final id = m.photographier();
      final a = _vin('Domaine Perrival', 'Bandol', 0.2, large: 0.1), b = _vin('Domaine Perrival', 'Bandol', 0.41, large: 0.1);
      m.tracker
        ..integrerVinEnFlux(id, a, etiquette: const Offset(0.2, 0.55))
        ..integrerVinEnFlux(id, b.copyWith(vin: b.vin.copyWith(vintage: 2019, bottlePrice: 24.5)),
            etiquette: const Offset(0.41, 0.55));
      final v = m.tracker.ancres.single.bouteille.vin;
      expect((v.id, v.vintage, v.bottlePrice), (a.vin.id, 2019, 24.5));
    });

    test('la rangée commence hors de l’écran : la bulle qui reste est celle qu’on voit', () {
      final m = _Main()..aller(0, 900);
      final id = m.photographier();
      for (final x in [-0.1, 0.11]) {
        m.tracker.integrerVinEnFlux(id, _vin('Domaine Perrival', 'Bandol', x, large: 0.1), etiquette: Offset(x, 0.55));
      }
      expect(m.tracker.ancres.single.centreEtiquette.dx, closeTo(0.11, 0.01));
    });

    test('la réponse du milieu arrivée, la photo finit de réunir la rangée', () {
      final m = _Main()..aller(0, 900);
      final id = m.tracker.demarrerCaptureZone(cadre: _Main._photo);
      m.tracker.marquerALire(id, [(boite: _vin('', '', 0.31, large: 0.1).boite!, etiquette: const Offset(0.31, 0.55))]);
      for (final x in [0.2, 0.41]) {
        m.tracker.integrerVinEnFlux(id, _vin('Domaine Perrival', 'Bandol', x, large: 0.1), etiquette: Offset(x, 0.55));
      }
      expect(m.tracker.ancres, hasLength(2));
      final premiere = m.tracker.ancres.first.bouteille.vin.id;
      m.tracker.finaliserCaptureFlux(id, nbVinsRecus: 3, maintenant: m.heure);
      expect(m.tracker.ancres.single.bouteille.vin.id, premiere, reason: 'celle qu’on voyait déjà reste');
    });
  });

  group('Photographier en marchant', () {
    test('une main qui glisse assez lentement pour la pose de l’appareil est photographiée sans s’arrêter', () {
      final m = _Main()..tracker.vitesseLisible = 0.65;
      m.aller(0.45, 1500, jusqua: (e) => e.enPassant);
      expect(m.etat.enPassant, isTrue);
      expect(m.etat.estStable, isFalse);
      expect(m.etat.vitesse, closeTo(0.45, 0.12));
      expect(m.etat.tropVite, isFalse);
    });

    test('à la pose d’un appareil laissé seul, la même main va trop vite : on le dit, on ne photographie pas du flou', () {
      final m = _Main();
      var photos = 0, conseils = 0;
      m.aller(0.45, 3000, jusqua: (e) {
        if (e.enPassant) photos++;
        if (e.tropVite) conseils++;
        return false;
      });
      expect(photos, 0);
      expect(conseils, greaterThan(15));
      m.aller(0, 1500, jusqua: (e) => m.veutUnePhoto);
      expect(m.veutUnePhoto, isTrue, reason: 'elle s’arrête : la photo part');
      expect(m.etat.tropVite, isFalse);
    });

    test('tout le long du rayon, une photo par nouveau morceau, pas deux du même', () {
      final m = _Main()..tracker.vitesseLisible = 0.65;
      final prises = <double>[];
      for (var t = 0; t < 6000; t += 66) {
        m.aller(0.45, 66);
        if (!m.veutUnePhoto) continue;
        prises.add(m.x / 120);
        m.photographier();
      }
      // 2,7 largeurs d'écran parcourues, chaque photo en montre 1,33.
      expect(prises.length, inInclusiveRange(3, 5), reason: '$prises');
      for (var i = 1; i < prises.length; i++) {
        expect(prises[i] - prises[i - 1], inInclusiveRange(0.35, 1.2), reason: '$prises');
      }
    });

    test('la photo prise en marchant est refaite quand la main se pose, une fois', () {
      final m = _Main()..tracker.vitesseLisible = 0.65;
      m.aller(0.5, 2000, jusqua: (_) => m.veutUnePhoto);
      final id = m.photographier();
      expect(m.tracker.vitesseDe(id), greaterThan(0.33));
      m.aller(0.5, 200);
      expect(m.etat.zoneCouranteCouverte, isTrue, reason: 'en marchant, elle suffit');
      m.aller(0, 1500, jusqua: (_) => m.veutUnePhoto);
      expect(m.veutUnePhoto, isTrue, reason: 'posée, on y lira les petites lignes');
      m.photographier();
      m.aller(0, 3000);
      expect(m.etat.zoneCouranteCouverte, isTrue);
    });
  });

  group('Une étiquette restée illisible', () {
    const boite = BoiteBouteille(xmin: 0.42, ymin: 0.3, xmax: 0.58, ymax: 0.8);
    void ratee(_Main m, int photo, {bool placeVide = false}) => m.tracker.marquerALire(
          photo,
          [(boite: boite, etiquette: const Offset(0.5, 0.55))],
          enLecture: false,
          sansSecondEssai: placeVide,
        );

    test('a droit à un second essai un peu plus tard, pas à un troisième', () {
      final m = _Main()..aller(0, 900);
      ratee(m, m.photographier());
      m.aller(0, 1000);
      expect(m.etat.zoneCouranteCouverte, isTrue, reason: 'pas tout de suite');
      m.aller(0, 1500);
      expect(m.etat.zoneCouranteCouverte, isFalse);
      expect(m.veutUnePhoto, isTrue);

      final id = m.photographier();
      m.aller(0, 1200);
      expect(m.etat.zoneCouranteCouverte, isTrue, reason: 'sa photo vient de partir, une seule suffit');
      expect(m.tracker.marqueA(id, const Offset(0.5, 0.55), 0.16)?.aRetenter, isTrue);
      m.tracker.marquerALire(id, [(boite: boite, etiquette: const Offset(0.5, 0.55))]);
      m.aller(0, 2500);
      expect(m.etat.zoneCouranteCouverte, isTrue, reason: 'on est en train de la lire');
      ratee(m, id);
      m.aller(0, 4000);
      expect(m.etat.zoneCouranteCouverte, isTrue, reason: 'personne ne la lira d’ici');
    });

    test('que la seconde photo ne voit même pas : on n’insiste pas', () {
      final m = _Main()..aller(0, 900);
      ratee(m, m.photographier());
      m.aller(0, 2500, jusqua: (_) => m.veutUnePhoto);
      expect(m.veutUnePhoto, isTrue);
      m.photographier();
      m.aller(0, 9000, jusqua: (_) => m.veutUnePhoto);
      expect(m.veutUnePhoto, isFalse);
    });

    test('une place vide n’en a pas besoin', () {
      final m = _Main()..aller(0, 900);
      ratee(m, m.photographier(), placeVide: true);
      m.aller(0, 4000);
      expect(m.etat.zoneCouranteCouverte, isTrue);
    });

    test('sur une photo abandonnée : sa marque s’en va aussitôt, sans attendre l’image suivante', () {
      final m = _Main()..aller(0, 900);
      final id = m.tracker.demarrerCaptureZone(cadre: _Main._photo);
      m.tracker.marquerALire(id, [(boite: boite, etiquette: const Offset(0.5, 0.55))]);
      expect(m.tracker.masques, hasLength(1));
      m.tracker.annulerCaptureZone(id);
      expect(m.tracker.masques, isEmpty);
    });

    test('et s’efface si ce n’en était pas une', () {
      final m = _Main()..aller(0, 900);
      final id = m.photographier();
      ratee(m, id);
      m.aller(0, 200);
      expect(m.etat.aLire, hasLength(1));
      m.tracker.effacer(id, const Offset(0.5, 0.55));
      expect(m.tracker.marqueA(id, const Offset(0.5, 0.55), 0.16), isNull);
      m.aller(0, 200);
      expect(m.etat.aLire, isEmpty);
    });
  });
}
