import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/domain/v3/modele_palais_v3.dart';
import '../../auth/presentation/palais_de_depart_sheet.dart';
import '../../cellar/domain/type_de_vin.dart';
import '../../cellar/domain/wine.dart';
import '../../menu_scan/domain/carte_de_la_cave.dart';
import '../../menu_scan/domain/explication_du_score.dart';

/// « Est-ce pour moi ? » (03/12) : devant le rayon ou chez le caviste, l'étiquette lue, la réponse
/// d'abord — « Pour votre palais : 82 % » et sa raison principale —, puis trois sorties limpides.
///
/// Le pourcentage est celui d'un vin de la carte au restaurant (`ExplicationDuScore`), sur le profil que la
/// cave estime au vin : le même calcul partout. Un palais encore trop vide ne fait pas deviner un accord :
/// on le dit, et on propose de le dessiner.
class EstCePourMoi extends ConsumerWidget {
  final Wine vin;
  final VoidCallback? onAjouter;
  final VoidCallback onBoire;
  final VoidCallback onFermer;

  /// La description (cépages, élevage) encore en route (11/12) : l'avis est jugé sur l'étiquette seule, et
  /// peut changer quand elle arrive — on le dit.
  final bool provisoire;

  const EstCePourMoi({
    super.key,
    required this.vin,
    required this.onAjouter,
    required this.onBoire,
    required this.onFermer,
    this.provisoire = false,
  });

  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFD4AF37);

  /// Le pourcentage et ses raisons pour [vin], nul si le palais ne suffit pas pour juger.
  /// Un spiritueux (whisky, gin, rhum, cognac…) n'a pas de pourcentage (03/12) : le palais du vin ne dit
  /// rien de lui, et « 70 % » serait inventé.
  static ExplicationDuScore? juger(Wine vin, TasteProfile? palais, {ModelePalaisV3? modeleV3}) {
    if (modeleV3 != null && modeleV3.aDesSignauxV3) {
      final v3 = ExplicationDuScore.pourUnVinAvecModele(vin, palais, modeleV3);
      if (v3 != null) return v3;
    }
    if (!TypeDeVin.estUnVin(vin.type)) return null;
    return palais == null ? null : ExplicationDuScore.expliquer(CarteDeLaCave.depuisLeVin(vin, id: 'etiquette'), palais);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profils = ref.watch(tasteProfilesListProvider);
    final palais = profils.valueOrNull?.where((p) => p.isPrimary).firstOrNull;
    final modeleV3 = ref.watch(modelePalaisV3Provider);
    final e = juger(vin, palais, modeleV3: modeleV3);
    final couleur = e == null
        ? theme.colorScheme.onSurfaceVariant
        : accentLisible(context, e.score >= ExplicationDuScore.seuilTaillePourVous ? const Color(0xFF2E7D32) : e.score >= 65 ? _or : const Color(0xFFE65100));
    final unVin = TypeDeVin.estUnVin(vin.type);

    return Container(
      key: const ValueKey('est-ce-pour-moi'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _or.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _or.withValues(alpha: 0.7), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (e != null) ...[
            Semantics(
              label: tr('Pour votre palais : {p}', 'For your palate: {p}', {'p': e.scoreAffiche}),
              excludeSemantics: true,
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: tr('Pour votre palais : ', 'For your palate: ')),
                      TextSpan(
                        text: e.scoreAffiche,
                        style: TextStyle(color: couleur, fontWeight: FontWeight.w900),
                      ),
                    ]),
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  if ((e.estIncertain || e.styleVariable) && e.badgeFiabilite != null)
                    Container(
                      key: const ValueKey('badge-fiabilite-palais'),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: (e.styleVariable ? const Color(0xFFE65100) : const Color(0xFF1565C0))
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        e.badgeFiabilite!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: accentLisible(
                            context,
                            e.styleVariable ? const Color(0xFFE65100) : const Color(0xFF1565C0),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            LigneDuVerdict(e, style: theme.textTheme.bodyLarge?.copyWith(height: 1.35)),
            if (provisoire) ...[
              const SizedBox(height: 6),
              Row(
                key: const ValueKey('avis-provisoire'),
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.5, color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Avis sur l\'étiquette seule : les cépages arrivent, il peut encore s\'affiner.',
                          'Based on the label alone: the grapes are on their way, it may still change.'),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ],
          ] else if (!unVin) ...[
            // Un spiritueux : pas de pourcentage, seulement les sorties.
          ] else if (profils.isLoading) ...[
            Text(tr('Pour votre palais…', 'For your palate…'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          ] else ...[
            Text(tr('Pour votre palais : pas encore', 'For your palate: not yet'),
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              tr('Je ne connais pas encore assez vos goûts pour vous le dire. Dessinez votre palais en trente secondes, ou notez quelques vins.',
                  'I don\'t know your taste well enough yet to tell you. Sketch your palate in thirty seconds, or rate a few wines.'),
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.35),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('dessiner-mon-palais'),
                icon: const Icon(Icons.area_chart_outlined, size: 18),
                label: Text(tr('Dessiner mon palais', 'Sketch my palate')),
                onPressed: () => PalaisDeDepartSheet.montrer(context),
              ),
            ),
          ],
          if (e != null || unVin) const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('pour-moi-ajouter'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _bordeaux,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  onPressed: onAjouter,
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: Text(tr('Ajouter à ma cave', 'Add to my cellar'), textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('pour-moi-boire'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accentLisible(context, _bordeaux),
                    side: BorderSide(color: accentLisible(context, _bordeaux), width: 1.5),
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  onPressed: onBoire,
                  icon: const Icon(Icons.wine_bar_outlined, size: 18),
                  label: Text(tr('Je le bois maintenant', 'I\'m drinking it now'), textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
          Center(
            child: TextButton(
              key: const ValueKey('pour-moi-fermer'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: onFermer,
              child: Text(tr('Juste vérifier (fermer)', 'Just checking (close)')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Le verdict et sa raison, puis à part la raison contraire qui pèse (`ExplicationDuScore.enBref`) : « Proche de
/// vos goûts — Bandol, l'une de vos régions préférées », et dessous, ⊖ « Des tanins marqués, que vous n'aimez
/// pas ». Jamais plus « Proche de vos goûts — Des tanins… que vous n'aimez pas » (Caro, 08/12).
class LigneDuVerdict extends StatelessWidget {
  final ExplicationDuScore e;
  final TextStyle? style;

  const LigneDuVerdict(this.e, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final b = e.enBref;
    final contraire = b.contraire;
    // Un point négatif se voit comme tel, en rouge ; un point positif en vert (Flavien, 12/12 : le ⊖ gris
    // ne disait pas que « des tanins marqués » coûtaient des points).
    final teinte = contraire == null
        ? null
        : accentLisible(context, contraire.points < 0 ? const Color(0xFFC62828) : const Color(0xFF2E7D32));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(b.phrase, style: style),
        if (contraire != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 6),
                  child: Icon(
                    contraire.points < 0 ? Icons.remove_circle : Icons.add_circle,
                    size: 16,
                    color: teinte,
                  ),
                ),
                Expanded(
                  child: Text(contraire.phrase, key: const ValueKey('raison-contraire'), style: (style ?? const TextStyle()).copyWith(color: teinte)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
