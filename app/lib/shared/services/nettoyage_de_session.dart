import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/app_logger.dart';

/// Un compte, un téléphone (audit du 01/12) : ce qu'un compte a laissé sur l'appareil ne se montre
/// pas à un autre, et ne part pas dans son compte.
///
/// Cave, journal, file d'attente, palais, corrections, cartes récentes, amis… vivaient sous des clés
/// communes : après une déconnexion, le compte suivant voyait la cave du précédent, et synchronisait
/// ses bouteilles dans la sienne.
///
/// Ce qui n'est que sur ce téléphone (une bouteille ajoutée hors ligne, un lieu mémorisé) n'est pas
/// perdu pour autant : rangé dans un coffre au nom du compte, il lui revient à sa prochaine connexion
/// ici. Supprimer son compte vide aussi le coffre.
class NettoyageDeSession {
  NettoyageDeSession._();

  /// Les copies de ce que le serveur garde : effacées, elles se relisent.
  static const prefixesDeCopies = [
    'chatmelier_cached_',
    'chatmelier_envies_vins_v1_',
    'chatmelier_envies_vins_pending_v1_',
    'chatmelier_tasting_comparisons_v3_',
    'chatmelier_tasting_comparisons_pending_v3_',
    'chatmelier_reperes_boissons_v3_',
  ];

  /// Ce qui appartient au compte, sous une clé commune.
  static const clesDuCompte = <String>[
    'chatmelier_offline_sync_queue',
    'chatmelier_pending_resolution_wines',
    'chatmelier_last_selected_cellar_id',
    'chatmelier_last_furniture_by_cellar_v1',
    'chatmelier_corrections_carte_v1',
    'chatmelier_verres_de_la_soiree_v1',
    'chatmelier_recent_menus_v1',
    // Les vins consultés au scan (05/12) : sur ce téléphone, pour ce compte.
    'chatmelier_consultations_recentes_v1',
    // Les étiquettes photographiées sans réseau (31/12).
    'chatmelier_etiquettes_en_attente_v1',
    // Les rayons photographiés sans réseau, ceux déjà lus, et les paires de vins déjà demandées (31/12).
    'chatmelier_rayon_photos_en_attente_v1',
    'chatmelier_rayons_recents_v1',
    'chatmelier_preferences_demandees_v1',
    // La dégustation à plusieurs qu'on peut reprendre (31/12).
    'chatmelier_degustation_en_cours_v1',
    'chatmelier_rappel_deguster_v1',
    'chatmelier_friends_cache_v2',
    'chatmelier_dismissed_notification_ids_v1',
    'chatmelier_active_aeration_timer_v1',
    'chatmelier_invitations_notees_v1',
    'chatmelier_seen_badge_ids',
    'chatmelier_badge_tracker_initialized',
    'chatmelier_badges_enabled_v1',
    'chatmelier_scanned_labels_count_v1',
    'chatmelier_favorite_wine_ids',
    'chatmelier_favoris_en_attente',
    'chatmelier_favoris_verses',
    'chatmelier_wine_merchants_v1',
    'chatmelier_custom_places_v1',
    'chatmelier_is_premium_mode',
    'chatmelier_palais_de_depart_propose',
    'chatmelier_usage_de_l_app_v1',
    'chatmelier_taste_profiles_v2',
    'chatmelier_taste_evidence_v1',
    'chatmelier_taste_history_v1',
    'chatmelier_palais_proprietaire',
    'chatmelier_palais_empreinte_envoyee',
    'chatmelier_palais_maj_le',
    'chatmelier_palais_avant_rapatriement',
    'pending_tasting_notifications',
    'retours_en_attente_v1',
    'digest_apogee_calcule_le',
  ];

  /// Le compte à qui est ce que garde ce téléphone.
  static const cleCompte = 'chatmelier_compte_du_telephone';
  static const _cleCoffres = 'chatmelier_coffres_v1';

  /// Au plus trois comptes gardent un coffre sur un téléphone : au-delà, le plus ancien part.
  static const _coffresAuPlus = 3;

  /// Un événement à chaque nettoyage : les écrans oublient ce qu'ils avaient lu.
  static final _nettoyages = StreamController<void>.broadcast();
  static Stream<void> get nettoyages => _nettoyages.stream;

  static Map<String, dynamic> _coffres(SharedPreferences prefs) {
    try {
      final j = jsonDecode(prefs.getString(_cleCoffres) ?? '{}');
      return j is Map ? Map<String, dynamic>.from(j) : {};
    } catch (_) {
      return {};
    }
  }

  static Future<void> _effacer(SharedPreferences prefs) async {
    for (final cle in prefs.getKeys().toList()) {
      if (clesDuCompte.contains(cle) || prefixesDeCopies.any(cle.startsWith)) await prefs.remove(cle);
    }
  }

  /// Range ce que ce compte a sur le téléphone, puis l'efface de la vue.
  static Future<void> ranger(SharedPreferences prefs, String compte) async {
    final contenu = <String, dynamic>{};
    for (final cle in clesDuCompte) {
      final v = prefs.get(cle);
      if (v == null || (v is String && (v.isEmpty || v == '[]' || v == '{}')) || (v is List && v.isEmpty)) continue;
      contenu[cle] = v;
    }
    final coffres = _coffres(prefs)..remove(compte);
    if (contenu.isNotEmpty) coffres[compte] = contenu;
    while (coffres.length > _coffresAuPlus) {
      coffres.remove(coffres.keys.first);
    }
    await prefs.setString(_cleCoffres, jsonEncode(coffres));
    await _effacer(prefs);
  }

  /// Rend à un compte ce qu'il avait laissé ici. Ce qui est déjà sur le téléphone l'emporte.
  static Future<void> _rendre(SharedPreferences prefs, String compte) async {
    final coffres = _coffres(prefs);
    final contenu = coffres.remove(compte);
    if (contenu is! Map) return;
    for (final e in contenu.entries) {
      final cle = '${e.key}';
      if (!clesDuCompte.contains(cle) || prefs.containsKey(cle)) continue;
      switch (e.value) {
        case final String s:
          await prefs.setString(cle, s);
        case final bool b:
          await prefs.setBool(cle, b);
        case final int n:
          await prefs.setInt(cle, n);
        case final double d:
          await prefs.setDouble(cle, d);
        case final List l:
          await prefs.setStringList(cle, [for (final x in l) '$x']);
      }
    }
    await prefs.setString(_cleCoffres, jsonEncode(coffres));
    AppLogger.info('SESSION', 'Ce que ce compte avait laissé sur ce téléphone lui est rendu');
  }

  /// À chaque connexion connue. Un autre compte que celui d'avant : le précédent est rangé, et celui
  /// qui arrive retrouve ce qu'il avait laissé. Rend vrai si le téléphone a changé de mains.
  static Future<bool> auCompte(SharedPreferences prefs, String? compte) async {
    if (compte == null) return false;
    final avant = prefs.getString(cleCompte);
    if (avant == compte) return false;
    if (avant != null) {
      AppLogger.info('SESSION', 'Autre compte sur ce téléphone : le précédent est rangé');
      await ranger(prefs, avant);
    }
    await prefs.setString(cleCompte, compte);
    await _rendre(prefs, compte);
    if (avant != null) _nettoyages.add(null);
    return avant != null;
  }

  /// À la déconnexion : ce téléphone n'est plus à personne.
  static Future<void> fermer(SharedPreferences prefs, String? compte) async {
    if (compte != null) {
      await ranger(prefs, compte);
    } else {
      await _effacer(prefs);
    }
    await prefs.remove(cleCompte);
    _nettoyages.add(null);
  }

  /// Le compte est supprimé : plus rien de lui ici, coffre compris.
  static Future<void> oublier(SharedPreferences prefs, String compte) async {
    await _effacer(prefs);
    final coffres = _coffres(prefs)..remove(compte);
    await prefs.setString(_cleCoffres, jsonEncode(coffres));
    for (final cle in prefs.getKeys().toList()) {
      if (cle.endsWith('_$compte') || cle.contains(compte)) await prefs.remove(cle);
    }
    await prefs.remove(cleCompte);
    _nettoyages.add(null);
  }

  /// Après une fermeture, ce qu'un chargement en cours aurait réécrit entre-temps.
  static Future<void> repasser(SharedPreferences prefs) => _effacer(prefs);
}
