import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/domain/user_profile.dart';
import '../../journal/domain/tasting_entry.dart';
import '../domain/cellar_access_request.dart';
import '../domain/friend.dart';
import '../domain/user_notification.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';

final friendsRepositoryProvider = Provider<FriendsRepository>((ref) {
  final client = ref.watch(supabaseProvider);
  return FriendsRepository(client);
});

/// Les vins goûtés d'un ami, par son identifiant de compte (ses courbes de goût ; 02/12).
final vinsGoutesDUnAmiProvider = FutureProvider.autoDispose.family<List<TastingEntry>, String>(
    (ref, amiId) => ref.read(friendsRepositoryProvider).vinsGoutesDUnAmi(amiId));

final friendsListProvider = FutureProvider<List<Friend>>((ref) async {
  final repo = ref.watch(friendsRepositoryProvider);
  return repo.getFriends();
});

/// Le palais principal d'un ami (V2.4 · R5, migration 067), par son identifiant ; nul s'il
/// n'en a pas encore, ou tant que la migration n'est pas appliquée.
final palaisDUnAmiProvider = FutureProvider.family<TasteProfile?, String>((ref, amiId) async {
  final amis = await ref.watch(friendsListProvider.future);
  final ami = amis.where((a) => a.friendUserId == amiId).firstOrNull;
  if (ami == null) return null;
  return ref.read(friendsRepositoryProvider).palaisDUnAmi(ami);
});

/// Les palais de tous ses amis, pour le radar comparatif (« I want to have Caro suggested for
/// the overlay since she's my friend », 04/10).
final palaisDesAmisProvider = FutureProvider<List<TasteProfile>>((ref) async {
  final amis = await ref.watch(friendsListProvider.future);
  final repo = ref.read(friendsRepositoryProvider);
  final palais = await Future.wait([for (final a in amis.where((a) => a.isAccepted)) repo.palaisDUnAmi(a)]);
  return palais.whereType<TasteProfile>().toList();
});

final pendingIncomingRequestsProvider = FutureProvider<List<Friend>>((ref) async {
  final repo = ref.watch(friendsRepositoryProvider);
  return repo.getPendingIncomingRequests();
});

final pendingOutgoingRequestsProvider = FutureProvider<List<Friend>>((ref) async {
  final repo = ref.watch(friendsRepositoryProvider);
  return repo.getPendingOutgoingRequests();
});

final incomingCellarRequestsProvider = FutureProvider<List<CellarAccessRequest>>((ref) async {
  final repo = ref.watch(friendsRepositoryProvider);
  return repo.getIncomingCellarRequests();
});

final userNotificationsProvider = FutureProvider<List<UserNotification>>((ref) async {
  final repo = ref.watch(friendsRepositoryProvider);
  return repo.getUserNotifications();
});

/// Tracks IDs of notifications / requests dismissed by the user for later
final dismissedNotificationIdsProvider = StateNotifierProvider<DismissedNotificationIdsNotifier, Set<String>>((ref) {
  return DismissedNotificationIdsNotifier();
});

class DismissedNotificationIdsNotifier extends StateNotifier<Set<String>> {
  static const _key = 'chatmelier_dismissed_notification_ids_v1';
  DismissedNotificationIdsNotifier() : super({}) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_key) ?? [];
    if (mounted) {
      state = list.toSet();
    }
  }

  Future<void> dismiss(String id) async {
    final updated = Set<String>.from(state)..add(id);
    state = updated;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, updated.toList());
  }

  Future<void> undismiss(String id) async {
    final updated = Set<String>.from(state)..remove(id);
    state = updated;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, updated.toList());
  }

  Future<void> clearAll() async {
    state = {};
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

/// Global computed badge count for the Notification Bell
final unreadNotificationsCountProvider = Provider<int>((ref) {
  final incomingFriends = ref.watch(pendingIncomingRequestsProvider).valueOrNull ?? [];
  final incomingCellar = ref.watch(incomingCellarRequestsProvider).valueOrNull ?? [];
  final notifications = ref.watch(userNotificationsProvider).valueOrNull ?? [];
  final dismissed = ref.watch(dismissedNotificationIdsProvider);

  final activeFriendsCount = incomingFriends.where((f) => !dismissed.contains(f.id) && !dismissed.contains(f.friendUserId)).length;
  final activeCellarCount = incomingCellar.where((c) => !dismissed.contains(c.id)).length;
  final unreadNotifsCount = notifications.where((n) => !n.isRead && !dismissed.contains(n.id)).length;

  return activeFriendsCount + activeCellarCount + unreadNotifsCount;
});

/// Refreshes all friend and notification providers across the app
void refreshFriendsAndNotifications(WidgetRef ref) {
  ref.invalidate(friendsListProvider);
  ref.invalidate(pendingIncomingRequestsProvider);
  ref.invalidate(pendingOutgoingRequestsProvider);
  ref.invalidate(incomingCellarRequestsProvider);
  ref.invalidate(userNotificationsProvider);
}

class FriendsRepository {
  /// Une fonction du serveur pas encore installée (PGRST202) : l'ancien chemin prend le relais.
  static bool _fonctionAbsente(PostgrestException e) =>
      e.code == 'PGRST202' || e.message.contains('Could not find the function');

  /// 8 s et non plus 3 : ces lectures partent en arrière-plan, souvent au démarrage, en même
  /// temps que la cave. À 3 s, six personnes ont cumulé environ 200 dépassements en 21 jours
  /// (journaux du 30/09), sans rien de cassé pour autant.
  static const _delaiReseau = Duration(seconds: 8);

  /// Un compte nommé, connecté : les tables amitiés / notifications sont refusées au rôle
  /// `anon` et aux invités anonymes (erreurs `42501` du 12/12).
  User? get _utilisateurConnecte {
    final user = _client.auth.currentUser;
    if (user == null || user.isAnonymous) return null;
    return user;
  }

  /// Un délai dépassé sur le réseau mobile n'est pas une anomalie : il se note sans alerter.
  /// Un `42501` après déconnexion (requête partie juste avant) ne mérite pas non plus d'alerte.
  void _journaliserEchec(String quoi, Object e) {
    if (e is TimeoutException) {
      AppLogger.info('FRIENDS', '$quoi : délai dépassé');
    } else if (e is PostgrestException && e.code == '42501' && _utilisateurConnecte == null) {
      AppLogger.debug('FRIENDS', '$quoi (session fermée) : ${e.message}');
    } else {
      AppLogger.warning('FRIENDS', '$quoi: $e');
    }
  }

  final SupabaseClient _client;
  static const String _cacheKey = 'chatmelier_friends_cache_v2';

  FriendsRepository(this._client);

  // ---------------------------------------------------------------------------
  // Local Cache Helpers
  // ---------------------------------------------------------------------------
  Future<List<Friend>> _loadCachedFriends() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> list = jsonDecode(raw);
        return list.map((e) => Friend.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (e) {
      AppLogger.warning('FRIENDS', 'Error reading cached friends: $e');
    }
    return [];
  }

  Future<void> _saveCachedFriends(List<Friend> friends) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = jsonEncode(friends.map((f) => f.toJson()).toList());
      await prefs.setString(_cacheKey, jsonStr);
    } catch (e) {
      AppLogger.error('FRIENDS', 'Error caching friends', e);
    }
  }

  static ({String displayName, String username, String? avatarUrl, String? phone, String? email}) _extractProfileData(Map<String, dynamic> map) {
    String name = map['display_name'] as String? ?? 'Ami';
    String? user = map['username'] as String?;
    String? avatar = map['avatar_url'] as String?;
    String? phone = map['phone_number'] as String?;
    String? email = map['email'] as String?;

    if (avatar != null && avatar.startsWith('meta://')) {
      try {
        final queryStr = avatar.contains('?') ? avatar.substring(avatar.indexOf('?') + 1) : avatar.substring(7);
        final uriParams = Uri.splitQueryString(queryStr);
        user ??= uriParams['u'] ?? uriParams['username'];
        phone ??= uriParams['p'] ?? uriParams['phone'];
        email ??= uriParams['e'] ?? uriParams['email'];
        avatar = uriParams['avatar'];
      } catch (e) {
        AppLogger.debug('FRIENDS', 'Repli : $e');
      }
    }

    return (
      displayName: name,
      username: (user ?? '').replaceAll('@', '').toLowerCase(),
      avatarUrl: avatar,
      phone: phone,
      email: email,
    );
  }

  // ---------------------------------------------------------------------------
  // 1. Get Accepted Friends List (with Cellar Sharing Roles)
  // ---------------------------------------------------------------------------
  /// Retourne immédiatement les amis mis en cache localement (0 ms réseau).
  Future<List<Friend>> getCachedFriends() => _loadCachedFriends();

  Future<List<Friend>> getFriends() async {
    final user = _utilisateurConnecte;

    if (user != null) {
      try {
        // Query accepted friendships where user is either sender or receiver
        final res = await _client
            .from('friendships')
            .select('''
              id, user_id, friend_id, status, created_at,
              requester:profiles!friendships_user_id_fkey(id, display_name, avatar_url),
              recipient:profiles!friendships_friend_id_fkey(id, display_name, avatar_url)
            ''')
            .or('user_id.eq.${user.id},friend_id.eq.${user.id}')
            .eq('status', 'accepted')
            .timeout(_delaiReseau);

        final List<Friend> friendsList = [];

        // Fetch user's accessible shared cellars to determine roles
        Map<String, String> friendCellarRoles = {};
        Map<String, String> friendCellarIds = {};
        Map<String, String> friendCellarNames = {};
        // Qui a accès à mes caves (celles que je possède ou administre) : le bouton « Partager ma cave ».
        final rolesDansMesCaves = <String, String>{};

        try {
          final membersRes = await _client
              .from('cellar_members')
              .select('cellar_id, role, cellars(id, name, owner_id)')
              .eq('user_id', user.id);

          final mesCaves = <String>{
            for (final row in (membersRes as List<dynamic>))
              if (row['role'] == 'admin' || (row['cellars'] as Map<String, dynamic>?)?['owner_id'] == user.id)
                '${row['cellar_id']}',
          };
          if (mesCaves.isNotEmpty) {
            try {
              final membres = await _client
                  .from('cellar_members')
                  .select('user_id, role')
                  .inFilter('cellar_id', mesCaves.toList())
                  .timeout(_delaiReseau);
              rolesDansMesCaves.addAll(rolesDesMembres(membres as List<dynamic>, moi: user.id));
            } catch (e) {
              AppLogger.debug('FRIENDS', 'Membres de mes caves illisibles : $e');
            }
          }

          for (final row in membersRes) {
            final cellar = row['cellars'] as Map<String, dynamic>?;
            if (cellar != null) {
              final ownerId = cellar['owner_id']?.toString() ?? '';
              friendCellarRoles[ownerId] = row['role']?.toString() ?? 'viewer';
              friendCellarIds[ownerId] = cellar['id']?.toString() ?? '';
              friendCellarNames[ownerId] = cellar['name']?.toString() ?? tr('Cave Partagée', 'Shared cellar');
            }
          }
        } catch (e) {
        AppLogger.debug('FRIENDS', 'Repli : $e');
      }

        for (final row in (res as List<dynamic>)) {
          final map = row as Map<String, dynamic>;
          final isSender = map['user_id'] == user.id;
          final friendProfile = isSender ? map['recipient'] as Map<String, dynamic>? : map['requester'] as Map<String, dynamic>?;

          if (friendProfile != null) {
            final friendId = friendProfile['id']?.toString() ?? (isSender ? map['friend_id'] : map['user_id'])?.toString() ?? '';
            final role = friendCellarRoles[friendId] ?? 'none';
            final extracted = _extractProfileData(friendProfile);
            // Le palais complet vit dans la table `taste_profiles` et se lit via la RPC
            // `palais_d_un_ami` (hydratation ciblée via `hydraterPalais`).
            final taste = TasteProfile(id: friendId, name: extracted.displayName);

            friendsList.add(
              Friend(
                id: map['id']?.toString() ?? '',
                friendUserId: friendId,
                displayName: extracted.displayName,
                username: extracted.username,
                avatarUrl: extracted.avatarUrl,
                phoneNumber: extracted.phone,
                email: extracted.email,
                tasteProfile: taste,
                status: 'accepted',
                cellarAccessRole: role,
                roleDansMaCave: rolesDansMesCaves[friendId] ?? 'none',
                friendCellarId: friendCellarIds[friendId],
                friendCellarName: friendCellarNames[friendId],
                createdAt: map['created_at'] != null ? DateTime.tryParse(map['created_at'].toString()) : DateTime.now(),
              ),
            );
          }
        }

        await _saveCachedFriends(friendsList);
        return friendsList;
      } catch (e) {
        _journaliserEchec('Could not fetch remote friends, using cache', e);
        return _loadCachedFriends();
      }
    }

    return _loadCachedFriends();
  }

  // ---------------------------------------------------------------------------
  // 2. Pending Incoming Friend Requests (Must be accepted by current user)
  // ---------------------------------------------------------------------------
  Future<List<Friend>> getPendingIncomingRequests() async {
    final user = _utilisateurConnecte;
    if (user == null) return [];

    try {
      final res = await _client
          .from('friendships')
          .select('''
            id, user_id, friend_id, status, created_at,
            requester:profiles!friendships_user_id_fkey(id, display_name, avatar_url)
          ''')
          .eq('friend_id', user.id)
          .eq('status', 'pending')
          .timeout(_delaiReseau);

      final list = <Friend>[];
      for (final item in (res as List<dynamic>)) {
        final map = item as Map<String, dynamic>;
        final profile = map['requester'] as Map<String, dynamic>?;
        if (profile != null) {
          final extracted = _extractProfileData(profile);
          final friendId = profile['id']?.toString() ?? map['user_id']?.toString() ?? '';
          list.add(
            Friend(
              id: map['id']?.toString() ?? '',
              friendUserId: friendId,
              displayName: extracted.displayName,
              username: extracted.username,
              avatarUrl: extracted.avatarUrl,
              phoneNumber: extracted.phone,
              email: extracted.email,
              tasteProfile: TasteProfile(id: friendId, name: extracted.displayName),
              status: 'pending',
              isOutgoing: false,
              createdAt: map['created_at'] != null ? DateTime.tryParse(map['created_at'].toString()) : DateTime.now(),
            ),
          );
        }
      }
      return list;
    } catch (e) {
      _journaliserEchec('Could not fetch pending incoming requests', e);
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Pending Outgoing Friend Requests (Sent by current user)
  // ---------------------------------------------------------------------------
  Future<List<Friend>> getPendingOutgoingRequests() async {
    final user = _utilisateurConnecte;
    if (user == null) return [];

    try {
      final res = await _client
          .from('friendships')
          .select('''
            id, user_id, friend_id, status, created_at,
            recipient:profiles!friendships_friend_id_fkey(id, display_name, avatar_url)
          ''')
          .eq('user_id', user.id)
          .eq('status', 'pending')
          .timeout(_delaiReseau);

      final list = <Friend>[];
      for (final item in (res as List<dynamic>)) {
        final map = item as Map<String, dynamic>;
        final profile = map['recipient'] as Map<String, dynamic>?;
        if (profile != null) {
          final extracted = _extractProfileData(profile);
          final friendId = profile['id']?.toString() ?? map['friend_id']?.toString() ?? '';
          list.add(
            Friend(
              id: map['id']?.toString() ?? '',
              friendUserId: friendId,
              displayName: extracted.displayName,
              username: extracted.username,
              avatarUrl: extracted.avatarUrl,
              phoneNumber: extracted.phone,
              email: extracted.email,
              tasteProfile: TasteProfile(id: friendId, name: extracted.displayName),
              status: 'pending',
              isOutgoing: true,
              createdAt: map['created_at'] != null ? DateTime.tryParse(map['created_at'].toString()) : DateTime.now(),
            ),
          );
        }
      }
      return list;
    } catch (e) {
      AppLogger.warning('FRIENDS', 'Could not fetch pending outgoing requests: $e');
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Send Friend Request (Creates Pending Status + Notification)
  // ---------------------------------------------------------------------------
  Future<void> sendFriendRequest(UserProfile targetUser) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    if (user.id == targetUser.id) throw ErreurDite(tr('Vous ne pouvez pas vous ajouter vous-même en ami.', 'You can\'t add yourself as a friend.'));

    // Par le serveur (074, Q1b) : la demande et sa notification s'écrivent ensemble, et une
    // notification écrite par le serveur part aussi en push (075). Plus aucun autre chemin : la 083
    // ferme les écritures directes.
    await _client.rpc('demander_amitie', params: {'p_ami': targetUser.id}).timeout(_delaiReseau);
    AppLogger.info('FRIENDS', 'Sent friend request');
  }

  // ---------------------------------------------------------------------------
  // 5. Accept Friend Request (Unlocks mutual taste visibility)
  // ---------------------------------------------------------------------------
  Future<void> acceptFriendRequest(String friendshipId, String friendUserId) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    // Par le serveur (074, Q1b) : seul le destinataire accepte, et l'avis part en push (075).
    await _client.rpc('accepter_amitie', params: {'p_demandeur': friendUserId}).timeout(_delaiReseau);
    AppLogger.info('FRIENDS', 'Accepted friend request $friendshipId from $friendUserId');
  }

  // ---------------------------------------------------------------------------
  // 6. Decline or Cancel Friend Request / Remove Friend
  // ---------------------------------------------------------------------------
  Future<void> declineFriendRequest(String friendshipId) async {
    await _client.from('friendships').delete().eq('id', friendshipId);
  }

  Future<void> removeFriend(String friendUserId) async {
    final cached = await _loadCachedFriends();
    cached.removeWhere((f) => f.friendUserId == friendUserId || f.id == friendUserId);
    await _saveCachedFriends(cached);

    final user = _client.auth.currentUser;
    if (user != null) {
      try {
        await _client
            .from('friendships')
            .delete()
            .or('and(user_id.eq.${user.id},friend_id.eq.$friendUserId),and(user_id.eq.$friendUserId,friend_id.eq.${user.id})');
      } catch (e) {
        AppLogger.warning('FRIENDS', 'Remote delete friend notice: $e');
      }
    }
  }

  /// Bloquer quelqu'un (081, 29/10) : l'amitié et ses demandes disparaissent, ses
  /// notifications quittent la boîte, et plus aucune demande ne passe entre nous. Rien ne le
  /// lui dit.
  Future<void> bloquer(String cible) async {
    await _client.rpc('bloquer', params: {'p_cible': cible}).timeout(_delaiReseau);
    final cached = await _loadCachedFriends();
    cached.removeWhere((f) => f.friendUserId == cible);
    await _saveCachedFriends(cached);
    AppLogger.info('FRIENDS', 'Personne bloquée : $cible');
  }

  /// Les personnes que j'ai bloquées (migration du 02/12). Sans la migration, on les liste sans leur nom : le
  /// serveur ne montre plus le profil d'une personne bloquée (083).
  Future<List<PersonneBloquee>> personnesBloquees() async {
    PersonneBloquee depuis(Map<String, dynamic> l, String cle) => (
          id: '${l[cle]}',
          nom: l['nom'] as String?,
          depuis: DateTime.tryParse('${l['depuis'] ?? l['cree_le']}'),
        );
    try {
      final r = await _client.rpc('mes_blocages').timeout(_delaiReseau);
      return [for (final l in r as List) depuis(Map<String, dynamic>.from(l as Map), 'personne')];
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') rethrow;
      final r = await _client.from('blocages').select('bloque, cree_le').order('cree_le').timeout(_delaiReseau);
      return [for (final l in r) depuis(l, 'bloque')];
    }
  }

  /// Lever un blocage. L'amitié ne revient pas d'elle-même : il faudra la redemander.
  Future<void> debloquer(String cible) async {
    final moi = _client.auth.currentUser?.id;
    if (moi == null) return;
    await _client.from('blocages').delete().eq('bloqueur', moi).eq('bloque', cible).timeout(_delaiReseau);
    AppLogger.info('FRIENDS', 'Personne débloquée');
  }

  /// Signaler quelqu'un (081, 29/10) : Flavien le lit et y répond sous vingt-quatre heures,
  /// comme l'App Store le demande. [motif] : offensant, harcelement, usurpation, spam, autre.
  Future<void> signaler({required String cible, required String motif, String? detail}) async {
    final texte = detail?.trim();
    await _client.from('signalements').insert({
      'cible': cible,
      'motif': motif,
      if (texte != null && texte.isNotEmpty) 'detail': texte.length > 1000 ? texte.substring(0, 1000) : texte,
    }).timeout(_delaiReseau);
    AppLogger.warning('FRIENDS', 'Signalement ($motif) de $cible');
  }

  // ---------------------------------------------------------------------------
  // 7. Request Cellar Access (Friend asks to view / edit a friend's cellar)
  // ---------------------------------------------------------------------------
  Future<void> requestCellarAccess({
    String? cellarId,
    required String ownerId,
    required String requestedRole, // 'viewer' or 'editor'
    String? message,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    if (user.id == ownerId) throw ErreurDite(tr('Vous êtes déjà propriétaire de cette cave.', 'You already own this cellar.'));

    // Le serveur choisit la cave de la personne, écrit la demande et la prévient (074). L'ancien
    // chemin, qui écrivait lui-même dans sa boîte, n'existe plus (083).
    try {
      await _client.rpc('request_friend_cellar_access', params: {
        'p_target_owner_id': ownerId,
        'p_requested_role': requestedRole,
        'p_cellar_id': cellarId == null || cellarId.isEmpty || cellarId == ownerId ? null : cellarId,
        'p_message': message,
      }).timeout(_delaiReseau);
    } on PostgrestException catch (e) {
      throw _phraseDuPartage(e) ?? e;
    }
    AppLogger.info('FRIENDS', 'Requested cellar access for owner $ownerId (role: $requestedRole)');
  }

  // ---------------------------------------------------------------------------
  // 8. Respond to Cellar Access Request (Accept / Refuse with Role selection)
  // ---------------------------------------------------------------------------
  /// Le serveur accorde (ou refuse), classe la demande et prévient la personne, en une fois (083).
  Future<void> respondCellarAccess({
    required String requestId,
    required String cellarId,
    required String requesterId,
    required bool accept,
    required String role, // 'viewer' or 'editor'
    String? cellarName,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    try {
      await _client.rpc('repondre_acces_cave', params: {
        'p_demandeur': requesterId,
        'p_accepter': accept,
        'p_role': role,
        'p_demande': _uuidOuNul(requestId),
        'p_cave': _uuidOuNul(cellarId),
      }).timeout(_delaiReseau);
      return;
    } on PostgrestException catch (e) {
      if (!_fonctionAbsente(e)) throw _phraseDuPartage(e) ?? e;
    }

    // Tant que la 083 n'est pas posée : l'accès s'écrit d'ici, sans avis.
    if (accept) await _ajouterAuxMembres(cellarId, requesterId, role, user.id);
    await classerLaDemande(requestId: requestId, requesterId: requesterId, acceptee: accept);
  }

  /// La demande quitte la boîte, sans rien accorder ni prévenir : « plus tard », ou après avoir
  /// ouvert d'autres caves que celle demandée.
  Future<void> classerLaDemande({required String requestId, required String requesterId, required bool acceptee}) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      if (_uuidOuNul(requestId) != null) {
        await _client
            .from('cellar_access_requests')
            .update({'status': acceptee ? 'accepted' : 'rejected', 'responded_at': DateTime.now().toIso8601String()})
            .eq('id', requestId);
      }
    } catch (e) {
      AppLogger.debug('FRIENDS', 'Repli : $e');
    }
    try {
      await _client
          .from('user_notifications')
          .delete()
          .eq('user_id', user.id)
          .eq('actor_id', requesterId)
          .eq('type', 'cellar_request');
    } catch (e) {
      AppLogger.debug('FRIENDS', 'Repli : $e');
    }
  }

  Future<void> dismissCellarRequest({
    required String requestId,
    required String requesterId,
  }) =>
      classerLaDemande(requestId: requestId, requesterId: requesterId, acceptee: false);

  // ---------------------------------------------------------------------------
  // 9. Proactively Grant Cellar Access to a Friend (Owner-Initiated)
  // ---------------------------------------------------------------------------
  Future<void> grantCellarAccessDirectly({
    required String cellarId,
    required String friendUserId,
    required String role, // 'viewer' or 'editor'
    String? cellarName,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    final cave = cellarId.isNotEmpty ? cellarId : await _maCave(user.id);
    if (cave == null) throw const AucuneCaveAPartager();

    try {
      await _client
          .rpc('accorder_acces_cave', params: {'p_cave': cave, 'p_ami': friendUserId, 'p_role': role}).timeout(_delaiReseau);
    } on PostgrestException catch (e) {
      if (!_fonctionAbsente(e)) throw _phraseDuPartage(e) ?? e;
      await _ajouterAuxMembres(cave, friendUserId, role, user.id);
    }
    AppLogger.info('FRIENDS', 'Owner granted cellar $cave access to friend $friendUserId as $role');
  }

  /// Le rôle de chaque personne dans mes caves (le plus large si elle est dans plusieurs), moi exclu.
  static Map<String, String> rolesDesMembres(List<dynamic> lignes, {required String moi}) {
    const rang = {'viewer': 1, 'editor': 2, 'admin': 3};
    final roles = <String, String>{};
    for (final l in lignes) {
      final qui = '${(l as Map)['user_id'] ?? ''}';
      final role = '${l['role'] ?? 'viewer'}';
      if (qui.isEmpty || qui == moi) continue;
      if ((rang[role] ?? 1) > (rang[roles[qui]] ?? 0)) roles[qui] = role;
    }
    return roles;
  }

  /// Ma cave, quand l'écran n'en a pas précisé : celle que je possède, sinon une que j'administre.
  Future<String?> _maCave(String moi) async {
    final mienne = await _client.from('cellars').select('id').eq('owner_id', moi).limit(1).maybeSingle();
    if (mienne?['id'] != null) return '${mienne!['id']}';
    final admin = await _client.from('cellar_members').select('cellar_id').eq('user_id', moi).eq('role', 'admin').limit(1).maybeSingle();
    return admin?['cellar_id'] == null ? null : '${admin!['cellar_id']}';
  }

  Future<void> _ajouterAuxMembres(String cave, String personne, String role, String moi) async {
    final cible = cave.isNotEmpty ? cave : await _maCave(moi);
    if (cible == null) throw const AucuneCaveAPartager();
    await _client.from('cellar_members').upsert({
      'cellar_id': cible,
      'user_id': personne,
      'role': role,
      'invited_at': DateTime.now().toIso8601String(),
    });
  }

  static final _formeUuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);
  static String? _uuidOuNul(String s) => _formeUuid.hasMatch(s) ? s : null;

  /// Les refus du serveur qu'une personne peut comprendre.
  static ErreurDite? _phraseDuPartage(PostgrestException e) => switch (e.message) {
        'pas_ami' => ErreurDite(tr('il faut être amis pour partager une cave.', 'you need to be friends to share a cellar.')),
        'aucune_demande' => ErreurDite(tr('cette demande n\'existe plus.', 'this request no longer exists.')),
        'pas_admin' => ErreurDite(tr('seul un administrateur de la cave peut la partager.', 'only an admin of the cellar can share it.')),
        _ => null,
      };

  // ---------------------------------------------------------------------------
  // 10. Revoke Cellar Access
  // ---------------------------------------------------------------------------
  Future<void> revokeCellarAccess({
    required String cellarId,
    required String userId,
  }) async {
    await _client
        .from('cellar_members')
        .delete()
        .eq('cellar_id', cellarId)
        .eq('user_id', userId);
  }

  // ---------------------------------------------------------------------------
  // 11. Fetch Incoming Cellar Requests
  // ---------------------------------------------------------------------------
  Future<List<CellarAccessRequest>> getIncomingCellarRequests() async {
    final user = _utilisateurConnecte;
    if (user == null) return [];

    final List<CellarAccessRequest> requests = [];

    try {
      final res = await _client
          .from('cellar_access_requests')
          .select('''
            id, cellar_id, owner_id, requester_id, requested_role, status, message, created_at, responded_at,
            requester:profiles!cellar_access_requests_requester_id_fkey(id, display_name, avatar_url),
            cellars!cellar_access_requests_cellar_id_fkey(id, name)
          ''')
          .eq('owner_id', user.id)
          .eq('status', 'pending')
          .timeout(_delaiReseau);

      for (final j in (res as List<dynamic>)) {
        requests.add(CellarAccessRequest.fromJson(j as Map<String, dynamic>));
      }
    } catch (e) {
      _journaliserEchec('Could not fetch incoming cellar requests from table', e);
    }

    // Complement with pending cellar requests from notifications
    try {
      final notifsRes = await _client
          .from('user_notifications')
          .select('''
            id, user_id, actor_id, type, title, body, data, is_read, created_at,
            actor:profiles!user_notifications_actor_id_fkey(id, display_name, avatar_url)
          ''')
          .eq('user_id', user.id)
          .eq('type', 'cellar_request')
          .eq('is_read', false)
          .order('created_at', ascending: false)
          .limit(10);

      for (final n in (notifsRes as List<dynamic>)) {
        if (n['is_read'] == true) continue;
        final nData = n['data'] as Map<String, dynamic>? ?? {};
        final reqId = nData['request_id']?.toString() ?? n['id']?.toString() ?? '';
        final requesterId = nData['requester_id']?.toString() ?? n['actor_id']?.toString() ?? '';
        final alreadyPresent = requests.any((r) => r.id == reqId || (r.requesterId == requesterId));
        if (alreadyPresent || requesterId.isEmpty) continue;

        // Check if cellar_access_requests has already handled it
        try {
          final existing = await _client
              .from('cellar_access_requests')
              .select('status')
              .eq('owner_id', user.id)
              .eq('requester_id', requesterId)
              .maybeSingle();
          if (existing != null && existing['status'] != 'pending') {
            await _client.from('user_notifications').update({'is_read': true}).eq('id', n['id']);
            continue;
          }
        } catch (e) {
        AppLogger.debug('FRIENDS', 'Repli : $e');
      }

        final actorProfile = n['actor'] as Map<String, dynamic>?;
        final extracted = _extractProfileData(actorProfile ?? {});
        requests.add(
          CellarAccessRequest(
            id: reqId,
            cellarId: nData['cellar_id']?.toString() ?? '',
            cellarName: nData['cellar_name']?.toString() ?? tr('Ma Cave', 'My cellar'),
            ownerId: user.id,
            requesterId: requesterId,
            requesterName: extracted.displayName,
            requesterUsername: extracted.username,
            requesterAvatarUrl: extracted.avatarUrl,
            requestedRole: nData['requested_role']?.toString() ?? 'viewer',
            status: 'pending',
            message: nData['message']?.toString(),
            createdAt: DateTime.tryParse(n['created_at']?.toString() ?? '') ?? DateTime.now(),
          ),
        );
      }
    } catch (e) {
        AppLogger.debug('FRIENDS', 'Repli : $e');
      }

    return requests;
  }

  /// Le palais principal d'un ami (migration 067) : son seul profil principal, rendu par le
  /// serveur entre amis acceptés. Nul s'il n'a pas encore de palais, ou si la fonction
  /// manque.
  Future<TasteProfile?> palaisDUnAmi(Friend ami) async {
    try {
      final r = await _client.rpc('palais_d_un_ami', params: {'p_ami': ami.friendUserId}).timeout(_delaiReseau);
      if (r is! Map) return null;
      return TasteProfile.fromJson(Map<String, dynamic>.from(r)).copyWith(
        id: 'ami:${ami.friendUserId}',
        name: ami.displayName,
        isPrimary: false,
        friendUserId: ami.friendUserId,
      );
    } catch (e) {
      AppLogger.debug('FRIENDS', 'Palais d\'un ami illisible : $e');
      return null;
    }
  }

  /// Hydrate en parallèle le palais réel (RPC `palais_d_un_ami`) d'une liste courte
  /// d'amis acceptés (ex. ceux retenus par `ContexteDuSommelier.selectionnerAmis`).
  /// En cas d'échec réseau ou hors-ligne, conserve silencieusement l'ami tel quel.
  Future<List<Friend>> hydraterPalais(List<Friend> amis) async {
    if (amis.isEmpty) return const [];
    return Future.wait([
      for (final a in amis)
        if (!a.isAccepted)
          Future.value(a)
        else
          palaisDUnAmi(a)
              .then((p) => p == null ? a : a.copyWith(tasteProfile: p))
              .catchError((_) => a),
    ]);
  }

  /// Les vins goûtés d'un ami (migration 20261202050000) : ses dégustations notées, sans rien de personnel
  /// (ni notes écrites, ni lieu, ni convives), pour ses courbes de goût. Vide si ce n'est
  /// pas un ami, si la fonction manque encore, ou sans réseau : le radar montre alors ses plages.
  Future<List<TastingEntry>> vinsGoutesDUnAmi(String amiId) async {
    try {
      final r = await _client.rpc('vins_goutes_d_un_ami', params: {'p_ami': amiId}).timeout(_delaiReseau);
      if (r is! List) return const [];
      return [
        for (final l in r)
          // Son auteur : sans lui, `TastingEntry.estDe(moi)` la prendrait pour l'une des nôtres.
          if (l is Map) TastingEntry.fromJson({...Map<String, dynamic>.from(l), 'user_id': amiId}),
      ];
    } catch (e) {
      AppLogger.debug('FRIENDS', 'Vins goûtés d\'un ami illisibles : $e');
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // 12. User Notifications
  // ---------------------------------------------------------------------------
  Future<List<UserNotification>> getUserNotifications() async {
    final user = _utilisateurConnecte;
    if (user == null) return [];

    try {
      final res = await _client
          .from('user_notifications')
          .select('''
            id, user_id, actor_id, type, title, body, data, is_read, created_at,
            actor:profiles!user_notifications_actor_id_fkey(id, display_name, avatar_url)
          ''')
          .eq('user_id', user.id)
          .order('created_at', ascending: false)
          .limit(30)
          .timeout(_delaiReseau);

      return (res as List<dynamic>).map((j) => UserNotification.fromJson(j as Map<String, dynamic>)).toList();
    } catch (e) {
      _journaliserEchec('Could not fetch notifications', e);
      return [];
    }
  }

  Future<void> markNotificationRead(String notificationId) async {
    try {
      await _client
          .from('user_notifications')
          .update({'is_read': true})
          .eq('id', notificationId);
    } catch (e) {
        AppLogger.debug('FRIENDS', 'Repli : $e');
      }
  }

  Future<void> markAllNotificationsRead() async {
    final user = _utilisateurConnecte;
    if (user == null) return;
    try {
      await _client
          .from('user_notifications')
          .update({'is_read': true})
          .eq('user_id', user.id)
          .eq('is_read', false);
    } catch (e) {
        AppLogger.debug('FRIENDS', 'Repli : $e');
      }
  }

  Future<void> deleteNotification(String notificationId) async {
    final user = _utilisateurConnecte;
    if (user == null) return;
    try {
      await _client
          .from('user_notifications')
          .delete()
          .eq('id', notificationId)
          .eq('user_id', user.id);
    } catch (e) {
      AppLogger.warning('FRIENDS', 'Could not delete notification: $e');
    }
  }
}

/// Partager sa cave sans en avoir : le dire simplement, et non « Exception: Impossible de
/// déterminer la cave à partager » (Caro, 04/10).
class AucuneCaveAPartager implements Exception {
  const AucuneCaveAPartager();

  @override
  String toString() => tr('Vous n\'avez pas encore de cave à partager : créez-la d\'abord dans l\'onglet Cave.',
      'You don\'t have a cellar to share yet: create it first in the Cellar tab.');
}

/// Quelqu'un que la personne a bloqué. Le nom peut manquer (compte supprimé, migration du 02/12 absente).
typedef PersonneBloquee = ({String id, String? nom, DateTime? depuis});

final personnesBloqueesProvider =
    FutureProvider.autoDispose<List<PersonneBloquee>>((ref) => ref.watch(friendsRepositoryProvider).personnesBloquees());
