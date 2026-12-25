import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/pays.dart';
import '../../../../shared/utils/valeurs_rangees.dart';
import '../../../../shared/widgets/wine_type_badge.dart';
import '../../domain/bottle.dart';
import '../../domain/bottle_size.dart';
import '../../domain/vin_importe.dart';
import '../../domain/vins_connus/vins_connus.dart';
import 'modifier_un_vin_importe.dart';
import 'mots_de_l_import.dart';

/// Ce que la personne change à un vin de la liste.
typedef Retouche = void Function(ImportedWineCandidate vin);

/// Un vin lu dans la liste : ce qui en sera rangé, et ce que l'app demande de vérifier.
class LigneDeVinImporte extends StatelessWidget {
  final ImportedWineCandidate vin;
  final ValueChanged<Retouche> onRetouche;

  const LigneDeVinImporte({super.key, required this.vin, required this.onRetouche});

  /// « Domaine Tempier · La Migoua · Bandol · Provence », sans répéter ce que dit déjà le nom.
  static String detail(ImportedWineCandidate v) {
    final dit = ' ${VinsConnus.normaliser(v.name)} ';
    final deja = <String>{};
    return [
      for (final x in [v.producer, v.cuvee, v.appellation, if (v.region != null) valeurAffichee(v.region!) else if (v.country != null) Pays.nom(v.country!)])
        if (x != null && !dit.contains(' ${VinsConnus.normaliser(x)} ') && deja.add(VinsConnus.normaliser(x))) x,
    ].join(' · ');
  }

  /// Pourquoi ce vin n'est pas coché d'avance.
  static String? raison(ImportedWineCandidate v) => v.dejaEnCave
      ? tr('Déjà dans votre cave', 'Already in your cellar')
      : v.epuise
          ? tr('Quantité à zéro dans votre liste', 'Quantity is zero in your list')
          : v.barre
              ? tr('Barré dans votre liste', 'Crossed out in your list')
              : null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    final petit = theme.textTheme.bodySmall?.copyWith(color: gris);
    final format = vin.bottleSize == '75cl' ? null : BottleSize.fromCode(vin.bottleSize).localizedShortName(context);
    final prix = vin.purchasePrice == null ? null : '${vin.purchasePrice! % 1 == 0 ? vin.purchasePrice!.toInt() : vin.purchasePrice!.toStringAsFixed(2)} ${vin.currency == 'EUR' ? '€' : vin.currency}';
    final place = Bottle.placeEcrite(rack: vin.rack, shelf: vin.shelf, position: vin.position, isFr: Langue.estFr);
    final garde = vin.drinkStart == null || vin.drinkEnd == null
        ? null
        : tr('À boire {a}–{b}', 'Drink {a}–{b}', {'a': vin.drinkStart, 'b': vin.drinkEnd});
    final lieu = detail(vin);
    final raison = LigneDeVinImporte.raison(vin);

    return InkWell(
      onTap: () => _modifier(context),
      child: Opacity(
        opacity: vin.isSelected ? 1 : 0.62,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: vin.isSelected,
                semanticLabel: vin.name,
                onChanged: (v) => onRetouche((x) => x.isSelected = v ?? false),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: vin.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (vin.vintage != null) TextSpan(text: '  ${vin.vintage}'),
                      ]),
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.25),
                    ),
                    if (lieu.isNotEmpty) Text(lieu, style: petit),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.circle, size: 10, color: WineTypeBadge.pastille(context, vin.type)),
                          const SizedBox(width: 5),
                          Text(MotsDeLImport.couleur(vin.type), style: petit),
                        ]),
                        if (format != null) Text(format, style: petit),
                        if (prix != null) Text(prix, style: petit),
                        if (place.isNotEmpty) Text(place, style: petit),
                        if (garde != null) Text(garde, style: petit),
                      ],
                    ),
                    if (raison != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(raison, style: petit?.copyWith(fontWeight: FontWeight.w600)),
                      ),
                    if (vin.isSelected)
                      for (final d in vin.doutes) _doute(context, d),
                  ],
                ),
              ),
              _nombre(theme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nombre(ThemeData theme) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: tr('Un de moins', 'One less'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove, size: 16),
            onPressed: vin.quantity > 1 ? () => _compter(vin.quantity - 1) : null,
          ),
          Text('×${vin.quantity}', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
          IconButton(
            tooltip: tr('Un de plus', 'One more'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add, size: 16),
            onPressed: () => _compter(vin.quantity + 1),
          ),
        ],
      );

  void _compter(int n) => onRetouche((v) => v
    ..quantity = n
    ..doutes.remove(DouteDImport.quantite));

  Future<void> _modifier(BuildContext context) async {
    final retouche = await ModifierUnVinImporte.montrer(context, vin);
    if (retouche != null) onRetouche(retouche);
  }

  /// La question, et ses réponses d'un appui.
  Widget _doute(BuildContext context, DouteDImport d) {
    final theme = Theme.of(context);
    Widget choix(String cle, String texte, VoidCallback onTap, {bool choisi = false, Color? pastille}) => ChoiceChip(
          key: ValueKey('$cle-${vin.idDeLaBouteille}'),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          labelPadding: pastille == null ? const EdgeInsets.symmetric(horizontal: 6) : const EdgeInsetsDirectional.only(end: 6),
          showCheckmark: false,
          avatar: pastille == null ? null : Icon(Icons.circle, size: 12, color: pastille),
          label: Text(texte),
          selected: choisi,
          onSelected: (_) => onTap(),
        );
    final (question, reponses) = switch (d) {
      DouteDImport.couleur => (
          tr('Quelle couleur ?', 'Which colour?'),
          [
            for (final c in vin.couleursPossibles)
              choix('couleur-$c', MotsDeLImport.couleur(c), () => onRetouche((v) => v
                ..type = c
                ..doutes.remove(d)), choisi: vin.type == c, pastille: WineTypeBadge.pastille(context, c)),
          ],
        ),
      DouteDImport.millesime => (
          tr('Pas d\'année dans votre liste', 'No vintage in your list'),
          [
            choix('sans-annee', tr('Sans millésime', 'Non-vintage'), () => onRetouche((v) => v.doutes.remove(d))),
            choix('saisir-annee', tr('Saisir l\'année', 'Enter the year'), () => _modifier(context)),
          ],
        ),
      DouteDImport.quantite => (
          tr('Quantité illisible', 'Unreadable quantity'),
          [
            choix('quantite', MotsDeLImport.bouteilles(vin.quantity), () => onRetouche((v) => v.doutes.remove(d))),
          ],
        ),
      DouteDImport.lecture => (
          tr('Lu par le sommelier', 'Read by the sommelier'),
          [
            choix('lecture', tr('C\'est juste', 'It\'s right'), () => onRetouche((v) => v.doutes.remove(d))),
          ],
        ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(question, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
          Wrap(spacing: 6, children: reponses),
        ],
      ),
    );
  }
}
