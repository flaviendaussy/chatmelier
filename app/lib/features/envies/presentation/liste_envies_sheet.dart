import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../../cellar/domain/wine.dart';
import '../../scan/data/historique_consultations.dart';
import '../../scan/presentation/demander_la_couleur.dart';
import '../../sharing/domain/vin_partage.dart';
import '../../sharing/presentation/partager_vin_sheet.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import '../../terroir/presentation/carnet_terroir_sheet.dart';
import '../data/envies_repository.dart';
import '../domain/envie_vin.dart';
import '../domain/fiche_dune_envie.dart';
import 'ajouter_une_envie_sheet.dart';

/// Feuille de consultation et gestion de la liste d'envies (`public.envies_vins` : vins, domaines, appellations).
class ListeEnviesSheet extends ConsumerStatefulWidget {
  const ListeEnviesSheet({super.key});

  static Future<void> show(BuildContext context) {
    Usage.trace('envies');
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ListeEnviesSheet(),
    );
  }

  @override
  ConsumerState<ListeEnviesSheet> createState() => _ListeEnviesSheetState();
}

class _ListeEnviesSheetState extends ConsumerState<ListeEnviesSheet> {
  static const _or = Color(0xFFD4AF37);
  static const _bordeaux = Color(0xFF8B1E3F);

  TypeEnvie? _filtreType;

  Future<void> _ajouterManuellement(BuildContext context) => AjouterUneEnvieSheet.montrer(context);

  void _ouvrirCarnetSiDisponible(BuildContext context, EnvieVin e) {
    if (e.typeEnvie == TypeEnvie.domaine) {
      final dom = FichesDomainesResolver.parId(e.domaineId) ??
          FichesDomainesResolver.trouver(
            producteur: e.producteur ?? e.nomLibre,
            appellation: e.region,
            pays: e.pays,
          );
      if (dom != null) {
        CarnetTerroirSheet.montrerDomaine(context, dom);
      }
      return;
    }
    if (e.typeEnvie == TypeEnvie.appellation) {
      final fiche = CarnetTerroirResolver.ficheParId(e.terroirId);
      final appNom = fiche?.nomOfficiel ?? e.nomLibre;
      final vin = Wine(
        id: 'envie_${e.id}',
        name: appNom,
        type: e.couleur ?? 'red',
        country: fiche?.pays ?? e.pays ?? '',
        region: fiche?.region ?? e.region ?? '',
        appellation: appNom,
      );
      CarnetTerroirSheet.montrer(context, vin: vin);
    }
  }

  /// Un vin repéré : sa fiche, telle qu'elle avait été lue si ce téléphone l'a gardée (28/12, « Je souhaiterais
  /// voir la fiche de ce vin »). Sans lecture : ce que l'envie sait, et la couleur se demande si elle manque.
  Future<void> _ouvrirLaFiche(BuildContext context, EnvieVin e) async {
    // Le routeur, pris tant que la feuille est là.
    final routeur = GoRouter.of(context);
    Usage.trace('envie_fiche');
    var lues = const <FicheConsultee>[];
    try {
      lues = await ref.read(historiqueConsultationsProvider.future);
    } catch (_) {/* sans l'historique, la fiche minimale */}
    var fiche = FicheDUneEnvie.dejaLue(e, [for (final f in lues) f.vin]);
    if (fiche == null) {
      var couleur = (e.couleur ?? '').trim();
      if (couleur.isEmpty) {
        if (!context.mounted) return;
        couleur = await DemanderLaCouleur.montrer(context, FicheDUneEnvie.minimale(e, ''), depuisLaRecherche: true) ?? '';
        if (couleur.isEmpty) return;
      }
      fiche = FicheDUneEnvie.minimale(e, couleur);
    }
    unawaited(routeur.push('/scan/consulter', extra: {'scanResult': fiche, 'recherche': true}));
  }

  IconData _iconeType(EnvieVin e) {
    if (e.estAchete) return Icons.check_circle;
    return switch (e.typeEnvie) {
      TypeEnvie.vin => Icons.bookmark,
      TypeEnvie.domaine => Icons.villa_outlined,
      TypeEnvie.appellation => Icons.map_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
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
                            'Alerte dorée si vous croisez un de ces vins, domaines ou crus',
                            'Golden alert whenever you spot one of these wines, estates or appellations',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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
                                'Enregistrez un vin, un domaine ou une appellation : Chatmelier vous le rappellera dès que vous le croiserez.',
                                'Save a wine, estate or appellation: Chatmelier will flag it as soon as you come across it again.',
                              ),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: () => _ajouterManuellement(context),
                              icon: const Icon(Icons.add),
                              label: Text(tr('Ajouter une envie', 'Add to wishlist')),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final nbVins = envies.where((e) => e.typeEnvie == TypeEnvie.vin).length;
                  final nbDom = envies.where((e) => e.typeEnvie == TypeEnvie.domaine).length;
                  final nbApp = envies.where((e) => e.typeEnvie == TypeEnvie.appellation).length;
                  final filtre = _filtreType;
                  final visibles = [
                    for (final e in envies)
                      if (filtre == null || e.typeEnvie == filtre) e,
                  ];
                  final actives = [for (final e in visibles) if (!e.estAchete) e];
                  final achetees = [for (final e in visibles) if (e.estAchete) e];

                  return Column(
                    children: [
                      if (nbDom > 0 || nbApp > 0)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                          child: SizedBox(
                            height: 34,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: [
                                _puceFiltre(null, tr('Tous ({n})', 'All ({n})', {'n': envies.length})),
                                _puceFiltre(TypeEnvie.vin, tr('Vins ({n})', 'Wines ({n})', {'n': nbVins})),
                                _puceFiltre(TypeEnvie.domaine, tr('Domaines ({n})', 'Estates ({n})', {'n': nbDom})),
                                _puceFiltre(
                                  TypeEnvie.appellation,
                                  tr('Appellations ({n})', 'Appellations ({n})', {'n': nbApp}),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            for (final e in actives) _tuile(context, ref, e, theme),
                            if (achetees.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                tr('Déjà goûtés / achetés ({n})', 'Already tried / bought ({n})', {'n': achetees.length}),
                                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: 6),
                              for (final e in achetees) _tuile(context, ref, e, theme),
                            ],
                          ],
                        ),
                      ),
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

  Widget _puceFiltre(TypeEnvie? type, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: ValueKey('envies-filtre-${type?.cleSql ?? 'tous'}'),
        visualDensity: VisualDensity.compact,
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: _filtreType == type,
        onSelected: (_) => setState(() => _filtreType = type),
      ),
    );
  }

  Widget _tuile(BuildContext context, WidgetRef ref, EnvieVin e, ThemeData theme) {
    final sous = [
      if (e.typeEnvie == TypeEnvie.vin && (e.producteur ?? '').isNotEmpty) e.producteur!,
      if ((e.region ?? '').isNotEmpty) e.region!,
      if ((e.pays ?? '').isNotEmpty && !(e.region ?? '').contains(e.pays!)) e.pays!,
      if (e.prixCible != null) CurrencyHelper.formatPrice(e.prixCible!, currency: e.devise, decimals: 0),
      e.libelleSource,
    ].join(' · ');

    final peutOuvrirCarnet = e.typeEnvie == TypeEnvie.domaine || e.typeEnvie == TypeEnvie.appellation;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => peutOuvrirCarnet ? _ouvrirCarnetSiDisponible(context, e) : _ouvrirLaFiche(context, e),
        leading: Icon(
          _iconeType(e),
          color: e.estAchete ? Colors.green : _or,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                e.titreAffiche,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  decoration: e.estAchete ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            if (e.typeEnvie != TypeEnvie.vin) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: _or.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _or.withValues(alpha: 0.45)),
                ),
                child: Text(
                  e.typeEnvie.libelleCourt,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: accentLisible(context, _or)),
                ),
              ),
            ],
          ],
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
              key: Key('envie_partager_${e.id}'),
              visualDensity: VisualDensity.compact,
              tooltip: tr('Partager avec un ami', 'Share with a friend'),
              icon: const Icon(Icons.share_outlined, size: 19),
              onPressed: () => PartagerVinSheet.montrer(
                context,
                ref,
                vin: VinPartage(
                  nom: e.nomLibre,
                  producteur: e.producteur,
                  millesime: e.millesime,
                  type: VinPartage.normaliserType(e.couleur),
                  region: e.region,
                  message: e.note,
                  prixEstime: e.prixCible,
                  devise: e.devise,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: e.estAchete ? tr('Remettre en envie', 'Move back to wishlist') : tr('Marquer goûté / acheté', 'Mark tried / bought'),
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
              visualDensity: VisualDensity.compact,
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
