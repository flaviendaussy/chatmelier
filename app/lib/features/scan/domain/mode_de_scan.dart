import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';

/// Ce que la photo d'une étiquette doit donner (05/12) : une bouteille dans la cave (le scan d'avant), une
/// fiche à lire sans rien enregistrer (chez le caviste, au rayon), ou une dégustation à noter plus tard.
enum ModeDeScan {
  ajouter('ajouter', '/review', Color(0xFF8B1E3F)),
  consulter('consulter', '/scan/consulter', Color(0xFF00897B)),
  deguster('deguster', '/scan/deguster', Color(0xFFE65100));

  /// La valeur de `?mode=` dans l'adresse du scan.
  final String code;

  /// L'écran qui reçoit la photo.
  final String route;

  /// La couleur du déclencheur et de la pilule choisie.
  final Color accent;

  const ModeDeScan(this.code, this.route, this.accent);

  /// `ajouter` pour tout ce qui n'est pas un mode connu : une vieille adresse ouvre le scan d'avant.
  static ModeDeScan depuis(String? code) {
    final c = (code ?? '').trim().toLowerCase();
    return ModeDeScan.values.firstWhere((m) => m.code == c, orElse: () => ModeDeScan.ajouter);
  }

  /// L'adresse du scan ouvert dans ce mode (`/scan` seul pour l'ajout, comme avant).
  String get adresse => this == ajouter ? '/scan' : '/scan?mode=$code';

  String get libelle => switch (this) {
        ajouter => tr('Cave', 'Cellar'),
        consulter => tr('Consulter', 'Look up'),
        deguster => tr('Déguster', 'Taste'),
      };

  /// La consigne du viseur ; nulle pour l'ajout, qui garde la sienne.
  String? get consigne => switch (this) {
        ajouter => null,
        consulter => tr('Photographiez l\'étiquette pour découvrir ce vin', 'Take a photo of the label to discover this wine'),
        deguster =>
          tr('Photographiez la bouteille : vous la noterez plus tard', 'Take a photo of the bottle: you\'ll rate it later'),
      };

  IconData get icone => switch (this) {
        ajouter => Icons.inventory_2_outlined,
        consulter => Icons.search,
        deguster => Icons.wine_bar_outlined,
      };
}
