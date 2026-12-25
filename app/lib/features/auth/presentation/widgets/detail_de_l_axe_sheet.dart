import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/usage.dart';
import '../../data/corrections_de_la_carte.dart';
import '../../domain/carte_des_gouts.dart';
import '../../domain/courbe_de_gout.dart';
import '../../domain/palais.dart';
import 'avis_du_vin.dart';
import 'courbes_de_gout.dart';

/// Ce que les vins goûtés disent d'un axe (la carte des goûts, 28/10) : sa courbe, la même que
/// sur le palais, avec les vins dessus ; la phrase ; puis les vins, du bout bas au bout haut de
/// l'axe, chacun avec sa place et sa note.
///
/// Un vin mal placé se corrige d'un geste : « ce vin était plus boisé que ça ». Sa place
/// devient la vôtre, la carte et les accords la suivent.
class DetailDeLAxeSheet extends StatelessWidget {
  final AxeDeLaCarte axe;

  /// La courbe touchée ; nulle, celle des vins de l'[axe].
  final CourbeDeGout? courbe;
  final Color couleur;

  /// Faux sur les courbes d'un ami (03/12) : on regarde ses vins, on ne les replace pas sur sa propre carte.
  final bool modifiable;

  const DetailDeLAxeSheet({super.key, required this.axe, required this.couleur, this.courbe, this.modifiable = true});

  static Future<void> show(BuildContext context, AxeDeLaCarte axe, Color couleur, {CourbeDeGout? courbe, bool modifiable = true}) =>
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => DetailDeLAxeSheet(axe: axe, couleur: couleur, courbe: courbe, modifiable: modifiable),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final discret = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final vins = [...axe.vins]..sort((a, b) => a.position.compareTo(b.position));
    String note(double n) => n % 1 == 0 ? '${n.toInt()}' : aUneDecimale(n);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text(AxesDuPalais.nom(axe.axe), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            CourbeDUnAxe(courbe: courbe ?? CourbeDeGout.depuisLaCarte(axe), axe: axe, couleur: couleur),
            const SizedBox(height: 12),
            Text(axe.phrasePour(soi: modifiable), style: theme.textTheme.bodyMedium?.copyWith(height: 1.35)),
            const SizedBox(height: 8),
            if (vins.isNotEmpty)
              Text(
                modifiable
                    ? tr('Chaque vin est placé d\'après ses cépages, son lieu, son élevage et son âge le jour où vous l\'avez bu. Plus la courbe est haute, plus un vin placé là vous plaît ; pâle, c\'est deviné.',
                        'Each wine is placed from its grapes, origin, ageing and age on the day you drank it. The higher the curve, the more a wine placed there pleases you; pale means guessed.')
                    : tr('Chaque vin est placé d\'après ses cépages, son lieu, son élevage et son âge. Plus la courbe est haute, plus un vin placé là plaît ; pâle, c\'est deviné.',
                        'Each wine is placed from its grapes, origin, ageing and age. The higher the curve, the more a wine placed there pleases; pale means guessed.'),
                style: discret?.copyWith(height: 1.35),
              ),
            const SizedBox(height: 14),
            if (modifiable && vins.isNotEmpty)
              Text(tr('Un vin mal placé ? Touchez-le pour le placer vous-même.', 'A wine in the wrong place? Tap it to place it yourself.'),
                  style: discret?.copyWith(fontStyle: FontStyle.italic)),
            const SizedBox(height: 6),
            for (final v in vins)
              InkWell(
                onTap: modifiable ? () => _corriger(context, v) : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      GlypheDuVin(AvisDuVin.deLaNote(v.note, axe.seuil)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(v.nom, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 8),
                      Text(
                        v.corrige
                            ? tr('{x}/10, placé par vous · noté {note}', '{x}/10, placed by you · rated {note}',
                                {'x': v.position.round(), 'note': note(v.note)})
                            : tr('{x}/10 sur l\'axe · noté {note}', '{x}/10 on the axis · rated {note}',
                                {'x': v.position.round(), 'note': note(v.note)}),
                        style: discret,
                      ),
                      // Un crayon sur chaque ligne (03/12) : on voit qu'on peut replacer le vin.
                      if (modifiable) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.edit_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant, semanticLabel: tr('Replacer ce vin', 'Move this wine')),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Replacer un vin sur l'axe : sa place devient celle qu'on lui donne.
  Future<void> _corriger(BuildContext context, VinSurLAxe v) async {
    if (v.cle.isEmpty) return;
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.of(context);
    final navigateur = Navigator.of(context);
    final (bas, haut) = AxesDuPalais.bouts(axe.axe);
    var valeur = (v.position * 2).round() / 2;
    // Nul : on referme sans rien changer ; -1 : on rend l'estimation.
    final choix = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, majDuDialogue) => AlertDialog(
          title: Text(v.nom, maxLines: 2, overflow: TextOverflow.ellipsis),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Où le placeriez-vous, pour {axe} ?', 'Where would you place it, for {axe}?',
                  {'axe': AxesDuPalais.nom(axe.axe).toLowerCase()})),
              Slider(
                value: valeur,
                min: 0,
                max: 10,
                divisions: 20,
                label: valeur % 1 == 0 ? '${valeur.toInt()}' : aUneDecimale(valeur),
                onChanged: (x) => majDuDialogue(() => valeur = x),
              ),
              Row(children: [Text(bas, style: Theme.of(ctx).textTheme.bodySmall), const Spacer(), Text(haut, style: Theme.of(ctx).textTheme.bodySmall)]),
            ],
          ),
          actions: [
            if (v.corrige)
              TextButton(onPressed: () => Navigator.pop(ctx, -1.0), child: Text(tr('Rendre l\'estimation', 'Restore the estimate'))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Annuler', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, valeur), child: Text(tr('Placer', 'Place'))),
          ],
        ),
      ),
    );
    if (choix == null) return;
    Usage.trace('carte_correction');
    await (await CorrectionsDeLaCarte.ouvrir()).enregistrer(v.cle, axe.axe, choix < 0 ? null : choix);
    conteneur.invalidate(correctionsDeLaCarteProvider);
    navigateur.pop();
    messager.showSnackBar(SnackBar(
      content: Text(choix < 0
          ? tr('Estimation rendue : votre carte suit.', 'Estimate restored: your map follows.')
          : tr('Placé à {x} : votre carte suit.', 'Placed at {x}: your map follows.',
              {'x': choix % 1 == 0 ? choix.toInt() : aUneDecimale(choix)})),
    ));
  }
}
