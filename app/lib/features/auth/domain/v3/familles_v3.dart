import 'dart:typed_data';

import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/sans_accents.dart';
import '../../../cellar/domain/douceur_du_vin.dart';
import '../../../cellar/domain/type_de_vin.dart';
import '../../../cellar/domain/wine.dart';
import '../../../journal/domain/questionnaire_de_degustation.dart';
import '../../../journal/domain/tasting_entry.dart';
import '../../../menu_scan/domain/menu_wine.dart';
import '../../../sommelier/domain/profil_du_vin.dart';
import '../palais.dart';

/// Les 4 familles œnologiques du Palais V3 (Cycle 2 · v1.23).
///
/// Contrairement à la V2 (2 familles rouge / blanc) qui mêlait Champagne extra-brut,
/// Chablis sec et Sauternes liquoreux dans le même vecteur, V3 isole `bulles` et `doux`
/// tout en partageant l'information transversale par *partial pooling* quand une famille
/// est encore peu renseignée ($n_f < 3$).
enum FamilleV3 {
  rouge,
  blancSec,
  bulles,
  doux;

  /// Identifiant SQL persisté (`tasting_comparisons.famille`).
  String get cleSql => switch (this) {
        rouge => 'rouge',
        blancSec => 'blanc_sec',
        bulles => 'bulles',
        doux => 'doux',
      };

  /// Correspondance vers la famille V2 (`rouge` / `blanc`) pour compatibilité ascendante.
  String get familleV2 => this == rouge ? FamillesDeVins.rouge : FamillesDeVins.blanc;

  /// Libellé complet localisé (onglets Radar, fiches).
  String get nom => switch (this) {
        rouge => tr('Rouges', 'Reds'),
        blancSec => tr('Blancs & Rosés', 'Whites & Rosés'),
        bulles => tr('Bulles', 'Sparkling'),
        doux => tr('Doux & Liquoreux', 'Sweet & Dessert'),
      };

  /// Libellé court localisé (puces, onglets compacts).
  String get nomCourt => switch (this) {
        rouge => tr('Rouges', 'Reds'),
        blancSec => tr('Blancs', 'Whites'),
        bulles => tr('Bulles', 'Sparkling'),
        doux => tr('Doux', 'Sweet'),
      };

  static FamilleV3? depuisCleSql(String? cle) => switch (cle?.trim().toLowerCase()) {
        'rouge' => rouge,
        'blanc_sec' || 'blanc' => blancSec,
        'bulles' || 'sparkling' => bulles,
        'doux' || 'dessert' => doux,
        _ => null,
      };
}

final _motsBulles = RegExp(
  r'\b(champagne|cremant|cava|prosecco|franciacorta|spumante|sekt|blanquette|clairette|sparkling|effervescent|petillant|pet nat|pet-nat|bulles|lambrusco|asti|moscato d asti)\b',
);

final _motsDoux = RegExp(
  r'\b(sauternes|barsac|loupiac|sainte croix du mont|monbazillac|coteaux du layon|quarts de chaume|bonnezeaux|vendanges tardives|selection de grains nobles|tokaji aszu|tokay|eiswein|icewine|ice wine|beerenauslese|trockenbeerenauslese|passito|vin santo|recioto|banyuls|rivesaltes|muscat de beaumes|muscat de rivesaltes|porto|vintage port|tawny|ruby port|lbv|pedro ximenez|moelleux|liquoreux|doux|sweet|dessert)\b',
);

final _motsSecExplicit = RegExp(r'\b(sec|dry|brut|extra brut|nature|zero dosage|trocken|furmint)\b');

/// Résout la famille V3 d'un vin, ou `null` pour un spiritueux / hors-vin.
///
/// L'ordre compte :
/// 1. Spiritueux → `null`.
/// 2. Bulles détectées avant `blanc` (un « Champagne Blanc de Blancs » est une bulle).
/// 3. Doux / liquoreux / mutés doux (Sauternes, Banyuls, Porto Vintage…) → `doux`
///    (ou `douceurSur10 >= 4.5` sur un blanc/rosé).
/// 4. Rouge → `rouge`, Blanc / Rosé / Orange → `blancSec`.
FamilleV3? familleV3De(
  String? typeVin, {
  String? appellation,
  String? nom,
  double? douceurSur10,
}) {
  final brutType = (typeVin ?? '').trim().toLowerCase();
  const typesMutes = {'fortified', 'muté', 'mute', 'vdn', 'porto', 'sherry'};
  if (brutType.isNotEmpty && !TypeDeVin.estUnVin(brutType)) {
    if (!typesMutes.contains(brutType)) return null;
  }

  final texte = sansAccents('${typeVin ?? ''} ${appellation ?? ''} ${nom ?? ''}');
  final mentionSec = _motsSecExplicit.hasMatch(texte);
  final estDouxParNom = !mentionSec &&
      (_motsDoux.hasMatch(texte) || RegExp(r'\b(jurancon|maury)\b').hasMatch(texte));
  final estMuteDoux = typesMutes.contains(brutType) || estDouxParNom;

  // Un Champagne / Crémant sec est une bulle ; un Moscato d'Asti très doux reste une bulle douce
  // mais un Sauternes / Banyuls / Porto va en `doux`.
  if (_motsBulles.hasMatch(texte) && !_motsDoux.hasMatch(sansAccents(typeVin ?? ''))) {
    return FamilleV3.bulles;
  }

  final c = couleurDuQuestionnaire(typeVin);
  if (c == 'sparkling') return FamilleV3.bulles;
  if (c == 'dessert' || estMuteDoux) return FamilleV3.doux;
  if (c == 'red') {
    if (douceurSur10 != null && douceurSur10 >= 5.5) return FamilleV3.doux;
    return FamilleV3.rouge;
  }
  if (c == 'white' || c == 'rose' || c == 'orange') {
    if (douceurSur10 != null && douceurSur10 >= 4.5) return FamilleV3.doux;
    return FamilleV3.blancSec;
  }
  return null;
}

/// Axes actifs pour une famille V3 : les tanins ne s'appliquent qu'aux rouges.
List<String> axesDeFamilleV3(FamilleV3 famille) => [
      for (final a in AxesDuPalais.tous)
        if (a != AxesDuPalais.tanins || famille == FamilleV3.rouge) a,
    ];

/// Indices (0..5) correspondant aux axes actifs dans [VecteurVinV3].
List<int> indicesActifsDeFamilleV3(FamilleV3 famille) => famille == FamilleV3.rouge
    ? const [0, 1, 2, 3, 4, 5]
    : const [0, 1, 2, 4, 5];

/// Valeur neutre (0–10) par famille V3 et par axe quand rien n'est encore appris.
double neutreDeFamilleV3(FamilleV3 famille, String axe) => switch ((famille, axe)) {
      (FamilleV3.rouge, AxesDuPalais.douceur) => 0.5,
      (FamilleV3.rouge, AxesDuPalais.corps) => 6.0,
      (FamilleV3.rouge, AxesDuPalais.fraicheur) => 5.0,
      (FamilleV3.rouge, AxesDuPalais.tanins) => 5.0,
      (FamilleV3.rouge, AxesDuPalais.boise) => 3.5,
      (FamilleV3.rouge, AxesDuPalais.evolution) => 4.0,
      (FamilleV3.blancSec, AxesDuPalais.douceur) => 1.0,
      (FamilleV3.blancSec, AxesDuPalais.corps) => 4.5,
      (FamilleV3.blancSec, AxesDuPalais.fraicheur) => 6.5,
      (FamilleV3.blancSec, AxesDuPalais.boise) => 3.0,
      (FamilleV3.blancSec, AxesDuPalais.evolution) => 3.5,
      (FamilleV3.bulles, AxesDuPalais.douceur) => 1.5,
      (FamilleV3.bulles, AxesDuPalais.corps) => 4.0,
      (FamilleV3.bulles, AxesDuPalais.fraicheur) => 7.8,
      (FamilleV3.bulles, AxesDuPalais.boise) => 2.5,
      (FamilleV3.bulles, AxesDuPalais.evolution) => 4.0,
      (FamilleV3.doux, AxesDuPalais.douceur) => 7.5,
      (FamilleV3.doux, AxesDuPalais.corps) => 6.5,
      (FamilleV3.doux, AxesDuPalais.fraicheur) => 6.0,
      (FamilleV3.doux, AxesDuPalais.boise) => 3.5,
      (FamilleV3.doux, AxesDuPalais.evolution) => 5.0,
      _ => 5.0,
    };

/// Onglets affichés sur le Radar du palais : toujours Rouges + Blancs & Rosés ;
/// ajout dynamique de Bulles (dès ≥ 2 dégustations) et Doux (dès ≥ 2 dégustations).
List<FamilleV3> ongletsVisibles(Map<FamilleV3, int> comptes) => [
      FamilleV3.rouge,
      FamilleV3.blancSec,
      if ((comptes[FamilleV3.bulles] ?? 0) >= 2) FamilleV3.bulles,
      if ((comptes[FamilleV3.doux] ?? 0) >= 2) FamilleV3.doux,
    ];

/// Partage hiérarchique (*partial pooling*) entre familles sur les 3 axes transversaux.
///
/// `tanins` et `douceur` ne sont jamais partagés entre familles : aimer le Sauternes doux
/// ne doit jamais déplacer la préférence de douceur des Chablis secs.
class PartialPoolingV3 {
  PartialPoolingV3._();

  static const Set<String> axesTransversaux = {
    AxesDuPalais.fraicheur,
    AxesDuPalais.boise,
    AxesDuPalais.evolution,
  };

  /// Poids $\alpha = \frac{3 - n_f}{3} \times 0{,}35$ pour $n_f < 3$, nul sinon.
  static double alpha(int nFamille) {
    if (nFamille >= 3) return 0.0;
    final n = nFamille < 0 ? 0 : nFamille;
    return ((3 - n) / 3.0) * 0.35;
  }

  /// Prior d'une famille sur [axe] (0–10), mélangé à la moyenne globale apprise
  /// sur les autres familles uniquement si [axe] est transversal et $n_f < 3$.
  static double priorPour({
    required FamilleV3 famille,
    required String axe,
    required int nFamille,
    required double? moyenneGlobaleAutresFamilles,
  }) {
    final neutre = neutreDeFamilleV3(famille, axe);
    if (!axesTransversaux.contains(axe) || moyenneGlobaleAutresFamilles == null) {
      return neutre;
    }
    final a = alpha(nFamille);
    if (a <= 0) return neutre;
    return ((1.0 - a) * neutre + a * moyenneGlobaleAutresFamilles).clamp(0.0, 10.0);
  }
}

/// Vecteur sensoriel 6D d'un vin sur l'échelle 0–10, rangé en [Float64List] compact
/// dans l'ordre fixe `[acidity, sweetness, body, tannin, oak, evolution]`.
class VecteurVinV3 {
  static const int idxFraicheur = 0;
  static const int idxDouceur = 1;
  static const int idxCorps = 2;
  static const int idxTanins = 3;
  static const int idxBoise = 4;
  static const int idxEvolution = 5;

  static const List<String> ordreAxes = [
    AxesDuPalais.fraicheur,
    AxesDuPalais.douceur,
    AxesDuPalais.corps,
    AxesDuPalais.tanins,
    AxesDuPalais.boise,
    AxesDuPalais.evolution,
  ];

  static int indexDeLAxe(String axe) => switch (axe) {
        AxesDuPalais.fraicheur || 'fraicheur' => idxFraicheur,
        AxesDuPalais.douceur || 'douceur' => idxDouceur,
        AxesDuPalais.corps || 'corps' => idxCorps,
        AxesDuPalais.tanins || 'tanins' || 'tannins' => idxTanins,
        AxesDuPalais.boise || 'boise' => idxBoise,
        AxesDuPalais.evolution || 'evolution' => idxEvolution,
        _ => -1,
      };

  static String? normaliserCleAxe(String cle) {
    final idx = indexDeLAxe(cle.trim().toLowerCase());
    return idx >= 0 ? ordreAxes[idx] : null;
  }

  final FamilleV3 famille;
  final Float64List valeurs;

  VecteurVinV3({required this.famille, required Float64List valeurs})
      : assert(valeurs.length == 6),
        valeurs = Float64List.fromList(valeurs);

  factory VecteurVinV3.depuisAxes({
    required FamilleV3 famille,
    double? fraicheur,
    double? douceur,
    double? corps,
    double? tanins,
    double? boise,
    double? evolution,
  }) {
    final v = Float64List(6);
    v[idxFraicheur] = (fraicheur ?? neutreDeFamilleV3(famille, AxesDuPalais.fraicheur)).clamp(0.0, 10.0);
    v[idxDouceur] = (douceur ?? neutreDeFamilleV3(famille, AxesDuPalais.douceur)).clamp(0.0, 10.0);
    v[idxCorps] = (corps ?? neutreDeFamilleV3(famille, AxesDuPalais.corps)).clamp(0.0, 10.0);
    v[idxTanins] = famille == FamilleV3.rouge
        ? (tanins ?? neutreDeFamilleV3(famille, AxesDuPalais.tanins)).clamp(0.0, 10.0)
        : 0.0;
    v[idxBoise] = (boise ?? neutreDeFamilleV3(famille, AxesDuPalais.boise)).clamp(0.0, 10.0);
    v[idxEvolution] = (evolution ?? neutreDeFamilleV3(famille, AxesDuPalais.evolution)).clamp(0.0, 10.0);
    return VecteurVinV3(famille: famille, valeurs: v);
  }

  factory VecteurVinV3.depuisMap(FamilleV3 famille, Map<String, double> axesSur10) {
    double? lire(String axe) {
      final v = axesSur10[axe];
      if (v != null && v.isFinite) return v;
      return null;
    }

    return VecteurVinV3.depuisAxes(
      famille: famille,
      fraicheur: lire(AxesDuPalais.fraicheur) ?? lire('fraicheur'),
      douceur: lire(AxesDuPalais.douceur) ?? lire('douceur'),
      corps: lire(AxesDuPalais.corps) ?? lire('corps'),
      tanins: lire(AxesDuPalais.tanins) ?? lire('tannins') ?? lire('tanins'),
      boise: lire(AxesDuPalais.boise) ?? lire('boise'),
      evolution: lire(AxesDuPalais.evolution),
    );
  }

  /// Construit le vecteur 6D d'un [Wine] (préférant `wine.sensoryVector` si stocké en base).
  static VecteurVinV3? depuisVin(Wine vin, {DateTime? le}) {
    final profil = ProfilDuVin.deLaCave(vin, le: le);
    final douceurEstimee = DouceurDuVin.estimer(
      type: vin.type,
      nom: vin.name,
      appellation: vin.appellation,
      region: vin.region,
      pays: vin.country,
      classification: vin.classification,
      cepages: [for (final g in vin.grapes) g.name],
    );
    final douceurSur10 = vin.sensoryVector?[AxesDuPalais.douceur] ??
        (profil.sur10(AxesDuPalais.douceur) ?? douceurEstimee.valeur * 10.0);
    final famille = familleV3De(
      vin.type,
      appellation: vin.appellation,
      nom: vin.name,
      douceurSur10: douceurSur10,
    );
    if (famille == null) return null;

    final map = <String, double>{
      for (final a in AxesDuPalais.tous)
        if (profil.sur10(a) case final val?) a: val,
      AxesDuPalais.douceur: douceurSur10,
      if (vin.sensoryVector != null) ...vin.sensoryVector!,
    };
    return VecteurVinV3.depuisMap(famille, map);
  }

  /// Construit le vecteur 6D d'un [MenuWine] (carte de restaurant ou cave présentée à table).
  static VecteurVinV3? depuisVinDeCarte(MenuWine vin, {DateTime? le}) {
    final douceur = ProfilDuVin.douceurDeLaCarte(vin);
    final famille = familleV3De(
      vin.wineType,
      appellation: vin.appellation,
      nom: vin.name,
      douceurSur10: douceur,
    );
    if (famille == null) return null;

    final profil = ProfilDuVin.deLaCarte(vin, le: le);
    return VecteurVinV3.depuisAxes(
      famille: famille,
      fraicheur: profil.sur10(AxesDuPalais.fraicheur) ?? vin.metrics.acidity,
      douceur: douceur,
      corps: profil.sur10(AxesDuPalais.corps) ?? vin.metrics.body,
      tanins: famille == FamilleV3.rouge
          ? (profil.sur10(AxesDuPalais.tanins) ?? vin.metrics.tannins)
          : 0.0,
      boise: profil.sur10(AxesDuPalais.boise) ?? vin.metrics.oak,
      evolution: profil.sur10(AxesDuPalais.evolution),
    );
  }

  /// Construit le vecteur 6D d'une [TastingEntry] en privilégiant le snapshot figé au jour J,
  /// complété par `ProfilDuVin.deLaCave(entry.enVin, le: entry.consumedAt)`.
  static VecteurVinV3? depuisDegustation(TastingEntry entry) {
    final snap = entry.wineVectorSnapshot;
    Map<String, double> axesSnap = const {};
    if (snap != null && snap['axes'] is Map) {
      axesSnap = {
        for (final e in (snap['axes'] as Map).entries)
          if (e.value is num && (e.value as num).isFinite) e.key.toString(): (e.value as num).toDouble(),
      };
    }

    final vin = entry.enVin;
    final profil = ProfilDuVin.deLaCave(vin, le: entry.consumedAt);
    final douceurSur10 = axesSnap[AxesDuPalais.douceur] ??
        profil.sur10(AxesDuPalais.douceur) ??
        DouceurDuVin.estimer(
          type: entry.wineType ?? 'red',
          nom: entry.wineName ?? '',
          appellation: entry.appellation,
          region: entry.region ?? '',
          pays: entry.country ?? '',
          classification: entry.classification,
          cepages: entry.cepages,
        ).valeur *
            10.0;

    final familleSnap = snap != null ? FamilleV3.depuisCleSql(snap['famille']?.toString()) : null;
    final famille = familleV3De(
          entry.wineType,
          appellation: entry.appellation,
          nom: entry.wineName,
          douceurSur10: douceurSur10,
        ) ??
        familleSnap;
    if (famille == null) return null;

    final fusion = <String, double>{
      for (final a in AxesDuPalais.tous)
        if (profil.sur10(a) case final val?) a: val,
      AxesDuPalais.douceur: douceurSur10,
      ...axesSnap,
    };
    return VecteurVinV3.depuisMap(famille, fusion);
  }

  double operator [](int index) => valeurs[index];

  double get fraicheur => valeurs[idxFraicheur];
  double get douceur => valeurs[idxDouceur];
  double get corps => valeurs[idxCorps];
  double get tanins => valeurs[idxTanins];
  double get boise => valeurs[idxBoise];
  double get evolution => valeurs[idxEvolution];

  double surAxe(String axe) {
    final idx = indexDeLAxe(axe);
    return idx >= 0 ? valeurs[idx] : 5.0;
  }

  /// Copie avec un axe décalé de [delta], borné dans `[0, 10]`.
  VecteurVinV3 avecDecalage(String axe, double delta) {
    final idx = indexDeLAxe(axe);
    if (idx < 0) return this;
    final copie = Float64List.fromList(valeurs);
    copie[idx] = (copie[idx] + delta).clamp(0.0, 10.0);
    return VecteurVinV3(famille: famille, valeurs: copie);
  }

  Map<String, double> toJson() => {
        AxesDuPalais.fraicheur: double.parse(fraicheur.toStringAsFixed(2)),
        AxesDuPalais.douceur: double.parse(douceur.toStringAsFixed(2)),
        AxesDuPalais.corps: double.parse(corps.toStringAsFixed(2)),
        if (famille == FamilleV3.rouge) AxesDuPalais.tanins: double.parse(tanins.toStringAsFixed(2)),
        AxesDuPalais.boise: double.parse(boise.toStringAsFixed(2)),
        AxesDuPalais.evolution: double.parse(evolution.toStringAsFixed(2)),
      };

  static VecteurVinV3 fromJson(FamilleV3 famille, Map<String, dynamic> json) {
    final axes = <String, double>{
      for (final e in json.entries)
        if (e.value is num && (e.value as num).isFinite) e.key: (e.value as num).toDouble(),
    };
    return VecteurVinV3.depuisMap(famille, axes);
  }
}
