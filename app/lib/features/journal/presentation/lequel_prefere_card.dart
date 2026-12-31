import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/tasting_comparisons_repository.dart';
import '../../auth/domain/v3/question_de_preference.dart';
import '../../cellar/domain/wine.dart';
import 'journal_screen.dart' show mesDegustationsProvider;

/// « Lequel avez-vous préféré ? », à la fin d'une dégustation (31/12). Un geste, facultatif ; rien ne s'affiche quand la
/// réponse n'apprendrait rien ([QuestionDePreference]).
class LequelPrefereCard extends ConsumerStatefulWidget {
  final Wine vin;
  final double note;
  final String? idDegustation;

  const LequelPrefereCard({super.key, required this.vin, required this.note, this.idDegustation});

  /// Les paires déjà demandées sur ce téléphone, réponse ou non.
  static const clePaires = 'chatmelier_preferences_demandees_v1';
  static const _maxPaires = 200;

  @override
  ConsumerState<LequelPrefereCard> createState() => _LequelPrefereCardState();
}

class _LequelPrefereCardState extends ConsumerState<LequelPrefereCard> {
  QuestionDePreference? _question;
  bool _repondu = false;

  @override
  void initState() {
    super.initState();
    unawaited(_chercher());
  }

  Future<void> _chercher() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final journal = await ref.read(mesDegustationsProvider.future);
      if (!mounted) return;
      final question = QuestionDePreference.trouver(
        vin: widget.vin,
        note: widget.note,
        journal: journal,
        moi: ref.read(monIdentifiantProvider),
        idDegustation: widget.idDegustation,
        dejaDemandees: {...?prefs.getStringList(LequelPrefereCard.clePaires)},
      );
      if (question != null) setState(() => _question = question);
    } catch (e) {
      AppLogger.warning('PALAIS_V3', 'Question de préférence non posée : $e');
    }
  }

  /// [prefereCeVin] nul : « Autant l'un que l'autre ». Rien n'est appris, et la paire n'est plus demandée.
  Future<void> _repondre(bool? prefereCeVin) async {
    final question = _question;
    if (question == null || _repondu) return;
    setState(() => _repondu = true);
    final conteneur = ProviderScope.containerOf(context, listen: false);
    try {
      final prefs = await SharedPreferences.getInstance();
      final vues = [...?prefs.getStringList(LequelPrefereCard.clePaires), question.cle];
      await prefs.setStringList(LequelPrefereCard.clePaires,
          vues.length > LequelPrefereCard._maxPaires ? vues.sublist(vues.length - LequelPrefereCard._maxPaires) : vues);
      if (prefereCeVin == null) return;
      await conteneur.read(tastingComparisonsRepositoryProvider).enregistrer(question.reponse(prefereCeVin: prefereCeVin));
      conteneur.invalidate(tastingComparisonsProvider);
      Usage.trace('lequel_prefere');
    } catch (e) {
      AppLogger.warning('PALAIS_V3', 'Préférence non enregistrée : $e');
    }
  }

  static String _nom(String nom, int? millesime) => (millesime ?? 0) > 0 && !nom.contains('$millesime') ? '$nom $millesime' : nom;

  @override
  Widget build(BuildContext context) {
    final question = _question;
    if (question == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    const or = Color(0xFFD4AF37);
    final bordeaux = accentLisible(context, const Color(0xFF8B1E3F));

    Widget choix(String cle, String nom, bool ceVin) => SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            key: ValueKey(cle),
            style: OutlinedButton.styleFrom(
              foregroundColor: bordeaux,
              side: BorderSide(color: bordeaux.withValues(alpha: 0.5)),
              minimumSize: const Size.fromHeight(48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => unawaited(_repondre(ceVin)),
            child: Text(nom, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        key: const ValueKey('carte-lequel-prefere'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: or.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: or.withValues(alpha: 0.5)),
        ),
        child: _repondu
            ? Text(tr('C\'est noté.', 'Got it.'), style: theme.textTheme.bodyMedium)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Lequel avez-vous préféré ?', 'Which one did you prefer?'),
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    tr('Vous avez noté ces deux vins presque pareil. Votre choix précise votre palais.',
                        'You rated these two wines almost the same. Your choice sharpens your palate.'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  choix('prefere-ce-vin', _nom(widget.vin.name, widget.vin.vintage), true),
                  const SizedBox(height: 8),
                  choix('prefere-l-autre', _nom(question.autre.wineName ?? tr('L\'autre vin', 'The other wine'), question.autre.vintage), false),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton(
                      key: const ValueKey('prefere-autant'),
                      style: TextButton.styleFrom(foregroundColor: bordeaux),
                      onPressed: () => unawaited(_repondre(null)),
                      child: Text(tr('Autant l\'un que l\'autre', 'Both the same')),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
