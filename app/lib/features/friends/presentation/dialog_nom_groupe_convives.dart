import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';

/// Petit dialogue réutilisable pour nommer un groupe de convives mémorisé.
/// Possède et libère proprement son [TextEditingController] dans `dispose()`.
class DialogNomGroupeConvives extends StatefulWidget {
  const DialogNomGroupeConvives({super.key});

  static Future<String?> montrer(BuildContext context) => showDialog<String>(
        context: context,
        builder: (_) => const DialogNomGroupeConvives(),
      );

  @override
  State<DialogNomGroupeConvives> createState() => _DialogNomGroupeConvivesState();
}

class _DialogNomGroupeConvivesState extends State<DialogNomGroupeConvives> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Enregistrer ce groupe', 'Save this group')),
      content: TextField(
        key: const Key('nom_groupe_convives_field'),
        controller: _ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: tr('Ex. Parents, Amis du vendredi…', 'E.g. Family, Friday friends…'),
        ),
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) Navigator.of(context).pop(v.trim());
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Annuler', 'Cancel')),
        ),
        FilledButton(
          key: const Key('nom_groupe_convives_ok'),
          onPressed: () {
            final nom = _ctrl.text.trim();
            if (nom.isNotEmpty) Navigator.of(context).pop(nom);
          },
          child: Text(tr('Enregistrer', 'Save')),
        ),
      ],
    );
  }
}
