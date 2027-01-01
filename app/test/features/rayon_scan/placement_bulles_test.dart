import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/domain/ancre_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/features/rayon_scan/domain/tracker_ar_rayon.dart';
import 'package:chatmelier/features/rayon_scan/presentation/loupe_ar_rayon_overlay.dart';
import 'package:chatmelier/features/rayon_scan/presentation/placement_bulles_rayon.dart';
import 'package:chatmelier/l10n/app_localizations.dart';
import 'package:chatmelier/shared/l10n/fallback_localizations_delegates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _ecran = Size(411, 914);

/// Un rayon à l'écran : [parRangee] bouteilles de front, sur deux étagères.
List<CibleBulleRayon> _rayon(int parRangee, {double glisse = 0}) {
  final pas = _ecran.width / parRangee;
  return [
    for (final (rangee, y) in const [300.0, 640.0].indexed)
      for (var i = 0; i < parRangee; i++)
        CibleBulleRayon(
          id: '$rangee-$i',
          ancre: Offset(pas * (i + 0.5) + glisse, y),
          taille: Size(96.0 + 14 * ((i * 3 + rangee) % 4), 46),
          hauteurBouteille: pas * 2.9,
        ),
  ];
}

List<PlacementBulle> _poser(List<CibleBulleRayon> cibles, {Map<String, PlacementBulle> precedents = const {}}) =>
    SolveurBullesRayon.resoudre(
      cibles: cibles,
      largeur: _ecran.width,
      hauteur: _ecran.height,
      margeHaut: 150,
      margeBas: 180,
      precedents: precedents,
    );

void main() {
  for (final n in [1, 2, 3, 4]) {
    test('$n bouteilles de front : chaque bulle surplombe la sienne, et n’en cache aucune autre', () {
      final poses = _poser(_rayon(n));
      expect(poses, hasLength(2 * n));
      for (final p in poses) {
        expect(p.ancre.dx, inInclusiveRange(p.rect.left, p.rect.right), reason: 'la bulle ${p.id} est à côté');
        expect(p.rect.left, greaterThanOrEqualTo(0));
        expect(p.rect.right, lessThanOrEqualTo(_ecran.width));
        expect(p.rect.top, greaterThanOrEqualTo(150));
        expect(p.rect.bottom, lessThanOrEqualTo(_ecran.height - 180));
        for (final q in poses.where((q) => q.id != p.id)) {
          expect(p.rect.overlaps(q.rect), isFalse, reason: '${p.id} et ${q.id} se chevauchent');
          expect(p.rect.contains(q.ancre), isFalse, reason: '${p.id} cache la bouteille ${q.id}');
        }
      }
    });
  }

  test('le rayon défile : les bulles suivent leurs bouteilles sans changer de place', () {
    var avant = {for (final p in _poser(_rayon(3))) p.id: p};
    for (var i = 1; i <= 20; i++) {
      final apres = {for (final p in _poser(_rayon(3, glisse: -1.0 * i), precedents: avant)) p.id: p};
      for (final p in apres.values) {
        final d = (p.rect.center - p.ancre) - (avant[p.id]!.rect.center - avant[p.id]!.ancre);
        expect(d.distance, lessThan(2), reason: '${p.id} saute à l’image $i');
      }
      avant = apres;
    }
  });

  testWidgets('une bulle se mesure elle-même, et le doigt passe entre les bulles', (tester) async {
    var dessous = 0;
    await tester.pumpWidget(MaterialApp(
      home: Stack(
        children: [
          Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => dessous++)),
          Positioned.fill(
            child: BullesDuRayon(bulles: [
              for (final (id, x, nom) in const [('a', 200.0, 'Pic'), ('b', 560.0, 'Domaine du Grand Pic de la Serre Haute')])
                (
                  id: id,
                  ancre: Offset(x, 300),
                  hauteurBouteille: 200.0,
                  miseEnAvant: false,
                  bulle: Text(nom, key: Key(id), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ]),
          ),
        ],
      ),
    ));
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    expect(a.center.dx, closeTo(200, 1));
    expect(b.center.dx, closeTo(560, 1));
    expect(a.width, lessThan(b.width));
    expect(b.width, lessThanOrEqualTo(168));
    expect(a.bottom, lessThan(300));
    await tester.tapAt(const Offset(380, 290));
    expect(dessous, 1);
  });

  testWidgets('trop vite, en retard, ou bien : un seul conseil à la fois', (tester) async {
    Future<void> montrer({double vitesse = 0.4, bool tropVite = false, bool enRetard = false, bool couverte = false}) =>
        tester.pumpWidget(MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: LoupeArRayonOverlay(
              etat: EtatSuiviAr(
                suiviValide: true,
                inliers: 9,
                zoneCouranteCouverte: couverte,
                estStable: false,
                progressionStabilite: 0,
                nettete: 20,
                ancres: const [],
                vitesse: vitesse,
                tropVite: tropVite,
              ),
              ancresFiltrees: const [],
              filtre: FiltreLoupeAr.tout,
              selection: null,
              lit: true,
              enRetard: enRetard,
              onFermer: () {},
              onChangerFiltre: (_) {},
              onSelectionner: (_) {},
              onOuvrirFiche: (_) {},
              onFermerSelection: () {},
            ),
          ),
        ));
    final ralentir = find.textContaining('Ralentissez'), attendre = find.textContaining('lecture en cours');
    await montrer();
    expect(ralentir, findsNothing);
    expect(attendre, findsNothing);
    await montrer(tropVite: true, enRetard: true);
    expect(ralentir, findsOneWidget);
    expect(attendre, findsNothing);
    await montrer(enRetard: true);
    expect(ralentir, findsNothing);
    expect(attendre, findsOneWidget);
    // Ce que montre l'écran est déjà lu : rien ne presse.
    await montrer(tropVite: true, enRetard: true, couverte: true);
    expect(ralentir, findsNothing);
    expect(attendre, findsNothing);
  });

  testWidgets('ni l’ordre des vins ni la main qui tremble au bord ne font clignoter une bulle', (tester) async {
    AncreBouteilleAr ancre(String id, double x, double score, {double y = 0.3}) => AncreBouteilleAr(
          bouteille: BouteilleEnRayon(
            vin: MenuWine(id: id, name: 'Vin $id', producer: 'Domaine', wineType: 'red', userMatchScore: score),
          ),
          ymin: y,
          xmin: x - 0.09,
          ymax: y + 0.32,
          xmax: x + 0.09,
          zoneId: 0,
        );
    Future<void> montrer(List<AncreBouteilleAr> ancres) => tester.pumpWidget(MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: kAppLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: LoupeArRayonOverlay(
              etat: EtatSuiviAr(
                suiviValide: true,
                inliers: 9,
                zoneCouranteCouverte: true,
                estStable: false,
                progressionStabilite: 0,
                nettete: 20,
                ancres: ancres,
              ),
              ancresFiltrees: ancres,
              filtre: FiltreLoupeAr.tout,
              selection: null,
              onFermer: () {},
              onChangerFiltre: (_) {},
              onSelectionner: (_) {},
              onOuvrirFiche: (_) {},
              onFermerSelection: () {},
            ),
          ),
        ));
    double visible(String id) => tester
        .widget<Opacity>(find.ancestor(of: find.byKey(Key('ar_bulle_$id')), matching: find.byType(Opacity)).first)
        .opacity;

    await montrer([ancre('a', 0.25, 92), ancre('b', 0.5, 80), ancre('c', 0.75, 70)]);
    await tester.pump(const Duration(milliseconds: 400));
    expect([visible('a'), visible('b'), visible('c')], everyElement(1.0));
    await montrer([ancre('a', 0.25, 60), ancre('b', 0.5, 80), ancre('c', 0.75, 95)]);
    expect([visible('a'), visible('b'), visible('c')], everyElement(1.0));

    // Au ras du bord gauche, à cinq points près.
    await montrer([ancre('a', 0.015, 60), ancre('b', 0.5, 80)]);
    await tester.pump(const Duration(milliseconds: 400));
    for (final x in [0.005, 0.015, 0.0, 0.015]) {
      await montrer([ancre('a', x, 60), ancre('b', 0.5, 80)]);
      expect(visible('a'), 1.0, reason: 'à $x');
    }
    // Sortie pour de bon.
    await montrer([ancre('a', -0.05, 60), ancre('b', 0.5, 80)]);
    expect(find.byKey(const Key('ar_bulle_a')), findsNothing);

    // Cachée sous le bandeau du haut : une pastille, pas d'étiquette. Dès qu'il en dépasse de quoi porter son étiquette,
    // elle arrive, et elle reste.
    final sousLeBandeau = <double>[], dessous = <double>[];
    for (var y = -0.1; y < 0.4; y += 0.01) {
      await montrer([ancre('d', 0.5, 90, y: y)]);
      final point = find.byKey(const Key('ar_point_d'));
      if (point.evaluate().isEmpty) continue;
      final haut = tester.getCenter(point).dy;
      (find.byKey(const Key('ar_bulle_d')).evaluate().isEmpty ? sousLeBandeau : dessous).add(haut);
    }
    expect(sousLeBandeau, isNotEmpty);
    expect(sousLeBandeau, everyElement(lessThan(100)));
    expect(dessous, isNotEmpty);
    expect(dessous, everyElement(greaterThan(sousLeBandeau.last)));
  });
}
