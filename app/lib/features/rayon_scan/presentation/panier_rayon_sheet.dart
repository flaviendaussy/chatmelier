import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../menu_scan/presentation/pastille_du_vin.dart';
import '../data/panier_rayon_provider.dart';

/// Feuille « Panier de courses Rayon » :
/// - Affiche toutes les bouteilles retenues pendant la session (Photo, AR, Meuble Virtuel) ;
/// - Total en direct + steppers `- / +` + partage express à un proche ;
/// - **Tout ajouter à ma cave** en un tap avec prix, magasin et apogée préremplis.
class PanierRayonSheet extends ConsumerStatefulWidget {
  final String? nomMagasinInitial;

  const PanierRayonSheet({super.key, this.nomMagasinInitial});

  static Future<void> montrer(BuildContext context, {String? nomMagasinInitial}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => PanierRayonSheet(nomMagasinInitial: nomMagasinInitial),
      );

  @override
  ConsumerState<PanierRayonSheet> createState() => _PanierRayonSheetState();
}

class _PanierRayonSheetState extends ConsumerState<PanierRayonSheet> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);

  late final TextEditingController _magasinCtrl;
  String? _caveChoisieId;
  bool _ajoutEnCours = false;

  @override
  void initState() {
    super.initState();
    _magasinCtrl = TextEditingController(text: widget.nomMagasinInitial ?? '');
  }

  @override
  void dispose() {
    _magasinCtrl.dispose();
    super.dispose();
  }

  List<({String id, String nom})> _extraireCaves(List<Map<String, dynamic>> raw) {
    final res = <({String id, String nom})>[];
    for (final item in raw) {
      final map = item['cellars'];
      final id = (map is Map ? map['id'] : item['cellar_id'])?.toString() ?? '';
      final nom = (map is Map ? map['name'] : item['name'])?.toString().trim() ?? '';
      if (id.isNotEmpty) {
        res.add((id: id, nom: nom.isNotEmpty ? nom : tr('Ma cave', 'My cellar')));
      }
    }
    return res;
  }

  Future<void> _toutAjouterEnCave(List<({String id, String nom})> caves) async {
    final articles = ref.read(panierRayonProvider);
    if (articles.isEmpty || _ajoutEnCours) return;
    final cellarId = _caveChoisieId ??
        ref.read(currentCellarIdProvider) ??
        (caves.isNotEmpty ? caves.first.id : null);
    if (cellarId == null || cellarId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Créez d\'abord une cave pour ajouter ces bouteilles.',
            'Create a cellar first to add these bottles.'))),
      );
      return;
    }

    setState(() => _ajoutEnCours = true);
    final repo = ref.read(cellarRepositoryProvider);
    final magasin = _magasinCtrl.text.trim().isEmpty ? null : _magasinCtrl.text.trim();
    var ajoutees = 0;

    try {
      for (final a in articles) {
        final b = a.bouteille;
        final v = b.vin;
        await repo.addBottle(
          cellarId: cellarId,
          wineName: v.name,
          vintage: v.vintage,
          producer: v.producer.trim().isEmpty ? null : v.producer.trim(),
          wineType: v.wineType,
          country: v.country,
          region: v.region,
          appellation: v.appellation,
          quantity: a.quantite,
          purchasePrice: v.bottlePrice,
          currency: v.devise ?? 'EUR',
          purchaseLocation: magasin ?? a.nomMagasin,
          sourceType: 'rayon_scan',
          foodPairings: v.foodPairings.isNotEmpty ? v.foodPairings : null,
          grapes: b.versScanResult().grapes.isNotEmpty ? b.versScanResult().grapes : null,
          idealDrinkingStart: b.apogee?.debut,
          idealDrinkingEnd: b.apogee?.fin,
          peakDrinkingStart: b.apogee?.picDebut,
          peakDrinkingEnd: b.apogee?.picFin,
        );
        ajoutees += a.quantite;
      }
      notifyCellarChanged(ref, cellarId);
      ref.read(panierRayonProvider.notifier).vider();
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(
            '{n} bouteille(s) ajoutée(s) à votre cave !',
            '{n} bottle(s) added to your cellar!',
            {'n': ajoutees},
          )),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(
            'Impossible d\'ajouter toutes les bouteilles pour le moment.',
            'Couldn\'t add all bottles right now.',
          )),
        ),
      );
    } finally {
      if (mounted) setState(() => _ajoutEnCours = false);
    }
  }

  Future<void> _partager() async {
    final notifier = ref.read(panierRayonProvider.notifier);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    await Share.share(notifier.textePartage(isFr: isFr));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final articles = ref.watch(panierRayonProvider);
    final notifier = ref.read(panierRayonProvider.notifier);
    final cavesAsync = ref.watch(userCellarsProvider);
    final caves = _extraireCaves(cavesAsync.valueOrNull ?? const []);
    final currentId = ref.watch(currentCellarIdProvider);
    final activeCellarId = (_caveChoisieId != null && caves.any((c) => c.id == _caveChoisieId))
        ? _caveChoisieId
        : (caves.any((c) => c.id == currentId) ? currentId : (caves.isNotEmpty ? caves.first.id : null));

    return Container(
      key: const Key('panier_rayon_sheet'),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1720) : const Color(0xFFFAF7F2),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 12, 8),
              child: Row(
                children: [
                  Icon(Icons.shopping_basket_outlined, color: accentLisible(context, _or), size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Panier de courses', 'Shopping basket'),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        if (articles.isNotEmpty)
                          Text(
                            notifier.aDesPrix
                                ? tr(
                                    '{n} bouteille(s) · {total}',
                                    '{n} bottle(s) · {total}',
                                    {
                                      'n': notifier.totalBouteilles,
                                      'total': notifier.formaterMontant(notifier.totalPrix, null, notifier.totalApproche),
                                    },
                                  )
                                : tr(
                                    '{n} bouteille(s) sélectionnée(s)',
                                    '{n} bottle(s) selected',
                                    {'n': notifier.totalBouteilles},
                                  ),
                            style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white70 : Colors.black54),
                          ),
                      ],
                    ),
                  ),
                  if (articles.isNotEmpty)
                    IconButton(
                      tooltip: tr('Vider le panier', 'Clear basket'),
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        notifier.vider();
                      },
                    ),
                  IconButton(
                    tooltip: tr('Fermer', 'Close'),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (articles.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 24),
                child: Column(
                  children: [
                    Icon(Icons.shopping_basket_outlined, size: 42, color: Colors.grey.withValues(alpha: 0.45)),
                    const SizedBox(height: 10),
                    Text(
                      tr(
                        'Votre panier est vide. Appuyez sur « + Panier » sur une bouteille pour préparer vos achats.',
                        'Your basket is empty. Tap “+ Basket” on any bottle to plan your purchase.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: isDark ? Colors.white60 : Colors.black54, fontSize: 13),
                    ),
                  ],
                ),
              )
            else ...[
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  itemCount: articles.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final a = articles[idx];
                    final v = a.bouteille.vin;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF28212D) : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey.withValues(alpha: 0.18)),
                      ),
                      child: Row(
                        children: [
                          pastilleDuVin(v),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                ),
                                Text(
                                  [
                                    if (v.producer.trim().isNotEmpty &&
                                        !v.name.toLowerCase().contains(v.producer.trim().toLowerCase()))
                                      v.producer.trim(),
                                    if ((v.bottlePrice ?? 0) > 0)
                                      notifier.formaterMontant(a.prix, v.devise, a.bouteille.prixApproche),
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white60 : Colors.black54),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            key: Key('panier_moins_$idx'),
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              notifier.changerQuantite(a.id, -1);
                            },
                          ),
                          Text(
                            '${a.quantite}',
                            key: Key('panier_qte_$idx'),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                          IconButton(
                            key: Key('panier_plus_$idx'),
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              notifier.changerQuantite(a.id, 1);
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        if (caves.length >= 2) ...[
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: activeCellarId,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: tr('Cave', 'Cellar'),
                                isDense: true,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              items: [
                                for (final c in caves)
                                  DropdownMenuItem(value: c.id, child: Text(c.nom, overflow: TextOverflow.ellipsis)),
                              ],
                              onChanged: (v) => setState(() => _caveChoisieId = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: TextField(
                            key: const Key('panier_champ_magasin'),
                            controller: _magasinCtrl,
                            decoration: InputDecoration(
                              labelText: tr('Magasin (optionnel)', 'Store (optional)'),
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          key: const Key('panier_partager'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: accentLisible(context, _or),
                            side: BorderSide(color: _or.withValues(alpha: 0.7)),
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: _partager,
                          icon: const Icon(Icons.share_outlined, size: 18),
                          label: Text(tr('Partager', 'Share')),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('panier_tout_ajouter_cave'),
                            style: FilledButton.styleFrom(
                              backgroundColor: _bordeaux,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: _ajoutEnCours ? null : () => _toutAjouterEnCave(caves),
                            icon: _ajoutEnCours
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.inventory_2_outlined, size: 18),
                            label: Text(
                              tr('Tout ajouter ({n})', 'Add all ({n})', {'n': notifier.totalBouteilles}),
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
