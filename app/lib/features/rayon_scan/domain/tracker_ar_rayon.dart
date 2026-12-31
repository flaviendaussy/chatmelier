import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import 'ancre_ar.dart';
import 'carte_rayon.dart';
import 'detecteur_contours_bouteilles.dart';
import 'empreinte_etiquette.dart';
import 'identite_bouteille_ar.dart';
import 'rayon_scanne.dart';
import 'recalage_ar.dart';
import 'suiveur_boites_bouteilles_ar.dart';
import 'tuileur_photo_rayon.dart';

export 'ancre_ar.dart';

/// Un vin lu, posé sur la carte par son étiquette.
class _VinPose {
  BouteilleEnRayon bouteille;
  Repere repere;

  /// La bouteille autour de son étiquette, dans l'image clé où elle est posée (demi-largeurs d'image).
  double gauche, haut, droite, bas;
  int zoneId;
  bool depuisCache;
  int? absentDepuisMs;

  _VinPose(this.bouteille, this.repere, this.gauche, this.haut, this.droite, this.bas, this.zoneId, this.depuisCache);
}

/// Une bouteille vue mais pas lue.
class _Marque {
  final Repere repere;
  final double demiL, demiH;
  final int zoneId;

  _Marque(this.repere, this.demiL, this.demiH, this.zoneId);
}

typedef _Vue = ({int cle, Homographie depuisCle});

/// Ce que la Loupe a lu, et où c'est.
///
/// La carte du rayon ([CarteRayon]) tient les places : chaque vin y est posé par son étiquette, une fois, et n'en
/// bouge plus. Ici, on décide ce qui est le même vin, ce qui a déjà été lu, et quand la main est assez posée pour
/// lire la suite.
class TrackerArRayon {
  static const int grilleW = 120;
  static const int grilleH = 160;

  /// Nombre de scans par session, ou `null` : pas de plafond (décision de Flavien, 30/12/2026, le temps
  /// des essais ; un rayon large demande deux ou trois scans par vue). La limite du serveur reste.
  final int? maxZonesParSession;

  /// Hauteur sur largeur de l'image du flux, en portrait.
  final double ratio;

  /// Retard de l'aperçu à l'écran sur la réalité. L'image analysée, elle, arrive plus tard encore.
  final double retardApercuMs;

  final CarteRayon _carte;

  TrackerArRayon({
    this.maxZonesParSession,
    this.ratio = 16 / 9,
    this.retardApercuMs = 60,
    int retardImageMs = 60,
  }) : _carte = CarteRayon(ratio: ratio, retardImageMs: retardImageMs);

  /// Micro-pause courte pour un verrouillage vif et naturel en magasin.
  static const Duration dureeStabiliteRequise = Duration(milliseconds: 240);

  /// Vitesse à l'écran (largeurs par seconde) d'une main posée.
  static const double seuilVitesseStable = 0.15;
  static const double seuilNetteteAr = 5.5;

  /// Attente après un scan sans aucun vin : courte la première fois (l'autofocus, un passant), longue
  /// ensuite, pour ne pas brûler la limite du jour devant un rayon qui n'a rien à lire.
  static const int cooldownPremierScanVideMs = 800;
  static const int cooldownScansVidesMs = 2200;

  /// Une étiquette introuvable sur des images nettes pendant ce temps a quitté l'étagère.
  static const int absenceMaxMs = 2500;

  DateTime? _debutStabilite;
  DateTime? _derniereFinCapture;
  int _cooldownCaptureMs = 850;
  int _scansVidesDeSuite = 0;
  bool _prochainScanEnPhoto = false;
  int _tramesInstables = 0;
  int _compteur = 0;
  int _tMs = 0;
  bool _suiviAvant = true;
  int _nbRetours = 0;
  double _dernierDx = 0, _dernierDy = 0;

  final Map<int, _Vue> _capturesEnVol = {};
  final Set<int> _capturesComptees = {};
  int _prochaineCaptureId = 1;
  int _zonesAnalysees = 0;

  final List<_VinPose> _vins = [];
  final List<_Marque> _marques = [];
  final List<({_Vue vue, double x0, double y0, double x1, double y1})> _zonesLues = [];

  // Les mêmes, dans les coordonnées de l'image affichée.
  List<AncreBouteilleAr> _ancres = const [];
  List<AncreMasqueeAr> _masques = const [];
  List<({double x0, double y0, double x1, double y1})> _zonesCouvertes = const [];

  final SuiveurBoitesBouteillesAr _suiveurBoites = SuiveurBoitesBouteillesAr();
  DateTime? _derniereDetectionNeurale;
  List<ContourBouteilleDetecte> _derniersContours = const [];
  int _tramesSansContour = 0;
  int _nbBouteillesNonAncrees = 0;

  /// Diagnostic (boîte noire, banc) : une bulle retirée, et pourquoi.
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
  double get dernierDxOptique => _dernierDx;
  double get dernierDyOptique => _dernierDy;
  double get fovHorizontalEstime => 2 * math.atan(1 / _carte.focale);
  double get fovVerticalEstime => 2 * math.atan(ratio / _carte.focale);
  int get nbImagesClesSlam => _carte.imagesCles.length;
  int get nbRelocSlam => _nbRetours;

  /// Le retard de l'image appris sur ce téléphone, à redonner à la session suivante.
  int get retardImageMs => _carte.retardImageMs.round();

  /// Remet des vins déjà lus à leur place sur la vue courante (rejeu d'une session enregistrée en cours de route).
  @visibleForTesting
  void restaurerEtatInitialPourRejeu({List<AncreBouteilleAr> ancres = const []}) {
    _vins.clear();
    final vue = _vueCourante();
    if (vue == null) return;
    for (final a in ancres) {
      _poser(a.zoneId, vue, a.bouteille.copyWith(boite: a.boiteBornee), depuisCache: a.depuisCache);
    }
    _rafraichir(_tMs);
  }

  /// Le zoom de la caméra a été multiplié par [ratioZoom].
  void appliquerChangementZoom(double ratioZoom) {
    if (!ratioZoom.isFinite || ratioZoom <= 0.25 || ratioZoom >= 4.0) return;
    if ((ratioZoom - 1.0).abs() < 0.01) return;
    _carte.zoomer(ratioZoom);
    _suiveurBoites.predireMouvement(0, 0, echelle: ratioZoom, rotationRad: 0);
    _rafraichir(_tMs);
  }

  /// Des bouteilles vues par le détecteur du téléphone : elles priment sur l'heuristique de la grille.
  void injecterContoursNeuraux(List<ContourBouteilleDetecte> contours, DateTime maintenant) {
    _derniereDetectionNeurale = maintenant;
    _suiveurBoites.fusionnerDetections(contours, sourceNeurale: true);
    _noterContours();
    _compterNonAncrees();
  }

  void _noterContours() {
    _derniersContours = _suiveurBoites.contoursConfirmes;
    _tramesSansContour =
        _derniersContours.any((c) => c.confiance >= 0.42) ? 0 : (_tramesSansContour + 1).clamp(0, 60);
  }

  void _compterNonAncrees() {
    _nbBouteillesNonAncrees = DetecteurContoursBouteilles.compterNonAncrees(
      _derniersContours,
      [for (final a in _ancres) if (!a.horsCarte) a.centre],
      zonesCouvertes: _zonesCouvertes,
    );
  }

  void _majBouteille(int i, BouteilleEnRayon b) {
    _vins[i].bouteille = b;
    _ancres = [for (final a in _ancres) identical(a, _ancres[i]) ? a.avec(bouteille: b) : a];
  }

  /// Une bouteille corrigée à la main garde sa place.
  bool remplacerBouteilleAncre(String ancienVinId, BouteilleEnRayon corrigee) {
    final i = _vins.indexWhere((v) => v.bouteille.vin.id == ancienVinId);
    if (i < 0) return false;
    _majBouteille(i, corrigee);
    return true;
  }

  /// Les mêmes vins, avec d'autres notes (changement de plat ou de convives).
  void remplacerBouteilles(Map<String, BouteilleEnRayon> parVinId) {
    for (var i = 0; i < _vins.length; i++) {
      final maj = parVinId[_vins[i].bouteille.vin.id];
      if (maj != null) _majBouteille(i, maj);
    }
  }

  /// Retourne la meilleure pépite ou bouteille en liste d'envies actuellement HORS CHAMP
  /// à gauche ou à droite, pour afficher une boussole directionnelle sur le bord du viseur AR.
  ({AncreBouteilleAr ancre, bool aGauche})? meilleureAncreHorsChamp({bool platActif = false}) {
    AncreBouteilleAr? meilleure;
    var meilleurRang = -1.0;
    for (final a in _ancres) {
      if (a.estVisible || a.horsCarte) continue;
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
    _carte.vider();
    _vins.clear();
    _marques.clear();
    _zonesLues.clear();
    _ancres = const [];
    _masques = const [];
    _zonesCouvertes = const [];
    _capturesEnVol.clear();
    _capturesComptees.clear();
    _suiveurBoites.reinitialiser();
    _derniereDetectionNeurale = null;
    _derniersContours = const [];
    _tramesSansContour = 0;
    _nbBouteillesNonAncrees = 0;
    _debutStabilite = null;
    _derniereFinCapture = null;
    _cooldownCaptureMs = 850;
    _scansVidesDeSuite = 0;
    _prochainScanEnPhoto = false;
    _tramesInstables = 0;
    _compteur = 0;
    _suiviAvant = true;
    _nbRetours = 0;
    _zonesAnalysees = 0;
    _dernierDx = _dernierDy = 0;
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

  /// Une mesure du gyroscope (`omegaX` tangage, `omegaY` lacet, `omegaZ` roulis, rad/s). Rend `true` si les
  /// bulles ont bougé à l'écran.
  bool integrerGyroscope({
    required double omegaX,
    required double omegaY,
    double omegaZ = 0.0,
    required DateTime maintenant,
  }) {
    final t = maintenant.millisecondsSinceEpoch;
    _carte.gyro(t, omegaX, omegaY, omegaZ);
    if (_vins.isEmpty && _marques.isEmpty) return false;
    if (omegaX.abs() + omegaY.abs() + omegaZ.abs() < 0.012 && _carte.vitesse < 0.02) return false;
    _rafraichir(t);
    return true;
  }

  /// Les bulles à leur place pour l'image que l'écran montre à [maintenant].
  void afficherA(DateTime maintenant) => _rafraichir(maintenant.millisecondsSinceEpoch);

  /// Recalcule la place des bulles pour l'image que l'écran montre en ce moment.
  void _rafraichir(int tMs) {
    final h = _carte.avanceAffichage(tMs, retardApercuMs);
    _ancres = [
      for (final v in _vins)
        v.repere.place
            ? _ancre(v, h.px(v.repere.cx, v.repere.cy), h.py(v.repere.cx, v.repere.cy), v.repere.echelle)
            : _ancre(v, v.repere.cx, v.repere.cy, v.repere.echelle, horsCarte: true),
    ];
    _masques = [
      for (final m in _marques)
        _masque(m, h.px(m.repere.cx, m.repere.cy), h.py(m.repere.cx, m.repere.cy), horsCarte: !m.repere.place),
    ];
  }

  double _x01(double x) => (x + 1) / 2;
  double _y01(double y) => (y / ratio + 1) / 2;

  AncreBouteilleAr _ancre(_VinPose v, double x, double y, double e, {bool horsCarte = false}) => AncreBouteilleAr(
        bouteille: v.bouteille,
        xmin: _x01(x - v.gauche * e),
        ymin: _y01(y - v.haut * e),
        xmax: _x01(x + v.droite * e),
        ymax: _y01(y + v.bas * e),
        zoneId: v.zoneId,
        etiquette: Offset(_x01(x), _y01(y)),
        depuisCache: v.depuisCache,
        horsCarte: horsCarte,
      );

  AncreMasqueeAr _masque(_Marque m, double x, double y, {bool horsCarte = false}) => AncreMasqueeAr(
        xmin: _x01(x - m.demiL * m.repere.echelle),
        ymin: _y01(y - m.demiH * m.repere.echelle),
        xmax: _x01(x + m.demiL * m.repere.echelle),
        ymax: _y01(y + m.demiH * m.repere.echelle),
        zoneId: m.zoneId,
        horsCarte: horsCarte,
      );

  /// Les zones lues, là où elles sont dans l'image courante.
  void _replacerZones() {
    final out = <({double x0, double y0, double x1, double y1})>[];
    for (final z in _zonesLues) {
      final k = _carte.depuisCle(z.vue.cle);
      if (k == null) continue;
      final h = k * z.vue.depuisCle.inverse();
      var x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
      var devant = true;
      for (final (x, y) in [(z.x0, z.y0), (z.x1, z.y0), (z.x0, z.y1), (z.x1, z.y1)]) {
        final cx = x * 2 - 1, cy = (y * 2 - 1) * ratio;
        if (h.profondeur(cx, cy) <= 0.2) {
          devant = false;
          break;
        }
        final px = _x01(h.px(cx, cy)), py = _y01(h.py(cx, cy));
        x0 = math.min(x0, px);
        x1 = math.max(x1, px);
        y0 = math.min(y0, py);
        y1 = math.max(y1, py);
      }
      if (devant) out.add((x0: x0, y0: y0, x1: x1, y1: y1));
    }
    _zonesCouvertes = out;
  }

  /// Une image de la caméra : le téléphone se retrouve sur la carte, les bulles suivent, et l'on sait si la main
  /// est assez posée pour lire la suite.
  EtatSuiviAr traiterTrameOptique(Uint8List grille, DateTime maintenant) {
    final t = _tMs = maintenant.millisecondsSinceEpoch;
    final nettete = calculerNettete(grille);
    _carte.trame(grille, grilleW, grilleH, t, nettete: nettete);
    final suivi = _carte.suivi;
    if (suivi && !_suiviAvant) _nbRetours++;

    final avant = _carte.posePrecedente;
    if (suivi && avant != null) {
      final pas = _carte.pose * avant.inverse();
      _dernierDx = pas.px(0, 0) / 2;
      _dernierDy = pas.py(0, 0) / (2 * ratio);
      _suiveurBoites.predireMouvement(_dernierDx, _dernierDy, echelle: pas.echelleEn(0, 0), rotationRad: 0);
    } else {
      _dernierDx = _dernierDy = 0;
    }
    _rafraichir(t);
    _replacerZones();

    if (_compteur++ % 2 == 0 || _derniersContours.isEmpty) {
      final neurale = _derniereDetectionNeurale;
      if (neurale == null || maintenant.difference(neurale).inMilliseconds >= 1200) {
        _suiveurBoites.fusionnerDetections(
          DetecteurContoursBouteilles.detecter(grille, largeur: grilleW, hauteur: grilleH),
          sourceNeurale: false,
        );
      }
      _noterContours();
    }
    if (suivi) _retirerAbsentes(t);
    _compterNonAncrees();

    final progression = _evaluerPause(maintenant, nettete, suivi);
    _suiviAvant = suivi;
    return EtatSuiviAr(
      suiviValide: suivi,
      inliers: (_carte.score * 9).round().clamp(0, 9),
      zoneCouranteCouverte: zoneCentraleDejaCouverte(),
      estStable: progression >= 1.0,
      progressionStabilite: progression,
      nettete: nettete,
      ancres: ancres,
      aLire: masques,
      contoursDetectes: _derniersContours,
      nbBouteillesNonAncrees: _nbBouteillesNonAncrees,
      sceneContientBouteilles: _ancres.any((a) => a.estVisible) || _tramesSansContour < 6 || nettete >= 14.0,
      perdu: !suivi,
    );
  }

  double _evaluerPause(DateTime maintenant, double nettete, bool suivi) {
    // La carte compte en demi-largeurs d'image. Au retour d'une perte, sa vitesse repart de la mesure.
    final vitesse = suivi ? _carte.vitesse / 2 : 1.0;
    final fin = _derniereFinCapture;
    final enAttente = fin != null && maintenant.difference(fin).inMilliseconds < _cooldownCaptureMs;
    if (!enAttente && suivi && vitesse < seuilVitesseStable && nettete >= seuilNetteteAr) {
      _tramesInstables = 0;
      _debutStabilite ??= maintenant;
    } else if (!suivi || enAttente || vitesse >= seuilVitesseStable * 2.0 || ++_tramesInstables >= 2) {
      _debutStabilite = null;
    }
    final debut = _debutStabilite;
    if (debut == null) return 0;
    return (maintenant.difference(debut).inMilliseconds / dureeStabiliteRequise.inMilliseconds).clamp(0.0, 1.0);
  }

  /// Une étiquette que des images nettes ne montrent plus à sa place : quelqu'un a pris la bouteille. Une main qui
  /// passe devant ne suffit pas, il faut que cela dure, et que les voisines soient bien là.
  void _retirerAbsentes(int tMs) {
    final vus = _vins.where((v) => v.repere.place && v.repere.ressemblance >= 0.62).length;
    for (final v in [..._vins]) {
      final r = v.repere;
      // Une bulle posée sur un mur ou une étagère vide n'a aucun motif à retrouver : elle part aussi.
      final surDuVide = r.ressemblance == 0 && r.verifications > 0;
      if (!r.place || r.absences == 0 && !surDuVide) {
        v.absentDepuisMs = null;
        continue;
      }
      final depuis = v.absentDepuisMs ??= tMs;
      final essais = surDuVide ? r.verifications : r.absences;
      if (essais < 8 || tMs - depuis < absenceMaxMs || vus == 0 && _vins.length > 1 && !surDuVide) continue;
      onEvictionAncre?.call(v.bouteille.vin.name, surDuVide ? 'zone_vide' : 'etiquette_partie', essais);
      _retirer(v);
    }
    if (_ancres.length != _vins.length) _rafraichir(tMs);
  }

  void _retirer(_VinPose v) {
    _carte.oublier(v.repere);
    _vins.remove(v);
  }

  // ── Lire une zone ─────────────────────────────────────────────────────────────

  _Vue? _vueCourante() {
    if (_carte.imagesCles.isEmpty) _carte.amorcer(_tMs);
    return _carte.ancrage;
  }

  /// Une lecture part maintenant : on retient la vue, pour poser les réponses au bon endroit quel que soit le
  /// mouvement fait entre-temps.
  int demarrerCaptureZone() {
    final id = _prochaineCaptureId++;
    final vue = _vueCourante();
    if (vue != null) _capturesEnVol[id] = vue;
    _debutStabilite = null;
    return id;
  }

  /// La lecture n'aboutira pas (réseau, annulation).
  void annulerCaptureZone(int captureId) {
    _capturesEnVol.remove(captureId);
    _capturesComptees.remove(captureId);
  }

  /// Une bouteille de la lecture [captureId], dès qu'elle arrive.
  void integrerVinEnFlux(int captureId, BouteilleEnRayon bouteille) {
    final vue = _capturesEnVol[captureId];
    if (vue == null) return;
    _poser(captureId, vue, bouteille, depuisCache: false);
    _rafraichir(_tMs);
  }

  /// Toutes les bouteilles d'une lecture d'un coup.
  void integrerResultatCapture(
    int captureId,
    List<BouteilleEnRayon> nouvelles, {
    List<BoiteBouteille> masques = const [],
  }) {
    for (final b in nouvelles) {
      integrerVinEnFlux(captureId, b);
    }
    finaliserCaptureFlux(captureId, masques: masques);
  }

  /// Clôt une lecture : la zone est lue, sauf si rien n'en est sorti.
  ///
  /// Si [nbVinsRecus] vaut `0` et [masques] est vide (autofocus qui pompe, passant devant la caméra), on réessaie
  /// vite une fois, puis plus doucement, car chaque scan compte dans la limite du jour.
  /// [bande] : les étagères réellement envoyées sur un rayon large ; seules celles-ci comptent comme lues.
  /// [lectureParTexte] : la voie texte ne lit que les étiquettes que le téléphone a su déchiffrer. S'il reste des
  /// bouteilles autour, la zone n'est pas marquée comme lue : le scan suivant les photographie.
  /// [maintenant] : l'heure de la session (le rejeu hors ligne) ; par défaut, l'heure réelle.
  void finaliserCaptureFlux(
    int captureId, {
    List<BoiteBouteille> masques = const [],
    int? nbVinsRecus,
    ({double y0, double y1})? bande,
    bool lectureParTexte = false,
    DateTime? maintenant,
  }) {
    final vue = _capturesEnVol.remove(captureId);
    _derniereFinCapture = maintenant ?? DateTime.now();
    if (nbVinsRecus == 0 && masques.isEmpty) {
      _capturesComptees.remove(captureId);
      _scansVidesDeSuite++;
      _cooldownCaptureMs = _scansVidesDeSuite == 1 ? cooldownPremierScanVideMs : cooldownScansVidesMs;
      return;
    }
    _scansVidesDeSuite = 0;
    _cooldownCaptureMs = 850;
    _compterNonAncrees();
    final resteALire = lectureParTexte && _nbBouteillesNonAncrees >= 4;
    // Après une lecture par texte incomplète, le scan suivant sera une photo : elle, couvre sa zone.
    _prochainScanEnPhoto = resteALire;
    if (_capturesComptees.add(captureId)) {
      _zonesAnalysees++;
      if (!resteALire && vue != null) {
        // La photo de deux étagères va d'un bord à l'autre, en pleine définition : les bouteilles des côtés
        // sont lues aussi, il ne faut pas reprendre la même photo pour elles.
        final marge = bande == null ? 0.12 : 0.03;
        _zonesLues.add((vue: vue, x0: marge, y0: bande?.y0 ?? 0.12, x1: 1 - marge, y1: bande?.y1 ?? 0.88));
      }
    }
    if (vue != null) _marquer(captureId, vue, masques);
    _rafraichir(_tMs);
    _replacerZones();
    _compterNonAncrees();
  }

  /// Une bouteille reconnue par le téléphone seul (cave, journal, mémoire collective), sur l'image courante.
  bool integrerAncreCacheLocal(BouteilleEnRayon bouteille) {
    final vue = _vueCourante();
    if (bouteille.boite == null || vue == null) return false;
    final avant = _vins.length;
    _poser(0, vue, bouteille, depuisCache: true);
    _rafraichir(_tMs);
    _compterNonAncrees();
    return _vins.length > avant;
  }

  AncreBouteilleAr? _surVue(_VinPose v, Homographie vue, int ile) {
    final p = _carte.projeter(v.repere, vue, ile);
    return p == null ? null : _ancre(v, p.x, p.y, p.echelle);
  }

  void _poser(int captureId, _Vue prise, BouteilleEnRayon b, {required bool depuisCache}) {
    final brute = b.boite;
    final vue = _carte.vueDepuis(prise.cle, prise.depuisCle);
    if (brute == null || vue == null) return;
    final boite = TuileurPhotoRayon.serrerBoiteUneBouteille(brute);
    final neuf = b.copyWith(boite: boite);
    final cand = AncreBouteilleAr(
      bouteille: neuf,
      ymin: boite.ymin,
      xmin: boite.xmin,
      ymax: boite.ymax,
      xmax: boite.xmax,
      zoneId: captureId,
      depuisCache: depuisCache,
    );
    _marques.removeWhere((m) {
      final p = _carte.projeter(m.repere, vue.vue, vue.ile);
      if (p == null) return false;
      final lue = (_x01(p.x) - cand.centreEtiquette.dx).abs() < 0.08 && (_y01(p.y) - cand.centreEtiquette.dy).abs() < 0.10;
      if (lue) _carte.oublier(m.repere);
      return lue;
    });

    // Les vins connus, vus depuis cette lecture : même endroit d'abord, même vin juste à côté ensuite.
    final ici = [
      for (final v in _vins)
        if (_surVue(v, vue.vue, vue.ile) case final a?) (vin: v, ancre: a),
    ];
    ({_VinPose vin, AncreBouteilleAr ancre})? hote;
    var ecart = double.infinity;
    for (final h in ici) {
      if (h.vin.zoneId == captureId && captureId != 0) continue;
      final d = (h.ancre.centreEtiquette - cand.centreEtiquette).distanceSquared;
      final meme = IdentiteBouteilleAr.memeIdentiteVin(h.vin.bouteille, neuf, ignorerMillesime: true);
      // Le même vin d'abord ; un autre nom ne prend la place que s'il est vraiment lu au même endroit, sinon la
      // bouteille d'à côté volerait la bulle.
      if (!(meme ? IdentiteBouteilleAr.memePlace(h.ancre, cand) : IdentiteBouteilleAr.memeEtiquette(h.ancre, cand))) {
        continue;
      }
      if (d + (meme ? 0 : 1) < ecart) {
        ecart = d + (meme ? 0 : 1);
        hote = h;
      }
    }
    for (final h in ici) {
      if (hote == null && IdentiteBouteilleAr.memeVinProche(h.ancre, cand)) hote = h;
    }
    final v = hote?.vin;
    if (v == null) {
      final neufPose = _poserSur(cand, vue);
      if (neufPose != null) _vins.add(neufPose);
      return;
    }

    final garde = IdentiteBouteilleAr.fusionner(
      v.bouteille,
      neuf,
      ancienDepuisCache: v.depuisCache,
      nouveauDepuisCache: depuisCache,
    );
    // Une bulle que l'image confirme ne bouge pas. Dans une même lecture, la façade la plus centrale l'emporte.
    final a = hote!.ancre;
    final garderPlace = v.zoneId == captureId && captureId != 0
        ? (a.centre.dx - 0.5).abs() <= (cand.centre.dx - 0.5).abs()
        : v.repere.ressemblance >= 0.62 && v.repere.absences == 0 && a.estVisible;
    if (!garderPlace) {
      if (_poserSur(cand, vue) case final p?) {
        _carte.oublier(v.repere);
        v
          ..repere = p.repere
          ..gauche = p.gauche
          ..haut = p.haut
          ..droite = p.droite
          ..bas = p.bas;
      }
    }
    v
      ..bouteille = garde
      ..zoneId = captureId != 0 ? captureId : v.zoneId
      ..depuisCache = depuisCache && v.depuisCache;

    // Le même vin lu deux fois à côté ne garde qu'une bulle ; un nom générique ne vaut que sur sa rangée.
    final gardee = _surVue(v, vue.vue, vue.ile);
    if (gardee == null) return;
    for (final h in ici) {
      if (identical(h.vin, v)) continue;
      final memeLecture = captureId != 0 && h.vin.zoneId == captureId;
      final double_ = memeLecture || IdentiteBouteilleAr.unNomGenerique(h.ancre, gardee)
          ? IdentiteBouteilleAr.memeVinSurLaRangee(h.ancre, gardee, memeCapture: memeLecture)
          : IdentiteBouteilleAr.memeIdentiteVin(h.vin.bouteille, garde) &&
              (h.ancre.centre.dx - gardee.centre.dx).abs() <= 0.90;
      if (double_) _retirer(h.vin);
    }
  }

  /// Pose la bouteille sur la carte, par son étiquette.
  _VinPose? _poserSur(AncreBouteilleAr c, ({Homographie vue, int ile}) vue) {
    final e = c.centreEtiquette;
    final x = e.dx * 2 - 1, y = (e.dy * 2 - 1) * ratio;
    final demiL = (c.largeur * 0.8).clamp(0.05, 0.16);
    final r = _carte.poser(x, y, vue.vue, ile: vue.ile, demiL: demiL, demiH: demiL * 1.1);
    if (r == null) return null;
    final k = r.demiL / demiL;
    return _VinPose(
      c.bouteille,
      r,
      (e.dx - c.xmin) * 2 * k,
      (e.dy - c.ymin) * 2 * ratio * k,
      (c.xmax - e.dx) * 2 * k,
      (c.ymax - e.dy) * 2 * ratio * k,
      c.zoneId,
      c.depuisCache,
    );
  }

  void _marquer(int captureId, _Vue prise, List<BoiteBouteille> boites) {
    final vue = _carte.vueDepuis(prise.cle, prise.depuisCle);
    if (vue == null) return;
    for (final b in boites) {
      final cx = (b.xmin + b.xmax) / 2, cy = (b.ymin + b.ymax) / 2;
      bool pres(({double x, double y, double echelle})? p) =>
          p != null && (_x01(p.x) - cx).abs() < 0.08 && (_y01(p.y) - cy).abs() < 0.10;
      if (_vins.any((v) => pres(_carte.projeter(v.repere, vue.vue, vue.ile)))) continue;
      if (_marques.any((m) => pres(_carte.projeter(m.repere, vue.vue, vue.ile)))) continue;
      final r = _carte.poser(cx * 2 - 1, (cy * 2 - 1) * ratio, vue.vue, ile: vue.ile, demiL: b.largeur, demiH: b.hauteur * ratio);
      if (r != null) _marques.add(_Marque(r, r.demiL, r.demiH, captureId));
    }
  }

  /// Met à jour les métadonnées collectives (prix médian constaté ailleurs, nb d'observations…)
  /// reçues en fin de flux SSE AR sans déplacer les ancres.
  void appliquerEnrichissementCollectif(Map<String, ({double? prixMedian, double? prixMin, int? nbObs})> parCle) {
    if (parCle.isEmpty || _vins.isEmpty) return;
    for (var i = 0; i < _vins.length; i++) {
      final a = _vins[i];
      final cle = a.bouteille.cleVin ??
          EmpreinteEtiquette.cleVin(
            nom: a.bouteille.vin.name,
            producteur: a.bouteille.vin.producer,
            millesime: a.bouteille.vin.vintage,
            typeVin: a.bouteille.vin.wineType,
          );
      final info = parCle[cle];
      if (info == null) continue;
      _majBouteille(
        i,
        a.bouteille.copyWith(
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
    if (devise.trim().isEmpty || _vins.isEmpty) return;
    for (var i = 0; i < _vins.length; i++) {
      final a = _vins[i];
      if (a.bouteille.vin.devise != null) continue;
      _majBouteille(
        i,
        a.bouteille.copyWith(
          vin: a.bouteille.vin.copyWith(devise: devise),
        ),
      );
    }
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
            [for (final a in _ancres) if (!a.horsCarte) a.centre],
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
}
