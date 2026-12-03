import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../utils/langue.dart';

/// Une adresse inconnue de l'app (03/12) : un ancien lien, une fonction retirée. On le dit simplement, et
/// un bouton ramène à l'accueil.
class PageIntrouvable extends StatelessWidget {
  const PageIntrouvable({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/images/logo_transparent_128.png', width: 72, height: 72),
                const SizedBox(height: 18),
                Text(tr('Cette page n\'existe plus', 'This page no longer exists'),
                    textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(tr('Le lien est peut-être ancien. Tout le reste vous attend à l\'accueil.', 'The link may be old. Everything else is waiting for you at home.'),
                    textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 22),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F), minimumSize: const Size(0, 48)),
                  onPressed: () => context.go('/'),
                  child: Text(tr('Retour à l\'accueil', 'Back to home')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
