import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../offline/data/coupure_reseau.dart';
import '../domain/rayon_scanne.dart';
import 'file_attente_photos_rayon.dart';
import 'rayon_scan_service.dart';
import 'rayons_recents_store.dart';

/// Lit un rayon photographié sans réseau dès que le réseau revient (31/12), comme les étiquettes.
///
/// Les photos étaient déjà gardées, mais il fallait revenir à l'appareil photo et toucher « Analyser ». Le rayon lu va
/// dans les rayons récents (« Ce soir » le rouvre), et l'état dit lequel vient de l'être, pour l'annoncer une fois.
class RepriseRayon extends StateNotifier<RayonScanne?> {
  final Ref _ref;

  RepriseRayon(this._ref) : super(null);

  /// Au-delà, on n'est plus en magasin : les photos restent, à lire d'un geste si l'on y tient.
  static const fraicheur = Duration(hours: 4);
  static const entreDeuxPasses = Duration(minutes: 1);
  static const maxEssais = 3;

  final Map<String, int> _essais = {};
  DateTime? _dernierePasse;
  String? _enCours;
  String? _reserve;

  /// Ce lot est-il en train d'être lu en fond ?
  bool lit(String lotId) => _enCours == lotId;

  /// L'écran du rayon lit lui-même ce lot : la reprise n'y touche pas (jamais deux lectures payées pour les mêmes photos).
  void reserver(String? lotId) => _reserve = lotId;

  /// Une passe : un lot, le plus récent. Appelée à chaque sonde réussie, elle ne fait rien quand rien n'attend.
  Future<void> reprendre({DateTime? maintenant, @visibleForTesting Future<RayonScanne?> Function(LotPhotosRayonEnAttente)? lire}) async {
    if (kIsWeb || _enCours != null) return;
    final file = _ref.read(fileAttentePhotosRayonProvider);
    if (file.isEmpty) return;
    final ici = maintenant ?? DateTime.now();
    if (_dernierePasse case final d? when ici.difference(d) < entreDeuxPasses) return;
    final lot = file
        .where((l) => l.id != _reserve && ici.difference(l.creeLe) < fraicheur && (_essais[l.id] ?? 0) < maxEssais)
        .firstOrNull;
    if (lot == null) return;
    if (!lot.chemins.any((c) => File(c).existsSync())) {
      // Le téléphone a vidé ses fichiers temporaires : il n'y a plus rien à lire, ni à proposer.
      await _ref.read(fileAttentePhotosRayonProvider.notifier).retirer(lot.id);
      return;
    }

    _dernierePasse = ici;
    _enCours = lot.id;
    try {
      final rayon = await (lire ?? _lire)(lot);
      if (!mounted) return;
      if (rayon == null || rayon.bouteilles.isEmpty) {
        // Rien de lisible sur ces photos : les relire donnerait la même chose, et coûterait autant.
        _essais[lot.id] = maxEssais;
        AppLogger.info('RAYON_QUEUE', 'Rayon relu au retour du réseau : aucune bouteille lisible');
        return;
      }
      await _ref.read(rayonsRecentsProvider.notifier).retenir(rayon);
      await _ref.read(fileAttentePhotosRayonProvider.notifier).retirer(lot.id);
      AppLogger.info('RAYON_QUEUE', 'Rayon lu au retour du réseau : ${rayon.bouteilles.length} bouteille(s)');
      if (mounted) state = rayon;
    } catch (e) {
      // Une nouvelle coupure ne compte pas comme un essai : ce n'est pas la photo qui est en cause.
      if (!estUneCoupureReseau(e)) _essais[lot.id] = (_essais[lot.id] ?? 0) + 1;
      AppLogger.info('RAYON_QUEUE', 'Rayon pas encore lu : $e');
    } finally {
      _enCours = null;
    }
  }

  Future<RayonScanne?> _lire(LotPhotosRayonEnAttente lot) async {
    final sources = <SourcePhotoRayon>[];
    for (final c in lot.chemins) {
      final f = File(c);
      if (await f.exists()) sources.add(SourcePhotoRayon(chemin: c, octets: await f.readAsBytes()));
    }
    if (sources.isEmpty) return null;
    RayonScanne? dernier;
    await for (final e in _ref.read(rayonScanServiceProvider).analyserPhotosEnFlux(
          sources: sources,
          languageCode: Langue.code,
          platInitial: lot.platInitial,
          budgetMaxInitial: lot.budgetMaxInitial,
          estBalayage: lot.estBalayage,
        )) {
      // Lu par le seul téléphone, faute de réseau : ce n'est pas encore la lecture attendue.
      if (e.termine && e.horsLigne) throw Exception('lecture par le téléphone seulement');
      dernier = e.rayonPartiel;
    }
    return dernier;
  }
}

final repriseRayonProvider = StateNotifierProvider<RepriseRayon, RayonScanne?>(RepriseRayon.new);
