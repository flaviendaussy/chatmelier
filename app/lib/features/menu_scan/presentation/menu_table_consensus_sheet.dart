import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../friends/data/friends_repository.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../domain/menu_wine.dart';
import '../domain/menu_table_matcher_engine.dart';
import '../domain/food_pairing_engine.dart';
import '../../blind_battle/presentation/widgets/stylized_chatmelier_qr.dart';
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
import '../domain/fin_de_soiree.dart';
import 'note_d_un_geste_sheet.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';

class MenuTableConsensusSheet extends ConsumerStatefulWidget {
  final ScannedMenu menu;

  /// Ouvre d'emblée le choix en glissant (oui, non, peut-être), la table derrière.
  final bool enGlissant;

  const MenuTableConsensusSheet({super.key, required this.menu, this.enGlissant = false});

  static Future<void> show(BuildContext context, {required ScannedMenu menu, bool enGlissant = false}) {
    // Trace d'usage : la console d'administration compte ce qui ne laisse rien en base.
    AppLogger.info('USAGE', menu.cave ? 'choisir_ensemble_cave' : 'consensus_de_table');
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => MenuTableConsensusSheet(menu: menu, enGlissant: enGlissant),
    );
  }

  @override
  ConsumerState<MenuTableConsensusSheet> createState() => _MenuTableConsensusSheetState();
}

class _MenuTableConsensusSheetState extends ConsumerState<MenuTableConsensusSheet> {
  final List<GuestProfile> _tableGuests = [];

  /// Les convives que l'hôte a retirés de la table (prénoms en minuscules) : le sondage ne
  /// les rassoit pas toutes les six secondes.
  final Set<String> _ecartes = {};
  List<MenuTableMatchResult> _top3 = [];

  /// Deux bouteilles, quand une seule laisse trop de convives de côté (E4).
  PaireDeBouteilles? _paire;

  /// Ce que la table a commandé (E2), et les notes données ce soir sur ce téléphone.
  final List<VinChoisi> _choix = [];
  final Map<String, double> _notesDuSoir = {};

  /// Le dernier résultat publié pour la page invité (F1) : on ne republie que s'il change.
  String? _dernierResultatPublie;
  bool _showQrCode = false;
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

  @override
  void initState() {
    super.initState();
    _tableSessionId = 'TABLE-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';
    MenuTableSessionManager.registerSession(_tableSessionId, widget.menu);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _initHostAndDemo();
      if (widget.enGlissant && mounted) await _ouvrirLeMatchmaker();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _ouvrirLaTable());
  }

  @override
  void dispose() {
    _sondage?.arreter();
    super.dispose();
  }

  /// Ouvre la table côté serveur, et se met à écouter qui arrive.
  Future<void> _ouvrirLaTable() async {
    try {
      final t = await ref.read(tableSessionServiceProvider).ouvrir(
            restaurantName: widget.menu.restaurantName,
            menu: widget.menu,
          );
      if (!mounted) return;
      setState(() {
        _codeServeur = t.code;
        _ouvertureEnCours = false;
      });
      unawaited(_inscrireLHote(t.code));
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
      )..demarrer(immediat: false);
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
      candidats: TableMatchmaker.candidats(widget.menu.wines, _tableGuests),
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
  Future<void> _inscrireLHote(String code) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    try {
      final profiles = await conteneur.read(tasteProfilesListProvider.future);
      final primary = profiles.firstWhere((p) => p.isPrimary, orElse: () => profiles.first);
      final userId = conteneur.read(currentUserProvider)?.id;
      final compte = userId == null ? null : await conteneur.read(authRepositoryProvider).getProfile(userId);
      final prenom = (compte?.displayName.trim().isNotEmpty ?? false) ? compte!.displayName.trim() : primary.name;
      // Sa place à l'écran si elle existe déjà : un plat ou des avis donnés avant que la
      // table ne soit ouverte partent avec lui.
      final local = _tableGuests.where((g) => g.id == _idHote).firstOrNull;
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
    if (!mounted || distants.isEmpty) return true;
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
        }
      }
    });
    _calculateConsensus();
    return true;
  }

  Future<void> _initHostAndDemo() async {
    try {
      final profiles = await ref.read(tasteProfilesListProvider.future);
      final primary = profiles.firstWhere((p) => p.isPrimary, orElse: () => profiles.first);
      if (mounted) {
        final host = GuestProfile.fromTasteProfile(primary);
        _idHote = host.id;
        setState(() {
          if (!_tableGuests.any((g) => g.id == host.id)) {
            _tableGuests.add(host);
          }
        });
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
    if (_tableGuests.isEmpty || widget.menu.wines.isEmpty) {
      setState(() {
        _top3 = [];
        _paire = null;
      });
      return;
    }

    final fr = Localizations.localeOf(context).languageCode == 'fr';
    final top3 = MenuTableMatcherEngine.rankTop3WinesForTable(
      menuWines: widget.menu.wines,
      guests: _tableGuests,
      isFr: fr,
      idLecteur: _idHote,
    );
    final paire = MenuTableMatcherEngine.meilleurePaire(
      MenuTableMatcherEngine.classerLaCarte(menuWines: widget.menu.wines, guests: _tableGuests, isFr: fr),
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
    if (code == null || _tableGuests.isEmpty) return;
    final convives = [
      for (final g in _tableGuests)
        g.id == _idHote && _nomHoteInscrit != null ? g.copie(name: _nomHoteInscrit) : g,
    ];
    final podium = MenuTableMatcherEngine.rankTop3WinesForTable(
      menuWines: widget.menu.wines,
      guests: convives,
      isFr: fr,
    );
    if (podium.isEmpty) return;
    final paire = _paire;
    // Les convives lisent la page dans leur langue, pas forcément celle de l'hôte : les
    // raisons sont rédigées dans chaque langue de l'app.
    final raisonsTraduites = <String, Map<String, String>>{};
    final phrasesDeLaPaire = <String, String>{};
    for (final langue in Langue.supportees) {
      dansLaLangue(langue, () {
        final enFrancais = langue == 'fr';
        for (final r in MenuTableMatcherEngine.rankTop3WinesForTable(
          menuWines: widget.menu.wines,
          guests: convives,
          isFr: enFrancais,
        )) {
          (raisonsTraduites[r.menuWine.cacheKey] ??= {})[langue] = r.consensusRationale;
        }
        if (paire != null) phrasesDeLaPaire[langue] = RedactionDesRaisons.phraseDeLaPaire(paire, isFr: enFrancais);
      });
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
    );
    final empreinte = jsonEncode(resultat);
    if (empreinte == _dernierResultatPublie) return;
    _dernierResultatPublie = empreinte;
    unawaited(ref.read(tableSessionServiceProvider).publierResultat(code, resultat));
  }

  bool _estChoisi(MenuWine w) => _choix.any((c) => c.cle == w.cacheKey);

  /// « Nous prenons celle-ci » (V2.3 · E2) : trois bouteilles au plus. Le choix part au
  /// serveur, où chaque convive le verra pour le noter d'un geste.
  void _basculerLeChoix(MenuWine w) {
    setState(() {
      if (_estChoisi(w)) {
        _choix.removeWhere((c) => c.cle == w.cacheKey);
      } else if (_choix.length < 3) {
        _choix.add(VinChoisi.depuisLaCarte(w));
      }
    });
    final code = _codeServeur;
    if (code != null) unawaited(ref.read(tableSessionServiceProvider).choisirVins(code, List.of(_choix)));
  }

  Future<void> _noter(VinChoisi vin) async {
    if (_cave) return _deboucher(vin);
    final note = await NoteDUnGesteSheet.show(
      context,
      vin: vin,
      restaurant: widget.menu.restaurantName,
      convives: [for (final g in _tableGuests) if (g.id != _idHote) g.name],
    );
    if (note != null && mounted) setState(() => _notesDuSoir[vin.cle] = note);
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
  Widget _amisAAsseoir() {
    final amis = ref.watch(friendsListProvider).valueOrNull ?? const [];
    final libres = [
      for (final f in amis)
        if (!_tableGuests.any((g) => g.id == 'guest_ami_${f.friendUserId}' ||
            g.name.trim().toLowerCase() == f.displayName.trim().toLowerCase()))
          f,
    ];
    if (libres.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in libres)
            ActionChip(
              backgroundColor: Colors.white.withValues(alpha: 0.05),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
              avatar: const Icon(Icons.add, size: 14, color: Color(0xFFD4AF37)),
              label: Text(f.displayName, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              onPressed: () => _asseoir(GuestProfile.fromTasteProfile(f.tasteProfile, nom: f.displayName)
                  .copie(id: 'guest_ami_${f.friendUserId}')),
            ),
        ],
      ),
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
  Widget build(BuildContext context) {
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
                        _cave
                            ? trSi(_isFr, 'Choisir ensemble dans la cave', 'Choose together from the cellar')
                            : trSi(_isFr, 'Consensus de Table Multi-Palais', 'Multi-Palate Table Consensus'),
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        vinsPourConvives(widget.menu.wines.length, _tableGuests.length, _isFr),
                        style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white60),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white10, height: 1),

          // Liste déroulante
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Bouton / Carte QR Code pour les amis à table
                _buildQrInviteBanner(),
                const SizedBox(height: 18),

                // Convives à table
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      trSi(_isFr, 'Convives autour de la table :', 'Around the table:'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFD4AF37),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                      label: Text(trSi(_isFr, 'Ajouter', 'Add'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      onPressed: _addGuestDialog,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _tableGuests.map((g) {
                    final plat = g.plat;
                    return InputChip(
                      onPressed: _platModifiable(g) ? () => _choisirLePlat(g) : null,
                      backgroundColor: const Color(0xFF22162A),
                      side: const BorderSide(color: Color(0xFFD4AF37), width: 0.8),
                      avatar: CircleAvatar(
                        backgroundColor: const Color(0xFF8B1E3F),
                        child: Text(
                          g.name.isNotEmpty ? g.name[0].toUpperCase() : '?',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      label: Text(
                        '${_nomAffiche(g)} (${GuestProfile.archetypeAffiche(g.archetype, _isFr)})'
                        '${plat != null ? ' · ${FoodPairingEngine.emoji(plat)}' : ''}',
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                      onDeleted: _tableGuests.length > 1
                          ? () {
                              _ecartes.add(g.name.trim().toLowerCase());
                              setState(() => _tableGuests.remove(g));
                              _calculateConsensus();
                              // Sa place part aussi de la table du serveur, pour tous les téléphones.
                              final code = _codeServeur;
                              if (code != null && g.id != _idHote) {
                                unawaited(ref.read(tableSessionServiceProvider).retirerConvive(code, g.name));
                              }
                            }
                          : null,
                      deleteIconColor: Colors.white38,
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
                Text(
                  trSi(_isFr, 'Touchez votre nom pour dire ce que vous mangez : le plat pèse sur le choix.',
                      'Tap your name to say what you\'re eating: the dish weighs on the choice.'),
                  style: const TextStyle(color: Colors.white54, fontSize: 11, height: 1.3),
                ),
                _amisAAsseoir(),
                if (PalaisDevine.legende(_tableGuests, fr: _isFr, idLecteur: _idHote, nom: _nomAffiche) case final legende?) ...[
                  const SizedBox(height: 8),
                  Text(legende, style: const TextStyle(color: Colors.white54, fontSize: 11, fontStyle: FontStyle.italic, height: 1.3)),
                ],
                const SizedBox(height: 24),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD4AF37).withValues(alpha: 0.18),
                      foregroundColor: const Color(0xFFD4AF37),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _ouvrirLeMatchmaker,
                    icon: const Icon(Icons.how_to_vote_rounded),
                    label: Text(_avisHote.isEmpty
                        ? tr('Le matchmaker de la table', 'The table matchmaker')
                        : tr('Revoir mes {n} avis', 'Review my {n} views', {'n': _avisHote.length})),
                  ),
                ),
                const SizedBox(height: 16),

                // Les plus ADAPTÉES, pas les meilleures : le premier de la carte peut
                // déplaire à toute la table (retour du 29/09).
                if (_choix.isNotEmpty)
                  CarteDuChoixDeLaTable(
                    choix: _choix,
                    notes: _notesDuSoir,
                    onNoter: _noter,
                    // Dans sa cave, l'hôte ouvre la bouteille : elle sort du stock.
                    libelleDeLAction: _cave ? trSi(_isFr, 'Déboucher et noter', 'Open and rate') : null,
                  ),
                TitreDuClassement(isFr: Localizations.localeOf(context).languageCode == 'fr', cave: _cave),
                const SizedBox(height: 12),

                if (_top3.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _cave
                            ? trSi(_isFr, 'Aucun vin en stock dans cette cave.', 'No wine in stock in this cellar.')
                            : trSi(_isFr, 'Aucune correspondance trouvée sur cette carte.', 'No match found on this list.'),
                        style: const TextStyle(color: Colors.white54),
                      ),
                    ),
                  )
                else
                  ..._top3.asMap().entries.map((entry) {
                    final rank = entry.key + 1;
                    final match = entry.value;
                    return _buildTopMatchCard(rank, match);
                  }),
                if (_paire != null) CarteDeuxBouteilles(paire: _paire!, isFr: _isFr),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQrInviteBanner() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1F1626),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.qr_code_rounded, color: Color(0xFFD4AF37), size: 28),
            title: Text(
              trSi(_isFr, 'Inviter la table', 'Invite the table'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
            ),
            subtitle: Text(
              _ouvertureEnCours
                  ? (trSi(_isFr, 'Ouverture de la table…', 'Opening the table…'))
                  : (_codeServeur != null
                      ? (trSi(_isFr, 'Code {codeServeur} — ou faites scanner le QR', 'Code {codeServeur} — or let them scan the QR', {'codeServeur': _codeServeur}))
                      : (trSi(_isFr, 'Hors ligne : ajoutez vos convives à la main ci-dessus', 'Offline: add your guests by hand above'))),
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
            trailing: IconButton(
              icon: Icon(_showQrCode ? Icons.expand_less : Icons.expand_more, color: const Color(0xFFD4AF37)),
              onPressed: () => setState(() => _showQrCode = !_showQrCode),
            ),
          ),
          if (_showQrCode) ...[
            const Divider(color: Colors.white12, height: 1),
            // Le code d'abord, le QR ensuite. Une photo échoue pour mille raisons — écran
            // rayé, lumière basse, téléphone sans appareil photo ; six caractères dits à
            // voix haute, non.
            if (_codeServeur != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  children: [
                    if (_connexionPerdue) BandeauConnexionPerdue(onReessayer: () => _sondage?.relancer()),
                    Text(trSi(_isFr, 'CODE DE LA TABLE', 'TABLE CODE'),
                        style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 10,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    SelectableText(
                      _codeServeur!,
                      style: const TextStyle(
                        color: Color(0xFFD4AF37),
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      trSi(_isFr, 'À saisir dans Chatmelier, onglet « Ce soir »', 'Enter it in Chatmelier, Tonight tab'),
                      style: const TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              child: StylizedChatmelierQr(
                sessionId: _tableSessionId,
                title: _cave
                    ? trSi(_isFr, 'CHOISIR ENSEMBLE · CHATMELIER', 'CHOOSE TOGETHER · CHATMELIER')
                    : trSi(_isFr, 'CONSENSUS DE TABLE CHATMELIER', 'CHATMELIER TABLE CONSENSUS'),
                icon: Icons.groups_rounded,
                customUrl: MenuTableSessionManager.buildQrUrl(
                  sessionId: _tableSessionId,
                  menu: widget.menu,
                  code: _codeServeur,
                ),
                shareMessage: _messageDInvitation(),
                shareSubject: _codeServeur != null
                    ? (trSi(_isFr, 'Table Chatmelier — code {codeServeur}', 'Chatmelier table — code {codeServeur}', {'codeServeur': _codeServeur}))
                    : (trSi(_isFr, 'Table Chatmelier', 'Chatmelier table')),
                // Le code serveur est déjà affiché en grand au-dessus ; l'identifiant local
                // de la table ne sert à personne.
                afficherLeCode: false,
                size: 260,
              ),
            ),
          ],
        ],
      ),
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

  Widget _buildTopMatchCard(int rank, MenuTableMatchResult match) {
    final wine = match.menuWine;
    final trophy = rank == 1 ? '🥇' : (rank == 2 ? '🥈' : '🥉');
    final rankColor = rank == 1
        ? const Color(0xFFD4AF37)
        : (rank == 2 ? const Color(0xFFC0C0C0) : const Color(0xFFCD7F32));

    final priceStr = wine.bottlePrice != null ? wine.formaterPrix(wine.bottlePrice!) : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF26172D),
            rankColor.withValues(alpha: 0.08),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: rankColor.withValues(alpha: 0.6), width: rank == 1 ? 1.8 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trophy, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      wine.name,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${wine.appellation ?? wine.region ?? ''} • ${wine.vintage ?? 'NV'}',
                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: rankColor.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: rankColor),
                    ),
                    child: Text(
                      '${PalaisDevine.prefixe(_tableGuests)}${match.harmonyScore.toStringAsFixed(0)}% ${trSi(_isFr, 'accord', 'match')}',
                      style: TextStyle(color: rankColor, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  if (priceStr.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      priceStr,
                      style: const TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(color: Colors.white10),
          const SizedBox(height: 8),

          // Rationale sommelier
          Text(
            match.consensusRationale,
            style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3),
          ),
          const SizedBox(height: 12),

          // Scores individuels des convives
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: match.guestScores.entries.map((e) {
              final guest = _tableGuests.firstWhere((g) => g.id == e.key, orElse: () => _tableGuests.first);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1422),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_nomAffiche(guest), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    const SizedBox(width: 4),
                    Text(
                      PalaisDevine.pourcentage(guest, e.value),
                      style: TextStyle(
                        // Deviné : une estimation, sans le vert ni le rouge d'une certitude (K5).
                        color: guest.palaisDevine
                            ? Colors.white60
                            : (e.value >= 80 ? Colors.greenAccent : (e.value >= 60 ? Colors.orangeAccent : Colors.redAccent)),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),

          if (match.aversionAlerts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      match.aversionAlerts.first,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // La boucle de la soirée (E2) : ce que la table commande.
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: _estChoisi(match.menuWine)
                ? TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFFD4AF37)),
                    onPressed: () => _basculerLeChoix(match.menuWine),
                    icon: const Icon(Icons.check_circle, size: 18),
                    label: Text(trSi(_isFr, 'Choisie ce soir · annuler', 'Chosen tonight · undo')),
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFD4AF37),
                      side: const BorderSide(color: Color(0xFFD4AF37)),
                    ),
                    onPressed: _choix.length >= 3 ? null : () => _basculerLeChoix(match.menuWine),
                    icon: const Icon(Icons.local_bar_outlined, size: 18),
                    label: Text(_cave
                        ? trSi(_isFr, 'On ouvre celle-ci', 'We\'ll open this one')
                        : trSi(_isFr, 'Nous prenons celle-ci', 'We\'re having this one')),
                  ),
          ),
        ],
      ),
    );
  }
}
