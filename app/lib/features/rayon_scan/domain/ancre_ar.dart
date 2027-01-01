import 'dart:ui' show Offset, Rect;

import 'rayon_scanne.dart';

/// Projection géométrique exacte entre les coordonnées normalisées `[0..1]` de l'image caméra
/// et l'écran qui l'affiche avec `FittedBox(fit: BoxFit.cover)`.
///
/// Corrige le décalage systématique sur téléphones Android `20:9` affichant un flux `4:3` ou `16:9`.
class ProjectionPreviewAr {
  final double offsetX;
  final double offsetY;
  final double largeurRendue;
  final double hauteurRendue;

  const ProjectionPreviewAr({
    required this.offsetX,
    required this.offsetY,
    required this.largeurRendue,
    required this.hauteurRendue,
  });

  factory ProjectionPreviewAr.pourBoxFitCover({
    required double largeurEcran,
    required double hauteurEcran,
    required double? ratioImage,
  }) {
    if (ratioImage == null || ratioImage <= 0 || largeurEcran <= 0 || hauteurEcran <= 0) {
      return ProjectionPreviewAr(
        offsetX: 0,
        offsetY: 0,
        largeurRendue: largeurEcran,
        hauteurRendue: hauteurEcran,
      );
    }
    final ratioEcran = largeurEcran / hauteurEcran;
    if (ratioImage > ratioEcran) {
      final rw = hauteurEcran * ratioImage;
      return ProjectionPreviewAr(
        offsetX: (largeurEcran - rw) / 2,
        offsetY: 0,
        largeurRendue: rw,
        hauteurRendue: hauteurEcran,
      );
    }
    final rh = largeurEcran / ratioImage;
    return ProjectionPreviewAr(
      offsetX: 0,
      offsetY: (hauteurEcran - rh) / 2,
      largeurRendue: largeurEcran,
      hauteurRendue: rh,
    );
  }

  Offset point(Offset norm) => Offset(offsetX + norm.dx * largeurRendue, offsetY + norm.dy * hauteurRendue);

  Rect rect(double xmin, double ymin, double xmax, double ymax) => Rect.fromLTRB(
        offsetX + xmin * largeurRendue,
        offsetY + ymin * hauteurRendue,
        offsetX + xmax * largeurRendue,
        offsetY + ymax * hauteurRendue,
      );

  bool pointVisible(Offset norm, double largeurEcran, double hauteurEcran, {double marge = 0}) {
    final p = point(norm);
    return p.dx >= 8 - marge &&
        p.dx <= largeurEcran - 8 + marge &&
        p.dy >= 24 - marge &&
        p.dy <= hauteurEcran - 24 + marge;
  }
}

/// Une bouteille vue, mais pas encore lue : en cours de lecture, ou à regarder de plus près.
class AncreMasqueeAr {
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
  final int zoneId;

  /// La lecture est partie, la réponse n'est pas arrivée.
  final bool enLecture;

  /// Sur un autre morceau de rayon : comptée dans le meuble, jamais dessinée.
  final bool horsCarte;

  /// De combien on s'en est approché depuis la photo qui n'a pas su la lire.
  final double grossissement;

  const AncreMasqueeAr({
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
    required this.zoneId,
    this.enLecture = false,
    this.horsCarte = false,
    this.grossissement = 1,
  });

  Offset get centre => Offset((xmin + xmax) / 2, (ymin + ymax) / 2);
  bool get estVisible =>
      !horsCarte && centre.dx >= 0.02 && centre.dx <= 0.98 && centre.dy >= 0.04 && centre.dy <= 0.96;
}

/// Une bouteille ancrée, dans les coordonnées de l'image courante du viseur.
///
/// Elles sortent de `[0..1]` quand on se décale le long du rayon : la bulle attend, à sa place, qu'on revienne.
class AncreBouteilleAr {
  final BouteilleEnRayon bouteille;
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
  final int zoneId;

  /// Où est l'étiquette elle-même. Par défaut, un peu sous le milieu de la bouteille.
  final Offset? etiquette;

  /// Vrai si cette bouteille a été reconnue par le téléphone seul (cave, journal, mémoire collective).
  final bool depuisCache;

  /// Sur un autre morceau de rayon que celui qu'on regarde : gardée pour le meuble, jamais dessinée.
  final bool horsCarte;

  const AncreBouteilleAr({
    required this.bouteille,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
    required this.zoneId,
    this.etiquette,
    this.depuisCache = false,
    this.horsCarte = false,
  });

  double get largeur => (xmax - xmin).clamp(0.01, 2.0);
  double get hauteur => (ymax - ymin).clamp(0.01, 2.0);
  Offset get centre => Offset((xmin + xmax) / 2, ymin + hauteur * 0.45);
  Offset get centreEtiquette => etiquette ?? Offset((xmin + xmax) / 2, ymin + hauteur * 0.56);

  /// Vrai si le centre de la bouteille est actuellement visible dans le viseur.
  bool get estVisible =>
      !horsCarte && centre.dx >= 0.02 && centre.dx <= 0.98 && centre.dy >= 0.04 && centre.dy <= 0.96;

  /// Boîte bornée à `[0..1]` pour les rendus ou la bascule « Figer l'écran ».
  BoiteBouteille get boiteBornee => BoiteBouteille(
        ymin: ymin.clamp(0.0, 1.0),
        xmin: xmin.clamp(0.0, 1.0),
        ymax: ymax.clamp(0.0, 1.0),
        xmax: xmax.clamp(0.0, 1.0),
      );

  AncreBouteilleAr avec({BouteilleEnRayon? bouteille, bool? depuisCache}) => AncreBouteilleAr(
        bouteille: bouteille ?? this.bouteille,
        ymin: ymin,
        xmin: xmin,
        ymax: ymax,
        xmax: xmax,
        zoneId: zoneId,
        etiquette: etiquette,
        depuisCache: depuisCache ?? this.depuisCache,
        horsCarte: horsCarte,
      );
}

/// Ce que la Loupe sait à une image donnée.
class EtatSuiviAr {
  /// L'image est calée sur la carte du rayon : les bulles sont à leur place.
  final bool suiviValide;

  /// Ressemblance de l'image avec la carte, de 0 à 9 (le banc et la boîte noire la gardent).
  final int inliers;
  final bool zoneCouranteCouverte;
  final bool estStable;
  final double progressionStabilite;
  final double nettete;
  final List<AncreBouteilleAr> ancres;
  final List<AncreMasqueeAr> aLire;
  final bool sceneContientBouteilles;

  /// On a quitté le rayon connu, ou on bouge trop vite : les bulles se cachent au lieu de dériver.
  final bool perdu;

  /// La main glisse devant des bouteilles pas encore lues, assez lentement pour une photo nette.
  final bool enPassant;

  /// Elle glisse depuis un moment trop vite pour qu'une photo soit lisible.
  final bool tropVite;

  /// En largeurs d'écran par seconde.
  final double vitesse;

  const EtatSuiviAr({
    required this.suiviValide,
    required this.inliers,
    required this.zoneCouranteCouverte,
    required this.estStable,
    required this.progressionStabilite,
    required this.nettete,
    required this.ancres,
    this.aLire = const [],
    this.sceneContientBouteilles = true,
    this.perdu = false,
    this.enPassant = false,
    this.tropVite = false,
    this.vitesse = 0,
  });

  static const EtatSuiviAr depart = EtatSuiviAr(
    suiviValide: true,
    inliers: 9,
    zoneCouranteCouverte: false,
    estStable: false,
    progressionStabilite: 0,
    nettete: 0,
    ancres: [],
  );

  /// Le même état, avec les bulles à leur place de l'instant.
  EtatSuiviAr copierAvecAncres(List<AncreBouteilleAr> ancres, {List<AncreMasqueeAr>? aLire}) => EtatSuiviAr(
        suiviValide: suiviValide,
        inliers: inliers,
        zoneCouranteCouverte: zoneCouranteCouverte,
        estStable: estStable,
        progressionStabilite: progressionStabilite,
        nettete: nettete,
        ancres: ancres,
        aLire: aLire ?? this.aLire,
        sceneContientBouteilles: sceneContientBouteilles,
        perdu: perdu,
        enPassant: enPassant,
        tropVite: tropVite,
        vitesse: vitesse,
      );

  List<AncreBouteilleAr> get ancresVisibles => [
        if (!perdu)
          for (final a in ancres)
            if (a.estVisible) a,
      ];
}
