import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/widgets/decor_noel.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/cellar.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../menu_scan/domain/carte_de_la_cave.dart';
import '../../menu_scan/presentation/menu_table_consensus_sheet.dart';
import '../../sommelier/presentation/thermal_aeration_calculator_sheet.dart';
import '../domain/actions_du_sommelier.dart';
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
            child: const ChatmelierSeasonalLogo(
              size: 30,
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

                // Render 1-tap write action chips proposed by Sommelier IA 2.0 ([ACTION: {...}]).
                if (parsed.actions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final act in parsed.actions)
                        ActionChip(
                          avatar: Icon(_iconeAction(act.type), size: 16, color: accentLisible(context, const Color(0xFF8B1E3F))),
                          label: Text(act.label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          onPressed: () => _executerAction(context, act),
                        ),
                    ],
                  ),
                ],

              ],
            ),
          ),
        ],
      ),
    );
  }

  static IconData _iconeAction(String type) => switch (type) {
        'ajouter_envie' => Icons.bookmark_add_outlined,
        'preparer_service' => Icons.thermostat_outlined,
        'ouvrir_table' => Icons.groups_outlined,
        _ => Icons.auto_awesome_outlined,
      };

  static int? _lireEntier(Object? v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static Future<void> _executerAction(BuildContext context, ActionDuSommelier act) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.maybeOf(context);
    if (act.type == 'ajouter_envie') {
      final nom = (act.payload['name'] ?? act.payload['nom'] ?? act.label).toString().trim();
      if (nom.isEmpty) return;
      final producteur = (act.payload['producer'] ?? act.payload['producteur'])?.toString().trim();
      final millesime = _lireEntier(act.payload['vintage'] ?? act.payload['millesime']);
      try {
        final existantes = await conteneur.read(enviesProvider.future).catchError((_) => const <EnvieVin>[]);
        final deja = existantes.any((e) =>
            !e.estAchete &&
            e.nomLibre.trim().toLowerCase() == nom.toLowerCase() &&
            (millesime == null || e.millesime == null || e.millesime == millesime));
        if (deja) {
          messager?.showSnackBar(
            SnackBar(content: Text(tr('Déjà dans votre liste d\'envies.', 'Already in your wishlist.'))),
          );
          return;
        }
        await conteneur.read(enviesRepositoryProvider).ajouter(
              nomLibre: nom,
              producteur: (producteur == null || producteur.isEmpty) ? null : producteur,
              millesime: millesime,
              note: act.payload['note']?.toString(),
              source: 'chat',
            );
        conteneur.invalidate(enviesProvider);
        messager?.showSnackBar(
          SnackBar(content: Text(tr('Ajouté à votre liste d\'envies.', 'Added to your wishlist.'))),
        );
      } catch (e) {
        messager?.showSnackBar(
          SnackBar(content: Text(messageDErreur(e))),
        );
      }
    } else if (act.type == 'preparer_service') {
      Bottle? bouteille;
      Cellar? cave;
      try {
        final bottleId = (act.payload['bottle_id'] ?? act.payload['bottleId'])?.toString().trim();
        final nomCible = (act.payload['wine_name'] ?? act.payload['name'] ?? act.payload['nom'])?.toString().trim().toLowerCase();
        final bouteilles = await conteneur.read(bouteillesDeMesCavesProvider.future).catchError((_) => const <Bottle>[]);
        if (bottleId != null && bottleId.isNotEmpty) {
          bouteille = bouteilles.where((b) => b.id == bottleId).firstOrNull;
        }
        if (bouteille == null && nomCible != null && nomCible.isNotEmpty) {
          bouteille = bouteilles.where((b) => b.wine?.name.toLowerCase().contains(nomCible) == true).firstOrNull;
        }
        if (bouteille != null) {
          final caves = await conteneur.read(userCellarsProvider.future).catchError((_) => const <Map<String, dynamic>>[]);
          for (final item in caves) {
            final cMap = item['cellars'];
            if (cMap is Map && (cMap['id']?.toString() ?? item['cellar_id']?.toString()) == bouteille.cellarId) {
              cave = Cellar.fromJson(Map<String, dynamic>.from(cMap));
              break;
            }
          }
        }
      } catch (_) {}
      if (!context.mounted) return;
      await ThermalAerationCalculatorSheet.show(context, bottle: bouteille, cellar: cave);
    } else if (act.type == 'ouvrir_table') {
      try {
        final bouteilles = await conteneur.read(bouteillesDeMesCavesProvider.future).catchError((_) => const <Bottle>[]);
        final enStock = bouteilles.where((b) => b.status == 'in_stock').toList();
        if (!context.mounted) return;
        if (enStock.isNotEmpty) {
          final carte = CarteDeLaCave.depuis(enStock, nom: tr('Ma cave', 'My cellar'));
          if (carte.wines.isNotEmpty) {
            await MenuTableConsensusSheet.show(context, menu: carte);
            return;
          }
        }
      } catch (_) {}
      if (context.mounted) context.push('/scan/menu');
    }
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

    // 4. Extraire les puces d'action 1-tap ([ACTION: {...}], Cycle 3).
    final avecActions = ActionsDuSommelier.extraire(cleaned);

    return _ParsedContent(
      cleanedText: avecActions.textePropre,
      wineCards: wineCards,
      actions: avecActions.actions,
    );
  }
}

class _ParsedContent {
  final String cleanedText;
  final List<ChatWineCardData> wineCards;
  final List<ActionDuSommelier> actions;
  _ParsedContent({
    required this.cleanedText,
    required this.wineCards,
    this.actions = const [],
  });
}
