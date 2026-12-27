import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../shared/utils/app_motion.dart';
import '../../../../shared/utils/langue.dart';
import '../../domain/carte_des_gouts.dart';
import '../../domain/courbe_de_gout.dart';
import '../../domain/palais.dart';
import '../../domain/taste_profile.dart';
import 'avis_du_vin.dart';

/// Les couleurs des convives, dans l'ordre où ils viennent (24/12). Choisies par calcul pour se distinguer deux à
/// deux, aussi pour un daltonien, sur le fond clair comme sur le fond sombre ; pas d'or : il dit ce qui plaît à tous.
class CouleursDesConvives {
  CouleursDesConvives._();

  /// La mienne : le rose de la maquette, le même partout.
  static const Color moi = Color(0xFFD4537E);

  static const List<Color> clair = [moi, Color(0xFF1B90FE), Color(0xFF5E6B04), Color(0xFF6B1CAF), Color(0xFFCE7600), Color(0xFF028F96)];
  static const List<Color> sombre = [moi, Color(0xFF2EA4DC), Color(0xFF91A41D), Color(0xFF834DDE), Color(0xFFA96000), Color(0xFF0D8963)];

  static Color de(BuildContext context, int rang) {
    final couleurs = Theme.of(context).brightness == Brightness.dark ? sombre : clair;
    return couleurs[math.max(0, rang) % couleurs.length];
  }
}

/// Une personne sur les courbes de goût : son nom, sa couleur, une courbe par axe.
class JeuDeCourbes {
  final String nom;
  final Color couleur;
  final Map<String, CourbeDeGout> courbes;

  const JeuDeCourbes({required this.nom, required this.couleur, required this.courbes});

  /// Le palais d'un profil : ses vins goûtés ([carte]) quand on les a, ce qu'on a appris de lui sinon.
  factory JeuDeCourbes.duProfil(
    TasteProfile profil,
    String famille, {
    required String nom,
    required Color couleur,
    Map<String, AxeDeLaCarte>? carte,
    PalaisDeFamille? palais,
  }) =>
      JeuDeCourbes(
        nom: nom,
        couleur: couleur,
        courbes: CourbeDeGout.toutes(
          palais ?? profil.palaisPour(famille),
          carte: carte,
          evite: profil.dislikedCharacteristics,
          observations: (axe) => profil.observationsSur(famille, axe),
        ),
      );
}

/// Les courbes de goût (24/12, à la place du radar du palais) : une courbe par axe, « plus c'est haut, plus vous
/// aimez ». Seule, une personne a sa courbe pleine, pâle là où l'on devine. À plusieurs, un trait chacun, et en doré
/// ce qui plaît à tous. Un [vin] s'y pose à sa place : à la hauteur où il plaira.
class CourbesDeGout extends StatelessWidget {
  final List<JeuDeCourbes> jeux;

  /// La place d'un vin sur les axes que l'on connaît de lui (0–10). Il se marque dans la couleur du texte : ni une
  /// personne, ni l'or de ce qui plaît à tous.
  final Map<String, double>? vin;

  /// Plusieurs vins posés ensemble sur les mêmes courbes (ex. duel de deux bouteilles).
  final List<({Color couleur, Map<String, double> valeurs})>? vins;

  /// Toucher un axe : ce que les vins goûtés en disent.
  final ValueChanged<String>? surAxe;

  /// Deux colonnes pour un aperçu, une seule en grand (ou dès que les caractères sont agrandis).
  final int colonnes;

  /// Dire à côté de chaque axe combien de vins le dessinent.
  final bool avecNombreDeVins;

  /// Faux pour une image à partager : la courbe est là d'emblée.
  final bool anime;

  /// La hauteur du tracé ; par défaut, 38 pour une personne, 50 à plusieurs.
  final double? hauteur;

  /// La sixième case, à côté du cinquième axe : la légende, le plus souvent. En une colonne, elle passe dessous.
  final Widget? complement;

  const CourbesDeGout({
    super.key,
    required this.jeux,
    this.vin,
    this.vins,
    this.surAxe,
    this.colonnes = 1,
    this.avecNombreDeVins = false,
    this.anime = true,
    this.hauteur,
    this.complement,
  });

  /// L'or de ce qui plaît à toute la table.
  static const Color commun = Color(0xFFD4AF37);

  @override
  Widget build(BuildContext context) {
    if (jeux.isEmpty) return const SizedBox.shrink();
    final axes = jeux.first.courbes.keys.toList();
    final enGrand = MediaQuery.textScalerOf(context).scale(10) > 13;
    final n = enGrand ? 1 : math.max(1, colonnes);
    Widget contenu(double avancee) => LayoutBuilder(
          builder: (context, c) {
            const espace = 18.0;
            final largeur = (c.maxWidth - espace * (n - 1)) / n;
            return Wrap(
              spacing: espace,
              runSpacing: n > 1 ? 10 : 12,
              children: [
                for (final a in axes) SizedBox(width: largeur, child: _axe(context, a, avancee)),
                if (complement case final c?) SizedBox(width: largeur, child: c),
              ],
            );
          },
        );
    if (!anime || AppMotion.reduit(context)) return contenu(1);
    return TweenAnimationBuilder<double>(
      // Une autre famille, une autre personne : la courbe repousse. Le même palais redessiné, non.
      key: ValueKey(jeux.map((j) => '${j.nom}${j.courbes.keys.join()}').join('|')),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (_, t, __) => contenu(t),
    );
  }

  Widget _axe(BuildContext context, String axe, double avancee) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    final (bas, haut) = AxesDuPalais.boutsDeLaCourbe(axe);
    final courbes = [
      for (final j in jeux)
        if (j.courbes[axe] case final c?) (j.couleur, c),
    ];
    final nbVins = courbes.isEmpty ? 0 : courbes.first.$2.vins;
    final bouts = TextStyle(fontSize: 11, height: 1.2, color: gris);
    final x = vin?[axe];
    final marqueurs = <(double, Color)>[
      if (x != null) (x, theme.colorScheme.onSurface),
      if (vins != null)
        for (final v in vins!)
          if (v.valeurs[axe] case final val?) (val, v.couleur),
    ];
    final contenu = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(AxesDuPalais.nom(axe),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface)),
            ),
            if (avecNombreDeVins)
              Text(
                nbVins == 0 ? tr('deviné', 'guessed') : (nbVins == 1 ? tr('1 vin', '1 wine') : tr('{n} vins', '{n} wines', {'n': nbVins})),
                style: bouts,
              ),
            if (avecNombreDeVins && surAxe != null) Icon(Icons.chevron_right_rounded, size: 16, color: gris),
          ],
        ),
        const SizedBox(height: 3),
        SizedBox(
          width: double.infinity,
          height: hauteur ?? (jeux.length > 1 ? 50 : 38),
          child: CustomPaint(
            painter: _PeintreDeCourbe(
              courbes: courbes,
              sol: theme.colorScheme.onSurface.withValues(alpha: 0.18),
              vins: marqueurs,
              fond: theme.colorScheme.surface,
              avancee: avancee,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Expanded(child: Text(bas, style: bouts)),
            Expanded(child: Text(haut, style: bouts, textAlign: TextAlign.end)),
          ],
        ),
      ],
    );
    final lu = Semantics(
      container: true,
      // Une courbe ne se voit pas à l'oreille : son axe, et ce que chacun y aime.
      label: '${AxesDuPalais.nom(axe)} : ${[
        for (final j in jeux)
          if (j.courbes[axe] case final c?) jeux.length > 1 ? '${j.nom}, ${enMots(c)}' : enMots(c),
      ].join(' ; ')}',
      button: surAxe != null,
      excludeSemantics: true,
      onTap: surAxe == null ? null : () => surAxe!(axe),
      child: contenu,
    );
    final touche = surAxe;
    if (touche == null) return lu;
    return InkWell(
      key: ValueKey('courbe-$axe'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => touche(axe),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: lu),
    );
  }

  /// Où la courbe est haute, en deux mots : « plutôt puissant », « sans bois ou très boisé ».
  static String enMots(CourbeDeGout c) {
    final (bas, haut) = AxesDuPalais.boutsDeLaCourbe(c.axe);
    final plages = c.plages;
    if (plages.isEmpty) return tr('pas encore connu', 'not known yet');
    if (plages.length == 1 && plages.single.$2 - plages.single.$1 >= 6) return tr('presque tout', 'almost anything');
    return [
      for (final (a, b) in plages)
        (a + b) / 2 < 4 ? tr('plutôt {bout}', 'rather {bout}', {'bout': bas}) : ((a + b) / 2 > 6 ? tr('plutôt {bout}', 'rather {bout}', {'bout': haut}) : tr('au milieu', 'in the middle')),
    ].join(', ');
  }
}

/// La courbe d'un axe toute nue, pour la poser où l'on veut (au-dessus d'un curseur, sur une image).
class TraceDeCourbe extends StatelessWidget {
  final CourbeDeGout courbe;
  final Color couleur;

  const TraceDeCourbe({super.key, required this.courbe, required this.couleur});

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.infinite,
        painter: _PeintreDeCourbe(
          courbes: [(couleur, courbe)],
          sol: Colors.transparent,
          fond: Colors.transparent,
          vins: const [],
          avancee: 1,
        ),
      );
}

/// Une courbe en grand, avec les vins goûtés posés à leur place : à la hauteur de la note qu'ils ont eue.
class CourbeDUnAxe extends StatelessWidget {
  final CourbeDeGout courbe;
  final AxeDeLaCarte axe;
  final Color couleur;

  const CourbeDUnAxe({super.key, required this.courbe, required this.axe, required this.couleur});

  /// Au-delà, les signes se recouvrent : les plus récents seulement.
  static const int _montres = 60;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bouts = TextStyle(fontSize: 12, height: 1.2, color: theme.colorScheme.onSurfaceVariant);
    final (bas, haut) = AxesDuPalais.boutsDeLaCourbe(axe.axe);
    final recents = [...axe.vins]..sort((a, b) => (b.quand ?? DateTime(0)).compareTo(a.quand ?? DateTime(0)));
    final seuil = CourbeDeGout.seuilAffiche(axe);
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 120,
            child: CustomPaint(
              painter: _PeintreDeCourbe(
                courbes: [(couleur, courbe)],
                sol: theme.colorScheme.onSurface.withValues(alpha: 0.18),
                fond: theme.colorScheme.surface,
                vins: const [],
                avancee: 1,
                goutes: [
                  for (final v in recents.take(_montres).toList().reversed)
                    (v.position, CourbeDeGout.hauteurDUneNote(v.note, seuil), AvisDuVin.deLaNote(v.note, axe.seuil)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 3),
          Row(children: [Expanded(child: Text(bas, style: bouts)), Expanded(child: Text(haut, style: bouts, textAlign: TextAlign.end))]),
        ],
      ),
    );
  }
}

/// Ce que veulent dire la pâleur, l'or et le point d'un vin : une ligne, seulement ce qui se voit.
class LegendeDesCourbes extends StatelessWidget {
  final List<JeuDeCourbes> jeux;

  /// Le nom du vin posé sur les courbes.
  final String? vin;

  /// Plusieurs vins nommés dans la légende (ex. duel de deux bouteilles).
  final List<({String nom, Color couleur})>? vins;

  /// Faux quand les noms sont déjà écrits à côté, dans leur couleur.
  final bool avecNoms;

  const LegendeDesCourbes({super.key, required this.jeux, this.vin, this.vins, this.avecNoms = true});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = TextStyle(fontSize: 11.5, height: 1.3, color: theme.colorScheme.onSurfaceVariant);
    final seul = jeux.length == 1;
    final pale = seul && jeux.single.courbes.values.any((c) => c.estDevinee);
    Widget pastille(Color couleur, String texte, {bool carre = false}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: carre ? couleur.withValues(alpha: 0.45) : couleur,
                borderRadius: BorderRadius.circular(carre ? 3 : 5),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(child: Text(texte, style: style)),
          ],
        );
    final elements = <Widget>[
      if (!seul && avecNoms)
        for (final j in jeux) pastille(j.couleur, j.nom),
      if (jeux.length > 1) pastille(CourbesDeGout.commun, tr('plaît à tous', 'liked by all'), carre: true),
      if (vin case final nom?) pastille(theme.colorScheme.onSurface, nom),
      if (vins != null)
        for (final v in vins!) pastille(v.couleur, v.nom),
      if (pale) Text(tr('Pâle : encore deviné', 'Pale: still a guess'), style: style),
    ];
    if (elements.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 14, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: elements);
  }
}

class _PeintreDeCourbe extends CustomPainter {
  final List<(Color, CourbeDeGout)> courbes;
  final Color sol;
  final Color fond;
  final List<(double, Color)> vins;
  final double avancee;

  /// Les vins goûtés : leur place (0–10), leur hauteur (0–1), ce qu'on en a pensé.
  final List<(double, double, AvisDuVin)> goutes;

  const _PeintreDeCourbe({
    required this.courbes,
    required this.sol,
    required this.fond,
    required this.vins,
    required this.avancee,
    this.goutes = const [],
  });

  static const double _trait = 2;

  double _y(Size size, double h) => size.height - 1 - h.clamp(0.0, 1.0) * avancee * (size.height - 2 - _trait);

  /// Le tracé, adouci d'un point à l'autre.
  Path _ligne(Size size, List<double> h) {
    final p = [for (var k = 0; k < h.length; k++) Offset(size.width * k / (h.length - 1), _y(size, h[k]))];
    final trace = Path()..moveTo(p.first.dx, p.first.dy);
    for (var k = 1; k < p.length - 1; k++) {
      final milieu = Offset.lerp(p[k], p[k + 1], 0.5)!;
      trace.quadraticBezierTo(p[k].dx, p[k].dy, milieu.dx, milieu.dy);
    }
    trace.lineTo(p.last.dx, p.last.dy);
    return trace;
  }

  Path _aire(Size size, Path ligne) => Path.from(ligne)
    ..lineTo(size.width, size.height - 1)
    ..lineTo(0, size.height - 1)
    ..close();

  /// La couleur, plus ou moins pâle le long de l'axe : ce que les vins goûtés en disent.
  Shader _selonLAppui(Size size, Color couleur, List<double> appuis, double mini, double maxi) => ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, 0),
        [for (final a in appuis) couleur.withValues(alpha: mini + (maxi - mini) * math.min(1.0, a * 1.4))],
        [for (var k = 0; k < appuis.length; k++) k / (appuis.length - 1)],
      );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), Paint()..color = sol);
    if (courbes.isEmpty) return;
    final trait = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _trait
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (courbes.length == 1) {
      final (couleur, c) = courbes.single;
      final ligne = _ligne(size, c.hauteurs);
      canvas.drawPath(_aire(size, ligne), Paint()..shader = _selonLAppui(size, couleur, c.appuis, 0.10, 0.38));
      canvas.drawPath(ligne, trait..shader = _selonLAppui(size, couleur, c.appuis, 0.45, 1));
    } else {
      // Ce qui plaît à tous, sous les traits de chacun.
      final tous = _ligne(size, CourbeDeGout.communes([for (final (_, c) in courbes) c]));
      canvas.drawPath(_aire(size, tous), Paint()..color = CourbesDeGout.commun.withValues(alpha: 0.38));
      for (final (couleur, c) in courbes) {
        canvas.drawPath(_ligne(size, c.hauteurs), trait..color = couleur);
      }
    }
    for (final (x, h, avis) in goutes) {
      final o = Offset(5 + (size.width - 10) * x.clamp(0.0, 10.0) / 10, 6 + (size.height - 12) * (1 - h.clamp(0.0, 1.0)));
      canvas.drawCircle(o, 5.6, Paint()..color = fond);
      avis.peindre(canvas, o, 4.4);
    }
    for (final (x, couleurDuVin) in vins) {
      final dx = (size.width * x.clamp(0.0, 10.0) / 10).clamp(5.0, size.width - 5);
      canvas.drawLine(
          Offset(dx, 0),
          Offset(dx, size.height - 1),
          Paint()
            ..color = couleurDuVin.withValues(alpha: 0.55)
            ..strokeWidth = 1.4);
      if (courbes.length == 1) {
        final point = Offset(dx, math.max(6, _y(size, courbes.single.$2.hauteurEn(x))));
        canvas.drawCircle(point, 6, Paint()..color = fond);
        canvas.drawCircle(point, 4.4, Paint()..color = couleurDuVin);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PeintreDeCourbe old) =>
      old.avancee != avancee ||
      old.sol != sol ||
      old.fond != fond ||
      old.goutes.length != goutes.length ||
      old.courbes.length != courbes.length ||
      old.vins.length != vins.length ||
      [for (var i = 0; i < vins.length; i++) vins[i].$1 != old.vins[i].$1 || vins[i].$2 != old.vins[i].$2]
          .any((v) => v) ||
      [for (var i = 0; i < courbes.length; i++) courbes[i].$1 != old.courbes[i].$1 || !identical(courbes[i].$2, old.courbes[i].$2)]
          .any((v) => v);
}
