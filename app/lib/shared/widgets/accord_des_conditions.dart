import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/langue.dart';

/// « En continuant, vous acceptez les conditions d'utilisation et la politique de
/// confidentialité » (29/10), sous les boutons de connexion et d'inscription : l'App Store
/// demande que les membres d'une app où l'on peut se contacter acceptent des conditions qui
/// ne tolèrent ni contenu offensant ni harcèlement (règle 1.2). Les deux textes sont sur le
/// site, à jour sans nouvelle version de l'app.
class AccordDesConditions extends StatefulWidget {
  const AccordDesConditions({super.key});

  static const conditions = 'https://chatmelier.github.io/terms.html';
  static const confidentialite = 'https://chatmelier.github.io/privacy.html';

  @override
  State<AccordDesConditions> createState() => _AccordDesConditionsState();
}

class _AccordDesConditionsState extends State<AccordDesConditions> {
  late final _versLesConditions = TapGestureRecognizer()..onTap = () => _ouvrir(AccordDesConditions.conditions);
  late final _versLaConfidentialite = TapGestureRecognizer()..onTap = () => _ouvrir(AccordDesConditions.confidentialite);

  Future<void> _ouvrir(String lien) async {
    await launchUrl(Uri.parse(lien), mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    _versLesConditions.dispose();
    _versLaConfidentialite.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final couleur = Theme.of(context).colorScheme.onSurfaceVariant;
    final lien = TextStyle(decoration: TextDecoration.underline, color: couleur, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
      child: Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 11.5, color: couleur, height: 1.4),
          children: [
            TextSpan(text: '${tr('En continuant, vous acceptez les', 'By continuing, you agree to the')} '),
            TextSpan(text: tr('conditions d\'utilisation', 'Terms of Use'), style: lien, recognizer: _versLesConditions),
            TextSpan(text: ' ${tr('et la', 'and the')} '),
            TextSpan(text: tr('politique de confidentialité', 'Privacy Policy'), style: lien, recognizer: _versLaConfidentialite),
            const TextSpan(text: '.'),
          ],
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}
