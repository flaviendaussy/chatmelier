import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/note_sur_dix.dart';

/// Changer sa note après coup (Flavien, 21/11) : la note sur 10, et rien d'autre. Rend la nouvelle, ou nul si
/// on renonce.
class ModifierMaNoteSheet extends StatefulWidget {
  final String vin;
  final double? note;

  const ModifierMaNoteSheet({super.key, required this.vin, this.note});

  static Future<double?> demander(BuildContext context, {required String vin, double? note}) => showModalBottomSheet<double>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => ModifierMaNoteSheet(vin: vin, note: note),
      );

  @override
  State<ModifierMaNoteSheet> createState() => _ModifierMaNoteSheetState();
}

class _ModifierMaNoteSheetState extends State<ModifierMaNoteSheet> {
  static const _bordeaux = Color(0xFF8B1E3F);
  late double? _note = widget.note?.clamp(1, 10).toDouble();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Modifier ma note', 'Change my rating'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(widget.vin, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 18),
            NoteSurDix(note: _note, onNote: (n) => setState(() => _note = n)),
            const SizedBox(height: 10),
            Text(
              tr('Votre palais se met à jour : ce que vous aviez dit du vin reste, seule la note change.',
                  'Your palate updates: what you said about the wine stays, only the rating changes.'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('modifier_ma_note_valider'),
              style: FilledButton.styleFrom(
                  backgroundColor: _bordeaux, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: _note == null ? null : () => Navigator.pop(context, _note),
              child: Text(tr('Enregistrer', 'Save')),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel'))),
          ],
        ),
      ),
    );
  }
}
