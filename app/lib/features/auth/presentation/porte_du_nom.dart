import 'dart:async';

import 'package:flutter/material.dart';
import '../../../shared/widgets/chatmelier_busy_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../offline/presentation/sync_provider.dart';
import '../domain/user_profile.dart';

/// Le compte connecté a-t-il un nom ? `null` tant qu'on ne sait pas (hors ligne) : on ne
/// retient personne à la porte sur un doute. Une session anonyme (invité du QR) n'est pas
/// concernée.
final compteSansNomProvider = FutureProvider<bool?>((ref) async {
  final moi = ref.watch(currentUserProvider);
  if (moi == null || moi.isAnonymous) return false;
  if (!UserProfile.estUnNomParDefaut(moi.userMetadata?['display_name'] as String?)) return false;
  final prefs = ref.read(sharedPreferencesInstanceProvider);
  if (!UserProfile.estUnNomParDefaut(prefs.getString('user_profile_name_${moi.id}'))) return false;
  try {
    final nom = await ref.read(authRepositoryProvider).nomAuServeur(moi.id);
    if (UserProfile.estUnNomParDefaut(nom)) return true;
    await prefs.setString('user_profile_name_${moi.id}', nom!);
    return false;
  } catch (e) {
    AppLogger.info('COMPTE', 'Nom du compte non lu : $e');
    return null;
  }
});

/// Pas de compte sans nom (Flavien, 01/12) : juste après la connexion, l'app demande un prénom
/// ou un surnom, et rien d'autre. Il se voit à table, chez ses amis, dans une cave partagée ;
/// un compte sans nom y est illisible, et la console le prenait pour un anonyme (Axel, 30/11).
/// Le pseudo, lui, attend le jour où l'on cherche ses amis.
class PorteDuNom extends ConsumerWidget {
  final Widget child;

  const PorteDuNom({super.key, required this.child});

  /// Le nom se lit-il déjà sur le téléphone (le compte, ou sa copie locale) ? Alors rien à attendre : pas
  /// même une image de chargement à chaque lancement.
  static bool _nomDejaConnu(WidgetRef ref) {
    final moi = ref.watch(currentUserProvider);
    if (moi == null || moi.isAnonymous) return true;
    if (!UserProfile.estUnNomParDefaut(moi.userMetadata?['display_name'] as String?)) return true;
    try {
      return !UserProfile.estUnNomParDefaut(ref.watch(sharedPreferencesInstanceProvider).getString('user_profile_name_${moi.id}'));
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (_nomDejaConnu(ref)) return child;
    final etat = ref.watch(compteSansNomProvider);
    // Rendu strict (03/12) : l'app — les onglets, la cave et ce qu'elle lance à son ouverture — ne se monte
    // qu'une fois le prénom donné. Derrière l'écran du nom, elle brûlait la proposition du palais de départ
    // sans que personne ne la voie. La suite d'une connexion (une invitation, une table) n'est pas perdue :
    // l'adresse vit dans le routeur, qui la rouvre en remontant.
    if (etat.valueOrNull == true) {
      // Au-dessus du navigateur de l'app, un champ de saisie a besoin de son propre Overlay.
      return Overlay(initialEntries: [OverlayEntry(builder: (_) => const EcranDuNom())]);
    }
    if (etat.isLoading && !etat.hasValue) return const _Antichambre();
    return child;
  }
}

/// Le temps d'une question au serveur (le compte a-t-il un nom ?) : le logo, rien d'autre — ni la cave qui
/// apparaîtrait une seconde, ni l'écran du nom pour qui en a un.
class _Antichambre extends StatelessWidget {
  const _Antichambre();

  @override
  Widget build(BuildContext context) => Scaffold(
        key: const Key('porte_du_nom_attente'),
        body: Center(child: Image.asset('assets/images/logo_transparent_128.png', width: 72, height: 72)),
      );
}

class EcranDuNom extends ConsumerStatefulWidget {
  const EcranDuNom({super.key});

  @override
  ConsumerState<EcranDuNom> createState() => _EcranDuNomState();
}

class _EcranDuNomState extends ConsumerState<EcranDuNom> {
  final _nom = TextEditingController();
  bool _enCours = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    // Ce que Google ou Apple ont donné, proposé, jamais imposé.
    final m = ref.read(currentUserProvider)?.userMetadata ?? const <String, dynamic>{};
    final donne = '${m['given_name'] ?? m['name'] ?? m['full_name'] ?? ''}'.trim();
    if (donne.isNotEmpty) _nom.text = donne.split(RegExp(r'\s+')).first;
  }

  @override
  void dispose() {
    _nom.dispose();
    super.dispose();
  }

  /// Ce qui ne va pas dans ce nom, ou nul.
  static String? defautDuNom(String saisi) {
    final n = saisi.trim();
    if (n.length < 2 || !RegExp(r'\p{L}', unicode: true).hasMatch(n)) {
      return tr('Au moins deux lettres : votre prénom, ou un surnom.', 'At least two letters: your first name, or a nickname.');
    }
    if (n.length > 40) return tr('Quarante caractères au plus.', 'Forty characters at most.');
    if (n.contains('@')) return tr('Un prénom, pas une adresse : il sera visible de vos amis.', 'A first name, not an address: your friends will see it.');
    if (UserProfile.estUnNomParDefaut(n)) return tr('Choisissez un nom à vous.', 'Choose a name of your own.');
    return null;
  }

  Future<void> _continuer() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final defaut = defautDuNom(_nom.text);
    if (defaut != null) {
      setState(() => _erreur = defaut);
      return;
    }
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    try {
      await conteneur.read(authRepositoryProvider).enregistrerLeNom(_nom.text.trim());
      conteneur.invalidate(compteSansNomProvider);
    } catch (e) {
      AppLogger.warning('COMPTE', 'Nom non enregistré : $e');
      if (mounted) {
        setState(() => _erreur = e is AuthException || e is PostgrestException
            ? tr('Le nom n\'a pas pu être enregistré. Réessayez dans un instant.', 'Your name couldn\'t be saved. Try again in a moment.')
            : tr('Pas de réseau : réessayez une fois connecté.', 'No connection: try again once you\'re online.'));
      }
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  Future<void> _changerDeCompte() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    setState(() => _enCours = true);
    try {
      await conteneur.read(authRepositoryProvider).signOut();
      conteneur.invalidate(compteSansNomProvider);
    } catch (e) {
      AppLogger.warning('COMPTE', 'Déconnexion impossible depuis l\'écran du nom : $e');
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
    key: const Key('porte_du_nom'),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('Comment vous appelle-t-on ?', 'What should we call you?'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Text(
                  tr('Un prénom ou un surnom : c\'est ce que verront vos amis, à table et dans une cave partagée.',
                      'A first name or a nickname: it\'s what your friends see, at the table and in a shared cellar.'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 22),
                TextField(
                  key: const Key('porte_du_nom_champ'),
                  controller: _nom,
                  autofocus: true,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.givenName],
                  onSubmitted: (_) => _enCours ? null : _continuer(),
                  onChanged: (_) => _erreur == null ? null : setState(() => _erreur = null),
                  decoration: InputDecoration(
                    labelText: tr('Votre prénom, ou un surnom', 'Your first name, or a nickname'),
                    errorText: _erreur,
                    errorMaxLines: 3,
                    counterText: '',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  key: const Key('porte_du_nom_continuer'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8B1E3F),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _enCours ? null : _continuer,
                  icon: _enCours ? const AnneauDeBouton(couleur: Colors.white) : const SizedBox.square(dimension: 18),
                  label: Text(_enCours ? tr('Un instant…', 'One moment…') : tr('Continuer', 'Continue')),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _enCours ? null : _changerDeCompte,
                  child: Text(tr('Ce n\'est pas mon compte', 'This isn\'t my account')),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  }
}
