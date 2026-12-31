import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';
import '../domain/menu_wine.dart';

/// La dégustation à plusieurs que l'hôte a ouverte, gardée sur son téléphone le temps que vit la table (31/12).
///
/// Lui seul peut révéler les notes : si son téléphone fermait l'app en route, ses invités restaient devant des notes que
/// plus personne ne pouvait montrer, et rouvrir donnait une table neuve et vide.
class DegustationEnCours {
  static const cle = 'chatmelier_degustation_en_cours_v1';

  final String code;

  /// Le prénom sous lequel l'hôte est assis : sa place, au serveur, porte ses notes.
  final String nom;
  final ScannedMenu carte;
  final DateTime expireLe;

  /// Les bouteilles déjà sorties de la cave pendant cette dégustation.
  final Set<String> sorties;

  const DegustationEnCours({
    required this.code,
    required this.nom,
    required this.carte,
    required this.expireLe,
    this.sorties = const {},
  });

  Future<void> garder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          cle,
          jsonEncode({
            'code': code,
            'nom': nom,
            'carte': carte.toJson(),
            'expire_le': expireLe.toUtc().toIso8601String(),
            'sorties': sorties.toList(),
          }));
    } catch (e) {
      AppLogger.warning('COMPTOIR', 'Dégustation non gardée : $e');
    }
  }

  /// Celle qu'on peut encore reprendre ; cinq minutes avant la fin de la table, il est trop tard.
  static Future<DegustationEnCours?> lire({DateTime? maintenant}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(cle);
      if (brut == null) return null;
      final j = Map<String, dynamic>.from(jsonDecode(brut) as Map);
      final fin = DateTime.parse(j['expire_le'] as String);
      if (!fin.isAfter((maintenant ?? DateTime.now()).add(const Duration(minutes: 5)))) {
        await prefs.remove(cle);
        return null;
      }
      return DegustationEnCours(
        code: j['code'] as String,
        nom: j['nom'] as String,
        carte: ScannedMenu.fromJson(Map<String, dynamic>.from(j['carte'] as Map)),
        expireLe: fin,
        sorties: {for (final s in j['sorties'] as List? ?? const []) s.toString()},
      );
    } catch (e) {
      AppLogger.warning('COMPTOIR', 'Dégustation gardée illisible : $e');
      return null;
    }
  }
}
