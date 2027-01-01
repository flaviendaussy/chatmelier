import 'dart:math' as math;
import 'dart:typed_data';

/// Une homographie du plan : comment le rayon passe d'une vue à une autre.
///
/// Coordonnées « normalisées » : `x` va de -1 (bord gauche) à 1 (bord droit), `y` dans la même unité
/// (de `-ratio` à `ratio`, avec `ratio = hauteur / largeur`). Une rotation du téléphone y reste une rotation.
class Homographie {
  final Float64List m;

  const Homographie(this.m);

  factory Homographie.identite() => Homographie(Float64List.fromList(const [1, 0, 0, 0, 1, 0, 0, 0, 1]));

  factory Homographie.translation(double dx, double dy) =>
      Homographie(Float64List.fromList([1, 0, dx, 0, 1, dy, 0, 0, 1]));

  /// Zoom d'un facteur [k] autour du centre de l'image.
  factory Homographie.echelle(double k) => Homographie(Float64List.fromList([k, 0, 0, 0, k, 0, 0, 0, 1]));

  /// Petite rotation du téléphone (radians, repère de l'écran), pour une focale [f] en demi-largeurs.
  factory Homographie.rotation(double rx, double ry, double rz, double f) =>
      Homographie(Float64List.fromList([1, -rz, f * ry, rz, 1, f * rx, -ry / f, -rx / f, 1]));

  /// `this` après [b] : `(a * b).x(p) == a.x(b.x(p))`.
  Homographie operator *(Homographie b) {
    final a = m, c = b.m;
    final r = Float64List(9);
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        r[i * 3 + j] = a[i * 3] * c[j] + a[i * 3 + 1] * c[3 + j] + a[i * 3 + 2] * c[6 + j];
      }
    }
    return Homographie(r)._norme();
  }

  Homographie inverse() {
    final a = m;
    final r = Float64List(9);
    r[0] = a[4] * a[8] - a[5] * a[7];
    r[1] = a[2] * a[7] - a[1] * a[8];
    r[2] = a[1] * a[5] - a[2] * a[4];
    r[3] = a[5] * a[6] - a[3] * a[8];
    r[4] = a[0] * a[8] - a[2] * a[6];
    r[5] = a[2] * a[3] - a[0] * a[5];
    r[6] = a[3] * a[7] - a[4] * a[6];
    r[7] = a[1] * a[6] - a[0] * a[7];
    r[8] = a[0] * a[4] - a[1] * a[3];
    return Homographie(r)._norme();
  }

  Homographie _norme() {
    final d = m[8];
    if (d.abs() > 1e-12 && d != 1.0) {
      for (var i = 0; i < 9; i++) {
        m[i] /= d;
      }
    }
    return this;
  }

  double profondeur(double x, double y) => m[6] * x + m[7] * y + m[8];

  double px(double x, double y) => (m[0] * x + m[1] * y + m[2]) / profondeur(x, y);

  double py(double x, double y) => (m[3] * x + m[4] * y + m[5]) / profondeur(x, y);

  /// Agrandissement local au point `(x, y)` : 1 = même taille, 2 = deux fois plus près.
  double echelleEn(double x, double y) {
    final d = profondeur(x, y);
    final u = px(x, y), v = py(x, y);
    final a = (m[0] - u * m[6]) / d, b = (m[1] - u * m[7]) / d;
    final c = (m[3] - v * m[6]) / d, e = (m[4] - v * m[7]) / d;
    return math.sqrt((a * e - b * c).abs());
  }

  bool get estFinie => m.every((v) => v.isFinite);

  /// Plus grand écart entre deux homographies sur un cadre de l'image, en demi-largeurs.
  double ecart(Homographie autre, double ratio) {
    var pire = 0.0;
    for (final (x, y) in [(-0.7, -0.7), (0.7, -0.7), (-0.7, 0.7), (0.7, 0.7), (0.0, 0.0)]) {
      final dx = px(x, y * ratio) - autre.px(x, y * ratio);
      final dy = py(x, y * ratio) - autre.py(x, y * ratio);
      final d = math.sqrt(dx * dx + dy * dy);
      if (!(d <= pire)) pire = d;
    }
    return pire;
  }
}

/// Une image réduite sur trois niveaux, au contraste ramené localement à la même échelle : l'exposition
/// automatique, les néons et les reflets lents n'y changent presque rien.
class PyramideAr {
  static const int niveaux = 3;

  final double ratio;
  final List<int> w, h;
  final List<Float32List> px;

  PyramideAr._(this.ratio, this.w, this.h, this.px);

  factory PyramideAr.depuis(Uint8List luma, int largeur, int hauteur, {double ratio = 16 / 9}) {
    final ws = <int>[largeur], hs = <int>[hauteur];
    var brut = _lisser(luma, largeur, hauteur);
    final out = <Float32List>[];
    for (var n = 0; n < niveaux; n++) {
      final w = ws[n], h = hs[n];
      out.add(_normaliser(brut, w, h, math.max(4, w ~/ 14)));
      if (n + 1 < niveaux) {
        brut = _moitie(brut, w, h);
        ws.add(w ~/ 2);
        hs.add(h ~/ 2);
      }
    }
    return PyramideAr._(ratio, ws, hs, out);
  }

  static Float32List _lisser(Uint8List s, int w, int h) {
    final t = Float32List(w * h), r = Float32List(w * h);
    for (var y = 0; y < h; y++) {
      final o = y * w;
      t[o] = s[o].toDouble();
      t[o + w - 1] = s[o + w - 1].toDouble();
      for (var x = 1; x < w - 1; x++) {
        t[o + x] = (s[o + x - 1] + 2 * s[o + x] + s[o + x + 1]) * 0.25;
      }
    }
    for (var x = 0; x < w; x++) {
      r[x] = t[x];
      r[(h - 1) * w + x] = t[(h - 1) * w + x];
    }
    for (var y = 1; y < h - 1; y++) {
      final o = y * w;
      for (var x = 0; x < w; x++) {
        r[o + x] = (t[o - w + x] + 2 * t[o + x] + t[o + w + x]) * 0.25;
      }
    }
    return r;
  }

  static Float32List _moitie(Float32List s, int w, int h) {
    final w2 = w ~/ 2, h2 = h ~/ 2;
    final r = Float32List(w2 * h2);
    for (var y = 0; y < h2; y++) {
      final o = 2 * y * w;
      for (var x = 0; x < w2; x++) {
        final i = o + 2 * x;
        r[y * w2 + x] = (s[i] + s[i + 1] + s[i + w] + s[i + w + 1]) * 0.25;
      }
    }
    return r;
  }

  /// `(valeur - moyenne locale) / écart type local`, sur une fenêtre carrée de rayon [r].
  static Float32List _normaliser(Float32List s, int w, int h, int r) {
    final n = w * h;
    final m1 = Float32List(n), m2 = Float32List(n);
    for (var y = 0; y < h; y++) {
      final o = y * w;
      var a = 0.0, b = 0.0;
      var nb = 0;
      for (var x = 0; x < math.min(r, w); x++) {
        final v = s[o + x];
        a += v;
        b += v * v;
        nb++;
      }
      for (var x = 0; x < w; x++) {
        if (x + r < w) {
          final v = s[o + x + r];
          a += v;
          b += v * v;
          nb++;
        }
        if (x - r - 1 >= 0) {
          final v = s[o + x - r - 1];
          a -= v;
          b -= v * v;
          nb--;
        }
        m1[o + x] = a / nb;
        m2[o + x] = b / nb;
      }
    }
    final out = Float32List(n);
    final ca = Float64List(w), cb = Float64List(w);
    var nb = 0;
    for (var y = 0; y < math.min(r, h); y++) {
      final o = y * w;
      for (var x = 0; x < w; x++) {
        ca[x] += m1[o + x];
        cb[x] += m2[o + x];
      }
      nb++;
    }
    for (var y = 0; y < h; y++) {
      final ajout = y + r < h, retrait = y - r - 1 >= 0;
      final oa = (y + r) * w, or = (y - r - 1) * w;
      if (ajout) nb++;
      if (retrait) nb--;
      final inv = 1.0 / nb;
      final o = y * w;
      for (var x = 0; x < w; x++) {
        if (ajout) {
          ca[x] += m1[oa + x];
          cb[x] += m2[oa + x];
        }
        if (retrait) {
          ca[x] -= m1[or + x];
          cb[x] -= m2[or + x];
        }
        final m = ca[x] * inv;
        final v = cb[x] * inv - m * m;
        out[o + x] = (s[o + x] - m) / math.sqrt((v > 0 ? v : 0) + 20.0);
      }
    }
    return out;
  }
}

/// Une image de référence préparée pour y caler les suivantes : à chaque niveau, les points les plus
/// contrastés, bien répartis, avec ce que chaque mouvement élémentaire y changerait.
class ReferenceAr {
  final PyramideAr pyramide;
  final List<int> n;
  final List<Float32List> x, y, v, j;

  ReferenceAr._(this.pyramide, this.n, this.x, this.y, this.v, this.j);

  factory ReferenceAr.depuis(PyramideAr p) {
    final n = <int>[], xs = <Float32List>[], ys = <Float32List>[], vs = <Float32List>[], js = <Float32List>[];
    for (var niv = 0; niv < PyramideAr.niveaux; niv++) {
      final w = p.w[niv], h = p.h[niv], s = p.px[niv];
      final kx = w / 2, ky = h / (2 * p.ratio);
      // Un point par petite case : le plus contrasté. Le niveau le plus grossier garde tout.
      final pas = niv == 0 ? 4 : (niv == 1 ? 2 : 1);
      final choisis = <int>[];
      final forces = <double>[];
      for (var cy = 2; cy < h - 2; cy += pas) {
        for (var cx = 2; cx < w - 2; cx += pas) {
          var best = -1;
          var bf = 0.0;
          for (var yy = cy; yy < math.min(cy + pas, h - 2); yy++) {
            for (var xx = cx; xx < math.min(cx + pas, w - 2); xx++) {
              final i = yy * w + xx;
              final gx = (s[i + 1] - s[i - 1]) * kx, gy = (s[i + w] - s[i - w]) * ky;
              final f = gx * gx + gy * gy;
              if (f > bf) {
                bf = f;
                best = i;
              }
            }
          }
          if (best >= 0) {
            choisis.add(best);
            forces.add(bf);
          }
        }
      }
      final tri = [...forces]..sort();
      final seuil = tri.isEmpty ? 0.0 : tri[(tri.length * (niv == 2 ? 0.30 : 0.25)).floor()];
      final garde = [
        for (var k = 0; k < choisis.length; k++)
          if (forces[k] >= seuil) choisis[k],
      ];
      final nb = garde.length;
      final x = Float32List(nb), y = Float32List(nb), v = Float32List(nb), j = Float32List(nb * 8);
      for (var k = 0; k < nb; k++) {
        final i = garde[k];
        final px = (i % w + 0.5) / w * 2 - 1;
        final py = ((i ~/ w + 0.5) / h * 2 - 1) * p.ratio;
        final gx = (s[i + 1] - s[i - 1]) * 0.5 * kx, gy = (s[i + w] - s[i - w]) * 0.5 * ky;
        x[k] = px;
        y[k] = py;
        v[k] = s[i];
        final o = k * 8;
        j[o] = 2 * px * gx + py * gy;
        j[o + 1] = py * gx;
        j[o + 2] = gx;
        j[o + 3] = px * gy;
        j[o + 4] = px * gx + 2 * py * gy;
        j[o + 5] = gy;
        j[o + 6] = -px * (px * gx + py * gy);
        j[o + 7] = -py * (px * gx + py * gy);
      }
      n.add(nb);
      xs.add(x);
      ys.add(y);
      vs.add(v);
      js.add(j);
    }
    return ReferenceAr._(p, n, xs, ys, vs, js);
  }

  double get ratio => pyramide.ratio;
}

/// Le résultat d'un calage : l'homographie, la ressemblance (0 à 1) et la part de la référence retrouvée.
typedef CalageAr = ({Homographie h, double score, double recouvrement});

/// Cale une image sur une référence en minimisant directement l'écart de luminosité (méthode inverse
/// compositionnelle, du grossier au fin, moindres carrés robustes). Aucune correspondance de points à
/// apparier : c'est ce qui la rend précise au dixième de pixel et peu sensible au flou.
class CaleurAr {
  static const int _max = 2400;
  final Float32List _r = Float32List(_max);
  final Int32List _idx = Int32List(_max);
  final Float64List _a = Float64List(64), _b = Float64List(8), _p = Float64List(8);
  final Int32List _histo = Int32List(256);

  /// Cherche d'abord, au niveau grossier, le décalage le plus vraisemblable autour de [depart].
  ///
  /// Les bouteilles identiques se ressemblent toutes : à ressemblance égale, le décalage le plus proche de la
  /// prévision gagne. [portee] est en demi-largeurs.
  Homographie chercherDecalage(ReferenceAr ref, PyramideAr cur, Homographie depart, double portee) =>
      esquisser(ref, cur, depart, portee).h;

  /// La même recherche, avec la ressemblance obtenue : bon marché, elle dit quelles références valent un calage.
  ({Homographie h, double ressemblance}) esquisser(ReferenceAr ref, PyramideAr cur, Homographie depart, double portee) {
    const niv = 2;
    final w = cur.w[niv];
    final pas = 2.0 / w;
    final n = (portee / pas).ceil().clamp(1, 7);
    var meilleur = -9.0, ressemblance = -1.0;
    var mx = 0.0, my = 0.0;
    for (var iy = -n; iy <= n; iy++) {
      for (var ix = -n; ix <= n; ix++) {
        final dx = ix * pas, dy = iy * pas;
        final z = _ressemblance(ref, cur, niv, depart, dx, dy, 2);
        final note = z - 0.9 * (dx * dx + dy * dy);
        if (note > meilleur) {
          meilleur = note;
          ressemblance = z;
          mx = dx;
          my = dy;
        }
      }
    }
    return (h: Homographie.translation(mx, my) * depart, ressemblance: ressemblance);
  }

  /// Les décalages où l'image pourrait être, du plus ressemblant au moins : une rangée de bouteilles identiques en a un
  /// par bouteille, et seul un calage complet les départage.
  List<({Homographie h, double ressemblance})> decalagesPossibles(
    ReferenceAr ref,
    PyramideAr cur,
    Homographie depart,
    double portee, {
    int nombre = 6,
  }) {
    const niv = 2;
    final pas = 2.0 / cur.w[niv];
    final n = (portee / pas).ceil().clamp(1, 20), cote = 2 * n + 1;
    final z = Float64List(cote * cote);
    for (var i = 0; i < z.length; i++) {
      z[i] = _ressemblance(ref, cur, niv, depart, (i % cote - n) * pas, (i ~/ cote - n) * pas, 2);
    }
    bool sommet(int i) {
      final x = i % cote, y = i ~/ cote;
      for (var v = math.max(0, y - 1); v <= math.min(cote - 1, y + 1); v++) {
        for (var u = math.max(0, x - 1); u <= math.min(cote - 1, x + 1); u++) {
          if (z[v * cote + u] > z[i]) return false;
        }
      }
      return true;
    }

    final sommets = [for (var i = 0; i < z.length; i++) if (z[i] > 0 && sommet(i)) i]..sort((a, b) => z[b].compareTo(z[a]));
    return [
      for (final i in sommets.take(nombre))
        (h: Homographie.translation((i % cote - n) * pas, (i ~/ cote - n) * pas) * depart, ressemblance: z[i]),
    ];
  }

  /// Corrélation des points de référence avec l'image, pour une pose donnée (un point sur [saut]).
  double _ressemblance(ReferenceAr ref, PyramideAr cur, int niv, Homographie h, double dx, double dy, int saut) {
    final w = cur.w[niv], hh = cur.h[niv], s = cur.px[niv];
    final m = h.m;
    final xs = ref.x[niv], ys = ref.y[niv], vs = ref.v[niv];
    final kx = w / 2, ky = hh / (2 * cur.ratio);
    var n = 0;
    var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0;
    for (var k = 0; k < ref.n[niv]; k += saut) {
      final x = xs[k], y = ys[k];
      final d = m[6] * x + m[7] * y + m[8];
      if (d < 0.2) continue;
      final u = ((m[0] * x + m[1] * y + m[2]) / d + dx + 1) * kx - 0.5;
      final v = ((m[3] * x + m[4] * y + m[5]) / d + dy + cur.ratio) * ky - 0.5;
      if (u < 0 || v < 0 || u > w - 1 || v > hh - 1) continue;
      final a = vs[k], b = s[(v + 0.5).toInt() * w + (u + 0.5).toInt()];
      n++;
      sa += a;
      sb += b;
      saa += a * a;
      sbb += b * b;
      sab += a * b;
    }
    if (n < 60 ~/ saut) return -1;
    final va = saa - sa * sa / n, vb = sbb - sb * sb / n;
    return va < 1e-6 || vb < 1e-6 ? 0 : (sab - sa * sb / n) / math.sqrt(va * vb);
  }

  /// Affine [depart] (référence → image courante) et juge le résultat.
  CalageAr caler(
    ReferenceAr ref,
    PyramideAr cur,
    Homographie depart, {
    int iterGrossier = 8,
    int iterMoyen = 6,
    int iterFin = 4,
  }) {
    var h = depart;
    final iters = [iterFin, iterMoyen, iterGrossier];
    var score = 0.0, recouvrement = 0.0;
    for (var niv = PyramideAr.niveaux - 1; niv >= 0; niv--) {
      for (var it = 0; it < iters[niv]; it++) {
        final nb = _residus(ref, cur, niv, h);
        if (nb < 80) return (h: h, score: 0, recouvrement: 0);
        final pas = _resoudre(ref, niv, nb);
        if (pas == null) return (h: h, score: 0, recouvrement: 0);
        h = h * pas.inverse();
        if (!h.estFinie) return (h: depart, score: 0, recouvrement: 0);
        if (_p[2].abs() + _p[5].abs() + _p[0].abs() + _p[4].abs() < (niv == 0 ? 3e-4 : 1e-3)) break;
      }
    }
    // Jugé au niveau moyen : le plus fin est trop sensible au bruit, le plus grossier trop indulgent.
    const nj = 1;
    final w = cur.w[nj], hh = cur.h[nj], s = cur.px[nj], m = h.m;
    final kx = w / 2, ky = hh / (2 * cur.ratio);
    var n = 0;
    var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0;
    for (var k = 0; k < ref.n[nj]; k++) {
      final x = ref.x[nj][k], y = ref.y[nj][k];
      final d = m[6] * x + m[7] * y + m[8];
      if (d < 0.2) continue;
      final u = ((m[0] * x + m[1] * y + m[2]) / d + 1) * kx - 0.5;
      final v = ((m[3] * x + m[4] * y + m[5]) / d + cur.ratio) * ky - 0.5;
      if (u < 0 || v < 0 || u >= w - 1 || v >= hh - 1) continue;
      final a = ref.v[nj][k], b = _bilineaire(s, w, u, v);
      n++;
      sa += a;
      sb += b;
      saa += a * a;
      sbb += b * b;
      sab += a * b;
    }
    if (n >= 60) {
      final va = saa - sa * sa / n, vb = sbb - sb * sb / n;
      score = va < 1e-6 || vb < 1e-6 ? 0 : (sab - sa * sb / n) / math.sqrt(va * vb);
      recouvrement = n / ref.n[nj];
    }
    return (h: h, score: score, recouvrement: recouvrement);
  }

  static double _bilineaire(Float32List s, int w, double u, double v) {
    final x0 = u.toInt(), y0 = v.toInt();
    final fx = u - x0, fy = v - y0;
    final i = y0 * w + x0;
    final a = s[i] + (s[i + 1] - s[i]) * fx;
    final b = s[i + w] + (s[i + w + 1] - s[i + w]) * fx;
    return a + (b - a) * fy;
  }

  int _residus(ReferenceAr ref, PyramideAr cur, int niv, Homographie h) {
    final w = cur.w[niv], hh = cur.h[niv], s = cur.px[niv], m = h.m;
    final xs = ref.x[niv], ys = ref.y[niv], vs = ref.v[niv];
    final m0 = m[0], m1 = m[1], m2 = m[2], m3 = m[3], m4 = m[4], m5 = m[5], m6 = m[6], m7 = m[7], m8 = m[8];
    final kx = w / 2, ky = hh / (2 * cur.ratio), ratio = cur.ratio;
    final maxU = w - 1.001, maxV = hh - 1.001;
    var n = 0;
    for (var k = 0; k < ref.n[niv]; k++) {
      final x = xs[k], y = ys[k];
      final d = m6 * x + m7 * y + m8;
      if (d < 0.2) continue;
      final u = ((m0 * x + m1 * y + m2) / d + 1) * kx - 0.5;
      final v = ((m3 * x + m4 * y + m5) / d + ratio) * ky - 0.5;
      if (!(u >= 0 && v >= 0 && u < maxU && v < maxV)) continue;
      final x0 = u.toInt(), y0 = v.toInt();
      final fx = u - x0, fy = v - y0;
      final i = y0 * w + x0;
      final a = s[i] + (s[i + 1] - s[i]) * fx;
      final b = s[i + w] + (s[i + w + 1] - s[i + w]) * fx;
      _r[n] = a + (b - a) * fy - vs[k];
      _idx[n] = k;
      n++;
    }
    return n;
  }

  /// Médiane de `|r|` par histogramme : la bosse des écarts normaux, sans tri.
  double _dispersion(int n) {
    _histo.fillRange(0, 256, 0);
    for (var k = 0; k < n; k++) {
      final b = (_r[k].abs() * 64).toInt();
      _histo[b > 255 ? 255 : b]++;
    }
    var c = 0;
    for (var i = 0; i < 256; i++) {
      c += _histo[i];
      if (c * 2 >= n) return 1.4826 * (i + 0.5) / 64;
    }
    return 4;
  }

  Homographie? _resoudre(ReferenceAr ref, int niv, int n) {
    final j = ref.j[niv];
    final s = math.max(0.05, _dispersion(n)) * 1.6;
    final inv = 1.0 / (s * s);
    _a.fillRange(0, 64, 0);
    _b.fillRange(0, 8, 0);
    var a00 = 0.0, a01 = 0.0, a02 = 0.0, a03 = 0.0, a04 = 0.0, a05 = 0.0, a06 = 0.0, a07 = 0.0;
    var a11 = 0.0, a12 = 0.0, a13 = 0.0, a14 = 0.0, a15 = 0.0, a16 = 0.0, a17 = 0.0;
    var a22 = 0.0, a23 = 0.0, a24 = 0.0, a25 = 0.0, a26 = 0.0, a27 = 0.0;
    var a33 = 0.0, a34 = 0.0, a35 = 0.0, a36 = 0.0, a37 = 0.0;
    var a44 = 0.0, a45 = 0.0, a46 = 0.0, a47 = 0.0, a55 = 0.0, a56 = 0.0, a57 = 0.0;
    var a66 = 0.0, a67 = 0.0, a77 = 0.0;
    var b0 = 0.0, b1 = 0.0, b2 = 0.0, b3 = 0.0, b4 = 0.0, b5 = 0.0, b6 = 0.0, b7 = 0.0;
    for (var k = 0; k < n; k++) {
      final r = _r[k];
      final w = 1.0 / (1.0 + r * r * inv);
      final o = _idx[k] * 8;
      final j0 = j[o], j1 = j[o + 1], j2 = j[o + 2], j3 = j[o + 3];
      final j4 = j[o + 4], j5 = j[o + 5], j6 = j[o + 6], j7 = j[o + 7];
      final w0 = w * j0, w1 = w * j1, w2 = w * j2, w3 = w * j3, w4 = w * j4, w5 = w * j5, w6 = w * j6, w7 = w * j7;
      a00 += w0 * j0; a01 += w0 * j1; a02 += w0 * j2; a03 += w0 * j3; a04 += w0 * j4; a05 += w0 * j5; a06 += w0 * j6; a07 += w0 * j7;
      a11 += w1 * j1; a12 += w1 * j2; a13 += w1 * j3; a14 += w1 * j4; a15 += w1 * j5; a16 += w1 * j6; a17 += w1 * j7;
      a22 += w2 * j2; a23 += w2 * j3; a24 += w2 * j4; a25 += w2 * j5; a26 += w2 * j6; a27 += w2 * j7;
      a33 += w3 * j3; a34 += w3 * j4; a35 += w3 * j5; a36 += w3 * j6; a37 += w3 * j7;
      a44 += w4 * j4; a45 += w4 * j5; a46 += w4 * j6; a47 += w4 * j7;
      a55 += w5 * j5; a56 += w5 * j6; a57 += w5 * j7;
      a66 += w6 * j6; a67 += w6 * j7; a77 += w7 * j7;
      b0 += w0 * r; b1 += w1 * r; b2 += w2 * r; b3 += w3 * r; b4 += w4 * r; b5 += w5 * r; b6 += w6 * r; b7 += w7 * r;
    }
    final a = _a;
    a[0] = a00; a[8] = a01; a[16] = a02; a[24] = a03; a[32] = a04; a[40] = a05; a[48] = a06; a[56] = a07;
    a[9] = a11; a[17] = a12; a[25] = a13; a[33] = a14; a[41] = a15; a[49] = a16; a[57] = a17;
    a[18] = a22; a[26] = a23; a[34] = a24; a[42] = a25; a[50] = a26; a[58] = a27;
    a[27] = a33; a[35] = a34; a[43] = a35; a[51] = a36; a[59] = a37;
    a[36] = a44; a[44] = a45; a[52] = a46; a[60] = a47;
    a[45] = a55; a[53] = a56; a[61] = a57;
    a[54] = a66; a[62] = a67; a[63] = a77;
    _b[0] = b0; _b[1] = b1; _b[2] = b2; _b[3] = b3; _b[4] = b4; _b[5] = b5; _b[6] = b6; _b[7] = b7;
    // Amortissement : sans relief dans une direction, on n'y bouge pas. La perspective, la moins bien
    // observée, est la plus retenue au niveau grossier.
    final base = (a00 + a11 + a22 + a33 + a44 + a55) / 6;
    final persp = niv == 2 ? 0.25 : (niv == 1 ? 0.03 : 0.01);
    for (var i = 0; i < 8; i++) {
      a[i * 9] += base * (i >= 6 ? persp : 0.0015) + 1e-9;
    }
    // Cholesky (triangle inférieur).
    for (var i = 0; i < 8; i++) {
      for (var k = 0; k <= i; k++) {
        var t = a[i * 8 + k];
        for (var q = 0; q < k; q++) {
          t -= a[i * 8 + q] * a[k * 8 + q];
        }
        if (i == k) {
          if (!(t > 0)) return null;
          a[i * 9] = math.sqrt(t);
        } else {
          a[i * 8 + k] = t / a[k * 9];
        }
      }
    }
    for (var i = 0; i < 8; i++) {
      var t = _b[i];
      for (var q = 0; q < i; q++) {
        t -= a[i * 8 + q] * _p[q];
      }
      _p[i] = t / a[i * 9];
    }
    for (var i = 7; i >= 0; i--) {
      var t = _p[i];
      for (var q = i + 1; q < 8; q++) {
        t -= a[q * 8 + i] * _p[q];
      }
      _p[i] = t / a[i * 9];
    }
    final p = _p;
    return Homographie(Float64List.fromList([1 + p[0], p[1], p[2], p[3], 1 + p[4], p[5], p[6], p[7], 1 - p[0] - p[4]]))
        ._norme();
  }

  /// Retrouve un petit motif de la référence autour de sa position prévue : corrige la parallaxe d'une
  /// étiquette qui n'est pas tout à fait dans le plan du rayon. Rend le décalage à ajouter à
  /// `(departX, departY)` (demi-largeurs) et sa note ; `score` vaut 0 quand le motif ne se prête pas à l'essai.
  ({double dx, double dy, double score}) chercherMotif(
    PyramideAr ref,
    PyramideAr cur,
    Homographie h, {
    required double x,
    required double y,
    required double demiL,
    required double demiH,
    required double portee,
    double departX = 0,
    double departY = 0,
  }) {
    const cote = 9;
    final wr = ref.w[0], hr = ref.h[0], wc = cur.w[0], hc = cur.h[0];
    final kxr = wr / 2, kyr = hr / (2 * ref.ratio), kxc = wc / 2, kyc = hc / (2 * cur.ratio);
    final val = Float64List(cote * cote), us = Float64List(cote * cote), vs = Float64List(cote * cote);
    var n = 0;
    var sa = 0.0, saa = 0.0;
    for (var iy = 0; iy < cote; iy++) {
      for (var ix = 0; ix < cote; ix++) {
        final px = x + (ix / (cote - 1) * 2 - 1) * demiL, py = y + (iy / (cote - 1) * 2 - 1) * demiH;
        final ur = (px + 1) * kxr - 0.5, vr = (py + ref.ratio) * kyr - 0.5;
        if (ur < 0 || vr < 0 || ur >= wr - 1 || vr >= hr - 1) return (dx: 0, dy: 0, score: 0);
        final a = _bilineaire(ref.px[0], wr, ur, vr);
        val[n] = a;
        us[n] = (h.px(px, py) + departX + 1) * kxc - 0.5;
        vs[n] = (h.py(px, py) + departY + cur.ratio) * kyc - 0.5;
        sa += a;
        saa += a * a;
        n++;
      }
    }
    final va = saa - sa * sa / n;
    if (va < 1.5) return (dx: 0, dy: 0, score: 0);
    final rx = math.max(1, (portee * kxc).round()), ry = math.max(1, (portee * kyc).round());
    double note(double dx, double dy) {
      var sb = 0.0, sbb = 0.0, sab = 0.0;
      for (var k = 0; k < n; k++) {
        final u = us[k] + dx, v = vs[k] + dy;
        if (u < 0 || v < 0 || u >= wc - 1.001 || v >= hc - 1.001) return -1;
        final b = _bilineaire(cur.px[0], wc, u, v);
        sb += b;
        sbb += b * b;
        sab += val[k] * b;
      }
      final vb = sbb - sb * sb / n;
      return vb < 1e-6 ? 0 : (sab - sa * sb / n) / math.sqrt(va * vb);
    }

    var best = -2.0;
    var bx = 0, by = 0;
    for (var iy = -ry; iy <= ry; iy++) {
      for (var ix = -rx; ix <= rx; ix++) {
        final z = note(ix.toDouble(), iy.toDouble());
        final d = (ix * ix) / (rx * rx) + (iy * iy) / (ry * ry);
        if (z - 0.06 * d > best) {
          best = z - 0.06 * d;
          bx = ix;
          by = iy;
        }
      }
    }
    final c = note(bx.toDouble(), by.toDouble());
    if (c <= 0) return (dx: 0, dy: 0, score: 0.001); // Rien à voir ; zéro, c'est « rien à comparer ».
    // Sommet de la parabole : au-delà du pixel entier.
    final gx = note(bx - 1.0, by.toDouble()), dx1 = note(bx + 1.0, by.toDouble());
    final gy = note(bx.toDouble(), by - 1.0), dy1 = note(bx.toDouble(), by + 1.0);
    double sommet(double g, double d) {
      final den = g - 2 * c + d;
      return g <= -1 || d <= -1 || den.abs() < 1e-6 ? 0 : (0.5 * (g - d) / den).clamp(-0.5, 0.5);
    }

    return (dx: (bx + sommet(gx, dx1)) / kxc, dy: (by + sommet(gy, dy1)) / kyc, score: c);
  }
}
