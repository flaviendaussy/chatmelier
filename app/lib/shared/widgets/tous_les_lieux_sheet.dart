import 'package:flutter/material.dart';

import '../services/nearby_places_service.dart';
import '../utils/langue.dart';
import '../utils/sans_accents.dart';

/// Tous les lieux d'alentour, du plus proche au plus loin, avec une recherche (Flavien, 24/10 :
/// « tous les établissements autour de moi » ; la rangée de pastilles n'en montrait que huit).
class TousLesLieuxSheet extends StatefulWidget {
  final List<NearbyPlace> lieux;

  const TousLesLieuxSheet({super.key, required this.lieux});

  static Future<NearbyPlace?> choisir(BuildContext context, List<NearbyPlace> lieux) => showModalBottomSheet<NearbyPlace>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => TousLesLieuxSheet(lieux: lieux),
      );

  @override
  State<TousLesLieuxSheet> createState() => _TousLesLieuxSheetState();
}

class _TousLesLieuxSheetState extends State<TousLesLieuxSheet> {
  String _cherche = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = sansAccents(_cherche.trim().toLowerCase());
    final montres = [
      for (final l in widget.lieux)
        if (q.isEmpty || sansAccents(l.name.toLowerCase()).contains(q)) l,
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(tr('Autour de vous', 'Around you'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              key: const Key('tous_les_lieux_recherche'),
              onChanged: (v) => setState(() => _cherche = v),
              decoration: InputDecoration(
                hintText: tr('Chercher un lieu', 'Search for a place'),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: montres.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr('Aucun lieu de ce nom. Tapez-le à la main.', 'No place by that name. Type it in.'),
                          textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                    ),
                  )
                : ListView.builder(
                    itemCount: montres.length,
                    itemBuilder: (c, i) {
                      final l = montres[i];
                      final d = l.distanceMeters;
                      final detail = [
                        if (d != null) d < 1000 ? '${d.round()} m' : '${(d / 1000).toStringAsFixed(1)} km',
                        if ((l.address ?? '').isNotEmpty) l.address!,
                      ].join(' · ');
                      return ListTile(
                        leading: Text(l.iconEmoji, style: const TextStyle(fontSize: 22)),
                        title: Text(l.name),
                        subtitle: detail.isEmpty ? null : Text(detail),
                        onTap: () => Navigator.pop(c, l),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
