import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../data/extraits_d_import.dart';

/// L'extrait qui part avec une liste se dit avant de la choisir, et se refuse là.
class AccordDeLExtrait extends StatefulWidget {
  const AccordDeLExtrait({super.key});

  @override
  State<AccordDeLExtrait> createState() => _AccordDeLExtraitState();
}

class _AccordDeLExtraitState extends State<AccordDeLExtrait> {
  bool _oui = true;

  @override
  void initState() {
    super.initState();
    ExtraitsDImport.accorde().then((oui) {
      if (mounted && oui != _oui) setState(() => _oui = oui);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SwitchListTile(
      key: const ValueKey('extrait-d-import'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: _oui,
      onChanged: (oui) {
        setState(() => _oui = oui);
        ExtraitsDImport.accorder(oui);
      },
      title: Text(tr('Envoyer un extrait de la liste', 'Send an extract of the list')),
      subtitle: Text(
        tr('Votre liste est lue sur votre appareil. Cet extrait, cinquante lignes au plus, nous sert à corriger l\'app si elle la lit mal.',
            'Your list is read on your device. This extract, fifty lines at most, helps us fix the app if it misreads the list.'),
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
      ),
    );
  }
}
