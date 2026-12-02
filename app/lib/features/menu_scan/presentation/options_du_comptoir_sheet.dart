import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';

/// Ce qu'on peut faire à plusieurs devant une carte ou l'ardoise d'un bar.
enum OptionDuComptoir { avecNosPalais, enGlissant, noterNosVerres }

/// « Inviter sur la carte » (maquette validée le 02/12) : choisir une bouteille ensemble, ou noter nos verres
/// à plusieurs — sur toute carte scannée, plus seulement l'ardoise d'un bar (Flavien, 24/10 puis 02/12).
class OptionsDuComptoirSheet extends StatelessWidget {
  const OptionsDuComptoirSheet({super.key});

  static Future<OptionDuComptoir?> demander(BuildContext context) => showModalBottomSheet<OptionDuComptoir>(
        context: context,
        showDragHandle: true,
        builder: (_) => const OptionsDuComptoirSheet(),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget titre(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 2),
          child: Text(t, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        );
    Widget option(OptionDuComptoir o, IconData icone, String nom, String detail) => ListTile(
          key: ValueKey(o),
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: Icon(icone, color: const Color(0xFF8B1E3F)),
          title: Text(nom),
          subtitle: Text(detail),
          onTap: () => Navigator.pop(context, o),
        );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            titre(tr('Choisir une bouteille ensemble', 'Choose a bottle together')),
            option(OptionDuComptoir.avecNosPalais, Icons.groups_rounded, tr('Avec nos palais', 'With our palates'),
                tr('Chatmelier classe les vins pour toute la table.', 'Chatmelier ranks the wines for the whole table.')),
            option(OptionDuComptoir.enGlissant, Icons.swipe_rounded, tr('En glissant', 'By swiping'),
                tr('Chacun dit oui ou non à chaque vin, sur son téléphone.', 'Everyone says yes or no to each wine, on their own phone.')),
            const Divider(height: 18),
            titre(tr('Noter nos verres à plusieurs', 'Rate our glasses together')),
            option(OptionDuComptoir.noterNosVerres, Icons.local_bar_rounded, tr('Noter chacun nos verres', 'Each rate our glasses'),
                tr('Un geste par verre, et le comptoir dit qui a aimé quoi.', 'One tap per glass, and the bar tells who liked what.')),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
