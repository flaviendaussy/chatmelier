import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/avatar_et_pseudo.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../domain/retour_du_lien.dart';
import '../domain/user_profile.dart';
import '../../notifications/data/notifications_push.dart';
import '../../../shared/services/nettoyage_de_session.dart';
import 'palais_distant.dart';
import 'reprise_automatique.dart';

/// La personne a refermé la fenêtre d'Apple : rien n'a été supprimé.
class SuppressionAbandonnee implements Exception {
  const SuppressionAbandonnee();
}

/// Apple n'a pas pu rompre le lien : rien n'a encore été supprimé.
class RevocationAppleImpossible implements Exception {
  const RevocationAppleImpossible();
}

class AuthRepository {
  final SupabaseClient _client;
  AuthRepository(this._client);

  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;
  User? get currentUser => _client.auth.currentUser;

  Future<void> signIn(String email, String password) async {
    AppLogger.info('AUTH', 'Signing in with password for ${masquerEmail(email)}');
    await RepriseAutomatique.preparer(_client);
    await _client.auth.signInWithPassword(email: email, password: password);
  }

  Future<AuthResponse> signUp(String email, String password, String displayName, {String? username}) async {
    AppLogger.info('AUTH', 'Signing up user ${masquerEmail(email)}');
    final cleanUsername = username?.replaceAll('@', '').trim().toLowerCase();
    await RepriseAutomatique.preparer(_client);
    final res = await _client.auth.signUp(
      email: email,
      password: password,
      data: {
        'display_name': displayName,
        if (cleanUsername != null && cleanUsername.isNotEmpty) 'username': cleanUsername,
      },
      emailRedirectTo: _getRedirectUrl(),
    );
    return res;
  }

  /// L'e-mail de confirmation d'une inscription par mot de passe, une seconde fois.
  Future<void> renvoyerLaConfirmation(String email) =>
      _client.auth.resend(type: OtpType.signup, email: email.trim(), emailRedirectTo: _getRedirectUrl());

  String? _getRedirectUrl() {
    if (kIsWeb) {
      try {
        final origin = Uri.base.origin;
        if (origin.isNotEmpty && origin != 'null') {
          final path = Uri.base.path;
          final normalizedPath = path.isEmpty ? '/' : (path.endsWith('/') ? path : '$path/');
          return '$origin$normalizedPath';
        }
      } catch (e) {
        AppLogger.debug('AUTH', 'Repli : $e');
      }
      final base = Uri.base;
      final portStr = (base.hasPort && base.port != 80 && base.port != 443) ? ':${base.port}' : '';
      final path = base.path.isEmpty ? '/' : (base.path.endsWith('/') ? base.path : '${base.path}/');
      return '${base.scheme}://${base.host}$portStr$path';
    }
    return 'chatmelier://login-callback';
  }

  /// Ouvre un compte anonyme, invisible et immédiat.
  ///
  /// **Pourquoi un vrai compte plutôt qu'un stockage local.** Tout ce qui s'accumule le
  /// temps d'une soirée — les verres goûtés, le palais qui se dessine, la conversation
  /// avec le sommelier — est écrit côté serveur sous un vrai `user_id`, avec la RLS
  /// habituelle. La conversion se réduit alors à ajouter une adresse au compte existant :
  /// aucun code de migration local → serveur à écrire, aucune perte, l'historique reste
  /// identique.
  ///
  /// **Ce que ça coûte.** Ces comptes comptent dans les MAU Supabase, donc dans la
  /// facture. Une purge des comptes anonymes inactifs et non convertis est indispensable
  /// (voir la migration des sessions de table). Et les connexions anonymes sont
  /// désactivées par défaut dans Supabase : sans le réglage, cet appel échoue.
  Future<User?> signInAnonymously() async {
    final res = await _client.auth.signInAnonymously();
    AppLogger.info('AUTH', 'Compte anonyme ouvert: ${res.user?.id}');
    return res.user;
  }

  /// Y a-t-il déjà quelqu'un — même sans nom ?
  bool get aUneSession => _client.auth.currentSession != null;

  /// La personne connectée est-elle anonyme ?
  bool get estAnonyme => _client.auth.currentUser?.isAnonymous ?? false;

  /// S'assure qu'une session existe, en en ouvrant une anonyme au besoin.
  ///
  /// À appeler au premier geste qui produit quelque chose à garder — rejoindre une table,
  /// scanner une carte — et non au démarrage : ouvrir un compte à chaque lancement
  /// gonflerait la facture pour des gens qui n'ont rien fait.
  Future<User?> assurerUneSession() async {
    final actuel = _client.auth.currentUser;
    if (actuel != null) return actuel;
    try {
      return await signInAnonymously();
    } catch (e) {
      // Réglage Supabase absent, réseau coupé : l'app continue sans compte, comme avant.
      AppLogger.warning('AUTH', 'Session anonyme impossible: $e');
      return null;
    }
  }

  /// Transforme le compte anonyme en compte nommé, sans rien déplacer.
  ///
  /// `updateUser(email:)` sur le compte existant : l'identifiant ne change pas, donc les
  /// dégustations, le profil de goût et les conversations restent rattachés à la même
  /// personne. C'est tout l'intérêt d'avoir ouvert un vrai compte dès le départ.
  Future<void> convertirEnCompte(String email) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('aucune session à convertir');
    if (!user.isAnonymous) return; // déjà nommé : rien à faire
    // Le lien de confirmation revient dans l'app (ou sur la page web), pas sur le site par
    // défaut du projet.
    await _client.auth.updateUser(UserAttributes(email: email.trim()), emailRedirectTo: _getRedirectUrl());
    AppLogger.info('AUTH', 'Compte anonyme ${user.id} converti vers ${masquerEmail(email)}');
  }

  /// L'e-mail de connexion, depuis l'écran de connexion comme depuis l'inscription. Un invité garde
  /// son compte, qui reçoit l'adresse (ses tables, ses notes et son palais restent) ; si l'adresse a
  /// déjà un compte, c'est une connexion ordinaire, et sa soirée le suit.
  Future<void> envoyerLeLien(String email) async {
    if (estAnonyme) {
      try {
        await convertirEnCompte(email);
        return;
      } catch (e) {
        AppLogger.info('AUTH', 'Compte anonyme non converti ($e) : lien de connexion classique');
        await RepriseAutomatique.preparer(_client);
      }
    }
    await sendMagicLink(email);
  }

  /// Passwordless Connection Link (Magic Link) Email Authentication
  Future<void> sendMagicLink(String email) async {
    final redirectUrl = _getRedirectUrl();
    AppLogger.info('AUTH', 'Sending connection link to ${masquerEmail(email)} (redirect: $redirectUrl, platform: ${kIsWeb ? "web" : defaultTargetPlatform.name})');
    await _client.auth.signInWithOtp(
      email: email,
      emailRedirectTo: redirectUrl,
    );
    // L'écran de connexion propose ensuite le code du même e-mail (Q11), y compris quand
    // le lien est parti de l'inscription.
    adresseDuDernierLien.value = email.trim();
  }

  /// Send password reset link to user's email
  Future<void> resetPasswordForEmail(String email) async {
    final redirectUrl = _getRedirectUrl();
    AppLogger.info('AUTH', 'Sending password reset email to ${masquerEmail(email)} (redirect: $redirectUrl)');
    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: redirectUrl,
    );
  }

  /// Verify 6-digit OTP code sent to user email (with multi-type fallback)
  Future<void> verifyEmailOtp(String email, String token) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanToken = token.trim();
    // Jamais le code lui-même dans les journaux : ils sont lisibles au dépouillement.
    AppLogger.info('AUTH', 'Verifying email OTP for ${masquerEmail(cleanEmail)}');

    // 1. Try OtpType.email (numerical OTP code)
    try {
      await _client.auth.verifyOTP(
        email: cleanEmail,
        token: cleanToken,
        type: OtpType.email,
      );
      return;
    } catch (e1) {
      AppLogger.warning('AUTH', 'OtpType.email failed: $e1, trying magiclink...');
    }

    // 2. Try OtpType.magiclink
    try {
      await _client.auth.verifyOTP(
        email: cleanEmail,
        token: cleanToken,
        type: OtpType.magiclink,
      );
      return;
    } catch (e2) {
      AppLogger.warning('AUTH', 'OtpType.magiclink failed: $e2, trying signup...');
    }

    // 3. Try OtpType.signup
    await _client.auth.verifyOTP(
      email: cleanEmail,
      token: cleanToken,
      type: OtpType.signup,
    );
  }

  /// Google OAuth Sign In
  Future<void> signInWithGoogle() async {
    final redirectUrl = _getRedirectUrl();
    await RepriseAutomatique.preparer(_client);
    AppLogger.info('AUTH', 'Initiating Google OAuth (redirect: $redirectUrl, platform: ${kIsWeb ? "web" : defaultTargetPlatform.name})');
    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirectUrl,
      authScreenLaunchMode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.inAppBrowserView,
      // Sans ceci, Google réutilise silencieusement le dernier compte connecté sur
      // l'appareil : quelqu'un qui s'est trompé de compte ne peut plus en changer,
      // même après une déconnexion ou un redémarrage du téléphone.
      queryParams: const {'prompt': 'select_account'},
    );
  }

  /// « Se connecter avec Apple » existe-t-il ici ? Sur l'iPhone (iOS 13 et plus) : la
  /// feuille d'Apple, sans navigateur. Ailleurs, on ne le propose pas.
  static bool get appleDisponible => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Se connecter avec Apple (29/10) : la feuille native de l'iPhone, puis Supabase avec le
  /// jeton d'identité qu'elle rend. Apple l'exige dès qu'une connexion Google est proposée
  /// (règle 4.8 de la revue) ; c'est aussi la plus rapide sur iPhone.
  ///
  /// Le nonce protège le jeton d'une réutilisation : Apple reçoit son empreinte, Supabase le
  /// nonce lui-même, et vérifie qu'ils vont ensemble. Apple ne donne le nom qu'à la première
  /// connexion : il est gardé tout de suite. Rend faux si la personne a renoncé.
  Future<bool> signInWithApple() async {
    final nonce = _nonce();
    final AuthorizationCredentialAppleID identite;
    try {
      identite = await SignInWithApple.getAppleIDCredential(
        scopes: const [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName],
        nonce: sha256.convert(utf8.encode(nonce)).toString(),
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        AppLogger.info('AUTH', 'Connexion Apple abandonnée');
        return false;
      }
      rethrow;
    }
    final jeton = identite.identityToken;
    if (jeton == null) throw const AuthException('Apple n\'a pas rendu de jeton d\'identité.');
    AppLogger.info('AUTH', 'Connexion Apple : jeton reçu, ouverture de la session');
    await RepriseAutomatique.preparer(_client);
    await _client.auth.signInWithIdToken(provider: OAuthProvider.apple, idToken: jeton, nonce: nonce);
    // Apple ne donne le nom qu'à la toute première connexion. Le prénom seul est public (074), et
    // c'est le profil qui se voit, pas les métadonnées du compte. Sans prénom, l'écran du nom le
    // demande.
    final prenom = (identite.givenName ?? '').trim();
    if (prenom.isNotEmpty) {
      try {
        await enregistrerLeNom(prenom);
      } catch (e) {
        AppLogger.warning('AUTH', 'Prénom donné par Apple non enregistré : $e');
      }
    }
    return true;
  }

  /// Révoque l'accès « Se connecter avec Apple » d'un compte qu'on supprime : Apple rend un
  /// code à usage unique sur une confirmation, la fonction `revoquer-apple` l'échange et le
  /// révoque. Un refus remonte ([RevocationAppleImpossible]) : l'écran propose de réessayer, ou de
  /// supprimer quand même (le lien se rompt aussi dans les réglages de l'iPhone).
  Future<void> _revoquerApple(User user) async {
    final parApple = (user.identities ?? const <UserIdentity>[]).any((i) => i.provider == 'apple') ||
        (user.appMetadata['providers'] is List && (user.appMetadata['providers'] as List).contains('apple'));
    if (!parApple || !appleDisponible) return;
    try {
      final confirmation = await confirmerAvecApple();
      final res = await _client.functions.invoke('revoquer-apple',
          body: {'code': confirmation.code, if (confirmation.jeton != null) 'identite': confirmation.jeton});
      AppLogger.info('AUTH', 'Accès Apple révoqué (${res.status})');
    } on SignInWithAppleAuthorizationException catch (e) {
      // Refermée : la personne a changé d'avis, rien n'est supprimé.
      if (e.code == AuthorizationErrorCode.canceled) throw const SuppressionAbandonnee();
      AppLogger.warning('AUTH', 'Confirmation Apple impossible : $e');
      throw const RevocationAppleImpossible();
    } catch (e) {
      AppLogger.warning('AUTH', 'Révocation Apple impossible : $e');
      throw const RevocationAppleImpossible();
    }
  }

  /// La confirmation qu'Apple demande à la personne : un code à usage unique, et son identité.
  @visibleForTesting
  Future<({String code, String? jeton})> confirmerAvecApple() async {
    final c = await SignInWithApple.getAppleIDCredential(scopes: const []);
    return (code: c.authorizationCode, jeton: c.identityToken);
  }

  /// Trente-deux caractères tirés au hasard (générateur sûr).
  static String _nonce() {
    const alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final hasard = Random.secure();
    return List.generate(32, (_) => alphabet[hasard.nextInt(alphabet.length)]).join();
  }

  /// Fetches a profile with multi-tier fallback (Remote Table -> Auth User Metadata -> Local SharedPreferences)
  Future<UserProfile?> getProfile(String userId) async {
    try {
      UserProfile? profile;
      try {
        final res = await _client
            .from('profiles')
            .select()
            .eq('id', userId)
            .maybeSingle();
        if (res != null) {
          profile = UserProfile.fromJson(res);
        }
      } catch (e) {
        AppLogger.warning('AUTH', 'Direct select from profiles failed for $userId: $e');
      }

      // Check current user metadata and SharedPreferences for local enrichment
      final user = _client.auth.currentUser;
      if (user != null && user.id == userId) {
        String? cachedUser = user.userMetadata?['username'] as String?;
        String? cachedPhone = user.userMetadata?['phone_number'] as String?;
        String? cachedEmail = (user.userMetadata?['email'] as String?) ?? user.email;
        String? cachedName = user.userMetadata?['display_name'] as String?;

        String? cachedAvatar = user.userMetadata?['avatar_url'] as String?;

        try {
          final prefs = await SharedPreferences.getInstance();
          cachedUser ??= prefs.getString('user_profile_username_$userId');
          cachedPhone ??= prefs.getString('user_profile_phone_$userId');
          cachedEmail ??= prefs.getString('user_profile_email_$userId');
          cachedName ??= prefs.getString('user_profile_name_$userId');
          cachedAvatar ??= prefs.getString('user_profile_avatar_$userId');
        } catch (e) {
        AppLogger.debug('AUTH', 'Repli : $e');
      }

        if (profile != null) {
          profile = profile.copyWith(
            username: (profile.username != null && profile.username!.isNotEmpty) ? profile.username : cachedUser,
            phoneNumber: (profile.phoneNumber != null && profile.phoneNumber!.isNotEmpty) ? profile.phoneNumber : cachedPhone,
            email: (profile.email != null && profile.email!.isNotEmpty) ? profile.email : cachedEmail,
            displayName: profile.displayName != 'User' ? profile.displayName : (cachedName ?? profile.displayName),
            avatarUrl: (profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty) ? profile.avatarUrl : cachedAvatar,
          );
        } else if (cachedUser != null || cachedName != null || cachedAvatar != null) {
          profile = UserProfile(
            id: userId,
            displayName: cachedName ?? user.userMetadata?['display_name'] ?? 'User',
            username: cachedUser,
            phoneNumber: cachedPhone,
            email: cachedEmail ?? user.email,
            avatarUrl: cachedAvatar,
          );
        }
      }

      return profile;
    } catch (e) {
      AppLogger.warning('AUTH', 'Error loading profile for $userId: $e');
      return null;
    }
  }

  static bool _fonctionAbsente(PostgrestException e) =>
      e.code == 'PGRST202' || e.message.contains('Could not find the function');

  /// Le pseudo est-il libre ? Le serveur répond par oui ou par non (083) : plus personne ne parcourt
  /// l'annuaire. Sans réponse, on laisse passer : il refuse de toute façon un doublon à l'écriture.
  Future<bool> isUsernameAvailable(String username, {String? excludeUserId}) async {
    final clean = username.replaceAll('@', '').trim().toLowerCase();
    if (clean.length < 3) return false;
    try {
      final libre = await _client.rpc('pseudo_disponible', params: {'p_pseudo': clean}).timeout(const Duration(seconds: 8));
      return libre != false;
    } on PostgrestException catch (e) {
      if (!_fonctionAbsente(e)) {
        AppLogger.warning('AUTH', 'Pseudo non vérifié : ${e.message}');
        return true;
      }
    } catch (e) {
      AppLogger.info('AUTH', 'Pseudo non vérifié : $e');
      return true;
    }
    // Tant que la 083 n'est pas posée : la recherche de membres (062) sait dire s'il est pris.
    try {
      final trouves = await _client.rpc('chercher_des_membres', params: {'p_texte': clean});
      return !(trouves as List<dynamic>)
          .whereType<Map>()
          .any((j) => UserProfile.fromJson(Map<String, dynamic>.from(j)).username?.toLowerCase() == clean);
    } catch (e) {
      AppLogger.info('AUTH', 'Pseudo non vérifié : $e');
      return true;
    }
  }

  /// Cherche des membres par leur nom ou leur pseudo (062) : seules les correspondances reviennent.
  /// Un échec remonte à l'écran, qui le dit (l'ancienne « recherche simulée » montrait de faux comptes).
  Future<List<UserProfile>> searchUsers(String queryText) async {
    final q = queryText.trim().toLowerCase().replaceAll('@', '');
    if (q.isEmpty) return [];
    try {
      final res = await _client.rpc('chercher_des_membres', params: {'p_texte': q});
      return [
        for (final j in res as List<dynamic>)
          if (j is Map) UserProfile.fromJson(Map<String, dynamic>.from(j)),
      ];
    } catch (e) {
      AppLogger.warning('AUTH', 'Recherche de membres refusée : $e');
      rethrow;
    }
  }

  /// Enregistre le profil à trois endroits : la table `profiles` d'abord (c'est elle qui se voit, et
  /// elle peut refuser un pseudo déjà pris), puis les métadonnées du compte, puis ce téléphone.
  Future<void> updateProfile({
    required String displayName,
    String? username,
    String? phoneNumber,
    String? email,
    String? avatarUrl,
    String? defaultCurrency,
    Map<String, dynamic>? tasteProfileData,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    final cleanUsername = username?.replaceAll('@', '').trim().toLowerCase();
    final cleanPhone = phoneNumber?.trim();
    final cleanEmail = email?.trim().toLowerCase() ?? user.email;

    // 1. La table `profiles`, lisible par ses amis et les membres de ses caves : le nom, la devise et, dans
    // `avatar_url`, le pseudo avec la photo (AvatarEtPseudo). JAMAIS le téléphone ni l'e-mail
    // (29/09 : douze adresses y étaient exposées par l'ancien repli `meta://`). La table n'a
    // ni `username` ni `taste_profile` : l'ancien premier essai les envoyait et échouait à
    // chaque fois (« Could not update all profile columns »), puis le repli remplaçait le
    // pseudo par la photo, ou la photo par le pseudo (09/10).
    final pseudoDonne = cleanUsername != null && cleanUsername.isNotEmpty;
    String? avatarARanger;
    var toucherALAvatar = avatarUrl != null || pseudoDonne;
    if (toucherALAvatar) {
      String? actuel;
      var lu = false;
      try {
        final ligne = await _client.from('profiles').select('avatar_url').eq('id', user.id).maybeSingle();
        actuel = ligne?['avatar_url'] as String?;
        lu = true;
      } catch (e) {
        AppLogger.debug('AUTH', 'Profil actuel illisible : $e');
      }
      if (avatarUrl == null && !lu) {
        // Sans l'image d'avant, l'écrire effacerait la photo : on n'y touche pas.
        toucherALAvatar = false;
      } else {
        avatarARanger = AvatarEtPseudo.composer(
          pseudo: pseudoDonne ? cleanUsername : AvatarEtPseudo.pseudo(actuel),
          // Une photo donnée (ou retirée : '') remplace l'ancienne ; sinon on garde celle d'avant.
          image: avatarUrl ?? AvatarEtPseudo.image(actuel),
        );
      }
    }

    try {
      await _client.from('profiles').upsert({
        'id': user.id,
        'display_name': displayName,
        if (toucherALAvatar) 'avatar_url': avatarARanger,
        if (defaultCurrency != null) 'default_currency': defaultCurrency,
      });
      AppLogger.info('AUTH', 'Profil enregistré pour ${user.id} (pseudo : @$cleanUsername)');
    } on PostgrestException catch (e) {
      // Le serveur refuse un pseudo déjà pris (083) : rien d'autre ne s'écrit, l'écran le dit.
      if (e.code == '23505' && e.message.contains('pseudo_pris')) {
        throw ErreurDite(tr('Ce pseudo est déjà pris par un autre utilisateur.', 'That username is already taken.'));
      }
      AppLogger.warning('AUTH', 'Profil non enregistré dans profiles : ${e.message}');
    } catch (e) {
      AppLogger.warning('AUTH', 'Profil non enregistré dans profiles : $e');
    }

    // 2. Supabase Auth User Metadata Update (Guaranteed cloud persistence)
    try {
      await _client.auth.updateUser(
        UserAttributes(
          data: {
            'display_name': displayName,
            if (cleanUsername != null && cleanUsername.isNotEmpty) 'username': cleanUsername,
            if (cleanPhone != null && cleanPhone.isNotEmpty) 'phone_number': cleanPhone,
            if (cleanEmail != null && cleanEmail.isNotEmpty) 'email': cleanEmail,
            if (avatarUrl != null) 'avatar_url': avatarUrl,
            if (defaultCurrency != null) 'default_currency': defaultCurrency,
          },
        ),
      );
      AppLogger.info('AUTH', 'Updated auth user_metadata for ${user.id} (@$cleanUsername)');
    } catch (authErr) {
      AppLogger.warning('AUTH', 'Could not update auth user_metadata: $authErr');
    }

    // 3. Local SharedPreferences Cache (Instant 0ms retrieval)
    try {
      final prefs = await SharedPreferences.getInstance();
      if (cleanUsername != null && cleanUsername.isNotEmpty) {
        await prefs.setString('user_profile_username_${user.id}', cleanUsername);
        await prefs.setBool('user_profile_configured_${user.id}', true);
      }
      if (cleanPhone != null && cleanPhone.isNotEmpty) {
        await prefs.setString('user_profile_phone_${user.id}', cleanPhone);
      }
      if (cleanEmail != null && cleanEmail.isNotEmpty) {
        await prefs.setString('user_profile_email_${user.id}', cleanEmail);
      }
      if (avatarUrl != null) {
        await prefs.setString('user_profile_avatar_${user.id}', avatarUrl);
      }
      await prefs.setString('user_profile_name_${user.id}', displayName);
      if (defaultCurrency != null) {
        await prefs.setString('user_profile_currency_${user.id}', defaultCurrency);
      }
    } catch (e) {
        AppLogger.debug('AUTH', 'Repli : $e');
      }
  }

  /// Le nom affiché tel qu'il est au serveur (nul sans profil). Une panne remonte.
  Future<String?> nomAuServeur(String userId) async {
    final ligne = await _client
        .from('profiles')
        .select('display_name')
        .eq('id', userId)
        .maybeSingle()
        .timeout(const Duration(seconds: 8));
    return ligne?['display_name'] as String?;
  }

  /// Le nom, au serveur d'abord : c'est lui qui se voit. Contrairement à [updateProfile], une
  /// panne remonte, pour que l'écran du nom la dise (01/12 : pas de compte sans nom).
  Future<void> enregistrerLeNom(String nom) async {
    final moi = _client.auth.currentUser;
    if (moi == null) throw const AuthException('Aucune session.');
    await _client
        .from('profiles')
        .upsert({'id': moi.id, 'display_name': nom})
        .timeout(const Duration(seconds: 10));
    try {
      await (await SharedPreferences.getInstance()).setString('user_profile_name_${moi.id}', nom);
    } catch (e) {
      AppLogger.debug('AUTH', 'Repli : $e');
    }
    try {
      await _client.auth.updateUser(UserAttributes(data: {'display_name': nom}));
    } catch (e) {
      AppLogger.warning('AUTH', 'Nom non reporté dans les métadonnées : $e');
    }
    AppLogger.info('COMPTE', 'Nom du compte enregistré');
  }

  Future<void> signOut() async {
    final compte = currentUser?.id;
    // Avant de perdre la session : ce téléphone ne reçoit plus les push de ce compte, et ce que le
    // palais a appris sans être encore parti s'en va.
    await NotificationsPush.oublier();
    var palaisALAbri = false;
    try {
      palaisALAbri = await PalaisDistant.envoyer().timeout(const Duration(seconds: 5));
    } catch (_) {}
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (palaisALAbri) await PalaisDistant.oublierIci(prefs);
      await NettoyageDeSession.fermer(prefs, compte);
    } catch (e) {
      AppLogger.warning('AUTH', 'Téléphone non rangé à la déconnexion : $e');
    }
    await _client.auth.signOut();
    if (prefs != null) await NettoyageDeSession.repasser(prefs);
  }

  /// Permanently deletes the user account and associated personal data,
  /// satisfying Apple Guideline 5.1.1(v), Google Play Account Deletion requirements, and RGPD.
  /// Photos de bouteilles, avatar, captures de retours : `delete_user_account` efface les
  /// lignes de la base, pas les fichiers du stockage, qui restaient en ligne après la
  /// suppression du compte (08/10). La personne efface les siens, sous ses propres droits
  /// (migration 064 : chacun chez soi). Un échec n'empêche pas la suppression du compte.
  Future<void> _effacerMesFichiers(String uid) async {
    Future<void> vider(String bucket, String dossier, {String? prefixe}) async {
      try {
        final stock = _client.storage.from(bucket);
        // Par paquets de 500, vingt au plus ; un paquet que le stockage refuse arrête tout
        // (sinon on relirait sans fin les mêmes fichiers).
        for (var tour = 0; tour < 20; tour++) {
          final fichiers = await stock.list(path: dossier, searchOptions: SearchOptions(limit: 500, search: prefixe ?? ''));
          final chemins = [
            for (final f in fichiers)
              if (f.id != null && (prefixe == null || f.name.startsWith(prefixe))) '$dossier/${f.name}',
          ];
          if (chemins.isEmpty) break;
          final effaces = await stock.remove(chemins);
          if (effaces.isEmpty || fichiers.length < 500) break;
        }
      } catch (e) {
        AppLogger.warning('AUTH', 'Fichiers de $bucket/$dossier non effacés : $e');
      }
    }

    await vider('labels', uid);
    await vider('labels', 'avatars', prefixe: 'avatar_${uid}_');
    await vider('avatars', uid);
    await vider('feedback', uid);
  }

  ///
  /// L'ordre compte (audit du 01/12). **Apple d'abord** : tant que rien n'est effacé, on peut encore
  /// renoncer ou réessayer. Puis le serveur : s'il refuse, les photos sont toujours là. Enfin les
  /// fichiers, que la base n'emporte pas avec ses lignes (le jeton de la session les ouvre encore), et
  /// tout ce que ce téléphone gardait.
  ///
  /// Lève [SuppressionAbandonnee] si la personne referme la fenêtre d'Apple, [RevocationAppleImpossible]
  /// si Apple ne répond pas : l'écran propose alors de réessayer, ou de supprimer quand même
  /// ([sansRevocationApple]) — on n'enferme personne dans un compte.
  Future<void> deleteAccount({bool sansRevocationApple = false}) async {
    final user = currentUser;
    if (user == null) {
      throw StateError('Aucun utilisateur connecté pour supprimer le compte.');
    }
    AppLogger.warning('AUTH', 'Initiating permanent account deletion for user: ${user.id}');

    // 1. Apple.
    if (!sansRevocationApple) await _revoquerApple(user);

    // 2. Le compte et toutes ses lignes.
    await _client.rpc('delete_user_account');

    // 3. Ses fichiers, ce téléphone, la session. Rien de ce qui échoue ici ne rend le compte.
    await _effacerMesFichiers(user.id);
    try {
      await NotificationsPush.oublier();
    } catch (e) {
      AppLogger.debug('AUTH', 'Repli : $e');
    }
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      await NettoyageDeSession.oublier(prefs, user.id);
    } catch (e) {
      AppLogger.warning('AUTH', 'Téléphone non nettoyé après la suppression : $e');
    }
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (e) {
      AppLogger.debug('AUTH', 'Repli : $e');
    }
    if (prefs != null) await NettoyageDeSession.repasser(prefs);
    AppLogger.info('AUTH', 'Account deletion complete and session terminated.');
  }
}

/// Une adresse e-mail pour les journaux : assez pour s'y retrouver, pas assez pour l'avoir.
/// « flavien.daussy@gmail.com » devient « f…@gmail.com ».
String masquerEmail(String email) {
  final e = email.trim();
  final at = e.indexOf('@');
  if (at <= 0) return '…';
  return '${e[0]}…${e.substring(at)}';
}
