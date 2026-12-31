import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/chatmelier_waiting_stage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../shared/services/croissance.dart';
import '../../../shared/widgets/bandeau_connexion_perdue.dart';
import '../../../shared/services/sondage_espace.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../data/table_session_service.dart';
import '../../auth/data/taste_profile_service.dart';
import '../data/accords_de_la_carte.dart';
import '../../auth/domain/palais.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/presentation/widgets/courbes_de_gout.dart';
import 'palais_express.dart';
import 'table_matchmaker_sheet.dart';
import '../domain/table_matchmaker.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../domain/menu_wine.dart';
import '../domain/food_pairing_engine.dart';
import '../../rayon_scan/domain/moteur_accords_plats.dart';
import '../domain/menu_table_matcher_engine.dart';
import '../domain/menu_flight_engine.dart';
import '../data/menu_table_session_manager.dart';
import 'titre_du_classement.dart';
import '../../auth/domain/evening_summary.dart';
import '../../auth/presentation/keep_evening_sheet.dart';
import '../../../shared/utils/langue.dart';
import 'carte_deux_bouteilles.dart';
import '../domain/fin_de_soiree.dart';
import 'note_d_un_geste_sheet.dart';
import '../../../shared/services/liens_des_stores.dart';
import '../../../shared/widgets/stylized_chatmelier_qr.dart';
import 'en_direct.dart';
import 'gouts_de_la_table.dart';
import 'comptoir_screen.dart';
import 'table_en_quatre_temps.dart';
import 'fond_de_table.dart';

class MenuTableConsensusGuestScreen extends ConsumerStatefulWidget {
  final String? initialSessionId;
  final String? initialData;

  /// Code de la table côté serveur (six caractères), porté par le QR (`?table=`) ou saisi
  /// à la main.
  /// Avec lui, l'invité rejoint vraiment la table — l'hôte le voit arriver — et voit les
  /// autres convives. Sans lui (ancien QR, pas de réseau), la table reste locale.
  final String? codeTable;

  /// Vrai quand l'invité a déjà rejoint par la feuille « Rejoindre une table » : son nom
  /// et son profil sont déjà enregistrés, il n'a pas à se présenter une seconde fois.
  final bool dejaAssis;

  /// Le prénom sous lequel il s'est assis par la feuille, pour le reconnaître à table.
  final String? nomAssis;

  /// La carte déjà reçue du serveur, quand on est arrivé par un code plutôt que par un QR.
  ///
  /// Elle est complète : le plafond de seize vins ne valait que pour ce qui devait tenir
  /// dans une URL. Une table côté serveur n'a pas cette contrainte.
  final ScannedMenu? prechargedMenu;

  const MenuTableConsensusGuestScreen({
    super.key,
    this.initialSessionId,
    this.initialData,
    this.prechargedMenu,
    this.codeTable,
    this.dejaAssis = false,
    this.nomAssis,
  });

  @override
  ConsumerState<MenuTableConsensusGuestScreen> createState() => _MenuTableConsensusGuestScreenState();
}

class _MenuTableConsensusGuestScreenState extends ConsumerState<MenuTableConsensusGuestScreen> with ArriveesALaTable {
  late final TextEditingController _nameCtrl;
  // L'arrivée : « Vous avez un compte ? » (null tant qu'on n'a pas répondu).
  bool? _aUnCompte;

  /// Connecté avec un vrai compte : on le sait, on ne le demande pas (Caro, 24/10 : « on me demande
  /// si j'ai un compte »).
  bool _connecte = false;

  /// Assis avec le palais de son compte : il n'y a plus rien à décrire, la zone des goûts s'efface
  /// (Caro, 24/10 : « cette zone doit disparaître »). [_autresGouts] la rouvre à la demande.
  bool _avecMonPalais = false;
  bool _autresGouts = false;
  bool _chargementDuPalais = false;
  TasteProfile? _palaisDuCompte;
  PalaisSaisi? _monPalais;
  bool _sansPreferences = false;

  /// « Je ne bois pas ce soir » (E3).
  bool _neBoitPas = false;

  /// Ce qu'il mange ce soir (R4), au plus proche : son plat pèse sur son vote.
  String? _plat;

  /// Ses avis au matchmaker de table (clé du vin → avis).
  Map<String, AvisDeTable> _mesAvis = {};
  ScannedMenu? _menu;
  final List<GuestProfile> _guests = [];
  List<MenuTableMatchResult> _top3 = [];

  /// Deux bouteilles, quand une seule laisse trop de convives de côté (E4).
  PaireDeBouteilles? _paire;

  /// Ce que la table a commandé, indiqué par l'hôte (E2), et les notes données ce soir sur
  /// ce téléphone.
  List<VinChoisi> _choixDeLaTable = const [];
  final Map<String, NoteDonnee> _notesDuSoir = {};

  /// Le résultat que l'hôte a calculé et publié : l'invité affiche ce chiffre-là, le même pour toute la
  /// table (maquette du 02/12). Tant qu'il n'est pas là, le calcul local prend le relais.
  Map<String, dynamic>? _resultatPublie;

  /// Quand cet invité a changé sa place (goûts, plat, avis) : un résultat publié avant ne le compte pas
  /// encore, l'écran calcule lui-même jusqu'à la publication suivante de l'hôte (03/12).
  ///
  /// Comparé à l'horloge du SERVEUR (03/12) : la publication vue au moment du changement. L'heure du
  /// téléphone, en avance ou en retard, figeait l'écran ou le faisait recompter trop tôt.
  bool _modifieLocalement = false;
  DateTime? _publieAvantModif;

  /// La dernière publication de l'hôte lue au serveur.
  DateTime? _dernierPublieLe;

  /// La feuille « Mes goûts et mon plat », quand elle est ouverte : elle se redessine avec l'écran.
  StateSetter? _majFeuille;
  BuildContext? _contexteFeuille;

  /// Sa place d'avant « Je ne bois pas ce soir », pour revenir au vin sans tout redécrire.
  GuestProfile? _avantDeNePasBoire;
  bool _hasJoined = false;

  // Tab 1: Carte des Vins
  final TextEditingController _wineSearchCtrl = TextEditingController();
  String _wineSearchQuery = '';
  String _wineColorFilter = 'all';
  bool _filterGemsOnly = false;

  // Tab 2: Flights
  FlightFormat _selectedFlightFormat = FlightFormat.threeGlasses;
  FlightWineColor _selectedFlightColor = FlightWineColor.mix;

  // Tab 3: Accords Mets
  final TextEditingController _dishSearchCtrl = TextEditingController();
  String _selectedDishCategory = 'viande';

  /// Code serveur de la table, s'il est connu (paramètre, ou `?table=` de l'URL).
  String? _code;
  SondageEspace? _sondage;
  bool _connexionPerdue = false;

  /// Le prénom sous lequel cet invité a rejoint la table côté serveur.
  String? _monNomAssis;

  /// Arrivé par un QR qui ne porte que le code : la carte se lit sur le serveur.
  bool _carteEnChargement = false;

  @override
  void initState() {
    super.initState();
    unawaited(MoteurAccordsPlats.charger());
    // Une case vide plutôt qu'« Invité » à effacer d'abord (17/10) ; laissée vide, la place
    // s'appelle « Convive ».
    _nameCtrl = TextEditingController();
    // Ouvert dans l'app par le lien d'une table (#25), avec un compte : le nom qu'on a déjà
    // donné à Chatmelier.
    try {
      final compte = ref.read(currentUserProvider);
      _connecte = compte != null && !compte.isAnonymous;
      final nomDuCompte = (compte == null || compte.isAnonymous)
          ? null
          : (compte.userMetadata?['display_name'] as String?)?.trim();
      if (!UserProfile.estUnNomParDefaut(nomDuCompte)) _nameCtrl.text = nomDuCompte!;
    } catch (_) {
      // Sans session lisible (page web, essais) : la case reste vide.
    }
    _loadMenu();
    if (widget.dejaAssis) {
      _hasJoined = true;
      _avecMonPalais = _connecte;
    } else if (_connecte) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_utiliserMonCompte());
      });
    }
    if (widget.nomAssis != null && widget.nomAssis!.trim().isNotEmpty) {
      _monNomAssis = widget.nomAssis!.trim();
      _nameCtrl.text = _monNomAssis!;
    }
    if (_code != null) {
      // Même cadence que l'hôte : six secondes suffisent à ce qu'une arrivée paraisse
      // immédiate, sans ouvrir la lecture des tables à tous.
      _sondage = SondageEspace(
        etiquette: 'Convives de la table $_code (invité)',
        tache: _rafraichirConvives,
        surAlerte: (alerte) {
          if (mounted) setState(() => _connexionPerdue = alerte);
        },
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => _sondage?.demarrer());
    }
  }

  /// Langue des raisons du consensus. Lue dans `didChangeDependencies` : `initState` ne
  /// peut pas consulter `Localizations`.
  bool _isFr = true;

  /// La table choisit dans la cave de l'hôte (28/10) : pas de prix ni de parcours de
  /// dégustation, et ce qui se lit « carte » se lit « cave ».
  bool get _cave => _menu?.cave == true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    if (isFr != _isFr) {
      _isFr = isFr;
      _recalculateConsensus();
    }
  }

  @override
  void dispose() {
    _sondage?.arreter();
    _nameCtrl.dispose();
    _wineSearchCtrl.dispose();
    _dishSearchCtrl.dispose();
    super.dispose();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    final maj = _majFeuille;
    if (maj != null && (_contexteFeuille?.mounted ?? false)) maj(() {});
  }

  void _loadMenu() {
    String? sessionId = widget.initialSessionId;
    String? rawData = widget.initialData;
    String? code = widget.codeTable;

    if (kIsWeb) {
      final baseUri = Uri.base;
      sessionId ??= baseUri.queryParameters['session'] ?? baseUri.queryParameters['s'];
      rawData ??= baseUri.queryParameters['data'] ?? baseUri.queryParameters['d'];
      code ??= baseUri.queryParameters['table'];

      if ((sessionId == null || rawData == null || code == null) && baseUri.hasFragment) {
        try {
          final frag = baseUri.fragment.startsWith('/') ? baseUri.fragment : '/${baseUri.fragment}';
          final fragUri = Uri.parse(frag);
          sessionId ??= fragUri.queryParameters['session'] ?? fragUri.queryParameters['s'];
          rawData ??= fragUri.queryParameters['data'] ?? fragUri.queryParameters['d'];
          code ??= fragUri.queryParameters['table'];
        } catch (_) {}
      }
    }
    _code = (code != null && code.trim().isNotEmpty) ? code.trim().toUpperCase() : null;

    // La carte reçue du serveur prime sur tout : elle est complète et à jour.
    ScannedMenu? resolved = widget.prechargedMenu;
    if (resolved == null && sessionId != null && sessionId.isNotEmpty) {
      resolved = MenuTableSessionManager.getSession(sessionId);
    }
    if (resolved == null && rawData != null && rawData.isNotEmpty) {
      resolved = MenuTableSessionManager.decodeMenuPayload(rawData);
    }

    // PAS DE MENU DE SECOURS.
    //
    // Il y avait ici trois vins inventés — un Chablis, un Graves, un Côtes du Rhône —
    // affichés sous le titre « Menu du Restaurant ». Quand le décodage échouait (ce qui
    // était le cas sur TOUS les navigateurs, `gzip` de dart:io n'existant pas sous
    // dart2js), l'invité voyait donc une carte imaginaire présentée comme celle de
    // l'établissement où il dînait, et pouvait voter pour un vin que le restaurant ne
    // sert pas. « Éviter l'écran blanc » ne justifie pas de mentir sur ce qu'on montre.
    //
    // Un menu nul déclenche l'écran d'erreur, qui dit ce qui s'est passé et propose de
    // rescanner.
    _menu = resolved;

    // Le QR ne porte plus que le code de la table (la carte entière n'y tenait pas) :
    // la carte se lit sur le serveur. Si la lecture échoue, l'invité rejoint d'abord, et
    // la carte arrive avec sa place à table.
    if (_menu == null && _code != null) {
      _carteEnChargement = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _chargerLaCarte());
    }

    // Sans code serveur (ancien QR), la table reste locale : on garde un hôte générique
    // pour que le consensus ait un point de départ. Avec un code, les vrais convives —
    // l'hôte compris, avec son palais — arrivent du serveur au premier sondage.
    if (_code == null) {
      _guests.add(const GuestProfile(
        id: 'host_table',
        name: 'Hôte de la table',
        favoriteTypes: ['Rouge', 'Blanc'],
        archetype: 'Curieux & Éclectique',
      ));
    }

    _recalculateConsensus();
  }

  Future<void> _chargerLaCarte() async {
    final code = _code;
    if (code == null) return;
    final carte = await ref.read(tableSessionServiceProvider).lireCarte(code);
    if (!mounted) return;
    setState(() {
      _carteEnChargement = false;
      if (carte != null && _menu == null) _menu = carte;
    });
    _recalculateConsensus();
  }

  void _recalculateConsensus() {
    if (_menu == null || _menu!.wines.isEmpty || _guests.isEmpty) {
      setState(() {
        _top3 = [];
        _paire = null;
      });
      return;
    }

    final top3 = MenuTableMatcherEngine.rankTop3WinesForTable(
      menuWines: _menu!.wines,
      guests: _guests,
      isFr: _isFr,
      idLecteur: _idDuLecteur,
    );
    final paire = MenuTableMatcherEngine.meilleurePaire(
      MenuTableMatcherEngine.classerLaCarte(menuWines: _menu!.wines, guests: _guests, isFr: _isFr),
    );

    setState(() {
      _top3 = top3;
      _paire = paire;
    });
  }

  /// Qui lit cet écran, parmi les convives : notre entrée locale, ou celle que le serveur
  /// a enregistrée sous notre prénom. Avant qu'on s'asseye, aucun convive n'est nous.
  String get _idDuLecteur {
    final nom = _monNomAssis?.trim().toLowerCase();
    for (final g in _guests) {
      if (g.id == 'guest_me' || (nom != null && g.name.trim().toLowerCase() == nom)) return g.id;
    }
    return 'guest_me';
  }

  /// Le serveur fusionne deux convives du même nom (`ON CONFLICT (session_id,
  /// guest_name)`) : deux « Invité » n'en feraient qu'un. On numérote au besoin.
  String _nomLibre(String nom) {
    bool pris(String n) => _guests.any((g) =>
        g.id != 'guest_me' &&
        // Son propre prénom, déjà assis, n'est pas « pris » : mettre à jour ses goûts ne
        // doit pas renommer Caro en « Caro (2) ».
        !(_monNomAssis != null && g.name.trim().toLowerCase() == _monNomAssis!.toLowerCase()) &&
        g.name.trim().toLowerCase() == n.toLowerCase());
    if (!pris(nom)) return nom;
    var i = 2;
    while (pris('$nom ($i)')) {
      i++;
    }
    return '$nom ($i)';
  }

  /// « Oui, j'ai un compte » : le palais Chatmelier de cet appareil, s'il existe.
  ///
  /// Le profil de goût vit sur l'appareil (pas encore sur le compte) : sur le navigateur
  /// ou le téléphone où la personne utilise Chatmelier, il est là sans connexion. Vide ou
  /// absent, on le dit et on propose les curseurs.
  Future<void> _utiliserMonCompte() async {
    setState(() {
      _aUnCompte = true;
      _chargementDuPalais = true;
    });
    TasteProfile? palais;
    try {
      palais = await ref.read(tasteProfileServiceProvider).getPrimaryProfile();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _chargementDuPalais = false;
      _palaisDuCompte =
          palais != null && (palais.questionnairesCompleted > 0 || palais.isWellProvided) ? palais : null;
    });
  }

  void _rejoindreAvec(PalaisSaisi palais) {
    _monPalais = palais;
    _sansPreferences = false;
    _neBoitPas = false;
    _avecMonPalais = false;
    _autresGouts = false;
    _rejoindre((nom) => palais.versConvive(id: 'guest_me', nom: nom, fr: _isFr));
    _fermerLaFeuille();
  }

  void _rejoindreAvecLeCompte(TasteProfile palais) {
    final base = GuestProfile.fromTasteProfile(palais);
    _sansPreferences = false;
    _neBoitPas = false;
    _avecMonPalais = true;
    _autresGouts = false;
    _rejoindre((nom) => GuestProfile(
          id: 'guest_me',
          name: nom,
          tasteProfile: palais,
          favoriteTypes: base.favoriteTypes,
          favoriteGrapes: base.favoriteGrapes,
          dislikedCharacteristics: base.dislikedCharacteristics,
          archetype: base.archetype,
        ));
    _notesApportees = false;
    unawaited(_apporterMesNotes());
    _fermerLaFeuille();
  }

  /// « Je ne bois pas ce soir » (E3) : à table, sans vin à choisir. Il ne vote pas et ne
  /// compte pas parmi les buveurs à satisfaire.
  void _rejoindreSansBoire() {
    _sansPreferences = true;
    _neBoitPas = true;
    _avecMonPalais = false;
    _rejoindre((nom) => GuestProfile(
          id: 'guest_me',
          name: nom,
          sansPreferences: true,
          neBoitPas: true,
          archetype: 'Ne boit pas ce soir',
        ));
  }

  /// « Juste mon prénom » : compté à table, sans peser sur le classement.
  void _rejoindreSansPreferences() {
    _sansPreferences = true;
    _neBoitPas = false;
    _avecMonPalais = false;
    _rejoindre((nom) => GuestProfile(
          id: 'guest_me',
          name: nom,
          sansPreferences: true,
          archetype: trSi(_isFr, 'Sans préférences déclarées', 'No stated preferences'),
        ));
  }

  Future<void> _rejoindre(GuestProfile Function(String nom) profil) async {
    final saisi = _nameCtrl.text.trim().isEmpty ? (trSi(_isFr, 'Convive', 'Guest')) : _nameCtrl.text.trim();
    final name = _nomLibre(saisi);
    final base = profil(name);
    // Sans vin ce soir, pas de plat à accorder.
    final newGuest = base.neBoitPas || _plat == null ? base.copie(sansPlat: true) : base.copie(plat: _plat);

    // Le résultat publié ne le compte pas encore : l'écran calcule, jusqu'à la prochaine publication.
    _modifieLocalement = true;
    _publieAvantModif = _dernierPublieLe;
    _resultatPublie = null;
    // Une ardoise (lien ou QR) : la place au serveur d'abord, sous ce prénom exact, PUIS le comptoir (03/12).
    // Monté avant, le comptoir ne trouvait pas encore la place et se rasseyait une seconde fois, avec un
    // profil par défaut, voire sous un autre prénom (« Convive » et le nom du compte).
    final ardoise = _menu?.ardoise == true && _code != null;
    if (ardoise) {
      _monNomAssis = name;
      try {
        await _rejoindreLaTable(name, newGuest);
      } catch (e) {
        AppLogger.warning('TABLE', 'Place au comptoir non prise : $e');
      }
      if (!mounted) return;
    }
    setState(() {
      // Retirer aussi sa copie venue du serveur : sinon on se compte deux fois jusqu'au
      // prochain sondage.
      _guests.removeWhere((g) =>
          g.id == 'guest_me' ||
          (_monNomAssis != null && g.name.trim().toLowerCase() == _monNomAssis!.toLowerCase()));
      _guests.add(newGuest);
      _hasJoined = true;
    });

    _recalculateConsensus();
    if (_code != null && !ardoise) unawaited(_rejoindreLaTable(name, newGuest));
  }

  /// « Ce que vous mangez » : une pastille au plus. Assis, la changer met sa place à jour.
  Widget _choixDuPlat(bool isFr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          trSi(isFr, 'Ce que vous mangez (le plus proche)', 'What you\'re eating (closest match)'),
          style: const TextStyle(color: Colors.white70, fontSize: 12.5),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in FoodPairingEngine.categories)
              ChoiceChip(
                label: Text(FoodPairingEngine.libelle(c, isFr: isFr),
                    style: TextStyle(fontSize: 11.5, color: _plat == c ? Colors.white : Colors.white70)),
                selected: _plat == c,
                showCheckmark: false,
                selectedColor: const Color(0xFF8B1E3F),
                backgroundColor: Colors.black26,
                side: BorderSide(color: _plat == c ? const Color(0xFFD4AF37) : Colors.white12),
                onSelected: (_) {
                  setState(() {
                    _plat = _plat == c ? null : c;
                    // L'onglet des accords part de son plat.
                    if (_plat != null) _selectedDishCategory = _plat!;
                  });
                  if (_hasJoined && !_neBoitPas) _rejoindre((nom) => _moiATable().copie(id: 'guest_me', name: nom));
                },
              ),
          ],
        ),
      ],
    );
  }

  /// Sa propre place à table : la copie locale, ou celle venue du serveur.
  GuestProfile _moiATable() {
    for (final g in _guests) {
      if (g.id == 'guest_me') return g;
      if (_monNomAssis != null && g.name.trim().toLowerCase() == _monNomAssis!.toLowerCase()) return g;
    }
    final saisi = _nameCtrl.text.trim();
    return GuestProfile(id: 'guest_me', name: saisi.isEmpty ? (trSi(_isFr, 'Convive', 'Guest')) : saisi);
  }

  /// Le matchmaker de la table, depuis son téléphone : ses avis partent à la table.
  Future<void> _ouvrirLeMatchmaker() async {
    final menu = _menu;
    if (menu == null) return;
    final moi = _moiATable();
    final avis = await TableMatchmakerSheet.show(
      context,
      candidats: TableMatchmaker.candidats(menu.wines, _guests, nombre: 40),
      moi: moi,
      isFr: _isFr,
      avisDeja: _mesAvis,
    );
    if (avis == null || !mounted) return;
    if (avis.isNotEmpty) AppLogger.info('USAGE', 'matchmaker_de_table');
    _mesAvis = avis;
    final avecAvis = moi.copie(avis: {for (final e in avis.entries) e.key: e.value.name});
    _rejoindre((nom) => avecAvis.copie(id: 'guest_me', name: nom));
  }

  /// La carte d'arrivée, selon où en est l'invité.
  ///
  /// D'abord « Vous avez un compte ? » — Caro aurait dû se le voir demander (23/09). Oui :
  /// son palais Chatmelier. Non : le profilage express, qu'on peut refuser (« Juste mon
  /// prénom »). Une fois assis : mettre à jour ses goûts.
  List<Widget> _carteDArrivee(bool isFr) {
    const or = Color(0xFFD4AF37);
    const note = TextStyle(color: Colors.white70, fontSize: 12.5);
    final champNom = TextField(
      controller: _nameCtrl,
      // Assis côté serveur, le prénom est la clé de sa place : le changer créerait un
      // second convive.
      readOnly: _hasJoined && _monNomAssis != null,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: trSi(isFr, 'Votre prénom', 'Your name'),
        labelStyle: const TextStyle(color: or),
        filled: true,
        fillColor: Colors.black26,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );

    if (_hasJoined && _avecMonPalais && !_autresGouts && !_neBoitPas) {
      return [
        _choixDuPlat(isFr),
        const SizedBox(height: 10),
        Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Color(0xFF66BB6A), size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                trSi(isFr, 'Vous êtes à table avec votre palais, {nom}.', 'You\'re at the table with your palate, {nom}.',
                    {'nom': _monNomAssis ?? _nameCtrl.text.trim()}),
                style: const TextStyle(color: Colors.white, fontSize: 13.5),
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
            onPressed: () => setState(() => _autresGouts = true),
            child: Text(trSi(isFr, 'D\'autres envies ce soir ?', 'Different cravings tonight?'), style: note),
          ),
        ),
      ];
    }

    if (_hasJoined) {
      return [
        champNom,
        const SizedBox(height: 10),
        if (!_neBoitPas) ...[_choixDuPlat(isFr), const SizedBox(height: 10)],
        if (_neBoitPas)
          Text(
            trSi(isFr, 'Vous êtes à table sans boire ce soir : les bouteilles se choisissent pour les autres. '
                'Si vous changez d\'avis, décrivez vos goûts :', 'You\'re at the table without drinking tonight: the bottles are chosen for the others. '
                'If you change your mind, describe your tastes:'),
            style: note,
          )
        else if (_sansPreferences)
          Text(
            trSi(isFr, 'Vous êtes à table sans préférences : le classement ne tient pas compte de vos goûts. ' 'Décrivez-les quand vous voulez :', 'You joined without preferences: the ranking ignores your taste. Describe it whenever you like:'),
            style: note,
          ),
        const SizedBox(height: 10),
        PalaisExpress(
          isFr: isFr,
          initial: _monPalais ?? const PalaisSaisi(),
          libelleValider: trSi(isFr, 'Mettre à jour mes préférences', 'Update my preferences'),
          onValider: _rejoindreAvec,
        ),
      ];
    }

    if (_aUnCompte == null && _connecte) {
      return [champNom, const SizedBox(height: 16), const Center(child: CircularProgressIndicator())];
    }

    if (_aUnCompte == null) {
      return [
        champNom,
        const SizedBox(height: 14),
        Text(
          trSi(isFr, 'Vous avez un compte Chatmelier ?', 'Do you have a Chatmelier account?'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: or, side: const BorderSide(color: or)),
                onPressed: _utiliserMonCompte,
                child: Text(trSi(isFr, 'Oui', 'Yes')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white70),
                onPressed: () => setState(() => _aUnCompte = false),
                child: Text(trSi(isFr, 'Non', 'No')),
              ),
            ),
          ],
        ),
      ];
    }

    if (_aUnCompte == true && _chargementDuPalais) {
      return [champNom, const SizedBox(height: 16), const Center(child: CircularProgressIndicator())];
    }

    final palaisDuCompte = _palaisDuCompte;
    if (_aUnCompte == true && palaisDuCompte != null) {
      return [
        champNom,
        const SizedBox(height: 12),
        _choixDuPlat(isFr),
        const SizedBox(height: 12),
        Text(
          trSi(isFr, 'Votre palais Chatmelier sera utilisé ({questionnairesCompleted} dégustations).', 'Your Chatmelier palate will be used ({questionnairesCompleted} tastings).', {'questionnairesCompleted': palaisDuCompte.questionnairesCompleted}),
          style: note,
        ),
        const SizedBox(height: 8),
        // Le fond est prune quel que soit le thème : en thème clair, les axes s'écrivaient en noir dessus
        // (03/12). Les courbes se dessinent donc toujours en lecture sombre.
        Theme(
          data: ThemeData(brightness: Brightness.dark, useMaterial3: true),
          child: Builder(builder: (context) {
            final famille = palaisDuCompte.familleDominante;
            final jeu = JeuDeCourbes.duProfil(palaisDuCompte, famille,
                nom: trSi(isFr, 'Votre palais', 'Your palate'), couleur: CouleursDesConvives.moi);
            return CourbesDeGout(jeux: [jeu], colonnes: 2, hauteur: 30, complement: LegendeDesCourbes(jeux: [jeu]));
          }),
        ),
        const SizedBox(height: 8),
        // Ce que montre le dessin (Caro, 24/10 : « à quoi correspond la carte de mon palais ? »).
        Text(
          palaisDuCompte.familleDominante == FamillesDeVins.rouge
              ? trSi(isFr, 'Vos goûts pour les rouges : plus la courbe est haute, plus vous aimez.',
                  'Your tastes for reds: the higher the curve, the more you like it.')
              : trSi(isFr, 'Vos goûts pour les blancs : plus la courbe est haute, plus vous aimez.',
                  'Your tastes for whites: the higher the curve, the more you like it.'),
          textAlign: TextAlign.center,
          style: note,
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF8B1E3F),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.group_add_rounded, size: 18),
            label: Text(trSi(isFr, 'Rejoindre avec mon palais', 'Join with my palate'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () => _rejoindreAvecLeCompte(palaisDuCompte),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _aUnCompte = false),
            child: Text(trSi(isFr, 'Plutôt décrire mes goûts ici', 'Describe my tastes here instead'), style: note),
          ),
        ),
      ];
    }

    return [
      champNom,
      const SizedBox(height: 12),
      _choixDuPlat(isFr),
      const SizedBox(height: 12),
      Text(
        _connecte
            ? trSi(isFr, 'Votre palais n\'a pas encore assez goûté. Décrivez vos goûts en vingt secondes — c\'est facultatif :',
                'Your palate hasn\'t tasted enough yet. Describe your tastes in twenty seconds — optional:')
            : _aUnCompte == true
            ? (trSi(isFr, 'Aucun palais Chatmelier sur cet appareil. Décrivez vos goûts en vingt secondes — c\'est facultatif :', 'No Chatmelier palate on this device. Describe your tastes in twenty seconds — optional:'))
            : (trSi(isFr, 'Décrivez vos goûts en vingt secondes — c\'est facultatif :', 'Describe your tastes in twenty seconds — optional:')),
        style: note,
      ),
      const SizedBox(height: 10),
      PalaisExpress(
        isFr: isFr,
        libelleValider: trSi(isFr, 'Valider mes goûts pour la table', 'Confirm my tastes for the table'),
        onValider: _rejoindreAvec,
        onJusteMonPrenom: _rejoindreSansPreferences,
        onJeNeBoisPas: _rejoindreSansBoire,
      ),
    ];
  }

  /// Rejoint la table côté serveur : l'hôte voit arriver l'invité, et l'invité reçoit la
  /// carte complète (le QR n'en porte que seize vins).
  ///
  /// Jusqu'au 28/09 cet écran n'appelait jamais le serveur : Caro avait rejoint, l'hôte
  /// ne la voyait pas (23/09).
  Future<void> _rejoindreLaTable(String nom, GuestProfile profil) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final code = _code;
    if (code == null) return;
    // Un compte sans formulaire (anonyme), comme par la feuille « Rejoindre » : s'il
    // échoue, on rejoint quand même, seule la mémoire de la soirée manquera.
    try {
      await conteneur.read(authRepositoryProvider).assurerUneSession();
    } catch (e) {
      AppLogger.info('TABLE', 'Session de passage impossible : $e');
    }
    try {
      final service = conteneur.read(tableSessionServiceProvider);
      // Déjà assis sous ce prénom (revenir par le lien) : ses verres notés restent. Ses choix, eux, sont ceux
      // qu'il vient de faire (« Je ne bois pas », son plat) : ici, on met aussi sa place à jour.
      final place = await TableSessionService.placeDe(service, code, nom);
      final avecSesVerres = place == null ? profil : profil.copie(verres: {...place.verres, ...profil.verres});
      final t = await service.rejoindre(code: code, nom: nom, profil: avecSesVerres);
      _monNomAssis = nom;
      if (!mounted) return;
      if (_menu == null || t.menu.wines.length > _menu!.wines.length) {
        setState(() {
          _menu = t.menu;
          _carteEnChargement = false;
        });
        if (kIsWeb) unawaited(Croissance.noter('invite_web_arrivee', tableCode: code));
      }
      await _rafraichirConvives();
    } on TableSessionException catch (e) {
      // Journalisé : c'est exactement l'incident du 23/09 (« l'hôte ne la voit pas »), qui
      // n'avait laissé aucune trace.
      AppLogger.warning('TABLE', 'Invité non assis à la table $code (${e.cause.name})');
      if (!mounted) return;
      if (_carteEnChargement) {
        // Sans carte, l'invité revient à l'écran d'arrivée pour réessayer.
        setState(() {
          _carteEnChargement = false;
          if (_menu == null) _hasJoined = false;
        });
      }
      final isFr = Localizations.localeOf(context).languageCode == 'fr';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.cause == EchecDeTable.introuvable
            ? (trSi(isFr, 'Cette table a expiré : l\'hôte ne vous verra pas. Demandez-lui un nouveau code.', 'This table has expired: the host won\'t see you. Ask for a new code.'))
            : (trSi(isFr, 'Pas de réseau : l\'hôte ne vous voit pas encore.', 'No connection: the host can\'t see you yet.'))),
        // Sans réseau, « Réessayer » est le seul chemin : il attend, et une croix l'enlève.
        persist: e.cause == EchecDeTable.reseau,
        showCloseIcon: true,
        action: e.cause == EchecDeTable.reseau
            ? SnackBarAction(
                label: trSi(isFr, 'Réessayer', 'Retry'),
                onPressed: () => _rejoindreLaTable(nom, profil),
              )
            : null,
      ));
    }
  }

  /// Qui est à table, lu sur le serveur. Remplace la liste locale : l'hôte y figure avec
  /// son vrai palais, et chaque convive qui arrive y apparaît.
  Future<bool> _rafraichirConvives() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final code = _code;
    if (code == null || !mounted) return true;
    // Au comptoir, c'est l'écran du comptoir qui suit la table.
    if (_menu?.ardoise == true && _hasJoined) return true;
    final lus = await conteneur.read(tableSessionServiceProvider).lireConvives(code);
    if (lus == null) return false;
    // Ce que l'hôte a indiqué avoir commandé, pour le noter d'un geste (E2). Sans la
    // migration 057, `null` : rien ne change.
    final etat = await conteneur.read(tableSessionServiceProvider).lireEtat(code);
    if (etat != null && mounted) {
      _dernierPublieLe = etat.publieLe;
      final aJour = !_modifieLocalement || (etat.publieLe != null && etat.publieLe != _publieAvantModif);
      if (aJour) _modifieLocalement = false;
      setState(() {
        _choixDeLaTable = etat.choix;
        _resultatPublie = aJour ? etat.resultat : null;
      });
    }
    final distants = lus;
    if (!mounted) return true;
    noterLesConvives([for (final g in distants) g.name], isFr: _isFr, moi: [if (_monNomAssis != null) _monNomAssis!]);
    if (distants.isEmpty) return true;
    final moi = _guests.where((g) => g.id == 'guest_me').toList();
    final dejaListe = _monNomAssis != null &&
        distants.any((g) => g.name.trim().toLowerCase() == _monNomAssis!.toLowerCase());
    setState(() {
      _guests
        ..clear()
        ..addAll(distants)
        // Tant que le serveur n'a pas enregistré notre arrivée, on se garde à l'écran.
        ..addAll(dejaListe ? const <GuestProfile>[] : moi);
    });
    _recalculateConsensus();
    unawaited(_apporterMesNotes());
    return true;
  }

  bool _notesApportees = false;

  /// La note que mon palais donne à chaque vin de cette carte rejoint ma place : la table compte alors comme ma
  /// carte (31/12). Une fois assis, avec mon palais ; un invité sans compte n'en a pas.
  Future<void> _apporterMesNotes() async {
    final menu = _menu;
    // Au comptoir on note des verres, on ne choisit pas : rien à y apporter.
    if (_notesApportees || !_connecte || !_avecMonPalais || !_hasJoined || menu == null || menu.ardoise) return;
    int maPlace() => _guests.indexWhere((g) =>
        g.id == 'guest_me' || (_monNomAssis != null && g.name.trim().toLowerCase() == _monNomAssis!.toLowerCase()));
    if (maPlace() < 0) return;
    _notesApportees = true;
    final accords = await AccordsDeLaCarte.lire(ProviderScope.containerOf(context, listen: false), menu.wines);
    // Ses goûts ont pu changer entre-temps : ceux qu'il a dits à la main l'emportent.
    if (accords.isEmpty || !mounted || !_avecMonPalais) return;
    final i = maPlace();
    if (i < 0 || _guests[i].neBoitPas || _guests[i].sansPreferences) return;
    final avec = _guests[i].copie(accords: accords);
    setState(() => _guests[i] = avec);
    _recalculateConsensus();
    if (_code != null) await _rejoindreLaTable(avec.name, avec);
  }

  /// Le store de la personne, et non le site lui-même (où l'invité se trouvait déjà) : le
  /// bouton « Découvrir Chatmelier » ne menait nulle part ailleurs jusqu'au 30/09. Sur
  /// iPhone, l'App Store dès que l'app y est (29/10).
  Future<void> _launchStore() async {
    unawaited(Croissance.noter('clic_installer', source: 'page_invite', tableCode: _code));
    String? appStore;
    if (_surIPhone) {
      try {
        appStore = await ref.read(lienAppStoreProvider.future).timeout(const Duration(seconds: 3));
      } catch (_) {
        appStore = null;
      }
      // Jamais le Play Store sur un iPhone : tant que l'app n'est pas sur l'App Store, rien.
      if (appStore == null) return;
    }
    final uri = Uri.parse(appStore ?? Croissance.lienPlayStore(source: 'page_invite', tableCode: _code));
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// Sur iPhone, l'app ne s'annonce qu'une fois sur l'App Store (`lienAppStoreProvider`).
  bool get _surIPhone => defaultTargetPlatform == TargetPlatform.iOS;
  bool get _surLAppStore => ref.watch(lienAppStoreProvider).valueOrNull != null;

  /// Ce qu'on affiche quand la carte n'a pas pu être lue.
  ///
  /// Une vraie erreur, et non trois vins inventés sous le titre « Menu du Restaurant » :
  /// l'invité a le droit de savoir qu'il ne regarde pas la carte de l'établissement où il
  /// est assis. Le message dit quoi faire — redemander le QR — plutôt que de nommer une
  /// cause technique qui ne lui sert à rien.
  Widget _ecranChargementDeLaCarte(bool isFr) {
    return Scaffold(
      backgroundColor: const Color(0xFF140F1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1F1528),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(trSi(isFr, 'Table {code}', 'Table {code}', {'code': _code ?? ''})),
      ),
      // La carte arrive (03/12) : la mascotte de la carte, sur le fond prune de la table.
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Theme(
            data: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            child: const ChatmelierWaitingStage.compact(mascotte: Mascotte.carte, phrases: [
              Phrase('La carte de la table arrive…', 'The table\'s wine list is on its way…'),
              Phrase('Encore un instant…', 'One more moment…'),
            ]),
          ),
        ),
      ),
    );
  }

  /// La table existe mais sa carte n'a pas pu être lue d'avance : l'invité rejoint
  /// d'abord (son prénom suffit), et la carte arrive avec sa place à table. Il pourra
  /// décrire ses goûts ensuite.
  Widget _ecranRejoindreDAbord(bool isFr) {
    return Scaffold(
      backgroundColor: const Color(0xFF140F1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1F1528),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(trSi(isFr, 'Table {code}', 'Table {code}', {'code': _code ?? ''})),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.groups_rounded, size: 56, color: Color(0xFFD4AF37)),
              const SizedBox(height: 20),
              Text(
                trSi(isFr, 'Rejoignez la table pour voir la carte', 'Join the table to see the wine list'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                trSi(isFr, 'Votre prénom suffit : la carte arrive dès que vous êtes à table, et vous pourrez décrire vos goûts ensuite.',
                    'Your first name is enough: the wine list arrives as soon as you are at the table, and you can describe your tastes afterwards.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _nameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: trSi(isFr, 'Votre prénom', 'Your first name'),
                  labelStyle: const TextStyle(color: Colors.white54),
                  enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: Color(0xFFD4AF37))),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF8B1E3F),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () {
                    setState(() => _carteEnChargement = true);
                    _rejoindreSansPreferences();
                  },
                  icon: const Icon(Icons.login_rounded),
                  label: Text(trSi(isFr, 'Rejoindre la table', 'Join the table')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ecranCarteIllisible(bool isFr) {
    return Scaffold(
      backgroundColor: const Color(0xFF140F1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1F1528),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(trSi(isFr, 'Carte indisponible', 'Menu unavailable')),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.qr_code_scanner_rounded,
                  size: 56, color: Color(0xFFD4AF37)),
              const SizedBox(height: 20),
              Text(
                trSi(isFr, 'Cette carte n\'a pas pu être chargée', 'This menu could not be loaded'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                trSi(isFr, 'Le lien est incomplet ou a expiré. Demandez à la personne qui a ' 'scanné la carte de réafficher son QR code, puis scannez-le à nouveau.', 'The link is incomplete or has expired. Ask whoever scanned the menu ' 'to show their QR code again, then scan it once more.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FondDeTable(builder: _ecran);

  Widget _ecran(BuildContext context) {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    if (_menu == null || _menu!.wines.isEmpty) {
      if (_carteEnChargement) return _ecranChargementDeLaCarte(isFr);
      if (_code != null && !_hasJoined) return _ecranRejoindreDAbord(isFr);
      return _ecranCarteIllisible(isFr);
    }
    final menu = _menu!;

    // Une ardoise de bar, une fois assis : on note ses verres au comptoir, comme sur la page web (03/12).
    if (menu.ardoise && _code != null && _hasJoined) {
      return ComptoirScreen(ardoise: menu, codeExistant: _code!, nomAssis: _monNomAssis ?? _nameCtrl.text.trim());
    }

    // Dans une cave, pas de parcours de plusieurs verres : on ouvre une bouteille.
    return DefaultTabController(
      length: _cave ? 3 : 4,
      child: Scaffold(
        backgroundColor: const Color(0xFF140F1A),
        appBar: AppBar(
          backgroundColor: const Color(0xFF1F1528),
          // Barre sombre : titre et retour en clair (sombre sur sombre en thème clair, 09/10).
          foregroundColor: Colors.white,
          elevation: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                menu.restaurantName.isNotEmpty ? menu.restaurantName : trSi(isFr, 'Menu de Table', 'Table Menu'),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              if (_code == null && _cave)
                Text(trSi(isFr, 'Choisir ensemble dans la cave', 'Choose together from the cellar'),
                    style: const TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.normal))
              else if (_code != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(trSi(isFr, 'Table {code}', 'Table {code}', {'code': _code!}),
                        style: const TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.normal)),
                    if (!_connexionPerdue) ...[const SizedBox(width: 10), EnDirect(isFr: isFr)],
                  ],
                ),
            ],
          ),
          actions: [
            IconButton(
              key: const ValueKey('actualiser'),
              icon: const Icon(Icons.refresh_rounded, color: Color(0xFFD4AF37)),
              tooltip: trSi(_isFr, 'Actualiser', 'Refresh'),
              onPressed: _actualiser,
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: const Color(0xFFD4AF37),
            labelColor: const Color(0xFFD4AF37),
            unselectedLabelColor: Colors.white60,
            tabs: [
              Tab(icon: const Icon(Icons.groups_rounded, size: 20), text: trSi(isFr, 'La table', 'The table')),
              _cave
                  ? Tab(icon: const Icon(Icons.inventory_2_outlined, size: 20), text: trSi(isFr, 'La cave', 'The cellar'))
                  : Tab(icon: const Icon(Icons.menu_book_rounded, size: 20), text: trSi(isFr, 'Carte des Vins', 'Wine List')),
              if (!_cave) Tab(icon: const Icon(Icons.wine_bar_rounded, size: 20), text: trSi(isFr, 'Parcours en 3 verres', '3-glass flight')),
              Tab(icon: const Icon(Icons.restaurant_rounded, size: 20), text: trSi(isFr, 'Accords Mets', 'Food Match')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildConsensusTab(isFr, menu),
            _buildWineListTab(isFr, menu),
            if (!_cave) _buildFlightsTab(isFr, menu),
            _buildFoodMatchTab(isFr, menu),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // TAB 0 : LA TABLE EN QUATRE TEMPS (maquette validée par Flavien le 02/12)
  // ==========================================
  // Le même écran que l'hôte : le choix en haut, « À table (n) », puis « Ce soir, on boit » une fois la
  // bouteille prise. Avant de s'asseoir, la carte d'arrivée passe d'abord ; ensuite, ses goûts et son plat
  // s'ouvrent en touchant sa propre ligne.
  Widget _buildConsensusTab(bool isFr, ScannedMenu menu) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_connexionPerdue) BandeauConnexionPerdue(onReessayer: () => _sondage?.relancer()),
        if (annonceDArrivee != null) BandeauDArrivee(annonceDArrivee!),
        if (!_hasJoined) ...[
          _carteRejoindre(isFr),
          const SizedBox(height: 18),
          _leChoix(isFr),
          const SizedBox(height: 18),
          _aTable(isFr),
        ] else if (_choixDeLaTable.isNotEmpty) ...[
          CeSoirOnBoit(
            vins: _choixDeLaTable,
            notes: {for (final e in _notesDuSoir.entries) e.key: e.value.note},
            isFr: isFr,
            cave: _cave,
            onNoter: (vin) => _noter(vin, menu),
          ),
          const SizedBox(height: 18),
          _aTable(isFr),
        ] else ...[
          _leChoix(isFr),
          const SizedBox(height: 18),
          _aTable(isFr),
        ],
        const SizedBox(height: 20),
        // Garder la soirée (P6) : l'invité arrivé par le QR n'y avait jamais accès — la
        // proposition ne vivait que dans la feuille « Rejoindre une table » de l'app.
        _carteGarderLaSoiree(isFr, menu),
        if (kIsWeb) _banniereDeLApp(isFr),
      ],
    );
  }

  /// Avant de s'asseoir : son prénom, son compte ou ses goûts en vingt secondes.
  Widget _carteRejoindre(bool isFr) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1728),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.person_pin_rounded, color: Color(0xFFD4AF37), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trSi(isFr, 'Rejoindre la table avec vos goûts :', 'Join the table with your tastes:'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ..._carteDArrivee(isFr),
          ],
        ),
      );

  /// Ce que la table propose : le podium publié par l'hôte (le même chiffre pour tous), sinon le calcul
  /// local, le temps que l'hôte publie (ou s'il a une version qui ne publie pas).
  ///
  /// Si l'hôte a explicitement publié une liste vide (ex. aucun vin sous son plafond de budget),
  /// on renvoie une liste vide plutôt que `null` afin de ne pas ignorer son filtre budget.
  List<ChoixAffiche>? _podiumPublie(bool isFr) {
    final podium = _resultatPublie?['podium'];
    if (podium is! List) return null;
    if (podium.isEmpty) return const <ChoixAffiche>[];
    final langue = Localizations.localeOf(context).languageCode;
    final lus = [
      for (final p in podium)
        if (p is Map) ChoixAffiche.publie(Map<String, dynamic>.from(p), isFr: isFr, langue: langue, carte: _menu?.wines ?? const []),
    ].whereType<ChoixAffiche>().toList();
    return lus.isEmpty ? null : lus;
  }

  List<ChoixAffiche> _choixAffiches(bool isFr) =>
      _podiumPublie(isFr) ??
      [
        for (final m in _top3)
          ChoixAffiche.duMoteur(m, isFr: isFr, nomDe: (id) {
            final g = _guests.where((x) => x.id == id).firstOrNull;
            return g == null ? null : _nomAffiche(g);
          }),
      ];

  String _nomAffiche(GuestProfile g) => g.name == 'Hôte de la table' ? trSi(_isFr, 'Hôte de la table', 'Table host') : g.name;

  bool _estMoi(GuestProfile g) =>
      g.id == 'guest_me' || (_monNomAssis != null && g.name.trim().toLowerCase() == _monNomAssis!.toLowerCase());

  Widget _leChoix(bool isFr) {
    final publie = _podiumPublie(isFr);
    final choix = _choixAffiches(isFr);
    if (choix.isEmpty) {
      final budgetPublie = _resultatPublie?['budget']?.toString();
      final msgVide = (budgetPublie != null && budgetPublie.trim().isNotEmpty)
          ? trSi(
              isFr,
              'Aucun vin ne correspond au budget fixé par l\'hôte ({budget}).',
              'No wine matches the host\'s budget ({budget}).',
              {'budget': budgetPublie},
            )
          : _cave
              ? trSi(isFr, 'Aucun vin en stock dans cette cave.', 'No wine in stock in this cellar.')
              : trSi(isFr, 'Aucune correspondance trouvée sur cette carte.', 'No match found on this list.');
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          msgVide,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white54),
        ),
      );
    }
    final langue = Localizations.localeOf(context).languageCode;
    final pairePubliee = _resultatPublie?['paire'];
    final phrase = pairePubliee is Map
        ? ((pairePubliee['phrases'] is Map ? (pairePubliee['phrases'] as Map)[langue]?.toString() : null) ?? pairePubliee['phrase']?.toString())
        : null;
    final Widget? paire = publie != null
        ? (phrase != null && phrase.trim().isNotEmpty ? PhraseDeLaPaire(phrase: phrase, isFr: isFr) : null)
        : (_paire != null ? CarteDeuxBouteilles(paire: _paire!, isFr: isFr) : null);
    final autres = choix.skip(1).toList();
    final avis = !_hasJoined
        ? null
        : Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFD4AF37)),
              onPressed: _ouvrirLeMatchmaker,
              icon: const Icon(Icons.how_to_vote_rounded, size: 18),
              label: Text(_mesAvis.isEmpty
                  ? trSi(isFr, 'Pas d\'accord ? Donnez votre avis vin par vin', 'Disagree? Give your view wine by wine')
                  : trSi(isFr, 'Revoir mes {mesAvis_length} avis', 'Review my {mesAvis_length} views', {'mesAvis_length': _mesAvis.length})),
            ),
          );
    final n = autres.length + (paire != null ? 1 : 0);
    return LeChoixDeLaTable(
      heros: choix.first,
      isFr: isFr,
      cave: _cave,
      budget: _resultatPublie?['budget']?.toString(),
      // Seul l'hôte prend la bouteille ; l'invité le sait, et sait qu'il la notera ensuite.
      pied: _cave
          ? trSi(isFr, 'L\'hôte choisit la bouteille à ouvrir ; vous la noterez ensuite.', 'The host picks the bottle to open; you\'ll rate it afterwards.')
          : trSi(isFr, 'L\'hôte valide la bouteille ; vous la noterez ensuite.', 'The host confirms the bottle; you\'ll rate it afterwards.'),
      autres: n > 0
          ? AutresChoixDeLaTable(
              n: n,
              isFr: isFr,
              enfants: [
                for (final c in autres) CarteAutreChoix(choix: c, isFr: isFr),
                if (paire != null) paire,
                if (avis != null) avis,
              ],
            )
          : avis,
    );
  }

  /// « À table (n) » : une ligne par convive ; la sienne ouvre « Mes goûts et mon plat ».
  Widget _aTable(bool isFr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EnTeteATable(n: _guests.length, isFr: isFr, onGouts: _voirLesGouts, onInviter: _code != null && _menu != null ? _ouvrirInviter : null),
        const SizedBox(height: 6),
        for (final g in _guests)
          LigneDeConvive(
            key: ValueKey('convive-${g.id}'),
            convive: g,
            nom: _nomAffiche(g),
            isFr: isFr,
            moi: _estMoi(g),
            halo: enHalo(g.name),
            nouveau: estNouveau(g.name),
            onTap: _estMoi(g) && _hasJoined ? _mesGoutsEtMonPlat : null,
            geste: _estMoi(g) && _hasJoined ? GesteDeLaLigne.modifier : GesteDeLaLigne.aucun,
          ),
      ],
    );
  }

  void _voirLesGouts() {
    final choix = _choixAffiches(_isFr);
    final couleur = choix.isEmpty ? null : choix.first.couleur;
    GoutsDeLaTable.show(
      context,
      convives: List.of(_guests),
      idLecteur: _idDuLecteur,
      nomAffiche: _nomAffiche,
      blancsParDefaut: couleur == 'white' || couleur == 'sparkling',
    );
  }

  /// Un invité peut aussi faire venir quelqu'un : le code, le QR, le lien.
  Future<void> _ouvrirInviter() {
    final code = _code!;
    final lien = MenuTableSessionManager.buildQrUrl(sessionId: code, menu: _menu!, code: code);
    final fr = _isFr;
    final appel = _cave
        ? trSi(fr, 'Viens choisir avec nous la bouteille de ce soir, sur Chatmelier ! ', 'Come and choose tonight\'s bottle with us, on Chatmelier! ')
        : trSi(fr, 'Rejoins notre table sur Chatmelier pour choisir le vin ensemble ! ', 'Join our table on Chatmelier to choose the wine together! ');
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF140F1A),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(trSi(fr, 'Inviter à la table', 'Invite to the table'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 10),
              Center(
                child: SelectableText(code,
                    style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 30, fontWeight: FontWeight.bold, letterSpacing: 6)),
              ),
              Center(
                child: Text(trSi(fr, 'Le code, à dire à voix haute', 'The code, to say out loud'),
                    style: const TextStyle(color: Colors.white38, fontSize: 11)),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: StylizedChatmelierQr(
                    sessionId: code,
                    title: _cave
                        ? trSi(fr, 'CHOISIR ENSEMBLE · CHATMELIER', 'CHOOSE TOGETHER · CHATMELIER')
                        : trSi(fr, 'À TABLE AVEC CHATMELIER', 'AT THE TABLE WITH CHATMELIER'),
                    icon: Icons.groups_rounded,
                    customUrl: lien,
                    shareMessage: trSi(fr, '{appel}Code : {code} — ou clique ici : {lien}', '{appel}Code: {code} — or tap here: {lien}',
                        {'appel': appel, 'code': code, 'lien': lien}),
                    shareSubject: trSi(fr, 'Table Chatmelier — code {code}', 'Chatmelier table — code {code}', {'code': code}),
                    afficherLeCode: false,
                    size: 200,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Sa propre ligne : ses goûts (son palais, ou les curseurs), son plat, « Je ne bois pas ce soir ».
  Future<void> _mesGoutsEtMonPlat() async {
    final isFr = _isFr;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF1A1020),
      builder: (_) => StatefulBuilder(
        builder: (ctx, maj) {
          _majFeuille = maj;
          _contexteFeuille = ctx;
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(trSi(isFr, 'Mes goûts et mon plat', 'My tastes and my dish'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 12),
                  ..._carteDArrivee(isFr),
                  const Divider(color: Colors.white12, height: 28),
                  ListTile(
                    key: const ValueKey('ne-boit-pas'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.no_drinks_rounded, color: Colors.white70),
                    title: Text(trSi(isFr, 'Je ne bois pas ce soir', 'I\'m not drinking tonight'), style: const TextStyle(color: Colors.white)),
                    trailing: _neBoitPas ? const Icon(Icons.check_rounded, color: Color(0xFFD4AF37)) : null,
                    onTap: _basculerSansBoire,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    _majFeuille = null;
    _contexteFeuille = null;
  }

  void _fermerLaFeuille() {
    final ctx = _contexteFeuille;
    _majFeuille = null;
    _contexteFeuille = null;
    if (ctx != null && ctx.mounted) Navigator.of(ctx).pop();
  }

  /// « Je ne bois pas ce soir », et retour : on reprend sa place d'avant, ses goûts compris.
  void _basculerSansBoire() {
    if (_neBoitPas) {
      final avant = _avantDeNePasBoire;
      _neBoitPas = false;
      if (avant != null && !avant.neBoitPas) {
        _sansPreferences = avant.sansPreferences;
        _avecMonPalais = _connecte && avant.tasteProfile != null;
        _rejoindre((nom) => avant.copie(id: 'guest_me', name: nom));
      } else {
        _rejoindreSansPreferences();
      }
    } else {
      _avantDeNePasBoire = _moiATable();
      _rejoindreSansBoire();
    }
    _fermerLaFeuille();
  }

  /// « Actualiser » relit la table sur le serveur (qui est là, ce que l'hôte a publié), plus seulement
  /// le calcul de ce téléphone.
  Future<void> _actualiser() async {
    if (_code == null) return _recalculateConsensus();
    final lu = await _rafraichirConvives();
    if (!mounted) return;
    if (!lu) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trSi(_isFr, 'Pas de réseau : la table n\'a pas pu être relue.', 'No connection: the table could not be refreshed.')),
      ));
    }
  }

  /// Sur la page web : l'app, à installer.
  Widget _banniereDeLApp(bool isFr) {
    return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1728),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          children: [
            const Text('📱', style: TextStyle(fontSize: 28)),
            const SizedBox(height: 6),
            Text(
              trSi(isFr, 'Chatmelier — Sommelier Intelligent', 'Chatmelier — Your Smart Sommelier'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 4),
            Text(
              // Tant que l'app n'est pas sur l'App Store, l'iPhone garde son « bientôt ».
              _surIPhone && !_surLAppStore
                  ? (trSi(isFr, 'L\'app arrive bientôt sur iPhone. D\'ici là, gardez votre soirée avec un code de reprise, juste au-dessus.', 'The iPhone app is coming soon. Until then, keep your evening with a recovery code, just above.'))
                  : _surIPhone
                      ? trSi(isFr, 'Gardez votre palais, gérez votre cave et découvrez des accords sur mesure dans l\'app iPhone.',
                          'Keep your palate, manage your cellar and discover tailored pairings in the iPhone app.')
                      : (trSi(isFr, 'Gardez votre palais, gérez votre cave et découvrez des accords sur mesure dans l\'app Android.', 'Keep your palate, manage your cellar and discover tailored pairings in the Android app.')),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
            const SizedBox(height: 12),
            if (!_surIPhone || _surLAppStore)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFD4AF37),
                side: const BorderSide(color: Color(0xFFD4AF37)),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(trSi(isFr, 'Installer l\'app', 'Install the app')),
              onPressed: _launchStore,
            ),
          ],
        ),
      );
  }

  /// Proposée seulement à un compte anonyme, et seulement s'il y a quelque chose de vrai
  /// à garder : réclamer une adresse pour sauvegarder le vide ne sert à rien.
  Future<void> _noter(VinChoisi vin, ScannedMenu menu) async {
    final moi = _monNomAssis?.toLowerCase();
    final donnee = await NoteDUnGesteSheet.show(
      context,
      vin: vin,
      restaurant: menu.restaurantName,
      convives: [
        for (final g in _guests)
          if (g.id != 'guest_me' && g.name.trim().toLowerCase() != moi) g.name,
      ],
      note: _notesDuSoir[vin.cle]?.note,
      idDegustation: _notesDuSoir[vin.cle]?.idDegustation,
    );
    if (donnee != null && mounted) setState(() => _notesDuSoir[vin.cle] = donnee);
  }

  Widget _carteGarderLaSoiree(bool isFr, ScannedMenu menu) {
    // Un bonus : quoi qu'il arrive (pas de session, pas de fournisseur), l'écran de table
    // doit s'afficher.
    final List<TasteProfile> profils;
    try {
      final auth = ref.read(authRepositoryProvider);
      if (!auth.aUneSession || !auth.estAnonyme) return const SizedBox.shrink();
      profils = ref.watch(tasteProfilesListProvider).valueOrNull ?? const <TasteProfile>[];
    } catch (_) {
      return const SizedBox.shrink();
    }
    final principal = profils.where((p) => p.isPrimary).firstOrNull;
    if (principal == null) return const SizedBox.shrink();
    final lignes = EveningSummary.lignes(
      profil: principal,
      verresGoutes: _notesDuSoir.length,
      nomDuLieu: menu.restaurantName.trim().isEmpty ? null : menu.restaurantName.trim(),
    );
    if (lignes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFD4AF37),
          side: const BorderSide(color: Color(0xFFD4AF37)),
          minimumSize: const Size.fromHeight(46),
        ),
        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
        label: Text(trSi(isFr, 'Garder cette soirée', 'Keep this evening')),
        onPressed: () => KeepEveningSheet.show(context, cequiSeraGarde: lignes),
      ),
    );
  }

  // ==========================================
  // TAB 1 : CARTE DES VINS DU RESTAURANT
  // ==========================================
  Widget _buildWineListTab(bool isFr, ScannedMenu menu) {
    final filteredWines = menu.wines.where((wine) {
      // 1. Recherche texte
      if (_wineSearchQuery.isNotEmpty) {
        final q = _wineSearchQuery.toLowerCase();
        final matches = wine.name.toLowerCase().contains(q) ||
            (wine.appellation?.toLowerCase().contains(q) ?? false) ||
            (wine.region?.toLowerCase().contains(q) ?? false) ||
            wine.producer.toLowerCase().contains(q);
        if (!matches) return false;
      }

      // 2. Filtre couleur
      if (_wineColorFilter != 'all') {
        if (_wineColorFilter == 'Rouge' && !wine.isRed) return false;
        if (_wineColorFilter == 'Blanc' && !wine.isWhite) return false;
        if (_wineColorFilter == 'Rosé' && !wine.isRose) return false;
        if (_wineColorFilter == 'Bulles' && !wine.isSparkling) return false;
      }

      // 3. Pépites / Bons plans
      if (_filterGemsOnly && !(wine.isGem || wine.isDeal)) {
        return false;
      }

      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Champ de recherche
        TextField(
          controller: _wineSearchCtrl,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: InputDecoration(
            hintText: trSi(isFr, 'Rechercher un vin, domaine, appellation...', 'Search wine, estate, appellation...'),
            hintStyle: const TextStyle(color: Colors.white38),
            prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFD4AF37), size: 20),
            suffixIcon: _wineSearchQuery.isNotEmpty
                ? IconButton(tooltip: tr('Effacer', 'Clear'), 
                    icon: const Icon(Icons.clear, color: Colors.white54, size: 18),
                    onPressed: () {
                      _wineSearchCtrl.clear();
                      setState(() => _wineSearchQuery = '');
                    },
                  )
                : null,
            filled: true,
            fillColor: const Color(0xFF1E1728),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
          onChanged: (val) => setState(() => _wineSearchQuery = val.trim()),
        ),
        const SizedBox(height: 12),

        // Filtres de couleur et tags
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildColorFilterChip('all', trSi(isFr, 'Tous', 'All')),
              const SizedBox(width: 8),
              _buildColorFilterChip('Rouge', trSi(isFr, '🍷 Rouge', '🍷 Red')),
              const SizedBox(width: 8),
              _buildColorFilterChip('Blanc', trSi(isFr, '🥂 Blanc', '🥂 White')),
              const SizedBox(width: 8),
              _buildColorFilterChip('Rosé', '🌸 Rosé'),
              const SizedBox(width: 8),
              _buildColorFilterChip('Bulles', trSi(isFr, '✨ Bulles', '✨ Sparkling')),
              // Une cave n'a ni pépites de carte ni bons plans : on a déjà payé.
              if (!_cave) const SizedBox(width: 8),
              if (!_cave) FilterChip(
                label: Text(
                  trSi(isFr, '⭐ Pépites & Bons Plans', '⭐ Gems & Deals'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _filterGemsOnly ? Colors.white : const Color(0xFFD4AF37),
                  ),
                ),
                selected: _filterGemsOnly,
                selectedColor: const Color(0xFF8B1E3F),
                backgroundColor: const Color(0xFF261830),
                side: const BorderSide(color: Color(0xFFD4AF37), width: 0.8),
                onSelected: (val) => setState(() => _filterGemsOnly = val),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        Text(
          filteredWines.length > 1
              ? trSi(isFr, '{n} vins trouvés', '{n} wines found', {'n': filteredWines.length})
              : trSi(isFr, '{n} vin trouvé', '{n} wine found', {'n': filteredWines.length}),
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        const SizedBox(height: 8),

        if (filteredWines.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(trSi(isFr, 'Aucun vin ne correspond à ces critères.', 'No wine matches these filters.'),
                  style: const TextStyle(color: Colors.white54)),
            ),
          )
        else
          ...filteredWines.map((wine) => _buildMenuWineCard(wine, isFr)),
      ],
    );
  }

  Widget _buildColorFilterChip(String value, String label) {
    final isSelected = _wineColorFilter == value;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : Colors.white70)),
      selected: isSelected,
      selectedColor: const Color(0xFF8B1E3F),
      backgroundColor: const Color(0xFF1E1728),
      side: BorderSide(color: isSelected ? const Color(0xFFD4AF37) : Colors.white12),
      onSelected: (_) => setState(() => _wineColorFilter = value),
    );
  }

  Widget _buildMenuWineCard(MenuWine wine, bool isFr) {
    final priceStr = wine.bottlePrice != null ? wine.formaterPrix(wine.bottlePrice!) : '';
    final glassStr = wine.primaryGlassPrice != null
        ? (trSi(isFr, 'Verre : ', 'Glass: ')) + wine.formaterPrix(wine.primaryGlassPrice!)
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1728),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: wine.isGem
              ? const Color(0xFFD4AF37).withValues(alpha: 0.8)
              : (wine.isDeal ? Colors.greenAccent.withValues(alpha: 0.5) : Colors.white10),
          width: wine.isGem ? 1.4 : 1.0,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        title: Row(
          children: [
            Expanded(
              child: Text(
                wine.name,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
            if (priceStr.isNotEmpty)
              Text(
                priceStr,
                style: const TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold, fontSize: 14),
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  '${wine.wineType} • ${wine.appellation ?? wine.region ?? ""} • ${wine.vintage ?? "NV"}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                if (glassStr != null) ...[
                  const SizedBox(width: 8),
                  Text('($glassStr)', style: const TextStyle(color: Color(0xFF10B981), fontSize: 11)),
                ],
              ],
            ),
            if (wine.isGem || wine.isDeal || (wine.sommelierComment?.isNotEmpty ?? false)) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  if (wine.isGem)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(trSi(isFr, '⭐ Pépite', '⭐ Gem'),
                          style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  if (wine.isDeal)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.green.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(trSi(isFr, '🏷️ Bon Plan', '🏷️ Deal'),
                          style: const TextStyle(color: Colors.greenAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  if (wine.sommelierComment != null && wine.sommelierComment!.isNotEmpty)
                    Text(
                      wine.sommelierComment!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white54, fontSize: 11, fontStyle: FontStyle.italic),
                    ),
                ],
              ),
            ],
          ],
        ),
        onTap: () => _showWineDetailSheet(wine, isFr),
      ),
    );
  }

  void _showWineDetailSheet(MenuWine wine, bool isFr) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1728),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        final m = wine.metrics;
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(wine.name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text(
                          '${wine.producer} • ${wine.region ?? ""} • ${wine.vintage ?? "NV"}',
                          style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  if (wine.bottlePrice != null)
                    Text(
                      wine.formaterPrix(wine.bottlePrice!),
                      style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (wine.sommelierComment != null && wine.sommelierComment!.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      const Text('🍷', style: TextStyle(fontSize: 16)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          wine.sommelierComment!,
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              ...[
                Text(
                  trSi(isFr, 'Profil sensoriel estimé :', 'Estimated sensory profile:'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                _buildRadarBar(trSi(isFr, 'Corps / Puissance', 'Body / Power'), m.body, Colors.amber),
                _buildRadarBar(trSi(isFr, 'Acidité / Fraîcheur', 'Acidity / Freshness'), m.acidity, Colors.cyan),
                _buildRadarBar(trSi(isFr, 'Fruit', 'Fruit'), m.fruit, Colors.redAccent),
                // Les tanins ne se disent que des rouges, la minéralité des blancs et des
                // bulles : mêmes règles de plausibilité que le consensus (29/09).
                if (wine.isRed && m.tannins > 0)
                  _buildRadarBar(trSi(isFr, 'Tanins & Structure', 'Tannins & Structure'), m.tannins, Colors.deepPurpleAccent),
                if (!wine.isRed && m.minerality > 0)
                  _buildRadarBar(trSi(isFr, 'Minéralité & Tension', 'Minerality & Tension'), m.minerality, Colors.tealAccent),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(trSi(isFr, 'Fermer', 'Close')),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRadarBar(String label, double value, Color barColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 130, child: Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (value / 10.0).clamp(0.0, 1.0),
                backgroundColor: Colors.white10,
                color: barColor,
                minHeight: 6,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(aUneDecimale(value), style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 2 : PARCOURS DE DÉGUSTATION (FLIGHTS)
  // ==========================================
  Widget _buildFlightsTab(bool isFr, ScannedMenu menu) {
    final flightProposal = MenuFlightEngine.buildFlight(
      menu: menu,
      format: _selectedFlightFormat,
      color: _selectedFlightColor,
      isFr: isFr,
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // En-tête des parcours
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF3B1E28), Color(0xFF1B0E1E)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('🍷', style: TextStyle(fontSize: 28)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trSi(isFr, 'Parcours en 3 verres', '3-glass flight'),
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          trSi(isFr, 'Une progression œnologique sur-mesure composée sur la carte', 'A tailored sommelier progression composed from this menu'),
                          style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Format selector : 3 vs 5 verres
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: Center(child: Text(trSi(isFr, '3 Verres (Express)', '3 Glasses (Express)'), style: const TextStyle(fontSize: 12))),
                      selected: _selectedFlightFormat == FlightFormat.threeGlasses,
                      selectedColor: const Color(0xFF8B1E3F),
                      backgroundColor: Colors.black26,
                      onSelected: (val) {
                        if (val) setState(() => _selectedFlightFormat = FlightFormat.threeGlasses);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: Center(
                          child: Text(trSi(isFr, '5 Verres (Grand Sommelier)', '5 Glasses (Grand Sommelier)'),
                              style: const TextStyle(fontSize: 12))),
                      selected: _selectedFlightFormat == FlightFormat.fiveGlasses,
                      selectedColor: const Color(0xFF8B1E3F),
                      backgroundColor: Colors.black26,
                      onSelected: (val) {
                        if (val) setState(() => _selectedFlightFormat = FlightFormat.fiveGlasses);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Color Arc Selector
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFlightColorChip(FlightWineColor.mix, '🍷🥂 Mix'),
                    const SizedBox(width: 8),
                    _buildFlightColorChip(FlightWineColor.white, '🥂 ${FlightWineColor.white.label(isFr)}'),
                    const SizedBox(width: 8),
                    _buildFlightColorChip(FlightWineColor.rose, '🌸 ${FlightWineColor.rose.label(isFr)}'),
                    const SizedBox(width: 8),
                    _buildFlightColorChip(FlightWineColor.red, '🍷 ${FlightWineColor.red.label(isFr)}'),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Résumé du parcours généré
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1728),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                flightProposal.title,
                style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 14, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                flightProposal.storyline,
                style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Étapes du vol (Glasses 1..N)
        ...flightProposal.steps.map((step) => _buildFlightStepCard(step, isFr)),
      ],
    );
  }

  Widget _buildFlightColorChip(FlightWineColor color, String label) {
    final isSelected = _selectedFlightColor == color;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 11.5, color: isSelected ? Colors.white : Colors.white70)),
      selected: isSelected,
      selectedColor: const Color(0xFF8B1E3F),
      backgroundColor: Colors.black26,
      side: BorderSide(color: isSelected ? const Color(0xFFD4AF37) : Colors.white12),
      onSelected: (_) => setState(() => _selectedFlightColor = color),
    );
  }

  Widget _buildFlightStepCard(FlightGlassStep step, bool isFr) {
    final wine = step.wine;
    final priceStr = wine.primaryGlassPrice != null
        ? '${wine.formaterPrix(wine.primaryGlassPrice!)} / ${trSi(isFr, 'verre', 'glass')}'
        : (wine.bottlePrice != null
            ? '${wine.formaterPrix(wine.bottlePrice!)} / ${wine.contenanceAffichee ?? trSi(isFr, 'bout.', 'btl')}'
            : '');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1728),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: const Color(0xFF8B1E3F),
                child: Text(
                  '${step.stepIndex}',
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.stepTitle,
                      style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      wine.name,
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              if (priceStr.isNotEmpty)
                Text(
                  priceStr,
                  style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${wine.appellation ?? wine.region ?? ""} • ${wine.vintage ?? "NV"}',
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('🎯', style: TextStyle(fontSize: 12)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    step.tastingNotesSummary,
                    style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.3),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 3 : ACCORDS METS & VINS DU RESTAURANT
  // ==========================================
  Widget _buildFoodMatchTab(bool isFr, ScannedMenu menu) {
    // Calculer les accords en fonction du plat ou de la catégorie sélectionnée
    // Un plat saisi (« Fondue savoyarde », « Scottish beef fillet ») prime sur la pastille sélectionnée
    // et bénéficie du moteur culinaire unifié (3 042 plats + modificateurs).
    final saisiePlat = _dishSearchCtrl.text.trim();
    final depuisMoteurUnifie = saisiePlat.isNotEmpty
        ? FoodPairingEngine.meilleursVinsPourPlat(menu.wines, saisiePlat, isFr: isFr)
        : const <AccordMetVin>[];
    final categorie = FoodPairingEngine.categorieDuPlat(saisiePlat) ?? _selectedDishCategory;
    final matchedWines = depuisMoteurUnifie.isNotEmpty
        ? depuisMoteurUnifie
        : FoodPairingEngine.meilleursVins(menu.wines, categorie, isFr: isFr);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // En-tête
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF2C192E), Color(0xFF140C1A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('🍽️', style: TextStyle(fontSize: 28)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trSi(isFr, 'Accords Mets & Vins', 'Food & Wine Pairings'),
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          _cave
                              ? trSi(isFr, 'Trouvez la bouteille de la cave qui ira le mieux avec votre plat', 'Find the bottle in the cellar that best suits your dish')
                              : trSi(isFr, 'Trouvez la bouteille idéale de cette carte pour accompagner votre plat', 'Find the ideal bottle on this menu to accompany your dish'),
                          style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Champ texte libre pour le plat
              TextField(
                controller: _dishSearchCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  hintText: trSi(isFr, 'Quel plat mangez-vous ? (ex: Côte de bœuf, Saumon, Risotto)', 'What are you eating? (e.g., Steak, Salmon, Risotto)'),
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon: const Icon(Icons.restaurant_menu_rounded, color: Color(0xFFD4AF37), size: 20),
                  suffixIcon: _dishSearchCtrl.text.isNotEmpty
                      ? IconButton(tooltip: tr('Effacer', 'Clear'), 
                          icon: const Icon(Icons.clear, color: Colors.white54, size: 18),
                          onPressed: () {
                            _dishSearchCtrl.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.black26,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),

              // Catégories rapides
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildDishCategoryChip('viande', trSi(isFr, '🥩 Viande Rouge', '🥩 Red Meat')),
                    const SizedBox(width: 8),
                    _buildDishCategoryChip('poisson', trSi(isFr, '🐟 Poisson & Crustacés', '🐟 Fish & Shellfish')),
                    const SizedBox(width: 8),
                    _buildDishCategoryChip('volaille', trSi(isFr, '🍗 Volaille', '🍗 Poultry')),
                    const SizedBox(width: 8),
                    _buildDishCategoryChip('fromage', trSi(isFr, '🧀 Fromages', '🧀 Cheese')),
                    const SizedBox(width: 8),
                    _buildDishCategoryChip('pates', trSi(isFr, '🍝 Pâtes & Risotto', '🍝 Pasta & Risotto')),
                    const SizedBox(width: 8),
                    _buildDishCategoryChip('dessert', trSi(isFr, '🍰 Desserts', '🍰 Desserts')),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        TitreDuClassement(isFr: isFr, pourUnPlat: true),
        const SizedBox(height: 10),

        if (matchedWines.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                  _cave
                      ? trSi(isFr, 'Aucun vin de la cave ne va avec ce plat.', 'No wine in the cellar suits this dish.')
                      : trSi(isFr, 'Aucun vin adapté trouvé sur cette carte.', 'No suitable wine on this list.'),
                  style: const TextStyle(color: Colors.white54)),
            ),
          )
        else
          ...matchedWines.map((pair) => _buildFoodMatchCard(pair, isFr)),
      ],
    );
  }

  Widget _buildDishCategoryChip(String category, String label) {
    final isSelected = _selectedDishCategory == category;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 11.5, color: isSelected ? Colors.white : Colors.white70)),
      selected: isSelected,
      selectedColor: const Color(0xFF8B1E3F),
      backgroundColor: Colors.black26,
      side: BorderSide(color: isSelected ? const Color(0xFFD4AF37) : Colors.white12),
      onSelected: (_) {
        AppLogger.info('USAGE', 'accords_mets_vins');
        setState(() => _selectedDishCategory = category);
      },
    );
  }

  Widget _buildFoodMatchCard(AccordMetVin pair, bool isFr) {
    final wine = pair.vin;
    final priceStr = wine.bottlePrice != null ? wine.formaterPrix(wine.bottlePrice!) : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1728),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(wine.name, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(
                      '${wine.wineType} • ${wine.appellation ?? wine.region ?? ""} • ${wine.vintage ?? "NV"}',
                      style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4AF37).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFD4AF37), width: 0.8),
                ),
                child: Text(
                  trSi(isFr, '{v1}% Accord', '{v1}% match', {'v1': pair.score.toStringAsFixed(0)}),
                  style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              if (priceStr.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(priceStr, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('💡', style: TextStyle(fontSize: 12)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(pair.raison, style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.3)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
