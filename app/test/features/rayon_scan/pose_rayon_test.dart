import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chatmelier/features/rayon_scan/data/pose_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/scene_ar.dart';

/// L'en-tête d'un JPEG tel qu'un téléphone l'écrit : une pose [n]/[d] s, à [iso].
Uint8List _jpeg(int n, int d, int iso, {Endian ordre = Endian.little, bool jfif = false}) {
  final t = ByteData(80);
  t.setUint16(0, ordre == Endian.little ? 0x4949 : 0x4D4D);
  t.setUint16(2, 42, ordre);
  t.setUint32(4, 8, ordre);
  void champ(int ou, int cle, int type, int valeur, {bool court = false}) {
    t.setUint16(ou, cle, ordre);
    t.setUint16(ou + 2, type, ordre);
    t.setUint32(ou + 4, 1, ordre);
    court ? t.setUint16(ou + 8, valeur, ordre) : t.setUint32(ou + 8, valeur, ordre);
  }

  t.setUint16(8, 2, ordre);
  champ(10, 0x0112, 3, 6, court: true);
  champ(22, 0x8769, 4, 38);
  t.setUint16(38, 2, ordre);
  champ(40, 0x829A, 5, 68);
  champ(52, 0x8827, 3, iso, court: true);
  t.setUint32(68, n, ordre);
  t.setUint32(72, d, ordre);
  Uint8List segment(int marque, List<int> contenu) =>
      Uint8List.fromList([0xFF, marque, (contenu.length + 2) >> 8, (contenu.length + 2) & 255, ...contenu]);
  return Uint8List.fromList([
    0xFF, 0xD8, //
    if (jfif) ...segment(0xE0, 'JFIF\u0000\u0001\u0001'.codeUnits),
    ...segment(0xE1, [...'Exif\u0000\u0000'.codeUnits, ...t.buffer.asUint8List()]),
    0xFF, 0xDA, 0, 2,
  ]);
}

/// Ce que montre le viseur à l'instant [ms], la scène ayant glissé de [glisse] points. Une ampoule qui clignote de
/// [profondeur] (0 à 1) y laisse deux bandes, lues colonne après colonne : le téléphone est debout.
Uint8List _viseur(int ms, int glisse, double profondeur) {
  final g = sceneAr(decalageX: -glisse);
  for (var x = 0; x < 120; x++) {
    final k = math.pow(1 + profondeur * math.sin(2 * math.pi * (x / 60 + ms * 0.1)), 1 / 2.2);
    for (var y = 0; y < 160; y++) {
      g[y * 120 + x] = (g[y * 120 + x] * k).round().clamp(0, 255);
    }
  }
  return g;
}

/// Un appareil photo : ce qu'on lui demande, ce qu'il en fait, et la clarté de son image.
class _Appareil {
  final List<Pose> demandes = [], annoncees = [];
  int rendues = 0;

  /// Lumière de la scène : secondes × ISO qu'il faut pour une image à 110.
  double scene = 4;
  bool reglable = true, ouverte = true;
  DateTime heure = DateTime.utc(2027);

  /// L'ampoule du rayon : ses creux ne se voient que sur une pose courte.
  double clignote = 0;
  int limitesOtees = 0;
  final bool iphone;
  final List<String> abandons = [];
  _Appareil({this.iphone = false});

  late final PoseCourte pose = PoseCourte(
    surPose: annoncees.add,
    surAbandon: abandons.add,
    oterLaLimite: iphone ? () async => limitesOtees++ : null,
    regler: (p) async {
      if (!ouverte) throw const PoseRemise();
      demandes.add(p);
      return reglable ? p : null;
    },
    rendre: () async => rendues++,
  );

  Pose? get reglee => pose.imposee ? demandes.last : null;
  double get clarte {
    final r = reglee;
    if (r == null) return 110;
    return (110 * _racine(r.secondes * r.iso / scene)).clamp(0, 255);
  }

  static double _racine(double x) {
    // La courbe d'un écran : puissance 1/2,2.
    var bas = 0.0, haut = 40.0;
    for (var i = 0; i < 40; i++) {
      final m = (bas + haut) / 2;
      (m * m * (m > 0 ? 1 + 0.2 * (m - 1) : 1) < x) ? bas = m : haut = m;
    }
    return bas;
  }

  /// [pas] : de combien de points la main glisse à chaque image. [suivie] : on sait de combien.
  Future<void> tourner(int ms, {int pas = 2, bool suivie = true}) async {
    for (var t = 0; t < ms; t += 66) {
      heure = heure.add(const Duration(milliseconds: 66));
      final courte = reglee != null || iphone && limitesOtees == 0;
      _glisse = (_glisse + pas) % 200;
      final vue = _viseur(heure.millisecondsSinceEpoch % 1000, _glisse, courte ? clignote : 0);
      await pose.surImage(clarte, heure, grille: suivie ? vue : null, dx: suivie ? -pas / 120 : 0);
    }
  }

  int _glisse = 0;
}

void main() {
  group('La pose écrite dans la photo', () {
    test('quel que soit le téléphone', () {
      for (final ordre in [Endian.little, Endian.big]) {
        for (final jfif in [false, true]) {
          final p = poseDuJpeg(_jpeg(1, 89, 43, ordre: ordre, jfif: jfif))!;
          expect(p.secondes, closeTo(1 / 89, 1e-9));
          expect(p.iso, 43);
        }
      }
    });

    test('un en-tête absent, coupé ou absurde ne dit rien, et ne casse rien', () {
      expect(poseDuJpeg(Uint8List(0)), isNull);
      expect(poseDuJpeg(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xDA, 0, 2])), isNull);
      final bon = _jpeg(1, 100, 50);
      for (var n = 0; n < bon.length - 4; n += 3) {
        expect(() => poseDuJpeg(Uint8List.sublistView(bon, 0, n)), returnsNormally);
      }
      expect(poseDuJpeg(_jpeg(1, 0, 50)), isNull);
      expect(poseDuJpeg(_jpeg(0, 100, 50)), isNull);
      expect(poseDuJpeg(_jpeg(1, 100, 0)), isNull);
    });
  });

  test('la torche ne se propose que si la lumière manque', () {
    bool torche(double clarte, {bool plate = false, Pose? photo}) =>
        manqueDeLumiere(clarte: clarte, plate: plate, photo: photo);
    // Un vrai magasin : de 62 à 147, et des photos au centième de seconde, autour de 100 ISO.
    expect(torche(62, plate: true, photo: (secondes: 1 / 100, iso: 107)), isFalse, reason: 'une main qui court');
    expect(torche(200, plate: true), isFalse, reason: 'un mur');
    expect(torche(20, plate: true), isTrue, reason: 'une cave éteinte');
    expect(torche(20), isFalse, reason: 'sombre, mais les étiquettes se détachent');
    expect(torche(90, photo: (secondes: 1 / 25, iso: 1600)), isTrue, reason: 'une cave à la bougie, que le téléphone éclaircit');
  });

  group('La pose courte de la Loupe', () {
    test('la première photo dit la lumière du rayon ; ensuite, la pose est courte et l’image aussi claire', () async {
      final a = _Appareil();
      await a.tourner(1000);
      expect(a.demandes, isEmpty, reason: 'sans photo, on ne sait pas encore');
      // 1/100 s à 50 ISO : il ferait plus clair que dans un vrai magasin, la scène en demande huit fois plus.
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 50), a.heure);
      expect(a.pose.imposee, isTrue);
      expect(a.demandes.single.secondes, closeTo(1 / 600, 1e-6));
      await a.tourner(6000);
      expect(a.clarte, closeTo(110, 12));
      expect(a.reglee!.secondes, lessThan(1 / 200));
      expect(a.annoncees.last, a.demandes.last, reason: 'le suivi sait à quelle vitesse la main peut aller');
      expect(a.rendues, 0);
    });

    test('dans la pénombre, la pose s’allonge plutôt que de grainer', () async {
      final a = _Appareil()..scene = 60;
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 30, iso: 1800), a.heure);
      expect(a.demandes.single.secondes, closeTo(1 / 60, 1e-6));
      await a.tourner(3000);
      expect(a.reglee!.secondes, lessThanOrEqualTo(1 / 60 + 1e-9));
    });

    test('un téléphone qui pose déjà court garde la main', () async {
      final a = _Appareil();
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 700, iso: 400), a.heure);
      expect(a.demandes, isEmpty);
      expect(a.annoncees.single.secondes, closeTo(1 / 700, 1e-9));
    });

    test('un appareil qui ne se règle pas : on ne le lui redemande pas', () async {
      final a = _Appareil()..reglable = false;
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.demandes, hasLength(1));
      expect(a.pose.imposee, isFalse);
      expect(a.annoncees.last.secondes, closeTo(1 / 100, 1e-9));
    });

    test('des photos qui n’en tiennent pas compte : l’appareil reprend la main', () async {
      final a = _Appareil();
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isTrue);
      for (var i = 0; i < 2; i++) {
        await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
        expect(a.pose.imposee, isTrue, reason: 'une seule a pu partir avant que le réglage ne prenne');
        if (i == 0) await a.pose.apresPhoto((secondes: 1 / 600, iso: 600), a.heure);
      }
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isFalse);
      expect(a.rendues, 1);
      expect(a.annoncees.last.secondes, closeTo(1 / 100, 1e-9));
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isFalse, reason: 'pour de bon');
    });

    test('une image qui reste noire : l’appareil reprend la main', () async {
      final a = _Appareil()..scene = 4000;
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      await a.tourner(8000);
      expect(a.pose.imposee, isFalse);
      expect(a.rendues, 1);
    });

    test('une ampoule qui clignote : plutôt que des bandes à l’écran, l’appareil reprend la main', () async {
      final a = _Appareil()..clignote = 0.7;
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isTrue);
      await a.tourner(1200);
      expect(a.pose.imposee, isFalse);
      expect(a.rendues, 1);
      expect(a.abandons, ['la lumière clignote']);
      expect(a.annoncees.last.secondes, closeTo(1 / 100, 1e-9), reason: 'la main doit ralentir tout de suite');
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isFalse, reason: 'pour de bon');
    });

    test('un éclairage qui ne fait que frémir ne dérange personne', () async {
      final a = _Appareil()..clignote = 0.2;
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      await a.tourner(3000);
      expect(a.pose.imposee, isTrue);
      expect(a.abandons, isEmpty);
    });

    test('un geste brusque, que le suivi ne suit plus, n’est pas une ampoule qui clignote', () async {
      final a = _Appareil();
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      for (var i = 0; i < 4; i++) {
        await a.tourner(700);
        await a.tourner(1200, pas: 47, suivie: false);
      }
      expect(a.pose.imposee, isTrue);
      expect(a.abandons, isEmpty);
    });

    test('l’iPhone, qui limite sa pose lui-même, cesse de le faire, une fois', () async {
      final calme = _Appareil(iphone: true);
      await calme.tourner(3000);
      expect(calme.limitesOtees, 0);
      final a = _Appareil(iphone: true)
        ..reglable = false
        ..clignote = 0.7;
      // Sa première photo ne profite pas encore de la limite : elle ne dit rien de la lumière.
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      await a.tourner(3000);
      expect(a.limitesOtees, 1);
      expect(a.annoncees.last.secondes, closeTo(1 / 100, 1e-9));
    });

    test('la Loupe rouverte, l’iPhone se limite à nouveau : il faut le lui redire', () async {
      final a = _Appareil(iphone: true)..clignote = 0.7;
      await a.tourner(1500);
      expect(a.limitesOtees, 1);
      await a.pose.relacher();
      a.limitesOtees = 0;
      await a.tourner(1500);
      expect(a.limitesOtees, 1);
    });

    test('l’application quittée un instant : la caméra retrouve sa pose, et la suit encore', () async {
      final a = _Appareil();
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      a
        ..ouverte = false
        ..scene = 9; // Le téléphone baissé, l'image s'assombrit : une dernière arrive, et la caméra est déjà fermée.
      await a.tourner(700);
      expect(a.pose.imposee, isTrue, reason: 'elle la retrouvera en rouvrant : la croire perdue serait l’y oublier');
      expect(a.rendues, 0);
      a.ouverte = true;
      await a.tourner(3000);
      expect(a.pose.imposee, isTrue);
      expect(a.clarte, closeTo(110, 12));
    });

    test('quittée pendant le tout premier réglage : elle l’a peut-être reçu, on l’ôte, et la photo suivante réessaie',
        () async {
      final a = _Appareil()..ouverte = false;
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isFalse);
      expect(a.rendues, 1);
      a.ouverte = true;
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isTrue);
    });

    test('fermer la Loupe rend la main, même quand on croit n’avoir rien imposé', () async {
      final a = _Appareil();
      await a.tourner(500);
      await a.pose.relacher();
      expect(a.rendues, 1);
    });

    test('fermer la Loupe rend la main, et la visite suivante peut recommencer', () async {
      final a = _Appareil();
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      await a.pose.relacher();
      expect(a.pose.imposee, isFalse);
      expect(a.rendues, 1);
      await a.tourner(500);
      await a.pose.apresPhoto((secondes: 1 / 100, iso: 100), a.heure);
      expect(a.pose.imposee, isTrue);
    });
  });
}
