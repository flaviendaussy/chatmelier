import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/nearby_places_service.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/chatmelier_waiting_stage.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../cellar/domain/apogee_saisie.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/wine.dart';
import '../../checkout/data/post_tasting_notification_service.dart';
import '../../journal/data/degustation_rapide.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../offline/presentation/sync_provider.dart';
import '../../journal/presentation/tasting_questionnaire_sheet.dart';
import '../data/etiquettes_en_attente.dart';
import '../data/scan_service.dart';
import '../domain/correspondance_en_cave.dart';
import '../domain/rappel_de_degustation.dart';
import '../domain/mode_de_scan.dart';
import '../domain/scan_result.dart';
import 'lecture_d_etiquette.dart';

/// D'où vient le vin bu.
enum OrigineDeLaDegustation { sortirDeLaCave, horsDeLaCave, dehors, maison }

/// « Déguster » (05/12) : retenir en moins de cinq secondes un vin bu, dehors ou à la maison, pour le noter
/// plus tard. Dès que l'étiquette est lue (nom, domaine, millésime), « Retenir » est actif ; la description, si
/// elle arrive après, enrichit la fiche en silence. Une bouteille de la cave peut en sortir d'un geste.
class DegustationDiffereeScreen extends ConsumerStatefulWidget {
  final String imagePath;
  final Uint8List? imageBytes;
  final bool depuisLeScan;

  /// Une fiche déjà lue (« Consulter » → « Je le déguste ») : aucune nouvelle lecture.
  final ScanResult? initialScanResult;

  const DegustationDiffereeScreen({
    super.key,
    this.imagePath = '',
    this.imageBytes,
    this.depuisLeScan = false,
    this.initialScanResult,
  });

  /// La clé du dernier rappel choisi (sur ce téléphone).
  static const cleDuRappel = 'chatmelier_rappel_deguster_v1';

  @override
  ConsumerState<DegustationDiffereeScreen> createState() => _DegustationDiffereeScreenState();
}

class _DegustationDiffereeScreenState extends ConsumerState<DegustationDiffereeScreen> {
  static const _ambre = Color(0xFFE65100);
  static String get _lieuMaison => tr('À la maison', 'At home');

  final _nom = TextEditingController();
  final _domaine = TextEditingController();
  final _millesime = TextEditingController();
  final _lieu = TextEditingController();

  ScanResult? _lu;
  bool _lecture = false;
  String? _echec;

  /// La lecture entière (description comprise), quand elle arrive après l'étiquette.
  Completer<ScanResult?>? _description;
  String _couleur = 'red';
  OrigineDeLaDegustation? _origine;
  RappelDeDegustation _rappel = RappelDeDegustation.parDefaut(DateTime.now());
  final Set<String> _convives = {};
  bool _enregistrement = false;

  /// La dégustation est écrite : la description encore en route doit pouvoir l'enrichir après la fermeture.
  bool _enregistre = false;
  List<String> _lieuxProches = const [];

  bool get _aUnePhoto => widget.imagePath.isNotEmpty || (widget.imageBytes?.isNotEmpty ?? false);
  bool get _manuel => !_aUnePhoto && widget.initialScanResult == null;

  @override
  void initState() {
    super.initState();
    for (final c in [_nom, _domaine, _millesime]) {
      c.addListener(_surLaSaisie);
    }
    unawaited(_lireLeRappel());
    final initial = widget.initialScanResult;
    if (initial != null) {
      _remplir(initial);
    } else if (_aUnePhoto) {
      _lecture = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _lire());
    }
  }

  void _surLaSaisie() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_nom, _domaine, _millesime, _lieu]) {
      c.dispose();
    }
    // Fermé sans rien retenir : personne n'attend la description. Retenu : la lecture la rendra elle-même
    // (`_lire` complète toujours), et l'enrichissement silencieux la reçoit.
    final d = _description;
    if (!_enregistre && d != null && !d.isCompleted) d.complete(null);
    super.dispose();
  }

  Future<void> _lireLeRappel() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final retenu = RappelDeDegustation.depuis(prefs.getString(DegustationDiffereeScreen.cleDuRappel));
      if (retenu != null && mounted) setState(() => _rappel = retenu);
    } catch (_) {}
  }

  void _remplir(ScanResult l, {bool garderLaSaisie = false}) {
    _lu = l;
    if (!garderLaSaisie || _nom.text.trim().isEmpty) _nom.text = l.name;
    if (!garderLaSaisie || _domaine.text.trim().isEmpty) _domaine.text = l.producer ?? '';
    if (!garderLaSaisie || _millesime.text.trim().isEmpty) _millesime.text = l.vintage?.toString() ?? '';
    if (l.wineType.isNotEmpty) _couleur = l.wineType;
  }

  Future<void> _lire() async {
    final description = Completer<ScanResult?>();
    _description = description;
    setState(() {
      _lecture = true;
      _echec = null;
    });
    final r = await LectureDEtiquette.lire(
      context,
      ref,
      imagePath: widget.imagePath,
      imageBytes: widget.imageBytes,
      mode: ModeDeScan.deguster,
      onLecture: (lu) {
        if (!mounted) return;
        setState(() {
          _remplir(lu, garderLaSaisie: true);
          _lecture = false;
        });
      },
    );
    if (!description.isCompleted) description.complete(r.resultat);
    if (!mounted) return;
    setState(() {
      _lecture = false;
      if (r.resultat != null) {
        _lu = r.resultat;
        if (_nom.text.trim().isEmpty) _remplir(r.resultat!);
      } else {
        // Vidéo coupée ou déclinée : rien de la lecture ne reste (comme l'écran d'ajout).
        if (r.issue == IssueDeLecture.interrompue || r.issue == IssueDeLecture.declinee) {
          _lu = null;
          _nom.clear();
          _domaine.clear();
          _millesime.clear();
        }
        if (_lu == null) _echec = LectureDEtiquette.explication(r.issue, r.erreur);
      }
    });
  }

  int? get _annee => int.tryParse(_millesime.text.trim());

  /// Les bouteilles de ce vin, en stock dans la cave active. [ecouter] : à l'écran (watch) ; dans un geste,
  /// une lecture (read).
  List<Bottle> _enCave({bool ecouter = true}) {
    if (_nom.text.trim().isEmpty) return const [];
    try {
      final cave = (ecouter ? ref.watch(bouteillesDeMesCavesProvider) : ref.read(bouteillesDeMesCavesProvider)).valueOrNull ??
          const <Bottle>[];
      return CorrespondanceEnCave.enStock(cave,
          nom: _nom.text.trim(),
          domaine: _domaine.text.trim(),
          millesime: _annee,
          cuvee: _lu?.cuveeParcel,
          type: _lu?.wineType ?? (_manuel ? _couleur : null));
    } catch (_) {
      return const [];
    }
  }

  Future<void> _suggererUnLieu() async {
    try {
      final lieux = await ref.read(nearbyPlacesServiceProvider).getNearbyPlaces(maxResults: 5).timeout(const Duration(seconds: 8));
      if (mounted) setState(() => _lieuxProches = [for (final l in lieux) l.name]);
    } catch (e) {
      AppLogger.info('DEGUSTER', 'Pas de lieu proche : $e');
    }
  }

  /// Le vin tel qu'il sera retenu : la saisie, et ce que la lecture a déjà rendu (fenêtre de garde comprise).
  VinBuDehors _vinBu({required String? lieu}) {
    final l = _lu;
    final vin = Wine(
      id: '',
      name: _nom.text.trim(),
      producer: _domaine.text.trim().isEmpty ? null : _domaine.text.trim(),
      type: l?.wineType ?? _couleur,
      country: l?.country ?? '',
      region: l?.region ?? '',
      subRegion: l?.subRegion,
      appellation: l?.appellation,
      classification: l?.classification,
      cuveeParcel: l?.cuveeParcel,
      vintage: _annee,
      grapes: l?.grapes ?? const [],
      elevageType: l?.elevageType,
    );
    final garde = ApogeeDuScan.calculer(scan: l, vin: vin);
    return VinBuDehors(
      nom: vin.name,
      producteur: vin.producer,
      millesime: vin.vintage,
      region: (l?.region ?? '').isEmpty ? null : l!.region,
      pays: (l?.country ?? '').isEmpty ? null : l!.country,
      couleur: vin.type,
      cepages: [for (final g in l?.grapes ?? const <Grape>[]) g.name],
      grapes: l?.grapes ?? const [],
      lieu: lieu,
      convives: _convives.toList(),
      appellation: l?.appellation,
      sousRegion: l?.subRegion,
      classification: l?.classification,
      cuvee: l?.cuveeParcel,
      alcool: l?.alcoholPct,
      notesDeLaFiche: l?.tastingNotes,
      resume: l?.summary,
      accords: l?.foodPairings ?? const [],
      debutGarde: garde.fenetre?['ideal_drinking_start'],
      finGarde: garde.fenetre?['ideal_drinking_end'],
      debutApogee: garde.fenetre?['peak_drinking_start'],
      finApogee: garde.fenetre?['peak_drinking_end'],
      elevageType: l?.elevageType,
      elevageMois: l?.elevageMonths,
      metaApogee: garde.apogee,
    );
  }

  Future<void> _retenir({bool noterTout = false}) async {
    if (_nom.text.trim().isEmpty || _enregistrement) return;
    final enCave = _enCave(ecouter: false);
    final origine = _origine ?? (enCave.isNotEmpty ? OrigineDeLaDegustation.sortirDeLaCave : OrigineDeLaDegustation.dehors);
    setState(() => _enregistrement = true);
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.of(context);
    final routeur = GoRouter.of(context);
    final lieu = switch (origine) {
      OrigineDeLaDegustation.dehors => _lieu.text.trim().isEmpty ? null : _lieu.text.trim(),
      OrigineDeLaDegustation.maison || OrigineDeLaDegustation.sortirDeLaCave => _lieuMaison,
      OrigineDeLaDegustation.horsDeLaCave => _lieu.text.trim().isEmpty ? null : _lieu.text.trim(),
    };
    final v = _vinBu(lieu: lieu);
    try {
      late final String tastingId;
      late final String wineId;
      var nouveauVin = true;
      var enLigne = true;
      if (origine == OrigineDeLaDegustation.sortirDeLaCave && enCave.isNotEmpty) {
        // La bouteille sort de la cave : −1, et la dégustation liée à elle et à son vin.
        final b = enCave.first;
        tastingId = const Uuid().v4();
        wineId = b.wineId;
        nouveauVin = false;
        final cave = b.cellarId.isNotEmpty ? b.cellarId : conteneur.read(currentCellarIdProvider);
        enLigne = await conteneur.read(cellarRepositoryProvider).consumeBottle(
              b.id,
              cellarId: cave,
              tastingId: tastingId,
              locationName: lieu,
              coTasters: _convives.toList(),
              vin: b.wine,
            );
        notifyCellarChangedIn(conteneur, cave);
      } else {
        final r = await conteneur.read(degustationRapideProvider).enregistrer(v);
        tastingId = r.id;
        wineId = r.wineId;
        enLigne = r.enLigne;
      }
      _enregistre = true;
      unawaited(conteneur.read(etiquettesEnAttenteProvider.notifier).ranger(octets: widget.imageBytes, chemin: widget.imagePath));
      if (!noterTout) Usage.trace('scan_deguster_plus_tard');

      // La photo part au stockage en arrière-plan : jamais un chemin du téléphone dans la base.
      if (_aUnePhoto && enLigne) {
        unawaited(_televerser(conteneur, tastingId: tastingId, wineId: nouveauVin ? wineId : null));
      }
      // La description encore en route enrichit la fiche créée, sans attendre.
      final description = _description;
      if (nouveauVin && enLigne && description != null && !description.isCompleted) {
        unawaited(_enrichir(conteneur,
            tastingId: tastingId, wineId: wineId, millesime: v.millesime, description: description.future));
      }

      // Le rappel.
      final cible = _rappel.cible(DateTime.now());
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(DegustationDiffereeScreen.cleDuRappel, _rappel.code);
      } catch (_) {}
      // « Noter tout de suite » : pas de relance (le questionnaire s'ouvre maintenant).
      DateTime? prevue;
      if (cible != null && !noterTout) {
        prevue = await conteneur.read(postTastingNotificationProvider).scheduleForTasting(
              tastingId: tastingId,
              wineId: wineId,
              wineName: v.nom,
              vintage: v.millesime,
              producer: v.producteur,
              region: v.region,
              wineType: v.couleur,
              wineGrapes: v.cepages,
              isExternal: origine != OrigineDeLaDegustation.sortirDeLaCave,
              locationName: lieu,
              targetTime: cible,
            );
      }
      conteneur.invalidate(tastingLogProvider);
      if (!mounted) return;

      if (noterTout) {
        await TastingQuestionnaireSheet.show(
          context,
          wineName: v.nom,
          vintage: v.millesime,
          producer: v.producteur,
          region: v.region,
          wineType: v.couleur,
          wineGrapes: v.cepages.isEmpty ? null : v.cepages,
          wineId: wineId,
          tastingLogId: tastingId,
          lieu: lieu,
          preselectedTasters: v.convives.isEmpty ? null : v.convives,
          dejaAuJournal: true,
        );
        conteneur.invalidate(tastingLogProvider);
        if (mounted && routeur.canPop()) routeur.pop();
        return;
      }

      messager.showSnackBar(SnackBar(
        content: Text(prevue == null
            ? tr('{vin} est retenu : il vous attend au journal, à noter.', '{vin} is saved: it\'s waiting in your journal, to rate.',
                {'vin': v.nom})
            : tr('{vin} est retenu. Rappel : {quand}.', '{vin} is saved. Reminder: {quand}.',
                {'vin': v.nom, 'quand': _heureDuRappel(prevue)})),
        backgroundColor: _ambre,
        duration: const Duration(seconds: 6),
        persist: false,
        action: widget.depuisLeScan
            ? null
            : SnackBarAction(
                label: tr('+ Une autre', '+ Another'),
                textColor: Colors.white,
                onPressed: () => routeur.push('/scan?mode=deguster'),
              ),
      ));
      if (routeur.canPop()) {
        routeur.pop();
      } else {
        routeur.go('/journal');
      }
    } catch (e, pile) {
      AppLogger.error('DEGUSTER', 'Dégustation non retenue', e, pile);
      if (mounted) {
        messager.showSnackBar(SnackBar(
          content: Text(tr('Dégustation non retenue : {e}', 'Tasting not saved: {e}', {'e': messageDErreur(e)})),
          backgroundColor: Colors.redAccent,
        ));
      }
    } finally {
      if (mounted) setState(() => _enregistrement = false);
    }
  }

  /// « aujourd'hui à 21h00 », « demain à 11h00 », ou la date : l'heure effective du rappel.
  static String _heureDuRappel(DateTime d) {
    final maintenant = DateTime.now();
    final h = '${d.hour.toString().padLeft(2, '0')}h${d.minute.toString().padLeft(2, '0')}';
    final jours = DateTime(d.year, d.month, d.day).difference(DateTime(maintenant.year, maintenant.month, maintenant.day)).inDays;
    if (jours == 0) return tr('aujourd\'hui à {h}', 'today at {h}', {'h': h});
    if (jours == 1) return tr('demain à {h}', 'tomorrow at {h}', {'h': h});
    return tr('le {j}/{m} à {h}', 'on {j}/{m} at {h}', {'j': d.day, 'm': d.month, 'h': h});
  }

  /// La photo au stockage, puis sa vraie adresse dans la dégustation (et la fiche du vin s'il est nouveau).
  /// Par le conteneur : l'écran est déjà fermé quand elle arrive.
  Future<void> _televerser(ProviderContainer conteneur, {required String tastingId, String? wineId}) async {
    try {
      final supabase = conteneur.read(supabaseProvider);
      final adresse = await ScanService(supabase).uploadPhoto(
        bottleId: tastingId,
        imagePath: widget.imagePath,
        imageBytes: widget.imageBytes,
        rattacherALaBouteille: false,
      );
      if (adresse == null || !adresse.startsWith('http')) return;
      await conteneur.read(degustationRapideProvider).completer(tastingId, {'photo_url': adresse});
      if (wineId != null) await supabase.from('wines').update({'image_url': adresse}).eq('id', wineId);
      conteneur.invalidate(tastingLogProvider);
    } catch (e) {
      AppLogger.warning('DEGUSTER', 'Photo non envoyée : $e');
    }
  }

  /// La description arrivée après « Retenir » : la fiche du vin créée prend cépages, notes et garde.
  Future<void> _enrichir(ProviderContainer conteneur,
      {required String tastingId,
      required String wineId,
      required int? millesime,
      required Future<ScanResult?> description}) async {
    try {
      final l = await description.timeout(const Duration(seconds: 90));
      if (l == null) return;
      final vin = Wine(
        id: wineId,
        name: l.name,
        producer: l.producer,
        type: l.wineType,
        country: l.country,
        region: l.region,
        subRegion: l.subRegion,
        appellation: l.appellation,
        classification: l.classification,
        cuveeParcel: l.cuveeParcel,
        vintage: millesime,
        grapes: l.grapes,
        elevageType: l.elevageType,
      );
      final garde = ApogeeDuScan.calculer(scan: l, vin: vin);
      final fiche = VinBuDehors(
        nom: l.name,
        appellation: l.appellation,
        sousRegion: l.subRegion,
        classification: l.classification,
        cuvee: l.cuveeParcel,
        alcool: l.alcoholPct,
        notesDeLaFiche: l.tastingNotes,
        resume: l.summary,
        accords: l.foodPairings,
        debutGarde: garde.fenetre?['ideal_drinking_start'],
        finGarde: garde.fenetre?['ideal_drinking_end'],
        debutApogee: garde.fenetre?['peak_drinking_start'],
        finApogee: garde.fenetre?['peak_drinking_end'],
        elevageType: l.elevageType,
        elevageMois: l.elevageMonths,
      ).colonnesDeLaFiche;
      // Le nom, le domaine et le millésime retenus restent ceux de la personne : seule la fiche s'enrichit.
      final maj = {
        ...fiche,
        if (l.grapes.isNotEmpty) 'grapes': [for (final g in l.grapes) g.toJson()],
      };
      if (maj.isNotEmpty) await conteneur.read(supabaseProvider).from('wines').update(maj).eq('id', wineId);
      if (garde.apogee != null) {
        await conteneur.read(cellarRepositoryProvider).fusionnerLiensExternes(wineId, garde.apogee!);
      }
      // Le cache du journal suit (la fiche du vin imbriquée), avant la relecture.
      try {
        final stockage = conteneur.read(offlineStorageServiceProvider);
        final enCache = stockage.getCachedTastings().where((t) => t['id']?.toString() == tastingId).firstOrNull;
        if (enCache != null && maj.isNotEmpty) {
          final vinEnCache = enCache['wines'] is Map ? Map<String, dynamic>.from(enCache['wines'] as Map) : <String, dynamic>{};
          await stockage.mergeCachedTasting(tastingId, {'wines': {...vinEnCache, ...maj}});
        }
      } catch (_) {}
      conteneur.invalidate(tastingLogProvider);
    } catch (e) {
      AppLogger.info('DEGUSTER', 'Fiche non enrichie : $e');
    }
  }

  // ─── L'écran ────────────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    final enCave = _enCave();
    final origine = _origine ??
        (enCave.isNotEmpty ? OrigineDeLaDegustation.sortirDeLaCave : OrigineDeLaDegustation.dehors);
    final pret = _nom.text.trim().isNotEmpty && !_enregistrement;
    final convivesPossibles = [
      for (final p in ref.watch(tasteProfilesListProvider).valueOrNull ?? const [])
        if (!p.isPrimary && p.name.trim().isNotEmpty) p.name.trim(),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(tr('Déguster', 'Taste'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _identite(theme),
          if (_lecture)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: ChatmelierWaitingStage.compact(
                mascotte: Mascotte.detective,
                phrases: [
                  Phrase('Lecture de l\'étiquette…', 'Reading the label…'),
                ],
              ),
            ),
          if (_echec != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('$_echec ${tr('Saisissez le nom, il suffit.', 'Type the name, that\'s enough.')}',
                  style: TextStyle(fontSize: 12.5, color: gris)),
            ),
          const SizedBox(height: 18),
          if (enCave.isNotEmpty) ...[
            Text(tr('Ce vin est dans votre cave', 'This wine is in your cellar'),
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            _carteRadio(
              cle: 'sortir-de-la-cave',
              choisie: origine == OrigineDeLaDegustation.sortirDeLaCave,
              icone: Icons.inventory_2_outlined,
              titre: tr('Sortir 1 bouteille de ma cave', 'Take 1 bottle out of my cellar'),
              detail: tr('Il en reste {n} ; elle sera bue à la maison.', '{n} left; drunk at home.',
                  {'n': enCave.fold<int>(0, (s, b) => s + b.quantity)}),
              onTap: () => setState(() => _origine = OrigineDeLaDegustation.sortirDeLaCave),
            ),
            _carteRadio(
              cle: 'hors-de-la-cave',
              choisie: origine == OrigineDeLaDegustation.horsDeLaCave,
              icone: Icons.local_bar_outlined,
              titre: tr('Bue hors de ma cave', 'Drunk outside my cellar'),
              detail: tr('Votre stock ne bouge pas.', 'Your stock stays as it is.'),
              onTap: () => setState(() => _origine = OrigineDeLaDegustation.horsDeLaCave),
            ),
          ] else ...[
            Text(tr('Où ?', 'Where?'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                key: const ValueKey('deguster-dehors'),
                label: Text(tr('Dehors (resto, amis)', 'Out (restaurant, friends)')),
                selected: origine == OrigineDeLaDegustation.dehors,
                onSelected: (_) => setState(() => _origine = OrigineDeLaDegustation.dehors),
              ),
              ChoiceChip(
                key: const ValueKey('deguster-maison'),
                label: Text(tr('À la maison', 'At home')),
                selected: origine == OrigineDeLaDegustation.maison,
                onSelected: (_) => setState(() => _origine = OrigineDeLaDegustation.maison),
              ),
            ]),
          ],
          if (origine == OrigineDeLaDegustation.dehors || origine == OrigineDeLaDegustation.horsDeLaCave) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _lieu,
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('Lieu (facultatif)', 'Place (optional)'),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: tr('Lieux autour de moi', 'Places around me'),
                  icon: const Icon(Icons.near_me_outlined),
                  onPressed: _suggererUnLieu,
                ),
              ),
            ),
            if (_lieuxProches.isNotEmpty)
              Wrap(spacing: 6, children: [
                for (final l in _lieuxProches)
                  ActionChip(label: Text(l), onPressed: () => setState(() => _lieu.text = l)),
              ]),
          ],
          if (convivesPossibles.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(tr('Avec qui ?', 'With whom?'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in convivesPossibles.take(8))
                FilterChip(
                  label: Text(c),
                  selected: _convives.contains(c),
                  onSelected: (v) => setState(() => v ? _convives.add(c) : _convives.remove(c)),
                ),
            ]),
          ],
          const SizedBox(height: 14),
          Text(tr('Me le rappeler', 'Remind me'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final r in RappelDeDegustation.values)
              ChoiceChip(
                key: ValueKey('rappel-${r.code}'),
                label: Text(r.libelle),
                selected: _rappel == r,
                onSelected: (_) => setState(() => _rappel = r),
              ),
          ]),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('retenir-pour-plus-tard'),
                  style: FilledButton.styleFrom(backgroundColor: _ambre, minimumSize: const Size(0, 50)),
                  onPressed: pret ? () => _retenir() : null,
                  icon: _enregistrement
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.bookmark_add_outlined),
                  label: Text(tr('Retenir pour noter plus tard', 'Save to rate later'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              TextButton(
                key: const ValueKey('noter-tout-de-suite'),
                onPressed: pret ? () => _retenir(noterTout: true) : null,
                child: Text(tr('Noter tout de suite', 'Rate it now')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _identite(ThemeData theme) {
    Widget? image;
    if (widget.imageBytes?.isNotEmpty ?? false) {
      image = Image.memory(widget.imageBytes!, fit: BoxFit.cover);
    } else if (widget.imagePath.isNotEmpty && !kIsWeb && !widget.imagePath.startsWith('http')) {
      image = Image.file(File(widget.imagePath), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox());
    }
    InputDecoration champ(String libelle) =>
        InputDecoration(isDense: true, labelText: libelle, border: const OutlineInputBorder());
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 64,
            height: 92,
            child: image ?? Container(color: _ambre.withValues(alpha: 0.12), child: const Icon(Icons.wine_bar, color: _ambre)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            children: [
              TextField(key: const ValueKey('deguster-nom'), controller: _nom, decoration: champ(tr('Vin', 'Wine'))),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(controller: _domaine, decoration: champ(tr('Domaine', 'Producer'))),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _millesime,
                    keyboardType: TextInputType.number,
                    decoration: champ(tr('Millésime', 'Vintage')),
                  ),
                ),
              ]),
              if (_manuel) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, children: [
                  for (final (code, libelle) in [
                    ('red', tr('Rouge', 'Red')),
                    ('white', tr('Blanc', 'White')),
                    ('rose', tr('Rosé', 'Rosé')),
                    ('sparkling', tr('Bulles', 'Sparkling')),
                  ])
                    ChoiceChip(
                      label: Text(libelle),
                      selected: _couleur == code,
                      onSelected: (_) => setState(() => _couleur = code),
                    ),
                ]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _carteRadio({
    required String cle,
    required bool choisie,
    required IconData icone,
    required String titre,
    required String detail,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey(cle),
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: choisie ? _ambre : theme.dividerColor, width: choisie ? 2 : 1),
      ),
      child: ListTile(
        onTap: onTap,
        leading: Icon(choisie ? Icons.radio_button_checked : Icons.radio_button_off, color: choisie ? _ambre : null),
        title: Text(titre, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(detail),
        trailing: Icon(icone),
      ),
    );
  }
}
