import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/carte_des_gouts.dart';
import 'widgets/detail_de_l_axe_sheet.dart';
import '../data/carte_des_gouts_providers.dart';
import '../data/corrections_de_la_carte.dart';
import '../domain/exploration_de_la_carte.dart';
import '../data/palais_v3_provider.dart';
import '../data/zones_du_palais_sync.dart';
import '../data/taste_profile_service.dart';
import '../domain/affinite_des_palais.dart';
import '../domain/aversion.dart';
import '../domain/mots_du_palais.dart';
import '../domain/palais.dart';
import '../domain/taste_profile.dart';
import '../domain/v3/auto_calibration.dart';
import '../domain/v3/critique_jumeau.dart';
import '../domain/v3/familles_v3.dart';
import '../domain/v3/modele_palais_v3.dart';
import '../domain/v3/poles_de_plaisir.dart';
import 'widgets/bouteilles_qui_apprendraient.dart';
import 'widgets/choix_de_famille.dart';
import 'widgets/courbes_de_gout.dart';
import 'widgets/onglet_a_decouvrir.dart';
import '../../journal/domain/tasting_questionnaire_result.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/valeurs_rangees.dart';
import '../../friends/data/friends_repository.dart' show palaisDesAmisProvider, vinsGoutesDUnAmiProvider;
import '../../../shared/widgets/libere_a_la_fermeture.dart';
import '../../../shared/utils/usage.dart';
import '../../cellar/data/favorite_wines_service.dart';

enum RadarViewMode {
  individual,
  overlay,
  comparison,
  decouvrir,
}

class TasteProfileRadarScreen extends ConsumerStatefulWidget {
  final String? initialProfileId;
  final RadarViewMode initialMode;
  final String? initialPays;

  const TasteProfileRadarScreen({
    super.key,
    this.initialProfileId,
    this.initialMode = RadarViewMode.individual,
    this.initialPays,
  });

  static Future<void> show(
    BuildContext context, {
    String? initialProfileId,
    RadarViewMode initialMode = RadarViewMode.individual,
    String? initialPays,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => TasteProfileRadarScreen(
        initialProfileId: initialProfileId,
        initialMode: initialMode,
        initialPays: initialPays,
      ),
    );
  }

  @override
  ConsumerState<TasteProfileRadarScreen> createState() => _TasteProfileRadarScreenState();
}

class _TasteProfileRadarScreenState extends ConsumerState<TasteProfileRadarScreen> {
  RadarViewMode _mode = RadarViewMode.individual;

  // Mode 1: Individual
  String? _selectedProfileId;

  // Mode 2: Overlay visibility map
  final Map<String, bool> _overlayVisibility = {};

  // Mode 3: Comparison profiles
  String? _compareProfileId1;
  String? _compareProfileId2;

  /// La famille regardée (V2.6 → V4) : celle qu'on a choisie, sinon la mieux connue du palais affiché.
  String? _famille;

  final Map<String, ProviderSubscription<AsyncValue<List<TastingEntry>>>> _vinsDesAmis = {};

  String _familleDe(TasteProfile p) => _famille ?? p.familleDominante;

  String _familleV2De(TasteProfile p) {
    final f = _familleDe(p);
    return f == FamillesDeVins.rouge ? FamillesDeVins.rouge : FamillesDeVins.blanc;
  }

  Widget _choixDeFamille(String famille, {List<FamilleV3>? famillesV3}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: ChoixDeFamille(
          famille: famille,
          famillesV3: famillesV3,
          onChanged: (f) {
            HapticFeedback.selectionClick();
            setState(() => _famille = f);
          },
        ),
      );

  @override
  void initState() {
    super.initState();
    Usage.trace('carte_des_gouts');
    _selectedProfileId = widget.initialProfileId;
    _mode = widget.initialMode;
  }

  /// Le nom de la personne connectée, ou rien : un prénom inventé serait pire qu'aucun.
  String? get _userDisplayName {
    try {
      final user = ref.read(supabaseProvider).auth.currentUser;
      final rawName = (user?.userMetadata?['display_name'] as String?)?.trim();
      return (rawName != null && rawName.isNotEmpty) ? rawName : null;
    } catch (_) {
      return null;
    }
  }

  String _profileLabel(TasteProfile p, [String? userDisplayName]) {
    if (p.isPrimary) {
      final name = userDisplayName ?? _userDisplayName;
      final moi = tr('Moi', 'Me');
      return name == null ? moi : '$moi ($name)';
    }
    return _estUnAmi(p) ? '${p.name} (@)' : p.name;
  }

  /// Le palais d'un ami, lu sur le serveur : il n'est pas à nous, on ne le retire pas.
  static bool _estUnAmi(TasteProfile p) => p.id.startsWith('ami:');

  /// Retirer un proche de ses profils (« je ne veux pas voir Paul et Aude ici », 07/10).
  Future<void> _retirer(TasteProfile p) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Retirer {name} ?', 'Remove {name}?', {'name': p.name})),
        content: Text(tr('Son profil de goût disparaît de vos listes. Les dégustations déjà notées restent dans votre journal.',
            'Their taste profile disappears from your lists. Tastings already rated stay in your journal.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Retirer', 'Remove'))),
        ],
      ),
    );
    if (ok != true) return;
    await conteneur.read(tasteProfileServiceProvider).deleteProfile(p.id);
    conteneur.invalidate(tasteProfilesListProvider);
    if (mounted) setState(() => _selectedProfileId = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Effet de bord : réaligne l'inventaire de cépages sur la cave avant de dessiner les
    // courbes, qui pondèrent cet inventaire. Sans cet appel, `cellarGrapes` restait vide et
    // toute une branche du calcul ne s'exécutait jamais.
    ref.watch(cellarGrapeSyncProvider);
    ref.watch(zonesDuPalaisSyncProvider);
    final profilesAsync = ref.watch(tasteProfilesListProvider);

    return Container(
      height: MediaQuery.of(context).size.height * 0.90,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF18151F) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: profilesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text(tr('Erreur : {err}', 'Error: {err}', {'err': err}))),
        data: (propres) {
          // Ses amis aussi, avec leur vrai palais (R5, migration 067) — sauf ceux qu'un profil
          // local représente déjà.
          final amis = ref.watch(palaisDesAmisProvider).valueOrNull ?? const <TasteProfile>[];
          final profiles = [
            ...propres,
            for (final a in amis)
              if (!propres.any((p) => p.friendUserId != null && p.friendUserId == a.friendUserId)) a,
          ];
          if (profiles.isEmpty) {
            final emptyText = tr('Aucun profil de goût disponible.', 'No taste profiles available.');
            return Center(child: Text(emptyText));
          }

          // Initialize selections if needed
          _selectedProfileId ??= profiles.first.id;
          if (!profiles.any((p) => p.id == _selectedProfileId)) {
            _selectedProfileId = profiles.first.id;
          }

          for (final p in profiles) {
            // Les amis sont proposés en superposition, pas imposés : un geste les ajoute.
            _overlayVisibility.putIfAbsent(p.id, () => !_estUnAmi(p));
          }

          _compareProfileId1 ??= profiles.first.id;
          // Le second palais se choisit quand il y en a un autre : les amis arrivent après
          // les profils locaux, et le comparatif restait figé sur « Moi » face à « Moi »
          // (« 99 % d'affinité, votre compatibilité avec Moi », 17/10).
          if (_compareProfileId2 == null || _compareProfileId2 == _compareProfileId1) {
            _compareProfileId2 = profiles.firstWhere((p) => p.id != _compareProfileId1, orElse: () => profiles.first).id;
          }

          return Column(
            children: [
              // Drag handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withAlpha(80),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Header Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B1E3F).withAlpha(30),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.area_chart_outlined, color: accentLisible(context, const Color(0xFF8B1E3F)), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Courbes de goût', 'Taste curves'),
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            tr('Plus c\'est haut, plus vous aimez', 'The higher, the more you like it'),
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      tooltip: tr('Ajouter un invité / proche', 'Add a guest / friend'),
                      onPressed: () => _showAddGuestDialog(context),
                    ),
                    IconButton(tooltip: tr('Fermer', 'Close'), 
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Mode Segmented Control
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<RadarViewMode>(
                  // Sans icônes ni coche : « Comparaison » se coupait en deux sur un téléphone de 390 points.
                  showSelectedIcon: false,
                  segments: [
                    for (final (mode, nom) in [
                      (RadarViewMode.individual, tr('Individuel', 'Individual')),
                      (RadarViewMode.overlay, tr('Ensemble', 'Together')),
                      (RadarViewMode.comparison, tr('Comparaison', 'Comparison')),
                      (RadarViewMode.decouvrir, tr('À découvrir', 'Discover')),
                    ])
                      ButtonSegment(value: mode, label: FittedBox(fit: BoxFit.scaleDown, child: Text(nom, style: const TextStyle(fontSize: 12.5)))),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (set) {
                    HapticFeedback.selectionClick();
                    setState(() => _mode = set.first);
                  },
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),

              // Mode Content Body
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: _buildModeContent(theme, isDark, profiles),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildModeContent(ThemeData theme, bool isDark, List<TasteProfile> profiles) {
    switch (_mode) {
      case RadarViewMode.individual:
        return _buildIndividualView(theme, isDark, profiles);
      case RadarViewMode.overlay:
        return _buildOverlayView(theme, isDark, profiles);
      case RadarViewMode.comparison:
        return _buildComparisonView(theme, isDark, profiles);
      case RadarViewMode.decouvrir:
        final principal = profiles.where((p) => p.isPrimary).firstOrNull ?? profiles.firstOrNull;
        return OngletADecouvrir(palais: principal, initialPays: widget.initialPays);
    }
  }

  // =========================================================================
  // MODE 1: INDIVIDUEL (UTILISATEUR PAR UTILISATEUR)
  // =========================================================================
  Widget _buildIndividualView(ThemeData theme, bool isDark, List<TasteProfile> profiles) {
    final currentProfile = profiles.firstWhere(
      (p) => p.id == _selectedProfileId,
      orElse: () => profiles.first,
    );
    final modeleV3 = currentProfile.isPrimary ? ref.watch(modelePalaisV3Provider) : null;
    final critiques = currentProfile.isPrimary ? ref.watch(critiquesJumeauxProvider) : const <AffiniteCritique>[];
    final ongletsV3 = modeleV3?.ongletsRadarVisibles;

    var famille = _familleDe(currentProfile);
    if ((famille == 'rose' || famille == 'bulles' || famille == 'doux') &&
        (!currentProfile.isPrimary ||
            modeleV3 == null ||
            !(ongletsV3?.any((f) => f.cleSql == famille) ?? false))) {
      famille = FamillesDeVins.blanc;
    }
    // Calculé APRÈS l'éventuel repli sur `FamillesDeVins.blanc` (évite d'afficher un écran vide sur un profil ami).
    final estFamilleV3Dediee = famille == 'rose' || famille == 'bulles' || famille == 'doux';
    final familleV2 = famille == FamillesDeVins.rouge ? FamillesDeVins.rouge : FamillesDeVins.blanc;
    final familleV3Enum = FamilleV3.depuisCleSql(famille) ??
        (famille == FamillesDeVins.rouge ? FamilleV3.rouge : FamilleV3.blancSec);
    final blancsSeparesV3 = !estFamilleV3Dediee &&
        famille == FamillesDeVins.blanc &&
        currentProfile.isPrimary &&
        modeleV3 != null &&
        (ongletsV3?.length ?? 2) > 2;
    final palais = (estFamilleV3Dediee && modeleV3 != null)
        ? modeleV3.palaisDeFamillePour(familleV3Enum)
        : (blancsSeparesV3
            ? modeleV3.palaisDeFamillePour(FamilleV3.blancSec)
            : currentProfile.palaisPour(familleV2));
    final poles = (currentProfile.isPrimary && modeleV3 != null)
        ? modeleV3.polesDeFamille(familleV3Enum)
        : const <PoleDePlaisir>[];
    final couleur = CouleursDesConvives.de(context, profiles.indexOf(currentProfile));
    // Les rosés, les bulles, les doux, et les blancs quand on les en sépare : leurs vins à eux seuls.
    final aPart = estFamilleV3Dediee || blancsSeparesV3;
    final carte = _carteDe(currentProfile, familleV2, seulement: aPart ? familleV3Enum : null, palais: aPart ? palais : null);
    final jeu = JeuDeCourbes.duProfil(currentProfile, familleV2, nom: currentProfile.name, couleur: couleur, carte: carte, palais: aPart ? palais : null);

    return Column(
      children: [
        // Horizontal Profile Selector Chips
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: profiles.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final p = profiles[index];
              final isSelected = p.id == currentProfile.id;
              final color = CouleursDesConvives.de(context, index);

              return FilterChip(
                avatar: CircleAvatar(
                  backgroundColor: color,
                  radius: 10,
                  child: Text(
                    p.name.isNotEmpty ? p.name[0].toUpperCase() : '?',
                    style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                  ),
                ),
                label: Text(_profileLabel(p)),
                selected: isSelected,
                selectedColor: color.withAlpha(40),
                showCheckmark: false,
                labelStyle: TextStyle(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected ? accentLisible(context, color) : null,
                ),
                onSelected: (val) {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedProfileId = p.id);
                },
              );
            },
          ),
        ),
        if (!currentProfile.isPrimary && !_estUnAmi(currentProfile))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.person_remove_outlined, size: 18),
              label: Text(tr('Retirer {name} de mes profils', 'Remove {name} from my profiles', {'name': currentProfile.name})),
              onPressed: () => _retirer(currentProfile),
            ),
          ),
        _choixDeFamille(famille, famillesV3: ongletsV3),
        const SizedBox(height: 10),
        // À quel point ce palais est connu (Flavien, 24/10).
        Center(
          child: Text(
            palais.connaissance < 0.05
                ? tr('Palais des {famille} encore inconnu', 'Your palate for {famille} is still unknown', {'famille': MotsDuPalais.familleAuPluriel(famille)})
                : tr('Palais des {famille} connu à {n} %', 'Your palate for {famille}: {n}% known',
                    {'famille': MotsDuPalais.familleAuPluriel(famille), 'n': (palais.connaissance * 100).round()}),
            key: const Key('palais_connu_a'),
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: accentLisible(context, couleur)),
          ),
        ),
        const SizedBox(height: 14),

        // Les courbes de goût (24/12, à la place du radar et de ses tuiles) : une par axe, pleine largeur. Toucher
        // une courbe : ce que les vins goûtés en disent. Aimer deux styles s'y voit, sans moyenne au milieu.
        CourbesDeGout(
          jeux: [jeu],
          avecNombreDeVins: true,
          surAxe: carte == null
              ? null
              : (axe) {
                  final deLaCarte = carte[axe];
                  if (deLaCarte == null) return;
                  Usage.trace('carte_des_gouts_axe');
                  DetailDeLAxeSheet.show(context, deLaCarte, couleur, courbe: jeu.courbes[axe], modifiable: currentProfile.isPrimary);
                },
        ),
        const SizedBox(height: 10),
        Align(alignment: Alignment.centerLeft, child: LegendeDesCourbes(jeux: [jeu])),
        if (poles.length >= 2) ...[
          const SizedBox(height: 14),
          _stylesFavoris(theme, isDark, poles),
        ],
        const SizedBox(height: 20),

        // Proposition d'assouplissement d'une aversion contredite par ≥ 3 vins appréciés (Palais V3).
        if (currentProfile.isPrimary && modeleV3 != null && modeleV3.aversionsAAssouplir.isNotEmpty) ...[
          _bandeauAssouplirAversion(theme, isDark, currentProfile, modeleV3.aversionsAAssouplir.first),
          const SizedBox(height: 16),
        ],

        // Les bouteilles de la cave qui trancheraient ce que les courbes devinent (V2.5 · F3).
        if (!estFamilleV3Dediee)
          BouteillesQuiApprendraient(
            profil: currentProfile,
            couleur: couleur,
            famille: familleV2,
          ),

        // Critique jumeau (corrélation Spearman sur ≥ 5 vins communs, Palais V3/V4).
        if (currentProfile.isPrimary && critiques.any((c) => c.estJumeau)) ...[
          _carteCritiqueJumeau(theme, isDark, critiques.where((c) => c.estJumeau).take(2).toList()),
          const SizedBox(height: 16),
        ],

        // Précision réelle mesurée sur les prédictions enregistrées (Palais V4 · Vague 3).
        if (currentProfile.isPrimary && modeleV3 != null && modeleV3.autoCalibration.estAffichee) ...[
          _carteAutoCalibration(theme, isDark, modeleV3.autoCalibration),
          const SizedBox(height: 20),
        ],

        // Ce que la carte propose de goûter (28/10) : là où elle ne sait pas encore.
        // « À goûter pour préciser votre carte » : pour la sienne seulement (03/12), pas sur celle d'un ami.
        if (carte != null && currentProfile.isPrimary) _aExplorer(theme, familleV2, couleur),

        // Les arômes : des étiquettes, plus des axes (V2.6). La minéralité en est une.
        if (MotsDuPalais.aromesPreferes(currentProfile) case final aromes when aromes.isNotEmpty) ...[
          _AromesPreferes(ids: aromes, nom: currentProfile.isPrimary ? null : currentProfile.name),
          const SizedBox(height: 20),
        ],

        // Profile Tags Summary
        if (currentProfile.favoriteTypes.isNotEmpty ||
            currentProfile.favoriteRegions.isNotEmpty ||
            currentProfile.favoriteGrapes.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF221D2C) : const Color(0xFFFBF8F5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.dividerColor.withAlpha(60)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.favorite_outline, color: Color(0xFF8B1E3F), size: 18),
                    const SizedBox(width: 8),
                    Text(
                      currentProfile.isPrimary
                          ? tr('Vos préférences', 'Your preferences')
                          : tr('Préférences de {nom}', 'Preferences of {nom}', {'nom': currentProfile.name}),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...valeursAfficheesUniques(currentProfile.favoriteTypes).map((t) => _buildChipTag(t, const Color(0xFF8B1E3F))),
                    ...valeursAfficheesUniques(currentProfile.favoriteRegions).map((r) => _buildChipTag(r, const Color(0xFFD4AF37))),
                    ...valeursAfficheesUniques(currentProfile.favoriteGrapes).map((g) => _buildChipTag(g, const Color(0xFF2E7D32))),
                  ],
                ),
                if (currentProfile.dislikedCharacteristics.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr('Évite : {liste}', 'Avoids: {liste}', {'liste': valeursAfficheesUniques(currentProfile.dislikedCharacteristics).join(', ')}),
                    style: const TextStyle(color: Colors.redAccent, fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }

  /// Bandeau discret proposant d'assouplir en 1 tap une aversion contredite par ≥ 3 vins appréciés.
  Widget _bandeauAssouplirAversion(
    ThemeData theme,
    bool isDark,
    TasteProfile profil,
    AversionAttenuee att,
  ) {
    final nVins = (att.nbVinsContradictoires > 0 ? att.nbVinsContradictoires : att.contradictions.round()).clamp(1, 99);
    final nomAxe = MotsDuPalais.nomDe(att.aversion.axe);
    return Container(
      key: const Key('bandeau_assouplir_aversion'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF282032) : const Color(0xFFFFF8E8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD4AF37).withAlpha(140)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(Icons.auto_awesome_outlined, color: Color(0xFFD4AF37), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr(
                'Vous avez aimé {n} vins marqués sur {axe} — assouplir cette aversion ?',
                'You enjoyed {n} wines notable for {axe} — soften this aversion?',
                {'n': nVins, 'axe': nomAxe},
              ),
              style: theme.textTheme.bodySmall?.copyWith(height: 1.3),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () async {
              final conteneur = ProviderScope.containerOf(context, listen: false);
              final restantes = [
                for (final phrase in profil.dislikedCharacteristics)
                  if (!Aversion.dans(phrase).contains(att.aversion)) phrase,
              ];
              await conteneur
                  .read(tasteProfileServiceProvider)
                  .updateProfile(profil.copyWith(dislikedCharacteristics: restantes));
              conteneur.invalidate(tasteProfilesListProvider);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(tr('Aversion assouplie.', 'Aversion softened.')),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
            child: Text(tr('Assouplir', 'Soften')),
          ),
        ],
      ),
    );
  }

  /// Ses styles favoris dans la famille (Palais V4), dès qu'elle en a deux de distincts : chacun en mots, avec les vins
  /// qui le montrent. Les courbes, elles, disent axe par axe ce qui plaît.
  Widget _stylesFavoris(ThemeData theme, bool isDark, List<PoleDePlaisir> poles) {
    return Container(
      key: const ValueKey('styles-favoris'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF221D2C) : const Color(0xFFFBF8F5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withAlpha(70)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Vos {n} styles favoris dans cette famille', 'Your {n} favourite styles in this family', {'n': poles.length}),
            style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          for (final p in poles) ...[
            const SizedBox(height: 8),
            Text(p.libelle, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.3)),
            if (p.exemples.isNotEmpty)
              Text(
                tr('Repères : {ex}', 'Examples: {ex}', {'ex': p.exemples.join(' · ')}),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3),
              ),
          ],
        ],
      ),
    );
  }

  /// Carte « Précision de vos prédictions » (auto-calibration fermée · Palais V4 Vague 3).
  Widget _carteAutoCalibration(ThemeData theme, bool isDark, AutoCalibrationPalais cal) {
    final taux = cal.tauxReussiteRecommandes;
    final phrase = (taux != null && cal.nbRecommandesForts >= 3)
        ? tr(
            'Sur vos {n} bouteilles annoncées à 78 % ou plus, vous en avez aimé {k} ({pct} %).',
            'Out of {n} bottles predicted at 78% or higher, you enjoyed {k} ({pct}%).',
            {
              'n': cal.nbRecommandesForts,
              'k': cal.nbRecommandesAimes,
              'pct': (taux * 100).round(),
            },
          )
        : tr(
            '{n} dégustations suivies avec prédiction pour affiner la calibration de votre palais.',
            '{n} tastings tracked with predictions to refine your palate calibration.',
            {'n': cal.nbPredictionsSuivies},
          );
    return Container(
      key: const ValueKey('carte-auto-calibration'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF221D2C) : const Color(0xFFFBF8F5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2E7D32).withAlpha(110)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_outlined, size: 18, color: Color(0xFF2E7D32)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Fiabilité sur vos dégustations', 'Accuracy on your tastings'),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              if (cal.estActive)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2E7D32).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    tr('Auto-calibré', 'Auto-calibrated'),
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF2E7D32)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(phrase, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
        ],
      ),
    );
  }

  Widget _carteCritiqueJumeau(ThemeData theme, bool isDark, List<AffiniteCritique> jumeaux) {
    return Container(
      key: const Key('carte_critique_jumeau'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF221D2C) : const Color(0xFFFBF8F5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD4AF37).withAlpha(110)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.workspace_premium_outlined, color: Color(0xFFD4AF37), size: 18),
              const SizedBox(width: 8),
              Text(
                tr('Votre critique jumeau', 'Your critic twin'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Basé sur vos notes communes avec les guides œnologiques :',
              'Based on your shared ratings with wine critics:',
            ),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          for (final j in jumeaux)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(j.critique, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  ),
                  Text(
                    tr(
                      'Accord {pct} % · {n} vins',
                      '{pct}% match · {n} wines',
                      {'pct': (((j.spearmanRho + 1.0) / 2.0) * 100).round(), 'n': j.vinsCommuns},
                    ),
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Sa carte des goûts, calculée une fois par journal, profil et famille.
  (Object?, Object?, Object?, Object?, Object?, String, FamilleV3?, Map<String, AxeDeLaCarte>)? _carte;

  /// Sa carte des goûts, tirée du journal ; pour un ami, de ses vins goûtés que le serveur partage entre
  /// amis (03/12) ; nulle pour un proche sans compte (ses notes ne sont nulle part).
  ///
  /// [seulement] : les vins d'une seule des cinq familles du palais, avec le [palais] appris d'elle.
  Map<String, AxeDeLaCarte>? _carteDe(TasteProfile profil, String famille, {FamilleV3? seulement, PalaisDeFamille? palais}) {
    if (!profil.isPrimary) {
      final compte = profil.friendUserId;
      if (compte == null || compte.isEmpty) return null;
      // Gardés tant que l'écran est ouvert : changer d'onglet les redemandait au serveur (28/12).
      _vinsDesAmis[compte] ??= ref.listenManual(vinsGoutesDUnAmiProvider(compte), (_, __) {});
      final journal = ref.watch(vinsGoutesDUnAmiProvider(compte)).valueOrNull ?? const <TastingEntry>[];
      return journal.isEmpty ? null : CarteDesGouts.pour(profil, famille, journal);
    }
    final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
    final corrections = ref.watch(correctionsDeLaCarteProvider).valueOrNull ?? const <String, Map<String, double>>{};
    final favoris = ref.watch(favoriteWineIdsProvider);
    final modele = seulement == null ? null : ref.watch(modelePalaisV3Provider);
    final deja = _carte;
    if (deja != null &&
        identical(deja.$1, journal) &&
        identical(deja.$2, profil) &&
        identical(deja.$3, corrections) &&
        identical(deja.$4, favoris) &&
        identical(deja.$5, modele) &&
        deja.$6 == famille &&
        deja.$7 == seulement) {
      return deja.$8;
    }
    return (_carte = (journal, profil, corrections, favoris, modele, famille, seulement,
        CarteDesGouts.pour(profil, famille, journal,
            corrections: corrections, favoris: favoris, seulement: seulement, palais: palais))).$8;
  }

  /// Jusqu'à trois vins de votre cave à goûter pour préciser la carte : ils devraient
  /// plaire, et ne ressemblent à aucun de ceux qu'on a goûtés. Rien tant qu'il n'y a rien
  /// à proposer dans la cave.
  Widget _aExplorer(ThemeData theme, String famille, Color couleur) {
    final vins = ref.watch(aExplorerProvider(famille)).valueOrNull ?? const <VinAExplorer>[];
    if (vins.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Dans votre cave, pour préciser votre carte', 'From your cellar, to sharpen your map'),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          for (final v in vins)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.inventory_2_outlined, size: 20, color: couleur),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            v.nom,
                            if (v.detail != null) v.detail!,
                          ].join(' · '),
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        const SizedBox(height: 2),
                        Text(v.raison, style: theme.textTheme.bodySmall?.copyWith(height: 1.3)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // =========================================================================
  // MODE 2: OVERLAY (TOUS LES CONVIVES SUPERPOSÉS)
  // =========================================================================
  Widget _buildOverlayView(ThemeData theme, bool isDark, List<TasteProfile> profiles) {
    final famille = _familleV2De(profiles.firstWhere((p) => p.isPrimary, orElse: () => profiles.first));
    final affiches = [
      for (final (i, p) in profiles.indexed)
        if (_overlayVisibility[p.id] ?? true)
          JeuDeCourbes.duProfil(p, famille,
              nom: p.isPrimary ? tr('Moi', 'Me') : p.name, couleur: CouleursDesConvives.de(context, i), carte: _carteDe(p, famille)),
    ];

    return Column(
      children: [
        _choixDeFamille(famille),
        const SizedBox(height: 16),
        // Un trait par personne ; en doré, ce qui plaît à tous.
        CourbesDeGout(jeux: affiches),
        const SizedBox(height: 10),
        LegendeDesCourbes(jeux: affiches),
        const SizedBox(height: 20),

        // Interactive Legend & Visibility Toggles
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF221D2C) : const Color(0xFFFBF8F5),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.dividerColor.withAlpha(60)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    tr('Convives affichés ({n}/{total})', 'Guests shown ({n}/{total})',
                        {'n': affiches.length, 'total': profiles.length}),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () {
                      final allVisible = _overlayVisibility.values.every((v) => v);
                      setState(() {
                        for (final p in profiles) {
                          _overlayVisibility[p.id] = !allVisible;
                        }
                      });
                    },
                    icon: const Icon(Icons.select_all, size: 14),
                    label: Text(
                      tr('Tout cocher / décocher', 'Toggle all'),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: profiles.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final p = entry.value;
                  final color = CouleursDesConvives.de(context, idx);
                  final isVis = _overlayVisibility[p.id] ?? true;

                  return FilterChip(
                    avatar: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    label: Text(_profileLabel(p)),
                    selected: isVis,
                    selectedColor: color.withAlpha(35),
                    showCheckmark: false,
                    labelStyle: TextStyle(
                      fontWeight: isVis ? FontWeight.bold : FontWeight.normal,
                      color: isVis ? accentLisible(context, color) : null,
                    ),
                    onSelected: (val) {
                      HapticFeedback.selectionClick();
                      setState(() => _overlayVisibility[p.id] = val);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFD4AF37).withAlpha(15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFD4AF37).withAlpha(40)),
          ),
          child: Row(
            children: [
              const Icon(Icons.lightbulb_outline, color: Color(0xFFD4AF37), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('En doré, ce qui plaît à tous : un vin placé là met la table d\'accord.', 'In gold, what everyone likes: a wine placed there suits the whole table.'),
                  style: const TextStyle(fontSize: 12, height: 1.35),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // MODE 3: COMPARAISON (DUO & ACCORDS)
  // =========================================================================
  Widget _buildComparisonView(ThemeData theme, bool isDark, List<TasteProfile> profiles) {
    if (profiles.length < 2) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(Icons.people_outline, size: 48, color: Color(0xFF8B1E3F)),
              const SizedBox(height: 12),
              Text(
                tr('Ajoutez au moins 2 convives pour comparer leurs profils gustatifs', 'Add at least 2 guests to compare their taste profiles'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _showAddGuestDialog(context),
                icon: const Icon(Icons.person_add),
                label: Text(
                  tr('Ajouter un invité (ex: Papa, Maman...)', 'Add a guest (e.g. Dad, Mom...)'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final p1 = profiles.firstWhere((p) => p.id == _compareProfileId1, orElse: () => profiles.first);
    final p2 = profiles.firstWhere((p) => p.id == _compareProfileId2, orElse: () => profiles[1]);

    final color1 = CouleursDesConvives.de(context, profiles.indexOf(p1));
    final color2 = CouleursDesConvives.de(context, profiles.indexOf(p2));

    final famille = _familleV2De(p1);
    final affinite = AffiniteDesPalais.comparer(p1, p2, famille);
    final jeux = [
      for (final (p, c) in [(p1, color1), (p2, color2)])
        JeuDeCourbes.duProfil(p, famille, nom: p.isPrimary ? tr('Moi', 'Me') : p.name, couleur: c, carte: _carteDe(p, famille)),
    ];
    // Les traits où ils se retrouvent, parmi ceux que l'on connaît des deux.
    final communs = [
      for (final axe in jeux.first.courbes.keys)
        if (p1.palaisPour(famille).connait(axe) && p2.palaisPour(famille).connait(axe))
          if (TerrainCommun.entre(jeux[0].courbes[axe]!, jeux[1].courbes[axe]!).isNotEmpty) MotsDuPalais.nomDe(axe),
    ];
    final pourcentage = affinite.pourcentage;

    return Column(
      children: [
        // Selectors for Profile 1 and Profile 2
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color1.withAlpha(20),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color1),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: p1.id,
                    isExpanded: true,
                    items: profiles.map((p) {
                      return DropdownMenuItem(
                        value: p.id,
                        child: Text(_profileLabel(p), style: TextStyle(fontWeight: FontWeight.bold, color: accentLisible(context, color1))),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _compareProfileId1 = val);
                    },
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.compare_arrows, color: Color(0xFFD4AF37)),
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color2.withAlpha(20),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color2),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: p2.id,
                    isExpanded: true,
                    items: profiles.map((p) {
                      return DropdownMenuItem(
                        value: p.id,
                        child: Text(_profileLabel(p), style: TextStyle(fontWeight: FontWeight.bold, color: accentLisible(context, color2))),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _compareProfileId2 = val);
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
        _choixDeFamille(famille),
        const SizedBox(height: 16),

        // Deux traits, et en doré ce qui plaît aux deux ; puis la même chose en chiffres (28/10).
        CourbesDeGout(jeux: jeux),
        const SizedBox(height: 10),
        LegendeDesCourbes(jeux: jeux),
        const SizedBox(height: 16),
        Text(tr('Là où vous vous retrouvez', 'Where you meet'),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        for (final axe in jeux.first.courbes.keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              TerrainCommun.phrase(jeux[0].courbes[axe]!, jeux[1].courbes[axe]!, _profileLabel(p2),
                  nomDuPremier: p1.isPrimary ? null : _profileLabel(p1)),
              style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
            ),
          ),
        const SizedBox(height: 20),

        // Compatibility Index Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                color1.withAlpha(30),
                color2.withAlpha(30),
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFD4AF37).withAlpha(80)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD4AF37),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      // Sur un ou deux axes connus des deux, ce n'est qu'une approximation.
                      pourcentage == null
                          ? tr('Affinité à venir', 'Affinity to come')
                          : tr('{pct} % d\'affinité', '{pct}% affinity',
                              {'pct': '${affinite.axesCompares < 3 ? '≈' : ''}${pourcentage.toStringAsFixed(0)}'}),
                      style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      // On parle à la personne : « Votre compatibilité avec Caro », pas « Moi & Caro ».
                      p1.isPrimary || p2.isPrimary
                          ? tr('Votre compatibilité avec {b}', 'Your compatibility with {b}',
                              {'b': p1.isPrimary ? p2.name : p1.name})
                          : tr('Compatibilité {a} & {b}', 'Compatibility {a} & {b}', {'a': p1.name, 'b': p2.name}),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Points communs
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_circle_outline, color: Color(0xFF2E7D32), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      // « Pas de goût franc en commun » contredisait la zone dorée quand les courbes se recoupent.
                      affinite.enCommun.isEmpty && communs.isNotEmpty
                          ? (p1.isPrimary || p2.isPrimary
                              ? tr('Vos goûts se recoupent sur {traits}.', 'Your tastes overlap on {traits}.', {'traits': MotsDuPalais.liste(communs)})
                              : tr('Leurs goûts se recoupent sur {traits}.', 'Their tastes overlap on {traits}.', {'traits': MotsDuPalais.liste(communs)}))
                          : affinite.phraseEnCommun,
                      style: const TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Divergences
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: Color(0xFF1E88E5), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      affinite.phraseEcarts,
                      style: const TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              // Sommelier Ideal Bottle
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.auto_awesome, color: Color(0xFFD4AF37), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Recommandation Sommelier pour ce duo :', 'Sommelier Recommendation for this duo:'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFFD4AF37)),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          affinite.vinIdeal,
                          style: const TextStyle(fontSize: 12.5, height: 1.4, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // L'axe que ni l'un ni l'autre n'a encore montré, et la bouteille qui le trancherait (F2).
        PourVousConnaitreTousLesDeux(a: p1, b: p2),
      ],
    );
  }

  Widget _buildChipTag(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(60)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentLisible(context, color)),
      ),
    );
  }

  void _showAddGuestDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final dialogTitle = tr('Ajouter un proche / invité', 'Add a friend / guest');

    final nameLabel = tr('Prénom / Nom du convive *', 'Guest Name *');

    final nameHint = tr('ex. Papa, Maman…', 'e.g. Dad, Mom…');

    final notesLabel = tr('Notes ou préférences (optionnel)', 'Notes or preferences (optional)');

    final notesHint = tr('ex: Préfère les rouges charpentés et les vins du Sud', 'e.g. Prefers full-bodied reds and Southern wines');

    final cancelText = tr('Annuler', 'Cancel');

    final createText = tr('Créer le profil', 'Create profile');

    showDialog(
      context: context,
      builder: (ctx) => LibereALaFermeture(
        controleurs: [nameCtrl, notesCtrl],
        child: AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.person_add, color: Color(0xFF8B1E3F)),
              const SizedBox(width: 10),
              Text(dialogTitle),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: nameLabel,
                  hintText: nameHint,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: InputDecoration(
                  labelText: notesLabel,
                  hintText: notesHint,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(cancelText),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
              onPressed: () async {
                final conteneur = ProviderScope.containerOf(context, listen: false);
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final service = conteneur.read(tasteProfileServiceProvider);
                final newP = await service.addProfile(
                  name: name,
                  notes: notesCtrl.text.trim().isNotEmpty ? notesCtrl.text.trim() : (tr('Ajouté par l\'utilisateur', 'Added by user')),
                );
                conteneur.invalidate(tasteProfilesListProvider);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) setState(() => _selectedProfileId = newP.id);
              },
              child: Text(createText),
            ),
          ],
        ),
      ),
    );
  }
}

/// Les arômes qu'une personne cite le plus, en étiquettes (V2.6).
class _AromesPreferes extends StatelessWidget {
  final List<String> ids;

  /// Le prénom d'un proche ; nul pour soi (« que vous citez »).
  final String? nom;

  const _AromesPreferes({required this.ids, this.nom});

  @override
  Widget build(BuildContext context) {
    final options = {for (final o in TastingQuestionnaireResult.getAromaOptions(AppLocalizations.of(context))) o.id: o};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          nom == null
              ? tr('Les arômes que vous citez le plus', 'The aromas you mention most')
              : tr('Les arômes que {nom} cite le plus', 'The aromas {nom} mentions most', {'nom': nom}),
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final id in ids)
              if (options[id] case final o?)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Text(o.emoji),
                  label: Text(o.label, style: const TextStyle(fontSize: 12)),
                ),
          ],
        ),
      ],
    );
  }
}
