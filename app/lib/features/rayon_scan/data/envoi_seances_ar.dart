import 'dart:io';

import '../../../shared/utils/app_logger.dart';
import '../domain/boite_noire_ar.dart';

/// L'envoi des séances de « Rec ». Elles partent une fois la Loupe quittée : quarante mégaoctets lui prendraient le
/// réseau qu'il lui faut pour lire, et fausseraient l'enregistrement suivant. Celle que le magasin n'a pas laissée
/// partir attend la prochaine fois.
class EnvoiSeancesAr {
  static bool _enCours = false;

  /// Envoie ce qui attend, par [deposer]. Rend ce qui est parti, en octets, et ce qui reste ; `null` s'il n'y avait rien
  /// à envoyer, ou si un envoi est déjà en route.
  static Future<({int partis, List<File> restent})?> envoyer(Future<void> Function(File seance) deposer) async {
    if (_enCours) return null;
    _enCours = true;
    try {
      var partis = 0;
      final essayees = <String>{};
      while (true) {
        // Relue à chaque fois : une séance a pu finir de s'écrire pendant qu'une autre partait.
        final seance = (await BoiteNoireAr.enAttente()).where((f) => !essayees.contains(f.path)).firstOrNull;
        if (seance == null) break;
        essayees.add(seance.path);
        try {
          final octets = await seance.length();
          await deposer(seance);
          partis += octets;
          await seance.delete();
        } catch (e) {
          AppLogger.info('AR_DEBUG_UPLOAD', 'Séance gardée pour plus tard : $e');
          break; // Le réseau ne veut pas : les autres n'iraient pas plus loin.
        }
      }
      if (essayees.isEmpty) return null;
      return (partis: partis, restent: await BoiteNoireAr.enAttente());
    } finally {
      _enCours = false;
    }
  }
}
