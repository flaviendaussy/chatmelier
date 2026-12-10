import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import 'aging_reference.dart';
import 'wine_world/wine_world.dart';

/// D'où vient la fenêtre de garde d'un vin (04/12), dans l'ordre où elle fait foi.
///
/// 1. [utilisateur] : la personne l'a écrite elle-même — sacrée, rien ne la réécrit ;
/// 2. [sourcesWeb] : le sommelier l'a vérifiée en ligne, sur des sources œnologiques ;
/// 3. [iaSommelier] : le sommelier l'a estimée sur la fiche complète, sans recherche ;
/// 4. [estimationStyle] : l'app l'a déduite de l'appellation, du rang et du millésime, faute de mieux.
enum SourceApogee {
  utilisateur('utilisateur'),
  sourcesWeb('sources_web'),
  iaSommelier('ia_sommelier'),
  estimationStyle('estimation_style');

  final String cle;
  const SourceApogee(this.cle);

  static SourceApogee? depuis(Object? cle) => switch (cle) {
        'utilisateur' => utilisateur,
        'sources_web' => sourcesWeb,
        'ia_sommelier' => iaSommelier,
        'estimation_style' => estimationStyle,
        _ => null,
      };

  /// Ce que la fiche en dit, discrètement, sous la courbe.
  Phrase get libelle => switch (this) {
        utilisateur => const Phrase('Modifié par vous', 'Set by you'),
        sourcesWeb => const Phrase('Vérifié en ligne', 'Checked online'),
        iaSommelier => const Phrase('Estimé par Chatmelier', 'Estimated by Chatmelier'),
        estimationStyle => const Phrase('Estimation indicative', 'Rough estimate'),
      };
}

/// Les règles de l'apogée partagées par le moteur, les écrans, le rattrapage et le script de la base.
class Apogee {
  Apogee._();

  /// Les quatre colonnes de la fenêtre.
  static const champs = ['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end'];

  /// Les clés rangées dans `wines.external_links` (rétrocompatibles : les versions installées les ignorent).
  static const cleSource = 'apogee_source';
  static const cleConfiance = 'apogee_confidence';
  static const cleNote = 'apogee_note';
  static const cleSources = 'apogee_sources';
  static const cleCalculeeLe = 'apogee_calculee_le';

  /// Vérifiée par une vraie recherche en ligne depuis moins d'un an (retour du 06/12) : pas de nouvelle
  /// vérification (coût, et une réponse qui changerait d'une demande à l'autre).
  static bool verifieeRecemment(Map<String, dynamic> liens, {DateTime? maintenant}) {
    if (liens[cleSource] != 'sources_web') return false;
    final le = DateTime.tryParse('${liens[cleCalculeeLe] ?? ''}');
    if (le == null) return false;
    return (maintenant ?? DateTime.now()).difference(le).inDays < 365;
  }
  static const cleGardeNm = 'garde_nm_ans';

  /// La personne a-t-elle écrit l'apogée elle-même ?
  static bool saisieParLaPersonne(Iterable<String> userOverrides) => userOverrides.any(champs.contains);

  /// La plus vieille année qu'une fenêtre puisse porter : en deçà, ce n'est pas une année (« 4–8 »).
  static const premiereAnnee = 1900;

  /// La plus longue vie qu'un vin de cette couleur puisse avoir (04/12) : au-delà, la fenêtre est absurde,
  /// pas discutable. Large exprès — c'est un garde-fou physique, pas une moyenne d'appellation.
  static int maxPhysique(String couleur, {String? appellation, String? classification, String? elevageType}) {
    final texte = sansAccents('${appellation ?? ''} ${classification ?? ''}');
    final boise = elevageType == 'barrique' || elevageType == 'foudre';
    return switch (couleur) {
      'rose' => boise ? 25 : 10,
      'white' => _vinDePays(texte) ? 15 : 60,
      'sparkling' => 35,
      'orange' => 30,
      'sweet' || 'fortified' => 100,
      _ => 75,
    };
  }

  static bool _vinDePays(String texte) =>
      RegExp(r'\b(igp|igt|vdp|vin de pays|vin de france|vdf|vino de la tierra|landwein|vin de table|table wine|vino da tavola)\b')
          .hasMatch(texte);

  /// La fenêtre écrite tient-elle physiquement ? Années réelles, rien avant la vendange, une fin après le
  /// début, au moins un an de vie, et pas plus que [maxPhysique].
  static bool plausible({
    required int vintage,
    required int? debut,
    required int? fin,
    int? picDebut,
    int? picFin,
    required String couleur,
    String? appellation,
    String? classification,
    String? elevageType,
  }) {
    if (debut == null || fin == null) return false;
    for (final a in [debut, fin, picDebut, picFin]) {
      if (a != null && a < premiereAnnee) return false;
    }
    if (debut < vintage || fin < debut || fin - vintage < 1) return false;
    if (picDebut != null && picDebut < vintage) return false;
    if (picFin != null && picFin < vintage) return false;
    return fin - vintage <=
        maxPhysique(couleur, appellation: appellation, classification: classification, elevageType: elevageType);
  }

  /// Un vin muté oxydatif — tawny, madère, xérès, marsala, rancio — se boit quand on l'ouvre : il n'a pas
  /// d'apogée à attendre. Un porto vintage ou un banyuls rimage, si.
  static bool muteOxydatif(String texte) => _oxydatif.hasMatch(sansAccents(texte));

  static final _oxydatif = RegExp(
    r"\b(tawny|colheita|madere|madeira|sercial|verdelho|bual|boal|malmsey|malvasia de madeira|sherry|xeres|jerez|fino|"
    r"manzanilla|amontillado|oloroso|palo cortado|pedro ximenez|marsala|rancio|hors d'age|ambre|tuile|vermouth|vermut|"
    r"pineau des charentes|floc de gascogne|macvin|ratafia)\b"
    // Une durée d'âge, avec ou sans tiret : « 10 ans », « 20-year-old » (05/12).
    r"|\b\d{2}[\s-]*(ans|years?|anos|años|anni)([\s-]*old)?\b",
  );

  /// La garde d'un vin sans millésime, en années après son entrée en cave (04/12) : quatre pour un
  /// champagne brut, deux pour un prosecco, trois pour le reste (crémant, blanc, rosé, rouge).
  static int gardeSansMillesime({String? type, String? nom, String? appellation, String? region}) {
    final t = sansAccents('${nom ?? ''} ${appellation ?? ''} ${region ?? ''}');
    if (t.contains('champagne')) return 4;
    if (RegExp(r'\b(prosecco|asti|lambrusco|moscato)\b').hasMatch(t)) return 2;
    return 3;
  }

  /// Une garde lue en base, ramenée de 1 à 10 ans ; nulle si elle n'en est pas une.
  static int? gardeLue(Object? brut) {
    final n = brut is num ? brut.toInt() : int.tryParse('${brut ?? ''}');
    return n == null || n < 1 ? null : (n > 10 ? 10 : n);
  }

  /// Faut-il vérifier cette apogée en ligne, sans qu'on le demande (04/12) ? Seulement pour un vin
  /// millésimé (ni spiritueux ni muté oxydatif), ni rosé ni vin de pays, et qui en vaut la peine : cinq
  /// ans d'âge ou plus, un prix connu d'au moins 25 €, ou un grand terroir, un classement, un domaine de
  /// garde. Le même critère vit dans le bloc serveur `bloc_apogee.ts`.
  static bool estUnVinAEnjeu({
    required int? vintage,
    String? type,
    String? nom,
    String? producteur,
    String? cuvee,
    String? appellation,
    String? classification,
    String? region,
    String? pays,
    double? prix,
    int? annee,
    bool spiritueux = false,
  }) {
    if (vintage == null || spiritueux) return false;
    final couleur = AgingReference.couleurDe(type);
    final typeNorme = sansAccents(type ?? '').trim();
    if (const {'vermouth', 'vermut', 'liqueur', 'spirit', 'spiritueux'}.contains(typeNorme)) return false;
    final texte = sansAccents('${nom ?? ''} ${producteur ?? ''} ${cuvee ?? ''} ${appellation ?? ''} '
        '${classification ?? ''} ${region ?? ''} ${type ?? ''}');
    if ((couleur == 'fortified' || couleur == 'sweet') && muteOxydatif(texte)) return false;
    // Les icônes et le prix d'abord (05/12) : Sassicaia, Masseto, Tignanello (IGT), la Grange des Pères ou
    // Trévallon (IGP), un Bandol rosé à 25 € en valent la peine. Même ordre que bloc_apogee.ts.
    if (_icones.hasMatch(texte)) return true;
    final ref = WineWorld.reference(nom: nom, producteur: producteur, pays: pays, region: region, appellation: appellation, cuvee: cuvee);
    final longevite = ref?.longevitePour(couleur);
    if (longevite != null && longevite.fin >= 25) return true;
    if (prix != null && prix >= 25) return true;
    if (couleur == 'rose' || _vinDePays(texte)) return false;
    final an = annee ?? DateTime.now().year;
    if (an - vintage >= 5) return true;
    if (_grandTerroir(texte, couleur)) return true;
    if (couleur == 'red' && RegExp(r'\bbandol\b').hasMatch(texte)) return true;
    return RegExp(r'\bribera del duero\b').hasMatch(texte) && RegExp(r'\breserva\b').hasMatch(texte);
  }

  /// Les domaines de garde que le nom seul désigne (la même liste que bloc_apogee.ts).
  static final _icones = RegExp(r'\b(musar|petrus|latour|lafite|mouton rothschild|haut brion|haut-brion|cheval blanc|ausone|yquem|'
      r'romanee conti|romanee-conti|vega sicilia|pingus|sassicaia|masseto|monfortino|penfolds grange|hill of grace|'
      r'opus one|screaming eagle|krug|dom perignon|tondonia|rayas|chave|egon muller|scharzhofberger)\b');

  /// Un grand terroir, un classement, une mention de garde — sans les faux amis : Crozes-Hermitage, l'AOC
  /// Saint-Émilion grand cru (sans classement), les crus classés de Provence en blanc et rosé (05/12).
  static bool _grandTerroir(String t, String couleur) {
    if (RegExp(r'\b(1er cru|premier cru|premier grand cru|grand cru classe|barolo|barbaresco|brunello|cote rotie|cote-rotie|'
            r'cornas|chateauneuf du pape|chateauneuf-du-pape|sauternes|barsac|tokaj|tokaji|trockenbeerenauslese|beerenauslese|'
            r'vintage port|porto vintage|gran reserva|champagne)\b')
        .hasMatch(t)) {
      return true;
    }
    if (RegExp(r'\bhermitage\b').hasMatch(t.replaceAll(RegExp(r'crozes[\s-]+hermitage'), ' '))) return true;
    if (RegExp(r'\bgrand cru\b').hasMatch(t.replaceAll(RegExp(r'saint[\s-]+emilion[\s-]+grand[\s-]+cru(?![\s-]+classe)'), ' '))) {
      return true;
    }
    final provence = t.contains('provence') && (couleur == 'white' || couleur == 'rose');
    return !provence && RegExp(r'\bcru classe\b').hasMatch(t);
  }


  /// Les contenants d'élevage reconnus.
  static const contenants = {'inox', 'beton', 'barrique', 'foudre', 'amphore', 'oeuf', 'bouteille'};

  /// Un contenant d'élevage lu dans une réponse, s'il en est un.
  static String? elevageLu(Object? brut) {
    final t = sansAccents('${brut ?? ''}').trim();
    return contenants.contains(t) ? t : null;
  }

  /// La fenêtre d'une réponse du serveur, prête à écrire (04/12) : les quatre années rangées
  /// (millésime ≤ début ≤ pic ≤ fin du pic ≤ fin) si elle tient physiquement, nulle sinon — et toujours
  /// nulle pour un vin sans millésime.
  static Map<String, int>? fenetreValidee(
    Map<String, dynamic> r, {
    required int? vintage,
    required String? type,
    String? appellation,
    String? classification,
    String? elevageType,
  }) {
    if (vintage == null) return null;
    int? an(String k) => (r[k] as num?)?.toInt() ?? int.tryParse('${r[k] ?? ''}');
    final debut = an('ideal_drinking_start');
    final fin = an('ideal_drinking_end');
    final p1 = an('peak_drinking_start');
    final p2 = an('peak_drinking_end');
    if (!plausible(
      vintage: vintage,
      debut: debut,
      fin: fin,
      picDebut: p1,
      picFin: p2,
      couleur: AgingReference.couleurDe(type),
      appellation: appellation,
      classification: classification,
      elevageType: elevageType,
    )) {
      return null;
    }
    final d = debut!;
    final f = fin!;
    final span = f - d;
    final pic1 = (p1 ?? d + (span * 0.35).round()).clamp(d, f);
    final pic2 = (p2 ?? d + (span * 0.65).round()).clamp(pic1, f);
    return {'ideal_drinking_start': d, 'ideal_drinking_end': f, 'peak_drinking_start': pic1, 'peak_drinking_end': pic2};
  }

  /// La source d'une réponse du serveur : vérifiée en ligne si une recherche l'a nourrie.
  static SourceApogee sourceDe(Map<String, dynamic> r) =>
      r['is_verified_online'] == true || r['apogee_source'] == 'sources_web' ? SourceApogee.sourcesWeb : SourceApogee.iaSommelier;

  /// Ce que `wines.external_links` garde de l'apogée (04/12) : la source, la confiance, la phrase, les
  /// sources citées, la date du calcul et, pour un vin sans millésime, sa garde.
  static Map<String, dynamic> metadonnees(
    Map<String, dynamic> r, {
    required SourceApogee source,
    DateTime? le,
  }) {
    final confiance = r['apogee_confidence'];
    final note = r['apogee_note'];
    final sources = [
      for (final x in (r['apogee_sources'] as List?) ?? (r['sources_verified'] as List?) ?? const [])
        if (x is String && x.trim().isNotEmpty) x.trim(),
    ];
    final garde = gardeLue(r['garde_nm_ans']);
    return {
      cleSource: source.cle,
      if (confiance is String && const {'haute', 'moyenne', 'faible'}.contains(confiance)) cleConfiance: confiance,
      if (note is String && note.trim().isNotEmpty) cleNote: note.trim().length > 240 ? '${note.trim().substring(0, 239)}…' : note.trim(),
      if (source == SourceApogee.sourcesWeb && sources.isNotEmpty) cleSources: sources.take(8).toList(),
      cleCalculeeLe: (le ?? DateTime.now()).toIso8601String().substring(0, 10),
      if (garde != null) cleGardeNm: garde,
    };
  }
}
