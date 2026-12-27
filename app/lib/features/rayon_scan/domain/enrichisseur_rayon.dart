import 'dart:math' as math;

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/domain/v3/modele_palais_v3.dart';
import '../../cellar/domain/aging_reference.dart';
import '../../cellar/domain/apogee.dart';
import '../../envies/domain/envie_vin.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import '../../menu_scan/domain/food_pairing_engine.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import 'moteur_accords_plats.dart';
import 'rayon_scanne.dart';

/// Filtre rapide actif sur la vue « Rayon Augmenté » (100 % local, instantané).
enum FiltreRayon {
  tous,
  pourCeSoir,
  promos,
  envies,
  plat,
}

/// Mode de tri de la liste complète des bouteilles lues dans le rayon.
enum TriRayon {
  pourVous,
  prixCroissant,
  promosDabord,
}

/// Bulle positionnée et anti-collisionnée à afficher sur la photo du rayon.
class BulleRayon {
  final BouteilleEnRayon bouteille;
  final int rang;
  final bool miseEnAvant;

  const BulleRayon({
    required this.bouteille,
    required this.rang,
    this.miseEnAvant = false,
  });
}

/// Moteur 100 % local (0 € IA) qui enrichit chaque bouteille d'un rayon scanné avec :
/// - Palais V4 (avec garde-fou honnêteté : 0 % affiché sous 3 dégustations notées dans la couleur) ;
/// - Apogée (`AgingReference` + `Apogee`) : « Prêt ce soir » vs « À encaver » ;
/// - Cave & Journal (`CellarBridgeEngine`) ;
/// - Liste d'envies étendue Vins / Domaines / Appellations (Lot 3) ;
/// - Carnet Terroir & 698 domaines vérifiés ;
/// - Accords mets-vins (`FoodPairingEngine` + correspondance directe sur les plats suggérés).
///
/// Réutilisé à l'identique en V1 Photo, V2 Balayage Vidéo et V3 Loupe AR Live.
class EnrichisseurRayon {
  EnrichisseurRayon._();

  static const int maxBullesParPhoto = 6;

  /// Enrichit toutes les bouteilles d'un rayon en local.
  ///
  /// Lorsque [convives] est renseigné (mode « Avec qui ce soir ? »), calcule un score de
  /// **consensus multi-palais** sans appel IA : moyenne pondérée par le minimum (évite tout
  /// vin qui déplaît franchement à un convive) + détail individuel dans `scoresConvives`.
  static RayonScanne enrichir(
    RayonScanne rayon, {
    TasteProfile? palais,
    ModelePalaisV3? modeleV3,
    List<TasteProfile> convives = const [],
    ContexteDeCave contexteCave = const ContexteDeCave(),
    List<EnvieVin> envies = const [],
    String? plat,
    bool isFr = true,
    int? anneeCourante,
  }) {
    final annee = anneeCourante ?? DateTime.now().year;
    final vinsBruts = [for (final b in rayon.bouteilles) b.vin];
    final vinsLies = contexteCave.estVide
        ? vinsBruts
        : CellarBridgeEngine.lier(vinsBruts, contexteCave, isFr: isFr);

    final profilPlat = plat != null && plat.trim().isNotEmpty
        ? MoteurAccordsPlats.resoudreLocalement(plat)
        : null;
    final categoriePlat = profilPlat == null && plat != null && plat.trim().isNotEmpty
        ? FoodPairingEngine.categorieDuPlat(plat)
        : null;
    final motsPlat = _motsPlat(plat);

    final convivesUniques = <TasteProfile>[];
    final idsVus = <String>{if (palais != null) palais.id};
    for (final c in convives) {
      if (idsVus.add(c.id)) convivesUniques.add(c);
    }

    final enrichies = <BouteilleEnRayon>[];
    for (var i = 0; i < rayon.bouteilles.length; i++) {
      final b = rayon.bouteilles[i];
      var vin = vinsLies[i];

      // 1. Score Palais V4 (solo ou consensus multi-palais) avec garde-fou honnêteté strict.
      final scoresConvives = <String, double>{};
      double? scorePrincipal;
      if (palais != null && _aAssezDeDegustationsPourCouleur(palais, vin.wineType)) {
        final exp = ExplicationDuScore.expliquerAvecModele(vin, palais, modeleV3);
        scorePrincipal = exp?.score;
      }

      if (convivesUniques.isEmpty) {
        vin = scorePrincipal != null
            ? vin.copyWith(userMatchScore: scorePrincipal)
            : vin.copyWith(sansScore: true);
      } else {
        if (scorePrincipal != null) {
          scoresConvives[trSi(isFr, 'Vous', 'You')] = scorePrincipal;
        }
        for (final c in convivesUniques) {
          if (!_aAssezDeDegustationsPourCouleur(c, vin.wineType) && !c.isWellProvided) continue;
          final exp = ExplicationDuScore.expliquerAvecModele(vin, c, null);
          if (exp != null) {
            final nom = c.name.trim().isNotEmpty ? c.name.trim() : trSi(isFr, 'Invité', 'Guest');
            scoresConvives[nom] = exp.score;
          }
        }
        final scoreGroupe = _scoreConsensus(scoresConvives.values.toList());
        vin = scoreGroupe != null
            ? vin.copyWith(userMatchScore: scoreGroupe)
            : vin.copyWith(sansScore: true);
      }

      // 2. Apogée locale (`AgingReference` + `Apogee`).
      final apogee = evaluerApogee(vin, anneeCourante: annee);

      // 3. Liste d'envies (Vin · Domaine · Appellation).
      final envie = envies.isEmpty ? null : CorrespondanceEnvie.pourVinDeCarte(vin, envies);

      // 4. Carnet Terroir & 698 domaines vérifiés.
      final ficheDomaine = FichesDomainesResolver.trouver(
        producteur: vin.producer,
        nom: vin.name,
        appellation: vin.appellation ?? vin.region,
        pays: vin.country,
      );
      final ficheTerroir = CarnetTerroirResolver.trouverFiche(
        appellation: vin.appellation,
        region: vin.region,
        pays: vin.country,
        nom: vin.name,
      );

      // 5. Accord mets-vins local si un repas est indiqué, + synthèse locale des meilleurs accords
      // lorsque la réponse rapide (`rayon` / `rayon_ar`) a omis `fp` pour gagner 40–50 % de latence.
      if (vin.foodPairings.isEmpty) {
        final locaux = _synthetiserAccordsLocaux(vin, isFr: isFr);
        if (locaux.isNotEmpty) {
          vin = vin.copyWith(foodPairings: locaux);
        }
      }
      double? scorePlat;
      String? raisonPlat;
      if (plat != null && plat.trim().isNotEmpty) {
        if (profilPlat != null) {
          final ev = MoteurAccordsPlats.evaluerVin(vin, profilPlat, isFr: isFr);
          scorePlat = ev.score;
          raisonPlat = ev.raison;
        } else if (categoriePlat != null) {
          scorePlat = FoodPairingEngine.scoreDeLAccord(vin, categoriePlat);
          final accords = FoodPairingEngine.meilleursVins([vin], categoriePlat, isFr: isFr, nombre: 1);
          if (accords.isNotEmpty) raisonPlat = accords.first.raison;
        }
        // Bonus si l'un des accords suggérés par le sommelier cite directement le plat (ex. raclette, sushi).
        if (motsPlat.isNotEmpty) {
          final fpNorm = sansAccents(vin.foodPairings.join(' ')).toLowerCase();
          final correspond = motsPlat.any(fpNorm.contains);
          if (correspond) {
            scorePlat = math.max(scorePlat ?? 86.0, 92.0);
          }
        }
      }

      enrichies.add(b.copyWith(
        vin: vin,
        apogee: apogee,
        envie: envie,
        effacerEnvie: envie == null,
        estDomaineIdentifie: ficheDomaine != null && !b.estMarqueDistributeur,
        ficheDomaineId: ficheDomaine?.id,
        ficheTerroirId: ficheTerroir?.id,
        scoreAccordPlat: scorePlat,
        raisonAccordPlat: raisonPlat,
        effacerAccord: scorePlat == null,
        scoresConvives: scoresConvives,
      ));
    }

    return rayon.copyWith(bouteilles: enrichies);
  }

  /// Score de consensus multi-palais (anti-veto : pénalise un vin qui déplaît franchement
  /// à un convive même si un autre l'adore).
  static double? _scoreConsensus(List<double> scores) {
    if (scores.isEmpty) return null;
    if (scores.length == 1) return scores.first;
    final minVal = scores.reduce(math.min);
    final avgVal = scores.reduce((a, b) => a + b) / scores.length;
    var score = minVal * 0.45 + avgVal * 0.55;
    if (minVal < 45.0) {
      score -= (45.0 - minVal) * 0.45;
    }
    return score.clamp(5.0, 99.0);
  }

  /// Honnêteté stricte (règle Chatmelier) : sous 3 dégustations notées dans cette couleur,
  /// aucun pourcentage n'est calculé ni affiché sur les bulles.
  static bool _aAssezDeDegustationsPourCouleur(TasteProfile palais, String wineType) {
    final famille = TasteProfile.familleDe(wineType);
    if (famille != null) {
      final obs = palais.observationsPalais[famille];
      if (obs != null && obs.isNotEmpty) {
        final maxObs = obs.values.fold<int>(0, (a, b) => a > b ? a : b);
        return maxObs >= 3;
      }
    }
    return palais.questionnairesCompleted >= 3;
  }

  /// Calcule le statut d'apogée local d'une bouteille de rayon.
  static InfoApogeeRayon evaluerApogee(MenuWine vin, {int? anneeCourante}) {
    final annee = anneeCourante ?? DateTime.now().year;
    final texteComplet = '${vin.name} ${vin.appellation ?? ''} ${vin.region ?? ''}';
    if (Apogee.muteOxydatif(texteComplet)) {
      return const InfoApogeeRayon(statut: StatutApogeeRayon.pretCeSoir);
    }

    final millesime = vin.vintage;
    if (millesime == null) {
      // Non millésimé (champagne brut, crémant, prosecco, vin de soif) : prêt à ouvrir dès l'achat.
      return const InfoApogeeRayon(statut: StatutApogeeRayon.pretCeSoir);
    }

    final base = AgingReference.chercher(
      pays: vin.country,
      region: vin.region,
      appellation: vin.appellation,
      type: vin.wineType,
      cepages: vin.grapes,
    );
    if (base == null) {
      return const InfoApogeeRayon(statut: StatutApogeeRayon.inconnu);
    }
    final rang = AgingReference.rangDe(
      nom: vin.name,
      appellation: vin.appellation,
      producteur: vin.producer,
      region: vin.region,
      pays: vin.country,
      type: vin.wineType,
    );
    final profil = base.pourRang(rang);
    final debut = millesime + profil.debut;
    final picDebut = millesime + profil.picDebut;
    final picFin = millesime + profil.picFin;
    final fin = millesime + profil.fin;

    StatutApogeeRayon statut;
    if (annee < debut) {
      statut = StatutApogeeRayon.aEncaver;
    } else if (annee >= picDebut && annee <= picFin) {
      statut = StatutApogeeRayon.apogee;
    } else if (annee <= fin) {
      statut = annee > picFin ? StatutApogeeRayon.aOuvrirVite : StatutApogeeRayon.pretCeSoir;
    } else {
      statut = StatutApogeeRayon.aOuvrirVite;
    }
    return InfoApogeeRayon(
      statut: statut,
      debut: debut,
      picDebut: picDebut,
      picFin: picFin,
      fin: fin,
    );
  }

  /// Filtre et trie les bouteilles selon les choix rapides de l'utilisateur.
  static List<BouteilleEnRayon> filtrerEtTrier(
    List<BouteilleEnRayon> toutes, {
    FiltreRayon filtre = FiltreRayon.tous,
    double? budgetMax,
    String? couleur,
    bool masquerMdd = false,
    TriRayon tri = TriRayon.pourVous,
  }) {
    final filtrees = [
      for (final b in toutes)
        if (_passeFiltres(
          b,
          filtre: filtre,
          budgetMax: budgetMax,
          couleur: couleur,
          masquerMdd: masquerMdd,
        ))
          b,
    ];
    filtrees.sort((a, b) => _comparer(a, b, tri: tri, filtre: filtre));
    return filtrees;
  }

  static bool _passeFiltres(
    BouteilleEnRayon b, {
    required FiltreRayon filtre,
    double? budgetMax,
    String? couleur,
    bool masquerMdd = false,
  }) {
    if (masquerMdd && b.estMarqueDistributeur) return false;
    if (budgetMax != null && budgetMax > 0) {
      final p = b.vin.bottlePrice;
      if (p == null || p > budgetMax) return false;
    }
    if (couleur != null && couleur != 'all') {
      if (AgingReference.couleurDe(b.vin.wineType) != couleur) return false;
    }
    return switch (filtre) {
      FiltreRayon.tous => true,
      FiltreRayon.pourCeSoir => b.apogee?.estPretPourCeSoir ?? true,
      FiltreRayon.promos =>
        b.aUnePromo || b.estSousPrixConstate || b.vin.isDeal || b.vin.flag?.type == MenuWineFlagType.deal,
      FiltreRayon.envies => b.envie != null,
      FiltreRayon.plat => (b.scoreAccordPlat ?? 0) >= 72,
    };
  }

  /// Score composite de pertinence pour départager les bouteilles du rayon.
  static double scoreComposite(
    BouteilleEnRayon b, {
    FiltreRayon filtre = FiltreRayon.tous,
    bool platActif = false,
  }) {
    var score = b.vin.userMatchScore ?? 65.0;
    final pont = b.vin.pontDeCave;
    if (pont?.etaitAime == true) score += 14.0;
    if (pont?.etaitDecevant == true) score -= 28.0;
    if (b.envie != null) score += 18.0;
    if (b.aUnePromo) score += 6.0 + ((b.pourcentagePromo ?? 10) * 0.15);
    if (b.estSousPrixConstate) score += 5.0 + ((b.ecartPrixConstatePct ?? 10) * 0.12);
    if (b.vin.isGem || b.vin.flag?.type == MenuWineFlagType.gem) score += 5.0;
    if (b.vin.isDeal || b.vin.flag?.type == MenuWineFlagType.deal) score += 4.0;
    if (b.estDomaineIdentifie) score += 3.0;
    if (b.estMarqueDistributeur) score -= 2.5;
    if ((filtre == FiltreRayon.plat || platActif) && b.scoreAccordPlat != null) {
      score = score * 0.40 + b.scoreAccordPlat! * 0.60;
      if (b.scoreAccordPlat! < 55.0) score -= 12.0;
    }
    if (filtre == FiltreRayon.pourCeSoir && b.apogee?.statut == StatutApogeeRayon.apogee) {
      score += 5.0;
    }
    return score;
  }

  static int _comparer(
    BouteilleEnRayon a,
    BouteilleEnRayon b, {
    required TriRayon tri,
    required FiltreRayon filtre,
  }) {
    switch (tri) {
      case TriRayon.prixCroissant:
        final pa = a.vin.bottlePrice ?? double.infinity;
        final pb = b.vin.bottlePrice ?? double.infinity;
        final cmp = pa.compareTo(pb);
        if (cmp != 0) return cmp;
        return scoreComposite(b, filtre: filtre).compareTo(scoreComposite(a, filtre: filtre));
      case TriRayon.promosDabord:
        final promoCmp = ((b.aUnePromo || b.estSousPrixConstate) ? 1 : 0)
            .compareTo((a.aUnePromo || a.estSousPrixConstate) ? 1 : 0);
        if (promoCmp != 0) return promoCmp;
        final pctB = math.max(b.pourcentagePromo ?? 0, b.ecartPrixConstatePct ?? 0);
        final pctA = math.max(a.pourcentagePromo ?? 0, a.ecartPrixConstatePct ?? 0);
        final pctCmp = pctB.compareTo(pctA);
        if (pctCmp != 0) return pctCmp;
        return scoreComposite(b, filtre: filtre).compareTo(scoreComposite(a, filtre: filtre));
      case TriRayon.pourVous:
        return scoreComposite(b, filtre: filtre).compareTo(scoreComposite(a, filtre: filtre));
    }
  }

  /// Sélectionne jusqu'à [maxBulles] bulles bien espacées sur la photo [photoIndex]
  /// pour que l'écran « Rayon Augmenté » reste aéré et lisible.
  static List<BulleRayon> selectionnerBullesVisibles(
    List<BouteilleEnRayon> filtreesEtTriees, {
    required int photoIndex,
    int maxBulles = maxBullesParPhoto,
  }) {
    final surPhoto = [
      for (final b in filtreesEtTriees)
        if (b.photoIndex == photoIndex && b.boite != null) b,
    ];
    final retenues = <BulleRayon>[];
    for (final candidate in surPhoto) {
      if (retenues.length >= maxBulles) break;
      final c = candidate.boite!.centre;
      final tropProche = retenues.any((r) {
        final rc = r.bouteille.boite!.centre;
        return (c.dx - rc.dx).abs() < 0.16 && (c.dy - rc.dy).abs() < 0.085;
      });
      if (tropProche) continue;
      retenues.add(BulleRayon(
        bouteille: candidate,
        rang: retenues.length + 1,
        miseEnAvant: retenues.length < 3 || candidate.envie != null,
      ));
    }
    return retenues;
  }

  /// Synthétise 2–3 accords mets-vins pertinents en pur local (`FoodPairingEngine`, 0 ms / 0 €)
  /// quand la réponse serveur compacte a omis `fp` pour diviser la latence par deux.
  static List<String> _synthetiserAccordsLocaux(MenuWine vin, {required bool isFr}) {
    final scores = [
      for (final cat in FoodPairingEngine.categories)
        (cat: cat, score: FoodPairingEngine.scoreDeLAccord(vin, cat)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return [
      for (final s in scores.take(3))
        if (s.score >= 70) FoodPairingEngine.libelle(s.cat, isFr: isFr),
    ];
  }

  static Set<String> _motsPlat(String? plat) {
    if (plat == null || plat.trim().isEmpty) return const {};
    const vides = {'de', 'du', 'des', 'le', 'la', 'les', 'au', 'aux', 'un', 'une', 'et', 'avec', 'a', 'en'};
    return {
      for (final m in sansAccents(plat).toLowerCase().split(RegExp(r'[^a-z0-9]+')))
        if (m.length >= 4 && !vides.contains(m)) m,
    };
  }
}
