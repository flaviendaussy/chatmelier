import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/services/accord_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/chatmelier_waiting_stage.dart';
import '../../offline/data/coupure_reseau.dart';
import '../data/cellar_repository.dart';
import '../data/excel_import_service.dart';
import '../data/extraits_d_import.dart';
import '../domain/bottle.dart';
import '../domain/colonnes_de_liste.dart';
import '../domain/import_de_cave.dart';
import '../domain/lecteur_de_classeur.dart';
import '../domain/liste_de_cave.dart';
import '../domain/vin_importe.dart';
import '../domain/wine.dart';
import 'import/accueil_de_l_import.dart';
import 'import/colonnes_reconnues.dart';
import 'import/ligne_de_vin_importe.dart';
import 'import/mots_de_l_import.dart';
import 'import/resume_de_l_import.dart';

/// L'import d'une liste de cave : un tableur, un fichier texte ou un texte collé (refait le 24/12).
///
/// La liste est lue sur l'appareil ([LecteurDeClasseur], [ListeDeCave]), montrée ligne par ligne avec ce qui reste en
/// doute, puis rangée par lots de cinquante. Rien n'entre dans la cave avant le dernier bouton.
class ExcelImportScreen extends ConsumerStatefulWidget {
  final String cellarId;

  /// De quoi faire lire par le sommelier ce que l'app n'a pas su lire ; remplacé dans les essais.
  final ExcelImportService? sommelier;

  const ExcelImportScreen({super.key, required this.cellarId, this.sommelier});

  @override
  ConsumerState<ExcelImportScreen> createState() => ExcelImportScreenState();
}

enum _Etape { accueil, lecture, revue, entree }

enum _Filtre { tous, aVerifier, decoches }

@visibleForTesting
class ExcelImportScreenState extends ConsumerState<ExcelImportScreen> {
  _Etape _etape = _Etape.accueil;
  _Filtre _filtre = _Filtre.tous;

  /// Pourquoi le dernier fichier choisi ne s'est pas lu.
  String? _souci;

  List<FeuilleLue> _brutes = const [];
  List<FeuilleComprise> _feuilles = const [];

  /// Ce que la personne a changé : les colonnes, les feuilles, puis vin par vin. Une liste relue le retrouve.
  final _corrections = <String, Map<int, RoleDeColonne>>{};
  final _feuillesChoisies = <String, bool>{};
  final _retouches = <String, List<Retouche>>{};
  Map<ImportedWineCandidate, String> _cles = Map.identity();

  /// Les vins déjà entrés en cave, si l'import s'est arrêté en route : recommencer ne double rien.
  final _entres = <String>{};

  /// Ce que le sommelier a lu des lignes restées sans vin, par feuille.
  final _lusParLeSommelier = <String, List<ImportedWineCandidate>>{};

  double? _progres;
  List<Phrase> _phrases = const [];
  String? _detail;
  bool _arret = false;

  @override
  void initState() {
    super.initState();
    Usage.trace('import_excel');
  }

  // ─── Choisir, lire, comprendre ──────────────────────────────────────────────────────────────────

  Future<void> _choisir() async {
    try {
      // Tous les fichiers : limité aux tableurs, le téléphone grisait des listes que l'app sait lire. Sa nature se lit
      // dans le fichier, et l'écran dit quoi faire de ce qui n'est pas une liste.
      final choix = await FilePicker.pickFiles(type: FileType.any, withData: true);
      final fichier = choix?.files.firstOrNull;
      if (fichier != null && mounted) await lire(fichier.bytes ?? Uint8List(0), fichier.name);
    } catch (e) {
      AppLogger.error('EXCEL_IMPORT', 'Le téléphone n\'a pas ouvert le fichier', e);
      if (mounted) setState(() => _souci = MotsDeLImport.refus(FichierRefuse.vide));
    }
  }

  Future<void> _coller() async {
    final texte = await CollerUneListe.montrer(context);
    if (texte != null && mounted) await lire(utf8.encode(texte), tr('Liste collée', 'Pasted list'));
  }

  /// Lit un fichier et montre ce qu'il contient.
  @visibleForTesting
  Future<void> lire(Uint8List octets, String nom) async {
    setState(() {
      _etape = _Etape.lecture;
      _filtre = _Filtre.tous;
      _phrases = const [
        Phrase('Le sommelier lit votre liste…', 'The sommelier is reading your list…'),
        Phrase('Il reconnaît chaque vin…', 'Recognising each wine…'),
        Phrase('Il retrouve couleurs et appellations…', 'Finding colours and appellations…'),
      ];
      _progres = null;
      _detail = nom;
      _souci = null;
      _feuilles = const [];
      _corrections.clear();
      _feuillesChoisies.clear();
      _retouches.clear();
      _entres.clear();
      _lusParLeSommelier.clear();
    });
    final genre = RegExp(r'\.([A-Za-z0-9]{1,5})$').firstMatch(nom)?.group(1)?.toLowerCase() ?? 'texte';
    // L'attente se dessine d'abord : lire le fichier occupe tout, sur le web surtout.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!mounted) return;
    List<FeuilleComprise>? lues;
    try {
      _brutes = LecteurDeClasseur.lire(octets, nomDuFichier: nom);
      await _comprendre();
      if (!mounted) return;
      _noterCeQuiEstLu(genre);
      setState(() => _etape = _Etape.revue);
      lues = _feuilles;
    } on FichierRefuse catch (raison) {
      AppLogger.info('EXCEL_IMPORT', 'Fichier refusé ($genre) : ${raison.name}');
      if (mounted) _revenir(MotsDeLImport.refus(raison));
      return;
    } catch (e, pile) {
      AppLogger.error('EXCEL_IMPORT', 'Liste illisible ($genre)', e, pile);
      if (mounted) {
        _revenir(tr('L\'app n\'a pas réussi à lire ce fichier. Copiez votre liste depuis le tableur, puis collez-la ici.',
            'The app couldn\'t read this file. Copy your list from the spreadsheet, then paste it here.'));
      }
    }
    // La liste s'affiche d'abord : sur le web, en tirer l'extrait occupe la page un instant.
    await WidgetsBinding.instance.endOfFrame;
    await ExtraitsDImport.garder(octets, nom, lues: lues);
  }

  void _revenir(String? souci) => setState(() {
        _etape = _Etape.accueil;
        _souci = souci;
      });

  Future<void> _comprendre() async {
    final feuilles = await ListeDeCave.comprendreEnDouceur(_brutes, corrections: _corrections, progres: (p) {
      if (mounted) setState(() => _progres = p);
    });
    if (!mounted) return;
    final cave = await _bouteillesDeLaCave();
    final vins = [for (final f in feuilles) ...f.vins];
    ListeDeCave.marquerDejaEnCave(vins, cave);
    final cles = Map<ImportedWineCandidate, String>.identity(), vues = <String, int>{};
    for (final v in vins) {
      // Deux vins peuvent venir de la même ligne : sur un plan de cave, chaque case en est un.
      final ligne = '${v.feuille}|${v.ligne}', rang = vues[ligne] = (vues[ligne] ?? 0) + 1;
      final cle = cles[v] = '$ligne|$rang';
      for (final r in _retouches[cle] ?? const <Retouche>[]) {
        r(v);
      }
    }
    _feuilles = feuilles;
    _cles = cles;
  }

  /// Pour reconnaître les vins déjà rangés. Sans réseau, la copie du téléphone suffit ; sans rien, on n'attend pas.
  Future<List<Bottle>> _bouteillesDeLaCave() async {
    try {
      final cave = await caveOuRanger(ref, widget.cellarId);
      return await ref.read(bottlesProvider(cave).future).timeout(const Duration(seconds: 6));
    } catch (_) {
      return const [];
    }
  }

  /// Ce que le journal dit d'une lecture : des comptes et des colonnes. Les lignes, elles, sont dans l'extrait
  /// ([ExtraitsDImport]), que la personne peut refuser.
  void _noterCeQuiEstLu(String genre) {
    for (final f in _feuilles) {
      final inconnues = [for (final c in f.colonnes) if (c.role == RoleDeColonne.autre) c.titre.length > 24 ? c.titre.substring(0, 24) : c.titre];
      AppLogger.info(
          'EXCEL_IMPORT',
          'Liste lue ($genre) : ${f.feuille.lignes.length} lignes, ${f.vins.length} vins, ${f.nonLues.length} sans vin, '
              '${f.vins.where((v) => v.doutes.isNotEmpty).length} à vérifier${f.aPart == null ? '' : ', à part (${f.aPart!.name})'} ; '
              'colonnes : ${[for (final c in f.colonnes) if (c.role != RoleDeColonne.autre) c.role.name].join(', ')}'
              '${inconnues.isEmpty ? '' : ' ; autres titres : ${inconnues.take(8).join(', ')}'}');
    }
  }

  Future<void> _corrigerUneColonne(FeuilleComprise f, int colonne, RoleDeColonne role) async {
    setState(() {
      (_corrections[f.nom] ??= {})[colonne] = role;
      _etape = _Etape.lecture;
      _phrases = const [Phrase('Votre liste est relue avec cette colonne…', 'Reading your list again with this column…')];
      _progres = null;
      _detail = null;
    });
    AppLogger.info('EXCEL_IMPORT', 'Colonne corrigée : ${role.name}');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!mounted) return;
    await _comprendre();
    if (mounted) setState(() => _etape = _Etape.revue);
  }

  Future<void> _faireLire(FeuilleComprise f) async {
    if (!await AccordIa.obtenir() || !mounted) return;
    setState(() {
      _etape = _Etape.lecture;
      _phrases = const [Phrase('Le sommelier relit ces lignes…', 'The sommelier is reading these lines…')];
      _progres = 0;
      _detail = null;
      _arret = false;
    });
    final service = widget.sommelier ?? ExcelImportService();
    final lus = await service.faireLire(f, continuer: () => mounted && !_arret, progres: (p) {
      if (mounted) setState(() => _progres = p);
    });
    if (!mounted) return;
    ListeDeCave.marquerDejaEnCave(lus, await _bouteillesDeLaCave());
    if (!mounted) return;
    setState(() {
      if (lus.isNotEmpty || service.derniereErreur == null) _lusParLeSommelier[f.nom] = lus;
      _feuillesChoisies[f.nom] = true;
      _etape = _Etape.revue;
    });
    _dire(switch (service.derniereErreur) {
      'limite_du_jour' => tr('La limite du jour est atteinte : réessayez demain.', 'Today\'s limit is reached: try again tomorrow.'),
      'sans_accord' => AccordIa.refus,
      null => lus.isEmpty
          ? tr('Le sommelier n\'y reconnaît aucun vin.', 'The sommelier recognises no wine there.')
          : tr('Le sommelier y lit {n}, à vérifier.', 'The sommelier reads {n} there, to be checked.', {'n': MotsDeLImport.vins(lus.length)}),
      _ => tr('Le sommelier n\'a pas pu tout lire. Vérifiez votre connexion et réessayez.',
          'The sommelier couldn\'t read everything. Check your connection and try again.'),
    });
  }

  void _dire(String texte) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));

  // ─── Ce qui sera importé ────────────────────────────────────────────────────────────────────────

  bool _prise(FeuilleComprise f) => _feuillesChoisies[f.nom] ?? f.aPart == null;

  List<ImportedWineCandidate> _vinsDe(FeuilleComprise f) => [
        for (final v in f.vins)
          if (!_entres.contains(_cles[v])) v,
        ...?_lusParLeSommelier[f.nom],
      ];

  List<ImportedWineCandidate> get _vins => [for (final f in _feuilles) if (_prise(f)) ..._vinsDe(f)];

  bool _montre(ImportedWineCandidate v) => switch (_filtre) {
        _Filtre.tous => true,
        _Filtre.aVerifier => v.isSelected && v.doutes.isNotEmpty,
        _Filtre.decoches => !v.isSelected,
      };

  void _retoucher(Iterable<ImportedWineCandidate> vins, Retouche r) => setState(() {
        for (final v in vins.toList()) {
          r(v);
          if (_cles[v] case final cle?) (_retouches[cle] ??= []).add(r);
        }
        // Le dernier vin à vérifier l'est : la liste entière revient.
        if (!_vins.any(_montre)) _filtre = _Filtre.tous;
      });

  // ─── L'entrée en cave ───────────────────────────────────────────────────────────────────────────

  Future<void> _importer() async {
    final choisis = [for (final v in _vins) if (v.isSelected) v];
    if (choisis.isEmpty || _etape == _Etape.entree) return;
    final repo = ref.read(cellarRepositoryProvider);
    final cave = await caveOuRanger(ref, widget.cellarId);
    if (!mounted) return;
    if (cave == null) {
      _dire(tr('Votre cave n\'est pas encore prête. Ouvrez-la une fois, puis revenez ici.', 'Your cellar isn\'t ready yet. Open it once, then come back here.'));
      return;
    }
    void avancer(int faits) {
      if (!mounted) return;
      setState(() {
        _progres = faits / choisis.length;
        _detail = tr('{n} / {total} vins', '{n} / {total} wines', {'n': MotsDeLImport.nombre(faits), 'total': MotsDeLImport.nombre(choisis.length)});
      });
    }

    setState(() {
      _etape = _Etape.entree;
      _arret = false;
      _phrases = const [
        Phrase('Vos vins entrent en cave…', 'Your wines are going into the cellar…'),
        Phrase('Chaque bouteille trouve sa place…', 'Each bottle is finding its place…'),
      ];
    });
    avancer(0);
    bool continuer() => mounted && !_arret;
    final resultat = repo.peutRangerParLots(cave)
        ? await ImportDeCave.rangerParLots(choisis, (lot) => repo.rangerUnLot(cave, lot),
            estUneCoupure: estUneCoupureReseau, progres: avancer, continuer: continuer)
        : await ImportDeCave.ranger(choisis, (v) => _rangerUnVin(repo, cave, v), progres: avancer, continuer: continuer);
    if (resultat.erreur case final e?) {
      AppLogger.error('EXCEL_IMPORT', 'Import incomplet : ${resultat.ranges.length} sur ${choisis.length}', e);
    } else {
      AppLogger.info('EXCEL_IMPORT', 'Import : ${resultat.ranges.length} vins sur ${choisis.length}, ${resultat.bouteilles} bouteilles');
    }
    if (!mounted) return;

    // Ce qui est rangé quitte la liste : recommencer ne double rien.
    setState(() {
      _entres.addAll([for (final v in resultat.ranges) _cles[v]].nonNulls);
      for (final lus in _lusParLeSommelier.values) {
        lus.removeWhere(resultat.ranges.contains);
      }
      _filtre = _Filtre.tous;
      _etape = _vins.isEmpty ? _Etape.accueil : _Etape.revue;
    });
    if (resultat.ranges.isNotEmpty) notifyCellarChanged(ref, cave);
    if (resultat.ranges.length < choisis.length) {
      final e = resultat.erreur;
      _dire([
        tr('{n} dans votre cave. Le reste attend dans la liste.', '{n} in your cellar. The rest is waiting in the list.',
            {'n': MotsDeLImport.bouteilles(resultat.bouteilles)}),
        if (e != null) messageDErreur(e),
      ].join(' '));
      return;
    }
    await _finir(resultat.bouteilles);
  }

  /// Sans compte, ou dans une cave qui n'existe encore que sur ce téléphone : une bouteille à la fois, comme à la main.
  static Future<void> _rangerUnVin(CellarRepository repo, String cave, ImportedWineCandidate v) => repo.addBottle(
        cellarId: cave,
        wineName: v.name,
        vintage: v.vintage,
        producer: v.producer,
        wineType: v.type,
        country: v.country,
        region: v.region,
        subRegion: v.subRegion,
        appellation: v.appellation,
        classification: v.classification,
        cuveeParcel: v.cuvee,
        alcoholPct: v.alcoholPct,
        quantity: v.quantity,
        purchasePrice: v.purchasePrice,
        currency: v.currency,
        purchaseLocation: v.purchaseLocation,
        purchaseDate: v.purchaseDate,
        rack: v.rack,
        shelf: v.shelf,
        position: v.position,
        notes: v.notes,
        grapes: v.cepages.isEmpty ? null : [for (final c in v.cepages) Grape(name: c)],
        idealDrinkingStart: v.drinkStart,
        idealDrinkingEnd: v.drinkEnd,
        bottleSize: v.bottleSize,
      );

  Future<void> _finir(int bouteilles) async {
    final restants = _vins.length;
    final voirMaCave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 36),
        title: Text(bouteilles == 1
            ? tr('1 bouteille est entrée dans votre cave', '1 bottle is now in your cellar')
            : tr('{n} sont entrées dans votre cave', '{n} are now in your cellar', {'n': MotsDeLImport.bouteilles(bouteilles)})),
        content: restants == 0
            ? null
            : Text(restants == 1
                ? tr('Un vin décoché attend encore dans la liste.', 'One unticked wine is still in the list.')
                : tr('{n} décochés attendent encore dans la liste.', '{n} left unticked are still in the list.', {'n': MotsDeLImport.vins(restants)})),
        actions: [
          if (restants > 0) TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Revenir à la liste', 'Back to the list'))),
          FilledButton(
            key: const ValueKey('voir-ma-cave'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Voir ma cave', 'See my cellar')),
          ),
        ],
      ),
    );
    // Un appui à côté ne fait pas perdre les vins qui attendent.
    if (!mounted || voirMaCave != true && restants > 0) return;
    setState(() => _etape = _Etape.accueil);
    _sortir();
  }

  void _sortir() => context.canPop() ? context.pop() : context.go('/');

  Future<void> _demanderAvantDeSortir() async {
    if (_etape == _Etape.entree) {
      _dire(tr('L\'import continue. Vous pouvez l\'arrêter avec le bouton.', 'The import is still running. You can stop it with the button.'));
      return;
    }
    final n = _vins.where((v) => v.isSelected).length;
    final sortir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Abandonner cet import ?', 'Discard this import?')),
        content: Text(n == 1
            ? tr('1 vin attend encore : il n\'est pas dans votre cave.', '1 wine still waiting: not in your cellar yet.')
            : tr('{n} attendent encore : ils ne sont pas dans votre cave.', '{n} still waiting: not in your cellar yet.', {'n': MotsDeLImport.vins(n)})),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Abandonner', 'Discard'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Continuer', 'Keep going')),
          ),
        ],
      ),
    );
    if (sortir != true || !mounted) return;
    setState(() => _etape = _Etape.accueil);
    _sortir();
  }

  // ─── L'écran ────────────────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final occupe = _etape == _Etape.lecture || _etape == _Etape.entree;
    final vins = _etape == _Etape.revue ? _vins : const <ImportedWineCandidate>[];
    final choisis = [for (final v in vins) if (v.isSelected) v];
    return PopScope(
      canPop: _etape != _Etape.entree && choisis.isEmpty,
      onPopInvokedWithResult: (parti, _) {
        if (!parti) _demanderAvantDeSortir();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Importer ma liste', 'Import my list')),
          actions: [
            if (_etape == _Etape.revue)
              IconButton(
                key: const ValueKey('autre-fichier'),
                icon: const Icon(Icons.folder_open_outlined),
                tooltip: tr('Choisir un autre fichier', 'Choose another file'),
                onPressed: _choisir,
              ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: occupe
                ? _attente()
                : _etape == _Etape.accueil
                    ? AccueilDeLImport(cellarId: widget.cellarId, souci: _souci, onChoisir: _choisir, onColler: _coller)
                    : _revue(vins, choisis),
          ),
        ),
        bottomNavigationBar: _etape == _Etape.revue && vins.isNotEmpty ? _barre(choisis) : null,
      ),
    );
  }

  Widget _attente() => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChatmelierWaitingStage(
                mascotte: Mascotte.carte,
                phrases: _phrases,
                progression: _progres,
                couleurDeBarre: const Color(0xFF8B1E3F),
                detail: _detail,
              ),
              if (_etape == _Etape.entree || _lusEnCours) ...[
                const SizedBox(height: 20),
                TextButton(
                  key: const ValueKey('arreter-l-import'),
                  onPressed: _arret ? null : () => setState(() => _arret = true),
                  child: Text(_arret ? tr('Un instant, l\'envoi en cours se termine…', 'One moment, the current step is finishing…') : tr('Arrêter', 'Stop')),
                ),
              ],
            ],
          ),
        ),
      );

  /// Le sommelier lit : c'est la seule lecture assez longue pour vouloir l'arrêter.
  bool get _lusEnCours => _etape == _Etape.lecture && _feuilles.isNotEmpty && _progres != null && _phrases.length == 1 && !_arret;

  Widget _revue(List<ImportedWineCandidate> vins, List<ImportedWineCandidate> choisis) {
    final theme = Theme.of(context);
    final avecVins = [for (final f in _feuilles) if (_vinsDe(f).isNotEmpty) f];
    final prises = [for (final f in _feuilles) if (_prise(f)) f];
    // Une feuille de statistiques n'a pas à montrer ses colonnes, sauf si rien d'autre n'a donné de vin.
    final aMontrer = avecVins.isEmpty ? _feuilles : [for (final f in avecVins) if (_prise(f)) f];
    final montres = [for (final v in vins) if (_montre(v)) v];
    final aVerifier = choisis.where((v) => v.doutes.isNotEmpty).length, decoches = vins.length - choisis.length;
    final enTete = <Widget>[
      if (avecVins.isEmpty) const RienDeReconnu() else ResumeDeLImport(vins: choisis),
      if (avecVins.length > 1 || avecVins.any((f) => f.aPart != null))
        FeuillesDuFichier(
          feuilles: avecVins,
          prise: _prise,
          nombre: (f) => _vinsDe(f).length,
          onChoisir: (f, oui) => setState(() => _feuillesChoisies[f.nom] = oui),
        ),
      if (aMontrer.isNotEmpty) ColonnesReconnues(feuilles: aMontrer, ouvertes: avecVins.isEmpty, onCorriger: _corrigerUneColonne),
      for (final f in avecVins.isEmpty ? _feuilles : prises)
        if (f.nonLues.isNotEmpty)
          LignesSansVin(feuille: f, onFaireLire: _lusParLeSommelier.containsKey(f.nom) ? null : () => _faireLire(f)),
      if (vins.isNotEmpty)
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                children: [
                  for (final (filtre, texte, n) in [
                    (_Filtre.tous, tr('Tous', 'All'), vins.length),
                    (_Filtre.aVerifier, tr('À vérifier', 'To check'), aVerifier),
                    (_Filtre.decoches, tr('Décochés', 'Unticked'), decoches),
                  ])
                    if (filtre == _Filtre.tous || n > 0)
                      ChoiceChip(
                        key: ValueKey('filtre-${filtre.name}'),
                        showCheckmark: false,
                        label: Text('$texte · ${MotsDeLImport.nombre(n)}'),
                        selected: _filtre == filtre,
                        onSelected: (_) => setState(() => _filtre = filtre),
                      ),
                ],
              ),
            ),
            if (_filtre == _Filtre.aVerifier)
              TextButton(
                key: const ValueKey('tout-est-juste'),
                onPressed: () => _retoucher(montres, (v) => v.doutes.clear()),
                child: Text(tr('Tout est juste', 'All correct')),
              )
            else
              TextButton(
                key: const ValueKey('tout-cocher'),
                onPressed: () {
                  final cocher = montres.any((v) => !v.isSelected);
                  _retoucher(montres, (v) => v.isSelected = cocher);
                },
                child: Text(montres.any((v) => !v.isSelected) ? tr('Tout cocher', 'Tick all') : tr('Tout décocher', 'Untick all')),
              ),
          ],
        ),
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: enTete.length + montres.length,
      itemBuilder: (_, i) {
        if (i < enTete.length) return Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: enTete[i]);
        final v = montres[i - enTete.length];
        return DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.35), width: 0.6))),
          child: LigneDeVinImporte(key: ObjectKey(v), vin: v, onRetouche: (r) => _retoucher([v], r)),
        );
      },
    );
  }

  Widget _barre(List<ImportedWineCandidate> choisis) {
    final theme = Theme.of(context);
    final aVerifier = choisis.where((v) => v.doutes.isNotEmpty).length;
    final nom = _nomDeLaCave;
    final precisions = [
      if (nom != null) tr('Dans « {cave} ».', 'Into “{cave}”.', {'cave': nom}),
      if (aVerifier > 0)
        aVerifier == 1
            ? tr('1 vin reste à vérifier : l\'app gardera le plus probable.', '1 wine left to check: the app will keep the likeliest answer.')
            : tr('{n} restent à vérifier : l\'app gardera le plus probable.', '{n} left to check: the app will keep the likeliest answer.', {'n': MotsDeLImport.vins(aVerifier)}),
    ].join(' ');
    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (precisions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(precisions,
                          textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ),
                  FilledButton(
                    key: const ValueKey('importer'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF8B1E3F),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: choisis.isEmpty ? null : _importer,
                    child: Text(
                      choisis.isEmpty
                          ? tr('Aucun vin coché', 'No wine ticked')
                          : tr('Importer {n}', 'Import {n}', {'n': MotsDeLImport.bouteilles(choisis.fold(0, (s, v) => s + v.quantity))}),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Le nom de la cave où les vins iront, quand la personne en a plusieurs.
  String? get _nomDeLaCave {
    final caves = ref.watch(userCellarsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    if (caves.length < 2) return null;
    final ouverte = widget.cellarId.isNotEmpty ? widget.cellarId : ref.watch(currentCellarIdProvider);
    final choisie = caves.where((c) => c['cellar_id']?.toString() == ouverte || (c['cellars'] is Map && c['cellars']['id']?.toString() == ouverte)).firstOrNull ??
        caves.first;
    final cave = choisie['cellars'];
    return cave is Map ? (cave['nickname'] ?? cave['name'])?.toString() : null;
  }
}
