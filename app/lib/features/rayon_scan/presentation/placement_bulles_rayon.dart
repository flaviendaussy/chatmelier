import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Une étiquette flottante à poser près de sa bouteille.
class CibleBulleRayon {
  final String id;

  /// Le milieu de l'étiquette de la bouteille, à l'écran.
  final Offset ancre;
  final Size taille;

  /// La hauteur de la bouteille à l'écran : la bulle se pose sur son épaule, pas sur son nom.
  final double hauteurBouteille;
  final bool miseEnAvant;

  const CibleBulleRayon({
    required this.id,
    required this.ancre,
    required this.taille,
    this.hauteurBouteille = 0,
    this.miseEnAvant = false,
  });
}

class PlacementBulle {
  final String id;
  final Offset ancre;
  final Rect rect;
  final bool miseEnAvant;

  const PlacementBulle({required this.id, required this.ancre, required this.rect, this.miseEnAvant = false});

  /// Le bout du filet qui relie la bouteille à sa bulle.
  Offset get attache => SolveurBullesRayon.attache(ancre, rect);
}

/// Pose chaque bulle sur SA bouteille : au-dessus de l'étiquette, centrée, et un rang plus haut si la voisine gêne.
///
/// Une bulle posée à côté de sa bouteille est posée sur une autre : elle lui prête un nom et un prix qui ne sont pas
/// les siens. La bulle surplombe donc toujours le point qu'elle décrit, et n'en cache aucun autre.
class SolveurBullesRayon {
  SolveurBullesRayon._();

  static const double _ecart = 6.0;
  static const double _bord = 6.0;

  /// Les premières [cibles] sont servies d'abord. [precedents] : la pose de l'image d'avant, quand le rayon bouge.
  static List<PlacementBulle> resoudre({
    required List<CibleBulleRayon> cibles,
    required double largeur,
    required double hauteur,
    double margeHaut = 10.0,
    double margeBas = 12.0,
    Map<String, PlacementBulle> precedents = const {},
  }) {
    if (largeur <= 0 || hauteur <= 0) return const [];
    final posees = <PlacementBulle>[];
    for (final c in cibles) {
      final avant = precedents[c.id];
      final w = c.taille.width;
      final h = c.taille.height;
      final hautMin = math.min(margeHaut, math.max(0.0, hauteur - h));
      final hautMax = math.max(hautMin, hauteur - margeBas - h);
      final gaucheMax = math.max(_bord, largeur - w - _bord);
      final degagement = (c.hauteurBouteille * 0.17).clamp(14.0, 60.0);

      var meilleure = Rect.zero;
      var moindre = double.infinity;
      final rangs = (hauteur / (h + _ecart)).ceil();
      for (var rang = 0; rang <= rangs; rang++) {
        final pas = degagement + rang * (h + _ecart);
        for (final dessous in const [false, true]) {
          final haut = (dessous ? c.ancre.dy + pas : c.ancre.dy - pas - h).clamp(hautMin, hautMax);
          for (final cote in const [0.0, -0.32, 0.32]) {
            final r = Rect.fromLTWH((c.ancre.dx - w * (0.5 + cote)).clamp(_bord, gaucheMax), haut, w, h);
            final cout = _cout(c, r, dessous, degagement, posees, cibles, avant);
            if (cout < moindre) {
              moindre = cout;
              meilleure = r;
            }
          }
        }
        // Les rangs suivants sont plus loin : inutile d'y aller si la place est déjà bonne.
        if (moindre < 0.6 * (rang + 1) * (h + _ecart)) break;
      }
      // Quand la bulle change de rang, elle y glisse ; elle suit sa bouteille à chaque image.
      final decalage = meilleure.center - c.ancre;
      final d = avant == null ? decalage : Offset.lerp(avant.rect.center - avant.ancre, decalage, 0.35)!;
      posees.add(PlacementBulle(
        id: c.id,
        ancre: c.ancre,
        rect: Rect.fromCenter(center: c.ancre + d, width: w, height: h),
        miseEnAvant: c.miseEnAvant,
      ));
    }
    return posees;
  }

  static double _cout(
    CibleBulleRayon c,
    Rect r,
    bool dessous,
    double degagement,
    List<PlacementBulle> posees,
    List<CibleBulleRayon> cibles,
    PlacementBulle? avant,
  ) {
    final ecartY = math.max(0.0, math.max(r.top - c.ancre.dy, c.ancre.dy - r.bottom));
    var cout = (r.center.dx - c.ancre.dx).abs() * 0.5 + (ecartY - degagement).abs() * 0.6 + (dessous ? 16 : 0);
    if (r.inflate(4).contains(c.ancre)) cout += 40;
    for (final p in posees) {
      if (p.rect.inflate(_ecart / 2).overlaps(r.inflate(_ecart / 2))) cout += 1000;
      // Un filet qui passe derrière une autre bulle semble s'y arrêter.
      if (_traverse(c.ancre, attache(c.ancre, r), p.rect) || _traverse(p.ancre, p.attache, r)) cout += 45;
    }
    for (final autre in cibles) {
      if (autre.id != c.id && r.inflate(9).contains(autre.ancre)) cout += 60;
    }
    if (avant != null) {
      cout += math.min(30.0, ((r.center - c.ancre) - (avant.rect.center - avant.ancre)).distance * 0.3);
    }
    return cout;
  }

  static Offset attache(Offset ancre, Rect r) => Offset(
        ancre.dx.clamp(math.min(r.left + 10, r.center.dx), math.max(r.right - 10, r.center.dx)),
        ancre.dy.clamp(r.top, r.bottom),
      );

  static bool _traverse(Offset a, Offset b, Rect obstacle) {
    for (var i = 1; i < 8; i++) {
      if (obstacle.contains(Offset.lerp(a, b, i / 8)!)) return true;
    }
    return false;
  }
}

/// Les étiquettes flottantes d'un rayon et leurs filets : chacune se mesure, puis se pose sur sa bouteille.
class BullesDuRayon extends StatefulWidget {
  final List<({String id, Offset ancre, double hauteurBouteille, bool miseEnAvant, Widget bulle})> bulles;
  final double margeHaut;
  final double margeBas;
  final double largeurMax;

  /// Le rayon bouge sous les bulles : elles glissent d'une place à l'autre au lieu de sauter.
  final bool enDirect;

  const BullesDuRayon({
    super.key,
    required this.bulles,
    this.margeHaut = 14,
    this.margeBas = 14,
    this.largeurMax = 168,
    this.enDirect = false,
  });

  @override
  State<BullesDuRayon> createState() => _BullesDuRayonState();
}

class _BullesDuRayonState extends State<BullesDuRayon> {
  final _Pose _pose = _Pose();

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _FiletsPainter(_pose),
        child: CustomMultiChildLayout(
          delegate: _PoseDesBulles(widget, _pose),
          children: [
            for (final b in {for (final b in widget.bulles) b.id: b}.values) LayoutId(id: b.id, child: b.bulle),
          ],
        ),
      );
}

class _Pose {
  Map<String, PlacementBulle> placements = const {};
}

class _PoseDesBulles extends MultiChildLayoutDelegate {
  final BullesDuRayon demande;
  final _Pose pose;

  _PoseDesBulles(this.demande, this.pose);

  @override
  void performLayout(Size size) {
    final cibles = [
      for (final b in demande.bulles)
        if (hasChild(b.id))
          b,
    ];
    final tailles = {
      for (final id in {for (final b in cibles) b.id})
        id: layoutChild(id, BoxConstraints(maxWidth: math.max(0, math.min(demande.largeurMax, size.width - 12)))),
    };
    final placements = SolveurBullesRayon.resoudre(
      cibles: [
        for (final b in {for (final b in cibles) b.id: b}.values)
          CibleBulleRayon(
            id: b.id,
            ancre: b.ancre,
            taille: tailles[b.id]!,
            hauteurBouteille: b.hauteurBouteille,
            miseEnAvant: b.miseEnAvant,
          ),
      ],
      largeur: size.width,
      hauteur: size.height,
      margeHaut: demande.margeHaut,
      margeBas: demande.margeBas,
      precedents: demande.enDirect ? pose.placements : const {},
    );
    pose.placements = {for (final p in placements) p.id: p};
    for (final p in placements) {
      positionChild(p.id, p.rect.topLeft);
    }
  }

  @override
  bool shouldRelayout(_PoseDesBulles old) => true;
}

/// Les filets fins qui relient chaque bouteille à sa bulle.
class _FiletsPainter extends CustomPainter {
  final _Pose pose;

  const _FiletsPainter(this.pose);

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in pose.placements.values) {
      if (p.miseEnAvant) {
        canvas.drawCircle(
          p.ancre,
          11,
          Paint()
            ..color = const Color(0xFFC9A84C).withValues(alpha: 0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      }
      final v = p.attache - p.ancre;
      if (v.distance < 12) continue;
      // Le filet part du bord de la pastille, pour ne pas la barrer.
      final depart = p.ancre + v / v.distance * 9;
      for (final (couleur, epaisseur) in [
        (Colors.black.withValues(alpha: 0.55), 2.6),
        (p.miseEnAvant ? const Color(0xFFC9A84C) : Colors.white.withValues(alpha: 0.78), 1.3),
      ]) {
        canvas.drawLine(
          depart,
          p.attache,
          Paint()
            ..color = couleur
            ..strokeWidth = epaisseur
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FiletsPainter old) => true;

  /// Les filets ne se touchent pas : le doigt vise la bouteille dessous.
  @override
  bool? hitTest(Offset position) => false;
}
