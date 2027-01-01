import 'dart:math' as math;
import 'dart:typed_data';

import 'recalage_ar.dart';

/// Une vue du rayon gardée comme repère, avec sa place sur la carte.
class ImageCleCarte {
  final int id;

  /// Morceau de carte : après une rupture (téléphone baissé, autre rayon), une nouvelle île commence. Deux
  /// îles se rejoignent dès qu'une image se cale sur les deux.
  int ile;

  /// Carte → cette image.
  Homographie monde;
  ReferenceAr ref;
  double nettete;

  /// Une photo lue : elle dit ce qui a déjà été lu, on ne la jette qu'en dernier.
  bool epinglee = false;

  ImageCleCarte({required this.id, required this.ile, required this.monde, required this.ref, required this.nettete});
}

/// Une étiquette posée sur la carte. Elle garde l'endroit où elle a été lue, et celui où chaque image clé
/// l'a revue ensuite : une bouteille posée devant les autres glisse un peu quand on se déplace, la carte plane
/// seule ne peut pas le savoir.
class Repere {
  int cle;
  double x, y;

  /// Demi-taille du motif de l'étiquette, dans l'image clé d'origine (demi-largeurs d'image).
  double demiL, demiH;

  /// Où les autres images clés la voient, corrigé au fil des vérifications.
  final Map<int, ({double x, double y})> vues = {};

  /// Ressemblance de l'étiquette à sa première vue, à sa dernière vérification (0 : jamais vérifiée).
  double ressemblance = 0;

  /// Vérifications ratées d'affilée, image nette et étiquette entière à l'écran.
  int absences = 0;

  /// Vérifications faites en tout. Beaucoup, et toujours aucune ressemblance : il n'y a rien à cet endroit.
  int verifications = 0;

  /// L'image clé à laquelle la comparer, et sa place dessus : celle où on l'a lue, si elle y est entière.
  ({int cle, double x, double y, double echelle})? _motif;

  /// Place sur l'image courante (`x` de -1 à 1, `y` de -ratio à ratio) et agrandissement depuis l'origine.
  double cx = 0, cy = 0, echelle = 1;

  /// Sur le morceau de carte où l'on se trouve, devant le téléphone.
  bool place = false;

  Repere._(this.cle, this.x, this.y, this.demiL, this.demiH);
}

/// La carte plane du rayon, et la place du téléphone dessus.
///
/// Un rayon de magasin est presque un plan : une seule homographie relie ce que la caméra voit maintenant à ce
/// qu'elle a vu tout à l'heure. Chaque image se cale donc **directement sur la carte**, jamais sur la seule image
/// précédente : l'erreur ne s'additionne pas, et revenir sur ses pas retrouve la place exacte.
class CarteRayon {
  /// Ressemblance à partir de laquelle un calage est cru, et celle qu'il faut pour se relocaliser.
  static const double scoreSuivi = 0.55;
  static const double scoreRetour = 0.72;
  static const int plafondImagesCles = 60;

  /// Sans image pendant ce temps, la main a pu passer à d'autres bouteilles.
  static const int trouMs = 350;

  final double ratio;
  final CaleurAr _caleur = CaleurAr();
  final List<ImageCleCarte> _cles = [];
  int _prochainId = 1;

  Homographie _pose = Homographie.identite();
  Homographie? _posePrec;
  ImageCleCarte? _reference;
  PyramideAr? _derniere;
  ReferenceAr? _refTemporelle;
  int? _tMs;
  int _ile = 0;
  int _echecs = 0;
  int? _perduDepuisMs;
  int _compteur = 0;
  int _tourRetour = 0;

  double _vx = 0, _vy = 0;
  double _vitesse = 0;
  double _score = 0;
  bool _suivi = false;

  CarteRayon({this.ratio = 16 / 9, double focale = 2.35, int retardImageMs = 60})
      : _focale = focale,
        _retardMs = retardImageMs.toDouble();

  // ── Ce que l'écran a besoin de savoir ─────────────────────────────────────────

  /// Carte → image courante.
  Homographie get pose => _pose;

  /// La dernière image est-elle calée sur la carte ? Sinon, la pose n'est qu'une prévision.
  bool get suivi => _suivi;
  double get score => _score;
  int get ile => _ile;

  /// Vitesse apparente du rayon à l'écran, en demi-largeurs par seconde.
  double get vitesse => _vitesse;
  List<ImageCleCarte> get imagesCles => List.unmodifiable(_cles);

  /// L’image clé sur laquelle la dernière image s’est calée.
  ImageCleCarte? get reference => _reference;
  PyramideAr? get derniereImage => _derniere;
  double get retardImageMs => _retardMs;

  /// Assez de mouvements vus pour croire ce retard, et le garder pour la prochaine fois.
  bool get retardAppris => _poidsRetard >= 45;

  /// Part du retard appris à la visite précédente, sur ce même téléphone.
  void partirDuRetard(int ms) {
    if (!retardAppris) _retardMs = ms.clamp(0, (_nbRetards - 1) * _pasRetard).toDouble();
  }
  double get focale => _focale;

  void vider() {
    _cles.clear();
    _pose = Homographie.identite();
    _posePrec = null;
    _reference = null;
    _derniere = null;
    _refTemporelle = null;
    _tMs = null;
    _ile = 0;
    _echecs = 0;
    _perduDepuisMs = null;
    _vx = _vy = _vitesse = _score = 0;
    _suivi = false;
    _ilesJointes.clear();
    _amorce = false;
    _netteteHabituelle = _scoreHabituel = 0;
    _reperes.clear();
    _histoire.clear();
  }

  /// Le zoom a été multiplié par [k] : la focale et la vue changent d'autant, la carte non.
  void zoomer(double k) {
    if (!(k > 0) || k == 1) return;
    _zoom *= k;
    if ((_zoom - 1).abs() < 0.01) _zoom = 1;
    _focale = (_focale * k).clamp(1.2, 24.0);
    _pose = Homographie.echelle(k) * _pose;
    _posePrec = null;
    _refTemporelle = null;
    _vx = _vy = 0;
    for (final r in _reperes) {
      _placer(r);
    }
  }

  // ── Points posés sur la carte ─────────────────────────────────────────────────

  ImageCleCarte? _cle(int id) {
    for (final k in _cles) {
      if (k.id == id) return k;
    }
    return null;
  }

  final List<Repere> _reperes = [];

  /// Pose une étiquette vue en `(x, y)` sur une image dont on connaît la [vue] (carte → cette image).
  ///
  /// [cle] : l'image clé qui est cette image même (une photo lue). Sinon, on prend celle qui la voit le mieux.
  /// Tout passe d'une image clé à l'autre, jamais par les coordonnées de la carte : si la première image visait
  /// le sol, l'horizon les envoie à l'infini.
  Repere? poser(double x, double y, Homographie vue, {int? ile, int? cle, double demiL = 0.08, double demiH = 0.08}) {
    final ici = ileActuelle(ile ?? _ile);
    final inv = vue.inverse();
    ImageCleCarte? meilleure;
    var bx = 0.0, by = 0.0, bd = double.infinity, be = 1.0;
    for (final k in _cles) {
      if (k.ile != ici) continue;
      final h = k.id == cle ? Homographie.identite() : k.monde * inv;
      if (h.profondeur(x, y) <= 0.2) continue;
      final kx = h.px(x, y), ky = h.py(x, y);
      final d = k.id == cle ? -1.0 : kx * kx + ky * ky;
      if (d < bd) {
        bd = d;
        bx = kx;
        by = ky;
        be = h.echelleEn(x, y);
        meilleure = k;
      }
    }
    if (meilleure == null || bd > 9) return null;
    final r = Repere._(meilleure.id, bx, by, demiL * be, demiH * be);
    _reperes.add(r);
    _placer(r);
    return r;
  }

  void oublier(Repere r) => _reperes.remove(r);

  /// Place le repère sur l'image courante, sans regarder l'image.
  void _placer(Repere r) {
    r.place = false;
    final o = _cle(r.cle);
    if (o == null || o.ile != _ile) return;
    final depuisOrigine = _pose * o.monde.inverse();
    if (depuisOrigine.profondeur(r.x, r.y) <= 0.2) return;
    r.echelle = depuisOrigine.echelleEn(r.x, r.y);
    final ref = _reference;
    final v = ref == null || ref.ile != _ile ? null : r.vues[ref.id];
    final h = v == null ? depuisOrigine : _pose * ref!.monde.inverse();
    final x = v?.x ?? r.x, y = v?.y ?? r.y;
    if (h.profondeur(x, y) <= 0.2) return;
    r.cx = h.px(x, y);
    r.cy = h.py(x, y);
    r.place = true;
  }

  int _tourRepere = 0;

  /// Vérifie quelques étiquettes sur l'image elle-même, et corrige l'endroit où la référence les voit.
  void _affinerReperes(PyramideAr cur, double nettete) {
    for (final r in _reperes) {
      _placer(r);
    }
    final ref = _reference;
    if (_vitesse > 1.6 || _reperes.isEmpty || ref == null || ref.ile != _ile || _echecs > 0) return;
    // Au bord, la moitié du motif sort de l'image : la comparaison tirerait l'étiquette vers l'intérieur.
    final visibles = [
      for (final r in _reperes)
        if (r.place &&
            r.cx.abs() + r.demiL * r.echelle + _portee(r) < 1 &&
            r.cy.abs() + r.demiH * r.echelle + _portee(r) < ratio)
          r,
    ];
    if (visibles.isEmpty) return;
    final versRef = ref.monde * _pose.inverse();
    final nb = math.min(_verifsParImage, visibles.length);
    for (var i = 0; i < nb; i++) {
      final r = visibles[(_tourRepere + i) % visibles.length];
      final motif = _motifDe(r);
      if (motif == null) continue;
      final k = _cle(motif.cle)!;
      final h = _pose * k.monde.inverse();
      if (h.profondeur(motif.x, motif.y) <= 0.2) continue;
      final bx = h.px(motif.x, motif.y), by = h.py(motif.x, motif.y);
      ({double dx, double dy, double score}) essayer(double x, double y) => _caleur.chercherMotif(
            k.ref.pyramide,
            cur,
            h,
            x: motif.x,
            y: motif.y,
            demiL: r.demiL * motif.echelle,
            demiH: r.demiH * motif.echelle,
            portee: _portee(r),
            departX: x - bx,
            departY: y - by,
          );
      var m = essayer(r.cx, r.cy);
      if (math.max((r.cx - bx).abs(), (r.cy - by).abs()) > _portee(r) * 0.8) {
        // L'image où elle a été lue la voit ailleurs : on regarde aux deux endroits, la ressemblance tranche.
        final n = essayer(bx, by);
        if (n.score >= 0.62 && n.score > m.score + 0.04) {
          m = n;
          r.cx = bx;
          r.cy = by;
        }
      }
      r.ressemblance = m.score;
      r.verifications++;
      if (m.score >= 0.62) {
        r.absences = 0;
        r.cx += 0.35 * m.dx;
        r.cy += 0.35 * m.dy;
        if (versRef.profondeur(r.cx, r.cy) > 0.2) {
          r.vues[ref.id] = (x: versRef.px(r.cx, r.cy), y: versRef.py(r.cx, r.cy));
        }
      } else if (m.score < 0.35 && m.score != 0 && nettete >= 0.7 * _netteteHabituelle && _vitesse < 0.4) {
        r.absences++;
      }
    }
    _tourRepere += nb;
  }

  /// Où regarder à quoi ressemble [r]. Une photo montre plus que le viseur : une étiquette lue dans sa marge n'est pas
  /// sur son image clé, et c'est la première qui la montre en entier qui servira. `null` : aucune encore.
  ({int cle, double x, double y, double echelle})? _motifDe(Repere r) {
    final connu = r._motif;
    if (connu != null && _cle(connu.cle)?.ile == _ile) return connu;
    final k0 = _cle(r.cle);
    if (k0 == null) return null;
    // Le bord de l'image compte pour un point et demi.
    bool entiere(double x, double y, double e) =>
        x.abs() + r.demiL * e < 1 - 3 / k0.ref.pyramide.w[0] && y.abs() + r.demiH * e < ratio - 3 / k0.ref.pyramide.w[0];
    if (entiere(r.x, r.y, 1)) return r._motif = (cle: r.cle, x: r.x, y: r.y, echelle: 1);
    ({int cle, double x, double y, double echelle})? best;
    for (final k in _cles) {
      if (k.ile != _ile || k.id == r.cle) continue;
      final h = k.monde * k0.monde.inverse();
      if (h.profondeur(r.x, r.y) <= 0.2) continue;
      final e = h.echelleEn(r.x, r.y), v = r.vues[k.id];
      final x = v?.x ?? h.px(r.x, r.y), y = v?.y ?? h.py(r.x, r.y);
      if (e < 0.6 || e > 1.7 || !entiere(x, y, e) || best != null && x.abs() >= best.x.abs()) continue;
      best = (cle: k.id, x: x, y: y, echelle: e);
    }
    return r._motif = best;
  }

  /// Assez pour rattraper une bouteille en avant du plan, pas assez pour sauter sur la voisine.
  static double _portee(Repere r) => (r.demiL * r.echelle * 0.7).clamp(0.018, 0.09);

  static const int _verifsParImage = 12;

  /// La référence change : elle reprend les étiquettes là où on les voit à cet instant.
  void _transmettreVues(ImageCleCarte k) {
    if (k.ile != _ile) return;
    final h = k.monde * _pose.inverse();
    for (final r in _reperes) {
      if (!r.place || r.cle == k.id || r.vues.containsKey(k.id)) continue;
      if (r.ressemblance < 0.62 || r.cx.abs() > 1.05 || r.cy.abs() > ratio * 1.05) continue;
      if (h.profondeur(r.cx, r.cy) > 0.2) r.vues[k.id] = (x: h.px(r.cx, r.cy), y: h.py(r.cx, r.cy));
    }
  }

  // ── Une photo prise pendant le suivi ──────────────────────────────────────────

  /// Une photo met parfois deux ou trois secondes à arriver, sur un téléphone lent ou chaud.
  static const int _memoireMs = 6000;
  final List<({int t, Homographie pose, int ile})> _histoire = [];

  /// Où était le téléphone à l'instant [tMs] ? (les dernières secondes seulement)
  ({Homographie pose, int ile})? poseA(int tMs) {
    ({int t, Homographie pose, int ile})? best;
    for (final h in _histoire) {
      if (best == null || (h.t - tMs).abs() < (best.t - tMs).abs()) best = h;
    }
    return best == null ? null : (pose: best.pose, ile: best.ile);
  }

  /// Place une photo sur la carte et en fait une image clé : ce qu'on y lira aura sa place exacte.
  ///
  /// Son heure exacte est inconnue (entre la demande et la réponse de l'appareil), et elle ne montre pas toujours tout à
  /// fait ce que montrait le viseur. Devant des bouteilles identiques, décalée d'une bouteille, elle ressemble encore :
  /// toutes les places possibles sont essayées, et la ressemblance tranche.
  ({Homographie vue, int ile, int cle, double score})? situer(
    Uint8List luma,
    int w,
    int h, {
    required int depuisMs,
    required int jusquaMs,
  }) {
    final p = PyramideAr.depuis(luma, w, h, ratio: ratio);
    final moments = [for (final m in _histoire) if (m.t >= depuisMs - 200 && m.t <= jusquaMs + 60) m];
    if (moments.isEmpty) return null;
    ({Homographie vue, int ile, double score, double note})? best;
    for (final m in {moments[moments.length ~/ 2], moments.first, moments.last}) {
      final ile = ileActuelle(m.ile);
      final cle = _meilleureCle(m.pose, ile: ile);
      if (cle == null) continue;
      for (final c in _places(cle, p, m.pose * cle.monde.inverse())) {
        final vue = c.h * cle.monde;
        final loin = [
          for (final x in moments)
            if (ileActuelle(x.ile) == ile) (vue * x.pose.inverse()).ecart(Homographie.identite(), ratio),
        ].reduce(math.min);
        if (c.score < (loin < 0.2 ? 0.5 : 0.7)) continue;
        // À ressemblance presque égale, la place la plus proche de ce que montrait le viseur.
        final note = c.score - 0.1 * loin;
        if (best == null || note > best.note) best = (vue: vue, ile: ile, score: c.score, note: note);
      }
      if (best != null && best.score >= 0.7) break;
    }
    if (best == null) return null;
    final k = _ajouterCle(p, 100, best.vue, best.ile)..epinglee = true;
    return (vue: best.vue, ile: best.ile, cle: k.id, score: best.score);
  }

  // ── Ce que l'œil doit voir maintenant ─────────────────────────────────────────

  /// De la dernière image calée à l'image affichée en ce moment.
  ///
  /// L'image analysée arrive avec [retardImageMs] de retard ; l'aperçu à l'écran, qui ne passe pas par Dart,
  /// n'en a que [retardApercuMs]. Le gyroscope connaît la rotation entre les deux, et le pas de côté continue
  /// sur sa lancée.
  Homographie avanceAffichage(int maintenantMs, double retardApercuMs, {bool elan = true}) {
    final t = _tMs;
    if (t == null) return Homographie.identite();
    final a = t - _retardMs, b = maintenantMs - retardApercuMs;
    if (b <= a) return Homographie.identite();
    final dt = math.min(b - a, 250) / 1000;
    final pas = _suivi && elan ? Homographie.translation(_vx * dt, _vy * dt) : Homographie.identite();
    if (_gyro.length < 2 || b - a > 600) return pas;
    final p = _angleA(a), q = _angleA(b);
    if (p == null || q == null) return pas;
    return pas * Homographie.rotation(q.x - p.x, q.y - p.y, q.z - p.z, _focale);
  }

  /// D'une image clé à l'image courante, si elles sont sur le même morceau de carte.
  Homographie? depuisCle(int cle) {
    final k = _cle(cle);
    return k == null || k.ile != _ile ? null : _pose * k.monde.inverse();
  }

  /// L'image clé qui porte la vue courante, et le chemin de l'une à l'autre. À garder plutôt que la pose : une
  /// boucle qui se referme déplace les images clés, pas ce chemin.
  ({int cle, Homographie depuisCle})? get ancrage {
    final ref = _reference;
    if (ref == null || ref.ile != _ile || !_suivi) return null;
    return (cle: ref.id, depuisCle: _pose * ref.monde.inverse());
  }

  /// Où est aujourd'hui, sur la carte, une vue gardée par son [ancrage].
  ({Homographie vue, int ile})? vueDepuis(int cle, Homographie depuisCle) {
    final k = _cle(cle);
    return k == null ? null : (vue: depuisCle * k.monde, ile: k.ile);
  }

  /// Où se trouve une étiquette sur une image dont on connaît la [vue] ? On part de l'image clé la plus proche de
  /// cette vue, parmi celles qui l'ont vue.
  ({double x, double y, double echelle})? projeter(Repere r, Homographie vue, int ile) {
    final origine = _cle(r.cle);
    if (origine == null || origine.ile != ile) return null;
    final unite = Homographie.identite();
    var h = vue * origine.monde.inverse();
    if (h.profondeur(r.x, r.y) <= 0.2) return null;
    final echelle = h.echelleEn(r.x, r.y);
    var x = r.x, y = r.y, d = h.ecart(unite, ratio);
    for (final v in r.vues.entries) {
      final k = _cle(v.key);
      if (k == null || k.ile != ile) continue;
      final hk = vue * k.monde.inverse();
      if (hk.profondeur(v.value.x, v.value.y) <= 0.2) continue;
      final dk = hk.ecart(unite, ratio);
      if (dk >= d) continue;
      d = dk;
      h = hk;
      x = v.value.x;
      y = v.value.y;
    }
    return (x: h.px(x, y), y: h.py(x, y), echelle: echelle);
  }

  // ── Gyroscope ─────────────────────────────────────────────────────────────────

  final List<({int t, double x, double y, double z})> _gyro = [];
  int? _tGyro;
  double _gx = 0, _gy = 0, _gz = 0;
  double _focale;
  double _retardMs;
  double _zoom = 1;

  /// Une mesure du gyroscope (rad/s, repère de l'écran), avec l'heure du capteur.
  void gyro(int tMs, double wx, double wy, double wz) {
    final t0 = _tGyro;
    if (t0 != null) {
      final dt = (tMs - t0) / 1000.0;
      if (dt < 0) return;
      if (dt <= 0.5) {
        _gx += wx * dt;
        _gy += wy * dt;
        _gz += wz * dt;
      }
    }
    _tGyro = tMs;
    _gyro.add((t: tMs, x: _gx, y: _gy, z: _gz));
    if (_gyro.length > 400) _gyro.removeRange(0, 150);
  }

  ({double x, double y, double z})? _angleA(double t) {
    if (_gyro.isEmpty) return null;
    if (t <= _gyro.first.t) return (x: _gyro.first.x, y: _gyro.first.y, z: _gyro.first.z);
    if (t >= _gyro.last.t) return (x: _gyro.last.x, y: _gyro.last.y, z: _gyro.last.z);
    var lo = 0, hi = _gyro.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_gyro[mid].t <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = _gyro[lo], b = _gyro[hi];
    final f = b.t == a.t ? 0.0 : (t - a.t) / (b.t - a.t);
    return (x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, z: a.z + (b.z - a.z) * f);
  }

  ({double x, double y, double z}) _rotationEntre(int t0, int t1, double retard) {
    final a = _angleA(t0 - retard), b = _angleA(t1 - retard);
    if (a == null || b == null) return (x: 0, y: 0, z: 0);
    return (x: b.x - a.x, y: b.y - a.y, z: b.z - a.z);
  }

  // Le retard de l'image sur le gyroscope dépend du téléphone (45 ms mesurés sur un iPhone, 150 ms sur un
  // Android chargé). On l'apprend en comparant le mouvement vu et le mouvement mesuré, pour plusieurs retards.
  static const int _pasRetard = 20;
  static const int _nbRetards = 12;
  final Float64List _coutRetard = Float64List(_nbRetards);
  double _poidsRetard = 0;

  // La focale (largeur de champ) dépend du téléphone : le rapport entre ce que l'image a bougé et ce que le
  // gyroscope a tourné la donne, une fois le retard connu.
  double _sXY = 0, _sXX = 0;

  void _apprendreFocale(({double x, double y, double z}) r, double dx, double dy) {
    if (_poidsRetard < 40) return;
    _sXY = _sXY * 0.995 + dx * r.y + dy * r.x;
    _sXX = _sXX * 0.995 + r.y * r.y + r.x * r.x;
    if (_sXX < 0.01) return;
    final f = (_sXY / _sXX).clamp(2.1, 3.0);
    _focale += (f - _focale) * 0.02;
  }

  void _apprendreRetard(int t0, int t1, double dx, double dy) {
    if (_gyro.length < 10 || t1 - t0 > 200) return;
    final brut = _rotationEntre(t0, t1, _retardMs);
    if (_zoom == 1) _apprendreFocale(brut, dx, dy);
    if (brut.x.abs() + brut.y.abs() < 0.008) return;
    for (var i = 0; i < _nbRetards; i++) {
      final r = _rotationEntre(t0, t1, (i * _pasRetard).toDouble());
      final ex = dx - _focale * r.y, ey = dy - _focale * r.x;
      final e = math.min(0.08, math.sqrt(ex * ex + ey * ey));
      _coutRetard[i] = _coutRetard[i] * 0.985 + e;
    }
    _poidsRetard = _poidsRetard * 0.985 + 1;
    if (_poidsRetard < 25) return;
    var best = 0;
    for (var i = 1; i < _nbRetards; i++) {
      if (_coutRetard[i] < _coutRetard[best]) best = i;
    }
    _retardMs += (best * _pasRetard - _retardMs) * 0.05;
  }

  // ── Une image ─────────────────────────────────────────────────────────────────

  double _recouvrement(Homographie h) {
    var n = 0;
    for (var iy = 0; iy < 6; iy++) {
      for (var ix = 0; ix < 5; ix++) {
        final x = (ix + 0.5) / 5 * 2 - 1, y = ((iy + 0.5) / 6 * 2 - 1) * ratio;
        if (h.profondeur(x, y) < 0.2) continue;
        if (h.px(x, y).abs() < 1 && h.py(x, y).abs() < ratio) n++;
      }
    }
    return n / 30;
  }

  bool _amorce = false;

  /// Une lecture demandée avant la première image : la carte commence à la vue courante, l'image suivra.
  void amorcer(int tMs) {
    if (_cles.isNotEmpty) return;
    final w = 120, h = (120 * ratio).round();
    _nouvelleCle(PyramideAr.depuis(Uint8List(w * h), w, h, ratio: ratio), 0, Homographie.identite());
    _suivi = true;
    _amorce = true;
  }

  /// Place une nouvelle image sur la carte. Rend `true` si elle est calée.
  bool trame(Uint8List luma, int w, int h, int tMs, {double nettete = 100}) {
    final cur = PyramideAr.depuis(luma, w, h, ratio: ratio);
    final tPrec = _tMs;
    final prec = _derniere;
    _tMs = tMs;
    _derniere = cur;
    _compteur++;
    if (_cles.isEmpty || tPrec == null || prec == null) {
      if (_amorce && _cles.length == 1) {
        _cles.first.ref = ReferenceAr.depuis(cur);
      } else {
        _nouvelleCle(cur, nettete, Homographie.identite());
      }
      _amorce = false;
      _pose = Homographie.identite();
      _suivi = true;
      _score = 1;
      _noterMoment(tMs);
      return true;
    }
    final dt = math.max(1, tMs - tPrec) / 1000.0;

    // 1. Où le rayon devrait-il être ? La rotation vient du gyroscope, la translation continue sur sa lancée.
    final r = _rotationEntre(tPrec, tMs, _retardMs);
    final amorti = dt > 0.4 ? 0.0 : 1.0;
    final pas = Homographie.translation(_vx * dt * amorti, _vy * dt * amorti) *
        Homographie.rotation(r.x, r.y, r.z, _focale);
    final prevue = pas * _pose;
    final portee = (0.07 + 0.9 * dt).clamp(0.07, 0.40);

    // 2. Calage sur l'image clé de référence, la mieux placée.
    var ref = _reference!;
    if (ref.ile != _ile || _recouvrement(prevue * ref.monde.inverse()) < 0.5) {
      ref = _meilleureCle(prevue) ?? ref;
    }
    // Après une perte, ou un trou dans les images (la photo en fait un), on n'est peut-être plus là.
    final sur = _suivi && tMs - tPrec < trouMs;
    var res = sur ? _caler(ref, cur, prevue, portee) : _reprendre(ref, cur, prevue);

    // 3. En cas d'échec : l'image précédente sert de marchepied, puis on revient à la carte.
    if (res == null) {
      final relais = sur ? _relayer(prec, cur, pas, portee) : null;
      if (relais != null) {
        final autre = _meilleureCle(relais.pose);
        res = autre == null ? null : _caler(autre, cur, relais.pose, 0.07);
        if (res == null && _echecs < _plafondRelais) {
          _echecs++;
          res = (cle: null, pose: relais.pose, score: relais.score * 0.9);
        }
      }
    }

    if (res == null) {
      _perdre(cur, prevue, tMs, nettete);
      for (final r in _reperes) {
        _placer(r);
      }
      _noterMoment(tMs);
      return _suivi;
    }

    // 4. Calée.
    if (res.cle != null) {
      _echecs = 0;
      _reference = res.cle;
    }
    _perduDepuisMs = null;
    _refTemporelle = null;
    _accepter(res.pose, res.score, dt, tPrec, tMs, r);
    _netteteHabituelle += (nettete - _netteteHabituelle) * (_netteteHabituelle == 0 ? 1 : 0.05);
    _scoreHabituel += (_score - _scoreHabituel) * (_scoreHabituel == 0 ? 1 : 0.1);
    final avant = _reference;
    _affinerReperes(cur, nettete);
    _entretenirCarte(cur, nettete);
    if (_reference case final apres? when apres != avant) {
      _transmettreVues(apres);
      for (final r in _reperes) {
        _placer(r);
      }
    }
    if (_compteur % 5 == 0) _rejoindreUneIle(cur);
    _noterMoment(tMs);
    return true;
  }

  void _noterMoment(int tMs) {
    if (!_suivi) return;
    _histoire.add((t: tMs, pose: _pose, ile: _ile));
    while (_histoire.isNotEmpty && tMs - _histoire.first.t > _memoireMs) {
      _histoire.removeAt(0);
    }
  }

  /// Suit l'image précédente quand la carte ne répond pas. D'abord près de la prévision ; puis largement autour,
  /// avec une exigence plus haute (deux bouteilles voisines se ressemblent).
  ({Homographie pose, double score})? _relayer(PyramideAr prec, PyramideAr cur, Homographie pas, double portee) {
    final temporel = ReferenceAr.depuis(prec);
    final c = _caleur.caler(temporel, cur, _caleur.chercherDecalage(temporel, cur, pas, portee));
    if (c.score >= scoreSuivi && c.recouvrement >= 0.25 && c.h.ecart(pas, ratio) <= portee * 1.6) {
      return (pose: c.h * _pose, score: c.score);
    }
    final l = _caleur.caler(temporel, cur, _caleur.chercherDecalage(temporel, cur, pas, 0.46));
    if (l.score >= 0.68 && l.recouvrement >= 0.3) return (pose: l.h * _pose, score: l.score);
    return null;
  }

  /// Combien d'images de suite peuvent s'appuyer sur la seule précédente (un balayage rapide) avant de
  /// reconnaître qu'on ne sait plus où l'on est.
  static const int _plafondRelais = 40;
  double _netteteHabituelle = 0;
  double _scoreHabituel = 0;

  /// Après un trou : toujours là, ou bien ailleurs, et alors sans hésitation possible.
  ({ImageCleCarte? cle, Homographie pose, double score})? _reprendre(ImageCleCarte cle, PyramideAr cur, Homographie prevue) {
    final h0 = prevue * cle.monde.inverse();
    final places = _places(cle, cur, h0, portee: 1.2, nombre: 8, recouvrementMin: 0.3);
    if (places.isEmpty || places.first.score < math.max(scoreRetour, _scoreHabituel - 0.15)) return null;
    final p = places.first;
    if (p.h.ecart(h0, ratio) > 0.08 && !_sansAmbiguite(places)) return null;
    return (cle: cle, pose: p.h * cle.monde, score: p.score);
  }

  /// Les places d'où [cur] a pu être vue, depuis l'image clé [cle], la plus ressemblante d'abord : devant des bouteilles
  /// identiques il y en a une par bouteille, et seul un calage complet les départage.
  List<CalageAr> _places(
    ImageCleCarte cle,
    PyramideAr cur,
    Homographie depart, {
    double portee = 0.46,
    int nombre = 6,
    double recouvrementMin = 0.3,
  }) {
    final out = <CalageAr>[], vues = <Homographie>[];
    for (final d in [
      depart,
      for (final d in _caleur.decalagesPossibles(cle.ref, cur, depart, portee, nombre: nombre)) d.h,
    ]) {
      if (vues.any((v) => v.ecart(d, ratio) < 0.05)) continue;
      final c = _caleur.caler(cle.ref, cur, d);
      vues.add(c.h);
      if (c.recouvrement >= recouvrementMin) out.add(c);
    }
    return out..sort((a, b) => b.score.compareTo(a.score));
  }

  /// La première place l'emporte-t-elle franchement ? Deux places qui se valent, c'est qu'on n'en sait rien.
  bool _sansAmbiguite(List<CalageAr> places) {
    final p = places.first;
    return !places.any((x) => p.score - x.score < 0.06 && x.h.ecart(p.h, ratio) > 0.08);
  }

  ({ImageCleCarte? cle, Homographie pose, double score})? _caler(
    ImageCleCarte cle,
    PyramideAr cur,
    Homographie prevue,
    double portee, {
    double scoreMin = scoreSuivi,
    double recouvrementMin = 0.25,
  }) {
    final inv = cle.monde.inverse();
    final h0 = prevue * inv;
    final h1 = _caleur.chercherDecalage(cle.ref, cur, h0, portee);
    final c = _caleur.caler(cle.ref, cur, h1);
    if (c.score < scoreMin || c.recouvrement < recouvrementMin) return null;
    if (c.h.ecart(h0, ratio) > portee * 1.6 + 0.04) return null;
    return (cle: cle, pose: c.h * cle.monde, score: c.score);
  }

  void _accepter(Homographie pose, double score, double dt, int tPrec, int tMs, ({double x, double y, double z}) r) {
    final avant = _pose;
    final pas = pose * avant.inverse();
    final dx = pas.px(0, 0), dy = pas.py(0, 0);
    if (_suivi) {
      final vx = ((dx - _focale * r.y) / dt).clamp(-3.0, 3.0), vy = ((dy - _focale * r.x) / dt).clamp(-3.0, 3.0);
      _vx += (vx - _vx) * 0.5;
      _vy += (vy - _vy) * 0.5;
      _vitesse += (math.sqrt(dx * dx + dy * dy) / dt - _vitesse) * 0.5;
      _apprendreRetard(tPrec, tMs, dx, dy);
    }
    _posePrec = avant;
    _pose = pose;
    _score = score;
    _suivi = true;
  }

  Homographie? get posePrecedente => _posePrec;

  ImageCleCarte? _meilleureCle(Homographie pose, {int? ile}) {
    ImageCleCarte? best;
    var bn = 0.30;
    for (final k in _cles) {
      if (k.ile != (ile ?? _ile)) continue;
      final h = pose * k.monde.inverse();
      var n = _recouvrement(h);
      final e = h.echelleEn(0, 0);
      if (e > 1.6 || e < 0.62) n -= 0.25;
      if (n > bn) {
        bn = n;
        best = k;
      }
    }
    return best;
  }

  /// Garde la carte juste : rattrape les vieilles images clés (les plus sûres), en ajoute quand on découvre.
  void _entretenirCarte(PyramideAr cur, double nettete) {
    final ref = _reference;
    if (ref == null) return;
    if (_compteur % 4 == 0 && _echecs == 0) _fermerLaBoucle(cur, ref);
    // Terrain nouveau, ou vue nettement plus proche : une image clé de plus, si elle est nette et posée.
    final actuelle = _reference!;
    final h = _pose * actuelle.monde.inverse();
    final e = h.echelleEn(0, 0);
    final autre = _meilleureCle(_pose);
    final couvert = math.max(_recouvrement(h), autre == null ? 0.0 : _recouvrement(_pose * autre.monde.inverse()));
    final posee = nettete >= 6.5 && (_vitesse < 0.9 || _vitesse < 2.4 && nettete >= 0.75 * _netteteHabituelle);
    // Les repères existants ne répondent plus ici (parallaxe, lumière, bouteille déplacée) : la vue du moment
    // les remplace.
    final muets = _echecs >= 5;
    if (posee && (muets || couvert < 0.70 || e > 1.45 || e < 0.69)) {
      if (!muets && (e > 1.45 || e < 0.69)) {
        final memeTaille = _cles.any((k) {
          if (k.ile != _ile) return false;
          final hk = _pose * k.monde.inverse();
          final ek = hk.echelleEn(0, 0);
          return ek < 1.3 && ek > 0.77 && _recouvrement(hk) >= 0.7;
        });
        if (memeTaille) return;
      }
      _nouvelleCle(cur, nettete, _pose);
      _echecs = 0;
    }
  }

  int _tourBoucle = 0;

  /// Une image clé plus ancienne voit encore la même zone : on s'y recale, et l'erreur du trajet s'annule.
  ///
  /// De près, l'écart est négligeable. Après un long détour (tourner autour des bouteilles), il peut être grand :
  /// on cherche alors plus largement, on exige une vraie ressemblance, et l'écart se répartit sur le trajet.
  void _fermerLaBoucle(PyramideAr cur, ImageCleCarte ref) {
    final portee = _vitesse < 0.6 ? 0.24 : 0.10;
    final anciennes = <({ImageCleCarte cle, double attrait})>[];
    for (final k in _cles) {
      if (k.id >= ref.id) break;
      if (k.ile != _ile) continue;
      final h = _pose * k.monde.inverse();
      final e = h.echelleEn(0, 0);
      if (e > 1.7 || e < 0.6 || _recouvrement(h) < 0.4) continue;
      // Laquelle ressemble le plus à ce qu'on voit ? La plus ancienne l'emporte à égalité : c'est la plus sûre.
      final z = _caleur.esquisser(k.ref, cur, h, portee).ressemblance;
      anciennes.add((cle: k, attrait: z - 0.004 * anciennes.length));
    }
    if (anciennes.isEmpty) return;
    anciennes.sort((x, y) => y.attrait.compareTo(x.attrait));
    // Une fois sur trois la deuxième, puis la troisième : l'esquisse se trompe parfois d'image.
    final tour = _tourBoucle++ % 4;
    final k = anciennes[math.min(tour < 2 ? 0 : tour - 1, anciennes.length - 1)].cle;
    final c = _caler(k, cur, _pose, portee,
        scoreMin: math.max(scoreSuivi + 0.08, _score - 0.08), recouvrementMin: 0.4);
    if (c == null) return;
    final ecart = (c.pose * _pose.inverse()).ecart(Homographie.identite(), ratio);
    if (ecart > 0.10 && c.score < math.max(scoreRetour, _score)) return;
    if (ecart > 0.012) _repartir(k, c.pose);
    _pose = c.pose;
    _reference = k;
    _score = c.score;
  }

  /// Répartit l'erreur du trajet sur les images clés prises depuis [k], pour que la carte se referme sans saut.
  void _repartir(ImageCleCarte k, Homographie poseVraie) {
    final detour = poseVraie.inverse() * _pose;
    final dernier = _cles.last.id;
    for (final x in _cles) {
      if (x.ile != _ile || x.id <= k.id) continue;
      final w = (x.id - k.id) / math.max(1, dernier - k.id);
      final m = Float64List(9);
      for (var i = 0; i < 9; i++) {
        final id = i % 4 == 0 ? 1.0 : 0.0;
        m[i] = id + w * (detour.m[i] - id);
      }
      x.monde = x.monde * Homographie(m).inverse();
    }
  }

  int _tourIle = 0;

  /// Cette image se cale-t-elle aussi sur un autre morceau de carte ? Alors les deux n'en font qu'un, et les
  /// vins lus avant la rupture reviennent à leur place.
  void _rejoindreUneIle(PyramideAr cur) {
    if (_echecs > 0 || _vitesse > 1.2) return;
    final ailleurs = [for (final k in _cles) if (k.ile != _ile) k];
    if (ailleurs.isEmpty) return;
    final k = ailleurs[_tourIle++ % ailleurs.length];
    // Une bouteille à côté, et tous les vins de l'autre morceau seraient sur la bouteille voisine.
    final places = _places(k, cur, Homographie.identite(), nombre: 4, recouvrementMin: 0.35);
    if (places.isEmpty || places.first.score < scoreRetour || !_sansAmbiguite(places)) return;
    final c = places.first;
    final passage = (c.h * k.monde).inverse() * _pose;
    final autre = k.ile;
    for (final x in _cles) {
      if (x.ile != autre) continue;
      x.monde = x.monde * passage;
      x.ile = _ile;
    }
    _ilesJointes[autre] = _ile;
  }

  final Map<int, int> _ilesJointes = {};

  /// Le morceau de carte où se trouve aujourd'hui ce qui a été vu sur l'île [ile].
  int ileActuelle(int ile) {
    var i = ile;
    for (var n = 0; n < 50; n++) {
      final j = _ilesJointes[i];
      if (j == null) return i;
      i = j;
    }
    return i;
  }

  void _nouvelleCle(PyramideAr p, double nettete, Homographie monde) {
    final k = _ajouterCle(p, nettete, monde, _ile);
    _reference = k;
  }

  ImageCleCarte _ajouterCle(PyramideAr p, double nettete, Homographie monde, int ile) {
    if (_cles.length >= plafondImagesCles) {
      // La plus éloignée de la vue courante cède sa place ; jamais la référence, ni une image où l'on a lu.
      final lues = {for (final r in _reperes) r.cle};
      ImageCleCarte? loin;
      var pire = -1.0;
      for (final k in _cles) {
        if (k == _reference || lues.contains(k.id)) continue;
        final loinDIci = k.ile != _ile ? 1e6 : (_pose * k.monde.inverse()).ecart(Homographie.identite(), ratio);
        final d = k.epinglee ? loinDIci * 1e-3 : loinDIci;
        if (d > pire) {
          pire = d;
          loin = k;
        }
      }
      if (loin != null) {
        _cles.remove(loin);
        for (final r in _reperes) {
          r.vues.remove(loin.id);
        }
      }
    }
    final k = ImageCleCarte(id: _prochainId++, ile: ile, monde: monde, ref: ReferenceAr.depuis(p), nettete: nettete);
    _cles.add(k);
    return k;
  }

  // ── Perdu, puis retrouvé ──────────────────────────────────────────────────────

  void _perdre(PyramideAr cur, Homographie prevue, int tMs, double nettete) {
    _echecs++;
    _pose = prevue;
    _posePrec = null;
    _vx *= 0.6;
    _vy *= 0.6;
    _suivi = false;
    _score = 0;
    if (_perduDepuisMs == null) _doutes = 0;
    final depuis = _perduDepuisMs ??= tMs;
    if (_retrouver(cur, tMs)) return;
    // Rien de connu depuis plus d'une seconde, et l'image est posée : une nouvelle île commence ici.
    final prec = _refTemporelle;
    _refTemporelle = ReferenceAr.depuis(cur);
    if (tMs - depuis < 900 || prec == null || nettete < 6.5) return;
    final c = _caleur.caler(prec, cur, _caleur.chercherDecalage(prec, cur, Homographie.identite(), 0.15));
    if (c.score < 0.7 || c.h.ecart(Homographie.identite(), ratio) > 0.12) return;
    _ile = _cles.fold(0, (a, k) => math.max(a, k.ile)) + 1;
    _nouvelleCle(cur, nettete, Homographie.identite());
    _pose = Homographie.identite();
    _suivi = true;
    _score = c.score;
    _echecs = 0;
    _perduDepuisMs = null;
    _vitesse = 0;
  }

  int _doutes = 0;

  bool _retrouver(PyramideAr cur, int tMs) {
    // Une esquisse de chaque image clé dit lesquelles valent un vrai calage : les deux plus ressemblantes, et une
    // troisième à tour de rôle, parce que l'esquisse se trompe parfois.
    final n = _cles.length;
    if (n == 0) return false;
    final debut = n <= 8 ? 0 : _tourRetour * 8;
    final vues = <({ImageCleCarte cle, Homographie h, double z})>[];
    for (var i = 0; i < math.min(8, n); i++) {
      final k = _cles[(debut + i) % n];
      // Rien ne dit que l'on soit resté près de cette image clé : la place la plus ressemblante, où qu'elle soit.
      final e = _caleur.decalagesPossibles(k.ref, cur, Homographie.identite(), 0.45, nombre: 1).firstOrNull;
      if (e != null) vues.add((cle: k, h: e.h, z: e.ressemblance));
    }
    if (vues.isEmpty) return false;
    vues.sort((x, y) => y.z.compareTo(x.z));
    _tourRetour++;
    final essais = [...vues.take(2), if (vues.length > 2) vues[2 + _tourRetour % math.min(3, vues.length - 2)]];
    ({ImageCleCarte cle, CalageAr c})? best;
    for (final v in essais) {
      final c = _caleur.caler(v.cle.ref, cur, v.h, iterFin: 3);
      if (c.score < scoreRetour || c.recouvrement < 0.35 || c.score <= (best?.c.score ?? 0)) continue;
      final places = _places(v.cle, cur, c.h, nombre: 3, recouvrementMin: 0.35);
      if (places.isEmpty || !_sansAmbiguite(places)) continue;
      best = (cle: v.cle, c: places.first);
    }
    if (best == null) return false;
    // Une place seulement passable : le temps de quelques images, on regarde s'il n'y a pas mieux ailleurs.
    if (best.c.score < math.min(0.90, _scoreHabituel - 0.06) && ++_doutes < 5) return false;
    _ile = best.cle.ile;
    _reference = best.cle;
    _pose = best.c.h * best.cle.monde;
    _score = best.c.score;
    _suivi = true;
    _echecs = 0;
    _perduDepuisMs = null;
    _refTemporelle = null;
    _vx = _vy = _vitesse = 0;
    return true;
  }
}
