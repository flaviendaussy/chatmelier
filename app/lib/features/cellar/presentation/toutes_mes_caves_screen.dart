import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/langue.dart';
import '../domain/bottle.dart';
import '../domain/cellar.dart';
import 'bottle_list_item.dart';

/// « Toutes mes caves » (retour du 07/12 : « pouvoir visualiser l'ensemble des caves aussi, donc soit au
/// choix, soit l'ensemble ») : les bouteilles de chaque cave, ensemble, rangées par cave, avec une recherche.
///
/// En lecture : on n'ajoute rien ici (une bouteille entre toujours dans une cave précise). Toucher une
/// bouteille ouvre sa cave, puis sa fiche — la fiche et ses droits sont ceux de la cave en cours.
class ToutesMesCavesScreen extends ConsumerStatefulWidget {
  const ToutesMesCavesScreen({super.key});

  static Future<void> ouvrir(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ToutesMesCavesScreen()));

  /// Les bouteilles en cave (quantité > 0) qui répondent à [recherche], rangées par cave dans l'ordre des
  /// caves, puis par nom.
  static List<(String, List<Bottle>)> parCave(
    List<Bottle> bouteilles,
    Map<String, String> nomsDesCaves, {
    String recherche = '',
  }) {
    final q = recherche.trim().toLowerCase();
    bool garde(Bottle b) {
      if (b.quantity <= 0) return false;
      if (q.isEmpty) return true;
      final w = b.wine;
      return [w?.name, w?.producer, w?.region, w?.appellation, '${w?.vintage ?? ''}']
          .whereType<String>()
          .any((t) => t.toLowerCase().contains(q));
    }

    final groupes = <String, List<Bottle>>{for (final id in nomsDesCaves.keys) id: []};
    for (final b in bouteilles.where(garde)) {
      groupes.putIfAbsent(b.cellarId, () => []).add(b);
    }
    return [
      for (final e in groupes.entries)
        if (e.value.isNotEmpty)
          (e.key, e.value..sort((a, b) => (a.wine?.name ?? '').toLowerCase().compareTo((b.wine?.name ?? '').toLowerCase()))),
    ];
  }

  @override
  ConsumerState<ToutesMesCavesScreen> createState() => _ToutesMesCavesScreenState();
}

class _ToutesMesCavesScreenState extends ConsumerState<ToutesMesCavesScreen> {
  final _recherche = TextEditingController();

  @override
  void dispose() {
    _recherche.dispose();
    super.dispose();
  }

  Map<String, String> _nomsDesCaves(List<Map<String, dynamic>> lignes) => {
        for (final c in lignes)
          if (Cellar.fromJson(c['cellars'] is Map<String, dynamic> ? c['cellars'] as Map<String, dynamic> : c)
              case final cave)
            (cave.id.isNotEmpty ? cave.id : '${c['cellar_id'] ?? ''}'): cave.displayName,
      }..remove('');

  void _ouvrir(Bottle b) {
    // La fiche lit les droits de la cave en cours : on passe d'abord dans la cave de la bouteille.
    ref.read(currentCellarIdProvider.notifier).state = b.cellarId;
    context.push('/cellar/${b.id}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caves = ref.watch(userCellarsProvider);
    final bouteilles = ref.watch(bouteillesDeMesCavesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Toutes mes caves', 'All my cellars'))),
      body: switch ((caves, bouteilles)) {
        (AsyncData(value: final lignes), AsyncData(value: final toutes)) => _liste(theme, _nomsDesCaves(lignes), toutes),
        (AsyncError(), _) || (_, AsyncError()) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(tr('Les caves n\'ont pas pu être lues. Réessayez dans un instant.',
                  'The cellars could not be read. Try again in a moment.')),
            ),
          ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _liste(ThemeData theme, Map<String, String> noms, List<Bottle> toutes) {
    final groupes = ToutesMesCavesScreen.parCave(toutes, noms, recherche: _recherche.text);
    final total = groupes.fold<int>(0, (n, g) => n + g.$2.fold<int>(0, (m, b) => m + b.quantity));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            key: const ValueKey('recherche-toutes-caves'),
            controller: _recherche,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: tr('Nom, domaine, région, millésime…', 'Name, estate, region, vintage…'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              tr('{n} bouteilles dans {c} caves · toucher une bouteille ouvre sa cave',
                  '{n} bottles in {c} cellars · tapping a bottle opens its cellar', {'n': total, 'c': groupes.length}),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
        Expanded(
          child: groupes.isEmpty
              ? Center(child: Text(tr('Aucune bouteille.', 'No bottles.')))
              : ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  children: [
                    for (final (cave, liste) in groupes) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
                        child: Text(
                          '${noms[cave] ?? tr('Cave partagée', 'Shared cellar')} · ${liste.fold<int>(0, (n, b) => n + b.quantity)}',
                          key: ValueKey('cave-$cave'),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      for (final b in liste) BottleListItem(bottle: b, isUltraCompact: true, onTap: () => _ouvrir(b)),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
