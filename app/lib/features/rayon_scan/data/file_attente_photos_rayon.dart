import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/utils/app_logger.dart';

/// Lot de photos de rayon sauvegardé localement après une coupure réseau (fond de magasin / cave).
class LotPhotosRayonEnAttente {
  final String id;
  final List<String> chemins;
  final DateTime creeLe;
  final String? platInitial;
  final double? budgetMaxInitial;
  final bool estBalayage;

  const LotPhotosRayonEnAttente({
    required this.id,
    required this.chemins,
    required this.creeLe,
    this.platInitial,
    this.budgetMaxInitial,
    this.estBalayage = false,
  });

  int get nombrePhotos => chemins.length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'chemins': chemins,
        'creeLe': creeLe.toIso8601String(),
        if (platInitial != null) 'platInitial': platInitial,
        if (budgetMaxInitial != null) 'budgetMaxInitial': budgetMaxInitial,
        if (estBalayage) 'estBalayage': true,
      };

  factory LotPhotosRayonEnAttente.fromJson(Map<String, dynamic> json) => LotPhotosRayonEnAttente(
        id: (json['id'] ?? '').toString(),
        chemins: [for (final c in (json['chemins'] as List? ?? const [])) if ('$c'.trim().isNotEmpty) '$c'],
        creeLe: DateTime.tryParse('${json['creeLe'] ?? ''}') ?? DateTime.now(),
        platInitial: json['platInitial']?.toString(),
        budgetMaxInitial: (json['budgetMaxInitial'] as num?)?.toDouble(),
        estBalayage: json['estBalayage'] == true,
      );
}

/// File d'attente hors-ligne locale (max 3 lots) pour ne jamais perdre une photo de rayon
/// quand la 4G coupe pendant l'analyse.
class FileAttentePhotosRayonNotifier extends StateNotifier<List<LotPhotosRayonEnAttente>> {
  static const String clePrefs = 'chatmelier_rayon_photos_en_attente_v1';
  static const int maxLots = 3;

  FileAttentePhotosRayonNotifier() : super(const []) {
    charger();
  }

  Future<void> charger() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(clePrefs);
      if (brut == null || brut.isEmpty) {
        state = const [];
        unawaited(_balayer(const []));
        return;
      }
      final liste = jsonDecode(brut);
      if (liste is! List) return;
      final lots = <LotPhotosRayonEnAttente>[];
      for (final item in liste) {
        if (item is! Map) continue;
        final lot = LotPhotosRayonEnAttente.fromJson(Map<String, dynamic>.from(item));
        if (lot.id.isNotEmpty && lot.chemins.isNotEmpty) lots.add(lot);
      }
      state = lots;
      unawaited(_balayer(lots));
    } catch (e) {
      AppLogger.warning('RAYON_QUEUE', 'Impossible de charger la file hors-ligne : $e');
    }
  }

  /// Les photos qu'aucun lot ne réclame (le compte a changé) ne restent pas sur le téléphone.
  Future<void> _balayer(List<LotPhotosRayonEnAttente> lots) async {
    if (kIsWeb) return;
    try {
      final dossier = Directory('${(await getTemporaryDirectory()).path}/chatmelier_rayon_queue');
      if (!await dossier.exists()) return;
      final gardees = {for (final l in lots) ...l.chemins, for (final l in state) ...l.chemins};
      final vieux = DateTime.now().subtract(const Duration(minutes: 5));
      await for (final f in dossier.list()) {
        // Une photo de moins de cinq minutes peut être en train d'être rangée.
        if (f is File && !gardees.contains(f.path) && (await f.lastModified()).isBefore(vieux)) await f.delete();
      }
    } catch (_) {}
  }

  Future<LotPhotosRayonEnAttente?> ajouter({
    required List<({String? chemin, List<int>? octets})> photos,
    String? platInitial,
    double? budgetMaxInitial,
    bool estBalayage = false,
  }) async {
    if (kIsWeb || photos.isEmpty) return null;
    try {
      final dir = await getTemporaryDirectory();
      final dossier = Directory('${dir.path}/chatmelier_rayon_queue');
      if (!await dossier.exists()) await dossier.create(recursive: true);

      final id = const Uuid().v4();
      final chemins = <String>[];
      for (var i = 0; i < photos.length; i++) {
        final p = photos[i];
        List<int>? bytes = p.octets;
        if ((bytes == null || bytes.isEmpty) && p.chemin != null && p.chemin!.isNotEmpty) {
          final src = File(p.chemin!);
          if (await src.exists()) bytes = await src.readAsBytes();
        }
        if (bytes == null || bytes.isEmpty) continue;
        final dest = File('${dossier.path}/${id}_$i.jpg');
        await dest.writeAsBytes(bytes, flush: true);
        chemins.add(dest.path);
      }
      if (chemins.isEmpty) return null;

      final lot = LotPhotosRayonEnAttente(
        id: id,
        chemins: chemins,
        creeLe: DateTime.now(),
        platInitial: platInitial,
        budgetMaxInitial: budgetMaxInitial,
        estBalayage: estBalayage,
      );
      final nouveaux = [lot, ...state];
      final gardes = nouveaux.take(maxLots).toList();
      final evinces = nouveaux.skip(maxLots).toList();
      state = gardes;
      await _sauvegarder(gardes);
      for (final vieux in evinces) {
        _supprimerFichiers(vieux);
      }
      return lot;
    } catch (e) {
      AppLogger.warning('RAYON_QUEUE', 'Sauvegarde hors-ligne impossible : $e');
      return null;
    }
  }

  Future<void> retirer(String id) async {
    final aSupprimer = state.where((l) => l.id == id).toList();
    final restants = state.where((l) => l.id != id).toList();
    state = restants;
    await _sauvegarder(restants);
    for (final l in aSupprimer) {
      _supprimerFichiers(l);
    }
  }

  Future<void> vider() async {
    final anciens = List<LotPhotosRayonEnAttente>.from(state);
    state = const [];
    await _sauvegarder(const []);
    for (final l in anciens) {
      _supprimerFichiers(l);
    }
  }

  Future<void> _sauvegarder(List<LotPhotosRayonEnAttente> lots) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(clePrefs, jsonEncode([for (final l in lots) l.toJson()]));
  }

  void _supprimerFichiers(LotPhotosRayonEnAttente lot) {
    if (kIsWeb) return;
    for (final c in lot.chemins) {
      if (!c.contains('chatmelier_rayon_queue')) continue;
      try {
        final f = File(c);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }
}

final fileAttentePhotosRayonProvider =
    StateNotifierProvider<FileAttentePhotosRayonNotifier, List<LotPhotosRayonEnAttente>>(
  (_) => FileAttentePhotosRayonNotifier(),
);
