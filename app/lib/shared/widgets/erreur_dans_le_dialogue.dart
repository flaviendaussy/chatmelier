import 'package:flutter/material.dart';

/// Une erreur, là où on la lit : en tête du dialogue, qui défile jusqu'à elle.
class ErreurDansLeDialogue extends StatelessWidget {
  final String texte;

  const ErreurDansLeDialogue(this.texte, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.errorContainer, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 18, color: c.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(child: Text(texte, style: TextStyle(color: c.onErrorContainer, fontSize: 13.5))),
          ],
        ),
      ),
    );
  }
}
