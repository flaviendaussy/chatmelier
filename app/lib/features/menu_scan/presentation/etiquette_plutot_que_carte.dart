import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';

/// La photo d'une étiquette, envoyée par le bouton de la carte des vins : on le dit, et on
/// l'ajoute à la cave si c'est bien cela.
class EtiquettePlutotQueCarte {
  EtiquettePlutotQueCarte._();

  /// Un vin au plus, sur une seule photo, hors ardoise (une ardoise d'un seul vin existe).
  static bool aProposer({required int vins, required int pages, required bool ardoise}) => vins <= 1 && pages == 1 && !ardoise;

  static Future<bool> demander(BuildContext context, String? vinLu) async {
    final nom = (vinLu ?? '').trim();
    final reponse = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.wine_bar, color: Color(0xFF8B1E3F), size: 32),
        title: Text(tr('C\'est une étiquette ?', 'Is this a label?')),
        content: Text(nom.isEmpty
            ? tr('Je ne lis aucune liste de vins sur cette photo. Si c\'est une bouteille, je peux l\'ajouter à votre cave.',
                'I can\'t read a wine list in this photo. If it\'s a bottle, I can add it to your cellar.')
            : tr('Je ne lis qu\'un vin sur cette photo : {nom}. Si c\'est une bouteille, je peux l\'ajouter à votre cave.',
                'I can read only one wine in this photo: {nom}. If it\'s a bottle, I can add it to your cellar.', {'nom': nom})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(nom.isEmpty ? tr('Reprendre la photo', 'Retake the photo') : tr('Non, une carte', 'No, a wine list')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Oui, l\'ajouter', 'Yes, add it')),
          ),
        ],
      ),
    );
    return reponse ?? false;
  }
}
