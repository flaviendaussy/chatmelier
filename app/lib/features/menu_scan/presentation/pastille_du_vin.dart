import 'package:flutter/widgets.dart';

import '../../../shared/widgets/pastille_de_couleur.dart';
import '../domain/menu_wine.dart';

/// La pastille de couleur d'un vin de la carte, avec sa lettre (03/12).
Widget pastilleDuVin(MenuWine v) => PastilleDeCouleur(
      couleurDeVin: v.isRed
          ? CouleurDeVin.rouge
          : v.isWhite
              ? CouleurDeVin.blanc
              : v.isRose
                  ? CouleurDeVin.rose
                  : v.isSparkling
                      ? CouleurDeVin.bulles
                      : CouleurDeVin.autre,
      couleur: v.colorIndicator,
    );
