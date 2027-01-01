import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';

import 'ancre_ar.dart';
import 'carte_rayon.dart';
import 'detecteur_contours_bouteilles.dart';
import 'empreinte_etiquette.dart';
import 'identite_bouteille_ar.dart';
import 'rayon_scanne.dart';
import 'recalage_ar.dart';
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

  /// Posée par son étiquette, lue là ; sinon, à peu près, par l'IA qui a regardé la photo entière.
  bool exacte;

  _VinPose(this.bouteille, this.repere, this.gauche, this.haut, this.droite, this.bas, this.zoneId, this.depuisCache,
      this.exacte);
}

/// Une bouteille vue, pas encore lue : la réponse est en route, ou l'étiquette était illisible de si loin.
class _Marque {
  final Repere repere;
  final double demiL, demiH;
  final int zoneId;
  bool enLecture;

  /// Demi-largeur de l'étiquette sur la photo qui l'a vue.
  final double _demiLVue;

  /// Combien de fois on n'a pas su la lire, et quand pour la dernière fois.
  int echecs;
  int rateeMs;

  /// La dernière photo qui la montre, et quand elle est partie.
  ({int photo, int ms})? reprise;

  _Marque(
    this.repere,
    this.demiL,
    this.demiH,
    this.zoneId,
    this._demiLVue, {
    this.enLecture = false,
    this.echecs = 0,
    this.rateeMs = 0,
  });

  /// De combien on s'en est approché depuis.
  double get grossissement => repere.echelle * repere.demiL / _demiLVue;
}

typedef _Vue = ({int cle, Homographie depuisCle});

/// Une photo prise : d'où, et la part du rayon qu'elle montre (repère de la vue ; une photo 4:3 en déborde).
class _Prise {
  _Vue? vue;
  Rect cadre;
  bool lue = false;

  /// La photo est elle-même une image de la carte : ce qui s'y lit y est placé sans aucune erreur.
  bool surLaCarte = false;

  /// À quelle vitesse la main glissait (largeurs d'écran par seconde).
  double vitesse;

  _Prise(this.vue, this.cadre, this.vitesse);
}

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

  /// Au-delà, une photo est trop floue pour qu'on y lise. Le lecteur l'apprend des photos elles-mêmes : cela dépend de
  /// la lumière du magasin et de l'appareil.
  double vitesseLisible = vitesseLisibleAuDepart;
  static const double vitesseLisibleAuDepart = 0.2;

  /// Combien de temps on guette un ralentissement avant de photographier en marchant, et de temps au plus.
  static const int _guetMs = 250, _guetMaxMs = 800;

  /// Sous ce contraste entre points voisins, l'image est floue, ou il n'y a rien à lire. Un rayon net donne de 12 à 40.
  static const double seuilNetteteAr = 4.5;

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
  int _tramesInstables = 0;
  int _compteur = 0;
  int _tMs = 0;

  /// Depuis quand l'écran montre du rayon qu'aucune photo ne montre.
  int? _aLireDepuisMs;

  /// Les vitesses des dernières images : une photo se déclenche toujours un peu après le geste.
  final List<({int tMs, double v})> _vitesses = [];
  bool _suiviAvant = true;
  int _nbRetours = 0;
  double _dernierDx = 0, _dernierDy = 0;

  /// Les photos prises, la plus récente en dernier. Les lues restent : ce qu'elles montrent n'est plus à lire.
  final Map<int, _Prise> _prises = {};
  int _prochaineCaptureId = 1;
  int _zonesAnalysees = 0;

  final List<_VinPose> _vins = [];
  final List<_Marque> _marques = [];

  // Les mêmes, dans les coordonnées de l'image affichée.
  List<AncreBouteilleAr> _ancres = const [];
  List<AncreMasqueeAr> _masques = const [];
  List<Rect> _zonesCouvertes = const [];

  int _tramesSansContour = 0;

  /// Diagnostic (boîte noire, banc) : une bulle retirée, et pourquoi.
  void Function(String nom, String raison, int? echecs)? onEvictionAncre;

  int get zonesAnalysees => _zonesAnalysees;
  bool get plafondAtteint => _zonesAnalysees >= (maxZonesParSession ?? double.infinity);

  List<AncreBouteilleAr> get ancres => List.unmodifiable(_ancres);
  List<AncreMasqueeAr> get masques => List.unmodifiable(_masques);
  double get dernierDxOptique => _dernierDx;
  double get dernierDyOptique => _dernierDy;
  double get fovHorizontalEstime => 2 * math.atan(1 / _carte.focale);
  double get fovVerticalEstime => 2 * math.atan(ratio / _carte.focale);
  int get nbImagesClesSlam => _carte.imagesCles.length;
  int get nbRelocSlam => _nbRetours;

  /// Le retard de l'image sur le gyroscope. Appris sur ce téléphone, il se redonne à la visite suivante.
  int get retardImageMs => _carte.retardImageMs.round();
  bool get retardAppris => _carte.retardAppris;
  void partirDuRetard(int ms) => _carte.partirDuRetard(ms);

  /// Remet des vins déjà lus à leur place sur la vue courante (rejeu d'une session enregistrée en cours de route).
  @visibleForTesting
  void restaurerEtatInitialPourRejeu({List<AncreBouteilleAr> ancres = const []}) {
    _vins.clear();
    final vue = _vueCourante();
    if (vue == null) return;
    for (final a in ancres) {
      _poser(a.zoneId, _Prise(vue, _cadreParDefaut, 0), a.bouteille.copyWith(boite: a.boiteBornee), depuisCache: a.depuisCache);
    }
    _rafraichir(_tMs);
  }

  /// Le zoom de la caméra a été multiplié par [ratioZoom].
  void appliquerChangementZoom(double ratioZoom) {
    if (!ratioZoom.isFinite || ratioZoom <= 0.25 || ratioZoom >= 4.0) return;
    if ((ratioZoom - 1.0).abs() < 0.01) return;
    _carte.zoomer(ratioZoom);
    _rafraichir(_tMs);
  }

  void _majBouteille(int i, BouteilleEnRayon b) {
    _vins[i].bouteille = b;
    _ancres = [for (final a in _ancres) identical(a, _ancres[i]) ? a.avec(bouteille: b) : a];
  }

  /// Une bouteille corrigée, à la main ou par l'IA, garde sa place.
  bool remplacerBouteilleAncre(String ancienVinId, BouteilleEnRayon corrigee, {bool? depuisCache}) {
    final i = _vins.indexWhere((v) => v.bouteille.vin.id == ancienVinId);
    if (i < 0) return false;
    _vins[i].depuisCache = depuisCache ?? _vins[i].depuisCache;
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
    _ancres = const [];
    _masques = const [];
    _zonesCouvertes = const [];
    _prises.clear();
    _tramesSansContour = 0;
    _debutStabilite = null;
    _derniereFinCapture = null;
    _cooldownCaptureMs = 850;
    _scansVidesDeSuite = 0;
    _tramesInstables = 0;
    _compteur = 0;
    _aLireDepuisMs = null;
    _vitesses.clear();
    _suiviAvant = true;
    _nbRetours = 0;
    _zonesAnalysees = 0;
    _dernierDx = _dernierDy = 0;
  }

  /// Réduit un plan caméra brut (`YUV420` ou `BGRA8888`) à la grille portrait `120×160`, en le remettant droit
  /// ([rotationDegres] : 0, 90, 180 ou 270° horaire). Sans cette rotation, sur Android, les axes de l'image seraient à
  /// 90° de ceux du gyroscope.
  ///
  /// Chaque point est la moyenne de 3 × 3 points pris dans sa case. Un seul porterait tout le bruit du capteur : les
  /// bulles tiennent deux fois mieux ainsi (0,25 → 0,14 % de la largeur, sur les photos des séances).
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

    // Où lire dans le plan : une part ne dépend que de la colonne de la grille, l'autre que de sa ligne.
    const n = 3;
    final parX = Int32List(grilleW * n), parY = Int32List(grilleH * n);
    int en(int i, int combien, int taille) => (2 * i + 1) * taille ~/ (2 * combien);
    for (var i = 0; i < parX.length; i++) {
      parX[i] = switch (rot) {
        90 => (hauteur - 1 - en(i, parX.length, hauteur)) * bytesPerRow,
        180 => (largeur - 1 - en(i, parX.length, largeur)) * pixelStride,
        270 => en(i, parX.length, hauteur) * bytesPerRow,
        _ => en(i, parX.length, largeur) * pixelStride,
      };
    }
    for (var i = 0; i < parY.length; i++) {
      parY[i] = offsetCanal +
          switch (rot) {
            90 => en(i, parY.length, largeur) * pixelStride,
            180 => (hauteur - 1 - en(i, parY.length, hauteur)) * bytesPerRow,
            270 => (largeur - 1 - en(i, parY.length, largeur)) * pixelStride,
            _ => en(i, parY.length, hauteur) * bytesPerRow,
          };
    }

    var o = 0;
    for (var gy = 0; gy < grilleH; gy++) {
      final y0 = parY[gy * n], y1 = parY[gy * n + 1], y2 = parY[gy * n + 2];
      for (var x = 0; x < parX.length; x += n) {
        var somme = 0;
        for (var i = x; i < x + n; i++) {
          final c = parX[i];
          if (y0 + c < len) somme += plan[y0 + c];
          if (y1 + c < len) somme += plan[y1 + c];
          if (y2 + c < len) somme += plan[y2 + c];
        }
        out[o++] = somme ~/ (n * n);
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
        enLecture: m.enLecture,
        horsCarte: horsCarte,
        grossissement: m.grossissement,
      );

  /// Ce que les photos montrent déjà, là où c'est dans l'image courante.
  void _replacerZones() {
    final out = <Rect>[];
    for (final p in _prises.values) {
      final vue = p.vue;
      final k = vue == null ? null : _carte.depuisCle(vue.cle);
      if (k == null || _serait2FoisPlusNette(p)) continue;
      final h = k * vue!.depuisCle.inverse();
      // Prise de bien plus loin : elle a pu laisser passer des étiquettes entières.
      if (h.profondeur(0, 0) <= 0.2 || h.echelleEn(0, 0) >= _approcheUtile * 1.2) continue;
      Rect? r;
      var devant = true;
      for (final c in [p.cadre.topLeft, p.cadre.topRight, p.cadre.bottomLeft, p.cadre.bottomRight]) {
        final cx = c.dx * 2 - 1, cy = (c.dy * 2 - 1) * ratio;
        if (h.profondeur(cx, cy) <= 0.2) {
          devant = false;
          break;
        }
        final q = Offset(_x01(h.px(cx, cy)), _y01(h.py(cx, cy)));
        r = r == null ? Rect.fromPoints(q, q) : r.expandToInclude(Rect.fromPoints(q, q));
      }
      if (devant && r != null) out.add(r);
    }
    _zonesCouvertes = out;
  }

  double get _vitesse => _vitesses.lastOrNull?.v ?? 0;

  /// À quelle vitesse la main glissait pour cette photo (largeurs d'écran par seconde).
  double vitesseDe(int captureId) => _prises[captureId]?.vitesse ?? 0;

  /// Prise en marchant, une photo a pu laisser passer les petites lignes : quand la main se pose, on la refait.
  bool _serait2FoisPlusNette(_Prise p) => p.vitesse > 0.5 * vitesseLisible && _vitesse < 0.5 * p.vitesse;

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
    } else {
      _dernierDx = _dernierDy = 0;
    }
    _vitesses.add((tMs: t, v: suivi ? _carte.vitesse / 2 : 9));
    if (_vitesses.length > 60) _vitesses.removeAt(0);
    _rafraichir(t);
    _replacerZones();

    // Y a-t-il des bouteilles devant nous ? Une question grossière, qui évite de photographier le carrelage.
    if (_compteur++ % 2 == 0) {
      final contours = DetecteurContoursBouteilles.detecter(grille, largeur: grilleW, hauteur: grilleH);
      _tramesSansContour = contours.any((c) => c.confiance >= 0.42) ? 0 : (_tramesSansContour + 1).clamp(0, 60);
    }
    if (suivi) _retirerAbsentes(t);

    final progression = _evaluerPause(maintenant, nettete, suivi);
    final couverte = zoneCentraleDejaCouverte();
    final guette = _guetterUnePhoto(maintenant, nettete, suivi && !couverte);
    _suiviAvant = suivi;
    return EtatSuiviAr(
      suiviValide: suivi,
      inliers: (_carte.score * 9).round().clamp(0, 9),
      zoneCouranteCouverte: couverte,
      estStable: progression >= 1.0,
      enPassant: guette.enPassant,
      tropVite: guette.tropVite,
      vitesse: _vitesse,
      progressionStabilite: progression,
      nettete: nettete,
      ancres: ancres,
      aLire: masques,
      sceneContientBouteilles: _ancres.any((a) => a.estVisible) || _tramesSansContour < 6 || nettete >= 12.0,
      perdu: !suivi,
    );
  }

  bool _enAttente(DateTime maintenant) {
    final fin = _derniereFinCapture;
    return fin != null && maintenant.difference(fin).inMilliseconds < _cooldownCaptureMs;
  }

  /// Personne ne s'arrête tous les mètres devant un rayon : une main qui glisse est photographiée aussi, au moment où
  /// elle ralentit, pourvu que l'image soit lisible à cette vitesse.
  ({bool enPassant, bool tropVite}) _guetterUnePhoto(DateTime maintenant, double nettete, bool aLire) {
    if (!aLire) {
      _aLireDepuisMs = null;
      return (enPassant: false, tropVite: false);
    }
    final attend = _tMs - (_aLireDepuisMs ??= _tMs);
    final v = _vitesse, avant = _vitesses.length < 2 ? v : _vitesses[_vitesses.length - 2].v;
    final lisible = v < vitesseLisible && nettete >= seuilNetteteAr && !_enAttente(maintenant);
    return (
      enPassant: lisible && attend >= _guetMs && (v <= avant || attend >= _guetMaxMs),
      tropVite: attend >= 1200 && v >= vitesseLisible,
    );
  }

  double _evaluerPause(DateTime maintenant, double nettete, bool suivi) {
    // La carte compte en demi-largeurs d'image. Au retour d'une perte, sa vitesse repart de la mesure.
    final vitesse = suivi ? _carte.vitesse / 2 : 1.0;
    final enAttente = _enAttente(maintenant);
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
      // Posée au jugé sur un mur ou une étagère vide, une bulle n'a aucun motif à retrouver : elle part aussi. Là où on a
      // lu une étiquette, il y en a une, même trop unie pour se comparer.
      final surDuVide = !v.exacte && r.ressemblance == 0 && r.verifications > 0;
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

  static const Rect _cadreParDefaut = Rect.fromLTRB(0.12, 0.12, 0.88, 0.88);

  /// Une photo part maintenant : on retient d'où, pour poser les réponses au bon endroit quel que soit le mouvement
  /// fait entre-temps. [cadre] : ce que la photo montre, dans le repère de la vue.
  int demarrerCaptureZone({Rect cadre = _cadreParDefaut}) {
    final id = _prochaineCaptureId++;
    _prises[id] = _Prise(_vueCourante(), cadre, _vitesse);
    for (final (i, m) in _masques.indexed) {
      if (i < _marques.length && !m.horsCarte && cadre.contains(m.centre)) _marques[i].reprise = (photo: id, ms: _tMs);
    }
    while (_prises.length > 40) {
      _prises.remove(_prises.keys.first);
    }
    _debutStabilite = null;
    _replacerZones();
    return id;
  }

  /// Ce que la photo montre vraiment, une fois connue sa forme.
  void cadrerCapture(int captureId, Rect cadre) {
    _prises[captureId]?.cadre = cadre;
    _replacerZones();
  }

  /// La photo elle-même dit d'où elle a été prise : la main bouge entre le geste et le déclenchement.
  ///
  /// [grille] est la photo ramenée à l'image du suivi. Rend `false` si elle ne ressemble à rien de connu : la place
  /// notée au départ reste la meilleure estimation.
  bool situerCapture(int captureId, Uint8List grille, {required DateTime depuis, required DateTime jusqua}) {
    final p = _prises[captureId];
    if (p == null) return false;
    final t0 = depuis.millisecondsSinceEpoch, t1 = jusqua.millisecondsSinceEpoch;
    final s = _carte.situer(grille, grilleW, grilleH, depuisMs: t0, jusquaMs: t1);
    final vues = [for (final x in _vitesses) if (x.tMs >= t0 && x.tMs <= t1 + 70) x.v];
    if (vues.isNotEmpty) p.vitesse = vues.reduce((a, b) => a + b) / vues.length;
    if (s == null) return false;
    p
      ..vue = (cle: s.cle, depuisCle: Homographie.identite())
      ..surLaCarte = true;
    _replacerZones();
    return true;
  }

  /// La lecture n'aboutira pas (réseau, annulation) : la zone reste à lire.
  void annulerCaptureZone(int captureId) {
    _prises.remove(captureId);
    _oublierMarques((m) => m.zoneId == captureId);
    _rafraichir(_tMs);
    _replacerZones();
  }

  /// Attendre avant la prochaine photo.
  void patienter(int ms, {DateTime? maintenant}) {
    _derniereFinCapture = maintenant ?? DateTime.now();
    _cooldownCaptureMs = ms;
    _debutStabilite = null;
  }

  /// Une bouteille de la lecture [captureId], dès qu'elle arrive. [etiquette] : le centre exact de son étiquette dans
  /// la vue de la photo, quand on le connaît.
  void integrerVinEnFlux(int captureId, BouteilleEnRayon bouteille, {Offset? etiquette, bool depuisCache = false}) {
    final prise = _prises[captureId];
    if (prise?.vue == null) return;
    _poser(captureId, prise!, bouteille, etiquette: etiquette, depuisCache: depuisCache);
    _reunirLesRangees(captureId);
    _rafraichir(_tMs);
  }

  /// Toutes les bouteilles d'une lecture d'un coup.
  @visibleForTesting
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

  /// Clôt une lecture : ce que la photo montre est lu, sauf si rien n'en est sorti.
  ///
  /// Rien du tout (l'autofocus, un passant), et l'on réessaie vite une fois, puis plus doucement : chaque lecture
  /// compte dans la limite du jour. [maintenant] : l'heure de la session (rejeu) ; par défaut, l'heure réelle.
  void finaliserCaptureFlux(
    int captureId, {
    List<BoiteBouteille> masques = const [],
    int? nbVinsRecus,
    DateTime? maintenant,
  }) {
    final p = _prises[captureId];
    if (p == null) return;
    marquerALire(captureId, [for (final b in masques) (boite: b, etiquette: null)], enLecture: false);
    for (final m in _marques) {
      if (m.zoneId == captureId) m.enLecture = false;
    }
    _reunirLesRangees(captureId);
    if (nbVinsRecus == 0 && !_marques.any((m) => m.zoneId == captureId)) {
      _prises.remove(captureId);
      _scansVidesDeSuite++;
      patienter(_scansVidesDeSuite == 1 ? cooldownPremierScanVideMs : cooldownScansVidesMs, maintenant: maintenant);
    } else {
      _scansVidesDeSuite = 0;
      if (!p.lue) _zonesAnalysees++;
      p.lue = true;
    }
    _rafraichir(_tMs);
    _replacerZones();
  }

  /// Le vin déjà connu à cet endroit de la photo [captureId], s'il y en a un.
  AncreBouteilleAr? vinA(int captureId, Offset etiquette) {
    AncreBouteilleAr? best;
    for (final v in _vinsSur(captureId)) {
      final d = v.centreEtiquette - etiquette;
      if (d.dx.abs() > 0.035 || d.dy.abs() > 0.04) continue;
      if (best == null || d.distanceSquared < (best.centreEtiquette - etiquette).distanceSquared) best = v;
    }
    return best;
  }

  /// Une étiquette déjà vue à cet endroit, mais pas lue : une autre photo est en train de la lire, ou n'a pas su.
  /// [plusPres] : de combien cette photo-ci en est plus proche. [aRetenter] : ratée une fois, il y a un moment.
  ({bool enLecture, double plusPres, bool aRetenter})? marqueA(int captureId, Offset etiquette, double largeur) {
    final prise = _prises[captureId]?.vue;
    final vue = prise == null ? null : _carte.vueDepuis(prise.cle, prise.depuisCle);
    if (vue == null) return null;
    for (final m in _marques) {
      final p = _carte.projeter(m.repere, vue.vue, vue.ile);
      if (p == null || (_x01(p.x) - etiquette.dx).abs() > 0.035 || (_y01(p.y) - etiquette.dy).abs() > 0.04) continue;
      return (enLecture: m.enLecture, plusPres: largeur / m._demiLVue, aRetenter: _aRetenter(m));
    }
    return null;
  }

  /// Un reflet, une main qui tremble : une étiquette illisible a droit à un second essai, pas tout de suite.
  bool _aRetenter(_Marque m) => !m.enLecture && m.echecs < 2 && _tMs - m.rateeMs >= _attenteSecondEssaiMs;
  static const int _attenteSecondEssaiMs = 2000;

  /// Une photo vient de partir pour cette étiquette : elle a sa chance avant la suivante.
  bool _enReprise(_Marque m) {
    final r = m.reprise;
    if (r == null) return false;
    final partie = _prises.containsKey(r.photo);
    if (partie && _tMs - r.ms < _repriseMaxMs) return true;
    if (partie) m.echecs++; // Elle ne l'a même pas vue.
    m.reprise = null;
    return false;
  }

  static const int _repriseMaxMs = 6000;

  /// Ce qu'on sait aujourd'hui d'un vin déjà posé, à l'écran ou non.
  BouteilleEnRayon? vin(String? vinId) => _vins.where((v) => v.bouteille.vin.id == vinId).firstOrNull?.bouteille;

  /// Un prix, un millésime ou un nombre de bouteilles trouvés après coup pour un vin déjà posé.
  void completer(String vinId, BouteilleEnRayon Function(BouteilleEnRayon) maj) {
    final i = _vins.indexWhere((v) => v.bouteille.vin.id == vinId);
    if (i >= 0) _majBouteille(i, maj(_vins[i].bouteille));
  }

  /// Il n'y avait pas d'étiquette à cet endroit de la photo [captureId] : sa marque s'en va, et sa bulle [vinId].
  void effacer(int captureId, Offset etiquette, {String? vinId}) {
    final prise = _prises[captureId]?.vue;
    final vue = prise == null ? null : _carte.vueDepuis(prise.cle, prise.depuisCle);
    if (vue != null) {
      _oublierMarques((m) {
        final p = m.zoneId == captureId ? _carte.projeter(m.repere, vue.vue, vue.ile) : null;
        return p != null && (_x01(p.x) - etiquette.dx).abs() < 0.01 && (_y01(p.y) - etiquette.dy).abs() < 0.01;
      });
    }
    _vins.where((v) => v.bouteille.vin.id == vinId).toList().forEach(_retirer);
    _rafraichir(_tMs);
  }

  /// Où se trouve maintenant à l'écran un point de la photo [captureId] (`null` s'il est sur un autre rayon).
  Offset? aLEcran(int captureId, Offset point) {
    final vue = _prises[captureId]?.vue;
    final k = vue == null ? null : _carte.depuisCle(vue.cle);
    if (k == null) return null;
    final h = k * vue!.depuisCle.inverse();
    final x = point.dx * 2 - 1, y = (point.dy * 2 - 1) * ratio;
    return h.profondeur(x, y) <= 0.2 ? null : Offset(_x01(h.px(x, y)), _y01(h.py(x, y)));
  }

  /// Tous les vins connus, placés dans la vue de la photo [captureId] : ils peuvent en déborder.
  List<AncreBouteilleAr> vinsSur(int captureId) => _vinsSur(captureId).toList();

  Iterable<AncreBouteilleAr> _vinsSur(int captureId) sync* {
    final prise = _prises[captureId]?.vue;
    final vue = prise == null ? null : _carte.vueDepuis(prise.cle, prise.depuisCle);
    if (vue == null) return;
    for (final v in _vins) {
      if (_surVue(v, vue.vue, vue.ile) case final a?) yield a;
    }
  }

  /// Des étiquettes vues, dont on ne sait pas encore le vin. Chacune prend la place d'une marque plus ancienne au même
  /// endroit : la nouvelle photo est la référence. [sansSecondEssai] : on n'y lira rien de plus (une place vide).
  void marquerALire(
    int captureId,
    List<({BoiteBouteille boite, Offset? etiquette})> vues, {
    bool enLecture = true,
    bool sansSecondEssai = false,
  }) {
    final prise = _prises[captureId];
    final v0 = prise?.vue;
    final vue = v0 == null ? null : _carte.vueDepuis(v0.cle, v0.depuisCle);
    if (vue == null) return;
    for (final (:boite, :etiquette) in vues) {
      final c = etiquette ?? Offset((boite.xmin + boite.xmax) / 2, (boite.ymin + boite.ymax) / 2);
      bool pres(Repere r) {
        final p = _carte.projeter(r, vue.vue, vue.ile);
        return p != null && (_x01(p.x) - c.dx).abs() < 0.05 && (_y01(p.y) - c.dy).abs() < 0.06;
      }

      if (_vins.any((v) => pres(v.repere))) continue;
      final avant = _marques.where((m) => pres(m.repere)).fold(0, (n, m) => math.max(n, m.echecs));
      _oublierMarques((m) => pres(m.repere));
      final r = _carte.poser(c.dx * 2 - 1, (c.dy * 2 - 1) * ratio, vue.vue,
          ile: vue.ile, cle: prise!.surLaCarte ? v0!.cle : null, demiL: boite.largeur, demiH: boite.hauteur * ratio);
      if (r == null) continue;
      _marques.add(_Marque(
        r,
        r.demiL,
        r.demiH,
        captureId,
        boite.largeur,
        enLecture: enLecture,
        echecs: enLecture ? avant : (sansSecondEssai ? 2 : avant + 1),
        rateeMs: _tMs,
      ));
    }
    _rafraichir(_tMs);
  }

  void _oublierMarques(bool Function(_Marque) lesquelles) => _marques.removeWhere((m) {
        final oui = lesquelles(m);
        if (oui) _carte.oublier(m.repere);
        return oui;
      });

  AncreBouteilleAr? _surVue(_VinPose v, Homographie vue, int ile) {
    final p = _carte.projeter(v.repere, vue, ile);
    return p == null ? null : _ancre(v, p.x, p.y, p.echelle);
  }

  void _poser(int captureId, _Prise prise, BouteilleEnRayon b, {Offset? etiquette, required bool depuisCache}) {
    final brute = b.boite;
    final v0 = prise.vue;
    final vue = v0 == null ? null : _carte.vueDepuis(v0.cle, v0.depuisCle);
    if (brute == null || vue == null) return;
    final cle = prise.surLaCarte ? v0!.cle : null;
    // Autour de son étiquette, elle n'entoure déjà qu'une bouteille. Resserrée, celle d'un vin hors de l'écran y
    // rentrerait, et prendrait la bulle du vin d'à côté.
    final boite = etiquette != null ? brute : TuileurPhotoRayon.serrerBoiteUneBouteille(brute);
    final neuf = b.copyWith(boite: boite);
    final cand = AncreBouteilleAr(
      bouteille: neuf,
      ymin: boite.ymin,
      xmin: boite.xmin,
      ymax: boite.ymax,
      xmax: boite.xmax,
      zoneId: captureId,
      etiquette: etiquette,
      depuisCache: depuisCache,
    );
    _oublierMarques((m) {
      final p = _carte.projeter(m.repere, vue.vue, vue.ile);
      if (p == null) return false;
      final d = Offset(_x01(p.x), _y01(p.y)) - cand.centreEtiquette;
      return etiquette != null ? d.dx.abs() < 0.03 && d.dy.abs() < 0.04 : d.dx.abs() < 0.08 && d.dy.abs() < 0.10;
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
    // Le même vin à deux endroits du rayon a deux bulles.
    bool ailleurs(({_VinPose vin, AncreBouteilleAr ancre}) h, AncreBouteilleAr ici) =>
        etiquette != null && h.vin.exacte && !IdentiteBouteilleAr.memeRangee(h.ancre, ici);
    for (final h in ici) {
      if (hote == null && !ailleurs(h, cand) && IdentiteBouteilleAr.memeVinProche(h.ancre, cand)) hote = h;
    }
    final v = hote?.vin;
    if (v == null) {
      final neufPose = _poserSur(cand, vue, cle);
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
      if (_poserSur(cand, vue, cle) case final p?) {
        _carte.oublier(v.repere);
        v
          ..repere = p.repere
          ..gauche = p.gauche
          ..haut = p.haut
          ..droite = p.droite
          ..bas = p.bas
          ..exacte = p.exacte;
      }
    }
    v
      // Sa boîte est celle de la photo qu'il nomme.
      ..bouteille = captureId != 0 ? garde.copyWith(boite: boite) : garde
      ..zoneId = captureId != 0 ? captureId : v.zoneId
      ..depuisCache = depuisCache && v.depuisCache;

    // Le même vin lu deux fois à côté ne garde qu'une bulle ; un nom générique ne vaut que sur sa rangée.
    final gardee = _surVue(v, vue.vue, vue.ile);
    if (gardee == null) return;
    for (final h in ici) {
      if (identical(h.vin, v) || ailleurs(h, gardee)) continue;
      final memeLecture = captureId != 0 && h.vin.zoneId == captureId;
      final double_ = memeLecture || IdentiteBouteilleAr.unNomGenerique(h.ancre, gardee)
          ? IdentiteBouteilleAr.memeVinSurLaRangee(h.ancre, gardee, memeCapture: memeLecture)
          : IdentiteBouteilleAr.memeIdentiteVin(h.vin.bouteille, garde) &&
              (h.ancre.centre.dx - gardee.centre.dx).abs() <= 0.90;
      if (double_) _retirer(h.vin);
    }
  }

  /// Une bouteille mal lue au milieu d'une rangée la coupe en deux bulles du même vin : il n'en reste qu'une. Jamais
  /// par-dessus un autre vin, ni une bouteille dont on attend le nom.
  void _reunirLesRangees(int captureId) {
    final prise = _prises[captureId]?.vue;
    final vue = prise == null ? null : _carte.vueDepuis(prise.cle, prise.depuisCle);
    if (vue == null) return;
    final ici = [
      for (final v in _vins)
        if (v.exacte)
          if (_surVue(v, vue.vue, vue.ile) case final a?) (vin: v, ancre: a),
    ];
    final attendues = [
      for (final m in _marques)
        if (m.enLecture)
          if (_carte.projeter(m.repere, vue.vue, vue.ile) case final p?) Offset(_x01(p.x), _y01(p.y)),
    ];
    for (var i = 0; i < ici.length; i++) {
      for (var j = ici.length - 1; j > i; j--) {
        final a = ici[i].ancre, b = ici[j].ancre;
        if (!IdentiteBouteilleAr.rangeeCoupee(a, b)) continue;
        final p = math.max(a.largeur, b.largeur), ca = a.centreEtiquette, cb = b.centreEtiquette;
        bool entre(Offset c) =>
            (c.dy - (ca.dy + cb.dy) / 2).abs() <= 0.7 * p &&
            c.dx > math.min(ca.dx, cb.dx) + 0.4 * p &&
            c.dx < math.max(ca.dx, cb.dx) - 0.4 * p;
        if (attendues.any(entre)) continue;
        if (ici.any((x) =>
            entre(x.ancre.centreEtiquette) &&
            !IdentiteBouteilleAr.memeIdentiteVin(x.ancre.bouteille, a.bouteille, ignorerMillesime: true))) {
          continue;
        }
        // La plus ancienne reste, c'est celle qu'on a déjà vue ; sauf si elle est hors de l'écran, et pas l'autre.
        final autre = !a.estVisible && b.estVisible;
        final garde = autre ? ici[j] : ici[i], perdue = (autre ? ici[i] : ici[j]).vin;
        garde.vin.bouteille = IdentiteBouteilleAr.reunir(garde.vin.bouteille, perdue.bouteille);
        _retirer(perdue);
        ici[i] = garde;
        ici.removeAt(j);
      }
    }
  }

  /// Pose la bouteille sur la carte, par son étiquette.
  _VinPose? _poserSur(AncreBouteilleAr c, ({Homographie vue, int ile}) vue, int? cle) {
    final e = c.centreEtiquette;
    final x = e.dx * 2 - 1, y = (e.dy * 2 - 1) * ratio;
    final demiL = (c.largeur * 0.8).clamp(0.05, 0.16);
    final r = _carte.poser(x, y, vue.vue, ile: vue.ile, cle: cle, demiL: demiL, demiH: demiL * 1.1);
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
      c.etiquette != null,
    );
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

  /// De combien il faut s'approcher d'une étiquette restée illisible pour qu'une autre photo vaille la peine.
  static const double _approcheUtile = 1.5;

  /// Vrai si une photo de plus n'apprendrait rien : ce que l'écran montre est déjà lu, ou en cours de lecture.
  bool zoneCentraleDejaCouverte() {
    bool auMilieu(Offset c) => c.dx > 0.15 && c.dx < 0.85 && c.dy > 0.15 && c.dy < 0.85;
    for (final (i, m) in _masques.indexed) {
      if (m.enLecture || m.horsCarte || !auMilieu(m.centre)) continue;
      final marque = i < _marques.length ? _marques[i] : null;
      if (marque != null && _enReprise(marque)) continue;
      if (m.grossissement >= _approcheUtile && (marque?.echecs ?? 0) < 4) return false;
      if (marque != null && _aRetenter(marque)) return false;
    }
    if (_zonesCouvertes.isEmpty) return false;
    // La part du milieu de l'écran que montre l'ENSEMBLE des photos déjà prises.
    const fenetre = Rect.fromLTRB(0.12, 0.15, 0.88, 0.85);
    const pas = 16;
    var couverts = 0;
    for (var iy = 0; iy < pas; iy++) {
      for (var ix = 0; ix < pas; ix++) {
        final p = Offset(
          fenetre.left + (ix + 0.5) / pas * fenetre.width,
          fenetre.top + (iy + 0.5) / pas * fenetre.height,
        );
        if (_zonesCouvertes.any((z) => z.contains(p))) couverts++;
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
