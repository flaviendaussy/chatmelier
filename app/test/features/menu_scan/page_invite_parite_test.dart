// Audit 1.3, parité de la page invité (web/table/table.js) : le profil qu'elle envoie, relevé tel
// quel dans le navigateur le 02/12 (deux curseurs touchés, « Vins sucrés »), se lit dans l'app
// comme celui d'un invité de l'app : seuls les axes dits sont connus, l'aversion au sucre compte.
import 'dart:convert';

import 'package:chatmelier/features/auth/domain/aversion.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const _envoyeParLaPage = '{"name":"Inès","archetype":"Curieux & Éclectique","favorite_types":[],"favorite_grapes":[],'
    '"disliked":["sucré"],"radar":{"tannin":2,"body":5,"oak":3,"ripe_fruit":5,"spice":4,"fresh_fruit":5,"minerality":5,"acidity":5.5},'
    '"palais":{"rouge":{"valeurs":{"acidity":5,"sweetness":0.5,"body":6,"tannin":2,"oak":3.5,"evolution":4},'
    '"confiance":{"sweetness":1,"tannin":1},"connus":["sweetness","tannin"]},'
    '"blanc":{"valeurs":{"acidity":6,"sweetness":0.5,"body":4.5,"oak":3.5,"evolution":4},"confiance":{"sweetness":1},"connus":["sweetness"]}},"verres":{}}';

void main() {
  test('le palais d\'une invitée du web se lit comme celui d\'une invitée de l\'app', () {
    final ines = GuestProfile.fromJson('ines', jsonDecode(_envoyeParLaPage) as Map<String, dynamic>);
    final rouges = ines.palaisPour('rouge');
    expect(rouges.connait('tannin'), isTrue);
    expect(rouges.valeur('tannin'), 2);
    expect(rouges.confianceDe('tannin'), 1);
    expect(rouges.connait('body'), isFalse, reason: 'un curseur que personne n\'a touché ne dit rien');
    final blancs = ines.palaisPour('blanc');
    expect(blancs.connait('sweetness'), isTrue);
    expect(blancs.connait('tannin'), isFalse);
    expect(Aversion.lire(ines.dislikedCharacteristics), contains(Aversion.douceur));
  });
}
