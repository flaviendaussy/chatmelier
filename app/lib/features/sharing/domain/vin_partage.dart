import 'dart:convert';

import 'package:archive/archive.dart';

import '../../../shared/utils/langue.dart';
import '../../cellar/domain/wine.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../scan/domain/scan_result.dart';

/// Modèle compact et autonome d'un vin partagé avec un ami par lien.
///
/// L'encodage en base64url UTF-8 (sans serveur ni identifiant privé) produit une URL courte
/// (`https://chatmelier.github.io/vin/?d=...`) lisible aussi bien :
/// - par l'app native Chatmelier (Universal Link / Android App Link → ajout 1-tap en liste d'envies),
/// - que par la page web légère `app/web/vin/` si l'ami n'a pas encore l'app.
class VinPartage {
  static const String baseUrlWeb = 'https://chatmelier.github.io/vin/';
  static const int tailleMaxPayload = 2400;

  final String nom;
  final String? producteur;
  final int? millesime;
  final String type;
  final String? appellation;
  final String? region;
  final String? pays;
  final List<String> cepages;
  final double? note;
  final String? message;
  final double? prixEstime;
  final String devise;
  final String? partagePar;

  const VinPartage({
    required this.nom,
    this.producteur,
    this.millesime,
    this.type = 'red',
    this.appellation,
    this.region,
    this.pays,
    this.cepages = const [],
    this.note,
    this.message,
    this.prixEstime,
    this.devise = 'EUR',
    this.partagePar,
  });

  factory VinPartage.depuisVin(
    Wine vin, {
    double? note,
    String? message,
    String? partagePar,
  }) {
    final cepages = <String>[
      for (final g in vin.grapes)
        if (g.name.trim().isNotEmpty) g.name.trim(),
    ];
    return VinPartage(
      nom: _propre(vin.name, 120) ?? tr('Vin', 'Wine'),
      producteur: _propre(vin.producer, 100),
      millesime: _validerMillesime(vin.vintage),
      type: normaliserType(vin.type),
      appellation: _propre(vin.appellation, 80),
      region: _propre(vin.region, 80),
      pays: _propre(vin.country, 60),
      cepages: cepages.take(5).toList(),
      note: _validerNote(note),
      message: _propre(message, 240),
      prixEstime: _validerPrix(vin.estimatedMarketValue),
      devise: _validerDevise(vin.estimatedValueCurrency),
      partagePar: _propre(partagePar, 40),
    );
  }

  factory VinPartage.depuisDegustation(
    TastingEntry entry, {
    Wine? vinComplet,
    double? noteOverride,
    String? messageOverride,
    String? partagePar,
  }) {
    final cepages = <String>[
      if (vinComplet != null)
        for (final g in vinComplet.grapes)
          if (g.name.trim().isNotEmpty) g.name.trim(),
    ];
    return VinPartage(
      nom: _propre(entry.wineName ?? vinComplet?.name, 120) ?? tr('Vin', 'Wine'),
      producteur: _propre(entry.producer ?? vinComplet?.producer, 100),
      millesime: _validerMillesime(entry.vintage ?? vinComplet?.vintage),
      type: normaliserType(entry.wineType ?? vinComplet?.type),
      appellation: _propre(entry.appellation ?? vinComplet?.appellation, 80),
      region: _propre(entry.region ?? vinComplet?.region, 80),
      pays: _propre(entry.country ?? vinComplet?.country, 60),
      cepages: cepages.take(5).toList(),
      note: _validerNote(noteOverride ?? entry.displayRating),
      message: _propre(messageOverride ?? entry.tastingNotes, 240),
      prixEstime: _validerPrix(vinComplet?.estimatedMarketValue),
      devise: _validerDevise(vinComplet?.estimatedValueCurrency),
      partagePar: _propre(partagePar, 40),
    );
  }

  VinPartage copyWith({
    int? millesime,
    bool effacerMillesime = false,
    double? note,
    bool effacerNote = false,
    String? message,
    bool effacerMessage = false,
    String? partagePar,
  }) =>
      VinPartage(
        nom: nom,
        producteur: producteur,
        millesime: effacerMillesime ? null : (millesime ?? this.millesime),
        type: type,
        appellation: appellation,
        region: region,
        pays: pays,
        cepages: cepages,
        note: effacerNote ? null : (note ?? this.note),
        message: effacerMessage ? null : (message ?? this.message),
        prixEstime: prixEstime,
        devise: devise,
        partagePar: partagePar ?? this.partagePar,
      );

  /// Titre court pour les partages et en-têtes : « La Clave 2023 ».
  String get titreComplet => millesime != null ? '$nom $millesime' : nom;

  /// Origine géographique lisible : « Pauillac · Bordeaux · France ».
  String get origine => [appellation, region, pays]
      .whereType<String>()
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .join(' · ');

  /// Note formatée prête à être sauvegardée dans `EnviesRepository`.
  String? get notePourEnvie {
    final parts = <String>[];
    if (partagePar != null && partagePar!.isNotEmpty) {
      parts.add(tr('Partagé par {nom}', 'Shared by {nom}', {'nom': partagePar}));
    } else {
      parts.add(tr('Partagé par un ami', 'Shared by a friend'));
    }
    if (note != null) {
      parts.add('★ ${aUneDecimale(note!)}/10');
    }
    if (message != null && message!.isNotEmpty) {
      parts.add(guillemets(message!));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Convertit le vin partagé en `ScanResult` prêt pour l'écran `/review` (« Ajouter à ma cave »).
  ScanResult enScanResult() => ScanResult(
        name: nom,
        producer: producteur,
        vintage: millesime,
        wineType: type,
        appellation: appellation,
        region: region ?? '',
        country: pays ?? '',
        grapes: [for (final g in cepages) Grape(name: g)],
        estimatedMarketValue: prixEstime,
        estimatedValueCurrency: devise,
      );

  Map<String, dynamic> toCompactJson() {
    final m = <String, dynamic>{
      'v': 1,
      'n': nom,
      't': type,
    };
    if (producteur != null) m['p'] = producteur;
    if (millesime != null) m['y'] = millesime;
    if (appellation != null) m['a'] = appellation;
    if (region != null) m['r'] = region;
    if (pays != null) m['c'] = pays;
    if (cepages.isNotEmpty) m['g'] = cepages.take(5).toList();
    if (note != null) m['s'] = double.parse(note!.toStringAsFixed(1));
    if (message != null) m['m'] = message;
    if (prixEstime != null) {
      m['pr'] = double.parse(prixEstime!.toStringAsFixed(2));
      if (devise != 'EUR') m['cur'] = devise;
    }
    if (partagePar != null) m['by'] = partagePar;
    return m;
  }

  /// Encode en base64url sans padding (lisible par Dart ET par JS natif sans dépendance).
  String encoder() {
    final jsonBytes = utf8.encode(jsonEncode(toCompactJson()));
    return base64Url.encode(jsonBytes).replaceAll('=', '');
  }

  /// Lien universel ouvrant l'app Chatmelier si installée, sinon la page web légère.
  String lienWeb() => '$baseUrlWeb?d=${encoder()}';

  /// Message prêt à envoyer par WhatsApp, SMS, e-mail…
  String textePartage() {
    final b = StringBuffer();
    final ligneVin = producteur != null ? '$titreComplet — $producteur' : titreComplet;
    b.writeln('🍷 $ligneVin');
    if (origine.isNotEmpty) b.writeln('📍 $origine');
    if (note != null) {
      b.writeln(tr('⭐ Note : {n}/10', '⭐ Rating: {n}/10', {'n': aUneDecimale(note!)}));
    }
    if (message != null && message!.isNotEmpty) {
      b.writeln('💬 ${guillemets(message!)}');
    }
    b.writeln();
    b.writeln(tr(
      'Ajoute-le à ta liste d\'envies sur Chatmelier :',
      'Save it to your wishlist on Chatmelier:',
    ));
    b.write(lienWeb());
    return b.toString();
  }

  /// Décode un paramètre `?d=` (supporte base64url UTF-8 et préfixe `z1.` compressé gzip).
  /// Retourne `null` sur toute entrée corrompue, tronquée ou trop longue.
  static VinPartage? decoder(String? brut) {
    if (brut == null) return null;
    final clean = brut.trim();
    if (clean.isEmpty || clean.length > tailleMaxPayload) return null;
    try {
      List<int> jsonBytes;
      if (clean.startsWith('z1.')) {
        final rawB64 = _repadder(clean.substring(3));
        final compressed = base64Url.decode(rawB64);
        jsonBytes = const GZipDecoder().decodeBytes(compressed);
        if (jsonBytes.length > 8192) return null;
      } else {
        final rawB64 = _repadder(clean);
        jsonBytes = base64Url.decode(rawB64);
      }
      final decoded = jsonDecode(utf8.decode(jsonBytes));
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final nom = _propre(map['n']?.toString(), 120);
      if (nom == null) return null;

      final cepagesBruts = map['g'];
      final cepages = <String>[
        if (cepagesBruts is List)
          for (final g in cepagesBruts.take(5))
            if (_propre(g?.toString(), 40) != null) _propre(g?.toString(), 40)!,
      ];

      return VinPartage(
        nom: nom,
        producteur: _propre(map['p']?.toString(), 100),
        millesime: _validerMillesime(_asInt(map['y'])),
        type: normaliserType(map['t']?.toString()),
        appellation: _propre(map['a']?.toString(), 80),
        region: _propre(map['r']?.toString(), 80),
        pays: _propre(map['c']?.toString(), 60),
        cepages: cepages,
        note: _validerNote(_asDouble(map['s'])),
        message: _propre(map['m']?.toString(), 240),
        prixEstime: _validerPrix(_asDouble(map['pr'])),
        devise: _validerDevise(map['cur']?.toString()),
        partagePar: _propre(map['by']?.toString(), 40),
      );
    } catch (_) {
      return null;
    }
  }

  static String _repadder(String b64) {
    final rem = b64.length % 4;
    if (rem == 0) return b64;
    return b64 + '=' * (4 - rem);
  }

  static String normaliserType(String? brut) {
    final t = (brut ?? '').trim().toLowerCase();
    if (t.contains('spark') || t.contains('efferv') || t.contains('champ') || t.contains('bulle')) return 'sparkling';
    if (t.contains('ros')) return 'rose';
    if (t.contains('sweet') || t.contains('dessert') || t.contains('moelleux') || t.contains('liquoreux')) return 'sweet';
    if (t.contains('fortif') || t.contains('mut') || t.contains('porto')) return 'fortified';
    if (t.contains('orange')) return 'orange';
    if (t.contains('white') || t.contains('blanc')) return 'white';
    return 'red';
  }

  static String libelleType(String type) => switch (normaliserType(type)) {
        'white' => tr('Blanc', 'White'),
        'rose' => tr('Rosé', 'Rosé'),
        'sparkling' => tr('Effervescent', 'Sparkling'),
        'sweet' => tr('Liquoreux', 'Sweet'),
        'fortified' => tr('Muté', 'Fortified'),
        'orange' => tr('Orange', 'Orange'),
        _ => tr('Rouge', 'Red'),
      };

  static String? _propre(String? valeur, int max) {
    if (valeur == null) return null;
    // Supprime les caractères de contrôle tout en gardant les sauts de ligne simples éventuels
    final cleaned = valeur.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '').trim();
    if (cleaned.isEmpty) return null;
    return cleaned.length <= max ? cleaned : cleaned.substring(0, max);
  }

  static int? _asInt(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

  static double? _asDouble(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

  static int? _validerMillesime(int? y) => (y != null && y >= 1850 && y <= 2100) ? y : null;

  static double? _validerNote(double? s) => (s != null && s >= 0 && s <= 10) ? s : null;

  static double? _validerPrix(double? p) => (p != null && p >= 0 && p <= 100000) ? p : null;

  static String _validerDevise(String? c) {
    final s = (c ?? 'EUR').trim().toUpperCase();
    return (s.length >= 3 && s.length <= 6) ? s : 'EUR';
  }
}
