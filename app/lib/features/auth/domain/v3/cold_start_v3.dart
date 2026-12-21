import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/sans_accents.dart';
import '../../../cellar/domain/bottle.dart';
import '../../../cellar/domain/vins_connus/vins_connus.dart';
import '../../../cellar/domain/wine.dart';
import '../palais.dart';
import 'familles_v3.dart';
import 'poles_de_plaisir.dart';
import 'signatures_stylistiques.dart';

/// Un des 16 vins archétypes du Cold Start V3 (8 rouges + 8 blancs/bulles/doux),
/// couvrant l'ensemble de l'espace sensoriel 6D pour les duels Bradley-Terry actifs.
class ArchetypeVinV3 {
  final String id;
  final String nomFr;
  final String nomEn;
  final String regionFr;
  final String regionEn;
  final String descriptionFr;
  final String descriptionEn;
  final FamilleV3 famille;
  final VecteurVinV3 vecteur;
  final Set<SignatureStylistique> signatures;

  const ArchetypeVinV3({
    required this.id,
    required this.nomFr,
    required this.nomEn,
    required this.regionFr,
    required this.regionEn,
    required this.descriptionFr,
    required this.descriptionEn,
    required this.famille,
    required this.vecteur,
    this.signatures = const {},
  });

  String get nom => tr(nomFr, nomEn);
  String get region => tr(regionFr, regionEn);
  String get description => tr(descriptionFr, descriptionEn);
}

/// Réponses aux 3 repères boissons de la voie Débutant (Cold Start V3).
///
/// Poids global strictement borné à `m = 1.5`, et s'efface linéairement jusqu'à `0.0`
/// dès que l'utilisateur atteint 3 vraies dégustations.
enum ReponseCafeChocolat { aime, neutre, rejette }

enum ReponseAgrumesPoire { agrumes, neutre, poireMure }

enum ReponseCidreThe { secBrut, neutre, douxSucre }

class ReperesBoissons {
  static const double poidsMax = 1.5;
  static const int seuilEffacementDegustations = 3;

  final ReponseCafeChocolat? cafeChocolat;
  final ReponseAgrumesPoire? agrumesPoire;
  final ReponseCidreThe? cidreThe;

  const ReperesBoissons({
    this.cafeChocolat,
    this.agrumesPoire,
    this.cidreThe,
  });

  bool get estRenseigne => cafeChocolat != null || agrumesPoire != null || cidreThe != null;

  /// Facteur de survie du prior boissons : `1.0` à 0 dégustation, `0.0` dès 3 vraies dégustations.
  static double facteurSurvie(int nbVraiesDegustations) {
    if (nbVraiesDegustations >= seuilEffacementDegustations) return 0.0;
    final n = nbVraiesDegustations < 0 ? 0 : nbVraiesDegustations;
    return (seuilEffacementDegustations - n) / seuilEffacementDegustations;
  }

  /// Poids effectif dans le moteur (borné à `1.5`, nul dès 3 dégustations).
  double poidsEffectif(int nbVraiesDegustations) =>
      estRenseigne ? poidsMax * facteurSurvie(nbVraiesDegustations) : 0.0;

  /// Léger soupçon non bloquant sur les tanins (poids `0.4`) si rejet du café noir / chocolat 85 %.
  double get soupconAversionTanins => cafeChocolat == ReponseCafeChocolat.rejette ? 0.4 : 0.0;

  /// Prior d'axes (0–10) déduit des 3 repères pour une famille donnée.
  Map<String, double> priorAxes(FamilleV3 famille) {
    final out = <String, double>{};
    if (famille == FamilleV3.rouge && cafeChocolat != null) {
      switch (cafeChocolat!) {
        case ReponseCafeChocolat.rejette:
          out[AxesDuPalais.tanins] = 3.0;
        case ReponseCafeChocolat.aime:
          out[AxesDuPalais.tanins] = 6.5;
        case ReponseCafeChocolat.neutre:
          out[AxesDuPalais.tanins] = 5.0;
      }
    }
    if (agrumesPoire != null) {
      switch (agrumesPoire!) {
        case ReponseAgrumesPoire.agrumes:
          out[AxesDuPalais.fraicheur] = 7.0;
        case ReponseAgrumesPoire.poireMure:
          out[AxesDuPalais.fraicheur] = 4.0;
        case ReponseAgrumesPoire.neutre:
          break;
      }
    }
    if (cidreThe != null && famille != FamilleV3.doux) {
      switch (cidreThe!) {
        case ReponseCidreThe.secBrut:
          out[AxesDuPalais.douceur] = 1.0;
        case ReponseCidreThe.douxSucre:
          // Sur les blancs secs et bulles, l'attrait du doux oriente vers des profils plus ronds/demi-secs
          // sans pénaliser les rouges secs classiques.
          if (famille != FamilleV3.rouge) {
            out[AxesDuPalais.douceur] = 4.5;
          }
        case ReponseCidreThe.neutre:
          break;
      }
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        if (cafeChocolat != null) 'cafe_chocolat': cafeChocolat!.name,
        if (agrumesPoire != null) 'agrumes_poire': agrumesPoire!.name,
        if (cidreThe != null) 'cidre_the': cidreThe!.name,
      };

  static ReperesBoissons? fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return null;
    T? lire<T extends Enum>(List<T> vals, String cle) {
      final raw = json[cle]?.toString();
      if (raw == null) return null;
      for (final v in vals) {
        if (v.name == raw) return v;
      }
      return null;
    }

    final r = ReperesBoissons(
      cafeChocolat: lire(ReponseCafeChocolat.values, 'cafe_chocolat'),
      agrumesPoire: lire(ReponseAgrumesPoire.values, 'agrumes_poire'),
      cidreThe: lire(ReponseCidreThe.values, 'cidre_the'),
    );
    return r.estRenseigne ? r : null;
  }
}

/// Résultat d'une recherche rapide dans la base `VinsConnus` pour ancrer 2–3 vins aimés.
class VinAncrePropose {
  final String nom;
  final String appellation;
  final String region;
  final String pays;
  final String couleur;
  final List<String> cepages;
  final VecteurVinV3 vecteur;

  const VinAncrePropose({
    required this.nom,
    required this.appellation,
    required this.region,
    required this.pays,
    required this.couleur,
    required this.cepages,
    required this.vecteur,
  });
}

/// Prior faible issu de la cave (actif dès ≥ 4 bouteilles achetées/en cave, cadeaux exclus).
///
/// Palais V4 : en plus de la moyenne par famille, extrait jusqu'à 3 **clusters multimodaux**
/// par famille afin qu'une cave contenant à la fois des blancs sans bois et des blancs très
/// boisés ne s'écrase plus en une moyenne centrale.
class PriorDeCave {
  static const int seuilBouteilles = 4;

  final int nbBouteillesEligibles;
  final Map<FamilleV3, VecteurVinV3> moyennesParFamille;
  final Map<FamilleV3, List<VecteurVinV3>> clustersParFamille;
  final Map<FamilleV3, int> comptesParFamille;

  const PriorDeCave({
    required this.nbBouteillesEligibles,
    required this.moyennesParFamille,
    this.clustersParFamille = const {},
    required this.comptesParFamille,
  });

  bool get actif => nbBouteillesEligibles >= seuilBouteilles;

  static const vide = PriorDeCave(
    nbBouteillesEligibles: 0,
    moyennesParFamille: {},
    clustersParFamille: {},
    comptesParFamille: {},
  );

  /// Calcule le prior cave en excluant strictement les bouteilles reçues en cadeau (`sourceType == 'gift'`)
  /// et (en cave partagée) les bouteilles appartenant à un autre membre quand [ownerId] est fourni.
  factory PriorDeCave.depuisBouteilles(
    List<Bottle> bouteilles, {
    DateTime? maintenant,
    String? ownerId,
  }) {
    final sommes = <FamilleV3, Float64List>{};
    final poids = <FamilleV3, double>{};
    final comptes = <FamilleV3, int>{};
    final pointsParFamille = <FamilleV3, List<(VecteurVinV3, double)>>{};
    var totalEligibles = 0;

    for (final b in bouteilles) {
      if (!b.isInCellar || b.quantity <= 0) continue;
      if (ownerId != null && ownerId.isNotEmpty && b.ownerId.isNotEmpty && b.ownerId != ownerId) {
        continue;
      }
      if (b.sourceType == 'gift') continue;
      final w = b.wine;
      if (w == null) continue;
      final vec = VecteurVinV3.depuisVin(w, le: maintenant);
      if (vec == null) continue;

      totalEligibles += b.quantity;
      final f = vec.famille;
      comptes[f] = (comptes[f] ?? 0) + b.quantity;
      // Plafond à 3 bouteilles par ligne pour éviter qu'une caisse de 12 n'écrase toute la cave.
      final p = math.min(b.quantity, 3).toDouble();
      (pointsParFamille[f] ??= []).add((vec, p));
      final acc = sommes[f] ??= Float64List(6);
      for (var i = 0; i < 6; i++) {
        acc[i] += vec[i] * p;
      }
      poids[f] = (poids[f] ?? 0.0) + p;
    }

    if (totalEligibles < seuilBouteilles) {
      return PriorDeCave(
        nbBouteillesEligibles: totalEligibles,
        moyennesParFamille: const {},
        clustersParFamille: const {},
        comptesParFamille: comptes,
      );
    }

    final moyennes = <FamilleV3, VecteurVinV3>{};
    final clusters = <FamilleV3, List<VecteurVinV3>>{};
    for (final entry in sommes.entries) {
      final wTot = poids[entry.key] ?? 0.0;
      if (wTot <= 0) continue;
      final avg = Float64List(6);
      for (var i = 0; i < 6; i++) {
        avg[i] = (entry.value[i] / wTot).clamp(0.0, 10.0);
      }
      moyennes[entry.key] = VecteurVinV3(famille: entry.key, valeurs: avg);
      final pts = pointsParFamille[entry.key] ?? const <(VecteurVinV3, double)>[];
      final cl = ExtracteurDePoles.clustersDeCave(entry.key, pts, maxClusters: 3);
      clusters[entry.key] = cl.isNotEmpty ? cl : [moyennes[entry.key]!];
    }

    return PriorDeCave(
      nbBouteillesEligibles: totalEligibles,
      moyennesParFamille: moyennes,
      clustersParFamille: clusters,
      comptesParFamille: comptes,
    );
  }
}

/// Catalogue des 16 archétypes et outils de Cold Start V3.
class ColdStartV3 {
  ColdStartV3._();

  static final List<ArchetypeVinV3> archetypes = [
    // ── 8 Rouges ───────────────────────────────────────────────────────────────
    ArchetypeVinV3(
      id: 'arch_fleurie',
      nomFr: 'Fleurie · Beaujolais Cru',
      nomEn: 'Fleurie · Beaujolais Cru',
      regionFr: 'Beaujolais',
      regionEn: 'Beaujolais',
      descriptionFr: 'Souple, fruit rouge croquant, sans bois',
      descriptionEn: 'Supple, crunchy red fruit, unoaked',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 7.2,
        douceur: 0.6,
        corps: 3.5,
        tanins: 2.8,
        boise: 1.5,
        evolution: 2.5,
      ),
      signatures: const {SignatureStylistique.floralParfume},
    ),
    ArchetypeVinV3(
      id: 'arch_bourgogne_pinot',
      nomFr: 'Pinot Noir de Bourgogne',
      nomEn: 'Burgundy Pinot Noir',
      regionFr: 'Bourgogne',
      regionEn: 'Burgundy',
      descriptionFr: 'Fin, soyeux, cerise fraîche et pointe sous-bois',
      descriptionEn: 'Silky, bright cherry and subtle forest floor',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 7.5,
        douceur: 0.5,
        corps: 4.8,
        tanins: 4.2,
        boise: 4.5,
        evolution: 5.5,
      ),
      signatures: const {SignatureStylistique.tertiaireSousbois},
    ),
    ArchetypeVinV3(
      id: 'arch_chinon',
      nomFr: 'Chinon · Cabernet Franc',
      nomEn: 'Chinon · Cabernet Franc',
      regionFr: 'Val de Loire',
      regionEn: 'Loire Valley',
      descriptionFr: 'Frais, touche herbacée et graphite, tanins fins',
      descriptionEn: 'Fresh, herbal edge and graphite, fine tannins',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 7.0,
        douceur: 0.4,
        corps: 5.2,
        tanins: 5.5,
        boise: 3.0,
        evolution: 4.0,
      ),
      signatures: const {SignatureStylistique.herbaceVegetal},
    ),
    ArchetypeVinV3(
      id: 'arch_cote_rotie',
      nomFr: 'Côte-Rôtie · Syrah du Nord',
      nomEn: 'Côte-Rôtie · Northern Syrah',
      regionFr: 'Vallée du Rhône Nord',
      regionEn: 'Northern Rhône',
      descriptionFr: 'Poivre noir, violette, structuré et tendu',
      descriptionEn: 'Black pepper, violet, structured and vibrant',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 6.5,
        douceur: 0.5,
        corps: 7.2,
        tanins: 6.8,
        boise: 5.5,
        evolution: 5.0,
      ),
      signatures: const {SignatureStylistique.epicePoivre, SignatureStylistique.floralParfume},
    ),
    ArchetypeVinV3(
      id: 'arch_chateauneuf',
      nomFr: 'Châteauneuf-du-Pape',
      nomEn: 'Châteauneuf-du-Pape',
      regionFr: 'Vallée du Rhône Sud',
      regionEn: 'Southern Rhône',
      descriptionFr: 'Ample, chaleureux, fruit mûr et garrigue',
      descriptionEn: 'Generous, warm, ripe dark fruit and garrigue',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 4.2,
        douceur: 1.2,
        corps: 8.8,
        tanins: 6.5,
        boise: 4.5,
        evolution: 4.5,
      ),
      signatures: const {SignatureStylistique.epicePoivre},
    ),
    ArchetypeVinV3(
      id: 'arch_pauillac',
      nomFr: 'Pauillac · Grand Bordeaux',
      nomEn: 'Pauillac · Left-Bank Bordeaux',
      regionFr: 'Bordeaux',
      regionEn: 'Bordeaux',
      descriptionFr: 'Structuré, cassis, cèdre boisé et belle garde',
      descriptionEn: 'Structured, cassis, cedar oak and cellar-worthy',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 5.8,
        douceur: 0.4,
        corps: 8.2,
        tanins: 8.4,
        boise: 7.5,
        evolution: 6.0,
      ),
      signatures: const {SignatureStylistique.tertiaireSousbois},
    ),
    ArchetypeVinV3(
      id: 'arch_barolo',
      nomFr: 'Barolo · Nebbiolo',
      nomEn: 'Barolo · Nebbiolo',
      regionFr: 'Piémont',
      regionEn: 'Piedmont',
      descriptionFr: 'Tanins fermes, grande fraîcheur, rose et truffe',
      descriptionEn: 'Firm tannins, high acidity, rose and truffle',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 8.2,
        douceur: 0.4,
        corps: 7.6,
        tanins: 9.0,
        boise: 5.0,
        evolution: 7.5,
      ),
      signatures: const {SignatureStylistique.floralParfume, SignatureStylistique.tertiaireSousbois},
    ),
    ArchetypeVinV3(
      id: 'arch_malbec_boise',
      nomFr: 'Malbec de Mendoza · Élevé en fût',
      nomEn: 'Oaked Mendoza Malbec',
      regionFr: 'Mendoza',
      regionEn: 'Mendoza',
      descriptionFr: 'Généreux, fruit noir confit, boisé vanillé marqué',
      descriptionEn: 'Full-bodied, ripe dark plum, pronounced vanilla oak',
      famille: FamilleV3.rouge,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.rouge,
        fraicheur: 3.8,
        douceur: 1.5,
        corps: 8.8,
        tanins: 6.8,
        boise: 8.5,
        evolution: 3.0,
      ),
      signatures: const {},
    ),

    // ── 8 Blancs, Bulles & Doux ────────────────────────────────────────────────
    ArchetypeVinV3(
      id: 'arch_chablis',
      nomFr: 'Chablis Premier Cru',
      nomEn: 'Chablis Premier Cru',
      regionFr: 'Bourgogne',
      regionEn: 'Burgundy',
      descriptionFr: 'Très sec, salin, craie et citron vert, sans bois',
      descriptionEn: 'Bone-dry, saline, chalk and lime, unoaked',
      famille: FamilleV3.blancSec,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 8.8,
        douceur: 0.5,
        corps: 4.5,
        boise: 1.5,
        evolution: 3.5,
      ),
      signatures: const {SignatureStylistique.salinMineral},
    ),
    ArchetypeVinV3(
      id: 'arch_sancerre',
      nomFr: 'Sancerre · Sauvignon Blanc',
      nomEn: 'Sancerre · Sauvignon Blanc',
      regionFr: 'Val de Loire',
      regionEn: 'Loire Valley',
      descriptionFr: 'Vif, agrumes, bourgeon de cassis et note végétale',
      descriptionEn: 'Zesty, citrus, herbal notes and crisp finish',
      famille: FamilleV3.blancSec,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 8.4,
        douceur: 0.6,
        corps: 4.2,
        boise: 1.0,
        evolution: 2.0,
      ),
      signatures: const {SignatureStylistique.herbaceVegetal, SignatureStylistique.salinMineral},
    ),
    ArchetypeVinV3(
      id: 'arch_meursault',
      nomFr: 'Meursault · Bourgogne Blanc',
      nomEn: 'Meursault · White Burgundy',
      regionFr: 'Bourgogne',
      regionEn: 'Burgundy',
      descriptionFr: 'Noisette beurrée, boisé fin et tension fraîche',
      descriptionEn: 'Toasted hazelnut, fine oak and crisp tension',
      famille: FamilleV3.blancSec,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 7.4,
        douceur: 0.8,
        corps: 7.2,
        boise: 7.0,
        evolution: 4.5,
      ),
      signatures: const {SignatureStylistique.beurreLacte, SignatureStylistique.salinMineral},
    ),
    ArchetypeVinV3(
      id: 'arch_chardonnay_californie',
      nomFr: 'Chardonnay Californien riche',
      nomEn: 'Rich California Chardonnay',
      regionFr: 'Californie',
      regionEn: 'California',
      descriptionFr: 'Ample, beurre fondu, vanille boisée, acidité douce',
      descriptionEn: 'Opulent, melted butter, vanilla oak, soft acidity',
      famille: FamilleV3.blancSec,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 3.6,
        douceur: 1.6,
        corps: 8.2,
        boise: 8.4,
        evolution: 3.0,
      ),
      signatures: const {SignatureStylistique.beurreLacte},
    ),
    ArchetypeVinV3(
      id: 'arch_condrieu',
      nomFr: 'Condrieu · Viognier',
      nomEn: 'Condrieu · Viognier',
      regionFr: 'Vallée du Rhône Nord',
      regionEn: 'Northern Rhône',
      descriptionFr: 'Abricot, fleurs blanches parfumées, texture ronde',
      descriptionEn: 'Apricot, perfumed white blossom, round texture',
      famille: FamilleV3.blancSec,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 4.5,
        douceur: 1.8,
        corps: 7.5,
        boise: 4.5,
        evolution: 3.0,
      ),
      signatures: const {SignatureStylistique.floralParfume},
    ),
    ArchetypeVinV3(
      id: 'arch_riesling_sec',
      nomFr: 'Riesling Sec · Grand Cru',
      nomEn: 'Dry Riesling · Grand Cru',
      regionFr: 'Alsace / Moselle',
      regionEn: 'Alsace / Mosel',
      descriptionFr: 'Cristallin, acidité tranchante, évolution raffinée',
      descriptionEn: 'Crystalline, laser-sharp acidity, graceful aging',
      famille: FamilleV3.blancSec,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.blancSec,
        fraicheur: 9.2,
        douceur: 1.2,
        corps: 5.0,
        boise: 1.0,
        evolution: 6.5,
      ),
      signatures: const {SignatureStylistique.salinMineral},
    ),
    ArchetypeVinV3(
      id: 'arch_champagne_extra_brut',
      nomFr: 'Champagne Extra Brut',
      nomEn: 'Extra Brut Champagne',
      regionFr: 'Champagne',
      regionEn: 'Champagne',
      descriptionFr: 'Bulles fines, craie, brioche discrète et grande vivacité',
      descriptionEn: 'Fine bubbles, chalk, subtle brioche and crisp energy',
      famille: FamilleV3.bulles,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.bulles,
        fraicheur: 8.8,
        douceur: 0.8,
        corps: 4.5,
        boise: 2.5,
        evolution: 5.0,
      ),
      signatures: const {SignatureStylistique.salinMineral, SignatureStylistique.beurreLacte},
    ),
    ArchetypeVinV3(
      id: 'arch_sauternes',
      nomFr: 'Sauternes · Liquoreux',
      nomEn: 'Sauternes · Sweet Wine',
      regionFr: 'Bordeaux',
      regionEn: 'Bordeaux',
      descriptionFr: 'Riche, abricot confit, miel et fraîcheur équilibrante',
      descriptionEn: 'Lush, candied apricot, honey and balancing freshness',
      famille: FamilleV3.doux,
      vecteur: VecteurVinV3.depuisAxes(
        famille: FamilleV3.doux,
        fraicheur: 6.8,
        douceur: 8.8,
        corps: 8.0,
        boise: 5.0,
        evolution: 6.5,
      ),
      signatures: const {SignatureStylistique.floralParfume},
    ),
  ];

  static List<ArchetypeVinV3> archetypesPourFamille(FamilleV3 famille) => [
        for (final a in archetypes)
          if (a.famille == famille) a,
      ];

  /// Recherche 2–3 vins emblématiques dans `VinsConnus` pour ancrer un amateur déjà averti.
  static List<VinAncrePropose> rechercherVinsAncres(String requete, {int limite = 8}) {
    final q = sansAccents(requete).trim();
    if (q.length < 2) return const [];
    final out = <VinAncrePropose>[];
    final vus = <String>{};

    for (final app in VinsConnus.appellations) {
      final appMatch = sansAccents(app.nom).contains(q) ||
          app.alias.any((a) => sansAccents(a).contains(q));
      for (final v in app.vins) {
        final nomMatch = sansAccents(v.nom).contains(q) ||
            (v.de != null && sansAccents(v.de!).contains(q)) ||
            v.alias.any((a) => sansAccents(a).contains(q));
        if (!nomMatch && !appMatch) continue;
        final cle = '${sansAccents(v.nom)}|${sansAccents(app.nom)}|${v.couleur}';
        if (!vus.add(cle)) continue;

        final cepages = v.cepages.isNotEmpty ? v.cepages : app.cepagesPour(v.couleur);
        final vinTemp = Wine(
          id: 'ancre_$cle',
          name: v.nom,
          producer: v.de,
          type: v.couleur,
          country: app.pays,
          region: app.nom,
          appellation: app.nom,
          grapes: [for (final c in cepages) Grape(name: c)],
        );
        final vec = VecteurVinV3.depuisVin(vinTemp);
        if (vec == null) continue;

        out.add(VinAncrePropose(
          nom: v.de != null ? '${v.de} · ${v.nom}' : v.nom,
          appellation: app.nom,
          region: app.nom,
          pays: app.pays,
          couleur: v.couleur,
          cepages: cepages,
          vecteur: vec,
        ));
        if (out.length >= limite) return out;
      }
    }
    return out;
  }
}
