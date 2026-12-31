import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../../../shared/utils/sans_accents.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiches_cuvees_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import '../data/cache_collectif_rayon.dart';
import '../data/ocr_ar_service.dart';
import 'detecteur_contours_bouteilles.dart';
import 'empreinte_etiquette.dart';
import 'identite_bouteille_ar.dart';
import 'rayon_scanne.dart';
import 'tracker_ar_rayon.dart';

/// Colonne verticale de texte OCR associée à une seule bouteille physique.
class ColonneOcrBouteille {
  final BoiteBouteille boite;
  final List<LigneOcrAr> lignes;
  final String texte;
  final int? millesime;
  final String? couleurIndice;
  final double? prixLu;
  final double? prixBarreLu;
  final String? mentionPromoLue;
  final String? promoLotLu;

  const ColonneOcrBouteille({
    required this.boite,
    required this.lignes,
    required this.texte,
    this.millesime,
    this.couleurIndice,
    this.prixLu,
    this.prixBarreLu,
    this.mentionPromoLue,
    this.promoLotLu,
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

  static const Set<String> _motsGeneriquesAppellation = {
    'bandol', 'bordeaux', 'bourgogne', 'champagne', 'chablis', 'sancerre',
    'provence', 'alsace', 'loire', 'rhone', 'cassis', 'medoc', 'margaux',
    'pauillac', 'pomerol', 'chianti', 'barolo', 'rioja', 'douro', 'prosecco',
    'aligote', 'chardonnay', 'sauvignon', 'pinot', 'merlot', 'syrah',
    'grenache', 'cabernet', 'riesling', 'chenin', 'mourvedre', 'gamay',
  };

  static final RegExp _horsAlphaNum = RegExp(r'[^a-z0-9]+');
  static final RegExp _lettresSeules = RegExp(r'[a-zA-ZÀ-ÿ]');
  static final RegExp _regexMillesime = RegExp(r'\b(19[5-9]\d|20[0-2]\d)\b');
  static final RegExp _regexPrix = RegExp(
    r'(?:(€|£|\$|chf)\s*(\d{1,3}(?:[.,]\d{1,2})?))|(?:(\d{1,3}(?:[.,]\d{1,2})?)\s*(€|£|\$|chf))',
    caseSensitive: false,
  );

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

  /// Sélectionne et priorise les colonnes OCR non encore ancrées pour l'envoi ultra-léger
  /// OCR-First (~600 octets) vers `scan-menu` (`mode: 'rayon_ar_ocr'`).
  static List<({int index, ColonneOcrBouteille colonne})> preparerColonnesPourOcrCloud({
    required List<ColonneOcrBouteille> colonnes,
    required List<AncreBouteilleAr> ancresExistantes,
    int maxColonnes = 10,
  }) {
    if (colonnes.isEmpty) return const [];
    final eligibles = <ColonneOcrBouteille>[];
    for (final col in colonnes) {
      final nbLettres = _lettresSeules.allMatches(_sansPromo(col.texte)).length;
      if (nbLettres < 4) continue;
      final cx = col.boite.xmin + col.boite.largeur * 0.5;
      final cy = col.boite.ymin + col.boite.hauteur * 0.45;
      final dejaAncree = ancresExistantes.any(
        (a) => (a.centre.dx - cx).abs() <= 0.065 && (a.centre.dy - cy).abs() <= 0.14,
      );
      if (dejaAncree) continue;
      eligibles.add(col);
    }
    eligibles.sort((a, b) {
      final da = ((a.boite.xmin + a.boite.largeur * 0.5) - 0.5).abs();
      final db = ((b.boite.xmin + b.boite.largeur * 0.5) - 0.5).abs();
      return da.compareTo(db);
    });
    final gardees = eligibles.take(maxColonnes).toList();
    return [for (var i = 0; i < gardees.length; i++) (index: i, colonne: gardees[i])];
  }

  /// Les mots des collerettes et des bandeaux de prix. Seuls, ils ne nomment aucun vin : les envoyer à
  /// l'IA coûtait 1,4 s d'attente et un scan de la limite du jour pour lire « SAVE 20% ».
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
  static double similariteTrigrammes(String a, String b) {
    final na = _norm(a);
    final nb = _norm(b);
    if (na.length < 3 || nb.length < 3) return 0.0;
    if (na == nb) return 1.0;
    Set<String> trigs(String s) {
      final pad = '  $s ';
      final out = <String>{};
      for (var i = 0; i <= pad.length - 3; i++) {
        out.add(pad.substring(i, i + 3));
      }
      return out;
    }

    final ta = trigs(na);
    final tb = trigs(nb);
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final inter = ta.intersection(tb).length;
    final union = ta.length + tb.length - inter;
    return union > 0 ? inter / union : 0.0;
  }

  static Set<String> _jetonsDistinctifs(String? s) {
    final n = _norm(s);
    if (n.isEmpty) return const {};
    return {
      for (final t in n.split(' '))
        if (t.length >= 3 && !_stopwordsViticoles.contains(t) && int.tryParse(t) == null) t,
    };
  }

  static bool _estJetonForteSingularite(String t) =>
      t.length >= 7 && !_stopwordsViticoles.contains(t) && !_motsGeneriquesAppellation.contains(t);

  static int? _extraireMillesime(String texte, {int minAnnee = 1950}) {
    final matches = _regexMillesime.allMatches(texte);
    final trouves = <int>{};
    for (final m in matches) {
      final an = int.tryParse(m.group(1) ?? '');
      if (an != null && an >= minAnnee && an <= 2029) {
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

  static final RegExp _regexPromoLot = RegExp(
    r'\b(?:\d\s*(?:for|pour)\s*(?:[£€$]|chf)?\s*\d{1,3}(?:[.,]\d{1,2})?(?:\s*(?:€|£|\$|chf))?|buy\s+\d+\s+save\s+\d+%)\b',
    caseSensitive: false,
  );
  static final RegExp _regexPromoMention = RegExp(
    r'(?:-\s*\d{1,2}\s*%|save\s*(?:[£€$]\s*\d+(?:[.,]\d{1,2})?|\d+%)|clubcard|nectar|sparks|was\s*[£€$]\s*\d)',
    caseSensitive: false,
  );

  /// AR V17 : Analyse enrichie du bandeau prix sous la bouteille (`+24 %` en Y, `±6 %` en X)
  /// capturant prix actuel, prix barré (`Was £14` / `£10`), remise fidélité (Clubcard/Nectar/Sparks)
  /// et offre par lot (`2 for £18`, `3 pour 2`, `Buy 6 save 25%`).
  static ({double? prix, double? prixBarre, String? mentionPromo, String? promoLot})
      _extraireInfosPrixSousBoite(BoiteBouteille boite, List<LigneOcrAr> toutesLignes) {
    final prixTrouves = <double>[];
    String? promoLot;
    String? mentionPromo;

    for (final l in toutesLignes) {
      final aligneX = l.centreX >= boite.xmin - 0.06 && l.centreX <= boite.xmax + 0.06;
      final sousOuDans = l.centreY >= boite.ymin + boite.hauteur * 0.65 &&
          l.centreY <= (boite.ymax + 0.24).clamp(0.0, 1.0);
      if (!aligneX || !sousOuDans) continue;
      final txt = l.texte.trim();
      if (txt.isEmpty) continue;

      if (promoLot == null) {
        final mLot = _regexPromoLot.firstMatch(txt);
        if (mLot != null) promoLot = mLot.group(0)!.trim();
      }
      if (mentionPromo == null) {
        final mPromo = _regexPromoMention.firstMatch(txt);
        if (mPromo != null) {
          mentionPromo = txt.length > 40 ? txt.substring(0, 40) : txt;
        }
      }
      final txtSansLot = txt.replaceAll(_regexPromoLot, ' ');
      for (final m in _regexPrix.allMatches(txtSansLot)) {
        final brut = (m.group(2) ?? m.group(3) ?? '').replaceAll(',', '.');
        final val = double.tryParse(brut);
        if (val != null && val >= 2.0 && val <= 5000.0) {
          if (!prixTrouves.any((p) => (p - val).abs() < 0.01)) {
            prixTrouves.add(val);
          }
        }
      }
    }

    if (prixTrouves.isEmpty) {
      return (prix: null, prixBarre: null, mentionPromo: mentionPromo, promoLot: promoLot);
    }
    if (prixTrouves.length == 1) {
      return (prix: prixTrouves.first, prixBarre: null, mentionPromo: mentionPromo, promoLot: promoLot);
    }
    prixTrouves.sort();
    return (
      prix: prixTrouves.first,
      prixBarre: prixTrouves.last > prixTrouves.first ? prixTrouves.last : null,
      mentionPromo: mentionPromo,
      promoLot: promoLot,
    );
  }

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
      final infosPrix = _extraireInfosPrixSousBoite(boite, lignes);
      resultat.add(ColonneOcrBouteille(
        boite: boite,
        lignes: ls,
        texte: texte,
        millesime: _extraireMillesime(texte),
        couleurIndice: _deduireCouleur(norm),
        prixLu: infosPrix.prix,
        prixBarreLu: infosPrix.prixBarre,
        mentionPromoLue: infosPrix.mentionPromo,
        promoLotLu: infosPrix.promoLot,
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
      final infosPrix = _extraireInfosPrixSousBoite(boite, lignes);
      resultat.add(ColonneOcrBouteille(
        boite: boite,
        lignes: g,
        texte: texte,
        millesime: _extraireMillesime(texte),
        couleurIndice: _deduireCouleur(norm),
        prixLu: infosPrix.prix,
        prixBarreLu: infosPrix.prixBarre,
        mentionPromoLue: infosPrix.mentionPromo,
        promoLotLu: infosPrix.promoLot,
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
    List<double>? Function(BoiteBouteille boite)? extracteurEmpreinteColonne,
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

      final empCol = extracteurEmpreinteColonne?.call(col.boite);
      final match = _resoudreColonne(
        col.texte,
        millesimeOcr: col.millesime,
        couleurOcr: col.couleurIndice,
        prixLu: col.prixLu,
        contexteCave: contexteCave,
        entreesCache: entreesCache,
        empreinteVisuelleColonne: empCol,
      );
      if (match == null) continue;
      final cle = match.cleVin ??
          EmpreinteEtiquette.cleVin(
            nom: match.nom,
            producteur: match.producteur,
            millesime: match.millesime,
            typeVin: match.typeVin,
          );
      if (!clesPrises.add('$cle|${centreX.toStringAsFixed(1)}')) continue;

      out.add(BouteilleEnRayon(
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
          bottlePrice: col.prixLu ?? match.prix,
          metrics: match.metriques,
          devise: match.devise,
        ),
        boite: col.boite,
        prixBarre: col.prixBarreLu,
        mentionPromo: col.mentionPromoLue,
        promoLot: col.promoLotLu,
        cleVin: cle,
        prixConstateMedian: match.prixConstateMedian,
        prixConstateMin: match.prixConstateMin,
        nbObservationsComm: match.nbObservationsComm,
      ));
    }

    return out;
  }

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
    final norm = _norm(texte);
    final millesimeOcr = _extraireMillesime(texte, minAnnee: 1980);
    final couleurOcr = _deduireCouleur(norm);

    var majVin = brute.vin;
    var change = false;

    // 1. Vérification stricte de l'identité (sans tolérance d'édition pour détecter Thevenet ↔ Thevenot).
    final match = _resoudreColonne(
      texte,
      millesimeOcr: millesimeOcr,
      couleurOcr: couleurOcr,
      prixLu: brute.vin.bottlePrice,
      contexteCave: contexteCave,
      entreesCache: entreesCache,
    );
    if (match != null) {
      final jetonsIa = _jetonsDistinctifs('${brute.vin.producer} ${brute.vin.name}')
          .difference(_motsGeneriquesAppellation);
      final jetonsRef = _jetonsDistinctifs('${match.producteur} ${match.nom}')
          .difference(_motsGeneriquesAppellation);
      final communsExact = jetonsIa.intersection(jetonsRef);
      final prodIa = _jetonsDistinctifs(brute.vin.producer).difference(_motsGeneriquesAppellation);
      final prodRef = _jetonsDistinctifs(match.producteur).difference(_motsGeneriquesAppellation);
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
        millesimeOcr <= 2029 &&
        majVin.vintage != millesimeOcr) {
      majVin = majVin.copyWith(vintage: millesimeOcr);
      change = true;
    }

    return change ? brute.copyWith(vin: majVin) : brute;
  }

  static _CorrespondanceLocale? _resoudreColonne(
    String texteBrut, {
    int? millesimeOcr,
    String? couleurOcr,
    double? prixLu,
    required ContexteDeCave contexteCave,
    required List<EntreeCacheVisuelRayon> entreesCache,
    List<double>? empreinteVisuelleColonne,
  }) {
    final norm = _norm(texteBrut);
    if (norm.length < 4) return null;
    final jetonsOcr = _jetonsDistinctifs(texteBrut);
    if (jetonsOcr.isEmpty) return null;
    final pad = ' $norm ';

    // Niveau 1 : Cave & Journal de dégustation de l'utilisateur
    _CorrespondanceLocale? best;
    double bestScore = 0.0;

    bool couleurCompatible(String? cOcr, String cRef) {
      if (cOcr == null || cOcr.isEmpty || cRef.isEmpty) return true;
      final o = cOcr.toLowerCase();
      final r = cRef.toLowerCase();
      if ((o == 'white' && r == 'red') || (o == 'red' && r == 'white')) return false;
      if ((o == 'white' && r == 'rose') || (o == 'red' && r == 'sparkling')) return false;
      return true;
    }

    void evaluerCandidat({
      required String nom,
      String? producteur,
      int? millesime,
      required String typeVin,
      String? appellation,
      String? region,
      String? pays,
      List<String> cepages = const [],
      MenuWineRadarMetrics metriques = const MenuWineRadarMetrics(),
      double? prix,
      String? devise,
      String? cleVin,
      required int niveau,
      double? prixConstateMedian,
      double? prixConstateMin,
      int? nbObservationsComm,
      List<double>? empreinteCandidat,
    }) {
      if (!EmpreinteEtiquette.estIdentiteFiable(nom: nom, producteur: producteur)) return;
      if (!couleurCompatible(couleurOcr, typeVin)) return;
      final refTexte = '${producteur ?? ''} $nom';
      final jetonsRef = _jetonsDistinctifs(refTexte);
      if (jetonsRef.isEmpty) return;

      final communs = _compterJetonsCommuns(jetonsOcr, jetonsRef);
      final matchDirect = communs.nb >= 2 ||
          (communs.nb == 1 && communs.meilleurJeton != null && _estJetonForteSingularite(communs.meilleurJeton!));

      // Second filet trigramme tolérant 1–2 fautes d'OCR (« Chatean Pibarnon », « Dornaine Tempier »).
      var matchTrigramme = false;
      var simTrig = 0.0;
      if (!matchDirect) {
        simTrig = similariteTrigrammes(texteBrut, refTexte);
        final aJetonLongProche = jetonsRef.any((r) =>
            r.length >= 6 &&
            !_motsGeneriquesAppellation.contains(r) &&
            jetonsOcr.any((o) => o.length >= 5 && _distanceEditionAuPlus1(o, r)));
        matchTrigramme = simTrig >= 0.56 && aJetonLongProche;
      }
      if (!matchDirect && !matchTrigramme) return;

      // Fusion tardive OCR + visuel (reranking uniquement, jamais autonome) quand deux candidats sont proches.
      double bonusVisuel = 0.0;
      if (empreinteVisuelleColonne != null &&
          empreinteVisuelleColonne.length == EmpreinteEtiquette.dimension &&
          empreinteCandidat != null &&
          empreinteCandidat.length == EmpreinteEtiquette.dimension) {
        final simVis = EmpreinteEtiquette.similariteCosinus(empreinteVisuelleColonne, empreinteCandidat);
        if (simVis > 0) bonusVisuel = simVis * 15.0; // équivaut à +0.15 relatif sur base ~100
      }

      final scoreBase = matchDirect
          ? (communs.nb * 100.0 + communs.nbExact * 20.0 + communs.longueurTotale)
          : (85.0 + simTrig * 60.0 + communs.longueurTotale);
      final score = scoreBase + (4 - niveau) * 10.0 + bonusVisuel;
      if (score > bestScore) {
        bestScore = score;
        best = _CorrespondanceLocale(
          nom: nom,
          producteur: producteur ?? '',
          millesime: millesimeOcr ?? millesime,
          typeVin: couleurOcr ?? typeVin,
          appellation: appellation,
          region: region,
          pays: pays,
          cepages: cepages,
          metriques: metriques,
          prix: prixLu ?? prix,
          devise: devise,
          cleVin: cleVin,
          niveau: niveau,
          prixConstateMedian: prixConstateMedian,
          prixConstateMin: prixConstateMin,
          nbObservationsComm: nbObservationsComm,
        );
      }
    }

    for (final v in contexteCave.cave) {
      evaluerCandidat(
        nom: v.nom,
        producteur: v.producteur,
        millesime: v.millesime,
        typeVin: v.couleur ?? couleurOcr ?? '',
        prix: v.prixAchat,
        devise: v.deviseAchat,
        niveau: 1,
      );
    }
    for (final j in contexteCave.journal) {
      evaluerCandidat(
        nom: j.nom,
        producteur: j.producteur,
        millesime: j.millesime,
        typeVin: j.couleur ?? couleurOcr ?? '',
        niveau: 1,
      );
    }
    if (best != null) return best;

    // Niveau 2 : Cache collectif / local fiable (jusqu'à 2 500 vins)
    for (final e in entreesCache) {
      if (!EmpreinteEtiquette.estIdentiteFiable(nom: e.nom, producteur: e.producteur)) continue;
      evaluerCandidat(
        nom: e.nom,
        producteur: e.producteur,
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
        empreinteCandidat: e.empreinte,
      );
    }
    if (best != null) return best;

    // Niveau 3a : Grandes cuvées / parcellaires vérifiés (avec respect strict de `requisDomaine`, indexé)
    _assurerIndex();
    final appFiche = CarnetTerroirResolver.trouverFiche(nom: texteBrut);
    final cuvIndices = <int>{};
    for (final t in jetonsOcr) {
      final liste = _indexCuveesParJeton![t];
      if (liste != null) cuvIndices.addAll(liste);
    }
    for (final ci in cuvIndices) {
      final c = FichesCuveesResolver.toutesCuvees[ci];
      if (c.requisDomaine.isNotEmpty) {
        final okDom = c.requisDomaine.any((r) {
          final rn = _norm(r);
          return rn.length >= 3 && pad.contains(' $rn ');
        });
        if (!okDom) continue;
      }
      var matchAlias = '';
      for (final al in c.alias) {
        final an = _norm(al);
        if (an.length >= 5 && pad.contains(' $an ') && an.length > matchAlias.length) {
          matchAlias = an;
        }
      }
      if (matchAlias.isNotEmpty) {
        final couleur = couleurOcr ?? (c.couleurs.length == 1 ? c.couleurs.first : '');
        return _CorrespondanceLocale(
          nom: c.nomCuvee,
          producteur: c.nomDomaine,
          millesime: millesimeOcr,
          typeVin: couleur,
          appellation: appFiche?.nomOfficiel,
          region: appFiche?.region,
          pays: c.pays,
          prix: prixLu,
          niveau: 3,
        );
      }
    }

    // Niveau 3b : Domaines embarqués vérifiés (indexé par jeton distinctif, jamais une simple appellation seule)
    String? bestDomNom;
    String? bestDomRegion;
    String? bestDomPays;
    var bestDomLen = 0;
    final domIndices = <int>{};
    for (final t in jetonsOcr) {
      final liste = _indexDomainesParJeton![t];
      if (liste != null) domIndices.addAll(liste);
    }
    for (final di in domIndices) {
      final d = FichesDomainesResolver.tousDomaines[di];
      for (final al in d.alias) {
        final an = _norm(al);
        if (an.isEmpty) continue;
        final mots = an.split(' ');
        if (an.length < 6 && mots.length < 2) continue;
        if (mots.length == 1 && _motsGeneriquesAppellation.contains(an)) continue;
        if (pad.contains(' $an ') && an.length > bestDomLen) {
          bestDomLen = an.length;
          bestDomNom = d.nomOfficiel;
          bestDomRegion = d.region;
          bestDomPays = d.pays;
        }
      }
    }
    if (bestDomNom != null) {
      return _CorrespondanceLocale(
        nom: appFiche != null ? '$bestDomNom ${appFiche.nomOfficiel}' : bestDomNom,
        producteur: bestDomNom,
        millesime: millesimeOcr,
        typeVin: couleurOcr ?? '',
        appellation: appFiche?.nomOfficiel,
        region: appFiche?.region ?? bestDomRegion,
        pays: bestDomPays,
        prix: prixLu,
        niveau: 3,
      );
    }

    return null;
  }

  static ({int nb, int nbExact, int longueurTotale, String? meilleurJeton}) _compterJetonsCommuns(
    Set<String> ocr,
    Set<String> ref,
  ) {
    var nb = 0;
    var nbExact = 0;
    var longTot = 0;
    String? meilleur;
    for (final r in ref) {
      if (ocr.contains(r)) {
        nb++;
        nbExact++;
        longTot += r.length;
        if (meilleur == null || r.length > meilleur.length) meilleur = r;
        continue;
      }
      if (r.length >= 5) {
        final hit = ocr.any((o) => o.length >= 5 && _distanceEditionAuPlus1(o, r));
        if (hit) {
          nb++;
          longTot += r.length;
          if (meilleur == null || r.length > meilleur.length) meilleur = r;
        }
      }
    }
    return (nb: nb, nbExact: nbExact, longueurTotale: longTot, meilleurJeton: meilleur);
  }

  static bool _distanceEditionAuPlus1(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    if (a == b) return true;
    var i = 0, j = 0, diff = 0;
    while (i < a.length && j < b.length) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        i++;
        j++;
        continue;
      }
      diff++;
      if (diff > 1) return false;
      if (a.length == b.length) {
        i++;
        j++;
      } else if (a.length > b.length) {
        i++;
      } else {
        j++;
      }
    }
    if (i < a.length || j < b.length) diff++;
    return diff <= 1;
  }
}
