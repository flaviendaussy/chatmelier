import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/scan/presentation/est_ce_pour_moi.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 08/12, Caro devant « Proche de vos goûts — Des tanins marqués, que vous n'aimez pas » : « la phrase ne fait
/// pas sens ». Le verdict ne s'accompagne plus que d'une raison qui va dans son sens ; la contraire vient à part.
void main() {
  const tanins = RaisonDuScore('Des tanins marqués, que vous n\'aimez pas', -6);
  const bandol = RaisonDuScore('Bandol, l\'une de vos régions préférées', 4);
  const cepage = RaisonDuScore('Mourvèdre, l\'un de vos cépages préférés', 4);

  test('favorable malgré des tanins : la raison favorable dans la phrase, les tanins à part', () {
    const e = ExplicationDuScore(score: 76, brut: 76, raisons: [tanins, bandol, cepage]);
    final b = e.enBref;
    expect(b.phrase, 'Proche de vos goûts — Bandol, l\'une de vos régions préférées');
    expect(b.contraire, tanins);
  });

  test('défavorable : un atout qui pèse vient à part, jamais derrière « Loin de vos goûts »', () {
    const e = ExplicationDuScore(score: 48, brut: 48, raisons: [bandol, RaisonDuScore('Des tanins marqués, que vous n\'aimez pas', -26)]);
    final b = e.enBref;
    expect(b.phrase, 'Loin de vos goûts — Des tanins marqués, que vous n\'aimez pas');
    expect(b.contraire, bandol);
  });

  test('une raison contraire légère ne s\'affiche pas ; sans raison dans le sens, le verdict seul', () {
    const e = ExplicationDuScore(score: 80, brut: 80, raisons: [bandol, RaisonDuScore('Un peu plus corsé que ce que vous aimez', -1)]);
    expect(e.enBref.contraire, isNull);
    const f = ExplicationDuScore(score: 70, brut: 70, raisons: [tanins]);
    expect(f.enBref.phrase, 'Proche de vos goûts');
    expect(f.enBref.contraire, tanins);
  });

  testWidgets('la ligne montre la raison contraire sur sa propre ligne', (t) async {
    const e = ExplicationDuScore(score: 76, brut: 76, raisons: [tanins, bandol]);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: LigneDuVerdict(e))));
    expect(find.text('Proche de vos goûts — Bandol, l\'une de vos régions préférées'), findsOneWidget);
    expect(find.byKey(const ValueKey('raison-contraire')), findsOneWidget);
    expect(find.textContaining('goûts — Des tanins'), findsNothing);
  });
}
