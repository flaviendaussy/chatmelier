import '../../../shared/utils/sans_accents.dart';
import 'palais.dart';

/// Ce qu'une personne peut dire ne pas aimer, et que les moteurs savent lire.
///
/// Les profils rangent des phrases (« Tanins trop râpeux », « Too oaky », « sucré »), et chaque moteur
/// les lisait à sa façon : « tanin » ne contenait pas 'tann', si bien que l'aversion la plus courante
/// ne pesait rien dans le pourcentage d'une carte ; « framboise » contenait 'bois' ; et deux phrases
/// sur les tanins comptaient double à table (audit du 01/12). Une seule lecture, un ensemble : une
/// aversion dite trois fois reste une aversion.
enum Aversion {
  tanins,
  boise,
  acidite,
  douceur,
  alcool;

  /// Les mots de chacune, en français, anglais, espagnol et italien, sans accents ni majuscules.
  /// Par débuts de mots : « framboise », « poivron vert », « durable » n'en sont pas.
  static final Map<Aversion, RegExp> _mots = {
    tanins: RegExp(r'\btanin|\btann|\brapeu|\brasposo|\baspr[eio]|astringen|\bdur(s|e|es|o|os|i)?\b'),
    boise: RegExp(r'(?<!sous[- ])\bbois(e|ee|es|ees)?\b|\bchene|\bvanill|\boak|\bmadera|\blegno|\broble|\brovere|\bbarrique'),
    acidite: RegExp(r'\bacid|\bvif|\bvive|(?<!poivrons? )\bverts?\b|\bsharp|\bcrisp|\btranchant|\bagri'),
    douceur: RegExp(r'\bsucr|\bdoux\b|\bdouce|\bsweet|\bliquoreu|\bmoelleu|\bdulce|\bdolc|\bazucar|\bzuccher'),
    alcool: RegExp(r'\balcoo|\balcoh|\balcol|\blourd|\bboozy|\bheavy|\bchaleureu|\bpuissant|\bpesad|\bpesant'),
  };

  /// Regretter qu'un vin en manque n'est pas en avoir horreur : « manque de fruit », « pas assez vif ».
  static final _manque = RegExp(r'^\s*(manque|pas assez|trop peu|lack|not enough|too little|falta|manca|poco )');

  /// Celles qu'une phrase dit. Une seule phrase peut en dire deux (« Vins lourds et trop boisés »).
  static Set<Aversion> dans(String phrase) {
    final p = sansAccents(phrase).trim();
    if (p.isEmpty || _manque.hasMatch(p)) return const {};
    return {for (final a in values) if (_mots[a]!.hasMatch(p)) a};
  }

  /// Celles d'un profil, chacune une fois.
  static Set<Aversion> lire(Iterable<String> phrases) => {for (final p in phrases) ...dans(p)};

  /// Les vins légers, ou dilués : la seule qui pousse un axe vers le haut.
  static bool fuitLaLegerete(Iterable<String> phrases) =>
      phrases.any((p) => RegExp(r'\bleger|\bdilu|\bthin\b|\bwatery|\bligero|\bleggero').hasMatch(sansAccents(p)));

  /// L'axe du palais dont elle parle.
  String get axe => switch (this) {
        tanins => AxesDuPalais.tanins,
        boise => AxesDuPalais.boise,
        acidite => AxesDuPalais.fraicheur,
        douceur => AxesDuPalais.douceur,
        alcool => AxesDuPalais.corps,
      };

  static Aversion? deLAxe(String axe) => values.where((a) => a.axe == axe).firstOrNull;
}
