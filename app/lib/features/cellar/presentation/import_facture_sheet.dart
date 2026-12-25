import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';

/// Une ligne extraite d'une facture caviste (`taches-ia` tâche `import_facture` · Cycle 3).
class LigneDeFacture {
  static final _isoDateRegex = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  final String name;
  final String? producer;
  final int? vintage;
  int quantity;
  final double? unitPrice;
  final String currency;
  final String? merchant;
  final String? purchaseDate;
  final String wineType;
  final String? country;
  final String? region;
  final String? appellation;
  bool selectionnee;

  LigneDeFacture({
    required this.name,
    this.producer,
    this.vintage,
    this.quantity = 1,
    this.unitPrice,
    this.currency = 'EUR',
    this.merchant,
    this.purchaseDate,
    this.wineType = 'red',
    this.country,
    this.region,
    this.appellation,
    this.selectionnee = true,
  });

  static String? _dateValide(Object? brut) {
    final s = brut?.toString().trim();
    if (s == null || !_isoDateRegex.hasMatch(s)) return null;
    return DateTime.tryParse(s) != null ? s : null;
  }

  static String? _champOpt(Object? brut) {
    final s = brut?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  factory LigneDeFacture.fromJson(Map<String, dynamic> j) => LigneDeFacture(
        name: (j['name'] ?? '').toString().trim(),
        producer: _champOpt(j['producer']),
        vintage: (j['vintage'] as num?)?.toInt(),
        quantity: ((j['quantity'] as num?)?.toInt() ?? 1).clamp(1, 200),
        unitPrice: (j['unit_price'] as num?)?.toDouble(),
        currency: _champOpt(j['currency'])?.toUpperCase() ?? 'EUR',
        merchant: _champOpt(j['merchant']),
        purchaseDate: _dateValide(j['purchase_date']),
        wineType: _champOpt(j['wine_type']) ?? 'red',
        country: _champOpt(j['country']),
        region: _champOpt(j['region']),
        appellation: _champOpt(j['appellation']),
      );
}

/// Import de facture / reçu caviste par photo ou texte collé → validation en lot → ajout multi-bouteilles en cave.
class ImportFactureSheet extends ConsumerStatefulWidget {
  const ImportFactureSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ImportFactureSheet(),
    );
  }

  @override
  ConsumerState<ImportFactureSheet> createState() => _ImportFactureSheetState();
}

class _ImportFactureSheetState extends ConsumerState<ImportFactureSheet> {
  final ImagePicker _picker = ImagePicker();
  bool _analyseEnCours = false;
  bool _ajoutEnCours = false;
  String? _erreur;
  List<LigneDeFacture> _lignes = [];

  Future<void> _appelerExtraction(Map<String, dynamic> corps, {required String messageVide}) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _analyseEnCours = true;
      _erreur = null;
    });
    try {
      final ia = FonctionsIa(conteneur.read(supabaseProvider));
      final r = await ia.appeler(
        'taches-ia',
        {
          'tache': 'import_facture',
          'langue': Langue.code,
          ...corps,
        },
        delai: const Duration(seconds: 65),
      );
      if (!mounted) return;
      if (!r.ok || r.donnees?['resultat'] is! List) {
        setState(() {
          _erreur = r.aDire ?? tr('Impossible de lire cette facture.', 'Could not read this receipt.');
          _analyseEnCours = false;
        });
        return;
      }
      final brutes = r.donnees!['resultat'] as List;
      final extraites = [
        for (final item in brutes)
          if (item is Map)
            if (LigneDeFacture.fromJson(Map<String, dynamic>.from(item)) case final l when l.name.isNotEmpty) l,
      ];
      setState(() {
        _lignes = extraites;
        if (extraites.isEmpty) {
          _erreur = messageVide;
        }
        _analyseEnCours = false;
      });
    } catch (e) {
      AppLogger.warning('IMPORT_FACTURE', 'Lecture facture échouée : $e');
      if (mounted) {
        setState(() {
          _erreur = tr('Erreur lors de la lecture de la facture : {e}', 'Error reading the invoice: {e}', {
            'e': messageDErreur(e),
          });
          _analyseEnCours = false;
        });
      }
    }
  }

  Future<void> _choisirEtLire(ImageSource source) async {
    try {
      final photo = await _picker.pickImage(source: source, imageQuality: 85, maxWidth: 1800);
      if (photo == null || !mounted) return;
      final bytes = await photo.readAsBytes();
      final b64 = base64Encode(bytes);
      if (!mounted) return;
      await _appelerExtraction(
        {'images': [b64]},
        messageVide: tr('Aucun vin détecté sur cette image.', 'No wine detected on this image.'),
      );
    } catch (e) {
      AppLogger.warning('IMPORT_FACTURE', 'Sélection photo échouée : $e');
      if (mounted) {
        setState(() => _erreur = messageDErreur(e));
      }
    }
  }

  Future<void> _collerTexte() async {
    final ctrl = TextEditingController();
    final texte = await showDialog<String>(
      context: context,
      builder: (c) => LibereALaFermeture(
        controleurs: [ctrl],
        child: AlertDialog(
          title: Text(tr('Coller un mail ou reçu caviste', 'Paste a wine order email or receipt')),
          content: SingleChildScrollView(
            child: TextField(
              controller: ctrl,
              autofocus: true,
              minLines: 5,
              maxLines: 10,
              decoration: InputDecoration(
                hintText: tr(
                  'Collez ici le détail de votre commande (vins, millésimes, quantités, prix)…',
                  'Paste your order details here (wines, vintages, quantities, prices)…',
                ),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Annuler', 'Cancel'))),
            FilledButton(
              onPressed: () => Navigator.pop(c, ctrl.text.trim()),
              child: Text(tr('Analyser', 'Analyze')),
            ),
          ],
        ),
      ),
    );
    if (texte == null || texte.isEmpty || !mounted) return;
    await _appelerExtraction(
      {'texte': texte},
      messageVide: tr('Aucun vin détecté dans ce texte.', 'No wine detected in this text.'),
    );
  }

  Future<void> _ajouterSelection() async {
    final choisies = [for (final l in _lignes) if (l.selectionnee) l];
    if (choisies.isEmpty || _ajoutEnCours) return;
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final messager = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _ajoutEnCours = true;
      _erreur = null;
    });
    var ajoutees = 0;
    String? cellarId;
    try {
      final repo = conteneur.read(cellarRepositoryProvider);
      cellarId = conteneur.read(currentCellarIdProvider) ?? await repo.caveOuRanger();
      if (conteneur.read(currentCellarIdProvider) == null) {
        conteneur.read(currentCellarIdProvider.notifier).state = cellarId;
      }

      for (final l in choisies) {
        await repo.addBottle(
          cellarId: cellarId,
          wineName: l.name,
          producer: l.producer,
          vintage: l.vintage,
          wineType: l.wineType,
          country: l.country,
          region: l.region,
          appellation: l.appellation,
          quantity: l.quantity,
          purchasePrice: l.unitPrice,
          currency: l.currency,
          purchaseLocation: l.merchant,
          purchaseDate: l.purchaseDate,
          sourceType: 'merchant',
          sourceDetails: l.merchant,
        );
        ajoutees += l.quantity;
        // Retire chaque ligne dès qu'elle est enregistrée : une reprise après erreur ne duplique jamais.
        if (mounted) {
          setState(() => _lignes.remove(l));
        } else {
          _lignes.remove(l);
        }
      }
      notifyCellarChangedIn(conteneur, cellarId);
      messager?.showSnackBar(
        SnackBar(
          content: Text(
            ajoutees == 1
                ? tr('1 bouteille ajoutée à votre cave.', '1 bottle added to your cellar.')
                : tr('{n} bouteilles ajoutées à votre cave.', '{n} bottles added to your cellar.', {'n': ajoutees}),
          ),
        ),
      );
      if (mounted && _lignes.every((l) => !l.selectionnee)) {
        Navigator.of(context).pop();
      } else if (mounted) {
        setState(() => _ajoutEnCours = false);
      }
    } catch (e) {
      if (cellarId != null && ajoutees > 0) {
        notifyCellarChangedIn(conteneur, cellarId);
      }
      AppLogger.warning('IMPORT_FACTURE', 'Ajout en lot échoué : $e');
      if (mounted) {
        setState(() {
          _erreur = ajoutees > 0
              ? tr(
                  '{n} ajoutées avant interruption : {e}. Réessayez pour le reste.',
                  '{n} added before interruption: {e}. Retry for the remaining wines.',
                  {'n': ajoutees, 'e': messageDErreur(e)},
                )
              : tr('Impossible d\'ajouter ces bouteilles : {e}', 'Could not add these bottles: {e}', {
                  'e': messageDErreur(e),
                });
          _ajoutEnCours = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final nbSelection = _lignes.where((l) => l.selectionnee).fold<int>(0, (s, l) => s + l.quantity);

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.85,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF18151F) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.grey.withAlpha(80), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.receipt_long_outlined, color: Color(0xFFD4AF37)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Importer une facture caviste', 'Import a wine receipt'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Fermer', 'Close'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _analyseEnCours || _ajoutEnCours ? null : () => _choisirEtLire(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    label: Text(tr('Photo', 'Photo')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _analyseEnCours || _ajoutEnCours ? null : () => _choisirEtLire(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: Text(tr('Galerie', 'Gallery')),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('import-facture-coller-texte'),
                    onPressed: _analyseEnCours || _ajoutEnCours ? null : _collerTexte,
                    icon: const Icon(Icons.content_paste_outlined, size: 18),
                    label: Text(tr('Coller un mail', 'Paste email')),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_erreur != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.redAccent, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_erreur!, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5))),
                    ],
                  ),
                ),
              if (_analyseEnCours)
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 12),
                        Text(tr('Lecture de la facture en cours…', 'Reading the receipt…')),
                      ],
                    ),
                  ),
                )
              else if (_lignes.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      tr(
                        'Prenez en photo votre facture ou collez un mail de commande : Chatmelier extrait chaque vin, sa quantité et son prix en une seule passe.',
                        'Snap a photo of your wine receipt or paste an order email: Chatmelier extracts each wine, quantity and price in one pass.',
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.builder(
                    itemCount: _lignes.length,
                    itemBuilder: (ctx, i) {
                      final l = _lignes[i];
                      final detail = [
                        if ((l.producer ?? '').isNotEmpty) l.producer!,
                        if (l.vintage != null) '${l.vintage}',
                        if (l.unitPrice != null) CurrencyHelper.formatPrice(l.unitPrice!, currency: l.currency),
                        if ((l.merchant ?? '').isNotEmpty) l.merchant!,
                      ].join(' · ');
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Row(
                            children: [
                              Checkbox(
                                value: l.selectionnee,
                                onChanged: _ajoutEnCours
                                    ? null
                                    : (v) => setState(() => l.selectionnee = v ?? true),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                    if (detail.isNotEmpty)
                                      Text(detail, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                                  ],
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: tr('Moins', 'Less'),
                                    icon: const Icon(Icons.remove_circle_outline, size: 20),
                                    onPressed: _ajoutEnCours || l.quantity <= 1
                                        ? null
                                        : () => setState(() => l.quantity--),
                                  ),
                                  Text('×${l.quantity}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: tr('Plus', 'More'),
                                    icon: const Icon(Icons.add_circle_outline, size: 20),
                                    onPressed: _ajoutEnCours || l.quantity >= 200
                                        ? null
                                        : () => setState(() => l.quantity++),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (_lignes.isNotEmpty) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: (nbSelection > 0 && !_ajoutEnCours) ? _ajouterSelection : null,
                  icon: _ajoutEnCours
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.add_task),
                  label: Text(
                    nbSelection == 1
                        ? tr('Ajouter 1 bouteille à la cave', 'Add 1 bottle to cellar')
                        : tr('Ajouter {n} bouteilles à la cave', 'Add {n} bottles to cellar', {'n': nbSelection}),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
