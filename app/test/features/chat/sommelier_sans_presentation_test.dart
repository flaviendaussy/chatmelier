// Retour d'Axel (30/11) : le sommelier se présentait à chaque réponse. L'écran l'accueille déjà par sa
// bulle ; les fonctions ne lui permettent plus jamais de se présenter, et menu-chat ne réinjecte plus
// son rôle dans chaque message.
import 'dart:io';

import 'package:chatmelier/features/chat/domain/chat_message.dart';
import 'package:chatmelier/features/chat/presentation/chat_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String fonction(String nom) => File('../supabase/functions/$nom/index.ts').readAsStringSync();

  test('chat : jamais de présentation, même au premier message', () {
    final code = fonction('chat');
    expect(code, isNot(contains('you may briefly introduce yourself')));
    expect(code, isNot(contains('premierMessage')));
    expect(code, contains('Never introduce yourself and never say hello'));
  });

  test('menu-chat : le rôle et les règles en consigne système ; le message de la personne n\'est que sa question', () {
    final code = fonction('menu-chat');
    expect(code, contains('systemInstruction: { parts: [{ text: instruction }] }'));
    expect(code, contains("{ role: 'user', parts: [{ text: question }] }"));
    expect(code, isNot(contains('redigerPrompt')));
    for (final regle in [
      'Ne te présente jamais et ne dis jamais bonjour',
      'No te presentes nunca ni saludes',
      'Non presentarti mai e non salutare',
      'Never introduce yourself and never say hello',
    ]) {
      expect(code, contains(regle));
    }
  });

  group('l\'historique arrive après une question déjà posée', () {
    ChatMessage m(String id, String role) => ChatMessage(id: id, role: role, content: id, createdAt: DateTime(2026, 12, 2));
    test('l\'échange en cours reste, après l\'historique ; l\'accueil s\'efface', () {
      final ecran = [m('welcome', 'assistant'), m('q', 'user'), m('q_ai', 'assistant')];
      final suite = historiqueAvantLEchange(ecran, [m('h1', 'user'), m('h2', 'assistant')]);
      expect(suite.map((x) => x.id), ['h1', 'h2', 'q', 'q_ai']);
    });
    test('rien en cours : l\'historique seul ; une question déjà enregistrée ne compte pas deux fois', () {
      expect(historiqueAvantLEchange([m('welcome', 'assistant')], [m('h1', 'user')]).map((x) => x.id), ['h1']);
      expect(historiqueAvantLEchange([m('h1', 'user')], [m('h1', 'user')]).map((x) => x.id), ['h1']);
    });
  });
}
