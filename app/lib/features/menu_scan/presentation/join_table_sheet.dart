import 'package:flutter/material.dart';
import '../../../shared/widgets/chatmelier_busy_button.dart';
import '../../auth/domain/user_profile.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/evening_summary.dart';
import '../../auth/presentation/keep_evening_sheet.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../data/table_session_service.dart';
import 'comptoir_screen.dart';
import 'menu_table_consensus_guest_screen.dart';
import 'scanner_de_table.dart';
import '../../auth/presentation/reprise_de_soiree_sheet.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';

/// Rejoindre une table avec six caractères.
///
/// Le QR reste le chemin rapide, mais il échoue pour des raisons banales : écran rayé,
/// lumière basse, téléphone sans appareil photo, invité arrivé après le dessert. Un code
/// dit à voix haute n'a aucune de ces faiblesses — et il ne demande pas de compte, parce
/// qu'exiger une inscription au moment où l'on tend son téléphone à un ami tuerait la
/// seule boucle virale du produit.
class JoinTableSheet extends ConsumerStatefulWidget {
  const JoinTableSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        // Le contexte de la feuille, pas celui de l'appelant : ce dernier peut être démonté
        // pendant que la feuille est ouverte, et `MediaQuery.of` plantait alors (testeur
        // Google Play, 18/09). `viewInsetsOf` ne reconstruit aussi que sur le clavier.
        builder: (feuille) => Padding(
          padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(feuille).bottom),
          child: const JoinTableSheet(),
        ),
      );

  @override
  ConsumerState<JoinTableSheet> createState() => _JoinTableSheetState();
}

class _JoinTableSheetState extends ConsumerState<JoinTableSheet> {
  @override
  void initState() {
    super.initState();
    Usage.trace('rejoindre_table');
  }

  final _code = TextEditingController();
  final _nom = TextEditingController();
  bool _enCours = false;
  String? _erreur;

  @override
  void dispose() {
    _code.dispose();
    _nom.dispose();
    super.dispose();
  }

  /// Le prénom du compte : celui du profil serveur, sinon celui de la session, sinon « Invité ».
  Future<String> _nomDuCompte(ProviderContainer conteneur, bool isFr) async {
    final moi = conteneur.read(currentUserProvider);
    try {
      if (moi != null && !moi.isAnonymous) {
        final compte = await conteneur.read(authRepositoryProvider).getProfile(moi.id);
        final nom = compte?.displayName.trim() ?? '';
        if (nom.isNotEmpty && !UserProfile.estUnNomParDefaut(nom)) return nom;
      }
    } catch (_) {}
    final meta = (moi?.userMetadata?['display_name'] as String?)?.trim() ?? '';
    if (meta.isNotEmpty && !UserProfile.estUnNomParDefaut(meta)) return meta;
    return trSi(isFr, 'Invité', 'Guest');
  }

  Future<void> _rejoindre({required bool isFr}) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _enCours = true;
      _erreur = null;
    });

    // Un compte, sans formulaire. Ouvert ICI et non au démarrage : ce geste est le
    // premier qui produit quelque chose à garder — les verres de ce soir, le palais qui
    // se dessine. Ouvrir un compte à chaque lancement gonflerait la facture pour des gens
    // qui n'ont rien fait.
    //
    // S'il échoue (réglage Supabase absent, réseau coupé), on rejoint quand même : la
    // table fonctionne, seule la mémoire de la soirée manquera.
    await conteneur.read(authRepositoryProvider).assurerUneSession();

    // Le profil de goût part avec : c'est tout l'intérêt. Une table qui ne connaît pas
    // les palais de ses convives ne fait qu'un sondage à main levée.
    GuestProfile? profil;
    try {
      final p = await conteneur.read(tasteProfileServiceProvider).getPrimaryProfile();
      profil = GuestProfile.fromTasteProfile(p);
    } catch (_) {
      // Sans profil, on rejoint quand même : le nom suffit à être compté à table.
    }

    try {
      // Sans prénom saisi, celui du compte — jamais « Moi », le nom du profil principal (03/12).
      final nomAssis = _nom.text.trim().isNotEmpty ? _nom.text.trim() : await _nomDuCompte(conteneur, isFr);
      final service = conteneur.read(tableSessionServiceProvider);
      // Déjà assis sous ce prénom (on revient au comptoir) : ses verres notés et ce qu'il avait dit restent.
      final place = await TableSessionService.placeDe(service, _code.text, nomAssis);
      final t = await service.rejoindre(
            code: _code.text,
            nom: nomAssis,
            profil: TableSessionService.avecLaPlace(profil, place),
          );
      if (!mounted) return;

      // Ce que le palais savait AVANT la soirée. La différence, au retour, est ce qu'on
      // pourra annoncer sans exagérer.
      final avant = await conteneur.read(tasteProfileServiceProvider).getPrimaryProfile();
      final compteAvant = avant.questionnairesCompleted;
      if (!mounted) return;

      // La feuille reste montée sous l'écran de la table (03/12) : au retour, elle propose de garder la
      // soirée, puis se referme. Refermée avant, elle n'était plus là pour le proposer.
      final navigateur = Navigator.of(context);
      await navigateur.push(MaterialPageRoute(
        // Une ardoise de bar : l'invité note ses verres au comptoir, comme sur la page web (03/12).
        builder: (_) => t.menu.ardoise
            ? ComptoirScreen(ardoise: t.menu, codeExistant: _code.text.trim().toUpperCase(), nomAssis: nomAssis)
            : MenuTableConsensusGuestScreen(
          initialSessionId: t.sessionId,
          prechargedMenu: t.menu,
          // Le code, pour voir arriver les autres convives ; déjà assis, pour ne pas se
          // présenter une seconde fois.
          codeTable: _code.text.trim().toUpperCase(),
          dejaAssis: true,
          nomAssis: nomAssis,
            ),
      ));

      // Au retour de la table : la soirée est finie, c'est le moment de proposer de la
      // garder. Ni pendant — on interromprait le repas — ni plus tard, quand plus rien
      // ne rappellera pourquoi ça vaut la peine.
      if (!mounted) return;
      // La feuille se referme quoi qu'il arrive (03/12) : une erreur en proposant de garder la soirée ne la
      // laisse plus ouverte, bouton figé.
      setState(() => _enCours = false);
      try {
        await _proposerDeGarder(
          depart: compteAvant,
          lieu: t.menu.restaurantName,
          isFr: isFr,
        );
      } catch (e) {
        AppLogger.info('TABLE', 'Garder la soirée non proposé : $e');
      } finally {
        if (mounted) Navigator.of(context).pop();
      }
    } on TableSessionException catch (e) {
      if (!mounted) return;
      setState(() {
        _enCours = false;
        _erreur = e.cause == EchecDeTable.introuvable
            ? (trSi(isFr, 'Aucune table avec ce code. Il expire au bout de quatre heures — ' 'redemandez-le à la personne qui a scanné la carte.', 'No table with this code. Codes expire after four hours — ask whoever ' 'scanned the menu for a new one.'))
            : (trSi(isFr, 'Impossible de joindre le serveur. Vérifiez votre connexion.', 'Could not reach the server. Check your connection.'));
      });
    }
  }

  /// Propose de garder la soirée, si elle a laissé quelque chose et si le compte est
  /// encore anonyme.
  Future<void> _proposerDeGarder({
    required int depart,
    required String lieu,
    required bool isFr,
  }) async {
    final auth = ref.read(authRepositoryProvider);
    // Un compte déjà nommé n'a rien à convertir ; sans session du tout, il n'y a rien à
    // garder côté serveur, et promettre le contraire serait faux.
    if (!auth.aUneSession || !auth.estAnonyme) return;

    final apres = await ref.read(tasteProfileServiceProvider).getPrimaryProfile();
    final lignes = EveningSummary.lignes(
      profil: apres,
      verresGoutes: (apres.questionnairesCompleted - depart).clamp(0, 99),
      nomDuLieu: lieu.trim().isEmpty ? null : lieu.trim(),
    );
    if (lignes.isEmpty || !mounted) return;

    await KeepEveningSheet.show(context, cequiSeraGarde: lignes);
  }

  /// Le QR lu : son code remplit la case ; le prénom déjà là, on rejoint aussitôt.
  Future<void> _scannerLeQr({required bool isFr}) async {
    final code = await ScannerDeTable.scanner(context);
    if (code == null || !mounted) return;
    setState(() {
      _code.text = code;
      _erreur = null;
    });
    if (_nom.text.trim().isNotEmpty) await _rejoindre(isFr: isFr);
  }

  @override
  Widget build(BuildContext context) {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final theme = Theme.of(context);
    final pret = _code.text.trim().length == 6;

    return SafeArea(
      // Défilable (03/12) : avec le clavier et le bouton du QR, la feuille débordait sur les écrans moyens.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trSi(isFr, 'Rejoindre une table', 'Join a table'),
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              trSi(isFr, 'Le code à six caractères affiché sur le téléphone qui a scanné la carte.', 'The six-character code shown on the phone that scanned the menu.'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            // Le QR de l'hôte, lu par l'appareil photo (02/12) ; le code reste là pour tout le reste. Pas sur le web.
            if (ScannerDeTable.disponible) ...[
            OutlinedButton.icon(
              key: const ValueKey('scanner-le-qr'),
              onPressed: _enCours ? null : () => _scannerLeQr(isFr: isFr),
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: Text(trSi(isFr, 'Scanner le QR de la table', 'Scan the table\'s QR code')),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: Text(trSi(isFr, 'ou tapez le code', 'or type the code'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
            ),
            ],
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              maxLength: 6,
              style: const TextStyle(
                  fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 8),
              textAlign: TextAlign.center,
              inputFormatters: [
                // L'alphabet du serveur : ni 0/O ni 1/I/L, qui se lisent de travers dans
                // un restaurant mal éclairé.
                FilteringTextInputFormatter.allow(
                    RegExp('[ABCDEFGHJKMNPQRSTUVWXYZ23456789abcdefghjkmnpqrstuvwxyz]')),
                TextInputFormatter.withFunction((_, n) =>
                    n.copyWith(text: n.text.toUpperCase())),
              ],
              decoration: InputDecoration(
                counterText: '',
                hintText: '------',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (_) => setState(() => _erreur = null),
              onSubmitted: (_) => pret ? _rejoindre(isFr: isFr) : null,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nom,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: trSi(isFr, 'Votre prénom', 'Your first name'),
                helperText: trSi(isFr, 'Pour que la table sache qui a voté.', 'So the table knows who voted.'),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (_erreur != null) ...[
              const SizedBox(height: 14),
              Text(_erreur!,
                  style: TextStyle(color: theme.colorScheme.error, fontSize: 13)),
            ],
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: (!pret || _enCours) ? null : () => _rejoindre(isFr: isFr),
              icon: _enCours
                  ? const AnneauDeBouton(couleur: Colors.white)
                  : const Icon(Icons.groups_rounded),
              label: Text(trSi(isFr, 'Rejoindre', 'Join')),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape:
                    RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () => RepriseDeSoireeSheet.show(context),
                child: Text(
                  trSi(isFr, 'Une soirée à retrouver ? J\'ai un code de reprise', 'An evening to recover? I have a recovery code'),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
