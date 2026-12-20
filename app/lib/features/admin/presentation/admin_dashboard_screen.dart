import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/admin_console_service.dart';
import '../data/admin_metrics_service.dart';
import '../data/admin_personnes_service.dart';
import '../domain/admin_economie.dart';
import '../domain/admin_metrics.dart';
import '../domain/console_fondateur.dart';
import 'admin_catalogue_onglet.dart';
import 'admin_console_onglets.dart';
import 'admin_onglets.dart';
import 'admin_personne_screen.dart';

/// La console d'administration : qui utilise l'app, et pour quoi faire.
///
/// **Vue d'ensemble** : des agrégats, sans identifiant ni contenu (migration 041).
/// **Personnes, Fonctionnalités, Erreurs** : le détail nominatif de la phase de test
/// (migration 044) — les testeurs ont accepté d'être visibles. Un interrupteur serveur
/// (`app_config.admin_detail_nominatif`) l'opacifie d'un geste, et le bandeau en tête de
/// chaque écran rappelle dans quel mode on regarde.
class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  static const _periodes = {1: '24 h', 7: '7 j', 30: '30 j', 90: '90 j', 365: '1 an'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jours = ref.watch(adminPeriodeProvider);
    final async = ref.watch(adminTableauProvider);

    final router = GoRouter.maybeOf(context);
    final peutRevenir = router?.canPop() ?? Navigator.of(context).canPop();
    void quitterConsole() {
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/profile');
        }
      } else {
        Navigator.of(context).maybePop();
      }
    }

    return PopScope(
      canPop: peutRevenir,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        quitterConsole();
      },
      child: DefaultTabController(
      length: 8,
      child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: quitterConsole,
        ),
        title: const Text('Console'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualiser',
            onPressed: () => actualiserConsole(ref),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(100),
          child: Column(
            children: [
              // Cinq périodes et « Hors moi » ne tiennent pas sur un téléphone : la rangée défile.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Row(
                  children: [
                    for (final e in _periodes.entries) ...[
                      ChoiceChip(
                        label: Text(e.value),
                        selected: jours == e.key,
                        onSelected: (_) =>
                            ref.read(adminPeriodeProvider.notifier).state = e.key,
                      ),
                      const SizedBox(width: 8),
                    ],
                    FilterChip(
                      label: const Text('Hors moi'),
                      tooltip: 'Sans les comptes administrateurs',
                      selected: ref.watch(adminExclureAdminsProvider),
                      onSelected: (v) => ref.read(adminExclureAdminsProvider.notifier).state = v,
                    ),
                  ],
                ),
              ),
              const _Onglets(),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          const BandeauModeTest(),
          Expanded(
            child: TabBarView(
              children: [
                _vueDEnsemble(ref, async, jours),
                const OngletRetours(),
                const OngletPersonnes(),
                const OngletErreurs(),
                const OngletEconomie(),
                const OngletFonctionnalites(),
                const OngletCatalogueIa(),
                const OngletReglages(),
              ],
            ),
          ),
        ],
      ),
      ),
      ),
    );
  }

  Widget _vueDEnsemble(WidgetRef ref, AsyncValue<TableauDeBord> async, int jours) {
    return async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _Refus(erreur: e.toString()),
        // Une période sans geste (24 h, « Hors moi ») garde la barre de 24 h, les chiffres, l'activation et les
        // versions : seules les courbes cèdent la place au message (05/12).
        data: (t) => RefreshIndicator(
                onRefresh: () async => actualiserConsole(ref),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                  children: [
                    const _DernieresVingtQuatreHeures(),
                    _Resume(resume: t.resume, jours: jours, tendances: ref.watch(adminTendancesProvider).valueOrNull),
                    const SizedBox(height: 16),
                    const _ASurveiller(),
                    const SizedBox(height: 24),
                    const SectionActivation(),
                    const SizedBox(height: 24),
                    if (t.estVide) ...[
                      const _RienEncore(),
                      const SizedBox(height: 24),
                    ] else ...[
                    _Section(
                      titre: 'Personnes actives, jour par jour',
                      detail: 'Qui a produit quelque chose : une dégustation, une '
                          'bouteille, un message. Ouvrir l\'app ne compte pas.',
                      enfant: _CourbeActifs(jours: t.jours),
                    ),
                    const SizedBox(height: 24),
                    _Section(
                      titre: 'Ce qu\'elles font',
                      detail: 'Les gestes produits chaque jour, empilés par nature.',
                      enfant: _BarresGestes(jours: t.jours),
                    ),
                    const SizedBox(height: 24),
                    _Section(
                      titre: 'Arrivées',
                      detail: 'Comptes créés par jour, anonymes compris.',
                      enfant: _CourbeNouveaux(jours: t.jours),
                    ),
                    ],
                    const SizedBox(height: 24),
                    const SectionVersions(),
                    const SizedBox(height: 24),
                    _Camembert(titre: 'Répartition des gestes', parts: t.famille('geste')),
                    const SizedBox(height: 20),
                    _Camembert(titre: 'Plateformes', parts: t.famille('plateforme')),
                    const SizedBox(height: 12),
                    // Ce que contiennent les caves change lentement : replié, pour laisser la place à ce qui
                    // demande un geste.
                    ExpansionTile(
                      title: const Text('Composition des caves', style: TextStyle(fontWeight: FontWeight.bold)),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 8),
                      children: [
                        _Camembert(titre: 'Couleurs en cave', parts: t.famille('couleur')),
                        const SizedBox(height: 20),
                        _Barres(titre: 'Pays représentés', parts: t.famille('pays')),
                      ],
                    ),
                  ],
                ),
              ),
    );
  }
}

// =============================================================================
// Les grands nombres
// =============================================================================
class _Resume extends StatelessWidget {
  final ResumeDUsage resume;
  final int jours;
  final Tendances? tendances;
  const _Resume({required this.resume, required this.jours, this.tendances});

  @override
  Widget build(BuildContext context) {
    final r = resume;
    final t = tendances;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _Chiffre(
          valeur: '${r.actifsPeriode}',
          libelle: jours == 1 ? 'actifs sur 24 h' : 'actifs sur $jours j',
          accent: true,
          ecart: t?.actifs(r.actifsPeriode),
        ),
        _Chiffre(valeur: '${r.nouveauxPeriode}', libelle: 'arrivées', ecart: t?.nouveaux(r.nouveauxPeriode)),
        _Chiffre(valeur: '${r.utilisateursTotal}', libelle: 'comptes en tout'),
        // Les comptes anonymes comptent dans la facture Supabase et ne rapportent rien
        // tant qu'ils ne sont pas convertis : c'est un chiffre à surveiller, pas à cacher.
        _Chiffre(
          valeur: '${r.anonymes}',
          libelle: 'dont anonymes (${(r.partAnonymes * 100).round()} %)',
        ),
        _Chiffre(
            valeur: '${r.degustationsPeriode}', libelle: 'dégustations', ecart: t?.degustations(r.degustationsPeriode)),
        _Chiffre(valeur: '${r.bouteillesTotal}', libelle: 'bouteilles en cave'),
        _Chiffre(valeur: '${r.cavesTotal}', libelle: 'caves'),
        _Chiffre(valeur: '${r.vinsTotal}', libelle: 'vins connus'),
      ],
    );
  }
}

class _Chiffre extends StatelessWidget {
  final String valeur;
  final String libelle;
  final bool accent;

  /// L'écart avec la période précédente (05/12) ; nul : rien à comparer.
  final Ecart? ecart;
  const _Chiffre({required this.valeur, required this.libelle, this.accent = false, this.ecart});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      width: 108,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: accent
            ? const Color(0xFF8B1E3F).withValues(alpha: 0.10)
            : t.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: accent
            ? Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.4))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(valeur,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: accent ? const Color(0xFF8B1E3F) : null,
              )),
          const SizedBox(height: 2),
          Text(libelle,
              style: t.textTheme.bodySmall?.copyWith(fontSize: 11, color: Colors.grey)),
          if (ecart != null)
            Text(ecart!.texte,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: ecart!.couleur)),
        ],
      ),
    );
  }
}

// =============================================================================
// À surveiller : ce qui demande un geste, et où aller le faire
// =============================================================================
class _ASurveiller extends ConsumerWidget {
  const _ASurveiller();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etatRetours = ref.watch(adminRetoursProvider);
    final etatErreurs = ref.watch(adminErreursProvider);
    final etatEconomie = ref.watch(adminEconomieProvider);
    final tendances = ref.watch(adminTendancesProvider).valueOrNull;
    final aTraiter = etatRetours.valueOrNull?.where((r) => r.statut.ouvert).length;
    // Une erreur acquittée ou corrigée n'est plus « à surveiller » (05/12).
    final nbErreurs =
        etatErreurs.valueOrNull?.where((e) => e.estErreur && e.ouverte).fold<int>(0, (s, e) => s + e.n);
    final economie = etatEconomie.valueOrNull;
    // L'écart des tendances compte toutes les erreurs : il ne s'affiche que si aucune n'est suivie (acquittée ou
    // corrigée) et qu'il en reste d'ouvertes — sinon il dirait autre chose que la tuile.
    final erreursSuivies = etatErreurs.valueOrNull?.any((e) => e.estErreur && !e.ouverte) ?? true;
    final ecartDesErreurs = erreursSuivies || (nbErreurs ?? 0) == 0 ? null : tendances?.erreurs;
    // « … » pendant le chargement ; « — » quand la lecture a échoué (une migration pas encore
    // appliquée, par exemple) : l'onglet dit pourquoi.
    String valeur(AsyncValue<Object?> etat, String? lue) => lue ?? (etat.hasError ? '—' : '…');
    void aller(int onglet) => DefaultTabController.of(context).animateTo(onglet);
    Widget tuile(String valeur, String libelle, IconData icone, Color couleur, int onglet, {Ecart? ecart}) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => aller(onglet),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: couleur.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: couleur.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icone, size: 18, color: couleur),
                  const SizedBox(height: 6),
                  Text(valeur,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: couleur,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  Text(libelle, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                  if (ecart != null)
                    Text('${ecart.texte} vs avant',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: ecart.couleur)),
                ],
              ),
            ),
          ),
        );
    return Row(
      children: [
        tuile(valeur(etatRetours, aTraiter?.toString()), 'retours à traiter', Icons.campaign_outlined,
            const Color(0xFFC62828), 1),
        const SizedBox(width: 8),
        tuile(valeur(etatErreurs, nbErreurs?.toString()), 'erreurs ouvertes', Icons.error_outline,
            const Color(0xFFEF6C00), 3,
            ecart: ecartDesErreurs),
        const SizedBox(width: 8),
        tuile(valeur(etatEconomie, economie == null ? null : euros(economie.coutIaEur)), 'coût de l\'IA',
            Icons.payments_outlined, const Color(0xFF8B1E3F), 4,
            ecart: tendances?.coutIa),
      ],
    );
  }
}

// =============================================================================
// Les onglets, avec ce qui attend (05/12)
// =============================================================================
class _Onglets extends ConsumerWidget {
  const _Onglets();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final retours = ref.watch(adminRetoursProvider).valueOrNull?.where((r) => r.statut.ouvert).length ?? 0;
    final erreurs = ref.watch(adminErreursProvider).valueOrNull?.where((e) => e.estErreur && e.ouverte).length ?? 0;
    Widget avecPastille(String texte, int n) => Badge(
          isLabelVisible: n > 0,
          label: Text('$n'),
          offset: const Offset(14, -6),
          child: Text(texte),
        );
    return TabBar(
      isScrollable: true,
      // Huit onglets : le premier commence au bord, sans le retrait par défaut.
      tabAlignment: TabAlignment.start,
      tabs: [
        const Tab(text: 'Vue d\'ensemble'),
        Tab(child: avecPastille('Retours', retours)),
        const Tab(text: 'Personnes'),
        Tab(child: avecPastille('Erreurs', erreurs)),
        const Tab(text: 'Économie'),
        const Tab(text: 'Fonctionnalités'),
        const Tab(text: 'Catalogue & IA'),
        const Tab(text: 'Réglages'),
      ],
    );
  }
}

// =============================================================================
// Les dernières 24 h, en une ligne (masquée quand rien ne s'est passé)
// =============================================================================
class _DernieresVingtQuatreHeures extends ConsumerWidget {
  const _DernieresVingtQuatreHeures();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(adminTendancesProvider).valueOrNull?.aujourdHui;
    if (a == null || a.vide) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1565C0).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1565C0).withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule, size: 18, color: Color(0xFF1565C0)),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Dernières 24 h : ', style: TextStyle(fontWeight: FontWeight.bold)),
                TextSpan(
                  text: [
                    '${a.actifs} actif${a.actifs > 1 ? 's' : ''}',
                    '${a.scans} scan${a.scans > 1 ? 's' : ''}',
                    '${a.erreurs} erreur${a.erreurs > 1 ? 's' : ''}',
                    '${euros(a.coutIaEur)} IA',
                  ].join(' · '),
                ),
              ]),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Activation & rétention
// =============================================================================
class SectionActivation extends ConsumerWidget {
  const SectionActivation({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Activation & rétention', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        Text('Les personnes arrivées sur la période, marche après marche.', style: TextStyle(fontSize: 12, color: gris)),
        const SizedBox(height: 12),
        ref.watch(adminActivationProvider).when(
              loading: () => const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text(MessageDEchec.texteDe('$e', migration: '20261205090000'),
                  style: TextStyle(fontSize: 12, color: gris)),
              data: (b) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EntonnoirDActivation(bilan: b),
                  const SizedBox(height: 16),
                  const Text('Personnes en difficulté', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  if (b.enDifficulte.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Personne, sur cette période.', style: TextStyle(fontSize: 12.5, color: gris)),
                    ),
                  for (final p in b.enDifficulte)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        p.raison == 'erreur' ? Icons.error_outline : Icons.inventory_2_outlined,
                        color: p.raison == 'erreur' ? rougeConsole : orangeConsole,
                      ),
                      title: Text(p.prenom),
                      subtitle: Text(
                        [p.pourquoi, if (p.version != null) p.version!, ilYA(p.derniereActivite)].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => AdminPersonneScreen.ouvrirDepuis(context, ref, userId: p.userId, prenom: p.prenom),
                    ),
                ],
              ),
            ),
      ],
    );
  }
}

/// L'entonnoir en barres horizontales : effectif et part de la base, marche par marche.
class EntonnoirDActivation extends StatelessWidget {
  final BilanActivation bilan;
  const EntonnoirDActivation({super.key, required this.bilan});

  @override
  Widget build(BuildContext context) {
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    final fond = Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.6);
    return Column(
      children: [
        for (final m in bilan.marches)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 112,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.libelle, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                      if (m.precision != null)
                        Text(m.precision!,
                            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: gris)),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, c) => Stack(
                      children: [
                        Container(height: 18, decoration: BoxDecoration(color: fond, borderRadius: BorderRadius.circular(5))),
                        Container(
                          height: 18,
                          width: c.maxWidth * m.part,
                          decoration: BoxDecoration(
                            color: const Color(0xFF8B1E3F).withValues(alpha: 0.35 + 0.65 * m.part),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 74,
                  child: Text(
                    '${m.effectif} · ${m.pourcent}',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold, fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// =============================================================================
// Habillage commun
// =============================================================================
class _Section extends StatelessWidget {
  final String titre;
  final String detail;
  final Widget enfant;
  const _Section({required this.titre, required this.detail, required this.enfant});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titre, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(detail, style: t.textTheme.bodySmall?.copyWith(color: Colors.grey)),
        const SizedBox(height: 14),
        SizedBox(height: 210, child: enfant),
      ],
    );
  }
}

String _jourCourt(DateTime d) => '${d.day}/${d.month}';

/// Un intervalle d'étiquettes qui ne se chevauchent pas, quelle que soit la période.
double _pasDesEtiquettes(int n) => n <= 10 ? 1 : (n / 6).ceilToDouble();

// =============================================================================
// Courbes
// =============================================================================
class _CourbeActifs extends StatelessWidget {
  final List<JourDUsage> jours;
  const _CourbeActifs({required this.jours});

  @override
  Widget build(BuildContext context) {
    if (jours.isEmpty) return const SizedBox.shrink();
    final maxi = jours.map((j) => j.actifs).fold<int>(1, (a, b) => a > b ? a : b);
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: (maxi * 1.25).ceilToDouble(),
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: _titres(jours),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < jours.length; i++)
                FlSpot(i.toDouble(), jours[i].actifs.toDouble()),
            ],
            isCurved: true,
            curveSmoothness: 0.25,
            color: const Color(0xFF8B1E3F),
            barWidth: 2.5,
            dotData: FlDotData(show: jours.length <= 31),
            belowBarData: BarAreaData(
              show: true,
              color: const Color(0xFF8B1E3F).withValues(alpha: 0.14),
            ),
          ),
        ],
      ),
    );
  }
}

class _CourbeNouveaux extends StatelessWidget {
  final List<JourDUsage> jours;
  const _CourbeNouveaux({required this.jours});

  @override
  Widget build(BuildContext context) {
    if (jours.isEmpty) return const SizedBox.shrink();
    final maxi = jours.map((j) => j.nouveaux).fold<int>(1, (a, b) => a > b ? a : b);
    return BarChart(
      BarChartData(
        minY: 0,
        maxY: (maxi * 1.3).ceilToDouble(),
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: _titres(jours),
        barGroups: [
          for (var i = 0; i < jours.length; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: jours[i].nouveaux.toDouble(),
                color: const Color(0xFF2E7D32),
                width: jours.length > 60 ? 2 : 6,
                borderRadius: BorderRadius.circular(2),
              ),
            ]),
        ],
      ),
    );
  }
}

/// Les gestes empilés : on voit d'un coup le volume ET sa composition.
class _BarresGestes extends StatelessWidget {
  final List<JourDUsage> jours;
  const _BarresGestes({required this.jours});

  static const _couleurs = {
    'Dégustations': Color(0xFF8B1E3F),
    'Bouteilles': Color(0xFFD4AF37),
    'Messages': Color(0xFF6A4C93),
    'Vins découverts': Color(0xFF2E7D32),
  };

  @override
  Widget build(BuildContext context) {
    if (jours.isEmpty) return const SizedBox.shrink();
    final maxi = jours.map((j) => j.gestes).fold<int>(1, (a, b) => a > b ? a : b);
    return Column(
      children: [
        Expanded(
          child: BarChart(
            BarChartData(
              minY: 0,
              maxY: (maxi * 1.25).ceilToDouble(),
              gridData: const FlGridData(show: true, drawVerticalLine: false),
              borderData: FlBorderData(show: false),
              titlesData: _titres(jours),
              barGroups: [
                for (var i = 0; i < jours.length; i++)
                  BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                      toY: jours[i].gestes.toDouble(),
                      width: jours.length > 60 ? 2 : 6,
                      borderRadius: BorderRadius.circular(2),
                      rodStackItems: _pile(jours[i]),
                    ),
                  ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final e in _couleurs.entries)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 9, height: 9,
                    decoration: BoxDecoration(color: e.value, shape: BoxShape.circle)),
                const SizedBox(width: 4),
                Text(e.key, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
              ]),
          ],
        ),
      ],
    );
  }

  List<BarChartRodStackItem> _pile(JourDUsage j) {
    final segments = <MapEntry<Color, int>>[
      MapEntry(_couleurs['Dégustations']!, j.degustations),
      MapEntry(_couleurs['Bouteilles']!, j.bouteilles),
      MapEntry(_couleurs['Messages']!, j.messages),
      MapEntry(_couleurs['Vins découverts']!, j.vinsDecouverts),
    ];
    final out = <BarChartRodStackItem>[];
    var bas = 0.0;
    for (final s in segments) {
      if (s.value == 0) continue;
      final haut = bas + s.value;
      out.add(BarChartRodStackItem(bas, haut, s.key));
      bas = haut;
    }
    return out;
  }
}

FlTitlesData _titres(List<JourDUsage> jours) => FlTitlesData(
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: const AxisTitles(
        sideTitles: SideTitles(showTitles: true, reservedSize: 32, interval: null),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 26,
          interval: _pasDesEtiquettes(jours.length),
          getTitlesWidget: (v, meta) {
            final i = v.toInt();
            if (i < 0 || i >= jours.length) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_jourCourt(jours[i].jour),
                  style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
            );
          },
        ),
      ),
    );

// =============================================================================
// Camemberts et barres de répartition
// =============================================================================
class _Camembert extends StatelessWidget {
  final String titre;
  final List<Part> parts;
  const _Camembert({required this.titre, required this.parts});

  static const _palette = [
    Color(0xFF8B1E3F), Color(0xFFD4AF37), Color(0xFF6A4C93),
    Color(0xFF2E7D32), Color(0xFF1565C0), Color(0xFFE08B00),
    Color(0xFF00897B), Color(0xFFB3261E),
  ];

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) return const SizedBox.shrink();
    final total = parts.fold<int>(0, (a, p) => a + p.valeur);
    final t = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titre, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        SizedBox(
          height: 170,
          child: Row(
            children: [
              SizedBox(
                width: 150,
                child: PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 36,
                    sections: [
                      for (var i = 0; i < parts.length; i++)
                        PieChartSectionData(
                          value: parts[i].valeur.toDouble(),
                          color: _palette[i % _palette.length],
                          radius: 36,
                          showTitle: false,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < parts.length && i < 6; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          children: [
                            Container(width: 10, height: 10,
                                decoration: BoxDecoration(
                                    color: _palette[i % _palette.length],
                                    shape: BoxShape.circle)),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(parts[i].libelle,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12)),
                            ),
                            Text(
                              total == 0
                                  ? '—'
                                  : '${(parts[i].valeur * 100 / total).round()} %',
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: [FontFeature.tabularFigures()]),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Pour les répartitions à longue traîne — les pays, où un camembert deviendrait illisible.
class _Barres extends StatelessWidget {
  final String titre;
  final List<Part> parts;
  const _Barres({required this.titre, required this.parts});

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) return const SizedBox.shrink();
    final maxi = parts.first.valeur;
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titre, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        for (final p in parts.take(8))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 110,
                  child: Text(p.libelle,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5)),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: maxi == 0 ? 0 : p.valeur / maxi,
                      minHeight: 14,
                      backgroundColor:
                          t.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      valueColor:
                          const AlwaysStoppedAnimation(Color(0xFF8B1E3F)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 38,
                  child: Text('${p.valeur}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          fontFeatures: [FontFeature.tabularFigures()])),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// =============================================================================
// Les deux états qui ne sont pas des données
// =============================================================================
class _Refus extends StatelessWidget {
  final String erreur;
  const _Refus({required this.erreur});

  @override
  Widget build(BuildContext context) {
    // Le refus du serveur et la panne de réseau appellent deux gestes différents : le
    // premier ne se réessaie pas.
    final reserve = erreur.contains('reserve_admin');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(reserve ? Icons.lock_outline : Icons.cloud_off_outlined,
                size: 44, color: Colors.grey),
            const SizedBox(height: 14),
            Text(
              reserve
                  ? 'Ces chiffres demandent un compte administrateur.'
                  : 'Les chiffres n\'ont pas pu être chargés.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (!reserve) ...[
              const SizedBox(height: 6),
              const Text('Vérifiez votre connexion, puis actualisez.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.grey)),
            ],
          ],
        ),
      ),
    );
  }
}

class _RienEncore extends StatelessWidget {
  const _RienEncore();

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Aucune activité sur cette période.\nÉlargissez la fenêtre, ou revenez demain.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey),
          ),
        ),
      );
}
