import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/navigator_keys.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../data/etiquettes_en_attente.dart';

/// Les étiquettes photographiées sans réseau : la liste, sa pastille sur l'écran du scan, et l'annonce au retour du
/// réseau.
class EtiquettesEnAttenteSheet extends ConsumerWidget {
  /// Le contexte de l'écran d'où l'on vient : la feuille se ferme avant que la fiche ne s'ouvre.
  final BuildContext parent;
  const EtiquettesEnAttenteSheet._(this.parent);

  static Future<void> montrer(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => EtiquettesEnAttenteSheet._(context),
      );

  /// Ce qui a déjà été annoncé, pour ne pas le redire.
  static final Set<String> _annoncees = {};

  /// Une passe de lecture vient de finir : « 3 étiquettes lues », avec « Voir ».
  static void ecouter(BuildContext context, WidgetRef ref) {
    ref.listen<List<EtiquetteEnAttente>>(etiquettesEnAttenteProvider, (avant, apres) {
      if (apres.any((e) => e.enLecture)) return;
      // Le chargement au démarrage n'est pas une nouvelle : ce qui y est lu l'était déjà.
      if (avant == null || avant.isEmpty) {
        _annoncees.addAll([for (final e in apres) if (e.lueEnFond) e.id]);
        return;
      }
      final neuves = [for (final e in apres) if (e.lueEnFond && !_annoncees.contains(e.id)) e];
      if (neuves.isEmpty) return;
      _annoncees.addAll([for (final e in neuves) e.id]);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(neuves.length > 1
            ? tr('Réseau revenu : {n} étiquettes lues', 'Back online: {n} labels read', {'n': neuves.length})
            : neuves.single.nom == null
                ? tr('Réseau revenu : votre étiquette a été lue', 'Back online: your label has been read')
                : tr('Réseau revenu : {vin}', 'Back online: {vin}', {'vin': neuves.single.nom})),
        duration: const Duration(seconds: 8),
        // Un bandeau qui porte un bouton reste sans fin par défaut (24/12).
        persist: false,
        showCloseIcon: true,
        action: SnackBarAction(
          label: tr('Voir', 'View'),
          onPressed: () {
            final ctx = rootNavigatorKey.currentContext;
            if (ctx != null) unawaited(montrer(ctx));
          },
        ),
      ));
    });
  }

  Future<void> _ouvrir(BuildContext context, WidgetRef ref, EtiquetteEnAttente e) async {
    final routeur = GoRouter.of(parent);
    final navigateur = Navigator.of(context);
    final photo = await ref.read(etiquettesEnAttenteProvider.notifier).octets(e.id);
    if (photo == null) return;
    navigateur.pop();
    Usage.trace('scan_attente_ouverte');
    // La photo déjà lue rouvre sa fiche sans nouvelle lecture (`ScanCacheService`).
    unawaited(routeur.push(e.mode.route, extra: {'path': '', 'bytes': photo, 'depuisLeScan': true}));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etiquettes = ref.watch(etiquettesEnAttenteProvider);
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(tr('Étiquettes gardées', 'Saved labels'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              etiquettes.isEmpty
                  ? tr('Plus rien n\'attend.', 'Nothing left to read.')
                  : tr('Photographiées sans réseau, elles se lisent dès qu\'il revient. Touchez-en une pour ouvrir sa fiche.',
                      'Taken without a connection, they are read as soon as it\'s back. Tap one to open its sheet.'),
              style: TextStyle(fontSize: 12.5, color: gris),
            ),
          ),
          for (final e in etiquettes)
            ListTile(
              key: ValueKey('etiquette-${e.id}'),
              leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 44, height: 56, child: _vignette(ref, e))),
              title: Text(e.lue
                  ? e.nom ?? tr('Vin non reconnu', 'Wine not recognised')
                  : tr('Étiquette à lire', 'Label to read')),
              subtitle: Text([e.mode.libelle, _quand(context, e.prise)].join(' · ')),
              trailing: e.enLecture
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(
                      tooltip: tr('Supprimer cette photo', 'Delete this photo'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => ref.read(etiquettesEnAttenteProvider.notifier).supprimer(e.id),
                    ),
              // Pendant sa lecture, l'ouvrir la paierait deux fois.
              onTap: e.enLecture ? null : () => _ouvrir(context, ref, e),
            ),
        ],
      ),
    );
  }

  static String _quand(BuildContext context, DateTime d) {
    final l = MaterialLocalizations.of(context);
    return '${l.formatShortMonthDay(d)}, ${l.formatTimeOfDay(TimeOfDay.fromDateTime(d), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
  }

  Widget _vignette(WidgetRef ref, EtiquetteEnAttente e) {
    final f = ref.read(etiquettesEnAttenteProvider.notifier).fichier(e.id);
    const vide = ColoredBox(color: Colors.black12, child: Icon(Icons.wine_bar_outlined));
    return f == null ? vide : Image.file(f, fit: BoxFit.cover, cacheWidth: 132, errorBuilder: (_, __, ___) => vide);
  }
}

/// « 2 étiquettes gardées », sur l'écran du scan ; rien quand il n'y en a pas.
class PastilleEtiquettesEnAttente extends ConsumerWidget {
  const PastilleEtiquettesEnAttente({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(etiquettesEnAttenteProvider).length;
    if (n == 0) return const SizedBox.shrink();
    return TextButton.icon(
      key: const ValueKey('etiquettes-gardees'),
      onPressed: () => EtiquettesEnAttenteSheet.montrer(context),
      icon: const Icon(Icons.photo_library_outlined, color: Colors.white, size: 18),
      label: Text(
        n > 1 ? tr('{n} étiquettes gardées', '{n} saved labels', {'n': n}) : tr('1 étiquette gardée', '1 saved label'),
        style: const TextStyle(color: Colors.white, fontSize: 12.5),
      ),
      style: TextButton.styleFrom(
        backgroundColor: Colors.black54,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }
}
