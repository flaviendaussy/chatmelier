import 'package:chatmelier/features/auth/domain/carte_des_gouts.dart';
import 'package:chatmelier/features/auth/domain/courbe_de_gout.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/v3/familles_v3.dart';
import 'package:chatmelier/features/auth/presentation/widgets/courbes_de_gout.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AxeDeLaCarte _axe(String axe, double prefere, List<(double, double)> vins) => AxeDeLaCarte.calculer(
      famille: FamillesDeVins.rouge,
      axe: axe,
      prefere: prefere,
      vins: [for (final (x, note) in vins) VinSurLAxe(position: x, note: note, nom: 'vin $x', cle: '$x')],
    );

PalaisDeFamille _palais(Map<String, double> valeurs, {Set<String>? connus, Map<String, List<Plage>> zones = const {}}) => PalaisDeFamille(
      famille: FamillesDeVins.rouge,
      valeurs: valeurs,
      confiance: {for (final a in connus ?? valeurs.keys.toSet()) a: 1},
      connus: connus ?? valeurs.keys.toSet(),
      zones: zones,
    );

/// Les courbes de goût (24/12, à la place du radar du palais) : plus c'est haut, plus on aime.
void main() {
  setUp(() => Langue.estFr = true);

  group('La hauteur', () {
    test('haute là où les vins ont plu, basse là où ils ont déplu ; la moitié, c\'est le seuil', () {
      final c = CourbeDeGout.depuisLaCarte(_axe(AxesDuPalais.boise, 3, [(2, 9), (2.5, 9), (3, 8.5), (7, 5), (8, 4.5)]));
      expect(c.hauteurs, hasLength(CourbeDeGout.points));
      expect(c.hauteurs.every((h) => h >= 0 && h <= 1), isTrue);
      expect(c.hauteurEn(2.5), greaterThan(0.7));
      expect(c.hauteurEn(8), lessThan(0.15));
      expect(CourbeDeGout.hauteurDUneNote(7.5, 7.5), 0.5);
      expect(c.vins, 5);
    });

    test('des goûts larges font un plateau, pas deux bosses', () {
      final c = CourbeDeGout.depuisLaCarte(_axe(AxesDuPalais.boise, 3, [(2, 9), (2.5, 8.5), (3, 9), (7, 8.5), (7.5, 9)]));
      for (var x = 2.0; x <= 7.5; x += 0.25) {
        expect(c.hauteurEn(x), greaterThanOrEqualTo(0.5), reason: 'à $x');
      }
      expect(c.appuiEn(5), lessThan(c.appuiEn(2.5)), reason: 'pâle entre les deux : aucun vin goûté');
    });

    test('qui note sévèrement garde un sommet', () {
      final c = CourbeDeGout.depuisLaCarte(_axe(AxesDuPalais.corps, 6, [(5, 5.5), (6, 6), (6.5, 6), (2, 3)]));
      expect(c.hauteurs.reduce((a, b) => a > b ? a : b), greaterThan(0.6));
      expect(c.hauteurEn(2), lessThan(0.4));
    });

    test('un palais sans ses vins : une plage fait un plateau, un point une bosse, l\'inconnu une bosse basse et pâle', () {
      final p = _palais({AxesDuPalais.boise: 3, AxesDuPalais.corps: 7}, zones: {AxesDuPalais.boise: [(1, 6)]});
      final large = CourbeDeGout.depuisLePalais(p, AxesDuPalais.boise);
      for (var x = 1.5; x <= 5.5; x += 0.5) {
        expect(large.hauteurEn(x), greaterThan(0.5), reason: 'à $x');
      }
      expect(large.hauteurEn(8), lessThan(0.2));
      final point = CourbeDeGout.depuisLePalais(p, AxesDuPalais.corps);
      expect(point.hauteurEn(7), greaterThan(0.75));
      expect(point.hauteurEn(3), lessThan(0.15));
      expect(point.estDevinee, isFalse);
      final inconnu = CourbeDeGout.depuisLePalais(_palais(const {}), AxesDuPalais.tanins);
      expect(inconnu.hauteurs.reduce((a, b) => a > b ? a : b), lessThan(point.hauteurEn(7)));
      expect(inconnu.estDevinee, isTrue);
    });

    test('ce qu\'on dit ne pas aimer abaisse la courbe, sauf là où des vins ont plu', () {
      const evite = ['Tanins trop durs'];
      final p = _palais({AxesDuPalais.tanins: 6});
      final sans = CourbeDeGout.toutes(p)[AxesDuPalais.tanins]!;
      final avec = CourbeDeGout.toutes(p, evite: evite)[AxesDuPalais.tanins]!;
      expect(avec.hauteurEn(9), lessThan(sans.hauteurEn(9)));
      expect(avec.hauteurEn(3), closeTo(sans.hauteurEn(3), 0.02));
      final aimes = {AxesDuPalais.tanins: _axe(AxesDuPalais.tanins, 6, [for (var i = 0; i < 6; i++) (8.0 + i / 10, 9.0)])};
      expect(CourbeDeGout.toutes(p, carte: aimes, evite: evite)[AxesDuPalais.tanins]!.hauteurEn(8.2), greaterThan(0.7),
          reason: 'six vins tanniques adorés parlent plus fort');
    });

    test('ce qui plaît à tous : la plus basse des courbes', () {
      final a = CourbeDeGout.depuisLePalais(_palais({AxesDuPalais.corps: 3}), AxesDuPalais.corps);
      final b = CourbeDeGout.depuisLePalais(_palais({AxesDuPalais.corps: 7}), AxesDuPalais.corps);
      final tous = CourbeDeGout.communes([a, b]);
      for (var k = 0; k < tous.length; k++) {
        expect(tous[k], a.hauteurs[k] < b.hauteurs[k] ? a.hauteurs[k] : b.hauteurs[k]);
      }
      expect(CourbeDeGout.communes(const []), isEmpty);
    });
  });

  test('les cinq axes d\'une famille : des tanins pour un rouge, de la douceur pour un blanc', () {
    expect(CourbeDeGout.toutes(_palais(const {})).keys,
        [AxesDuPalais.corps, AxesDuPalais.tanins, AxesDuPalais.boise, AxesDuPalais.fraicheur, AxesDuPalais.evolution]);
    expect(CourbeDeGout.toutes(const PalaisDeFamille(famille: FamillesDeVins.blanc, valeurs: {}, confiance: {})).keys,
        [AxesDuPalais.corps, AxesDuPalais.douceur, AxesDuPalais.boise, AxesDuPalais.fraicheur, AxesDuPalais.evolution]);
  });

  test('les rosés ont leurs vins à eux seuls', () {
    TastingEntry vin(String id, String type, double note) => TastingEntry(
          id: id, wineId: id, wineName: 'Vin $id', wineType: type, region: 'Provence', country: 'France', vintage: 2024, rating: note,
          consumedAt: DateTime(2026, 7, 1),
        );
    final journal = [vin('rose', 'rose', 8), vin('blanc', 'white', 9)];
    const moi = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true);
    final tous = CarteDesGouts.pour(moi, FamillesDeVins.blanc, journal)[AxesDuPalais.corps]!;
    final roses = CarteDesGouts.pour(moi, FamillesDeVins.blanc, journal, seulement: FamilleV3.rose)[AxesDuPalais.corps]!;
    expect(tous.vins, hasLength(2));
    expect(roses.vins.map((v) => v.nom), ['Vin rose 2024']);
  });

  group('Le dessin', () {
    Future<void> poser(WidgetTester tester, Widget w, {double largeur = 390, double echelle = 1, bool sombre = false}) async {
      tester.view.physicalSize = Size(largeur, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: sombre ? Brightness.dark : Brightness.light),
        builder: (context, enfant) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(echelle)), child: enfant!),
        home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: w)),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    JeuDeCourbes jeu(String nom, Map<String, double> valeurs, Color couleur) =>
        JeuDeCourbes(nom: nom, couleur: couleur, courbes: CourbeDeGout.toutes(_palais(valeurs)));
    final moi = jeu('Moi', {for (final a in AxesDuPalais.desCourbes(FamillesDeVins.rouge)) a: 6}, CouleursDesConvives.moi);
    final ana = jeu('Ana', {for (final a in AxesDuPalais.desCourbes(FamillesDeVins.rouge)) a: 3}, CouleursDesConvives.clair[1]);

    testWidgets('chaque axe a son nom et ses deux bouts ; le toucher le désigne', (tester) async {
      String? touche;
      await poser(tester, CourbesDeGout(jeux: [moi], surAxe: (a) => touche = a));
      expect(find.text('Boisé'), findsOneWidget);
      expect(find.text('sans bois'), findsOneWidget);
      expect(find.text('très boisé'), findsOneWidget);
      await tester.tap(find.text('Boisé'));
      expect(touche, AxesDuPalais.boise);
    });

    testWidgets('deux colonnes ; une seule dès que les caractères sont agrandis', (tester) async {
      await poser(tester, CourbesDeGout(jeux: [moi], colonnes: 2));
      expect(tester.getTopLeft(find.text('Tanins')).dy, tester.getTopLeft(find.text('Corps')).dy);
      await poser(tester, CourbesDeGout(jeux: [moi], colonnes: 2), echelle: 1.6, sombre: true);
      expect(tester.getTopLeft(find.text('Tanins')).dy, greaterThan(tester.getTopLeft(find.text('Corps')).dy));
    });

    testWidgets('à plusieurs : la légende nomme chacun, et l\'or ; un vin se pose avec son nom', (tester) async {
      await poser(tester, Column(children: [CourbesDeGout(jeux: [moi, ana]), LegendeDesCourbes(jeux: [moi, ana])]));
      for (final t in ['Moi', 'Ana', 'plaît à tous']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await poser(
          tester,
          Column(children: [
            CourbesDeGout(jeux: [moi], vin: const {AxesDuPalais.boise: 7}),
            LegendeDesCourbes(jeux: [moi], vin: 'Ce vin'),
          ]));
      expect(find.text('Ce vin'), findsOneWidget);
      expect(find.text('plaît à tous'), findsNothing);
    });

    testWidgets('le lecteur d\'écran entend où chacun aime', (tester) async {
      final semantique = tester.ensureSemantics();
      await poser(tester, CourbesDeGout(jeux: [ana]));
      expect(find.bySemanticsLabel('Corps : plutôt léger'), findsOneWidget);
      semantique.dispose();
    });

    test('la courbe en deux mots : un bout, les deux, ou presque tout', () {
      CourbeDeGout c(List<Plage> plages) => CourbeDeGout.depuisLePalais(_palais({AxesDuPalais.boise: 3}, zones: {AxesDuPalais.boise: plages}), AxesDuPalais.boise);
      expect(CourbesDeGout.enMots(c([(7, 10)])), 'plutôt très boisé');
      expect(CourbesDeGout.enMots(c([(0, 3), (7, 10)])), 'plutôt sans bois, plutôt très boisé');
      expect(CourbesDeGout.enMots(c([(1, 9)])), 'presque tout');
    });
  });

  test('les couleurs des convives : six, distinctes, sans l\'or de ce qui plaît à tous', () {
    for (final palette in [CouleursDesConvives.clair, CouleursDesConvives.sombre]) {
      expect(palette.toSet(), hasLength(6));
      expect(palette, isNot(contains(CourbesDeGout.commun)));
      expect(palette.first, CouleursDesConvives.moi);
    }
  });
}
