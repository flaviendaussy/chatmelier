import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';

class UserProfile {
  final String id;
  final String displayName;
  final String? username; // Unique handle e.g. 'flavien', 'caro'
  final String? phoneNumber;
  final String? email;
  final String? avatarUrl;
  final String defaultCurrency;
  final Map<String, dynamic>? tasteProfileData;
  final DateTime? createdAt;

  const UserProfile({
    required this.id,
    required this.displayName,
    this.username,
    this.phoneNumber,
    this.email,
    this.avatarUrl,
    this.defaultCurrency = 'EUR',
    this.tasteProfileData,
    this.createdAt,
  });

  /// Check if a username is valid according to Chatmelier rules:
  /// - 3 to 30 chars
  /// - lowercase letters, digits, and underscores only
  static String? validateUsername(String? val) {
    if (val == null || val.trim().isEmpty) {
      return tr('Le pseudo est obligatoire.', 'A username is required.');
    }
    final clean = val.trim().toLowerCase().replaceAll('@', '');
    if (clean.length < 3) {
      return tr('Le pseudo doit comporter au moins 3 caractères.', 'Your username needs at least 3 characters.');
    }
    if (clean.length > 30) {
      return tr('Le pseudo ne peut pas dépasser 30 caractères.', 'Your username can\'t be longer than 30 characters.');
    }
    final regex = RegExp(r'^[a-z0-9_]+$');
    if (!regex.hasMatch(clean)) {
      return tr('Uniquement des lettres sans accents, des chiffres et des tirets bas (_), sans espaces.',
          'Only letters without accents, digits and underscores (_), no spaces.');
    }
    return null;
  }

  /// Ce que la personne tape, ramené aux règles du pseudo : minuscules sans accents, un
  /// tiret bas à la place des espaces, points, tirets et apostrophes. Le 15/10, Pascal a tapé
  /// « Pascal l ecureuil », lu un message tronqué (« Uniquement des lettres, chiffres et
  /// tiret… ») et renoncé : l'app corrige d'elle-même ce qu'elle sait corriger.
  /// [enCours] : pendant la frappe, le tiret bas final reste (le mot suivant arrive).
  static String normaliserPseudo(String brut, {bool enCours = false}) {
    var s = sansAccents(brut).replaceAll('@', '');
    s = s
        .replaceAll(RegExp(r"[\s.\-']+"), '_')
        .replaceAll(RegExp(r'[^a-z0-9_]'), '')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceFirst(RegExp(r'^_+'), '');
    if (!enCours) s = s.replaceFirst(RegExp(r'_+$'), '');
    return s.length > 30 ? s.substring(0, 30) : s;
  }

  /// Vide, ou l'un des noms que l'app écrit faute de mieux (« User » quand un profil
  /// sans nom est enregistré, « Amateur de Vin » à l'affichage) : rien que la personne ait
  /// choisi, donc rien à remettre dans une case.
  /// Le nom que le serveur donne en attendant : l'app le fait remplacer avant tout (30/11).
  static const nomNeutre = 'Amateur de Vin';

  static bool estUnNomParDefaut(String? nom) {
    final n = nom?.trim().toLowerCase();
    return n == null || n.isEmpty || const {'user', 'utilisateur', 'amateur de vin', 'wine lover'}.contains(n);
  }

  /// Validates that phone number, if provided, must strictly include an international dial code
  static String? validatePhoneNumber(String? val) {
    if (val == null || val.trim().isEmpty) return null; // Optional if empty
    final clean = val.trim();
    if (!clean.startsWith('+')) {
      return 'Le numéro de téléphone doit impérativement comporter un indicatif national (ex: +33, +44).';
    }
    final digits = clean.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 7) {
      return 'Le numéro de téléphone doit comporter au moins 7 chiffres.';
    }
    if (digits.length > 15) {
      return 'Le numéro de téléphone ne peut pas dépasser 15 chiffres.';
    }
    return null;
  }

  /// Formats username with an @ prefix (e.g. '@flavien')
  String get handle => username != null && username!.isNotEmpty ? '@${username!.replaceAll('@', '')}' : '@inconnu';

  UserProfile copyWith({
    String? id,
    String? displayName,
    String? username,
    String? phoneNumber,
    String? email,
    String? avatarUrl,
    String? defaultCurrency,
    Map<String, dynamic>? tasteProfileData,
    DateTime? createdAt,
  }) =>
      UserProfile(
        id: id ?? this.id,
        displayName: displayName ?? this.displayName,
        username: username ?? this.username,
        phoneNumber: phoneNumber ?? this.phoneNumber,
        email: email ?? this.email,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        defaultCurrency: defaultCurrency ?? this.defaultCurrency,
        tasteProfileData: tasteProfileData ?? this.tasteProfileData,
        createdAt: createdAt ?? this.createdAt,
      );

  /// Le repli `meta://` réduit au pseudo : faute de colonne `username` en production, le
  /// pseudo voyage dans `avatar_url`. Jamais le téléphone ni l'e-mail : `profiles` est
  /// lisible par tous, sans compte.
  static String avatarPseudoSeul(String? username) => 'meta://?u=${Uri.encodeComponent(username ?? '')}';
  // Voir AvatarEtPseudo : le pseudo et la photo se rangent désormais ensemble.

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    String? username = json['username'] as String?;
    String? phone = json['phone_number'] as String?;
    String? email = json['email'] as String?;
    String? avatar = json['avatar_url'] as String?;
    String displayName = json['display_name'] as String? ?? 'User';

    // Parse embedded metadata from avatar_url if present
    if (avatar != null && avatar.startsWith('meta://')) {
      try {
        final queryStr = avatar.contains('?') ? avatar.substring(avatar.indexOf('?') + 1) : avatar.substring(7);
        final uriParams = Uri.splitQueryString(queryStr);
        if (username == null || username.isEmpty) {
          username = uriParams['u'] ?? uriParams['username'];
        }
        if (phone == null || phone.isEmpty) {
          phone = uriParams['p'] ?? uriParams['phone'];
        }
        if (email == null || email.isEmpty) {
          email = uriParams['e'] ?? uriParams['email'];
        }
        avatar = uriParams['avatar']; // Optional real avatar url
      } catch (_) {}
    }

    // Parse handle embedded in display_name if needed (e.g. "Flavien (@flavien)")
    if (username == null || username.isEmpty) {
      final match = RegExp(r'\(@([a-z0-9_]+)\)', caseSensitive: false).firstMatch(displayName);
      if (match != null) {
        username = match.group(1);
        displayName = displayName.replaceAll(match.group(0)!, '').trim();
      }
    }

    // Parse user_metadata or raw_user_meta_data if present in JSON
    final meta = (json['user_metadata'] ?? json['raw_user_meta_data']) as Map<String, dynamic>?;
    if (meta != null) {
      username ??= meta['username'] as String?;
      phone ??= meta['phone_number'] as String?;
      email ??= meta['email'] as String?;
      final metaDisplayName = meta['display_name'] as String?;
      if (metaDisplayName != null && metaDisplayName.isNotEmpty) {
        displayName = metaDisplayName;
      }
    }

    return UserProfile(
      id: json['id'] as String? ?? '',
      displayName: displayName.isNotEmpty ? displayName : (username != null ? '@$username' : 'User'),
      username: username != null && username.isNotEmpty ? username.toLowerCase().replaceAll('@', '').trim() : null,
      phoneNumber: phone,
      email: email,
      avatarUrl: avatar,
      defaultCurrency: json['default_currency'] as String? ?? 'EUR',
      tasteProfileData: json['taste_profile'] as Map<String, dynamic>?,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'display_name': displayName,
        if (username != null) 'username': username!.toLowerCase().replaceAll('@', '').trim(),
        if (phoneNumber != null) 'phone_number': phoneNumber,
        if (email != null) 'email': email,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
        'default_currency': defaultCurrency,
        if (tasteProfileData != null) 'taste_profile': tasteProfileData,
        if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      };
}
