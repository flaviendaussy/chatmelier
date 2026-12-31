import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../menu_scan/data/degustation_en_cours.dart';
import '../../menu_scan/domain/carte_de_la_cave.dart';
import '../../menu_scan/domain/comptoir.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../menu_scan/presentation/comptoir_screen.dart';
import '../domain/bottle.dart';
import 'choisir_ensemble.dart';

/// Déguster à plusieurs (31/12) : ses bouteilles sur la table, chacun note sur son téléphone sans voir les notes des
/// autres, puis l'hôte révèle tout d'un coup.
///
/// C'est le comptoir à plusieurs du bar à vins ([ComptoirScreen]), ouvert depuis sa cave : même code, même QR, même page
/// pour ceux qui n'ont pas l'app.
class DegusterAPlusieurs {
  DegusterAPlusieurs._();

  /// Au-delà, ce n'est plus une dégustation, et le QR mène à une liste.
  static const maxVins = 8;

  static Future<void> ouvrir(
    BuildContext context,
    WidgetRef ref, {
    required List<Bottle> bouteilles,
    required String nomDeLaCave,
  }) async {
    final messager = ScaffoldMessenger.of(context);
    // Au-dessus des onglets : en toucher un fermerait la dégustation.
    final navigateur = Navigator.of(context, rootNavigator: true);
    final enCours = await DegustationEnCours.lire();
    if (!context.mounted) return;
    if (enCours != null) {
      final reprendre = await _demanderSiOnReprend(context, enCours);
      if (reprendre == null || !context.mounted) return;
      if (reprendre) {
        await navigateur.push(MaterialPageRoute(builder: (_) => ComptoirScreen(ardoise: enCours.carte, reprise: enCours)));
        return;
      }
    }
    final carte = CarteDeLaCave.depuis(bouteilles, nom: await ChoisirEnsemble.nomDeLaTable(ref, nomDeLaCave));
    if (!context.mounted) return;
    if (carte.wines.isEmpty) {
      messager.showSnackBar(SnackBar(
        content: Text(tr('Aucune bouteille de vin en stock dans cette cave.', 'No bottle of wine in stock in this cellar.')),
      ));
      return;
    }
    final vins = await ChoixDesVinsSheet.demander(context, carte.wines);
    if (vins == null || vins.isEmpty) return;
    Usage.trace('deguster_a_plusieurs');
    await navigateur.push(MaterialPageRoute(builder: (_) => ComptoirScreen(ardoise: carteDeLaDegustation(carte, vins))));
  }

  static Future<bool?> _demanderSiOnReprend(BuildContext context, DegustationEnCours enCours) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Reprendre la dégustation ?', 'Resume the tasting?')),
          content: Text(tr('Elle est encore ouverte, code {code} : {vins}.', 'It is still open, code {code}: {vins}.', {
            'code': enCours.code,
            'vins': [for (final v in enCours.carte.wines) '${v.name}${v.vintage == null ? '' : ' ${v.vintage}'}'].join(', '),
          })),
          actions: [
            TextButton(
              key: const ValueKey('nouvelle-degustation'),
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('En ouvrir une autre', 'Open a new one')),
            ),
            FilledButton(
              key: const ValueKey('reprendre-la-degustation'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Reprendre', 'Resume')),
            ),
          ],
        ),
      );

  /// Les vins choisis, présentés comme un comptoir dont les notes se cachent. Une dégustation neuve à chaque fois.
  static ScannedMenu carteDeLaDegustation(ScannedMenu cave, List<MenuWine> vins, {DateTime? le}) {
    final quand = le ?? DateTime.now();
    return ScannedMenu(
      id: 'degustation_${quand.millisecondsSinceEpoch}',
      restaurantName: cave.restaurantName,
      scannedAt: quand,
      pagePhotoPaths: const [],
      wines: vins,
      ardoise: true,
      cave: true,
      notesCachees: true,
    );
  }
}

/// « Quels vins dégustez-vous ? » : les bouteilles de la cave, à cocher.
class ChoixDesVinsSheet extends StatefulWidget {
  final List<MenuWine> vins;
  const ChoixDesVinsSheet({super.key, required this.vins});

  static Future<List<MenuWine>?> demander(BuildContext context, List<MenuWine> vins) => showModalBottomSheet<List<MenuWine>>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => ChoixDesVinsSheet(vins: vins),
      );

  @override
  State<ChoixDesVinsSheet> createState() => _ChoixDesVinsSheetState();
}

class _ChoixDesVinsSheetState extends State<ChoixDesVinsSheet> {
  /// Dans l'ordre où on les coche : c'est l'ordre où on les goûtera.
  final List<MenuWine> _choisis = [];
  String _recherche = '';

  static IconData _icone(MenuWine v) => v.isSparkling ? Icons.bubble_chart_outlined : Icons.wine_bar_rounded;

  static Color _couleur(MenuWine v) => v.isSparkling
      ? const Color(0xFFD4AF37)
      : v.isRose
          ? const Color(0xFFE58FA0)
          : v.isWhite
              ? const Color(0xFFD9C36A)
              : const Color(0xFFA12B4E);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _recherche.trim().toLowerCase();
    final visibles = [
      for (final v in widget.vins)
        if (q.isEmpty || '${v.name} ${v.producer} ${v.appellation ?? ''} ${v.vintage ?? ''}'.toLowerCase().contains(q)) v,
    ];
    final plein = _choisis.length >= DegusterAPlusieurs.maxVins;
    return FractionallySizedBox(
      heightFactor: 0.9,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Quels vins dégustez-vous ?', 'Which wines are you tasting?'),
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    tr('Chacun note sur son téléphone, sans voir les notes des autres. Vous les révélez à la fin. {n} vins au plus.',
                        'Everyone rates on their phone without seeing the others\' ratings. You reveal them at the end. {n} wines at most.',
                        {'n': DegusterAPlusieurs.maxVins}),
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (widget.vins.length > 10) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('chercher-un-vin'),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: tr('Chercher dans la cave', 'Search the cellar'),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onChanged: (v) => setState(() => _recherche = v),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: visibles.isEmpty
                  ? Center(child: Text(tr('Aucun vin ne correspond.', 'No wine matches.')))
                  : ListView.builder(
                      itemCount: visibles.length,
                      itemBuilder: (context, i) {
                        final v = visibles[i];
                        final rang = _choisis.indexOf(v);
                        return CheckboxListTile(
                          key: ValueKey('vin-${v.id}'),
                          value: rang >= 0,
                          onChanged: rang < 0 && plein
                              ? null
                              : (_) => setState(() => rang >= 0 ? _choisis.removeAt(rang) : _choisis.add(v)),
                          secondary: Icon(_icone(v), color: _couleur(v)),
                          title: Text(BilanDuComptoir.nomDuVin(v), maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: v.producer.trim().isEmpty ? null : Text(v.producer, maxLines: 1, overflow: TextOverflow.ellipsis),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton.icon(
                key: const ValueKey('ouvrir-la-degustation'),
                style: FilledButton.styleFrom(
                  backgroundColor: accentLisible(context, const Color(0xFF8B1E3F)),
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: _choisis.isEmpty ? null : () => Navigator.pop(context, List<MenuWine>.of(_choisis)),
                icon: const Icon(Icons.qr_code_2),
                label: Text(_choisis.length > 1
                    ? tr('Inviter à déguster {n} vins', 'Invite friends to taste {n} wines', {'n': _choisis.length})
                    : tr('Inviter à déguster', 'Invite friends to taste')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
