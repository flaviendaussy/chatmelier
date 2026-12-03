// La question à la carte (menu-chat) se note comme les autres fonctions IA : un coût déjà écrit par le
// serveur (`couts[].id`) n'est pas renvoyé, pour qu'il n'y ait pas de doublon quand
// `couts_par_le_serveur` sera rallumé.
import 'dart:convert';

import 'package:chatmelier/features/menu_scan/data/menu_scan_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> lire() async {
  final prefs = await SharedPreferences.getInstance();
  List<Map<String, dynamic>> l(String cle) => (jsonDecode(prefs.getString(cle) ?? '[]') as List).cast<Map<String, dynamic>>();
  return (l('chatmelier_ai_cost_events_v1'), l('chatmelier_couts_a_envoyer_v1'));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const usage = {'promptTokenCount': 1200, 'candidatesTokenCount': 300};

  test('écrit par le serveur : gardé ici sous son id, jamais renvoyé', () async {
    await MenuScanService.noterLesCoutsDeLaQuestion({
      'reponse': 'Le Morgon.', 'modele': 'gemini-4-hydrogen', 'usageMetadata': usage,
      'couts': [{'fonction': 'menu_chat_assistant', 'modele': 'gemini-4-hydrogen', 'usageMetadata': usage, 'id': '9a1b2c3d-1111-4222-8333-944455556666'}],
    }, 'moi');
    final (locaux, enFile) = await lire();
    expect(locaux.single['id'], '9a1b2c3d-1111-4222-8333-944455556666');
    expect(locaux.single['feature'], 'menu_chat_assistant');
    expect(enFile, isEmpty);
  });

  test('pas encore écrit par le serveur : noté et envoyé une seule fois', () async {
    await MenuScanService.noterLesCoutsDeLaQuestion({
      'reponse': 'Le Morgon.', 'modele': 'gemini-4-hydrogen', 'usageMetadata': usage,
      'couts': [{'fonction': 'menu_chat_assistant', 'modele': 'gemini-4-hydrogen', 'usageMetadata': usage}],
    }, 'moi');
    final (locaux, enFile) = await lire();
    expect(locaux, hasLength(1));
    expect(enFile.map((l) => l['feature']), ['menu_chat_assistant']);
  });

  test('un serveur d\'avant `couts` : l\'ancien relevé, une fois', () async {
    await MenuScanService.noterLesCoutsDeLaQuestion({'reponse': 'Le Morgon.', 'modele': 'gemini-4-hydrogen', 'usageMetadata': usage}, 'moi');
    final (locaux, enFile) = await lire();
    expect(locaux, hasLength(1));
    expect(enFile, hasLength(1));
  });

  test('scan-menu aussi (03/12) : un coût écrit par le serveur n\'est pas renvoyé ; sans `couts`, l\'ancien relevé', () async {
    await MenuScanService.noterLesCouts({
      'wines': const [], 'modele': 'gemini-4-hydrogen', 'usageMetadata': usage,
      'couts': [{'fonction': 'menu_scan_vision', 'modele': 'gemini-4-hydrogen', 'usageMetadata': usage, 'id': '1a2b3c4d-1111-4222-8333-944455556666'}],
    }, 'moi', fonction: 'menu_scan_vision');
    final (locaux, enFile) = await lire();
    expect(locaux.single['feature'], 'menu_scan_vision');
    expect(enFile, isEmpty);
  });
}
