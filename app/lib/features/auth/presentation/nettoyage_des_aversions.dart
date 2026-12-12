import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/langue.dart';
import '../../../shared/utils/app_logger.dart';
import '../data/palais_v3_provider.dart';
import '../data/taste_profile_service.dart';
import '../domain/aversion.dart';
import '../domain/v3/modele_palais_v3.dart';

/// Les aversions que l'app avait apprises d'elle-même (« Tanins trop râpeux » après deux vins « trop
/// tanniques ») et que les vins aimés contredisent nettement : retirées, et dit (12/12). Celles qu'une
/// personne a tapées restent ; le Profil lui propose de les assouplir.
///
/// Branché sur la coque de l'app : le modèle du palais est recalculé dès que le journal ou le profil
/// change, et le nettoyage suit sans écran à ouvrir.
abstract final class NettoyageDesAversions {
  static bool _enCours = false;

  static void ecouter(BuildContext context, WidgetRef ref) {
    ref.listen<ModelePalaisV3?>(modelePalaisV3Provider, (_, modele) {
      if (modele == null || _enCours) return;
      final contredites = {
        for (final att in modele.aversions.values)
          if (att.proposerAssouplissement) att.aversion: att.nbVinsContradictoires,
      };
      if (contredites.isEmpty) return;
      _enCours = true;
      final messager = ScaffoldMessenger.maybeOf(context);
      ref
          .read(tasteProfileServiceProvider)
          .retirerLesAversionsApprisesContredites(contredites.keys.toSet())
          .then((retirees) {
        if (retirees.isEmpty) return;
        ref.invalidate(tasteProfilesListProvider);
        // Le nombre seulement : le palais ne va pas dans les journaux (migration 083).
        AppLogger.info('PALAIS', '${retirees.length} aversion(s) apprise(s) retirée(s), contredites par les vins aimés');
        final phrase = retirees.first;
        final n = contredites.entries
            .where((e) => Aversion.dans(phrase).contains(e.key))
            .fold<int>(0, (m, e) => e.value > m ? e.value : m);
        messager?.showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(n > 0
              ? tr('« {phrase} » ne fait plus partie de ce que vous évitez : vous avez aimé {n} vins qui en ont.',
                  '“{phrase}” is no longer among what you avoid: you enjoyed {n} wines that have it.',
                  {'phrase': phrase, 'n': n})
              : tr('« {phrase} » ne fait plus partie de ce que vous évitez : vos vins aimés le contredisent.',
                  '“{phrase}” is no longer among what you avoid: the wines you enjoyed say otherwise.',
                  {'phrase': phrase})),
        ));
      }).whenComplete(() => _enCours = false);
    });
  }
}
