import 'dart:async' show TimeoutException;
import 'dart:io' show File, Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

import '../../../shared/utils/app_logger.dart';

/// Combien de temps une photo a été exposée, et à quelle sensibilité.
typedef Pose = ({double secondes, double iso});

/// La pose que l'appareil a notée dans sa photo, ou `null`. Ses premiers 64 Ko suffisent.
Future<Pose?> poseDeLaPhoto(String chemin) async {
  final f = await File(chemin).open();
  try {
    return poseDuJpeg(await f.read(65536));
  } finally {
    await f.close();
  }
}

/// La même, dans l'en-tête Exif d'un JPEG.
Pose? poseDuJpeg(Uint8List o) {
  final d = ByteData.sublistView(o);
  try {
    // Les segments du JPEG, jusqu'à celui qui porte « Exif ».
    for (var i = 2; o[i] == 0xFF && o[i + 1] != 0xDA; i += 2 + d.getUint16(i + 2)) {
      if (o[i + 1] != 0xE1 || String.fromCharCodes(o, i + 4, i + 8) != 'Exif') continue;
      final t = i + 10;
      final ordre = o[t] == 0x49 ? Endian.little : Endian.big;
      int court(int p) => d.getUint16(t + p, ordre);
      int long(int p) => d.getUint32(t + p, ordre);
      // Où est écrite la valeur [cle] d'un répertoire, ou `null`.
      int? valeur(int repertoire, int cle) {
        for (var n = 0; n < court(repertoire); n++) {
          if (court(repertoire + 2 + n * 12) == cle) return repertoire + 10 + n * 12;
        }
        return null;
      }

      final exif = valeur(long(4), 0x8769);
      if (exif == null) return null;
      final temps = valeur(long(exif), 0x829A), iso = valeur(long(exif), 0x8827);
      if (temps == null || iso == null) return null;
      final s = long(long(temps)) / long(long(temps) + 4);
      return s > 0 && s < 2 && court(iso) > 0 ? (secondes: s, iso: court(iso).toDouble()) : null;
    }
  } catch (_) {
    // En-tête coupé ou inhabituel : on fera sans.
  }
  return null;
}

/// La torche aiderait : l'image est noire et [plate], ou la dernière [photo] a demandé plus qu'un soixantième de seconde
/// à une sensibilité confortable. Une image plate mais claire, c'est un mur, ou une main qui court.
bool manqueDeLumiere({required double clarte, required bool plate, Pose? photo}) =>
    plate && clarte < 55 || photo != null && photo.secondes * photo.iso > 20;

/// Une ampoule qui clignote, cent fois par seconde, ne se voit pas sur une pose d'un centième de seconde. Plus courte,
/// la pose en attrape les creux : des bandes sombres traversent l'image, et elles sont ailleurs à l'image suivante.
class Clignotement {
  final int largeur, hauteur;
  Clignotement(this.largeur, this.hauteur);

  ({Float64List colonnes, Float64List lignes})? _avant;
  final List<bool> _vus = [];

  /// De combien la clarté des colonnes change d'une image à l'autre, à scène égale. Devant un vrai rayon, la main qui
  /// marche en fait bouger 0,06 au plus. À 0,2, l'œil voit les bandes : le suivi et la lecture, eux, s'en passent.
  static const double _seuil = 0.2;

  void oublier() {
    _avant = null;
    _vus.clear();
  }

  /// Une image grise du viseur de plus. [dx], [dy] : de combien la scène y a glissé depuis la précédente, en parts
  /// d'image. Vrai quand la lumière clignote, sans doute possible.
  bool voir(Uint8List grille, double dx, double dy) {
    final avant = _avant, v = variation(grille, dx, dy);
    if (avant == null) return false;
    _vus.add(v > _seuil);
    if (_vus.length > 12) _vus.removeAt(0);
    return _vus.length >= 8 && _vus.where((x) => x).length * 3 >= _vus.length * 2;
  }

  @visibleForTesting
  double variation(Uint8List grille, double dx, double dy) {
    final c = Float64List(largeur), l = Float64List(hauteur);
    var total = 0.0;
    for (var y = 0, i = 0; y < hauteur; y++) {
      for (var x = 0; x < largeur; x++, i++) {
        c[x] += grille[i];
        l[y] += grille[i];
        total += grille[i];
      }
    }
    if (total < 3 * largeur * hauteur) return 0; // Tout noir : rien à en dire.
    for (var x = 0; x < largeur; x++) {
      c[x] *= largeur / total;
    }
    for (var y = 0; y < hauteur; y++) {
      l[y] *= hauteur / total;
    }
    final a = _avant;
    _avant = (colonnes: c, lignes: l);
    // Selon le téléphone, le capteur lit l'image colonne après colonne ou ligne après ligne.
    return a == null ? 0 : math.max(_ecart(a.colonnes, c, dx * largeur), _ecart(a.lignes, l, dy * hauteur));
  }

  static double _ecart(Float64List avant, Float64List apres, double glisse) {
    final r = <double>[
      for (var i = 0; i < avant.length; i++)
        if (i + glisse case final u when u >= 0 && u < avant.length - 1)
          (apres[u.floor()] * (1 - u + u.floor()) + apres[u.floor() + 1] * (u - u.floor())) / math.max(avant[i], 0.05) - 1,
    ];
    if (r.length < avant.length ~/ 2) return 0;
    // Le détail du rayon, décalé d'une fraction de point, ne compte pas : une bande est bien plus large.
    const n = 7;
    var s = 0.0, t = 0.0;
    final k = r.length - n + 1;
    final lisse = [for (var i = 0; i < k; i++) r.skip(i).take(n).reduce((a, b) => a + b) / n];
    for (final v in lisse) {
      s += v;
      t += v * v;
    }
    return math.sqrt(math.max(0, t / k - (s / k) * (s / k)));
  }
}

/// La caméra s'est fermée, ou n'a pas répondu à temps. Ce n'est que partie remise : rouverte, elle retrouve sa pose.
class PoseRemise implements Exception {
  const PoseRemise();
}

/// La pose de la Loupe, assez courte pour qu'une photo prise en marchant soit nette.
///
/// Laissé à lui-même, l'appareil pose un centième de seconde : la main qui glisse y perd toutes les petites lignes. La
/// première photo dit de combien de lumière le rayon a besoin ; ensuite, il la reçoit en bien moins de temps, à une
/// sensibilité d'autant plus haute, et l'image reste aussi claire. Au moindre doute, l'appareil reprend la main.
///
/// Sur iPhone, l'exposition automatique sait se limiter elle-même (packages/camera_avfoundation) : il n'y a qu'à lui
/// dire d'arrêter si la lumière clignote.
class PoseCourte {
  /// Règle l'appareil et rend ce qu'il a accepté, ou `null` s'il ne se règle pas. Lève [PoseRemise] s'il est fermé.
  final Future<Pose?> Function(Pose) regler;
  final Future<void> Function() rendre;

  /// La pose des prochaines photos a changé.
  final void Function(Pose) surPose;

  /// Sur iPhone : ôte la limite que l'extension de la caméra s'impose. `null` ailleurs.
  final Future<void> Function()? oterLaLimite;

  /// La pose courte n'aura plus lieu, et pourquoi.
  final void Function(String raison)? surAbandon;

  PoseCourte({
    required this.surPose,
    this.regler = _regler,
    this.rendre = _rendre,
    this.oterLaLimite,
    this.surAbandon,
  });

  static const double _laPlusCourte = 1 / 600, _laPlusLongue = 1 / 60;

  /// La sensibilité à ne pas dépasser sans allonger la pose : au-delà, le grain mange les petites lettres à son tour.
  static const double _isoConfortable = 1200;
  static const int _delaiMs = 350;

  Pose? _reglee;

  /// Ce que l'appareil choisissait seul.
  Pose? _seul;
  final Clignotement _clignotement = Clignotement(120, 160);
  bool _enCours = false, _renonce = false;
  late bool _limitee = oterLaLimite != null;
  int _doutes = 0, _ignorees = 0;

  /// Un réglage demandé avant que l'appareil ait repris la main, et confirmé après, ne compte plus.
  int _tour = 0;
  DateTime _dernierReglage = DateTime.fromMillisecondsSinceEpoch(0);

  /// Clarté de l'image (0 à 255) quand l'appareil choisissait seul : c'est elle qu'on garde.
  double? _clarte;

  /// L'appareil pose ce qu'on lui a dit.
  bool get imposee => _reglee != null;

  static Pose _pour(double besoin) {
    final s = (besoin / _isoConfortable).clamp(_laPlusCourte, _laPlusLongue);
    return (secondes: s, iso: besoin / s);
  }

  /// Une photo vient d'être prise avec la pose [p].
  Future<void> apresPhoto(Pose p, DateTime maintenant) async {
    if (imposee) {
      final ignoree = p.secondes >= 2 * _reglee!.secondes;
      _ignorees = ignoree ? _ignorees + 1 : 0;
      // Une seule photo a pu partir avant que le réglage ne prenne. Deux de suite : l'appareil dit oui, et n'en fait rien.
      if (_ignorees < 2) return;
      await _renoncer('les photos n’en tiennent pas compte');
    }
    _seul = p;
    surPose(p);
    final voulue = _pour(p.secondes * p.iso);
    if (_renonce || _clarte == null || voulue.secondes > 0.75 * p.secondes) return;
    await _appliquer(voulue, maintenant);
  }

  /// L'appareil choisit de nouveau seul, et pour de bon.
  Future<void> _renoncer(String raison) async {
    _renonce = true;
    AppLogger.info('RAYON_AR', 'Pose courte abandonnée : $raison');
    surAbandon?.call(raison);
    await relacher();
  }

  /// Une image du viseur : sa clarté moyenne, et l'image elle-même ([grille], 120 × 160), où la scène a glissé de
  /// [dx] et [dy] depuis la précédente, en parts d'image. Sans [grille] : on ne sait pas de combien elle a glissé.
  Future<void> surImage(double clarte, DateTime maintenant, {Uint8List? grille, double dx = 0, double dy = 0}) async {
    final r = _reglee;
    if (grille == null) {
      _clignotement.oublier();
    } else if ((r != null || _limitee) && _clignotement.voir(grille, dx, dy)) {
      // D'ici la prochaine photo, qui dira la vraie, celle d'avant : la main doit ralentir dès maintenant.
      surPose(r != null && _seul != null ? _seul! : (secondes: 1 / 100, iso: 100));
      await _renoncer('la lumière clignote');
      _limitee = false;
      await oterLaLimite?.call();
      return;
    }
    if (r == null) {
      _clarte = (_clarte ?? clarte) * 0.9 + clarte * 0.1;
      return;
    }
    if (_enCours || maintenant.difference(_dernierReglage).inMilliseconds < _delaiMs) return;
    // En diaphragmes : l'image n'a pas la même clarté que la scène, elle est codée à la puissance 1/2,2.
    final ecart = 2.2 * math.log(_clarte!.clamp(60, 140) / math.max(clarte, 3)) / math.ln2;
    if (ecart.abs() < 0.3) {
      _doutes = 0;
      return;
    }
    if (ecart.abs() > 1.2 && ++_doutes >= 8) {
      return _renoncer('image à ${clarte.round()} au lieu de ${_clarte!.round()}');
    }
    final voulue = _pour(r.secondes * r.iso * math.pow(2, 0.7 * ecart.clamp(-1.5, 1.5)));
    await _appliquer(voulue, maintenant);
  }

  Future<void> _appliquer(Pose voulue, DateTime maintenant) async {
    if (_enCours) return;
    final tour = _tour, avant = _reglee;
    _enCours = true;
    _dernierReglage = maintenant;
    try {
      final p = await regler(voulue);
      if (tour != _tour) return;
      _reglee = p;
      if (p == null) {
        _renonce = true;
        await rendre();
      } else {
        surPose(p);
        if (avant == null) {
          AppLogger.info('RAYON_AR', 'Pose courte : 1/${(1 / p.secondes).round()} s à ${p.iso.round()} ISO');
        }
      }
    } on PoseRemise {
      if (tour == _tour && avant == null) await rendre();
    } finally {
      if (tour == _tour) _enCours = false;
    }
  }

  /// L'appareil choisit de nouveau seul. Toujours redemandé, même quand on croit n'avoir rien imposé : une pose
  /// oubliée noircirait les photos de toute l'application.
  Future<void> relacher() async {
    _tour++;
    _reglee = null;
    _enCours = false;
    _clarte = null;
    _doutes = _ignorees = 0;
    _clignotement.oublier();
    _limitee = oterLaLimite != null; // La Loupe rouverte, l'iPhone se limite à nouveau.
    await rendre();
  }

  static const _canal = MethodChannel('com.chatmelier/pose');
  static bool get _surAndroid => !kIsWeb && Platform.isAndroid;

  static Future<Pose?> _regler(Pose p) async {
    if (!_surAndroid) return null;
    try {
      final r = await _canal.invokeMapMethod<String, Object>('regler', {
        'ns': (p.secondes * 1e9).round(),
        'iso': p.iso.round(),
      }).timeout(const Duration(seconds: 2));
      final ns = r?['ns'] as num?, iso = r?['iso'] as num?;
      if (ns != null && iso != null) return (secondes: ns / 1e9, iso: iso.toDouble());
      AppLogger.info('RAYON_AR', 'Pose courte refusée : ${r?['raison']}');
      return r?['jamais'] == true ? null : throw const PoseRemise();
    } on PoseRemise {
      rethrow;
    } on TimeoutException {
      AppLogger.info('RAYON_AR', 'Pose courte sans réponse');
      throw const PoseRemise();
    } catch (e) {
      AppLogger.info('RAYON_AR', 'Pose courte impossible : $e');
      return null;
    }
  }

  static Future<void> _rendre() async {
    if (!_surAndroid) return;
    try {
      await _canal.invokeMethod<Object>('automatique').timeout(const Duration(seconds: 2));
    } catch (_) {
      // Rien à rendre, ou plus personne pour répondre.
    }
  }
}
