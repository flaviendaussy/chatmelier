import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../shared/utils/sans_accents.dart';
import 'banque_images_cles_ar.dart';
import 'detecteur_contours_bouteilles.dart';
import 'empreinte_etiquette.dart';
import 'rayon_scanne.dart';
import 'suiveur_boites_bouteilles_ar.dart';
import 'tuileur_photo_rayon.dart';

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

  bool pointVisible(Offset norm, double largeurEcran, double hauteurEcran) {
    final p = point(norm);
    return p.dx >= 8 && p.dx <= largeurEcran - 8 && p.dy >= 24 && p.dy <= hauteurEcran - 24;
  }
}

/// Emplacement de bouteille visible mais illisible/masqué (pour le Meuble Virtuel honnête X/Y).
class AncreMasqueeAr {
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
  final int zoneId;

  const AncreMasqueeAr({
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
    required this.zoneId,
  });

  Offset get centre => Offset((xmin + xmax) / 2, (ymin + ymax) / 2);

  AncreMasqueeAr translater(double dx, double dy, {double echelle = 1.0, double rotationRad = 0.0}) {
    if (echelle == 1.0 && rotationRad.abs() < 0.0015) {
      return AncreMasqueeAr(
        ymin: ymin + dy,
        xmin: xmin + dx,
        ymax: ymax + dy,
        xmax: xmax + dx,
        zoneId: zoneId,
      );
    }
    var nxMin = xmin, nxMax = xmax, nyMin = ymin, nyMax = ymax;
    if (rotationRad.abs() >= 0.0015) {
      final cx = (xmin + xmax) * 0.5;
      final cy = (ymin + ymax) * 0.5;
      final vx = cx - 0.5;
      final vy = cy - 0.5;
      final ca = math.cos(rotationRad);
      final sa = math.sin(rotationRad);
      final rcx = 0.5 + vx * ca - vy * sa;
      final rcy = 0.5 + vx * sa + vy * ca;
      final hw = (xmax - xmin) * 0.5;
      final hh = (ymax - ymin) * 0.5;
      nxMin = rcx - hw;
      nxMax = rcx + hw;
      nyMin = rcy - hh;
      nyMax = rcy + hh;
    }
    double sc(double v, double delta) => 0.5 + (v - 0.5) * echelle + delta;
    return AncreMasqueeAr(
      ymin: sc(nyMin, dy),
      xmin: sc(nxMin, dx),
      ymax: sc(nyMax, dy),
      xmax: sc(nxMax, dx),
      zoneId: zoneId,
    );
  }
}

/// Une bouteille ancrée dans le repère visuel courant du viseur Loupe AR (V3).
///
/// Ses coordonnées [boiteCourante] peuvent légèrement sortir de `[0..1]` lorsqu'on décale
/// le téléphone, puis revenir à l'écran si l'utilisateur revient sur la zone !
class AncreBouteilleAr {
  final BouteilleEnRayon bouteille;
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
  final int zoneId;

  /// Patch luminance `15×19` normalisé L2 du cœur d'étiquette (285 floats) pour le verrouillage
  /// individuel anti-parallaxe et la re-localisation instantanée après avoir détourné le téléphone.
  final Float32List? templateLabel;

  /// Vrai si cette bouteille a été reconnue localement en `< 5 ms` via la mémoire collective.
  final bool depuisCache;

  /// Nombre de vérifications optiques consécutives où le template n'a pas été retrouvé
  /// malgré une vue nette et immobile avec la bouteille bien dans le cadre.
  final int echecsTemplate;

  /// Vrai si la dernière vérification optique a retrouvé l'étiquette à l'endroit de la bulle :
  /// l'image confirme l'ancre, même quand l'IA ne cite pas ce vin au scan suivant.
  final bool etiquetteVue;

  const AncreBouteilleAr({
    required this.bouteille,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
    required this.zoneId,
    this.templateLabel,
    this.depuisCache = false,
    this.echecsTemplate = 0,
    this.etiquetteVue = false,
  });

  double get largeur => (xmax - xmin).clamp(0.01, 2.0);
  double get hauteur => (ymax - ymin).clamp(0.01, 2.0);
  Offset get centre => Offset((xmin + xmax) / 2, ymin + hauteur * 0.45);
  Offset get centreEtiquette => Offset((xmin + xmax) / 2, ymin + hauteur * 0.56);

  /// Vrai si le centre de la bouteille est actuellement visible dans le viseur.
  bool get estVisible =>
      centre.dx >= 0.02 && centre.dx <= 0.98 && centre.dy >= 0.04 && centre.dy <= 0.96;

  /// Boîte bornée à `[0..1]` pour les rendus ou la bascule « Figer l'écran » vers V1.
  BoiteBouteille get boiteBornee => BoiteBouteille(
        ymin: ymin.clamp(0.0, 1.0),
        xmin: xmin.clamp(0.0, 1.0),
        ymax: ymax.clamp(0.0, 1.0),
        xmax: xmax.clamp(0.0, 1.0),
      );

  AncreBouteilleAr translater(double dx, double dy, {double echelle = 1.0, double rotationRad = 0.0}) {
    if (echelle == 1.0 && rotationRad.abs() < 0.0015) {
      return AncreBouteilleAr(
        bouteille: bouteille,
        ymin: ymin + dy,
        xmin: xmin + dx,
        ymax: ymax + dy,
        xmax: xmax + dx,
        zoneId: zoneId,
        templateLabel: templateLabel,
        depuisCache: depuisCache,
        echecsTemplate: echecsTemplate,
        etiquetteVue: etiquetteVue,
      );
    }
    var nxMin = xmin, nxMax = xmax, nyMin = ymin, nyMax = ymax;
    if (rotationRad.abs() >= 0.0015) {
      final cx = (xmin + xmax) * 0.5;
      final cy = (ymin + ymax) * 0.5;
      final vx = cx - 0.5;
      final vy = cy - 0.5;
      final ca = math.cos(rotationRad);
      final sa = math.sin(rotationRad);
      final rcx = 0.5 + vx * ca - vy * sa;
      final rcy = 0.5 + vx * sa + vy * ca;
      final hw = (xmax - xmin) * 0.5;
      final hh = (ymax - ymin) * 0.5;
      nxMin = rcx - hw;
      nxMax = rcx + hw;
      nyMin = rcy - hh;
      nyMax = rcy + hh;
    }
    double scaleCoord(double v, double delta) => 0.5 + (v - 0.5) * echelle + delta;
    final sy0 = scaleCoord(nyMin, dy);
    final sx0 = scaleCoord(nxMin, dx);
    final sy1 = scaleCoord(nyMax, dy);
    final sx1 = scaleCoord(nxMax, dx);
    if (echelle == 1.0) {
      return AncreBouteilleAr(
        bouteille: bouteille,
        ymin: sy0,
        xmin: sx0,
        ymax: sy1,
        xmax: sx1,
        zoneId: zoneId,
        templateLabel: templateLabel,
        depuisCache: depuisCache,
        echecsTemplate: echecsTemplate,
        etiquetteVue: etiquetteVue,
      );
    }
    // Borne la taille d'une boîte sous mise à l'échelle radiale pour éviter toute explosion
    // sur un carrelage ou une scène répétitive.
    final cx = (sx0 + sx1) * 0.5;
    final cy = (sy0 + sy1) * 0.5;
    final w = (sx1 - sx0).clamp(0.03, 0.42);
    final h = (sy1 - sy0).clamp(0.06, 0.78);
    return AncreBouteilleAr(
      bouteille: bouteille,
      ymin: cy - h * 0.5,
      xmin: cx - w * 0.5,
      ymax: cy + h * 0.5,
      xmax: cx + w * 0.5,
      zoneId: zoneId,
      templateLabel: templateLabel,
      depuisCache: depuisCache,
      echecsTemplate: echecsTemplate,
      etiquetteVue: etiquetteVue,
    );
  }

  AncreBouteilleAr avec({
    BouteilleEnRayon? bouteille,
    Float32List? templateLabel,
    bool? depuisCache,
    int? echecsTemplate,
    bool? etiquetteVue,
  }) =>
      AncreBouteilleAr(
        bouteille: bouteille ?? this.bouteille,
        ymin: ymin,
        xmin: xmin,
        ymax: ymax,
        xmax: xmax,
        zoneId: zoneId,
        templateLabel: templateLabel ?? this.templateLabel,
        depuisCache: depuisCache ?? this.depuisCache,
        echecsTemplate: echecsTemplate ?? this.echecsTemplate,
        etiquetteVue: etiquetteVue ?? this.etiquetteVue,
      );
}

/// État temps réel du tracker hybride V6 (Gyroscope 50 Hz + NCC 15 Hz + Contours bouteilles +
/// Verrouillage individuel par template étiquette 15×19, 100 % Dart pur).
class EtatSuiviAr {
  final bool suiviValide;
  final int inliers;
  final bool zoneCouranteCouverte;
  final bool estStable;
  final double progressionStabilite;
  final double nettete;
  final List<AncreBouteilleAr> ancres;
  final List<ContourBouteilleDetecte> contoursDetectes;
  final int nbBouteillesNonAncrees;
  final bool sceneContientBouteilles;

  const EtatSuiviAr({
    required this.suiviValide,
    required this.inliers,
    required this.zoneCouranteCouverte,
    required this.estStable,
    required this.progressionStabilite,
    required this.nettete,
    required this.ancres,
    this.contoursDetectes = const [],
    this.nbBouteillesNonAncrees = 0,
    this.sceneContientBouteilles = true,
  });

  List<AncreBouteilleAr> get ancresVisibles => [for (final a in ancres) if (a.estVisible) a];

  EtatSuiviAr copierAvecAncres(List<AncreBouteilleAr> nouvellesAncres) => EtatSuiviAr(
        suiviValide: suiviValide,
        inliers: inliers,
        zoneCouranteCouverte: zoneCouranteCouverte,
        estStable: estStable,
        progressionStabilite: progressionStabilite,
        nettete: nettete,
        ancres: nouvellesAncres,
        contoursDetectes: contoursDetectes,
        nbBouteillesNonAncrees: nbBouteillesNonAncrees,
        sceneContientBouteilles: sceneContientBouteilles,
      );
}

/// Tracker planaire hybride 100 % Dart pur (`+0 ko` DEX) pour la V3 « Loupe AR Live » :
///
/// 1. **Gyroscope (`50 Hz`, `< 0,1 ms`)** : applique immédiatement les micro-rotations
///    `(ω_x, ω_y)` en déplacement écran `(dx, dy)` pour des bulles fluides à 60 fps ;
/// 2. **Recalage optique par 9 patchs NCC `11×11` (`15 Hz`, `~1–2 ms`)** : corrige toute
///    dérive du gyroscope et suit les translations latérales quand on marche devant le rayon ;
/// 3. **Compensation de latence (`T(t_capture → t_reponse)`)** : cumule le déplacement
///    pendant les `2–4 s` d'appel serveur pour poser les nouvelles bulles exactement sur les
///    bouteilles à leur position *actuelle* ;
/// 4. **Cache spatial** : évite de relire une zone déjà ancrée.
class TrackerArRayon {
  static const int grilleW = 120;
  static const int grilleH = 160;

  /// Nombre de scans par session, ou `null` : pas de plafond (décision de Flavien, 30/12/2026, le temps
  /// des essais ; un rayon large demande deux ou trois scans par vue). La limite du serveur reste.
  final int? maxZonesParSession;

  TrackerArRayon({this.maxZonesParSession});

  /// Micro-pause courte (`240 ms`) pour un verrouillage vif et naturel en magasin.
  static const Duration dureeStabiliteRequise = Duration(milliseconds: 240);

  /// Champ de vision approximatif en radians (caméra dorsale grand-angle standard portrait).
  static const double fovHorizontalRad = 0.86; // ~49°
  static const double fovVerticalRad = 1.12; // ~64°

  /// Seuil de rotation brusque (rad/s) au-delà duquel on considère le suivi temporairement perdu.
  static const double seuilMouvementBrusqueRadS = 2.6;
  /// Vitesse angulaire (rad/s) d'un vrai mouvement de visée (au-dessus du micro-tremblement naturel main levée).
  static const double seuilRotationInstableRadS = 0.42;
  /// Vitesse optique normalisée maximale (en largeurs d'écran/s) considérée stable à main levée.
  static const double seuilVitesseStable = 0.15;
  static const double seuilNetteteAr = 5.5;

  /// Attente après un scan sans aucun vin : courte la première fois (l'autofocus, un passant), longue
  /// ensuite, pour ne pas brûler la limite du jour devant un rayon qui n'a rien à lire.
  static const int cooldownPremierScanVideMs = 800;
  static const int cooldownScansVidesMs = 2200;
  static const int minInliersOptiques = 4;

  /// Ressemblance exigée pour redéplacer une bulle dont l'étiquette semblait perdue : plus haute que le
  /// calage fin (0,72), car la recherche est large et les étiquettes d'un rayon se ressemblent.
  static const double seuilEtiquetteRetrouvee = 0.82;

  static const int tplHalfW = 7; // 15 px de large (~12,5 % écran)
  static const int tplHalfH = 9; // 19 px de haut (~12 % écran)
  static const int tplLen = (tplHalfW * 2 + 1) * (tplHalfH * 2 + 1); // 285 floats

  Uint8List? _precedente;
  DateTime? _derniereTrame;
  DateTime? _dernierGyro;
  DateTime? _debutStabilite;
  DateTime? _derniereFinCapture;
  int _cooldownCaptureMs = 850;
  int _scansVidesDeSuite = 0;
  bool _prochainScanEnPhoto = false;
  double _vitesseLissee = 0.0;
  bool _suiviValideTramePrecedente = true;
  int _tramesInstablesConsecutives = 0;
  int _compteurTramesOptiques = 0;
  bool _aSubiCoupureSuivi = false;

  /// Déplacement accumulé par le gyroscope depuis la dernière trame optique (pour centrer NCC)
  /// et angles bruts pour l'auto-calibration temps réel du FOV propre à chaque téléphone.
  double _gyroDxDepuisOptique = 0.0;
  double _gyroDyDepuisOptique = 0.0;
  double _fovHorizontalEstime = fovHorizontalRad;
  double _fovVerticalEstime = fovVerticalRad;
  double _gyroAngleXDepuisOptique = 0.0;
  double _gyroAngleYDepuisOptique = 0.0;
  int _tramesSansContour = 0;

  /// Compensation de latence 3-DOF : translation + échelle cumulées depuis chaque capture IA en vol.
  final Map<int, ({double dx, double dy, double echelle})> _capturesEnVol = {};
  final Map<int, Uint8List> _grillesCapture = {};
  final Set<int> _capturesComptees = {};
  final Set<int> _capturesRecalees = {};
  int _prochaineCaptureId = 1;
  int _zonesAnalysees = 0;

  /// Rectangles de zones déjà lues dans le repère écran courant (translatés avec les ancres).
  final List<({double x0, double y0, double x1, double y1})> _zonesCouvertes = [];
  final List<AncreBouteilleAr> _ancres = [];
  final List<AncreMasqueeAr> _masques = [];
  final SuiveurBoitesBouteillesAr _suiveurBoites = SuiveurBoitesBouteillesAr();
  final BanqueImagesClesAr _banqueSlam = BanqueImagesClesAr();
  int _nbRelocSlam = 0;
  double? _angleGraviteLissee;
  DateTime _derniereRelocSlamLe = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _derniereDetectionNeuraleLe = DateTime.fromMillisecondsSinceEpoch(0);
  bool _detecteurNeuralActif = false;
  List<ContourBouteilleDetecte> _derniersContours = const [];
  int _nbBouteillesNonAncrees = 0;

  bool _suiviValide = true;
  int _derniersInliers = 9;
  double _dernierDxOptique = 0.0;
  double _dernierDyOptique = 0.0;

  /// Callback optionnel de diagnostic (Boîte Noire V3 / banc AR) appelé à chaque éviction d'ancre.
  void Function(String nom, String raison, int? echecs)? onEvictionAncre;

  int get zonesAnalysees => _zonesAnalysees;
  bool get plafondAtteint => _zonesAnalysees >= (maxZonesParSession ?? double.infinity);

  /// Vrai après une lecture par texte incomplète : le scan suivant doit être une photo. C'est ce qui
  /// empêche une étiquette relue en boucle de relancer des requêtes sans fin, avec ou sans plafond.
  bool get prochainScanEnPhoto => _prochainScanEnPhoto;
  List<AncreBouteilleAr> get ancres => List.unmodifiable(_ancres);
  List<AncreMasqueeAr> get masques => List.unmodifiable(_masques);
  List<ContourBouteilleDetecte> get derniersContours => _derniersContours;
  int get nbBouteillesNonAncrees => _nbBouteillesNonAncrees;
  double get dernierDxOptique => _dernierDxOptique;
  double get dernierDyOptique => _dernierDyOptique;
  double get fovHorizontalEstime => _fovHorizontalEstime;
  double get fovVerticalEstime => _fovVerticalEstime;
  int get nbImagesClesSlam => _banqueSlam.taille;
  int get nbRelocSlam => _nbRelocSlam;

  /// Restaure un état initial capturé en milieu de session (ex. bouton `REC` activé après un premier scan)
  /// pour le rejeu déterministe hors-ligne dans le banc d'essai AR.
  @visibleForTesting
  void restaurerEtatInitialPourRejeu({
    List<AncreBouteilleAr> ancres = const [],
    double? fovH,
    double? fovV,
  }) {
    _ancres
      ..clear()
      ..addAll(ancres);
    if (fovH != null && fovH.isFinite) _fovHorizontalEstime = fovH.clamp(0.55, 1.15);
    if (fovV != null && fovV.isFinite) _fovVerticalEstime = fovV.clamp(0.70, 1.45);
  }

  /// Compense instantanément un changement de zoom optique caméra (`1× → 1,5× → 2×`) :
  /// redimensionne ancres, masques et zones couvertes autour du centre `(0.5, 0.5)` en 0 ms
  /// et réinitialise le tampon NCC pour éviter une fausse coupure de suivi.
  void appliquerChangementZoom(double ratioZoom) {
    if (!ratioZoom.isFinite || ratioZoom <= 0.25 || ratioZoom >= 4.0) return;
    if ((ratioZoom - 1.0).abs() < 0.01) return;
    _appliquerTranslation(0.0, 0.0, echelle: ratioZoom);
    _precedente = null;
    _gyroDxDepuisOptique = 0.0;
    _gyroDyDepuisOptique = 0.0;
  }

  /// Injecte des détections neurales (Android LiteRT EfficientDet-Lite0 / iOS Vision)
  /// dans le suiveur multi-trames ByteTrack, prend la priorité sur l'heuristique (0 faux positifs
  /// sur chips/étagères vides) et recale doucement les ancres existantes.
  void injecterContoursNeuraux(
    List<ContourBouteilleDetecte> contoursNeuraux,
    DateTime maintenant,
  ) {
    _detecteurNeuralActif = true;
    _derniereDetectionNeuraleLe = maintenant;
    _suiveurBoites.fusionnerDetections(contoursNeuraux, sourceNeurale: true);
    _derniersContours = _suiveurBoites.contoursConfirmes;
    if (_derniersContours.any((c) => c.confiance >= 0.42)) {
      _tramesSansContour = 0;
    } else if (_derniersContours.isEmpty) {
      _tramesSansContour = (_tramesSansContour + 1).clamp(0, 60);
    }

    // Recalage doux des ancres visibles vers le centre de la boîte neurale correspondante.
    if (_ancres.isNotEmpty && _derniersContours.isNotEmpty) {
      for (var i = 0; i < _ancres.length; i++) {
        final a = _ancres[i];
        if (!a.estVisible) continue;
        ContourBouteilleDetecte? meilleure;
        var meilleurScore = 0.0;
        for (final c in _derniersContours) {
          if (c.confiance < 0.30) continue;
          final ix0 = math.max(a.xmin, c.xmin);
          final iy0 = math.max(a.ymin, c.ymin);
          final ix1 = math.min(a.xmax, c.xmax);
          final iy1 = math.min(a.ymax, c.ymax);
          double iou = 0.0;
          if (ix1 > ix0 && iy1 > iy0) {
            final inter = (ix1 - ix0) * (iy1 - iy0);
            final union = a.largeur * a.hauteur + c.largeur * c.hauteur - inter;
            iou = union > 0 ? inter / union : 0.0;
          }
          final dx = (c.centre.dx - a.centre.dx).abs();
          final dy = (c.centre.dy - a.centre.dy).abs();
          final ok = iou >= 0.22 || (dx <= 0.06 && dy <= 0.12);
          if (!ok) continue;
          final sc = iou > 0 ? iou : (1.0 - (dx + dy));
          if (sc > meilleurScore) {
            meilleurScore = sc;
            meilleure = c;
          }
        }
        if (meilleure != null) {
          final nudgeX = (meilleure.centre.dx - a.centre.dx) * 0.25;
          final nudgeY = (meilleure.centre.dy - a.centre.dy) * 0.25;
          if (nudgeX.abs() > 0.002 || nudgeY.abs() > 0.002) {
            _ancres[i] = a.translater(nudgeX, nudgeY);
          }
        }
      }
    }

    _nbBouteillesNonAncrees = DetecteurContoursBouteilles.compterNonAncrees(
      _derniersContours,
      _ancres.map((a) => a.centre),
      zonesCouvertes: _zonesCouvertes,
    );
  }

  /// Met à jour les métadonnées d'une ancre déjà suivie après correction manuelle par l'utilisateur.
  bool remplacerBouteilleAncre(String ancienVinId, BouteilleEnRayon corrigee) {
    final idx = _ancres.indexWhere((a) => a.bouteille.vin.id == ancienVinId);
    if (idx < 0) return false;
    _ancres[idx] = _ancres[idx].avec(bouteille: corrigee);
    return true;
  }

  /// Retourne la meilleure pépite ou bouteille en liste d'envies actuellement HORS CHAMP
  /// à gauche ou à droite, pour afficher une boussole directionnelle sur le bord du viseur AR.
  ({AncreBouteilleAr ancre, bool aGauche})? meilleureAncreHorsChamp({bool platActif = false}) {
    AncreBouteilleAr? meilleure;
    var meilleurRang = -1.0;
    for (final a in _ancres) {
      if (a.estVisible) continue;
      final cx = a.centre.dx;
      final cy = a.centre.dy;
      if (cx < -1.1 || cx > 2.1 || cy < -0.35 || cy > 1.35) continue;
      if (cx >= 0.02 && cx <= 0.98) continue; // hors champ vertical uniquement
      final b = a.bouteille;
      if (b.vin.pontDeCave?.etaitDecevant == true) continue;
      final score = (platActif && b.scoreAccordPlat != null)
          ? b.scoreAccordPlat!
          : (b.scoreAccordPlat ?? b.vin.userMatchScore ?? 0.0);
      final estEnvie = b.envie != null;
      if (!estEnvie && score < 78.0) continue;
      final rang = score + (estEnvie ? 40.0 : 0.0) + (b.vin.pontDeCave?.etaitAime == true ? 12.0 : 0.0);
      if (rang > meilleurRang) {
        meilleurRang = rang;
        meilleure = a;
      }
    }
    if (meilleure == null) return null;
    return (ancre: meilleure, aGauche: meilleure.centre.dx < 0.02);
  }
  void reinitialiser() {
    _precedente = null;
    _derniereTrame = null;
    _dernierGyro = null;
    _scansVidesDeSuite = 0;
    _prochainScanEnPhoto = false;
    _suiviValideTramePrecedente = true;
    _debutStabilite = null;
    _derniereFinCapture = null;
    _cooldownCaptureMs = 850;
    _vitesseLissee = 0.0;
    _tramesInstablesConsecutives = 0;
    _compteurTramesOptiques = 0;
    _aSubiCoupureSuivi = false;
    _gyroDxDepuisOptique = 0.0;
    _gyroDyDepuisOptique = 0.0;
    _fovHorizontalEstime = fovHorizontalRad;
    _fovVerticalEstime = fovVerticalRad;
    _gyroAngleXDepuisOptique = 0.0;
    _gyroAngleYDepuisOptique = 0.0;
    _tramesSansContour = 0;
    _capturesEnVol.clear();
    _grillesCapture.clear();
    _capturesComptees.clear();
    _capturesRecalees.clear();
    _zonesCouvertes.clear();
    _ancres.clear();
    _masques.clear();
    _suiveurBoites.reinitialiser();
    _banqueSlam.reinitialiser();
    _nbRelocSlam = 0;
    _angleGraviteLissee = null;
    _derniereRelocSlamLe = DateTime.fromMillisecondsSinceEpoch(0);
    _derniereDetectionNeuraleLe = DateTime.fromMillisecondsSinceEpoch(0);
    _detecteurNeuralActif = false;
    _derniersContours = const [];
    _nbBouteillesNonAncrees = 0;
    _zonesAnalysees = 0;
    _suiviValide = true;
    _derniersInliers = 9;
    _dernierDxOptique = 0.0;
    _dernierDyOptique = 0.0;
  }

  /// Échantillonne un plan caméra brut (`YUV420` ou `BGRA8888`) en grille portrait `120×160`
  /// en appliquant la rotation capteur ([rotationDegres] : 0, 90, 180 ou 270° horaire).
  ///
  /// Sans cette rotation sur Android (`sensorOrientation = 90°`), les axes X/Y du flux optique
  /// sont tournés à 90° par rapport au gyroscope et font dériver les ancres.
  static Uint8List echantillonnerGrille(
    Uint8List plan, {
    required int largeur,
    required int hauteur,
    required int bytesPerRow,
    int pixelStride = 1,
    int offsetCanal = 0,
    int rotationDegres = 0,
  }) {
    final out = Uint8List(grilleW * grilleH);
    if (largeur <= 0 || hauteur <= 0 || plan.isEmpty) return out;
    final len = plan.length;
    final rot = ((rotationDegres % 360) + 360) % 360;

    for (var gy = 0; gy < grilleH; gy++) {
      final dstBase = gy * grilleW;
      for (var gx = 0; gx < grilleW; gx++) {
        late final int sx;
        late final int sy;
        switch (rot) {
          case 90:
            sx = (gy * largeur) ~/ grilleH;
            sy = hauteur - 1 - ((gx * hauteur) ~/ grilleW);
          case 180:
            sx = largeur - 1 - ((gx * largeur) ~/ grilleW);
            sy = hauteur - 1 - ((gy * hauteur) ~/ grilleH);
          case 270:
            sx = largeur - 1 - ((gy * largeur) ~/ grilleH);
            sy = (gx * hauteur) ~/ grilleW;
          default:
            sx = (gx * largeur) ~/ grilleW;
            sy = (gy * hauteur) ~/ grilleH;
        }
        final idx = sy * bytesPerRow + sx * pixelStride + offsetCanal;
        if (idx >= 0 && idx < len) out[dstBase + gx] = plan[idx];
      }
    }
    return out;
  }

  /// Met à jour les ancres en temps réel (50–60 Hz) depuis le gyroscope 4-DOF
  /// (`omegaX` tangage, `omegaY` lacet, `omegaZ` roulis).
  ///
  /// Retourne `true` si les ancres ont bougé et nécessitent un rafraîchissement visuel.
  bool integrerGyroscope({
    required double omegaX,
    required double omegaY,
    double omegaZ = 0.0,
    required DateTime maintenant,
  }) {
    final prec = _dernierGyro;
    _dernierGyro = maintenant;
    if (prec == null) return false;
    final dt = maintenant.difference(prec).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 0.25) return false;

    final vitesseAngulaire = math.sqrt(omegaX * omegaX + omegaY * omegaY + omegaZ * omegaZ);
    if (vitesseAngulaire > seuilMouvementBrusqueRadS) {
      _suiviValide = false;
      _aSubiCoupureSuivi = true;
      _debutStabilite = null;
      return true;
    }

    // Pivoter à droite (omegaY < 0 sur téléphone portrait) fait glisser la scène vers la gauche (dx < 0).
    final dx = (omegaY * dt) / _fovHorizontalEstime;
    final dy = (-omegaX * dt) / _fovVerticalEstime;
    final rot = omegaZ.abs() > 0.02 ? (omegaZ * dt).clamp(-0.08, 0.08).toDouble() : 0.0;

    // Ne réinitialise la stabilité que sur une vraie rotation de visée (> 0,42 rad/s ≈ 24°/s),
    // jamais sur le micro-tremblement naturel d'une main tenue devant un rayon.
    if (vitesseAngulaire > seuilRotationInstableRadS) {
      _debutStabilite = null;
    }
    if (dx.abs() < 0.0004 && dy.abs() < 0.0004 && rot.abs() < 0.0015) return false;

    _gyroDxDepuisOptique += dx;
    _gyroDyDepuisOptique += dy;
    _gyroAngleXDepuisOptique += -omegaX * dt;
    _gyroAngleYDepuisOptique += omegaY * dt;
    _appliquerTranslation(dx, dy, rotationRad: rot);
    return true;
  }

  /// Aligne doucement le roulis AR sur l'horizon gravitaire réel (accéléromètre `sensors_plus`).
  /// Ignore les secousses de marche et les positions quasi à plat.
  bool integrerAccelerometre({
    required double ax,
    required double ay,
    required double az,
  }) {
    final norm = math.sqrt(ax * ax + ay * ay + az * az);
    if (!norm.isFinite || norm < 8.3 || norm > 11.3 || ay.abs() < 4.5) return false;
    final roulis = math.atan2(ax, ay).clamp(-0.6, 0.6).toDouble();
    final prev = _angleGraviteLissee;
    if (prev == null) {
      _angleGraviteLissee = roulis;
      return false;
    }
    final nouv = prev * 0.92 + roulis * 0.08;
    _angleGraviteLissee = nouv;
    final delta = nouv - prev;
    if (delta.abs() >= 0.0025 && delta.abs() <= 0.05 && _ancres.isNotEmpty) {
      _appliquerTranslation(0.0, 0.0, rotationRad: -delta * 0.35);
      return true;
    }
    return false;
  }

  /// Recale le suivi par corrélation optique multi-patchs NCC (`15 Hz`) et évalue la stabilité
  /// (`0,4 s`) pour auto-déclencher la lecture d'une zone non couverte.
  EtatSuiviAr traiterTrameOptique(Uint8List grille, DateTime maintenant) {
    final nettete = calculerNettete(grille);

    var vitesseNorm = 0.0;
    if (_precedente != null && _derniereTrame != null) {
      final dt = maintenant.difference(_derniereTrame!).inMilliseconds / 1000.0;
      if (dt > 0.01 && dt < 1.0) {
        final priorPxX = (_gyroDxDepuisOptique * grilleW).round().clamp(-24, 24);
        final priorPxY = (_gyroDyDepuisOptique * grilleH).round().clamp(-24, 24);
        final match = estimerDecalageNcc(
          _precedente!,
          grille,
          priorDxPx: priorPxX,
          priorDyPx: priorPxY,
        );
        _derniersInliers = match.inliers;

        if (match.inliers >= minInliersOptiques) {
          _suiviValide = true;
          final totalDx = match.dxPx / grilleW;
          final totalDy = match.dyPx / grilleH;
          _dernierDxOptique = totalDx;
          _dernierDyOptique = totalDy;
          // Auto-calibration continue du FOV propre à la caméra du téléphone (EMA borné).
          if (match.inliers >= 6) {
            if (_gyroAngleYDepuisOptique.abs() >= 0.012 &&
                totalDx.abs() >= 0.008 &&
                (_gyroAngleYDepuisOptique * totalDx) > 0) {
              final fovObs = (_gyroAngleYDepuisOptique / totalDx).clamp(0.55, 1.15).toDouble();
              _fovHorizontalEstime = (_fovHorizontalEstime * 0.85 + fovObs * 0.15).clamp(0.55, 1.15);
            }
            if (_gyroAngleXDepuisOptique.abs() >= 0.012 &&
                totalDy.abs() >= 0.008 &&
                (_gyroAngleXDepuisOptique * totalDy) > 0) {
              final fovObs = (_gyroAngleXDepuisOptique / totalDy).clamp(0.70, 1.45).toDouble();
              _fovVerticalEstime = (_fovVerticalEstime * 0.85 + fovObs * 0.15).clamp(0.70, 1.45);
            }
          }
          // Applique 100 % de la correction optique résiduelle par rapport au gyroscope :
          // le flux optique NCC voit la rotation ET la translation latérale (que le gyro ne voit pas).
          final corrDx = totalDx - _gyroDxDepuisOptique;
          final corrDy = totalDy - _gyroDyDepuisOptique;
          // Lissage doux de l'échelle radiale (avancer / reculer devant le rayon : 3-DOF).
          final echelleLissee = 1.0 + (match.echelle - 1.0) * 0.55;
          _appliquerTranslation(corrDx, corrDy, echelle: echelleLissee);
          vitesseNorm = math.sqrt(totalDx * totalDx + totalDy * totalDy) / dt;
        } else {
          _suiviValide = false;
          _aSubiCoupureSuivi = true;
          vitesseNorm = 1.0;
        }
      }
    }

    _gyroDxDepuisOptique = 0.0;
    _gyroDyDepuisOptique = 0.0;
    _gyroAngleXDepuisOptique = 0.0;
    _gyroAngleYDepuisOptique = 0.0;
    _precedente = grille;
    _derniereTrame = maintenant;
    _compteurTramesOptiques++;

    // V6/V15 : 1) Re-localisation instantanée par templates 15×19 après coupure / regard détourné,
    //             puis repli Visual SLAM Loop Closure (banque d'images-clés 30×40) ;
    //          2) Détection des contours bouteilles + affinage individuel par template + aimantage X (~7,5 Hz).
    if ((_aSubiCoupureSuivi || !_suiviValide) && _ancres.isNotEmpty && nettete >= seuilNetteteAr) {
      var relocalise = _suiviValide && _relocaliserDepuisTemplates(grille);
      if (!relocalise &&
          !_suiviValide &&
          _banqueSlam.taille > 0 &&
          maintenant.difference(_derniereRelocSlamLe).inMilliseconds >= 600) {
        relocalise = _relocaliserDepuisBanqueSlam(grille, maintenant);
      }
      if (relocalise) {
        _aSubiCoupureSuivi = false;
      }
    }
    final neuralRecent = _detecteurNeuralActif &&
        maintenant.difference(_derniereDetectionNeuraleLe).inMilliseconds < 1200;
    if (_compteurTramesOptiques % 2 == 1 || _derniersContours.isEmpty) {
      if (neuralRecent) {
        // Priorité au détecteur neuronal : ne pas laisser l'heuristique créer de faux contours.
        _derniersContours = _suiveurBoites.contoursConfirmes;
      } else {
        final bruts = DetecteurContoursBouteilles.detecter(grille, largeur: grilleW, hauteur: grilleH);
        _suiveurBoites.fusionnerDetections(bruts, sourceNeurale: false);
        _derniersContours = _suiveurBoites.contoursConfirmes;
      }
      if (_derniersContours.any((c) => c.confiance >= 0.42)) {
        _tramesSansContour = 0;
      } else {
        _tramesSansContour = (_tramesSansContour + 1).clamp(0, 60);
      }
      if (_suiviValide && _ancres.isNotEmpty && vitesseNorm < 0.35 && nettete >= seuilNetteteAr) {
        final verrouillees = _affinerAncresParTemplates(grille, vitesseNorm: vitesseNorm, nettete: nettete);
        _aimanterSurContours(verrouillees);
      }
      _nbBouteillesNonAncrees = DetecteurContoursBouteilles.compterNonAncrees(
        _derniersContours,
        _ancres.map((a) => a.centre),
        zonesCouvertes: _zonesCouvertes,
      );
    }

    // Évaluation de la micro-pause nette (240 ms) avec lissage de vitesse et tolérance
    // d'une trame isolée : évite qu'un micro-tremblement main levée bloque les scans suivants.
    // Tant que le suivi est perdu, la vitesse vaut 1,0 par convention, pas par mesure : la lisser ensuite
    // ferait attendre 4 trames de trop (~270 ms) à une caméra déjà immobile. On repart de la mesure.
    final reprise = _suiviValide && !_suiviValideTramePrecedente;
    _vitesseLissee = reprise ? vitesseNorm : (_vitesseLissee * 0.55 + vitesseNorm * 0.45);
    _suiviValideTramePrecedente = _suiviValide;
    final enCooldown = _derniereFinCapture != null &&
        maintenant.difference(_derniereFinCapture!).inMilliseconds < _cooldownCaptureMs;
    final immobileEtNet = !enCooldown &&
        _suiviValide &&
        _vitesseLissee < seuilVitesseStable &&
        nettete >= seuilNetteteAr;
    if (immobileEtNet) {
      _tramesInstablesConsecutives = 0;
      _debutStabilite ??= maintenant;
    } else if (!_suiviValide || enCooldown || _vitesseLissee >= seuilVitesseStable * 2.0) {
      _tramesInstablesConsecutives = 2;
      _debutStabilite = null;
    } else {
      _tramesInstablesConsecutives++;
      if (_tramesInstablesConsecutives >= 2) {
        _debutStabilite = null;
      }
    }

    final prog = _debutStabilite == null
        ? 0.0
        : (maintenant.difference(_debutStabilite!).inMilliseconds / dureeStabiliteRequise.inMilliseconds)
            .clamp(0.0, 1.0);

    if (_ancres.isNotEmpty || _masques.isNotEmpty) {
      _elaguerHorsChamp();
    }

    return EtatSuiviAr(
      suiviValide: _suiviValide,
      inliers: _derniersInliers,
      zoneCouranteCouverte: zoneCentraleDejaCouverte(),
      estStable: prog >= 1.0,
      progressionStabilite: prog,
      nettete: nettete,
      ancres: List.unmodifiable(_ancres),
      contoursDetectes: _derniersContours,
      nbBouteillesNonAncrees: _nbBouteillesNonAncrees,
      sceneContientBouteilles: _ancres.isNotEmpty || _tramesSansContour < 6 || nettete >= 14.0,
    );
  }

  /// Enregistre le départ d'une capture IA afin de compenser tout mouvement pendant la latence réseau.
  int demarrerCaptureZone() {
    final id = _prochaineCaptureId++;
    _capturesEnVol[id] = (dx: 0.0, dy: 0.0, echelle: 1.0);
    if (_precedente != null) {
      _grillesCapture[id] = Uint8List.fromList(_precedente!);
    }
    _debutStabilite = null;
    return id;
  }

  /// Annule une capture en vol (en cas d'erreur réseau ou annulation).
  void annulerCaptureZone(int captureId) {
    _capturesEnVol.remove(captureId);
    _grillesCapture.remove(captureId);
    _capturesComptees.remove(captureId);
    _capturesRecalees.remove(captureId);
  }

  /// Intègre UNE bouteille arrivée en streaming SSE en direct pendant que [captureId] est encore en vol,
  /// sans attendre la fin de la zone (1re bulle dès ~1,2 s !).
  void integrerVinEnFlux(int captureId, BouteilleEnRayon bouteille) {
    final delta = _deltaBorne(_capturesEnVol[captureId]);
    _ajouterOuFusionnerAncre(captureId, bouteille, delta);
  }

  /// Clôture une capture streamée (compte la zone + enregistre les emplacements masqués).
  /// Si [nbVinsRecus] vaut `0` et [masques] est vide (autofocus qui pompe, passant devant la caméra),
  /// la zone n'est PAS bloquée comme « couverte » : on réessaie vite une fois (`0,8 s`), puis plus
  /// doucement (`2,2 s`), car chaque scan compte dans la limite du jour.
  /// [bande] : les étagères réellement envoyées sur un rayon large ; seules celles-ci comptent comme lues.
  /// [lectureParTexte] : la voie texte ne lit que les étiquettes que l'OCR a su déchiffrer. S'il reste
  /// des bouteilles autour, la zone n'est pas marquée comme lue : le scan suivant les photographie.
  /// [maintenant] : l'heure de la session (le rejeu hors ligne) ; par défaut, l'heure réelle.
  void finaliserCaptureFlux(
    int captureId, {
    List<BoiteBouteille> masques = const [],
    int? nbVinsRecus,
    ({double y0, double y1})? bande,
    bool lectureParTexte = false,
    DateTime? maintenant,
  }) {
    final fin = maintenant ?? DateTime.now();
    final delta = _deltaBorne(_capturesEnVol.remove(captureId));
    _grillesCapture.remove(captureId);
    final aEteRecalee = _capturesRecalees.remove(captureId);
    _derniereFinCapture = fin;
    if (nbVinsRecus == 0 && masques.isEmpty) {
      _capturesComptees.remove(captureId);
      _scansVidesDeSuite++;
      _cooldownCaptureMs = _scansVidesDeSuite == 1 ? cooldownPremierScanVideMs : cooldownScansVidesMs;
      return;
    }
    _scansVidesDeSuite = 0;
    _cooldownCaptureMs = 850;
    final resteALire = lectureParTexte &&
        DetecteurContoursBouteilles.compterNonAncrees(
              _derniersContours,
              _ancres.map((a) => a.centre),
              zonesCouvertes: _zonesCouvertes,
            ) >=
            4;
    // Après une lecture par texte incomplète, le scan suivant sera une photo : elle, couvre sa zone.
    _prochainScanEnPhoto = resteALire;
    if (_capturesComptees.add(captureId)) {
      _zonesAnalysees++;
      if (!resteALire) {
        // La photo de deux étagères va d'un bord à l'autre, en pleine définition : les bouteilles des côtés
        // sont lues aussi, il ne faut pas reprendre la même photo pour elles.
        final marge = bande == null ? 0.12 : 0.03;
        _zonesCouvertes.add((
          x0: _projeterCoord(marge, delta.dx, delta.echelle),
          y0: _projeterCoord(bande?.y0 ?? 0.12, delta.dy, delta.echelle),
          x1: _projeterCoord(1.0 - marge, delta.dx, delta.echelle),
          y1: _projeterCoord(bande?.y1 ?? 0.88, delta.dy, delta.echelle),
        ));
      }
    }
    _integrerMasques(captureId, masques, delta);
    if ((nbVinsRecus ?? 0) > 0) {
      _balayerAncresObsoletes(captureId, aEteRecalee: aEteRecalee);
    }
    _elaguerHorsChamp();
    if (_precedente != null && _ancres.any((a) => a.estVisible)) {
      _banqueSlam.enregistrerImageCle(_precedente!, _ancres, fin);
    }
    _nbBouteillesNonAncrees = DetecteurContoursBouteilles.compterNonAncrees(
      _derniersContours,
      _ancres.map((a) => a.centre),
      zonesCouvertes: _zonesCouvertes,
    );
  }

  /// Intègre les bouteilles lues pour [captureId] en compensant exactement le déplacement
  /// survenu entre `t_capture` et `t_reponse`, puis fusionne les doublons.
  void integrerResultatCapture(
    int captureId,
    List<BouteilleEnRayon> nouvelles, {
    List<BoiteBouteille> masques = const [],
  }) {
    final delta = _deltaBorne(_capturesEnVol.remove(captureId));
    _derniereFinCapture = DateTime.now();
    if (_capturesComptees.add(captureId)) {
      _zonesAnalysees++;
      _zonesCouvertes.add((
        x0: _projeterCoord(0.12, delta.dx, delta.echelle),
        y0: _projeterCoord(0.12, delta.dy, delta.echelle),
        x1: _projeterCoord(0.88, delta.dx, delta.echelle),
        y1: _projeterCoord(0.88, delta.dy, delta.echelle),
      ));
    }

    for (final b in nouvelles) {
      _ajouterOuFusionnerAncre(captureId, b, delta);
    }
    _grillesCapture.remove(captureId);
    final aEteRecalee = _capturesRecalees.remove(captureId);
    _integrerMasques(captureId, masques, delta);
    if (nouvelles.isNotEmpty) {
      _balayerAncresObsoletes(captureId, aEteRecalee: aEteRecalee);
    }
    _elaguerHorsChamp();
    if (_precedente != null && _ancres.any((a) => a.estVisible)) {
      _banqueSlam.enregistrerImageCle(_precedente!, _ancres, DateTime.now());
    }
    _nbBouteillesNonAncrees = DetecteurContoursBouteilles.compterNonAncrees(
      _derniersContours,
      _ancres.map((a) => a.centre),
      zonesCouvertes: _zonesCouvertes,
    );
  }

  /// Lorsqu'une nouvelle capture IA confirme des bouteilles dans une zone de l'écran,
  /// purge les anciennes ancres restées empilées sur cette même zone ou parties loin hors champ
  /// afin d'éviter toute rangée fantôme (ex. après un déplacement latéral ou un recul).
  void _balayerAncresObsoletes(int captureId, {required bool aEteRecalee}) {
    final fraiches = [for (final a in _ancres) if (a.zoneId == captureId) a];
    if (fraiches.isEmpty) return;
    var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
    for (final a in fraiches) {
      minX = math.min(minX, a.xmin);
      maxX = math.max(maxX, a.xmax);
      minY = math.min(minY, a.ymin);
      maxY = math.max(maxY, a.ymax);
    }
    final gx0 = minX - 0.12;
    final gx1 = maxX + 0.12;
    final gy0 = minY - 0.15;
    final gy1 = maxY + 0.15;
    _ancres.removeWhere((a) {
      if (a.zoneId == captureId) return false;
      final c = a.centre;
      final horsBande = c.dy < -0.15 || c.dy > 1.05 || c.dx < -0.35 || c.dx > 1.35;
      final chevaucheNeuf = fraiches.any((f) => _iouAncres(a, f) >= 0.25);
      // Si cette capture a recalé toute une zone voisine (même étagère confirmée),
      // on conserve les voisines non superposées et on ne balaie que celles hors bande
      // ou qui chevauchent directement une lecture fraîche (IoU ≥ 0,25).
      // Une ancre que l'image confirme encore (`etiquetteVue`) reste aussi : l'IA ne cite que les 8 à 10
      // bouteilles les plus lisibles, son silence ne prouve pas que le vin a quitté l'étagère.
      final confirmee = a.etiquetteVue && c.dx >= -0.25 && c.dx <= 1.25;
      final recouverteParNeuf = !aEteRecalee &&
          !confirmee &&
          c.dx >= gx0 &&
          c.dx <= gx1 &&
          c.dy >= gy0 &&
          c.dy <= gy1;
      final evincer = horsBande || recouverteParNeuf || chevaucheNeuf;
      if (evincer) {
        onEvictionAncre?.call(a.bouteille.vin.name, 'balayage_obsolete', a.echecsTemplate);
      }
      return evincer;
    });
  }

  /// Borne la compensation de latence 3-DOF pour qu'un mouvement brusque ou une attente réseau
  /// ne projette jamais une rangée fantôme hors du rayon (ex. sur la table ou le sol).
  static ({double dx, double dy, double echelle}) _deltaBorne(({double dx, double dy, double echelle})? brut) {
    if (brut == null) return (dx: 0.0, dy: 0.0, echelle: 1.0);
    return (
      dx: brut.dx.clamp(-0.38, 0.38).toDouble(),
      dy: brut.dy.clamp(-0.24, 0.24).toDouble(),
      echelle: brut.echelle.clamp(0.5, 2.2).toDouble(),
    );
  }

  static double _projeterCoord(double v, double delta, double echelle) =>
      echelle == 1.0 ? (v + delta) : (0.5 + (v - 0.5) * echelle + delta);

  /// Intègre instantanément une bouteille reconnue en local (`< 5 ms`, `0 €` IA) depuis la mémoire
  /// collective (`CacheCollectifRayon`), avec extraction immédiate de son template `15×19`.
  bool integrerAncreCacheLocal(BouteilleEnRayon bouteille) {
    final boxRaw = bouteille.boite;
    if (boxRaw == null) return false;
    final avant = _ancres.length;
    _ajouterOuFusionnerAncre(0, bouteille, (dx: 0.0, dy: 0.0, echelle: 1.0), depuisCache: true);
    _nbBouteillesNonAncrees = DetecteurContoursBouteilles.compterNonAncrees(
      _derniersContours,
      _ancres.map((a) => a.centre),
      zonesCouvertes: _zonesCouvertes,
    );
    return _ancres.length > avant;
  }

  /// Met à jour les métadonnées collectives (prix médian constaté ailleurs, nb d'observations…)
  /// reçues en fin de flux SSE AR sans déplacer les ancres.
  void appliquerEnrichissementCollectif(Map<String, ({double? prixMedian, double? prixMin, int? nbObs})> parCle) {
    if (parCle.isEmpty || _ancres.isEmpty) return;
    for (var i = 0; i < _ancres.length; i++) {
      final a = _ancres[i];
      final cle = a.bouteille.cleVin ??
          EmpreinteEtiquette.cleVin(
            nom: a.bouteille.vin.name,
            producteur: a.bouteille.vin.producer,
            millesime: a.bouteille.vin.vintage,
            typeVin: a.bouteille.vin.wineType,
          );
      final info = parCle[cle];
      if (info == null) continue;
      _ancres[i] = a.avec(
        bouteille: a.bouteille.copyWith(
          cleVin: cle,
          prixConstateMedian: info.prixMedian ?? a.bouteille.prixConstateMedian,
          prixConstateMin: info.prixMin ?? a.bouteille.prixConstateMin,
          nbObservationsComm: info.nbObs ?? a.bouteille.nbObservationsComm,
        ),
      );
    }
  }

  /// Propage une devise détectée tardivement sur toutes les ancres qui n'en ont pas encore.
  void appliquerDeviseManquante(String devise) {
    if (devise.trim().isEmpty || _ancres.isEmpty) return;
    for (var i = 0; i < _ancres.length; i++) {
      final a = _ancres[i];
      if (a.bouteille.vin.devise != null) continue;
      _ancres[i] = a.avec(
        bouteille: a.bouteille.copyWith(
          vin: a.bouteille.vin.copyWith(devise: devise),
        ),
      );
    }
  }

  /// Met à jour les objets [BouteilleEnRayon] de toutes les ancres (ex. changement de plat en direct).
  void remplacerBouteilles(Map<String, BouteilleEnRayon> parVinId) {
    for (var i = 0; i < _ancres.length; i++) {
      final maj = parVinId[_ancres[i].bouteille.vin.id];
      if (maj != null) _ancres[i] = _ancres[i].avec(bouteille: maj);
    }
  }

  void _ajouterOuFusionnerAncre(
    int captureId,
    BouteilleEnRayon b,
    ({double dx, double dy, double echelle}) delta, {
    bool depuisCache = false,
  }) {
    final boxRaw = b.boite;
    if (boxRaw == null) return;
    final box = TuileurPhotoRayon.serrerBoiteUneBouteille(boxRaw);
    final bSerree = b.copyWith(boite: box);
    var ymin = _projeterCoord(box.ymin, delta.dy, delta.echelle);
    var xmin = _projeterCoord(box.xmin, delta.dx, delta.echelle);
    var ymax = _projeterCoord(box.ymax, delta.dy, delta.echelle);
    var xmax = _projeterCoord(box.xmax, delta.dx, delta.echelle);
    // Extrait le template depuis la grille exacte au départ de la capture (là où Gemini est pixel-exact),
    // puis recale immédiatement la boîte sur la trame courante si la scène a glissé pendant la latence IA.
    final grilleCap = captureId != 0 ? _grillesCapture[captureId] : null;
    Float32List? tpl = grilleCap != null
        ? extraireTemplateLabel(grilleCap, box.ymin, box.xmin, box.ymax, box.xmax)
        : null;
    if (tpl != null && _precedente != null && captureId != 0) {
      final predCx = (((xmin + xmax) * 0.5) * grilleW).round();
      final predCy = ((ymin + (ymax - ymin) * 0.56) * grilleH).round();
      final snap = chercherTemplateLabel(
        _precedente!,
        tpl,
        predX: predCx,
        predY: predCy,
        rx: 14,
        ry: 10,
      );
      if (snap.zncc >= 0.72) {
        final sdx = (snap.cx - predCx) / grilleW;
        final sdy = (snap.cy - predCy) / grilleH;
        ymin += sdy;
        ymax += sdy;
        xmin += sdx;
        xmax += sdx;
      }
    } else if (tpl == null && _precedente != null) {
      tpl = extraireTemplateLabel(_precedente!, ymin, xmin, ymax, xmax);
    }
    final cand = AncreBouteilleAr(
      bouteille: bSerree,
      ymin: ymin,
      xmin: xmin,
      ymax: ymax,
      xmax: xmax,
      zoneId: captureId,
      templateLabel: tpl,
      depuisCache: depuisCache,
    );
    // Si une bouteille masquée occupait cet emplacement, elle est désormais lue -> on la retire !
    _masques.removeWhere((m) =>
        (m.centre.dx - cand.centre.dx).abs() < 0.08 && (m.centre.dy - cand.centre.dy).abs() < 0.10);

    final idxExistant = _ancres.indexWhere((a) => _memeAncre(a, cand));
    if (idxExistant == -1) {
      _ancres.add(cand);
    } else {
      final ancien = _ancres[idxExistant];
      final memeVin = _memeIdentiteVin(ancien.bouteille, bSerree);
      // Une lecture IA fraîche remplace toujours une ancre de cache ou un vin différent / plus ancien.
      // Si c'est le même vin et que la lecture fraîche manque de prix/promo/pontDeCave, on complète sans régresser.
      final BouteilleEnRayon garde;
      if (depuisCache && !ancien.depuisCache) {
        garde = ancien.bouteille;
      } else if (!ancien.depuisCache &&
          EmpreinteEtiquette.estIdentiteFiable(
            nom: ancien.bouteille.vin.name,
            producteur: ancien.bouteille.vin.producer,
          ) &&
          !EmpreinteEtiquette.estIdentiteFiable(
            nom: bSerree.vin.name,
            producteur: bSerree.vin.producer,
          )) {
        // Ne jamais dégrader une ancre fiable (ex. « Château La Rouvière ») avec un nom tronqué (« Chateau »).
        final vNew = bSerree.vin;
        final vOld = ancien.bouteille.vin;
        garde = ancien.bouteille.copyWith(
          vin: vOld.copyWith(
            bottlePrice: vNew.bottlePrice ?? vOld.bottlePrice,
            devise: vNew.devise ?? vOld.devise,
            vintage: vOld.vintage ?? vNew.vintage,
            pontDeCave: vNew.pontDeCave ?? vOld.pontDeCave,
          ),
          prixBarre: bSerree.prixBarre ?? ancien.bouteille.prixBarre,
          mentionPromo: bSerree.mentionPromo ?? ancien.bouteille.mentionPromo,
          promoLot: bSerree.promoLot ?? ancien.bouteille.promoLot,
        );
      } else if (!memeVin || ancien.depuisCache) {
        garde = bSerree;
      } else {
        final vNew = bSerree.vin;
        final vOld = ancien.bouteille.vin;
        final vFusionne = vNew.copyWith(
          bottlePrice: vNew.bottlePrice ?? vOld.bottlePrice,
          devise: vNew.devise ?? vOld.devise,
          pontDeCave: vNew.pontDeCave ?? vOld.pontDeCave,
        );
        garde = bSerree.copyWith(
          vin: vFusionne,
          prixBarre: bSerree.prixBarre ?? ancien.bouteille.prixBarre,
          mentionPromo: bSerree.mentionPromo ?? ancien.bouteille.mentionPromo,
          promoLot: bSerree.promoLot ?? ancien.bouteille.promoLot,
        );
      }
      final memeCapture = captureId != 0 && ancien.zoneId == captureId;
      final garderBoiteAncienne =
          memeCapture && (ancien.centre.dx - 0.5).abs() <= (cand.centre.dx - 0.5).abs();
      final estEncoreCache = depuisCache && ancien.depuisCache;
      final snapDx = cand.centre.dx - ancien.centre.dx;
      final snapDy = cand.centre.dy - ancien.centre.dy;
      _ancres[idxExistant] = AncreBouteilleAr(
        bouteille: garde,
        ymin: garderBoiteAncienne ? ancien.ymin : cand.ymin,
        xmin: garderBoiteAncienne ? ancien.xmin : cand.xmin,
        ymax: garderBoiteAncienne ? ancien.ymax : cand.ymax,
        xmax: garderBoiteAncienne ? ancien.xmax : cand.xmax,
        zoneId: captureId != 0 ? captureId : ancien.zoneId,
        templateLabel: garderBoiteAncienne
            ? (ancien.templateLabel ?? tpl)
            : (tpl ?? ancien.templateLabel),
        depuisCache: estEncoreCache,
      );
      // Recalage global de dérive : si un vin FIABLE déjà connu d'une zone précédente est relu
      // avec une vraie dérive de scène (≥ 14 % d'écran, ex. dérive verticale du gyro sur la table),
      // on recale d'un coup toutes les autres ancres de cette ancienne zone sur la vraie rangée !
      // Ne jamais recaler sur un nom générique seul (« Malbec », « Rioja »…) qui peut matcher une autre étagère.
      final normSnap = math.sqrt(snapDx * snapDx + snapDy * snapDy);
      final identiteRecalageFiable = EmpreinteEtiquette.estIdentiteFiable(
        nom: garde.vin.name,
        producteur: garde.vin.producer,
      );
      if (captureId != 0 &&
          ancien.zoneId != captureId &&
          identiteRecalageFiable &&
          _capturesRecalees.add(captureId) &&
          normSnap >= 0.14 &&
          snapDx.abs() <= 0.55 &&
          snapDy.abs() <= 0.55) {
        final zoneAncienne = ancien.zoneId;
        for (var i = 0; i < _ancres.length; i++) {
          if (i == idxExistant) continue;
          if (_ancres[i].zoneId == zoneAncienne) {
            _ancres[i] = _ancres[i].translater(snapDx, snapDy);
          }
        }
        for (var i = 0; i < _masques.length; i++) {
          if (_masques[i].zoneId == zoneAncienne) {
            _masques[i] = _masques[i].translater(snapDx, snapDy);
          }
        }
      }
      // Supprime tout autre doublon résiduel du même vin, selon la même règle que la fusion :
      // un nom générique ne vaut que sur sa rangée, sinon l'étagère du dessous disparaîtrait ici.
      final gardee = _ancres[idxExistant];
      for (var i = _ancres.length - 1; i >= 0; i--) {
        if (identical(_ancres[i], gardee)) continue;
        final autre = _ancres[i];
        final memeCap = captureId != 0 && autre.zoneId == captureId;
        final estDoublon = memeCap || _unNomGenerique(autre, gardee)
            ? _memeVinSurLaRangee(autre, gardee, memeCapture: memeCap)
            : _memeIdentiteVin(autre.bouteille, garde);
        if (estDoublon) {
          _ancres.removeAt(i);
        }
      }
    }
  }

  void _integrerMasques(int captureId, List<BoiteBouteille> masques, ({double dx, double dy, double echelle}) delta) {
    for (final box in masques) {
      final m = AncreMasqueeAr(
        ymin: _projeterCoord(box.ymin, delta.dy, delta.echelle),
        xmin: _projeterCoord(box.xmin, delta.dx, delta.echelle),
        ymax: _projeterCoord(box.ymax, delta.dy, delta.echelle),
        xmax: _projeterCoord(box.xmax, delta.dx, delta.echelle),
        zoneId: captureId,
      );
      final dejaLu = _ancres.any((a) =>
          (a.centre.dx - m.centre.dx).abs() < 0.08 && (a.centre.dy - m.centre.dy).abs() < 0.10);
      if (dejaLu) continue;
      final dejaMasque = _masques.any((o) =>
          (o.centre.dx - m.centre.dx).abs() < 0.07 && (o.centre.dy - m.centre.dy).abs() < 0.09);
      if (!dejaMasque) _masques.add(m);
    }
  }

  void _elaguerHorsChamp() {
    _ancres.removeWhere((a) {
      final hors = a.centre.dx < -1.2 || a.centre.dx > 2.2 || a.centre.dy < -0.55 || a.centre.dy > 1.45;
      if (hors) {
        onEvictionAncre?.call(a.bouteille.vin.name, 'hors_champ', a.echecsTemplate);
      }
      return hors;
    });
    _masques.removeWhere((m) => m.centre.dx < -1.2 || m.centre.dx > 2.2 || m.centre.dy < -0.55 || m.centre.dy > 1.45);
  }

  /// Vrai devant un rayon de magasin pris de loin (≥ 14 petites bouteilles sur ≥ 3 étagères).
  bool get rayonLarge => DetecteurContoursBouteilles.estRayonLarge(_derniersContours);

  /// Les deux étagères à photographier maintenant sur un rayon large, ou `null` pour le cadre entier
  /// (rayon serré, tout est lu, ou premier essai resté vide : on change alors de cadrage).
  ({double y0, double y1})? bandeRayonLargeALire() => _etageresALire()?.bande;

  ({bool paireLisible, ({double y0, double y1})? bande})? _etageresALire() {
    if (!rayonLarge || _scansVidesDeSuite == 1) return null;
    return DetecteurContoursBouteilles.choisirEtageres(
      _derniersContours,
      aLire: (c) =>
          DetecteurContoursBouteilles.compterNonAncrees(
            [c],
            _ancres.map((a) => a.centre),
            zonesCouvertes: _zonesCouvertes,
          ) >
          0,
    );
  }

  /// Vrai si au moins 72 % de la fenêtre active `[0.12..0.88] × [0.15..0.85]` est déjà couverte
  /// par une zone lue **ET** qu'il n'y a pas au moins 2 bouteilles physiques non ancrées en vue
  /// (ainsi, dès qu'on se décale vers 2 nouvelles bouteilles à gauche/droite, le scan repart !).
  /// Sur un rayon large, la question est plus simple : reste-t-il deux étagères qui valent une photo ?
  bool zoneCentraleDejaCouverte() {
    if (_zonesCouvertes.isNotEmpty || _ancres.isNotEmpty) {
      final etageres = _etageresALire();
      if (etageres != null && etageres.paireLisible) return etageres.bande == null;
    }
    if (_zonesCouvertes.isEmpty) {
      // Si toutes les bouteilles physiques visibles ont déjà été reconnues via le cache collectif,
      // inutile de lancer un appel IA !
      if (_ancres.isNotEmpty && _derniersContours.isNotEmpty && _nbBouteillesNonAncrees == 0) {
        return true;
      }
      return false;
    }
    if (_nbBouteillesNonAncrees >= 2) return false;
    // Part de la fenêtre active couverte par l'ENSEMBLE des zones lues : sur un rayon large, deux lectures
    // de deux étagères valent une lecture entière.
    const rx0 = 0.12, ry0 = 0.15, rx1 = 0.88, ry1 = 0.85;
    const pas = 16;
    var couverts = 0;
    for (var iy = 0; iy < pas; iy++) {
      final y = ry0 + (iy + 0.5) / pas * (ry1 - ry0);
      for (var ix = 0; ix < pas; ix++) {
        final x = rx0 + (ix + 0.5) / pas * (rx1 - rx0);
        if (_zonesCouvertes.any((z) => x >= z.x0 && x <= z.x1 && y >= z.y0 && y <= z.y1)) couverts++;
      }
    }
    return couverts >= 0.72 * pas * pas;
  }

  /// Extrait un template luminance `15×19` centré et normalisé L2 sur le cœur d'étiquette.
  static Float32List? extraireTemplateLabel(
    Uint8List grille,
    double ymin,
    double xmin,
    double ymax,
    double xmax,
  ) {
    if (grille.length < grilleW * grilleH) return null;
    final cx = (((xmin + xmax) * 0.5) * grilleW).round();
    final cy = ((ymin + (ymax - ymin) * 0.56) * grilleH).round();
    if (cx < tplHalfW || cx >= grilleW - tplHalfW || cy < tplHalfH || cy >= grilleH - tplHalfH) {
      return null;
    }
    final out = Float32List(tplLen);
    var sum = 0.0;
    var k = 0;
    for (var dy = -tplHalfH; dy <= tplHalfH; dy++) {
      final row = (cy + dy) * grilleW + (cx - tplHalfW);
      for (var dx = 0; dx <= tplHalfW * 2; dx++) {
        final v = grille[row + dx].toDouble();
        out[k++] = v;
        sum += v;
      }
    }
    final mean = sum / tplLen;
    var normSq = 0.0;
    for (var i = 0; i < tplLen; i++) {
      final d = out[i] - mean;
      out[i] = d;
      normSq += d * d;
    }
    if (normSq < 350.0) return null; // zone uniforme (pas une vraie étiquette texturée)
    final inv = 1.0 / math.sqrt(normSq);
    for (var i = 0; i < tplLen; i++) {
      out[i] *= inv;
    }
    return out;
  }

  /// Recherche un template `15×19` autour de `(predX, predY)` dans un rayon `(rx, ry)` par ZNCC.
  static ({int cx, int cy, double zncc}) chercherTemplateLabel(
    Uint8List grille,
    Float32List template, {
    required int predX,
    required int predY,
    int rx = 5,
    int ry = 5,
    int pasGrossier = 2,
  }) {
    double scoreA(int cx, int cy) {
      if (cx < tplHalfW || cx >= grilleW - tplHalfW || cy < tplHalfH || cy >= grilleH - tplHalfH) {
        return -2.0;
      }
      var sum = 0.0;
      var sum2 = 0.0;
      var dot = 0.0;
      var k = 0;
      for (var dy = -tplHalfH; dy <= tplHalfH; dy++) {
        final row = (cy + dy) * grilleW + (cx - tplHalfW);
        for (var dx = 0; dx <= tplHalfW * 2; dx++) {
          final v = grille[row + dx].toDouble();
          sum += v;
          sum2 += v * v;
          dot += template[k++] * v;
        }
      }
      final varS = sum2 - (sum * sum) / tplLen;
      if (varS < 350.0) return -2.0;
      return dot / math.sqrt(varS);
    }

    var best = scoreA(predX, predY);
    var bx = predX;
    var by = predY;
    for (var cy = predY - ry; cy <= predY + ry; cy += pasGrossier) {
      for (var cx = predX - rx; cx <= predX + rx; cx += pasGrossier) {
        final sc = scoreA(cx, cy);
        if (sc > best) {
          best = sc;
          bx = cx;
          by = cy;
        }
      }
    }
    final fx = bx;
    final fy = by;
    for (var cy = fy - 1; cy <= fy + 1; cy++) {
      for (var cx = fx - 1; cx <= fx + 1; cx++) {
        final sc = scoreA(cx, cy);
        if (sc > best) {
          best = sc;
          bx = cx;
          by = cy;
        }
      }
    }
    return (cx: bx, cy: by, zncc: best);
  }

  /// Affinage individuel par bouteille (`±7×5 px`, ZNCC ≥ 0,72) : annule la parallaxe perspective
  /// et évince les ancres devenues obsolètes lorsque leur étiquette n'est plus là (`echecsTemplate >= 5`).
  Set<int> _affinerAncresParTemplates(
    Uint8List grille, {
    double vitesseNorm = 0.0,
    double nettete = 0.0,
  }) {
    final verrouillees = <int>{};
    final aEvincer = <int>[];
    var traitees = 0;
    final peutVerifierAbsence = nettete >= seuilNetteteAr && vitesseNorm < 0.18;
    for (var i = 0; i < _ancres.length && traitees < 10; i++) {
      final a = _ancres[i];
      if (!a.estVisible) continue;
      if (a.templateLabel == null) {
        if (!peutVerifierAbsence) continue;
        traitees++;
        final aContourProche = _derniersContours.any(
          (c) => (c.centre.dx - a.centre.dx).abs() <= 0.08 && (c.centre.dy - a.centre.dy).abs() <= 0.14,
        );
        if (aContourProche) {
          if (a.echecsTemplate != 0) _ancres[i] = a.avec(echecsTemplate: 0);
        } else {
          final echecs = a.echecsTemplate + 1;
          _ancres[i] = a.avec(echecsTemplate: echecs);
          if (echecs >= 6) aEvincer.add(i);
        }
        continue;
      }
      traitees++;
      final c = a.centreEtiquette;
      final predX = (c.dx * grilleW).round();
      final predY = (c.dy * grilleH).round();
      final res = chercherTemplateLabel(
        grille,
        a.templateLabel!,
        predX: predX,
        predY: predY,
        rx: 7,
        ry: 5,
      );
      if (res.zncc >= 0.72) {
        verrouillees.add(i);
        final dx = ((res.cx - predX) / grilleW) * 0.52;
        final dy = ((res.cy - predY) / grilleH) * 0.52;
        if (dx.abs() > 0.0025 || dy.abs() > 0.0025) {
          _ancres[i] = a.avec(echecsTemplate: 0, etiquetteVue: true).translater(dx, dy);
        } else if (a.echecsTemplate != 0 || !a.etiquetteVue) {
          _ancres[i] = a.avec(echecsTemplate: 0, etiquetteVue: true);
        }
      } else if (res.zncc < 0.55 && peutVerifierAbsence && _etiquetteEntiere(predX, predY)) {
        // Un reflet verre/LED (ZNCC 0,55..0,71) ne compte pas comme une absence :
        // on n'évince que si l'étiquette a réellement disparu face à une caméra stable.
        final echecs = a.echecsTemplate + 1;
        _ancres[i] = a.avec(echecsTemplate: echecs, etiquetteVue: false);
        if (echecs >= 5) {
          final retrouvee = _retrouverEtiquette(grille, i);
          if (retrouvee != null) {
            verrouillees.add(i);
            _ancres[i] = a.avec(echecsTemplate: 0, etiquetteVue: true).translater(retrouvee.dx, retrouvee.dy);
          } else {
            aEvincer.add(i);
          }
        }
      }
    }
    if (aEvincer.isNotEmpty) {
      final evincees = <Offset>[];
      for (final idx in aEvincer.reversed) {
        final a = _ancres[idx];
        final raison = a.templateLabel == null ? 'sans_contour' : 'template_perdu';
        onEvictionAncre?.call(a.bouteille.vin.name, raison, a.echecsTemplate);
        evincees.add(a.centre);
        _ancres.removeAt(idx);
      }
      // Retire les zones couvertes recouvrant une ancre évincée afin de relancer un scan propre.
      _zonesCouvertes.removeWhere((z) => evincees.any(
            (pt) => pt.dx >= z.x0 && pt.dx <= z.x1 && pt.dy >= z.y0 && pt.dy <= z.y1,
          ));
    }
    return verrouillees;
  }

  /// L'étiquette tient-elle entière dans l'image, avec un peu de marge ? Au bord, la fenêtre de
  /// comparaison sort du cadre : une note basse dit que la bouteille quitte l'écran, pas l'étagère.
  static bool _etiquetteEntiere(int cx, int cy) =>
      cx >= tplHalfW + _margeBordPx &&
      cx < grilleW - tplHalfW - _margeBordPx &&
      cy >= tplHalfH + _margeBordPx &&
      cy < grilleH - tplHalfH - _margeBordPx;

  static const int _margeBordPx = 5;

  /// Dernière chance avant d'effacer une bulle : son étiquette est souvent encore à l'écran, un peu plus
  /// loin que la recherche fine (`±7×5 px`). Cherche à `±24×16 px` et rend le déplacement à appliquer,
  /// ou `null` si l'étiquette est vraiment partie ou si une autre bulle occupe déjà la place.
  Offset? _retrouverEtiquette(Uint8List grille, int index) {
    final a = _ancres[index];
    final c = a.centreEtiquette;
    final predX = (c.dx * grilleW).round();
    final predY = (c.dy * grilleH).round();
    final res = chercherTemplateLabel(
      grille,
      a.templateLabel!,
      predX: predX,
      predY: predY,
      rx: 24,
      ry: 16,
      pasGrossier: 2,
    );
    if (res.zncc < seuilEtiquetteRetrouvee) return null;
    final d = Offset((res.cx - predX) / grilleW, (res.cy - predY) / grilleH);
    final cible = a.translater(d.dx, d.dy);
    for (var j = 0; j < _ancres.length; j++) {
      if (j != index && _iouAncres(_ancres[j], cible) >= 0.30) return null;
    }
    return d;
  }

  /// Aimantage doux sur les contours physiques détectés (`alpha = 0,20`) pour les ancres non
  /// encore verrouillées par template : empêche la dérive horizontale progressive sur les rayons.
  void _aimanterSurContours(Set<int> dejaVerrouillees) {
    if (_derniersContours.isEmpty) return;
    for (var i = 0; i < _ancres.length; i++) {
      if (dejaVerrouillees.contains(i)) continue;
      final a = _ancres[i];
      if (!a.estVisible) continue;
      ContourBouteilleDetecte? proche;
      var bestDist = 0.036;
      for (final c in _derniersContours) {
        if (c.confiance < 0.45) continue;
        final dx = (c.centre.dx - a.centre.dx).abs();
        final dy = (c.centre.dy - a.centre.dy).abs();
        if (dx < bestDist && dy < 0.11) {
          bestDist = dx;
          proche = c;
        }
      }
      if (proche != null) {
        final nudgeX = (proche.centre.dx - a.centre.dx) * 0.20;
        if (nudgeX.abs() > 0.0025) {
          _ancres[i] = a.translater(nudgeX, 0.0);
        }
      }
    }
  }

  /// Re-localisation instantanée après avoir détourné le téléphone puis ramené vers le rayon :
  /// recherche large (`±30 px`) sur les templates connus + consensus médian → zéro dérive, 0 € IA !
  bool _relocaliserDepuisTemplates(Uint8List grille) {
    final matchs = <({int idx, double dx, double dy, double zncc})>[];
    for (var i = 0; i < _ancres.length && matchs.length < 6; i++) {
      final a = _ancres[i];
      if (a.templateLabel == null) continue;
      final c = a.centreEtiquette;
      if (c.dx < -0.35 || c.dx > 1.35 || c.dy < -0.25 || c.dy > 1.25) continue;
      final predX = (c.dx * grilleW).round().clamp(tplHalfW + 1, grilleW - tplHalfW - 2);
      final predY = (c.dy * grilleH).round().clamp(tplHalfH + 1, grilleH - tplHalfH - 2);
      final res = chercherTemplateLabel(
        grille,
        a.templateLabel!,
        predX: predX,
        predY: predY,
        rx: 30,
        ry: 20,
        pasGrossier: 3,
      );
      if (res.zncc >= 0.83) {
        final dx = (res.cx / grilleW) - c.dx;
        final dy = (res.cy / grilleH) - c.dy;
        matchs.add((idx: i, dx: dx, dy: dy, zncc: res.zncc));
      }
    }
    if (matchs.isEmpty) return false;
    final dxs = [for (final m in matchs) m.dx]..sort();
    final dys = [for (final m in matchs) m.dy]..sort();
    final medDx = dxs[dxs.length ~/ 2];
    final medDy = dys[dys.length ~/ 2];
    if (medDx.abs() <= 0.55 && medDy.abs() <= 0.45) {
      _appliquerTranslation(medDx, medDy);
      return true;
    }
    return false;
  }

  /// Fermeture de boucle Visual SLAM : retrouve une étagère déjà scannée dans [_banqueSlam]
  /// et replace exactement toutes ses bouteilles en `< 2 ms` (`0 €` IA).
  /// Exige ZNCC >= 0,82, dérive >= 0,08 et absence de chevauchement (IoU < 0,30) pour éviter tout doublon.
  bool _relocaliserDepuisBanqueSlam(Uint8List grille, DateTime maintenant) {
    final hit = _banqueSlam.relocaliser(grille);
    if (hit == null || hit.zncc < 0.82) return false;
    var recalees = 0;
    for (final refAncre in hit.imageCle.ancres) {
      final idx = _ancres.indexWhere((a) => a.bouteille.vin.id == refAncre.vinId);
      if (idx < 0) continue;
      final cur = _ancres[idx];
      final cible = AncreBouteilleAr(
        bouteille: cur.bouteille,
        ymin: refAncre.ymin + hit.dy,
        xmin: refAncre.xmin + hit.dx,
        ymax: refAncre.ymax + hit.dy,
        xmax: refAncre.xmax + hit.dx,
        zoneId: cur.zoneId,
        templateLabel: cur.templateLabel,
        depuisCache: cur.depuisCache,
        echecsTemplate: 0,
      );
      final dx = cible.centre.dx - cur.centre.dx;
      final dy = cible.centre.dy - cur.centre.dy;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 0.08) continue;
      var chevauche = false;
      for (var j = 0; j < _ancres.length; j++) {
        if (j == idx) continue;
        if (_iouAncres(_ancres[j], cible) >= 0.30) {
          chevauche = true;
          break;
        }
      }
      if (chevauche) continue;
      _ancres[idx] = cible;
      recalees++;
    }
    if (recalees == 0) return false;
    _suiviValide = true;
    _aSubiCoupureSuivi = false;
    _nbRelocSlam++;
    _derniereRelocSlamLe = maintenant;
    return true;
  }

  void _appliquerTranslation(double dx, double dy, {double echelle = 1.0, double rotationRad = 0.0}) {
    final s = (echelle - 1.0).abs() < 0.002 ? 1.0 : echelle.clamp(0.35, 3.0);
    final r = rotationRad.abs() < 0.0015 ? 0.0 : rotationRad;
    if (dx == 0 && dy == 0 && s == 1.0 && r == 0.0) return;
    for (var i = 0; i < _ancres.length; i++) {
      _ancres[i] = _ancres[i].translater(dx, dy, echelle: s, rotationRad: r);
    }
    for (var i = 0; i < _masques.length; i++) {
      _masques[i] = _masques[i].translater(dx, dy, echelle: s, rotationRad: r);
    }
    _suiveurBoites.predireMouvement(dx, dy, echelle: s, rotationRad: r);
    if (_detecteurNeuralActif) {
      _derniersContours = _suiveurBoites.contoursConfirmes;
    }
    for (var i = 0; i < _zonesCouvertes.length; i++) {
      final z = _zonesCouvertes[i];
      if (s == 1.0) {
        _zonesCouvertes[i] = (x0: z.x0 + dx, y0: z.y0 + dy, x1: z.x1 + dx, y1: z.y1 + dy);
      } else {
        double sc(double v, double delta) => 0.5 + (v - 0.5) * s + delta;
        _zonesCouvertes[i] = (
          x0: sc(z.x0, dx),
          y0: sc(z.y0, dy),
          x1: sc(z.x1, dx),
          y1: sc(z.y1, dy),
        );
      }
    }
    for (final id in _capturesEnVol.keys.toList()) {
      final c = _capturesEnVol[id]!;
      _capturesEnVol[id] = (
        dx: c.dx * s + dx,
        dy: c.dy * s + dy,
        echelle: (c.echelle * s).clamp(0.45, 2.5),
      );
    }
  }

  static double _iouAncres(AncreBouteilleAr a, AncreBouteilleAr b) {
    final ix0 = math.max(a.xmin, b.xmin);
    final iy0 = math.max(a.ymin, b.ymin);
    final ix1 = math.min(a.xmax, b.xmax);
    final iy1 = math.min(a.ymax, b.ymax);
    if (ix1 <= ix0 || iy1 <= iy0) return 0.0;
    final inter = (ix1 - ix0) * (iy1 - iy0);
    final union = a.largeur * a.hauteur + b.largeur * b.hauteur - inter;
    return union > 0 ? inter / union : 0.0;
  }

  static bool _memeIdentiteStricteFacing(BouteilleEnRayon a, BouteilleEnRayon b) {
    if (a.vin.vintage != null && b.vin.vintage != null && a.vin.vintage != b.vin.vintage) {
      return false;
    }
    if (a.vin.wineType.isNotEmpty &&
        b.vin.wineType.isNotEmpty &&
        a.vin.wineType.toLowerCase() != b.vin.wineType.toLowerCase()) {
      return false;
    }
    String norm(String s) => sansAccents(s)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
    final nomA = norm(a.vin.name);
    final nomB = norm(b.vin.name);
    if (nomA.isEmpty || nomA != nomB) return false;
    return norm(a.vin.producer) == norm(b.vin.producer);
  }

  static bool _memeAncre(AncreBouteilleAr a, AncreBouteilleAr b) {
    final dx = (a.centre.dx - b.centre.dx).abs();
    final dy = (a.centre.dy - b.centre.dy).abs();
    final iou = _iouAncres(a, b);
    // Même capture IA : déduplique les facings strictement identiques côte à côte (supermarché)
    // sans jamais fusionner deux producteurs distincts (deux Bandol voisins) ni deux étagères.
    if (a.zoneId == b.zoneId && a.zoneId != 0) {
      return iou >= 0.55 || _memeVinSurLaRangee(a, b, memeCapture: true);
    }
    // Captures différentes : seuil spatial resserré + IoU + identité vin normalisée anti-rangée fantôme.
    final seuilDx = math.min(0.055, 0.45 * math.min(a.largeur, b.largeur));
    if (dx <= seuilDx && dy <= 0.09) return true;
    if (iou >= 0.35) return true;
    if (_unNomGenerique(a, b)) return dx <= 0.90 && _memeVinSurLaRangee(a, b, memeCapture: false);
    if (_memeIdentiteVin(a.bouteille, b.bouteille) && dx <= 0.90 && dy <= 0.75) {
      return true;
    }
    // Tolère une erreur OCR de millésime entre deux scans distincts si les ancres sont proches.
    if (_memeIdentiteVin(a.bouteille, b.bouteille, ignorerMillesime: true) && dx <= 0.35 && dy <= 0.30) {
      return true;
    }
    return false;
  }

  /// Écart vertical maximal entre deux bouteilles posées sur la même étagère.
  static const double _memeRangeeDy = 0.14;

  /// « Malbec », « Rioja » ou « Bordeaux » seul : un nom que trois vins d'un même rayon peuvent porter.
  static bool _unNomGenerique(AncreBouteilleAr a, AncreBouteilleAr b) => [a, b].any(
        (x) => !EmpreinteEtiquette.estIdentiteFiable(
          nom: x.bouteille.vin.name,
          producteur: x.bouteille.vin.producer,
        ),
      );

  /// Le même vin répété côte à côte (les facings d'un supermarché) : la même étagère, et le même prix
  /// quand le nom est générique. Un « Malbec » à £8 en haut et un « Malbec » à £10 au milieu sont deux
  /// vins : les fondre en une seule bulle faisait disparaître une étagère entière.
  static bool _memeVinSurLaRangee(AncreBouteilleAr a, AncreBouteilleAr b, {required bool memeCapture}) {
    if ((a.centre.dy - b.centre.dy).abs() > _memeRangeeDy) return false;
    final memeNom = memeCapture
        ? _memeIdentiteStricteFacing(a.bouteille, b.bouteille)
        : _memeIdentiteVin(a.bouteille, b.bouteille);
    return memeNom && (!_unNomGenerique(a, b) || _prixCompatibles(a.bouteille, b.bouteille));
  }

  /// Vrai si l'un des deux prix manque, ou s'ils sont égaux au centime près.
  static bool _prixCompatibles(BouteilleEnRayon a, BouteilleEnRayon b) {
    final pa = a.vin.bottlePrice;
    final pb = b.vin.bottlePrice;
    return pa == null || pb == null || (pa - pb).abs() < 0.01;
  }

  static bool _memeIdentiteVin(
    BouteilleEnRayon a,
    BouteilleEnRayon b, {
    bool ignorerMillesime = false,
  }) {
    if (!ignorerMillesime &&
        a.vin.vintage != null &&
        b.vin.vintage != null &&
        a.vin.vintage != b.vin.vintage) {
      return false;
    }
    // Ne jamais fusionner deux couleurs différentes d'une même cuvée côte à côte (ex. Rosé + Blanc).
    if (a.vin.wineType.isNotEmpty &&
        b.vin.wineType.isNotEmpty &&
        a.vin.wineType.toLowerCase() != b.vin.wineType.toLowerCase()) {
      return false;
    }
    const vides = {'chateau', 'domaine', 'clos', 'maison', 'cuvee', 'grand', 'cru', 'rouge', 'blanc', 'rose', 'vin', 'de', 'du', 'des', 'la', 'le', 'les'};
    Set<String> tokens(BouteilleEnRayon x) => {
          for (final t in sansAccents('${x.vin.producer} ${x.vin.name}')
              .toLowerCase()
              .split(RegExp(r'[^a-z0-9]+')))
            if (t.length >= 3 && !vides.contains(t) && int.tryParse(t) == null) t,
        };
    final ta = tokens(a);
    final tb = tokens(b);
    if (ta.isEmpty || tb.isEmpty) return false;
    var communs = ta.intersection(tb).length;
    if (communs == 0) {
      // Tolère 1 caractère d'écart OCR sur un nom d'au moins 5 lettres (ex. « Menuda » ↔ « Menude »).
      for (final x in ta) {
        if (x.length < 5) continue;
        if (tb.any((y) => y.length >= 5 && distanceEditionAuPlus1(x, y))) {
          communs++;
          break;
        }
      }
    }
    final minLen = math.min(ta.length, tb.length);
    final maxLen = math.max(ta.length, tb.length);
    // Un nom court générique (« Bandol ») ne doit jamais absorber un domaine précis voisin (« Château la Rouvière Bandol »).
    if (minLen == 1 && maxLen >= 2) return false;
    return communs >= 1 && (communs == minLen || (communs >= 2 && communs / minLen >= 0.65));
  }

  /// Vrai si les deux mots ne diffèrent que d'une lettre au plus (ajoutée, ôtée ou remplacée).
  static bool distanceEditionAuPlus1(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    if (a == b) return true;
    var i = 0, j = 0, diff = 0;
    while (i < a.length && j < b.length) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        i++;
        j++;
        continue;
      }
      diff++;
      if (diff > 1) return false;
      if (a.length == b.length) {
        i++;
        j++;
      } else if (a.length > b.length) {
        i++;
      } else {
        j++;
      }
    }
    if (i < a.length || j < b.length) diff++;
    return diff <= 1;
  }

  /// Luminance moyenne rapide (`0..255`, pas de 4 px, `~0,04 ms`) pour l'auto-exposition adaptative.
  static double calculerLuminanceMoyenne(Uint8List grille) {
    const total = grilleW * grilleH;
    if (grille.length < total) return 0.0;
    var somme = 0;
    var compte = 0;
    for (var i = 0; i < total; i += 4) {
      somme += grille[i];
      compte++;
    }
    return compte > 0 ? somme / compte : 0.0;
  }

  /// Netteté spatiale moyenne sur la grille `120×160`.
  static double calculerNettete(Uint8List grille) {
    if (grille.length < grilleW * grilleH) return 0.0;
    var somme = 0;
    var compte = 0;
    for (var r = 8; r < grilleH - 8; r += 2) {
      final base = r * grilleW;
      final suiv = (r + 1) * grilleW;
      for (var c = 8; c < grilleW - 8; c += 2) {
        final v = grille[base + c];
        somme += (grille[base + c + 1] - v).abs() + (grille[suiv + c] - v).abs();
        compte++;
      }
    }
    return compte > 0 ? somme / compte : 0.0;
  }

  /// Suit 9 patchs `11×11` (3×3) entre [g1] et [g2] autour du prior gyroscopique, avec filtrage
  /// médian des outliers ET estimation radiale 3-DOF (`dx, dy, echelle`) quand l'utilisateur
  /// se rapproche ou s'éloigne d'une bouteille (`~1–2 ms` en Dart AOT).
  static ({double dxPx, double dyPx, double echelle, int inliers}) estimerDecalageNcc(
    Uint8List g1,
    Uint8List g2, {
    int priorDxPx = 0,
    int priorDyPx = 0,
    int rayonRechercheX = 12,
    int rayonRechercheY = 8,
  }) {
    if (g1.length < grilleW * grilleH || g2.length < grilleW * grilleH) {
      return (dxPx: 0.0, dyPx: 0.0, echelle: 1.0, inliers: 0);
    }
    const half = 5;
    const cols = [32, 60, 88];
    const rows = [42, 80, 118];
    final candidats = <({int cx, int cy, int dx, int dy, double ncc})>[];

    for (final cy in rows) {
      for (final cx in cols) {
        final m = _suivreUnPatch(
          g1,
          g2,
          cx: cx,
          cy: cy,
          half: half,
          priorDx: priorDxPx,
          priorDy: priorDyPx,
          rx: rayonRechercheX,
          ry: rayonRechercheY,
        );
        if (m.ncc >= 0.65) {
          candidats.add((cx: cx, cy: cy, dx: m.dx, dy: m.dy, ncc: m.ncc));
        }
      }
    }

    if (candidats.isEmpty) {
      return (dxPx: priorDxPx.toDouble(), dyPx: priorDyPx.toDouble(), echelle: 1.0, inliers: 0);
    }

    final dxs = [for (final c in candidats) c.dx]..sort();
    final dys = [for (final c in candidats) c.dy]..sort();
    final medX = dxs[dxs.length ~/ 2];
    final medY = dys[dys.length ~/ 2];

    // Garde uniquement les inliers cohérents à ±4 px autour de la médiane (tolère un léger zoom radial).
    final inliers = [
      for (final c in candidats)
        if ((c.dx - medX).abs() <= 4 && (c.dy - medY).abs() <= 4) c,
    ];
    if (inliers.isEmpty) {
      return (dxPx: medX.toDouble(), dyPx: medY.toDouble(), echelle: 1.0, inliers: 1);
    }
    final avgX = inliers.fold<int>(0, (s, c) => s + c.dx) / inliers.length;
    final avgY = inliers.fold<int>(0, (s, c) => s + c.dy) / inliers.length;

    // Estimation 3-DOF de l'échelle radiale autour du centre (60, 80) par moindres carrés :
    // exige ≥ 6 inliers et borne strictement la variation pour résister au carrelage répétitif.
    var echelle = 1.0;
    if (inliers.length >= 6) {
      const centerX = grilleW * 0.5;
      const centerY = grilleH * 0.5;
      var num = 0.0;
      var den = 0.0;
      for (final c in inliers) {
        final rx = c.cx - centerX;
        final ry = c.cy - centerY;
        num += rx * (c.dx - avgX) + ry * (c.dy - avgY);
        den += rx * rx + ry * ry;
      }
      if (den > 200.0) {
        final deltaScale = (num / den).clamp(-0.025, 0.025);
        // Zone morte < 1,2 % pour éviter toute respiration sur caméra immobile / texture répétitive.
        if (deltaScale.abs() >= 0.012) {
          echelle = 1.0 + deltaScale;
        }
      }
    }
    return (dxPx: avgX, dyPx: avgY, echelle: echelle, inliers: inliers.length);
  }

  static ({int dx, int dy, double ncc}) _suivreUnPatch(
    Uint8List g1,
    Uint8List g2, {
    required int cx,
    required int cy,
    required int half,
    required int priorDx,
    required int priorDy,
    required int rx,
    required int ry,
  }) {
    final cote = half * 2 + 1;
    final n = cote * cote;
    final tmpl = Float64List(n);
    var sumT = 0.0;
    var k = 0;
    for (var dy = -half; dy <= half; dy++) {
      final row = (cy + dy) * grilleW;
      for (var dx = -half; dx <= half; dx++) {
        final v = g1[row + cx + dx].toDouble();
        tmpl[k++] = v;
        sumT += v;
      }
    }
    final meanT = sumT / n;
    var normT2 = 0.0;
    for (var i = 0; i < n; i++) {
      final d = tmpl[i] - meanT;
      tmpl[i] = d;
      normT2 += d * d;
    }
    if (normT2 < 200.0) return (dx: priorDx, dy: priorDy, ncc: 0.0); // zone uniforme sans texture
    final normT = math.sqrt(normT2);

    double scoreA(int sx, int sy) {
      if (cx + sx - half < 0 || cx + sx + half >= grilleW || cy + sy - half < 0 || cy + sy + half >= grilleH) {
        return -2.0;
      }
      var sumS = 0.0;
      var dot = 0.0;
      var sumS2 = 0.0;
      var idx = 0;
      for (var dy = -half; dy <= half; dy++) {
        final row = (cy + sy + dy) * grilleW + (cx + sx);
        for (var dx = -half; dx <= half; dx++) {
          final v = g2[row + dx].toDouble();
          sumS += v;
          sumS2 += v * v;
          dot += tmpl[idx++] * v;
        }
      }
      final varS = sumS2 - (sumS * sumS) / n;
      if (varS < 200.0) return -2.0;
      return dot / (normT * math.sqrt(varS));
    }

    var bestNcc = -2.0;
    var bestDx = priorDx;
    var bestDy = priorDy;
    // Teste toujours (0, 0) et le prior exact avant la passe pas-de-2 (évite de rater un pic
    // net immobile quand le prior gyro vaut ±1 px impair).
    for (final (sx, sy) in [(0, 0), (priorDx, priorDy)]) {
      final sc = scoreA(sx, sy);
      if (sc > bestNcc) {
        bestNcc = sc;
        bestDx = sx;
        bestDy = sy;
      }
    }
    // Passe grossière pas de 2 px autour du prior gyroscopique.
    for (var sy = priorDy - ry; sy <= priorDy + ry; sy += 2) {
      for (var sx = priorDx - rx; sx <= priorDx + rx; sx += 2) {
        final sc = scoreA(sx, sy);
        if (sc > bestNcc) {
          bestNcc = sc;
          bestDx = sx;
          bestDy = sy;
        }
      }
    }
    // Raffinement ±1 px autour du pic.
    final bx = bestDx;
    final by = bestDy;
    for (var sy = by - 1; sy <= by + 1; sy++) {
      for (var sx = bx - 1; sx <= bx + 1; sx++) {
        final sc = scoreA(sx, sy);
        if (sc > bestNcc) {
          bestNcc = sc;
          bestDx = sx;
          bestDy = sy;
        }
      }
    }
    return (dx: bestDx, dy: bestDy, ncc: bestNcc);
  }
}
