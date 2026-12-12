import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/cellar_furniture.dart';

/// Mémorise le dernier meuble utilisé par cave sur ce téléphone (retour du 12/12).
///
/// Un cache en mémoire évite tout scintillement à la réouverture du rayonnage pendant la session ;
/// la persistance dans `SharedPreferences` (rattachée au compte via `NettoyageDeSession`) le
/// retrouve au redémarrage.
class DernierMeubleUtilise {
  DernierMeubleUtilise._();

  static const cle = 'chatmelier_last_furniture_by_cellar_v1';

  static final Map<String, String> _memoire = {};

  /// Lecture synchrone depuis le cache de session, si déjà connu.
  static String? memoire(String cellarId) => cellarId.isEmpty ? null : _memoire[cellarId];

  /// Vide le cache en mémoire (changement de compte, déconnexion ou essais).
  static void reinitialiserMemoire() => _memoire.clear();

  /// Lit le dernier meuble utilisé pour [cellarId] (mémoire d'abord, puis disque).
  static Future<String?> lire(String cellarId) async {
    if (cellarId.isEmpty) return null;
    final enMemoire = _memoire[cellarId];
    if (enMemoire != null && enMemoire.isNotEmpty) return enMemoire;
    try {
      final prefs = await SharedPreferences.getInstance();
      final carte = _decoder(prefs.getString(cle));
      _memoire.addAll(carte);
      return carte[cellarId];
    } catch (_) {
      return null;
    }
  }

  /// Enregistre [furnitureId] comme dernier meuble utilisé pour [cellarId].
  static Future<void> enregistrer(String cellarId, String furnitureId) async {
    if (cellarId.isEmpty || furnitureId.isEmpty) return;
    _memoire[cellarId] = furnitureId;
    try {
      final prefs = await SharedPreferences.getInstance();
      final carte = _decoder(prefs.getString(cle));
      carte[cellarId] = furnitureId;
      await prefs.setString(cle, jsonEncode(carte));
    } catch (_) {
      // Le cache en mémoire reste actif pour la session.
    }
  }

  /// Choisit le meuble à ouvrir :
  /// 1. [initialFurnitureId] s'il existe encore dans [meubles] (ex. meuble actuel de la bouteille) ;
  /// 2. [dernierUtilise] s'il existe encore dans [meubles] ;
  /// 3. le premier meuble de la cave sinon.
  static String? choisir({
    String? initialFurnitureId,
    String? dernierUtilise,
    required List<CellarFurniture> meubles,
  }) {
    if (meubles.isEmpty) return null;
    bool existe(String? id) => id != null && id.isNotEmpty && meubles.any((m) => m.id == id);
    if (existe(initialFurnitureId)) return initialFurnitureId;
    if (existe(dernierUtilise)) return dernierUtilise;
    return meubles.first.id;
  }

  static Map<String, String> _decoder(String? brut) {
    if (brut == null || brut.isEmpty) return {};
    try {
      final j = jsonDecode(brut);
      if (j is! Map) return {};
      return {
        for (final e in j.entries)
          if (e.key is String && e.value is String && (e.key as String).isNotEmpty && (e.value as String).isNotEmpty)
            e.key as String: e.value as String,
      };
    } catch (_) {
      return {};
    }
  }
}
