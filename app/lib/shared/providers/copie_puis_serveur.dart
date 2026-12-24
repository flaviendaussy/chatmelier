import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/offline/presentation/sync_provider.dart';
import '../utils/app_logger.dart';

/// Ce que le serveur a déjà donné depuis le lancement, et ce qui reste à lui redemander.
class LecturesDuServeur {
  final _lues = <String>{};
  final _arrivees = <String, Object>{};
  final _aReprendre = <String, void Function()>{};

  /// Vrai si cette donnée vient du serveur, et non de la copie du téléphone. Ce qui réécrit en
  /// base (apogées, élevage) l'exige : une vieille copie écraserait une fiche corrigée depuis.
  bool dejaLue(String cle) => _lues.contains(cle);

  void marquerLue(String cle) => _lues.add(cle);

  /// Le réseau répond : ce que le serveur n'avait pas pu donner se redemande.
  void reprendre() {
    final attente = _aReprendre.values.toList();
    _aReprendre.clear();
    for (final relire in attente) {
      relire();
    }
  }
}

final lecturesDuServeurProvider = Provider<LecturesDuServeur>((ref) => LecturesDuServeur());

/// La copie du téléphone tout de suite, le serveur derrière (retours des 22 et 23/12).
///
/// La cave attendait le serveur avant de montrer sa copie : trente secondes d'écran vide en réseau
/// faible, et rien du tout hors ligne. Ici, la première lecture rend la copie et demande au serveur
/// en arrière-plan ; sa réponse remplace la copie sans que l'écran se vide.
///
/// Les lectures suivantes (une bouteille ajoutée, un écran tiré vers le bas) attendent le serveur
/// comme avant, l'ancienne liste restant affichée — sauf hors ligne, où l'attente ne mène à rien.
///
/// [cle] nomme la donnée, [lecteur] le provider qui la lit : deux providers peuvent lire la même.
/// [copie] rend `null` s'il n'y en a pas. Sans copie ni serveur, l'erreur remonte à l'écran, à
/// moins que [aDefaut] n'ait mieux à montrer.
Future<T> copiePuisServeur<T extends Object>(
  Ref ref, {
  required String cle,
  required T? Function() copie,
  required Future<T> Function() serveur,
  T Function()? aDefaut,
  String lecteur = '',
}) async {
  final lectures = ref.read(lecturesDuServeurProvider);
  final maLecture = '$cle#$lecteur';
  if (lectures._arrivees.remove(maLecture) case final T arrivee) return arrivee;

  var remplacee = false;
  ref.onDispose(() => remplacee = true);
  void relirePlusTard() => lectures._aReprendre[maLecture] = () {
        if (!remplacee) ref.invalidateSelf();
      };

  final gardee = copie();
  if (gardee == null || (lectures.dejaLue(cle) && ref.read(isOnlineProvider))) {
    try {
      final lu = await serveur();
      lectures.marquerLue(cle);
      return lu;
    } catch (e) {
      AppLogger.debug('COPIE_LOCALE', '$cle : le serveur n\'a pas répondu ($e)');
      relirePlusTard();
      // Relue : un geste fait pendant l'attente l'a peut-être complétée.
      final repli = copie() ?? aDefaut?.call();
      if (repli != null) return repli;
      rethrow;
    }
  }

  unawaited(() async {
    try {
      final lu = await serveur();
      if (remplacee) return;
      lectures.marquerLue(cle);
      lectures._arrivees[maLecture] = lu;
      ref.invalidateSelf();
    } catch (e) {
      AppLogger.debug('COPIE_LOCALE', '$cle : la copie du téléphone reste affichée ($e)');
      if (!remplacee) relirePlusTard();
    }
  }());
  return gardee;
}
