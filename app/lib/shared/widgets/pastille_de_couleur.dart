import 'package:flutter/material.dart';

import '../utils/langue.dart';

/// La couleur d'un vin, dite aussi en lettres (03/12) : un point rouge et un point rosé se confondent pour
/// un daltonien. « R », « B », « Ro », « Bu » (et « D » pour un vin doux ou muté), dans la langue du
/// téléphone ; le lecteur d'écran lit le mot entier.
enum CouleurDeVin {
  rouge,
  blanc,
  rose,
  bulles,
  autre;

  String get abrege => switch ((this, Langue.code)) {
        (rouge, 'es') => 'T',
        (rouge, _) => 'R',
        (blanc, 'en') => 'W',
        (blanc, _) => 'B',
        (rose, _) => 'Ro',
        (bulles, 'en') => 'Sp',
        (bulles, 'es') => 'Es',
        (bulles, 'it') => 'Bo',
        (bulles, _) => 'Bu',
        (autre, 'en') => 'Sw',
        (autre, _) => 'D',
      };

  String get nom => switch (this) {
        rouge => tr('Rouge', 'Red'),
        blanc => tr('Blanc', 'White'),
        rose => tr('Rosé', 'Rosé'),
        bulles => tr('Bulles', 'Sparkling'),
        autre => tr('Doux ou muté', 'Sweet or fortified'),
      };
}

class PastilleDeCouleur extends StatelessWidget {
  final CouleurDeVin couleurDeVin;
  final Color couleur;

  const PastilleDeCouleur({super.key, required this.couleurDeVin, required this.couleur});

  @override
  Widget build(BuildContext context) {
    // Le texte qui se lit sur la pastille : clair sur un rouge, foncé sur un blanc doré ou un rosé.
    final fonce = ThemeData.estimateBrightnessForColor(couleur) == Brightness.dark;
    return Semantics(
      label: couleurDeVin.nom,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 16,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: couleur, borderRadius: BorderRadius.circular(5)),
        child: Text(
          couleurDeVin.abrege,
          style: TextStyle(fontSize: 9.5, height: 1, fontWeight: FontWeight.w800, color: fonce ? Colors.white : const Color(0xFF2B1D0E)),
        ),
      ),
    );
  }
}
