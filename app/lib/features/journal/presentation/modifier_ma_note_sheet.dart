import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../domain/tasting_questionnaire_result.dart';

/// Changer sa note après coup (Flavien, 21/11) : le curseur, les visages, et rien d'autre. Rend
/// la nouvelle note sur 10, ou nul si on renonce.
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
  late double _note = (widget.note ?? 7).clamp(1, 10).toDouble();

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
            Text('${_note.toStringAsFixed(1)} / 10',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: _bordeaux)),
            Slider(
              key: const Key('modifier_ma_note_curseur'),
              value: _note,
              min: 1,
              max: 10,
              divisions: 18,
              activeColor: _bordeaux,
              label: _note.toStringAsFixed(1),
              onChanged: (v) => setState(() => _note = v),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < TastingQuestionnaireResult.emojiLabels.length; i++)
                  Opacity(
                    opacity: TastingQuestionnaireResult.emojiIndexForRating(_note) == i ? 1 : 0.35,
                    child: Text(TastingQuestionnaireResult.emojiLabels[i], style: const TextStyle(fontSize: 26)),
                  ),
              ],
            ),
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
              onPressed: () => Navigator.pop(context, _note),
              child: Text(tr('Enregistrer', 'Save')),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Annuler', 'Cancel'))),
          ],
        ),
      ),
    );
  }
}
