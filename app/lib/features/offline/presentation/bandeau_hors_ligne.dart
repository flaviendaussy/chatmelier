import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/langue.dart';
import '../data/connectivity_service.dart';
import 'sync_provider.dart';

/// « Hors ligne », dit une fois pour tous les onglets, avec ce qui marche encore.
///
/// Le 22/12, l'app s'ouvrait sans réseau sur des écrans vides et n'en disait rien. La cave, le journal
/// et le profil s'affichent maintenant depuis le téléphone ; ce bandeau dit pourquoi le reste attend.
class AvecBandeauHorsLigne extends ConsumerWidget {
  final Widget child;
  const AvecBandeauHorsLigne({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final horsLigne = !ref.watch(isOnlineProvider);
    // La même forme d'arbre avec et sans bandeau : l'écran du dessous garde son défilement.
    return Column(
      children: [
        if (horsLigne) const _Bandeau() else const SizedBox.shrink(),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: horsLigne, child: child)),
      ],
    );
  }
}

class _Bandeau extends ConsumerWidget {
  const _Bandeau();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final fond = sombre ? const Color(0xFF3A2A12) : const Color(0xFFFFF1D6);
    final encre = sombre ? const Color(0xFFFFE0A8) : const Color(0xFF5C3A00);
    return Material(
      key: const ValueKey('bandeau-hors-ligne'),
      color: fond,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
          child: Row(
            children: [
              Icon(Icons.wifi_off, size: 18, color: encre),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Hors ligne. Ce que vous notez partira au retour du réseau.',
                      'Offline. What you log will be sent once you\'re back online.'),
                  style: TextStyle(fontSize: 12.5, color: encre),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: encre),
                onPressed: () => ref.read(connectivityServiceProvider).checkConnection(),
                child: Text(tr('Réessayer', 'Retry')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
