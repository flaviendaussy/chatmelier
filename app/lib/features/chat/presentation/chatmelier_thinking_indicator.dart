import 'package:flutter/material.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/chatmelier_waiting_stage.dart';

class ChatmelierThinkingIndicator extends StatefulWidget {
  const ChatmelierThinkingIndicator({super.key});

  @override
  State<ChatmelierThinkingIndicator> createState() => _ChatmelierThinkingIndicatorState();
}

class _ChatmelierThinkingIndicatorState extends State<ChatmelierThinkingIndicator> {
  static const _phrasesDeReflexion = [
    Phrase('Chatmelier explore les recoins de votre cave...', 'Chatmelier is exploring your cellar shelves...'),
    Phrase('Chatmelier consulte ses grimoires œnologiques...', 'Chatmelier is consulting oenological archives...'),
    Phrase('Chatmelier réfléchit aux meilleurs accords mets-vins...', 'Chatmelier is pondering the finest food pairings...'),
    Phrase('Chatmelier analyse les terroirs et les millésimes...', 'Chatmelier is analyzing terroirs and vintages...'),
    Phrase('Chatmelier prépare votre recommandation sur-mesure...', 'Chatmelier is crafting your tailored recommendation...'),
    Phrase('Chatmelier affine ses conseils de service et carafage...', 'Chatmelier is refining decanting & service advice...'),
  ];


  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    // L'attente commune (03/12) : le sommelier qui travaille, ses phrases, la barre et les points dorés.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 360),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF22252B) : Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.35), width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ChatmelierWaitingStage(mascotte: Mascotte.sommelier, phrases: _phrasesDeReflexion),
              const SizedBox(height: 6),
              Text(
                trSi(isFr, 'Sommelier en réflexion', 'Sommelier reflecting...'),
                style: theme.textTheme.labelSmall?.copyWith(color: const Color(0xFFD4AF37), fontStyle: FontStyle.italic),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
