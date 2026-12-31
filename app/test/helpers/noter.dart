import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le curseur de `NoteSurDix`, le seul moyen de noter un vin (31/12).
final curseurDeNote = find.byKey(const ValueKey('note-curseur'));

/// Donner une note comme à l'écran : le doigt se pose sur le curseur, à l'endroit de [note].
Future<void> noterAuCurseur(WidgetTester tester, double note) async {
  await tester.ensureVisible(curseurDeNote);
  await tester.pump(const Duration(milliseconds: 400));
  final r = tester.getRect(curseurDeNote);
  // La piste s'arrête au rayon du halo, de chaque côté.
  const marge = 24.0;
  await tester.tapAt(Offset(r.left + marge + (r.width - 2 * marge) * (note - 1) / 9, r.center.dy));
  await tester.pump();
}
