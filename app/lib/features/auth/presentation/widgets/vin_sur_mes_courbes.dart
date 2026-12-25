import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/utils/langue.dart';
import '../../../sommelier/domain/profil_du_vin.dart';
import '../../data/carte_des_gouts_providers.dart';
import '../../domain/palais.dart';
import '../../domain/taste_profile.dart';
import 'courbes_de_gout.dart';

/// Un vin posé sur mes courbes de goût (24/12), sur les axes que l'on connaît de lui : plus il croise haut, plus il
/// me va. Sur la fiche d'un vin de la carte comme sur celle d'un vin consulté.
class VinSurMesCourbes extends ConsumerWidget {
  final ProfilDuVin profil;
  final TasteProfile palais;

  const VinSurMesCourbes({super.key, required this.profil, required this.palais});

  /// Les axes où l'on sait placer ce vin.
  static List<String> axes(ProfilDuVin profil) => profil.famille == null
      ? const []
      : [for (final a in AxesDuPalais.desCourbes(profil.famille!)) if (profil.valeur(a) != null) a];

  /// Un muté, un spiritueux, un vin dont on ne sait presque rien : pas de courbes à montrer.
  static bool possible(ProfilDuVin profil) => axes(profil).length >= 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final famille = profil.famille!;
    final moi = JeuDeCourbes.duProfil(palais, famille,
        nom: tr('Vous', 'You'), couleur: CouleursDesConvives.moi, carte: ref.watch(maCarteDesGoutsProvider(famille)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CourbesDeGout(
          jeux: [moi],
          colonnes: 2,
          vin: {for (final a in axes(profil)) a: profil.sur10(a)!},
          complement: LegendeDesCourbes(jeux: [moi], vin: tr('Ce vin', 'This wine')),
        ),
        const SizedBox(height: 10),
        Text(
          tr('Plus il croise haut votre courbe, plus il vous va. Sa place est une estimation, d\'après ce qu\'on sait de lui.',
              'The higher it meets your curve, the better it suits you. Its position is an estimate, from what is known about it.'),
          style: TextStyle(fontSize: 11.5, height: 1.35, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
