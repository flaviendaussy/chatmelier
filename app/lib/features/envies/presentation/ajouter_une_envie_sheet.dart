import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../cellar/domain/wine.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import '../../recherche/domain/recherche_de_vin.dart';
import '../../scan/data/scan_service.dart';
import '../../scan/domain/scan_result.dart';
import '../../scan/presentation/est_ce_pour_moi.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../data/envies_repository.dart';
import '../domain/envie_vin.dart';

/// Ajouter une envie en tapant son nom (retours du 07/12) : « tempier bandol rouge 2019 », millésime
/// facultatif ; la recherche IA trouve le vin et complète sa fiche, et dit à quel point il irait à votre
/// palais. Rien de trouvé avec certitude : on l'ajoute tel quel, sans rien inventer.
class AjouterUneEnvieSheet extends ConsumerStatefulWidget {
  /// La recherche ; par défaut `vin_depuis_texte` (avec Google). Remplaçable pour les essais.
  final Future<ScanResult> Function(String texte)? chercher;

  const AjouterUneEnvieSheet({super.key, this.chercher});

  /// Rend vrai si une envie a été ajoutée.
  static Future<bool> montrer(BuildContext context, {Future<ScanResult> Function(String)? chercher}) async =>
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => AjouterUneEnvieSheet(chercher: chercher),
      ) ==
      true;

  /// Le millésime écrit dans le texte (« … 2019 »), s'il y en a un plausible.
  static int? millesimeDans(String texte) {
    final m = RegExp(r'\b(18[5-9]\d|19\d\d|20\d\d)\b').allMatches(texte).lastOrNull;
    final a = m == null ? null : int.tryParse(m.group(1)!);
    return a != null && a <= DateTime.now().year ? a : null;
  }

  /// La recherche n'a rien trouvé de plus que le texte (hors ligne : le texte revient tel quel).
  static bool rienDePlus(ScanResult r, String texte) =>
      (r.producer ?? '').trim().isEmpty && r.wineType.trim().isEmpty && r.name.trim() == texte.trim();

  /// Le vin trouvé, pour le juger comme devant le rayon.
  static Wine commeVin(ScanResult r, String texte) => Wine(
        id: 'envie',
        name: r.name,
        producer: r.producer ?? '',
        type: r.wineType,
        country: r.country,
        region: r.region,
        appellation: r.appellation ?? '',
        classification: r.classification,
        vintage: r.vintage ?? millesimeDans(texte),
        alcoholPct: r.alcoholPct,
        grapes: r.grapes,
      );

  @override
  ConsumerState<AjouterUneEnvieSheet> createState() => _AjouterUneEnvieSheetState();
}

class _AjouterUneEnvieSheetState extends ConsumerState<AjouterUneEnvieSheet> {
  final _texte = TextEditingController();
  final _note = TextEditingController();
  bool _enCours = false;
  bool _introuvable = false;
  ScanResult? _trouve;
  List<ResultatDeRecherche> _suggestionsLocales = const [];

  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFD4AF37);

  @override
  void initState() {
    super.initState();
    RechercheDeVin.preparer();
  }

  void _mettreAJourSuggestions(String texte) {
    final q = texte.trim();
    if (q.length < 2) {
      _suggestionsLocales = const [];
      return;
    }
    final groupes = RechercheDeVin.chercher(q, parGroupe: 4);
    final liste = <ResultatDeRecherche>[];
    for (final (origine, items) in groupes) {
      if (origine == OrigineDuResultat.domaine ||
          origine == OrigineDuResultat.appellation ||
          origine == OrigineDuResultat.vin) {
        for (final it in items.take(3)) {
          liste.add(it);
          if (liste.length >= 6) break;
        }
      }
      if (liste.length >= 6) break;
    }
    _suggestionsLocales = liste;
  }

  Future<void> _ajouterSuggestionLocale(ResultatDeRecherche res) async {
    final note = _note.text.trim();
    final messager = ScaffoldMessenger.maybeOf(context);
    try {
      if (res.origine == OrigineDuResultat.domaine && res.domaine != null) {
        final d = res.domaine!;
        await ref.read(enviesRepositoryProvider).ajouter(
              typeEnvie: TypeEnvie.domaine,
              domaineId: d.id,
              pays: d.pays,
              nomLibre: d.nomOfficiel,
              producteur: d.nomOfficiel,
              region: d.region,
              note: note.isEmpty ? null : note,
              source: 'manuel',
            );
      } else if (res.origine == OrigineDuResultat.appellation) {
        final fiche = CarnetTerroirResolver.trouverFiche(appellation: res.titre, nom: res.titre);
        await ref.read(enviesRepositoryProvider).ajouter(
              typeEnvie: TypeEnvie.appellation,
              terroirId: fiche?.id,
              pays: fiche?.pays,
              nomLibre: fiche?.nomOfficiel ?? res.titre,
              couleur: res.type,
              region: fiche?.region ?? res.detail,
              note: note.isEmpty ? null : note,
              source: 'manuel',
            );
      } else {
        final f = res.fiche();
        await ref.read(enviesRepositoryProvider).ajouter(
              typeEnvie: TypeEnvie.vin,
              nomLibre: f?.name ?? res.titre,
              producteur: f?.producer,
              millesime: f?.vintage ?? AjouterUneEnvieSheet.millesimeDans(_texte.text.trim()),
              couleur: (f?.wineType ?? res.type ?? '').isEmpty ? null : (f?.wineType ?? res.type),
              region: (f?.appellation ?? '').isNotEmpty ? f!.appellation : f?.region,
              pays: f?.country,
              note: note.isEmpty ? null : note,
              source: 'manuel',
            );
      }
      ref.invalidate(enviesProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  @override
  void dispose() {
    _texte.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _chercher() async {
    final texte = _texte.text.trim();
    if (texte.isEmpty || _enCours) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enCours = true;
      _introuvable = false;
      _trouve = null;
    });
    ScanResult? r;
    try {
      final chercher = widget.chercher ?? ScanService(ref.read(supabaseProvider)).analyzeWineFromText;
      r = await chercher(texte);
      if (AjouterUneEnvieSheet.rienDePlus(r, texte)) r = null;
    } on VinNonReconnu {
      r = null;
    } catch (_) {
      r = null;
    }
    if (!mounted) return;
    setState(() {
      _enCours = false;
      _trouve = r;
      _introuvable = r == null;
    });
  }

  Future<void> _ajouter({required bool telQuel}) async {
    final texte = _texte.text.trim();
    if (texte.isEmpty) return;
    final r = telQuel ? null : _trouve;
    final note = _note.text.trim();
    final messager = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(enviesRepositoryProvider).ajouter(
            nomLibre: r?.name.trim().isNotEmpty == true ? r!.name : texte,
            producteur: r?.producer,
            millesime: r?.vintage ?? AjouterUneEnvieSheet.millesimeDans(texte),
            couleur: (r?.wineType ?? '').isEmpty ? null : r!.wineType,
            region: (r?.appellation ?? '').isNotEmpty ? r!.appellation : ((r?.region ?? '').isEmpty ? null : r!.region),
            note: note.isEmpty ? null : note,
            source: 'manuel',
          );
      ref.invalidate(enviesProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _trouve;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Ajouter une envie', 'Add to wishlist'),
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('envie-texte'),
              controller: _texte,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _chercher(),
              onChanged: (v) => setState(() {
                _trouve = null;
                _introuvable = false;
                _mettreAJourSuggestions(v);
              }),
              decoration: InputDecoration(
                labelText: tr('Vin, domaine ou appellation ?', 'Wine, estate or appellation?'),
                hintText: tr('ex. Tempier, Dão, Bandol 2019…', 'e.g. Tempier, Dão, Bandol 2019…'),
                helperText: tr('Résultats hors-ligne instantanés (domaine, appellation ou vin précis).',
                    'Instant offline suggestions (estate, appellation or specific wine).'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_suggestionsLocales.isNotEmpty && r == null && !_enCours) ...[
              const SizedBox(height: 8),
              for (final s in _suggestionsLocales)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    key: ValueKey('envie-suggestion-${s.origine.name}-${s.titre}'),
                    dense: true,
                    leading: Icon(
                      switch (s.origine) {
                        OrigineDuResultat.domaine => Icons.villa_outlined,
                        OrigineDuResultat.appellation => Icons.map_outlined,
                        _ => Icons.wine_bar_outlined,
                      },
                      color: _or,
                      size: 20,
                    ),
                    title: Text(s.titre, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    subtitle: Text(
                      '${switch (s.origine) {
                        OrigineDuResultat.domaine => tr('Domaine', 'Estate'),
                        OrigineDuResultat.appellation => tr('Appellation', 'Appellation'),
                        _ => tr('Vin', 'Wine'),
                      }} · ${s.detail}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    trailing: const Icon(Icons.bookmark_add_outlined, size: 19),
                    onTap: () => _ajouterSuggestionLocale(s),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            if (r == null && !_introuvable)
              FilledButton.icon(
                key: const ValueKey('chercher-envie'),
                style: FilledButton.styleFrom(backgroundColor: _bordeaux, minimumSize: const Size.fromHeight(46)),
                onPressed: _texte.text.trim().isEmpty || _enCours ? null : _chercher,
                icon: _enCours
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.travel_explore),
                label: Text(_enCours ? tr('Je le cherche…', 'Looking it up…') : tr('Trouver ce vin', 'Find this wine')),
              ),
            if (_introuvable) ...[
              Text(
                tr('Je ne l\'ai pas trouvé avec certitude : vous pouvez l\'ajouter tel quel, rien ne sera inventé.',
                    'I could not find it with certainty: you can add it as typed, nothing will be made up.'),
                style: theme.textTheme.bodyMedium,
              ),
            ],
            if (r != null) _fiche(theme, r),
            if (r != null || _introuvable) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                decoration: InputDecoration(
                  labelText: tr('Note ou contexte (facultatif)', 'Note or context (optional)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('ajouter-envie'),
                style: FilledButton.styleFrom(backgroundColor: _bordeaux, minimumSize: const Size.fromHeight(46)),
                onPressed: () => _ajouter(telQuel: r == null),
                icon: const Icon(Icons.bookmark_add_outlined),
                label: Text(r == null ? tr('Ajouter tel quel', 'Add as typed') : tr('Ajouter à mes envies', 'Add to my wishlist')),
              ),
              if (r != null)
                TextButton(
                  key: const ValueKey('ajouter-tel-quel'),
                  onPressed: () => _ajouter(telQuel: true),
                  child: Text(tr('Ce n\'est pas ce vin : l\'ajouter tel que je l\'ai tapé', 'Not this wine: add it as I typed it')),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _fiche(ThemeData theme, ScanResult r) {
    final texte = _texte.text.trim();
    final vin = AjouterUneEnvieSheet.commeVin(r, texte);
    final palais = ref.watch(tasteProfilesListProvider).valueOrNull?.where((p) => p.isPrimary).firstOrNull;
    final e = EstCePourMoi.juger(vin, palais, modeleV3: ref.watch(modelePalaisV3Provider));
    final lieu = [r.appellation, r.region, r.country].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().join(' · ');
    return Container(
      key: const ValueKey('envie-trouvee'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _bordeaux.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [r.name, if (vin.vintage != null) '${vin.vintage}'].join(' '),
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          if ((r.producer ?? '').trim().isNotEmpty) Text(r.producer!.trim(), style: theme.textTheme.bodyMedium),
          if (lieu.isNotEmpty) Text(lieu, style: theme.textTheme.bodySmall),
          if ((r.summary ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(r.summary!.trim(), style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 8),
          if (e != null)
            Text(
              key: const ValueKey('envie-pour-votre-palais'),
              e.raisons.firstOrNull == null
                  ? tr('Pour votre palais : {p} % — {verdict}', 'For your palate: {p}% — {verdict}',
                      {'p': e.score.round(), 'verdict': ExplicationDuScore.verdict(e.score)})
                  : tr('Pour votre palais : {p} % — {verdict} : {raison}', 'For your palate: {p}% — {verdict}: {raison}', {
                      'p': e.score.round(),
                      'verdict': ExplicationDuScore.verdict(e.score),
                      'raison': e.raisons.first.phrase,
                    }),
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            )
          else
            Text(
              tr('Je ne connais pas encore assez votre palais pour dire s\'il vous ira.',
                  'I don\'t know your palate well enough yet to say whether it will suit you.'),
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
