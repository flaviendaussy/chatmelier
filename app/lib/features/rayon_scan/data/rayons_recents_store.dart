import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';
import '../domain/rayon_scanne.dart';

/// Garde localement les 3 derniers rayons scannés (comme `RecentMenusStore`), afin de
/// pouvoir rouvrir son rayon d'un geste pendant les courses sans relancer d'appel IA.
class RayonsRecentsStore {
  static const String _cle = 'chatmelier_rayons_recents_v1';
  static const int maximum = 3;

  final SharedPreferences _prefs;
  RayonsRecentsStore(this._prefs);

  static Future<RayonsRecentsStore> ouvrir() async =>
      RayonsRecentsStore(await SharedPreferences.getInstance());

  List<RayonScanne> lire() {
    final brut = _prefs.getString(_cle);
    if (brut == null || brut.isEmpty) return const [];
    try {
      final liste = jsonDecode(brut);
      if (liste is! List) return const [];
      return [
        for (final e in liste)
          if (e is Map) RayonScanne.fromJson(Map<String, dynamic>.from(e)),
      ];
    } catch (e) {
      AppLogger.warning('RAYON_RECENT', 'Rayons récents illisibles : $e');
      return const [];
    }
  }

  RayonScanne? get dernier {
    final l = lire();
    return l.isEmpty ? null : l.first;
  }

  Future<void> enregistrer(RayonScanne rayon) async {
    if (rayon.bouteilles.isEmpty) return;
    final existants = lire();
    final conserves = existants.where((r) => r.id != rayon.id).take(maximum - 1).toList();
    final evinces = existants.where((r) => r.id != rayon.id).skip(maximum - 1).toList();
    final tous = [rayon, ...conserves];
    await _prefs.setString(_cle, jsonEncode([for (final r in tous) r.toJson()]));

    // Nettoie proprement les photos cache des rayons évincés.
    if (!kIsWeb) {
      for (final vieux in evinces) {
        for (final p in vieux.photos) {
          _supprimerFichierSilencieusement(p.cheminLocal);
        }
      }
    }
  }

  Future<void> oublier(String rayonId) async {
    final existants = lire();
    final aOublier = existants.where((r) => r.id == rayonId).toList();
    final restants = existants.where((r) => r.id != rayonId).toList();
    await _prefs.setString(_cle, jsonEncode([for (final r in restants) r.toJson()]));
    if (!kIsWeb) {
      for (final vieux in aOublier) {
        for (final p in vieux.photos) {
          _supprimerFichierSilencieusement(p.cheminLocal);
        }
      }
    }
  }

  /// Sauvegarde l'aperçu JPEG d'une photo de rayon dans le cache de l'app (mobile uniquement).
  static Future<String> enregistrerApercuPhoto(String rayonId, int photoIndex, List<int> bytes) async {
    if (kIsWeb) return '';
    try {
      final dir = await getTemporaryDirectory();
      final dossier = Directory('${dir.path}/chatmelier_rayons');
      if (!await dossier.exists()) await dossier.create(recursive: true);
      final fichier = File('${dossier.path}/${rayonId}_$photoIndex.jpg');
      await fichier.writeAsBytes(bytes, flush: true);
      return fichier.path;
    } catch (e) {
      AppLogger.warning('RAYON_RECENT', 'Impossible d\'écrire l\'aperçu photo : $e');
      return '';
    }
  }

  static void _supprimerFichierSilencieusement(String chemin) {
    if (chemin.isEmpty || !chemin.contains('chatmelier_rayons')) return;
    try {
      final f = File(chemin);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}

class RayonsRecentsNotifier extends AsyncNotifier<List<RayonScanne>> {
  @override
  Future<List<RayonScanne>> build() async => (await RayonsRecentsStore.ouvrir()).lire();

  Future<void> retenir(RayonScanne rayon) async {
    final store = await RayonsRecentsStore.ouvrir();
    await store.enregistrer(rayon);
    state = AsyncData(store.lire());
  }

  Future<void> oublier(String rayonId) async {
    final store = await RayonsRecentsStore.ouvrir();
    await store.oublier(rayonId);
    state = AsyncData(store.lire());
  }
}

final rayonsRecentsProvider =
    AsyncNotifierProvider<RayonsRecentsNotifier, List<RayonScanne>>(RayonsRecentsNotifier.new);
