import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/data/rayon_scan_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/agencement_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/lecteur_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/moteur_reconnaissance_locale_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/photo_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:image/image.dart' as img;

import 'rayon_synthetique.dart';
import 'scene_ar.dart';

/// Un rayon devant lequel on promène un faux téléphone : son viseur, son appareil photo, son lecteur de texte, et une
/// IA qui ne sait que ce que montre l'image qu'on lui envoie (chaque étiquette y a sa couleur).
class RayonVivant {
  final List<List<VinDuFauxRayon>> etageres;
  final int largeur, hauteur;
  final TrackerArRayon tracker = TrackerArRayon();
  DateTime heure = DateTime.utc(2026, 12, 31, 12);

  /// De combien le téléphone a glissé vers la droite, en points de la petite image (120 de large).
  int glisse = 0;

  /// Ce que chaque morceau met à être lu.
  Duration Function(ui.Rect tuile) dureeTexte = (_) => Duration.zero;

  /// Le premier coup d'œil, à moitié de la finesse, perd les lettres de moins de tant de points ; `null` : pas de premier
  /// coup d'œil. [survols] : combien de morceaux ont été lus ainsi.
  double? survolPerdSous;
  int survols = 0;
  bool appareilEnPanne = false;
  bool photoFloue = false;

  /// Certains téléphones recadrent leur viseur : il montre d'autant moins que la photo.
  double recadrage = 1;

  final List<List<String>> textesDemandes = [];
  final List<int> planchesDemandees = [];
  int photos = 0, imagesDuViseur = 0;

  /// Les vins que le téléphone connaît, par le premier mot de l'étiquette.
  Set<String> connus = {};
  Set<String> embarques = {};

  /// Hors ligne, l'application se trompe sur ces vins-là : elle en nomme un autre.
  Map<String, String> meprises = {};

  /// Les étiquettes que l'IA sait nommer d'après le texte ; toutes, si `null`.
  Set<String>? lisiblesParTexte;
  FutureOr<void> Function(String voie)? avantReponse;

  /// Trompe l'IA : le nom qu'elle donne à la place d'un autre.
  Map<String, String> confusions = {};

  /// Les étiquettes dont le texte, ou la réponse de l'IA, fait planter l'application.
  Set<String> imprevus = {}, reponsesImprevues = {};

  /// Les photos dont le texte fait planter le rangement.
  Set<int> photosImprevues = {};

  /// Le prix que l'IA dit avoir lu, à tort ou à raison.
  double? prixDeLIa;

  /// Ce que couvre la photo, et comment les bouteilles y sont rangées, en centimètres.
  final double largeurCm, ecart, hautEtiquette;

  RayonVivant(
    this.etageres, {
    this.largeur = 1536,
    this.hauteur = 2048,
    this.largeurCm = 100,
    this.ecart = 8.2,
    this.hautEtiquette = 13,
  });

  late final FauxRayon base = FauxRayon(etageres,
      largeur: largeur, hauteur: hauteur, largeurCm: largeurCm, ecart: ecart, hautEtiquette: hautEtiquette);

  /// La vue couvre les trois quarts de la largeur de la photo : un point de la petite image, en largeurs de photo.
  double get _decalage => glisse / 120 * 0.75 / recadrage;

  Uint8List get trame => sceneAr(decalageX: -glisse);

  /// Le viseur tourne pendant [ms] millisecondes, immobile.
  void viser([int ms = 700]) {
    for (var t = 0; t < ms; t += 66) {
      heure = heure.add(const Duration(milliseconds: 66));
      tracker.traiterTrameOptique(trame, heure);
    }
  }

  /// Le viseur continue de tourner pendant que [lecteur] lit, jusqu'à ce qu'il ait fini ou que [ms] soient passées.
  ///
  /// Sans [ms], un ordinateur lent a le temps de finir : le téléphone vit seize fois plus vite que lui, et une image à
  /// encoder prend, elle, un vrai temps.
  Future<void> laisserLire(LecteurRayonAr lecteur, {int? ms}) async {
    final reel = Stopwatch()..start();
    for (var t = 0; lecteur.lit && (t < (ms ?? 20000) || ms == null && reel.elapsedMilliseconds < 8000); t += 66) {
      viser(66);
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
  }

  /// Les bulles affichées, et le vin qui est vraiment sous chacune.
  List<({String affiche, String? vrai})> get bulles => [
        for (final a in tracker.ancres)
          if (a.estVisible)
            (affiche: a.bouteille.vin.producer.toUpperCase(), vrai: veriteA(a.centreEtiquette)),
      ];

  /// Glisse le long du rayon, puis se pose.
  void glisser(int points) {
    final pas = points.sign * 3;
    while (glisse != points && (points - glisse) * pas > 0) {
      glisse += (points - glisse).abs() < 3 ? points - glisse : pas;
      heure = heure.add(const Duration(milliseconds: 66));
      tracker.traiterTrameOptique(trame, heure);
    }
    viser();
  }

  static VinDuFauxRayon vin(List<String> etiquette, {String? prix, int facings = 1, List<String> rail = const []}) =>
      (etiquette: etiquette, rail: [...rail, if (prix != null) prix], facings: facings);

  BouteilleEnRayon _bouteille(List<String> e, {double? prix}) => BouteilleEnRayon(
        vin: MenuWine(
          id: 'v${_n++}',
          name: _titre(e.skip(1).where((l) => !RegExp(r'^\d+$').hasMatch(l)).join(' ')),
          producer: _titre(e.first),
          wineType: '',
          bottlePrice: prix,
        ),
      );
  static int _n = 0;
  static String _titre(String t) =>
      t.split(' ').map((m) => m.isEmpty ? m : m[0] + m.substring(1).toLowerCase()).join(' ');

  List<List<String>> get _vins => [for (final e in etageres) for (final v in e) v.etiquette];
  List<String> _vinDe(String premiereLigne) => _vins.firstWhere((v) => v.first == premiereLigne);

  /// Le vin qui est vraiment à cet endroit de l'écran, ou `null`.
  String? veriteA(ui.Offset p) {
    final photo = PhotoRayonAr(id: 0, largeur: largeur, hauteur: hauteur, recadrageVue: recadrage);
    return vraiSurLaPhoto(photo.versPhoto(p));
  }

  /// Le vin qui est vraiment à cet endroit d'une photo prise d'ici, ou `null`.
  String? vraiSurLaPhoto(ui.Offset p) {
    final q = p + ui.Offset(_decalage, 0);
    for (final v in base.verite) {
      if ((v.x - q.dx).abs() < 0.03 && (v.y - q.dy).abs() < 0.05) return v.nom;
    }
    return null;
  }

  MoyensDeLecture get moyens => MoyensDeLecture(
        photographier: () async {
          if (appareilEnPanne) return null;
          photos++;
          return _fichier();
        },
        imageDuViseur: () async {
          imagesDuViseur++;
          return (chemin: await _fichier(), vueLe: heure);
        },
        lireTuile: _lireTuile,
        survoler: survolPerdSous == null
            ? null
            : (chemin, t) async {
                survols++;
                return [
                  for (final l in await _lireTuile(chemin, t))
                    if (l.hauteur * hauteur >= survolPerdSous!) l,
                ];
              },
        ranger: (lignes, photo, sens) async => photosImprevues.contains(photo.id)
            ? throw StateError('texte imprévu')
            : AgencementRayon.lire(lignes, photo, sens: sens),
        reconnaitre: (c) =>
            imprevus.any(c.texte.startsWith) ? throw StateError('étiquette imprévue') : _connu(c, connus),
        reconnaitreSansReseau: (c) {
          final n = meprises.keys.where((n) => c.texte.startsWith(n)).firstOrNull;
          return n == null ? _connu(c, embarques) : _bouteille(_vinDe(meprises[n]!));
        },
        corriger: (b, _) => b,
        enrichir: (b) =>
            reponsesImprevues.contains(b.vin.producer.toUpperCase()) ? throw StateError('réponse imprévue') : b,
        lireTextes: _lireTextes,
        lireImage: _lireImage,
        taille: (_) async => ui.Size(largeur.toDouble(), hauteur.toDouble()),
        ouvrir: _ouvrir,
      );

  static int _fichiers = 0;
  Future<String> _fichier() async {
    final f = File('${Directory.systemTemp.path}/rayon_vivant_${pid}_${_fichiers++}.jpg');
    await f.writeAsBytes([_prises.length]);
    _prises.add(_decalage);
    return f.path;
  }

  final List<double> _prises = [];
  Future<double> _decalageDe(String chemin) async => _prises[(await File(chemin).readAsBytes()).first];

  BouteilleEnRayon? _connu(ColonneOcrBouteille c, Set<String> noms) {
    final n = noms.where((n) => c.texte.startsWith(n)).firstOrNull;
    return n == null ? null : _bouteille(_vinDe(n));
  }

  /// Le texte de ce morceau : une ligne que le bord coupe y perd ses lettres.
  Future<List<LigneOcrAr>> _lireTuile(String chemin, ui.Rect t) async {
    final dx = await _decalageDe(chemin);
    await Future<void>.delayed(dureeTexte(t));
    return [
      for (final l in base.lignes)
        if (l.centreY > t.top && l.centreY < t.bottom)
          if (_coupe(l, dx, t) case final c?) c,
    ];
  }

  static LigneOcrAr? _coupe(LigneOcrAr l, double dx, ui.Rect t) {
    final a = l.xmin - dx, b = l.xmax - dx;
    final g = math.max(a, t.left), d = math.min(b, t.right);
    if (d - g < 0.004) return null;
    final n = l.texte.length;
    final texte = l.texte.substring(((g - a) / (b - a) * n).round(), ((d - a) / (b - a) * n).round()).trim();
    return texte.isEmpty ? null : LigneOcrAr(texte: texte, ymin: l.ymin, ymax: l.ymax, xmin: g, xmax: d);
  }

  Future<LectureParTexte> _lireTextes(List<({int index, ColonneOcrBouteille colonne})> cols) async {
    textesDemandes.add([for (final c in cols) c.colonne.texte]);
    await avantReponse?.call('texte');
    final par = <int, BouteilleEnRayon>{};
    for (final c in cols) {
      final v = _vins.where((v) => c.colonne.texte.startsWith(v.first)).firstOrNull;
      if (v != null && (lisiblesParTexte?.contains(v.first) ?? true)) par[c.index] = _bouteille(v, prix: prixDeLIa);
    }
    return (
      parIndice: par,
      indicesNonResolus: [for (final c in cols) if (!par.containsKey(c.index)) c.index],
      devise: 'GBP',
      dureeMs: 900,
      modele: 'faux',
      nbDbHits: 0,
    );
  }

  /// Une couleur par vin : des bouteilles identiques côte à côte ont la même.
  late final List<int> _teintes = [
    for (final (i, v) in base.verite.indexed)
      Iterable<int>.generate(i + 1, (n) => i - n)
          .takeWhile((n) => base.verite[n].nom == v.nom && (base.verite[n].y - v.y).abs() < 0.02)
          .last,
  ];

  /// Les rangées, dans l'ordre : 36 couleurs suffisent à un rayon, pas à ses bouteilles.
  late final List<int> _rangees = _teintes.toSet().toList();

  /// Toutes très bleues : le gris d'un bord flou n'en est jamais une.
  ui.Color _couleur(int i) {
    final k = _rangees.indexOf(i);
    return ui.Color.fromARGB(255, 20 + (k % 6) * 40, 20 + (k ~/ 6 % 6) * 40, 255);
  }

  /// L'IA ne voit que l'image : elle nomme chaque tache de couleur, avec le cadre où elle la voit.
  Stream<EvenementZoneAr> _lireImage(Uint8List jpeg) async* {
    final im = img.decodeJpg(jpeg)!;
    await avantReponse?.call('image');
    // Une tache par bouteille ; d'une rangée identique, l'IA n'en montre qu'une.
    final taches = <int, List<List<int>>>{};
    for (var y = 0; y < im.height; y += 3) {
      for (var x = 0; x < im.width; x += 3) {
        final p = im.getPixel(x, y);
        if (p.b < 236 || p.r + p.g > 440) continue;
        final k = ((p.r - 20) / 40).round() + 6 * ((p.g - 20) / 40).round();
        if (k < 0 || k >= _rangees.length) continue;
        final i = _rangees[k];
        final c = _couleur(i);
        if ((c.r * 255 - p.r).abs() > 12 || (c.g * 255 - p.g).abs() > 12) continue;
        final de = taches.putIfAbsent(i, () => []);
        var b = de.where((b) => x >= b[0] - 8 && x <= b[2] + 8 && y <= b[3] + 8).firstOrNull;
        if (b == null) de.add(b = [x, y, x, y, 0]);
        b[0] = math.min(b[0], x);
        b[1] = math.min(b[1], y);
        b[2] = math.max(b[2], x);
        b[3] = math.max(b[3], y);
        b[4]++;
      }
    }
    final cadres = {
      for (final MapEntry(key: i, value: de) in taches.entries)
        if (de.reduce((a, b) => b[4] > a[4] ? b : a) case final b when b[4] >= 40) i: b,
    };
    planchesDemandees.add(cadres.length);
    for (final MapEntry(key: i, value: b) in cadres.entries) {
      final nom = base.verite[i].nom;
      yield EvenementZoneAr(
        bouteille: _bouteille(_vinDe(confusions[nom] ?? nom)).copyWith(
          boite: BoiteBouteille(
            xmin: b[0] / im.width,
            ymin: b[1] / im.height,
            xmax: b[2] / im.width,
            ymax: b[3] / im.height,
          ),
        ),
        dureeMs: 1200,
      );
    }
    yield const EvenementZoneAr(dureeMs: 1500, termine: true);
  }

  /// La photo : petite, c'est la scène du viseur (pour la placer) ; grande, les étiquettes en couleur.
  Future<ui.Image> _ouvrir(PhotoRayonAr photo, {int? largeurCible}) async {
    final dx = await _decalageDe(photo.chemin!);
    final w = largeurCible ?? photo.largeur;
    final h = (w * photo.hauteur / photo.largeur).round();
    if (w <= 600) {
      final g = photoFloue ? sceneAr(graine: 99) : sceneAr(decalageX: -(dx / 0.75 * recadrage * 120).round());
      final vraie = photo.recadree(recadrage);
      final px = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final v = vraie.versVue(ui.Offset((x + 0.5) / w, (y + 0.5) / h));
          final gx = (v.dx * 120).floor().clamp(0, 119), gy = (v.dy * 160).floor().clamp(0, 159);
          final i = (y * w + x) * 4;
          px[i] = px[i + 1] = px[i + 2] = g[gy * 120 + gx];
          px[i + 3] = 255;
        }
      }
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, c.complete);
      return c.future;
    }
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec)..drawColor(const ui.Color(0xFF303030), ui.BlendMode.src);
    for (final (i, v) in base.verite.indexed) {
      canvas.drawRect(
        ui.Rect.fromCenter(
          center: ui.Offset((v.x - dx) * w, v.y * h),
          width: 6.4 / base.largeurCm * w,
          height: 8.5 / base.largeurCm * w,
        ),
        ui.Paint()..color = _couleur(_teintes[i]),
      );
    }
    return rec.endRecording().toImage(w, h);
  }
}
