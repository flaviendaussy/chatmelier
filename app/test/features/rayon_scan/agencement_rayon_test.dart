import 'dart:math' as math;
import 'dart:ui';

import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/agencement_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/photo_rayon_ar.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/rayon_synthetique.dart';

VinDuFauxRayon _v(List<String> e, List<String> r, {int n = 1}) => (etiquette: e, rail: r, facings: n);

final etageres = [
  [
    _v(['TRIVENTO', 'RESERVE', 'MALBEC', 'MENDOZA 2023'], ['Trivento Reserve Malbec 75cl', '£8.50'], n: 3),
    _v(['CATENA', 'HIGH MOUNTAIN VINES', 'MALBEC', '2022'], ['Catena Malbec 75cl', '£13.00'], n: 2),
    _v(['CAMPO VIEJO', 'RIOJA', 'TEMPRANILLO'], ['Campo Viejo Rioja', '£9.00'], n: 2),
    _v(['BAROSSA INK', 'SHIRAZ', '2021'], ['Barossa Ink Shiraz', '£11.50']),
  ],
  [
    _v(['CASILLERO', 'DEL DIABLO', 'MERLOT'], ['Casillero del Diablo Merlot', '£7.25'], n: 2),
    _v(['CHATEAU', 'LA ROUVIERE', 'BANDOL', '2019'], ['Chateau La Rouviere', '£24.00']),
    _v(['PORTA 6', 'LISBOA'], ['Porta 6 75cl', '£10.00'], n: 3),
    _v(['19 CRIMES', 'RED BLEND', 'AUSTRALIA'], ['19 Crimes Red', '£9.75'], n: 2),
  ],
  [
    _v(['CHATEAU', 'PESQUIE', 'VENTOUX', 'TERRASSES'], ['Chateau Pesquie Ventoux', '£12.00'], n: 2),
    _v(['VIEUX TELEGRAPHE', 'CHATEAUNEUF DU PAPE'], ['Vieux Telegraphe', '£52.00']),
    _v(['GUIGAL', 'COTES DU RHONE', '2020'], ['Guigal Cotes du Rhone', '£12.50'], n: 4),
  ],
];

void main() {
  group('Ranger le texte d’un rayon', () {
    final rayon = FauxRayon(etageres);
    final vues = AgencementRayon.ranger(rayon.lignes, rayon.photo);

    test('une étiquette par vin, avec toutes ses lignes et rien de la voisine', () {
      expect(vues, hasLength(11));
      for (final v in etageres.expand((e) => e)) {
        final trouvees = vues.where((x) => x.texte == v.etiquette.join(' '));
        expect(trouvees, hasLength(1), reason: '${v.etiquette} parmi ${[for (final x in vues) x.texte]}');
        expect(trouvees.single.nbFacings, v.facings, reason: v.etiquette.first);
      }
    });

    test('chaque vin a son prix, pas celui d’à côté', () {
      for (final v in etageres.expand((e) => e)) {
        final vue = vues.singleWhere((x) => x.texte == v.etiquette.join(' '));
        expect(vue.textePrix, contains(v.rail.last), reason: v.etiquette.first);
        expect(vue.textePrix, contains(v.rail.first), reason: v.etiquette.first);
      }
    });

    test('d’une rangée de bouteilles identiques, celle du milieu de l’écran porte la bulle', () {
      for (final v in vues.where((v) => v.nbFacings > 1)) {
        final places = [
          for (final b in rayon.verite)
            if (v.texte.startsWith(b.nom) && (b.y - v.cadre.center.dy).abs() < 0.03 && (b.x - v.cadre.center.dx).abs() < 0.3)
              (b.x - 0.5).abs(),
        ];
        expect(places, hasLength(v.nbFacings), reason: v.texte);
        expect((v.cadre.center.dx - 0.5).abs(), closeTo(places.reduce((a, b) => a < b ? a : b), 0.02), reason: v.texte);
      }
    });

    test('la bouteille entoure l’étiquette et s’arrête au rail', () {
      for (final v in vues) {
        expect(v.bouteille.contains(v.cadre.center), isTrue);
        expect(v.bouteille.top, lessThan(v.cadre.top));
        expect(v.bouteille.bottom, lessThanOrEqualTo(v.cadrePrix!.top + 0.002));
      }
    });
  });

  group('Un vrai rayon a plus que des bouteilles', () {
    /// Une étagère de cinq vins ; [autres] : ce que le magasin y ajoute.
    List<EtiquetteVue> ranger({
      List<String> railDuMilieu = const ['Maison Lutrand Chablis', '£14.00'],
      List<String> duMilieu = const ['MAISON LUTRAND', 'CHABLIS', 'PREMIER CRU', 'MIS EN BOUTEILLE'],
      void Function(FauxRayon)? autres,
    }) {
      final r = FauxRayon([
        [
          _v(['TRIVENTO', 'RESERVE', 'MALBEC', 'BODEGA Y VINEDOS'], ['Trivento Reserve Malbec', '£8.50'], n: 2),
          _v(['CATENA', 'HIGH MOUNTAIN VINES', 'MALBEC', 'BODEGA Y VINEDOS'], ['Catena Malbec', '£13.00'], n: 2),
          _v(duMilieu, railDuMilieu),
          _v(['CAMPO VIEJO', 'RIOJA', 'TEMPRANILLO', 'BODEGA Y VINEDOS'], ['Campo Viejo Rioja', '£9.00'], n: 2),
          _v(['BAROSSA INK', 'SHIRAZ', '2021', 'GRANT BURGE WINES'], ['Barossa Ink Shiraz', '£11.50'], n: 2),
        ],
      ]);
      autres?.call(r);
      return AgencementRayon.ranger(r.lignes, r.photo);
    }

    // La bouteille du milieu, le bout vide de l'étagère et sa planche, en centimètres.
    const milieu = 5 + 4 * 8.2 + 2 * 0.6, bout = 90.0, bois = 32.0;

    Set<String> bouteilles(List<EtiquetteVue> vues) => {for (final v in vues) v.lignes.first.texte};
    const attendues = {'TRIVENTO', 'CATENA', 'MAISON LUTRAND', 'CAMPO VIEJO', 'BAROSSA INK'};

    test('une bouteille reposée au mauvais endroit : le nom d’en dessous ne sert pas, et son prix est un doute', () {
      const r = PhotoRayonAr(id: 1, largeur: 3072, hauteur: 4096);
      final bonne = ranger().singleWhere((v) => v.texte.startsWith('MAISON')).versColonne(r);
      expect(bonne.prix.prix, 14.0);
      expect(bonne.prix.sur, isTrue);
      expect(bonne.texte, endsWith('maison lutrand chablis'), reason: 'le nom de l’étiquette de prix complète');
      final autre = ranger(railDuMilieu: ['Domaine Perrival Fleurie', '£14.00'])
          .singleWhere((v) => v.texte.startsWith('MAISON'))
          .versColonne(r);
      expect(autre.texte.toLowerCase(), isNot(contains('perrival')));
      expect(autre.prix.prix, 14.0);
      expect(autre.prix.sur, isFalse);
    });

    test('chaque bouteille d’une rangée a sa place', () {
      for (final v in ranger()) {
        expect(v.places, hasLength(v.texte.startsWith('MAISON') ? 1 : 2), reason: v.texte);
        expect(v.places.first, v.cadre.center, reason: 'la bulle est sur la première');
        if (v.places.length == 2) {
          expect((v.places[0].dx - v.places[1].dx).abs(), closeTo(0.082, 0.006), reason: v.texte);
          expect(v.places[0].dy, closeTo(v.places[1].dy, 0.01), reason: v.texte);
        }
      }
    });

    test('une étiquette de prix dont le prix n’est pas lu n’est pas une bouteille', () {
      final vues = ranger(railDuMilieu: const [], autres: (r) {
        r
          ..ecrire('Lutrand Chablis 1er', milieu - 0.4, bois + 1.6, 0.6)
          ..ecrire('Perrival Fleurie', bout, bois + 1.6, 0.6);
      });
      final lues = [for (final v in vues) if (!v.muette) v];
      expect(bouteilles(lues), attendues);
      expect(lues, hasLength(5));
      expect(lues.singleWhere((v) => v.texte.startsWith('MAISON')).cadre.bottom * 133.3, lessThan(bois));
    });

    test('une fiche de dégustation et les écriteaux du magasin non plus', () {
      final vues = ranger(autres: (r) {
        r
          ..ecrire('Maison Lutrand Chablis', milieu, bois + 8.3, 0.9)
          ..ecrire('Tasting Notes', milieu, bois + 9.8, 0.5)
          ..ecrire('Green apple and a long finish', milieu, bois + 10.6, 0.4)
          ..ecrire('Grape Varieties', milieu, bois + 11.4, 0.5)
          ..ecrire('Gone for now', bout, bois - 9, 1.2)
          ..ecrire('Discover exciting new beers, wines', bout, bois - 7, 0.5)
          ..ecrire('and spirits you won t find in our shops', bout, bois - 6.2, 0.5)
          ..ecrire('with delivery to your store or door', bout, bois - 5.4, 0.5);
      });
      final lues = [for (final v in vues) if (!v.muette) v];
      expect(bouteilles(lues), attendues);
      expect(lues, hasLength(5));
    });

    test('ni un écriteau que le bord de la photo coupe', () {
      final vues = ranger(autres: (r) {
        r
          ..ecrire('R\u2019S CHOICE', 97, bois - 9, 1.1)
          ..ecrire('Cotes Villages Perrival', 97, bois - 7.6, 0.8);
      });
      expect(bouteilles([for (final v in vues) if (!v.muette) v]), attendues);
    });

    test('ni une ligne que le lecteur de texte a rendue sans largeur', () {
      final vues = ranger(autres: (r) => r
        ..ecrire('GRAND RESERVE', bout, bois - 8, 1, w: 0)
        ..ecrire('Mis en bouteille', bout, bois - 6, 0, w: 4));
      expect(bouteilles([for (final v in vues) if (!v.muette) v]), attendues);
      expect(vues.every((v) => v.cadre.isFinite && v.bouteille.isFinite), isTrue);
    });

    test('ni une fiche dont on ne connaît pas les titres', () {
      final vues = ranger(autres: (r) {
        r
          ..ecrire('Domaine Perrival Fleurie', bout, bois + 7.2, 0.7)
          ..ecrire('Fruits rouges, finale souple', bout, bois + 8.4, 0.4);
      });
      expect(bouteilles([for (final v in vues) if (!v.muette) v]), attendues);
    });

    test('seule la collerette est lisible : la bulle se pose quand même à la hauteur des étiquettes', () {
      final vues = ranger(duMilieu: const ['LUTRAND'], autres: (r) {
        r
          ..lignes.removeWhere((l) => l.texte == 'LUTRAND')
          ..ecrire('LUTRAND', milieu, bois - 21, 0.8);
      });
      final v = vues.singleWhere((v) => v.texte == 'LUTRAND');
      // Une étiquette va de 13 à 4 cm au-dessus de la planche ; la photo montre 133 cm de haut.
      expect(v.cadre.center.dy * 133.3, inInclusiveRange(bois - 13, bois - 4));
      expect(v.prix?.prix, 14.0);
    });
  });

  group('Un magasin qui accroche ses prix au-dessus des bouteilles', () {
    // Une seule étiquette par rangée, deux fois plus large qu'une bouteille, pendue à l'étagère supérieure. Sous la
    // dernière rangée, celles de vins qu'on ne voit pas.
    const rangees = [
      [('CORTE AURELIO', 'NERO D AVOLA', "Nero d'Avola Sicilia", '5.99'), ('VILLA ROSSA', 'PRIMITIVO', 'Primitivo Puglia', '6.59')],
      [('BONOT', 'PINOT NOIR', 'Pinot Noir France', '5.49'), ('CIMAROSA', 'MERLOT', 'Merlot Chile', '4.99')],
      [('CEPA LEBREL', 'RIOJA', 'Rioja Crianza', '5.79'), ('SPIOY', 'PINOTAGE', 'Pinotage', '4.09')],
    ];
    FauxRayon rayon({double hautDuNom = 0.9}) {
      final r = FauxRayon([
        for (final e in rangees) [for (final v in e) _v([v.$1, v.$2], const [], n: 4)],
      ]);
      void rail(int etagere, int i, String nom, String prix) {
        final x = 5.0 + i * (4 * 8.2 + 0.6) + 12.3, y = 32.0 + (etagere - 1) * 40 + 1.2;
        r.ecrire(nom, x - 4, y, hautDuNom, w: 9);
        r.ecrire('75cl 1L = £9.99', x - 4, y + 1.3, 0.5, w: 5);
        r.ecrire(prix, x + 5, y + 0.6, 1.8, w: 4.5);
      }

      for (final (e, l) in rangees.indexed) {
        for (final (i, v) in l.indexed) {
          if (e > 0) rail(e, i, v.$3, v.$4);
        }
      }
      rail(3, 0, 'Chardonnay Australia', '3.99');
      rail(3, 1, 'Malbec Argentina', '7.99');
      return r;
    }

    String? prixDe(List<EtiquetteVue> vues, String nom) {
      final v = vues.where((v) => v.texte.startsWith(nom));
      expect(v, hasLength(1), reason: '$nom parmi ${[for (final x in vues) x.texte]}');
      return v.single.cadrePrix == null ? null : v.single.textePrix;
    }

    test('les noms, écrits des deux côtés, disent lequel est le sien', () {
      final r = rayon();
      final (:etiquettes, :sens) = AgencementRayon.lire(r.lignes, r.photo);
      expect(sens, SensDesPrix.dessus);
      for (final v in rangees.skip(1).expand((l) => l)) {
        expect(prixDe(etiquettes, v.$1), allOf(contains(v.$3), contains(v.$4)), reason: v.$1);
      }
      for (final v in etiquettes.where((v) => v.cadrePrix != null)) {
        expect(v.textePrix, isNot(anyOf(contains('3.99'), contains('7.99'))), reason: v.texte);
      }
    });

    test('un nom écrit presque aussi gros que le prix reste celui de l’étiquette de prix', () {
      for (final h in [0.5, 0.9, 1.1]) {
        final r = rayon(hautDuNom: h);
        final (:etiquettes, :sens) = AgencementRayon.lire(r.lignes, r.photo);
        expect(sens, SensDesPrix.dessus, reason: '$h cm');
        expect(etiquettes, hasLength(6), reason: '$h cm : ${[for (final v in etiquettes) v.texte]}');
      }
    });

    test('un prix dont plusieurs morceaux n’ont vu que la fin est celui qu’un autre a vu entier', () {
      final r = rayon();
      final entier = r.lignes.singleWhere((l) => l.texte == '5.49'), large = (entier.xmax - entier.xmin) * 0.7;
      LigneOcrAr lu(String t, double xmin) => LigneOcrAr(texte: t, ymin: entier.ymin, ymax: entier.ymax, xmin: xmin, xmax: entier.xmax);
      r.lignes
        ..remove(entier)
        ..addAll([lu('15.49', entier.xmin), lu('5.49', entier.xmax - large), lu('5.49', entier.xmax - large)]);
      final vues = AgencementRayon.lire(r.lignes, r.photo).etiquettes;
      expect(vues.singleWhere((v) => v.texte.startsWith('BONOT')).prix?.prix, 15.49);
    });

    test('le bandeau « Red Wine », même mal lu, n’est pas une ligne de la bouteille au-dessus', () {
      final r = rayon();
      for (final (e, t) in const ['Red Wine', 'Red WVine', 'Rosé Wine'].indexed) {
        // Juste au-dessus des prix, sous la première bouteille de chaque rangée.
        r.ecrire(t, 9.1, 32.0 + e * 40 - 2.8, 1.3, w: 7);
      }
      final vues = AgencementRayon.lire(r.lignes, r.photo).etiquettes;
      expect(vues, hasLength(6));
      for (final v in vues) {
        expect(v.texte, isNot(contains('ine')), reason: 'le bandeau s’est collé à l’étiquette');
      }
    });

    test('un nom d’un seul mot, à la hauteur des étiquettes : la bulle reste sur lui', () {
      final r = rayon();
      final merlot = [for (final l in r.lignes) if (l.texte == 'MERLOT') l];
      r.lignes.removeWhere((l) => l.texte == 'CIMAROSA');
      final v = AgencementRayon.lire(r.lignes, r.photo).etiquettes.singleWhere((v) => v.texte.startsWith('MERLOT'));
      expect(merlot.any((l) => (l.centreY - v.cadre.center.dy).abs() < 0.01), isTrue, reason: '${v.cadre}');
    });

    test('des panneaux au mur, bien plus grands : ils nomment la rangée du haut, et rien n’y est une fiche', () {
      final r = rayon();
      // Accrochés derrière les bouteilles du haut, leur prix s'arrête à leurs goulots.
      for (final (i, v) in rangees.first.indexed) {
        final x = 5.0 + i * (4 * 8.2 + 0.6) + 8;
        r
          ..ecrire(v.$3, x, 2, 1.6, w: 12)
          ..ecrire(v.$4, x + 3, 8, 3.6, w: 8);
      }
      final vues = AgencementRayon.lire(r.lignes, r.photo).etiquettes;
      expect(vues, hasLength(6));
      for (final v in rangees.expand((l) => l)) {
        expect(prixDe(vues, v.$1), allOf(contains(v.$3), contains(v.$4)), reason: v.$1);
      }
    });

    test('la même étiquette lue de travers deux fois : une seule bulle ; deux cuvées d’une maison : deux', () {
      for (final (gauche, droite, n) in const [
        (['SAUVIGNON BLANC BLUSH', 'coLCHAGUA coSTA ZUL'], ['SAUVIGNON BANC BLUSH', 'oAGUA COSTA'], 6),
        (['CEPA LEBREL', 'CRIANZA'], ['CEPA LEBREL', 'RESERVA'], 7),
      ]) {
        final r = rayon();
        final bonot = [for (final l in r.lignes) if (l.texte == 'BONOT') l]..sort((a, b) => a.xmin.compareTo(b.xmin));
        final pinot = [for (final l in r.lignes) if (l.texte == 'PINOT NOIR') l]..sort((a, b) => a.xmin.compareTo(b.xmin));
        LigneOcrAr dire(LigneOcrAr l, String t) => LigneOcrAr(texte: t, ymin: l.ymin, xmin: l.xmin, ymax: l.ymax, xmax: l.xmax);
        r.lignes.removeWhere((l) => bonot.contains(l) || pinot.contains(l));
        for (final (i, t) in [gauche, gauche, droite, droite].indexed) {
          r.lignes.addAll([dire(bonot[i], t[0]), dire(pinot[i], t[1])]);
        }
        final vues = AgencementRayon.lire(r.lignes, r.photo, sens: SensDesPrix.dessus).etiquettes;
        expect(vues, hasLength(n), reason: '${[for (final v in vues) (v.texte, v.nbFacings)]}');
      }
    });

    test('sans aucun nom en commun, pas de prix : une étiquette pour toute une rangée peut être celle du voisin', () {
      final r = rayon();
      r.lignes.removeWhere((l) => rangees.expand((e) => e).any((v) => l.texte == v.$3));
      for (final v in AgencementRayon.lire(r.lignes, r.photo, sens: SensDesPrix.dessus).etiquettes) {
        expect(v.cadrePrix, isNull, reason: v.texte);
      }
    });

    test('une photo qui ne dit pas le sens suit celles d’avant', () {
      // Le prix sous chaque bouteille est celui de la rangée d'en dessous, et il n'y a pas de nom.
      const prix = [['£5.49', '£4.99'], ['£5.79', '£4.09'], ['£3.99', '£7.99']];
      final r = FauxRayon([
        for (final (e, l) in rangees.indexed) [for (final (i, v) in l.indexed) _v([v.$1, v.$2], ['75cl', prix[e][i]], n: 4)],
      ]);
      final seule = AgencementRayon.lire(r.lignes, r.photo);
      expect(seule.sens, isNull);
      expect(prixDe(seule.etiquettes, 'BONOT'), contains('5.79'));
      final suivante = AgencementRayon.lire(r.lignes, r.photo, sens: SensDesPrix.dessus).etiquettes;
      expect(prixDe(suivante, 'BONOT'), contains('5.49'));
      expect(prixDe(suivante, 'SPIOY'), contains('4.09'));
    });
  });

  test('une étiquette de prix pas lue : ses bouteilles restent sans prix, même une longue rangée', () {
    for (var n = 1; n <= 5; n++) {
      final rayon = FauxRayon([
        [
          _v(['MAISON LUTRAND', 'CHABLIS', 'PREMIER CRU'], ['£18.00'], n: 2),
          _v(['TRIVENTO', 'RESERVE', 'MALBEC'], [], n: n),
          _v(['CAMPO VIEJO', 'RIOJA', 'TEMPRANILLO'], ['£9.00']),
        ],
      ]);
      final vues = AgencementRayon.ranger(rayon.lignes, rayon.photo);
      expect({for (final v in vues) v.lignes.first.texte: (v.prix?.prix, v.nbFacings)},
          {'MAISON LUTRAND': (18.0, 2), 'TRIVENTO': (null, n), 'CAMPO VIEJO': (9.0, 1)}, reason: '$n bouteilles');
    }
  });

  test('chez soi ou chez un caviste, aucune bouteille en double : l’écart entre elles donne leur largeur', () {
    for (final noms in [
      [['GAJA', 'CA', 'MARCANDA'], ['VILLA', 'MARIA', '2022'], ['JADOT', 'MACON', 'VILLAGES']],
      [['HUGEL', 'GENTIL'], ['OYSTER', 'BAY'], ['OVERNOY', 'ARBOIS'], ['MIRAVAL', 'ROSE'], ['LAROCHE', 'CHABLIS']],
    ]) {
      final rayon = FauxRayon([
        [for (final n in noms) _v(n, [])],
      ]);
      final vues = AgencementRayon.ranger(rayon.lignes, rayon.photo);
      expect(vues, hasLength(noms.length));
      expect(vues.first.bouteille.width, closeTo(0.08, 0.013));
    }
  });

  test('« 27.99 » coupé par le bord de la photo ne devient pas « 7.99 »', () {
    final r = FauxRayon([
      [_v(['PORTA SEIS', 'LISBOA'], ['27.99'], n: 3), _v(['CATENA', 'HIGH MOUNTAIN VINES'], ['£13.00'], n: 3)],
      [_v(['ROUVIERE', 'BANDOL'], ['£24.00'], n: 3), _v(['GUIGAL', 'COTES DU RHONE'], ['£12.50'], n: 3)],
    ]);
    final bord = r.lignes.firstWhere((l) => l.texte == '27.99');
    final d = bord.xmin + 0.2 * (bord.xmax - bord.xmin);
    final lignes = [
      for (final l in r.lignes)
        if (l.xmax - d > 0.01)
          LigneOcrAr(texte: l == bord ? '7.99' : l.texte, ymin: l.ymin, ymax: l.ymax, xmin: math.max(0, l.xmin - d), xmax: l.xmax - d),
    ];
    final vues = AgencementRayon.lire(lignes, r.photo).etiquettes;
    expect([for (final v in vues) v.prix?.prix], allOf(isNot(contains(7.99)), containsAll([13.0, 12.5])));
  });

  test('un nom court : on montre quand même toute l’étiquette, sans rien d’écrit chez la voisine', () {
    final rayon = FauxRayon([
      [
        _v(['VILLA', 'MARIA', '2022'], ['£11.00']),
        _v(['ANTINORI', 'PEPPOLI', 'CHIANTI CLASSICO'], ['£16.00']),
        _v(['OYSTER', 'BAY'], []),
        _v(['CASILLERO', 'DEL DIABLO', 'MERLOT'], ['£7.25']),
        _v(['WHISPERING ANGEL', '2023'], ['£21.00']),
      ],
    ]);
    final k = rayon.photo.largeur / rayon.photo.hauteur;
    final vues = AgencementRayon.ranger(rayon.lignes, rayon.photo);
    expect(vues, hasLength(5));
    for (final v in vues) {
      final m = v.aMontrer(k);
      final ici = rayon.verite.firstWhere((x) => v.texte.startsWith(x.nom));
      // Une étiquette de papier fait 6 cm de large et 9 de haut, sur une photo d'un mètre.
      expect(m.left, lessThan(ici.x - 0.024), reason: v.texte);
      expect(m.right, greaterThan(ici.x + 0.024), reason: v.texte);
      expect(m.top * 100 / k, lessThan(19), reason: v.texte);
      expect(m.bottom * 100 / k, greaterThan(24), reason: v.texte);
      for (final l in rayon.lignes) {
        final voisine = l.texte.contains(RegExp('[A-Z]{3}')) && (l.centreX - ici.x).abs() > 0.05;
        if (voisine) expect(l.xmin > m.right || l.xmax < m.left, isTrue, reason: '${v.texte} montre ${l.texte}');
      }
    }
  });

  test('le téléphone n’a lu qu’un bout de l’étiquette : on montre la bouteille, et la maison écrite au-dessus', () {
    const k = 0.75, bouteille = Rect.fromLTRB(0.40, 0.30, 0.48, 0.50);
    // « PREMIER CRU », en bas à droite ; l'étiquette commence 6 centièmes plus haut.
    const lu = Rect.fromLTRB(0.445, 0.425, 0.478, 0.435);
    for (final prix in [null, const Rect.fromLTRB(0.41, 0.52, 0.47, 0.54)]) {
      final m = EtiquetteVue(cadre: lu, lignes: const [], bouteille: bouteille, cadrePrix: prix).aMontrer(k);
      expect(m.left, lessThan(bouteille.left));
      expect(m.right, greaterThan(bouteille.right));
      expect(m.top, lessThan(lu.top - 0.05));
      expect(m.bottom, greaterThan(lu.bottom + 0.04));
      expect(m.height, lessThan(0.22), reason: 'pas la bouteille entière');
    }
  });

  test('de près comme de loin, les étiquettes restent séparées', () {
    for (final cm in [45.0, 70.0, 130.0, 180.0]) {
      final n = (cm / 9).floor();
      final rayon = FauxRayon([
        [for (var i = 0; i < n; i++) _v(['DOMAINE ${'ABCDEFGHIJKLMNOPQRST'[i] * 5}', 'CUVEE ${i}X$i', 'ROUGE'], ['Vin $i', '£${8 + i}.00'])],
      ], largeurCm: cm);
      final vues = AgencementRayon.ranger(rayon.lignes, rayon.photo);
      expect(vues, hasLength(n), reason: '$cm cm : ${[for (final v in vues) v.texte]}');
      for (final v in vues) {
        final i = 'ABCDEFGHIJKLMNOPQRST'.indexOf(v.texte.split(' ')[1][0]);
        expect(v.textePrix, contains('£${8 + i}.00'), reason: v.texte);
      }
    }
  });

  test('un « £ » lu « E » reste un prix : les étiquettes se rangent pareil', () {
    final bon = FauxRayon(etageres);
    List<(String, double?)> lire(List<LigneOcrAr> lignes) => [
          for (final v in AgencementRayon.ranger(lignes, bon.photo)) (v.texte, v.versColonne(bon.photo).prix.prix),
        ];
    for (final lettre in ['E', 'f', 'L']) {
      final malLues = [
        for (final l in bon.lignes)
          LigneOcrAr(
            texte: l.texte.replaceAll('£', lettre),
            ymin: l.ymin,
            xmin: l.xmin,
            ymax: l.ymax,
            xmax: l.xmax,
          ),
      ];
      expect(lire(malLues), lire(bon.lignes), reason: lettre);
    }
    expect(lire(bon.lignes).map((v) => v.$2), everyElement(isNotNull));
  });

  test('un degré d’alcool n’est pas un prix, un prix au litre n’est pas une promotion', () {
    const photo = PhotoRayonAr(id: 1, largeur: 3072, hauteur: 4096);
    LigneOcrAr l(String t, double y, double h, {double x = 0.5, double w = 0.05}) =>
        LigneOcrAr(texte: t, ymin: y, xmin: x - w / 2, ymax: y + h, xmax: x + w / 2);
    final vues = AgencementRayon.ranger([
      l('CHATEAU PESQUIE', 0.40, 0.008, w: 0.06),
      l('VENTOUX', 0.41, 0.006),
      l('13.50% vol', 0.425, 0.004, w: 0.03),
      l('5,95 €', 0.475, 0.010, w: 0.035),
      l('7,93 €/L', 0.487, 0.004, w: 0.02),
    ], photo);
    expect(vues, hasLength(1));
    expect(vues.single.texte, 'CHATEAU PESQUIE VENTOUX 13.50% vol');
    final col = vues.single.versColonne(photo);
    expect(col.prix.prix, 5.95);
    expect(col.prix.ancien, isNull);
  });

  test('deux tuiles qui se recouvrent ne doublent pas une ligne, et la moitié coupée s’efface', () {
    const entiere = LigneOcrAr(texte: 'VIEUX TELEGRAPHE', ymin: .30, xmin: .40, ymax: .31, xmax: .50);
    const coupee = LigneOcrAr(texte: 'VIEUX TEL', ymin: .3005, xmin: .40, ymax: .3102, xmax: .455);
    const autre = LigneOcrAr(texte: 'GUIGAL', ymin: .30, xmin: .52, ymax: .31, xmax: .57);
    expect(AgencementRayon.fusionnerTuiles([coupee, entiere, autre, entiere]).map((l) => l.texte),
        unorderedEquals(['VIEUX TELEGRAPHE', 'GUIGAL']));
  });

  test('les mots de deux bouteilles lus sur une même ligne se séparent', () {
    const l = LigneOcrAr(texte: 'MALBEC MALBEC', ymin: .3, xmin: .40, ymax: .31, xmax: .56, mots: [
      (texte: 'MALBEC', xmin: .40, xmax: .45),
      (texte: 'MALBEC', xmin: .51, xmax: .56),
    ]);
    expect(AgencementRayon.separerMots(l, 0.75), hasLength(2));
    const serree = LigneOcrAr(texte: 'DEL DIABLO', ymin: .3, xmin: .40, ymax: .31, xmax: .47, mots: [
      (texte: 'DEL', xmin: .40, xmax: .42),
      (texte: 'DIABLO', xmin: .425, xmax: .47),
    ]);
    expect(AgencementRayon.separerMots(serree, 0.75), hasLength(1));
  });

  test('le texte suffit s’il nomme quelqu’un, pas s’il ne dit que le cépage', () {
    expect(MoteurReconnaissanceLocaleAr.texteAssezRiche('CASILLERO DEL DIABLO MERLOT'), isTrue);
    expect(MoteurReconnaissanceLocaleAr.texteAssezRiche('MALBEC 2022 SAVE 20%'), isFalse);
    expect(MoteurReconnaissanceLocaleAr.texteAssezRiche('Sauvignon Bordeaux'), isFalse);
  });

  group('PhotoRayonAr', () {
    const photo = PhotoRayonAr(id: 1, largeur: 3072, hauteur: 4096);

    test('la photo déborde du viseur sur les côtés, pas en hauteur', () {
      expect(photo.debordX, closeTo(4 / 3, 1e-9));
      expect(photo.debordY, 1);
      expect(photo.versVue(const Offset(0.5, 0.5)), const Offset(0.5, 0.5));
      expect(photo.versVue(Offset.zero).dx, closeTo(-1 / 6, 1e-9));
      final p = photo.versPhoto(photo.versVue(const Offset(.2, .7)));
      expect((p - const Offset(.2, .7)).distance, lessThan(1e-9));
      const large = PhotoRayonAr(id: 1, largeur: 2160, hauteur: 3840);
      expect(large.cadreDeLaVue, const Rect.fromLTRB(0, 0, 1, 1));
    });

    test('les tuiles couvrent tout, se recouvrent, et commencent au centre', () {
      final t = photo.tuiles();
      expect(t, hasLength(12));
      expect(t.first.contains(const Offset(.5, .5)), isTrue);
      for (var x = 0.005; x < 1; x += 0.03) {
        for (var y = 0.005; y < 1; y += 0.03) {
          expect(t.any((r) => r.contains(Offset(x, y))), isTrue);
        }
      }
      expect(const PhotoRayonAr(id: 1, largeur: 720, hauteur: 1280).tuiles(), hasLength(1));
    });
  });

  test('un prix sans étiquette lisible au-dessus donne quand même une bouteille à montrer', () {
    final r = FauxRayon(etageres);
    // L'étiquette est écrite en lettres trop ornées pour le lecteur de texte.
    List<EtiquetteVue> sansCelleDe(bool Function(({double x, double y, String nom, int etagere})) cible) => AgencementRayon.ranger([
          for (final l in r.lignes)
            if (!r.verite.any((c) => cible(c) && (l.centreX - c.x).abs() < 0.03 && (l.centreY - c.y).abs() < 0.05)) l,
        ], r.photo);
    final seule = r.verite.firstWhere((v) => v.nom == 'BAROSSA INK');
    final muettes = [for (final v in sansCelleDe((c) => c == seule)) if (v.muette) v];
    expect(muettes, hasLength(1));
    expect((muettes.single.cadre.center.dx - seule.x).abs(), lessThan(0.03));
    expect(muettes.single.cadre.contains(Offset(seule.x, seule.y)), isTrue);
    expect(muettes.single.textePrix, contains('Barossa Ink'));
    // La première de trois : les deux autres portent le nom et le prix, sans place inventée.
    final trois = sansCelleDe((c) => c == r.verite.first);
    expect(trois.where((v) => v.muette), isEmpty);
    final v = trois.singleWhere((v) => v.texte.startsWith('TRIVENTO'));
    expect((v.nbFacings, v.prix?.prix), (2, 8.5));
    // Toutes les étiquettes lues : aucune place inventée.
    expect(AgencementRayon.ranger(r.lignes, r.photo).where((v) => v.muette), isEmpty);
  });

  test('deux cuvées d’une même maison côte à côte restent deux vins', () {
    VinDuFauxRayon casillero(String cepage, int n) => (
          etiquette: ['CASILLERO DEL DIABLO', 'RESERVA', cepage, 'CONCHA Y TORO', 'CHILE'],
          rail: ['Casillero del Diablo', cepage, '£8.50'],
          facings: n,
        );
    final f = FauxRayon([
      [casillero('MERLOT', 2), casillero('CABERNET SAUVIGNON', 3), casillero('CARMENERE', 1)],
    ]);
    final vues = AgencementRayon.ranger(f.lignes, f.photo);
    expect([for (final e in vues.toList()..sort((a, b) => a.cadre.left.compareTo(b.cadre.left))) e.nbFacings], [2, 3, 1]);
  });

  test('une étiquette dont le cépage n’a pas été lu rejoint ses voisines : elles ont la même étiquette de prix', () {
    final f = FauxRayon([
      [
        (etiquette: ['CASILLERO DEL DIABLO', 'RESERVA', 'MERLOT', 'CONCHA Y TORO', 'CHILE'], rail: ['£8.50'], facings: 5),
      ],
    ]);
    // Un reflet cache le cépage de la bouteille du milieu.
    final milieu = f.verite[2].x;
    final lignes = [
      for (final l in f.lignes)
        if (l.texte != 'MERLOT' || (l.centreX - milieu).abs() > 0.02) l,
    ];
    final vues = AgencementRayon.ranger(lignes, f.photo);
    expect([for (final e in vues) e.nbFacings], [5]);
  });
}
