import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';
import '../../menu_scan/presentation/palais_express.dart';
import '../data/taste_profile_service.dart';
import '../domain/taste_profile.dart';
import '../../../shared/utils/langue.dart';

/// Le palais de départ, proposé une fois à la première ouverture (retour du 28/09).
///
/// Les mêmes cinq curseurs qu'à table, en mots simples — pas de paires de vins à connaître
/// (V2.6). Ce que la personne déclare devient un A PRIORI : aucune observation n'est
/// comptée, la confiance affichée reste nulle, et la déclaration s'efface devant les vraies
/// dégustations (voir `TasteProfile.palaisPour`). Un curseur qu'elle n'a pas touché ne
/// déclare rien. Refusable : « Plus tard ».
class PalaisDeDepartSheet extends ConsumerWidget {
  const PalaisDeDepartSheet({super.key});

  static const cleDejaPropose = 'chatmelier_palais_de_depart_propose';

  /// Un palais qui n'a encore rien vécu : ni dégustation notée, ni palais de départ, ni assez d'observations.
  static bool estVierge(TasteProfile palais) =>
      palais.questionnairesCompleted == 0 && palais.palaisDeDepart.isEmpty && !palais.isWellProvided;

  /// Montre la feuille, au premier plan : c'est seulement là que la proposition compte comme faite. Le
  /// coordinateur des premières minutes (`PriseEnMainAuDemarrage`) décide quand ; avant le 03/12, la cave la
  /// proposait depuis son `initState`, montée derrière l'écran du prénom, et la clé brûlait sans que
  /// personne n'ait rien vu.
  static Future<void> montrer(BuildContext context) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!context.mounted) return;
      // Proposée une fois, quoi qu'on réponde.
      await prefs.setBool(cleDejaPropose, true);
      if (!context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        // Devant la barre d'onglets et le bouton « + », qui mordait sur « Enregistrer ».
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const PalaisDeDepartSheet(),
      );
    } catch (e) {
      AppLogger.warning('PROFILE', 'Palais de départ non proposé: $e');
    }
  }

  static const _aversionsDuProfil = {
    'tanin': 'Trop tannique',
    'boisé': 'Trop boisé',
    'acide': 'Trop acide',
    'sucré': 'Trop sucré',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fr = Localizations.localeOf(context).languageCode == 'fr';
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      decoration: const BoxDecoration(
        color: Color(0xFF1E1728),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              trSi(fr, 'Dessinez votre palais de départ', 'Sketch your starting palate'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              trSi(fr, 'Trente secondes, facultatif. Chatmelier s\'en sert comme point de départ, sans y croire ' 'aveuglément : vos vraies dégustations le corrigeront très vite.', 'Thirty seconds, optional. Chatmelier uses it as a starting point, not as gospel: your real ' 'tastings will correct it quickly.'),
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            PalaisExpress(
              isFr: fr,
              libelleValider: trSi(fr, 'Enregistrer mon palais de départ', 'Save my starting palate'),
              libelleRefus: trSi(fr, 'Plus tard', 'Later'),
              onJusteMonPrenom: () => Navigator.of(context).pop(),
              onValider: (p) async {
                final conteneur = ProviderScope.containerOf(context, listen: false);
                await conteneur.read(tasteProfileServiceProvider).enregistrerPalaisDeDepart(
                  axes: p.dits,
                  couleurs: p.couleurs.toList(),
                  aversions: [for (final a in p.aversions) _aversionsDuProfil[a] ?? a],
                );
                AppLogger.info('USAGE', 'palais_de_depart');
                conteneur.invalidate(tasteProfilesListProvider);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ),
    );
  }
}
