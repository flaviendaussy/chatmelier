import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../journal/data/degustation_rapide.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/bottle.dart';
import '../domain/vivino_import_parser.dart';

/// Import dédié depuis Vivino : accepte directement l'archive `.zip` RGPD Vivino ou n'importe
/// quel fichier `.csv` exporté (`full_wine_list.csv`, `user_reviews.csv`, `wish_list.csv`,
/// `cellar.csv`), analyse 100 % en local et importe cave, dégustations (converties /10) et envies.
class VivinoImportScreen extends ConsumerStatefulWidget {
  final String cellarId;

  const VivinoImportScreen({super.key, required this.cellarId});

  @override
  ConsumerState<VivinoImportScreen> createState() => _VivinoImportScreenState();
}

class _VivinoImportScreenState extends ConsumerState<VivinoImportScreen> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFD4AF37);

  String? _fileName;
  VivinoImportResult? _resultat;
  bool _lectureEnCours = false;
  bool _importEnCours = false;
  int _faits = 0;
  int _totalAFaire = 0;
  String _etapeImport = '';

  @override
  void initState() {
    super.initState();
    Usage.trace('import_vivino');
  }

  Future<Set<String>> _clesCaveExistantes() async {
    final bottles = await ref.read(bottlesProvider(null).future).catchError((_) => const <Bottle>[]);
    return {
      for (final b in bottles)
        if (b.isInCellar && b.wine != null)
          VivinoImportParser.cleVin(producteur: b.wine!.producer, nom: b.wine!.name, millesime: b.wine!.vintage),
    };
  }

  Future<Set<String>> _clesDegustationsExistantes() async {
    final tastings = await ref.read(mesDegustationsProvider.future).catchError((_) => const <TastingEntry>[]);
    final cles = <String>{};
    for (final t in tastings) {
      final nom = (t.wineName ?? '').trim();
      if (nom.isEmpty) continue;
      cles.add(VivinoImportParser.cleDegustation(
        producteur: t.producer,
        nom: nom,
        millesime: t.vintage,
        date: t.consumedAt,
      ));
      cles.add(VivinoImportParser.cleVin(producteur: t.producer, nom: nom, millesime: t.vintage));
    }
    return cles;
  }

  Future<Set<String>> _clesEnviesExistantes() async {
    final envies = await ref.read(enviesProvider.future).catchError((_) => const <EnvieVin>[]);
    return {
      for (final e in envies)
        if (e.nomLibre.trim().isNotEmpty)
          VivinoImportParser.cleVin(producteur: e.producteur, nom: e.nomLibre, millesime: e.millesime),
    };
  }

  Future<void> _choisirFichier() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip', 'csv', 'tsv'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Fichier vide ou illisible.', 'Empty or unreadable file.'))),
          );
        }
        return;
      }

      setState(() {
        _lectureEnCours = true;
        _fileName = file.name;
      });

      final clesCave = await _clesCaveExistantes();
      final clesDegust = await _clesDegustationsExistantes();
      final clesEnvies = await _clesEnviesExistantes();

      final res = VivinoImportParser.analyser(
        bytes: bytes,
        fileName: file.name,
        clesCaveExistantes: clesCave,
        clesDegustationsExistantes: clesDegust,
        clesEnviesExistantes: clesEnvies,
      );

      if (!mounted) return;
      setState(() {
        _resultat = res;
        _lectureEnCours = false;
      });

      if (res.estVide) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(
              'Aucun vin Vivino reconnu dans ce fichier. Vérifiez qu\'il s\'agit bien de l\'archive .zip ou d\'un .csv Vivino.',
              'No Vivino wines recognized in this file. Make sure it is a Vivino .zip archive or .csv export.',
            )),
            backgroundColor: Colors.orange.shade800,
          ),
        );
      }
    } catch (e) {
      AppLogger.error('VIVINO_IMPORT', 'Erreur lecture fichier Vivino', e);
      if (!mounted) return;
      setState(() => _lectureEnCours = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Impossible de lire ce fichier : {e}', 'Could not read this file: {e}', {'e': messageDErreur(e)})),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<String?> _resoudreCellarId() async {
    if (widget.cellarId.isNotEmpty) return widget.cellarId;
    final actif = ref.read(currentCellarIdProvider);
    if (actif != null && actif.isNotEmpty) return actif;
    final cellars = await ref.read(userCellarsProvider.future).catchError((_) => const <Map<String, dynamic>>[]);
    if (cellars.isEmpty) return null;
    final first = cellars.first;
    final direct = first['cellar_id']?.toString();
    if (direct != null && direct.isNotEmpty) return direct;
    final nested = first['cellars'];
    if (nested is Map) return nested['id']?.toString();
    return null;
  }

  Future<void> _lancerImport() async {
    final res = _resultat;
    if (res == null || _importEnCours) return;

    final bouteilles = res.bouteilles.where((b) => b.selectionne).toList();
    final degustations = [
      ...res.degustations.where((d) => d.selectionne),
      ...res.scansNonNotes.where((s) => s.selectionne),
    ];
    final envies = res.envies.where((e) => e.selectionne).toList();
    final total = bouteilles.length + degustations.length + envies.length;
    if (total == 0) return;

    String? cellarId;
    if (bouteilles.isNotEmpty) {
      cellarId = await _resoudreCellarId();
      if (cellarId == null || cellarId.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Créez d\'abord une cave pour y importer vos bouteilles.', 'Create a cellar first to import your bottles.'))),
          );
        }
        return;
      }
    }

    setState(() {
      _importEnCours = true;
      _faits = 0;
      _totalAFaire = total;
      _etapeImport = tr('Préparation de l\'import Vivino…', 'Preparing Vivino import…');
    });

    final cellarRepo = ref.read(cellarRepositoryProvider);
    final degustRepo = ref.read(degustationRapideProvider);
    final enviesRepo = ref.read(enviesRepositoryProvider);

    var nbBouteilles = 0;
    var nbVinsCave = 0;
    var nbDegustations = 0;
    var nbEnvies = 0;
    var nbErreurs = 0;

    // 1. Cave
    if (bouteilles.isNotEmpty && cellarId != null) {
      if (mounted) setState(() => _etapeImport = tr('Import des bouteilles en cave…', 'Importing cellar bottles…'));
      for (final b in bouteilles) {
        if (!mounted) break;
        try {
          await cellarRepo.addBottle(
            cellarId: cellarId,
            wineName: b.nom,
            producer: b.producteur,
            vintage: b.millesime,
            wineType: b.type,
            country: b.pays,
            region: b.region,
            appellation: b.appellation,
            quantity: b.quantite,
            purchasePrice: b.prixAchat,
            currency: b.devise,
            bottleSize: b.formatBouteille,
            rack: b.emplacement,
            shelf: b.casier,
            notes: b.noteCave,
            idealDrinkingStart: b.debutGarde,
            idealDrinkingEnd: b.finGarde,
          );
          nbVinsCave++;
          nbBouteilles += b.quantite;
          b.selectionne = false;
        } catch (e) {
          nbErreurs++;
          AppLogger.warning('VIVINO_IMPORT', 'Bouteille ignorée (${b.nom}) : $e');
        }
        if (mounted) setState(() => _faits++);
      }
      notifyCellarChanged(ref, cellarId);
    }

    // 2. Dégustations
    if (degustations.isNotEmpty) {
      if (mounted) setState(() => _etapeImport = tr('Import du journal de dégustations…', 'Importing tasting journal…'));
      for (final d in degustations) {
        if (!mounted) break;
        try {
          await degustRepo.enregistrer(
            VinBuDehors(
              nom: d.nom,
              producteur: d.producteur,
              millesime: d.millesime,
              region: d.region,
              appellation: d.appellation,
              pays: d.pays,
              couleur: d.type,
              note: d.noteSur10,
              dateDegustation: d.dateDegustation,
              lieu: d.lieu ?? 'Import Vivino',
              notes: d.commentaire,
              coupDeCoeur: (d.noteSur10 ?? 0) >= 9.0,
            ),
          );
          nbDegustations++;
          d.selectionne = false;
        } catch (e) {
          nbErreurs++;
          AppLogger.warning('VIVINO_IMPORT', 'Dégustation ignorée (${d.nom}) : $e');
        }
        if (mounted) setState(() => _faits++);
      }
      ref.invalidate(tastingLogProvider);
      ref.invalidate(mesDegustationsProvider);
    }

    // 3. Liste d'envies
    if (envies.isNotEmpty) {
      if (mounted) setState(() => _etapeImport = tr('Import de votre liste d\'envies…', 'Importing your wishlist…'));
      for (final e in envies) {
        if (!mounted) break;
        try {
          await enviesRepo.ajouter(
            nomLibre: e.nom,
            producteur: e.producteur,
            millesime: e.millesime,
            couleur: e.type,
            region: e.region,
            source: 'manuel',
            note: e.note,
            prixCible: e.prixCible,
            devise: e.devise,
          );
          nbEnvies++;
          e.selectionne = false;
        } catch (err) {
          nbErreurs++;
          AppLogger.warning('VIVINO_IMPORT', 'Envie ignorée (${e.nom}) : $err');
        }
        if (mounted) setState(() => _faits++);
      }
      ref.invalidate(enviesProvider);
    }

    if (!mounted) return;
    setState(() => _importEnCours = false);

    final lignesResume = <String>[
      if (nbVinsCave > 0)
        tr('• {b} bouteille(s) ({v} vins) ajoutées à votre cave', '• {b} bottle(s) ({v} wines) added to your cellar',
            {'b': nbBouteilles, 'v': nbVinsCave}),
      if (nbDegustations > 0)
        tr('• {n} dégustation(s) ajoutées au journal (notes converties sur /10)',
            '• {n} tasting(s) added to your journal (ratings converted to /10)', {'n': nbDegustations}),
      if (nbEnvies > 0)
        tr('• {n} vin(s) ajoutés à votre liste d\'envies', '• {n} wine(s) added to your wishlist', {'n': nbEnvies}),
      if (nbErreurs > 0)
        tr('({n} ligne(s) n\'ont pas pu être importées)', '({n} item(s) could not be imported)', {'n': nbErreurs}),
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32), size: 28),
            const SizedBox(width: 10),
            Expanded(child: Text(tr('Import Vivino terminé !', 'Vivino import complete!'))),
          ],
        ),
        content: Text(
          lignesResume.isEmpty
              ? tr('Aucun élément importé.', 'No items imported.')
              : '${lignesResume.join('\n')}\n\n${tr('Votre Atlas viticole et votre palais sont mis à jour !', 'Your wine Atlas and palate are updated!')}',
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _bordeaux),
            onPressed: () {
              Navigator.of(ctx).pop();
              if (mounted && context.canPop()) context.pop();
            },
            child: Text(tr('Super !', 'Awesome!')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final res = _resultat;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Importer depuis Vivino', 'Import from Vivino')),
        actions: [
          if (res != null && !_importEnCours)
            IconButton(
              icon: const Icon(Icons.folder_open_rounded),
              tooltip: tr('Choisir un autre fichier', 'Choose another file'),
              onPressed: _choisirFichier,
            ),
        ],
      ),
      body: _importEnCours
          ? _vueProgressionImport(theme)
          : _lectureEnCours
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: _or),
                      const SizedBox(height: 16),
                      Text(tr('Analyse locale de votre export Vivino…', 'Parsing your Vivino export locally…')),
                    ],
                  ),
                )
              : res == null || res.estVide
                  ? _vueGuideEtSelection(theme, isDark)
                  : _vueApercu(theme, isDark, res),
      bottomNavigationBar: _importEnCours || _lectureEnCours
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: res != null && !res.estVide
                    ? FilledButton.icon(
                        key: const Key('vivino_lancer_import'),
                        onPressed: res.totalElementsSelectionnes == 0 ? null : _lancerImport,
                        style: FilledButton.styleFrom(
                          backgroundColor: _bordeaux,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 52),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.download_done_rounded, size: 20),
                        label: Text(
                          tr(
                            'Importer la sélection ({n})',
                            'Import selection ({n})',
                            {'n': '${res.totalElementsSelectionnes}'},
                          ),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      )
                    : FilledButton.icon(
                        key: const Key('vivino_choisir_fichier'),
                        onPressed: _choisirFichier,
                        style: FilledButton.styleFrom(
                          backgroundColor: _bordeaux,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 52),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.upload_file_rounded, size: 22),
                        label: Text(
                          tr('Choisir mon export Vivino (.zip ou .csv)', 'Choose my Vivino export (.zip or .csv)'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      ),
              ),
            ),
    );
  }

  Widget _vueProgressionImport(ThemeData theme) {
    final ratio = _totalAFaire > 0 ? (_faits / _totalAFaire).clamp(0.0, 1.0) : 0.0;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wine_bar_rounded, size: 48, color: _or),
            const SizedBox(height: 16),
            Text(_etapeImport, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                color: _or,
                backgroundColor: _or.withValues(alpha: 0.2),
              ),
            ),
            const SizedBox(height: 10),
            Text('$_faits / $_totalAFaire', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _vueGuideEtSelection(ThemeData theme, bool isDark) {
    Widget etape(String num, String titre, String desc) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _bordeaux.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                  border: Border.all(color: _bordeaux.withValues(alpha: 0.55)),
                ),
                child: Text(num, style: const TextStyle(fontWeight: FontWeight.w800, color: _bordeaux, fontSize: 13)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titre, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(desc, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
                  ],
                ),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1F1626) : const Color(0xFFFAF5EC),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _or.withValues(alpha: 0.42)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _bordeaux.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.auto_awesome_motion_rounded, color: _or, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr('Ramenez tout votre historique Vivino', 'Bring your whole Vivino history'),
                      style: GoogleFonts.playfairDisplay().copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  'Cave, dégustations (notes /5 converties automatiquement sur /10) et liste d\'envies — importés en une fois, 100 % sur votre appareil.',
                  'Cellar, tastings (5-star ratings automatically converted to /10), and wishlist — imported in one go, 100% locally on your device.',
                ),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(
          tr('Comment récupérer votre fichier Vivino ? (mobile & ordinateur)', 'How to get your Vivino export? (mobile & desktop)'),
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'L\'export ne se trouve pas dans l\'app Vivino, mais fonctionne directement depuis le navigateur de votre téléphone (sans mode ordinateur).',
            'Export isn\'t inside the Vivino app, but it works directly from your phone\'s web browser (no desktop mode needed).',
          ),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
        ),
        const SizedBox(height: 14),
        etape(
          '1',
          tr('Export complet (.zip : cave, dégustations & envies)', 'Full export (.zip: cellar, tastings & wishlist)'),
          tr(
            'Ouvrez vivino.com/settings (ou touchez votre avatar en haut à droite → Réglages, pas le menu ≡ à gauche) → onglet Gestion de compte → Exporter vos données → Lancer une exportation.',
            'Open vivino.com/settings (or tap your top-right profile picture → Settings, not the ≡ menu on the left) → Account management tab → Export your data → Start an export.',
          ),
        ),
        etape(
          '2',
          tr('Téléchargez le .zip (ou exportez la cave en .csv tout de suite)', 'Download the .zip (or export your cellar .csv right away)'),
          tr(
            'Pour l\'export complet, revenez actualiser vivino.com/settings plus tard pour récupérer le lien .zip (Vivino n\'envoie pas d\'e-mail). Besoin uniquement de votre cave tout de suite ? Ouvrez vivino.com/cellars (avatar → Cave) → Exporter.',
            'For the full export, refresh vivino.com/settings later to download the .zip (Vivino doesn\'t email you). Only need your cellar right now? Open vivino.com/cellars (avatar → Cellar) → Export.',
          ),
        ),
        etape(
          '3',
          tr('Sélectionnez le fichier ci-dessous', 'Select the file below'),
          tr(
            'Chatmelier lit votre .zip ou .csv 100 % sur votre téléphone, repère les doublons déjà présents dans votre cave ou journal et vous laisse choisir quoi importer.',
            'Chatmelier parses your .zip or .csv 100% locally on your phone, detects duplicates already in your cellar or journal, and lets you choose what to import.',
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('vivino_ouvrir_settings'),
              onPressed: () => launchUrl(Uri.parse('https://www.vivino.com/settings'), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(tr('Ouvrir vivino.com/settings', 'Open vivino.com/settings')),
            ),
            OutlinedButton.icon(
              key: const Key('vivino_ouvrir_cellars'),
              onPressed: () => launchUrl(Uri.parse('https://www.vivino.com/cellars'), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(tr('Ouvrir vivino.com/cellars', 'Open vivino.com/cellars')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _vueApercu(ThemeData theme, bool isDark, VivinoImportResult res) {
    final df = DateFormat.yMMMd(Langue.code == 'fr' ? 'fr_FR' : 'en_US');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // Bandeau fichier analysé
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1F1626) : const Color(0xFFFAF5EC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _or.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(Icons.inventory_rounded, color: _or),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_fileName ?? 'Vivino', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    Text(
                      tr(
                        '{f} fichier(s) lu(s) : {n}',
                        '{f} file(s) parsed: {n}',
                        {'f': '${res.fichiersLus.length}', 'n': res.fichiersLus.join(', ')},
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Section 1 : Ma cave
        if (res.bouteilles.isNotEmpty)
          _sectionImport(
            theme: theme,
            isDark: isDark,
            icone: Icons.inventory_2_outlined,
            couleur: _or,
            titre: tr('Ma cave ({n} vins · {b} btl)', 'My cellar ({n} wines · {b} btl)', {
              'n': '${res.bouteilles.where((b) => b.selectionne).length}/${res.bouteilles.length}',
              'b': '${res.totalBouteillesSelectionnees}',
            }),
            toutSelectionne: res.bouteilles.every((b) => b.selectionne),
            onToutBasculer: (val) => setState(() {
              for (final b in res.bouteilles) {
                b.selectionne = val;
              }
            }),
            enfants: [
              for (final b in res.bouteilles.take(50))
                CheckboxListTile(
                  dense: true,
                  value: b.selectionne,
                  onChanged: (v) => setState(() => b.selectionne = v ?? false),
                  title: Text(
                    '${b.nom}${b.millesime != null ? ' ${b.millesime}' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (b.producteur != null) b.producteur!,
                      if (b.region != null) b.region!,
                      '×${b.quantite}',
                      if (b.dejaPresent) tr('Déjà en cave', 'Already in cellar'),
                    ].join(' · '),
                    style: TextStyle(fontSize: 11.5, color: b.dejaPresent ? Colors.orange : null),
                    overflow: TextOverflow.ellipsis,
                  ),
                  secondary: WineTypeBadge(type: b.type),
                ),
              if (res.bouteilles.length > 50)
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    tr('… et {n} autres vins inclus dans la sélection.', '… and {n} more wines included in selection.',
                        {'n': '${res.bouteilles.length - 50}'}),
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),

        // Section 2 : Journal de dégustations
        if (res.degustations.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionImport(
            theme: theme,
            isDark: isDark,
            icone: Icons.wine_bar_rounded,
            couleur: _bordeaux,
            titre: tr('Journal de dégustations ({n})', 'Tasting journal ({n})', {
              'n': '${res.degustations.where((d) => d.selectionne).length}/${res.degustations.length}',
            }),
            toutSelectionne: res.degustations.every((d) => d.selectionne),
            onToutBasculer: (val) => setState(() {
              for (final d in res.degustations) {
                d.selectionne = val;
              }
            }),
            enfants: [
              for (final d in res.degustations.take(50))
                CheckboxListTile(
                  dense: true,
                  value: d.selectionne,
                  onChanged: (v) => setState(() => d.selectionne = v ?? false),
                  title: Text(
                    '${d.nom}${d.millesime != null ? ' ${d.millesime}' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (d.producteur != null) d.producteur!,
                      if (d.noteSur10 != null) '★ ${aUneDecimale(d.noteSur10!)}/10',
                      if (d.dateDegustation != null) df.format(d.dateDegustation!),
                      if (d.dejaPresent) tr('Déjà dans le journal', 'Already in journal'),
                    ].join(' · '),
                    style: TextStyle(fontSize: 11.5, color: d.dejaPresent ? Colors.orange : null),
                    overflow: TextOverflow.ellipsis,
                  ),
                  secondary: WineTypeBadge(type: d.type),
                ),
              if (res.degustations.length > 50)
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    tr('… et {n} autres dégustations incluses.', '… and {n} more tastings included.',
                        {'n': '${res.degustations.length - 50}'}),
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ],

        // Section 3 : Liste d'envies
        if (res.envies.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionImport(
            theme: theme,
            isDark: isDark,
            icone: Icons.bookmark_border_rounded,
            couleur: const Color(0xFF2D8A68),
            titre: tr('Liste d\'envies ({n})', 'Wishlist ({n})', {
              'n': '${res.envies.where((e) => e.selectionne).length}/${res.envies.length}',
            }),
            toutSelectionne: res.envies.every((e) => e.selectionne),
            onToutBasculer: (val) => setState(() {
              for (final e in res.envies) {
                e.selectionne = val;
              }
            }),
            enfants: [
              for (final e in res.envies.take(50))
                CheckboxListTile(
                  dense: true,
                  value: e.selectionne,
                  onChanged: (v) => setState(() => e.selectionne = v ?? false),
                  title: Text(
                    '${e.nom}${e.millesime != null ? ' ${e.millesime}' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (e.producteur != null) e.producteur!,
                      if (e.region != null) e.region!,
                      if (e.dejaPresent) tr('Déjà en envies', 'Already on wishlist'),
                    ].join(' · '),
                    style: TextStyle(fontSize: 11.5, color: e.dejaPresent ? Colors.orange : null),
                    overflow: TextOverflow.ellipsis,
                  ),
                  secondary: WineTypeBadge(type: e.type),
                ),
            ],
          ),
        ],
        // Section 4 : Scans Vivino sans note (décochés & repliés par défaut pour ne pas polluer le journal)
        if (res.scansNonNotes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionImport(
            theme: theme,
            isDark: isDark,
            icone: Icons.qr_code_scanner_rounded,
            couleur: Colors.blueGrey,
            initiallyExpanded: false,
            titre: tr('Scans sans note ({n})', 'Unrated scans ({n})', {
              'n': '${res.scansNonNotes.where((s) => s.selectionne).length}/${res.scansNonNotes.length}',
            }),
            sousTitre: tr(
              'Décochés par défaut (étiquettes scannées sans note ni avis) — cochez uniquement ceux que vous avez bus.',
              'Unticked by default (labels scanned without a rating or review) — tick only wines you actually drank.',
            ),
            toutSelectionne: res.scansNonNotes.every((s) => s.selectionne),
            onToutBasculer: (val) => setState(() {
              for (final s in res.scansNonNotes) {
                s.selectionne = val;
              }
            }),
            enfants: [
              for (final s in res.scansNonNotes.take(50))
                CheckboxListTile(
                  dense: true,
                  value: s.selectionne,
                  onChanged: (v) => setState(() => s.selectionne = v ?? false),
                  title: Text(
                    '${s.nom}${s.millesime != null ? ' ${s.millesime}' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (s.producteur != null) s.producteur!,
                      if (s.region != null) s.region!,
                      if (s.dateDegustation != null) df.format(s.dateDegustation!),
                      if (s.dejaPresent) tr('Déjà dans le journal', 'Already in journal'),
                    ].join(' · '),
                    style: TextStyle(fontSize: 11.5, color: s.dejaPresent ? Colors.orange : null),
                    overflow: TextOverflow.ellipsis,
                  ),
                  secondary: WineTypeBadge(type: s.type),
                ),
              if (res.scansNonNotes.length > 50)
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    tr('… et {n} autres scans.', '… and {n} more scans.', {'n': '${res.scansNonNotes.length - 50}'}),
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _sectionImport({
    required ThemeData theme,
    required bool isDark,
    required IconData icone,
    required Color couleur,
    required String titre,
    String? sousTitre,
    bool initiallyExpanded = true,
    required bool toutSelectionne,
    required ValueChanged<bool> onToutBasculer,
    required List<Widget> enfants,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1D1824) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: couleur.withValues(alpha: 0.4)),
      ),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        shape: const Border(),
        leading: Icon(icone, color: couleur),
        title: Text(titre, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        subtitle: sousTitre != null
            ? Text(sousTitre, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 11.5))
            : null,
        trailing: TextButton(
          onPressed: () => onToutBasculer(!toutSelectionne),
          child: Text(toutSelectionne ? tr('Aucun', 'None') : tr('Tout', 'All')),
        ),
        children: enfants,
      ),
    );
  }
}
