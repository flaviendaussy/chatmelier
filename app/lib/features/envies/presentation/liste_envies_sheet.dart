import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';
import '../data/envies_repository.dart';
import '../domain/envie_vin.dart';

/// Feuille de consultation et gestion de la liste d'envies (`public.envies_vins` · Cycle 3).
class ListeEnviesSheet extends ConsumerWidget {
  const ListeEnviesSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ListeEnviesSheet(),
    );
  }

  static const _or = Color(0xFFD4AF37);
  static const _bordeaux = Color(0xFF8B1E3F);

  Future<void> _ajouterManuellement(BuildContext context) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.maybeOf(context);
    final nomCtrl = TextEditingController();
    final prodCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    // Lit les contrôleurs AVANT Navigator.pop (LibereALaFermeture les libère dès la fermeture).
    final saisie = await showDialog<({String nom, String? prod, String? note})>(
      context: context,
      builder: (c) => LibereALaFermeture(
        controleurs: [nomCtrl, prodCtrl, noteCtrl],
        child: StatefulBuilder(
          builder: (c, setDlgState) {
            final nomOk = nomCtrl.text.trim().isNotEmpty;
            return AlertDialog(
              title: Text(tr('Ajouter une envie', 'Add to wishlist')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nomCtrl,
                      autofocus: true,
                      onChanged: (_) => setDlgState(() {}),
                      decoration: InputDecoration(
                        labelText: tr('Nom du vin ou appellation *', 'Wine name or appellation *'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: prodCtrl,
                      decoration: InputDecoration(
                        labelText: tr('Domaine / producteur (facultatif)', 'Producer (optional)'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: tr('Note ou contexte (facultatif)', 'Note or context (optional)'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Annuler', 'Cancel'))),
                FilledButton(
                  onPressed: nomOk
                      ? () => Navigator.pop(c, (
                            nom: nomCtrl.text.trim(),
                            prod: prodCtrl.text.trim().isEmpty ? null : prodCtrl.text.trim(),
                            note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
                          ))
                      : null,
                  child: Text(tr('Ajouter', 'Add')),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (saisie == null || saisie.nom.isEmpty) return;

    try {
      await conteneur.read(enviesRepositoryProvider).ajouter(
            nomLibre: saisie.nom,
            producteur: saisie.prod,
            note: saisie.note,
            source: 'manuel',
          );
      conteneur.invalidate(enviesProvider);
    } catch (e) {
      messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final enviesAsync = ref.watch(enviesProvider);

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.82,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF18151F) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.withAlpha(80), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.bookmark_added_outlined, color: _or, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Ma liste d\'envies', 'My wishlist'),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          tr(
                            'Alerte dorée automatique si vous croisez l\'un de ces vins',
                            'Automatic golden banner whenever you spot one of these wines',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Ajouter une envie', 'Add to wishlist'),
                    icon: Icon(Icons.add_circle_outline, color: accentLisible(context, _bordeaux)),
                    onPressed: () => _ajouterManuellement(context),
                  ),
                  IconButton(
                    tooltip: tr('Fermer', 'Close'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: enviesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(tr('Liste indisponible.', 'List unavailable.')),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () => ref.invalidate(enviesProvider),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(tr('Réessayer', 'Retry')),
                      ),
                    ],
                  ),
                ),
                data: (envies) {
                  if (envies.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.bookmark_border, size: 42, color: _or),
                            const SizedBox(height: 10),
                            Text(
                              tr('Votre liste d\'envies est vide', 'Your wishlist is empty'),
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr(
                                'Enregistrez un vin repéré au restaurant ou en magasin : Chatmelier vous le rappellera dès que vous le croiserez.',
                                'Save a wine spotted at a restaurant or shop: Chatmelier will flag it as soon as you come across it again.',
                              ),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: () => _ajouterManuellement(context),
                              icon: const Icon(Icons.add),
                              label: Text(tr('Ajouter un vin', 'Add a wine')),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final actives = [for (final e in envies) if (!e.estAchete) e];
                  final achetees = [for (final e in envies) if (e.estAchete) e];
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final e in actives) _tuile(context, e, theme),
                      if (achetees.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          tr('Déjà achetés ({n})', 'Already bought ({n})', {'n': achetees.length}),
                          style: theme.textTheme.labelMedium?.copyWith(color: Colors.grey),
                        ),
                        const SizedBox(height: 6),
                        for (final e in achetees) _tuile(context, e, theme),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tuile(BuildContext context, EnvieVin e, ThemeData theme) {
    final sous = [
      if ((e.producteur ?? '').isNotEmpty) e.producteur!,
      if ((e.region ?? '').isNotEmpty) e.region!,
      if (e.prixCible != null) CurrencyHelper.formatPrice(e.prixCible!, currency: e.devise, decimals: 0),
      e.libelleSource,
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          e.estAchete ? Icons.check_circle : Icons.bookmark,
          color: e.estAchete ? Colors.green : _or,
        ),
        title: Text(
          e.titreAffiche,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            decoration: e.estAchete ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (sous.isNotEmpty) Text(sous, style: theme.textTheme.bodySmall),
            if ((e.note ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(e.note!, style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: e.estAchete ? tr('Remettre en envie', 'Move back to wishlist') : tr('Marquer acheté', 'Mark as bought'),
              icon: Icon(e.estAchete ? Icons.undo : Icons.shopping_bag_outlined, size: 20),
              onPressed: () async {
                final conteneur = ProviderScope.containerOf(context, listen: false);
                final messager = ScaffoldMessenger.maybeOf(context);
                try {
                  await conteneur.read(enviesRepositoryProvider).marquerAchete(e.id, achete: !e.estAchete);
                  conteneur.invalidate(enviesProvider);
                } catch (err) {
                  messager?.showSnackBar(SnackBar(content: Text(messageDErreur(err))));
                }
              },
            ),
            IconButton(
              tooltip: tr('Supprimer', 'Delete'),
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () async {
                final conteneur = ProviderScope.containerOf(context, listen: false);
                final messager = ScaffoldMessenger.maybeOf(context);
                try {
                  await conteneur.read(enviesRepositoryProvider).supprimer(e.id);
                  conteneur.invalidate(enviesProvider);
                } catch (err) {
                  messager?.showSnackBar(SnackBar(content: Text(messageDErreur(err))));
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
