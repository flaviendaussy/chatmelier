import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/app_logger.dart';

/// Le palais recopié côté serveur (migration 050, P6).
///
/// Le palais — profils de goût, registre des preuves, instantanés mensuels — vit dans le
/// téléphone. Jusqu'au 29/09 il n'en sortait pas : « ajoutez votre adresse pour retrouver
/// votre soirée ailleurs » gardait le compte, pas le palais, et vider son cache le
/// détruisait. Désormais chaque sauvegarde en envoie une copie (regroupée, quelques
/// secondes après), et un appareil vierge la rapatrie.
///
/// Règle de prudence : on ne remplace jamais un palais local qui a de vraies observations
/// par celui du serveur — sauf reprise explicite d'une soirée (code de reprise), ou si un
/// autre appareil y a écrit depuis un palais plus riche.
///
/// Un palais ne part que s'il a changé depuis le dernier envoi (30/11). Jusqu'à la 88, chaque
/// appareil renvoyait le sien à chaque lancement, même vieux de deux mois : le dernier lancé
/// effaçait ce que les autres avaient appris.
class PalaisDistant {
  /// Les trois mémoires du téléphone, dans l'ordre des colonnes de `palais_utilisateur`.
  static const Map<String, String> colonnes = {
    'chatmelier_taste_profiles_v2': 'profils',
    'chatmelier_taste_evidence_v1': 'preuves',
    'chatmelier_taste_history_v1': 'historique',
    // Les places données à la main sur la carte des goûts (083) : elles ne vivaient que sur ce
    // téléphone, et un nouvel appareil montrait une autre carte.
    'chatmelier_corrections_carte_v1': 'corrections',
  };

  /// Faux si le serveur n'a pas (encore) la colonne `corrections` : migration 083 non collée.
  static bool _corrections = true;

  /// Le compte à qui appartient le palais local. Sur un téléphone partagé, le palais de
  /// l'un ne doit jamais partir dans le compte de l'autre.
  static const String cleProprietaire = 'chatmelier_palais_proprietaire';

  /// Le palais tel que le serveur l'a reçu ou donné pour la dernière fois, et quand.
  static const String cleEmpreinte = 'chatmelier_palais_empreinte_envoyee';
  static const String cleMajLe = 'chatmelier_palais_maj_le';

  /// Le palais local remplacé par celui du serveur, au cas où.
  static const String cleSauvegarde = 'chatmelier_palais_avant_rapatriement';

  /// Allumé par `main.dart` seulement : dans les tests, pas d'envoi ni de minuterie.
  static bool actif = false;

  /// Un événement à chaque palais rapatrié : les écrans qui l'affichent se rechargent.
  static final StreamController<int> _rapatriements = StreamController<int>.broadcast();
  static Stream<int> get rapatriements => _rapatriements.stream;
  static int _n = 0;

  static const Duration delaiDeRegroupement = Duration(seconds: 3);
  static Timer? _minuterie;

  /// Vrai si le serveur n'a pas (encore) la table : migration 050 non appliquée. Le
  /// service se tait alors pour la session, au lieu d'écrire un avertissement à chaque
  /// dégustation.
  static bool _tableAbsente = false;

  static bool _estTableAbsente(Object e) {
    final t = e.toString();
    return t.contains('palais_utilisateur') &&
        (t.contains('does not exist') || t.contains('Could not find') || t.contains('PGRST205') || t.contains('42P01'));
  }

  @visibleForTesting
  static SupabaseClient? clientDEssai;

  static SupabaseClient? _client() {
    if (clientDEssai != null) return clientDEssai;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Après une sauvegarde locale : un envoi, regroupé avec les sauvegardes voisines
  /// (une dégustation écrit profil, preuves et historique en quelques millisecondes).
  static void planifierEnvoi() {
    if (!actif) return;
    _minuterie?.cancel();
    _minuterie = Timer(delaiDeRegroupement, () => unawaited(envoyer()));
  }

  /// L'empreinte du palais local, pour ce compte.
  static String _empreinte(SharedPreferences prefs, String moi) =>
      sha1.convert(utf8.encode('$moi|${colonnes.keys.map((c) => prefs.getString(c) ?? '').join('|')}')).toString();

  /// Au lancement. Un palais déjà au serveur (c'était le cas de tous jusqu'à la 88) n'y retourne
  /// pas ; on note seulement qu'il y est.
  static Future<bool> envoyerAuLancement() async {
    final moi = _client()?.auth.currentUser;
    if (moi == null) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(cleEmpreinte) == null && prefs.getString(cleProprietaire) == moi.id) {
      await prefs.setString(cleEmpreinte, _empreinte(prefs, moi.id));
      return false;
    }
    return envoyer();
  }

  /// Envoie tout de suite ce que le téléphone sait, si le serveur ne l'a pas déjà. Faux sans
  /// session ou en cas d'échec : la prochaine sauvegarde réessaiera.
  static Future<bool> envoyer() async {
    final client = _client();
    final moi = client?.auth.currentUser;
    if (client == null || moi == null || _tableAbsente) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final proprietaire = prefs.getString(cleProprietaire);
      if (proprietaire != null && proprietaire != moi.id) {
        // Le palais local est celui d'un autre compte : on ne l'envoie pas ici.
        return false;
      }
      final empreinte = _empreinte(prefs, moi.id);
      if (prefs.getString(cleEmpreinte) == empreinte) return true;
      if (await _unAutreAppareilEnSaitPlus(client, moi.id, prefs)) return false;
      final maintenant = DateTime.now().toUtc();
      final ligne = <String, dynamic>{
        'user_id': moi.id,
        'maj_le': maintenant.toIso8601String(),
        for (final e in colonnes.entries)
          if (e.value != 'corrections') e.value: _lire(prefs.getString(e.key)),
      };
      final corrections = {'corrections': _lire(prefs.getString('chatmelier_corrections_carte_v1'), vide: const <String, dynamic>{})};
      try {
        await client.from('palais_utilisateur').upsert({...ligne, if (_corrections) ...corrections});
      } on PostgrestException catch (e) {
        // PGRST204 : la colonne manque. Le reste du palais part quand même.
        if (!_corrections || (e.code != 'PGRST204' && !e.message.contains('corrections'))) rethrow;
        _corrections = false;
        await client.from('palais_utilisateur').upsert(ligne);
      }
      await prefs.setString(cleProprietaire, moi.id);
      await prefs.setString(cleEmpreinte, empreinte);
      await prefs.setInt(cleMajLe, maintenant.millisecondsSinceEpoch);
      return true;
    } catch (e) {
      if (_estTableAbsente(e)) {
        _tableAbsente = true;
        AppLogger.info('PALAIS', 'Palais côté serveur indisponible (migration 050 absente)');
      } else {
        AppLogger.warning('PALAIS', 'Copie du palais impossible : $e');
      }
      return false;
    }
  }

  /// Un autre appareil a-t-il écrit, depuis, un palais plus riche que celui-ci ? On le prend alors,
  /// au lieu de l'écraser par le nôtre (l'ancien est gardé de côté).
  static Future<bool> _unAutreAppareilEnSaitPlus(SupabaseClient client, String moi, SharedPreferences prefs) async {
    final ligne = await client.from('palais_utilisateur').select('maj_le, profils').eq('user_id', moi).maybeSingle();
    final ecrit = DateTime.tryParse('${ligne?['maj_le'] ?? ''}')?.millisecondsSinceEpoch;
    if (ligne == null || ecrit == null) return false;
    final connu = prefs.getInt(cleMajLe);
    if (connu != null && (ecrit - connu).abs() < 1000) return false;
    final la = richesse(jsonEncode(ligne['profils']));
    final ici = richesse(prefs.getString(colonnes.keys.first));
    if (la <= ici) return false;
    AppLogger.info('PALAIS', 'Palais plus riche au serveur ($la observations, $ici ici) : il revient sur cet appareil');
    await prefs.setString(cleSauvegarde, jsonEncode({for (final c in colonnes.keys) c: prefs.getString(c)}));
    return recuperer(forcer: true);
  }

  /// Rapatrie le palais du serveur.
  ///
  /// Sans [forcer], seulement si le palais local est vierge (appareil neuf, cache vidé)
  /// ou s'il appartient à un autre compte ; avec [forcer] (reprise d'une soirée), toujours.
  static Future<bool> recuperer({bool forcer = false}) async {
    final client = _client();
    final moi = client?.auth.currentUser;
    if (client == null || moi == null || _tableAbsente) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final proprietaire = prefs.getString(cleProprietaire);
      final dUnAutre = proprietaire != null && proprietaire != moi.id;
      final remplacer = forcer || dUnAutre;
      if (!remplacer && !vierge(prefs.getString(colonnes.keys.first))) return false;

      final ligne = await client.from('palais_utilisateur').select().eq('user_id', moi.id).maybeSingle();
      if (ligne == null) {
        if (!dUnAutre) return false;
        // Le palais de l'autre compte est à l'abri sur son compte (il l'a envoyé, sinon
        // il n'en serait pas propriétaire) : celui-ci repart d'une page blanche.
        for (final cle in colonnes.keys) {
          await prefs.remove(cle);
        }
        await prefs.remove(cleEmpreinte);
        await prefs.remove(cleMajLe);
        await prefs.setString(cleProprietaire, moi.id);
        _annoncer();
        return true;
      }
      if (!remplacer && vierge(jsonEncode(ligne['profils']))) return false; // rien de mieux là-haut
      for (final e in colonnes.entries) {
        final valeur = ligne[e.value];
        if ((valeur is List && valeur.isNotEmpty) || (valeur is Map && valeur.isNotEmpty)) {
          await prefs.setString(e.key, jsonEncode(valeur));
        } else if (remplacer && ligne.containsKey(e.value)) {
          await prefs.remove(e.key);
        }
      }
      await prefs.setString(cleProprietaire, moi.id);
      await prefs.setString(cleEmpreinte, _empreinte(prefs, moi.id));
      final ecrit = DateTime.tryParse('${ligne['maj_le'] ?? ''}')?.millisecondsSinceEpoch;
      if (ecrit != null) await prefs.setInt(cleMajLe, ecrit);
      AppLogger.info('PALAIS', forcer ? 'Palais repris d\'une soirée' : 'Palais rapatrié sur cet appareil');
      _annoncer();
      return true;
    } catch (e) {
      if (_estTableAbsente(e)) {
        _tableAbsente = true;
      } else {
        AppLogger.warning('PALAIS', 'Rapatriement du palais impossible : $e');
      }
      return false;
    }
  }

  static void _annoncer() => _rapatriements.add(++_n);

  static dynamic _lire(String? brut, {Object vide = const []}) {
    if (brut == null || brut.isEmpty) return vide;
    try {
      return jsonDecode(brut);
    } catch (_) {
      return vide;
    }
  }

  /// Le palais est au serveur : ce téléphone peut l'oublier (déconnexion). Il en reviendra à la
  /// prochaine connexion, à jour de ce que les autres appareils auront appris.
  static Future<void> oublierIci(SharedPreferences prefs) async {
    for (final cle in [...colonnes.keys, cleProprietaire, cleEmpreinte, cleMajLe, cleSauvegarde]) {
      await prefs.remove(cle);
    }
  }

  /// Un palais (JSON des profils) est vierge s'il n'a encore rien appris : aucun
  /// questionnaire, aucune observation, sur aucun profil.
  static bool vierge(String? jsonProfils) {
    if (jsonProfils == null || jsonProfils.isEmpty) return true;
    final dynamic liste;
    try {
      liste = jsonDecode(jsonProfils);
    } catch (_) {
      return true;
    }
    if (liste is! List || liste.isEmpty) return true;
    for (final p in liste) {
      if (p is! Map) continue;
      if (((p['questionnaires_completed'] as num?) ?? 0) > 0) return false;
      final obs = p['axis_observations'];
      if (obs is Map && obs.values.any((v) => v is num && v > 0)) return false;
      // V2.6 : les observations par famille, et un palais appris. Une simple déclaration
      // (le palais de départ) ne retient pas un palais appris ailleurs.
      final parFamille = p['observations_palais'];
      if (parFamille is Map && parFamille.values.any((m) => m is Map && m.values.any((v) => v is num && v > 0))) {
        return false;
      }
      final palais = p['palais'];
      if (palais is Map && palais.values.any((m) => m is Map && m.isNotEmpty)) return false;
    }
    return true;
  }

  /// Ce qu'un palais (JSON des profils) a appris, en nombre : questionnaires et observations.
  static int richesse(String? jsonProfils) {
    if (jsonProfils == null || jsonProfils.isEmpty) return 0;
    final dynamic liste;
    try {
      liste = jsonDecode(jsonProfils);
    } catch (_) {
      return 0;
    }
    if (liste is! List) return 0;
    var n = 0;
    void compter(Object? x) {
      if (x is num) {
        n += x.toInt();
      } else if (x is Map) {
        x.values.forEach(compter);
      }
    }

    for (final p in liste) {
      if (p is! Map) continue;
      compter(p['questionnaires_completed']);
      compter(p['axis_observations']);
      compter(p['observations_palais']);
    }
    return n;
  }
}
