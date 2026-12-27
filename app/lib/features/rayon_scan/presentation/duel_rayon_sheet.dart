import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/carte_des_gouts_providers.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/presentation/widgets/courbes_de_gout.dart';
import '../../auth/presentation/widgets/vin_sur_mes_courbes.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../sommelier/domain/profil_du_vin.dart';
import '../data/rayon_scan_service.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/rayon_scanne.dart';

enum GagnantDuel { gauche, droite, egalite }

class VerdictDuelRayon {
  final GagnantDuel gagnant;
  final String titre;
  final String phrase;

  const VerdictDuelRayon({
    required this.gagnant,
    required this.titre,
    required this.phrase,
  });
}

/// Arbitre 100 % local (0 € IA) qui compare deux bouteilles du rayon et rédige un verdict
/// clair en une phrase (palais / consensus, prix & prix constaté, apogée, accord mets-vins).
class DuelRayonVerdict {
  DuelRayonVerdict._();

  static VerdictDuelRayon comparer(
    BouteilleEnRayon a,
    BouteilleEnRayon b, {
    String? platActif,
  }) {
    final sa = a.vin.userMatchScore;
    final sb = b.vin.userMatchScore;
    final pa = a.vin.bottlePrice;
    final pb = b.vin.bottlePrice;
    final pretA = a.apogee?.estPretPourCeSoir ?? true;
    final pretB = b.apogee?.estPretPourCeSoir ?? true;

    final compA = EnrichisseurRayon.scoreComposite(
      a,
      filtre: (platActif ?? '').isNotEmpty ? FiltreRayon.plat : FiltreRayon.tous,
    );
    final compB = EnrichisseurRayon.scoreComposite(
      b,
      filtre: (platActif ?? '').isNotEmpty ? FiltreRayon.plat : FiltreRayon.tous,
    );

    if (sa != null && sb != null) {
      final ecart = (sa - sb).abs();
      if (ecart >= 5.0) {
        final aGagne = sa > sb;
        final w = aGagne ? a : b;
        final l = aGagne ? b : a;
        final sw = (aGagne ? sa : sb).round();
        final sl = (aGagne ? sb : sa).round();
        final pw = w.vin.bottlePrice;
        final pl = l.vin.bottlePrice;
        if (pw != null && pl != null && pw <= pl) {
          return VerdictDuelRayon(
            gagnant: aGagne ? GagnantDuel.gauche : GagnantDuel.droite,
            titre: tr('Avantage net pour {n}', 'Clear edge for {n}', {'n': w.vin.name}),
            phrase: tr(
              '{n} l\'emporte sur les deux tableaux : plus proche du palais ({sw} % contre {sl} %) et plus doux au prix.',
              '{n} wins on both fronts: better palate match ({sw}% vs {sl}%) and friendlier price.',
              {'n': w.vin.name, 'sw': sw, 'sl': sl},
            ),
          );
        }
        return VerdictDuelRayon(
          gagnant: aGagne ? GagnantDuel.gauche : GagnantDuel.droite,
          titre: tr('Avantage palais pour {n}', 'Palate edge for {n}', {'n': w.vin.name}),
          phrase: tr(
            '{n} correspond mieux aux goûts ({sw} % contre {sl} %), tandis que {autre} reste l\'option plus sage au budget.',
            '{n} is a stronger palate match ({sw}% vs {sl}%), while {autre} stays gentler on the budget.',
            {'n': w.vin.name, 'sw': sw, 'sl': sl, 'autre': l.vin.name},
          ),
        );
      }
    }

    if (pretA != pretB) {
      final pret = pretA ? a : b;
      final garde = pretA ? b : a;
      return VerdictDuelRayon(
        gagnant: pretA ? GagnantDuel.gauche : GagnantDuel.droite,
        titre: tr('Ce soir : {n}', 'Tonight: {n}', {'n': pret.vin.name}),
        phrase: tr(
          'Très proches au palais — prenez {pret} pour ouvrir ce soir, et {garde} plutôt pour la cave.',
          'Very close on palate — pick {pret} to open tonight, and {garde} to cellar.',
          {'pret': pret.vin.name, 'garde': garde.vin.name},
        ),
      );
    }

    if (pa != null && pb != null && pa > 0 && pb > 0) {
      final ratio = pa < pb ? (pb - pa) / pb : (pa - pb) / pa;
      if (ratio >= 0.15) {
        final moinsCher = pa < pb ? a : b;
        return VerdictDuelRayon(
          gagnant: pa < pb ? GagnantDuel.gauche : GagnantDuel.droite,
          titre: tr('Meilleur rapport prix-plaisir', 'Best value pick'),
          phrase: tr(
            'Profils très proches — {n} offre nettement le meilleur rapport prix-plaisir sur cette étagère.',
            'Very close profiles — {n} clearly gives the best value on this shelf.',
            {'n': moinsCher.vin.name},
          ),
        );
      }
    }

    if ((compA - compB).abs() >= 3.0) {
      final aGagne = compA > compB;
      final w = aGagne ? a : b;
      return VerdictDuelRayon(
        gagnant: aGagne ? GagnantDuel.gauche : GagnantDuel.droite,
        titre: tr('Léger avantage {n}', 'Slight edge to {n}', {'n': w.vin.name}),
        phrase: tr(
          '{n} se démarque par l\'ensemble palais, maturité et intérêt du flacon.',
          '{n} edges ahead on overall match, drinking window and bottle value.',
          {'n': w.vin.name},
        ),
      );
    }

    return VerdictDuelRayon(
      gagnant: GagnantDuel.egalite,
      titre: tr('Match serré', 'Close call'),
      phrase: tr(
        'Deux choix solides : départagez-les au style sensoriel ci-dessous (plus frais ou plus structuré).',
        'Two solid picks: let the sensory profile below decide (fresher vs more structured).',
      ),
    );
  }
}

/// Feuille « Duel 2 bouteilles » (Rayon WOW V4) : comparaison instantanée côte à côte
/// (vignettes recadrées, palais/consensus, prix & écart constaté, apogée, courbes de goût, verdict).
class DuelRayonSheet extends ConsumerWidget {
  final BouteilleEnRayon gauche;
  final BouteilleEnRayon droite;
  final PhotoDuRayon? photoGauche;
  final PhotoDuRayon? photoDroite;
  final String? platActif;

  const DuelRayonSheet({
    super.key,
    required this.gauche,
    required this.droite,
    this.photoGauche,
    this.photoDroite,
    this.platActif,
  });

  /// Retourne la bouteille choisie par l'utilisateur (`gauche` ou `droite`), ou `null` si fermé.
  static Future<BouteilleEnRayon?> montrer(
    BuildContext context, {
    required BouteilleEnRayon gauche,
    required BouteilleEnRayon droite,
    PhotoDuRayon? photoGauche,
    PhotoDuRayon? photoDroite,
    String? platActif,
  }) =>
      showModalBottomSheet<BouteilleEnRayon>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => DuelRayonSheet(
          gauche: gauche,
          droite: droite,
          photoGauche: photoGauche,
          photoDroite: photoDroite,
          platActif: platActif,
        ),
      );

  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF00897B);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final verdict = DuelRayonVerdict.comparer(gauche, droite, platActif: platActif);
    final axes = _axesSensoriels(gauche.vin, droite.vin);
    final profils = ref.watch(tasteProfilesListProvider).valueOrNull ?? const <TasteProfile>[];
    final palais = profils.isEmpty
        ? null
        : profils.firstWhere((p) => p.isPrimary, orElse: () => profils.first);

    return Container(
      key: const Key('duel_rayon_sheet'),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.90),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1720) : const Color(0xFFFAF7F2),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 12, 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _or.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'VS',
                      style: TextStyle(
                        color: accentLisible(context, _or),
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Duel en rayon', 'Shelf face-off'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Fermer', 'Close'),
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Cartes têtes-à-têtes (vignettes, nom, prix, score)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _carteColonne(
                              context,
                              gauche,
                              photoGauche,
                              isDark: isDark,
                              gagnant: verdict.gagnant == GagnantDuel.gauche,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _carteColonne(
                              context,
                              droite,
                              photoDroite,
                              isDark: isDark,
                              gagnant: verdict.gagnant == GagnantDuel.droite,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2. Verdict du sommelier
                    Container(
                      key: const Key('duel_verdict'),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF281D26) : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _or.withValues(alpha: 0.55)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.auto_awesome_rounded, size: 16, color: accentLisible(context, _or)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  verdict.titre,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                    color: accentLisible(context, _bordeaux),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            verdict.phrase,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.35,
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Consensus par convive (si actif)
                    if (gauche.scoresConvives.length >= 2 || droite.scoresConvives.length >= 2) ...[
                      _blocConsensus(context, isDark),
                      const SizedBox(height: 12),
                    ],

                    // 4. Apogée & Accords comparés
                    _blocMeta(context, isDark),
                    const SizedBox(height: 12),

                    // 5. Comparaison sur les courbes de goût (ou barres sensorielles en repli)
                    _blocComparaisonSensorielle(context, ref, palais, axes, isDark),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: const Key('duel_choisir_gauche'),
                      style: FilledButton.styleFrom(
                        backgroundColor: verdict.gagnant == GagnantDuel.gauche ? _bordeaux : const Color(0xFF3E3540),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                      onPressed: () => Navigator.of(context).pop(gauche),
                      child: Text(
                        gauche.vin.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('duel_choisir_droite'),
                      style: FilledButton.styleFrom(
                        backgroundColor: verdict.gagnant == GagnantDuel.droite ? _bordeaux : const Color(0xFF3E3540),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                      onPressed: () => Navigator.of(context).pop(droite),
                      child: Text(
                        droite.vin.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _carteColonne(
    BuildContext context,
    BouteilleEnRayon b,
    PhotoDuRayon? photo, {
    required bool isDark,
    required bool gagnant,
  }) {
    final v = b.vin;
    final prix = v.bottlePrice;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF252028) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: gagnant ? _or : Colors.grey.withValues(alpha: 0.22),
          width: gagnant ? 1.8 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _vignette(photo, b.boite, isDark),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (gagnant)
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: _or,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '★ ${tr('Avantage', 'Pick')}',
                          style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.w900),
                        ),
                      ),
                    if (v.userMatchScore != null)
                      Text(
                        '${v.userMatchScore!.round()} %',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: accentLisible(context, _bordeaux),
                        ),
                      ),
                    if (prix != null && prix > 0)
                      Text(
                        v.formaterPrix(prix),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                    if (b.badgePrixConstateCourt case final eco?)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          eco,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: _emeraude,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, height: 1.2),
          ),
          if ((v.appellation ?? v.region ?? '').trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                (v.appellation ?? v.region)!.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white54 : Colors.black54),
              ),
            ),
        ],
      ),
    );
  }

  Widget _blocConsensus(BuildContext context, bool isDark) {
    final noms = <String>{...gauche.scoresConvives.keys, ...droite.scoresConvives.keys}.toList();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF252028) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Consensus convives', 'Group consensus'),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: isDark ? Colors.white60 : Colors.black54),
          ),
          const SizedBox(height: 6),
          for (final nom in noms)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      gauche.scoresConvives[nom] != null ? '${gauche.scoresConvives[nom]!.round()} %' : '—',
                      textAlign: TextAlign.left,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  Text(
                    nom,
                    style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : Colors.black54),
                  ),
                  Expanded(
                    child: Text(
                      droite.scoresConvives[nom] != null ? '${droite.scoresConvives[nom]!.round()} %' : '—',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _blocMeta(BuildContext context, bool isDark) {
    String libApogee(BouteilleEnRayon b) {
      final st = b.apogee?.statut ?? StatutApogeeRayon.inconnu;
      final base = switch (st) {
        StatutApogeeRayon.apogee => tr('Apogée', 'Peak'),
        StatutApogeeRayon.pretCeSoir => tr('Prêt ce soir', 'Ready tonight'),
        StatutApogeeRayon.aEncaver => tr('À encaver', 'Cellar'),
        StatutApogeeRayon.aOuvrirVite => tr('À ouvrir vite', 'Drink soon'),
        StatutApogeeRayon.inconnu => tr('Non précisé', 'Unspecified'),
      };
      return b.apogee?.plage != null ? '$base (${b.apogee!.plage})' : base;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF252028) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.18)),
      ),
      child: Column(
        children: [
          _ligneMeta(tr('Apogée', 'Window'), libApogee(gauche), libApogee(droite), isDark),
          const Divider(height: 14),
          _ligneMeta(
            tr('Accords', 'Pairings'),
            gauche.vin.foodPairings.take(2).join(', '),
            droite.vin.foodPairings.take(2).join(', '),
            isDark,
          ),
        ],
      ),
    );
  }

  Widget _ligneMeta(String titre, String g, String d, bool isDark) {
    return Column(
      children: [
        Text(
          titre,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isDark ? Colors.white54 : Colors.black45),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                g.isEmpty ? '—' : g,
                textAlign: TextAlign.left,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                d.isEmpty ? '—' : d,
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _blocComparaisonSensorielle(
    BuildContext context,
    WidgetRef ref,
    TasteProfile? palais,
    List<({String label, double va, double vb})> axes,
    bool isDark,
  ) {
    final profG = ProfilDuVin.deLaCarte(gauche.vin);
    final profD = ProfilDuVin.deLaCarte(droite.vin);
    final gPossible = VinSurMesCourbes.possible(profG);
    final dPossible = VinSurMesCourbes.possible(profD);

    Widget carte(List<Widget> enfants, {Key? key}) => Container(
          key: key,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF252028) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.grey.withValues(alpha: 0.18)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: enfants,
          ),
        );

    final styleTitre = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: isDark ? Colors.white60 : Colors.black54,
    );

    if (palais != null && profG.famille != null && profG.famille == profD.famille && gPossible && dPossible) {
      final famille = profG.famille!;
      final moi = JeuDeCourbes.duProfil(
        palais,
        famille,
        nom: tr('Vous', 'You'),
        couleur: CouleursDesConvives.moi,
        carte: ref.watch(maCarteDesGoutsProvider(famille)),
      );
      return carte(
        key: const Key('duel_courbes_de_gout'),
        [
          Text(tr('Sur vos courbes de goût', 'On your taste curves'), style: styleTitre),
          const SizedBox(height: 10),
          CourbesDeGout(
            jeux: [moi],
            colonnes: 2,
            vins: [
              (
                couleur: _bordeaux,
                valeurs: {for (final a in VinSurMesCourbes.axes(profG)) a: profG.sur10(a)!},
              ),
              (
                couleur: _or,
                valeurs: {for (final a in VinSurMesCourbes.axes(profD)) a: profD.sur10(a)!},
              ),
            ],
            complement: LegendeDesCourbes(
              jeux: [moi],
              vins: [
                (nom: gauche.vin.name, couleur: _bordeaux),
                (nom: droite.vin.name, couleur: _or),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Plus un vin croise haut votre courbe, plus il vous va.',
              'The higher a wine meets your curve, the better it suits you.',
            ),
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    if (palais != null && (gPossible || dPossible)) {
      Widget enteteVin(String nom, Color couleur) => Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  nom,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          );
      return carte(
        key: const Key('duel_courbes_de_gout'),
        [
          Text(tr('Sur vos courbes de goût', 'On your taste curves'), style: styleTitre),
          const SizedBox(height: 10),
          if (gPossible) ...[
            enteteVin(gauche.vin.name, _bordeaux),
            const SizedBox(height: 6),
            VinSurMesCourbes(profil: profG, palais: palais),
          ],
          if (gPossible && dPossible) const SizedBox(height: 14),
          if (dPossible) ...[
            enteteVin(droite.vin.name, _or),
            const SizedBox(height: 6),
            VinSurMesCourbes(profil: profD, palais: palais),
          ],
        ],
      );
    }

    return carte([
      Text(tr('Profil sensoriel comparé', 'Sensory comparison'), style: styleTitre),
      const SizedBox(height: 10),
      for (final axe in axes) ...[
        _ligneAxe(axe.label, axe.va, axe.vb, isDark: isDark),
        const SizedBox(height: 8),
      ],
    ]);
  }

  Widget _ligneAxe(String label, double va, double vb, {required bool isDark}) {
    final fa = (va / 10.0).clamp(0.08, 1.0);
    final fb = (vb / 10.0).clamp(0.08, 1.0);
    final piste = isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(va.toStringAsFixed(1), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            Text(label, style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white70 : Colors.black54)),
            Text(vb.toStringAsFixed(1), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 7,
                    color: piste,
                    child: FractionallySizedBox(
                      alignment: Alignment.centerRight,
                      widthFactor: fa,
                      child: Container(color: _bordeaux),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 7,
                  color: piste,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: fb,
                    child: Container(color: _or),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<({String label, double va, double vb})> _axesSensoriels(MenuWine a, MenuWine b) {
    final ma = a.metrics;
    final mb = b.metrics;
    final estRouge = a.wineType == 'red' || b.wineType == 'red';
    return [
      if (estRouge)
        (label: tr('Tanins', 'Tannins'), va: ma.tannins, vb: mb.tannins)
      else
        (label: tr('Minéralité', 'Minerality'), va: ma.minerality, vb: mb.minerality),
      (label: tr('Corps', 'Body'), va: ma.body, vb: mb.body),
      (label: tr('Fraîcheur', 'Acidity'), va: ma.acidity, vb: mb.acidity),
      (label: tr('Fruit', 'Fruit'), va: ma.fruit, vb: mb.fruit),
      (label: tr('Boisé', 'Oak'), va: ma.oak, vb: mb.oak),
    ];
  }

  Widget _vignette(PhotoDuRayon? photo, BoiteBouteille? boite, bool isDark) {
    final prov = _providerPhoto(photo);
    const w = 44.0;
    const h = 62.0;
    if (prov == null || boite == null) {
      return Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(9),
        ),
        child: const Icon(Icons.wine_bar_outlined, color: _bordeaux, size: 22),
      );
    }
    final cx = ((boite.xmin + boite.xmax) / 2).clamp(0.05, 0.95);
    final cy = ((boite.ymin + boite.ymax) / 2).clamp(0.05, 0.95);
    final zoom = (0.75 / boite.hauteur.clamp(0.14, 0.85)).clamp(1.4, 4.2);
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Container(
        width: w,
        height: h,
        color: Colors.black,
        child: Transform.scale(
          scale: zoom,
          alignment: Alignment(cx * 2 - 1, cy * 2 - 1),
          child: Image(image: prov, width: w, height: h, fit: BoxFit.cover),
        ),
      ),
    );
  }

  static ImageProvider? _providerPhoto(PhotoDuRayon? photo) {
    if (photo == null || photo.cheminLocal.isEmpty) return null;
    if (photo.cheminLocal.startsWith('mem://')) {
      final bytes = RayonScanService.apercuEnMemoire(photo.cheminLocal);
      return bytes != null ? MemoryImage(bytes) : null;
    }
    if (kIsWeb) return null;
    final f = File(photo.cheminLocal);
    return f.existsSync() ? FileImage(f) : null;
  }
}
