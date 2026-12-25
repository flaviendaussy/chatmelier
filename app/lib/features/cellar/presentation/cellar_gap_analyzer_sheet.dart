import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../domain/bottle.dart';
import '../domain/cellar_gap_engine.dart';
import '../domain/horizon_de_garde.dart';
import '../../../shared/utils/pays.dart';
import '../domain/carte_des_regions.dart';
import '../domain/opportunites_de_cave.dart';
import '../domain/styles_de_vin.dart';
import '../domain/vins_connus/vins_connus.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/taste_profile.dart';
import '../../envies/data/envies_repository.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart' show mesDegustationsProvider;
import '../../recherche/domain/appellation_d_un_vin_connu.dart';
import '../../recherche/domain/region_d_une_appellation.dart';
import '../../sommelier/domain/angle_mort_de_la_cave.dart';
import '../../sommelier/domain/taste_frontier_engine.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';

/// Les opportunités de la cave (23/10) : ce qu'elle n'a pas, ce qu'elle ne m'apprend pas
/// de vous, et les conseils d'équilibre.
///
/// Flavien, 23/10 : « c'est pour proposer des types de vins très différents de ceux que
/// l'utilisateur a, donc il faut voir aussi le côté "angle mort et conseils" ». L'écran
/// s'ouvre donc sur trois styles absents et très éloignés de la cave, avec des vins pour
/// les goûter ; puis l'angle mort du palais ; puis la cave telle qu'elle est (ses styles,
/// ses couleurs, ses apogées).
class CellarGapAnalyzerSheet extends ConsumerWidget {
  final List<Bottle>? preloadedBottles;

  const CellarGapAnalyzerSheet({super.key, this.preloadedBottles});

  static Future<void> show(BuildContext context, {List<Bottle>? bottles}) {
    Usage.trace('opportunites_de_cave');
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CellarGapAnalyzerSheet(preloadedBottles: bottles),
    );
  }

  static const _or = Color(0xFFD4AF37);
  static const _fond = Color(0xFF1E1626);

  static Color couleurDuGroupe(String groupe) => switch (groupe) {
        // Plus clair que le bordeaux des couleurs de la cave : il se lit sur fond sombre.
        'red' => const Color(0xFFDE5A78),
        'white' => const Color(0xFFE5C07B),
        'rose' => const Color(0xFFE06C75),
        'sparkling' => const Color(0xFF61AFEF),
        _ => const Color(0xFFD19A66),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentCellarId = ref.watch(currentCellarIdProvider);
    final bottlesAsync = ref.watch(bottlesProvider(currentCellarId));
    final bottles = preloadedBottles ?? bottlesAsync.value ?? [];
    // Le palais du maître de cave : ce qu'il ignore encore de lui-même oriente les
    // propositions, et l'angle mort a la sienne (V2.3 · J2).
    final principal = (ref.watch(tasteProfilesListProvider).value ?? const <TasteProfile>[])
        .where((p) => p.isPrimary)
        .firstOrNull;
    final caves = ref.watch(userCellarsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    String? storageCondition;
    for (final c in caves) {
      final map = c['cellars'] is Map ? c['cellars'] as Map : c;
      if (map['id']?.toString() == currentCellarId) {
        storageCondition = map['storage_condition']?.toString();
        break;
      }
    }
    final analyse = CellarGapEngine.analyzeCellar(
      bottles,
      profil: principal,
      storageCondition: storageCondition,
    );
    final carte = OpportunitesDeCave.analyser(bottles, profil: principal);
    final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
    final horizon = HorizonDeGarde.analyser(
      bouteilles: bottles,
      journal: journal,
      storageCondition: storageCondition,
    );
    // Les régions à découvrir suivent le même palais : jamais celles qui heurtent une aversion, d'abord
    // celles qui lui ressemblent (04/12).
    final regions = CarteDesRegions.analyser(bottles, profil: principal);
    // L'ancien « cave harmonieuse » proposait toujours les trois mêmes vins : les
    // opportunités le remplacent.
    final conseils = [
      for (final g in analyse.gaps)
        if (g.status != 'balanced' || carte.opportunites.isEmpty) g,
    ];

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: const BoxDecoration(
        color: Color(0xFF140F1A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: _or, width: 1.5)),
      ),
      child: Column(
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 44,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 8, 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B1E3F).withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _or.withValues(alpha: 0.5)),
                  ),
                  child: const Icon(Icons.explore_outlined, color: _or, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Équilibre de ma cave', 'My cellar\'s balance'),
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        analyse.totalBottles == 0
                            ? tr('Votre cave est vide', 'Your cellar is empty')
                            : tr('{n} bouteilles · {k} styles sur {total}', '{n} bottles · {k} styles out of {total}', {
                                'n': analyse.totalBottles,
                                'k': carte.stylesPresents,
                                'total': StylesDeVin.tous.length,
                              }),
                        style: const TextStyle(color: _or, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white60),
                  tooltip: tr('Fermer', 'Close'),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white10, height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                if (carte.opportunites.isNotEmpty) ...[
                  _titre(tr('À découvrir', 'To discover'), Icons.auto_awesome_outlined,
                      sous: tr('Des styles très différents de ce que contient votre cave.',
                          'Styles very different from what your cellar holds.')),
                  for (final o in carte.opportunites) _CarteOpportunite(o),
                  const SizedBox(height: 12),
                ],
                if (carte.angleMort case final angle?) ...[
                  _titre(tr('Votre angle mort', 'Your blind spot'), Icons.visibility_off_outlined,
                      sous: tr('Ce que votre cave ne m\'apprend pas de vous.', 'What your cellar can\'t teach me about you.')),
                  _CarteAngleMort(angle, comble: carte.opportunites.where((o) => o.angleMort).firstOrNull),
                  const SizedBox(height: 12),
                ],
                if (carte.bouteilles.isNotEmpty) ...[
                  _titre(tr('Votre cave en styles', 'Your cellar by style'), Icons.grid_view_rounded),
                  _CarteDesStylesPresents(carte),
                  const SizedBox(height: 20),
                ],
                // Les régions et les pays (1.20.0) : d'où vient la cave, et les grandes régions qu'elle n'a pas.
                if (regions.total > 0) ...[
                  _titre(tr('Vos régions', 'Your regions'), Icons.public,
                      sous: tr('D\'où viennent vos bouteilles, et les grandes régions qui manquent.',
                          'Where your bottles come from, and the great regions you\'re missing.')),
                  _CarteDesRegionsDeLaCave(regions),
                  const SizedBox(height: 20),
                ],
                _titre(tr('Conseils pour la cave', 'Cellar advice'), Icons.tips_and_updates_outlined),
                if (analyse.totalBottles > 0) ...[
                  _barreDesCouleurs(analyse),
                  const SizedBox(height: 10),
                  _maturite(analyse),
                  if (horizon.totalSuivies > 0) ...[
                    const SizedBox(height: 12),
                    _carteHorizonDeGarde(horizon),
                  ],
                  const SizedBox(height: 12),
                ],
                ...conseils.map(_carteConseil),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _titre(String titre, IconData icone, {String? sous}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, color: _or, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(titre,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.3)),
              ),
            ],
          ),
          if (sous != null) ...[
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(sous, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _carteHorizonDeGarde(AnalyseHorizonDeGarde h) {
    final maxB = h.tranches.fold<int>(1, (m, t) => t.bouteilles > m ? t.bouteilles : m);
    return Container(
      key: const Key('carte_horizon_de_garde'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _fond,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: h.alerteFalaise ? const Color(0xFFE65100).withValues(alpha: 0.7) : Colors.white10,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timeline_rounded, color: _or, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Horizon de garde', 'Drinking horizon'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              if (h.vitesseAnnuelle != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Text(
                    tr('Rythme ~{n}/an', 'Pace ~{n}/yr', {'n': h.vitesseAnnuelle!.round()}),
                    style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final t in h.tranches)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${t.bouteilles}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          height: ((t.bouteilles / maxB) * 44).clamp(4.0, 44.0),
                          decoration: BoxDecoration(
                            color: t.estDepassee ? const Color(0xFFE65100) : _or,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          t.etiquette,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60, fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (h.alerteFalaise) ...[
            const SizedBox(height: 10),
            Text(
              tr(
                '{n} bouteilles arrivent à échéance d\'ici 24 mois, soit au-dessus de votre rythme habituel : pensez à les ouvrir en priorité.',
                '{n} bottles reach the end of their window within 24 months, faster than your usual pace: consider opening them first.',
                {'n': h.echeances24Mois},
              ),
              style: const TextStyle(color: Color(0xFFFFB74D), fontSize: 12, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }

  Widget _barreDesCouleurs(CellarGapAnalysis a) {
    final parts = [
      (a.redRatio, const Color(0xFF8B1E3F), tr('Rouges', 'Reds')),
      (a.whiteRatio, const Color(0xFFE5C07B), tr('Blancs', 'Whites')),
      (a.sparklingRatio, const Color(0xFF61AFEF), tr('Bulles', 'Sparkling')),
      (a.roseRatio, const Color(0xFFE06C75), tr('Rosés', 'Rosés')),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _fond, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  for (final (r, c, _) in parts)
                    if (r > 0) Expanded(flex: (r * 100).round().clamp(1, 100), child: Container(color: c)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (final (r, c, nom) in parts)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text('$nom ${(r * 100).toStringAsFixed(0)} %', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _maturite(CellarGapAnalysis a) {
    Widget colonne(String libelle, int n, Color c) => Expanded(
          child: Column(
            children: [
              Text('$n', style: TextStyle(color: c, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(libelle, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 11)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(color: _fond, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
      child: Row(
        children: [
          colonne(tr('Prêtes à boire', 'Ready to drink'), a.readyToDrinkCount, Colors.greenAccent),
          Container(width: 1, height: 34, color: Colors.white12),
          colonne(tr('En garde', 'Ageing'), a.inAgingCount, Colors.lightBlueAccent),
          Container(width: 1, height: 34, color: Colors.white12),
          colonne(tr('À boire bientôt', 'Drink soon'), a.pastPeakCount, a.pastPeakCount > 0 ? Colors.orangeAccent : Colors.white38),
        ],
      ),
    );
  }

  Widget _carteConseil(CellarGapCategory gap) {
    final (couleur, icone) = switch (gap.status) {
      'critical' => (Colors.redAccent, Icons.error_outline_rounded),
      'warning' => (Colors.orangeAccent, Icons.warning_amber_rounded),
      _ => (Colors.greenAccent, Icons.check_circle_outline_rounded),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _fond, borderRadius: BorderRadius.circular(14), border: Border.all(color: couleur.withValues(alpha: 0.45))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, color: couleur, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(gap.title, style: TextStyle(color: couleur, fontSize: 14, fontWeight: FontWeight.bold))),
            ],
          ),
          const SizedBox(height: 6),
          Text(gap.diagnosis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(gap.sommelierAdvice, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3)),
          if (gap.recommendedAppellations.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final app in gap.recommendedAppellations) _pastille(app)],
            ),
          ],
        ],
      ),
    );
  }

  static Widget _pastille(String texte, {Color couleur = _or}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF2B1A2C),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: couleur.withValues(alpha: 0.8), width: 0.8),
        ),
        child: Text(texte, style: TextStyle(color: couleur, fontSize: 11)),
      );
}

/// Un style à découvrir : ce qu'il est, pourquoi il est neuf pour cette cave, ce qu'il
/// apprendrait du palais, et trois vins pour le goûter.
class _CarteOpportunite extends StatelessWidget {
  final OpportuniteDeCave o;

  const _CarteOpportunite(this.o);

  @override
  Widget build(BuildContext context) {
    final couleur = CellarGapAnalyzerSheet.couleurDuGroupe(o.style.groupe);
    final famille = o.style.famille;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [couleur.withValues(alpha: 0.16), const Color(0xFF1E1626)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: couleur.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(width: 10, height: 10, decoration: BoxDecoration(color: couleur, shape: BoxShape.circle)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(o.style.nom, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
              ),
              if (o.angleMort) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: CellarGapAnalyzerSheet._or.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)),
                  child: Text(tr('Angle mort', 'Blind spot'),
                      style: const TextStyle(color: CellarGapAnalyzerSheet._or, fontSize: 10, fontWeight: FontWeight.bold)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(o.style.portrait, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3)),
          const SizedBox(height: 6),
          Text(
            o.plusProche == null
                ? tr('Rien de tel dans votre cave.', 'Nothing like it in your cellar.')
                : tr('Rien de tel dans votre cave : le plus proche est « {style} ».', 'Nothing like it in your cellar: the closest is “{style}”.',
                    {'style': o.plusProche!.nom}),
            style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.3),
          ),
          if (o.axe != null) ...[
            const SizedBox(height: 4),
            Text(
              tr('Il m\'apprendrait ce que vous pensez {quoi}.', 'It would tell me how you feel about {quoi}.',
                  {'quoi': TasteFrontierEngine.ceQueJugeLAxe(o.axe!, famille: famille)}),
              style: const TextStyle(color: CellarGapAnalyzerSheet._or, fontSize: 12, height: 1.3),
            ),
          ],
          if (o.exemples.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              tr('Pour le goûter (appuyez pour garder en envie)', 'To taste it (tap to save to wishlist)'),
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in o.exemples)
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _garderEnEnvie(context, v, o.style.groupe),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2B1A2C),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: couleur.withValues(alpha: 0.8), width: 0.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bookmark_add_outlined, size: 12, color: couleur),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              _libelle(v),
                              style: TextStyle(color: couleur, fontSize: 11),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static Future<void> _garderEnEnvie(BuildContext context, VinTrouve v, String groupe) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.maybeOf(context);
    try {
      await conteneur.read(enviesRepositoryProvider).ajouter(
            nomLibre: v.vin.nom,
            producteur: v.vin.de,
            couleur: groupe,
            region: _origine(v),
            source: 'angle_mort',
          );
      conteneur.invalidate(enviesProvider);
      messager?.showSnackBar(
        SnackBar(
          content: Text(
            tr('« {nom} » ajouté à votre liste d\'envies.', '“{nom}” added to your wishlist.', {'nom': v.vin.nom}),
          ),
        ),
      );
    } catch (e) {
      messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  /// « Domaine Huet · Vouvray », « Lytton Springs (Ridge) · Santa Cruz Mountains ».
  static String _libelle(VinTrouve v) {
    final de = v.vin.de == null ? '' : ' (${v.vin.de})';
    return '${v.vin.nom}$de · ${_origine(v)}';
  }

  /// Son appellation, ou sa région quand l'app ne sait pas laquelle c'est.
  static String _origine(VinTrouve v) =>
      AppellationDUnVinConnu.de(v.vin, v.appellation) ?? RegionDUneAppellation.de(v.appellation.nom, v.appellation.pays) ?? v.appellation.pays;
}

/// L'angle mort du palais : l'axe que le palais ignore et qu'aucune bouteille de la cave
/// ne trancherait, avec le conseil qui va avec.
class _CarteAngleMort extends StatelessWidget {
  final AngleMortDeLaCave angle;

  /// L'opportunité qui le comble, quand il y en a une.
  final OpportuniteDeCave? comble;

  const _CarteAngleMort(this.angle, {required this.comble});

  @override
  Widget build(BuildContext context) {
    final lacune = angle.lacune;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1626),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CellarGapAnalyzerSheet._or.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(lacune.diagnosis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600, height: 1.3)),
          const SizedBox(height: 6),
          Text(lacune.sommelierAdvice, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3)),
          if (comble != null) ...[
            const SizedBox(height: 6),
            Text(
              tr('C\'est « {style} », plus haut.', 'That\'s “{style}”, above.', {'style': comble!.style.nom}),
              style: const TextStyle(color: CellarGapAnalyzerSheet._or, fontSize: 12),
            ),
          ],
          if (lacune.recommendedAppellations.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final a in lacune.recommendedAppellations) CellarGapAnalyzerSheet._pastille(a)],
            ),
          ],
        ],
      ),
    );
  }
}

/// Les styles que la cave contient, du plus fourni au moins fourni.
class _CarteDesStylesPresents extends StatelessWidget {
  final CarteDesStyles carte;

  const _CarteDesStylesPresents(this.carte);

  @override
  Widget build(BuildContext context) {
    final presents = [
      for (final s in StylesDeVin.tous)
        if (carte.bouteilles[s.id] case final n?) (s, n),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFF1E1626), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (s, n) in presents)
            CellarGapAnalyzerSheet._pastille('${s.nom} · $n', couleur: CellarGapAnalyzerSheet.couleurDuGroupe(s.groupe)),
        ],
      ),
    );
  }
}

class _CarteDesRegionsDeLaCave extends StatelessWidget {
  final CarteDesRegions carte;
  const _CarteDesRegionsDeLaCave(this.carte);

  static const _or = Color(0xFFD4AF37);

  @override
  Widget build(BuildContext context) {
    Widget barre(String nom, PartDeLaCave p) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 120,
                child: Text(nom, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: p.part, minHeight: 6, color: _or, backgroundColor: Colors.white10),
                ),
              ),
              const SizedBox(width: 8),
              Text('${(p.part * 100).round()} %', style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
            ],
          ),
        );
    final phrase = carte.concentration;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final r in carte.regions.take(5)) barre(CarteDesRegions.nomDeRegion(r.nom), r),
          // Seuls les pays sont renseignés : leurs barres, plutôt qu'un bloc vide (04/12).
          if (carte.regions.isEmpty)
            for (final p in carte.pays.take(5)) barre(Pays.nom(p.nom), p)
          else if (carte.pays.length > 1) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in carte.pays.take(6))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: _or.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                    child: Text('${Pays.nom(p.nom)} · ${p.bouteilles}', style: const TextStyle(color: _or, fontSize: 11.5)),
                  ),
              ],
            ),
          ],
          if (phrase != null) ...[
            const SizedBox(height: 10),
            Text(phrase, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35)),
          ],
          if (carte.aDecouvrir.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(tr('Régions à découvrir', 'Regions to discover'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 6),
            for (final r in carte.aDecouvrir)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('📍', style: TextStyle(fontSize: 14)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '${r.libelle} (${Pays.nom(r.pays)}) — ', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                              TextSpan(text: r.pourquoi.texte),
                            ]),
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35),
                          ),
                          // Le palais la reconnaît : une mention discrète, pas un badge (04/12).
                          if (r.procheDuPalais)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(tr('Selon vos goûts', 'Matches your palate'),
                                  style: const TextStyle(color: _or, fontSize: 11, fontStyle: FontStyle.italic)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
