// Point d'entrée JavaScript de [AncreDuVin] (11/12) : compilé par `tool/reference/compiler_ancre.py` en un
// script qui pose `globalThis.ancreDuVin(json) → json`, chargé par les fonctions du serveur. Le même code
// que l'app : une seule implémentation des règles de garde et des cépages.
import 'dart:convert';
import 'dart:js_interop';

import 'package:chatmelier/features/cellar/domain/ancre_du_vin.dart';

@JS('ancreDuVin')
external set _ancreDuVin(JSFunction f);

void main() {
  _ancreDuVin = ((JSString entree) {
    try {
      final lu = (jsonDecode(entree.toDart) as Map).cast<String, Object?>();
      return jsonEncode(AncreDuVin.calculer(lu)).toJS;
    } catch (_) {
      return '{}'.toJS;
    }
  }).toJS;
}
