import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/langue.dart';
import '../domain/moteur_accords_plats.dart';

/// Feuille de choix d'un plat (partagée Photo, Loupe AR et Meuble Virtuel) :
/// - Charge le dictionnaire complet de 3 000+ plats (`assets/data/accords_plats.json`) ;
/// - Autocomplétion instantanée au fil de la frappe (ex. « fond » → Fondue savoyarde, moitié-moitié…) ;
/// - Si le plat saisi est vraiment absent de la base locale, propose/résout automatiquement via
///   le cache partagé Supabase + repli IA léger (`taches-ia`, `profil_plat`) avant de fermer.
class FeuilleChoixPlatRayon extends ConsumerStatefulWidget {
  final String? platInitial;
  final bool isFr;

  const FeuilleChoixPlatRayon({
    super.key,
    required this.platInitial,
    required this.isFr,
  });

  static Future<String?> ouvrir(
    BuildContext context, {
    required String? platInitial,
    required bool isFr,
  }) =>
      showModalBottomSheet<String?>(
        context: context,
        isScrollControlled: true,
        builder: (_) => FeuilleChoixPlatRayon(platInitial: platInitial, isFr: isFr),
      );

  @override
  ConsumerState<FeuilleChoixPlatRayon> createState() => _FeuilleChoixPlatRayonState();
}

class _FeuilleChoixPlatRayonState extends ConsumerState<FeuilleChoixPlatRayon> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.platInitial ?? '');
  bool _resolutionIa = false;

  @override
  void initState() {
    super.initState();
    MoteurAccordsPlats.charger().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _valider(String texte) async {
    final propre = texte.trim();
    if (propre.isEmpty) {
      Navigator.pop(context, '');
      return;
    }
    if (MoteurAccordsPlats.resoudreLocalement(propre) != null) {
      Navigator.pop(context, propre);
      return;
    }
    // Plat vraiment inédit -> vérification cache Supabase puis profilage IA léger.
    setState(() => _resolutionIa = true);
    try {
      final client = ref.read(supabaseProvider);
      await MoteurAccordsPlats.resoudreAvecRepliIa(
        propre,
        client: client,
        ia: FonctionsIa(client),
        isFr: widget.isFr,
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() => _resolutionIa = false);
    Navigator.pop(context, propre);
  }

  @override
  Widget build(BuildContext context) {
    final requete = _ctrl.text;
    final suggestions = MoteurAccordsPlats.rechercherSuggestions(requete, isFr: widget.isFr, limite: 10);
    final reconnuLocal = requete.trim().isEmpty || MoteurAccordsPlats.resoudreLocalement(requete) != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Quel plat ce soir ?', 'What\'s for dinner?'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '${MoteurAccordsPlats.nombreDePlats}+ ${tr('plats', 'dishes')}',
                style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('champ_plat_rayon'),
            controller: _ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            onSubmitted: _valider,
            decoration: InputDecoration(
              hintText: tr('Fondue savoyarde, magret, sushi, curry…', 'Cheese fondue, steak, sushi, curry…'),
              prefixIcon: const Icon(Icons.restaurant_menu_rounded, size: 19),
              suffixIcon: _ctrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _ctrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          if (suggestions.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in suggestions)
                  ActionChip(
                    label: Text(s, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: _resolutionIa ? null : () => _valider(s),
                  ),
              ],
            )
          else if (!reconnuLocal)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                tr(
                  'Plat personnalisé : le sommelier IA analysera son profil d\'accord à la validation.',
                  'Custom dish: the AI sommelier will analyze its pairing profile when you apply.',
                ),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if ((widget.platInitial ?? '').isNotEmpty)
                TextButton(
                  onPressed: _resolutionIa ? null : () => Navigator.pop(context, ''),
                  child: Text(tr('Effacer', 'Clear')),
                ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('valider_plat_rayon'),
                onPressed: _resolutionIa ? null : () => _valider(_ctrl.text),
                child: _resolutionIa
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(tr('Appliquer', 'Apply')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
