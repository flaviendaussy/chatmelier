import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/app_logger.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/v3/modele_palais_v3.dart';
import '../../journal/presentation/journal_screen.dart' show mesDegustationsProvider;
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../domain/menu_wine.dart';

/// Les notes que mon palais donne aux vins de cette carte, à emporter à table (31/12) : voir [GuestProfile.accords].
class AccordsDeLaCarte {
  AccordsDeLaCarte._();

  /// Au-delà, une carte est un livre : les premiers vins suffisent, le reste est estimé.
  static const maxVins = 400;

  static Map<String, int> calculer(Iterable<MenuWine> vins, ModelePalaisV3? modele) {
    if (modele == null || !modele.aDesSignauxV3) return const {};
    return {
      for (final v in vins.take(maxVins))
        if (modele.evaluerMenuWine(v)?.score case final s?) GuestProfile.cleAccord(v.cacheKey): s.round().clamp(0, 100),
    };
  }

  /// Attend le palais et le journal, puis calcule. Vide si rien n'est prêt : la table estime alors comme avant.
  static Future<Map<String, int>> lire(ProviderContainer conteneur, Iterable<MenuWine> vins) async {
    try {
      await (
        conteneur.read(tasteProfilesListProvider.future),
        conteneur.read(mesDegustationsProvider.future),
      ).wait.timeout(const Duration(seconds: 4));
      return calculer(vins, conteneur.read(modelePalaisV3Provider));
    } catch (e) {
      AppLogger.info('TABLE', 'Notes de la carte non jointes à la table : $e');
      return const {};
    }
  }
}
