import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/accent_lisible.dart';
import '../utils/langue.dart';

/// « 8 / 10 », « 7,5 / 10 » ; « — / 10 » tant que personne n'a noté.
String surDix(double? note) => '${note == null ? '—' : auPlusUneDecimale(note)} / 10';

/// Donner une note à un vin : un curseur, de 1 à 10, au demi-point, et le nombre au-dessus. Rien d'autre (Flavien,
/// 31/12 : « je veux juste des notes sur 10, oublie complètement les emojis », et « un slider, comme dans le reste »).
///
/// Le même partout. Tant que personne n'y a touché, il est pâle et dit « — / 10 », comme les curseurs du goût : une
/// note que personne n'a donnée ne s'enregistre pas. Le toucher suffit, même sans le déplacer.
class NoteSurDix extends StatelessWidget {
  final double? note;
  final ValueChanged<double> onNote;

  /// Les feuilles de la table et de la dégustation sont sombres, quel que soit le thème.
  final bool surFondSombre;

  const NoteSurDix({super.key, required this.note, required this.onNote, this.surFondSombre = false});

  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFD4AF37);

  /// Où le curseur attend : au milieu, pour ne rien suggérer.
  static const _milieu = 5.5;

  void _choisir(double n) {
    if (n == note) return;
    HapticFeedback.selectionClick();
    onNote(n);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sombre = surFondSombre || theme.brightness == Brightness.dark;
    final couleur = sombre ? _or : _bordeaux;
    final encre = sombre ? Colors.white : theme.colorScheme.onSurface;
    final n = note;
    final discret = TextStyle(fontSize: 12, color: encre.withValues(alpha: 0.7));

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                surDix(n),
                key: const ValueKey('note-donnee'),
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: n == null ? encre.withValues(alpha: 0.5) : (sombre ? _or : accentLisible(context, _bordeaux)),
                ),
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                activeTrackColor: couleur.withValues(alpha: n == null ? 0.35 : 1),
                inactiveTrackColor: couleur.withValues(alpha: 0.2),
                activeTickMarkColor: Colors.transparent,
                inactiveTickMarkColor: couleur.withValues(alpha: 0.45),
                // Opaque, même pâle : la barre se verrait au travers.
                thumbColor: n == null ? Color.alphaBlend(couleur.withValues(alpha: 0.5), sombre ? const Color(0xFF2A2230) : Colors.white) : couleur,
                overlayColor: couleur.withValues(alpha: 0.14),
              ),
              child: Slider(
                key: const ValueKey('note-curseur'),
                value: (n ?? _milieu).clamp(1, 10).toDouble(),
                min: 1,
                max: 10,
                divisions: 18,
                semanticFormatterCallback: (v) => n == null && v == _milieu
                    ? tr('Non noté', 'Not rated')
                    : tr('{n} sur 10', '{n} out of 10', {'n': auPlusUneDecimale(v)}),
                onChanged: _choisir,
                // Posé sur sa place d'attente, le curseur ne « change » pas : c'est pourtant une note.
                onChangeEnd: (v) {
                  if (n == null && v == _milieu) _choisir(v);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Row(
                children: [
                  Text('1', style: discret),
                  Expanded(
                    child: Text(
                      n == null ? tr('Touchez le curseur pour noter', 'Move the slider to rate') : '',
                      textAlign: TextAlign.center,
                      style: discret,
                    ),
                  ),
                  Text('10', style: discret),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
