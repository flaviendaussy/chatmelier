import 'dart:math' as math;

import 'wine.dart';
import 'wine_service_advisor.dart';
import 'wine_image_service.dart';
import 'bottle_size.dart';
import 'cellar_furniture.dart';
import '../../../shared/utils/langue.dart';

enum BottleStatus { inCellar, consumed, gifted, sold }

class Bottle {
  final String id;
  final String cellarId;
  final String wineId;
  final String addedBy;
  final String ownerId;
  final int quantity;
  final double? purchasePrice;
  final String currency;
  final DateTime? purchaseDate;
  final String? purchaseLocation;
  final String? sourceType; // 'estate', 'merchant', 'gift', 'supermarket', 'auction', 'other'
  final String? sourceDetails; // Merchant name/ID or gifted by person name
  final String? notes;
  final String? rack;
  final String? shelf;
  final String? position;
  final String status;
  final DateTime? consumedAt;

  /// À qui la bouteille a été offerte, quand, et combien d'exemplaires.
  ///
  /// Distincts de `consumedAt` : une bouteille offerte n'a pas été bue, et l'écrire comme
  /// si elle l'avait été ferait entrer un vin jamais goûté dans l'histoire du palais.
  final String? giftedTo;
  final DateTime? giftedAt;
  final int? giftedQuantity;
  final DateTime createdAt;
  final Wine? wine;
  final String? ownerName;
  final String? photoUrl;
  final int fillLevel; // 0 to 100 %, default 100
  final String bottleSize; // '75cl', '1.5L', '37.5cl', etc.
  final String? furnitureId; // Meuble ID
  final String? furnitureSlot; // Coordonnée e.g. 'A7'

  /// Date d'ouverture d'une bouteille entamée encore en cave (Cycle 3).
  final DateTime? openedAt;

  /// Mode de conservation d'une bouteille entamée : `'cork'`, `'vacuvin'` ou `'coravin'`.
  final String? preservationMode;

  const Bottle({
    required this.id,
    required this.cellarId,
    required this.wineId,
    required this.addedBy,
    required this.ownerId,
    this.quantity = 1,
    this.purchasePrice,
    this.currency = 'EUR',
    this.purchaseDate,
    this.purchaseLocation,
    this.sourceType,
    this.sourceDetails,
    this.notes,
    this.rack,
    this.shelf,
    this.position,
    this.status = 'in_cellar',
    this.consumedAt,
    this.giftedTo,
    this.giftedAt,
    this.giftedQuantity,
    required this.createdAt,
    this.wine,
    this.ownerName,
    this.photoUrl,
    this.fillLevel = 100,
    this.bottleSize = '75cl',
    this.furnitureId,
    this.furnitureSlot,
    this.openedAt,
    this.preservationMode,
  });

  factory Bottle.fromJson(Map<String, dynamic> json) {
    final photos = json['bottle_photos'];
    String? resolvedPhoto;
    if (photos is List && photos.isNotEmpty) {
      final first = photos.first;
      if (first is Map) {
        resolvedPhoto = (first['storage_path'] ?? first['photo_url']) as String?;
      }
    } else if (photos is Map) {
      resolvedPhoto = (photos['storage_path'] ?? photos['photo_url']) as String?;
    }
    resolvedPhoto ??= json['photo_url'] as String?;
    final wineObj = json['wines'] != null
        ? Wine.fromJson(json['wines'] as Map<String, dynamic>)
        : (json['wine'] != null ? Wine.fromJson(json['wine'] as Map<String, dynamic>) : null);

    if (resolvedPhoto == null || !WineImageService.isValidImagePath(resolvedPhoto)) {
      if (wineObj != null && WineImageService.isValidImagePath(wineObj.imageUrl)) {
        resolvedPhoto = wineObj.imageUrl;
      } else if (wineObj != null) {
        resolvedPhoto = WineImageService.resolveWineImageUrl(wineObj);
      }
    }

    final rawLocation = (json['purchase_location'] ?? json['purchaseLocation']) as String?;
    String? rawSourceType = json['source_type'] as String?;
    String? rawSourceDetails = json['source_details'] as String? ?? rawLocation;

    // Intelligent auto-detection of source type if not explicitly stored
    if (rawSourceType == null && rawLocation != null && rawLocation.isNotEmpty) {
      final locLower = rawLocation.toLowerCase();
      if (locLower.contains('domaine') || locLower.contains('château') || locLower.contains('propriété') || locLower.contains('vigneron')) {
        rawSourceType = 'estate';
      } else if (locLower.contains('caviste') || locLower.contains('cave') || locLower.contains('legrand') || locLower.contains('lavinia') || locLower.contains('nicolas')) {
        rawSourceType = 'merchant';
      } else if (locLower.contains('offert') || locLower.contains('cadeau')) {
        rawSourceType = 'gift';
      } else if (locLower.contains('leclerc') || locLower.contains('carrefour') || locLower.contains('monoprix') || locLower.contains('supermarché')) {
        rawSourceType = 'supermarket';
      } else if (locLower.contains('enchère') || locLower.contains('auction') || locLower.contains('idealwine')) {
        rawSourceType = 'auction';
      }
    }

    return Bottle(
      id: json['id'] as String? ?? '',
      cellarId: (json['cellar_id'] ?? json['cellarId']) as String? ?? '',
      wineId: (json['wine_id'] ?? json['wineId']) as String? ?? '',
      addedBy: (json['added_by'] ?? json['addedBy']) as String? ?? '',
      ownerId: (json['owner_id'] ?? json['ownerId']) as String? ?? '',
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      purchasePrice: ((json['purchase_price'] ?? json['purchasePrice']) as num?)?.toDouble(),
      currency: (json['currency'] as String?) ?? 'EUR',
      purchaseDate: (json['purchase_date'] ?? json['purchaseDate']) != null
          ? DateTime.tryParse((json['purchase_date'] ?? json['purchaseDate']).toString())
          : null,
      purchaseLocation: rawLocation,
      sourceType: rawSourceType,
      sourceDetails: rawSourceDetails,
      notes: json['notes'] as String?,
      rack: json['rack'] as String?,
      shelf: json['shelf'] as String?,
      position: json['position'] as String?,
      status: json['status'] as String? ?? 'in_cellar',
      consumedAt: (json['consumed_at'] ?? json['consumedAt']) != null
          ? DateTime.tryParse((json['consumed_at'] ?? json['consumedAt']).toString())
          : null,
      giftedTo: (json['gifted_to'] ?? json['giftedTo']) as String?,
      giftedAt: (json['gifted_at'] ?? json['giftedAt']) != null
          ? DateTime.tryParse((json['gifted_at'] ?? json['giftedAt']).toString())
          : null,
      giftedQuantity: ((json['gifted_quantity'] ?? json['giftedQuantity']) as num?)?.toInt(),
      createdAt: (json['created_at'] ?? json['createdAt']) != null
          ? (DateTime.tryParse((json['created_at'] ?? json['createdAt']).toString()) ?? DateTime.now())
          : DateTime.now(),
      wine: wineObj,
      ownerName: (json['profiles'] as Map<String, dynamic>?)?['display_name'] as String?,
      photoUrl: resolvedPhoto,
      fillLevel: (json['fill_level'] ?? json['fillLevel'] as num?)?.toInt() ?? 100,
      bottleSize: (json['bottle_size'] ?? json['bottleSize'])?.toString() ?? '75cl',
      furnitureId: (json['furniture_id'] ?? json['furnitureId'])?.toString(),
      furnitureSlot: (json['furniture_slot'] ?? json['furnitureSlot'])?.toString(),
      openedAt: (json['opened_at'] ?? json['openedAt']) != null
          ? DateTime.tryParse((json['opened_at'] ?? json['openedAt']).toString())
          : null,
      preservationMode: (json['preservation_mode'] ?? json['preservationMode'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'cellar_id': cellarId,
        'wine_id': wineId,
        'added_by': addedBy,
        'owner_id': ownerId,
        'quantity': quantity,
        if (purchasePrice != null) 'purchase_price': purchasePrice,
        'currency': currency,
        if (purchaseDate != null) 'purchase_date': purchaseDate!.toIso8601String(),
        if (purchaseLocation != null) 'purchase_location': purchaseLocation,
        if (sourceType != null) 'source_type': sourceType,
        if (sourceDetails != null) 'source_details': sourceDetails,
        if (notes != null) 'notes': notes,
        if (rack != null) 'rack': rack,
        if (shelf != null) 'shelf': shelf,
        if (position != null) 'position': position,
        'status': status,
        if (consumedAt != null) 'consumed_at': consumedAt!.toIso8601String(),
        if (giftedTo != null) 'gifted_to': giftedTo,
        if (giftedAt != null) 'gifted_at': giftedAt!.toIso8601String(),
        if (giftedQuantity != null) 'gifted_quantity': giftedQuantity,
        'created_at': createdAt.toIso8601String(),
        if (wine != null) 'wines': wine!.toJson(),
        if (ownerName != null) 'profiles': {'display_name': ownerName},
        if (photoUrl != null) 'photo_url': photoUrl,
        'fill_level': fillLevel,
        'bottle_size': bottleSize,
        if (furnitureId != null) 'furniture_id': furnitureId,
        if (furnitureSlot != null) 'furniture_slot': furnitureSlot,
        if (openedAt != null) 'opened_at': openedAt!.toIso8601String(),
        if (preservationMode != null) 'preservation_mode': preservationMode,
      };

  bool get isInCellar => status == 'in_cellar';
  bool get isConsumed => status == 'consumed';
  bool get isGifted => status == 'gifted';

  /// Vrai lorsqu'une bouteille en cave a été entamée (à finir avant oxydation).
  bool get estEntamee => isInCellar && quantity > 0 && openedAt != null;
  double get fillFraction => (fillLevel.clamp(0, 100)) / 100.0;
  bool get isSpiritBottle => wine?.isSpirit ?? false;
  bool get tracksFillLevel => (wine?.tracksFillLevel ?? false) || isSpiritBottle;

  /// Emplacements occupés dans le meuble (`['A8']`, `['A8', 'B8']`, `['Étagère 2']`, ou vide).
  List<String> get furnitureSlots => CellarFurniture.parseSlots(furnitureSlot);

  /// Whether this bottle has any physical location defined in the cellar
  /// (either in a modeled furniture, a slot, or via traditional rack/shelf/position fields).
  bool get hasLocation =>
      (furnitureId != null && furnitureId!.trim().isNotEmpty) ||
      (furnitureSlot != null && furnitureSlot!.trim().isNotEmpty) ||
      (rack != null && rack!.trim().isNotEmpty) ||
      (shelf != null && shelf!.trim().isNotEmpty) ||
      (position != null && position!.trim().isNotEmpty);

  /// « Casier 3 », « Casier B12 » ; un nom reste tel quel (« Frigo du garage »).
  static String nomDuCasier(String rack, [bool isFr = true]) => _unMot.hasMatch(rack) ? rack.trim() : trSi(isFr, 'Casier {v1}', 'Rack {v1}', {'v1': rack.trim()});

  static String nomDeLaTablette(String shelf, [bool isFr = true]) =>
      _unMot.hasMatch(shelf) ? shelf.trim() : trSi(isFr, 'Tablette {v1}', 'Shelf {v1}', {'v1': shelf.trim()});

  static final _unMot = RegExp(r'\p{L}{3}', unicode: true);

  /// « Casier 3 • Tablette 2 • Pos 4 », vide quand rien n'est écrit.
  static String placeEcrite({String? rack, String? shelf, String? position, bool isFr = true}) => [
        if (rack != null && rack.trim().isNotEmpty) nomDuCasier(rack, isFr),
        if (shelf != null && shelf.trim().isNotEmpty) nomDeLaTablette(shelf, isFr),
        if (position != null && position.trim().isNotEmpty) 'Pos ${position.trim()}',
      ].join(' • ');

  /// Returns a clean, concise location summary description.
  String getLocationSummary([bool isFr = true]) {
    if (furnitureSlot != null && furnitureSlot!.trim().isNotEmpty) {
      return furnitureSlot!.trim();
    }
    final place = placeEcrite(rack: rack, shelf: shelf, position: position, isFr: isFr);
    if (place.isNotEmpty) return place;
    if (furnitureId != null && furnitureId!.trim().isNotEmpty) {
      return trSi(isFr, 'Dans le meuble (Rangement libre)', 'In furniture (free placement)');
    }
    return trSi(isFr, 'Emplacement non défini', 'Location not set');
  }

  String get locationSummary => getLocationSummary(true);

  /// Returns user-facing sommelier display text for bottle origin
  String getProvenanceDisplay([bool isFr = true]) {
    final details = sourceDetails?.trim();
    final avecDetails = details != null && details.isNotEmpty;
    switch (sourceType) {
      case 'estate':
        return avecDetails
            ? trSi(isFr, '🏰 Acheté au domaine ({details})', '🏰 Bought at estate ({details})', {'details': details})
            : trSi(isFr, '🏰 Acheté au domaine', '🏰 Bought at estate');
      case 'merchant':
        return avecDetails
            ? trSi(isFr, '🏪 Caviste : {details}', '🏪 Wine merchant: {details}', {'details': details})
            : trSi(isFr, '🏪 Chez un caviste', '🏪 Wine merchant');
      case 'gift':
        return avecDetails
            ? trSi(isFr, '🎁 Offert par {details}', '🎁 Gift from {details}', {'details': details})
            : trSi(isFr, '🎁 Bouteille offerte', '🎁 Gift bottle');
      case 'supermarket':
        return avecDetails
            ? trSi(isFr, '🛒 Grande surface ({details})', '🛒 Supermarket ({details})', {'details': details})
            : trSi(isFr, '🛒 Grande surface', '🛒 Supermarket');
      case 'auction':
        return avecDetails
            ? trSi(isFr, '🔨 Enchères ({details})', '🔨 Auction ({details})', {'details': details})
            : trSi(isFr, '🔨 Vente aux enchères', '🔨 Wine auction');
      case 'other':
        return avecDetails ? '📦 $details' : trSi(isFr, '📦 Autre provenance', '📦 Other origin');
      default:
        if (purchaseLocation != null && purchaseLocation!.isNotEmpty) {
          return '📍 $purchaseLocation';
        }
        return trSi(isFr, '📦 Stock cave', '📦 Cellar stock');
    }
  }

  String get provenanceDisplay => getProvenanceDisplay(true);

  /// La fenêtre de garde de CETTE bouteille (04/12, étendue stockage Cycle 3) : celle du vin,
  /// ajustée à son format et, le cas échéant, aux conditions de stockage de la cave.
  WineDrinkingWindowData? get fenetreEffective => fenetreEn(DateTime.now().year);

  WineDrinkingWindowData? fenetreEffectivePour(String? storageCondition) =>
      fenetreEn(DateTime.now().year, storageCondition: storageCondition);

  WineDrinkingWindowData? fenetreEn(int annee, {String? storageCondition}) {
    final w = wine;
    if (w == null || w.sansFenetreDeGarde) return null;
    if (w.vintage == null) {
      // Des années écrites par la personne sur un vin sans millésime : les siennes, telles quelles (05/12).
      if (w.apogeeSaisie && w.drinkStart != null && w.drinkEnd != null && w.drinkEnd! >= w.drinkStart!) {
        return WineOenologyAdvisor.fenetreSansMillesime(
          depuis: w.drinkStart!,
          garde: math.max(1, w.drinkEnd! - w.drinkStart!),
          annee: annee,
          source: SourceApogee.utilisateur,
        );
      }
      return WineOenologyAdvisor.fenetreSansMillesime(
        depuis: (purchaseDate ?? createdAt).year,
        garde: w.gardeNmAns ??
            Apogee.gardeSansMillesime(type: w.type, nom: w.name, appellation: w.appellation, region: w.region),
        annee: annee,
        source: w.gardeNmAns != null ? (SourceApogee.depuis(w.apogeeSource) ?? SourceApogee.iaSommelier) : SourceApogee.estimationStyle,
        note: w.apogeeNote,
      );
    }
    final f = annee == DateTime.now().year ? w.fenetreEffective : w.fenetreEn(annee);
    return f.fenetrePourFormat(bottleSize).fenetrePourStockage(storageCondition);
  }

  /// Où en est cette bouteille : le seul statut de maturité que la cave, les statistiques, les tris et le
  /// rendez-vous d'apogée doivent lire (04/12).
  DrinkWindowStatus get windowStatus => statutEn(DateTime.now().year);

  DrinkWindowStatus statutEn(int annee, {String? storageCondition}) {
    final w = wine;
    if (w == null) return DrinkWindowStatus.inPeak;
    if (w.sansFenetreDeGarde) return DrinkWindowStatus.notApplicable;
    return fenetreEn(annee, storageCondition: storageCondition)!.statutEn(annee);
  }

  BottleSize get sizeObject => BottleSize.fromCode(bottleSize);
  bool get isStandardSize => sizeObject.isStandard75cl;
  String get sizeBadgeLabel => sizeObject.shortName;

  Bottle copyWith({
    String? id,
    String? cellarId,
    String? wineId,
    String? addedBy,
    String? ownerId,
    int? quantity,
    double? purchasePrice,
    String? currency,
    DateTime? purchaseDate,
    String? purchaseLocation,
    String? sourceType,
    String? sourceDetails,
    String? notes,
    String? rack,
    String? shelf,
    String? position,
    String? status,
    DateTime? consumedAt,
    String? giftedTo,
    DateTime? giftedAt,
    int? giftedQuantity,
    DateTime? createdAt,
    Wine? wine,
    String? ownerName,
    String? photoUrl,
    int? fillLevel,
    String? bottleSize,
    String? furnitureId,
    bool effacerMeuble = false,
    String? furnitureSlot,
    bool effacerEmplacement = false,
    DateTime? openedAt,
    bool effacerOuverture = false,
    String? preservationMode,
  }) {
    return Bottle(
      id: id ?? this.id,
      cellarId: cellarId ?? this.cellarId,
      wineId: wineId ?? this.wineId,
      addedBy: addedBy ?? this.addedBy,
      ownerId: ownerId ?? this.ownerId,
      quantity: quantity ?? this.quantity,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      currency: currency ?? this.currency,
      purchaseDate: purchaseDate ?? this.purchaseDate,
      purchaseLocation: purchaseLocation ?? this.purchaseLocation,
      sourceType: sourceType ?? this.sourceType,
      sourceDetails: sourceDetails ?? this.sourceDetails,
      notes: notes ?? this.notes,
      rack: rack ?? this.rack,
      shelf: shelf ?? this.shelf,
      position: position ?? this.position,
      status: status ?? this.status,
      consumedAt: consumedAt ?? this.consumedAt,
      giftedTo: giftedTo ?? this.giftedTo,
      giftedAt: giftedAt ?? this.giftedAt,
      giftedQuantity: giftedQuantity ?? this.giftedQuantity,
      createdAt: createdAt ?? this.createdAt,
      wine: wine ?? this.wine,
      ownerName: ownerName ?? this.ownerName,
      photoUrl: photoUrl ?? this.photoUrl,
      fillLevel: fillLevel ?? this.fillLevel,
      bottleSize: bottleSize ?? this.bottleSize,
      furnitureId: effacerMeuble ? null : (furnitureId ?? this.furnitureId),
      furnitureSlot: effacerEmplacement ? null : (furnitureSlot ?? this.furnitureSlot),
      openedAt: effacerOuverture ? null : (openedAt ?? this.openedAt),
      preservationMode: effacerOuverture ? null : (preservationMode ?? this.preservationMode),
    );
  }
}
