import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../../../shared/widgets/wine_type_badge.dart';
import '../../domain/liste_de_cave.dart';
import '../../domain/vin_importe.dart';
import 'mots_de_l_import.dart';

/// Ce qui va entrer en cave, d'un coup d'œil : le compte, les couleurs, les années. Une erreur de colonne se voit ici.
class ResumeDeLImport extends StatelessWidget {
  final List<ImportedWineCandidate> vins;

  const ResumeDeLImport({super.key, required this.vins});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final couleurs = <String, (String, int)>{};
    for (final v in vins) {
      final mot = MotsDeLImport.couleur(v.type);
      couleurs[mot] = (v.type, (couleurs[mot]?.$2 ?? 0) + 1);
    }
    final annees = [for (final v in vins) if (v.vintage != null) v.vintage!]..sort();
    final sansAnnee = vins.length - annees.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${MotsDeLImport.vins(vins.length)} · ${MotsDeLImport.bouteilles(vins.fold(0, (s, v) => s + v.quantity))}',
          key: const ValueKey('resume-de-l-import'),
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            for (final MapEntry(key: mot, value: (type, n)) in couleurs.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2)))
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.circle, size: 11, color: WineTypeBadge.pastille(context, type)),
                const SizedBox(width: 5),
                Text('$mot ${MotsDeLImport.nombre(n)}', style: gris),
              ]),
          ],
        ),
        if (annees.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            [
              annees.first == annees.last
                  ? tr('Millésime {a}', 'Vintage {a}', {'a': annees.first})
                  : tr('Millésimes de {a} à {b}', 'Vintages from {a} to {b}', {'a': annees.first, 'b': annees.last}),
              if (sansAnnee > 0) tr('{n} sans millésime', '{n} non-vintage', {'n': MotsDeLImport.nombre(sansAnnee)}),
            ].join(' · '),
            style: gris,
          ),
        ],
      ],
    );
  }
}

/// Les feuilles d'un classeur qui en a plusieurs : on importe celles qu'on veut.
class FeuillesDuFichier extends StatelessWidget {
  final List<FeuilleComprise> feuilles;
  final bool Function(FeuilleComprise f) prise;
  final int Function(FeuilleComprise f) nombre;
  final void Function(FeuilleComprise f, bool oui) onChoisir;

  const FeuillesDuFichier({super.key, required this.feuilles, required this.prise, required this.nombre, required this.onChoisir});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('Feuilles à importer', 'Sheets to import'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final f in feuilles)
              FilterChip(
                key: ValueKey('feuille-${f.nom}'),
                label: Text('${f.nom} (${MotsDeLImport.nombre(nombre(f))})'),
                selected: prise(f),
                onSelected: (oui) => onChoisir(f, oui),
              ),
          ],
        ),
        for (final f in feuilles)
          if (f.aPart case final raison?)
            if (!prise(f))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${MotsDeLImport.feuilleAPart(raison, f.nom)} ${tr('Touchez-la pour l\'importer aussi.', 'Tap it to import it too.')}',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                ),
              ),
      ],
    );
  }
}

/// Les lignes qui n'ont pas donné de vin : on les montre, on n'en invente pas. Le sommelier peut les relire.
class LignesSansVin extends StatelessWidget {
  final FeuilleComprise feuille;

  /// Nul quand il les a déjà lues.
  final VoidCallback? onFaireLire;

  const LignesSansVin({super.key, required this.feuille, required this.onFaireLire});

  static const _montrees = 40;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final petit = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35);
    final n = feuille.nonLues.length;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: ValueKey('sans-vin-${feuille.nom}'),
        leading: const Icon(Icons.help_outline),
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(n == 1 ? tr('1 ligne sans vin', '1 row without a wine') : tr('{n} lignes sans vin', '{n} rows without a wine', {'n': MotsDeLImport.nombre(n)}),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
        subtitle: Text(tr('Elles ne seront pas importées.', 'They won\'t be imported.'), style: petit),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final l in feuille.nonLues.take(_montrees))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('${l.ligne} · ${l.texte}', maxLines: 2, overflow: TextOverflow.ellipsis, style: petit),
            ),
          if (n > _montrees) Text('…', style: petit),
          if (onFaireLire != null) ...[
            const SizedBox(height: 4),
            OutlinedButton.icon(
              key: ValueKey('faire-lire-${feuille.nom}'),
              onPressed: onFaireLire,
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: Text(tr('Les faire lire par le sommelier (IA)', 'Have the sommelier read them (AI)')),
            ),
          ],
        ],
      ),
    );
  }
}

/// Le fichier s'est ouvert, mais rien n'y nomme un vin.
class RienDeReconnu extends StatelessWidget {
  const RienDeReconnu({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('Aucun vin reconnu', 'No wine recognised'), key: const ValueKey('rien-de-reconnu'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(
          tr('L\'app a ouvert votre liste sans y trouver de noms de vins. Dites-lui ci-dessous quelle colonne les contient.',
              'The app opened your list but found no wine names in it. Tell it below which column holds them.'),
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4),
        ),
      ],
    );
  }
}
