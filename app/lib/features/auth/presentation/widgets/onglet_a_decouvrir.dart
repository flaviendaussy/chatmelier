import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/cellar_provider.dart';
import '../../../../shared/utils/accent_lisible.dart';
import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/message_derreur.dart';
import '../../../../shared/utils/usage.dart';
import '../../../cellar/domain/bottle.dart';
import '../../../envies/data/envies_repository.dart';
import '../../../envies/domain/envie_vin.dart';
import '../../../journal/domain/tasting_entry.dart';
import '../../../journal/presentation/journal_screen.dart';
import '../../../terroir/domain/fiche_terroir_models.dart';
import '../../../terroir/presentation/carnet_terroir_sheet.dart';
import '../../data/decouverte_terroirs_provider.dart';
import '../../data/palais_v3_provider.dart';
import '../../domain/decouverte_terroirs_service.dart';
import '../../domain/taste_profile.dart';

/// Onglet « À découvrir » du Profil Palais : recommandations locales d'appellations et domaines
/// par pays, avec ponts gustatifs « proche de vos vins » et Mémo Voyage hors-ligne.
///
/// Aucun nouveau graphique (un seul graphe pour le palais : les courbes de goût).
/// Explication claire en texte, et zéro pourcentage sous 3 dégustations notées dans la couleur.
class OngletADecouvrir extends ConsumerStatefulWidget {
  final TasteProfile? palais;
  final String? initialPays;

  const OngletADecouvrir({
    super.key,
    required this.palais,
    this.initialPays,
  });

  @override
  ConsumerState<OngletADecouvrir> createState() => _OngletADecouvrirState();
}

class _OngletADecouvrirState extends ConsumerState<OngletADecouvrir> {
  String? _paysSelectionne;

  /// L'onglet a été dessiné une fois : le premier calcul peut commencer.
  bool _pret = false;
  String? _couleurSelectionnee;
  bool _modePasDeCote = false;
  bool _memoOuvert = true;

  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFD4AF37);
  static const _vert = Color(0xFF2E7D32);

  @override
  void initState() {
    super.initState();
    _paysSelectionne = widget.initialPays;
    Usage.trace('palais_a_decouvrir');
  }

  @override
  void didUpdateWidget(covariant OngletADecouvrir oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialPays != oldWidget.initialPays && widget.initialPays != null) {
      _paysSelectionne = widget.initialPays;
    }
  }

  String _libelleCouleur(String c) => switch (c) {
        'red' => tr('Rouge', 'Red'),
        'white' => tr('Blanc', 'White'),
        'rose' => tr('Rosé', 'Rosé'),
        'sparkling' => tr('Bulles', 'Sparkling'),
        'sweet' => tr('Doux', 'Sweet'),
        'fortified' => tr('Muté', 'Fortified'),
        _ => c,
      };

  Future<void> _ajouterAppellationAuxEnvies(RecommendationTerroir r) async {
    final messager = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(enviesRepositoryProvider).ajouter(
            typeEnvie: TypeEnvie.appellation,
            terroirId: r.fiche.id,
            pays: r.fiche.pays,
            nomLibre: r.fiche.nomOfficiel,
            couleur: r.couleur,
            region: r.fiche.region,
            source: 'decouverte',
            note: r.phrasePont,
          );
      ref.invalidate(enviesProvider);
      messager?.showSnackBar(
        SnackBar(
          content: Text(
            tr('« {a} » ajouté à votre liste d\'envies.', '"{a}" added to your wishlist.', {'a': r.fiche.nomOfficiel}),
          ),
        ),
      );
    } catch (e) {
      messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  Future<void> _ouvrirActionsDomaine(FicheDomaineEmbarquee d, List<EnvieVin> envies) async {
    final dejaEnEnvie = envies.any((e) => !e.estAchete && e.typeEnvie == TypeEnvie.domaine && e.domaineId == d.id);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(d.nomOfficiel, style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(
                '${d.region} · ${d.pays}',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _bordeaux),
                onPressed: () {
                  Navigator.pop(ctx);
                  CarnetTerroirSheet.montrerDomaine(context, d);
                },
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: Text(tr('Ouvrir la fiche du domaine', 'Open estate profile')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: dejaEnEnvie
                    ? null
                    : () async {
                        Navigator.pop(ctx);
                        final messager = ScaffoldMessenger.maybeOf(context);
                        try {
                          await ref.read(enviesRepositoryProvider).ajouter(
                                typeEnvie: TypeEnvie.domaine,
                                domaineId: d.id,
                                pays: d.pays,
                                nomLibre: d.nomOfficiel,
                                producteur: d.nomOfficiel,
                                region: d.region,
                                source: 'decouverte',
                              );
                          ref.invalidate(enviesProvider);
                          messager?.showSnackBar(
                            SnackBar(
                              content: Text(
                                tr('Domaine « {d} » ajouté à vos envies.', 'Estate "{d}" added to your wishlist.',
                                    {'d': d.nomOfficiel}),
                              ),
                            ),
                          );
                        } catch (e) {
                          messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
                        }
                      },
                icon: Icon(dejaEnEnvie ? Icons.bookmark_added : Icons.bookmark_add_outlined, size: 18),
                label: Text(
                  dejaEnEnvie
                      ? tr('Déjà dans votre liste d\'envies', 'Already on your wishlist')
                      : tr('Ajouter ce domaine à mes envies', 'Add this estate to my wishlist'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final modeleV3 = ref.watch(modelePalaisV3Provider);
    final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
    final cave = ref.watch(bouteillesDeMesCavesProvider).valueOrNull ?? const <Bottle>[];
    final envies = ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[];
    final masques = ref.watch(decouvertesMasqueesProvider);

    // Le premier calcul passe en revue cinq cents terroirs : l'onglet s'ouvre d'abord, puis il se remplit. Il
    // semblait bloqué (28/12).
    if (!_pret && !DecouverteTerroirsService.dejaEvalue(widget.palais, modeleV3)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _pret = true);
      });
      return const SizedBox(
        key: ValueKey('decouvrir-en-cours'),
        height: 260,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final resultat = DecouverteTerroirsService.calculer(
      palais: widget.palais,
      modeleV3: modeleV3,
      journal: journal,
      cave: cave,
      envies: envies,
      filtrePays: _paysSelectionne,
      filtreCouleur: _couleurSelectionnee,
      modePasDeCote: _modePasDeCote,
      idsMasques: masques,
    );

    final bord = isDark ? Colors.white.withValues(alpha: 0.12) : Colors.black.withValues(alpha: 0.10);
    final bordeauxLisible = accentLisible(context, _bordeaux);
    final orLisible = accentLisible(context, _or);

    return Column(
      key: const ValueKey('onglet-a-decouvrir'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Barre de pays (idéal en voyage : Portugal, Italie, Espagne, Grèce, Autriche…)
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  key: const ValueKey('decouvrir-pays-tous'),
                  label: Text(tr('Tous les pays', 'All countries'), style: const TextStyle(fontSize: 12)),
                  selected: _paysSelectionne == null,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() => _paysSelectionne = null);
                  },
                ),
              ),
              for (final p in resultat.paysDisponibles)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: ValueKey('decouvrir-pays-${p.pays}'),
                    label: Text(
                      '${p.pays} (${p.nombreAppellations})',
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _paysSelectionne == p.pays,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _paysSelectionne = _paysSelectionne == p.pays ? null : p.pays);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. Filtre couleur + bascule Valeur sûre / Pas de côté
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (code, label) in <(String?, String)>[
              (null, tr('Toutes couleurs', 'All colors')),
              ('red', tr('Rouge', 'Red')),
              ('white', tr('Blanc', 'White')),
              ('rose', tr('Rosé', 'Rosé')),
              ('sparkling', tr('Bulles', 'Sparkling')),
              ('sweet', tr('Doux', 'Sweet')),
            ])
              FilterChip(
                key: ValueKey('decouvrir-couleur-${code ?? 'toutes'}'),
                visualDensity: VisualDensity.compact,
                label: Text(label, style: const TextStyle(fontSize: 11.5)),
                selected: _couleurSelectionnee == code,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  setState(() => _couleurSelectionnee = _couleurSelectionnee == code ? null : code);
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          key: const ValueKey('decouvrir-mode-audace'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment<bool>(
              value: false,
              label: Text(tr('Valeurs sûres', 'Safe bets'), style: const TextStyle(fontSize: 12.5)),
            ),
            ButtonSegment<bool>(
              value: true,
              label: Text(tr('Pas de côté', 'Off the beaten path'), style: const TextStyle(fontSize: 12.5)),
            ),
          ],
          selected: {_modePasDeCote},
          onSelectionChanged: (s) {
            HapticFeedback.selectionClick();
            setState(() => _modePasDeCote = s.first);
          },
        ),
        const SizedBox(height: 12),

        // 3. Garde-fou d'honnêteté : sous 3 vins notés dans la couleur, aucun % n'est affiché.
        if (!resultat.scoresAffichables) ...[
          Container(
            key: const ValueKey('decouvrir-bandeau-honnetete'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _or.withValues(alpha: isDark ? 0.14 : 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _or.withValues(alpha: 0.45)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 18, color: orLisible),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _couleurSelectionnee == null
                        ? tr(
                            'Goûtez et notez encore {n} vin(s) pour afficher un pourcentage d\'affinité fiable. En attendant, voici des terroirs vérifiés à explorer.',
                            'Taste and rate {n} more wine(s) to display a reliable affinity percentage. Meanwhile, here are verified terroirs to explore.',
                            {'n': resultat.degustationsManquantes},
                          )
                        : tr(
                            'Moins de 3 dégustations notées en {c} ({n} manquante(s)) : par honnêteté, aucun pourcentage n\'est affiché.',
                            'Fewer than 3 rated tastings in {c} ({n} more needed): to stay honest, no percentage is displayed.',
                            {'c': _libelleCouleur(_couleurSelectionnee!), 'n': resultat.degustationsManquantes},
                          ),
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.38),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 4. Bandeau Mémo Voyage (repliable) dès qu'un pays précis est sélectionné
        if (resultat.memoVoyage != null) ...[
          _carteMemoVoyage(resultat.memoVoyage!, theme, isDark, orLisible),
          const SizedBox(height: 14),
        ],

        // 5. Liste des recommandations
        if (resultat.recommandations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              tr('Aucun terroir disponible avec ces filtres.', 'No terroirs available for these filters.'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          )
        else
          for (final r in resultat.recommandations)
            _carteRecommandation(r, envies, theme, isDark, bord, bordeauxLisible, orLisible),

        if (masques.isNotEmpty) ...[
          const SizedBox(height: 6),
          Center(
            child: TextButton.icon(
              onPressed: () => ref.read(decouvertesMasqueesProvider.notifier).reinitialiser(),
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: Text(
                tr('Réafficher les {n} terroir(s) masqué(s)', 'Show {n} hidden terroir(s) again', {'n': masques.length}),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _carteMemoVoyage(MemoVoyagePays memo, ThemeData theme, bool isDark, Color orLisible) {
    return Container(
      key: const ValueKey('decouvrir-memo-voyage'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _or.withValues(alpha: isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _or.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _memoOuvert = !_memoOuvert),
            child: Row(
              children: [
                Icon(Icons.flight_takeoff_rounded, size: 17, color: orLisible),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('MÉMO VOYAGE · {p} (hors-ligne)', 'TRAVEL MEMO · {p} (offline)', {'p': memo.pays}).toUpperCase(),
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: orLisible),
                  ),
                ),
                Icon(_memoOuvert ? Icons.expand_less : Icons.expand_more, size: 20, color: orLisible),
              ],
            ),
          ),
          if (_memoOuvert) ...[
            if (memo.cepagesAReperer.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                tr('Cépages locaux à repérer sur une carte :', 'Local grapes to spot on a wine list:'),
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              for (final rep in memo.cepagesAReperer)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    rep.equivalenceFamiliere == null
                        ? '• ${rep.cepage} (${rep.appellationExemple})'
                        : '• ${rep.cepage} (${rep.appellationExemple}) → ${rep.equivalenceFamiliere}',
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                  ),
                ),
            ],
            if (memo.domainesAReperer.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                tr('Domaines vérifiés à guetter sur place :', 'Verified estates to watch for:'),
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                memo.domainesAReperer.map((d) => d.nomOfficiel).join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _carteRecommandation(
    RecommendationTerroir r,
    List<EnvieVin> envies,
    ThemeData theme,
    bool isDark,
    Color bord,
    Color bordeauxLisible,
    Color orLisible,
  ) {
    final vertLisible = accentLisible(context, _vert);
    final scoreColor = (r.score ?? 0) >= 82 ? vertLisible : orLisible;

    return Container(
      key: ValueKey('decouvrir-carte-${r.fiche.id}-${r.couleur}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: bord),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (r.scoreAffiche != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    color: scoreColor.withValues(alpha: isDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scoreColor.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    r.scoreAffiche!,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: scoreColor),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${r.fiche.nomOfficiel} · ${_libelleCouleur(r.couleur)}',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        r.fiche.pays,
                        r.estPasDeCote ? tr('Pas de côté', 'Off the beaten path') : tr('Valeur sûre', 'Safe bet'),
                        if (!r.dejaExplore) tr('Pas encore goûté', 'Not tasted yet'),
                        if (r.libellePole != null && r.libellePole!.isNotEmpty) r.libellePole!,
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: tr('Pas intéressé', 'Not interested'),
                icon: Icon(Icons.close_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
                onPressed: () => ref.read(decouvertesMasqueesProvider.notifier).masquer(r.cleMasquage),
              ),
            ],
          ),

          if (r.phrasePont != null || r.traitsCommuns.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (r.phrasePont != null)
                    Text(
                      r.phrasePont!,
                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, height: 1.35),
                    ),
                  if (r.traitsCommuns.isNotEmpty) ...[
                    if (r.phrasePont != null) const SizedBox(height: 3),
                    Text(
                      r.traitsCommuns.join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (r.cepages.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${tr('Cépages clés', 'Key grapes')} : ${r.cepages.join(', ')}',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],

          if (r.domainesVerifies.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              tr('Domaines vérifiés à guetter :', 'Verified estates to look for:'),
              style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in r.domainesVerifies)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(Icons.villa_outlined, size: 14, color: orLisible),
                    label: Text(d.nomOfficiel, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => _ouvrirActionsDomaine(d, envies),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => CarnetTerroirSheet.montrer(context, vin: r.vinCanonique),
                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                  label: Text(tr('Carnet Terroir', 'Terroir Notebook'), style: const TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: r.estDansEnvies
                    ? OutlinedButton.icon(
                        onPressed: null,
                        icon: Icon(Icons.bookmark_added, size: 16, color: orLisible),
                        label: Text(tr('Dans vos envies', 'On wishlist'), style: const TextStyle(fontSize: 12)),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _bordeaux),
                        onPressed: () => _ajouterAppellationAuxEnvies(r),
                        icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                        label: Text(tr('Ajouter aux envies', 'Add to wishlist'), style: const TextStyle(fontSize: 12)),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
