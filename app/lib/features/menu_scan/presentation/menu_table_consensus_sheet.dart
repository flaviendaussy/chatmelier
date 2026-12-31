import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/data/taste_profile_service.dart';
import '../data/accords_de_la_carte.dart';
import '../../friends/data/friends_repository.dart';
import '../../friends/data/groupes_convives_store.dart';
import '../../friends/presentation/dialog_nom_groupe_convives.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../domain/menu_wine.dart';
import '../domain/menu_table_matcher_engine.dart';
import '../domain/food_pairing_engine.dart';
import '../../../shared/widgets/stylized_chatmelier_qr.dart';
import '../data/menu_table_session_manager.dart';
import '../data/table_session_service.dart';
import '../domain/palais_saisi.dart';
import '../domain/table_matchmaker.dart';
import 'table_matchmaker_sheet.dart';
import '../../../shared/widgets/bandeau_connexion_perdue.dart';
import '../../../shared/services/sondage_espace.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../../shared/utils/app_logger.dart';
import 'titre_du_classement.dart';
import '../../../shared/utils/langue.dart';
import 'carte_deux_bouteilles.dart';
import 'en_direct.dart';
import 'gouts_de_la_table.dart';
import 'table_en_quatre_temps.dart';
import '../domain/fin_de_soiree.dart';
import 'note_d_un_geste_sheet.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';
import 'fond_de_table.dart';

class MenuTableConsensusSheet extends ConsumerStatefulWidget {
  /// La table ouverte au serveur pour chaque carte et chaque compte (02/12, clé « compte|carte » depuis le
  /// 03/12) : fermer puis rouvrir la feuille garde le même code, et les amis déjà assis ne restent pas sur
  /// une table que plus personne ne regarde. Un autre compte sur le téléphone n'en hérite pas.
  static final Map<String, TableOuverte> _tablesOuvertes = {};

  /// Tout oublier : changement de compte (`oublierLeCompte`), essais.
  static void oublierLesTablesOuvertes() => _tablesOuvertes.clear();

  /// Accesseur en lecture seule sur une table déjà ouverte et encore valide pour [menuId]
  /// et le compte courant (permet à `MenuChatAssistantSheet` de connaître les convives et plats).
  static TableOuverte? tableOuvertePour(String menuId, String? compte) {
    final t = _tablesOuvertes['${compte ?? '-'}|$menuId'];
    if (t == null || !t.expireLe.isAfter(DateTime.now())) return null;
    return t;
  }

  final ScannedMenu menu;

  /// Ouvre d'emblée le choix en glissant (oui, non, peut-être), la table derrière.
  final bool enGlissant;

  /// Plafond de budget initial hérité des filtres de la carte (Cycle 1 · W6).
  final double? budgetMax;

  const MenuTableConsensusSheet({super.key, required this.menu, this.enGlissant = false, this.budgetMax});

  static Future<void> show(
    BuildContext context, {
    required ScannedMenu menu,
    bool enGlissant = false,
    double? budgetMax,
  }) {
    // Trace d'usage : la console d'administration compte ce qui ne laisse rien en base.
    AppLogger.info('USAGE', menu.cave ? 'choisir_ensemble_cave' : 'consensus_de_table');
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => MenuTableConsensusSheet(menu: menu, enGlissant: enGlissant, budgetMax: budgetMax),
    );
  }

  @override
  ConsumerState<MenuTableConsensusSheet> createState() => _MenuTableConsensusSheetState();
}

class _MenuTableConsensusSheetState extends ConsumerState<MenuTableConsensusSheet> with ArriveesALaTable {
  final List<GuestProfile> _tableGuests = [];

  /// Les convives que l'hôte a retirés de la table (prénoms en minuscules) : le sondage ne
  /// les rassoit pas toutes les six secondes.
  final Set<String> _ecartes = {};
  List<MenuTableMatchResult> _top3 = [];

  /// Deux bouteilles, quand une seule laisse trop de convives de côté (E4).
  PaireDeBouteilles? _paire;

  /// Plafond de budget choisi par l'hôte (null = tous les prix, Cycle 1 · W6).
  double? _budgetMax;

  List<MenuWine> get _vinsEligibles => MenuTableMatcherEngine.filtrerParBudget(widget.menu.wines, _budgetMax);

  String _libelleBudget(double prix) => '≤ ${widget.menu.formaterPrix(prix)}';

  /// Ce que la table a commandé (E2), et les notes données ce soir sur ce téléphone.
  final List<VinChoisi> _choix = [];
  final Map<String, NoteDonnee> _notesDuSoir = {};

  /// Le dernier résultat publié pour la page invité (F1) : on ne republie que s'il change.
  String? _dernierResultatPublie;

  /// La place de l'hôte au serveur, lue en rouvrant une table (son plat, ses avis), et sa fusion avec la
  /// place à l'écran : ce qui est dit à l'écran l'emporte, ce qui n'y est pas encore revient du serveur.
  GuestProfile? _placeReprise;

  GuestProfile _fusionnerLaPlace(GuestProfile local) {
    final serveur = _placeReprise;
    if (serveur == null) return local;
    final fusion = local.copie(
      plat: local.plat ?? serveur.plat,
      avis: local.avis.isEmpty ? serveur.avis : local.avis,
      neBoitPas: local.neBoitPas || serveur.neBoitPas,
    );
    if (_avisHote.isEmpty && fusion.avis.isNotEmpty) {
      _avisHote = {
        for (final e in fusion.avis.entries)
          if (AvisDeTable.depuis(e.value) case final a?) e.key: a,
      };
    }
    return fusion;
  }

  /// La table telle que le serveur l'a rendue au dernier sondage.
  String? _derniereTableLue;
  late final String _tableSessionId;

  /// Le code délivré par le serveur, quand la table a pu être ouverte.
  ///
  /// L'ancien « code de partage » était fabriqué ici à partir de l'horodatage et ne
  /// correspondait à rien : on invitait les convives à le saisir alors qu'aucun écran ne
  /// pouvait le résoudre. Celui-ci se tape et fonctionne.
  String? _codeServeur;
  bool _ouvertureEnCours = true;

  /// Les convives qui ont rejoint depuis leur propre téléphone.
  SondageEspace? _sondage;
  bool _connexionPerdue = false;

  /// Au premier sondage, ceux qui étaient déjà là ne « viennent » pas d'arriver.
  bool _premierSondage = true;

  @override
  void initState() {
    super.initState();
    _budgetMax = widget.budgetMax;
    _tableSessionId = 'TABLE-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';
    MenuTableSessionManager.registerSession(_tableSessionId, widget.menu);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _initHostAndDemo();
      if (widget.enGlissant && mounted) await _ouvrirLeMatchmaker();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ouvrirLaTable();
      // Le QR attend son logo pour se dessiner : chargé d'avance, il n'apparaît pas en barre blanche.
      if (mounted) precacheImage(const AssetImage('assets/images/logo_transparent_128.png'), context, onError: (_, __) {});
    });
  }

  @override
  void dispose() {
    _sondage?.arreter();
    super.dispose();
  }

  /// Ouvre la table côté serveur, et se met à écouter qui arrive.
  String get _cleDeLaTable {
    String? compte;
    try {
      compte = ref.read(currentUserProvider)?.id;
    } catch (_) {}
    return '${compte ?? '-'}|${widget.menu.id}';
  }

  Future<void> _ouvrirLaTable() async {
    try {
      final cle = _cleDeLaTable;
      var deja = MenuTableConsensusSheet._tablesOuvertes[cle];
      // Expirée (ou sur le point de l'être) : on l'oublie et on en ouvre une autre.
      if (deja != null && !deja.expireLe.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
        MenuTableConsensusSheet._tablesOuvertes.remove(cle);
        deja = null;
      }
      final reprise = deja != null;
      final t = deja ?? await ref.read(tableSessionServiceProvider).ouvrir(restaurantName: widget.menu.restaurantName, menu: widget.menu);
      MenuTableConsensusSheet._tablesOuvertes[cle] = t;
      if (!mounted) return;
      setState(() {
        _codeServeur = t.code;
        _ouvertureEnCours = false;
      });
      if (reprise) {
        // Rouvrir la feuille : la bouteille déjà prise (temps 4) revient, sans attendre de la reprendre.
        EtatDeTable? etat;
        try {
          etat = await ref.read(tableSessionServiceProvider).lireEtat(t.code);
        } catch (_) {}
        final repris = etat?.choix ?? const <VinChoisi>[];
        if (mounted && repris.isNotEmpty) {
          setState(() => _choix
            ..clear()
            ..addAll(repris));
        }
      }
      if (!mounted) return;
      final inscription = _inscrireLHote(t.code, reprise: reprise);
      if (reprise) {
        // Table reprise (03/12) : l'hôte est inscrit sous son prénom AVANT la première lecture des convives ;
        // sinon il s'y voyait deux fois (« Moi » et « Flavien ») et comptait double toute la soirée.
        try {
          await inscription.timeout(const Duration(seconds: 8));
        } catch (_) {}
        if (!mounted) return;
      } else {
        unawaited(inscription);
      }
      // Les convives assis avant que la table ne s'ouvre la rejoignent aussi.
      for (final g in List.of(_tableGuests)) {
        unawaited(_asseoirAuServeur(g));
      }
      // Sondage plutôt que temps réel : une politique RLS ne peut pas recevoir le code en
      // paramètre, et l'ouvrir à tous laisserait lister les tables en cours. Quatre
      // convives autour d'une table ne justifient pas d'y sacrifier ça — six secondes
      // suffisent à ce que l'arrivée d'un ami paraisse immédiate.
      _sondage = SondageEspace(
        etiquette: 'Convives de la table ${t.code}',
        tache: _rafraichirConvives,
        surAlerte: (alerte) {
          if (mounted) setState(() => _connexionPerdue = alerte);
        },
        // Une table reprise a déjà ses convives : on les relit tout de suite, pas dans six secondes.
      )..demarrer(immediat: reprise);
    } catch (_) {
      if (!mounted) return;
      // La table reste utilisable en local : l'hôte garde son écran, ses convives ajoutés
      // à la main et son consensus. Seule l'invitation à distance manque, et on le dit.
      setState(() => _ouvertureEnCours = false);
    }
  }

  /// Le prénom sous lequel l'hôte s'est assis à sa propre table (voir [_inscrireLHote]).
  String? _nomHoteInscrit;

  /// L'identifiant de l'hôte dans `_tableGuests`, et ses avis au matchmaker de table.
  String? _idHote;
  Map<String, AvisDeTable> _avisHote = {};

  /// Le matchmaker de la table, pour l'hôte : ses avis pèsent chez lui et, par le
  /// serveur, chez chaque invité.
  Future<void> _ouvrirLeMatchmaker() async {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final hote = _tableGuests.where((g) => g.id == _idHote).firstOrNull ??
        (_tableGuests.isNotEmpty ? _tableGuests.first : null);
    if (hote == null) return;
    final avis = await TableMatchmakerSheet.show(
      context,
      // Les réponses par axe valent pour toute la carte (07/12) : plus seulement huit vins.
      candidats: TableMatchmaker.candidats(_vinsEligibles, _tableGuests, nombre: 40),
      moi: hote,
      isFr: isFr,
      avisDeja: _avisHote,
    );
    if (avis == null || !mounted) return;
    if (avis.isNotEmpty) AppLogger.info('USAGE', 'matchmaker_de_table');
    _avisHote = avis;
    final avecAvis = hote.copie(avis: {for (final e in avis.entries) e.key: e.value.name});
    setState(() {
      final i = _tableGuests.indexWhere((g) => g.id == hote.id);
      if (i >= 0) _tableGuests[i] = avecAvis;
    });
    _calculateConsensus();
    await _envoyerLaPlaceDeLHote(avecAvis);
  }

  /// La note que mon palais donne à chaque vin de cette carte rejoint ma place : la table compte alors comme ma
  /// carte (31/12). Après coup, pour ne pas retarder l'ouverture.
  Future<void> _apporterMesNotes(String idHote) async {
    final accords = await AccordsDeLaCarte.lire(ProviderScope.containerOf(context, listen: false), widget.menu.wines);
    if (accords.isEmpty || !mounted) return;
    final i = _tableGuests.indexWhere((g) => g.id == idHote);
    if (i < 0) return;
    final avec = _tableGuests[i].copie(accords: accords);
    setState(() => _tableGuests[i] = avec);
    _calculateConsensus();
    await _envoyerLaPlaceDeLHote(avec);
  }

  /// La place de l'hôte à sa table, avec ses avis et son plat : elle pèse chez chaque invité.
  Future<void> _envoyerLaPlaceDeLHote(GuestProfile hote) async {
    final code = _codeServeur;
    final nom = _nomHoteInscrit;
    if (code == null || nom == null) return;
    try {
      await ref.read(tableSessionServiceProvider).rejoindre(code: code, nom: nom, profil: hote);
    } catch (e) {
      AppLogger.warning('TABLE', 'Place de l\'hôte non transmise à la table $code: $e');
    }
  }

  /// Ce que mange un convive (R4) : l'hôte dit le sien, et celui des convives ajoutés à la
  /// main. Ceux qui ont rejoint depuis leur téléphone le disent eux-mêmes.
  bool _platModifiable(GuestProfile g) => g.id == _idHote || g.id.startsWith('guest_');

  /// Assis sur ce téléphone par l'hôte : ajouté à la main (`guest_…`) ou un ami (`guest_ami_…`).
  bool _assisIci(GuestProfile g) => g.id != _idHote && g.id.startsWith('guest_');

  /// Un convive assis ici prend aussi sa place à la table du serveur : l'invité qui suit la
  /// table dans l'app calcule le consensus avec lui, comme l'hôte. Jamais sous le prénom d'un
  /// autre : `join_table_session` écraserait sa place.
  Future<void> _asseoirAuServeur(GuestProfile g) async {
    final code = _codeServeur;
    if (code == null || !_assisIci(g)) return;
    final nom = g.name.trim().toLowerCase();
    if (nom.isEmpty || nom == _nomHoteInscrit?.toLowerCase()) return;
    if (_tableGuests.where((x) => x.name.trim().toLowerCase() == nom).length > 1) return;
    try {
      await ref.read(tableSessionServiceProvider).rejoindre(code: code, nom: g.name.trim(), profil: g);
    } catch (e) {
      AppLogger.warning('TABLE', 'Convive assis par l\'hôte non transmis à la table $code: $e');
    }
  }

  void _asseoir(GuestProfile g) {
    _ecartes.remove(g.name.trim().toLowerCase());
    setState(() => _tableGuests.add(g));
    _calculateConsensus();
    unawaited(_asseoirAuServeur(g));
  }

  Future<void> _choisirLePlat(GuestProfile g) async {
    final fr = _isFr;
    final choix = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1A1020),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  g.id == _idHote
                      ? trSi(fr, 'Ce que vous mangez (le plus proche)', 'What you\'re eating (closest match)')
                      : trSi(fr, 'Ce que mange {name} (le plus proche)', 'What {name} is eating (closest match)',
                          {'name': _nomAffiche(g)}),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  trSi(fr, 'Le plat compte pour un tiers dans son vote ; ses goûts restent l\'essentiel.',
                      'The dish counts for about a third of their vote; their taste still comes first.'),
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              for (final c in FoodPairingEngine.categories)
                ListTile(
                  title: Text(FoodPairingEngine.libelle(c, isFr: fr), style: const TextStyle(color: Colors.white)),
                  trailing: g.plat == c ? const Icon(Icons.check_rounded, color: Color(0xFFD4AF37)) : null,
                  onTap: () => Navigator.pop(ctx, c),
                ),
              ListTile(
                title: Text(trSi(fr, 'Rien de particulier', 'Nothing in particular'),
                    style: const TextStyle(color: Colors.white70)),
                trailing: g.plat == null ? const Icon(Icons.check_rounded, color: Color(0xFFD4AF37)) : null,
                onTap: () => Navigator.pop(ctx, ''),
              ),
            ],
          ),
        ),
      ),
    );
    if (choix == null || !mounted) return;
    final nouveau = choix.isEmpty ? g.copie(sansPlat: true) : g.copie(plat: choix);
    setState(() {
      final i = _tableGuests.indexWhere((x) => x.id == g.id);
      if (i >= 0) _tableGuests[i] = nouveau;
    });
    _calculateConsensus();
    if (g.id == _idHote) {
      await _envoyerLaPlaceDeLHote(nouveau);
    } else {
      await _asseoirAuServeur(nouveau);
    }
  }

  /// L'hôte s'assoit à sa propre table, sous son prénom et avec son vrai palais.
  ///
  /// Sans cela, les invités ne le voyaient pas : leur écran calculait le consensus avec
  /// un « Hôte de la table » aux goûts génériques (« Rouge, Blanc »).
  Future<void> _inscrireLHote(String code, {bool reprise = false}) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    try {
      final profiles = await conteneur.read(tasteProfilesListProvider.future);
      final primary = profiles.firstWhere((p) => p.isPrimary, orElse: () => profiles.first);
      final userId = conteneur.read(currentUserProvider)?.id;
      final compte = userId == null ? null : await conteneur.read(authRepositoryProvider).getProfile(userId);
      final prenom = (compte?.displayName.trim().isNotEmpty ?? false) ? compte!.displayName.trim() : primary.name;
      // Connu dès maintenant : le sondage reconnaît la place de l'hôte même si son inscription traîne.
      _nomHoteInscrit = prenom;
      // Sa place à l'écran si elle existe déjà : un plat ou des avis donnés avant que la
      // table ne soit ouverte partent avec lui.
      var local = _tableGuests.where((g) => g.id == _idHote).firstOrNull;
      // Table reprise : sa place au serveur garde son plat et ses avis ; une place neuve ne doit pas les
      // effacer (03/12). L'écran de l'hôte peut ne pas être encore prêt : la place lue l'attend.
      if (reprise) {
        final lus = await conteneur.read(tableSessionServiceProvider).lireConvives(code) ?? const <GuestProfile>[];
        _placeReprise = lus.where((g) => g.name.trim().toLowerCase() == prenom.toLowerCase()).firstOrNull;
        if (_placeReprise != null && mounted) {
          final repris = _fusionnerLaPlace(local ?? GuestProfile.fromTasteProfile(primary));
          local = repris;
          setState(() {
            final i = _tableGuests.indexWhere((g) => g.id == _idHote);
            if (i >= 0) _tableGuests[i] = repris.copie(id: _tableGuests[i].id);
          });
          // Son plat et ses avis retrouvés comptent tout de suite dans le choix de la table.
          _calculateConsensus();
        }
      }
      await conteneur.read(tableSessionServiceProvider).rejoindre(
            code: code,
            nom: prenom,
            profil: local ?? GuestProfile.fromTasteProfile(primary),
          );
      _nomHoteInscrit = prenom;
    } catch (e) {
      AppLogger.warning('TABLE', 'Inscription de l\'hôte à sa table impossible ($code): $e');
    }
  }

  Future<bool> _rafraichirConvives() async {
    final code = _codeServeur;
    if (code == null || !mounted) return true;
    final lus = await ref.read(tableSessionServiceProvider).lireConvives(code);
    if (lus == null) return false;
    final distants = lus;
    if (!mounted) return true;
    // Rien n'a changé à la table depuis le dernier passage : ni recalcul, ni republication toutes les six
    // secondes (03/12).
    final empreinte = jsonEncode([for (final g in distants) g.toJson()]);
    if (empreinte == _derniereTableLue && !_premierSondage) return true;
    _derniereTableLue = empreinte;
    // Une table encore vide compte comme premier sondage : le premier qui arrive ensuite s'annonce.
    if (distants.isEmpty) {
      _premierSondage = false;
      return true;
    }
    final arrives = <String>[];
    setState(() {
      for (final g in distants) {
        final nom = g.name.trim().toLowerCase();
        // L'hôte est déjà à l'écran, sous son profil local : ne pas le compter deux fois.
        if (_nomHoteInscrit != null && nom == _nomHoteInscrit!.toLowerCase()) continue;
        // Retiré par l'hôte : il ne revient pas au sondage suivant.
        if (_ecartes.contains(nom)) continue;
        final deja = _tableGuests.indexWhere((x) => x.name.trim().toLowerCase() == nom);
        if (deja >= 0) {
          // Assis sur ce téléphone : le serveur n'en a que l'écho, l'écran garde sa version.
          if (!_assisIci(_tableGuests[deja])) _tableGuests[deja] = g;
        } else {
          _tableGuests.add(g);
          // Au premier sondage, ceux qui étaient déjà là ne « viennent » pas d'arriver.
          if (!_premierSondage) arrives.add(g.name.trim());
        }
      }
    });
    _premierSondage = false;
    _calculateConsensus();
    for (final nom in arrives) {
      annoncerLArrivee(nom, isFr: _isFr);
    }
    return true;
  }

  Future<void> _initHostAndDemo() async {
    try {
      final profiles = await ref.read(tasteProfilesListProvider.future);
      final primary = profiles.firstWhere((p) => p.isPrimary, orElse: () => profiles.first);
      if (mounted) {
        final host = _fusionnerLaPlace(GuestProfile.fromTasteProfile(primary));
        _idHote = host.id;
        setState(() {
          if (!_tableGuests.any((g) => g.id == host.id)) {
            _tableGuests.add(host);
          }
        });
        unawaited(_apporterMesNotes(host.id));
      }
    } catch (_) {
      if (mounted) {
        _idHote = 'host_me';
        setState(() {
          // Nom et archétype restent en français : ce sont des clés (voir _nomAffiche et
          // GuestProfile.archetypeAffiche pour l'affichage).
          _tableGuests.add(const GuestProfile(
            id: 'host_me',
            name: 'Moi (Hôte)',
            favoriteTypes: ['Rouge', 'Blanc'],
            archetype: 'Curieux & Éclectique',
          ));
        });
      }
    }

    // Plus d'invitée de démonstration : « Camille », convive fictive aux goûts de blancs
    // minéraux, s'ajoutait à toute table où l'hôte était seul, et pesait dans le
    // consensus d'un vrai repas. Seul à table, l'hôte a un consensus d'une personne.

    _calculateConsensus();
  }

  bool get _isFr => Localizations.localeOf(context).languageCode == 'fr';

  /// La table choisit dans la cave de l'hôte (28/10) : on ouvre une bouteille plutôt qu'on
  /// ne la commande, et ce qui se lit « carte » se lit « cave ».
  bool get _cave => widget.menu.cave;

  /// Le nom d'un convive à l'écran : l'hôte, nommé « Moi » par son profil principal, se
  /// lit « Me » en anglais, « Yo » en espagnol, « Io » en italien. La valeur stockée ne change
  /// pas (elle sert d'identité).
  String _nomAffiche(GuestProfile g) {
    if (_isFr || g.id != _idHote) return g.name;
    return switch (g.name) {
      'Moi' => tr('Moi', 'Me'),
      'Moi (Hôte)' => tr('Moi (hôte)', 'Me (host)'),
      _ => g.name,
    };
  }

  void _calculateConsensus() {
    final eligibles = _vinsEligibles;
    final fr = Localizations.localeOf(context).languageCode == 'fr';
    if (_tableGuests.isEmpty || eligibles.isEmpty) {
      setState(() {
        _top3 = [];
        _paire = null;
      });
      if (_tableGuests.isNotEmpty) _publierLeResultat(fr);
      return;
    }

    final top3 = MenuTableMatcherEngine.rankTop3WinesForTable(
      menuWines: eligibles,
      guests: _tableGuests,
      isFr: fr,
      idLecteur: _idHote,
    );
    final paire = MenuTableMatcherEngine.meilleurePaire(
      MenuTableMatcherEngine.classerLaCarte(menuWines: eligibles, guests: _tableGuests, isFr: fr),
    );

    setState(() {
      _top3 = top3;
      _paire = paire;
    });
    _publierLeResultat(fr);
  }

  /// Publie le résultat de la table pour la page invité (V2.3 · F1), s'il a changé.
  ///
  /// Les raisons sont rédigées sans « vous » : elles seront lues par les convives, pas par
  /// l'hôte. L'hôte y figure sous le prénom qu'il a donné à la table.
  void _publierLeResultat(bool fr) {
    final code = _codeServeur;
    final eligibles = _vinsEligibles;
    if (code == null || _tableGuests.isEmpty) return;
    final convives = [
      for (final g in _tableGuests)
        g.id == _idHote && _nomHoteInscrit != null ? g.copie(name: _nomHoteInscrit) : g,
    ];
    final podium = eligibles.isEmpty
        ? const <MenuTableMatchResult>[]
        : MenuTableMatcherEngine.rankTop3WinesForTable(
            menuWines: eligibles,
            guests: convives,
            isFr: fr,
          );
    final paire = eligibles.isEmpty ? null : _paire;
    // Les convives lisent la page dans leur langue, pas forcément celle de l'hôte : les
    // raisons sont rédigées dans chaque langue de l'app.
    final raisonsTraduites = <String, Map<String, String>>{};
    final phrasesDeLaPaire = <String, String>{};
    if (podium.isNotEmpty) {
      for (final langue in Langue.supportees) {
        dansLaLangue(langue, () {
          final enFrancais = langue == 'fr';
          for (final r in MenuTableMatcherEngine.rankTop3WinesForTable(
            menuWines: eligibles,
            guests: convives,
            isFr: enFrancais,
          )) {
            (raisonsTraduites[r.menuWine.cacheKey] ??= {})[langue] = r.consensusRationale;
          }
          if (paire != null) phrasesDeLaPaire[langue] = RedactionDesRaisons.phraseDeLaPaire(paire, isFr: enFrancais);
        });
      }
    }
    final resultat = ResultatDeTable.publier(
      restaurant: widget.menu.restaurantName,
      langue: Localizations.localeOf(context).languageCode,
      convives: convives,
      podium: podium,
      paire: paire,
      phraseDeLaPaire: paire == null ? null : RedactionDesRaisons.phraseDeLaPaire(paire, isFr: fr),
      raisonsTraduites: raisonsTraduites,
      phrasesDeLaPaire: phrasesDeLaPaire,
      budget: _budgetMax == null ? null : _libelleBudget(_budgetMax!),
    );
    final empreinte = jsonEncode(resultat);
    if (empreinte == _dernierResultatPublie) return;
    _dernierResultatPublie = empreinte;
    unawaited(ref.read(tableSessionServiceProvider).publierResultat(code, resultat));
  }

  Future<void> _noter(VinChoisi vin) async {
    if (_cave) return _deboucher(vin);
    final donnee = await NoteDUnGesteSheet.show(
      context,
      vin: vin,
      restaurant: widget.menu.restaurantName,
      convives: [for (final g in _tableGuests) if (g.id != _idHote) g.name],
      note: _notesDuSoir[vin.cle]?.note,
      idDegustation: _notesDuSoir[vin.cle]?.idDegustation,
    );
    if (donnee != null && mounted) setState(() => _notesDuSoir[vin.cle] = donnee);
  }

  /// Dans sa cave, l'hôte ne note pas d'un geste un vin « bu dehors » : il ouvre SA
  /// bouteille, qui sort du stock et entre au journal avec sa note et ses convives (le
  /// passage en caisse). Les invités, eux, la notent d'un geste sur leur téléphone.
  void _deboucher(VinChoisi vin) {
    final bouteille = widget.menu.wines.where((w) => w.cacheKey == vin.cle).firstOrNull;
    if (bouteille == null) return;
    AppLogger.info('USAGE', 'choisir_ensemble_deboucher');
    // Les convives de la table suivent : l'hôte n'a pas à les cocher de nouveau.
    context.push('/checkout?bottleId=${bouteille.id}',
        extra: <String>[for (final g in _tableGuests) if (g.id != _idHote) g.name]);
  }

  /// Les amis de l'hôte, qu'il peut asseoir d'un geste avec leur vrai palais, même absents
  /// de la soirée sur leur téléphone (ce que faisait l'accord multi-palais de la cave).
  Widget _amisAAsseoir({VoidCallback? apres}) {
    final amis = ref.watch(friendsListProvider).valueOrNull ?? const [];
    final groupes = ref.watch(groupesConvivesProvider);
    final libres = [
      for (final f in amis)
        if (!_tableGuests.any((g) => g.id == 'guest_ami_${f.friendUserId}' ||
            g.name.trim().toLowerCase() == f.displayName.trim().toLowerCase()))
          f,
    ];
    final amisAssis = [
      for (final g in _tableGuests)
        if (g.id.startsWith('guest_ami_')) g,
    ];
    if (libres.isEmpty && groupes.isEmpty && amisAssis.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (groupes.isNotEmpty) ...[
          Text(tr('Groupes mémorisés', 'Saved groups'), style: const TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final g in groupes)
                InputChip(
                  key: Key('groupe_convives_${g.id}'),
                  backgroundColor: const Color(0xFF6A1B9A).withValues(alpha: 0.25),
                  side: BorderSide(color: const Color(0xFFD4AF37).withValues(alpha: 0.45)),
                  label: Text('👥 ${g.nom}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                  deleteIcon: const Icon(Icons.close, size: 14, color: Colors.white70),
                  onDeleted: () => unawaited(ref.read(groupesConvivesProvider.notifier).supprimerGroupe(g.id)),
                  onPressed: () async {
                    final aAsseoir = [
                      for (final f in amis)
                        if ((g.membresIds.contains(f.friendUserId) ||
                                g.nomsMembres.any((n) => n.trim().toLowerCase() == f.displayName.trim().toLowerCase())) &&
                            !_tableGuests.any((x) =>
                                x.id == 'guest_ami_${f.friendUserId}' ||
                                x.name.trim().toLowerCase() == f.displayName.trim().toLowerCase()))
                          f,
                    ];
                    if (aAsseoir.isEmpty) return;
                    var hydrates = aAsseoir;
                    try {
                      hydrates = await ref.read(friendsRepositoryProvider).hydraterPalais(aAsseoir);
                    } catch (_) {}
                    if (!mounted) return;
                    for (final f in hydrates) {
                      _asseoir(GuestProfile.fromTasteProfile(f.tasteProfile, nom: f.displayName)
                          .copie(id: 'guest_ami_${f.friendUserId}'));
                    }
                    apres?.call();
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (libres.isNotEmpty) ...[
          Text(trSi(_isFr, 'Mes amis', 'My friends'), style: const TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in libres)
                ActionChip(
                  backgroundColor: Colors.white.withValues(alpha: 0.05),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                  avatar: const Icon(Icons.add, size: 14, color: Color(0xFFD4AF37)),
                  label: Text(f.displayName, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  onPressed: () async {
                    // Hydrater le vrai palais partagé de l'ami avant de l'asseoir à table (évite un profil nu neutre).
                    var profilAmi = f.tasteProfile;
                    try {
                      final hydrates = await ref.read(friendsRepositoryProvider).hydraterPalais([f]);
                      if (hydrates.isNotEmpty) profilAmi = hydrates.first.tasteProfile;
                    } catch (_) {}
                    if (!mounted) return;
                    _asseoir(GuestProfile.fromTasteProfile(profilAmi, nom: f.displayName).copie(id: 'guest_ami_${f.friendUserId}'));
                    apres?.call();
                  },
                ),
            ],
          ),
        ],
        if (amisAssis.length >= 2)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton.icon(
              key: const Key('enregistrer_groupe_table'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFD4AF37),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () async {
                final nom = await DialogNomGroupeConvives.montrer(context);
                if (nom == null || !mounted) return;
                await ref.read(groupesConvivesProvider.notifier).enregistrerGroupe(
                      nom: nom,
                      membresIds: [for (final g in amisAssis) g.id.replaceFirst('guest_ami_', '')],
                      nomsMembres: [for (final g in amisAssis) g.name],
                    );
                apres?.call();
              },
              icon: const Icon(Icons.bookmark_add_outlined, size: 15),
              label: Text(tr('+ Enregistrer ce groupe', '+ Save this group'), style: const TextStyle(fontSize: 12)),
            ),
          ),
      ]),
    );
  }

  void _addGuestDialog() {
    final fr = _isFr;
    // La case est vide ; laissée vide, « Convive 3 » (ce que dit l'exemple).
    final parDefaut = '${trSi(fr, 'Convive', 'Guest')} ${_tableGuests.length + 1}';
    final nameCtrl = TextEditingController();
    String selectedStyle = 'equilibre';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => LibereALaFermeture(controleurs: [nameCtrl], child: AlertDialog(
          backgroundColor: const Color(0xFF1E1A24),
          title: Text(trSi(fr, 'Ajouter un convive à table', 'Add a guest to the table'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: trSi(fr, 'Prénom du convive', 'Guest\'s first name'),
                  hintText: parDefaut,
                  hintStyle: const TextStyle(color: Colors.white38),
                  labelStyle: const TextStyle(color: Color(0xFFD4AF37)),
                  enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.white30)),
                ),
              ),
              const SizedBox(height: 18),
              Text(trSi(fr, 'Profil / Préférences :', 'Profile / Preferences:'),
                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
              const SizedBox(height: 8),
              DropdownButton<String>(
                value: selectedStyle,
                isExpanded: true,
                dropdownColor: const Color(0xFF282230),
                style: const TextStyle(color: Colors.white),
                items: [
                  DropdownMenuItem(value: 'equilibre', child: Text(trSi(fr, '🍷 Curieux & Éclectique', '🍷 Curious & eclectic'))),
                  DropdownMenuItem(
                      value: 'puissant',
                      child: Text(trSi(fr, '🧱 Grands Rouges Puissants & Tanniques', '🧱 Big, powerful, tannic reds'))),
                  DropdownMenuItem(
                      value: 'mineral', child: Text(trSi(fr, '⚡ Blancs Tendus, Frais & Minéraux', '⚡ Taut, crisp, mineral whites'))),
                  DropdownMenuItem(value: 'tendre', child: Text(trSi(fr, '🍯 Blancs tendres ou doux', '🍯 Off-dry and sweet whites'))),
                  DropdownMenuItem(
                      value: 'fruit', child: Text(trSi(fr, '🍒 Rouges Fruit Croquant & Souples', '🍒 Crunchy, supple fruity reds'))),
                  DropdownMenuItem(
                      value: 'sans_tanin', child: Text(trSi(fr, '🕊️ Aversion stricte aux tanins durs', '🕊️ No firm tannins at all'))),
                ],
                onChanged: (v) {
                  if (v != null) setDlgState(() => selectedStyle = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(trSi(fr, 'Annuler', 'Cancel'), style: const TextStyle(color: Colors.white60)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
              onPressed: () {
                final name = nameCtrl.text.trim().isEmpty ? parDefaut : nameCtrl.text.trim();
                final id = 'guest_${DateTime.now().millisecondsSinceEpoch}';
                // Un style choisi est une déclaration (V2.6) : il compte pleinement, comme les
                // curseurs de la page invité, dont ce sont les mêmes points de départ.
                final style = PalaisSaisi.prereglages[selectedStyle];
                final newGuest = selectedStyle == 'equilibre' || style == null
                    ? GuestProfile(id: id, name: name, archetype: 'Curieux & Éclectique')
                    : style.versConvive(id: id, nom: name, fr: fr);

                _asseoir(newGuest);
                Navigator.pop(ctx);
              },
              child: Text(trSi(fr, 'Ajouter à table', 'Add to table'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        )),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FondDeTable(builder: _ecran);

  Widget _ecran(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF140F1A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: Color(0xFFD4AF37), width: 1.5)),
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B1E3F).withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                  ),
                  child: const Icon(Icons.groups_rounded, color: Color(0xFFD4AF37), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _cave ? trSi(_isFr, 'Choisir ensemble dans la cave', 'Choose together from the cellar') : widget.menu.restaurantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _codeServeur != null
                                  ? trSi(_isFr, 'Table {code}', 'Table {code}', {'code': _codeServeur})
                                  : vinsPourConvives(widget.menu.wines.length, _tableGuests.length, _isFr),
                              style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 12),
                            ),
                          ),
                          // En direct : la table est ouverte au serveur et le sondage répond.
                          if (_codeServeur != null && !_connexionPerdue) ...[
                            const SizedBox(width: 8),
                            EnDirect(isFr: _isFr),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(tooltip: tr('Fermer', 'Close'), 
                  icon: const Icon(Icons.close, color: Colors.white60),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white10, height: 1),

          // Liste déroulante
          Expanded(
            // Le fond de la feuille est peint au-dessus : un Material transparent porte les effets du
            // toucher des lignes et de « Autres choix ».
            child: Material(
              type: MaterialType.transparency,
              child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (annonceDArrivee != null) BandeauDArrivee(annonceDArrivee!),
                // Une bouteille prise : le temps 4, pour tout le monde. Hôte seul : inviter d'abord.
                // Dès le deuxième convive : le choix de la table en haut.
                if (_choix.isNotEmpty) ...[
                  _ceSoirOnBoit(),
                  const SizedBox(height: 18),
                  _aTable(),
                ] else if (_tableGuests.length < 2) ...[
                  _blocInviter(),
                  const SizedBox(height: 18),
                  _aTable(),
                  const SizedBox(height: 18),
                  _leChoix(),
                ] else ...[
                  _leChoix(),
                  const SizedBox(height: 18),
                  _aTable(),
                ],
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── La table en quatre temps (maquette validée par Flavien le 02/12) ─────────────────────────
  // Hôte seul : « Inviter » en haut. Dès le deuxième convive : « Le choix de la table » en haut. Une
  // bouteille prise : « Ce soir, on boit » pour tout le monde. Un seul bloc « À table (n) ».

  static const _or = orDeLaTable;

  /// Inviter : le code et le QR tout de suite visibles, le lien à partager, les amis à asseoir.
  Widget _blocInviter({StateSetter? setFeuille}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1F1626),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _or.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(trSi(_isFr, 'Inviter à la table', 'Invite to the table'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
          if (_connexionPerdue) BandeauConnexionPerdue(onReessayer: () => _sondage?.relancer()),
          if (_codeServeur != null) ...[
            const SizedBox(height: 10),
            Center(
              child: SelectableText(_codeServeur!,
                  style: const TextStyle(color: _or, fontSize: 30, fontWeight: FontWeight.bold, letterSpacing: 6)),
            ),
            Center(
              child: Text(trSi(_isFr, 'Le code, à dire à voix haute', 'The code, to say out loud'),
                  style: const TextStyle(color: Colors.white38, fontSize: 11)),
            ),
          ] else if (_ouvertureEnCours)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(trSi(_isFr, 'Ouverture de la table…', 'Opening the table…'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: StylizedChatmelierQr(
                sessionId: _tableSessionId,
                title: _cave
                    ? trSi(_isFr, 'CHOISIR ENSEMBLE · CHATMELIER', 'CHOOSE TOGETHER · CHATMELIER')
                    : trSi(_isFr, 'À TABLE AVEC CHATMELIER', 'AT THE TABLE WITH CHATMELIER'),
                icon: Icons.groups_rounded,
                customUrl: MenuTableSessionManager.buildQrUrl(sessionId: _tableSessionId, menu: widget.menu, code: _codeServeur),
                shareMessage: _messageDInvitation(),
                shareSubject: _codeServeur != null
                    ? (trSi(_isFr, 'Table Chatmelier — code {codeServeur}', 'Chatmelier table — code {codeServeur}', {'codeServeur': _codeServeur}))
                    : (trSi(_isFr, 'Table Chatmelier', 'Chatmelier table')),
                afficherLeCode: false,
                size: 200,
              ),
            ),
          ),
          _amisAAsseoir(apres: setFeuille == null ? null : () => setFeuille(() {})),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: _or),
              onPressed: _addGuestDialog,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
              label: Text(trSi(_isFr, 'Ajouter quelqu\'un à la main', 'Add someone by hand')),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _ouvrirInviter() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: const Color(0xFF140F1A),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setFeuille) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: _blocInviter(setFeuille: setFeuille),
            ),
          ),
        ),
      );

  void _definirBudget(double? nouveau) {
    if (_budgetMax == nouveau) return;
    setState(() => _budgetMax = nouveau);
    _calculateConsensus();
  }

  Widget _barreDeBudget() {
    if (_cave || widget.menu.sansPrix || _choix.isNotEmpty) return const SizedBox.shrink();
    final paliers = MenuTableMatcherEngine.paliersDeBudget(widget.menu.wines);
    if (paliers.isEmpty && _budgetMax == null) return const SizedBox.shrink();
    final options = <double>[
      ...paliers,
      if (_budgetMax != null && !paliers.contains(_budgetMax)) _budgetMax!,
    ]..sort();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChip(
              key: const ValueKey('budget-tous'),
              selected: _budgetMax == null,
              onSelected: (_) => _definirBudget(null),
              label: Text(
                trSi(_isFr, 'Tous les prix', 'All prices'),
                style: TextStyle(
                  fontSize: 12,
                  color: _budgetMax == null ? const Color(0xFF1A1020) : Colors.white70,
                  fontWeight: _budgetMax == null ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              selectedColor: _or,
              backgroundColor: const Color(0xFF1F1626),
              side: BorderSide(color: _budgetMax == null ? _or : Colors.white24),
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
            ),
            for (final p in options) ...[
              const SizedBox(width: 6),
              FilterChip(
                key: ValueKey('budget-${p.round()}'),
                selected: _budgetMax == p,
                onSelected: (_) => _definirBudget(_budgetMax == p ? null : p),
                label: Text(
                  _libelleBudget(p),
                  style: TextStyle(
                    fontSize: 12,
                    color: _budgetMax == p ? const Color(0xFF1A1020) : Colors.white70,
                    fontWeight: _budgetMax == p ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                selectedColor: _or,
                backgroundColor: const Color(0xFF1F1626),
                side: BorderSide(color: _budgetMax == p ? _or : Colors.white24),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Le choix de la table : une bouteille mise en avant, les autres repliées.
  Widget _leChoix() {
    final barreBudget = _barreDeBudget();
    if (_top3.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          barreBudget,
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  _budgetMax != null
                      ? trSi(
                          _isFr,
                          'Aucune bouteille sous {budget} sur cette carte.',
                          'No bottle under {budget} on this list.',
                          {'budget': _libelleBudget(_budgetMax!)},
                        )
                      : (_cave
                          ? trSi(_isFr, 'Aucun vin en stock dans cette cave.', 'No wine in stock in this cellar.')
                          : trSi(_isFr, 'Aucune correspondance trouvée sur cette carte.', 'No match found on this list.')),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54),
                ),
                if (_budgetMax != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton(
                    key: const ValueKey('retirer-limite-budget'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _or,
                      side: const BorderSide(color: _or),
                    ),
                    onPressed: () => _definirBudget(null),
                    child: Text(trSi(_isFr, 'Retirer la limite', 'Remove limit')),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }
    final heros = _top3.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        barreBudget,
        LeChoixDeLaTable(
          heros: _affiche(heros),
          isFr: _isFr,
          cave: _cave,
          budget: _budgetMax == null ? null : _libelleBudget(_budgetMax!),
          action: FilledButton(
            key: const ValueKey('prendre-le-choix'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B1E3F),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => _prendre(heros.menuWine),
            child: Text(_cave ? trSi(_isFr, 'On ouvre celle-ci', 'We\'ll open this one') : trSi(_isFr, 'On prend celle-ci', 'We\'ll take this one'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          autres: _top3.length > 1 || _paire != null ? _autresChoix() : null,
        ),
      ],
    );
  }

  ChoixAffiche _affiche(MenuTableMatchResult m) => ChoixAffiche.duMoteur(m, isFr: _isFr, nomDe: (id) {
        final g = _tableGuests.where((x) => x.id == id).firstOrNull;
        return g == null ? null : _nomAffiche(g);
      });

  Widget _boutonPrendre(VoidCallback onPressed, {bool lesDeux = false}) => OutlinedButton(
        style: OutlinedButton.styleFrom(foregroundColor: _or, side: const BorderSide(color: _or), visualDensity: VisualDensity.compact),
        onPressed: onPressed,
        child: Text(lesDeux
            ? (_cave ? trSi(_isFr, 'On ouvre les deux', 'We\'ll open both') : trSi(_isFr, 'On prend les deux', 'We\'ll take both'))
            : (_cave ? trSi(_isFr, 'On ouvre celle-ci', 'We\'ll open this one') : trSi(_isFr, 'On prend celle-ci', 'We\'ll take this one'))),
      );

  Widget _autresChoix() {
    final autres = _top3.skip(1).toList();
    return AutresChoixDeLaTable(
      n: autres.length + (_paire != null ? 1 : 0),
      isFr: _isFr,
      enfants: [
        for (final m in autres)
          CarteAutreChoix(
            choix: _affiche(m),
            isFr: _isFr,
            action: _boutonPrendre(() => _prendre(m.menuWine)),
          ),
        if (_paire != null)
          CarteDeuxBouteilles(
            paire: _paire!,
            isFr: _isFr,
            action: _boutonPrendre(() => _prendre(_paire!.premiere.menuWine, aussi: _paire!.seconde.menuWine), lesDeux: true),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: _or),
            onPressed: _ouvrirLeMatchmaker,
            icon: const Icon(Icons.how_to_vote_rounded, size: 18),
            label: Text(_avisHote.isEmpty
                ? trSi(_isFr, 'Pas d\'accord ? Donnez votre avis vin par vin', 'Disagree? Give your view wine by wine')
                : tr('Revoir mes {n} avis', 'Review my {n} views', {'n': _avisHote.length})),
          ),
        ),
      ],
    );
  }

  /// L'hôte prend une bouteille : elle part au serveur, et chaque écran passe au temps 4.
  void _prendre(MenuWine w, {MenuWine? aussi}) {
    setState(() => _choix
      ..clear()
      ..add(VinChoisi.depuisLaCarte(w))
      ..addAll([if (aussi != null) VinChoisi.depuisLaCarte(aussi)]));
    final code = _codeServeur;
    if (code != null) unawaited(ref.read(tableSessionServiceProvider).choisirVins(code, List.of(_choix)));
  }

  /// Le temps 4 : « Ce soir, on boit » et un gros bouton pour noter ; l'hôte seul peut changer d'avis.
  Widget _ceSoirOnBoit() => CeSoirOnBoit(
        vins: _choix,
        notes: {for (final e in _notesDuSoir.entries) e.key: e.value.note},
        isFr: _isFr,
        cave: _cave,
        deboucher: _cave,
        onNoter: _noter,
        onChangerDAvis: () {
          setState(_choix.clear);
          final code = _codeServeur;
          if (code != null) unawaited(ref.read(tableSessionServiceProvider).choisirVins(code, const []));
        },
      );

  /// Un seul bloc pour les convives : qui, ses goûts en mots, son plat.
  Widget _aTable() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hôte seul, la grande carte « Inviter » est juste au-dessus : pas de second bouton (03/12).
        EnTeteATable(n: _tableGuests.length, isFr: _isFr, onGouts: _voirLesGouts, onInviter: (_choix.isEmpty && _tableGuests.length < 2) ? null : _ouvrirInviter),
        const SizedBox(height: 6),
        for (final g in _tableGuests)
          LigneDeConvive(
            key: ValueKey('convive-${g.id}'),
            convive: g,
            nom: _nomAffiche(g),
            isFr: _isFr,
            moi: g.id == _idHote,
            halo: enHalo(g.name),
            nouveau: estNouveau(g.name),
            onTap: () => g.id == _idHote ? _mesGoutsEtMonPlat() : _menuDuConvive(g),
            geste: g.id == _idHote ? GesteDeLaLigne.modifier : GesteDeLaLigne.menu,
          ),
      ],
    );
  }

  /// Sa propre ligne : son plat, ou « je ne bois pas ce soir ». Ses goûts viennent de son palais.
  Future<void> _mesGoutsEtMonPlat() async {
    final moi = _tableGuests.where((g) => g.id == _idHote).firstOrNull;
    if (moi == null) return;
    final fr = _isFr;
    final choix = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1A1020),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(trSi(fr, 'Mes goûts et mon plat', 'My tastes and my dish'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(trSi(fr, 'Vos goûts viennent de votre palais ; le plat pèse sur le choix.', 'Your tastes come from your palate; the dish weighs on the choice.'),
                    style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ),
              for (final c in FoodPairingEngine.categories)
                ListTile(
                  title: Text(FoodPairingEngine.libelle(c, isFr: fr), style: const TextStyle(color: Colors.white)),
                  trailing: moi.plat == c ? const Icon(Icons.check_rounded, color: _or) : null,
                  onTap: () => Navigator.pop(ctx, c),
                ),
              ListTile(
                title: Text(trSi(fr, 'Rien de particulier', 'Nothing in particular'), style: const TextStyle(color: Colors.white70)),
                trailing: moi.plat == null ? const Icon(Icons.check_rounded, color: _or) : null,
                onTap: () => Navigator.pop(ctx, ''),
              ),
              const Divider(color: Colors.white12),
              ListTile(
                leading: const Icon(Icons.no_drinks_rounded, color: Colors.white70),
                title: Text(trSi(fr, 'Je ne bois pas ce soir', 'I\'m not drinking tonight'), style: const TextStyle(color: Colors.white)),
                trailing: moi.neBoitPas ? const Icon(Icons.check_rounded, color: _or) : null,
                onTap: () => Navigator.pop(ctx, '__ne_boit_pas'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choix == null || !mounted) return;
    final nouveau = choix == '__ne_boit_pas'
        ? moi.copie(neBoitPas: !moi.neBoitPas)
        : choix.isEmpty
            ? moi.copie(sansPlat: true)
            : moi.copie(plat: choix);
    setState(() {
      final i = _tableGuests.indexWhere((x) => x.id == moi.id);
      if (i >= 0) _tableGuests[i] = nouveau;
    });
    _calculateConsensus();
    await _envoyerLaPlaceDeLHote(nouveau);
  }

  /// L'hôte, sur un autre convive : ce qu'il mange (s'il est assis ici), ou le retirer.
  Future<void> _menuDuConvive(GuestProfile g) async {
    final fr = _isFr;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1A1020),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(_nomAffiche(g), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            if (_platModifiable(g))
              ListTile(
                leading: const Icon(Icons.restaurant_rounded, color: Colors.white70),
                title: Text(trSi(fr, 'Ce qu\'il mange', 'What they\'re eating'), style: const TextStyle(color: Colors.white)),
                onTap: () => Navigator.pop(ctx, 'plat'),
              ),
            if (_tableGuests.length > 1)
              ListTile(
                leading: const Icon(Icons.person_remove_rounded, color: Color(0xFFE57373)),
                title: Text(trSi(fr, 'Retirer de la table', 'Remove from the table'), style: const TextStyle(color: Color(0xFFE57373))),
                onTap: () => Navigator.pop(ctx, 'retirer'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'plat') await _choisirLePlat(g);
    if (action == 'retirer') _retirer(g);
  }

  void _retirer(GuestProfile g) {
    _ecartes.add(g.name.trim().toLowerCase());
    setState(() => _tableGuests.remove(g));
    _calculateConsensus();
    // Sa place part aussi de la table du serveur, pour tous les téléphones.
    final code = _codeServeur;
    if (code != null && g.id != _idHote) {
      unawaited(ref.read(tableSessionServiceProvider).retirerConvive(code, g.name));
    }
  }

  void _voirLesGouts() {
    final premier = _top3.isEmpty ? null : _top3.first.menuWine;
    GoutsDeLaTable.show(
      context,
      convives: List.of(_tableGuests),
      idLecteur: _idHote,
      nomAffiche: _nomAffiche,
      blancsParDefaut: premier != null && (premier.isWhite || premier.isSparkling),
    );
  }

  String _messageDInvitation() {
    final lien = MenuTableSessionManager.buildQrUrl(sessionId: _tableSessionId, menu: widget.menu, code: _codeServeur);
    final appel = _cave
        ? trSi(_isFr, 'Viens choisir avec nous la bouteille de ce soir dans ma cave, sur Chatmelier ! ',
            'Come and choose tonight\'s bottle from my cellar with us, on Chatmelier! ')
        : trSi(_isFr, 'Rejoins notre table sur Chatmelier pour choisir le vin ensemble ! ', 'Join our table on Chatmelier to choose the wine together! ');
    if (_codeServeur == null) return '$appel$lien';
    return trSi(_isFr, '{appel}Code : {codeServeur} — ou clique ici : {lien}', '{appel}Code: {codeServeur} — or tap here: {lien}', {'appel': appel, 'codeServeur': _codeServeur, 'lien': lien});
  }
}
