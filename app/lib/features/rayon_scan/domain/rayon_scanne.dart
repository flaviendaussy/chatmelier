import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../../../shared/utils/langue.dart';
import '../../cellar/domain/wine.dart';
import '../../envies/domain/envie_vin.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../scan/domain/scan_result.dart';
import 'prix_de_rail.dart';

/// Position normalisée [0..1] d'une bouteille sur la photo du rayon (et futur ancrage V2/V3 AR).
class BoiteBouteille {
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;

  const BoiteBouteille({
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
  });

  double get largeur => (xmax - xmin).clamp(0.0, 1.0);
  double get hauteur => (ymax - ymin).clamp(0.0, 1.0);
  double get aire => largeur * hauteur;

  /// Point d'ancrage idéal sur l'étiquette (légèrement au-dessus du centre pour rester lisible).
  Offset get centre => Offset((xmin + xmax) / 2, ymin + hauteur * 0.45);

  Rect versRect(double largeurPhoto, double hauteurPhoto) => Rect.fromLTRB(
        xmin * largeurPhoto,
        ymin * hauteurPhoto,
        xmax * largeurPhoto,
        ymax * hauteurPhoto,
      );

  /// Intersection-over-Union avec une autre boîte (utilisé pour dédupliquer les bandes).
  double iou(BoiteBouteille autre) {
    final interX0 = math.max(xmin, autre.xmin);
    final interY0 = math.max(ymin, autre.ymin);
    final interX1 = math.min(xmax, autre.xmax);
    final interY1 = math.min(ymax, autre.ymax);
    final interW = math.max(0.0, interX1 - interX0);
    final interH = math.max(0.0, interY1 - interY0);
    final inter = interW * interH;
    if (inter <= 0) return 0;
    final union = aire + autre.aire - inter;
    return union <= 0 ? 0 : inter / union;
  }

  /// Union englobante de deux boîtes (utile quand deux bandes ou deux facings fusionnent).
  BoiteBouteille unir(BoiteBouteille autre) => BoiteBouteille(
        ymin: math.min(ymin, autre.ymin),
        xmin: math.min(xmin, autre.xmin),
        ymax: math.max(ymax, autre.ymax),
        xmax: math.max(xmax, autre.xmax),
      );

  /// Reprojette une boîte locale [0..1] d'une bande [y0..y1, x0..x1] dans la photo entière.
  BoiteBouteille reprojeterDepuisBande({
    required double y0,
    required double y1,
    double x0 = 0.0,
    double x1 = 1.0,
  }) {
    final h = (y1 - y0).clamp(0.01, 1.0);
    final l = (x1 - x0).clamp(0.01, 1.0);
    return BoiteBouteille(
      ymin: (y0 + ymin * h).clamp(0.0, 1.0),
      xmin: (x0 + xmin * l).clamp(0.0, 1.0),
      ymax: (y0 + ymax * h).clamp(0.0, 1.0),
      xmax: (x0 + xmax * l).clamp(0.0, 1.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'ymin': ymin,
        'xmin': xmin,
        'ymax': ymax,
        'xmax': xmax,
      };

  static BoiteBouteille? fromJson(Object? raw) {
    if (raw is Map) {
      final y0 = (raw['ymin'] as num?)?.toDouble();
      final x0 = (raw['xmin'] as num?)?.toDouble();
      final y1 = (raw['ymax'] as num?)?.toDouble();
      final x1 = (raw['xmax'] as num?)?.toDouble();
      if (y0 == null || x0 == null || y1 == null || x1 == null) return null;
      return BoiteBouteille(
        ymin: math.min(y0, y1).clamp(0.0, 1.0),
        xmin: math.min(x0, x1).clamp(0.0, 1.0),
        ymax: math.max(y0, y1).clamp(0.0, 1.0),
        xmax: math.max(x0, x1).clamp(0.0, 1.0),
      );
    }
    if (raw is List && raw.length == 4) {
      final vals = [for (final v in raw) (v as num?)?.toDouble()];
      if (vals.any((v) => v == null)) return null;
      final nums = vals.cast<double>();
      final scale = nums.reduce(math.max) > 1.5 ? 1000.0 : 1.0;
      return BoiteBouteille(
        ymin: math.min(nums[0] / scale, nums[2] / scale).clamp(0.0, 1.0),
        xmin: math.min(nums[1] / scale, nums[3] / scale).clamp(0.0, 1.0),
        ymax: math.max(nums[0] / scale, nums[2] / scale).clamp(0.0, 1.0),
        xmax: math.max(nums[1] / scale, nums[3] / scale).clamp(0.0, 1.0),
      );
    }
    return null;
  }
}

/// Statut d'apogée calculé localement pour une bouteille en rayon.
enum StatutApogeeRayon {
  pretCeSoir,
  apogee,
  aEncaver,
  aOuvrirVite,
  inconnu,
}

class InfoApogeeRayon {
  final StatutApogeeRayon statut;
  final int? debut;
  final int? picDebut;
  final int? picFin;
  final int? fin;

  const InfoApogeeRayon({
    required this.statut,
    this.debut,
    this.picDebut,
    this.picFin,
    this.fin,
  });

  bool get estPretPourCeSoir =>
      statut == StatutApogeeRayon.pretCeSoir ||
      statut == StatutApogeeRayon.apogee ||
      statut == StatutApogeeRayon.aOuvrirVite;

  String? get plage => debut != null && fin != null ? '$debut–$fin' : null;
}

/// Une bouteille (ou un bloc de facings identiques) repérée dans un rayon.
class BouteilleEnRayon {
  final MenuWine vin;
  final int photoIndex;
  final BoiteBouteille? boite;

  /// Les livres ont été lues, pas vraiment les pence : une étiquette électronique les écrit minuscules. Un tel prix
  /// s'affiche « ~£14 », ne se compare à rien et n'entre pas dans la mémoire commune des prix.
  final bool prixApproche;
  final double? prixBarre;

  /// « Save £3 », écrit sur l'étiquette de prix.
  final double? remise;
  final String? mentionPromo;
  final String? promoLot;
  final String? certificationBio;
  final int nbFacings;
  final bool estMarqueDistributeur;

  // Mémoire collective anonymisée (Rayon WOW V4 : prix constaté ailleurs, clé canonique, EAN)
  final String? cleVin;
  final double? prixConstateMedian;
  final double? prixConstateMin;
  final int? nbObservationsComm;

  // Enrichissements 100 % locaux (calculés à la volée par EnrichisseurRayon)
  final InfoApogeeRayon? apogee;
  final bool estDomaineIdentifie;
  final String? ficheDomaineId;
  final String? ficheTerroirId;
  final EnvieVin? envie;
  final double? scoreAccordPlat;
  final String? raisonAccordPlat;
  final Map<String, double> scoresConvives;

  const BouteilleEnRayon({
    required this.vin,
    this.photoIndex = 0,
    this.boite,
    this.prixApproche = false,
    this.prixBarre,
    this.remise,
    this.mentionPromo,
    this.promoLot,
    this.certificationBio,
    this.nbFacings = 1,
    this.estMarqueDistributeur = false,
    this.cleVin,
    this.prixConstateMedian,
    this.prixConstateMin,
    this.nbObservationsComm,
    this.apogee,
    this.estDomaineIdentifie = false,
    this.ficheDomaineId,
    this.ficheTerroirId,
    this.envie,
    this.scoreAccordPlat,
    this.raisonAccordPlat,
    this.scoresConvives = const {},
  });

  /// Le prix, quand on l'a lu en entier.
  double? get prixSur => prixApproche ? null : vin.bottlePrice;

  /// « £13.99 », ou « ~£14 » quand les pence ne sont pas sûrs ; `null` sans prix.
  String? get prixAffiche {
    final p = vin.bottlePrice ?? 0;
    if (p <= 0) return null;
    return prixApproche ? '~${vin.formaterPrix(p.roundToDouble())}' : vin.formaterPrix(p);
  }

  /// Ce que la promotion fait gagner, en monnaie : « -£3.50 ».
  String? get economieAffichee {
    final p = prixSur ?? 0, avant = prixBarre ?? 0;
    final gain = p > 0 && avant > p + 0.05 ? avant - p : remise ?? 0;
    return gain > 0 ? '-${vin.formaterPrix(gain)}' : null;
  }

  /// Le même vin, au prix écrit sur son étiquette de rail. [siMeilleur] : seulement s'il apprend quelque chose, un prix
  /// qui manquait ou les pence dont on doutait.
  BouteilleEnRayon auPrixDe(PrixDuRail rail, {bool siMeilleur = false}) {
    final avant = vin.bottlePrice, lu = rail.prix;
    final pareils = avant != null && lu != null && (avant - lu).abs() < 0.005;
    // Cinq fois plus ou moins cher : l'une des deux lectures est fausse, et on ne sait pas laquelle.
    final sansRapport = avant != null && lu != null && (avant / lu > 5 || lu / avant > 5);
    final prendre = lu != null && !sansRapport && (!siMeilleur || avant == null || prixApproche && rail.sur);
    return copyWith(
      vin: prendre ? vin.copyWith(bottlePrice: lu) : vin,
      prixApproche: pareils
          ? prixApproche && !rail.sur
          : prendre
              ? !rail.sur
              : prixApproche || sansRapport && !siMeilleur,
      prixBarre: prixBarre ?? (prendre ? rail.ancien : null),
      remise: remise ?? (sansRapport ? null : rail.remise),
      mentionPromo: mentionPromo ?? rail.mention,
      promoLot: promoLot ?? rail.lot,
    );
  }

  bool get aUnePromo {
    if ((mentionPromo ?? '').trim().isNotEmpty) return true;
    if ((promoLot ?? '').trim().isNotEmpty || (remise ?? 0) > 0) return true;
    final p = vin.bottlePrice;
    final ob = prixBarre;
    return p != null && ob != null && ob > p;
  }

  /// Pourcentage de réduction calculé si prix barré et prix promo sont tous deux lus.
  int? get pourcentagePromo {
    final p = prixSur;
    final ob = prixBarre;
    if (p == null || ob == null || ob <= p || ob <= 0) return null;
    return ((ob - p) / ob * 100).round().clamp(1, 95);
  }

  /// Libellé promo court pour les bulles (« -25 % », mention du rayon ou promo lot « 2+1 »).
  String? get badgePromoCourt {
    final pct = pourcentagePromo;
    if (pct != null) return '-$pct %';
    final m = mentionPromo?.trim();
    if (m != null && m.isNotEmpty) return m;
    final lot = promoLot?.trim();
    if (lot != null && lot.isNotEmpty) return lot;
    return null;
  }

  /// Libellé court du label environnemental (« Bio », « Biodyn. », « HVE »).
  String? get badgeBioCourt => switch ((certificationBio ?? '').trim().toLowerCase()) {
        'bio' => tr('Bio', 'Organic'),
        'biodynamie' => tr('Biodyn.', 'Biodyn.'),
        'hve' => 'HVE',
        _ => null,
      };

  /// Comparaison avec le prix payé dans la cave personnelle (même devise, format standard 750 ml).
  ({double prixCave, String devise, int ecartPct})? get comparaisonPrixCave {
    final pont = vin.pontDeCave;
    if (pont == null || pont.type != TypeDeLien.enCave) return null;
    final pCave = pont.prixAchat;
    final devCave = pont.deviseAchat;
    final pRayon = prixSur;
    if (pCave == null || pCave <= 0 || pRayon == null || pRayon <= 0) return null;
    if (vin.contenanceAffichee != null) return null;
    if (vin.devise != null && devCave != null && vin.devise != devCave) return null;
    final ecartPct = ((pRayon - pCave) / pCave * 100).round();
    return (prixCave: pCave, devise: devCave ?? vin.devise ?? 'EUR', ecartPct: ecartPct);
  }

  /// Écart en % par rapport au prix médian constaté ailleurs par la communauté (> 0 = moins cher ici).
  int? get ecartPrixConstatePct {
    final p = prixSur;
    final med = prixConstateMedian;
    if (p == null || med == null || p <= 0 || med <= 0) return null;
    return ((med - p) / med * 100).round();
  }

  /// Vrai quand le prix lu en rayon est nettement sous le prix médian constaté (>= 10 % moins cher).
  bool get estSousPrixConstate => (ecartPrixConstatePct ?? 0) >= 10;

  /// Libellé court pour une vraie bonne affaire vérifiée vs prix constaté ailleurs (ex. « -18 % prix »).
  String? get badgePrixConstateCourt {
    final pct = ecartPrixConstatePct;
    if (pct == null || pct < 10) return null;
    return tr('-{p} % constaté', '-{p}% vs avg', {'p': pct});
  }

  /// Hauteur d'étagère estimée depuis `boite.centre.dy` (Haut / Milieu / Bas) pour retrouver
  /// la bouteille en un coup d'œil lors d'un balayage d'allée (V2).
  String? get hauteurEtagere {
    final b = boite;
    if (b == null) return null;
    final y = b.centre.dy;
    if (y < 0.34) return tr('Haut', 'Top');
    if (y <= 0.67) return tr('Milieu', 'Middle');
    return tr('Bas', 'Bottom');
  }

  /// Repère court de localisation dans le rayon (ex. « Section 2 · Milieu »).
  String? repereDansLeRayon({required int nbSections}) {
    final h = hauteurEtagere;
    if (nbSections > 1) {
      final sec = tr('Section {n}', 'Section {n}', {'n': photoIndex + 1});
      return h != null ? '$sec · $h' : sec;
    }
    return h;
  }

  BouteilleEnRayon copyWith({
    MenuWine? vin,
    int? photoIndex,
    BoiteBouteille? boite,
    bool effacerBoite = false,
    bool sansPrix = false,
    bool? prixApproche,
    double? prixBarre,
    double? remise,
    String? mentionPromo,
    String? promoLot,
    String? certificationBio,
    int? nbFacings,
    bool? estMarqueDistributeur,
    String? cleVin,
    double? prixConstateMedian,
    double? prixConstateMin,
    int? nbObservationsComm,
    InfoApogeeRayon? apogee,
    bool? estDomaineIdentifie,
    String? ficheDomaineId,
    String? ficheTerroirId,
    EnvieVin? envie,
    bool effacerEnvie = false,
    double? scoreAccordPlat,
    String? raisonAccordPlat,
    bool effacerAccord = false,
    Map<String, double>? scoresConvives,
  }) =>
      BouteilleEnRayon(
        vin: sansPrix ? (vin ?? this.vin).copyWith(sansPrix: true) : vin ?? this.vin,
        photoIndex: photoIndex ?? this.photoIndex,
        boite: effacerBoite ? null : (boite ?? this.boite),
        prixApproche: !sansPrix && (prixApproche ?? this.prixApproche),
        prixBarre: sansPrix ? null : (prixBarre ?? this.prixBarre),
        remise: sansPrix ? null : (remise ?? this.remise),
        mentionPromo: sansPrix ? null : (mentionPromo ?? this.mentionPromo),
        promoLot: sansPrix ? null : (promoLot ?? this.promoLot),
        certificationBio: certificationBio ?? this.certificationBio,
        nbFacings: nbFacings ?? this.nbFacings,
        estMarqueDistributeur: estMarqueDistributeur ?? this.estMarqueDistributeur,
        cleVin: cleVin ?? this.cleVin,
        prixConstateMedian: prixConstateMedian ?? this.prixConstateMedian,
        prixConstateMin: prixConstateMin ?? this.prixConstateMin,
        nbObservationsComm: nbObservationsComm ?? this.nbObservationsComm,
        apogee: apogee ?? this.apogee,
        estDomaineIdentifie: estDomaineIdentifie ?? this.estDomaineIdentifie,
        ficheDomaineId: ficheDomaineId ?? this.ficheDomaineId,
        ficheTerroirId: ficheTerroirId ?? this.ficheTerroirId,
        envie: effacerEnvie ? null : (envie ?? this.envie),
        scoreAccordPlat: effacerAccord ? null : (scoreAccordPlat ?? this.scoreAccordPlat),
        raisonAccordPlat: effacerAccord ? null : (raisonAccordPlat ?? this.raisonAccordPlat),
        scoresConvives: scoresConvives ?? this.scoresConvives,
      );

  /// Convertit vers [ScanResult] pour ouvrir `/review` (cave) ou `/scan/deguster` sans nouvel appel IA.
  ScanResult versScanResult() => ScanResult(
        name: vin.name,
        producer: vin.producer.trim().isEmpty ? null : vin.producer.trim(),
        vintage: vin.vintage,
        wineType: vin.wineType,
        country: vin.country ?? '',
        region: vin.region ?? '',
        appellation: vin.appellation,
        grapes: [for (final g in vin.grapes) Grape(name: g)],
        idealDrinkingStart: apogee?.debut,
        idealDrinkingEnd: apogee?.fin,
        peakDrinkingStart: apogee?.picDebut,
        peakDrinkingEnd: apogee?.picFin,
        foodPairings: vin.foodPairings,
        summary: (vin.sommelierComment ?? '').trim().isEmpty ? null : vin.sommelierComment,
        estimatedMarketValue: vin.bottlePrice,
        estimatedValueCurrency: vin.devise ?? 'EUR',
      );

  Map<String, dynamic> toJson() => {
        'vin': vin.toJson(),
        'photoIndex': photoIndex,
        if (boite != null) 'boite': boite!.toJson(),
        if (prixApproche) 'prixApproche': true,
        if (prixBarre != null) 'prixBarre': prixBarre,
        if (remise != null) 'remise': remise,
        if (mentionPromo != null) 'mentionPromo': mentionPromo,
        if (promoLot != null) 'promoLot': promoLot,
        if (certificationBio != null) 'certificationBio': certificationBio,
        'nbFacings': nbFacings,
        'estMarqueDistributeur': estMarqueDistributeur,
        if (cleVin != null) 'cleVin': cleVin,
        if (prixConstateMedian != null) 'prixConstateMedian': prixConstateMedian,
        if (prixConstateMin != null) 'prixConstateMin': prixConstateMin,
        if (nbObservationsComm != null) 'nbObservationsComm': nbObservationsComm,
      };

  factory BouteilleEnRayon.fromJson(Map<String, dynamic> json) => BouteilleEnRayon(
        vin: MenuWine.fromJson(Map<String, dynamic>.from(json['vin'] as Map)),
        photoIndex: (json['photoIndex'] as num?)?.toInt() ?? 0,
        boite: BoiteBouteille.fromJson(json['boite']),
        prixApproche: json['prixApproche'] == true,
        prixBarre: (json['prixBarre'] as num?)?.toDouble(),
        remise: (json['remise'] as num?)?.toDouble(),
        mentionPromo: json['mentionPromo']?.toString(),
        promoLot: json['promoLot']?.toString(),
        certificationBio: json['certificationBio']?.toString(),
        nbFacings: (json['nbFacings'] as num?)?.toInt() ?? 1,
        estMarqueDistributeur: json['estMarqueDistributeur'] == true,
        cleVin: json['cleVin']?.toString(),
        prixConstateMedian: (json['prixConstateMedian'] as num?)?.toDouble(),
        prixConstateMin: (json['prixConstateMin'] as num?)?.toDouble(),
        nbObservationsComm: (json['nbObservationsComm'] as num?)?.toInt(),
      );
}

/// Métadonnées d'une photo source du rayon (chemin local conservé pour réouverture).
class PhotoDuRayon {
  final int index;
  final String cheminLocal;
  final int largeur;
  final int hauteur;

  const PhotoDuRayon({
    required this.index,
    required this.cheminLocal,
    required this.largeur,
    required this.hauteur,
  });

  double get ratio => hauteur > 0 ? largeur / hauteur : 0.75;

  Map<String, dynamic> toJson() => {
        'index': index,
        'cheminLocal': cheminLocal,
        'largeur': largeur,
        'hauteur': hauteur,
      };

  factory PhotoDuRayon.fromJson(Map<String, dynamic> json) => PhotoDuRayon(
        index: (json['index'] as num?)?.toInt() ?? 0,
        cheminLocal: (json['cheminLocal'] ?? '').toString(),
        largeur: (json['largeur'] as num?)?.toInt() ?? 1080,
        hauteur: (json['hauteur'] as num?)?.toInt() ?? 1440,
      );
}

/// Résultat complet d'un scan de rayon (1 à 3 photos en V1 ; extensible aux keyframes V2 et AR V3).
class RayonScanne {
  final String id;
  final String? nomMagasin;
  final DateTime scanneLe;
  final String? devise;
  final List<PhotoDuRayon> photos;
  final List<BouteilleEnRayon> bouteilles;
  final String? platInitial;
  final double? budgetMaxInitial;

  /// Vrai lorsque ce scan vient du mode « Balayage continu » (V2, plusieurs sections d'allée).
  final bool estBalayage;

  const RayonScanne({
    required this.id,
    this.nomMagasin,
    required this.scanneLe,
    this.devise,
    required this.photos,
    required this.bouteilles,
    this.platInitial,
    this.budgetMaxInitial,
    this.estBalayage = false,
  });

  RayonScanne copyWith({
    String? nomMagasin,
    List<BouteilleEnRayon>? bouteilles,
    String? platInitial,
    double? budgetMaxInitial,
    bool? estBalayage,
  }) =>
      RayonScanne(
        id: id,
        nomMagasin: nomMagasin ?? this.nomMagasin,
        scanneLe: scanneLe,
        devise: devise,
        photos: photos,
        bouteilles: bouteilles ?? this.bouteilles,
        platInitial: platInitial ?? this.platInitial,
        budgetMaxInitial: budgetMaxInitial ?? this.budgetMaxInitial,
        estBalayage: estBalayage ?? this.estBalayage,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (nomMagasin != null) 'nomMagasin': nomMagasin,
        'scanneLe': scanneLe.toIso8601String(),
        if (devise != null) 'devise': devise,
        'photos': [for (final p in photos) p.toJson()],
        'bouteilles': [for (final b in bouteilles) b.toJson()],
        if (platInitial != null) 'platInitial': platInitial,
        if (budgetMaxInitial != null) 'budgetMaxInitial': budgetMaxInitial,
        if (estBalayage) 'estBalayage': true,
      };

  factory RayonScanne.fromJson(Map<String, dynamic> json) => RayonScanne(
        id: (json['id'] ?? '').toString(),
        nomMagasin: json['nomMagasin']?.toString(),
        scanneLe: DateTime.tryParse('${json['scanneLe'] ?? ''}') ?? DateTime.now(),
        devise: json['devise']?.toString(),
        photos: [
          for (final p in (json['photos'] as List? ?? const []))
            if (p is Map) PhotoDuRayon.fromJson(Map<String, dynamic>.from(p)),
        ],
        bouteilles: [
          for (final b in (json['bouteilles'] as List? ?? const []))
            if (b is Map) BouteilleEnRayon.fromJson(Map<String, dynamic>.from(b)),
        ],
        platInitial: json['platInitial']?.toString(),
        budgetMaxInitial: (json['budgetMaxInitial'] as num?)?.toDouble(),
        estBalayage: json['estBalayage'] == true,
      );
}
