// Audit 1.3 : les vins goûtés, sur une courbe de goût, ont une forme autant qu'une couleur — le vert et le rouge
// se confondent pour un daltonien. Plu : un point plein ; tiède : un anneau ; déplu : une croix.
import 'package:chatmelier/features/auth/presentation/widgets/avis_du_vin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Toile extends Fake implements Canvas {
  final traces = <String>[];
  @override
  void drawCircle(Offset c, double radius, Paint paint) => traces.add('cercle ${paint.style.name}');
  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => traces.add('trait');
}

void main() {
  List<String> forme(AvisDuVin avis) => (_Toile()..let((t) => avis.peindre(t, const Offset(10, 10), 4))).traces;

  test('trois formes que l\'on distingue sans les couleurs', () {
    expect(forme(AvisDuVin.aPlu), ['cercle fill']);
    expect(forme(AvisDuVin.tiede), ['cercle stroke']);
    expect(forme(AvisDuVin.aDeplu), ['trait', 'trait']);
  });

  test('l\'avis suit le seuil de la personne, comme la couleur avant lui', () {
    expect(AvisDuVin.deLaNote(8, 7), AvisDuVin.aPlu);
    expect(AvisDuVin.deLaNote(7, 7), AvisDuVin.aPlu);
    expect(AvisDuVin.deLaNote(5.5, 7), AvisDuVin.tiede);
    expect(AvisDuVin.deLaNote(5.4, 7), AvisDuVin.aDeplu);
    expect({for (final a in AvisDuVin.values) a.couleur}.length, 3);
  });

  testWidgets('le signe se peint dans une liste, à la taille d\'une puce', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: GlypheDuVin(AvisDuVin.aDeplu, taille: 12)),
    ));
    expect(tester.getSize(find.byType(GlypheDuVin)), const Size.square(12));
  });
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
