// Le contexte du sommelier compacté (1.20.0) : chaque section a son budget, coupé à la ligne, et toutes
// arrivent — avant, la coupe nette à 12 000 caractères faisait tomber les dernières dégustations.
import 'package:chatmelier/features/chat/domain/contexte_du_sommelier.dart';
import 'package:flutter_test/flutter_test.dart';

String _lignes(String titre, int n, {int largeur = 90}) =>
    [titre, for (var i = 0; i < n; i++) '- ligne $i ${'x' * largeur}'].join('\n');

void main() {
  test('une énorme cave ne pousse plus les dégustations dehors', () {
    final cave = _lignes('CAVE', 400);
    final degustations = _lignes('PAST TASTINGS', 15);
    final c = ContexteDuSommelier.compacter([(cave, 3200), (degustations, 2500)]);
    expect(c.length, lessThanOrEqualTo(ContexteDuSommelier.plafond));
    expect(c, contains('PAST TASTINGS'));
    expect(c, contains('- ligne 14'), reason: 'les dégustations tiennent dans leur budget, toutes');
  });

  test('coupé à la fin d\'une ligne, marqué « … »', () {
    final c = ContexteDuSommelier.couper(_lignes('CAVE', 50), 500);
    expect(c.length, lessThanOrEqualTo(500));
    expect(c.endsWith('\n…'), isTrue);
    expect(c.split('\n').where((l) => l.startsWith('- ligne')).every((l) => l.length == '- ligne 0 '.length + 90 || l.length == '- ligne 10 '.length + 90), isTrue,
        reason: 'aucune ligne coupée au milieu');
  });

  test('ce qu\'une section ne dépense pas profite aux suivantes ; jamais au-delà du plafond', () {
    final petite = _lignes('PROFILS', 2);
    final grande = _lignes('CAVE', 300);
    final c = ContexteDuSommelier.compacter([(petite, 2000), (grande, 1000)], total: 6000);
    expect(c.length, lessThanOrEqualTo(6000));
    expect(c.length, greaterThan(4000), reason: 'la grande a pris la place laissée par la petite');
    expect(c, startsWith('PROFILS'));
  });

  test('les sections vides disparaissent ; une note fleuve tient en une ligne', () {
    expect(ContexteDuSommelier.compacter([('', 100), ('  ', 100)]), '');
    final n = ContexteDuSommelier.noteCourte('Un vin\n\n superbe ${'très ' * 80}long');
    expect(n.length, lessThanOrEqualTo(141));
    expect(n.contains('\n'), isFalse);
  });
}
