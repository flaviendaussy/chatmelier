import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/colonnes_de_liste.dart';
import '../../domain/liste_de_cave.dart';
import 'mots_de_l_import.dart';

/// Ce que l'app a compris de chaque colonne. La personne rectifie, et la liste se relit aussitôt.
class ColonnesReconnues extends StatelessWidget {
  final List<FeuilleComprise> feuilles;
  final bool ouvertes;
  final void Function(FeuilleComprise feuille, int colonne, RoleDeColonne role) onCorriger;

  const ColonnesReconnues({super.key, required this.feuilles, required this.onCorriger, this.ouvertes = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    final toutes = [for (final f in feuilles) ...f.colonnes];
    final comprises = [for (final c in toutes) if (c.role != RoleDeColonne.ignoree && c.role != RoleDeColonne.autre) c];
    final perdues = [for (final c in toutes) if (c.role == RoleDeColonne.ignoree && c.titre.isNotEmpty) c.titre];
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: const ValueKey('colonnes-reconnues'),
        initiallyExpanded: ouvertes,
        leading: const Icon(Icons.view_column_outlined),
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(tr('Colonnes reconnues', 'Recognised columns'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
        subtitle: Text(
          comprises.isEmpty
              ? tr('Aucune : dites à l\'app laquelle nomme vos vins.', 'None: tell the app which one names your wines.')
              : [
                  {for (final c in comprises) MotsDeLImport.colonne(c.role)}.join(', '),
                  if (perdues.isNotEmpty) tr('Laissées de côté : {titres}', 'Left out: {titres}', {'titres': perdues.toSet().take(4).join(', ')}),
                ].join('\n'),
          style: theme.textTheme.bodySmall?.copyWith(color: gris, height: 1.35),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
        children: [
          for (final f in feuilles) ...[
            if (feuilles.length > 1)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(f.nom, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold)),
                ),
              ),
            for (final c in f.colonnes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.titre.isEmpty ? tr('Colonne {n}', 'Column {n}', {'n': c.index + 1}) : c.titre,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                          Text(c.exemples.join(', '),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: gris)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<RoleDeColonne>(
                      key: ValueKey('role-${f.nom}-${c.index}'),
                      value: c.role,
                      underline: const SizedBox.shrink(),
                      isDense: true,
                      style: theme.textTheme.bodyMedium,
                      items: [
                        for (final r in RoleDeColonne.values) DropdownMenuItem(value: r, child: Text(MotsDeLImport.colonne(r))),
                      ],
                      onChanged: (r) {
                        if (r != null && r != c.role) onCorriger(f, c.index, r);
                      },
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
