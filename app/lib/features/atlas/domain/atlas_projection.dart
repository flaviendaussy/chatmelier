import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Projection **Equal Earth** (Šavrič et al., 2018) adaptée à un planisphère viticole :
/// préserve fidèlement les surfaces (pas de Groenland géant façon Mercator) et coupe
/// l'Antarctique (latitudes -56° à +78°) pour maximiser l'espace utile sur mobile.
class AtlasProjection {
  AtlasProjection._();

  static const double _a1 = 1.340264;
  static const double _a2 = -0.081106;
  static const double _a3 = 0.000893;
  static const double _a4 = 0.003796;
  static const double _m = 0.8660254037844386; // sqrt(3) / 2

  // Bornes Equal Earth pour lon ∈ [-180, 180], lat ∈ [-56, 78].
  static final double _xMin = _raw(lon: -180, lat: 0).dx;
  static final double _xMax = _raw(lon: 180, lat: 0).dx;
  static final double _yMax = _raw(lon: 0, lat: 78).dy;
  static final double _yMin = _raw(lon: 0, lat: -56).dy;

  /// Ratio largeur / hauteur du planisphère normalisé (~2,18).
  static final double aspectRatio = (_xMax - _xMin) / (_yMax - _yMin);

  static Offset _raw({required double lon, required double lat}) {
    final lam = lon.clamp(-180.0, 180.0) * math.pi / 180.0;
    final phi = lat.clamp(-85.0, 85.0) * math.pi / 180.0;
    final theta = math.asin((_m * math.sin(phi)).clamp(-1.0, 1.0));
    final t2 = theta * theta;
    final t6 = t2 * t2 * t2;
    final t8 = t6 * t2;
    final denom = 3.0 * (_a1 + 3.0 * _a2 * t2 + t6 * (7.0 * _a3 + 9.0 * _a4 * t2));
    final x = (2.0 * math.sqrt(3.0) * lam * math.cos(theta)) / denom;
    final y = theta * (_a1 + _a2 * t2 + t6 * _a3 + t8 * _a4);
    return Offset(x, y);
  }

  /// Projette (lon, lat) en coordonnées normalisées : x ∈ [0, 1], y ∈ [0, 1 / aspectRatio].
  static Offset project(double lon, double lat) {
    final p = _raw(lon: lon, lat: lat.clamp(-56.0, 78.0));
    final w = _xMax - _xMin;
    final nx = (p.dx - _xMin) / w;
    final ny = (_yMax - p.dy) / w;
    return Offset(nx, ny);
  }

  /// Projection inverse : coordonnées normalisées → (lon, lat) en degrés.
  static ({double lon, double lat}) unproject(Offset norm) {
    final w = _xMax - _xMin;
    final x = _xMin + norm.dx * w;
    final y = _yMax - norm.dy * w;
    // Newton-Raphson pour inverser y(theta) en 5 itérations (précision < 1e-8).
    var theta = y / _a1;
    for (var i = 0; i < 6; i++) {
      final t2 = theta * theta;
      final t6 = t2 * t2 * t2;
      final f = theta * (_a1 + _a2 * t2 + t6 * (_a3 + _a4 * t2)) - y;
      final df = _a1 + 3.0 * _a2 * t2 + t6 * (7.0 * _a3 + 9.0 * _a4 * t2);
      if (df.abs() < 1e-12) break;
      theta = (theta - f / df).clamp(-1.3, 1.3);
    }
    final t2 = theta * theta;
    final t6 = t2 * t2 * t2;
    final denom = 3.0 * (_a1 + 3.0 * _a2 * t2 + t6 * (7.0 * _a3 + 9.0 * _a4 * t2));
    final cosT = math.cos(theta);
    final lam = cosT.abs() < 1e-9 ? 0.0 : (x * denom) / (2.0 * math.sqrt(3.0) * cosT);
    final phi = math.asin((math.sin(theta) / _m).clamp(-1.0, 1.0));
    return (
      lon: (lam * 180.0 / math.pi).clamp(-180.0, 180.0),
      lat: (phi * 180.0 / math.pi).clamp(-85.0, 85.0),
    );
  }

  /// Test point-dans-polygone (ray casting) en coordonnées normalisées.
  static bool pointInPolygon(Offset p, List<Offset> ring) {
    if (ring.length < 3) return false;
    var inside = false;
    var j = ring.length - 1;
    for (var i = 0; i < ring.length; i++) {
      final pi = ring[i];
      final pj = ring[j];
      final intersects = ((pi.dy > p.dy) != (pj.dy > p.dy)) &&
          (p.dx < (pj.dx - pi.dx) * (p.dy - pi.dy) / ((pj.dy - pi.dy) == 0 ? 1e-12 : (pj.dy - pi.dy)) + pi.dx);
      if (intersects) inside = !inside;
      j = i;
    }
    return inside;
  }
}
