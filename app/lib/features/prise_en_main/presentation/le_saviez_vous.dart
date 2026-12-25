import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/navigator_keys.dart';
import '../../config/version_disponible.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../feedback/data/shake_feedback_service.dart';
import '../data/preferences_de_prise_en_main.dart';
import '../../../shared/widgets/projecteur.dart';
import '../../cellar/presentation/cellar_export_dialog.dart';
import '../domain/astuces.dart';
import '../domain/usage_de_l_app.dart';
import 'question_d_usage.dart';
import '../../auth/data/palais_distant.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/presentation/palais_de_depart_sheet.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/cellar_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cibles_du_projecteur.dart';
import 'guide_de_prise_en_main.dart';

/// « Le saviez-vous ? » (R10) : à l'ouverture de l'app, une fonction expliquée en deux
/// phrases, avec « Me montrer ». Coupée d'un geste (« Ne plus afficher »), réactivable dans
/// Profil → Réglages.
class LeSaviezVous {
  static Future<void> montrer(BuildContext context, Astuce astuce) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (c) => _Feuille(astuce: astuce, parent: context),
      );

  /// « Me montrer » montre la chose (V2.5 · E6) : l'apogée sur une cave de démonstration ;
  /// ailleurs, l'élément dont parle l'astuce, sous un projecteur. Le 16/10, « Me montrer »
  /// ouvrait seulement l'onglet, et la personne cherchait seule.
  static Future<void> montrerLaChose(BuildContext context, Astuce astuce) async {
    final (cible, legende) = switch (astuce.id) {
      'a_prix_egal' => (
          CiblesDuProjecteur.scannerLaCarte,
          tr('Photographiez la carte du restaurant : quand deux vins ont le même prix, ⚖️ vous dit lequel prendre.',
              'Take a photo of the wine list: when two wines cost the same, ⚖️ tells you which one to pick.'),
        ),
      'table' => (
          CiblesDuProjecteur.scannerLaCarte,
          tr('Scannez la carte, puis « Inviter sur la carte » : chacun vote sur son téléphone, même sans l\'app.',
              'Scan the list, then “Invite to this list”: everyone votes on their own phone, even without the app.'),
        ),
      'vin_dehors' => (
          CiblesDuProjecteur.vinBuDehors,
          tr('Photographiez la bouteille bue ailleurs, puis « Je le déguste » : elle entre dans votre journal, sans toucher à votre cave.',
              'Take a photo of the bottle you had elsewhere, then “I\'m tasting it”: it goes into your journal, without touching your cellar.'),
        ),
      'recherche' => (
          CiblesDuProjecteur.chercherUnVin,
          tr('Tapez un vin, un domaine, une appellation ou un cépage : votre cave et votre journal répondent d\'abord.',
              'Type a wine, an estate, an appellation or a grape: your cellar and your journal answer first.'),
        ),
      'plat' => (
          CiblesDuProjecteur.platALaMaison,
          tr('Dites ce que vous cuisinez : Chatmelier choisit parmi vos propres bouteilles.',
              'Say what you\'re cooking: Chatmelier picks from your own bottles.'),
        ),
      'palais' => (
          CiblesDuProjecteur.courbesDeGout,
          tr('Vos courbes de goût : plus c\'est haut, plus vous aimez. Chaque vin noté les précise ; touchez-les pour les voir en grand.',
              'Your taste curves: the higher, the more you like it. Every wine you rate sharpens them; tap them to see them full size.'),
        ),
      _ => (null, ''),
    };
    switch (astuce.id) {
      case 'jauge':
        context.push('/demo/apogee');
      case 'export':
        // La chose elle-même : la fenêtre d'export de la cave.
        context.go('/profile');
        final racine = rootNavigatorKey.currentContext;
        if (racine != null && racine.mounted) await CellarExportDialog.show(racine, tr('Ma cave', 'My cellar'));
      default:
        aller(context, astuce.destination);
        final racine = rootNavigatorKey.currentContext;
        if (cible == null || racine == null) return;
        try {
          await Projecteur.eclairer(racine, cible, legende);
        } catch (e) {
          AppLogger.warning('PRISE_EN_MAIN', 'Projecteur de « ${astuce.id} » impossible : $e');
        }
    }
  }

  /// Où « Me montrer » emmène.
  static void aller(BuildContext context, Destination d) {
    switch (d) {
      case Destination.cave:
        context.go('/');
      case Destination.ceSoir:
        context.go('/ce-soir');
      case Destination.journal:
        context.go('/journal');
      case Destination.profil:
        context.go('/profile');
      case Destination.sommelier:
        context.push('/chat');
      case Destination.secouer:
        ShakeFeedbackService.instance.triggerFeedback(context);
    }
  }
}

class _Feuille extends StatelessWidget {
  final Astuce astuce;
  final BuildContext parent;
  const _Feuille({required this.astuce, required this.parent});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('💡 Le saviez-vous ?', '💡 Did you know?'),
                style: theme.textTheme.labelLarge?.copyWith(color: const Color(0xFFB8860B), fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text('${astuce.emoji} ${astuce.titre.texte}',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(astuce.texte.texte, style: theme.textTheme.bodyLarge?.copyWith(height: 1.4)),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Plus tard', 'Later'))),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                  onPressed: () {
                    Navigator.pop(context);
                    if (parent.mounted) LeSaviezVous.montrerLaChose(parent, astuce);
                  },
                  child: Text(tr('Me montrer', 'Show me')),
                ),
              ],
            ),
            const Divider(height: 20),
            TextButton.icon(
              icon: const Icon(Icons.notifications_off_outlined, size: 18),
              label: Text(tr('Ne plus afficher ces astuces', 'Don\'t show these tips again')),
              onPressed: () async {
                final messenger = ScaffoldMessenger.maybeOf(parent);
                await PreferencesDePriseEnMain.activerLesAstuces(false);
                if (context.mounted) Navigator.pop(context);
                messenger?.showSnackBar(SnackBar(
                  content: Text(tr('Astuces coupées. Profil → Réglages pour les remettre.',
                      'Tips turned off. Profile → Settings to bring them back.')),
                ));
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Le coordinateur des premières minutes (03/12), monté avec les onglets — donc seulement après l'âge, la
/// connexion et le prénom (`PorteDuNom` ne monte plus rien derrière son écran). Une fenêtre après l'autre,
/// jamais deux à la fois :
///
/// 1. un compte neuf (palais vierge) : la question d'usage, puis le palais de départ ;
/// 2. l'écran d'arrivée : la cave, ou « Ce soir » pour qui vient surtout au restaurant et pour une cave vide ;
/// 3. le guide, la première fois sur ce téléphone (sur l'app installée) ;
/// 4. les autres jours : une nouvelle version s'il y en a une, sinon une astuce.
///
/// Rien ne s'ouvre par-dessus un scan, une invitation ou une autre fenêtre : arrivé par un lien, on remet à
/// un prochain lancement, sans rien marquer comme fait.
class PriseEnMainAuDemarrage extends ConsumerStatefulWidget {
  final Widget child;
  const PriseEnMainAuDemarrage({super.key, required this.child});

  /// Les essais l'allument à la main (il dort sous `flutter test`).
  @visibleForTesting
  static bool actifDansLesEssais = false;

  /// L'essai repart d'un lancement neuf.
  @visibleForTesting
  static void oublierCeLancement() {
    _PriseEnMainAuDemarrageState._faitCeLancement = false;
    _PriseEnMainAuDemarrageState._accueilsDecides.clear();
    _PriseEnMainAuDemarrageState._comptesAccueillis.clear();
  }

  @override
  ConsumerState<PriseEnMainAuDemarrage> createState() => _PriseEnMainAuDemarrageState();
}

class _PriseEnMainAuDemarrageState extends ConsumerState<PriseEnMainAuDemarrage> {
  static bool _faitCeLancement = false;

  /// L'écran d'arrivée se décide une fois par lancement et par compte (03/12) : qui revient exprès sur
  /// l'onglet Cave y reste ; un autre compte sur ce téléphone a le sien.
  static final _accueilsDecides = <String>{};

  /// Les comptes déjà accueillis pendant ce lancement (un autre compte sur le même téléphone l'est à son tour).
  static final _comptesAccueillis = <String>{};

  static const _onglets = {'/', '/ce-soir', '/journal', '/profile'};

  static bool get _sousLesEssais {
    if (kIsWeb) return false;
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  static bool get _endormi => _sousLesEssais && !PriseEnMainAuDemarrage.actifDansLesEssais;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _verifier());
  }

  bool get _rienDOuvert =>
      !(rootNavigatorKey.currentState?.canPop() ?? false) && !(shellNavigatorKey.currentState?.canPop() ?? false);

  String? get _emplacement {
    try {
      return GoRouter.of(context).routerDelegate.currentConfiguration.uri.path;
    } catch (_) {
      return null;
    }
  }

  bool get _surUnOnglet => _onglets.contains(_emplacement);

  bool get _libre => mounted && _rienDOuvert && _surUnOnglet;

  Future<void> _verifier() async {
    if (_endormi) return;
    final accueil = await _premieresMinutes();
    await _arriver(accueil.usage);
    // Le guide, la question de l'âge mise à part, vit sur l'app installée : le web sert surtout les invités.
    if (kIsWeb || _faitCeLancement) return;
    _faitCeLancement = true;
    if (!await PreferencesDePriseEnMain.guideVu()) {
      if (accueil.fenetres) await _laisserSeFermer();
      if (mounted && _libre) await GuideDePriseEnMain.ouvrir(context);
      return; // le jour du guide, pas d'astuce
    }
    if (accueil.fenetres) return; // une question, un palais : assez pour aujourd'hui
    final disponible = await _versionDisponible();
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted || !_libre) return;
    // Une nouvelle version passe avant l'astuce, même quand les astuces sont coupées.
    if (await PropositionDeMiseAJour.montrerSiBesoin(context, disponible)) return;
    if (!await PreferencesDePriseEnMain.astucesActives() || !await PreferencesDePriseEnMain.astuceDue()) return;
    if (!_libre) return;
    final astuce = await PreferencesDePriseEnMain.prochaineAstuce();
    if (mounted && _libre) await LeSaviezVous.montrer(context, astuce);
  }

  /// Le temps qu'une feuille finisse de descendre : la suivante ne la chevauche pas.
  Future<void> _laisserSeFermer() => Future<void>.delayed(const Duration(milliseconds: 400));

  /// Un compte neuf : la question d'usage, puis le palais de départ. Rend l'usage connu, et si une fenêtre
  /// s'est ouverte.
  Future<({UsageDeLApp? usage, bool fenetres})> _premieresMinutes() async {
    UsageDeLApp? usage;
    var fenetres = false;
    try {
      final moi = ref.read(currentUserProvider);
      final prefs = await SharedPreferences.getInstance();
      usage = UsageDeLApp.lire(prefs);
      if (moi == null || moi.isAnonymous || _comptesAccueillis.contains(moi.id)) return (usage: usage, fenetres: false);
      final palaisPropose = prefs.getBool(PalaisDeDepartSheet.cleDejaPropose) ?? false;
      // Le palais déjà proposé : rien à demander, pas même la question d'usage — qui avait l'app avant la 1.19
      // n'est pas un nouveau venu (03/12).
      if (palaisPropose) {
        _comptesAccueillis.add(moi.id);
        return (usage: usage, fenetres: false);
      }
      final guideVu = await PreferencesDePriseEnMain.guideVu();
      // Arrivé par un lien (une invitation, une table) : on ne passe pas devant ; un autre lancement.
      if (!_libre) return (usage: usage, fenetres: false);
      // Un nouveau téléphone : le palais du compte revient d'abord du serveur (quatre secondes au plus), sinon
      // un habitué paraîtrait vierge et se verrait reposer ses questions (03/12).
      try {
        await PalaisDistant.recuperer().timeout(const Duration(seconds: 4));
      } catch (_) {}
      if (!mounted) return (usage: usage, fenetres: false);
      final palais = await ref.read(tasteProfileServiceProvider).getPrimaryProfile().timeout(const Duration(seconds: 8));
      _comptesAccueillis.add(moi.id);
      final vierge = PalaisDeDepartSheet.estVierge(palais);
      if (!vierge) {
        // Un palais qui a déjà vécu : rien à demander, jamais.
        if (!palaisPropose) await prefs.setBool(PalaisDeDepartSheet.cleDejaPropose, true);
        return (usage: usage, fenetres: false);
      }
      if (usage == null && !guideVu && mounted && _libre) {
        usage = await QuestionDUsage.poser(context);
        await UsageDeLApp.retenir(prefs, usage);
        ref.invalidate(usageDeLAppProvider);
        AppLogger.info('USAGE', 'usage_${usage.code}');
        fenetres = true;
        await _laisserSeFermer();
      }
      if (mounted && _rienDOuvert) {
        await PalaisDeDepartSheet.montrer(context);
        fenetres = true;
      }
    } catch (e) {
      // Hors ligne, palais illisible : rien n'est marqué, on reposera la question un autre jour.
      AppLogger.info('PRISE_EN_MAIN', 'Premières minutes remises : $e');
    }
    return (usage: usage, fenetres: fenetres);
  }

  /// L'écran d'arrivée, une fois par lancement et seulement depuis l'accueil (la cave) : qui vient surtout
  /// au restaurant arrive sur « Ce soir » ; une cave vide aussi (V2.3 · E1), sauf pour qui a dit avoir une
  /// cave — elle l'attend, avec « Scanner ma première bouteille ».
  Future<void> _arriver(UsageDeLApp? usage) async {
    if (!_accueilsDecides.add(ref.read(currentUserProvider)?.id ?? '')) return;
    if (!mounted || _emplacement != '/' || usage == UsageDeLApp.cave) return;
    try {
      if (usage != UsageDeLApp.dehors) {
        final id = ref.read(currentCellarIdProvider);
        final bouteilles = await ref.read(bottlesProvider(id).future).timeout(const Duration(seconds: 5));
        if (bouteilles.isNotEmpty) return;
      }
      if (mounted && _emplacement == '/') GoRouter.of(context).go('/ce-soir');
    } catch (_) {
      // Hors ligne, cave illisible : on reste sur la cave.
    }
  }

  /// La version proposée, sans attendre plus de huit secondes : hors ligne, l'astuce passe.
  Future<VersionDisponible?> _versionDisponible() async {
    try {
      return await ref.read(versionDisponibleProvider.future).timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Profil → Réglages : revoir le guide, et couper ou remettre les astuces.
class ReglagesDePriseEnMain extends StatefulWidget {
  const ReglagesDePriseEnMain({super.key});

  @override
  State<ReglagesDePriseEnMain> createState() => _ReglagesDePriseEnMainState();
}

class _ReglagesDePriseEnMainState extends State<ReglagesDePriseEnMain> {
  bool? _astuces;

  @override
  void initState() {
    super.initState();
    PreferencesDePriseEnMain.astucesActives().then((v) {
      if (mounted) setState(() => _astuces = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.school_outlined, color: Color(0xFF8B1E3F)),
          title: Text(tr('Revoir la prise en main', 'See the walkthrough again'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(tr('Une minute, sur de fausses bouteilles', 'One minute, on pretend bottles'),
              style: const TextStyle(fontSize: 12)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => GuideDePriseEnMain.ouvrir(context),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.lightbulb_outline, color: Color(0xFFD4AF37)),
          title: Text(tr('« Le saviez-vous ? » à l\'ouverture', '“Did you know?” when opening'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(tr('Une astuce sur une fonction de l\'app, à chaque lancement',
              'A tip about one feature of the app, each time it starts'), style: const TextStyle(fontSize: 12)),
          value: _astuces ?? true,
          onChanged: _astuces == null
              ? null
              : (v) {
                  setState(() => _astuces = v);
                  PreferencesDePriseEnMain.activerLesAstuces(v);
                },
        ),
      ],
    );
  }
}
