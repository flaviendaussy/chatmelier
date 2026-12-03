// Sous les réponses du sommelier, deux ou trois suites d'un geste (Flavien, 02/12 au soir).

import 'package:chatmelier/features/chat/domain/chat_message.dart';
import 'package:chatmelier/features/chat/presentation/chat_screen.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _m(String id, String role, String texte) => ChatMessage(id: id, role: role, content: texte, createdAt: DateTime(2026, 12, 3));

void main() {
  test('sous une vraie réponse, oui ; sous l\'accueil, une question ou une réponse qui s\'écrit, non', () {
    final accueil = _m('welcome', 'assistant', 'Bonjour !');
    final question = _m('q', 'user', 'Que boire avec un poulet ?');
    final reponse = _m('r', 'assistant', 'Un Meursault, ou un Fleurie.');
    expect(suitesDuSommelierVisibles([accueil], enCours: false), isFalse);
    expect(suitesDuSommelierVisibles([accueil, question], enCours: true), isFalse);
    expect(suitesDuSommelierVisibles([accueil, question, _m('r', 'assistant', '')], enCours: false), isFalse);
    expect(suitesDuSommelierVisibles([accueil, question, reponse], enCours: true), isFalse);
    expect(suitesDuSommelierVisibles([accueil, question, reponse], enCours: false), isTrue);
    expect(suitesDuSommelierVisibles([_m('bottle_welcome', 'assistant', 'Ce Bandol…')], enCours: false), isFalse);
  });
}
