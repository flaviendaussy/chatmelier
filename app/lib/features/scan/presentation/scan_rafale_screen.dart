import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../data/scan_service.dart';
import '../domain/scan_result.dart';

enum _StatutLotScan { enAttente, enCours, pret, erreur }

class _ElementRafale {
  final String id;
  final String? chemin;
  final Uint8List bytes;
  final _StatutLotScan statut;
  final ScanResult? resultat;
  final String? erreur;
  final int quantite;
  final double? prix;

  const _ElementRafale({
    required this.id,
    this.chemin,
    required this.bytes,
    this.statut = _StatutLotScan.enAttente,
    this.resultat,
    this.erreur,
    this.quantite = 1,
    this.prix,
  });

  _ElementRafale copyWith({
    _StatutLotScan? statut,
    ScanResult? resultat,
    String? erreur,
    bool effacerErreur = false,
    int? quantite,
    double? prix,
  }) =>
      _ElementRafale(
        id: id,
        chemin: chemin,
        bytes: bytes,
        statut: statut ?? this.statut,
        resultat: resultat ?? this.resultat,
        erreur: effacerErreur ? null : (erreur ?? this.erreur),
        quantite: quantite ?? this.quantite,
        prix: prix ?? this.prix,
      );
}

/// Scan en rafale (« Retour de courses ou de salon ») :
/// enchaîne jusqu'à 10 photos d'étiquettes, analyse 2 bouteilles à la fois en parallèle,
/// puis permet de vérifier et tout ajouter à la cave en un seul geste.
class ScanRafaleScreen extends ConsumerStatefulWidget {
  const ScanRafaleScreen({super.key});

  @override
  ConsumerState<ScanRafaleScreen> createState() => _ScanRafaleScreenState();
}

class _ScanRafaleScreenState extends ConsumerState<ScanRafaleScreen> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);
  static const _maxPhotos = 10;

  final ImagePicker _picker = ImagePicker();
  final TextEditingController _magasinCtrl = TextEditingController();
  final List<_ElementRafale> _items = [];
  String? _caveChoisieId;
  bool _analyseEnCours = false;
  bool _encavageEnCours = false;

  @override
  void initState() {
    super.initState();
    Usage.trace('scan_rafale');
  }

  @override
  void dispose() {
    _magasinCtrl.dispose();
    super.dispose();
  }

  int get _placesRestantes => (_maxPhotos - _items.length).clamp(0, _maxPhotos);
  int get _nbEnAttente => _items.where((e) => e.statut == _StatutLotScan.enAttente || e.statut == _StatutLotScan.erreur).length;
  int get _nbPrets => _items.where((e) => e.statut == _StatutLotScan.pret && e.resultat != null).length;
  int get _totalBouteillesPretes => _items
      .where((e) => e.statut == _StatutLotScan.pret && e.resultat != null)
      .fold<int>(0, (s, e) => s + e.quantite);

  Future<void> _prendrePhoto() async {
    if (_placesRestantes <= 0) return;
    try {
      final f = await _picker.pickImage(source: ImageSource.camera, imageQuality: 90);
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      if (!mounted || bytes.isEmpty) return;
      HapticFeedback.lightImpact();
      setState(() {
        _items.add(_ElementRafale(id: const Uuid().v4(), chemin: f.path, bytes: bytes));
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  Future<void> _choisirGalerie() async {
    if (_placesRestantes <= 0) return;
    try {
      final fichiers = await _picker.pickMultiImage(imageQuality: 90);
      if (fichiers.isEmpty || !mounted) return;
      final ajouts = <_ElementRafale>[];
      for (final f in fichiers.take(_placesRestantes)) {
        final bytes = await f.readAsBytes();
        if (bytes.isNotEmpty) {
          ajouts.add(_ElementRafale(id: const Uuid().v4(), chemin: f.path, bytes: bytes));
        }
      }
      if (!mounted || ajouts.isEmpty) return;
      setState(() => _items.addAll(ajouts));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    }
  }

  Future<void> _lancerAnalyse() async {
    if (_analyseEnCours) return;
    final cibles = [
      for (final e in _items)
        if (e.statut == _StatutLotScan.enAttente || e.statut == _StatutLotScan.erreur) e.id,
    ];
    if (cibles.isEmpty) return;

    final lang = Localizations.localeOf(context).languageCode;
    final service = ScanService(ref.read(supabaseProvider));
    setState(() => _analyseEnCours = true);

    // Concurrence bornée à 2 requêtes simultanées pour rester rapide sans saturer le mobile ni l'API.
    var cursor = 0;
    Future<void> worker() async {
      while (cursor < cibles.length && mounted) {
        final id = cibles[cursor++];
        final idx = _items.indexWhere((x) => x.id == id);
        if (idx < 0) continue;
        final item = _items[idx];
        setState(() {
          _items[idx] = item.copyWith(statut: _StatutLotScan.enCours, effacerErreur: true);
        });
        try {
          final res = await service.analyzeBottleImage(
            imageBytes: item.bytes,
            imagePath: item.chemin,
            languageCode: lang,
          );
          if (!mounted) return;
          final curIdx = _items.indexWhere((x) => x.id == id);
          if (curIdx >= 0) {
            setState(() {
              _items[curIdx] = _items[curIdx].copyWith(
                statut: _StatutLotScan.pret,
                resultat: res,
                prix: res.estimatedMarketValue,
              );
            });
          }
        } catch (e) {
          if (!mounted) return;
          final curIdx = _items.indexWhere((x) => x.id == id);
          if (curIdx >= 0) {
            setState(() {
              _items[curIdx] = _items[curIdx].copyWith(
                statut: _StatutLotScan.erreur,
                erreur: messageDErreur(e),
              );
            });
          }
        }
      }
    }

    try {
      await Future.wait([worker(), worker()]);
    } finally {
      if (mounted) setState(() => _analyseEnCours = false);
    }
  }

  Future<void> _editerLigne(_ElementRafale item) async {
    final res = await showDialog<({ScanResult resultat, double? prix})>(
      context: context,
      builder: (_) => _DialogEditerLigneRafale(item: item),
    );
    if (!mounted || res == null) return;
    final idx = _items.indexWhere((x) => x.id == item.id);
    if (idx < 0) return;
    setState(() {
      _items[idx] = _items[idx].copyWith(resultat: res.resultat, prix: res.prix);
    });
  }

  List<({String id, String nom})> _extraireCaves(List<Map<String, dynamic>> raw) {
    final res = <({String id, String nom})>[];
    for (final item in raw) {
      final map = item['cellars'];
      final id = (map is Map ? map['id'] : item['cellar_id'])?.toString() ?? '';
      final nom = (map is Map ? map['name'] : item['name'])?.toString().trim() ?? '';
      if (id.isNotEmpty) res.add((id: id, nom: nom.isNotEmpty ? nom : tr('Ma cave', 'My cellar')));
    }
    return res;
  }

  Future<void> _toutAjouter(List<({String id, String nom})> caves) async {
    final prets = _items.where((e) => e.statut == _StatutLotScan.pret && e.resultat != null).toList();
    if (prets.isEmpty || _encavageEnCours) return;
    final cellarId = _caveChoisieId ??
        ref.read(currentCellarIdProvider) ??
        (caves.isNotEmpty ? caves.first.id : null);
    if (cellarId == null || cellarId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Créez d\'abord une cave pour ajouter ces bouteilles.',
            'Create a cellar first to add these bottles.'))),
      );
      return;
    }

    setState(() => _encavageEnCours = true);
    final repo = ref.read(cellarRepositoryProvider);
    final magasin = _magasinCtrl.text.trim().isEmpty ? null : _magasinCtrl.text.trim();
    var ajoutees = 0;

    try {
      for (final item in prets) {
        final r = item.resultat!;
        await repo.addBottle(
          cellarId: cellarId,
          wineName: r.name,
          vintage: r.vintage,
          producer: r.producer,
          wineType: r.wineType,
          country: r.country.trim().isEmpty ? null : r.country.trim(),
          region: r.region.trim().isEmpty ? null : r.region.trim(),
          appellation: r.appellation,
          quantity: item.quantite,
          purchasePrice: item.prix,
          currency: r.estimatedValueCurrency.isNotEmpty ? r.estimatedValueCurrency : 'EUR',
          purchaseLocation: magasin,
          sourceType: 'scan_rafale',
          foodPairings: r.foodPairings.isNotEmpty ? r.foodPairings : null,
          grapes: r.grapes.isNotEmpty ? r.grapes : null,
          idealDrinkingStart: r.idealDrinkingStart,
          idealDrinkingEnd: r.idealDrinkingEnd,
          peakDrinkingStart: r.peakDrinkingStart,
          peakDrinkingEnd: r.peakDrinkingEnd,
          localPhotoPath: item.chemin,
        );
        ajoutees += item.quantite;
      }
      notifyCellarChanged(ref, cellarId);
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(
            '{n} bouteille(s) ajoutée(s) à votre cave !',
            '{n} bottle(s) added to your cellar!',
            {'n': ajoutees},
          )),
        ),
      );
      context.go('/');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageDErreur(e))));
    } finally {
      if (mounted) setState(() => _encavageEnCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cavesAsync = ref.watch(userCellarsProvider);
    final caves = _extraireCaves(cavesAsync.valueOrNull ?? const []);
    final currentId = ref.watch(currentCellarIdProvider);
    final activeCellarId = (_caveChoisieId != null && caves.any((c) => c.id == _caveChoisieId))
        ? _caveChoisieId
        : (caves.any((c) => c.id == currentId) ? currentId : (caves.isNotEmpty ? caves.first.id : null));

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Scan en rafale', 'Batch scan')),
        actions: [
          if (_items.isNotEmpty && !_analyseEnCours)
            IconButton(
              tooltip: tr('Tout effacer', 'Clear all'),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => setState(() => _items.clear()),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr(
                      'Retour de courses ou de salon ? Enchaînez jusqu\'à 10 étiquettes puis ajoutez-les en une seule fois.',
                      'Back from a wine run or fair? Snap up to 10 labels and add them to your cellar in one tap.',
                    ),
                    style: TextStyle(fontSize: 13, color: isDark ? Colors.white70 : Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('rafale_camera'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _bordeaux,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(46),
                          ),
                          onPressed: (_placesRestantes > 0 && !_analyseEnCours) ? _prendrePhoto : null,
                          icon: const Icon(Icons.camera_alt_outlined, size: 18),
                          label: Text(tr('Prendre une photo', 'Take photo')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('rafale_galerie'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: accentLisible(context, _or),
                            side: BorderSide(color: _or.withValues(alpha: 0.7)),
                            minimumSize: const Size.fromHeight(46),
                          ),
                          onPressed: (_placesRestantes > 0 && !_analyseEnCours) ? _choisirGalerie : null,
                          icon: const Icon(Icons.photo_library_outlined, size: 18),
                          label: Text(tr('Galerie (plusieurs)', 'Gallery (multi)')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.burst_mode_outlined, size: 48, color: Colors.grey.withValues(alpha: 0.45)),
                            const SizedBox(height: 12),
                            Text(
                              tr(
                                'Ajoutez vos premières étiquettes ci-dessus ({m} max par lot).',
                                'Add your first labels above ({m} max per batch).',
                                {'m': _maxPhotos},
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: isDark ? Colors.white60 : Colors.black54),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      itemCount: _items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) => _tuileItem(idx, _items[idx], isDark),
                    ),
            ),
            if (_items.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E1922) : const Color(0xFFFAF7F2),
                  border: Border(top: BorderSide(color: Colors.grey.withValues(alpha: 0.2))),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_nbPrets > 0) ...[
                      Row(
                        children: [
                          if (caves.length >= 2) ...[
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: activeCellarId,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: tr('Cave', 'Cellar'),
                                  isDense: true,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                items: [
                                  for (final c in caves)
                                    DropdownMenuItem(value: c.id, child: Text(c.nom, overflow: TextOverflow.ellipsis)),
                                ],
                                onChanged: (v) => setState(() => _caveChoisieId = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: TextField(
                              key: const Key('rafale_magasin'),
                              controller: _magasinCtrl,
                              decoration: InputDecoration(
                                labelText: tr('Magasin / Salon (optionnel)', 'Store / Fair (optional)'),
                                isDense: true,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (_nbEnAttente > 0)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const Key('rafale_lancer_analyse'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _or,
                            foregroundColor: Colors.black,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: _analyseEnCours ? null : _lancerAnalyse,
                          icon: _analyseEnCours
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                              : const Icon(Icons.auto_awesome_outlined, size: 18),
                          label: Text(
                            _analyseEnCours
                                ? tr('Analyse en cours…', 'Analyzing…')
                                : tr('Analyser ({n})', 'Analyze ({n})', {'n': _nbEnAttente}),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    if (_nbPrets > 0) ...[
                      if (_nbEnAttente > 0) const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const Key('rafale_tout_ajouter'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _bordeaux,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: (_encavageEnCours || _analyseEnCours) ? null : () => _toutAjouter(caves),
                          icon: _encavageEnCours
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.inventory_2_outlined, size: 18),
                          label: Text(
                            tr('Tout ajouter à ma cave ({n})', 'Add all to my cellar ({n})', {'n': _totalBouteillesPretes}),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tuileItem(int idx, _ElementRafale item, bool isDark) {
    final res = item.resultat;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF28212D) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.memory(item.bytes, width: 52, height: 68, fit: BoxFit.cover),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: switch (item.statut) {
              _StatutLotScan.enAttente => Text(
                  tr('Prêt à analyser', 'Ready to analyze'),
                  style: TextStyle(color: isDark ? Colors.white70 : Colors.black54, fontSize: 13),
                ),
              _StatutLotScan.enCours => Row(
                  children: [
                    const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 8),
                    Text(tr('Lecture de l\'étiquette…', 'Reading label…'), style: const TextStyle(fontSize: 13)),
                  ],
                ),
              _StatutLotScan.erreur => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Lecture impossible', 'Couldn\'t read label'),
                      style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.orange, fontSize: 13),
                    ),
                    if ((item.erreur ?? '').isNotEmpty)
                      Text(item.erreur!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                  ],
                ),
              _StatutLotScan.pret => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${res!.name}${res.vintage != null ? ' ${res.vintage}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    Text(
                      [
                        if ((res.producer ?? '').trim().isNotEmpty) res.producer!.trim(),
                        if ((item.prix ?? 0) > 0) '${item.prix!.toStringAsFixed(0)} ${res.estimatedValueCurrency.isNotEmpty ? res.estimatedValueCurrency : '€'}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white60 : Colors.black54),
                    ),
                    Row(
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          icon: const Icon(Icons.remove_circle_outline, size: 18),
                          onPressed: item.quantite > 1
                              ? () => setState(() => _items[idx] = item.copyWith(quantite: item.quantite - 1))
                              : null,
                        ),
                        Text('${item.quantite}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          icon: const Icon(Icons.add_circle_outline, size: 18),
                          onPressed: () => setState(() => _items[idx] = item.copyWith(quantite: item.quantite + 1)),
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => _editerLigne(item),
                          child: Text(tr('Modifier', 'Edit'), style: const TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                  ],
                ),
            },
          ),
          IconButton(
            tooltip: tr('Retirer', 'Remove'),
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: _analyseEnCours ? null : () => setState(() => _items.removeAt(idx)),
          ),
        ],
      ),
    );
  }
}

class _DialogEditerLigneRafale extends StatefulWidget {
  final _ElementRafale item;
  const _DialogEditerLigneRafale({required this.item});

  @override
  State<_DialogEditerLigneRafale> createState() => _DialogEditerLigneRafaleState();
}

class _DialogEditerLigneRafaleState extends State<_DialogEditerLigneRafale> {
  late final TextEditingController _nomCtrl;
  late final TextEditingController _prodCtrl;
  late final TextEditingController _milCtrl;
  late final TextEditingController _prixCtrl;

  @override
  void initState() {
    super.initState();
    final r = widget.item.resultat!;
    _nomCtrl = TextEditingController(text: r.name);
    _prodCtrl = TextEditingController(text: r.producer ?? '');
    _milCtrl = TextEditingController(text: r.vintage?.toString() ?? '');
    _prixCtrl = TextEditingController(
      text: widget.item.prix != null && widget.item.prix! > 0 ? widget.item.prix!.toStringAsFixed(2) : '',
    );
  }

  @override
  void dispose() {
    _nomCtrl.dispose();
    _prodCtrl.dispose();
    _milCtrl.dispose();
    _prixCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Modifier la bouteille', 'Edit bottle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _nomCtrl, decoration: InputDecoration(labelText: tr('Nom du vin', 'Wine name'))),
            const SizedBox(height: 8),
            TextField(controller: _prodCtrl, decoration: InputDecoration(labelText: tr('Domaine / producteur', 'Estate / producer'))),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _milCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr('Millésime', 'Vintage')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _prixCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('Prix', 'Price')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Annuler', 'Cancel'))),
        FilledButton(
          onPressed: () {
            final nom = _nomCtrl.text.trim();
            if (nom.isEmpty) return;
            final r = widget.item.resultat!;
            final mil = int.tryParse(_milCtrl.text.trim());
            final prix = double.tryParse(_prixCtrl.text.trim().replaceAll(',', '.'));
            final maj = ScanResult(
              name: nom,
              producer: _prodCtrl.text.trim().isEmpty ? null : _prodCtrl.text.trim(),
              vintage: (mil != null && mil >= 1900 && mil <= 2035) ? mil : r.vintage,
              wineType: r.wineType,
              country: r.country,
              region: r.region,
              appellation: r.appellation,
              grapes: r.grapes,
              idealDrinkingStart: r.idealDrinkingStart,
              idealDrinkingEnd: r.idealDrinkingEnd,
              peakDrinkingStart: r.peakDrinkingStart,
              peakDrinkingEnd: r.peakDrinkingEnd,
              foodPairings: r.foodPairings,
              summary: r.summary,
              estimatedMarketValue: prix ?? r.estimatedMarketValue,
              estimatedValueCurrency: r.estimatedValueCurrency,
            );
            Navigator.of(context).pop((resultat: maj, prix: prix));
          },
          child: Text(tr('Enregistrer', 'Save')),
        ),
      ],
    );
  }
}
