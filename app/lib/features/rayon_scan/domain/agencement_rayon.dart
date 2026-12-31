import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../data/ocr_ar_service.dart';
import 'moteur_reconnaissance_locale_ar.dart';
import 'nom_sur_etiquette.dart';
import 'photo_rayon_ar.dart';
import 'rayon_scanne.dart';

/// Une étiquette vue sur une photo : son texte, son étiquette de prix, et la bouteille qui la porte.
///
/// Tous les cadres sont dans le repère de la photo, de `0` à `1`.
class EtiquetteVue {
  /// Le texte de l'étiquette elle-même.
  final Rect cadre;
  final List<LigneOcrAr> lignes;

  /// L'étiquette de prix du rail, en dessous. Elle porte souvent le nom complet du vin, imprimé net.
  final Rect? cadrePrix;
  final List<LigneOcrAr> lignesPrix;

  /// Bouteilles identiques côte à côte, celle-ci comprise.
  final int nbFacings;
  final Rect bouteille;

  const EtiquetteVue({
    required this.cadre,
    required this.lignes,
    required this.bouteille,
    this.cadrePrix,
    this.lignesPrix = const [],
    this.nbFacings = 1,
  });

  /// Un prix sans étiquette lisible au-dessus : une écriture trop ornée, ou une place vide.
  bool get muette => lignes.isEmpty;

  String get texte => [for (final l in lignes) l.texte].join(' ');
  String get textePrix => [for (final l in lignesPrix) l.texte].join(' ');

  /// Ce qu'il faut montrer à qui doit la lire : l'étiquette entière, y compris ce que le téléphone n'a pas su lire (un
  /// blason, un nom trop orné), et son prix s'il est juste dessous. [k] : largeur sur hauteur de la photo.
  Rect aMontrer(double k) {
    final a = 0.14 * cadre.width, l = math.max(cadre.width / 2 + a, 0.57 * bouteille.width);
    final haut = cadre.top - 0.3 * bouteille.width * k;
    final bas = math.max(cadre.bottom + a * k, haut + 1.3 * bouteille.width * k);
    final prix = cadrePrix;
    final r = Rect.fromLTRB(
      cadre.center.dx - l,
      haut,
      cadre.center.dx + l,
      prix?.top ?? math.min(bas, math.max(bouteille.bottom, cadre.bottom)),
    );
    return (prix == null ? r : r.expandToInclude(Rect.fromLTRB(prix.left - a, prix.top, prix.right + a, prix.bottom + a * k)))
        .intersect(const Rect.fromLTRB(0, 0, 1, 1));
  }

  EtiquetteVue avec({Rect? cadrePrix, List<LigneOcrAr>? lignesPrix, int? nbFacings, Rect? bouteille}) => EtiquetteVue(
        cadre: cadre,
        lignes: lignes,
        bouteille: bouteille ?? this.bouteille,
        cadrePrix: cadrePrix ?? this.cadrePrix,
        lignesPrix: lignesPrix ?? this.lignesPrix,
        nbFacings: nbFacings ?? this.nbFacings,
      );
}

/// Range le texte lu sur une photo de rayon : quelles lignes forment une étiquette, quel prix va sous quelle bouteille.
///
/// Rien n'y dépend d'un modèle : des lignes proches et alignées forment une étiquette ; un prix, et ce qui est écrit
/// juste au-dessus de lui en petit, forme une étiquette de rail ; aucune étiquette de bouteille ne traverse un rail.
class AgencementRayon {
  AgencementRayon._();

  static final RegExp _prix = RegExp(
    r'(?:£|€|\$|chf)\s*\d{1,3}(?:[.,]\s?\d{1,2})?|\b\d{1,3}[.,]\s?\d{2}\s*(?:£|€|\$|chf)?(?!\s*%)|\b\d{1,2}\s*€\s*\d{2}\b',
    caseSensitive: false,
  );
  static final RegExp _mentionDeRail = RegExp(
    r'\b(?:per\s+(?:75\s*cl|litre|100\s*ml)|75\s*cl|le\s+litre|any\s+\d|buy\s+\d|save\s+\d|clubcard|nectar|was\s*£|\d\s*(?:for|pour)\s*[£€\d])',
    caseSensitive: false,
  );
  static final RegExp _alphaNum = RegExp(r'[A-Za-zÀ-ÿ0-9]');
  static final RegExp _degre = RegExp(r'\d\s*%|\bvol\b|\balc', caseSensitive: false);

  /// Le lecteur de texte prend souvent un « £ » ou un « € » pour une lettre : « E13.50 », « f8.50 ».
  static final RegExp _symboleMalLu = RegExp(r'(?<![A-Za-zÀ-ÿ0-9])[EeFfLlCct](?=\s?\d{1,3}[.,]\s?\d{2}(?!\d|\s*%))');

  static LigneOcrAr _sansSymboleMalLu(LigneOcrAr l) {
    final t = l.texte.replaceAll(_symboleMalLu, '');
    return t == l.texte
        ? l
        : LigneOcrAr(texte: t, ymin: l.ymin, xmin: l.xmin, ymax: l.ymax, xmax: l.xmax, mots: l.mots);
  }

  static bool _estPrix(String t) => _prix.hasMatch(t) && !_degre.hasMatch(t);

  /// Les lignes de plusieurs tuiles qui se recouvrent, chacune une seule fois.
  ///
  /// Une ligne coupée par le bord d'une tuile est entière dans la voisine : la plus complète reste.
  static List<LigneOcrAr> fusionnerTuiles(Iterable<LigneOcrAr> lignes) {
    final triees = [...lignes]..sort((a, b) => (b.largeur * b.texte.length).compareTo(a.largeur * a.texte.length));
    final out = <LigneOcrAr>[];
    for (final l in triees) {
      final double_ = out.any((g) {
        final iy = math.min(l.ymax, g.ymax) - math.max(l.ymin, g.ymin);
        if (iy < 0.5 * math.min(l.hauteur, g.hauteur)) return false;
        final ix = math.min(l.xmax, g.xmax) - math.max(l.xmin, g.xmin);
        return ix >= 0.5 * l.largeur;
      });
      if (!double_) out.add(l);
    }
    return out;
  }

  /// Le lecteur de texte colle parfois sur une même ligne les mots de deux bouteilles voisines : un grand blanc entre
  /// deux mots les sépare.
  static List<LigneOcrAr> separerMots(LigneOcrAr l, double largeurSurHauteur) {
    if (l.mots.length < 2) return [l];
    final blanc = 1.6 * l.hauteur / largeurSurHauteur;
    final groupes = <List<MotOcrAr>>[[l.mots.first]];
    for (final m in l.mots.skip(1)) {
      if (m.xmin - groupes.last.last.xmax > blanc) groupes.add([]);
      groupes.last.add(m);
    }
    if (groupes.length == 1) return [l];
    return [
      for (final g in groupes)
        LigneOcrAr(
          texte: [for (final m in g) m.texte].join(' '),
          ymin: l.ymin,
          xmin: g.first.xmin,
          ymax: l.ymax,
          xmax: g.last.xmax,
          mots: g,
        ),
    ];
  }

  /// Les étiquettes de la photo, de haut en bas puis de gauche à droite.
  static List<EtiquetteVue> ranger(List<LigneOcrAr> brutes, PhotoRayonAr photo) {
    // Tout se mesure en largeurs de photo, pour que les distances valent la même chose dans les deux sens.
    final k = photo.hauteur / photo.largeur;
    final toutes = [
      for (final b in fusionnerTuiles(brutes))
        for (final l in separerMots(b, 1 / k))
          if (_alphaNum.allMatches(l.texte).length >= 2) _L(_sansSymboleMalLu(l), k),
    ];
    if (toutes.isEmpty) return const [];

    final rails = _railsDePrix(toutes);
    final prises = {for (final r in rails) ...r.lignes};
    final groupes = _grouper([for (final l in toutes) if (!prises.contains(l)) l], rails);
    if (groupes.isEmpty) return const [];

    final largeurs = [for (final g in groupes) if (g.lignes.length >= 2) g.cadre.width]..sort();
    // Une étiquette couvre les quatre cinquièmes d'une bouteille vue de face.
    final w = largeurs.isEmpty ? 0.09 : (largeurs[largeurs.length ~/ 2] * 1.2).clamp(0.03, 0.45);
    _reunirColonnes(groupes, rails, w);
    // Un mot isolé tout petit (« 75cl », un code) n'est pas une étiquette.
    groupes.removeWhere((g) => g.lignes.length == 1 && g.cadre.width < 0.35 * w && g.lignes.first.l.texte.length < 6);

    groupes.sort((a, b) => a.cadre.center.dx.compareTo(b.cadre.center.dx));
    final facings = _facings(groupes, w);
    final out = <EtiquetteVue>[];
    Rect n(Rect r) => Rect.fromLTRB(
          r.left.clamp(0.0, 1.0),
          (r.top / k).clamp(0.0, 1.0),
          r.right.clamp(0.0, 1.0),
          (r.bottom / k).clamp(0.0, 1.0),
        );
    for (final f in facings) {
      final g = f.meilleure;
      final rail = _railDe(f.toutes, rails, w);
      final lb = math.max(w * 0.8, g.cadre.width * 1.2);
      final haut = g.cadre.center.dy - lb * 2.15;
      final bas = math.min(g.cadre.center.dy + lb * 1.45, rail == null ? double.infinity : math.max(rail.cadre.top, g.cadre.bottom));
      out.add(EtiquetteVue(
        cadre: n(g.cadre),
        lignes: [for (final l in g.lignes) l.l]..sort((a, b) => a.centreY.compareTo(b.centreY)),
        bouteille: n(Rect.fromLTRB(g.cadre.center.dx - lb / 2, haut, g.cadre.center.dx + lb / 2, bas)),
        cadrePrix: rail == null ? null : n(rail.cadre),
        lignesPrix: rail == null ? const [] : ([for (final l in rail.lignes) l.l]..sort((a, b) => a.centreY.compareTo(b.centreY))),
        nbFacings: f.toutes.length,
      ));
    }
    for (final r in largeurs.length < 3 ? const <_Groupe>[] : rails) {
      final c = r.cadre;
      final occupee = groupes.any((g) =>
          (g.cadre.center.dx - c.center.dx).abs() < 0.9 * w && g.cadre.top < c.top && c.top - g.cadre.bottom < 2.4 * w);
      if (occupee || c.top < 2.2 * w) continue;
      out.add(EtiquetteVue(
        cadre: n(Rect.fromLTRB(c.center.dx - w * 0.5, c.top - w * 2.1, c.center.dx + w * 0.5, c.top - w * 0.3)),
        lignes: const [],
        bouteille: n(Rect.fromLTRB(c.center.dx - w * 0.5, c.top - w * 3.6, c.center.dx + w * 0.5, c.top)),
        cadrePrix: n(c),
        lignesPrix: [for (final l in r.lignes) l.l]..sort((a, b) => a.centreY.compareTo(b.centreY)),
      ));
    }
    return out..sort((a, b) => a.cadre.top.compareTo(b.cadre.top));
  }

  /// Un prix, et ce qui l'accompagne sur son étiquette de rail.
  static List<_Groupe> _railsDePrix(List<_L> lignes) {
    final graines = [for (final l in lignes) if (_estPrix(l.l.texte)) l]..sort((a, b) => b.h.compareTo(a.h));
    final pris = <_L>{};
    final out = <_Groupe>[];
    for (final p in graines) {
      if (pris.contains(p)) continue;
      final membres = <_L>[p];
      pris.add(p);
      // De proche en proche : une étiquette de rail est petite et serrée, le bas d'une bouteille la sépare du reste.
      for (var i = 0; i < membres.length; i++) {
        final m = membres[i];
        for (final l in lignes) {
          if (pris.contains(l)) continue;
          final ecartY = math.max(l.y0 - m.y1, m.y0 - l.y1);
          final ecartX = math.max(l.x0 - m.x1, m.x0 - l.x1);
          if (ecartY > 0.9 * p.h || ecartX > 0.8 * p.h) continue;
          // Au-dessus du prix, seulement du texte plus petit que lui : le reste est l'étiquette de la bouteille.
          final accompagne = _estPrix(l.l.texte) || _mentionDeRail.hasMatch(l.l.texte) || l.h <= 0.75 * p.h;
          if (!accompagne || (l.cx - p.cx).abs() > 6 * p.h || (l.cy - p.cy).abs() > 3.2 * p.h) continue;
          membres.add(l);
          pris.add(l);
        }
      }
      out.add(_Groupe(membres));
    }
    return out;
  }

  /// Les lignes d'une même étiquette : alignées, et pas trop loin l'une sous l'autre.
  static List<_Groupe> _grouper(List<_L> lignes, List<_Groupe> rails) {
    final n = lignes.length;
    final parent = List<int>.generate(n, (i) => i);
    int racine(int i) {
      while (parent[i] != i) {
        i = parent[i] = parent[parent[i]];
      }
      return i;
    }

    final liens = <({int a, int b, double d})>[];
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        final a = lignes[i], b = lignes[j];
        final large = math.max(a.w, b.w), etroit = math.min(a.w, b.w);
        final commun = math.min(a.x1, b.x1) - math.max(a.x0, b.x0);
        if ((a.cx - b.cx).abs() > 0.35 * large && commun < 0.6 * etroit) continue;
        final haut = a.cy < b.cy ? a : b, bas = a.cy < b.cy ? b : a;
        final ecart = bas.y0 - haut.y1;
        if (ecart > math.max(3.5 * math.min(a.h, b.h), 0.8 * large)) continue;
        if (!_railEntre(rails, a.cadre, b.cadre, large)) liens.add((a: i, b: j, d: math.max(0, ecart) + (a.cx - b.cx).abs() * 0.5));
      }
    }
    liens.sort((x, y) => x.d.compareTo(y.d));
    for (final l in liens) {
      final a = racine(l.a), b = racine(l.b);
      if (a != b) parent[b] = a;
    }
    final par = <int, List<_L>>{};
    for (var i = 0; i < n; i++) {
      (par[racine(i)] ??= []).add(lignes[i]);
    }
    return [for (final g in par.values) _Groupe(g)];
  }

  /// Sur une étagère, il n'y a qu'une bouteille par colonne : le haut et le bas d'une étiquette que sépare un dessin,
  /// ou une collerette, sont à elle.
  static void _reunirColonnes(List<_Groupe> groupes, List<_Groupe> rails, double w) {
    for (var i = 0; i < groupes.length; i++) {
      for (var j = i + 1; j < groupes.length; j++) {
        final a = groupes[i].cadre, b = groupes[j].cadre;
        if ((a.center.dx - b.center.dx).abs() > 0.35 * w) continue;
        final ecart = math.max(a.top, b.top) - math.min(a.bottom, b.bottom);
        if (ecart > 1.6 * w || _railEntre(rails, a, b, w)) continue;
        groupes[i] = _Groupe([...groupes[i].lignes, ...groupes[j].lignes]);
        groupes.removeAt(j);
        j = i;
      }
    }
  }

  /// Entre deux étagères, il y a toujours un rail : une étiquette ne le traverse pas.
  static bool _railEntre(List<_Groupe> rails, Rect a, Rect b, double marge) {
    final haut = a.center.dy < b.center.dy ? a : b, bas = identical(haut, a) ? b : a;
    return rails.any((r) =>
        r.cadre.center.dy > haut.center.dy &&
        r.cadre.center.dy < bas.center.dy &&
        r.cadre.left - marge < haut.center.dx &&
        r.cadre.right + marge > haut.center.dx);
  }

  /// Les bouteilles identiques d'une même rangée ne font qu'un vin ; on montre, parmi celles qui se lisent bien, la plus
  /// proche du centre de la photo : sa bulle ne tombera pas au bord de l'écran.
  ///
  /// [groupes] est rangé de gauche à droite. Une étiquette dont le cépage n'a pas été lu reste à part (c'est peut-être
  /// un autre vin de la même maison), mais n'interrompt pas la suite.
  static List<({_Groupe meilleure, List<_Groupe> toutes})> _facings(List<_Groupe> groupes, double w) {
    final suites = <({List<_Groupe> membres, List<double> fin})>[];
    for (final g in groupes) {
      ({List<_Groupe> membres, List<double> fin})? suite;
      for (final s in suites) {
        if ((s.membres.last.cadre.center.dy - g.cadre.center.dy).abs() >= 0.6 * w) continue;
        if (g.cadre.center.dx - s.fin.last >= 1.7 * w) continue;
        final r = s.membres.map((m) => m.rapport(g)).reduce((a, b) => a.index < b.index ? a : b);
        if (r == RapportDeNoms.semblables) suite ??= s;
        if (r != RapportDeNoms.differents) s.fin.add(g.cadre.center.dx);
      }
      suite == null ? suites.add((membres: [g], fin: [g.cadre.center.dx])) : suite.membres.add(g);
    }
    final out = [for (final s in suites) s.membres];
    return [
      for (final s in out)
        (meilleure: _laPlusCentrale(s), toutes: s),
    ];
  }

  static _Groupe _laPlusCentrale(List<_Groupe> suite) {
    final long = suite.map((g) => g.texte.length).reduce(math.max);
    double loin(_Groupe g) => (g.cadre.center.dx - 0.5).abs();
    return suite.where((g) => g.texte.length * 1.15 >= long).reduce((a, b) => loin(b) < loin(a) ? b : a);
  }

  /// L'étiquette de rail d'un vin : juste en dessous, sinon au début de la suite de bouteilles identiques.
  static _Groupe? _railDe(List<_Groupe> facings, List<_Groupe> rails, double w) {
    _Groupe? best;
    var score = double.infinity;
    for (final r in rails) {
      for (final g in facings) {
        final dy = r.cadre.top - g.cadre.bottom;
        if (dy < -0.1 * w || dy > 2.2 * w) continue;
        final dx = (r.cadre.center.dx - g.cadre.center.dx).abs();
        // À gauche, le rail peut commencer avant la bouteille ; à droite, il est déjà celui de la voisine.
        final permis = r.cadre.center.dx <= g.cadre.center.dx ? 1.1 * w : 0.75 * w;
        if (dx > permis) continue;
        final s = dy + 1.4 * dx;
        if (s < score) {
          score = s;
          best = r;
        }
      }
    }
    return best;
  }
}

/// La même étiquette, dans la forme qu'attendent la reconnaissance locale et la voie texte du serveur.
extension ColonneDeLEtiquette on EtiquetteVue {
  ColonneOcrBouteille versColonne(PhotoRayonAr photo) => MoteurReconnaissanceLocaleAr.colonneDepuisEtiquette(
        boite: photo.boiteVersVue(bouteille),
        lignes: lignes,
        lignesPrix: lignesPrix,
      );

  /// Le centre de l'étiquette, dans la vue de la photo : c'est là que la bulle se pose.
  Offset centreDansLaVue(PhotoRayonAr photo) => photo.versVue(cadre.center);
  BoiteBouteille boiteDansLaVue(PhotoRayonAr photo) => photo.boiteVersVue(bouteille);
}

class _L {
  final LigneOcrAr l;
  final double x0, y0, x1, y1;
  _L(this.l, double k)
      : x0 = l.xmin,
        x1 = l.xmax,
        y0 = l.ymin * k,
        y1 = l.ymax * k;
  Rect get cadre => Rect.fromLTRB(x0, y0, x1, y1);
  double get w => x1 - x0;
  double get h => y1 - y0;
  double get cx => (x0 + x1) / 2;
  double get cy => (y0 + y1) / 2;
}

class _Groupe {
  final List<_L> lignes;
  final Rect cadre;
  _Groupe(this.lignes)
      : cadre = lignes.map((l) => l.cadre).reduce((a, b) => a.expandToInclude(b));
  late final String texte = ([...lignes]..sort((a, b) => a.cy.compareTo(b.cy))).map((l) => l.l.texte).join(' ');
  late final MotsDuVin _mots = MotsDuVin(MotsDuVin.normaliser(texte));

  RapportDeNoms rapport(_Groupe g) => MoteurReconnaissanceLocaleAr.similariteTrigrammes(texte, g.texte) < 0.6
      ? RapportDeNoms.differents
      : _mots.rapport(g._mots);
}
