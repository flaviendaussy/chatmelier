import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/langue.dart';
import '../../auth/data/corrections_de_la_carte.dart';
import '../../auth/domain/carte_des_gouts.dart';
import '../../auth/domain/palais.dart';
import '../../auth/presentation/widgets/radar_du_palais.dart';
import '../../auth/presentation/widgets/wine_taste_radar_chart.dart';
import '../../cellar/data/favorite_wines_service.dart';
import '../../friends/data/friends_repository.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';

/// Le radar de la table (maquette validée par Flavien le 02/12) : les goûts de chacun, pour les
/// rouges ou pour les blancs (par défaut, la couleur du vin recommandé).
///
/// Vue simple (par défaut) : une forme lisse par convive, toutes superposées, le même dessin pour tout
/// le monde. Vue détaillée : une personne à la fois (deux au plus) — trois nuages superposés ne se liraient
/// plus —, avec ses plages, et pour soi le nuage de son journal ; lisible en thème clair comme en sombre.
class RadarDeLaTable extends ConsumerStatefulWidget {
  final List<GuestProfile> convives;
  final String? idLecteur;
  final String Function(GuestProfile) nomAffiche;
  final bool blancsParDefaut;

  const RadarDeLaTable({
    super.key,
    required this.convives,
    required this.nomAffiche,
    this.idLecteur,
    this.blancsParDefaut = false,
  });

  static Future<void> show(
    BuildContext context, {
    required List<GuestProfile> convives,
    required String Function(GuestProfile) nomAffiche,
    String? idLecteur,
    bool blancsParDefaut = false,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => RadarDeLaTable(convives: convives, nomAffiche: nomAffiche, idLecteur: idLecteur, blancsParDefaut: blancsParDefaut),
      );

  @override
  ConsumerState<RadarDeLaTable> createState() => _RadarDeLaTableState();
}

class _RadarDeLaTableState extends ConsumerState<RadarDeLaTable> {
  static const _couleurs = [
    Color(0xFFC2185B),
    Color(0xFFD4AF37),
    Color(0xFF43A047),
    Color(0xFF29B6F6),
    Color(0xFFAB47BC),
    Color(0xFFFF7043),
  ];

  late String _famille = widget.blancsParDefaut ? FamillesDeVins.blanc : FamillesDeVins.rouge;
  bool _detaillee = false;
  late final List<String> _montres = [
    if (widget.convives.any((g) => g.id == widget.idLecteur)) widget.idLecteur! else if (widget.convives.isNotEmpty) widget.convives.first.id,
  ];

  Color _couleurDe(GuestProfile g) => _couleurs[widget.convives.indexOf(g) % _couleurs.length];

  RadarChartDataset _forme(GuestProfile g) {
    final palais = g.palaisPour(_famille);
    return RadarChartDataset(
      label: widget.nomAffiche(g),
      color: _couleurDe(g),
      customValues: [for (final a in AxesDuPalais.duRadar(_famille)) palais.valeur(a)],
    );
  }

  /// Le préfixe des amis assis par l'hôte (`guest_ami_<compte>`) : on sait à qui demander ses vins goûtés.
  static const _prefixeAmi = 'guest_ami_';

  /// En détail : pour soi, le nuage de son journal ; pour un ami assis par l'hôte, le nuage de ses vins goûtés
  /// (partagés entre amis, 02/12) ; sinon, son palais et ses plages.
  RadarChartDataset _detail(GuestProfile g) {
    final profil = g.tasteProfile;
    if (profil == null) return _forme(g);
    Map<String, AxeDeLaCarte>? carte;
    if (g.id == widget.idLecteur) {
      final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
      final corrections = ref.watch(correctionsDeLaCarteProvider).valueOrNull ?? const <String, Map<String, double>>{};
      final favoris = ref.watch(favoriteWineIdsProvider);
      carte = CarteDesGouts.pour(profil, _famille, journal, corrections: corrections, favoris: favoris);
    } else if (g.id.startsWith(_prefixeAmi) && g.id.length > _prefixeAmi.length) {
      final journal = ref.watch(vinsGoutesDUnAmiProvider(g.id.substring(_prefixeAmi.length))).valueOrNull ?? const <TastingEntry>[];
      if (journal.isNotEmpty) carte = CarteDesGouts.pour(profil, _famille, journal);
    }
    return RadarDuPalais.jeu(profil, _famille, label: widget.nomAffiche(g), color: _couleurDe(g), carte: carte);
  }

  void _basculer(String id) => setState(() {
        if (_montres.contains(id)) {
          if (_montres.length > 1) _montres.remove(id);
        } else {
          if (_montres.length >= 2) _montres.removeAt(0);
          _montres.add(id);
        }
      });

  @override
  Widget build(BuildContext context) {
    final fr = Langue.estFr;
    final montres = [for (final g in widget.convives) if (_montres.contains(g.id)) g];
    final jeux = _detaillee ? [for (final g in montres) _detail(g)] : [for (final g in widget.convives) _forme(g)];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(trSi(fr, 'Les goûts de la table', 'The table\'s tastes'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                ChoixDeFamille(famille: _famille, onChanged: (f) => setState(() => _famille = f)),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [
                    ButtonSegment(value: false, label: Text(trSi(fr, 'Vue simple', 'Simple'))),
                    ButtonSegment(value: true, label: Text(trSi(fr, 'Détaillée', 'Detailed'))),
                  ],
                  selected: {_detaillee},
                  onSelectionChanged: (s) => setState(() => _detaillee = s.first),
                ),
              ],
            ),
            if (_detaillee) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in widget.convives)
                    FilterChip(
                      key: ValueKey('montrer-${g.id}'),
                      label: Text(widget.nomAffiche(g)),
                      selected: _montres.contains(g.id),
                      selectedColor: _couleurDe(g).withValues(alpha: 0.25),
                      checkmarkColor: _couleurDe(g),
                      onSelected: (_) => _basculer(g.id),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Center(
              child: WineTasteRadarChart(
                size: 280,
                customAxisLabels: RadarDuPalais.libelles(_famille),
                datasets: jeux,
              ),
            ),
            if (!_detaillee)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                children: [
                  for (final g in widget.convives)
                    Text('● ${widget.nomAffiche(g)}', style: TextStyle(color: _couleurDe(g), fontWeight: FontWeight.w600, fontSize: 12)),
                ],
              ),
            const SizedBox(height: 8),
            Text(
              _detaillee
                  ? trSi(fr, 'Une personne à la fois (deux au plus) : ses plages, et le nuage de ses vins goûtés — les vôtres, et ceux de vos amis.',
                      'One person at a time (two at most): their ranges, and the cloud of the wines they tasted — yours, and your friends\'.')
                  : trSi(fr, 'Une forme par convive : ce qu\'il aime dans les {famille}.', 'One shape per guest: what they like in {famille}.',
                      {'famille': FamillesDeVins.nom(_famille).toLowerCase()}),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
