// ignore_for_file: avoid_print
@Tags(['bench'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/domain/carte_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/recalage_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:flutter_test/flutter_test.dart';

/// Les bulles sont-elles sur la bonne bouteille ?
///
/// Le rejeu historique (`banc_ar_replay_test.dart`) compare le suivi à lui-même. Ici, la position vraie de
/// chaque étiquette à chaque image vient d'un recalage hors ligne lent et précis de toute la session
/// (`~/Documents/Chatmelier/ar_sessions/_verite/*.json`, hors du dépôt). On suppose des lectures parfaites
/// (le bon nom, au bon endroit, avec le délai réel de l'IA) et on ne juge que la tenue des bulles.
///
///   flutter test --run-skipped --tags bench test/_bench/banc_ar_verite_test.dart
void main() {
  test('tenue des bulles face à la vérité terrain', () {
    final home = Platform.environment['HOME'] ?? '';
    final racine = Platform.environment['CHATMELIER_AR_SESSIONS_DIR'] ?? '$home/Documents/Chatmelier/ar_sessions';
    final dossier = Directory('$racine/_verite');
    if (!dossier.existsSync()) return markTestSkipped('Pas de vérité terrain dans ${dossier.path}.');
    final fichiers = dossier.listSync().whereType<File>().where((f) => f.path.endsWith('.json') && !f.path.endsWith('.oeil.json')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in fichiers) {
      final v = _Verite.lire(f);
      final session = _Session.lire(File('$racine/${v.session}.zip'));
      for (final moteur in [_MoteurAppli(), _MoteurCarte()]) {
        final r = _jouer(moteur, session, v);
        print('[${v.session.split('_').last}] ${moteur.nom.padRight(6)} $r${moteur is _MoteurCarte ? ' · $moteur' : ''}');
      }
    }
  });
}

/// Ce que tout moteur de suivi doit savoir faire pour passer au banc.
abstract class _Moteur {
  String get nom;
  void gyro(double wx, double wy, double wz, DateTime t);
  void accel(double ax, double ay, double az) {}
  void trame(Uint8List grille, DateTime t);
  int photo();
  void lu(int photo, String id, BoiteBouteille boite);
  void fin(int photo, int nb, DateTime t);

  /// Les bulles affichées après la dernière trame : identifiant → centre de l'étiquette (0..1).
  Map<String, Offset> bulles();
}

class _MoteurAppli extends _Moteur {
  final _t = TrackerArRayon();
  final _parties = <String, int>{};
  EtatSuiviAr? _etat;

  _MoteurAppli() {
    _t.onEvictionAncre = (nom, raison, _) => _parties[raison] = (_parties[raison] ?? 0) + 1;
  }

  @override
  String toString() => 'vins ${_t.ancres.length} · parties $_parties';

  @override
  String get nom => 'appli';
  @override
  void gyro(double wx, double wy, double wz, DateTime t) =>
      _t.integrerGyroscope(omegaX: wx, omegaY: wy, omegaZ: wz, maintenant: t);
  @override
  void trame(Uint8List grille, DateTime t) => _etat = _t.traiterTrameOptique(grille, t);
  @override
  int photo() => _t.demarrerCaptureZone();
  @override
  void lu(int photo, String id, BoiteBouteille boite) =>
      _t.integrerVinEnFlux(photo, BouteilleEnRayon(vin: _vin(id), boite: boite));
  @override
  void fin(int photo, int nb, DateTime t) => _t.finaliserCaptureFlux(photo, nbVinsRecus: nb, maintenant: t);
  @override
  Map<String, Offset> bulles() => {
        if (_etat?.suiviValide ?? false)
          for (final a in _t.ancres)
            if (a.estVisible) a.bouteille.vin.id: a.centreEtiquette,
      };
}

/// Le cœur du nouveau suivi, seul : la carte et des étiquettes posées dessus.
class _MoteurCarte extends _Moteur {
  final carte = CarteRayon();
  final _photos = <int, ({Homographie vue, int ile, int? cle})>{};
  final _points = <String, Repere>{};
  var _n = 0;
  Uint8List? _derniere;
  int _ms(DateTime t) => t.difference(DateTime.utc(2026)).inMilliseconds;

  @override
  String get nom => 'carte';
  @override
  void gyro(double wx, double wy, double wz, DateTime t) => carte.gyro(_ms(t), wx, wy, wz);
  int _t = 0;
  @override
  void trame(Uint8List grille, DateTime t) {
    _derniere = grille;
    carte.trame(grille, 120, 160, _t = _ms(t), nettete: TrackerArRayon.calculerNettete(grille));
  }

  @override
  int photo() {
    final s = carte.situer(_derniere!, 120, 160, depuisMs: _t - 100, jusquaMs: _t);
    _photos[++_n] = s == null ? (vue: carte.pose, ile: carte.ile, cle: null) : (vue: s.vue, ile: s.ile, cle: s.cle);
    return _n;
  }

  @override
  void lu(int photo, String id, BoiteBouteille b) {
    if (_points.containsKey(id)) return;
    final p = _photos[photo]!;
    final r = carte.poser(b.xmin + b.xmax - 1, ((b.ymin + (b.ymax - b.ymin) * .56) * 2 - 1) * 16 / 9, p.vue,
        ile: p.ile, cle: p.cle, demiL: b.xmax - b.xmin, demiH: (b.ymax - b.ymin) * .25 * 16 / 9 * 2);
    if (r != null) _points[id] = r;
  }

  @override
  void fin(int photo, int nb, DateTime t) {}
  @override
  Map<String, Offset> bulles() => {
        if (carte.suivi)
          for (final e in _points.entries)
            if (e.value.place && e.value.cx.abs() < 1 && e.value.cy.abs() < 16 / 9)
              e.key: Offset((e.value.cx + 1) / 2, (e.value.cy / (16 / 9) + 1) / 2),
      };

  @override
  String toString() =>
      'clés ${carte.imagesCles.length} · île ${carte.ile} · retard ${carte.retardImageMs.round()} ms · focale ${carte.focale.toStringAsFixed(2)}';
}

/// Un vin au nom unique : « Étiquette 12 » et « Étiquette 13 » seraient le même vin pour les règles de fusion.
MenuWine _vin(String id) {
  const syllabes = ['ba', 'ke', 'di', 'fo', 'gu', 'la', 'me', 'ni', 'po', 'ru'];
  final mot = [for (final c in id.codeUnits) syllabes[c % 10]].join();
  return MenuWine(id: id, name: 'Cuvée $mot$mot', producer: 'Domaine $mot$mot', wineType: 'red');
}

class _Verite {
  final String session;
  final int t0, t1;
  final Map<int, Map<int, ({Offset c, double dw, double dh})>> parInstant;

  _Verite(this.session, this.t0, this.t1, this.parInstant);

  factory _Verite.lire(File f) {
    final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    final m = <int, Map<int, ({Offset c, double dw, double dh})>>{};
    for (final tr in (j['trames'] as List).cast<Map<String, dynamic>>()) {
      if (tr['ok'] != true) continue;
      m[tr['t'] as int] = {
        for (final p in (tr['p'] as List).cast<List<dynamic>>())
          p[0] as int: (
            c: Offset((p[1] as num).toDouble(), (p[2] as num).toDouble()),
            dw: (p[3] as num).toDouble(),
            dh: (p[4] as num).toDouble(),
          ),
      };
    }
    return _Verite(j['session'] as String, j['t0'] as int, (j['t1'] as num).toInt(), m);
  }
}

class _Session {
  final List<({int t, Uint8List g})> grilles;
  final List<({int t, double x, double y, double z})> gyro, accel;

  _Session(this.grilles, this.gyro, this.accel);

  factory _Session.lire(File zip) {
    final a = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    Uint8List? octets(String n) {
      final f = a.files.where((x) => x.name == n).firstOrNull;
      return f == null ? null : Uint8List.fromList(f.content as List<int>);
    }

    final tele = jsonDecode(utf8.decode(octets('telemetry.json')!)) as Map<String, dynamic>;
    final gm = tele['grids_meta'] as Map<String, dynamic>;
    final ts = (gm['t_ms'] as List).cast<num>();
    final taille = (gm['w'] as int) * (gm['h'] as int);
    final g = octets('grids.bin')!;
    List<({int t, double x, double y, double z})> capteur(String n) {
      final b = octets(n);
      if (b == null) return const [];
      final d = ByteData.sublistView(b);
      return [
        for (var i = 0; i + 16 <= b.length; i += 16)
          (
            t: d.getInt32(i, Endian.little),
            x: d.getFloat32(i + 4, Endian.little),
            y: d.getFloat32(i + 8, Endian.little),
            z: d.getFloat32(i + 12, Endian.little),
          ),
      ];
    }

    return _Session(
      [for (var i = 0; i < math.min(ts.length, g.length ~/ taille); i++) (t: ts[i].toInt(), g: Uint8List.sublistView(g, i * taille, (i + 1) * taille))],
      capteur('gyro.bin'),
      capteur('accel.bin'),
    );
  }
}

class _Resultat {
  int attendues = 0, affichees = 0, justes = 0, fantomes = 0;
  final erreurs = <double>[];
  final durees = <int>[];
  int photos = 0;

  double _q(double q) {
    if (erreurs.isEmpty) return 0;
    final s = [...erreurs]..sort();
    return s[((s.length - 1) * q).round()];
  }

  @override
  String toString() {
    final d = [...durees]..sort();
    return 'bulle juste ${_pct(justes, attendues)} · affichée ${_pct(affichees, attendues)} · '
        'juste quand affichée ${_pct(justes, affichees)} · erreur méd ${(_q(.5) * 100).toStringAsFixed(1)} % '
        'p90 ${(_q(.9) * 100).toStringAsFixed(1)} % · fantômes $fantomes · photos $photos · '
        'calcul méd ${d.isEmpty ? 0 : d[d.length ~/ 2]} µs p95 ${d.isEmpty ? 0 : d[(d.length * .95).floor()]} µs';
  }

  static String _pct(int a, int b) => b == 0 ? '—' : '${(100 * a / b).toStringAsFixed(1)} %';
}

_Resultat _jouer(_Moteur m, _Session s, _Verite v) {
  final r = _Resultat();
  final origine = DateTime.utc(2026);
  DateTime a(int t) => origine.add(Duration(milliseconds: t));

  // Les photos partent quand l'image est posée (moins de 12 % de largeur par seconde), à 3,5 s d'écart au moins.
  final instants = <int>[];
  for (var i = 1; i < s.grilles.length; i++) {
    final t = s.grilles[i].t, avant = v.parInstant[s.grilles[i - 1].t], ici = v.parInstant[t];
    if (avant == null || ici == null || t < v.t0 + 800) continue;
    if (instants.isNotEmpty && t - instants.last < 3500) continue;
    final ds = [
      for (final e in ici.entries)
        if (avant[e.key] case final p?) (e.value.c - p.c).distance,
    ]..sort();
    if (ds.length < 6) continue;
    if (ds[ds.length ~/ 2] / math.max(1, t - s.grilles[i - 1].t) * 1000 < 0.12) instants.add(t);
  }
  r.photos = instants.length;

  final attente = <({int t, int photo, int id, BoiteBouteille boite, bool derniere, int nb})>[];
  final lues = <int>{};
  var ig = 0, ia = 0;
  final chrono = Stopwatch();
  for (final g in s.grilles) {
    while (ig < s.gyro.length && s.gyro[ig].t <= g.t) {
      final w = s.gyro[ig++];
      m.gyro(w.x, w.y, w.z, a(w.t));
    }
    while (ia < s.accel.length && s.accel[ia].t <= g.t) {
      final w = s.accel[ia++];
      m.accel(w.x, w.y, w.z);
    }
    chrono
      ..reset()
      ..start();
    m.trame(g.g, a(g.t));
    r.durees.add(chrono.elapsedMicroseconds);

    final vrai = v.parInstant[g.t];
    if (instants.contains(g.t) && vrai != null) {
      final photo = m.photo();
      final cibles = vrai.entries
          .where((e) => e.value.c.dx > .06 && e.value.c.dx < .94 && e.value.c.dy > .08 && e.value.c.dy < .92)
          .toList()
        ..sort((x, y) => (x.value.c - const Offset(.5, .5)).distance.compareTo((y.value.c - const Offset(.5, .5)).distance));
      // Deux repères de la vérité sur la même bouteille : l'app n'en fait qu'une bulle, à raison. On n'en lit qu'un.
      final choisies = cibles.take(12).toList();
      for (var i = 0; i < choisies.length; i++) {
        final p = choisies[i].value;
        choisies.removeWhere((x) =>
            x.key != choisies[i].key &&
            (x.value.c.dx - p.c.dx).abs() < math.min(x.value.dw, p.dw) &&
            (x.value.c.dy - p.c.dy).abs() < 0.08);
      }
      for (var k = 0; k < choisies.length; k++) {
        final e = choisies[k].value;
        final hb = e.dh * 2 * 2.6;
        attente.add((
          t: g.t + 1800 + 120 * k,
          photo: photo,
          id: choisies[k].key,
          boite: BoiteBouteille(
            xmin: e.c.dx - e.dw * 1.1,
            xmax: e.c.dx + e.dw * 1.1,
            ymin: e.c.dy - hb * .56,
            ymax: e.c.dy + hb * .44,
          ),
          derniere: k == choisies.length - 1,
          nb: choisies.length,
        ));
      }
    }
    for (final x in [...attente]) {
      if (x.t > g.t) continue;
      attente.remove(x);
      m.lu(x.photo, '${x.id}', x.boite);
      lues.add(x.id);
      if (x.derniere) m.fin(x.photo, x.nb, a(g.t));
    }

    if (vrai == null) continue;
    final bulles = m.bulles();
    for (final id in lues) {
      final p = vrai[id];
      final b = bulles['$id'];
      final dedans = p != null && p.c.dx > .04 && p.c.dx < .96 && p.c.dy > .06 && p.c.dy < .94;
      if (dedans) {
        r.attendues++;
        if (b == null) continue;
        r.affichees++;
        final dx = b.dx - p.c.dx, dy = b.dy - p.c.dy;
        r.erreurs.add(math.sqrt(dx * dx + dy * dy * (16 / 9) * (16 / 9)));
        if (dx.abs() <= p.dw * 1.1 && dy.abs() <= p.dh * 1.3) r.justes++;
      } else if (p == null && b != null && b.dx > .1 && b.dx < .9 && b.dy > .1 && b.dy < .9) {
        r.fantomes++;
      }
    }
  }
  return r;
}
