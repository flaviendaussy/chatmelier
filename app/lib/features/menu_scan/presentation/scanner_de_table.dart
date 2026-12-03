import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../shared/utils/langue.dart';

/// L'alphabet des codes de table du serveur : ni 0/O ni 1/I/L, qui se lisent de travers.
final _codeDeTable = RegExp(r'^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$');

/// Le code d'une table lu dans un QR : le lien de la page invité (`…/table/?t=K7RX4P`), celui de l'app
/// (`…/table-consensus?table=K7RX4P`, y compris derrière un `#`), ou le code seul. `null` si ce QR n'est
/// pas celui d'une table.
String? codeDeTableDepuisQr(String brut) {
  final texte = brut.trim();
  final seul = texte.toUpperCase();
  if (_codeDeTable.hasMatch(seul)) return seul;
  final uri = Uri.tryParse(texte);
  if (uri == null) return null;
  String? dans(Map<String, String> parametres) {
    for (final cle in const ['t', 'table']) {
      final code = parametres[cle]?.trim().toUpperCase();
      if (code != null && _codeDeTable.hasMatch(code)) return code;
    }
    return null;
  }

  String? direct;
  try {
    direct = dans(uri.queryParameters);
  } catch (_) {
    // « %ZZ » dans la requête : les paramètres ne se décodent pas.
  }
  if (direct != null) return direct;
  // Le site route aussi par le fragment : `https://chatmelier.github.io/#/table-consensus?table=K7RX4P`.
  final fragment = uri.fragment;
  final interrogation = fragment.indexOf('?');
  if (interrogation < 0) return null;
  // Un QR étranger peut porter un « % » mal formé : on ne plante pas, ce n'est pas une table (03/12).
  try {
    return dans(Uri.splitQueryString(fragment.substring(interrogation + 1)));
  } catch (_) {
    return null;
  }
}

/// « Rejoindre une table » par le QR de l'hôte, sans quitter l'app (maquette validée le 02/12) : l'appareil
/// photo lit le QR, et le code de la table revient à la feuille.
class ScannerDeTable extends StatefulWidget {
  const ScannerDeTable({super.key});

  /// Pas sur le web : la page n'a pas à télécharger la bibliothèque de lecture (2 Mo) pour un geste que le
  /// navigateur du téléphone fait déjà (l'appareil photo lit le QR et ouvre la page).
  static bool get disponible => !kIsWeb;

  static Future<String?> scanner(BuildContext context) async {
    if (!disponible) return null;
    return Navigator.of(context).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const ScannerDeTable()));
  }

  @override
  State<ScannerDeTable> createState() => _ScannerDeTableState();
}

class _ScannerDeTableState extends State<ScannerDeTable> with WidgetsBindingObserver {
  final _controleur = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _lu = false;
  bool _pasUneTable = false;
  Timer? _finDuMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// La caméra suit l'app : coupée quand on la quitte, relancée au retour — y compris depuis les Réglages,
  /// où l'on vient d'autoriser l'appareil photo après un refus (03/12).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pendant que la caméra démarre (le premier dialogue de permission du système met l'app en pause),
    // ni relance ni arrêt : « controllerInitializing » (03/12). Une erreur ici n'arrête rien d'autre.
    if (_lu || _controleur.value.isStarting) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_controleur.start().catchError((Object _) {}));
      case AppLifecycleState.inactive:
        unawaited(_controleur.stop().catchError((Object _) {}));
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _finDuMessage?.cancel();
    unawaited(_controleur.dispose());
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
        // La caméra s'arrête avant de partir : sinon elle tourne encore le temps de l'animation.
        unawaited(_controleur.stop().catchError((Object _) {}));
        Navigator.of(context).pop(code);
        return;
      }
      // Un autre QR (le Wi-Fi du restaurant, un menu) : on le dit, puis on revient à la consigne.
      setState(() => _pasUneTable = true);
      _finDuMessage?.cancel();
      _finDuMessage = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _pasUneTable = false);
      });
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
        actions: [
          // La lampe, pour les restaurants sombres ; absente si le téléphone n'en a pas.
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controleur,
            builder: (context, etat, _) => etat.torchState == TorchState.unavailable
                ? const SizedBox.shrink()
                : IconButton(
                    key: const ValueKey('lampe'),
                    tooltip: trSi(fr, 'Lampe', 'Torch'),
                    icon: Icon(etat.torchState == TorchState.on ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                        color: etat.torchState == TorchState.on ? const Color(0xFFD4AF37) : Colors.white),
                    onPressed: () => unawaited(_controleur.toggleTorch()),
                  ),
          ),
        ],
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
