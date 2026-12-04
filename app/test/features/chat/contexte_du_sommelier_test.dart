// Le contexte du sommelier compacté (1.20.0) : chaque section a son budget, coupé à la ligne, et toutes
// arrivent — avant, la coupe nette à 12 000 caractères faisait tomber les dernières dégustations.
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/chat/domain/contexte_du_sommelier.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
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

  // ── 04/12 : plafond à 7 000, amis seulement quand la question les concerne ──

  test('le plafond descend à 7 000 ; les budgets de ChatService y tiennent, toutes les sections arrivent', () {
    expect(ContexteDuSommelier.plafond, 7000);
    final c = ContexteDuSommelier.compacter([
      (_lignes('SUJET', 30), 1000),
      (_lignes('MACRO', 30), 900),
      (_lignes('RAG', 60), 2200),
      (_lignes('PROFILS', 30), 1100),
      (_lignes('PAST TASTINGS', 30), 1300),
      (_lignes('AMIS', 30), 900),
    ]);
    expect(c.length, lessThanOrEqualTo(7000));
    for (final titre in ['SUJET', 'MACRO', 'RAG', 'PROFILS', 'PAST TASTINGS', 'AMIS']) {
      expect(c, contains(titre), reason: titre);
    }
  });

  group('selectionnerAmis', () {
    Friend ami(String nom, String pseudo) =>
        Friend(id: pseudo, friendUserId: pseudo, displayName: nom, username: pseudo, tasteProfile: TasteProfile(id: pseudo, name: nom));
    final amis = [ami('Pierre Durand', 'pierrot'), ami('Élodie Martin', 'elo'), ami('Caro', 'caroline')];
    List<String> choisis(String message) => [for (final a in ContexteDuSommelier.selectionnerAmis(message, amis)) a.displayName];

    test('une question solo : aucun ami, zéro jeton', () {
      expect(choisis('Que boire avec un saumon ?'), isEmpty);
      expect(choisis('Parle-moi de ce Chablis'), isEmpty);
      expect(choisis('Quelle bouteille ouvrir en premier ?'), isEmpty);
    });

    test('un ami nommé : lui seul, sans égard aux majuscules ni aux accents', () {
      expect(choisis('Pierre vient ce soir, que lui servir ?'), ['Pierre Durand']);
      expect(choisis('un vin pour ELODIE'), ['Élodie Martin']);
      expect(choisis('Que penserait @caroline de ce Barolo ?'), ['Caro']);
      expect(choisis('Un dîner avec Pierre et Caro samedi'), ['Pierre Durand', 'Caro'], reason: 'nommés : eux seuls, même pour un dîner');
      expect(choisis('Un Pierrefeu ce soir ?'), isEmpty, reason: 'un mot entier, pas un morceau de mot');
    });

    test('une question à plusieurs : tous les amis', () {
      expect(choisis('On reçoit des amis à dîner samedi, que servir ?'), hasLength(3));
      expect(choisis('What should I bring to the party?'), hasLength(3));
      expect(choisis('Une idée de cadeau ?'), hasLength(3));
    });

    test('« Ami », le nom d\'un profil sans nom, ne capte pas la question de tous', () {
      final avecAnonyme = [...amis, ami('Ami', '')];
      expect(ContexteDuSommelier.selectionnerAmis('Un ami vient dîner', avecAnonyme), hasLength(4));
      expect(ContexteDuSommelier.selectionnerAmis('Un saumon ce soir', const []), isEmpty);
    });
  });
}
