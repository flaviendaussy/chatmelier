import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../menu_scan/presentation/palais_express.dart';
import '../data/palais_v3_provider.dart';
import '../data/taste_profile_service.dart';
import '../data/tasting_comparisons_repository.dart';
import '../domain/taste_profile.dart';
import '../domain/v3/bradley_terry.dart';
import '../domain/v3/cold_start_v3.dart';
import '../domain/v3/familles_v3.dart';

enum _ModeColdStart { curseurs, duels, debutant }

/// Le palais de départ, proposé une fois à la première ouverture (retour du 28/09, enrichi V3).
///
/// Propose trois portes d'entrée complémentaires selon le niveau de la personne :
/// - **Curseurs** : cinq curseurs en mots simples (`PalaisExpress`), sans jargon.
/// - **Duels** : 5 duels rapides sélectionnés activement (Bradley-Terry) parmi les 16 vins archétypes.
/// - **Débutant** : 3 repères boissons du quotidien (café noir, agrumes/poire, sec/doux),
///   bornés à `m = 1.5` et qui s'effacent automatiquement dès 3 vraies dégustations.
class PalaisDeDepartSheet extends ConsumerStatefulWidget {
  const PalaisDeDepartSheet({super.key});

  static const cleDejaPropose = 'chatmelier_palais_de_depart_propose';

  /// Un palais qui n'a encore rien vécu : ni dégustation notée, ni palais de départ, ni assez d'observations.
  static bool estVierge(TasteProfile palais) =>
      palais.questionnairesCompleted == 0 && palais.palaisDeDepart.isEmpty && !palais.isWellProvided;

  /// Un palais établi : assez de vins notés pour que les duels ne fassent plus que le brouiller.
  static bool estEtabli(TasteProfile palais) => palais.questionnairesCompleted >= 3;

  /// Avant de redessiner un palais établi, on prévient (retour du 07/12) ; Annuler vient en premier.
  /// Rend vrai si l'on peut continuer. Palais illisible : on laisse faire, comme avant.
  static Future<bool> _accordPourRedessiner(BuildContext context) async {
    TasteProfile palais;
    try {
      palais = await ProviderScope.containerOf(context, listen: false)
          .read(tasteProfileServiceProvider)
          .getPrimaryProfile()
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      return true;
    }
    if (!estEtabli(palais) || !context.mounted) return context.mounted;
    final n = palais.questionnairesCompleted;
    final oui = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('avertir-palais-etabli'),
        title: Text(tr('Votre palais est déjà dessiné', 'Your palate is already drawn')),
        content: Text(tr(
          'Il s\'appuie sur {n} vins que vous avez notés. Le redessiner par des duels peut le fausser : vos notes en disent plus long. Tout recommencer quand même ?',
          'It rests on {n} wines you have rated. Redrawing it with duels may skew it: your ratings say more. Start over anyway?',
          {'n': n},
        )),
        actions: [
          FilledButton(
            key: const ValueKey('palais-etabli-annuler'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Annuler', 'Cancel')),
          ),
          TextButton(
            key: const ValueKey('palais-etabli-continuer'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Recommencer', 'Start over')),
          ),
        ],
      ),
    );
    return oui == true;
  }

  /// Montre la feuille, au premier plan : c'est seulement là que la proposition compte comme faite.
  static Future<void> montrer(BuildContext context) async {
    try {
      if (!await _accordPourRedessiner(context)) return;
      if (!context.mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (!context.mounted) return;
      await prefs.setBool(cleDejaPropose, true);
      if (!context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const PalaisDeDepartSheet(),
      );
    } catch (e) {
      AppLogger.warning('PROFILE', 'Palais de départ non proposé: $e');
    }
  }

  @override
  ConsumerState<PalaisDeDepartSheet> createState() => _PalaisDeDepartSheetState();
}

class _PalaisDeDepartSheetState extends ConsumerState<PalaisDeDepartSheet> {
  static const _aversionsDuProfil = {
    'tanin': 'Trop tannique',
    'boisé': 'Trop boisé',
    'acide': 'Trop acide',
    'sucré': 'Trop sucré',
  };

  static const _nbDuelsCible = 5;

  _ModeColdStart _mode = _ModeColdStart.curseurs;
  bool _enregistrement = false;

  // État des duels Bradley-Terry (rouge + blancSec).
  ModeleBradleyTerry _btRouge = ModeleBradleyTerry.initial();
  ModeleBradleyTerry _btBlanc = ModeleBradleyTerry.initial();
  final Set<String> _pairesPosees = {};
  final List<ComparaisonV3> _duelsEnregistres = [];
  (ArchetypeVinV3, ArchetypeVinV3)? _paireCourante;

  // État de la voie Débutant (3 repères boissons).
  ReponseCafeChocolat? _cafeChocolat;
  ReponseAgrumesPoire? _agrumesPoire;
  ReponseCidreThe? _cidreThe;

  @override
  void initState() {
    super.initState();
    _preparerProchainDuel();
  }

  void _preparerProchainDuel() {
    // Alterner rouges et blancs secs (3 rouges + 2 blancs secs) pour couvrir les deux familles.
    final fam = _duelsEnregistres.length.isEven ? FamilleV3.rouge : FamilleV3.blancSec;
    final modele = fam == FamilleV3.rouge ? _btRouge : _btBlanc;
    final candidats = ColdStartV3.archetypesPourFamille(fam);
    var paire = modele.choisirProchainDuel<ArchetypeVinV3>(
      candidats,
      (a) => a.vecteur,
      pairesDejaPosees: _pairesPosees,
      idDe: (a) => a.id,
    );
    if (paire == null) {
      final autreFam = fam == FamilleV3.rouge ? FamilleV3.blancSec : FamilleV3.rouge;
      final autreModele = autreFam == FamilleV3.rouge ? _btRouge : _btBlanc;
      paire = autreModele.choisirProchainDuel<ArchetypeVinV3>(
        ColdStartV3.archetypesPourFamille(autreFam),
        (a) => a.vecteur,
        pairesDejaPosees: _pairesPosees,
        idDe: (a) => a.id,
      );
    }
    _paireCourante = paire;
  }

  void _choisirDuel(
    ArchetypeVinV3 a,
    ArchetypeVinV3 b, {
    IssueDuel issue = IssueDuel.aGagne,
  }) {
    setState(() {
      _pairesPosees.add(ModeleBradleyTerry.cleDePaire(a.id, b.id));
      final comp = ComparaisonV3(
        famille: a.famille,
        winnerVector: a.vecteur,
        loserVector: b.vecteur,
        context: 'onboarding_duel',
        weight: 1.0,
        createdAt: DateTime.now(),
        issue: issue,
      );
      _duelsEnregistres.add(comp);
      if (issue == IssueDuel.aGagne) {
        if (a.famille == FamilleV3.rouge) {
          _btRouge = _btRouge.mettreAJour(a.vecteur, b.vecteur);
        } else {
          _btBlanc = _btBlanc.mettreAJour(a.vecteur, b.vecteur);
        }
      }
      if (_duelsEnregistres.length < _nbDuelsCible) {
        _preparerProchainDuel();
      } else {
        _paireCourante = null;
      }
    });
  }

  void _annulerDernierDuel() {
    if (_duelsEnregistres.isEmpty) return;
    setState(() {
      _duelsEnregistres.removeLast();
      _btRouge = ModeleBradleyTerry.entrainer([
        for (final c in _duelsEnregistres)
          if (c.famille == FamilleV3.rouge) c,
      ]);
      _btBlanc = ModeleBradleyTerry.entrainer([
        for (final c in _duelsEnregistres)
          if (c.famille != FamilleV3.rouge) c,
      ]);
      _preparerProchainDuel();
    });
  }

  Future<void> _validerDuels() async {
    if (_enregistrement || _duelsEnregistres.isEmpty) return;
    setState(() => _enregistrement = true);
    try {
      final conteneur = ProviderScope.containerOf(context, listen: false);
      // Les duels vivent dans `tasting_comparisons` (Palais V3) sans être dupliqués dans `palaisDeDepart`
      // (ce qui écrasait les axes blancs par les axes rouges et les comptait en double).
      await conteneur.read(tastingComparisonsRepositoryProvider).enregistrerLot(_duelsEnregistres);
      AppLogger.info('USAGE', 'palais_de_depart_duels_v3');
      conteneur.invalidate(tastingComparisonsProvider);
      conteneur.invalidate(modelePalaisV3Provider);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      AppLogger.warning('PALAIS_V3', 'Erreur enregistrement duels : $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Impossible d\'enregistrer vos choix pour le moment.', 'Could not save your choices right now.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _enregistrement = false);
    }
  }

  Future<void> _validerDebutant() async {
    final reperes = ReperesBoissons(
      cafeChocolat: _cafeChocolat,
      agrumesPoire: _agrumesPoire,
      cidreThe: _cidreThe,
    );
    if (_enregistrement || !reperes.estRenseigne) return;
    setState(() => _enregistrement = true);
    try {
      final conteneur = ProviderScope.containerOf(context, listen: false);
      // Persisté dans SharedPreferences ET sur le profil principal (`TasteProfile.reperesBoissons`,
      // synchronisé entre appareils via `PalaisDistant`), sans polluer `palaisDeDepart` afin que
      // l'effacement automatique après 3 dégustations fonctionne réellement.
      await conteneur.read(tastingComparisonsRepositoryProvider).enregistrerReperesBoissons(reperes);
      final service = conteneur.read(tasteProfileServiceProvider);
      final profils = await service.getProfiles();
      final principal = profils.where((p) => p.isPrimary).firstOrNull;
      if (principal != null) {
        await service.updateProfile(principal.copyWith(reperesBoissons: reperes));
      }
      AppLogger.info('USAGE', 'palais_de_depart_debutant_v3');
      conteneur.invalidate(reperesBoissonsProvider);
      conteneur.invalidate(tasteProfilesListProvider);
      conteneur.invalidate(modelePalaisV3Provider);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      AppLogger.warning('PALAIS_V3', 'Erreur enregistrement repères boissons : $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Impossible d\'enregistrer vos repères pour le moment.', 'Could not save your preferences right now.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _enregistrement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fr = Localizations.localeOf(context).languageCode == 'fr';
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      decoration: const BoxDecoration(
        color: Color(0xFF1E1728),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              trSi(fr, 'Dessinez votre palais de départ', 'Sketch your starting palate'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              trSi(
                fr,
                'Trente secondes, facultatif. Chatmelier s\'en sert comme point de départ, sans y croire aveuglément : vos vraies dégustations le corrigeront très vite.',
                'Thirty seconds, optional. Chatmelier uses it as a starting point, not as gospel: your real tastings will correct it quickly.',
              ),
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<_ModeColdStart>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.selected) ? const Color(0xFF1E1728) : Colors.white70,
                  ),
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.selected) ? const Color(0xFFD4AF37) : const Color(0xFF2B2238),
                  ),
                ),
                segments: [
                  ButtonSegment(
                    value: _ModeColdStart.curseurs,
                    label: Text(trSi(fr, 'Curseurs', 'Sliders'), style: const TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: _ModeColdStart.duels,
                    label: Text(trSi(fr, 'Duels', 'Duels'), style: const TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: _ModeColdStart.debutant,
                    label: Text(trSi(fr, 'Débutant', 'Beginner'), style: const TextStyle(fontSize: 12)),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ),
            const SizedBox(height: 14),
            switch (_mode) {
              _ModeColdStart.curseurs => PalaisExpress(
                  isFr: fr,
                  libelleValider: trSi(fr, 'Enregistrer mon palais de départ', 'Save my starting palate'),
                  libelleRefus: trSi(fr, 'Plus tard', 'Later'),
                  onJusteMonPrenom: () => Navigator.of(context).pop(),
                  onValider: (p) async {
                    final conteneur = ProviderScope.containerOf(context, listen: false);
                    await conteneur.read(tasteProfileServiceProvider).enregistrerPalaisDeDepart(
                      axes: p.dits,
                      couleurs: p.couleurs.toList(),
                      aversions: [for (final a in p.aversions) _aversionsDuProfil[a] ?? a],
                    );
                    AppLogger.info('USAGE', 'palais_de_depart');
                    conteneur.invalidate(tasteProfilesListProvider);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
              _ModeColdStart.duels => _vueDuels(fr),
              _ModeColdStart.debutant => _vueDebutant(fr),
            },
          ],
        ),
      ),
    );
  }

  Widget _vueDuels(bool fr) {
    final paire = _paireCourante;
    final fini = _duelsEnregistres.length >= _nbDuelsCible || paire == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          fini
              ? trSi(fr, 'Vos 5 duels sont prêts !', 'Your 5 duels are ready!')
              : trSi(
                  fr,
                  'Duel {n} / {total} — Lequel vous attire le plus ce soir ?',
                  'Duel {n} / {total} — Which appeals to you more tonight?',
                  {'n': _duelsEnregistres.length + 1, 'total': _nbDuelsCible},
                ),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 10),
        if (!fini) ...[
          _carteDuel(paire.$1, () => _choisirDuel(paire.$1, paire.$2)),
          const SizedBox(height: 8),
          Center(
            child: Text(
              trSi(fr, 'ou', 'or'),
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
          const SizedBox(height: 8),
          _carteDuel(paire.$2, () => _choisirDuel(paire.$2, paire.$1)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('duel-les-deux'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD4AF37),
                    side: BorderSide(color: const Color(0xFFD4AF37).withAlpha(110)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _choisirDuel(paire.$1, paire.$2, issue: IssueDuel.lesDeux),
                  child: Text(trSi(fr, 'J\'aime les deux', 'I like both'), style: const TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('duel-aucun'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _choisirDuel(paire.$1, paire.$2, issue: IssueDuel.aucun),
                  child: Text(trSi(fr, 'Aucun des deux', 'Neither'), style: const TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF2B2238),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFD4AF37).withAlpha(140)),
            ),
            child: Text(
              trSi(
                fr,
                'Chatmelier a déjà une première boussole sur vos équilibres. Vos prochaines dégustations la rendront encore plus précise.',
                'Chatmelier now has a first compass for your preferences. Your upcoming tastings will sharpen it further.',
              ),
              style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.35),
            ),
          ),
          const SizedBox(height: 14),
        ],
        Row(
          children: [
            if (_duelsEnregistres.isNotEmpty)
              TextButton.icon(
                onPressed: _annulerDernierDuel,
                icon: const Icon(Icons.undo, size: 16, color: Colors.white70),
                label: Text(trSi(fr, 'Retour', 'Back'), style: const TextStyle(color: Colors.white70)),
              )
            else
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(trSi(fr, 'Plus tard', 'Later'), style: const TextStyle(color: Colors.white70)),
              ),
            const Spacer(),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: const Color(0xFF1E1728)),
              onPressed: (_duelsEnregistres.length >= 2 && !_enregistrement) ? _validerDuels : null,
              child: Text(trSi(fr, 'Enregistrer', 'Save')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _carteDuel(ArchetypeVinV3 vin, VoidCallback onTap) {
    return Material(
      color: const Color(0xFF2B2238),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      vin.nom,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5),
                    ),
                  ),
                  Text(
                    vin.region,
                    style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(vin.description, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vueDebutant(bool fr) {
    Widget puce<T>({
      required String label,
      required T valeur,
      required T? courant,
      required ValueChanged<T> onSelect,
    }) {
      final sel = courant == valeur;
      return ChoiceChip(
        label: Text(label, style: TextStyle(fontSize: 12, color: sel ? const Color(0xFF1E1728) : Colors.white)),
        selected: sel,
        selectedColor: const Color(0xFFD4AF37),
        backgroundColor: const Color(0xFF2B2238),
        onSelected: (_) => onSelect(valeur),
      );
    }

    final aRepondu = _cafeChocolat != null || _agrumesPoire != null || _cidreThe != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          trSi(fr, '1. Café noir sans sucre ou chocolat noir 85 % ?', '1. Black unsweetened coffee or 85% dark chocolate?'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            puce(label: trSi(fr, 'J\'aime beaucoup', 'Love it'), valeur: ReponseCafeChocolat.aime, courant: _cafeChocolat, onSelect: (v) => setState(() => _cafeChocolat = v)),
            puce(label: trSi(fr, 'Sans avis', 'Neutral'), valeur: ReponseCafeChocolat.neutre, courant: _cafeChocolat, onSelect: (v) => setState(() => _cafeChocolat = v)),
            puce(label: trSi(fr, 'Trop amer pour moi', 'Too bitter for me'), valeur: ReponseCafeChocolat.rejette, courant: _cafeChocolat, onSelect: (v) => setState(() => _cafeChocolat = v)),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          trSi(fr, '2. Plutôt pamplemousse / citron pressé ou poire bien mûre ?', '2. Rather grapefruit / fresh lemon or ripe pear?'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            puce(label: trSi(fr, 'Agrumes vifs', 'Crisp citrus'), valeur: ReponseAgrumesPoire.agrumes, courant: _agrumesPoire, onSelect: (v) => setState(() => _agrumesPoire = v)),
            puce(label: trSi(fr, 'Les deux', 'Both'), valeur: ReponseAgrumesPoire.neutre, courant: _agrumesPoire, onSelect: (v) => setState(() => _agrumesPoire = v)),
            puce(label: trSi(fr, 'Poire mûre & ronde', 'Ripe, soft pear'), valeur: ReponseAgrumesPoire.poireMure, courant: _agrumesPoire, onSelect: (v) => setState(() => _agrumesPoire = v)),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          trSi(fr, '3. Cidre brut / thé sans sucre ou boissons douces ?', '3. Dry cider / unsweetened tea or sweeter drinks?'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            puce(label: trSi(fr, 'Plutôt sec', 'Rather dry'), valeur: ReponseCidreThe.secBrut, courant: _cidreThe, onSelect: (v) => setState(() => _cidreThe = v)),
            puce(label: trSi(fr, 'Selon le moment', 'Depends'), valeur: ReponseCidreThe.neutre, courant: _cidreThe, onSelect: (v) => setState(() => _cidreThe = v)),
            puce(label: trSi(fr, 'Plutôt doux', 'Rather sweet'), valeur: ReponseCidreThe.douxSucre, courant: _cidreThe, onSelect: (v) => setState(() => _cidreThe = v)),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          trSi(
            fr,
            'Ces repères ne pèsent qu\'au début et s\'effacent complètement après vos 3 premières dégustations.',
            'These anchors only guide your start and fade out completely after your first 3 tastings.',
          ),
          style: const TextStyle(color: Colors.white54, fontSize: 11.5),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(trSi(fr, 'Plus tard', 'Later'), style: const TextStyle(color: Colors.white70)),
            ),
            const Spacer(),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD4AF37), foregroundColor: const Color(0xFF1E1728)),
              onPressed: (aRepondu && !_enregistrement) ? _validerDebutant : null,
              child: Text(trSi(fr, 'Enregistrer mes repères', 'Save my anchors')),
            ),
          ],
        ),
      ],
    );
  }
}
