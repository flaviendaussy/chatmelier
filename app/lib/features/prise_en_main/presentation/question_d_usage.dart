import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../domain/usage_de_l_app.dart';

/// La question rapide d'usage (03/12) : une seule, trois réponses, un geste. Refermer sans répondre
/// vaut « Les deux » : on ne la repose pas.
class QuestionDUsage extends StatelessWidget {
  const QuestionDUsage({super.key});

  static Future<UsageDeLApp> poser(BuildContext context) async {
    final r = await showModalBottomSheet<UsageDeLApp>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const QuestionDUsage(),
    );
    return r ?? UsageDeLApp.lesDeux;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget choix(UsageDeLApp u, String emoji, String titre, String detail) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              key: ValueKey('usage-${u.code}'),
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.of(context).pop(u),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Text(emoji, style: const TextStyle(fontSize: 28)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(titre, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text(detail, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Qu\'est-ce qui vous amène ?', 'What brings you here?'),
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(tr('Pour vous ouvrir le bon écran. Tout reste à portée de main.', 'So we open the right screen for you. Everything stays within reach.'),
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            choix(UsageDeLApp.cave, '🏠', tr('J\'ai une cave', 'I have a cellar'),
                tr('Suivre mes bouteilles, les ouvrir au bon moment', 'Keep track of my bottles, open them at the right time')),
            choix(UsageDeLApp.dehors, '🍽️', tr('Surtout resto & achats', 'Mostly eating out & shopping'),
                tr('Choisir sur une carte, vérifier une bouteille en magasin', 'Choose from a wine list, check a bottle in the shop')),
            choix(UsageDeLApp.lesDeux, '🍷', tr('Les deux', 'Both'),
                tr('La cave à la maison, la carte au restaurant', 'The cellar at home, the wine list when eating out')),
          ],
        ),
      ),
    );
  }
}
