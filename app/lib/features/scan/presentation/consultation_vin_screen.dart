import '../../../shared/providers/auth_provider.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/chatmelier_waiting_stage.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';
import '../../../shared/widgets/gaussian_drinking_curve.dart';
import '../../../shared/widgets/google_search_suggestions_bar.dart';
import '../../../shared/widgets/grape_chart.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/presentation/palais_de_depart_sheet.dart';
import '../../auth/presentation/widgets/vin_sur_mes_courbes.dart';
import '../../cellar/domain/apogee_saisie.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/type_de_vin.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_service_advisor.dart';
import '../../chat/domain/sujet_de_chat.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../sharing/domain/vin_partage.dart';
import '../../sharing/presentation/partager_vin_sheet.dart';
import '../../sommelier/domain/profil_du_vin.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/presentation/carnet_terroir_sheet.dart';
import '../../terroir/presentation/widgets/terroir_resume_card.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../journal/presentation/tasting_entry_detail_screen.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import '../data/historique_consultations.dart';
import '../data/scan_service.dart';
import '../domain/completion_par_le_web.dart';
import '../domain/correspondance_en_cave.dart';
import '../domain/mode_de_scan.dart';
import '../domain/scan_result.dart';
import 'est_ce_pour_moi.dart';
import 'magasin_de_la_consultation.dart';
import 'lecture_d_etiquette.dart';

/// « Consulter » (05/12) : la fiche d'un vin vu chez le caviste ou au rayon, sans rien enregistrer — pour mon
/// palais, ce que j'en ai déjà, sa garde, son profil et son service, et d'ici l'ajouter, le déguster ou en
/// parler au sommelier sans relire l'étiquette.
class ConsultationVinScreen extends ConsumerStatefulWidget {
  final String imagePath;
  final Uint8List? imageBytes;

  /// La caméra est juste dessous : « Scanner une autre » y revient.
  final bool depuisLeScan;

  /// Une fiche déjà lue (l'historique) : affichée tout de suite, sans nouvelle lecture.
  final ScanResult? initialScanResult;

  /// Choisi dans la recherche (24/12) : ni étiquette ni magasin, et « Chercher un autre vin » y revient.
  final bool depuisLaRecherche;

  const ConsultationVinScreen({
    super.key,
    this.imagePath = '',
    this.imageBytes,
    this.depuisLeScan = false,
    this.initialScanResult,
    this.depuisLaRecherche = false,
  });

  @override
  ConsumerState<ConsultationVinScreen> createState() => _ConsultationVinScreenState();
}

class _ConsultationVinScreenState extends ConsumerState<ConsultationVinScreen> {
  static const _emeraude = Color(0xFF00897B);
  static const _bordeaux = Color(0xFF8B1E3F);

  ScanResult? _lu;
  bool _lecture = false;
  bool _description = false;
  String? _echec;

  /// Le millésime corrigé à la main (l'étiquette ne l'a pas lu, ou mal).
  int? _millesime;

  /// L'apogée vérifiée en ligne, à la demande.
  Map<String, dynamic>? _apogeeVerifiee;
  bool _verification = false;
  bool _rechercheWeb = false;

  bool get _aUnePhoto => widget.imagePath.isNotEmpty || (widget.imageBytes?.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    Usage.trace(widget.depuisLaRecherche ? 'recherche_fiche' : 'scan_consulter');
    final initial = widget.initialScanResult;
    if (initial != null) {
      _lu = initial;
      unawaited(_retenir(initial));
    } else if (_aUnePhoto) {
      _lecture = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _lire());
    }
  }

  Future<void> _lire() async {
    setState(() {
      _lecture = true;
      _echec = null;
    });
    final r = await LectureDEtiquette.lire(
      context,
      ref,
      imagePath: widget.imagePath,
      imageBytes: widget.imageBytes,
      mode: ModeDeScan.consulter,
      onLecture: (lu) {
        if (!mounted) return;
        setState(() {
          _lu = lu;
          _lecture = false;
          _description = true;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _lecture = false;
      _description = false;
      if (r.resultat != null) {
        _lu = r.resultat;
      } else {
        // Vidéo coupée ou déclinée : rien de la lecture ne reste (comme l'écran d'ajout).
        if (r.issue == IssueDeLecture.interrompue || r.issue == IssueDeLecture.declinee) _lu = null;
        if (_lu == null) _echec = LectureDEtiquette.explication(r.issue, r.erreur);
      }
    });
    if (r.resultat != null) await _retenir(r.resultat!);
  }

  /// Le magasin où l'on consulte (07/12), une fois choisi.
  String? _magasin;

  Future<void> _retenir(ScanResult vin) async {
    // Le conteneur, pris avant d'attendre : l'écran peut être fermé au retour.
    final conteneur = ProviderScope.containerOf(context, listen: false);
    try {
      await HistoriqueConsultations(await SharedPreferences.getInstance()).ajouter(vin, magasin: _magasin);
      conteneur.invalidate(historiqueConsultationsProvider);
    } catch (e) {
      AppLogger.warning('CONSULTER', 'Historique non écrit : $e');
    }
  }

  int? get _millesimeCourant => _millesime ?? _lu?.vintage;

  /// La fiche telle qu'elle vaut en ce moment : la lecture, le millésime corrigé, l'apogée vérifiée. Un
  /// millésime corrigé efface la fenêtre lue pour l'autre année : l'écran suivant la recalcule.
  ScanResult get _ficheCourante {
    final l = _lu!;
    final json = l.toJson();
    final corrige = _millesime != null && _millesime != l.vintage;
    if (corrige && _apogeeVerifiee == null) {
      for (final k in [
        'ideal_drinking_start',
        'ideal_drinking_end',
        'peak_drinking_start',
        'peak_drinking_end',
        'apogee_source',
        'apogee_note',
        'apogee_sources',
        'apogee_confidence',
      ]) {
        json.remove(k);
      }
    }
    // La vérification en ligne n'efface rien de la fiche : une valeur vide ou nulle ne remplace pas la lecture.
    final verifiee = {
      for (final e in (_apogeeVerifiee ?? const <String, dynamic>{}).entries)
        if (e.value != null && !(e.value is List && (e.value as List).isEmpty) && !(e.value is String && (e.value as String).isEmpty))
          e.key: e.value,
    };
    return ScanResult.fromJson({...json, ...verifiee, 'vintage': _millesimeCourant});
  }

  Wine _vinDe(ScanResult l, {Map<String, int>? fenetre, Map<String, dynamic>? liens}) => Wine(
        id: 'consultation',
        name: l.name,
        producer: l.producer,
        cuveeParcel: l.cuveeParcel,
        type: l.wineType,
        country: l.country,
        region: l.region,
        subRegion: l.subRegion,
        appellation: l.appellation,
        classification: l.classification,
        vintage: l.vintage,
        alcoholPct: l.alcoholPct,
        grapes: l.grapes,
        tastingNotes: l.tastingNotes,
        foodPairings: l.foodPairings,
        summary: l.summary,
        estimatedMarketValue: l.estimatedMarketValue,
        estimatedValueCurrency: l.estimatedValueCurrency,
        sourcesVerified: l.sourcesVerified,
        isVerifiedOnline: l.isVerifiedOnline,
        elevageType: l.elevageType,
        elevageMois: l.elevageMonths,
        drinkStart: fenetre?['ideal_drinking_start'],
        drinkEnd: fenetre?['ideal_drinking_end'],
        peakStart: fenetre?['peak_drinking_start'],
        peakEnd: fenetre?['peak_drinking_end'],
        liensExternes: liens ?? const {},
      );

  /// Le vin, sa fenêtre et sa source : celle de la lecture si elle décrit ce millésime, sinon l'estimation locale.
  Wine get _vin {
    final fiche = _ficheCourante;
    final calcul = ApogeeDuScan.calculer(scan: _lu!.vintage == fiche.vintage || _apogeeVerifiee != null ? fiche : null, vin: _vinDe(fiche));
    return _vinDe(fiche, fenetre: calcul.fenetre, liens: calcul.apogee);
  }

  Future<void> _corrigerLeMillesime() async {
    final champ = TextEditingController(text: _millesimeCourant?.toString() ?? '');
    final saisi = await showDialog<int?>(
      context: context,
      builder: (c) => LibereALaFermeture(controleurs: [champ], child: AlertDialog(
        title: Text(tr('Millésime', 'Vintage')),
        content: TextField(
          controller: champ,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: tr('2019', '2019'), border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Annuler', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(c, int.tryParse(champ.text.trim())),
            child: Text(tr('Valider', 'Confirm')),
          ),
        ],
      )),
    );
    final annee = DateTime.now().year;
    if (saisi == null || saisi < 1900 || saisi > annee + 1 || !mounted) return;
    setState(() {
      _millesime = saisi;
      _apogeeVerifiee = null;
    });
  }

  Future<void> _verifierEnLigne() async {
    final f = _ficheCourante;
    setState(() => _verification = true);
    try {
      final r = await ScanService(ref.read(supabaseProvider)).verifierApogee(
        wineName: f.name,
        producer: f.producer,
        vintage: f.vintage,
        country: f.country,
        region: f.region,
        subRegion: f.subRegion,
        appellation: f.appellation,
        classification: f.classification,
        wineType: f.wineType,
        cuveeParcel: f.cuveeParcel,
        alcoholPct: f.alcoholPct,
      );
      if (mounted) setState(() => _apogeeVerifiee = r);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageDErreur(e))));
      }
    } finally {
      if (mounted) setState(() => _verification = false);
    }
  }

  Future<void> _completerParLeWeb() async {
    final l = _ficheCourante;
    setState(() => _rechercheWeb = true);
    try {
      final trouve = await ScanService(ref.read(supabaseProvider)).chercherSurLeWeb(
        l,
        requete: CompletionParLeWeb.requete(
          nom: l.name,
          producteur: l.producer,
          cuvee: l.cuveeParcel,
          millesime: l.vintage,
          appellation: l.appellation,
          region: l.region,
          pays: l.country,
          type: l.wineType,
        ),
      );
      if (!mounted) return;
      if (trouve == null) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Rien de plus sur le web pour ce vin.', 'Nothing more on the web for this wine.'))));
      } else {
        setState(() => _lu = trouve.fiche);
        unawaited(_retenir(trouve.fiche));
      }
    } catch (e) {
      AppLogger.warning('CONSULTER', 'Recherche sur le web interrompue : $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('La recherche sur le web n\'a pas abouti. Réessayez dans un instant.',
                'The web search did not go through. Try again in a moment.'))));
      }
    } finally {
      if (mounted) setState(() => _rechercheWeb = false);
    }
  }

  // ─── Les sorties : jamais une nouvelle lecture ──────────────────────────────────────────────────
  void _chercherUnAutre() {
    final routeur = GoRouter.of(context);
    routeur.canPop() ? routeur.pop() : routeur.push('/recherche');
  }

  void _scannerUneAutre() {
    final routeur = GoRouter.of(context);
    if (widget.depuisLeScan && routeur.canPop()) {
      routeur.pop();
    } else {
      routeur.push('/scan?mode=consulter');
    }
  }

  Map<String, dynamic> get _suite => {
        'path': widget.imagePath,
        'bytes': widget.imageBytes,
        'scanResult': _ficheCourante,
        'initialScanResult': _ficheCourante,
      };

  void _laDeguster() => context.push('/scan/deguster', extra: _suite);
  void _lAjouter() => context.push('/review', extra: _suite);

  void _demanderAuSommelier() {
    final f = _ficheCourante;
    final vin = [f.name, if ((f.producer ?? '').isNotEmpty) f.producer!, if (f.vintage != null) '${f.vintage}'].join(', ');
    // Une conversation à ce vin (05/12), comme depuis la fiche d'une bouteille : il n'est pas en base, il reçoit
    // un identifiant stable.
    final sujet = SujetDeChat.vin(
      wineId: SujetDeChat.identifiantDeConsultation(nom: f.name, domaine: f.producer, millesime: f.vintage),
      nom: f.name,
      millesime: f.vintage?.toString(),
      domaine: f.producer,
      appellation: f.appellation,
      region: f.region,
      type: f.wineType,
    );
    context.push(sujet == null ? '/chat' : Uri(path: '/chat', queryParameters: sujet.adresse).toString(),
        extra: tr('Je regarde ce vin : {vin}. Qu\'en penses-tu pour moi, et avec quoi le servir ?',
            'I\'m looking at this wine: {vin}. What do you think of it for me, and what should I serve it with?', {'vin': vin}));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Consulter', 'Look up')),
        actions: [
          if (_lu != null)
            IconButton(
              key: const Key('consulter_share_button'),
              icon: const Icon(Icons.share_outlined),
              tooltip: tr('Partager ce vin avec un ami', 'Share this wine with a friend'),
              onPressed: () => PartagerVinSheet.montrer(
                context,
                ref,
                vin: VinPartage.depuisVin(_vin),
              ),
            ),
        ],
      ),
      body: _lu == null ? _attente(theme) : _fiche(theme),
      bottomNavigationBar: _lu == null ? null : _actions(theme),
    );
  }

  Widget _attente(ThemeData theme) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_lecture) ...[
                const ChatmelierWaitingStage(
                  mascotte: Mascotte.detective,
                  phrases: [
                    Phrase('Chatmelier lit l\'étiquette…', 'Chatmelier is reading the label…'),
                    Phrase('Il cherche le domaine ou la distillerie…', 'Looking for the estate or distillery…'),
                    Phrase('Il retrouve le millésime et l\'appellation…', 'Finding the vintage and the appellation…'),
                    Phrase('Encore un instant : la fiche se remplit…', 'One more moment: the sheet is filling in…'),
                  ],
                ),
              ] else ...[
                Icon(Icons.search_off, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(height: 12),
                Text(_echec ?? tr('Aucune étiquette à lire.', 'No label to read.'), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                if (_aUnePhoto)
                  FilledButton.icon(
                    onPressed: _lire,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('Réessayer', 'Try again')),
                  ),
                TextButton(onPressed: _scannerUneAutre, child: Text(tr('Scanner une autre', 'Scan another'))),
              ],
            ],
          ),
        ),
      );

  Widget _photo() {
    Widget? image;
    if (widget.imageBytes?.isNotEmpty ?? false) {
      image = Image.memory(widget.imageBytes!, fit: BoxFit.cover);
    } else if (widget.imagePath.isNotEmpty && !kIsWeb && !widget.imagePath.startsWith('http')) {
      image = Image.file(File(widget.imagePath), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox());
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 76,
        height: 104,
        child: image ?? Container(color: _emeraude.withValues(alpha: 0.12), child: const Icon(Icons.wine_bar, color: _emeraude)),
      ),
    );
  }

  Widget _fiche(ThemeData theme) {
    final l = _ficheCourante;
    final vin = _vin;
    final gris = theme.colorScheme.onSurfaceVariant;
    final unVin = TypeDeVin.estUnVin(l.wineType);
    final carnet = unVin ? CarnetTerroirResolver.resoudrePourVin(vin) : null;
    final lieu = [l.appellation, l.region, l.country].where((s) => (s ?? '').trim().isNotEmpty).toSet().join(' · ');
    final prixSource = l.estimatedMarketValue != null && l.sourcesVerified.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // L'en-tête.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _photo(),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.name, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  if ((l.producer ?? '').isNotEmpty) Text(l.producer!, style: theme.textTheme.titleSmall),
                  Row(
                    children: [
                      if (l.vintage != null || !widget.depuisLaRecherche)
                        Text(l.vintage?.toString() ?? tr('Sans millésime', 'No vintage'),
                            style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                      TextButton(
                        key: const ValueKey('corriger-millesime'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: l.vintage == null && widget.depuisLaRecherche ? EdgeInsets.zero : null,
                        ),
                        onPressed: _corrigerLeMillesime,
                        child: Text(
                          !widget.depuisLaRecherche
                              ? tr('Corriger', 'Fix')
                              : l.vintage == null
                                  ? tr('Préciser le millésime', 'Add the vintage')
                                  : tr('Changer', 'Change'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  if (lieu.isNotEmpty) Text(lieu, style: theme.textTheme.bodySmall?.copyWith(color: gris)),
                  if (carnet != null) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (carnet.aDonneesAppellation)
                          PiluleInfoInline(
                            label: carnet.titreAppellation,
                            onTap: () => CarnetTerroirSheet.montrer(
                              context,
                              vin: vin,
                              fiche: carnet,
                              ongletInitial: OngletCarnetTerroir.appellation,
                            ),
                          ),
                        if ((l.producer ?? '').trim().isNotEmpty)
                          PiluleInfoInline(
                            label: l.producer!.trim(),
                            accentOr: false,
                            onTap: () => CarnetTerroirSheet.montrer(
                              context,
                              vin: vin,
                              fiche: carnet,
                              ongletInitial: OngletCarnetTerroir.domaine,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(_libelleDuType(l.wineType), style: const TextStyle(fontSize: 11.5)),
                    ),
                    if (l.alcoholPct != null)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('${l.alcoholPct!.toStringAsFixed(l.alcoholPct! % 1 == 0 ? 0 : 1)} %',
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                    if (prixSource)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                            tr('≈ {p} {c}', '≈ {p} {c}', {'p': l.estimatedMarketValue!.round(), 'c': l.estimatedValueCurrency}),
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                  ]),
                ],
              ),
            ),
          ],
        ),
        // Chez quel magasin : le plus proche proposé, confirmé d'un geste (07/12).
        if (_lu != null && !widget.depuisLaRecherche) ...[
          const SizedBox(height: 10),
          MagasinDeLaConsultation(vin: _lu!, onChoisi: (m) => _magasin = m),
        ],
        if (_description)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _emeraude)),
              const SizedBox(width: 8),
              Text(tr('La description arrive…', 'The description is on its way…'), style: TextStyle(fontSize: 12, color: gris)),
            ]),
          ),
        const SizedBox(height: 16),
        if (unVin) _Verdict(vin: vin),
        _Memoire(nom: l.name, domaine: l.producer, millesime: l.vintage, cuvee: l.cuveeParcel, type: l.wineType),
        if (unVin) _BandeauEnvie(vin: vin, onAjouterEnCave: _lAjouter),
        const SizedBox(height: 8),
        // La garde.
        GaussianDrinkingCurve(
          wine: vin,
          onVerifierEnLigne: l.vintage != null && !vin.sansFenetreDeGarde ? _verifierEnLigne : null,
          verificationEnCours: _verification,
          onPreciserLeMillesime: _corrigerLeMillesime,
        ),
        if (_apogeeVerifiee?['suggestions_google'] != null)
          GoogleSearchSuggestionsBar(suggestionsGoogle: _apogeeVerifiee!['suggestions_google']),
        if (carnet != null && carnet.aDonneesAppellation) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: PiluleCarnetTerroir(
              sousLibelle: [
                carnet.titreAppellation,
                if ((carnet.solDetail ?? '').isNotEmpty) carnet.solDetail!,
              ].join(' · '),
              onTap: () => CarnetTerroirSheet.montrer(
                context,
                vin: vin,
                fiche: carnet,
                ongletInitial: OngletCarnetTerroir.appellation,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        // Le profil et le service.
        if (l.grapes.isNotEmpty) GrapeChart(grapes: l.grapes, wine: vin),
        if ((l.summary ?? l.tastingNotes ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          Text((l.summary ?? l.tastingNotes)!.trim(), style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
        ],
        if (l.foodPairings.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr('Avec', 'With'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final a in l.foodPairings.take(6)) Chip(label: Text(a, style: const TextStyle(fontSize: 12))),
          ]),
        ],
        if (unVin) ...[
          const SizedBox(height: 12),
          _Service(vin: vin),
        ],
        if (!_description && CompletionParLeWeb.aCompleter(l)) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _rechercheWeb ? null : _completerParLeWeb,
            icon: _rechercheWeb
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.travel_explore),
            label: Text(tr('Compléter avec le web', 'Complete from the web')),
          ),
        ],
      ],
    );
  }

  Widget _actions(ThemeData theme) {
    Widget bouton(String cle, IconData icone, String texte, VoidCallback onTap, {bool plein = false}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: plein
                ? FilledButton.icon(
                    key: ValueKey(cle),
                    style: FilledButton.styleFrom(backgroundColor: _bordeaux, minimumSize: const Size(0, 46)),
                    onPressed: onTap,
                    icon: Icon(icone, size: 18),
                    label: Text(texte, textAlign: TextAlign.center, maxLines: 2),
                  )
                : OutlinedButton.icon(
                    key: ValueKey(cle),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                    onPressed: onTap,
                    icon: Icon(icone, size: 18),
                    label: Text(texte, textAlign: TextAlign.center, maxLines: 2),
                  ),
          ),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              bouton('consulter-deguster', Icons.wine_bar_outlined, tr('Je le déguste', 'I\'m tasting it'), _laDeguster),
              bouton('consulter-ajouter', Icons.add_circle_outline, tr('Ajouter à ma cave', 'Add to my cellar'), _lAjouter,
                  plein: true),
            ]),
            Row(children: [
              if (widget.depuisLaRecherche)
                bouton('consulter-chercher', Icons.search, tr('Chercher un autre vin', 'Search another wine'), _chercherUnAutre)
              else
                bouton('consulter-autre', Icons.photo_camera_outlined, tr('Scanner une autre', 'Scan another'), _scannerUneAutre),
              bouton('consulter-sommelier', Icons.chat_bubble_outline, tr('Demander au sommelier', 'Ask the sommelier'),
                  _demanderAuSommelier),
            ]),
          ],
        ),
      ),
    );
  }
}

/// La couleur du vin, en clair.
String _libelleDuType(String type) => switch (CorrespondanceEnCave.couleur(type)) {
      'red' => tr('Rouge', 'Red'),
      'white' => tr('Blanc', 'White'),
      'rose' => tr('Rosé', 'Rosé'),
      'sparkling' => tr('Effervescent', 'Sparkling'),
      _ when type.toLowerCase().contains('sweet') || type.toLowerCase().contains('dessert') => tr('Liquoreux', 'Sweet'),
      _ when type.toLowerCase().contains('fortif') => tr('Muté', 'Fortified'),
      _ => type.isEmpty ? tr('Vin', 'Wine') : '${type[0].toUpperCase()}${type.substring(1)}',
    };

/// « Pour votre palais » : le pourcentage, le verdict et ses raisons ; l'invitation à dessiner son palais quand
/// il manque.
class _Verdict extends ConsumerWidget {
  final Wine vin;
  const _Verdict({required this.vin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profils = ref.watch(tasteProfilesListProvider);
    final palais = profils.valueOrNull?.where((p) => p.isPrimary).firstOrNull;
    final modeleV3 = ref.watch(modelePalaisV3Provider);
    final e = EstCePourMoi.juger(vin, palais, modeleV3: modeleV3);
    final profil = ProfilDuVin.deLaCave(vin);
    final couleur = e == null
        ? theme.colorScheme.onSurfaceVariant
        : accentLisible(
            context,
            e.score >= ExplicationDuScore.seuilTaillePourVous
                ? const Color(0xFF2E7D32)
                : e.score >= 65
                    ? const Color(0xFFD4AF37)
                    : const Color(0xFFE65100));
    return Container(
      key: const ValueKey('consulter-verdict'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFD4AF37).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.6)),
      ),
      child: e == null
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                profils.isLoading ? tr('Pour votre palais…', 'For your palate…') : tr('Pour votre palais : pas encore', 'For your palate: not yet'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (!profils.isLoading)
                TextButton.icon(
                  key: const ValueKey('consulter-dessiner-palais'),
                  icon: const Icon(Icons.area_chart_outlined, size: 18),
                  label: Text(tr('Dessiner mon palais', 'Sketch my palate')),
                  onPressed: () => PalaisDeDepartSheet.montrer(context),
                ),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: tr('Pour votre palais : ', 'For your palate: ')),
                      TextSpan(
                          text: e.scoreAffiche,
                          style: TextStyle(color: couleur, fontWeight: FontWeight.w900)),
                    ]),
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  if ((e.estIncertain || e.styleVariable) && e.badgeFiabilite != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: (e.styleVariable ? const Color(0xFFE65100) : const Color(0xFF1565C0))
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        e.badgeFiabilite!,
                        style: TextStyle(
                          fontSize: 10.5,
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
              const SizedBox(height: 4),
              Text(ExplicationDuScore.verdict(e.score), style: theme.textTheme.bodyMedium),
              for (final r in e.raisons.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text('• ${r.phrase}', style: theme.textTheme.bodySmall),
                ),
              // Ce vin sur mes courbes de goût (24/12), comme sur la fiche d'un vin de la carte.
              if (palais != null && VinSurMesCourbes.possible(profil)) ...[
                const SizedBox(height: 14),
                VinSurMesCourbes(profil: profil, palais: palais),
              ],
            ]),
    );
  }
}

/// Bandeau doré « Dans votre liste d'envies » ou ajout en 1 tap (Cycle 3 · Compagnon d'achat).
class _BandeauEnvie extends ConsumerStatefulWidget {
  final Wine vin;
  final VoidCallback? onAjouterEnCave;
  const _BandeauEnvie({required this.vin, this.onAjouterEnCave});

  @override
  ConsumerState<_BandeauEnvie> createState() => _BandeauEnvieState();
}

class _BandeauEnvieState extends ConsumerState<_BandeauEnvie> {
  bool _enCours = false;

  @override
  Widget build(BuildContext context) {
    final vin = widget.vin;
    final envies = ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[];
    final correspondances = CorrespondanceEnvie.toutesPourVin(vin, envies);
    final correspondance = correspondances.firstOrNull;
    final theme = Theme.of(context);
    if (correspondance != null) {
      final titre = switch (correspondance.typeEnvie) {
        TypeEnvie.vin => tr('Dans votre liste d\'envies', 'On your wishlist'),
        TypeEnvie.domaine => tr('Domaine dans votre liste d\'envies', 'Estate on your wishlist'),
        TypeEnvie.appellation => tr('Appellation dans votre liste d\'envies', 'Appellation on your wishlist'),
      };
      final detail = correspondances.length > 1
          ? correspondances.map((e) => e.titreAffiche).join(' · ')
          : ((correspondance.note ?? '').isNotEmpty
              ? correspondance.note!
              : (correspondance.typeEnvie == TypeEnvie.vin
                  ? correspondance.libelleSource
                  : '${correspondance.titreAffiche} · ${correspondance.libelleSource}'));
      return Container(
        key: const ValueKey('consulter-bandeau-envie'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFD4AF37).withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFD4AF37)),
        ),
        child: Row(
          children: [
            const Icon(Icons.bookmark_added, color: Color(0xFFD4AF37), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titre,
                    style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _enCours
                  ? null
                  : () async {
                      final conteneur = ProviderScope.containerOf(context, listen: false);
                      final messager = ScaffoldMessenger.maybeOf(context);
                      setState(() => _enCours = true);
                      try {
                        await conteneur.read(enviesRepositoryProvider).marquerAchete(correspondance.id, achete: true);
                        conteneur.invalidate(enviesProvider);
                        messager?.showSnackBar(
                          SnackBar(
                            content: Text(tr('Marqué comme acheté.', 'Marked as bought.')),
                            duration: const Duration(seconds: 6),
                            persist: false,
                            action: widget.onAjouterEnCave == null
                                ? null
                                : SnackBarAction(
                                    label: tr('Mettre en cave', 'Add to cellar'),
                                    onPressed: widget.onAjouterEnCave!,
                                  ),
                          ),
                        );
                      } catch (e) {
                        messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
                      } finally {
                        if (mounted) setState(() => _enCours = false);
                      }
                    },
              child: Text(tr('Acheté', 'Bought')),
            ),
          ],
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('consulter-ajouter-envie'),
        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
        label: Text(tr('Ajouter à ma liste d\'envies', 'Add to my wishlist')),
        onPressed: _enCours
            ? null
            : () async {
                final conteneur = ProviderScope.containerOf(context, listen: false);
                final messager = ScaffoldMessenger.maybeOf(context);
                setState(() => _enCours = true);
                try {
                  await conteneur.read(enviesRepositoryProvider).ajouter(
                        wineId: vin.id == 'consultation' ? null : vin.id,
                        nomLibre: vin.name,
                        producteur: vin.producer,
                        millesime: vin.vintage,
                        couleur: vin.type,
                        region: vin.appellation ?? vin.region,
                        source: 'consulter',
                      );
                  conteneur.invalidate(enviesProvider);
                  messager?.showSnackBar(
                    SnackBar(content: Text(tr('Ajouté à votre liste d\'envies.', 'Added to your wishlist.'))),
                  );
                } catch (e) {
                  messager?.showSnackBar(SnackBar(content: Text(messageDErreur(e))));
                } finally {
                  if (mounted) setState(() => _enCours = false);
                }
              },
      ),
    );
  }
}

/// Ce que j'en ai déjà : la cave et le journal, sans réseau.
class _Memoire extends ConsumerWidget {
  final String nom;
  final String? domaine;
  final int? millesime;
  final String? cuvee;
  final String type;
  const _Memoire({required this.nom, this.domaine, this.millesime, this.cuvee, required this.type});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moi = ref.watch(monIdentifiantProvider);
    // Toutes mes caves, pas seulement celle qui est ouverte.
    var cave = const <Bottle>[];
    try {
      cave = ref.watch(bouteillesDeMesCavesProvider).valueOrNull ?? const [];
    } catch (_) {}
    final enStock = CorrespondanceEnCave.enStock(cave, nom: nom, domaine: domaine, millesime: millesime, cuvee: cuvee, type: type);
    final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
    final goute = CorrespondanceEnCave.dejaGoute(journal,
        nom: nom, domaine: domaine, millesime: millesime, cuvee: cuvee, type: type, moi: moi);
    if (enStock.isEmpty && goute == null) return const SizedBox.shrink();
    Widget bandeau(Key cle, Color couleur, IconData icone, String texte, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: couleur.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: cle,
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Icon(icone, color: accentLisible(context, couleur), size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(texte, style: const TextStyle(fontWeight: FontWeight.w600))),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
          ),
        );
    final quantite = enStock.fold<int>(0, (s, b) => s + b.quantity);
    return Column(children: [
      if (enStock.isNotEmpty)
        bandeau(const ValueKey('deja-en-cave'), const Color(0xFFD4AF37), Icons.inventory_2_outlined,
            tr('Déjà dans votre cave (×{n})', 'Already in your cellar (×{n})', {'n': quantite}),
            () => context.push('/bottle/${enStock.first.id}')),
      if (goute != null)
        bandeau(
          const ValueKey('deja-goute'),
          const Color(0xFF8B1E3F),
          Icons.history_edu,
          goute.displayRating == null
              ? tr('Déjà goûté le {d}', 'Already tasted on {d}', {'d': _date(goute.consumedAt)})
              : tr('Déjà goûté le {d} — {n}/10', 'Already tasted on {d} — {n}/10',
                  {'d': _date(goute.consumedAt), 'n': _note(goute.displayRating!)}),
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TastingEntryDetailScreen(entry: goute))),
        ),
    ]);
  }

  static String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  static String _note(double n) => n % 1 == 0 ? n.toStringAsFixed(0) : aUneDecimale(n);
}

/// La température et le carafage.
class _Service extends StatelessWidget {
  final Wine vin;
  const _Service({required this.vin});

  @override
  Widget build(BuildContext context) {
    final conseil = WineServiceAdvisor.pour(vin);
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.thermostat, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${conseil.minTemp}–${conseil.maxTemp} °C · ${conseil.carafeLabel}\n${conseil.decantingAdvice}',
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
        ),
      ],
    );
  }
}
