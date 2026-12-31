import 'dart:math' as math;

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/type_de_vin.dart';
import '../../cellar/domain/vins_connus/vins_connus.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import '../../envies/domain/envie_vin.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../menu_scan/domain/carte_de_la_cave.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import '../../recherche/domain/couleurs_des_appellations.dart';
import '../../sommelier/domain/profil_du_vin_de_cave.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiche_terroir_models.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import 'taste_profile.dart';
import 'v3/modele_palais_v3.dart';
import 'wine_taste_radar.dart';

/// Référence réelle tirée du journal (ou de la cave) utilisée pour expliquer un pont gustatif.
class VinTemoinPont {
  final String libelle;
  final String? appellation;
  final String? producteur;
  final double noteSur10;

  const VinTemoinPont({
    required this.libelle,
    this.appellation,
    this.producteur,
    required this.noteSur10,
  });
}

/// Une recommandation d'appellation (dans une couleur donnée) calculée 100 % localement
/// à partir du Palais V4 et des 362 fiches appellations + 698 domaines vérifiés.
class RecommendationTerroir {
  final FicheAppellation fiche;

  /// `'red'`, `'white'`, `'rose'`, `'sparkling'`, `'sweet'`, `'fortified'`.
  final String couleur;
  final List<String> cepages;

  /// `null` si l'utilisateur a moins de 3 dégustations notées dans cette couleur (honnêteté stricte).
  final double? score;

  /// Texte prêt à afficher (« 91 % » ou fourchette Option B), ou `null` si non affichable.
  final String? scoreAffiche;
  final double scoreTri;
  final String? libellePole;

  /// Vrai si le terroir propose un cépage ou un pays encore neuf pour l'utilisateur.
  final bool estPasDeCote;

  /// Vrai si l'appellation apparaît déjà dans la cave ou le journal.
  final bool dejaExplore;

  /// Vrai si déjà présente dans les envies actives.
  final bool estDansEnvies;

  /// 1 à 2 vins réellement aimés par l'utilisateur qui expliquent le rapprochement.
  final List<VinTemoinPont> vinsProches;

  /// 2 à 3 points sensoriels communs concrets (fraîcheur, tanins fins, bois discret…).
  final List<String> traitsCommuns;

  /// Jusqu'à trois domaines vérifiés de cette appellation / région à guetter sur place. Cherchés à la demande :
  /// les chercher pour les cinq cents terroirs évalués, quand dix-huit s'affichent, coûtait 80 % du calcul (28/12).
  List<FicheDomaineEmbarquee> get domainesVerifies => DecouverteTerroirsService._domainesPourFiche(fiche);

  /// Vin canonique permettant d'ouvrir le Carnet Terroir complet en 1 tap.
  final Wine vinCanonique;

  const RecommendationTerroir({
    required this.fiche,
    required this.couleur,
    required this.cepages,
    required this.score,
    required this.scoreAffiche,
    required this.scoreTri,
    this.libellePole,
    required this.estPasDeCote,
    required this.dejaExplore,
    required this.estDansEnvies,
    required this.vinsProches,
    required this.traitsCommuns,
    required this.vinCanonique,
  });

  String get cleMasquage => '${fiche.id}:$couleur';

  /// Phrase de pont gustatif lisible en une seconde (« Proche de vos Bandols (La Tour du Bon)… »).
  String? get phrasePont {
    if (vinsProches.isEmpty) return null;
    if (vinsProches.length == 1) {
      return tr('Proche de votre {a}', 'Close to your {a}', {'a': vinsProches.first.libelle});
    }
    return tr(
      'Proche de vos {a} et {b}',
      'Close to your {a} and {b}',
      {'a': vinsProches[0].libelle, 'b': vinsProches[1].libelle},
    );
  }
}

/// Un repère de cépage local pour le Mémo Voyage hors-ligne d'un pays.
class RepereCepageVoyage {
  final String cepage;
  final String appellationExemple;
  final String couleur;
  final String? equivalenceFamiliere;

  const RepereCepageVoyage({
    required this.cepage,
    required this.appellationExemple,
    required this.couleur,
    this.equivalenceFamiliere,
  });
}

/// Synthèse hors-ligne « Mémo Voyage » pour un pays donné (ex. Portugal, Italie, Espagne…).
class MemoVoyagePays {
  final String pays;
  final List<RecommendationTerroir> topAppellations;
  final List<RepereCepageVoyage> cepagesAReperer;
  final List<FicheDomaineEmbarquee> domainesAReperer;

  const MemoVoyagePays({
    required this.pays,
    required this.topAppellations,
    required this.cepagesAReperer,
    required this.domainesAReperer,
  });
}

/// Compteur de pépites disponibles par pays (pour la barre de puces horizontale).
class PaysDecouverte {
  final String pays;
  final int nombreAppellations;
  final bool dejaExplore;

  const PaysDecouverte({
    required this.pays,
    required this.nombreAppellations,
    required this.dejaExplore,
  });
}

/// Résultat complet d'une requête « À découvrir ».
class ResultatDecouverte {
  final List<RecommendationTerroir> recommandations;
  final List<PaysDecouverte> paysDisponibles;
  final MemoVoyagePays? memoVoyage;

  /// Nombre de dégustations notées dans la couleur filtrée (ou max toutes couleurs si aucun filtre).
  final int nbDegustationsCouleur;

  /// Vrai si les pourcentages sont fiables (>= 3 dégustations notées dans cette couleur).
  final bool scoresAffichables;

  /// Nombre de dégustations encore nécessaires pour afficher un % fiable (0 si déjà suffisant).
  final int degustationsManquantes;

  const ResultatDecouverte({
    required this.recommandations,
    required this.paysDisponibles,
    this.memoVoyage,
    required this.nbDegustationsCouleur,
    required this.scoresAffichables,
    required this.degustationsManquantes,
  });
}

/// Moteur 100 % local (0 appel réseau, 0 coût IA) de recommandation d'appellations et domaines
/// par pays, adossé au Palais V4 multi-modal et aux 362 fiches appellations + 698 domaines vérifiés.
class DecouverteTerroirsService {
  DecouverteTerroirsService._();

  /// Seuil strict d'honnêteté : sous 3 vins notés dans une couleur, aucun pourcentage n'est affiché.
  static const int seuilDegustationsPourPourcentage = 3;

  static final RegExp _horsMots = RegExp(r'[^a-z0-9]+');
  static String _norm(String? s) =>
      s == null || s.isEmpty ? '' : sansAccents(s).replaceAll(_horsMots, ' ').trim();

  static String _familleCouleur(String? brut) {
    final n = _norm(brut);
    if (n.contains('sparkl') || n.contains('bulle') || n.contains('champagne')) return 'sparkling';
    if (n.contains('sweet') || n.contains('dessert') || n.contains('doux') || n.contains('moelleux')) return 'sweet';
    if (n.contains('fortif') || n.contains('mute')) return 'fortified';
    if (n.contains('ros')) return 'rose';
    if (n.contains('white') || n.contains('blanc') || n.contains('orange')) return 'white';
    return 'red';
  }

  static double? _noteSur10(TastingEntry t) {
    final r = t.rating;
    if (r == null || r <= 0) return null;
    if (t.fault != null && t.fault!.trim().isNotEmpty) return null;
    return t.ratingScale == 5 ? (r * 2.0).clamp(0.0, 10.0) : r.clamp(0.0, 10.0);
  }

  /// Compte le nombre de dégustations notées (hors défauts) par couleur dans le journal.
  static Map<String, int> compterDegustationsParCouleur(List<TastingEntry> journal) {
    final compte = <String, int>{};
    for (final t in journal) {
      if (_noteSur10(t) == null) continue;
      if (!TypeDeVin.estUnVin(t.wineType ?? 'red')) continue;
      final c = _familleCouleur(t.wineType);
      compte[c] = (compte[c] ?? 0) + 1;
    }
    return compte;
  }

  /// Détermine les vraies couleurs produites par une [FicheAppellation] (sans jamais inventer).
  static List<String> couleursDe(FicheAppellation fiche) {
    final nomCourt = _nomSansStatut(fiche.nomOfficiel);
    final connue = VinsConnus.appellation(
      appellation: nomCourt,
      nom: fiche.nomOfficiel,
      region: fiche.region,
      pays: fiche.pays,
    );
    if (connue != null) {
      final c = CouleursDesAppellations.de(connue).where(_estCouleurStandard).toList();
      if (c.isNotEmpty) return c;
    }
    final reg = WineWorld.regionParId(fiche.regionWineWorldId) ??
        WineWorld.region(appellation: nomCourt, region: fiche.region, pays: fiche.pays, parCepage: false);
    if (reg != null) {
      final cles = reg.longevites.keys.where(_estCouleurStandard).toList();
      if (cles.isNotEmpty) return cles;
    }
    return const ['red'];
  }

  static bool _estCouleurStandard(String c) =>
      c == 'red' || c == 'white' || c == 'rose' || c == 'sparkling' || c == 'sweet' || c == 'fortified';

  static String _nomSansStatut(String nomOfficiel) => nomOfficiel
      .replaceAll(RegExp(r'\s+\b(AOC|AOP|DOCG|DOC|DO|DOCa|DOQ|IGP|IGT|AVA|WO|GI|DAC|VdP|Prädikatswein|Grand Cru)\b$', caseSensitive: false), '')
      .trim();

  static List<String> _cepagesPour(FicheAppellation fiche, String couleur) {
    final nomCourt = _nomSansStatut(fiche.nomOfficiel);
    final depuisBase = VinsConnus.cepagesPour(
      nom: fiche.nomOfficiel,
      appellation: nomCourt,
      region: fiche.region,
      pays: fiche.pays,
      type: couleur,
    );
    if (depuisBase.isNotEmpty) return depuisBase.take(3).toList();
    final reg = WineWorld.regionParId(fiche.regionWineWorldId);
    if (reg != null && reg.cepages.isNotEmpty) return reg.cepages.take(3).toList();
    return const [];
  }

  static Wine _vinCanonique(FicheAppellation fiche, String couleur, List<String> cepages) {
    final nomCourt = _nomSansStatut(fiche.nomOfficiel);
    return Wine(
      id: 'decouverte_${fiche.id}_$couleur',
      name: nomCourt,
      type: couleur,
      country: fiche.pays,
      region: fiche.region,
      appellation: nomCourt,
      grapes: [for (final c in cepages) Grape(name: c)],
    );
  }

  static final Map<String, List<String>> _couleursParFiche = {};
  static final Map<String, ({List<String> cepages, Wine vin, WineTasteRadarMetrics profil})> _canoniques = {};

  static ({List<String> cepages, Wine vin, WineTasteRadarMetrics profil}) _canonique(FicheAppellation fiche, String couleur) {
    final cepages = _cepagesPour(fiche, couleur);
    final vin = _vinCanonique(fiche, couleur, cepages);
    return (cepages: cepages, vin: vin, profil: ProfilDuVinDeCave.estimer(vin));
  }

  /// Ce que ce palais donne à chaque terroir : le même tant que ni le palais, ni le modèle, ni la langue (les
  /// phrases) ne changent. Changer de pays ou de couleur, ou ajouter une envie, ne le refait pas.
  static (TasteProfile?, ModelePalaisV3?, String)? _evaluePour;
  static Map<String, ExplicationDuScore?> _evaluations = {};

  /// Tous les terroirs y sont passés, et pas ceux d'un pays ou d'une couleur seulement.
  static bool _toutEvalue = false;

  /// Vrai si les terroirs ont déjà été évalués pour ce palais : l'affichage est alors immédiat.
  static bool dejaEvalue(TasteProfile? palais, ModelePalaisV3? modele) =>
      _toutEvalue &&
      identical(_evaluePour?.$1, palais) &&
      identical(_evaluePour?.$2, modele) &&
      _evaluePour?.$3 == Langue.code;

  static Map<String, ExplicationDuScore?> _evaluationsPour(TasteProfile? palais, ModelePalaisV3? modele) {
    final pour = _evaluePour;
    if (pour == null || !identical(pour.$1, palais) || !identical(pour.$2, modele) || pour.$3 != Langue.code) {
      _evaluePour = (palais, modele, Langue.code);
      _evaluations = {};
      _toutEvalue = false;
    }
    return _evaluations;
  }

  static ExplicationDuScore? _evaluer(Wine vin, TasteProfile? palais, ModelePalaisV3? modeleV3) {
    if (modeleV3 != null && modeleV3.aDesSignauxV3) {
      final v3 = ExplicationDuScore.pourUnVinAvecModele(vin, palais, modeleV3);
      if (v3 != null) return v3;
    }
    if (!TypeDeVin.estUnVin(vin.type)) return null;
    if (palais == null) return null;
    return ExplicationDuScore.expliquer(CarteDeLaCave.depuisLeVin(vin, id: vin.id), palais);
  }

  /// Distance sensorielle normalisée dans `[0, 1]` entre deux profils sur les axes pertinents.
  static double _distanceSensorielle(WineTasteRadarMetrics a, WineTasteRadarMetrics b, String couleur) {
    final rouge = couleur == 'red';
    final diffs = <double>[
      if (rouge) (a.tannin - b.tannin) / 10.0,
      (a.acidity - b.acidity) / 10.0,
      (a.body - b.body) / 10.0,
      (a.fruit - b.fruit) / 10.0,
      (a.oak - b.oak) / 10.0,
      (a.minerality - b.minerality) / 10.0,
    ];
    final sommeCarres = diffs.fold(0.0, (s, d) => s + d * d);
    return math.sqrt(sommeCarres / diffs.length);
  }

  static List<String> _traitsCommuns(WineTasteRadarMetrics cand, WineTasteRadarMetrics? ref, String couleur) {
    final traits = <String>[];
    final rouge = couleur == 'red';
    bool proche(double a, double b) => ref == null || (a - b).abs() <= 2.2;

    if (cand.acidity >= 6.5 && proche(cand.acidity, ref?.acidity ?? cand.acidity)) {
      traits.add(tr('Fraîcheur vive', 'Crisp freshness'));
    }
    if (rouge) {
      if (cand.tannin >= 6.8 && proche(cand.tannin, ref?.tannin ?? cand.tannin)) {
        traits.add(tr('Tanins structurés de garde', 'Structured age-worthy tannins'));
      } else if (cand.tannin <= 4.5 && proche(cand.tannin, ref?.tannin ?? cand.tannin)) {
        traits.add(tr('Tanins souples & soyeux', 'Silky, supple tannins'));
      } else if (proche(cand.tannin, ref?.tannin ?? cand.tannin)) {
        traits.add(tr('Tanins fins & équilibrés', 'Fine, balanced tannins'));
      }
    }
    if (cand.oak <= 3.2 && proche(cand.oak, ref?.oak ?? cand.oak)) {
      traits.add(tr('Bois très discret ou absent', 'Subtle or unoaked profile'));
    } else if (cand.oak >= 6.2 && proche(cand.oak, ref?.oak ?? cand.oak)) {
      traits.add(tr('Élevage boisé assumé', 'Generous oak ageing'));
    }
    if (cand.minerality >= 6.5 && proche(cand.minerality, ref?.minerality ?? cand.minerality)) {
      traits.add(tr('Belle tension minérale', 'Marked mineral tension'));
    }
    if (cand.body >= 7.0 && proche(cand.body, ref?.body ?? cand.body)) {
      traits.add(tr('Matière ample & profonde', 'Deep, full-bodied texture'));
    } else if (cand.body <= 4.5 && proche(cand.body, ref?.body ?? cand.body)) {
      traits.add(tr('Toucher digeste & délié', 'Light, poised feel'));
    }
    if (cand.fruit >= 6.8 && traits.length < 3) {
      traits.add(tr('Fruit net & expressif', 'Vibrant, expressive fruit'));
    }
    return traits.take(3).toList();
  }

  /// Les fiches embarquées ne changent pas pendant que l'app tourne : ce qu'on en tire se garde.
  static final Map<String, List<FicheDomaineEmbarquee>> _domainesParFiche = {};
  static final List<({FicheDomaineEmbarquee d, String region, String lieu, String parcelles})> _domainesNormes = [
    for (final d in FichesDomainesResolver.tousDomaines)
      (d: d, region: _norm(d.region), lieu: _norm(d.lieu.fr), parcelles: d.parcellesCles.map(_norm).join(' ')),
  ];

  static List<FicheDomaineEmbarquee> _domainesPourFiche(FicheAppellation fiche) =>
      _domainesParFiche[fiche.id] ??= _chercherLesDomaines(fiche);

  static List<FicheDomaineEmbarquee> _chercherLesDomaines(FicheAppellation fiche) {
    final nomCourt = _norm(_nomSansStatut(fiche.nomOfficiel));
    final aliasNorm = {nomCourt, ...fiche.alias.map(_norm)}.where((s) => s.length >= 3).toSet();
    final memePays = <String, bool>{};
    final candidats = <({FicheDomaineEmbarquee d, int prio})>[];
    for (final (:d, region: reg, :lieu, :parcelles) in _domainesNormes) {
      if (!(memePays[d.pays] ??= WineWorld.memePays(d.pays, fiche.pays))) continue;
      var score = 0;
      if (aliasNorm.any((a) => reg.contains(a) || a.contains(reg) && reg.length >= 4)) {
        score += 3;
      }
      if (aliasNorm.any((a) => lieu.contains(a) || parcelles.contains(a))) {
        score += 2;
      }
      if (score == 0) continue;
      if ((d.urlSiteOfficiel ?? '').isNotEmpty) score += 1;
      candidats.add((d: d, prio: score));
    }
    candidats.sort((a, b) => b.prio.compareTo(a.prio));
    return [for (final c in candidats.take(3)) c.d];
  }

  static String _libelleVinAime(TastingEntry t) {
    final app = (t.appellation ?? '').trim();
    final prod = (t.producer ?? '').trim();
    final nom = (t.wineName ?? '').trim();
    if (app.isNotEmpty && prod.isNotEmpty) return '$app ($prod)';
    if (app.isNotEmpty) return app;
    if (prod.isNotEmpty && nom.isNotEmpty && !_norm(nom).contains(_norm(prod))) return '$prod — $nom';
    return nom.isNotEmpty ? nom : prod;
  }

  /// Calcule les recommandations « À découvrir » personnalisées (tous pays ou pays ciblé),
  /// avec ponts gustatifs, domaines vérifiés et Mémo Voyage hors-ligne.
  static ResultatDecouverte calculer({
    required TasteProfile? palais,
    required ModelePalaisV3? modeleV3,
    required List<TastingEntry> journal,
    required List<Bottle> cave,
    List<EnvieVin> envies = const [],
    String? filtrePays,
    String? filtreCouleur,
    bool modePasDeCote = false,
    bool inclureDejaExplores = false,
    Set<String> idsMasques = const {},
    int limite = 18,
  }) {
    final comptesCouleur = compterDegustationsParCouleur(journal);

    // 1. Repérer les terroirs, cépages et pays déjà connus (cave + journal).
    final terroirsConnus = <String>{};
    final cepagesConnus = <String>{};
    final paysConnus = <String>{};

    void noterVin(Wine w) {
      if (w.isSpirit) return;
      if (w.country.trim().isNotEmpty) paysConnus.add(_norm(w.country));
      for (final g in w.grapes) {
        final ng = _norm(g.name);
        if (ng.isNotEmpty) cepagesConnus.add(ng);
      }
      final f = CarnetTerroirResolver.trouverFiche(
        appellation: w.appellation,
        nom: w.name,
        region: w.region,
        sousRegion: w.subRegion,
        pays: w.country,
      );
      if (f != null) terroirsConnus.add(f.id);
    }

    for (final b in cave) {
      if (b.wine != null && b.quantity > 0) noterVin(b.wine!);
    }
    for (final t in journal) {
      noterVin(t.enVin);
      for (final c in t.cepages) {
        final nc = _norm(c);
        if (nc.isNotEmpty) cepagesConnus.add(nc);
      }
    }

    // 2. Préparer les vins réellement aimés du journal par couleur (pour les ponts gustatifs).
    final aimesParCouleur = <String, List<({TastingEntry t, WineTasteRadarMetrics profil, double note, String libelle})>>{};
    final vusLibelles = <String>{};
    final journalTrie = [
      for (final t in journal)
        if ((_noteSur10(t) ?? 0) >= 7.5 || t.isFavorite) t,
    ]..sort((a, b) => (_noteSur10(b) ?? 8.0).compareTo(_noteSur10(a) ?? 8.0));

    for (final t in journalTrie) {
      if (!TypeDeVin.estUnVin(t.wineType ?? 'red')) continue;
      final c = _familleCouleur(t.wineType);
      final lib = _libelleVinAime(t);
      if (lib.isEmpty) continue;
      final cleLib = '$c|${_norm(t.appellation ?? lib)}';
      if (!vusLibelles.add(cleLib)) continue;
      final vin = t.enVin;
      final profil = ProfilDuVinDeCave.estimer(vin);
      (aimesParCouleur[c] ??= []).add((
        t: t,
        profil: profil,
        note: _noteSur10(t) ?? 8.5,
        libelle: lib,
      ));
    }

    // Index des envies actives par terroirId pour marquer instantanément « Déjà dans vos envies ».
    final enviesTerroirIds = <String>{
      for (final e in envies)
        if (!e.estAchete && e.typeEnvie == TypeEnvie.appellation && (e.terroirId ?? '').isNotEmpty) e.terroirId!,
    };

    // 3. Compter les pays disponibles dans la base embarquée (pour les puces de filtre pays).
    final fichesParPays = <String, int>{};
    for (final f in CarnetTerroirResolver.toutesFiches) {
      fichesParPays[f.pays] = (fichesParPays[f.pays] ?? 0) + 1;
    }
    final paysDisponibles = [
      for (final e in fichesParPays.entries)
        PaysDecouverte(
          pays: e.key,
          nombreAppellations: e.value,
          dejaExplore: paysConnus.contains(_norm(e.key)),
        ),
    ]..sort((a, b) => b.nombreAppellations.compareTo(a.nombreAppellations));

    // 4. Évaluer chaque (FicheAppellation, couleur) éligible.
    final couleurFiltree = filtreCouleur == null ? null : _familleCouleur(filtreCouleur);
    final toutesRecos = <RecommendationTerroir>[];
    final evaluations = _evaluationsPour(palais, modeleV3);

    for (final fiche in CarnetTerroirResolver.toutesFiches) {
      if (filtrePays != null && filtrePays.isNotEmpty && !WineWorld.memePays(fiche.pays, filtrePays)) {
        continue;
      }
      final dejaExplore = terroirsConnus.contains(fiche.id);
      if (dejaExplore && !inclureDejaExplores && filtrePays == null) continue;

      for (final c in _couleursParFiche[fiche.id] ??= couleursDe(fiche)) {
        if (couleurFiltree != null && c != couleurFiltree) continue;
        // Par défaut (sans filtre couleur), éviter les fortifiés/doux si jamais goûtés sauf si demandés.
        if (couleurFiltree == null && (c == 'fortified' || c == 'sweet') && (comptesCouleur[c] ?? 0) == 0) {
          continue;
        }
        final cleMasq = '${fiche.id}:$c';
        if (idsMasques.contains(cleMasq)) continue;

        final (:cepages, vin: vinCan, profil: profilCan) = _canoniques[cleMasq] ??= _canonique(fiche, c);
        final eval = evaluations.putIfAbsent(cleMasq, () => _evaluer(vinCan, palais, modeleV3));

        final nbDeg = comptesCouleur[c] ?? 0;
        final fiable = nbDeg >= seuilDegustationsPourPourcentage && eval != null;
        final scoreBrut = eval?.score ?? 70.0;

        // Pont gustatif : trouver les 1–2 vins aimés les plus proches sensoriellement.
        final aimes = aimesParCouleur[c] ?? const [];
        final proches = <({double dist, VinTemoinPont vin, WineTasteRadarMetrics profil})>[];
        for (final a in aimes) {
          // Ne jamais citer exactement la même appellation comme « proche d'elle-même ».
          if (_norm(a.t.appellation) == _norm(_nomSansStatut(fiche.nomOfficiel))) continue;
          final d = _distanceSensorielle(profilCan, a.profil, c);
          if (d <= 0.36) {
            proches.add((
              dist: d,
              vin: VinTemoinPont(
                libelle: a.libelle,
                appellation: a.t.appellation,
                producteur: a.t.producer,
                noteSur10: a.note,
              ),
              profil: a.profil,
            ));
          }
        }
        proches.sort((a, b) => a.dist.compareTo(b.dist));
        final topProches = proches.take(2).toList();
        final traits = _traitsCommuns(profilCan, topProches.firstOrNull?.profil, c);

        final cepagesNouveaux = [
          for (final cep in cepages)
            if (!cepagesConnus.contains(_norm(cep))) cep,
        ];
        final paysNeuf = !paysConnus.contains(_norm(fiche.pays));
        final estPasDeCote = !dejaExplore && (cepagesNouveaux.isNotEmpty || paysNeuf);

        // Score de tri : affinité Palais V4 + petit bonus nouveauté (les inexplorés passent devant).
        var scoreTri = scoreBrut;
        if (!dejaExplore) scoreTri += 3.0;
        if (modePasDeCote && estPasDeCote) scoreTri += 6.0;
        if (!modePasDeCote && !estPasDeCote) scoreTri += 2.5;
        if (topProches.isNotEmpty) scoreTri += 1.5;

        toutesRecos.add(RecommendationTerroir(
          fiche: fiche,
          couleur: c,
          cepages: cepages,
          score: fiable ? eval.score : null,
          scoreAffiche: fiable ? eval.scoreAffiche : null,
          scoreTri: scoreTri,
          libellePole: fiable ? eval.libellePole : null,
          estPasDeCote: estPasDeCote,
          dejaExplore: dejaExplore,
          estDansEnvies: enviesTerroirIds.contains(fiche.id),
          vinsProches: [for (final p in topProches) p.vin],
          traitsCommuns: traits,
          vinCanonique: vinCan,
        ));
      }
    }

    if (couleurFiltree == null && (filtrePays == null || filtrePays.isEmpty)) _toutEvalue = true;

    // 5. Filtrer selon le mode (Valeur sûre vs Pas de côté) avec repli doux si peu d'entrées dans un pays.
    var retenues = [
      for (final r in toutesRecos)
        if (!modePasDeCote || r.estPasDeCote) r,
    ];
    if (retenues.isEmpty) retenues = toutesRecos;

    // 6. Tri avec diversité multi-modale : si le palais a plusieurs pôles (ex. boisé & sans bois),
    //    alterner les meilleurs représentants de chaque pôle en tête de liste.
    retenues.sort((a, b) => b.scoreTri.compareTo(a.scoreTri));
    final finale = _diversifierParPolesEtPays(retenues, limite: limite, paysFixe: filtrePays != null);

    // 7. Statut d'honnêteté pour la couleur affichée.
    final int nbDegRef;
    if (couleurFiltree != null) {
      nbDegRef = comptesCouleur[couleurFiltree] ?? 0;
    } else {
      nbDegRef = comptesCouleur.values.fold(0, (m, v) => v > m ? v : m);
    }
    final scoresAffichables = nbDegRef >= seuilDegustationsPourPourcentage && (palais != null || (modeleV3?.aDesSignauxV3 ?? false));
    final manquantes = math.max(0, seuilDegustationsPourPourcentage - nbDegRef);

    // 8. Mémo Voyage automatique dès qu'un pays précis est sélectionné.
    MemoVoyagePays? memo;
    if (filtrePays != null && filtrePays.isNotEmpty) {
      memo = _construireMemoVoyage(filtrePays, finale);
    }

    return ResultatDecouverte(
      recommandations: finale,
      paysDisponibles: paysDisponibles,
      memoVoyage: memo,
      nbDegustationsCouleur: nbDegRef,
      scoresAffichables: scoresAffichables,
      degustationsManquantes: manquantes,
    );
  }

  /// Préserve la multi-modalité (Palais V4) et évite qu'un seul pays monopolise « Tous pays ».
  static List<RecommendationTerroir> _diversifierParPolesEtPays(
    List<RecommendationTerroir> tries, {
    required int limite,
    required bool paysFixe,
  }) {
    final sortie = <RecommendationTerroir>[];
    final vusFiches = <String>{};
    final parPays = <String, int>{};
    final maxParPays = paysFixe ? limite : 3;

    // Passe 1 : garantir au moins un représentant par pôle de plaisir actif (ex. boisé + sans bois).
    final polesVus = <String>{};
    for (final r in tries) {
      final p = r.libellePole;
      if (p == null || p.isEmpty || polesVus.contains(p)) continue;
      if (vusFiches.contains(r.fiche.id)) continue;
      if ((parPays[r.fiche.pays] ?? 0) >= maxParPays) continue;
      polesVus.add(p);
      vusFiches.add(r.fiche.id);
      parPays[r.fiche.pays] = (parPays[r.fiche.pays] ?? 0) + 1;
      sortie.add(r);
      if (sortie.length >= limite) return sortie;
    }

    // Passe 2 : compléter par score décroissant en gardant la diversité géographique.
    for (final r in tries) {
      if (vusFiches.contains(r.fiche.id)) continue;
      if ((parPays[r.fiche.pays] ?? 0) >= maxParPays) continue;
      vusFiches.add(r.fiche.id);
      parPays[r.fiche.pays] = (parPays[r.fiche.pays] ?? 0) + 1;
      sortie.add(r);
      if (sortie.length >= limite) break;
    }
    return sortie;
  }

  static MemoVoyagePays? _construireMemoVoyage(String pays, List<RecommendationTerroir> recos) {
    if (recos.isEmpty) return null;
    final top = recos.take(5).toList();
    final cepagesVus = <String>{};
    final reperes = <RepereCepageVoyage>[];
    for (final r in top) {
      for (final cep in r.cepages) {
        final nc = _norm(cep);
        if (nc.isEmpty || !cepagesVus.add(nc)) continue;
        final equiv = r.vinsProches.isNotEmpty
            ? tr('façon {v}', 'similar to {v}', {'v': r.vinsProches.first.appellation ?? r.vinsProches.first.libelle})
            : (r.traitsCommuns.isNotEmpty ? r.traitsCommuns.first.toLowerCase() : null);
        reperes.add(RepereCepageVoyage(
          cepage: cep,
          appellationExemple: _nomSansStatut(r.fiche.nomOfficiel),
          couleur: r.couleur,
          equivalenceFamiliere: equiv,
        ));
        if (reperes.length >= 4) break;
      }
      if (reperes.length >= 4) break;
    }

    final domainesVus = <String>{};
    final domaines = <FicheDomaineEmbarquee>[];
    for (final r in top) {
      for (final d in r.domainesVerifies) {
        if (domainesVus.add(d.id)) {
          domaines.add(d);
          if (domaines.length >= 6) break;
        }
      }
      if (domaines.length >= 6) break;
    }

    return MemoVoyagePays(
      pays: top.first.fiche.pays,
      topAppellations: top,
      cepagesAReperer: reperes,
      domainesAReperer: domaines,
    );
  }
}
