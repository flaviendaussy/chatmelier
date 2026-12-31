import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../domain/fin_de_soiree.dart';
import '../domain/menu_wine.dart';

/// Ce que l'ouverture d'une table rend.
class TableOuverte {
  final String sessionId;

  /// Six caractères à dire à voix haute. C'est lui qui remplace le QR quand la photo ne
  /// passe pas — lumière basse, écran rayé, téléphone sans appareil photo.
  final String code;

  final DateTime expireLe;

  const TableOuverte({
    required this.sessionId,
    required this.code,
    required this.expireLe,
  });
}

/// Ce qu'un invité reçoit en rejoignant.
class TableRejointe {
  final String sessionId;
  final ScannedMenu menu;
  final DateTime expireLe;

  const TableRejointe({
    required this.sessionId,
    required this.menu,
    required this.expireLe,
  });
}

/// Pourquoi rejoindre a échoué, en des termes qui veulent dire quelque chose.
enum EchecDeTable {
  /// Code inconnu, ou table expirée. Les deux appellent le même geste : redemander le code.
  introuvable,

  /// Le réseau, ou le serveur. Réessayer a un sens.
  reseau,
}

class TableSessionException implements Exception {
  final EchecDeTable cause;

  /// Ce que le serveur a répondu, pour les journaux (« Instance of 'TableSessionException' »
  /// ne disait rien, 05/10).
  final String? detail;
  const TableSessionException(this.cause, [this.detail]);

  @override
  String toString() => 'TableSessionException(${cause.name}${detail == null ? '' : ' : $detail'})';
}

/// Les tables de restaurant, côté serveur.
///
/// **Ce que ça remplace.** Une table n'existait que dans une `static Map` en mémoire du
/// téléphone hôte : l'invité ne pouvait recevoir la carte que par l'URL du QR — d'où la
/// compression et son plafond de seize vins — rien ne revenait en sens inverse, fermer
/// l'app perdait tout, et le « code de partage » affiché à l'écran ne correspondait à
/// rien. Le QR reste utile ; il n'est plus la seule voie.
class TableSessionService {
  final SupabaseClient _client;
  TableSessionService(this._client);

  /// Ouvre une table. Demande un compte — c'est l'hôte qui engage le repas.
  Future<TableOuverte> ouvrir({
    required String restaurantName,
    required ScannedMenu menu,
  }) async {
    try {
      final res = await _client.rpc('open_table_session', params: {
        'p_restaurant_name': restaurantName,
        'p_menu': menu.toJson(),
      });
      final row = _premiere(res);
      if (row == null) throw const TableSessionException(EchecDeTable.reseau);
      return TableOuverte(
        sessionId: row['session_id'].toString(),
        code: row['code'].toString(),
        expireLe: DateTime.tryParse(row['expires_at']?.toString() ?? '') ??
            DateTime.now().add(const Duration(hours: 4)),
      );
    } catch (e) {
      AppLogger.warning('TABLE', 'Ouverture impossible: $e');
      throw const TableSessionException(EchecDeTable.reseau);
    }
  }

  /// Rejoint une table par son code. Ne demande AUCUN compte : exiger une inscription au
  /// moment où l'on tend son téléphone à un ami tuerait la seule boucle virale du produit.
  Future<TableRejointe> rejoindre({
    required String code,
    required String nom,
    GuestProfile? profil,
  }) async {
    try {
      final res = await _client.rpc('join_table_session', params: {
        'p_code': code.trim().toUpperCase(),
        'p_guest_name': nom.trim(),
        'p_profile': profil?.toJson() ?? <String, dynamic>{},
      });
      final row = _premiere(res);
      if (row == null) {
        AppLogger.warning('TABLE', 'Jointure ($code) : le serveur n\'a rendu aucune table');
        throw const TableSessionException(EchecDeTable.introuvable, 'aucune ligne');
      }

      final brut = row['menu'];
      final menu = brut is Map
          ? ScannedMenu.fromJson(Map<String, dynamic>.from(brut))
          : null;
      if (menu == null || menu.wines.isEmpty) {
        // Une table sans carte lisible ne vaut pas mieux qu'une table absente : mieux vaut
        // le dire que d'ouvrir un écran vide.
        AppLogger.warning('TABLE',
            'Jointure ($code) : carte ${brut == null ? 'absente' : brut is Map ? 'sans vin' : 'illisible (${brut.runtimeType})'}');
        throw TableSessionException(EchecDeTable.introuvable, brut == null ? 'carte absente' : 'carte sans vin');
      }

      return TableRejointe(
        sessionId: row['session_id'].toString(),
        menu: menu,
        expireLe: DateTime.tryParse(row['expires_at']?.toString() ?? '') ??
            DateTime.now().add(const Duration(hours: 4)),
      );
    } on TableSessionException {
      rethrow;
    } catch (e) {
      // `table_introuvable` est levé par la fonction SQL ; tout le reste est du réseau.
      final introuvable = e.toString().contains('table_introuvable');
      AppLogger.warning('TABLE', 'Jointure impossible ($code): $e');
      throw TableSessionException(introuvable ? EchecDeTable.introuvable : EchecDeTable.reseau, '$e');
    }
  }

  /// La carte d'une table, lue par son code, sans s'y asseoir : l'invité arrivé par le QR
  /// la parcourt avant de se présenter. `null` si la lecture échoue — réseau, table
  /// expirée, ou fonction absente tant que la migration 054 n'est pas appliquée.
  Future<ScannedMenu?> lireCarte(String code) async {
    try {
      final res = await _client.rpc('lire_carte_de_table', params: {'p_code': code.trim().toUpperCase()});
      final brut = _premiere(res)?['menu'];
      if (brut is! Map) return null;
      final menu = ScannedMenu.fromJson(Map<String, dynamic>.from(brut));
      return menu.wines.isEmpty ? null : menu;
    } catch (e) {
      AppLogger.warning('TABLE', 'Carte de la table $code illisible avant de s\'asseoir : $e');
      return null;
    }
  }

  /// Qui est à table, et avec quels goûts.
  ///
  /// Le code est redemandé à chaque appel : c'est lui qui tient lieu d'autorisation, et un
  /// identifiant de session capté ailleurs ne doit pas suffire.
  /// Les convives de la table, ou `null` si la lecture a échoué (réseau, table expirée).
  /// Le sondage de l'écran s'espace sur `null` et journalise lui-même, une seule fois.
  Future<List<GuestProfile>?> lireConvives(String code) async {
    try {
      final res = await _client.rpc('read_table_session_guests', params: {
        'p_code': code.trim().toUpperCase(),
      });
      if (res is! List) return const [];
      return [
        for (final r in res)
          if (r is Map)
            GuestProfile.fromJson(
              r['guest_name']?.toString() ?? 'convive',
              {
                ...(r['profile'] is Map
                    ? Map<String, dynamic>.from(r['profile'] as Map)
                    : const <String, dynamic>{}),
                // Après le profil, pas avant : le profil principal s'appelle souvent
                // « Moi », et c'est le prénom donné à la table qui doit s'afficher.
                'name': r['guest_name'],
              },
            ),
      ];
    } catch (e) {
      AppLogger.debug('TABLE', 'Lecture des convives impossible ($code): $e');
      return null;
    }
  }

  Future<List<GuestProfile>> convives(String code) async => await lireConvives(code) ?? const [];

  /// La place qu'on a déjà à cette table, sous ce prénom (03/12) : se rasseoir ne doit pas effacer les verres
  /// déjà notés, ni « Je ne bois pas » ou un plat dits plus tôt — la page web relisait déjà la sienne.
  static Future<GuestProfile?> placeDe(TableSessionService service, String code, String nom) async {
    final n = nom.trim().toLowerCase();
    if (n.isEmpty) return null;
    final lus = await service.lireConvives(code);
    return lus?.where((g) => g.name.trim().toLowerCase() == n).firstOrNull;
  }

  /// [profil] complété de ce que la place existante savait déjà (verres, « Je ne bois pas », plat).
  static GuestProfile? avecLaPlace(GuestProfile? profil, GuestProfile? place) {
    if (place == null) return profil;
    if (profil == null) return place;
    return profil.copie(
      verres: {...place.verres, ...profil.verres},
      neBoitPas: place.neBoitPas || profil.neBoitPas,
      revele: place.revele || profil.revele,
      plat: profil.plat ?? place.plat,
    );
  }

  /// L'hôte indique ce que la table a commandé (V2.3 · E2) : chaque convive pourra le noter
  /// d'un geste. Une liste vide efface le choix. Vrai si le serveur l'a pris.
  Future<bool> choisirVins(String code, List<VinChoisi> vins) async {
    try {
      await _client.rpc('choisir_vins_de_table', params: {
        'p_code': code.trim().toUpperCase(),
        'p_choix': [for (final v in vins.take(3)) v.toJson()],
      });
      return true;
    } catch (e) {
      AppLogger.warning('TABLE', 'Choix des vins non enregistré ($code) : $e');
      return false;
    }
  }

  /// L'hôte retire un convive de sa table (audit 1.3, migration 20261202030000) : sa place
  /// part pour tous les téléphones. Vrai si le serveur l'a retirée ; faux sinon (réseau, table
  /// fermée, ou fonction absente tant que la migration n'est pas déployée).
  Future<bool> retirerConvive(String code, String nom) async {
    try {
      final res = await _client.rpc('retirer_de_la_table', params: {
        'p_code': code.trim().toUpperCase(),
        'p_nom': nom.trim(),
      });
      return res == true;
    } catch (e) {
      AppLogger.warning('TABLE', 'Convive non retiré de la table ($code) : $e');
      return false;
    }
  }

  /// L'hôte publie le résultat de sa table, pour la page invité (V2.3 · F1).
  Future<bool> publierResultat(String code, Map<String, dynamic> resultat) async {
    try {
      await _client.rpc('publier_resultat_table', params: {
        'p_code': code.trim().toUpperCase(),
        'p_resultat': resultat,
      });
      return true;
    } catch (e) {
      AppLogger.debug('TABLE', 'Résultat de la table non publié ($code) : $e');
      return false;
    }
  }

  /// Ce que la table a choisi et publié, ou `null` si la lecture échoue — réseau, table
  /// expirée, ou fonction absente tant que la migration 057 n'est pas appliquée.
  Future<EtatDeTable?> lireEtat(String code) async {
    try {
      final res = await _client.rpc('lire_etat_table', params: {'p_code': code.trim().toUpperCase()});
      final row = _premiere(res);
      return row == null ? null : EtatDeTable.fromRow(row);
    } catch (e) {
      AppLogger.debug('TABLE', 'État de la table illisible ($code) : $e');
      return null;
    }
  }

  /// Les fonctions renvoient une table d'une ligne ; PostgREST la rend en liste.
  static Map<String, dynamic>? _premiere(dynamic res) {
    if (res is List && res.isNotEmpty && res.first is Map) {
      return Map<String, dynamic>.from(res.first as Map);
    }
    if (res is Map) return Map<String, dynamic>.from(res);
    return null;
  }
}

final tableSessionServiceProvider = Provider<TableSessionService>((ref) {
  return TableSessionService(ref.read(supabaseProvider));
});
