import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../data/ocr_ar_service.dart';
import 'identite_bouteille_ar.dart';
import 'moteur_reconnaissance_locale_ar.dart';
import 'nom_sur_etiquette.dart';
import 'photo_rayon_ar.dart';
import 'prix_de_rail.dart';
import 'rayon_scanne.dart';

/// Une étiquette vue sur une photo : son texte, son étiquette de prix, et la bouteille qui la porte.
///
/// Tous les cadres sont dans le repère de la photo, de `0` à `1`.
class EtiquetteVue {
  /// Le texte de l'étiquette elle-même.
  final Rect cadre;
  final List<LigneOcrAr> lignes;

  /// L'étiquette de prix du rail, d'ordinaire en dessous. Elle porte souvent le nom complet du vin, imprimé net.
  final Rect? cadrePrix;
  final List<LigneOcrAr> lignesPrix;

  /// Ce que dit l'étiquette de prix, quand on a su la lire.
  final PrixDuRail? prix;

  /// L'étiquette de prix nomme clairement un autre vin : une bouteille reposée au mauvais endroit, peut-être.
  final bool autreVin;

  /// Le milieu de l'étiquette de chaque bouteille identique, celle-ci comprise.
  final List<Offset> places;
  final Rect bouteille;

  const EtiquetteVue({
    required this.cadre,
    required this.lignes,
    required this.bouteille,
    this.cadrePrix,
    this.lignesPrix = const [],
    this.prix,
    this.autreVin = false,
    this.places = const [],
  });

  /// Bouteilles identiques côte à côte, celle-ci comprise.
  int get nbFacings => math.max(1, places.length);

  /// Un prix sans étiquette lisible au-dessus : une écriture trop ornée, ou une place vide.
  bool get muette => lignes.isEmpty;

  String get texte => [for (final l in lignes) l.texte].join(' ');
  String get textePrix => [for (final l in lignesPrix) l.texte].join(' ');

  /// Ce qu'il faut montrer à qui doit la lire : l'étiquette entière, y compris ce que le téléphone n'a pas su lire (un
  /// blason, un nom trop orné), et son prix s'il est juste dessous. [k] : largeur sur hauteur de la photo.
  Rect aMontrer(double k) {
    final a = 0.14 * cadre.width, b = bouteille, h = b.width * k;
    // Le téléphone n'a parfois lu que le bas de l'étiquette : la maison est écrite au-dessus.
    final haut = math.min(cadre.top - 0.3 * h, cadre.bottom - 1.1 * h);
    final bas = math.max(cadre.bottom + a * k, cadre.top + h);
    // Un prix accroché au-dessus est loin de l'étiquette : tout le goulot serait entre les deux.
    final prix = cadrePrix != null && cadrePrix!.top > cadre.center.dy ? cadrePrix : null;
    final r = Rect.fromLTRB(
      math.min(cadre.left - a, b.left - 0.07 * b.width),
      haut,
      math.max(cadre.right + a, b.right + 0.07 * b.width),
      prix == null ? math.min(bas, math.max(b.bottom, cadre.bottom)) : math.max(prix.top, cadre.bottom),
    );
    return (prix == null ? r : r.expandToInclude(Rect.fromLTRB(prix.left - a, prix.top, prix.right + a, prix.bottom + a * k)))
        .intersect(const Rect.fromLTRB(0, 0, 1, 1));
  }
}

/// Où un magasin accroche-t-il ses étiquettes de prix ?
///
/// Presque partout sous la bouteille. Chez Lidl, au-dessus : elles pendent de l'étagère supérieure, et celle qu'on lit
/// sous une bouteille est celle du vin d'en bas. Rien ne le dit que les noms, écrits des deux côtés.
enum SensDesPrix { dessous, dessus }

/// Les étiquettes d'une photo, et où ce magasin accroche ses prix si elle le dit.
typedef RayonRange = ({List<EtiquetteVue> etiquettes, SensDesPrix? sens});

/// Range le texte lu sur une photo de rayon : quelles lignes forment une étiquette, quel prix va sous quelle bouteille.
///
/// On part de ce qui se reconnaît à coup sûr, les étiquettes de prix : elles disent où passent les étagères. Entre deux
/// étagères, il n'y a qu'une bouteille par colonne, et la distance entre deux bouteilles identiques donne la largeur
/// des colonnes. Le reste (antivols, fiches de dégustation, écriteaux) n'est pas une étiquette.
class AgencementRayon {
  AgencementRayon._();

  static final RegExp _alphaNum = RegExp(r'[A-Za-zÀ-ÿ0-9]');
  static final RegExp _degre = RegExp(r'\d\s*%|\bvol\b|\balc', caseSensitive: false);

  // ── Les lignes ────────────────────────────────────────────────────────────────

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
    final blanc = 1.6 * l.hauteur / largeurSurHauteur;
    return _couper(l, (i) => l.mots[i].xmin - l.mots[i - 1].xmax > blanc);
  }

  static List<LigneOcrAr> _couper(LigneOcrAr l, bool Function(int mot) avant) {
    final groupes = <List<MotOcrAr>>[];
    for (var i = 0; i < l.mots.length; i++) {
      if (i == 0 || avant(i)) groupes.add([]);
      groupes.last.add(l.mots[i]);
    }
    return groupes.length < 2 ? [l] : [for (final g in groupes) _ligne(l, g)];
  }

  static LigneOcrAr _ligne(LigneOcrAr l, List<MotOcrAr> mots) => LigneOcrAr(
        texte: [for (final m in mots) m.texte].join(' '),
        ymin: l.ymin,
        xmin: mots.first.xmin,
        ymax: l.ymax,
        xmax: mots.last.xmax,
        mots: mots,
      );

  static final RegExp _promo = RegExp(r'^(?:s?[as]?ve|only|was|now)$', caseSensitive: false);

  /// Une étiquette de prix posée devant les bouteilles se lit d'un trait avec elles : « POUILLY- Save £5 £28.60
  /// VINZELLES ». Ce qui précède « Save » et ce qui suit le prix sont sur les bouteilles.
  static List<LigneOcrAr> _detacherLePrix(LigneOcrAr l) {
    if (l.mots.length < 2) return [l];
    final montants = Montant.dans(l.texte).where((m) => m.symbole && !_degre.hasMatch(l.texte));
    var debut = -1, fin = -1, c = 0;
    for (var i = 0; i < l.mots.length; i++) {
      final a = l.texte.indexOf(l.mots[i].texte, c);
      if (a < 0) return [l];
      c = a + l.mots[i].texte.length;
      if (debut < 0 && _promo.hasMatch(l.mots[i].texte)) debut = i;
      if (montants.any((m) => m.debut < c && m.fin > a)) fin = i;
    }
    if (fin < 0 && debut < 0) return [l];
    bool nomme(Iterable<MotOcrAr> mots) => mots.any((m) => RegExp('[A-Za-zÀ-ÿ]{3}').hasMatch(m.texte));
    final coupeAvant = debut > 0 && nomme(l.mots.take(debut));
    final coupeApres = fin >= 0 && nomme(l.mots.skip(fin + 1)) && !_mention.hasMatch(l.texte);
    return _couper(l, (i) => coupeAvant && i == debut || coupeApres && i == fin + 1);
  }

  static final RegExp _mention = RegExp(
    r'\b(?:per\s+(?:75\s*cl|litre|100\s*ml)|75\s*cl|le\s+litre|any\s+\d|buy\s+\d|save\s+\d|clubcard|nectar|each|bodied|off)\b',
    caseSensitive: false,
  );

  // ── Ranger ────────────────────────────────────────────────────────────────────

  /// Les étiquettes de la photo, de haut en bas puis de gauche à droite.
  static List<EtiquetteVue> ranger(List<LigneOcrAr> brutes, PhotoRayonAr photo) => lire(brutes, photo).etiquettes;

  /// Les mêmes, et où ce magasin accroche ses prix si la photo le dit. [sens] : ce qu'ont dit les photos d'avant.
  static RayonRange lire(
    List<LigneOcrAr> brutes,
    PhotoRayonAr photo, {
    SensDesPrix? sens,
  }) {
    // Tout se mesure en largeurs de photo, pour que les distances valent la même chose dans les deux sens.
    final k = photo.hauteur / photo.largeur;
    final morceaux = [
      for (final b in brutes)
        for (final m in separerMots(b, 1 / k))
          for (final l in _detacherLePrix(m))
            if (l.xmax > l.xmin && l.ymax > l.ymin && _alphaNum.allMatches(l.texte).length >= 2) l,
    ];
    final toutes = [
      for (final l in fusionnerTuiles(morceaux))
        if (_L(l, k) case final x when !_estUnDecor(x)) x,
    ];
    if (toutes.isEmpty) return (etiquettes: const [], sens: null);

    final p = _pas(toutes);
    final (:rails, :larges) = _etiquettesDePrix(toutes, p);
    for (final l in morceaux) {
      if (_L(l, k) case final x when x.montants.isNotEmpty) {
        rails.where((r) => r.cadre.inflate(0.02 * p).contains(x.cadre.center)).firstOrNull?.lectures.add(x);
      }
    }
    final r = _Rangement(toutes, rails, p, k, larges);
    return (etiquettes: r.etiquettes(sens), sens: r.sensLu);
  }

  /// L'antivol, l'onglet « France » écrit debout.
  static bool _estUnDecor(_L l) {
    if (l.h > 1.5 * l.w && l.l.texte.length >= 4) return true;
    final t = l.norme;
    return t.length >= 3 && t.length <= 6 && !t.contains(' ') &&
        (const {'arm', 'larm', 'alar'}.contains(t) || IdentiteBouteilleAr.distanceEditionAuPlus1(t, 'alarm'));
  }

  // ── L'échelle ─────────────────────────────────────────────────────────────────

  /// La distance entre deux bouteilles voisines. Un rayon montre presque toujours deux fois le même vin côte à côte :
  /// le même mot, à la même hauteur, une bouteille plus loin. À défaut, la largeur des étiquettes la donne.
  static double _pas(List<_L> lignes) {
    final mots = [
      for (final l in lignes)
        if (l.montants.isEmpty && l.norme.replaceAll(' ', '').length >= 4 && !_mention.hasMatch(l.l.texte) && !_Ecriteau.titre(l)) l,
    ]..sort((a, b) => a.cx.compareTo(b.cx));
    final ecarts = <({double d, double poids})>[];
    for (var i = 0; i < mots.length; i++) {
      for (var j = i + 1; j < mots.length; j++) {
        final a = mots[i], b = mots[j], d = b.cx - a.cx, large = math.max(a.w, b.w);
        if (d > 0.5) break;
        if (d < 0.95 * large || d > 8 * large || (a.cy - b.cy).abs() > 0.25 * d + 0.3 * a.h) continue;
        if (math.min(a.h, b.h) < 0.55 * math.max(a.h, b.h)) continue;
        final s = a.norme == b.norme ? 1.0 : a.ressemblance(b);
        if (s >= 0.45) ecarts.add((d: d, poids: s * math.min(1, large / (0.5 * d))));
      }
    }
    final etiquettes = [for (final g in _grouper(lignes)) if (g.length >= 2) _cadre(g)];
    final secours = etiquettes.isEmpty ? 0.09 : _pasDesEtiquettes(etiquettes).clamp(0.03, 0.45);
    if (ecarts.isEmpty) return secours;
    ecarts.sort((a, b) => a.d.compareTo(b.d));
    double soutien(double d) => ecarts.where((e) => (e.d - d).abs() < 0.12 * d).fold(0, (s, e) => s + e.poids);
    final meilleur = ecarts.map((e) => soutien(e.d)).reduce(math.max);
    if (meilleur < 1.6) return secours;
    final d = ecarts.firstWhere((e) => soutien(e.d) >= 0.55 * meilleur).d;
    final autour = ecarts.where((e) => (e.d - d).abs() < 0.14 * d);
    final pas = autour.fold(0.0, (s, e) => s + e.d * e.poids) / autour.fold(0.0, (s, e) => s + e.poids);
    return pas.clamp(0.03, 0.6);
  }

  /// Une étiquette couvre les quatre cinquièmes d'une bouteille vue de face, mais un nom court n'en remplit que la
  /// moitié : les deux étiquettes les plus proches disent alors jusqu'où va une bouteille.
  static double _pasDesEtiquettes(List<Rect> etiquettes) {
    final largeurs = [for (final e in etiquettes) e.width]..sort();
    final texte = largeurs[largeurs.length ~/ 2] * 1.2;
    var pres = double.infinity;
    for (final a in etiquettes) {
      for (final b in etiquettes) {
        final d = b.center - a.center;
        if (d.dy.abs() > 0.5 * math.max(a.height, b.height) || d.dx < 0.95 * math.max(a.width, b.width)) continue;
        pres = math.min(pres, d.dx);
      }
    }
    return pres.isFinite ? pres.clamp(texte, 1.8 * texte) : texte;
  }

  /// Les lignes d'une même étiquette, sans rien savoir de l'échelle : alignées, et pas trop loin l'une sous l'autre.
  static List<List<_L>> _grouper(List<_L> lignes) {
    final n = lignes.length;
    final parent = List<int>.generate(n, (i) => i);
    int racine(int i) {
      while (parent[i] != i) {
        i = parent[i] = parent[parent[i]];
      }
      return i;
    }

    for (var i = 0; i < n; i++) {
      if (lignes[i].montants.isNotEmpty) continue;
      for (var j = i + 1; j < n; j++) {
        final a = lignes[i], b = lignes[j];
        if (b.montants.isNotEmpty) continue;
        final large = math.max(a.w, b.w), etroit = math.min(a.w, b.w);
        final commun = math.min(a.x1, b.x1) - math.max(a.x0, b.x0);
        if ((a.cx - b.cx).abs() > 0.35 * large && commun < 0.6 * etroit) continue;
        final ecart = math.max(a.y0, b.y0) - math.min(a.y1, b.y1);
        if (ecart > math.max(3.5 * math.min(a.h, b.h), 0.8 * large)) continue;
        parent[racine(j)] = racine(i);
      }
    }
    final par = <int, List<_L>>{};
    for (var i = 0; i < n; i++) {
      (par[racine(i)] ??= []).add(lignes[i]);
    }
    return par.values.toList();
  }

  static Rect _cadre(Iterable<_L> lignes) => lignes.map((l) => l.cadre).reduce((a, b) => a.expandToInclude(b));

  // ── Les étiquettes de prix ────────────────────────────────────────────────────

  /// Un prix ou un « Save £3 », et ce qui l'accompagne : une étiquette de rail fait à peu près la largeur d'une
  /// bouteille, et ses lignes sont serrées.
  ///
  /// [larges] : une seule étiquette pour toute une rangée du même vin, deux fois plus large qu'une bouteille.
  static ({List<_Rail> rails, bool larges}) _etiquettesDePrix(List<_L> lignes, double p) {
    final rails = <_Rail>[];
    final prix = lignes.where((l) => l.estUnPrix).toList()..sort((a, b) => b.h.compareTo(a.h));
    for (final l in prix) {
      final r = rails.where((r) => r.accueille(l, p, prix: true)).firstOrNull;
      r == null ? rails.add(_Rail(l)) : r.ajouter(l);
    }
    final promos = lignes.where((l) => l.estUnePromo && !l.estUnPrix);
    for (final l in promos) {
      _Rail? pres;
      for (final r in rails) {
        if (r.accueille(l, p) && (pres == null || r.distance(l) < pres.distance(l))) pres = r;
      }
      pres == null ? rails.add(_Rail(l)) : pres.ajouter(l);
    }
    final reste = lignes.where((l) => !l.estUnPrix && !l.estUnePromo).toList();
    void rattacher(bool Function(_Rail, _L) va) {
      for (var ajoutes = true; ajoutes;) {
        ajoutes = false;
        for (final l in reste) {
          if (l.prise) continue;
          _Rail? pres;
          for (final r in rails) {
            if (va(r, l) && (pres == null || r.distance(l) < pres.distance(l))) pres = r;
          }
          if (pres == null) continue;
          pres.ajouter(l);
          l.prise = true;
          ajoutes = true;
        }
      }
    }

    rattacher((r, l) => r.accompagne(l, p));
    // Des prix presque tous sans nom : une étiquette pour trois bouteilles, deux fois plus large, le nom loin à gauche.
    final avant = rails.where((r) => r.nomme).length;
    if (rails.length < 2 || avant * 3 > rails.length) return (rails: rails, larges: false);
    rattacher((r, l) => r.accompagneDeLoin(l, p));
    return (rails: rails, larges: rails.where((r) => r.nomme).length >= avant + 2);
  }
}

/// Une étiquette de prix du rail.
class _Rail {
  final List<_L> lignes = [];

  /// Toutes les lectures de ses montants, une par tuile.
  final List<_L> lectures = [];

  /// Le nom écrit en tête de la fiche de dégustation posée dessous.
  _L? titre;
  late Rect cadre;
  double h = 0;

  /// Le bord gauche est connu : « Save £3 » commence l'étiquette.
  bool bordGauche = false;

  _Rail(_L l) {
    cadre = l.cadre;
    ajouter(l);
  }

  /// Une étiquette de prix illisible, dont le nom est écrit sur la fiche d'en dessous.
  _Rail.sansPrix(_L this.titre, this.cadre);

  void ajouter(_L l) {
    lignes.add(l);
    cadre = cadre.expandToInclude(l.cadre);
    if (l.estUnPrix || l.estUnePromo) h = math.max(h, l.h);
    bordGauche = bordGauche || l.promo;
  }

  late final _L? _prix = lignes.where((l) => l.estUnPrix).firstOrNull;
  Rect? get prix => _prix?.cadre;

  /// Un nombre tout seul n'est pas forcément un prix : il faut autre chose avec lui.
  bool get solide =>
      lignes.length >= 2 ||
      lignes.any((l) => l.estUnePromo || l.l.texte.contains(RegExp('[£€]')) || l.montants.any((m) => m.chiffres.length >= 3));

  /// Le milieu de l'étiquette : quand seul le prix est lu, il en occupe la droite.
  double centre(double p) => cadre.width > 0.6 * p
      ? cadre.center.dx
      : bordGauche
          ? cadre.left + 0.45 * p
          : cadre.center.dx - 0.15 * p;

  double distance(_L l) => (l.cadre.center - cadre.center).distance;

  /// Les mots du nom écrit sur l'étiquette de prix.
  late final Set<String> mots = {
    for (final l in [...lignes, if (titre case final t?) t])
      for (final m in _Bouteille.enLettres(l.norme).split(' '))
        if (m.length >= 4 && !RegExp(r'\d').hasMatch(m) && !_duRail.contains(m)) m,
  };
  late final MotsDuVin nom = MotsDuVin([
    for (final l in [...lignes, if (titre case final t?) t]) if (l.montants.isEmpty) l.norme,
  ].join(' '));
  late final Set<String> propres = MotsDuVin(mots.join(' ')).propres;
  static const Set<String> _duRail = {'save', 'only', 'bodied', 'medium', 'full', 'light', 'litre', '75cl', 'price'};

  /// Un autre montant de la même étiquette : l'ancien prix, dessous, ou la réduction, à côté.
  bool accueille(_L l, double p, {bool prix = false}) {
    final u = cadre.expandToInclude(l.cadre);
    if (u.width > 1.25 * p || (l.cy - cadre.center.dy).abs() > 0.55 * p) return false;
    // Deux prix côte à côte sont deux étiquettes, sauf après « Only £10 ».
    if (!prix) return true;
    if (u.width < 1.1 * p && (l.promo || lignes.any((m) => m.promo || m.montants.any((a) => l.montants.any((b) => a.chiffres == b.chiffres))))) return true;
    final commun = math.min(l.x1, cadre.right) - math.max(l.x0, cadre.left);
    return commun > 0.3 * math.min(l.w, cadre.width);
  }

  /// Le nom du vin est écrit sur l'étiquette.
  bool get nomme => lignes.any((l) => l.montants.isEmpty && RegExp('[A-Za-zÀ-ÿ]{4}').hasMatch(l.l.texte));

  /// Le nom, en petit, sur une étiquette large : à gauche du prix et à sa hauteur. Mesuré : de 0,1 à 0,62 fois la hauteur
  /// du prix ; rien d'autre avant 0,81.
  bool accompagneDeLoin(_L l, double p) {
    final c = prix;
    if (c == null || l.h > 0.66 * c.height || l.x1 > c.left + 0.1 * p || cadre.right - l.x0 > 2.9 * p) return false;
    return (l.cy - c.center.dy).abs() < 0.95 * c.height && c.left - l.x1 < 1.15 * p;
  }

  /// Une ligne de texte de cette étiquette : le nom du vin, sa description, le prix au litre.
  bool accompagne(_L l, double p) {
    if (l.h > 1.25 * h) return false;
    final u = cadre.expandToInclude(l.cadre);
    if (u.width > 1.3 * p || u.height > 1.05 * p) return false;
    if (bordGauche && l.x0 < cadre.left - 0.12 * p) return false;
    final c = prix;
    // Passé le prix, seulement de petites lignes : le reste est écrit sur la bouteille d'à côté.
    if (c != null && l.x0 > c.right - 0.05 * p && l.h > 0.6 * h) return false;
    // Au-dessus du prix, pareil.
    if (l.y1 < cadre.top + 0.3 * l.h && (l.h > 0.8 * h || cadre.top - l.y1 > math.min(0.9 * h, 0.12 * p))) return false;
    return lignes.any((m) {
      final ecartY = math.max(l.y0 - m.y1, m.y0 - l.y1), ecartX = math.max(l.x0 - m.x1, m.x0 - l.x1);
      if (ecartY > math.max(0.9 * h, 0.13 * p)) return false;
      return ecartX < 0.15 * p || identical(m, _prix) && l.cx < m.cx && ecartX < 0.6 * p;
    });
  }
}

/// Les mots des fiches de dégustation et des écriteaux du magasin : du texte, mais pas une bouteille.
class _Ecriteau {
  _Ecriteau._();
  static const _titres = ['grape varieties', 'tasting notes', 'region of origin'];
  static const _phrases = [
    'please drink responsibly', 'discover exciting new', 'best served lightly chilled', 'buyers choice',
    'beaujolais nouveau it s here', 'gone for now', 'you won t find in our shops', 'delivery to your store or door',
  ];
  static final RegExp _duMagasin = RegExp(
    r'shopli|arrested|jailed|under 25|challenge 25|look under|offended|proof of age|restricted product|cctv|'
    r'drink respons|drinkaware|wine buyer|vente interdite|mineurs|moderation|stocks disponibles|'
    r'our shops|your store|out of stock|cellar ?c?om\b|'
    // « Buyer's choice », coupé par le bord de la photo.
    r'^(?:u?y?e)?r s choice\b',
  );

  static List<Set<String>> _prets(List<String> t) => [for (final x in t) MoteurReconnaissanceLocaleAr.trigrammes(x)];
  static final _titresPrets = _prets(_titres), _phrasesPretes = _prets(_phrases);

  static bool _proche(_L l, List<Set<String>> de) =>
      l.norme.length >= 8 && de.any((t) => MoteurReconnaissanceLocaleAr.similariteDesTrigrammes(l.trigrammes, t) >= 0.4);
  static bool titre(_L l) => _proche(l, _titresPrets);
  static bool duMagasin(_L l) => _duMagasin.hasMatch(l.norme) || _proche(l, _phrasesPretes);
}

/// Une étagère : la droite où s'alignent ses étiquettes de prix.
class _Etagere {
  /// De gauche à droite.
  final List<_Rail> rails;
  final double a, b, p;

  /// Des panneaux accrochés au mur, derrière la rangée du haut : bien plus grands que des étiquettes de rail, et les
  /// bouteilles commencent juste dessous.
  bool auMur = false;
  _Etagere(this.rails, this.a, this.b, this.p);

  void accueillir(List<_Rail> s) => rails
    ..addAll(s)
    ..sort((a, b) => a.cadre.left.compareTo(b.cadre.left));

  /// Le haut de ses étiquettes de prix, à cet endroit.
  double haut(double x) => a + b * x;

  /// L'étagère passe-t-elle par là ? Une étiquette isolée ne dit rien de plus loin.
  bool couvre(double x) {
    final m = (rails.length < 2 ? (rails.first.lignes.length < 2 ? 0.8 : 2.0) : 3.0) * p;
    return x > rails.first.cadre.left - m && x < rails.last.cadre.right + m;
  }
}

/// Les bouteilles, étagère par étagère et colonne par colonne.
class _Rangement {
  final List<_L> toutes;
  final List<_Rail> rails;
  final double p, k;

  /// Une étiquette de prix pour plusieurs bouteilles : seul le nom dit lesquelles.
  final bool larges;
  _Rangement(this.toutes, this.rails, this.p, this.k, this.larges);

  late final List<_Etagere> etageres;

  /// Ce que cette photo dit, à elle seule, de la place des prix dans ce magasin.
  SensDesPrix? sensLu;
  SensDesPrix _sens = SensDesPrix.dessous;

  List<EtiquetteVue> etiquettes(SensDesPrix? dAvant) {
    etageres = _etageres();
    final lignes = _etiquettesDeBouteille();
    final bandes = <int, List<_L>>{};
    for (final l in lignes) {
      (bandes[_bande(l)] ??= []).add(l);
    }
    final parBande = {
      for (final b in bandes.entries) b.key: [for (final c in _colonnes(b.value)) ..._bouteillesDe(c)],
    };
    final bouteilles = [for (final b in parBande.values) ...b];
    for (final b in parBande.entries) {
      if (b.key >= etageres.length) continue;
      for (final x in b.value) {
        x.etagere = etageres[b.key];
      }
    }
    final dessous = _prixSelon(SensDesPrix.dessous, parBande), dessus = _prixSelon(SensDesPrix.dessus, parBande);
    final ecart = _nomsRetrouves(dessus) - _nomsRetrouves(dessous);
    sensLu = ecart >= 1 ? SensDesPrix.dessus : ecart <= -1 ? SensDesPrix.dessous : null;
    _sens = sensLu ?? dAvant ?? SensDesPrix.dessous;
    (_sens == SensDesPrix.dessus ? dessus : dessous).forEach((b, r) => b.rail = r);
    _hauteurs = _hauteursDesEtiquettes(bouteilles);
    final vins = [for (final b in parBande.values) ..._facings(b)];
    final niveau = _niveau();
    return [
      for (final v in vins)
        if (_compte(v)) _vue(v, niveau),
      ..._muettes(bouteilles, niveau),
    ]..sort((a, b) => a.cadre.top.compareTo(b.cadre.top));
  }

  Map<_Bouteille, _Rail> _prixSelon(SensDesPrix sens, Map<int, List<_Bouteille>> parBande) => {
        for (final MapEntry(key: i, value: bande) in parBande.entries)
          if (sens == SensDesPrix.dessus ? i - 1 : i case final e when e >= 0 && e < etageres.length)
            ..._donnerLesPrix(bande, etageres[e], sens),
      };

  /// Combien de bouteilles portent le nom écrit sur l'étiquette de prix qu'on leur donne. Un vin compte une fois, quel
  /// que soit son nombre de bouteilles.
  static double _nomsRetrouves(Map<_Bouteille, _Rail> prix) {
    final par = <_Rail, double>{};
    prix.forEach((b, r) => par.update(r, (x) => math.max(x, b.accord(r)), ifAbsent: () => b.accord(r)));
    return par.values.fold(0, (s, x) => s + (x >= 0.35 ? x : 0));
  }

  /// Une étiquette dont on n'a lu qu'un mot ou une année ne vaut qu'avec son étiquette de prix.
  static bool _compte(List<_Bouteille> v) =>
      v.any((b) => b.rail != null || b.lignes.length >= 2 || b.noms.length >= 2);

  // ── Les étagères ──────────────────────────────────────────────────────────────

  List<_Etagere> _etageres() {
    final tries = [...rails]..sort((a, b) => a.cadre.left.compareTo(b.cadre.left));
    final suites = <List<_Rail>>[];
    for (final r in tries) {
      List<_Rail>? s;
      var moins = double.infinity;
      for (final x in suites) {
        final d = r.cadre.center.dx - x.last.cadre.center.dx, e = (r.cadre.top - x.last.cadre.top).abs();
        if (e < 0.3 * p + 0.2 * d && e < moins) {
          moins = e;
          s = x;
        }
      }
      s == null ? suites.add([r]) : s.add(r);
    }
    for (final s in suites.where((s) => !s.any((r) => r.solide))) {
      rails.removeWhere(s.contains);
    }
    suites.removeWhere((s) => !s.any((r) => r.solide));
    // La pente d'une étagère : la médiane entre toutes ses étiquettes, pour qu'une étiquette de travers n'y change rien.
    double mediane(List<double> v) => (v..sort())[v.length ~/ 2];
    double? pente(List<_Rail> s) {
      final v = [
        for (var i = 0; i < s.length; i++)
          for (var j = i + 1; j < s.length; j++)
            if (s[j].cadre.center.dx - s[i].cadre.center.dx case final dx when dx > 2 * p) (s[j].cadre.top - s[i].cadre.top) / dx,
      ];
      return v.isEmpty ? null : mediane(v);
    }

    suites.sort((a, b) => b.length.compareTo(a.length));
    final pentes = [for (final s in suites) if (pente(s) case final b?) b];
    final commune = pentes.isEmpty ? 0.0 : mediane(pentes);
    final out = <_Etagere>[];
    for (final s in suites) {
      final b = pente(s) ?? commune, a = mediane([for (final r in s) r.cadre.top - b * r.cadre.center.dx]);
      // Deux étagères ne se touchent pas : une étiquette plus basse que les autres est sur la même.
      final meme = out.where((e) => s.every((r) => (r.cadre.top - e.haut(r.cadre.center.dx)).abs() < 1.5 * p)).firstOrNull;
      meme == null ? out.add(_Etagere(s, a, b, p)) : meme.accueillir(s);
    }
    out.sort((x, y) => x.haut(0.5).compareTo(y.haut(0.5)));
    if (larges && out.length >= 2) {
      final hauteurs = [for (final e in out.skip(1)) for (final r in e.rails) if (r.prix != null) r.h];
      final premiers = [for (final r in out.first.rails) if (r.prix != null) r.h];
      if (hauteurs.isNotEmpty && premiers.isNotEmpty) out.first.auMur = mediane(premiers) > 1.3 * mediane(hauteurs);
    }
    return out;
  }

  /// Le numéro de l'étagère où se trouve la bouteille qui porte [l] : celle du premier rail au-dessous.
  int _bande(_L l) => etageres.where((e) => e.haut(l.cx) + 0.4 * p < l.cy).length;

  // ── Ce qui n'est pas une étiquette ────────────────────────────────────────────

  /// Les lignes qui sont sur des bouteilles : ni sur une étiquette de prix, ni sur une fiche, ni sur un écriteau.
  List<_L> _etiquettesDeBouteille() {
    final prises = {for (final r in rails) ...r.lignes};
    var libres = [for (final l in toutes) if (!prises.contains(l)) l];

    if (larges) libres = _leLongDesEtageres(libres);
    final ecartees = <_L>{}, fiches = <_L>{};
    for (final l in libres) {
      // Les petites lignes de l'étiquette de prix : un code, « Medium bodied », le prix au litre.
      if (rails.any((r) =>
          l.h < 0.7 * r.h &&
          Rect.fromLTRB(r.cadre.left - 0.1 * p, r.cadre.top, math.max(r.cadre.right, r.cadre.left + 1.1 * p), r.cadre.top + 0.7 * p)
              .contains(l.cadre.center))) {
        ecartees.add(l);
        continue;
      }
      // Sous une étiquette de prix vient le bois de l'étagère, puis le haut des bouteilles d'en dessous. Une étiquette
      // de bouteille commence bien plus bas (mesuré : jamais à moins de 1,9 largeur de bouteille).
      for (final e in etageres) {
        if (e.auMur) continue;
        final dy = (l.y0 - e.haut(l.cx)) / p;
        if (dy > 0.35 && dy < 1.85 && e.couvre(l.cx)) {
          fiches.add(l);
          break;
        }
      }
      if (_Ecriteau.titre(l)) fiches.add(l);
      if (l.phrase || _Ecriteau.duMagasin(l)) ecartees.add(l);
    }
    _lireLesFiches(fiches, libres);
    for (final e in etageres) {
      final (:dessus, :devant) = _autourDe(e, libres);
      if (dessus < 6 || devant >= dessus) continue;
      // Les étiquettes de prix pendent sous les bouteilles, et non devant : presque rien d'écrit à leur hauteur.
      final dessous = devant * 4 < dessus;
      for (final l in libres) {
        final dy = (l.cy - e.haut(l.cx)) / p;
        if (dy < -0.12 || dy > 0.4 || !e.couvre(l.cx) || ecartees.contains(l) || fiches.contains(l)) continue;
        if (!dessous && !_detacheeDuDessus(l, libres, e)) continue;
        ecartees.add(l);
        // Assez loin des autres, c'est une étiquette de prix dont le prix n'a pas été lu.
        if (l.w < 1.1 * p && l.h < 0.2 * p && l.norme.length >= 6 && e.rails.every((r) => (r.centre(p) - l.cx).abs() > 0.95 * p)) {
          final neuf = _Rail(l);
          e.accueillir([neuf]);
          rails.add(neuf);
        }
      }
    }

    // Le reste d'une fiche ou d'un écriteau : ce qui touche ce qu'on vient d'écarter, dans la même écriture.
    final bord = [...fiches, ...ecartees];
    final reste = {...libres}..removeAll(bord);
    final gros = {for (final l in ecartees) if (_Ecriteau.duMagasin(l)) l};
    for (var i = 0; i < bord.length; i++) {
      final m = bord[i], zone = m.cadre.inflate(0.22 * p), ecriteau = gros.contains(m);
      final voisins = [
        for (final l in reste)
          if (zone.overlaps(l.cadre) && l.h < 1.6 * m.h && (ecriteau || l.h < 0.14 * p)) l,
      ];
      if (ecriteau) gros.addAll(voisins);
      bord.addAll(voisins);
      reste.removeAll(voisins);
    }
    libres = [for (final l in libres) if (reste.contains(l)) l];
    return libres;
  }

  /// « Red Wine » : le bandeau de l'étagère, pas une bouteille. Le lecteur de texte écrit aussi « Red WVine ».
  static final RegExp _bandeau = RegExp(
    r'^(?:(?:red|white|rose|sparkling|fine)\s?w(?:i(?:ne?s?)?)?|(?:red|white|rose|sparkling)\s[wv]{1,2}in[ae]|'
    r'vins?\s(?:rouges?|blancs?|roses?)|[wv]ine)$',
  );

  /// Entre deux rangées de bouteilles, tout ce qui est écrit à la hauteur des étiquettes de prix en est une, même quand
  /// son prix n'a pas été lu. Rend ce qui reste.
  List<_L> _leLongDesEtageres(List<_L> libres) {
    final reste = <_L>[];
    final orphelines = <_Etagere, List<_L>>{};
    for (final l in libres) {
      // Le bandeau court tout le long de l'étagère : au bas de la photo, on le voit parfois sans ses prix.
      if (_bandeau.hasMatch(l.norme)) continue;
      _Etagere? ici;
      for (final (i, e) in etageres.indexed) {
        final y = e.haut(l.cx), dy = (l.cy - y) / p;
        if (e.auMur) {
          // Un grand panneau : le nom en haut, le prix en bas.
          if (dy > -3 && dy < 0.7) ici ??= e;
          continue;
        }
        // Tout en haut de la photo, il n'y a pas de bouteille entière au-dessus du prix : c'est un grand panneau.
        final haut = i == 0 && y < 1.6 * p ? -1.3 : -0.25;
        if (dy > haut && dy < 0.7 && l.h < 0.8 * e.rails.map((r) => r.h).reduce(math.max)) ici ??= e;
      }
      ici == null ? reste.add(l) : (orphelines[ici] ??= []).add(l);
    }
    for (final MapEntry(key: e, value: lignes) in orphelines.entries) {
      final neuves = <_Rail>[];
      for (final l in lignes..sort((a, b) => a.x0.compareTo(b.x0))) {
        final r = neuves.where((r) => r.cadre.expandToInclude(l.cadre).width < 2.6 * p && l.x0 - r.cadre.right < 1.2 * p).lastOrNull;
        r == null ? neuves.add(_Rail(l)) : r.ajouter(l);
      }
      // Le début du nom d'une étiquette dont le prix est déjà trouvé, un peu plus à droite.
      neuves.removeWhere((n) {
        final siennes = [
          for (final r in e.rails)
            if (r.prix case final prix? when n.cadre.left < prix.left && r.cadre.expandToInclude(n.cadre).width < 2.5 * p) r,
        ]..sort((a, b) => a.cadre.left.compareTo(b.cadre.left));
        if (siennes.isEmpty) return n.mots.isEmpty;
        n.lignes.forEach(siennes.first.ajouter);
        return true;
      });
      e.accueillir(neuves);
      rails.addAll(neuves);
    }
    return reste;
  }

  /// Combien de lignes sont écrites au-dessus des étiquettes de prix, et combien à leur hauteur.
  ({int dessus, int devant}) _autourDe(_Etagere e, List<_L> libres) {
    var dessus = 0, devant = 0;
    for (final l in libres) {
      if (l.w < 0.35 * p || !e.couvre(l.cx)) continue;
      final dy = (l.cy - e.haut(l.cx)) / p;
      if (dy > -1.2 && dy < -0.3) dessus++;
      if (dy >= -0.12 && dy < 0.4) devant++;
    }
    return (dessus: dessus, devant: devant);
  }

  /// Le nom imprimé sur l'étiquette de prix : un vide le sépare de l'étiquette de la bouteille, juste au-dessus.
  bool _detacheeDuDessus(_L l, List<_L> libres, _Etagere e) {
    var bas = double.negativeInfinity;
    for (final m in libres) {
      if ((m.cx - l.cx).abs() < 0.5 * p + 0.3 * m.w && m.y1 < l.y0 + 0.3 * l.h && (m.cy - e.haut(m.cx)) / p < -0.12) bas = math.max(bas, m.y1);
    }
    return l.y0 - bas > 0.35 * p && l.y0 - bas < 1.6 * p;
  }

  /// La fiche de dégustation porte le nom du vin en titre, plus grand que sur l'étiquette de prix.
  void _lireLesFiches(Set<_L> fiches, List<_L> libres) {
    for (final e in etageres) {
      final ici = [for (final l in fiches) if (l.y0 - e.haut(l.cx) case final d when d > 0.35 * p && d < 2.2 * p) l];
      if (!ici.any((l) => _Ecriteau.titre(l))) continue;
      // Une fiche ici : il y en a tout le long, même là où les étiquettes de prix n'ont pas été lues.
      for (final l in libres) {
        final dy = (l.y0 - e.haut(l.cx)) / p;
        if (dy > 0.5 && dy < 1.9 && l.h < 0.14 * p && fiches.add(l)) ici.add(l);
      }
      for (final l in ici) {
        final dy = (l.y0 - e.haut(l.cx)) / p;
        if (dy < 0.8 || dy > 1.35 || l.w < 0.5 * p || l.phrase || _Ecriteau.titre(l) || l.norme.length < 6) continue;
        final dessus = [...e.rails]..sort((a, b) => (a.centre(p) - l.cx).abs().compareTo((b.centre(p) - l.cx).abs()));
        final r = dessus.first;
        if ((r.centre(p) - l.cx).abs() > 0.9 * p) {
          // L'étiquette de prix n'a pas été lue (un reflet) : la fiche dit où elle est.
          final y = e.haut(l.cx);
          final neuf = _Rail.sansPrix(l, Rect.fromLTRB(l.cx - 0.5 * p, y, l.cx + 0.5 * p, y + 0.35 * p));
          e.accueillir([neuf]);
          rails.add(neuf);
        } else if (r.titre == null || l.w > r.titre!.w) {
          r.titre = l;
        }
      }
    }
  }

  // ── Les bouteilles ────────────────────────────────────────────────────────────

  /// Une bouteille par colonne : les lignes larges donnent l'axe, les courtes rejoignent la plus proche.
  List<List<_L>> _colonnes(List<_L> bande) {
    final colonnes = <({List<_L> lignes, List<double> axe})>[];
    double axe(({List<_L> lignes, List<double> axe}) c) => c.axe.first;
    void placer(_L l) {
      ({List<_L> lignes, List<double> axe})? best;
      var d = double.infinity;
      for (final c in colonnes) {
        final e = (l.cx - axe(c)).abs();
        if (e < d) {
          d = e;
          best = c;
        }
      }
      if (best != null && d + l.w / 2 <= 0.64 * p || best != null && d <= 0.3 * p) {
        best.lignes.add(l);
        var s = 0.0, t = 0.0;
        for (final x in best.lignes) {
          final poids = x.w * x.w;
          s += poids * x.cx;
          t += poids;
        }
        best.axe[0] = s / t;
      } else {
        colonnes.add((lignes: [l], axe: [l.cx]));
      }
    }

    final etroites = bande.where((l) => l.w <= 1.12 * p).toList()..sort((a, b) => b.w.compareTo(a.w));
    etroites.forEach(placer);
    for (final l in bande.where((l) => l.w > 1.12 * p)) {
      _morceler(l, [for (final c in colonnes) axe(c)]..sort()).forEach(placer);
    }
    return [for (final c in colonnes) c.lignes];
  }

  /// Une ligne plus large qu'une bouteille court sur plusieurs : on la coupe entre leurs axes.
  List<_L> _morceler(_L l, List<double> axes) {
    final dedans = axes.where((a) => a > l.x0 - 0.1 * p && a < l.x1 + 0.1 * p).toList();
    final coupes = <double>[];
    if (dedans.length < 2) {
      final n = (l.w / p).round().clamp(1, 12);
      final a0 = dedans.isEmpty ? l.x0 + l.w / (2 * n) : dedans.first;
      for (var x = a0 - 12 * p; x < l.x1; x += p) {
        final c = x + 0.5 * p;
        if (c > l.x0 + 0.25 * p && c < l.x1 - 0.25 * p) coupes.add(c);
      }
    } else {
      for (var i = 1; i < dedans.length; i++) {
        final a = dedans[i - 1], b = dedans[i], n = math.max(1, ((b - a) / p).round());
        if (b - a < 0.5 * p) continue;
        for (var j = 0; j < n; j++) {
          coupes.add(a + (b - a) * (j + 0.5) / n);
        }
      }
    }
    if (coupes.isEmpty) return [l];
    final mots = l.l.mots.isEmpty ? [(texte: l.l.texte, xmin: l.x0, xmax: l.x1)] : l.l.mots;
    final parts = List.generate(coupes.length + 1, (_) => <MotOcrAr>[]);
    for (final m in mots) {
      var reste = m;
      for (var i = 0; i < coupes.length; i++) {
        final c = coupes[i];
        if (reste.xmin >= c) continue;
        if (reste.xmax <= c) {
          parts[i].add(reste);
          reste = (texte: '', xmin: reste.xmax, xmax: reste.xmax);
          break;
        }
        // Une coupure tout au bout d'un mot ne lui prend qu'une lettre : il reste entier.
        final part = (c - reste.xmin) / (reste.xmax - reste.xmin);
        if (part < 0.2) continue;
        if (part > 0.8) {
          parts[i].add(reste);
          reste = (texte: '', xmin: reste.xmax, xmax: reste.xmax);
          break;
        }
        final n = (reste.texte.length * part).round();
        parts[i].add((texte: reste.texte.substring(0, n), xmin: reste.xmin, xmax: c));
        reste = (texte: reste.texte.substring(n), xmin: c, xmax: reste.xmax);
      }
      if (reste.texte.isNotEmpty) parts.last.add(reste);
    }
    return [
      for (final g in parts)
        if (g.isNotEmpty) _L(AgencementRayon._ligne(l.l, g), k),
    ];
  }

  /// Une colonne est une bouteille, sauf si un grand vide la coupe : il manque alors un rail qu'on n'a pas su lire.
  Iterable<_Bouteille> _bouteillesDe(List<_L> colonne) sync* {
    final l = [...colonne]..sort((a, b) => a.cy.compareTo(b.cy));
    final parts = <List<_L>>[[l.first]];
    for (final x in l.skip(1)) {
      final bas = parts.last.map((m) => m.y1).reduce(math.max);
      if (x.y0 - bas > 2.3 * p) parts.add([]);
      parts.last.add(x);
    }
    for (final g in parts) {
      final b = _Bouteille(g, p);
      if (b.compte) yield b;
    }
  }

  // ── Le prix de chaque bouteille ───────────────────────────────────────────────

  /// Toutes les bouteilles d'une étagère et toutes ses étiquettes de prix à la fois, de gauche à droite : chaque
  /// étiquette est sous sa première bouteille, ou au-dessus d'elle (ou, d'un rayon à l'autre, un peu à côté), les suivantes lui
  /// appartiennent tant que rien ne dit le contraire. Une bouteille sans étiquette sûre reste sans prix.
  Map<_Bouteille, _Rail> _donnerLesPrix(List<_Bouteille> bande, _Etagere e, SensDesPrix sens) {
    final b = [
      for (final x in bande)
        if (sens == SensDesPrix.dessus
            ? (x.corps.top - e.haut(x.axe)) / p < 4.5
            : (e.haut(x.axe) - x.corps.bottom) / p < (x.haute ? 3.2 : 1.9))
          x,
    ]..sort((a, b) => a.axe.compareTo(b.axe));
    if (larges) return _prixParLeNom(b, e);
    final n = b.length, r = e.rails, m = r.length;
    if (n == 0 || m == 0) return const {};
    final liens = [for (var i = 1; i < n; i++) b[i - 1].rapport(b[i])];
    final accords = [for (final x in b) [for (final t in r) x.accord(t)]];

    List<int>? choix;
    var moins = double.infinity;
    for (final decalage in const [0.0, -0.25, 0.25, -0.5, 0.5]) {
      // cout[j] : le meilleur rangement où la dernière bouteille est à l'étiquette j − 1 (0 : à aucune). [vu] : la
      // dernière étiquette donnée, pour que l'ordre reste celui du rayon.
      var etats = <(int, int), ({double c, List<int> choix})>{(0, 0): (c: (0.4 + 0.07 * n) * decalage.abs(), choix: const [])};
      for (var i = 0; i < n; i++) {
        final neufs = <(int, int), ({double c, List<int> choix})>{};
        void essayer(int j, int vu, double c, List<int> avant) {
          final v = neufs[(j, vu)];
          if (v == null || c < v.c) neufs[(j, vu)] = (c: c, choix: [...avant, j]);
        }

        double loin(int t) => ((b[i].axe - r[t - 1].centre(p)) / p - decalage).abs();
        final pres = [for (var t = 1; t <= m; t++) loin(t)].reduce(math.min);
        for (final x in etats.entries) {
          final (avant, vu) = x.key;
          final lien = i == 0 ? null : liens[i - 1];
          final pareilles = lien == RapportDeNoms.semblables;
          // Sans prix : son étiquette n'a pas été lue. Toute une rangée du même vin, c'est un seul oubli.
          final oubli = avant > 0 || i == 0 || lien == RapportDeNoms.differents ? 0.6 : pareilles ? 0.0 : 0.3;
          essayer(0, vu, x.value.c + oubli + (pareilles && avant > 0 ? 0.5 : 0) + math.max(0, 0.6 - pres), x.value.choix);
          for (var j = math.max(1, vu); j <= m; j++) {
            final accord = accords[i][j - 1];
            var c = x.value.c - accord;
            if (j == avant) {
              // L'étiquette suivante est juste sous cette bouteille : c'est sûrement la sienne.
              if (j < m && !pareilles) c += 1.6 * math.max(0, 0.6 - loin(j + 1));
              final ecart = (b[i].axe - b[i - 1].axe) / p;
              if (ecart > (b[i]._longueurDesNoms < 7 ? 1.35 : 1.8) && !pareilles) continue;
              c += 0.1 + math.max(0, ecart - 1.35) + (pareilles ? -0.1 : lien == RapportDeNoms.differents && accord < 0.35 ? 1.3 : 0.15);
            } else {
              final d = loin(j);
              c += 0.4 * d + 1.6 * math.max(0, d - 0.4) + (pareilles && avant > 0 ? 0.6 : 0) + 0.3 * math.max(0, j - 1 - vu);
            }
            essayer(j, j, c, x.value.choix);
          }
        }
        etats = neufs;
      }
      for (final x in etats.values) {
        if (x.c < moins) {
          moins = x.c;
          choix = x.choix;
        }
      }
    }
    return {
      for (var i = 0; i < n; i++)
        if (choix![i] > 0) b[i]: r[choix[i] - 1],
    };
  }

  /// Une étiquette pour toute une rangée n'est au-dessus, ou au-dessous, que d'une de ses bouteilles, et parfois de la
  /// rangée voisine : c'est le nom qui décide, puis les jumelles suivent. Sans nom en commun, pas de prix.
  Map<_Bouteille, _Rail> _prixParLeNom(List<_Bouteille> b, _Etagere e) {
    final out = <_Bouteille, _Rail>{};
    for (final x in b) {
      var mieux = 0.0;
      for (final r in e.rails) {
        final d = (x.axe - r.cadre.center.dx).abs() / p, a = x.contredit(r) ? 0.0 : x.accord(r);
        if (a < 0.35 || d > 3.2 || a - 0.15 * d + 0.5 <= mieux) continue;
        mieux = a - 0.15 * d + 0.5;
        out[x] = r;
      }
    }
    for (final ordre in [b, b.reversed.toList()]) {
      for (var i = 1; i < ordre.length; i++) {
        final x = ordre[i], v = ordre[i - 1];
        if (out[x] != null || out[v] == null || (x.axe - v.axe).abs() > 1.7 * p) continue;
        final entreDeux = i + 1 < ordre.length && out[ordre[i + 1]] == out[v] && x.rapport(v) != RapportDeNoms.differents;
        if (entreDeux || x.rapport(v) == RapportDeNoms.semblables || x.seRessemblent(v)) out[x] = out[v]!;
      }
    }
    return out;
  }

  // ── Les bouteilles identiques ─────────────────────────────────────────────────

  /// Deux voisines sont le même vin si leurs étiquettes se ressemblent, ou si elles ont la même étiquette de prix.
  List<List<_Bouteille>> _facings(List<_Bouteille> bande) {
    final tri = [...bande]..sort((a, b) => a.axe.compareTo(b.axe));
    final suites = <({List<_Bouteille> membres, List<double> fin})>[];
    for (final b in tri) {
      ({List<_Bouteille> membres, List<double> fin})? suite;
      for (final s in suites) {
        final d = s.membres.last;
        if ((d.corps.center.dy - b.corps.center.dy).abs() >= (b.haute || d.haute ? 3 : 0.8) * p || b.axe - s.fin.last >= 1.7 * p) continue;
        final r = s.membres.map((m) => m.rapport(b)).reduce((x, y) => x.index < y.index ? x : y);
        final rail = b.rail;
        final memeRail = rail != null && s.membres.any((m) => m.rail == rail);
        // Deux moitiés d'un même nom n'ont rien en commun entre elles, mais toutes deux avec l'étiquette de prix.
        final leDisent = memeRail && b.accord(rail) >= 0.35 && s.membres.any((m) => m.accord(rail) >= 0.35);
        final autreRail = rail != null && s.membres.any((m) => m.rail != null && m.rail != rail);
        // Une étiquette par rangée : les voisines sont le même vin plus souvent qu'à leur tour.
        final enRangee = larges && b.axe - d.axe < 1.5 * p && (memeRail && r != RapportDeNoms.differents || s.membres.any((m) => m.seRessemblent(b)) ||
            (d.corps.center.dy - b.corps.center.dy).abs() < 0.8 * p && d.ressembleALOeil(b));
        if (!autreRail && (r == RapportDeNoms.semblables || memeRail && r == RapportDeNoms.incertains || leDisent || enRangee)) suite ??= s;
        if (r != RapportDeNoms.differents || leDisent) s.fin.add(b.axe);
      }
      suite == null ? suites.add((membres: [b], fin: [b.axe])) : suite.membres.add(b);
    }
    return [for (final s in suites) s.membres];
  }

  /// Parmi des bouteilles identiques qui se lisent bien, celle qui ressemble le plus à son étiquette de prix, puis la
  /// plus proche du centre de la photo. L'écran n'en montre que le milieu : celle qui touche son bord passe après.
  static _Bouteille _laMeilleure(List<_Bouteille> suite) {
    int lisible(_Bouteille b) => b._longueurDesNoms;
    final long = suite.map(lisible).reduce(math.max);
    double note(_Bouteille b) {
      final d = (b.axe - 0.5).abs();
      return 2 * (b.rail == null ? 0.0 : math.max(0, b.accord(b.rail!))) - d - 4 * math.max(0, d - 0.22);
    }

    return suite.where((b) => lisible(b) * 1.3 >= long).reduce((a, b) => note(b) > note(a) ? b : a);
  }

  // ── Le résultat ───────────────────────────────────────────────────────────────

  /// Le prix courant de ce rayon, pour départager « £97 » et « £9.7x ».
  double? _niveau() {
    final v = [
      for (final r in rails)
        for (final l in r.lignes)
          for (final m in l.montants)
            if (m.role == RoleDuMontant.prix && (m.net || m.chiffres.length == 4 || m.chiffres.length == 2 && m.chiffres.compareTo('40') < 0))
              if (m.valeur() case final v?) v.entier.toDouble(),
    ]..sort();
    return v.isEmpty ? null : v[v.length ~/ 2];
  }

  Rect _n(Rect r) => Rect.fromLTRB(
        r.left.clamp(0.0, 1.0),
        (r.top / k).clamp(0.0, 1.0),
        r.right.clamp(0.0, 1.0),
        (r.bottom / k).clamp(0.0, 1.0),
      );

  /// À quelle hauteur sont les étiquettes de chaque étagère, au-dessus de ses prix.
  late final Map<_Etagere, double> _hauteurs;

  Map<_Etagere, double> _hauteursDesEtiquettes(List<_Bouteille> bouteilles) {
    final par = <_Etagere, List<double>>{};
    for (final b in bouteilles) {
      if (b.etagere case final e? when !b.haute) (par[e] ??= []).add(e.haut(b.axe) - b.corps.center.dy);
    }
    return {
      for (final x in par.entries)
        if (x.value.length >= 2) x.key: (x.value..sort())[x.value.length ~/ 2],
    };
  }

  /// L'étiquette d'une bouteille. Quand seule la collerette est lue, elle est plus bas, là où sont celles de l'étagère.
  /// Un « MERLOT » tout seul, à leur hauteur ou dessous, n'est pas une collerette.
  Rect _etiquetteDe(_Bouteille b, _Rail? rail) {
    if (_hauteurs[b.etagere] case final h?) {
      final y = b.etagere!.haut(b.axe) - h, plusHaut = (y - b.corps.center.dy) / p;
      final collerette = b.haute ? plusHaut > 0.9 : b.corps.height < 0.45 * p && plusHaut > 1.3 && plusHaut < 3.2;
      return collerette ? Rect.fromLTRB(b.axe - 0.42 * p, y - 0.5 * p, b.axe + 0.42 * p, y + 0.5 * p) : b.corps;
    }
    if (!b.haute) return b.corps;
    final bas = _bas(b, rail);
    return bas.isFinite && bas - b.corps.bottom > 1.2 * p
        ? Rect.fromLTRB(b.axe - 0.42 * p, bas - 1.25 * p, b.axe + 0.42 * p, bas - 0.2 * p)
        : b.corps;
  }

  /// Là où la bouteille est posée : le haut de l'étiquette de prix accrochée à son étagère.
  double _bas(_Bouteille b, _Rail? rail) => _sens == SensDesPrix.dessus
      ? b.etagere?.haut(b.axe) ?? double.infinity
      : rail?.cadre.top ?? double.infinity;

  EtiquetteVue _vue(List<_Bouteille> suite, double? niveau) {
    final lisibles = suite.where((b) => !b.haute).toList();
    final b = _laMeilleure(lisibles.isEmpty ? suite : lisibles);
    final rail = suite.map((x) => x.rail).nonNulls.firstOrNull;
    final corps = _etiquetteDe(b, rail);
    final haut = corps.center.dy - 2.15 * p;
    final bas = math.min(corps.center.dy + 1.45 * p, math.max(_bas(b, rail), corps.bottom));
    // Un reflet cache l'année d'une bouteille, pas celle de sa jumelle.
    final annee = b.lignes.any(_Bouteille.porteUneAnnee)
        ? null
        : suite.expand((x) => x.lignes).where(_Bouteille.porteUneAnnee).firstOrNull;
    return EtiquetteVue(
      cadre: _n(corps),
      lignes: [for (final l in b.lignes) l.l, if (annee != null) annee.l],
      bouteille: _n(Rect.fromLTRB(b.axe - 0.5 * p, haut, b.axe + 0.5 * p, bas)),
      cadrePrix: rail == null ? null : _n(rail.cadre),
      lignesPrix: _lignesDuRail(rail),
      prix: _prixDe(rail, niveau),
      autreVin: rail != null && suite.every((x) => x.accord(rail) < 0),
      places: [
        for (final x in [b, ...suite.where((x) => x != b)]) _n(_etiquetteDe(x, rail)).center,
      ],
    );
  }

  List<LigneOcrAr> _lignesDuRail(_Rail? r) => r == null
      ? const []
      : [
          ...([for (final l in r.lignes) l.l]..sort((a, b) => a.centreY.compareTo(b.centreY))),
          if (r.titre case final t?) t.l,
        ];

  static PrixDuRail? _prixDe(_Rail? r, double? niveau) => r == null
      ? null
      : PrixDuRail.lire([
          for (final l in {...r.lignes, ...r.lectures})
            if (!_moitieDePrix(l, r)) (texte: l.l.texte, hauteur: l.h),
        ], niveau: niveau);

  /// « 27.99 » coupé par le bord de la photo, ou d'un morceau qu'un autre complète : il en reste « 7.99 ».
  static bool _moitieDePrix(_L l, _Rail r) {
    if (l.montants.isEmpty) return false;
    final chiffres = l.montants.first.chiffres;
    return l.x0 < 0.003 && !l.montants.first.symbole ||
        l.x1 > 0.997 && !l.montants.first.net ||
        r.lectures.any((m) =>
            m.w > 1.12 * l.w &&
            m.cadre.contains(l.cadre.center) &&
            m.montants.any((x) => x.chiffres.length > chiffres.length && (x.chiffres.endsWith(chiffres) || x.chiffres.startsWith(chiffres))));
  }

  /// Un prix sans étiquette lisible au-dessus : une écriture trop ornée, ou une place vide. On ne le croit que dans un
  /// vrai rayon.
  Iterable<EtiquetteVue> _muettes(List<_Bouteille> bouteilles, double? niveau) sync* {
    // Accrochée au-dessus, l'étiquette ne dit pas où sont les bouteilles.
    if (larges || _sens == SensDesPrix.dessus || bouteilles.where((b) => b.lignes.length >= 2).length < 3) return;
    for (final r in rails) {
      final c = r.cadre;
      if (bouteilles.any((b) =>
          b.rail == r ||
          (b.axe - c.center.dx).abs() < 0.9 * p && b.corps.top < c.top && c.top - b.corps.bottom < 2.4 * p)) {
        continue;
      }
      if (c.top < 2.2 * p) continue;
      yield EtiquetteVue(
        cadre: _n(Rect.fromLTRB(c.center.dx - p * 0.5, c.top - p * 2.1, c.center.dx + p * 0.5, c.top - p * 0.3)),
        lignes: const [],
        bouteille: _n(Rect.fromLTRB(c.center.dx - p * 0.5, c.top - p * 3.6, c.center.dx + p * 0.5, c.top)),
        cadrePrix: _n(c),
        lignesPrix: _lignesDuRail(r),
        prix: _prixDe(r, niveau),
      );
    }
  }
}

/// Une bouteille : la collerette et l'étiquette.
class _Bouteille {
  /// De haut en bas.
  final List<_L> lignes;

  /// L'étiquette elle-même, sans la collerette ni la capsule.
  final Rect corps;
  final double axe;
  _Rail? rail;

  /// Celle où elle est posée.
  _Etagere? etagere;

  /// On n'a lu que sa collerette ou sa capsule : trop peu de texte pour une étiquette.
  final bool haute;

  _Bouteille._(this.lignes, this.corps, this.axe, this.haute);

  factory _Bouteille(List<_L> lignes, double p) {
    final l = [...lignes]..sort((a, b) => a.cy.compareTo(b.cy));
    // Un vide d'un tiers de bouteille sépare l'étiquette de ce qui est plus haut ; un dessin peut la couper en deux.
    final blocs = <List<_L>>[[l.first]];
    for (final x in l.skip(1)) {
      if (x.y0 - blocs.last.map((m) => m.y1).reduce(math.max) > 0.75 * p) blocs.add([]);
      blocs.last.add(x);
    }
    double poids(List<_L> b) => b.fold(0, (s, x) => s + x.w * math.min(12, x.l.texte.length));
    final corps = blocs.reduce((a, b) => poids(b) >= 0.6 * poids(a) ? b : a);
    final c = AgencementRayon._cadre(corps);
    var s = 0.0, t = 0.0;
    for (final x in l) {
      s += x.w * x.w * x.cx;
      t += x.w * x.w;
    }
    return _Bouteille._(l, c, s / t, l.length <= 2 && c.height < 0.45 * p);
  }

  static final RegExp _annee = RegExp(r'\b(?:19[6-9]\d|20[0-3]\d)\b');
  static bool porteUneAnnee(_L l) => _annee.hasMatch(l.l.texte);

  late final String texte = [for (final l in lignes) l.l.texte].join(' ');
  late final MotsDuVin _mots = MotsDuVin(MotsDuVin.normaliser(texte));
  late final Set<String> _trigrammes = MoteurReconnaissanceLocaleAr.trigrammes(texte);
  late final List<String> noms = [
    for (final m in enLettres(MotsDuVin.normaliser(texte)).split(' '))
      if (m.length >= 3 && !m.contains(_chiffre) && !_petits.contains(m)) m,
  ];
  static final RegExp _chiffre = RegExp(r'\d');

  /// Un chiffre perdu dans un mot est une lettre mal lue : « bourgeoi5 », « d0maine ».
  static String enLettres(String norme) => norme.replaceAllMapped(
      RegExp(r'\b(?=\S*[a-z]{3})(?=\S*\d)\S+'), (m) => m[0]!.replaceAllMapped(_chiffre, (c) => const {'0': 'o', '1': 'i', '5': 's', '8': 'b'}[c[0]] ?? c[0]!));

  static const Set<String> _petits = {'les', 'des', 'the', 'del', 'dei', 'von', 'vin', 'aop', 'aoc', 'igp', 'docg', 'and', 'par'};

  /// Un mot isolé tout petit (« 75cl », un code) n'est pas une étiquette.
  bool get compte => noms.isNotEmpty || lignes.length >= 2 || RegExp(r'^(19|20)\d\d$').hasMatch(texte);

  /// Le lecteur de texte n'écrit jamais deux fois pareil la même étiquette : on compare les mots à une ou deux lettres
  /// près.
  RapportDeNoms rapport(_Bouteille b) {
    if (noms.isEmpty || b.noms.isEmpty) return RapportDeNoms.incertains;
    final v = _mots.rapport(b._mots);
    if (v == RapportDeNoms.differents) return v;
    final part = _enCommun(noms, _mots.propres, b.noms, b._mots.propres);
    if (part >= 0.6 && math.min(_longueurDesNoms, b._longueurDesNoms) >= 10 ||
        MoteurReconnaissanceLocaleAr.similariteDesTrigrammes(_trigrammes, b._trigrammes) >= 0.6) {
      return v;
    }
    return part >= 0.15 || math.min(_longueurDesNoms, b._longueurDesNoms) < 6 ? RapportDeNoms.incertains : RapportDeNoms.differents;
  }

  /// Assez de mots en commun, et aucun qui les oppose : plus encore s'il manque à l'une un cépage ou un « Crianza ».
  bool seRessemblent(_Bouteille b) {
    if (noms.isEmpty || b.noms.isEmpty) return false;
    final v = _mots.rapport(b._mots);
    return v != RapportDeNoms.differents &&
        _enCommun(noms, _mots.propres, b.noms, b._mots.propres) >= (v == RapportDeNoms.semblables ? 0.4 : 0.7);
  }

  /// Lettres collées, et celles que l'œil confond réunies : « CHEVAI TER DFAUVERI » et « CHEVALIER DeRAUV ERT ». Pour
  /// deux voisines seulement, et si aucun mot ne les oppose.
  bool ressembleALOeil(_Bouteille b) {
    final court = math.min(_allure.length, b._allure.length);
    return court >= 2 && _mots.rapport(b._mots) != RapportDeNoms.differents && _allure.where(b._allure.contains).length >= 0.5 * court;
  }

  late final Set<String> _allure = () {
    var t = MotsDuVin.normaliser(texte).split(' ').where((m) => !RegExp(r'^\d+$').hasMatch(m)).join();
    for (final (a, b) in const [('0', 'o'), ('1', 'i'), ('5', 's'), ('8', 'b'), ('l', 'i'), ('m', 'ni'), ('w', 'vv'), ('rn', 'ni')]) {
      t = t.replaceAll(a, b);
    }
    return {for (var i = 0; i + 3 <= t.length; i++) t.substring(i, i + 3)};
  }();

  /// La part de mots communs à deux textes. Le nom du producteur compte bien plus que « Rhône » ou « Merlot », que tout
  /// le rayon partage.
  static double _enCommun(Iterable<String> a, Set<String> propresA, Iterable<String> b, Set<String> propresB) {
    double poids(Iterable<String> mots, Set<String> propres) => mots.fold(0, (s, m) => s + m.length * (propres.contains(m) ? 1 : 0.35));
    final communs = [for (final m in a) if (b.any((x) => _memeMot(x, m))) m];
    return poids(communs, propresA) / math.min(poids(a, propresA), poids(b, propresB));
  }

  late final int _longueurDesNoms = noms.fold(0, (s, m) => s + m.length);

  /// Le même mot, à une faute de lecture sur quatre lettres, ou coupé par le bord de la bouteille.
  static bool _memeMot(String a, String b) {
    if (a == b) return true;
    final court = math.min(a.length, b.length), long = math.max(a.length, b.length);
    if (court < 4) return false;
    if (court >= 5 && (a.contains(b) || b.contains(a))) return true;
    if (court >= 7) {
      // La même fin, ou le même début : « eljolais » et « Beaujolais ».
      final n = (0.7 * court).ceil();
      if (a.substring(a.length - n) == b.substring(b.length - n) || a.substring(0, n) == b.substring(0, n)) return true;
    }
    final permis = long ~/ 4;
    if (long - court > permis) return false;
    var avant = List<int>.generate(b.length + 1, (j) => j);
    for (var i = 1; i <= a.length; i++) {
      final ligne = List<int>.filled(b.length + 1, i);
      for (var j = 1; j <= b.length; j++) {
        ligne[j] = math.min(math.min(avant[j], ligne[j - 1]) + 1, avant[j - 1] + (a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1));
      }
      if (ligne.reduce(math.min) > permis) return false;
      avant = ligne;
    }
    return avant.last <= permis;
  }

  /// « Pinot Noir » sur l'une et « Merlot » sur l'autre, ou rien d'autre en commun que « France ».
  bool contredit(_Rail r) =>
      _mots.rapport(r.nom) == RapportDeNoms.differents ||
      !noms.any((n) => r.mots.any((m) => _memeMot(n, m) && !MotsDuVin.neDitRien(m)));

  /// Ce qui est écrit sur la bouteille et sur l'étiquette de prix : de 0 (rien en commun, mais rien de sûr) à 1 ;
  /// négatif quand les deux nomment clairement deux vins.
  double accord(_Rail r) {
    if (r.mots.isEmpty || noms.isEmpty) return 0;
    final c = _enCommun(noms, _mots.propres, r.mots, r.propres);
    // Un nom bien lu de part et d'autre, sans un mot en commun : un léger doute, le lecteur de texte écorche souvent.
    final contredit = c == 0 && _mots.propres.any((m) => m.length >= 5) && r.propres.any((m) => m.length >= 5);
    return contredit ? -0.15 : math.min(1.0, 1.3 * c);
  }
}

/// La même étiquette, dans la forme qu'attendent la reconnaissance locale et la voie texte du serveur.
extension ColonneDeLEtiquette on EtiquetteVue {
  ColonneOcrBouteille versColonne(PhotoRayonAr photo) => MoteurReconnaissanceLocaleAr.colonneDepuisEtiquette(
        boite: photo.boiteVersVue(bouteille),
        lignes: lignes,
        lignesPrix: lignesPrix,
        prix: prix,
        // Une étiquette trop mal lue ne contredit personne.
        autreVin: autreVin && MoteurReconnaissanceLocaleAr.texteAssezRiche(texte),
      );

  /// Le centre de l'étiquette, dans la vue de la photo : c'est là que la bulle se pose.
  Offset centreDansLaVue(PhotoRayonAr photo) => photo.versVue(cadre.center);

  /// Le même, puis celui de chaque bouteille identique.
  List<Offset> placesDansLaVue(PhotoRayonAr photo) => [
        centreDansLaVue(photo),
        for (final c in places.skip(1)) photo.versVue(c),
      ];
  BoiteBouteille boiteDansLaVue(PhotoRayonAr photo) => photo.boiteVersVue(bouteille);
}

/// Une ligne, mesurée en largeurs de photo.
class _L {
  final LigneOcrAr l;
  final double x0, y0, x1, y1;

  /// Déjà rattachée à une étiquette de prix.
  bool prise = false;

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

  late final String norme = MotsDuVin.normaliser(l.texte);

  /// Les montants écrits avec leur symbole, ou seuls sur leur ligne. « 12,50 % » et « 0,75 L » n'en sont pas.
  late final List<Montant> montants = [
    for (final m in Montant.dans(l.texte, surLeRail: Montant.estNu(l.texte)))
      if (m.symbole && m.role != RoleDuMontant.auLitre || Montant.estNu(l.texte) && m.valeur()!.entier >= 2) m,
  ];

  late final bool estUnPrix = montants.any((m) => m.role == RoleDuMontant.prix || m.role == RoleDuMontant.lot);

  /// « Save £3 », « Only £10 » : le début de l'étiquette de prix.
  late final bool promo = _enPromo.hasMatch(l.texte);
  late final bool estUnePromo = !estUnPrix && (montants.isNotEmpty || promo);
  static final RegExp _enPromo = RegExp(r'^\W*s?[as]?ve\b|\b(?:save|half\s+price|clubcard|nectar)\b|^\W*only\b', caseSensitive: false);

  /// Une phrase : plusieurs mots-outils. Une étiquette n'en fait pas.
  late final bool phrase = () {
    final mots = norme.split(' ');
    return mots.length >= 4 && mots.where(_outils.contains).length >= 2;
  }();
  static const Set<String> _outils = {
    'you', 'your', 'please', 'with', 'and', 'the', 'this', 'that', 'are', 'for', 'from', 'will', 'our', 'has', 'have', //
    'is', 'it', 'to', 'of', 'if', 'on', 'in', 'an', 'by', 'not', 'who', 'its', 'un', 'une', 'avec', 'pour', 'dans', 'est', 'sont', 'votre',
  };

  late final Set<String> trigrammes = MoteurReconnaissanceLocaleAr.trigrammes(l.texte);
  double ressemblance(_L b) => MoteurReconnaissanceLocaleAr.similariteDesTrigrammes(trigrammes, b.trigrammes);
}
