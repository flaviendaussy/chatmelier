import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/corrections_de_la_carte.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/carte_des_gouts.dart';
import '../../auth/domain/palais.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/presentation/widgets/radar_du_palais.dart';
import '../../auth/presentation/widgets/radar_legende.dart';
import '../../auth/presentation/widgets/wine_taste_radar_chart.dart';
import '../../cellar/data/favorite_wines_service.dart';
import '../../friends/data/friends_repository.dart' show friendsListProvider, palaisDesAmisProvider, vinsGoutesDUnAmiProvider;
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';

/// Le radar de la table (maquette validée par Flavien le 02/12) : les goûts de chacun, pour les
/// rouges ou pour les blancs (par défaut, la couleur du vin recommandé).
///
/// Vue simple (par défaut) : une forme lisse par convive, toutes superposées, le même dessin pour tout
/// le monde. Vue détaillée : une personne à la fois (deux au plus). Seule, son nuage de vins goûtés —
/// les siens pour soi, ceux d'un ami que le serveur partage ; à deux, chacun en plages de sa couleur :
/// deux nuages de la même palette dorée ne se distingueraient plus (03/12).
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

  /// Le préfixe des amis assis par l'hôte (`guest_ami_<compte>`) : on sait à qui demander ses vins goûtés.
  static const _prefixeAmi = 'guest_ami_';

  late String _famille = widget.blancsParDefaut ? FamillesDeVins.blanc : FamillesDeVins.rouge;
  bool _detaillee = false;
  late final List<String> _montres = [
    if (widget.convives.any((g) => g.id == widget.idLecteur)) widget.idLecteur! else if (widget.convives.isNotEmpty) widget.convives.first.id,
  ];

  /// La couleur d'une personne, lisible sur le fond du thème (l'or et le bleu clair ne se lisent pas sur
  /// un fond clair).
  Color _couleurDe(GuestProfile g) => accentLisible(context, _couleurs[widget.convives.indexOf(g) % _couleurs.length]);

  /// Son palais : le sien pour soi, même assis sans profil (l'invité qui a rejoint avec ses curseurs a quand
  /// même un compte et un journal) ; celui qu'il a apporté sinon.
  TasteProfile? _profilDe(GuestProfile g) {
    if (g.tasteProfile != null) return g.tasteProfile;
    if (g.id == widget.idLecteur) {
      final profils = ref.watch(tasteProfilesListProvider).valueOrNull ?? const <TasteProfile>[];
      return profils.where((p) => p.isPrimary).firstOrNull;
    }
    // Un ami venu par le QR ou le code (03/12) : la table ne porte que ses curseurs ; son palais d'ami
    // donne ses plages, et le nuage de ses vins goûtés en vue détaillée.
    final compte = _compteDUnAmi(g);
    if (compte == null) return null;
    final amis = ref.watch(palaisDesAmisProvider).valueOrNull ?? const <TasteProfile>[];
    return amis.where((p) => p.friendUserId == compte).firstOrNull;
  }

  /// Le compte d'un ami : assis par l'hôte (`guest_ami_<compte>`), ou venu par le QR sous le prénom d'un ami
  /// de la liste. Le serveur ne rend ses vins qu'à ses amis : un homonyme ne voit rien de plus.
  String? _compteDUnAmi(GuestProfile g) {
    if (g.id == widget.idLecteur) return null;
    if (g.id.startsWith(_prefixeAmi) && g.id.length > _prefixeAmi.length) return g.id.substring(_prefixeAmi.length);
    final nom = g.name.trim().toLowerCase();
    final amis = ref.watch(friendsListProvider).valueOrNull ?? const [];
    final memes = [for (final f in amis) if (f.displayName.trim().toLowerCase() == nom) f];
    return memes.length == 1 ? memes.single.friendUserId : null;
  }

  RadarChartDataset _forme(GuestProfile g) {
    final profil = _profilDe(g);
    if (profil != null) return RadarDuPalais.forme(profil, _famille, label: widget.nomAffiche(g), color: _couleurDe(g));
    final palais = g.palaisPour(_famille);
    return RadarChartDataset(
      label: widget.nomAffiche(g),
      color: _couleurDe(g),
      customValues: [for (final a in AxesDuPalais.duRadar(_famille)) palais.valeur(a)],
    );
  }

  /// Sa carte des goûts : pour soi, son journal ; pour un ami, ses vins goûtés partagés. Nulle sinon.
  Map<String, AxeDeLaCarte>? _carteDe(GuestProfile g, TasteProfile profil) {
    if (g.id == widget.idLecteur) {
      final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
      final corrections = ref.watch(correctionsDeLaCarteProvider).valueOrNull ?? const <String, Map<String, double>>{};
      final favoris = ref.watch(favoriteWineIdsProvider);
      return CarteDesGouts.pour(profil, _famille, journal, corrections: corrections, favoris: favoris);
    }
    final compte = _compteDUnAmi(g);
    if (compte == null) return null;
    final journal = ref.watch(vinsGoutesDUnAmiProvider(compte)).valueOrNull ?? const <TastingEntry>[];
    return journal.isEmpty ? null : CarteDesGouts.pour(profil, _famille, journal);
  }

  /// En détail : seul, son nuage s'il en a un (ses plages sinon) ; à deux, des plages de couleurs distinctes.
  RadarChartDataset _detail(GuestProfile g, {required bool seul}) {
    final profil = _profilDe(g);
    if (profil == null) return _forme(g);
    final carte = seul ? _carteDe(g, profil) : null;
    return RadarDuPalais.jeu(profil, _famille, label: widget.nomAffiche(g), color: _couleurDe(g), carte: carte);
  }

  bool _aDesPlages(TasteProfile? p) => p != null && RadarDuPalais.aDesPlages(p, _famille);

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
    final seul = montres.length == 1;
    final jeux = _detaillee ? [for (final g in montres) _detail(g, seul: seul)] : [for (final g in widget.convives) _forme(g)];
    final nuage = _detaillee && seul && (jeux.single.densites?.any((d) => d != null) ?? false);
    final premier = montres.isEmpty ? null : montres.first;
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
                ChoixDeLaVue(detaillee: _detaillee, onChanged: (d) => setState(() => _detaillee = d)),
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
              )
            else if (premier != null)
              LegendeDuRadar(
                color: seul ? _couleurDe(premier) : Theme.of(context).colorScheme.onSurfaceVariant,
                plages: montres.any((g) => _aDesPlages(_profilDe(g))),
                densites: nuage,
              ),
            const SizedBox(height: 8),
            Text(
              _detaillee
                  ? (seul
                      ? trSi(fr, 'Une personne à la fois (deux au plus) : ses plages, et le nuage de ses vins goûtés — les vôtres, et ceux de vos amis.',
                          'One person at a time (two at most): their ranges, and the cloud of the wines they tasted — yours, and your friends\'.')
                      : trSi(fr, 'À deux, chacun en plages de sa couleur : deux nuages ne se liraient plus.',
                          'Two at once: each in ranges of their own colour, as two clouds would no longer be readable.'))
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
