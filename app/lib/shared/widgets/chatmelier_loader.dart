import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../utils/langue.dart';

enum ChatmelierLoaderType {
  detective,
  sommelier,
  carte,

  /// Les écrans « pas de réseau » (16/10 : « ceci devrait être la belle animation du
  /// Chatmelier qui déploie la bouteille de vin !! »). Cette animation n'existe pas encore :
  /// le sommelier en tient lieu jusqu'à ce que la vidéo soit générée (prompt dans le plan
  /// V2.5 · P6), puis `loader_reseau_square.webp` prendra sa place ici.
  reseau,
}

/// A premium animated loader featuring the Chatmelier mascot animations:
/// - [detective]: Camel with magnifying glass and wine bottle (for wine scanning, label search, vintage lookup).
/// - [sommelier]: Camel swirling wine glass with golden aroma bubbles (for AI thinking, pairings, cellar analysis).
/// - [carte]: le chameau lit une carte des vins qu'un trait doré balaie (analyse d'une carte
///   de restaurant). Vidéo générée le 29/09 d'après le prompt du plan V2.1, bouclée sur
///   les images 47 à 155, où les deux bouts se ressemblent le plus : pas de fondu, donc
///   pas de double exposition.
class ChatmelierLoader extends StatelessWidget {
  final ChatmelierLoaderType type;
  final double size;
  final String? title;
  final String? subtitle;
  final bool showCardBackground;

  const ChatmelierLoader({
    super.key,
    required this.type,
    this.size = 180,
    this.title,
    this.subtitle,
    this.showCardBackground = false,
  });

  const ChatmelierLoader.detective({
    super.key,
    this.size = 180,
    this.title,
    this.subtitle,
    this.showCardBackground = false,
  }) : type = ChatmelierLoaderType.detective;

  const ChatmelierLoader.sommelier({
    super.key,
    this.size = 180,
    this.title,
    this.subtitle,
    this.showCardBackground = false,
  }) : type = ChatmelierLoaderType.sommelier;

  String get _assetWebp => switch (type) {
        ChatmelierLoaderType.detective => 'assets/animations/loader_detective_square.webp',
        ChatmelierLoaderType.sommelier => 'assets/animations/loader_sommelier_square.webp',
        ChatmelierLoaderType.carte => 'assets/animations/loader_menu_scan_square.webp',
        ChatmelierLoaderType.reseau => 'assets/animations/loader_sommelier_square.webp',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final imageWidget = ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFF1E2226),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: const Color(0xFF8B1E3F).withValues(alpha: 0.35),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF8B1E3F).withValues(alpha: 0.25),
              blurRadius: 20,
              spreadRadius: 2,
            ),
          ],
        ),
        // Les WebP sont animés (vérifié par loader_assets_animated_test).
        // Le repli GIF a été retiré : 11,5 Mo pour un chemin qui ne se déclenchait pas.
        child: Image.asset(
          _assetWebp,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const Center(
            child: Icon(Icons.wine_bar, color: Color(0xFFD4AF37), size: 40),
          ),
        ),
      ),
    );

    final loc = Localizations.maybeLocaleOf(context);
    final appL10n = AppLocalizations.of(context);
    final isFr = appL10n != null ? (loc?.languageCode ?? appL10n.localeName) == 'fr' : Langue.estFr;
    final resolvedTitle = title ??
        switch (type) {
          ChatmelierLoaderType.detective => trSi(isFr, 'Chatmelier examine l\'étiquette...', 'Chatmelier is examining the label...'),
          ChatmelierLoaderType.sommelier => trSi(isFr, 'Chatmelier est en pleine réflexion...', 'Chatmelier is thinking...'),
          _ => null,
        };
    final resolvedSubtitle = subtitle ??
        switch (type) {
          ChatmelierLoaderType.detective => trSi(isFr, 'Identification du cru, cépages et millésime', 'Identifying estate, grapes and vintage'),
          ChatmelierLoaderType.sommelier => trSi(isFr, 'Accords mets-vins & conseils sur-mesure', 'Tailored pairings & sommelier advice'),
          _ => null,
        };

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        imageWidget,
        if (resolvedTitle != null) ...[
          const SizedBox(height: 18),
          Text(
            resolvedTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : const Color(0xFF1E1E1E),
            ),
          ),
        ],
        if (resolvedSubtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            resolvedSubtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
        ],
      ],
    );

    if (!showCardBackground) return content;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF242428) : Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: const Color(0xFFD4AF37).withValues(alpha: 0.3),
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: content,
    );
  }
}
