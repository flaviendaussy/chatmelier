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

  /// La part d'une aversion qu'un vin réveille, de 0 à 1, selon ce qu'il en a (sur 10). Progressive
  /// (Flavien, 02/12 : « les pénalités doivent être progressives, pas fixes ») : rien jusqu'au confort,
  /// puis de plus en plus, jusqu'au plein. Avant, tout ou rien au-delà d'un seuil : un Saint-Joseph à 7
  /// de tanins passait sans malus pour qui ne les aime pas, un vin à 7,5 perdait tout d'un coup.
  /// L'alcool ne se mesure pas sur la carte : il ne retire rien ici.
  ///
  /// 03/12 : une valeur illisible (NaN, infinie) ne réveille rien ; la douceur commence à 2,2 (un vin sec
  /// en a toujours un peu) et l'acidité à 6,5 (un blanc frais n'est pas « acide »).
  double partReveillee(double v) {
    if (!v.isFinite) return 0.0;
    return switch (this) {
      tanins => _rampe(v, 4.5, 8.5),
      boise => _rampe(v, 4.0, 8.0),
      acidite => _rampe(v, 6.5, 9.0),
      douceur => _rampe(v, 2.2, 5.0),
      alcool => 0.0,
    };
  }

  /// La même, dans un vin dont on connaît la couleur : les tanins ne se reprochent qu'à un rouge (un blanc
  /// ou un rosé mal lu à « 6 de tanins » ne doit rien coûter à qui ne les aime pas).
  double partDansLeVin(double v, {required bool rouge}) => this == tanins && !rouge ? 0.0 : partReveillee(v);

  /// Part éveillée par le titre alcoométrique réel (% vol), quand la fiche le connaît.
  /// Rampe douce : 0 jusqu'à 13,8 %, plein à 15,2 % (un Châteauneuf ou Amarone à 15 % réveille l'aversion).
  static double partPourAlcool(double? alcoolPct) =>
      alcoolPct == null || !alcoolPct.isFinite ? 0.0 : _rampe(alcoolPct, 13.8, 15.2);

  /// Ce qu'on en dit à quelqu'un : franc quand le vin en a beaucoup, nuancé quand il en a un peu (part < 0,5).
  static bool nuance(double part) => part < 0.5;

  static double _rampe(double v, double confort, double plein) => ((v - confort) / (plein - confort)).clamp(0.0, 1.0);
}
