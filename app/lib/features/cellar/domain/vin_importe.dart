import 'package:uuid/uuid.dart';

/// Ce qu'une ligne importée laisse en doute : l'écran le montre avant d'importer, au lieu de deviner en silence.
enum DouteDImport { couleur, quantite, millesime, lecture }

/// Un vin lu dans un fichier, avant son entrée en cave.
class ImportedWineCandidate {
  String name;
  String? producer;
  int? vintage;
  String type;
  String? region;
  String? subRegion;
  String? country;
  String? appellation;
  String? classification;
  String? cuvee;
  int quantity;
  String bottleSize;
  double? purchasePrice;
  String currency;
  String? purchaseDate;
  String? purchaseLocation;
  String? rack;
  String? shelf;
  String? position;
  String? notes;
  double? alcoholPct;
  List<String> cepages;

  /// La garde écrite dans le fichier : « à boire de 2027 à 2035 ». C'est celle de la personne.
  int? drinkStart;
  int? drinkEnd;

  /// Choisis avant l'envoi, et gardés : un lot renvoyé après une coupure retombe sur les mêmes lignes de la base, au
  /// lieu d'en créer d'autres.
  late final String idDuVin = const Uuid().v4();
  late final String idDeLaBouteille = const Uuid().v4();

  /// Où il se trouve dans le fichier : la feuille, et le numéro de la ligne.
  final String? feuille;
  final int? ligne;

  final Set<DouteDImport> doutes;

  /// Les couleurs entre lesquelles hésiter, la plus probable d'abord : l'écran les propose d'un appui.
  final List<String> couleursPossibles;

  /// Une ligne à zéro : la bouteille est bue. Elle reste dans la liste, décochée.
  final bool epuise;

  /// Une ligne barrée : sans doute bue aussi. Décochée, l'écran dit pourquoi.
  final bool barre;

  /// Le même vin est déjà dans la cave : importer deux fois la même liste ne double rien.
  bool dejaEnCave;
  bool isSelected;

  ImportedWineCandidate({
    required this.name,
    this.producer,
    this.vintage,
    this.type = 'red',
    this.region,
    this.subRegion,
    this.country,
    this.appellation,
    this.classification,
    this.cuvee,
    this.quantity = 1,
    this.bottleSize = '75cl',
    this.purchasePrice,
    this.currency = 'EUR',
    this.purchaseDate,
    this.purchaseLocation,
    this.rack,
    this.shelf,
    this.position,
    this.notes,
    this.alcoholPct,
    this.cepages = const [],
    this.drinkStart,
    this.drinkEnd,
    this.feuille,
    this.ligne,
    Set<DouteDImport>? doutes,
    this.couleursPossibles = const [],
    this.epuise = false,
    this.barre = false,
    this.dejaEnCave = false,
    bool? isSelected,
  })  : doutes = doutes ?? {},
        isSelected = isSelected ?? (!epuise && !barre && !dejaEnCave);

  /// Ce que le sommelier du serveur a rendu. Il écrit parfois un nombre là où l'on attend un texte (« casier : 3 ») :
  /// l'import entier s'arrêtait dessus (24/12).
  factory ImportedWineCandidate.fromJson(Map<String, dynamic> json) {
    final quantite = _nombre(json['quantity'])?.toInt();
    return ImportedWineCandidate(
      name: _texte(json['name']) ?? '',
      producer: _texte(json['producer']),
      vintage: _nombre(json['vintage'])?.toInt(),
      type: _texte(json['type'])?.toLowerCase() ?? 'red',
      region: _texte(json['region']),
      country: _texte(json['country']),
      appellation: _texte(json['appellation']),
      quantity: (quantite ?? 1).clamp(1, 1000),
      bottleSize: _texte(json['bottle_size']) ?? '75cl',
      purchasePrice: _nombre(json['purchase_price'])?.toDouble(),
      currency: _texte(json['currency']) ?? 'EUR',
      rack: _texte(json['rack']),
      shelf: _texte(json['shelf']),
      isSelected: true,
    );
  }

  static String? _texte(Object? v) {
    if (v is! String && v is! num) return null;
    final s = v is double && v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v'.trim();
    return s.isEmpty || const {'null', 'n/a', 'none', '-'}.contains(s.toLowerCase()) ? null : s;
  }

  static num? _nombre(Object? v) =>
      v is num ? v : num.tryParse('${v ?? ''}'.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.\-]'), ''));

  Map<String, dynamic> toJson() => {
        'name': name,
        'producer': producer,
        'vintage': vintage,
        'type': type,
        'region': region,
        'country': country,
        'appellation': appellation,
        'quantity': quantity,
        'bottle_size': bottleSize,
        'purchase_price': purchasePrice,
        'currency': currency,
        'rack': rack,
        'shelf': shelf,
      };
}
