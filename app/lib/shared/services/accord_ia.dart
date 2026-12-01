import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/navigator_keys.dart';
import '../utils/app_logger.dart';
import '../utils/langue.dart';
import '../widgets/accord_des_conditions.dart';

/// L'accord de la personne, avant que quoi que ce soit parte à une IA tierce (01/12).
///
/// App Store, règle 5.1.2(i) : dire dans l'app ce qui part, à qui, et obtenir un accord explicite
/// **avant** le premier envoi ; un lien vers la page de confidentialité ne suffit pas. Demandé au
/// premier geste qui en a besoin, sur iPhone seulement : ailleurs, [obtenir] répond toujours oui. Il
/// vaut pour un compte sur ce téléphone, et se retire dans Profil → Compte.
class AccordIa {
  AccordIa._();

  static bool get requis => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Ce qu'on dit quand l'accord manque : rien n'est parti.
  static String get refus => tr('Chatmelier n\'envoie rien à l\'IA sans votre accord. Vous pouvez le donner dans Profil → Compte.',
      'Chatmelier sends nothing to the AI without your permission. You can give it in Profile → Account.');

  /// Change quand l'accord est donné ou retiré : le réglage du profil se met à jour.
  static final ValueNotifier<int> changements = ValueNotifier(0);

  @visibleForTesting
  static String? Function() compteCourant = _compteDeLaSession;

  static String? _compteDeLaSession() {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  static String get _cle => 'accord_ia_v1:${compteCourant() ?? 'appareil'}';

  static Future<bool> donne() async {
    if (!requis) return true;
    return (await SharedPreferences.getInstance()).getBool(_cle) == true;
  }

  static Future<bool>? _enCours;

  /// L'accord, demandé s'il manque. Un travail que personne n'attend ([enFond] : une
  /// synchronisation, la traduction d'une fiche) ne pose jamais la question : il s'abstient.
  static Future<bool> obtenir({bool enFond = false}) async {
    if (!requis || await donne()) return true;
    if (enFond) return false;
    // Les pages d'une carte partent ensemble : une seule question pour toutes.
    return _enCours ??= demander().whenComplete(() => _enCours = null);
  }

  static Future<bool> demander() async {
    final contexte = rootNavigatorKey.currentContext;
    if (contexte == null || !contexte.mounted) return false;
    final reponse = Completer<bool>();
    unawaited(showDialog<void>(context: contexte, barrierDismissible: false, builder: (_) => _DemandeDAccord(reponse)));
    final oui = await reponse.future;
    AppLogger.info('ACCORD_IA', oui ? 'Donné' : 'Remis à plus tard');
    if (oui) await _noter(true);
    return oui;
  }

  static Future<void> retirer() async {
    AppLogger.info('ACCORD_IA', 'Retiré');
    await _noter(false);
  }

  static Future<void> _noter(bool oui) async {
    final prefs = await SharedPreferences.getInstance();
    oui ? await prefs.setBool(_cle, true) : await prefs.remove(_cle);
    changements.value++;
  }
}

class _DemandeDAccord extends StatefulWidget {
  final Completer<bool> reponse;

  const _DemandeDAccord(this.reponse);

  @override
  State<_DemandeDAccord> createState() => _DemandeDAccordState();
}

class _DemandeDAccordState extends State<_DemandeDAccord> {
  void _repondre(bool oui) {
    if (!widget.reponse.isCompleted) widget.reponse.complete(oui);
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    // Retirée de l'écran sans réponse (déconnexion…) : c'est non, et personne n'attend plus.
    if (!widget.reponse.isCompleted) widget.reponse.complete(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    Widget point(String texte) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [const Text('•  '), Expanded(child: Text(texte))],
          ),
        );
    return AlertDialog(
      scrollable: true,
      icon: Icon(Icons.auto_awesome, color: couleurs.primary),
      title: Text(
        tr('Le sommelier est une intelligence artificielle', 'The sommelier is an artificial intelligence'),
        textAlign: TextAlign.center,
      ),
      content: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 14, height: 1.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr(
                'Pour lire une étiquette ou une carte et répondre à vos questions, Chatmelier envoie à Google, dont il utilise l\'IA (Gemini) :',
                'To read a label or a wine list and answer your questions, Chatmelier sends to Google, whose AI (Gemini) it uses:')),
            point(tr('vos photos d\'étiquettes, de cartes (avec le nom des lieux proches) et de meubles à vin ;',
                'your photos of labels, wine lists (with the names of nearby places) and wine racks;')),
            point(tr('vos questions, et ce que vous tapez, dictez ou importez sur vos vins ;',
                'your questions, and what you type, dictate or import about your wines;')),
            point(tr('pour y répondre : votre palais, votre cave, vos dernières dégustations avec les prénoms que vous y notez, et les goûts de vos amis.',
                'to answer them: your palate, your cellar, your latest tastings with the first names you note in them, and your friends\' tastes.')),
            const SizedBox(height: 10),
            Text(tr(
                'Google s\'en sert pour répondre, pas pour améliorer ses produits. Sans votre accord, rien ne part : la cave, le journal et la carte des goûts marchent quand même.',
                'Google uses it to answer, not to improve its products. Without your permission, nothing is sent: the cellar, the journal and the taste map still work.')),
            const SizedBox(height: 10),
            Text(tr('Vous pourrez changer d\'avis dans Profil → Compte.', 'You can change your mind in Profile → Account.')),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => unawaited(
                    launchUrl(Uri.parse(AccordDesConditions.confidentialite), mode: LaunchMode.externalApplication)),
                child: Text(tr('Politique de confidentialité', 'Privacy Policy')),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _repondre(false),
          child: Text(tr('Pas maintenant', 'Not now')),
        ),
        FilledButton(
          onPressed: () => _repondre(true),
          child: Text(tr('J\'accepte', 'I agree')),
        ),
      ],
    );
  }
}

/// Dans Profil → Compte : l'accord, qu'on donne ou qu'on retire là. Rien où il n'est pas demandé.
class ReglageDeLAccordIa extends StatefulWidget {
  const ReglageDeLAccordIa({super.key});

  @override
  State<ReglageDeLAccordIa> createState() => _ReglageDeLAccordIaState();
}

class _ReglageDeLAccordIaState extends State<ReglageDeLAccordIa> {
  bool? _donne;

  @override
  void initState() {
    super.initState();
    AccordIa.changements.addListener(_relire);
    _relire();
  }

  @override
  void dispose() {
    AccordIa.changements.removeListener(_relire);
    super.dispose();
  }

  Future<void> _relire() async {
    if (!AccordIa.requis) return;
    final donne = await AccordIa.donne();
    if (mounted) setState(() => _donne = donne);
  }

  @override
  Widget build(BuildContext context) {
    final donne = _donne;
    if (!AccordIa.requis || donne == null) return const SizedBox.shrink();
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.auto_awesome, color: Color(0xFF8B1E3F)),
      title: Text(tr('Le sommelier par IA (Google Gemini)', 'The AI sommelier (Google Gemini)'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      subtitle: Text(
          donne
              ? tr('Vos photos de vins et vos questions lui sont envoyées', 'Your wine photos and questions are sent to it')
              : tr('Rien ne lui est envoyé', 'Nothing is sent to it'),
          style: const TextStyle(fontSize: 12)),
      value: donne,
      onChanged: (v) => unawaited(v ? AccordIa.demander() : AccordIa.retirer()),
    );
  }
}
