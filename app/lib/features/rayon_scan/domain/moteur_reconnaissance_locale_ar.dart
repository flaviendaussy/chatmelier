import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../../../shared/utils/sans_accents.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../cellar/domain/wine.dart';
import '../../sommelier/domain/profil_du_vin_de_cave.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiche_terroir_models.dart';
import '../../terroir/domain/fiches_cuvees_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import '../data/cache_collectif_rayon.dart';
import '../data/ocr_ar_service.dart';
import 'detecteur_contours_bouteilles.dart';
import 'empreinte_etiquette.dart';
import 'identite_bouteille_ar.dart';
import 'nom_du_rail.dart';
import 'nom_sur_etiquette.dart';
import 'prix_de_rail.dart';
import 'rayon_scanne.dart';
import 'tracker_ar_rayon.dart';

/// Colonne verticale de texte OCR associée à une seule bouteille physique.
class ColonneOcrBouteille {
  final BoiteBouteille boite;
  final List<LigneOcrAr> lignes;

  /// Les lignes de l'étiquette elle-même, sans le rail, quand on sait les séparer.
  final List<LigneOcrAr> lignesEtiquette;
  final String texte;
  final int? millesime;
  final String? couleurIndice;
  final PrixDuRail prix;

  /// Le nom que le magasin a imprimé sur l'étiquette de prix.
  final NomDuRail? duRail;

  const ColonneOcrBouteille({
    required this.boite,
    required this.lignes,
    this.lignesEtiquette = const [],
    required this.texte,
    this.millesime,
    this.couleurIndice,
    this.prix = const PrixDuRail(),
    this.duRail,
  });
}

/// Résultat d'une identification locale OCR + DB (Cave/Journal → Cache collectif → Base vérifiée).
class _CorrespondanceLocale {
  final String nom;
  final String producteur;
  final int? millesime;
  final String typeVin;
  final String? appellation;
  final String? region;
  final String? pays;
  final List<String> cepages;
  final MenuWineRadarMetrics metriques;
  final double? prix;
  final String? devise;
  final String? cleVin;
  final int niveau; // 1 = cave/journal, 2 = cache collectif, 3 = base embarquée
  final double? prixConstateMedian;
  final double? prixConstateMin;
  final int? nbObservationsComm;

  const _CorrespondanceLocale({
    required this.nom,
    required this.producteur,
    this.millesime,
    required this.typeVin,
    this.appellation,
    this.region,
    this.pays,
    this.cepages = const [],
    this.metriques = const MenuWineRadarMetrics(),
    this.prix,
    this.devise,
    this.cleVin,
    required this.niveau,
    this.prixConstateMedian,
    this.prixConstateMin,
    this.nbObservationsComm,
  });

  /// Ce vin, tel qu'il est sur cette étiquette-ci.
  _CorrespondanceLocale sur({int? millesime, String? couleur, double? prix}) => _CorrespondanceLocale(
        nom: nom,
        producteur: producteur,
        millesime: millesime,
        typeVin: typeVin.isEmpty ? couleur ?? '' : typeVin,
        appellation: appellation,
        region: region,
        pays: pays,
        cepages: cepages,
        metriques: metriques,
        prix: prix,
        devise: devise,
        // Une autre année est un autre vin du catalogue.
        cleVin: millesime == null || millesime == this.millesime ? cleVin : null,
        niveau: niveau,
        prixConstateMedian: prixConstateMedian,
        prixConstateMin: prixConstateMin,
        nbObservationsComm: nbObservationsComm,
      );
}

/// Moteur 100 % Dart pur (`< 3 ms`, hors-ligne, `0 €`) associant les lignes OCR natives
/// (ML Kit Android / Apple Vision iOS) aux bouteilles physiques et aux 3 bases locales :
/// 1. Cave & Journal de dégustation de l'utilisateur ;
/// 2. Cache collectif/local vérifié (`CacheCollectifRayon`) ;
/// 3. Base encyclopédique embarquée (grandes cuvées, domaines, appellations).
///
/// Fournit également [corrigerHallucinationIa] pour empêcher Gemini de substituer un domaine
/// célèbre (« Tempier », « Pibarnon », « Thevenet ») lorsque l'OCR lit nettement un autre nom.
class MoteurReconnaissanceLocaleAr {
  MoteurReconnaissanceLocaleAr._();

  static const _uuid = Uuid();

  static const Set<String> _stopwordsViticoles = {
    'chateau', 'domaine', 'domaines', 'clos', 'maison', 'vin', 'vins', 'wine',
    'wines', 'grand', 'grands', 'cru', 'premier', 'appellation', 'controlee',
    'protegee', 'aop', 'aoc', 'igp', 'doc', 'docg', 'mis', 'bouteille', 'france',
    'produit', 'product', 'rouge', 'blanc', 'rose', 'red', 'white', 'cuvee',
    'reserve', 'selection', 'alc', 'vol', 'les', 'des', 'une', 'sur', 'par',
    'aux', 'pour', 'sans', 'avec', 'saint', 'sainte', 'vieilles', 'vignes',
    'brut', 'sec', 'demi', 'dry', 'estate', 'bottled', 'propriete', 'famille',
    'et', 'de', 'du', 'la', 'le', 'en', 'au', 'of', 'by', 'the',
  };

  static final RegExp _horsAlphaNum = RegExp(r'[^a-z0-9]+');
  static final RegExp _nomDeMaison =
      RegExp(r'^(chateau|domaine|mas|clos|bodegas?|cantina|tenuta|fattoria|castello|weingut|quinta) ');
  static final RegExp _regexMillesime = RegExp(r'\b(19[5-9]\d|20[0-2]\d)\b');

  // Index inversés paresseux pour une résolution locale < 1 ms même sur un grand catalogue embarqué.
  static Map<String, List<int>>? _indexDomainesParJeton;
  static Map<String, List<int>>? _indexCuveesParJeton;

  static void _assurerIndex() {
    if (_indexDomainesParJeton != null && _indexCuveesParJeton != null) return;
    final domIdx = <String, List<int>>{};
    const doms = FichesDomainesResolver.tousDomaines;
    for (var i = 0; i < doms.length; i++) {
      final vus = <String>{};
      for (final al in doms[i].alias) {
        for (final t in _jetonsDistinctifs(al)) {
          if (vus.add(t)) domIdx.putIfAbsent(t, () => []).add(i);
        }
      }
    }
    final cuvIdx = <String, List<int>>{};
    const cuvs = FichesCuveesResolver.toutesCuvees;
    for (var i = 0; i < cuvs.length; i++) {
      final vus = <String>{};
      for (final al in cuvs[i].alias) {
        for (final t in _jetonsDistinctifs(al)) {
          if (vus.add(t)) cuvIdx.putIfAbsent(t, () => []).add(i);
        }
      }
    }
    _indexDomainesParJeton = domIdx;
    _indexCuveesParJeton = cuvIdx;
  }

  /// Les mots des collerettes et des bandeaux de prix : ils ne nomment aucun vin.
  static const Set<String> _motsDePromo = {
    'save', 'saver', 'savers', 'saving', 'savings', 'sparks', 'clubcard', 'nectar', 'offer', 'offers',
    'special', 'deal', 'deals', 'price', 'prices', 'only', 'was', 'now', 'any', 'each', 'buy', 'for',
    'mix', 'match', 'new', 'wine', 'wines', 'promo', 'promotion', 'offre', 'offres', 'remise', 'lot',
    'prix', 'soit', 'economisez', 'achetes', 'gratuit', 'gratuite', 'carte', 'fidelite', 'vin', 'vins',
    'ahorra', 'oferta', 'precio', 'sconto', 'offerta', 'prezzo', 'under',
  };

  /// [texte] sans les mots de promo, à une lettre près pour les mots d'au moins 5 lettres (« SAVEN »).
  static String _sansPromo(String texte) => [
        for (final mot in _norm(texte).split(' '))
          if (!_motsDePromo.contains(mot) &&
              !(mot.length >= 5 &&
                  _motsDePromo.any((p) => p.length >= 5 && IdentiteBouteilleAr.distanceEditionAuPlus1(mot, p))))
            mot,
      ].join(' ');

  static String _norm(String? s) =>
      s == null || s.isEmpty ? '' : sansAccents(s).toLowerCase().replaceAll(_horsAlphaNum, ' ').trim();

  /// Similarité de Jaccard par trigrammes de caractères sur chaînes normalisées (`[0..1]`).
  /// Tolère les fautes OCR courantes (`Chatean Pibarnon`, `Dornaine Tempier`…).
  static double similariteTrigrammes(String a, String b) => similariteDesTrigrammes(trigrammes(a), trigrammes(b));

  /// Les trigrammes d'un texte, à garder quand on le compare plusieurs fois.
  static Set<String> trigrammes(String texte) {
    final n = _norm(texte);
    if (n.length < 3) return const {};
    final pad = '  $n ';
    return {for (var i = 0; i <= pad.length - 3; i++) pad.substring(i, i + 3)};
  }

  static double similariteDesTrigrammes(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final inter = a.length < b.length ? a.where(b.contains).length : b.where(a.contains).length;
    return inter / (a.length + b.length - inter);
  }

  static Set<String> _jetonsDistinctifs(String? s) {
    final n = _norm(s);
    if (n.isEmpty) return const {};
    return {
      for (final t in n.split(' '))
        if (t.length >= 3 && !_stopwordsViticoles.contains(t) && int.tryParse(t) == null) t,
    };
  }

  /// [jusqua] : on ne vend pas encore le vin de l'an prochain, et « 2029 » est un « 2023 » mal lu.
  static int? _extraireMillesime(String texte, {int minAnnee = 1950, int? jusqua}) {
    final derniere = jusqua ?? DateTime.now().year;
    final matches = _regexMillesime.allMatches(texte);
    final trouves = <int>{};
    for (final m in matches) {
      final an = int.tryParse(m.group(1) ?? '');
      if (an != null && an >= minAnnee && an <= derniere) {
        trouves.add(an);
      }
    }
    if (trouves.length == 1) return trouves.first;
    // Si plusieurs années (ex. date de fondation + millésime), prend la plus récente ≥ 1990.
    final recents = [for (final a in trouves) if (a >= 1990) a]..sort();
    return recents.isNotEmpty ? recents.last : null;
  }

  static String? _deduireCouleur(String texteNorm) {
    final pad = ' $texteNorm ';
    if (pad.contains(' champagne ') ||
        pad.contains(' cremant ') ||
        pad.contains(' brut ') ||
        pad.contains(' prosecco ') ||
        pad.contains(' cava ')) {
      return 'sparkling';
    }
    if (pad.contains(' rose ') || pad.contains(' rosato ') || pad.contains(' rosado ')) {
      return 'rose';
    }
    if (pad.contains(' blanc ') ||
        pad.contains(' aligote ') ||
        pad.contains(' chardonnay ') ||
        pad.contains(' sauvignon ') ||
        pad.contains(' riesling ') ||
        pad.contains(' chenin ') ||
        pad.contains(' chablis ') ||
        pad.contains(' white ')) {
      return 'white';
    }
    if (pad.contains(' rouge ') ||
        pad.contains(' pinot noir ') ||
        pad.contains(' mourvedre ') ||
        pad.contains(' syrah ') ||
        pad.contains(' gamay ') ||
        pad.contains(' merlot ') ||
        pad.contains(' cabernet ') ||
        pad.contains(' malbec ') ||
        pad.contains(' red ')) {
      return 'red';
    }
    return null;
  }

  /// L'étiquette de prix sous la bouteille, quand rien ne dit laquelle est la sienne : ce qui est écrit juste dessous.
  static PrixDuRail _prixSousBoite(BoiteBouteille boite, List<LigneOcrAr> toutesLignes) => PrixDuRail.lire([
        for (final l in toutesLignes)
          if (l.centreX >= boite.xmin - 0.06 &&
              l.centreX <= boite.xmax + 0.06 &&
              l.centreY >= boite.ymin + boite.hauteur * 0.65 &&
              l.centreY <= (boite.ymax + 0.24).clamp(0.0, 1.0))
            (texte: l.texte, hauteur: l.hauteur),
      ]);

  /// Une étiquette déjà séparée de ses voisines, avec l'étiquette de prix qui est la sienne : rien à deviner.
  ///
  /// [autreVin] : l'étiquette de prix nomme clairement un autre vin ; son nom ne sert pas, et son prix reste un doute.
  static ColonneOcrBouteille colonneDepuisEtiquette({
    required BoiteBouteille boite,
    required List<LigneOcrAr> lignes,
    required List<LigneOcrAr> lignesPrix,
    PrixDuRail? prix,
    bool autreVin = false,
  }) {
    final texte = [for (final l in lignes) l.texte].join(' ');
    // Le nom imprimé sur le rail complète l'étiquette, sans les prix ni les mots de promotion.
    final rail = autreVin
        ? ''
        : _sansPromo([for (final l in NomDuRail.lignesDuNom(lignesPrix)) PrixDuRail.sansMontants(l.texte)].join(' '));
    final p = prix ?? PrixDuRail.lire([for (final l in lignesPrix) (texte: l.texte, hauteur: l.hauteur)]);
    return ColonneOcrBouteille(
      boite: boite,
      lignes: [...lignes, ...lignesPrix],
      lignesEtiquette: lignes,
      texte: rail.length >= 6 ? '$texte $rail'.trim() : texte,
      millesime: _extraireMillesime(texte) ?? _extraireMillesime(rail),
      couleurIndice: NomSurEtiquette('$texte $rail').couleur,
      prix: autreVin ? p.douteux : p,
      duRail: autreVin || lignesPrix.isEmpty ? null : NomDuRail(lignesPrix, etiquette: texte),
    );
  }

  /// Assez de mots distincts pour nommer un vin sans montrer l'image : un cépage ou une région seuls ne suffisent pas.
  static bool texteAssezRiche(String texte) => NomSurEtiquette(texte).assezRiche;

  /// Regroupe les lignes OCR brutes par bouteille physique (contour existant ou colonne verticale).
  static List<ColonneOcrBouteille> regrouperLignesParBouteille(
    List<LigneOcrAr> lignes,
    List<ContourBouteilleDetecte> contours,
  ) {
    if (lignes.isEmpty) return const [];
    final parContour = <int, List<LigneOcrAr>>{};
    final orphelines = <LigneOcrAr>[];

    for (final l in lignes) {
      if (l.texte.trim().isEmpty) continue;
      var bestIdx = -1;
      var bestDist = double.infinity;
      for (var i = 0; i < contours.length; i++) {
        final c = contours[i];
        if (l.centreX >= c.xmin - 0.035 &&
            l.centreX <= c.xmax + 0.035 &&
            l.centreY >= c.ymin - 0.02 &&
            l.centreY <= c.ymax + 0.02) {
          final d = (l.centreX - c.centre.dx).abs();
          if (d < bestDist) {
            bestDist = d;
            bestIdx = i;
          }
        }
      }
      if (bestIdx >= 0) {
        parContour.putIfAbsent(bestIdx, () => []).add(l);
      } else {
        orphelines.add(l);
      }
    }

    final resultat = <ColonneOcrBouteille>[];
    for (final entry in parContour.entries) {
      final c = contours[entry.key];
      final ls = entry.value;
      final texte = [for (final x in ls) x.texte].join(' ');
      final norm = _norm(texte);
      final boite = c.boite;
      resultat.add(ColonneOcrBouteille(
        boite: boite,
        lignes: ls,
        texte: texte,
        millesime: _extraireMillesime(texte),
        couleurIndice: _deduireCouleur(norm),
        prix: _prixSousBoite(boite, lignes),
      ));
    }

    // Regroupe les lignes non associées à un contour en colonnes verticales (bouteilles ratées par les contours).
    final groupes = <List<LigneOcrAr>>[];
    final triees = [...orphelines]..sort((a, b) => a.centreX.compareTo(b.centreX));
    for (final l in triees) {
      List<LigneOcrAr>? cible;
      for (final g in groupes) {
        final memeColonne = g.any((o) =>
            (o.centreX - l.centreX).abs() <= 0.10 &&
            (o.centreY - l.centreY).abs() <= 0.24);
        if (memeColonne) {
          cible = g;
          break;
        }
      }
      if (cible != null) {
        cible.add(l);
      } else {
        groupes.add([l]);
      }
    }

    for (final g in groupes) {
      var x0 = 1.0, y0 = 1.0, x1 = 0.0, y1 = 0.0;
      for (final l in g) {
        x0 = math.min(x0, l.xmin);
        y0 = math.min(y0, l.ymin);
        x1 = math.max(x1, l.xmax);
        y1 = math.max(y1, l.ymax);
      }
      final w = math.max(0.10, x1 - x0);
      final cx = (x0 + x1) * 0.5;
      final boite = BoiteBouteille(
        ymin: (y0 - 0.14).clamp(0.0, 0.90),
        xmin: (cx - w * 0.58).clamp(0.0, 0.92),
        ymax: (y1 + 0.08).clamp(0.08, 1.0),
        xmax: (cx + w * 0.58).clamp(0.08, 1.0),
      );
      final texte = [for (final x in g) x.texte].join(' ');
      final norm = _norm(texte);
      resultat.add(ColonneOcrBouteille(
        boite: boite,
        lignes: g,
        texte: texte,
        millesime: _extraireMillesime(texte),
        couleurIndice: _deduireCouleur(norm),
        prix: _prixSousBoite(boite, lignes),
      ));
    }

    return resultat;
  }

  /// Reconnaît instantanément (`< 3 ms`) les bouteilles non encore ancrées grâce à l'OCR natif
  /// et aux 3 bases locales (Cave/Journal → Cache collectif → Cuvées/Domaines embarqués).
  static List<BouteilleEnRayon> reconnaitreBouteilles({
    required List<LigneOcrAr> lignes,
    required List<ContourBouteilleDetecte> contours,
    required List<AncreBouteilleAr> ancresExistantes,
    required ContexteDeCave contexteCave,
    required List<EntreeCacheVisuelRayon> entreesCache,
  }) {
    if (lignes.isEmpty) return const [];
    final colonnes = regrouperLignesParBouteille(lignes, contours);
    final out = <BouteilleEnRayon>[];
    final clesPrises = <String>{};

    for (final col in colonnes) {
      final centreX = col.boite.xmin + col.boite.largeur * 0.5;
      final centreY = col.boite.ymin + col.boite.hauteur * 0.45;
      if (centreX < 0.04 || centreX > 0.96 || centreY < 0.08 || centreY > 0.94) continue;
      final dejaAncree = ancresExistantes.any(
        (a) => (a.centre.dx - centreX).abs() <= 0.065 && (a.centre.dy - centreY).abs() <= 0.14,
      );
      if (dejaAncree) continue;

      final b = reconnaitreColonne(col, contexteCave: contexteCave, entreesCache: entreesCache);
      if (b != null && clesPrises.add('${b.cleVin}|${centreX.toStringAsFixed(1)}')) out.add(b);
    }

    return out;
  }

  /// Le vin de cette étiquette, s'il est dans la cave, le journal ou la mémoire collective, et que son nom est
  /// vraiment écrit dessus.
  static BouteilleEnRayon? reconnaitreColonne(
    ColonneOcrBouteille col, {
    required ContexteDeCave contexteCave,
    required List<EntreeCacheVisuelRayon> entreesCache,
  }) =>
      _bouteille(
        col,
        _resoudreColonne(
          col.texte,
          lignes: col.lignesEtiquette,
          millesimeOcr: col.millesime,
          prixLu: col.prix.prix,
          contexteCave: contexteCave,
          entreesCache: entreesCache,
        ),
      );

  /// Sans réseau, ou la limite du jour atteinte : ce que l'application sait de cette étiquette à elle seule.
  static BouteilleEnRayon? reconnaitreSansReseau(ColonneOcrBouteille col) => _bouteille(
        col,
        _resoudreEmbarque(col.texte,
            lignes: col.lignesEtiquette, millesimeOcr: col.millesime, prixLu: col.prix.prix),
      );

  static BouteilleEnRayon? _bouteille(ColonneOcrBouteille col, _CorrespondanceLocale? match) => match == null
      ? null
      : BouteilleEnRayon(
          vin: MenuWine(
            id: _uuid.v4(),
            name: match.nom,
            producer: match.producteur,
            vintage: match.millesime,
            wineType: match.typeVin,
            appellation: match.appellation,
            region: match.region,
            country: match.pays,
            grapes: match.cepages,
            // Le prix de ce rayon-ci, ou rien : celui d'un autre magasin est dans [prixConstateMedian].
            bottlePrice: col.prix.prix,
            metrics: match.metriques,
            devise: col.prix.devise ?? match.devise,
          ),
          boite: col.boite,
          prixApproche: col.prix.prix != null && !col.prix.sur,
          prixBarre: col.prix.ancien,
          remise: col.prix.remise,
          mentionPromo: col.prix.mention,
          promoLot: col.prix.lot,
          cleVin: match.cleVin ??
              EmpreinteEtiquette.cleVin(
                nom: match.nom,
                producteur: match.producteur,
                millesime: match.millesime,
                typeVin: match.typeVin,
              ),
          prixConstateMedian: match.prixConstateMedian,
          prixConstateMin: match.prixConstateMin,
          nbObservationsComm: match.nbObservationsComm,
        );

  /// Garde-fou anti-hallucination : lorsqu'une lecture Gemini contredit totalement l'identité
  /// vérifiée par OCR natif + DB locale dans la même boîte (ex. « Domaine Tempier » renvoyé sur
  /// « CHATEAU LA ROUVIERE », ou « Domaine Thevenet » sur « THEVENOT LE BRUN »), corrige le nom,
  /// le producteur (et le millésime si l'OCR lit une année unique nette).
  static BouteilleEnRayon corrigerHallucinationIa(
    BouteilleEnRayon brute,
    List<LigneOcrAr> lignesOcr, {
    required ContexteDeCave contexteCave,
    required List<EntreeCacheVisuelRayon> entreesCache,
  }) {
    final box = brute.boite;
    if (box == null || lignesOcr.isEmpty) return brute;

    final dansBoite = [
      for (final l in lignesOcr)
        if (l.centreX >= box.xmin - 0.02 &&
            l.centreX <= box.xmax + 0.02 &&
            l.centreY >= box.ymin - 0.02 &&
            l.centreY <= box.ymax + 0.02)
          l,
    ];
    if (dansBoite.isEmpty) return brute;

    final texte = [for (final l in dansBoite) l.texte].join(' ');
    final millesimeOcr = _extraireMillesime(texte, minAnnee: 1980);

    var majVin = brute.vin;
    var change = false;

    // 1. Vérification stricte de l'identité (sans tolérance d'édition pour détecter Thevenet ↔ Thevenot).
    final match = _resoudreColonne(
          texte,
          lignes: dansBoite,
          millesimeOcr: millesimeOcr,
          prixLu: brute.vin.bottlePrice,
          contexteCave: contexteCave,
          entreesCache: entreesCache,
        ) ??
        _resoudreEmbarque(texte, lignes: dansBoite, millesimeOcr: millesimeOcr, prixLu: brute.vin.bottlePrice);
    if (match != null) {
      Set<String> propres(String t) => MotsDuVin(_norm(t)).propres;
      final jetonsIa = propres('${brute.vin.producer} ${brute.vin.name}');
      final jetonsRef = propres('${match.producteur} ${match.nom}');
      final communsExact = jetonsIa.intersection(jetonsRef);
      final prodIa = propres(brute.vin.producer);
      final prodRef = propres(match.producteur);
      final prodContredit = prodRef.isNotEmpty && prodIa.isNotEmpty && prodIa.intersection(prodRef).isEmpty;
      if (jetonsRef.isNotEmpty && (communsExact.isEmpty || prodContredit)) {
        majVin = majVin.copyWith(
          name: communsExact.isEmpty ? match.nom : majVin.name,
          producer: match.producteur,
          appellation: match.appellation ?? majVin.appellation,
          region: match.region ?? majVin.region,
          country: match.pays ?? majVin.country,
        );
        change = true;
      }
    }

    // 2. Correction du millésime si l'OCR a lu une année unique nette différente (ou si Gemini a halluciné 1961…).
    if (millesimeOcr != null &&
        millesimeOcr >= 1980 &&
        majVin.vintage != millesimeOcr) {
      majVin = majVin.copyWith(vintage: millesimeOcr);
      change = true;
    }

    return change ? brute.copyWith(vin: majVin) : brute;
  }

  static List<VinDeMaCave>? _caveIndexee;
  static List<VinDejaGoute>? _journalIndexe;
  static List<EntreeCacheVisuelRayon>? _memoireIndexee;
  static IndexDesNoms<_CorrespondanceLocale> _indexPerso = IndexDesNoms(const []);
  static IndexDesNoms<_CorrespondanceLocale> _indexMemoire = IndexDesNoms(const []);
  static final Expando<(VinAChercher, _CorrespondanceLocale)> _preparees = Expando();

  static void _assurerIndexDesNoms(ContexteDeCave contexte, List<EntreeCacheVisuelRayon> memoire) {
    if (!identical(_caveIndexee, contexte.cave) || !identical(_journalIndexe, contexte.journal)) {
      _caveIndexee = contexte.cave;
      _journalIndexe = contexte.journal;
      _indexPerso = IndexDesNoms([
        for (final v in contexte.cave)
          if (EmpreinteEtiquette.estIdentiteFiable(nom: v.nom, producteur: v.producteur))
            (
              VinAChercher(nom: v.nom, producteur: v.producteur, couleur: v.couleur),
              _CorrespondanceLocale(nom: v.nom, producteur: v.producteur ?? '', typeVin: v.couleur ?? '', niveau: 1),
            ),
        for (final j in contexte.journal)
          if (EmpreinteEtiquette.estIdentiteFiable(nom: j.nom, producteur: j.producteur))
            (
              VinAChercher(nom: j.nom, producteur: j.producteur, couleur: j.couleur),
              _CorrespondanceLocale(nom: j.nom, producteur: j.producteur ?? '', typeVin: j.couleur ?? '', niveau: 1),
            ),
      ]);
    }
    if (!identical(_memoireIndexee, memoire)) {
      _memoireIndexee = memoire;
      // La mémoire est refaite à chaque vin appris : seuls ses nouveaux vins sont à préparer.
      _indexMemoire = IndexDesNoms([
        for (final e in memoire)
          if (EmpreinteEtiquette.estIdentiteFiable(nom: e.nom, producteur: e.producteur))
            _preparees[e] ??= (
              VinAChercher(nom: e.nom, producteur: e.producteur, couleur: e.typeVin, prix: e.prixMedian),
              _CorrespondanceLocale(
                nom: e.nom,
                producteur: e.producteur ?? '',
                millesime: e.millesime,
                typeVin: e.typeVin,
                appellation: e.appellation,
                region: e.region,
                pays: e.pays,
                cepages: e.cepages,
                metriques: e.metriques,
                prix: e.prixMedian,
                devise: e.devise,
                cleVin: e.cleVin,
                niveau: 2,
                prixConstateMedian: e.prixMedian,
                prixConstateMin: e.prixMin,
                nbObservationsComm: e.nbObservations,
              ),
            ),
      ]);
    }
  }

  /// Un vin donné par le serveur ou l'IA d'après le seul texte : ce texte le dit-il vraiment ?
  static bool texteConfirme(ColonneOcrBouteille col, {required String nom, String? producteur, String? couleur}) {
    if (!EmpreinteEtiquette.estNomme(nom: nom, producteur: producteur)) return false;
    final e = NomSurEtiquette(col.texte, lignes: col.lignesEtiquette, motConnu: _connu);
    final v = VinAChercher(nom: nom, producteur: producteur, couleur: couleur);
    return EmpreinteEtiquette.estIdentiteFiable(nom: nom, producteur: producteur) && e.preuve(v) != null || e.nommeSansMaison(v);
  }

  /// Le nom et le prix que le magasin a imprimés, avec le goût qu'a d'ordinaire un tel vin : de quoi montrer une bulle
  /// tout de suite, avant l'IA ou sans elle. `null` si l'étiquette de prix ne nomme rien de sûr.
  static BouteilleEnRayon? depuisLeRail(ColonneOcrBouteille col) {
    final r = col.duRail;
    final couleur = r?.couleur ?? col.couleurIndice;
    if (r == null || r.nom.isEmpty || couleur == null) return null;
    final lieu = CarnetTerroirResolver.trouverFiche(nom: r.nom);
    final cepages = [for (final c in r.mots.cepages) MotsDuVin.nomDuCepage(c)];
    final b = _bouteille(
      col,
      _CorrespondanceLocale(
        nom: r.nom,
        producteur: '',
        millesime: col.millesime,
        typeVin: couleur,
        appellation: lieu?.nomOfficiel,
        region: lieu?.region,
        pays: r.pays ?? lieu?.pays,
        cepages: cepages,
        niveau: 3,
      ),
    )!;
    final profil = ProfilDuVinDeCave.estimer(Wine(
      id: b.vin.id,
      name: r.nom,
      type: couleur,
      country: r.pays ?? lieu?.pays ?? '',
      region: lieu?.region ?? '',
      appellation: lieu?.nomOfficiel,
      grapes: [for (final c in cepages) Grape(name: c)],
    ));
    return b.copyWith(
      vin: b.vin.copyWith(
        metrics: MenuWineRadarMetrics(
          tannins: couleur == 'red' ? profil.tannin : 0,
          acidity: profil.acidity,
          body: profil.body,
          fruit: profil.fruit,
          oak: profil.oak,
          minerality: profil.minerality,
        ),
      ),
    );
  }

  /// Une réponse donnée d'après l'image, que l'étiquette lue par le téléphone contredit franchement.
  static bool texteDement(ColonneOcrBouteille col, {required String nom, String? producteur}) =>
      NomSurEtiquette(col.texte, lignes: col.lignesEtiquette).dement(VinAChercher(nom: nom, producteur: producteur));

  static bool _connu(String mot) => _indexPerso.connait(mot) || _indexMemoire.connait(mot);

  static _CorrespondanceLocale? _resoudreColonne(
    String texteBrut, {
    List<LigneOcrAr> lignes = const [],
    int? millesimeOcr,
    double? prixLu,
    required ContexteDeCave contexteCave,
    required List<EntreeCacheVisuelRayon> entreesCache,
  }) {
    if (_norm(texteBrut).length < 4) return null;
    _assurerIndexDesNoms(contexteCave, entreesCache);
    final etiquette = NomSurEtiquette(texteBrut, lignes: lignes, prix: prixLu, motConnu: _connu);
    final trouve = _indexPerso.chercher(etiquette) ?? _indexMemoire.chercher(etiquette);
    // Le millésime est celui de cette bouteille-ci, ou rien : pas celui de la cave.
    return trouve?.vin.sur(millesime: millesimeOcr, couleur: etiquette.couleur, prix: prixLu);
  }

  /// Les vins et les maisons embarqués dans l'application. On n'y trouve que la maison, ou un grand nom : ni notes,
  /// ni prix. À ne montrer que lorsque ni l'IA ni la mémoire collective ne peuvent répondre.
  static _CorrespondanceLocale? _resoudreEmbarque(
    String texteBrut, {
    List<LigneOcrAr> lignes = const [],
    int? millesimeOcr,
    double? prixLu,
  }) {
    final norm = _norm(texteBrut);
    if (norm.length < 4) return null;
    final pad = ' $norm ';
    final e = NomSurEtiquette(texteBrut, lignes: lignes, prix: prixLu, motConnu: _connu);
    final appellation = CarnetTerroirResolver.trouverFiche(nom: texteBrut);

    final connu = VinsConnus.trouver(nom: texteBrut, type: e.couleur);
    if (connu != null) {
      final v = connu.vin;
      if ([v.nom, ...v.alias].any((n) => e.preuve(VinAChercher(nom: n, producteur: v.de, couleur: v.couleur)) != null)) {
        final n = _norm(v.nom);
        return _CorrespondanceLocale(
          nom: [
            v.nom,
            for (final c in e.mots.cepages)
              if (MotsDuVin.nomDuCepage(c) case final c when !n.contains(_norm(c))) c,
          ].join(' '),
          // Un château est à la fois le vin et la maison.
          producteur: v.de ?? (_nomDeMaison.hasMatch(n) ? v.nom : ''),
          millesime: millesimeOcr,
          // Une maison sans cuvée précise fait souvent les trois couleurs.
          typeVin: e.couleur ?? (v.de != null || v.cepages.isNotEmpty ? v.couleur : ''),
          appellation: connu.appellation.generique ? appellation?.nomOfficiel : connu.appellation.nom,
          region: appellation?.region,
          pays: connu.appellation.pays,
          cepages: v.cepages,
          prix: prixLu,
          niveau: 3,
        );
      }
    }

    _assurerIndex();
    final jetons = _jetonsDistinctifs(texteBrut);
    for (final ci in {for (final t in jetons) ...?_indexCuveesParJeton![t]}) {
      final c = FichesCuveesResolver.toutesCuvees[ci];
      bool ecrit(String a) => _norm(a).length >= 3 && pad.contains(' ${_norm(a)} ');
      if (c.requisDomaine.isNotEmpty && !c.requisDomaine.any(ecrit)) continue;
      if (!c.alias.any((a) => _norm(a).length >= 5 && ecrit(a))) continue;
      return _CorrespondanceLocale(
        nom: c.nomCuvee,
        producteur: c.nomDomaine,
        millesime: millesimeOcr,
        typeVin: e.couleur ?? (c.couleurs.length == 1 ? c.couleurs.first : ''),
        appellation: appellation?.nomOfficiel,
        region: appellation?.region,
        pays: c.pays,
        prix: prixLu,
        niveau: 3,
      );
    }

    ({FicheDomaineEmbarquee fiche, String alias})? maison;
    for (final di in {for (final t in jetons) ...?_indexDomainesParJeton![t]}) {
      final d = FichesDomainesResolver.tousDomaines[di];
      for (final a in d.alias) {
        final an = _norm(a);
        if (!pad.contains(' $an ') || an.length <= (maison?.alias.length ?? 5)) continue;
        if (e.preuve(VinAChercher(nom: '', producteur: an)) != null) maison = (fiche: d, alias: an);
      }
    }
    if (maison == null) return null;
    final producteur = maison.fiche.nomOfficiel.replaceAll(RegExp(r'\s*\(.*\)'), '').trim();
    return _CorrespondanceLocale(
      nom: _nomDepuisLEtiquette(producteur, maison.alias, e, appellation?.nomOfficiel),
      producteur: producteur,
      millesime: millesimeOcr,
      typeVin: e.couleur ?? '',
      appellation: appellation?.nomOfficiel,
      region: appellation?.region ?? maison.fiche.region,
      pays: maison.fiche.pays,
      prix: prixLu,
      niveau: 3,
    );
  }

  /// D'un vin dont on ne connaît que la maison, le nom est ce que l'étiquette en dit : la marque, le lieu, le cépage.
  static String _nomDepuisLEtiquette(String producteur, String alias, NomSurEtiquette e, String? appellation) {
    String titre(String t) => [
          for (final m in t.split(' '))
            const {'de', 'du', 'des', 'del', 'la', 'le', 'les', 'y', 'et', 'di'}.contains(m) || m.isEmpty
                ? m
                : m[0].toUpperCase() + m.substring(1),
        ].join(' ');
    final marque = _norm(producteur).contains(alias) ? '' : titre(alias);
    final lieux = [
      for (final l in (appellation ?? '').split(RegExp(r' & |/')))
        l.replaceAll(RegExp(r'\s*\(.*\)|\s+(?:AOC|AOP|DOCG|DOCa|DOC|DO|IGT|IGP|GI|AVA|WO)\b.*$'), '').trim(),
    ].where((l) => l.isNotEmpty && ' ${e.texte} '.contains(' ${_norm(l)} ')).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final nom = [
      marque,
      if (lieux.isNotEmpty) lieux.first,
      for (final c in e.mots.cepages) MotsDuVin.nomDuCepage(c),
      if (e.couleur == 'rose') 'Rosé',
    ].where((x) => x.isNotEmpty).join(' ');
    return nom.isEmpty ? producteur : nom;
  }
}
