import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'chat_wine_card.dart';

class ChatBubble extends StatelessWidget {
  final bool isUser;
  final String text;

  const ChatBubble({super.key, required this.isUser, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Le gras : doré sur fond sombre, bordeaux sur fond clair, où le doré ne se lisait pas.
    final accent = theme.brightness == Brightness.dark ? const Color(0xFFE2C480) : const Color(0xFF8B1E3F);

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
          decoration: BoxDecoration(
            color: const Color(0xFF8B1E3F),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(4),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            text,
            style: const TextStyle(color: Colors.white, height: 1.35, fontSize: 14),
          ),
        ),
      );
    }

    // AI message with Chatmelier Mascot Avatar, Markdown formatting & Wine Cards
    final parsed = _parseMessage(text);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              shape: BoxShape.circle,
              border: Border.all(
                color: const Color(0xFF8B1E3F).withValues(alpha: 0.4),
                width: 1.2,
              ),
            ),
            child: Image.asset(
              'assets/images/logo_transparent_64.png',
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(4),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                    ),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.2),
                    ),
                  ),
                  child: MarkdownBody(
                    data: parsed.cleanedText,
                    selectable: true,
                    styleSheet: MarkdownStyleSheet(
                      p: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.45,
                        fontSize: 14,
                      ),
                      strong: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: accent,
                        fontSize: 14,
                      ),
                      em: theme.textTheme.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                        fontSize: 14,
                      ),
                      h1: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                      h2: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                      h3: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                      listBullet: theme.textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFFD4AF37),
                        fontWeight: FontWeight.bold,
                      ),
                      listIndent: 20,
                      blockquote: theme.textTheme.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      blockquoteDecoration: BoxDecoration(
                        color: const Color(0xFF8B1E3F).withValues(alpha: 0.1),
                        border: const Border(
                          left: BorderSide(color: Color(0xFF8B1E3F), width: 3),
                        ),
                      ),
                      blockquotePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    ),
                  ),
                ),

                // Render Wine Cards if any detected
                if (parsed.wineCards.isNotEmpty)
                  ...parsed.wineCards.map((card) => ChatWineCard(data: card)),

              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Les cartes de vin d'un message, telles que la bulle les affiche.
  static List<ChatWineCardData> cartesDe(String raw) => _parseMessage(raw).wineCards;

  static _ParsedContent _parseMessage(String raw) {
    final List<ChatWineCardData> wineCards = [];

    Map<String, dynamic>? tryParseCardJson(String rawJson) {
      var s = rawJson.trim();
      if (s.startsWith('```json')) {
        s = s.substring(7);
      } else if (s.startsWith('```')) {
        s = s.substring(3);
      }
      if (s.endsWith('```')) {
        s = s.substring(0, s.length - 3);
      }
      s = s.trim();
      s = s.replaceAll('“', '"').replaceAll('”', '"').replaceAll('‘', "'").replaceAll('’', "'");
      s = s.replaceAll(RegExp(r',\s*\}'), '}').replaceAll(RegExp(r',\s*\]'), ']');
      try {
        return jsonDecode(s) as Map<String, dynamic>;
      } catch (_) {
        final start = s.indexOf('{');
        final end = s.lastIndexOf('}');
        if (start != -1 && end != -1 && end > start) {
          try {
            var sub = s.substring(start, end + 1);
            sub = sub.replaceAll(RegExp(r',\s*\}'), '}').replaceAll(RegExp(r',\s*\]'), ']');
            return jsonDecode(sub) as Map<String, dynamic>;
          } catch (_) {}
        }
      }
      return null;
    }

    // 1. Wine Cards
    final wineCardRegex = RegExp(r'\[WINE_CARD:\s*(\{.*?\}|```(?:json)?\s*\{.*?\}\s*```)\s*\]', dotAll: true);
    var cleaned = raw.replaceAllMapped(wineCardRegex, (match) {
      final jsonStr = match.group(1);
      if (jsonStr != null) {
        final map = tryParseCardJson(jsonStr);
        if (map != null) {
          wineCards.add(ChatWineCardData.fromJson(map));
        }
      }
      return '';
    });

    // 2. Balises cocktail : uniquement retirées du texte affiché.
    //    Les cocktails ont quitté l'app (fork chatmelier-cocktails), mais un modèle
    //    peut encore en émettre par improvisation — on ne veut pas que la balise
    //    brute apparaisse à l'écran.
    cleaned = cleaned.replaceAll(
      RegExp(r'\[COCKTAIL_CARD:\s*(?:\{.*?\}|```(?:json)?\s*\{.*?\}\s*```)\s*\]', dotAll: true),
      '',
    );

    // 3. Clean any partial/malformed card tags or leftovers
    cleaned = cleaned.replaceAll(RegExp(r'\[WINE_CARD:[^\]]*\]?', dotAll: true), '');
    cleaned = cleaned.replaceAll(RegExp(r'\[COCKTAIL_CARD:[^\]]*\]?', dotAll: true), '');

    return _ParsedContent(
      cleanedText: cleaned,
      wineCards: wineCards,
    );
  }
}

class _ParsedContent {
  final String cleanedText;
  final List<ChatWineCardData> wineCards;
  _ParsedContent({
    required this.cleanedText,
    required this.wineCards,
  });
}
