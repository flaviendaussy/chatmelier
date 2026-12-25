import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../shared/providers/cellar_provider.dart';
import '../../../../shared/utils/accent_lisible.dart';
import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/message_derreur.dart';
import '../../domain/bottle.dart';
import '../../domain/import_de_cave.dart';
import '../../domain/liste_de_cave.dart';
import 'mots_de_l_import.dart';

/// Les imports déjà faits dans cette cave, et de quoi en retirer un d'un geste (24/12).
class ImportsPrecedents extends ConsumerStatefulWidget {
  final String cellarId;

  /// Ceux qui n'ont pas su lire les noms, à retirer avant de recommencer ; sinon les autres.
  final bool rates;

  const ImportsPrecedents({super.key, required this.cellarId, required this.rates});

  @override
  ConsumerState<ImportsPrecedents> createState() => _ImportsPrecedentsState();
}

class _ImportsPrecedentsState extends ConsumerState<ImportsPrecedents> {
  ImportPasse? _enCours;

  static String _quand(DateTime le) {
    final d = le.toLocal();
    return tr('{jour} à {heure}', '{jour} at {heure}',
        {'jour': DateFormat.MMMMd(Langue.code).format(d), 'heure': DateFormat.Hm(Langue.code).format(d)});
  }

  Future<void> _retirer(ImportPasse import) async {
    final cave = await caveOuRanger(ref, widget.cellarId);
    if (cave == null || !mounted) return;
    final accord = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Retirer {n} ?', 'Remove {n}?', {'n': MotsDeLImport.bouteilles(import.nombre)})),
        content: Text(tr('Elles sont entrées ensemble dans votre cave, le {quand}. Elles seront effacées pour de bon ; le reste de la cave ne bouge pas.',
            'They went into your cellar together, on {quand}. They will be erased for good; the rest of the cellar doesn\'t change.', {'quand': _quand(import.le)})),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Annuler', 'Cancel'))),
          FilledButton(
            key: const ValueKey('confirmer-le-retrait'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Retirer', 'Remove')),
          ),
        ],
      ),
    );
    if (accord != true || !mounted) return;
    setState(() => _enCours = import);
    final messager = ScaffoldMessenger.of(context);
    try {
      final retirees = await ref.read(cellarRepositoryProvider).retirerUnLot(cave, [for (final b in import.bouteilles) b.id]);
      final n = import.bouteilles.where((b) => retirees.contains(b.id)).fold(0, (s, b) => s + b.quantity);
      messager.showSnackBar(SnackBar(content: Text(tr('{n} retirées de votre cave.', '{n} removed from your cellar.', {'n': MotsDeLImport.bouteilles(n)}))));
    } catch (e) {
      messager.showSnackBar(SnackBar(content: Text(tr('Elles n\'ont pas pu être retirées : {e}', 'They couldn\'t be removed: {e}', {'e': messageDErreur(e)}))));
    } finally {
      if (mounted) {
        setState(() => _enCours = null);
        notifyCellarChanged(ref, cave);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cave = widget.cellarId.isEmpty ? null : widget.cellarId;
    final bouteilles = ref.watch(bottlesProvider(cave)).valueOrNull ?? const <Bottle>[];
    final imports = [for (final i in ImportPasse.trouver(bouteilles)) if (i.rate == widget.rates) i].take(3);
    if (imports.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.rates)
          for (final i in imports) _rate(theme, i)
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 0),
            child: Text(tr('Imports précédents', 'Previous imports'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
          ),
          for (final i in imports)
            ListTile(
              contentPadding: const EdgeInsetsDirectional.only(start: 4),
              dense: true,
              title: Text(MotsDeLImport.bouteilles(i.nombre)),
              subtitle: Text(_quand(i.le)),
              trailing: _bouton(i, tr('Retirer', 'Remove')),
            ),
        ],
      ],
    );
  }

  Widget _bouton(ImportPasse i, String texte, {bool plein = false}) {
    if (_enCours != null) {
      return identical(_enCours, i) || _enCours!.le == i.le
          ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
          : const SizedBox.shrink();
    }
    final cle = ValueKey('retirer-${i.le.toIso8601String()}');
    return plein
        ? FilledButton(
            key: cle,
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
            onPressed: () => _retirer(i),
            child: Text(texte),
          )
        : TextButton(key: cle, onPressed: () => _retirer(i), child: Text(texte));
  }

  Widget _rate(ThemeData theme, ImportPasse i) {
    final accent = accentLisible(context, const Color(0xFFB26A00));
    final sansNom = i.bouteilles.where((b) => ListeDeCave.sansNom(b.wine?.name)).fold(0, (s, b) => s + b.quantity);
    return Container(
      margin: const EdgeInsets.only(bottom: 28),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('L\'import du {quand} a mal lu votre liste', 'The import on {quand} misread your list', {'quand': _quand(i.le)}),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            tr('Il a laissé {n} dans votre cave, dont {x} sans vrai nom. L\'app sait maintenant lire ces fichiers : retirez-les, puis importez à nouveau votre liste.',
                'It left {n} in your cellar, {x} of them without a real name. The app can now read these files: remove them, then import your list again.',
                {'n': MotsDeLImport.bouteilles(i.nombre), 'x': MotsDeLImport.nombre(sansNom)}),
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 12),
          _bouton(i, tr('Retirer ces {n}', 'Remove these {n}', {'n': MotsDeLImport.bouteilles(i.nombre)}), plein: true),
        ],
      ),
    );
  }
}
