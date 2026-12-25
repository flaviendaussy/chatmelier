import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../shared/utils/langue.dart';
import '../../../../shared/widgets/wine_type_badge.dart';
import '../../domain/bottle_size.dart';
import '../../domain/vin_importe.dart';
import 'ligne_de_vin_importe.dart';
import 'mots_de_l_import.dart';

/// Corriger un vin avant de l'importer : plus simple que de le retrouver ensuite parmi cinq cents bouteilles.
class ModifierUnVinImporte extends StatefulWidget {
  final ImportedWineCandidate vin;

  const ModifierUnVinImporte({super.key, required this.vin});

  /// Rend la correction à appliquer, ou rien si la feuille est fermée sans enregistrer.
  static Future<Retouche?> montrer(BuildContext context, ImportedWineCandidate vin) => showModalBottomSheet<Retouche>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (_) => ModifierUnVinImporte(vin: vin),
      );

  @override
  State<ModifierUnVinImporte> createState() => _ModifierUnVinImporteState();
}

class _ModifierUnVinImporteState extends State<ModifierUnVinImporte> {
  late final _nom = TextEditingController(text: widget.vin.name);
  late final _domaine = TextEditingController(text: widget.vin.producer);
  late final _cuvee = TextEditingController(text: widget.vin.cuvee);
  late final _appellation = TextEditingController(text: widget.vin.appellation);
  late final _annee = TextEditingController(text: widget.vin.vintage?.toString());
  late final _nombre = TextEditingController(text: '${widget.vin.quantity}');
  late String _type = widget.vin.type;
  late String _format = BottleSize.fromCode(widget.vin.bottleSize).code;

  @override
  void dispose() {
    for (final c in [_nom, _domaine, _cuvee, _appellation, _annee, _nombre]) {
      c.dispose();
    }
    super.dispose();
  }

  void _enregistrer() {
    String? texte(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final nom = texte(_nom), domaine = texte(_domaine), cuvee = texte(_cuvee), appellation = texte(_appellation);
    final annee = int.tryParse(_annee.text), nombre = int.tryParse(_nombre.text), type = _type, format = _format;
    Navigator.of(context).pop((ImportedWineCandidate v) => v
      ..name = nom ?? v.name
      ..producer = domaine
      ..cuvee = cuvee
      ..appellation = appellation
      ..vintage = annee != null && annee >= 1800 && annee <= DateTime.now().year ? annee : null
      ..quantity = (nombre ?? v.quantity).clamp(1, 1000)
      ..type = type
      ..bottleSize = format
      ..isSelected = true
      ..doutes.clear());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget champ(TextEditingController c, String titre, {bool chiffres = false, String? cle}) => TextField(
          key: cle == null ? null : ValueKey(cle),
          controller: c,
          textCapitalization: chiffres ? TextCapitalization.none : TextCapitalization.words,
          keyboardType: chiffres ? TextInputType.number : TextInputType.text,
          inputFormatters: chiffres ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)] : null,
          decoration: InputDecoration(labelText: titre, isDense: true),
        );
    const types = ['red', 'white', 'rosé', 'sparkling', 'dessert', 'fortified', 'orange', 'spirit'];
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Corriger ce vin', 'Correct this wine'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          if (widget.vin.ligne != null)
            Text(
              tr('Ligne {n} de « {feuille} »', 'Row {n} of “{feuille}”', {'n': widget.vin.ligne, 'feuille': widget.vin.feuille ?? ''}),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          const SizedBox(height: 14),
          champ(_nom, tr('Nom du vin', 'Wine name'), cle: 'corriger-nom'),
          const SizedBox(height: 10),
          champ(_domaine, tr('Domaine', 'Estate')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: champ(_cuvee, tr('Cuvée', 'Cuvée'))),
            const SizedBox(width: 10),
            Expanded(child: champ(_appellation, tr('Appellation', 'Appellation'))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: champ(_annee, tr('Millésime', 'Vintage'), chiffres: true, cle: 'corriger-annee')),
            const SizedBox(width: 10),
            Expanded(child: champ(_nombre, tr('Quantité', 'Quantity'), chiffres: true)),
          ]),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final t in types)
                ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(Icons.circle, size: 12, color: WineTypeBadge.pastille(context, t)),
                  label: Text(MotsDeLImport.couleur(t)),
                  // Un cognac ou un gin garde son nom exact tant qu'on ne choisit pas une autre famille.
                  selected: MotsDeLImport.couleur(_type) == MotsDeLImport.couleur(t),
                  onSelected: (_) => setState(() => _type = MotsDeLImport.couleur(_type) == MotsDeLImport.couleur(t) ? _type : t),
                ),
            ],
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _format,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Format', 'Bottle size'), isDense: true),
            items: [
              for (final f in BottleSize.standardSizes) DropdownMenuItem(value: f.code, child: Text(f.localizedLabel(context), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (f) => setState(() => _format = f ?? _format),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('corriger-enregistrer'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F), padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: _enregistrer,
              child: Text(tr('Enregistrer', 'Save')),
            ),
          ),
        ],
      ),
    );
  }
}
