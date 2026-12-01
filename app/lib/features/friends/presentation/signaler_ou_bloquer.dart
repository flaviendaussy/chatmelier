import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../data/friends_repository.dart';

/// Signaler ou bloquer quelqu'un (29/10) : ce que l'App Store demande dès que des personnes
/// peuvent se joindre (règle 1.2). Depuis la liste des amis et depuis une demande reçue.
class SignalerOuBloquer {
  SignalerOuBloquer._();

  static const _motifs = ['offensant', 'harcelement', 'usurpation', 'spam', 'autre'];

  static String _libelle(String motif) => switch (motif) {
        'offensant' => tr('Contenu offensant', 'Offensive content'),
        'harcelement' => tr('Harcèlement', 'Harassment'),
        'usurpation' => tr('Se fait passer pour quelqu\'un', 'Impersonation'),
        'spam' => tr('Indésirable', 'Spam'),
        _ => tr('Autre chose', 'Something else'),
      };

  /// Signaler [nom], et le bloquer dans la foulée si on le souhaite (coché d'office).
  static Future<void> signaler(BuildContext context, {required String cible, required String nom}) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.of(context);
    final choix = await showDialog<_Signalement>(context: context, builder: (_) => _DialogueDeSignalement(nom: nom));
    if (choix == null) return;
    final (:motif, :detail, :aussiBloquer) = choix;
    Usage.trace('signaler');
    try {
      final depot = conteneur.read(friendsRepositoryProvider);
      await depot.signaler(cible: cible, motif: motif, detail: detail);
      if (aussiBloquer) {
        await depot.bloquer(cible);
        conteneur.invalidate(friendsListProvider);
        conteneur.invalidate(pendingIncomingRequestsProvider);
        conteneur.invalidate(userNotificationsProvider);
      }
      messager.showSnackBar(SnackBar(
        content: Text(aussiBloquer
            ? tr('Merci : signalé, et bloqué.', 'Thank you: reported, and blocked.')
            : tr('Merci : nous allons regarder.', 'Thank you: we\'ll look into it.')),
      ));
    } catch (e) {
      AppLogger.warning('FRIENDS', 'Signalement non envoyé : $e');
      messager.showSnackBar(SnackBar(content: Text(tr('Le signalement n\'est pas parti : réessayez.', 'The report didn\'t go through: try again.'))));
    }
  }

  /// Bloquer [nom], après confirmation.
  static Future<void> bloquer(BuildContext context, {required String cible, required String nom}) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Bloquer {nom} ?', 'Block {nom}?', {'nom': nom})),
        content: Text(tr(
            '{nom} disparaît de vos amis et ne pourra plus vous envoyer de demande. Rien ne le lui dira.',
            '{nom} leaves your friends and won\'t be able to send you requests. They won\'t be told.',
            {'nom': nom})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler', 'Cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Bloquer', 'Block'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    Usage.trace('bloquer');
    try {
      await conteneur.read(friendsRepositoryProvider).bloquer(cible);
      conteneur.invalidate(friendsListProvider);
      conteneur.invalidate(pendingIncomingRequestsProvider);
      conteneur.invalidate(userNotificationsProvider);
      messager.showSnackBar(SnackBar(content: Text(tr('{nom} est bloqué.', '{nom} is blocked.', {'nom': nom}))));
    } catch (e) {
      AppLogger.warning('FRIENDS', 'Blocage impossible : $e');
      messager.showSnackBar(SnackBar(content: Text(tr('Le blocage n\'a pas abouti : réessayez.', 'Blocking didn\'t work: try again.'))));
    }
  }
}

typedef _Signalement = ({String motif, String detail, bool aussiBloquer});

/// Le dialogue garde son champ de texte jusqu'à la fin de sa fermeture.
class _DialogueDeSignalement extends StatefulWidget {
  const _DialogueDeSignalement({required this.nom});

  final String nom;

  @override
  State<_DialogueDeSignalement> createState() => _DialogueDeSignalementState();
}

class _DialogueDeSignalementState extends State<_DialogueDeSignalement> {
  final _detail = TextEditingController();
  var _motif = 'offensant';
  var _aussiBloquer = true;

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nom = widget.nom;
    return AlertDialog(
      title: Text(tr('Signaler {nom}', 'Report {nom}', {'nom': nom})),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RadioGroup<String>(
              groupValue: _motif,
              onChanged: (v) => setState(() => _motif = v ?? _motif),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final m in SignalerOuBloquer._motifs)
                    RadioListTile<String>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: m,
                      title: Text(SignalerOuBloquer._libelle(m)),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _detail,
              maxLength: 1000,
              maxLines: 3,
              decoration: InputDecoration(hintText: tr('Ce qui s\'est passé (facultatif)', 'What happened (optional)')),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _aussiBloquer,
              title: Text(tr('Bloquer aussi {nom}', 'Also block {nom}', {'nom': nom})),
              onChanged: (v) => setState(() => _aussiBloquer = v ?? _aussiBloquer),
            ),
            Text(
              tr('Nous lisons chaque signalement et y répondons sous vingt-quatre heures.',
                  'We read every report and act on it within twenty-four hours.'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel'))),
        FilledButton(
          onPressed: () => Navigator.pop<_Signalement>(
              context, (motif: _motif, detail: _detail.text, aussiBloquer: _aussiBloquer)),
          child: Text(tr('Signaler', 'Report')),
        ),
      ],
    );
  }
}
