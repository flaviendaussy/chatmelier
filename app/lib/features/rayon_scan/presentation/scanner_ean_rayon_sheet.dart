import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../data/rayon_scan_service.dart';
import '../domain/rayon_scanne.dart';

/// Nettoie et valide un code-barres de bouteille (EAN-8, UPC-A, EAN-13 ou GTIN-14).
String? normaliserCodeBarresVin(String brut) {
  final propre = brut.replaceAll(RegExp(r'[^0-9]'), '');
  if (propre.length < 8 || propre.length > 14) return null;
  return propre;
}

/// Résultat d'une lecture code-barres EAN-13 en rayon (0 € IA, ~20 ms via mémoire collective).
class ResultatScanEanRayon {
  final String ean13;
  final BouteilleEnRayon? bouteille;

  const ResultatScanEanRayon({required this.ean13, this.bouteille});
}

/// Lecteur code-barres EAN-13 instantané pour le rayon (utilise `mobile_scanner` déjà installé, +0 ko DEX) :
/// - En mode recherche (`pourLierNom == null`) : interroge `rechercher_vin_rayon_par_ean` en ~20 ms (0 € IA) ;
/// - En mode liaison (`pourLierNom != null`) : retourne le code-barres lu pour enrichir la mémoire collective.
class ScannerEanRayonSheet extends ConsumerStatefulWidget {
  final String? pourLierNom;

  const ScannerEanRayonSheet({super.key, this.pourLierNom});

  static Future<ResultatScanEanRayon?> ouvrir(
    BuildContext context, {
    String? pourLierNom,
  }) =>
      showModalBottomSheet<ResultatScanEanRayon>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ScannerEanRayonSheet(pourLierNom: pourLierNom),
      );

  @override
  ConsumerState<ScannerEanRayonSheet> createState() => _ScannerEanRayonSheetState();
}

class _ScannerEanRayonSheetState extends ConsumerState<ScannerEanRayonSheet> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);

  MobileScannerController? _scannerCtrl;
  final TextEditingController _manuelCtrl = TextEditingController();
  bool _modeManuel = kIsWeb;
  bool _rechercheEnCours = false;
  bool _traite = false;
  String? _messageInfo;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _scannerCtrl = MobileScannerController(
        formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE],
      );
    }
  }

  @override
  void dispose() {
    _manuelCtrl.dispose();
    final ctrl = _scannerCtrl;
    if (ctrl != null) {
      unawaited(ctrl.dispose());
    }
    super.dispose();
  }

  Future<void> _traiterCode(String brut) async {
    if (_traite || _rechercheEnCours) return;
    final ean = normaliserCodeBarresVin(brut);
    if (ean == null) {
      setState(() => _messageInfo = tr('Code-barres invalide (8 à 14 chiffres).', 'Invalid barcode (8–14 digits).'));
      return;
    }

    HapticFeedback.mediumImpact();
    if (widget.pourLierNom != null) {
      _traite = true;
      unawaited(_scannerCtrl?.stop().catchError((Object _) {}));
      if (mounted) Navigator.of(context).pop(ResultatScanEanRayon(ean13: ean));
      return;
    }

    setState(() {
      _rechercheEnCours = true;
      _messageInfo = null;
    });
    final bouteille = await ref.read(rayonScanServiceProvider).rechercherParEan(ean);
    if (!mounted) return;
    if (bouteille != null) {
      _traite = true;
      unawaited(_scannerCtrl?.stop().catchError((Object _) {}));
      Navigator.of(context).pop(ResultatScanEanRayon(ean13: ean, bouteille: bouteille));
      return;
    }
    setState(() {
      _rechercheEnCours = false;
      _messageInfo = tr(
        'Code {ean} pas encore dans la mémoire collective. Photographiez le rayon pour l\'identifier !',
        'Barcode {ean} is not in the collective catalog yet. Snap the shelf to identify it!',
        {'ean': ean},
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final estLiaison = widget.pourLierNom != null;

    return Container(
      key: const Key('scanner_ean_rayon_sheet'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1720) : const Color(0xFFFAF7F2),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.qr_code_scanner_rounded, color: accentLisible(context, _or), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          estLiaison
                              ? tr('Lier le code-barres EAN', 'Link EAN barcode')
                              : tr('Scan code-barres instantané', 'Instant barcode lookup'),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          estLiaison
                              ? tr('Pour {n} — utile aux prochains scans', 'For {n} — helps future scans',
                                  {'n': widget.pourLierNom!})
                              : tr('Mémoire collective · ~20 ms · 0 crédit IA', 'Collective memory · ~20ms · 0 AI credit'),
                          style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.black54),
                        ),
                      ],
                    ),
                  ),
                  if (!kIsWeb)
                    IconButton(
                      tooltip: _modeManuel ? tr('Caméra', 'Camera') : tr('Saisie manuelle', 'Manual entry'),
                      icon: Icon(_modeManuel ? Icons.camera_alt_outlined : Icons.keyboard_outlined, size: 20),
                      onPressed: () => setState(() => _modeManuel = !_modeManuel),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (!_modeManuel && _scannerCtrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: 210,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MobileScanner(
                          controller: _scannerCtrl!,
                          onDetect: (capture) {
                            for (final b in capture.barcodes) {
                              final raw = b.rawValue;
                              if (raw != null && raw.trim().isNotEmpty) {
                                unawaited(_traiterCode(raw));
                                return;
                              }
                            }
                          },
                          errorBuilder: (_, __) => Center(
                            child: Text(
                              tr('Caméra indisponible — passez en saisie manuelle.', 'Camera unavailable — switch to manual entry.'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ),
                        ),
                        IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 220,
                              height: 92,
                              decoration: BoxDecoration(
                                border: Border.all(color: _or, width: 2.5),
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        if (_rechercheEnCours)
                          Container(
                            color: Colors.black54,
                            child: const Center(child: CircularProgressIndicator(color: _or)),
                          ),
                      ],
                    ),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('ean_saisie_manuelle'),
                        controller: _manuelCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: tr('Ex. 3264580012345', 'E.g. 3264580012345'),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                        onSubmitted: _traiterCode,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('ean_valider_manuel'),
                      style: FilledButton.styleFrom(backgroundColor: _bordeaux, foregroundColor: Colors.white),
                      onPressed: _rechercheEnCours ? null : () => _traiterCode(_manuelCtrl.text),
                      child: Text(tr('OK', 'OK')),
                    ),
                  ],
                ),
              if (_messageInfo != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _or.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _messageInfo!,
                    style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : Colors.black87),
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
