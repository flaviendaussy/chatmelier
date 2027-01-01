import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ChangeNotifier, compute, visibleForTesting;
import 'package:uuid/uuid.dart';

import '../../../shared/services/accord_ia.dart';
import '../../../shared/services/fonctions_ia.dart' show LimiteIaAtteinte;
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/message_derreur.dart' show ErreurDite;
import '../data/ocr_ar_service.dart';
import '../data/pose_rayon.dart';
import '../data/rayon_scan_service.dart';
import 'agencement_rayon.dart';
import 'identite_bouteille_ar.dart';
import 'moteur_reconnaissance_locale_ar.dart';
import 'nom_du_rail.dart';
import 'nom_sur_etiquette.dart';
import 'photo_rayon_ar.dart';
import 'planche_etiquettes.dart';
import 'rayon_scanne.dart';
import 'tracker_ar_rayon.dart';

/// Ce que le lecteur emprunte : l'appareil photo, le lecteur de texte, les vins connus, l'IA.
class MoyensDeLecture {
  /// Le fichier d'une vraie photo, prise sans arrêter le viseur ; `null` si l'appareil n'a pas pu.
  final Future<String?> Function() photographier;

  /// À défaut, une image du viseur, et l'heure où elle a été vue.
  final Future<({String chemin, DateTime vueLe})?> Function() imageDuViseur;
  final Future<List<LigneOcrAr>> Function(String chemin, ui.Rect tuile) lireTuile;

  /// La même chose à moitié de la finesse, pour le premier coup d'œil ; `null` : pas de premier coup d'œil.
  final Future<List<LigneOcrAr>> Function(String chemin, ui.Rect tuile)? survoler;

  /// Les étiquettes de la photo, et où ce magasin accroche ses prix. [sens] : ce qu'ont dit les photos d'avant.
  final Future<RayonRange> Function(List<LigneOcrAr> lignes, PhotoRayonAr photo, SensDesPrix? sens) ranger;

  /// Un vin de la cave, du journal ou de la mémoire collective, si son nom est écrit sur l'étiquette.
  final BouteilleEnRayon? Function(ColonneOcrBouteille) reconnaitre;

  /// Ce que l'application sait à elle seule, quand l'IA ne peut pas répondre.
  final BouteilleEnRayon? Function(ColonneOcrBouteille) reconnaitreSansReseau;

  /// Le nom que le magasin a imprimé sur l'étiquette de prix, à montrer en attendant l'IA.
  final BouteilleEnRayon? Function(ColonneOcrBouteille) nommerDuRail;
  final BouteilleEnRayon Function(BouteilleEnRayon, List<LigneOcrAr>) corriger;

  /// La note, l'apogée, l'envie, l'accord avec le plat.
  final BouteilleEnRayon Function(BouteilleEnRayon) enrichir;
  final Future<LectureParTexte> Function(List<({int index, ColonneOcrBouteille colonne})>) lireTextes;
  final Stream<EvenementZoneAr> Function(Uint8List jpeg) lireImage;
  final Future<ui.Size> Function(String chemin) taille;
  final Future<Pose?> Function(String chemin) pose;
  final Future<ui.Image> Function(PhotoRayonAr photo, {int? largeurCible}) ouvrir;

  const MoyensDeLecture({
    required this.photographier,
    required this.imageDuViseur,
    required this.lireTuile,
    this.survoler,
    this.ranger = _rangerAPart,
    required this.reconnaitre,
    required this.reconnaitreSansReseau,
    this.nommerDuRail = MoteurReconnaissanceLocaleAr.depuisLeRail,
    required this.corriger,
    required this.enrichir,
    required this.lireTextes,
    required this.lireImage,
    this.taille = _taille,
    this.pose = poseDeLaPhoto,
    this.ouvrir = ouvrirPhotoRayon,
  });

  static Future<ui.Size> _taille(String chemin) => taillePhotoRayon(chemin: chemin);

  /// Ranger un rayon entier prend un dixième de seconde : fait à part, les bulles suivent la main sans à-coups.
  static Future<RayonRange> _rangerAPart(List<LigneOcrAr> lignes, PhotoRayonAr photo, SensDesPrix? sens) =>
      compute(_ranger, (lignes, photo, sens));
  static RayonRange _ranger((List<LigneOcrAr>, PhotoRayonAr, SensDesPrix?) x) =>
      AgencementRayon.lire(x.$1, x.$2, sens: x.$3);
}

/// Lit le rayon pendant qu'on le regarde : la photo lit, la carte tient, le direct montre.
///
/// Quand la main se pose, une vraie photo part. Elle est placée sur la carte du rayon, et le téléphone en lit le texte :
/// d'un premier coup d'œil, qui suffit de près, puis par morceaux, le centre de l'écran d'abord. Une étiquette connue a
/// sa bulle aussitôt, et celle dont l'étiquette de prix dit le nom aussi ; toutes les inconnues vont à l'IA par petits
/// lots : leur texte s'il nomme quelqu'un, sinon leur image. Rien n'est affiché que l'étiquette contredit.
class LecteurRayonAr extends ChangeNotifier {
  final TrackerArRayon tracker;
  final MoyensDeLecture moyens;

  /// Une bulle vient de se poser. [premier] : la première de cette photo.
  final void Function(BouteilleEnRayon vin, {required bool premier})? surVin;
  final void Function(String devise)? surDevise;

  /// L'IA ne répondra plus aujourd'hui (limite du jour, ou accord refusé).
  final void Function(Object raison)? surArret;

  /// Combien de temps la dernière photo a été exposée.
  final void Function(Pose pose)? surPose;

  /// Tout ce qu'une photo a appris de sûr, à mémoriser.
  final void Function(List<BouteilleEnRayon> vins)? surPhotoLue;

  /// Pour l'enregistreur de séance : ce qui se passe, et l'image envoyée s'il y en a une.
  void Function(String quoi, Map<String, Object?> details, {Uint8List? jpeg, String? fichier})? surEvenement;

  final DateTime Function() _maintenant;
  final Directory? _dossierImpose;

  LecteurRayonAr({
    required this.tracker,
    required this.moyens,
    this.surVin,
    this.surDevise,
    this.patienceTexte = const Duration(seconds: 4),
    this.unMorceauALaFois = false,
    this.surArret,
    this.surPose,
    this.surPhotoLue,
    this.surEvenement,
    DateTime Function()? maintenant,
    Directory? dossier,
    this.attentesReseauMs = const [1500, 3000, 6000, 12000, 15000],
  })  : _maintenant = maintenant ?? DateTime.now,
        _dossierImpose = dossier;

  final List<int> attentesReseauMs;

  /// Deux morceaux de photo lus à la fois : au-delà, le téléphone chauffe sans aller plus vite.
  static const int _lecteurs = 2;

  /// Le lecteur de texte d'Android n'en lit qu'un, même si on lui en donne deux : le second attend, et avec lui la photo
  /// suivante (mesuré sur un Pixel 7 : 1,2 à 1,9 s par morceau). Seul le premier coup d'œil part d'avance.
  final bool unMorceauALaFois;

  /// Un texte répond en une ou deux secondes, une planche en cinq ou plus : elle ne prend jamais toutes les places.
  static const int _requetesMax = 4;
  static const int _planchesMax = 2;
  static const int _photosEnCoursMax = 2;

  /// Quand la Loupe lit le viseur faute de mieux, une capture sur cinq est une vraie photo, au cas où.
  static const int _vraiePhotoToutesLes = 5;

  /// Une requête part pleine, ou quand la plus ancienne étiquette attend depuis ce temps.
  static const int _attenteLotMs = 350;

  /// Une planche attend les textes encore chez l'IA, le temps d'y joindre ceux qu'elle ne saura pas nommer.
  static const int _attentePlancheMs = 800;

  /// Le flou de la main, en points de la photo, que le lecteur de texte supporte. Mesuré : à 2 points il perd une ligne
  /// sur sept, à 4 les deux tiers, à 7 toutes.
  static const double _flouLisiblePx = 2.5;

  /// Moins large, une bouteille n'est lisible par personne.
  static const double _largeurLisiblePx = 60;

  /// De combien une nouvelle photo doit être plus proche pour retenter une étiquette restée illisible.
  static const double _nettementPlusPres = 1.3;
  static const int _etiquettesEnAttenteMax = 96;
  static const int _photosGardees = 24;
  static const List<double> _recadragesPossibles = [1.12, 1.25];

  static const _uuid = Uuid();

  int _session = 1;
  bool _fini = false;

  bool _photoEnCours = false;
  /// Les photos de certains appareils ne montrent pas ce que montre leur viseur : on ne saurait y placer aucune bulle.
  /// Une seule retrouvée prouve le contraire, et une autre perdue est alors juste ratée.
  bool _photosSures = true, _photosVerifiees = false;
  int _photosPerdues = 0, _imagesDuViseur = 0;
  double _recadrage = 1;
  ui.Rect _cadre = const ui.Rect.fromLTRB(0, 0, 1, 1);
  final List<_Lecture> _lectures = [];
  final Map<int, PhotoRayonAr> _photos = {};
  final Map<int, DateTime> _prisesLe = {};

  int _tuilesEnVol = 0;
  bool _texteDejaLu = false;

  /// La première lecture de texte d'un téléphone est parfois longue, et certains sont lents : passé ce délai sans la
  /// moindre étiquette, l'IA regarde la photo à sa place.
  final Duration patienceTexte;
  static const _patienceTelephoneLent = Duration(milliseconds: 1500);
  bool _telephoneLent = false;

  /// Même le premier coup d'œil a duré plus que [_patienceSurvol].
  bool _survolTropLent = false;
  Duration get _patienceSurvol => patienceTexte * 2;

  /// La dernière photo montrait tout le rayon de loin : le premier coup d'œil de la suivante n'y lirait pas grand-chose.
  bool _deLoin = false;

  /// Combien d'étiquettes sont parties par leur texte, et combien en sont revenues avec un nom. Des vins sans maison, des
  /// écritures ornées : dans certains rayons le texte ne suffit presque jamais, et le demander d'abord fait perdre du temps.
  int _parTexte = 0, _nommeesParTexte = 0;
  bool get _texteInutile => _parTexte >= 10 && _nommeesParTexte * 4 < _parTexte;

  /// Où ce magasin accroche ses prix, d'après la dernière photo qui l'a dit.
  SensDesPrix? _sens;

  /// Combien de photos ont voulu relire de près le même texte, ou un vin déjà nommé mais sans prix : au-delà de deux, il
  /// n'y a rien de plus à y lire.
  final Map<String, int> _relus = {};

  /// La devise du rayon : un prix au symbole mal imprimé ou mal lu est dans celle des autres.
  String? _devise;
  int _photosSansVin = 0;
  final List<_Etiquette> _aReconnaitre = [];
  bool _reconnait = false;
  final List<_Etiquette> _fileTexte = [], _fileImage = [];
  final Set<_Etiquette> _textesEnVol = {};
  final List<({MotsDuVin mots, String texte, Set<String> grands, BouteilleEnRayon vin})> _lues = [];

  int _requetes = 0, _planches = 0;
  int _echecsReseau = 0;
  DateTime? _prochainEssai;
  Object? _arret;
  bool _reseauLent = false;
  Timer? _reveil;

  Future<void> _composition = Future.value();
  ({int id, int largeur, ui.Image image})? _ouverte;

  bool get photoEnCours => _photoEnCours;

  /// On peut prendre une photo : la précédente est faite, et le téléphone n'a pas trop de retard de lecture.
  bool get pret =>
      !_fini && !_photoEnCours && _lectures.where((l) => !l.texteLu && !l.dePres).length < _photosEnCoursMax;

  /// Quelque chose est en train d'être lu.
  bool get lit =>
      _photoEnCours ||
      _requetes > 0 ||
      _aReconnaitre.isNotEmpty ||
      _lectures.any((l) => !l.texteLu) ||
      !sansReseau && (_fileTexte.isNotEmpty || _fileImage.isNotEmpty);

  /// Le téléphone lit une photo, l'IA n'a encore rien reçu.
  bool get litLeTexte => _lectures.any((l) => !l.texteLu);
  bool get sansReseau => _echecsReseau > 0;
  bool get reseauLent => _reseauLent;

  /// Étiquettes qui attendent le retour du réseau.
  int get nbEnAttente => sansReseau ? _fileTexte.length + _fileImage.length : 0;

  /// Pourquoi l'IA ne répondra plus (limite du jour, accord refusé), ou `null`.
  Object? get arret => _arret;

  /// La photo sur laquelle un vin a été lu.
  PhotoRayonAr? photoDe(int zoneId) => _photos[zoneId];

  /// Repart de zéro, pour un autre rayon.
  void reinitialiser() {
    _session++;
    _photoEnCours = false;
    for (final l in _lectures) {
      l.patience?.cancel();
    }
    _lectures.clear();
    _devise = null;
    _sens = null;
    _relus.clear();
    _deLoin = false;
    _parTexte = _nommeesParTexte = 0;
    _aReconnaitre.clear();
    _fileTexte.clear();
    _fileImage.clear();
    _textesEnVol.clear();
    _lues.clear();
    _requetes = _planches = 0;
    _photosSansVin = 0;
    _echecsReseau = 0;
    _prochainEssai = null;
    _arret = null;
    _reveil?.cancel();
    _fermerImage(null);
    _photos.clear();
    _prisesLe.clear();
    unawaited(_viderDossier());
  }

  @override
  void dispose() {
    reinitialiser();
    _fini = true;
    super.dispose();
  }

  void _prevenir() {
    if (!_fini) notifyListeners();
  }

  // ── Prendre une photo ─────────────────────────────────────────────────────────

  /// Prend une photo de ce que montre l'écran, et la lit. [manuelle] : la personne l'a demandé, on retente même ce qui
  /// était resté illisible.
  Future<bool> photographier({bool manuelle = false}) async => await _photographier(manuelle: manuelle) != null;

  Future<_Lecture?> _photographier({bool manuelle = false, bool toutDeSuite = false}) async {
    if (!pret && !(toutDeSuite && !_fini && !_photoEnCours)) return null;
    final s = _session;
    _photoEnCours = true;
    _prevenir();
    final id = tracker.demarrerCaptureZone(cadre: _cadre);
    var depuis = _maintenant(), jusqua = depuis;
    String? chemin;
    var hd = _photosSures || ++_imagesDuViseur % _vraiePhotoToutesLes == 0;
    try {
      if (hd) {
        chemin = await moyens.photographier();
        jusqua = _maintenant();
      }
      if (chemin == null && s == _session) {
        hd = false;
        final v = await moyens.imageDuViseur();
        chemin = v?.chemin;
        depuis = jusqua = v?.vueLe ?? depuis;
      }
      if (chemin == null || s != _session) {
        tracker
          ..annulerCaptureZone(id)
          ..patienter(800, maintenant: _maintenant());
        return null;
      }
      final t = await moyens.taille(chemin);
      final fichier = await _garder(chemin, id);
      if (s != _session) return null;
      final photo = PhotoRayonAr(
        id: id,
        chemin: fichier,
        largeur: t.width.round(),
        hauteur: t.height.round(),
        ratioVue: tracker.ratio,
        hauteDefinition: hd,
      );
      _cadre = photo.cadreDansLaVue;
      tracker
        ..cadrerCapture(id, _cadre)
        ..patienter(250, maintenant: _maintenant());
      _photos[id] = photo;
      _prisesLe[id] = jusqua;
      _oublierVieillesPhotos();
      final l = _Lecture(photo, manuelle, depuis, jusqua, _session, avecSurvol: moyens.survoler != null && !_deLoin);
      if (hd) unawaited(_lirePose(l));
      _alleger();
      _lectures.add(l);
      l.placee = _placer(l);
      unawaited(l.placee.then((ok) => ok ? null : _abandonner(l)));
      final patience = l.enSurvol
          ? (_survolTropLent ? _patienceTelephoneLent : _patienceSurvol)
          : (_telephoneLent ? _patienceTelephoneLent : patienceTexte);
      l.patience = Timer(patience, () => unawaited(_impatienter(l)));
      _pomperTuiles();
      return l;
    } catch (e) {
      AppLogger.info('RAYON_AR', 'Photo non lue : $e');
      tracker.annulerCaptureZone(id);
      return null;
    } finally {
      if (s == _session) {
        _photoEnCours = false;
        _prevenir();
      }
    }
  }

  Future<void> _lirePose(_Lecture l) async {
    final Pose? p;
    try {
      p = await moyens.pose(l.photo.chemin!);
    } catch (_) {
      return; // Photo déjà effacée.
    }
    if (p == null || _perimee(l)) return;
    l.pose = p;
    annoncerPose(p);
    surPose?.call(p);
  }

  /// Les prochaines photos seront exposées ce temps-là : jusqu'à quelle vitesse la main peut-elle glisser ?
  void annoncerPose(Pose p) {
    final photo = _photos.values.where((x) => x.hauteDefinition).lastOrNull;
    if (photo == null) return;
    tracker.vitesseLisible = (_flouLisiblePx * photo.debordX / (photo.largeur * p.secondes)).clamp(0.1, 1.2);
  }

  /// Où, exactement, la photo a été prise : la main bouge entre le geste et le déclenchement.
  Future<bool> _placer(_Lecture l) async {
    final t0 = Stopwatch()..start();
    var ok = false;
    final photo = l.photo;
    try {
      final im = await moyens.ouvrir(l.photo, largeurCible: math.max(360, l.photo.largeur ~/ 8));
      final w = im.width, h = im.height;
      final o = await im.toByteData();
      im.dispose();
      if (o == null || _perimee(l) || w > h) return false;
      final rgba = o.buffer.asUint8List();
      // Le viseur de certains téléphones montre un peu moins que leur photo : on le découvre à la première.
      for (final r in {if (photo.hauteDefinition) _recadrage, 1.0, if (photo.hauteDefinition) ..._recadragesPossibles}) {
        final p = photo.recadree(r);
        if (!tracker.situerCapture(l.id, p.grilleDeLaVue(rgba, w, h), depuis: l.depuis, jusqua: l.jusqua)) continue;
        ok = true;
        l.photo = _photos[l.id] = p;
        if (r != 1) tracker.cadrerCapture(l.id, p.cadreDansLaVue);
        if (photo.hauteDefinition) {
          _recadrage = r;
          _photosSures = _photosVerifiees = true;
        }
        break;
      }
    } catch (e) {
      AppLogger.info('RAYON_AR', 'Photo impossible à placer : $e');
    }
    surEvenement?.call('photo', {
      'id': l.id,
      'hd': l.photo.hauteDefinition,
      'l': l.photo.largeur,
      'h': l.photo.hauteur,
      'depuis': l.depuis.millisecondsSinceEpoch,
      'jusqua': l.jusqua.millisecondsSinceEpoch,
      'placee': ok,
      'recadrage': l.photo.recadrageVue,
      'vitesse': _r(tracker.vitesseDe(l.id)),
      if (l.pose case final p?) 'pose': [p.secondes, p.iso],
      'ms': t0.elapsedMilliseconds,
    }, fichier: l.photo.chemin);
    return ok;
  }

  /// Une photo qu'on ne sait pas placer poserait ses bulles sur les bouteilles d'à côté.
  void _abandonner(_Lecture l) {
    if (_perimee(l)) return;
    if (l.photo.hauteDefinition && !_photosVerifiees && ++_photosPerdues == 2) {
      _photosSures = false;
      AppLogger.info('RAYON_AR', 'Photos introuvables dans le viseur : la Loupe lira le viseur');
    }
    l.fermee = true;
    l.patience?.cancel();
    _lectures.remove(l);
    _supprimer(l.id);
    tracker
      ..annulerCaptureZone(l.id)
      ..patienter(500, maintenant: _maintenant());
    _prevenir();
  }

  bool _perimee(_Lecture l) => _fini || l.session != _session || l.fermee;

  // ── Le texte, par morceaux ────────────────────────────────────────────────────

  void _pomperTuiles() {
    while (_tuilesEnVol < _lecteurs) {
      final t = _prochaineTuile();
      if (t == null || unMorceauALaFois && _tuilesEnVol > 0 && t.$2 >= t.$1.nbSurvol) return;
      _tuilesEnVol++;
      t.$1.demandees.add(t.$2);
      unawaited(_lireTuile(t.$1, t.$2).whenComplete(() {
        _tuilesEnVol--;
        _pomperTuiles();
      }));
    }
  }

  /// Le premier coup d'œil de la dernière photo d'abord, puis le morceau le plus proche de ce que la personne regarde en
  /// ce moment, toutes photos confondues.
  (_Lecture, int)? _prochaineTuile() {
    (_Lecture, int)? best;
    var loin = double.infinity;
    for (final l in _lectures.reversed) {
      for (final i in l.aLire) {
        if (l.confiee || l.demandees.contains(i)) continue;
        if (i < l.nbSurvol) return (l, i);
        final d = _distance(l.id, l.photo.versVue(l.tuiles[i].center), sinon: 4 + i / 100);
        if (d < loin - 1e-6) {
          loin = d;
          best = (l, i);
        }
      }
    }
    return best;
  }

  double _distance(int photo, ui.Offset dansLaVue, {double sinon = 9}) {
    final p = tracker.aLEcran(photo, dansLaVue);
    return p == null ? sinon : math.sqrt(math.pow(p.dx - 0.5, 2) + math.pow((p.dy - 0.5) * tracker.ratio, 2));
  }

  Future<void> _lireTuile(_Lecture l, int i) async {
    final t = Stopwatch()..start();
    final survol = i < l.nbSurvol;
    var lignes = const <LigneOcrAr>[];
    try {
      lignes = await (survol ? moyens.survoler! : moyens.lireTuile)(l.photo.chemin!, l.tuiles[i]);
    } catch (e) {
      AppLogger.info('RAYON_AR', 'Morceau de photo illisible : $e');
    }
    if (survol) {
      _survolTropLent = t.elapsed >= _patienceSurvol;
    } else if (t.elapsed < _patienceTelephoneLent) {
      _telephoneLent = false;
    }
    if (_perimee(l)) return;
    _texteDejaLu = _texteDejaLu || lignes.isNotEmpty;
    surEvenement?.call('texte', {
      'id': l.id,
      'tuile': i,
      if (survol) 'survol': true,
      'ms': t.elapsedMilliseconds,
      'lignes': [
        for (final x in lignes) [x.texte, _r(x.xmin), _r(x.ymin), _r(x.xmax), _r(x.ymax)],
      ],
    });
    if (!await l.placee || _perimee(l) || l.confiee) return;
    l.faites.add(i);
    l.parTuile[i] = lignes;
    _ranger(l);
  }

  static double _r(double v) => (v * 10000).round() / 10000;

  /// Range le texte d'une photo à mesure que ses morceaux arrivent ; ceux qui arrivent pendant ce temps attendent le
  /// tour suivant.
  void _ranger(_Lecture l) {
    l.aRanger = true;
    if (l.enRangement) return;
    l.enRangement = true;
    unawaited(() async {
      while (l.aRanger && !l.confiee && !_perimee(l)) {
        l.aRanger = false;
        final faites = {...l.faites};
        try {
          final r = await moyens.ranger(l.lignes, l.photo, _sens);
          if (l.confiee || _perimee(l)) continue;
          // De loin, la moitié d'un premier coup d'œil ne vaut rien ; de près, elle montre déjà des étiquettes entières.
          final ebauche = l.enSurvol && !l.survole(faites);
          if (ebauche && !_prisDePres(l, r.etiquettes)) continue;
          _sens = r.sens ?? _sens;
          if (l.enSurvol && !ebauche) _choisirLaSuite(l, r.etiquettes);
          _trouver(l, r.etiquettes, faites);
        } catch (e, pile) {
          AppLogger.error('RAYON_AR', 'Étiquettes impossibles à ranger', e, pile);
          // On garde celles qu'on avait. Deux photos qui ne se ferment pas, et la Loupe n'en prendrait plus d'autre.
          if (l.confiee || _perimee(l)) continue;
          if (l.enSurvol && l.survole(faites)) _choisirLaSuite(l, const []);
          if (l.toutLu(faites)) _toutTrouve(l);
        }
      }
      l.enRangement = false;
    }());
  }

  /// Le premier coup d'œil est fait. De près, il a tout montré, ou presque : on ne relit en détail que là où il manque
  /// le plus de prix et de noms. De loin, il faut toute la finesse de la photo.
  void _choisirLaSuite(_Lecture l, List<EtiquetteVue> vues) {
    l
      ..dePres = _prisDePres(l, vues)
      ..utiles = l.dePres
          ? _aRelire(l, vues)
          // Pas un mot : un mur, une photo floue. Le milieu de l'écran le confirmera.
          : l.fines.take(l.lignes.isEmpty ? 2 : l.tuiles.length).toSet();
    _pomperTuiles();
    // Un téléphone à qui il faut vingt secondes pour tout relire : l'IA le fera en cinq.
    if (!l.dePres && l.utiles!.length > 2 && _telephoneLent) unawaited(_impatienter(l));
  }

  static bool _prisDePres(_Lecture l, List<EtiquetteVue> vues) =>
      vues.isNotEmpty &&
      vues.map((v) => v.bouteille.width).reduce(math.max) * l.photo.largeur >= PhotoRayonAr.largeurDuSurvol;

  static const int _relecturesMax = 3;

  /// Les morceaux à relire de plus près : ceux qui montrent le plus d'étiquettes sans prix sûr, ou sans nom. Et ceux où
  /// le premier coup d'œil n'a lu qu'un mot par bouteille : sans cela, aucune photo ne les montrerait jamais.
  Set<int> _aRelire(_Lecture l, List<EtiquetteVue> vues) {
    final cles = <String>{};
    bool assezRelu(String cle) {
      cles.add(cle);
      return (_relus[cle] ?? 0) >= 2;
    }

    bool dejaSu(EtiquetteVue v) {
      final b = v.places.map((c) => tracker.vinA(l.id, c)).nonNulls.firstOrNull?.bouteille;
      if (b == null) return assezRelu(v.muette ? v.textePrix : v.texte);
      return b.vin.producer.isNotEmpty && b.vin.bottlePrice != null || assezRelu(b.vin.id);
    }

    bool dansUneEtiquette(LigneOcrAr x) => vues.any((v) {
          final b = v.bouteille, k = l.photo.largeur / l.photo.hauteur;
          return v.lignesPrix.contains(x) ||
              v.cadrePrix != null && v.cadrePrix!.inflate(0.1 * b.width).contains(ui.Offset(x.centreX, x.centreY)) ||
              v.places.any((c) => (c.dx - x.centreX).abs() < 0.6 * b.width && (c.dy - x.centreY).abs() < 1.1 * b.width * k);
        });
    final manquent = [
      for (final v in vues)
        if ((v.prix?.prix == null || !v.prix!.sur || !MoteurReconnaissanceLocaleAr.texteAssezRiche(v.texte)) && !dejaSu(v)) v.cadre,
      for (final x in l.lignes)
        if (MotsDuVin(x.texte).propres.isNotEmpty && !dansUneEtiquette(x) && !assezRelu(x.texte.toUpperCase()))
          ui.Rect.fromLTRB(x.xmin, x.ymin, x.xmax, x.ymax),
    ];
    for (final c in cles) {
      _relus.update(c, (n) => n + 1, ifAbsent: () => 1);
    }
    final out = <int>{};
    while (out.length < _relecturesMax) {
      Iterable<ui.Rect> dans(int i) =>
          manquent.where((c) => l.tuiles[i].contains(c.topLeft) && l.tuiles[i].contains(c.bottomRight));
      int? best;
      var n = 1;
      for (final i in l.fines) {
        if (dans(i).length > n) {
          best = i;
          n = dans(i).length;
        }
      }
      if (best == null) break;
      out.add(best);
      dans(best).toList().forEach(manquent.remove);
    }
    return out;
  }

  /// Une nouvelle photo part : ce que les précédentes voulaient relire en détail attendra qu'on y revienne.
  void _alleger() {
    for (final l in _lectures) {
      if (!l.dePres || l.toutesTrouvees) continue;
      l.utiles!.removeWhere((i) => !l.demandees.contains(i));
      if (l.toutLu(l.faites)) _ranger(l);
    }
  }

  /// Les étiquettes entières d'une photo. [faites] : les morceaux dont elles viennent.
  void _trouver(_Lecture l, List<EtiquetteVue> vues, Set<int> faites) {
    final fini = l.toutLu(faites);
    // Pendant le premier coup d'œil, ses propres morceaux ; ensuite, ceux à pleine finesse.
    final de = l.enSurvol ? 0 : l.nbSurvol;
    final detail = l.tuiles.sublist(de, l.enSurvol ? l.nbSurvol : null), detailLu = {for (final i in faites) if (i >= de) i - de};
    final revues = <_Etiquette>{};
    final pour = <EtiquetteVue, _Etiquette>{};
    final neuves = <EtiquetteVue>[];
    // Entre deux étiquettes d'une même rangée, celle qui a déjà sa bulle la garde.
    _Etiquette? choisir(Iterable<_Etiquette> es) => es.where((e) => e.vinId != null).firstOrNull ?? es.firstOrNull;
    for (final v in vues) {
      if (!fini && (v.muette || !l.dePres && !entiere(v, l.photo, detail, detailLu))) continue;
      final deja = choisir([
        for (final e in l.etiquettes)
          // Une ligne qui déborde sur la voisine n'en fait pas la même bouteille.
          if (e.memeQue(v) && !(revues.contains(e) && e.surUneAutreBouteille(v))) e,
      ]);
      if (deja == null) {
        neuves.add(v);
        continue;
      }
      pour[v] = deja;
      if (revues.add(deja) && fini) _preciser(deja, v);
    }
    for (final v in neuves) {
      // Comprise autrement, maintenant qu'on en a lu plus, mais c'est toujours la même bouteille.
      final proche = choisir([for (final e in l.etiquettes) if (!revues.contains(e) && e.surLaMemeBouteille(v)) e]);
      if (proche != null) {
        pour[v] = proche;
        revues.add(proche);
        if (fini) _preciser(proche, v);
        continue;
      }
      if (_coupee(v)) continue;
      final e = _Etiquette(l, v);
      _apprendreDevise(e.colonne.prix.devise);
      l.etiquettes.add(e);
      pour[v] = e;
      revues.add(e);
      _aReconnaitre.add(e);
    }
    if (fini) {
      if (vues.isNotEmpty) _deLoin = !_prisDePres(l, vues);
      for (final e in [...l.etiquettes]) {
        if (revues.contains(e)) continue;
        // D'abord prise pour un vin à part, c'est une bouteille de plus d'une rangée : elle y ferait une deuxième bulle.
        final jumelle = pour[vues.where(e.dansLaRangee).firstOrNull];
        if (jumelle != null && _memeVin(e, jumelle)) {
          _retirer(e, pour: jumelle);
          continue;
        }
        // L'IA l'a déjà regardée sans y trouver de vin, et ce n'était pas une étiquette : rien à attendre de plus.
        vues.any(e.estDans) || e.repondue && e.vinId == null ? _retirer(e) : e.douteuse = true;
      }
      _toutTrouve(l);
    } else {
      unawaited(_reconnaitreSuite());
    }
  }

  void _toutTrouve(_Lecture l) {
    l
      ..toutesTrouvees = true
      ..texteMs = _maintenant().difference(l.jusqua).inMilliseconds;
    unawaited(_reconnaitreSuite());
  }

  void _apprendreDevise(String? d) {
    if (d == null || _devise != null) return;
    _devise = d;
    surDevise?.call(d);
  }

  /// Le téléphone met trop longtemps : l'IA regarde la photo à sa place, et il passe à la suivante.
  Future<void> _impatienter(_Lecture l) async {
    bool inutile() =>
        _perimee(l) || l.toutesTrouvees || l.etiquettes.isNotEmpty || sansReseau || _arret != null || _photosSansVin >= 2;
    if (inutile() || !await l.placee || inutile()) return;
    _telephoneLent = true;
    l
      ..confiee = true
      ..toutesTrouvees = true
      ..texteLu = true;
    unawaited(_lirePhotoEntiere(l));
  }

  /// Rien ne dit que ce sont deux vins : même réponse, ou pas encore de réponse pour [e].
  bool _memeVin(_Etiquette e, _Etiquette f) {
    final a = tracker.vin(e.vinId), b = tracker.vin(f.vinId);
    return a == null || b == null || IdentiteBouteilleAr.memeIdentiteVin(a, b, ignorerMillesime: true);
  }

  /// Ce n'en était pas une : son texte est celui d'une étiquette de prix, ou de la bouteille d'à côté. Ou elle fait
  /// double emploi avec [pour], qui garde sa bulle, ou prend la sienne.
  void _retirer(_Etiquette e, {_Etiquette? pour}) {
    if (pour != null && pour.vinId == null && e.sienne) {
      pour
        ..vinId = e.vinId
        ..sienne = true;
    }
    e.lecture.etiquettes.remove(e);
    for (final file in [_aReconnaitre, _fileTexte, _fileImage]) {
      file.remove(e);
    }
    tracker.effacer(e.lecture.id, e.centre, vinId: e.sienne && e.vinId != pour?.vinId ? e.vinId : null);
    e.retiree = true;
    if (e.demandee) _repondu(e);
  }

  /// Une étiquette coupée par le bord d'un morceau pas encore lu serait mal comprise. Il faut aussi ses voisines et leurs
  /// étiquettes de prix : à moitié lu, le rayon donnerait à une bouteille le prix, ou le nom, d'à côté. Sans prix dessous,
  /// c'est peut-être une fiche de dégustation : celui qui le dira est au-dessus. Et quand le magasin accroche ses prix
  /// au-dessus, celui qu'on a trouvé là suffit.
  @visibleForTesting
  static bool entiere(EtiquetteVue v, PhotoRayonAr photo, List<ui.Rect> tuiles, Set<int> faites) {
    final k = photo.largeur / photo.hauteur, p = v.bouteille.width;
    final z = ui.Rect.fromLTRB(
      math.max(0, math.min(v.cadre.left, v.bouteille.left) - 0.85 * p),
      math.max(0, math.min(v.cadrePrix?.top ?? 1, v.cadre.top - (v.cadrePrix == null ? 1.9 : 0.3) * p * k)),
      math.min(1, math.max(v.cadre.right, v.bouteille.right) + 0.85 * p),
      math.min(1, switch (v.cadrePrix) {
        final c? when c.bottom > v.cadre.top => c.bottom,
        final _? => v.cadre.bottom + 0.4 * p * k,
        null => v.cadre.bottom + 1.9 * p * k,
      }),
    );
    bool dedans(ui.Rect t) => t.left <= z.left && t.top <= z.top && t.right >= z.right && t.bottom >= z.bottom;
    return faites.any((i) => dedans(tuiles[i])) ||
        tuiles.indexed.every((t) => faites.contains(t.$1) || !t.$2.overlaps(z));
  }

  /// Au bord de la photo, il manque la moitié du nom : la photo suivante la montrera entière.
  static bool _coupee(EtiquetteVue v) => v.cadre.width < 0.6 && (v.cadre.left < 0.006 || v.cadre.right > 0.994);

  /// Toute la photo est lue : un prix ou une bouteille de plus, et parfois un autre prix que celui du premier coup d'œil.
  void _preciser(_Etiquette e, EtiquetteVue v) {
    final avant = e.colonne.prix.prix;
    e.revoir(v);
    _apprendreDevise(e.colonne.prix.devise);
    if (e.vinId case final id?) {
      tracker.completer(id, (b) {
        final change = avant != null && e.colonne.prix.prix != avant && b.vin.bottlePrice == avant;
        return _surLEtiquette(change ? b.copyWith(sansPrix: true) : b, e, seulementCeQuiManque: true);
      });
    }
  }

  // ── Une étiquette ─────────────────────────────────────────────────────────────

  /// Une à la fois, en laissant l'écran respirer entre deux.
  Future<void> _reconnaitreSuite() async {
    if (_reconnait) return;
    _reconnait = true;
    try {
      while (_aReconnaitre.isNotEmpty && !_fini) {
        final e = _laPlusProche(_aReconnaitre);
        _aReconnaitre.remove(e);
        if (!_perimee(e.lecture) && !_sansArreter(() => _aiguiller(e)) && !e.demandee) _sansReponse(e);
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      _reconnait = false;
    }
    for (final l in [..._lectures]) {
      if (l.toutesTrouvees && !l.texteLu) {
        l.texteLu = true;
        // Un téléphone qui n'a encore lu aucun mot ne sait peut-être pas lire : l'IA regarde à sa place. Si elle non
        // plus n'a rien vu sur deux photos, c'est un mur, et rien ne sert d'en envoyer d'autres.
        final muet = l.lignes.isEmpty && !_texteDejaLu && _photosSansVin < 2;
        if (l.etiquettes.isEmpty && (l.manuelle || muet)) unawaited(_lirePhotoEntiere(l));
      }
      _fermer(l);
    }
    _pomperLots();
    _pomperTuiles();
    _prevenir();
  }

  /// Un texte imprévu ne coûte que son étiquette : les autres, et les photos suivantes, continuent.
  bool _sansArreter(void Function() faire) {
    try {
      faire();
      return true;
    } catch (e, pile) {
      AppLogger.error('RAYON_AR', 'Étiquette laissée de côté', e, pile);
      return false;
    }
  }

  _Etiquette _laPlusProche(List<_Etiquette> l) => _parDistance(l).first;

  List<_Etiquette> _parDistance(Iterable<_Etiquette> l) {
    final d = {for (final e in l) e: _distance(e.lecture.id, e.centre)};
    return d.keys.toList()..sort((a, b) => d[a]!.compareTo(d[b]!));
  }

  void _aiguiller(_Etiquette e) {
    final l = e.lecture;
    // Là, ou sur une de ses jumelles : d'une photo à l'autre, ce n'est pas toujours la même qui porte la bulle.
    final connu = e.places.map((c) => tracker.vinA(l.id, c)?.bouteille).nonNulls.firstOrNull;
    if (connu != null && !_dement(e, connu)) {
      l.connues++;
      e.vinId = connu.vin.id;
      tracker.completer(e.vinId!, (b) => _surLEtiquette(b, e, seulementCeQuiManque: true));
      return;
    }
    final m = tracker.marqueA(l.id, e.centre, e.boite.largeur);
    if (m != null && (m.enLecture || m.plusPres < _nettementPlusPres && !m.aRetenter && !l.manuelle)) {
      l.connues++;
      return;
    }
    if (!e.vue.muette) {
      final b = moyens.reconnaitre(e.colonne) ?? _dejaLue(e);
      if (b != null) {
        l.reconnues++;
        _poser(e, b, parLeTelephone: true);
        return;
      }
    }
    // Le magasin a imprimé son nom : de quoi montrer une bulle tout de suite. L'IA dira la maison, et le goût.
    final duRail = e.vue.muette ? null : moyens.nommerDuRail(e.colonne);
    if (e.vue.bouteille.width * l.photo.largeur < _largeurLisiblePx) {
      duRail == null ? _sansReponse(e) : _poser(e, duRail, parLeTelephone: true, provisoire: true);
      return;
    }
    tracker.marquerALire(l.id, [(boite: e.boite, etiquette: e.centre)]);
    l.enAttente++;
    if (_texteInutile) e.parImage = true;
    e
      ..demandee = true
      ..enFileDepuis = _maintenant();
    (e.parImage ? _fileImage : _fileTexte).add(e);
    if (_arret != null || sansReseau) _enAttendant(e);
    if (duRail != null && e.vinId == null) _poser(e, duRail, parLeTelephone: true, provisoire: true);
  }

  /// Lue de plus près, l'étiquette nomme quelqu'un d'autre que la bulle posée là : on redemande.
  bool _dement(_Etiquette e, BouteilleEnRayon connu) =>
      !e.vue.muette &&
      MoteurReconnaissanceLocaleAr.texteAssezRiche(e.vue.texte) &&
      MoteurReconnaissanceLocaleAr.texteDement(e.colonne, nom: connu.vin.name, producteur: connu.vin.producer);

  /// Le même vin, déjà lu plus loin dans ce rayon : inutile de le redemander.
  BouteilleEnRayon? _dejaLue(_Etiquette e) {
    final n = NomSurEtiquette(e.vue.texte, lignes: e.vue.lignes);
    if (n.mots.propres.length < 2 || n.grands.isEmpty) return null;
    bool memes(Set<String> a, Set<String> b) =>
        a.every((x) => b.any((y) => x == y || x.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(x, y)));
    for (final x in _lues) {
      if (x.mots.rapport(n.mots) != RapportDeNoms.semblables) continue;
      if (!memes(x.grands, n.grands) || !memes(n.grands, x.grands)) continue;
      if (MoteurReconnaissanceLocaleAr.similariteTrigrammes(x.texte, n.texte) < 0.72) continue;
      return x.vin.copyWith(vin: x.vin.vin.copyWith(id: _uuid.v4()));
    }
    return null;
  }

  /// Ce que dit cette étiquette-ci : son année, son prix, le nombre de bouteilles. Le prix du rail est lu juste sous
  /// la bouteille ; l'IA, elle, a pu voir celui d'à côté.
  BouteilleEnRayon _surLEtiquette(BouteilleEnRayon b, _Etiquette e, {bool seulementCeQuiManque = false}) {
    final c = e.colonne;
    final x = b.auPrixDe(c.prix, siMeilleur: seulementCeQuiManque);
    return x.copyWith(
      vin: x.vin.copyWith(
        vintage: seulementCeQuiManque ? b.vin.vintage ?? c.millesime : c.millesime ?? b.vin.vintage,
        devise: b.vin.devise ?? c.prix.devise ?? _devise,
      ),
      boite: seulementCeQuiManque ? null : e.boite,
      nbFacings: math.max(b.nbFacings, e.vue.nbFacings),
    );
  }

  void _poser(_Etiquette e, BouteilleEnRayon brut, {required bool parLeTelephone, bool provisoire = false}) {
    final l = e.lecture;
    final b = moyens.enrichir(_surLEtiquette(brut, e));
    final premier = l.vins + l.provisoires == 0;
    provisoire ? l.provisoires++ : l.vins++;
    l.premiereMs ??= _maintenant().difference(l.depuis).inMilliseconds;
    // La réponse de l'IA prend la place de ce que l'application savait seule.
    final secours = e.vinId;
    e
      ..vinId = b.vin.id
      ..sienne = true;
    if (secours == null || !tracker.remplacerBouteilleAncre(secours, b, depuisCache: parLeTelephone)) {
      tracker.integrerVinEnFlux(l.id, b, etiquette: e.centre, depuisCache: parLeTelephone);
    }
    if (!parLeTelephone && _aRetenir(b)) l.sus.add(b);
    surVin?.call(b, premier: premier);
    surEvenement?.call('vin', {
      'id': l.id,
      'n': b.vin.name,
      'p': b.vin.producer,
      'pr': b.vin.bottlePrice,
      'm': b.vin.vintage,
      'c': [_r(e.centre.dx), _r(e.centre.dy)],
      'par': provisoire ? 'secours' : parLeTelephone ? 'telephone' : 'ia',
      'ms': _maintenant().difference(l.depuis).inMilliseconds,
    });
    _prevenir();
  }

  /// « Merlot USA » sans maison, c'est cent vins : gardé en mémoire, il passerait ailleurs pour un autre.
  static bool _aRetenir(BouteilleEnRayon b) =>
      b.vin.producer.trim().isNotEmpty || MotsDuVin(MotsDuVin.normaliser(b.vin.name)).propres.isNotEmpty;

  /// Personne n'a su la lire : une marque creuse, à regarder de plus près.
  void _sansReponse(_Etiquette e) {
    if (e.douteuse) return _retirer(e);
    e.lecture.creuses++;
    tracker.marquerALire(
      e.lecture.id,
      [(boite: e.boite, etiquette: e.centre)],
      enLecture: false,
      // Un prix sans bouteille : une place vide le restera.
      sansSecondEssai: e.vue.muette,
    );
  }

  /// L'IA ne peut pas répondre maintenant : ce que l'application sait seule, en attendant.
  void _enAttendant(_Etiquette e) {
    if (e.vinId != null || e.vue.muette) return;
    _sansArreter(() {
      final b = moyens.reconnaitreSansReseau(e.colonne);
      if (b != null) _poser(e, b, parLeTelephone: true, provisoire: true);
    });
  }

  // ── Demander à l'IA ───────────────────────────────────────────────────────────

  void _pomperLots() {
    if (_fini) return;
    if (_arret != null) {
      for (final e in [..._fileTexte, ..._fileImage]) {
        _enAttendant(e);
        if (e.vinId == null) _sansReponse(e);
        _repondu(e);
      }
      _fileTexte.clear();
      _fileImage.clear();
      return;
    }
    while (_fileTexte.length + _fileImage.length > _etiquettesEnAttenteMax) {
      final e = (_fileImage.isEmpty ? _fileTexte : _fileImage).removeAt(0);
      if (e.vinId == null) _sansReponse(e);
      _repondu(e);
    }
    while (_requetes < (sansReseau ? 1 : _requetesMax)) {
      final t = _maintenant();
      if (_prochainEssai case final quand? when t.isBefore(quand)) {
        _reveiller(quand.difference(t));
        return;
      }
      final texte = _lot(_fileTexte, RayonScanService.maxEtiquettesParTexte, t, _attenteLotMs);
      if (texte != null) {
        unawaited(_demander(texte, _demanderTexte));
        continue;
      }
      final image = _planches < _planchesMax ? _lotImage(t) : null;
      if (image == null) return;
      unawaited(_demander(image, _demanderImage, planche: true));
    }
  }

  void _reveiller(Duration d) {
    _reveil?.cancel();
    _reveil = Timer(d + const Duration(milliseconds: 5), _pomperLots);
  }

  /// Les [max] étiquettes les plus proches de ce qu'on regarde, dès que le lot est plein ou n'a plus rien à attendre.
  List<_Etiquette>? _lot(List<_Etiquette> file, int max, DateTime t, int attente) {
    if (file.isEmpty) return null;
    if (file.length < max && (_aReconnaitre.isNotEmpty || _lectures.any((l) => !l.texteLu))) {
      final attend = t.difference(file.map((e) => e.enFileDepuis).reduce((a, b) => a.isBefore(b) ? a : b)).inMilliseconds;
      if (attend < attente) {
        _reveiller(Duration(milliseconds: attente - attend));
        return null;
      }
    }
    final lot = _parDistance(file).take(max).toList();
    file.removeWhere(lot.contains);
    return lot;
  }

  /// Une planche se découpe dans une seule photo.
  List<_Etiquette>? _lotImage(DateTime t) {
    if (_fileImage.isEmpty) return null;
    final l = _laPlusProche(_fileImage).lecture;
    final deLaPhoto = [for (final e in _fileImage) if (e.lecture == l) e];
    final max = _reseauLent ? PlancheEtiquettes.maxEtiquettesReseauLent : PlancheEtiquettes.maxEtiquettes;
    if (deLaPhoto.length < max && _textesEnVol.any((e) => e.lecture == l)) {
      final attend = t.difference(deLaPhoto.map((e) => e.enFileDepuis).reduce((a, b) => a.isAfter(b) ? a : b));
      final reste = _attentePlancheMs - attend.inMilliseconds;
      if (reste > 0) {
        _reveiller(Duration(milliseconds: reste));
        return null;
      }
    }
    final lot = _lot(deLaPhoto, max, t, _attentePlancheMs);
    if (lot != null) _fileImage.removeWhere(lot.contains);
    return lot;
  }

  Future<void> _demander(
    List<_Etiquette> lot,
    Future<void> Function(List<_Etiquette>) comment, {
    bool planche = false,
  }) async {
    final s = _session;
    _requetes++;
    if (planche) _planches++;
    _prevenir();
    try {
      await comment(lot);
      if (s != _session || _fini) return;
      _echecsReseau = 0;
      _prochainEssai = null;
    } catch (e) {
      if (s != _session || _fini) return;
      final restent = [for (final x in lot) if (!x.repondue) x];
      if (e is LimiteIaAtteinte || e is ErreurDite && e.phrase == AccordIa.refus) {
        AppLogger.warning('RAYON_AR', 'L’IA ne répondra plus aujourd’hui : $e');
        _fileImage.addAll(restent);
        if (_arret == null) {
          _arret = e;
          surArret?.call(e);
        }
      } else {
        _reseauAbsent(restent, e);
      }
    } finally {
      if (s == _session) {
        _requetes--;
        if (planche) _planches--;
        for (final l in {for (final e in lot) e.lecture}) {
          _fermer(l);
        }
        _pomperLots();
        _prevenir();
      }
    }
  }

  /// Pas de réponse : les étiquettes gardent leur place dans la file, et on réessaie de moins en moins souvent.
  void _reseauAbsent(List<_Etiquette> restent, Object e) {
    AppLogger.info('RAYON_AR', 'Lecture remise à plus tard (${restent.length} étiquettes) : $e');
    surEvenement?.call('reseau', {'erreur': '$e', 'n': restent.length});
    final attente = attentesReseauMs[math.min(_echecsReseau, attentesReseauMs.length - 1)];
    _echecsReseau++;
    _reseauLent = true;
    _prochainEssai = _maintenant().add(Duration(milliseconds: attente));
    for (final x in restent) {
      // Une même demande qui échoue sans cesse, c'est elle qui ne va pas : elle ne bloquera pas les suivantes.
      if (++x.echecs >= 5) {
        if (x.vinId == null) _sansReponse(x);
        _repondu(x);
        continue;
      }
      (x.parImage ? _fileImage : _fileTexte).add(x);
      _enAttendant(x);
    }
  }

  void _duree(int ms) => _reseauLent = ms >= 5500 || _reseauLent && ms >= 4500;

  void _repondu(_Etiquette e) {
    if (e.repondue) return;
    e.repondue = true;
    e.lecture.enAttente--;
    _fermer(e.lecture);
  }

  Future<void> _demanderTexte(List<_Etiquette> lot) async {
    surEvenement?.call('demande', {'voie': 'texte', 'ids': [for (final e in lot) e.lecture.id], 'n': lot.length});
    _textesEnVol.addAll(lot);
    final LectureParTexte r;
    try {
      r = await moyens.lireTextes([for (final (i, e) in lot.indexed) (index: i, colonne: e.colonne)]);
    } finally {
      _textesEnVol.removeAll(lot);
    }
    if (lot.every((e) => _perimee(e.lecture))) return;
    _duree(r.dureeMs);
    _apprendreDevise(r.devise);
    for (final (i, e) in lot.indexed) {
      if (_perimee(e.lecture) || e.retiree) continue;
      final b = r.parIndice[i];
      _parTexte++;
      if (b != null && IdentiteBouteilleAr.estNommee(b)) {
        _nommeesParTexte++;
        _reponse(e, b);
      } else {
        // Le texte ne suffisait pas : l'image tranchera.
        e
          ..parImage = true
          ..enFileDepuis = _maintenant();
        _fileImage.add(e);
      }
    }
    surEvenement?.call('reponse', {'voie': 'texte', 'ms': r.dureeMs, 'vins': r.parIndice.length, 'n': lot.length});
  }

  void _reponse(_Etiquette e, BouteilleEnRayon b) {
    if (!_sansArreter(() => _croire(e, b)) && e.vinId == null) _sansReponse(e);
    _repondu(e);
  }

  void _croire(_Etiquette e, BouteilleEnRayon b) {
    // L'IA arrondit ou devine volontiers les centimes d'un prix minuscule. Elle ne le rend sûr qu'en lisant, sur
    // l'image, exactement les mêmes que le téléphone.
    final prix = b.vin.bottlePrice, duRail = e.colonne.prix;
    final confirme = e.parImage && duRail.centimes && prix != null && prix == duRail.prix;
    final juste = _sansMaison(moyens.corriger(b.copyWith(prixApproche: prix != null && !confirme), e.vue.lignes), e);
    if (!e.vue.muette) {
      final n = NomSurEtiquette(e.vue.texte, lignes: e.vue.lignes);
      _lues.add((mots: n.mots, texte: n.texte, grands: n.grands, vin: juste));
      if (_lues.length > 200) _lues.removeAt(0);
    }
    _poser(e, juste, parLeTelephone: false);
  }

  /// L'IA n'a pas vu de maison, ou a pris un mot du goût pour une maison : le nom imprimé par le magasin est alors souvent
  /// plus complet que le sien (« Merlot Pays d'Oc » pour « Merlot »).
  static BouteilleEnRayon _sansMaison(BouteilleEnRayon b, _Etiquette e) {
    final gout = NomDuRail.nEstQueDuGout(b.vin.producer);
    if (b.vin.producer.trim().isNotEmpty && !gout) return b;
    final rail = e.colonne.duRail?.nom ?? '';
    Set<String> mots(String t) => MotsDuVin.normaliser(t).split(' ').toSet();
    final plusComplet = mots(rail).length > mots(b.vin.name).length && mots(rail).containsAll(mots(b.vin.name));
    return b.copyWith(vin: b.vin.copyWith(producer: '', name: plusComplet ? rail : b.vin.name));
  }

  Future<void> _demanderImage(List<_Etiquette> lot) async {
    final planche = await _composer(lot);
    if (_perimee(lot.first.lecture)) return;
    if (planche == null) {
      for (final e in lot) {
        if (e.vinId == null) _sansReponse(e);
        _repondu(e);
      }
      return;
    }
    surEvenement?.call(
      'demande',
      {'voie': 'image', 'ids': [lot.first.lecture.id], 'n': lot.length, 'octets': planche.jpeg.length},
      jpeg: planche.jpeg,
    );
    final confirmees = <int>{};
    var ecartees = 0, dureeMs = 0;
    await for (final evt in moyens.lireImage(planche.jpeg)) {
      if (_perimee(lot.first.lecture)) return;
      dureeMs = evt.dureeMs;
      _apprendreDevise(evt.devise);
      if (evt.enrichissementCollectif case final c?) tracker.appliquerEnrichissementCollectif(c);
      final b = evt.bouteille;
      if (b == null) continue;
      final i = _etiquetteDe(b, lot, planche, confirmees);
      if (i == null) {
        ecartees++;
        continue;
      }
      if (_ecrit(lot[i], b)) confirmees.add(i);
      _reponse(lot[i], b);
    }
    _duree(dureeMs);
    surEvenement?.call('reponse', {
      'voie': 'image',
      'ms': dureeMs,
      'vins': lot.where((e) => e.repondue).length,
      'n': lot.length,
      'ecartees': ecartees,
    });
    for (final e in lot) {
      if (e.repondue) continue;
      if (e.vinId == null) _sansReponse(e);
      _repondu(e);
    }
  }

  bool _ecrit(_Etiquette e, BouteilleEnRayon b) =>
      !e.vue.muette &&
      MoteurReconnaissanceLocaleAr.texteConfirme(e.colonne,
          nom: b.vin.name, producteur: b.vin.producer, couleur: b.vin.wineType);

  /// De quelle étiquette de la planche parle cette réponse ? Celle où tombe son cadre, sauf si ce qui est écrit dessus
  /// la dément ; alors celle dont le texte la confirme, ou aucune.
  int? _etiquetteDe(BouteilleEnRayon b, List<_Etiquette> lot, PlancheEtiquettes planche, Set<int> confirmees) {
    if (!IdentiteBouteilleAr.estNommee(b)) return null;
    final i = planche.caseDe(b.boite);
    if (i != null && lot[i].retiree) return null;
    if (i != null &&
        !confirmees.contains(i) &&
        (!lot[i].repondue || _ecrit(lot[i], b)) &&
        !MoteurReconnaissanceLocaleAr.texteDement(lot[i].colonne, nom: b.vin.name, producteur: b.vin.producer)) {
      return i;
    }
    for (var j = 0; j < lot.length; j++) {
      if (j != i && !lot[j].retiree && !confirmees.contains(j) && _ecrit(lot[j], b)) return j;
    }
    return null;
  }

  /// Rien de lisible pour le téléphone : l'IA regarde la photo entière, comme on regarderait le rayon.
  Future<void> _lirePhotoEntiere(_Lecture l) async {
    final s = _session;
    l.enAttente++;
    _requetes++;
    _prevenir();
    var masques = const <BoiteBouteille>[];
    try {
      final im = await moyens.ouvrir(l.photo, largeurCible: math.min(l.photo.largeur, 1600));
      final Uint8List? jpeg;
      try {
        jpeg = await PlancheEtiquettes.reduire(im, cadre: l.photo.cadreDeLaVue);
      } finally {
        im.dispose();
      }
      if (jpeg == null || _perimee(l)) return;
      surEvenement?.call('demande', {'voie': 'entiere', 'ids': [l.id], 'octets': jpeg.length}, jpeg: jpeg);
      await for (final evt in moyens.lireImage(jpeg)) {
        if (_perimee(l)) return;
        if (evt.termine) masques = evt.masques;
        _apprendreDevise(evt.devise);
        final b = evt.bouteille;
        if (b?.boite == null || !IdentiteBouteilleAr.estNommee(b!)) continue;
        final complet = moyens.enrichir(b.copyWith(prixApproche: b.vin.bottlePrice != null));
        final premier = l.vins++ == 0;
        l.premiereMs ??= _maintenant().difference(l.depuis).inMilliseconds;
        if (_aRetenir(complet)) l.sus.add(complet);
        tracker.integrerVinEnFlux(l.id, complet);
        surVin?.call(complet, premier: premier);
        _prevenir();
      }
      _echecsReseau = 0;
      _photosSansVin = l.vins == 0 && masques.isEmpty ? _photosSansVin + 1 : 0;
    } catch (e) {
      if (_perimee(l)) return;
      if (e is LimiteIaAtteinte || e is ErreurDite && e.phrase == AccordIa.refus) {
        if (_arret == null) {
          _arret = e;
          surArret?.call(e);
        }
      } else {
        AppLogger.info('RAYON_AR', 'Photo entière non lue : $e');
      }
    } finally {
      if (s == _session) _requetes--;
      if (!_perimee(l)) {
        l
          ..masques = masques
          ..creuses = masques.length
          ..enAttente = l.enAttente - 1;
        _fermer(l);
        _pomperLots();
      }
      _prevenir();
    }
  }

  // ── La photo en pleine définition ─────────────────────────────────────────────

  Future<PlancheEtiquettes?> _composer(List<_Etiquette> lot) {
    final photo = lot.first.lecture.photo;
    final p = _composition.then((_) async {
      if (_perimee(lot.first.lecture)) return null;
      try {
        return await PlancheEtiquettes.composer(
          await _image(photo, [for (final e in lot) e.vue.bouteille.width * photo.largeur].reduce(math.min)),
          [for (final e in lot) e.vue.aMontrer(photo.largeur / photo.hauteur)],
          qualite: _reseauLent ? 65 : 76,
        );
      } catch (e) {
        AppLogger.info('RAYON_AR', 'Planche d’étiquettes impossible : $e');
        return null;
      }
    });
    _composition = p.then((_) {});
    return p;
  }

  /// Douze millions de points tiennent 50 Mo : une seule photo ouverte à la fois, et réduite quand les étiquettes sont
  /// assez grandes.
  Future<ui.Image> _image(PhotoRayonAr photo, double bouteillePx) async {
    final largeur = bouteillePx >= 800 ? photo.largeur ~/ 2 : photo.largeur;
    final o = _ouverte;
    if (o != null && o.id == photo.id && o.largeur >= largeur) return o.image;
    o?.image.dispose();
    _ouverte = null;
    final im = await moyens.ouvrir(photo, largeurCible: largeur);
    _ouverte = (id: photo.id, largeur: largeur, image: im);
    return im;
  }

  void _fermerImage(int? id) {
    _composition = _composition.then((_) {
      if (_ouverte != null && (id == null || _ouverte!.id == id)) {
        _ouverte!.image.dispose();
        _ouverte = null;
      }
    });
  }

  // ── Fin d'une photo ───────────────────────────────────────────────────────────

  void _fermer(_Lecture l) {
    if (l.fermee || !l.texteLu || l.enAttente > 0 || _perimee(l)) return;
    l.fermee = true;
    l.patience?.cancel();
    _lectures.remove(l);
    tracker.finaliserCaptureFlux(
      l.id,
      masques: l.masques,
      nbVinsRecus: l.vins + l.connues + l.creuses + l.provisoires,
      maintenant: _maintenant(),
    );
    _fermerImage(l.id);
    AppLogger.info(
      'RAYON_AR',
      'Photo ${l.id} (${l.photo.largeur}×${l.photo.hauteur}${l.photo.hauteDefinition ? '' : ', viseur'}, '
          '${l.jusqua.difference(l.depuis).inMilliseconds} ms'
          '${l.pose == null ? '' : ', 1/${(1 / l.pose!.secondes).round()} s à ${l.pose!.iso.round()} ISO'}'
          ', main à ${tracker.vitesseDe(l.id).toStringAsFixed(2)}) : ${l.lignes.length} lignes en ${l.texteMs} ms, '
          '${l.etiquettes.length} étiquettes, ${l.connues} déjà vues, ${l.reconnues} reconnues sur le téléphone, '
          '${l.provisoires} nommées par le rail, ${l.vins - l.reconnues} par l’IA, ${l.creuses} illisibles • '
          '${l.nbSurvol == 0 ? '' : '${l.dePres ? 'de près' : 'de loin'}, ${l.faites.length} morceaux${_mesures()} • '}1re bulle ${l.premiereMs ?? '-'} ms • '
          'tout en ${_maintenant().difference(l.depuis).inMilliseconds} ms',
    );
    surEvenement?.call('lue', {
      'id': l.id,
      'lignes': l.lignes.length,
      'texteMs': l.texteMs,
      'etiquettes': l.etiquettes.length,
      'connues': l.connues,
      'reconnues': l.reconnues,
      'rail': l.provisoires,
      if (l.nbSurvol > 0) 'dePres': l.dePres,
      'morceaux': l.faites.length,
      'mesures': [for (final m in OcrArService.mesures) [m.ouvrir, m.lire]],
      'ia': l.vins - l.reconnues,
      'creuses': l.creuses,
      'premiereMs': l.premiereMs,
      'ms': _maintenant().difference(l.depuis).inMilliseconds,
    });
    if (l.sus.isNotEmpty) surPhotoLue?.call(l.sus);
  }

  /// Ce que coûte un morceau à ce téléphone : ouvrir la photo, puis la lire.
  static String _mesures() {
    final m = OcrArService.mesures;
    if (m.isEmpty) return '';
    int milieu(Iterable<int> x) => (x.toList()..sort())[x.length ~/ 2];
    return ' (${milieu(m.map((x) => x.ouvrir))} + ${milieu(m.map((x) => x.lire))} ms chacun)';
  }

  /// Attend que ce qui est en train d'être lu le soit : [photo], celle qu'on fige, au plus [max], car après plus personne
  /// ne la lira ; le reste du rayon, au plus [autour].
  Future<void> attendre(
    PhotoRayonAr? photo, {
    Duration max = const Duration(seconds: 8),
    Duration autour = const Duration(milliseconds: 2500),
  }) async {
    final depuis = Stopwatch()..start();
    while (lit && depuis.elapsed < (_lectures.any((l) => l.id == photo?.id) ? max : autour)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Ce qu'on garde en figeant [photo] : les vins qu'elle montre, chacun à sa place dessus, puis ceux lus ailleurs dans
  /// le rayon, sans place.
  List<BouteilleEnRayon> vinsFiges(PhotoRayonAr? photo) {
    final dessus = <String, BouteilleEnRayon>{};
    for (final a in photo == null ? const <AncreBouteilleAr>[] : tracker.vinsSur(photo.id)) {
      final c = photo!.versPhoto(a.centreEtiquette);
      if (c.dx < 0.01 || c.dx > 0.99 || c.dy < 0.01 || c.dy > 0.99) continue;
      final boite = photo.boiteVersPhoto(BoiteBouteille(ymin: a.ymin, xmin: a.xmin, ymax: a.ymax, xmax: a.xmax));
      dessus[a.bouteille.vin.id] = a.bouteille.copyWith(photoIndex: 0, boite: boite);
    }
    return [
      ...dessus.values,
      for (final a in tracker.ancres)
        if (!dessus.containsKey(a.bouteille.vin.id)) a.bouteille.copyWith(photoIndex: 0, effacerBoite: true),
    ];
  }

  /// La photo à figer : la dernière si elle montre encore ce que montre l'écran, sinon une nouvelle.
  Future<PhotoRayonAr?> photoAFiger() async {
    for (var i = 0; _photoEnCours && i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    for (final id in _photos.keys.toList().reversed) {
      final prise = _prisesLe[id];
      if (prise == null) continue; // Abandonnée pendant qu'on attendait la précédente.
      final age = _maintenant().difference(prise).inMilliseconds;
      final p = tracker.aLEcran(id, const ui.Offset(0.5, 0.5));
      final l = _lectures.where((l) => l.id == id).firstOrNull;
      if (age > 4000 || p == null || (p.dx - 0.5).abs() > 0.08 || (p.dy - 0.5).abs() > 0.06) continue;
      if (l == null || await l.placee) return _photos[id];
    }
    final l = await _photographier(toutDeSuite: true);
    if (l != null && await l.placee) return l.photo;
    // Mieux vaut la dernière photo de ce rayon que pas de photo.
    for (final id in _photos.keys.toList().reversed) {
      final l = _lectures.where((l) => l.id == id).firstOrNull;
      if (l == null || await l.placee) return _photos[id];
    }
    return null;
  }

  // ── Les fichiers ──────────────────────────────────────────────────────────────

  Directory get _dossier => _dossierImpose ?? Directory('${Directory.systemTemp.path}/chatmelier_ar');

  Future<String> _garder(String chemin, int id) async {
    try {
      final d = await _dossier.create(recursive: true);
      final cible = '${d.path}/${_session}_$id.jpg';
      return (await File(chemin).rename(cible)).path;
    } catch (_) {
      return chemin;
    }
  }

  void _oublierVieillesPhotos() {
    if (_photos.length <= _photosGardees) return;
    final utiles = {for (final a in tracker.ancres) a.zoneId, for (final l in _lectures) l.id};
    _supprimer(_photos.keys.firstWhere((i) => !utiles.contains(i), orElse: () => _photos.keys.first));
  }

  void _supprimer(int id) {
    final p = _photos.remove(id);
    _prisesLe.remove(id);
    if (p?.chemin case final c?) unawaited(File(c).delete().then((_) {}, onError: (_) {}));
  }

  Future<void> _viderDossier() async {
    try {
      if (await _dossier.exists()) await _dossier.delete(recursive: true);
    } catch (_) {
      // Le système videra ce dossier temporaire lui-même.
    }
  }
}

/// Une photo en train d'être lue.
class _Lecture {
  PhotoRayonAr photo;
  final bool manuelle;
  final DateTime depuis, jusqua;
  final int session;

  /// Les morceaux du premier coup d'œil, s'il y en a un, puis ceux à pleine finesse.
  final List<ui.Rect> tuiles;
  final int nbSurvol;
  late Future<bool> placee;

  /// Les morceaux à lire ; `null` tant que le premier coup d'œil n'a pas dit lesquels.
  Set<int>? utiles;

  /// Les bouteilles sont assez grandes pour que le premier coup d'œil suffise.
  bool dePres = false;

  final Set<int> demandees = {}, faites = {};
  final Map<int, List<LigneOcrAr>> parTuile = {};
  final List<_Etiquette> etiquettes = [];
  final List<BouteilleEnRayon> sus = [];
  List<BoiteBouteille> masques = const [];
  bool toutesTrouvees = false, texteLu = false, fermee = false;

  /// Le téléphone était trop lent : l'IA lit la photo entière.
  bool confiee = false;

  /// Le texte est en train d'être rangé ; d'autres morceaux sont arrivés depuis.
  bool enRangement = false, aRanger = false;
  Timer? patience;
  Pose? pose;
  int enAttente = 0, vins = 0, connues = 0, reconnues = 0, creuses = 0, provisoires = 0;
  int? texteMs, premiereMs;

  _Lecture._(this.photo, this.manuelle, this.depuis, this.jusqua, this.session, List<ui.Rect> survol)
      : tuiles = [...survol, ...photo.tuiles()],
        nbSurvol = survol.length {
    if (survol.isEmpty) utiles = fines.toSet();
  }

  factory _Lecture(PhotoRayonAr photo, bool manuelle, DateTime depuis, DateTime jusqua, int session,
          {required bool avecSurvol}) =>
      _Lecture._(photo, manuelle, depuis, jusqua, session, avecSurvol ? photo.survol() : const []);

  int get id => photo.id;

  Iterable<int> get fines => Iterable.generate(tuiles.length - nbSurvol, (i) => nbSurvol + i);
  Iterable<int> get aLire => utiles ?? Iterable.generate(nbSurvol);
  bool get enSurvol => utiles == null;
  bool survole(Set<int> faites) => faites.length >= nbSurvol;
  bool toutLu(Set<int> faites) => utiles != null && faites.containsAll(utiles!);

  /// Le texte lu. Ce qu'on a relu de plus près remplace ce qu'avait dit le premier coup d'œil, sauf un mot que le bord du
  /// morceau a coupé en deux. De loin, le premier coup d'œil ne compte pas.
  List<LigneOcrAr> get lignes {
    final detail = [for (final MapEntry(:key, :value) in parTuile.entries) if (key >= nbSurvol) for (final l in value) (l, key)];
    if (utiles != null && !dePres) return [for (final d in detail) d.$1];
    final survol = [for (final MapEntry(:key, :value) in parTuile.entries) if (key < nbSurvol) ...value];
    bool meme(LigneOcrAr a, LigneOcrAr b) =>
        a.xmin < b.centreX && a.xmax > b.centreX && a.ymin < b.centreY && a.ymax > b.centreY ||
        b.xmin < a.centreX && b.xmax > a.centreX && b.ymin < a.centreY && b.ymax > a.centreY;
    final nets = [
      for (final (l, i) in detail)
        if (!_auBord(l, tuiles[i]) || !survol.any((a) => meme(a, l))) l,
    ];
    return [
      for (final a in survol)
        if (!nets.any((l) => meme(a, l))) a,
      ...nets,
    ];
  }

  static bool _auBord(LigneOcrAr l, ui.Rect t) {
    const d = 0.003;
    return t.left > 0 && l.xmin < t.left + d ||
        t.right < 1 && l.xmax > t.right - d ||
        t.top > 0 && l.ymin < t.top + d ||
        t.bottom < 1 && l.ymax > t.bottom - d;
  }
}

class _Etiquette {
  final _Lecture lecture;
  EtiquetteVue vue;
  ColonneOcrBouteille colonne;

  /// Sa place dans la vue de la photo, puis celle de chaque bouteille identique.
  final List<ui.Offset> places;
  final BoiteBouteille boite;
  ui.Offset get centre => places.first;

  /// Sa bulle ; posée pour elle, ou déjà là.
  String? vinId;
  bool sienne = false;
  bool demandee = false, retiree = false;

  /// La photo lue en entier, on n'y a plus vu d'étiquette : une fiche de dégustation, peut-être. À l'IA de le dire.
  bool douteuse = false;
  late bool parImage;
  bool repondue = false;
  int echecs = 0;
  DateTime enFileDepuis = DateTime.fromMillisecondsSinceEpoch(0);

  _Etiquette(this.lecture, this.vue)
      : colonne = vue.versColonne(lecture.photo),
        places = vue.placesDansLaVue(lecture.photo),
        boite = vue.boiteDansLaVue(lecture.photo) {
    parImage = !_nommee;
  }

  /// Le texte suffit sans doute : l'étiquette nomme quelqu'un, ou c'est celle de prix qui le fait.
  bool get _nommee => !vue.muette && MoteurReconnaissanceLocaleAr.texteAssezRiche(colonne.texte);

  void revoir(EtiquetteVue v) {
    vue = v;
    colonne = v.versColonne(lecture.photo);
  }

  /// La même étiquette, relue avec tout ce qui l'entoure. Ou sa jumelle : des bouteilles identiques, ce n'est pas
  /// toujours la même qu'on montre.
  bool memeQue(EtiquetteVue v) {
    final w = math.max(vue.cadre.width, v.cadre.width), k = lecture.photo.largeur / lecture.photo.hauteur;
    bool ici(ui.Offset c) {
      final d = vue.cadre.center - c;
      return d.dx.abs() < 0.4 * w && d.dy.abs() < 0.6 * w * k;
    }

    return ici(v.cadre.center) || v.places.any(ici);
  }

  /// Ses lignes sont celles de [v], ou de son étiquette de prix.
  bool estDans(EtiquetteVue v) => vue.lignes.any((a) => [...v.lignes, ...v.lignesPrix].any((b) =>
      a.xmin < b.centreX && a.xmax > b.centreX && a.ymin < b.centreY && a.ymax > b.centreY));

  bool surLaMemeBouteille(EtiquetteVue v) => _aCoteDe(v.cadre.center, math.min(vue.bouteille.width, v.bouteille.width));

  bool surUneAutreBouteille(EtiquetteVue v) => [v.bouteille.center, ...v.places.skip(1)]
      .every((c) => (vue.bouteille.center.dx - c.dx).abs() > 0.6 * v.bouteille.width);

  /// Sur une des bouteilles identiques que montre [v].
  bool dansLaRangee(EtiquetteVue v) => v.places.any((c) => _aCoteDe(c, v.bouteille.width));

  bool _aCoteDe(ui.Offset c, double p) {
    final d = vue.cadre.center - c, k = lecture.photo.largeur / lecture.photo.hauteur;
    return d.dx.abs() < 0.45 * p && d.dy.abs() < 0.9 * p * k;
  }
}
