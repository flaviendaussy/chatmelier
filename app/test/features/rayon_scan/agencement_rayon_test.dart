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
          for (final v in AgencementRayon.ranger(lignes, bon.photo)) (v.texte, v.versColonne(bon.photo).prixLu),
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
    expect(col.prixLu, 5.95);
    expect(col.prixBarreLu, isNull);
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
    final cible = r.verite.first;
    // L'étiquette de la première bouteille est écrite en lettres trop ornées pour le lecteur de texte.
    final lues = [
      for (final l in r.lignes)
        if ((l.centreX - cible.x).abs() > 0.03 || (l.centreY - cible.y).abs() > 0.05) l,
    ];
    final vues = AgencementRayon.ranger(lues, r.photo);
    final muettes = [for (final v in vues) if (v.muette) v];
    expect(muettes, hasLength(1));
    expect((muettes.single.cadre.center.dx - cible.x).abs(), lessThan(0.03));
    expect(muettes.single.cadre.contains(Offset(cible.x, cible.y)), isTrue);
    expect(muettes.single.textePrix, isNotEmpty);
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

  test('une étiquette dont le cépage n’a pas été lu reste à part, sans couper la suite', () {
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
    expect([for (final e in vues) e.nbFacings]..sort(), [1, 4]);
  });
}
