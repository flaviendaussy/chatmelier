import 'package:chatmelier/features/auth/data/corrections_de_la_carte.dart';
import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/carte_des_gouts.dart';
import 'package:chatmelier/features/auth/domain/courbe_de_gout.dart';
import 'package:chatmelier/features/auth/domain/exploration_de_la_carte.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/presentation/taste_profile_radar_screen.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/questionnaire_de_degustation.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/domain/tasting_questionnaire_result.dart';
import 'package:chatmelier/features/sommelier/domain/profil_du_vin.dart';
import 'package:chatmelier/features/sommelier/domain/profil_du_vin_de_cave.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:chatmelier/features/auth/presentation/widgets/detail_de_l_axe_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un axe de la carte, les vins donnés par (clé, place, note).
AxeDeLaCarte _axe(String axe, double prefere, List<(String, double, double)> vins) => AxeDeLaCarte.calculer(
      famille: FamillesDeVins.rouge,
      axe: axe,
      prefere: prefere,
      vins: [for (final (cle, x, note) in vins) VinSurLAxe(position: x, note: note, nom: 'vin $cle', cle: cle)],
    );

VinCandidat _candidat(String nom, double corps, double boise, {bool enCave = true, String? groupe}) => (
      nom: nom,
      detail: null,
      groupe: groupe ?? nom,
      enCave: enCave,
      places: {AxesDuPalais.corps: corps, AxesDuPalais.boise: boise},
    );

Wine _vin(String nom, {String type = 'red', String pays = 'France', String region = '', String? appellation}) =>
    Wine(id: nom, name: nom, type: type, country: pays, region: region, appellation: appellation);

void main() {
  setUp(() => Langue.estFr = true);

  group('Corriger la place d\'un vin', () {
    final journal = [
      TastingEntry(
        id: 't1', wineId: 'w1', wineName: 'Morgon', producer: 'Foillard', vintage: 2022, wineType: 'red',
        appellation: 'Morgon', region: 'Beaujolais', country: 'France', cepages: const ['Gamay'], rating: 9,
        consumedAt: DateTime(2026, 9, 1),
      ),
    ];
    const profil = TasteProfile(id: 'moi', name: 'Moi', isPrimary: true);

    test('la place donnée par la personne prime sur l\'estimation, et se dit', () {
      final cle = CarteDesGouts.cleDuVin('Morgon', 'Foillard', 2022);
      final estime = CarteDesGouts.pour(profil, FamillesDeVins.rouge, journal)[AxesDuPalais.boise]!.vins.single;
      expect(estime.corrige, isFalse);
      expect(estime.cle, cle);
      final corrige = CarteDesGouts.pour(profil, FamillesDeVins.rouge, journal, corrections: {
        cle: {AxesDuPalais.boise: 7.5},
      })[AxesDuPalais.boise]!.vins.single;
      expect(corrige.position, 7.5);
      expect(corrige.corrige, isTrue);
    });

    test('la clé d\'un vin ignore accents et casse', () {
      expect(CarteDesGouts.cleDuVin('Côte-Rôtie', 'Jamet', 2017), CarteDesGouts.cleDuVin('COTE-ROTIE', 'jamet', 2017));
    });

    test('les corrections se gardent, et s\'effacent', () async {
      SharedPreferences.setMockInitialValues({});
      final corrections = await CorrectionsDeLaCarte.ouvrir();
      await corrections.enregistrer('morgon|foillard|2022', AxesDuPalais.boise, 7.5);
      await corrections.enregistrer('morgon|foillard|2022', AxesDuPalais.corps, 12);
      expect(corrections.lire()['morgon|foillard|2022'], {AxesDuPalais.boise: 7.5, AxesDuPalais.corps: 10.0});
      await corrections.enregistrer('morgon|foillard|2022', AxesDuPalais.boise, null);
      await corrections.enregistrer('morgon|foillard|2022', AxesDuPalais.corps, null);
      expect(corrections.lire(), isEmpty);
    });
  });

  group('Ce que la carte propose de goûter', () {
    // On aime les vins légers sans bois (A, B), pas les puissants boisés (C, D).
    final carte = {
      AxesDuPalais.corps: _axe(AxesDuPalais.corps, 3.5, [('A', 3, 9), ('B', 3.5, 8.5), ('C', 7, 4), ('D', 6.5, 4.5)]),
      AxesDuPalais.boise: _axe(AxesDuPalais.boise, 2, [('A', 2, 9), ('B', 2.5, 8.5), ('C', 8, 4), ('D', 7.5, 4.5)]),
    };

    test('ce qui plaira et ne ressemble à rien de goûté ; jamais ce qui a déplu, ni un vin déjà bu', () {
      final props = ExplorationDeLaCarte.proposer(carte, famille: FamillesDeVins.rouge, candidats: [
        _candidat('Jumeau de A', 3, 2),
        _candidat('Léger sans bois du tout', 4.5, 0.3),
        _candidat('Puissant boisé', 7, 8),
        _candidat('vin A', 5, 0.5),
      ], dejaGoutes: {'vin A'});
      final noms = [for (final p in props) p.nom];
      expect(noms, contains('Léger sans bois du tout'));
      expect(noms, isNot(contains('Jumeau de A')), reason: 'rien de neuf');
      expect(noms, isNot(contains('Puissant boisé')), reason: 'ce qui a déplu');
      expect(noms, isNot(contains('vin A')), reason: 'déjà goûté');
      final leger = props.firstWhere((p) => p.nom == 'Léger sans bois du tout');
      expect(leger.raison, startsWith('Il devrait vous plaire, et ne ressemble à aucun de vos vins : '));
    });

    test('uniquement les vins de la cave (jusqu\'à 3), jamais de vins hors cave, et un par appellation', () {
      final props = ExplorationDeLaCarte.proposer(carte, famille: FamillesDeVins.rouge, candidats: [
        _candidat('Gattinara inconnu', 4.5, 0.2, enCave: false, groupe: 'Gattinara'),
        _candidat('Bairrada inconnu', 4.4, 0.2, enCave: false, groupe: 'Bairrada'),
        _candidat('Gamay de Loire', 4.5, 0.3, enCave: true, groupe: 'Touraine'),
        _candidat('Autre Touraine', 4.6, 0.4, enCave: true, groupe: 'Touraine'),
        _candidat('Ma bouteille', 4.2, 0.5, enCave: true, groupe: 'Anjou'),
        _candidat('Troisième cave', 4.3, 0.4, enCave: true, groupe: 'Saumur'),
      ]);
      expect(props, hasLength(3));
      expect(props.every((p) => p.enCave), isTrue, reason: 'aucun vin hors cave');
      expect(props.map((p) => p.nom), isNot(contains('Gattinara inconnu')));
      expect(props.map((p) => p.nom), isNot(contains('Bairrada inconnu')));
      expect(props.where((p) => p.nom == 'Gamay de Loire' || p.nom == 'Autre Touraine'), hasLength(1),
          reason: 'une seule Touraine');
    });

    test('le détail évite de répéter le nom du vin dans le producteur ou l\'appellation', () {
      final mayne = ExplorationDeLaCarte.candidat(const Wine(
        id: 'w1',
        name: 'Château Mayne Laborie',
        producer: 'Château Mayne Laborie (Philippe Lhermite)',
        type: 'red',
        country: 'France',
        region: 'Bordeaux',
        appellation: 'Bordeaux',
      ));
      expect(mayne.detail, 'Bordeaux');

      final polRoger = ExplorationDeLaCarte.candidat(const Wine(
        id: 'w2',
        name: 'Brut Réserve',
        producer: 'Champagne Pol Roger',
        type: 'sparkling',
        country: 'France',
        region: 'Champagne',
        appellation: 'Champagne',
      ));
      expect(polRoger.detail, 'Champagne Pol Roger');

      final homonyme = ExplorationDeLaCarte.candidat(const Wine(
        id: 'w3',
        name: 'Les Clos',
        producer: 'Les Clostres',
        type: 'white',
        country: 'France',
        region: 'Bourgogne',
        appellation: 'Chablis',
      ));
      expect(homonyme.detail, 'Les Clostres · Chablis');
    });

    test('sans vin goûté, rien à proposer', () {
      expect(ExplorationDeLaCarte.proposer({}, famille: FamillesDeVins.rouge, candidats: [_candidat('X', 4, 1)]), isEmpty);
    });
  });

  group('Là où deux palais se retrouvent', () {
    PalaisDeFamille palais(Map<String, List<Plage>> zones, {double boise = 3}) => PalaisDeFamille(
          famille: FamillesDeVins.rouge,
          valeurs: {AxesDuPalais.boise: boise, AxesDuPalais.corps: 5},
          confiance: const {AxesDuPalais.boise: 1},
          connus: const {AxesDuPalais.boise},
          zones: zones,
        );
    CourbeDeGout courbe(Map<String, List<Plage>> zones, {double boise = 3}) =>
        CourbeDeGout.depuisLePalais(palais(zones, boise: boise), AxesDuPalais.boise);

    test('les plages communes, ou chacun les siennes', () {
      final moi = courbe({AxesDuPalais.boise: [(1, 4), (7, 9)]});
      final anna = courbe({AxesDuPalais.boise: [(3, 5)]});
      final commun = TerrainCommun.entre(moi, anna);
      expect(commun, hasLength(1));
      expect(commun.single.$1, closeTo(3, 0.3));
      expect(commun.single.$2, closeTo(4, 0.3));
      expect(TerrainCommun.phrase(moi, anna, 'Anna'), 'Boisé : 3–4 pour vous deux');
      final julien = courbe({AxesDuPalais.boise: [(6.5, 9)]});
      expect(TerrainCommun.phrase(anna, julien, 'Julien', nomDuPremier: 'Anna'), startsWith('Boisé : Anna 3–5, Julien '));
    });

    test('le texte dit la zone dorée : là où la plus basse des deux courbes passe la moitié', () {
      final moi = courbe(const {}, boise: 2), anna = courbe(const {}, boise: 4);
      final dore = CourbeDeGout.communes([moi, anna]);
      for (final (a, b) in TerrainCommun.entre(moi, anna)) {
        for (var x = a; x <= b; x += AxeDeLaCarte.pas) {
          expect(dore[(x / AxeDeLaCarte.pas).round()], greaterThanOrEqualTo(0.5), reason: 'à $x');
        }
      }
      expect(TerrainCommun.entre(moi, anna), isNotEmpty);
    });
  });

  group('Ce que l\'étiquette dit de l\'élevage', () {
    test('les mentions, dans chaque langue', () {
      expect(ProfilDuVinDeCave.mentionDElevage(_vin('Rioja Gran Reserva', pays: 'Espagne')), (7.5, null));
      expect(ProfilDuVinDeCave.mentionDElevage(_vin('Chianti Classico Riserva', pays: 'Italie')), (5.5, null));
      expect(ProfilDuVinDeCave.mentionDElevage(_vin('Cuvée élevée en fût de chêne')), (6.5, null));
      expect(ProfilDuVinDeCave.mentionDElevage(_vin('Chardonnay non boisé', type: 'white')), (null, 1.5));
      // Une Riserva hors d'Italie, un Reserva hors d'Espagne ne disent rien du bois.
      expect(ProfilDuVinDeCave.mentionDElevage(_vin('Riserva du patron')), (null, null));
    });

    test('le profil du vin les suit', () {
      final gran = ProfilDuVin.deLaCave(_vin('Gran Reserva', pays: 'Espagne', region: 'Castille'));
      expect(gran.sur10(AxesDuPalais.boise), greaterThanOrEqualTo(7.5));
      final inox = ProfilDuVin.deLaCave(_vin('Bordeaux Supérieur non boisé', region: 'Bordeaux'));
      expect(inox.sur10(AxesDuPalais.boise), lessThanOrEqualTo(1.5));
    });

    test('l\'élevage connu ou non : ce qui décide de la question du bois', () {
      expect(ProfilDuVinDeCave.elevageConnu(_vin('Rosy', type: 'rose', region: 'Piedmont')), isTrue, reason: 'un rosé');
      expect(ProfilDuVinDeCave.elevageConnu(_vin('Château Noaillac', region: 'Bordeaux', appellation: 'Médoc')), isTrue);
      expect(ProfilDuVinDeCave.elevageConnu(_vin('Rubi Cerasus', region: 'Provence', appellation: 'Vin de France')), isFalse);
    });
  });

  group('Le bois senti au questionnaire', () {
    test('il part avec la dégustation, et se retire', () {
      final r = ReponsesDuConvive()..decrire('oak', 0.78);
      final vin = QuestionnaireDuVin('red');
      expect(r.resultat(profileId: 'moi', profileName: 'Moi', vin: vin, express: true).oak, 0.78);
      r.oublier('oak');
      expect(r.resultat(profileId: 'moi', profileName: 'Moi', vin: vin, express: true).oak, isNull);
    });

    test('il se garde avec le résultat', () {
      final r = (ReponsesDuConvive()..decrire('oak', 0.45))
          .resultat(profileId: 'moi', profileName: 'Moi', vin: QuestionnaireDuVin('red'), express: false);
      expect(TastingQuestionnaireResult.fromJson(r.toJson()).oak, 0.45);
    });
  });

  testWidgets('toucher un vin dans le détail d\'un axe pour le placer soi-même', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final axe = _axe(AxesDuPalais.boise, 3, [('morgon|foillard|2022', 3.5, 9)]);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => DetailDeLAxeSheet.show(context, axe, Colors.red),
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('vin morgon|foillard|2022'));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    // Tout à droite : boisé à 10.
    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Placer'));
    await tester.pumpAndSettle();
    expect((await CorrectionsDeLaCarte.ouvrir()).lire()['morgon|foillard|2022']?[AxesDuPalais.boise], 10.0);
    expect(find.textContaining('Placé à 10'), findsOneWidget);
  });

  testWidgets('en anglais, la carte des préférences traduit aversions/régions et déduplique la Loire', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Langue.code = 'en';
    addTearDown(() => Langue.code = 'fr');
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await TasteProfileService().saveProfiles([
      const TasteProfile(
        id: 'moi',
        name: 'Moi',
        isPrimary: true,
        favoriteTypes: ['Rouge'],
        favoriteRegions: ['Val de Loire', 'Vallée de la Loire', 'Bordeaux'],
        dislikedCharacteristics: ['Vins trop légers / dilués', 'Manque de fruit'],
      ),
    ]);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: [Locale('fr'), Locale('en')],
          home: Scaffold(body: TasteProfileRadarScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your preferences'), findsOneWidget);
    expect(find.text('Preferences of Moi'), findsNothing);
    expect(find.text('Loire Valley'), findsOneWidget);
    expect(find.text('Vallée de la Loire'), findsNothing);
    expect(find.text('Avoids: Wines too light / watery, Lacks fruit'), findsOneWidget);
  });
}
