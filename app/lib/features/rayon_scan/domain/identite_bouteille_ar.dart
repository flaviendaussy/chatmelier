import 'dart:math' as math;

import '../../../shared/utils/sans_accents.dart';
import 'ancre_ar.dart';
import 'empreinte_etiquette.dart';
import 'nom_sur_etiquette.dart';
import 'rayon_scanne.dart';

/// Deux lectures parlent-elles de la même bouteille ? Et laquelle garder ?
///
/// Les règles viennent de vrais rayons : deux Bandol voisins ne sont pas le même vin, trois « Malbec » sur
/// trois étagères non plus, mais six Rioja identiques côte à côte n'en font qu'un.
class IdentiteBouteilleAr {
  IdentiteBouteilleAr._();

  static double iou(AncreBouteilleAr a, AncreBouteilleAr b) {
    final ix0 = math.max(a.xmin, b.xmin);
    final iy0 = math.max(a.ymin, b.ymin);
    final ix1 = math.min(a.xmax, b.xmax);
    final iy1 = math.min(a.ymax, b.ymax);
    if (ix1 <= ix0 || iy1 <= iy0) return 0.0;
    final inter = (ix1 - ix0) * (iy1 - iy0);
    final union = a.largeur * a.hauteur + b.largeur * b.hauteur - inter;
    return union > 0 ? inter / union : 0.0;
  }

  static String _norm(String s) => sansAccents(s).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static bool _memeCouleurEtAnnee(BouteilleEnRayon a, BouteilleEnRayon b, {bool ignorerMillesime = false}) {
    if (!ignorerMillesime && a.vin.vintage != null && b.vin.vintage != null && a.vin.vintage != b.vin.vintage) {
      return false;
    }
    // Ne jamais fusionner deux couleurs d'une même cuvée côte à côte (rosé et blanc).
    return a.vin.wineType.isEmpty ||
        b.vin.wineType.isEmpty ||
        a.vin.wineType.toLowerCase() == b.vin.wineType.toLowerCase();
  }

  static bool memeIdentiteStricte(BouteilleEnRayon a, BouteilleEnRayon b) {
    if (!_memeCouleurEtAnnee(a, b)) return false;
    final nomA = _norm(a.vin.name);
    if (nomA.isEmpty || nomA != _norm(b.vin.name)) return false;
    return _norm(a.vin.producer) == _norm(b.vin.producer);
  }

  /// Le même vin, lu à côté : une façade voisine, ou la même bouteille mal lue. Les deux ancres sont dans les
  /// coordonnées d'une même image.
  static bool memeVinProche(AncreBouteilleAr a, AncreBouteilleAr b) {
    final dx = (a.centre.dx - b.centre.dx).abs();
    final dy = (a.centre.dy - b.centre.dy).abs();
    // Même photo : les façades strictement identiques côte à côte ne font qu'une bulle, mais jamais deux
    // producteurs distincts (deux Bandol voisins) ni deux étagères.
    if (a.zoneId == b.zoneId && a.zoneId != 0) return iou(a, b) >= 0.55 || memeVinSurLaRangee(a, b, memeCapture: true);
    if (unNomGenerique(a, b)) return dx <= 0.90 && memeVinSurLaRangee(a, b, memeCapture: false);
    if (memeIdentiteVin(a.bouteille, b.bouteille) && dx <= 0.90 && dy <= 0.75) return true;
    // Tolère une erreur de lecture du millésime entre deux photos si les ancres sont proches.
    return memeIdentiteVin(a.bouteille, b.bouteille, ignorerMillesime: true) && dx <= 0.35 && dy <= 0.30;
  }

  /// Le même vin, lu sur deux étiquettes : la même rangée de bouteilles qui se touchent, ou deux endroits du rayon ?
  static bool memeRangee(AncreBouteilleAr a, AncreBouteilleAr b) {
    final d = a.centreEtiquette - b.centreEtiquette, p = math.max(a.largeur, b.largeur);
    // L'une au-dessus de l'autre : la bouteille, et son nom écrit sur l'étiquette de prix.
    if (d.dx.abs() <= 0.8 * p) return d.dy.abs() <= 1.5 * p;
    final bouteilles = (a.bouteille.nbFacings + b.bouteille.nbFacings) / 2;
    return d.dy.abs() <= 0.7 * p && d.dx.abs() <= 1.3 * p * bouteilles;
  }

  /// Une même rangée, lue en deux morceaux : entre ses bouteilles, une s'est mal laissé lire.
  static bool rangeeCoupee(AncreBouteilleAr a, AncreBouteilleAr b) {
    final d = a.centreEtiquette - b.centreEtiquette, p = math.max(a.largeur, b.largeur);
    final bouteilles = (a.bouteille.nbFacings + b.bouteille.nbFacings) / 2 + 1;
    return d.dy.abs() <= 0.7 * p &&
        d.dx.abs() <= 1.3 * p * bouteilles &&
        memeIdentiteVin(a.bouteille, b.bouteille) &&
        _prixCompatibles(a.bouteille, b.bouteille);
  }

  /// La même bouteille physique, d'après sa seule place.
  static bool memePlace(AncreBouteilleAr a, AncreBouteilleAr b) {
    final seuilDx = math.min(0.055, 0.45 * math.min(a.largeur, b.largeur));
    final dx = (a.centre.dx - b.centre.dx).abs();
    final dy = (a.centre.dy - b.centre.dy).abs();
    return dx <= seuilDx && dy <= 0.09 || iou(a, b) >= 0.35;
  }

  /// La même étiquette, à l'erreur de lecture près : moins de la moitié d'une bouteille.
  static bool memeEtiquette(AncreBouteilleAr a, AncreBouteilleAr b) {
    final d = a.centreEtiquette - b.centreEtiquette;
    return d.dx.abs() <= math.min(0.045, 0.38 * math.min(a.largeur, b.largeur)) && d.dy.abs() <= 0.06;
  }

  /// Écart vertical maximal entre deux bouteilles posées sur la même étagère.
  static const double memeRangeeDy = 0.14;

  /// « Malbec », « Rioja » ou « Bordeaux » seul : un nom que trois vins d'un même rayon peuvent porter.
  static bool unNomGenerique(AncreBouteilleAr a, AncreBouteilleAr b) =>
      !estFiable(a.bouteille) || !estFiable(b.bouteille);

  static bool estFiable(BouteilleEnRayon b) =>
      EmpreinteEtiquette.estIdentiteFiable(nom: b.vin.name, producteur: b.vin.producer);

  /// Assez pour une bulle, pas pour la mémoire commune.
  static bool estNommee(BouteilleEnRayon b) => EmpreinteEtiquette.estNomme(nom: b.vin.name, producteur: b.vin.producer);

  /// Le même vin répété côte à côte (les façades d'un supermarché) : la même étagère, et le même prix quand
  /// le nom est générique. Un « Malbec » à 8 £ en haut et un « Malbec » à 10 £ au milieu sont deux vins.
  static bool memeVinSurLaRangee(AncreBouteilleAr a, AncreBouteilleAr b, {required bool memeCapture}) {
    if ((a.centre.dy - b.centre.dy).abs() > memeRangeeDy) return false;
    final memeNom = memeCapture
        ? memeIdentiteStricte(a.bouteille, b.bouteille)
        : memeIdentiteVin(a.bouteille, b.bouteille);
    return memeNom && (!unNomGenerique(a, b) || _prixCompatibles(a.bouteille, b.bouteille));
  }

  static bool _prixCompatibles(BouteilleEnRayon a, BouteilleEnRayon b) {
    final pa = a.vin.bottlePrice;
    final pb = b.vin.bottlePrice;
    if (pa == null || pb == null) return true;
    return a.prixApproche || b.prixApproche ? (pa - pb).abs() < 1 : (pa - pb).abs() < 0.01;
  }

  /// Le prix à garder de deux lectures : celui qu'on a lu en entier, sinon le plus récent.
  static BouteilleEnRayon _auMeilleurPrix(BouteilleEnRayon b, BouteilleEnRayon ancien, BouteilleEnRayon nouveau) {
    final de = nouveau.vin.bottlePrice == null || nouveau.prixApproche && ancien.prixSur != null ? ancien : nouveau;
    return b.copyWith(vin: b.vin.copyWith(bottlePrice: de.vin.bottlePrice), prixApproche: de.prixApproche);
  }

  static const Set<String> _vides = {
    'chateau', 'domaine', 'clos', 'maison', 'cuvee', 'grand', 'cru', 'rouge', 'blanc', 'rose', 'vin',
    'de', 'du', 'des', 'la', 'le', 'les',
  };

  static final Expando<MotsDuVin> _motsParVin = Expando();
  static MotsDuVin _mots(BouteilleEnRayon b) =>
      _motsParVin[b.vin] ??= MotsDuVin(MotsDuVin.normaliser('${b.vin.producer} ${b.vin.name}'));

  static bool memeIdentiteVin(BouteilleEnRayon a, BouteilleEnRayon b, {bool ignorerMillesime = false}) {
    if (!_memeCouleurEtAnnee(a, b, ignorerMillesime: ignorerMillesime)) return false;
    Set<String> tokens(BouteilleEnRayon x) => {
          for (final t in _norm('${x.vin.producer} ${x.vin.name}').split(' '))
            if (t.length >= 3 && !_vides.contains(t) && int.tryParse(t) == null) t,
        };
    final ma = _mots(a), mb = _mots(b);
    if (!ma.memeCuvee(mb) || ma.rapport(mb) == RapportDeNoms.differents || !ma.memeMaison(mb)) return false;
    final ta = tokens(a);
    final tb = tokens(b);
    if (ta.isEmpty || tb.isEmpty) return false;
    var communs = ta.intersection(tb).length;
    if (communs == 0) {
      // Une lettre d'écart sur un nom d'au moins cinq lettres (« Menuda » et « Menude »).
      for (final x in ta) {
        if (x.length < 5) continue;
        if (tb.any((y) => y.length >= 5 && distanceEditionAuPlus1(x, y))) {
          communs++;
          break;
        }
      }
    }
    final minLen = math.min(ta.length, tb.length);
    final maxLen = math.max(ta.length, tb.length);
    // Un nom court générique (« Bandol ») ne doit jamais absorber un domaine précis voisin.
    if (minLen == 1 && maxLen >= 2) return false;
    return communs >= 1 && (communs == minLen || (communs >= 2 && communs / minLen >= 0.65));
  }

  /// Ce qu'on garde quand une nouvelle lecture tombe sur une bouteille déjà connue.
  static BouteilleEnRayon fusionner(
    BouteilleEnRayon ancien,
    BouteilleEnRayon nouveau, {
    required bool ancienDepuisCache,
    required bool nouveauDepuisCache,
  }) {
    final meme = memeIdentiteVin(ancien, nouveau);
    if (nouveauDepuisCache && !ancienDepuisCache) return meme ? _auMeilleurPrix(ancien, ancien, nouveau) : ancien;
    // Ne jamais dégrader un nom sûr (« Château La Rouvière ») avec un nom tronqué (« Chateau »).
    final tronque = !ancienDepuisCache && estFiable(ancien) && !estFiable(nouveau);
    if (!tronque && !meme) return nouveau;
    final b = tronque ? ancien : nouveau, vNew = nouveau.vin, vOld = ancien.vin;
    final fusion = b.copyWith(
      vin: b.vin.copyWith(
        devise: vNew.devise ?? vOld.devise,
        vintage: tronque ? vOld.vintage ?? vNew.vintage : null,
        pontDeCave: vNew.pontDeCave ?? vOld.pontDeCave,
      ),
      nbFacings: tronque ? null : math.max(ancien.nbFacings, nouveau.nbFacings),
      prixBarre: nouveau.prixBarre ?? ancien.prixBarre,
      remise: nouveau.remise ?? ancien.remise,
      mentionPromo: nouveau.mentionPromo ?? ancien.mentionPromo,
      promoLot: nouveau.promoLot ?? ancien.promoLot,
    );
    return _auMeilleurPrix(fusion, ancien, nouveau);
  }

  /// Les deux bulles d'une même rangée n'en font plus qu'une : [garde] apprend ce que seule [perdue] savait.
  static BouteilleEnRayon reunir(BouteilleEnRayon garde, BouteilleEnRayon perdue) {
    final b = fusionner(perdue, garde, ancienDepuisCache: true, nouveauDepuisCache: true);
    return b.copyWith(vin: b.vin.copyWith(vintage: garde.vin.vintage ?? perdue.vin.vintage));
  }

  /// Vrai si les deux mots ne diffèrent que d'une lettre au plus (ajoutée, ôtée ou remplacée).
  static bool distanceEditionAuPlus1(String a, String b) {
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
