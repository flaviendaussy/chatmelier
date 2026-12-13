import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/langue.dart';

/// Affiche les suggestions de recherche Google renvoyées par le grounding (conditions Gemini API,
/// lot B 13/12) : uniquement à la personne qui a lancé la vérification en ligne, jamais stockées
/// au catalogue partagé.
class GoogleSearchSuggestionsBar extends StatelessWidget {
  final Object? suggestionsGoogle;

  const GoogleSearchSuggestionsBar({super.key, required this.suggestionsGoogle});

  static List<String> extraireRequetes(Object? raw) {
    if (raw is! Map) return const [];
    final list = raw['requetes'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }

  Future<void> _ouvrirRecherche(String requete) async {
    final uri = Uri.https('www.google.com', '/search', {'q': requete});
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final requetes = extraireRequetes(suggestionsGoogle);
    if (requetes.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bord = isDark ? Colors.white12 : Colors.black12;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF7F5F0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: bord),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.travel_explore_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                tr('Rechercher sur Google', 'Search with Google'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final q in requetes.take(4))
                ActionChip(
                  avatar: const Icon(Icons.search_rounded, size: 15),
                  label: Text(q, style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onPressed: () => _ouvrirRecherche(q),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
