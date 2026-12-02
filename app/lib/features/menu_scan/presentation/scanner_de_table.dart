import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../shared/utils/langue.dart';

/// L'alphabet des codes de table du serveur : ni 0/O ni 1/I/L, qui se lisent de travers.
final _codeDeTable = RegExp(r'^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$');

/// Le code d'une table lu dans un QR : le lien de la page invité (`…/table/?t=K7RX4P`), celui de l'app
/// (`…/table-consensus?table=K7RX4P`), ou le code seul. `null` si ce QR n'est pas celui d'une table.
String? codeDeTableDepuisQr(String brut) {
  final texte = brut.trim();
  final seul = texte.toUpperCase();
  if (_codeDeTable.hasMatch(seul)) return seul;
  final uri = Uri.tryParse(texte);
  if (uri == null) return null;
  for (final cle in const ['t', 'table']) {
    final code = uri.queryParameters[cle]?.trim().toUpperCase();
    if (code != null && _codeDeTable.hasMatch(code)) return code;
  }
  return null;
}

/// « Rejoindre une table » par le QR de l'hôte, sans quitter l'app (maquette validée le 02/12) : l'appareil
/// photo lit le QR, et le code de la table revient à la feuille.
class ScannerDeTable extends StatefulWidget {
  const ScannerDeTable({super.key});

  static Future<String?> scanner(BuildContext context) =>
      Navigator.of(context).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const ScannerDeTable()));

  @override
  State<ScannerDeTable> createState() => _ScannerDeTableState();
}

class _ScannerDeTableState extends State<ScannerDeTable> {
  final _controleur = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _lu = false;
  bool _pasUneTable = false;

  @override
  void dispose() {
    _controleur.dispose();
    super.dispose();
  }

  void _surDetection(BarcodeCapture capture) {
    if (_lu) return;
    for (final b in capture.barcodes) {
      final brut = b.rawValue;
      if (brut == null) continue;
      final code = codeDeTableDepuisQr(brut);
      if (code != null) {
        _lu = true;
        Navigator.of(context).pop(code);
        return;
      }
      if (!_pasUneTable) setState(() => _pasUneTable = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fr = Langue.estFr;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(trSi(fr, 'Scanner le QR de la table', 'Scan the table\'s QR code')),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controleur,
            onDetect: _surDetection,
            errorBuilder: (context, erreur) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  erreur.errorCode == MobileScannerErrorCode.permissionDenied
                      ? trSi(fr, 'Chatmelier n\'a pas accès à l\'appareil photo : autorisez-le dans les réglages, ou tapez le code de la table.',
                          'Chatmelier can\'t use the camera: allow it in the settings, or type the table code.')
                      : trSi(fr, 'L\'appareil photo n\'est pas disponible : tapez le code de la table.', 'The camera isn\'t available: type the table code.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
            ),
          ),
          // Le cadre où viser.
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFD4AF37), width: 3),
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 48,
            child: Text(
              _pasUneTable
                  ? trSi(fr, 'Ce QR n\'est pas celui d\'une table Chatmelier.', 'This QR code isn\'t a Chatmelier table.')
                  : trSi(fr, 'Visez le QR affiché sur le téléphone de l\'hôte.', 'Point at the QR code on the host\'s phone.'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _pasUneTable ? const Color(0xFFFFB74D) : Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                shadows: const [Shadow(blurRadius: 6)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
