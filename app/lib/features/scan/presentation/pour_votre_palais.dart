import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../cellar/domain/wine.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import 'est_ce_pour_moi.dart';

/// « Pour votre palais : 82 % » sur la fiche d'une bouteille de la cave (retour du 08/12), et au toucher,
/// ses raisons. Le même calcul que devant le rayon (`EstCePourMoi.juger`) : un seul pourcentage partout.
/// Un palais trop vide, un spiritueux : rien n'est affiché — la fiche ne fait pas la leçon.
class PourVotrePalais extends ConsumerWidget {
  final Wine vin;

  const PourVotrePalais({super.key, required this.vin});

  static const _or = Color(0xFFD4AF37);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palais = ref.watch(tasteProfilesListProvider).valueOrNull?.where((p) => p.isPrimary).firstOrNull;
    final e = EstCePourMoi.juger(vin, palais, modeleV3: ref.watch(modelePalaisV3Provider));
    if (e == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final couleur = _couleur(context, e.score);
    final raison = e.raisons.firstOrNull?.phrase;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('pour-votre-palais'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _montrerLesRaisons(context, e),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: _or.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _or.withValues(alpha: 0.6), width: 1.2),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        label: tr('Pour votre palais : {p} %', 'For your palate: {p}%', {'p': e.score.round()}),
                        excludeSemantics: true,
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: tr('Pour votre palais : ', 'For your palate: ')),
                            TextSpan(
                              text: tr('{p} %', '{p}%', {'p': e.score.round()}),
                              style: TextStyle(color: couleur, fontWeight: FontWeight.w900),
                            ),
                          ]),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        raison == null ? ExplicationDuScore.verdict(e.score) : '${ExplicationDuScore.verdict(e.score)} — $raison',
                        style: theme.textTheme.bodyMedium?.copyWith(height: 1.3),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Color _couleur(BuildContext context, double score) => accentLisible(
        context,
        score >= ExplicationDuScore.seuilTaillePourVous
            ? const Color(0xFF2E7D32)
            : score >= 65
                ? _or
                : const Color(0xFFE65100),
      );

  static String _points(double p) => p % 1 == 0 ? '${p.toInt()}' : p.toStringAsFixed(1);

  /// Les raisons, chacune avec ce qu'elle pèse : le pourcentage en est la somme.
  static Future<void> _montrerLesRaisons(BuildContext context, ExplicationDuScore e) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) {
          final theme = Theme.of(ctx);
          final isDark = theme.brightness == Brightness.dark;
          final gris = isDark ? Colors.white60 : Colors.black54;
          final vert = isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
          final rouge = isDark ? const Color(0xFFEF9A9A) : const Color(0xFFC62828);
          return SafeArea(
            child: SingleChildScrollView(
              key: const ValueKey('raisons-du-palais'),
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Pour votre palais : {p} %', 'For your palate: {p}%', {'p': e.score.round()}),
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: _couleur(ctx, e.score)),
                  ),
                  Text(ExplicationDuScore.verdict(e.score), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 12),
                  for (final r in e.raisons)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            r.points >= 2
                                ? Icons.arrow_upward_rounded
                                : (r.points <= -2 ? Icons.arrow_downward_rounded : Icons.remove_rounded),
                            size: 17,
                            color: r.points >= 2 ? vert : (r.points <= -2 ? rouge : gris),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(r.phrase, style: const TextStyle(fontSize: 13.5, height: 1.3))),
                          const SizedBox(width: 8),
                          Text(
                            '${r.points > 0 ? '+' : '−'}${_points(r.points.abs())}',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: gris),
                          ),
                        ],
                      ),
                    ),
                  // La règle des 70 % n'est dite que si la somme la vérifie (le modèle V3 a sa propre base).
                  if ((ExplicationDuScore.depart + e.raisons.fold(0.0, (a, r) => a + r.points) - e.brut).abs() < 0.5)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      tr('Chaque vin part de 70 % ; ces raisons l\'en rapprochent ou l\'en éloignent.',
                          'Every wine starts at 70%; these reasons move it up or down.'),
                      style: TextStyle(fontSize: 11.5, color: gris, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
}
