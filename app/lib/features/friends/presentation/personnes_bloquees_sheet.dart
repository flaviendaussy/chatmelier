import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../data/friends_repository.dart';

/// Les personnes bloquées, et de quoi les débloquer (Lot 1.3). On pouvait bloquer quelqu'un, jamais
/// revenir en arrière : il n'était plus nulle part dans l'app.
class PersonnesBloqueesSheet extends ConsumerWidget {
  const PersonnesBloqueesSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => const PersonnesBloqueesSheet(),
      );

  static String _nom(PersonneBloquee p) => p.nom ?? tr('Sans nom', 'No name');

  Future<void> _debloquer(BuildContext context, PersonneBloquee p) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Débloquer {nom} ?', 'Unblock {nom}?', {'nom': _nom(p)})),
        content: Text(tr(
            'Vous pourrez de nouveau vous envoyer des demandes d\'ami. L\'amitié ne revient pas toute seule.',
            'You\'ll be able to send each other friend requests again. The friendship doesn\'t come back by itself.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Débloquer', 'Unblock'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await conteneur.read(friendsRepositoryProvider).debloquer(p.id);
      conteneur.invalidate(personnesBloqueesProvider);
    } catch (e) {
      AppLogger.warning('FRIENDS', 'Déblocage impossible : $e');
      messager.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    Widget phrase(String t) =>
        Padding(padding: const EdgeInsets.all(24), child: Text(t, textAlign: TextAlign.center, style: TextStyle(color: gris)));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Personnes bloquées', 'Blocked people'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ref.watch(personnesBloqueesProvider).when(
                  loading: () => const Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
                  error: (e, _) => phrase(messageDErreur(e)),
                  data: (liste) => liste.isEmpty
                      ? phrase(tr('Vous n\'avez bloqué personne.', 'You haven\'t blocked anyone.'))
                      : Flexible(
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final p in liste)
                                ListTile(
                                  leading: const Icon(Icons.block),
                                  title: Text(_nom(p)),
                                  subtitle: p.depuis == null
                                      ? null
                                      : Text(tr('Depuis le {date}', 'Since {date}',
                                          {'date': DateFormat.yMMMd(Langue.code).format(p.depuis!.toLocal())})),
                                  trailing: TextButton(
                                    onPressed: () => _debloquer(context, p),
                                    child: Text(tr('Débloquer', 'Unblock')),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
