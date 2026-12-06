import 'dart:convert';

/// Une action d'écriture proposée en 1 tap par le Sommelier IA 2.0 (format `[ACTION: {...}]`).
///
/// Règle de sûreté : les outils de lecture (`chercher_mes_caves`, `chercher_mon_journal`,
/// `lire_profil_ami`, `lire_liste_envies`) s'exécutent côté serveur sous RLS, tandis que
/// toute écriture ou navigation est proposée ici sous forme de puce validée par l'utilisateur.
class ActionDuSommelier {
  /// `'ajouter_envie'`, `'preparer_service'`, `'ouvrir_table'`.
  final String type;
  final String label;
  final Map<String, dynamic> payload;

  const ActionDuSommelier({
    required this.type,
    required this.label,
    this.payload = const {},
  });
}

/// Résultat du découpage d'un message assistant : prose propre + liste d'actions 1-tap.
class MessageAvecActions {
  final String textePropre;
  final List<ActionDuSommelier> actions;

  const MessageAvecActions({
    required this.textePropre,
    required this.actions,
  });
}

class ActionsDuSommelier {
  ActionsDuSommelier._();

  static const typesAutorises = {'ajouter_envie', 'preparer_service', 'ouvrir_table'};

  /// Extrait toutes les balises `[ACTION: {...}]` valides et renvoie le texte nettoyé.
  static MessageAvecActions extraire(String contenu) {
    final actions = <ActionDuSommelier>[];
    final buffer = StringBuffer();
    var cursor = 0;

    while (cursor < contenu.length) {
      final start = contenu.indexOf('[ACTION:', cursor);
      if (start == -1) {
        buffer.write(contenu.substring(cursor));
        break;
      }
      buffer.write(contenu.substring(cursor, start));
      final jsonStart = contenu.indexOf('{', start + 8);
      if (jsonStart == -1) {
        // Balise `[ACTION:` en cours de streaming : on masque la queue brute au lieu de l'afficher.
        break;
      }
      var depth = 0;
      var inString = false;
      var escaped = false;
      var jsonEnd = -1;
      for (var i = jsonStart; i < contenu.length; i++) {
        final c = contenu[i];
        if (escaped) {
          escaped = false;
          continue;
        }
        if (c == '\\' && inString) {
          escaped = true;
          continue;
        }
        if (c == '"') {
          inString = !inString;
          continue;
        }
        if (!inString) {
          if (c == '{') {
            depth++;
          } else if (c == '}') {
            depth--;
            if (depth == 0) {
              jsonEnd = i;
              break;
            }
          }
        }
      }
      if (jsonEnd == -1) {
        // Balise JSON incomplète en cours de streaming : masquer sans fuiter le JSON brut.
        break;
      }
      // Ne consommer `]` que s'il suit immédiatement `}` (espaces seuls) afin de ne jamais avaler
      // la prose jusqu'à un lien Markdown `[texte](url)` plus loin si Gemini oublie `]`.
      var end = jsonEnd + 1;
      while (end < contenu.length && (contenu[end] == ' ' || contenu[end] == '\t')) {
        end++;
      }
      if (end < contenu.length && contenu[end] == ']') {
        end++;
      } else {
        end = jsonEnd + 1;
      }
      final rawJson = contenu.substring(jsonStart, jsonEnd + 1);
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map<String, dynamic>) {
          final type = (decoded['type'] ?? '').toString().trim();
          final label = (decoded['label'] ?? '').toString().trim();
          final payload = decoded['payload'] is Map
              ? Map<String, dynamic>.from(decoded['payload'] as Map)
              : const <String, dynamic>{};
          if (typesAutorises.contains(type) && label.isNotEmpty) {
            actions.add(ActionDuSommelier(type: type, label: label, payload: payload));
          }
        }
      } catch (_) {
        // Balise malformée : on la supprime proprement sans exposer le JSON brut.
      }
      cursor = end;
    }

    final propre = buffer.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return MessageAvecActions(textePropre: propre, actions: actions);
  }
}
