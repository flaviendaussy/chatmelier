import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../shared/widgets/chatmelier_waiting_stage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../data/excel_import_service.dart';
import '../domain/import_de_cave.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/services/accord_ia.dart';
import '../../../shared/utils/message_derreur.dart';

class ExcelImportScreen extends ConsumerStatefulWidget {
  final String cellarId;

  const ExcelImportScreen({super.key, required this.cellarId});

  @override
  ConsumerState<ExcelImportScreen> createState() => _ExcelImportScreenState();
}

class _ExcelImportScreenState extends ConsumerState<ExcelImportScreen> {
  @override
  void initState() {
    super.initState();
    Usage.trace('import_excel');
  }

  String? _selectedFileName;
  List<ImportedWineCandidate> _candidates = [];

  bool _isAnalyzing = false;
  double _analyzeProgress = 0.0;
  String _analyzeStatus = '';

  bool _isImporting = false;
  int _importedCount = 0;

  /// Où en est l'import : « 12 / 200 ».
  int _faits = 0;
  int _aFaire = 0;

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv', 'tsv', 'txt'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Fichier vide ou illisible.', 'Empty or unreadable file.')), backgroundColor: Colors.orange),
          );
        }
        return;
      }

      setState(() {
        _selectedFileName = file.name;
        _candidates.clear();
        _isAnalyzing = true;
        _analyzeProgress = 0.1;
        _analyzeStatus = tr('Lecture et extraction du fichier...', 'Reading the file...');
      });

      // 1. Extract text lines
      final rows = ExcelImportService.extractRawRows(bytes: bytes, fileName: file.name);

      if (rows.isEmpty) {
        setState(() {
          _isAnalyzing = false;
          _analyzeStatus = tr('Aucune ligne de texte trouvée dans le fichier.', 'No lines of text found in the file.');
        });
        return;
      }

      // 2. Le sommelier du serveur lit le fichier par lots de 40 lignes (V2.3 · C2). Avant,
      //    15 lignes par lot et 10 lots au plus : une cave de 800 bouteilles s'arrêtait à 150.
      final importService = ExcelImportService();
      final List<ImportedWineCandidate> allCandidates = [];
      const batchChunk = 40;
      // Tout le fichier : seul le plafond du jour (cent lots) l'arrête, et l'écran le dit.
      final totalBatches = (rows.length / batchChunk).ceil();
      var lotsNonLus = 0;

      for (int b = 0; b < totalBatches; b++) {
        if (!mounted) break;
        final start = b * batchChunk;
        final end = (start + batchChunk < rows.length) ? start + batchChunk : rows.length;
        final chunk = rows.sublist(start, end);

        setState(() {
          _analyzeProgress = 0.1 + (0.85 * (b / totalBatches));
          _analyzeStatus = tr('Analyse sommelier par IA (lot {v1}/{totalBatches})...', 'AI sommelier analysis (batch {v1}/{totalBatches})...', {'v1': b + 1, 'totalBatches': totalBatches});
        });

        final batchCandidates = await importService.normalizeWineBatch(chunk);
        allCandidates.addAll(batchCandidates);
        if (importService.derniereErreur != null) {
          lotsNonLus++;
          // Limite du jour atteinte : les lots suivants seraient refusés aussi.
          if (importService.derniereErreur == 'limite_du_jour' || importService.derniereErreur == 'sans_accord') break;
        }
      }

      if (mounted) {
        setState(() {
          _candidates = allCandidates;
          _isAnalyzing = false;
          _analyzeProgress = 1.0;
          _analyzeStatus = '';
        });

        // Dire ce qui n'a pas pu être lu, au lieu d'un « 0 vin identifié » qui accuse le fichier.
        final limite = importService.derniereErreur == 'limite_du_jour';
        final message = lotsNonLus == 0
            ? tr('✨ {candidates_length} vins identifiés avec succès !', '✨ {candidates_length} wines identified!', {'candidates_length': _candidates.length})
            : importService.derniereErreur == 'sans_accord'
                ? AccordIa.refus
                : limite
                    ? tr('{candidates_length} vins identifiés. La limite du jour est atteinte : importez le reste demain.', '{candidates_length} wines identified. Today\'s limit is reached: import the rest tomorrow.', {'candidates_length': _candidates.length})
                    : tr('{candidates_length} vins identifiés ; {lotsNonLus} partie(s) du fichier n\'ont pas pu être lues. Vérifiez votre connexion et réessayez.', '{candidates_length} wines identified; {lotsNonLus} part(s) of the file couldn\'t be read. Check your connection and try again.', {'candidates_length': _candidates.length, 'lotsNonLus': lotsNonLus});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: lotsNonLus == 0 ? const Color(0xFF2E7D32) : Colors.orange.shade800,
          ),
        );
      }
    } catch (e) {
      AppLogger.error('EXCEL_IMPORT', 'File pick or analysis error', e);
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
          _analyzeStatus = tr('Erreur: {e}', 'Error: {e}', {'e': messageDErreur(e)});
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('L\'import n\'a pas abouti : {e}', 'The import didn\'t go through: {e}', {'e': messageDErreur(e)})), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _toggleSelectAll(bool? selected) {
    setState(() {
      for (final c in _candidates) {
        c.isSelected = selected ?? false;
      }
    });
  }

  Future<void> _executeImport() async {
    final choisis = _candidates.where((c) => c.isSelected).toList();
    if (choisis.isEmpty || _isImporting) return;

    setState(() {
      _isImporting = true;
      _faits = 0;
      _aFaire = choisis.length;
    });

    final repo = ref.read(cellarRepositoryProvider);
    final resultat = await ImportDeCave.ranger(
      choisis,
      (wine) => repo.addBottle(
        cellarId: widget.cellarId,
        wineName: wine.name,
        producer: wine.producer,
        vintage: wine.vintage,
        wineType: wine.type,
        country: wine.country,
        region: wine.region,
        appellation: wine.appellation,
        quantity: wine.quantity,
        purchasePrice: wine.purchasePrice,
        currency: wine.currency,
        bottleSize: wine.bottleSize,
        rack: wine.rack,
        shelf: wine.shelf,
      ),
      progres: (n) {
        if (mounted) setState(() => _faits = n);
      },
      continuer: () => mounted,
    );
    final erreur = resultat.erreur;
    if (erreur != null) AppLogger.error('EXCEL_IMPORT', 'Import incomplet : ${resultat.ranges.length} sur ${choisis.length}', erreur);
    if (!mounted) return;

    // Ce qui est rangé quitte la liste : recommencer ne double rien.
    setState(() {
      _candidates.removeWhere(resultat.ranges.contains);
      _importedCount += resultat.bouteilles;
      _isImporting = false;
    });
    notifyCellarChanged(ref, widget.cellarId);

    if (erreur != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('{n} vin(s) importé(s). Les autres restent dans la liste : {e}', '{n} wine(s) imported. The others stay in the list: {e}',
              {'n': resultat.ranges.length, 'e': messageDErreur(erreur)})),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    // Des vins décochés restent dans la liste : on le dit, au lieu de « terminé ».
    final restants = _candidates.length;
    final voirMaCave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 28),
            const SizedBox(width: 10),
            Expanded(child: Text(tr('Import Terminé !', 'Import complete!'))),
          ],
        ),
        content: Text([
          tr('Félicitations ! {importedCount} bouteilles ont été intégrées dans votre cave avec tous leurs détails sommelier.',
              'Congratulations! {importedCount} bottles are now in your cellar, with all their sommelier details.', {'importedCount': _importedCount}),
          if (restants > 0)
            tr('{n} vin(s) que vous n\'avez pas coché(s) attendent encore dans la liste.', '{n} wine(s) you left unticked are still in the list.', {'n': restants}),
        ].join('\n\n')),
        actions: [
          if (restants > 0) TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Revenir à la liste', 'Back to the list'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Voir ma cave', 'See my cellar')),
          ),
        ],
      ),
    );
    if (mounted && voirMaCave != false) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selectedCount = _candidates.where((c) => c.isSelected).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Importer une liste Excel / CSV', 'Import an Excel / CSV list')),
        actions: [
          // Pas pendant l'entrée en cave (03/12) : recommencer à mi-chemin laissait un import à moitié fait.
          if (_candidates.isNotEmpty && !_isImporting)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: tr('Recommencer l\'import', 'Start the import again'),
              onPressed: _pickFile,
            ),
        ],
      ),
      // Les deux attentes de l'import (lecture du fichier, puis entrée en cave) : la carte qui travaille,
      // une barre qui avance vraiment, et le compte (03/12).
      body: _isAnalyzing || _isImporting
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: ChatmelierWaitingStage(
                  mascotte: Mascotte.carte,
                  phrases: _isImporting
                      ? const [
                          Phrase('Vos vins entrent en cave…', 'Your wines are going into the cellar…'),
                          Phrase('Chaque bouteille trouve sa place…', 'Each bottle is finding its place…'),
                        ]
                      : const [
                          Phrase('Le sommelier lit votre fichier…', 'The sommelier is reading your file…'),
                          Phrase('Il reconnaît chaque vin…', 'Recognising each wine…'),
                          Phrase('Il retrouve millésimes et appellations…', 'Finding vintages and appellations…'),
                        ],
                  progression: _isImporting ? (_aFaire == 0 ? null : _faits / _aFaire) : _analyzeProgress,
                  couleurDeBarre: const Color(0xFF8B1E3F),
                  detail: _isImporting ? tr('Import : {n} / {total}', 'Importing: {n} / {total}', {'n': _faits, 'total': _aFaire}) : _analyzeStatus,
                ),
              ),
            )
          : _candidates.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF8B1E3F).withValues(alpha: 0.1),
                          ),
                          child: const Icon(Icons.table_chart_outlined, size: 64, color: Color(0xFF8B1E3F)),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          tr('Importez votre cave en quelques secondes', 'Import your cellar in seconds'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          tr('Compatible avec tous les fichiers Excel (.xlsx), CSV, et listes texte. L\'IA identifie automatiquement les domaines, millésimes, couleurs et formats.', 'Works with any Excel (.xlsx) file, CSV or text list. The AI identifies estates, vintages, colours and bottle sizes automatically.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.onSurfaceVariant, height: 1.4),
                        ),
                        const SizedBox(height: 28),
                        FilledButton.icon(
                          onPressed: _pickFile,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF8B1E3F),
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.file_upload_outlined, size: 22),
                          label: Text(tr('Choisir un fichier (.xlsx ou .csv)', 'Choose a file (.xlsx or .csv)'), style: const TextStyle(fontSize: 16)),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const Key('excel_vers_vivino'),
                          onPressed: () => context.push('/cellar/import-vivino?cellarId=${widget.cellarId}'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.download_for_offline_outlined, size: 20),
                          label: Text(tr('Vous venez de Vivino ? Importer votre .zip / .csv →', 'Coming from Vivino? Import your .zip / .csv →')),
                        ),
                        const SizedBox(height: 16),
                        if (_selectedFileName != null && _candidates.isEmpty)
                          Text(
                            tr('Dernier fichier sélectionné : {selectedFileName} (0 vin extrait)', 'Last file selected: {selectedFileName} (no wine found)', {'selectedFileName': _selectedFileName}),
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    // Header Bar: File name & Selection toggle
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                      child: Row(
                        children: [
                          Checkbox(
                            value: selectedCount == _candidates.length,
                            tristate: selectedCount > 0 && selectedCount < _candidates.length,
                            onChanged: _toggleSelectAll,
                          ),
                          Text(
                            tr('{selectedCount} / {candidates_length} vins sélectionnés', '{selectedCount} / {candidates_length} wines selected', {'selectedCount': selectedCount, 'candidates_length': _candidates.length}),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),

                    // Candidates List
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: _candidates.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final wine = _candidates[i];
                          return Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: wine.isSelected
                                    ? const Color(0xFF8B1E3F).withValues(alpha: 0.5)
                                    : theme.dividerColor.withValues(alpha: 0.3),
                                width: wine.isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Checkbox(
                                    value: wine.isSelected,
                                    onChanged: (val) {
                                      setState(() => wine.isSelected = val ?? false);
                                    },
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                wine.name,
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                              ),
                                            ),
                                            if (wine.vintage != null)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '${wine.vintage}',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                    color: Color(0xFF8B1E3F),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          [
                                            wine.producer ?? tr('Producteur inconnu', 'Unknown producer'),
                                            if ((wine.region ?? wine.country ?? '').isNotEmpty) wine.region ?? wine.country!,
                                          ].join(' • '),
                                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            WineTypeBadge(type: wine.type),
                                            const SizedBox(width: 8),
                                            // Format pill
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.amber.withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.3)),
                                              ),
                                              child: Text(
                                                wine.bottleSize,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark ? Colors.amber.shade300 : Colors.amber.shade900,
                                                ),
                                              ),
                                            ),
                                            const Spacer(),
                                            // Quantity stepper
                                            IconButton(tooltip: tr('Un de moins', 'One less'), 
                                              visualDensity: VisualDensity.compact,
                                              icon: const Icon(Icons.remove, size: 16),
                                              onPressed: wine.quantity > 1
                                                  ? () => setState(() => wine.quantity--)
                                                  : null,
                                            ),
                                            Text('x${wine.quantity}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                            IconButton(tooltip: tr('Un de plus', 'One more'), 
                                              visualDensity: VisualDensity.compact,
                                              icon: const Icon(Icons.add, size: 16),
                                              onPressed: () => setState(() => wine.quantity++),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    // Bottom Action Bar
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: theme.scaffoldBackgroundColor,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 10,
                            offset: const Offset(0, -3),
                          ),
                        ],
                      ),
                      child: SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: (_isImporting || selectedCount == 0)
                                        ? null
                                        : _executeImport,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF8B1E3F),
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    icon: _isImporting
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                          )
                                        : const Icon(Icons.download_done, size: 20),
                                    label: Text(
                                      _isImporting
                                          ? tr('Import : {n} / {total}', 'Importing: {n} / {total}', {'n': _faits, 'total': _aFaire})
                                          : tr('Importer les {selectedCount} vins', 'Import the {selectedCount} wines', {'selectedCount': selectedCount}),
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
