import 'app_logger.dart';

/// Ce qui sert vraiment (28/10) : chaque fonction importante laisse une trace à son
/// ouverture. `tool/feedback.sh --usage` les compte — combien de fois, combien de
/// personnes — et dit celles qui n'ont servi à personne. Six fonctions seulement se
/// comptaient : on ne savait pas quoi élaguer.
///
/// Une trace par ouverture d'écran ou de feuille, jamais par reconstruction.
class Usage {
  Usage._();

  static void trace(String fonction) => AppLogger.info('USAGE', fonction);
}
