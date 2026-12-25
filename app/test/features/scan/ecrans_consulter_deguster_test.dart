import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/bandeau_a_noter.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/features/scan/data/historique_consultations.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:chatmelier/features/scan/presentation/consultation_vin_screen.dart';
import 'package:chatmelier/features/scan/presentation/degustation_differee_screen.dart';
import 'package:chatmelier/features/scan/presentation/magasin_de_la_consultation.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/providers/supabase_provider.dart';
import 'package:chatmelier/shared/services/nearby_places_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Les écrans Consulter et Déguster (05/12), sans réseau : une fiche déjà lue, la cave et le journal en mémoire.
void main() {
  late SupabaseClient client;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = SupabaseClient('https://test.supabase.co', 'cle-publique-de-test',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
  });

  const gigondas = ScanResult(
    name: 'Gigondas',
    producer: 'Domaine Santa Duc',
    vintage: 2019,
    wineType: 'red',
    country: 'France',
    region: 'Vallée du Rhône',
    appellation: 'Gigondas',
    grapes: [Grape(name: 'Grenache'), Grape(name: 'Syrah')],
    summary: 'Un Gigondas dense, garrigue et fruits noirs.',
    foodPairings: ['agneau', 'daube'],
  );

  Bottle bouteille(int quantite) => Bottle(
        id: 'b1',
        cellarId: 'c1',
        wineId: 'w1',
        addedBy: 'moi',
        ownerId: 'moi',
        createdAt: DateTime(2026, 1, 1),
        quantity: quantite,
        wine: const Wine(id: 'w1', name: 'Gigondas', producer: 'Santa Duc', vintage: 2019, type: 'red', country: 'France', region: 'Rhône'),
      );

  Future<void> monter(WidgetTester tester, Widget ecran, {int enCave = 0, List<TastingEntry> journal = const []}) async {
    tester.view.physicalSize = const Size(390 * 3, 1700 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        supabaseProvider.overrideWithValue(client),
        tasteProfilesListProvider.overrideWith((ref) async => <TasteProfile>[]),
        bottlesProvider.overrideWith((ref, id) async => enCave == 0 ? const <Bottle>[] : [bouteille(enCave)]),
        // Pas de GPS ni de réseau en essai : aucun magasin alentour (07/12).
        nearbyPlacesServiceProvider.overrideWithValue(_PasDeLieux()),
        bouteillesDeMesCavesProvider.overrideWith((ref) async => enCave == 0 ? const <Bottle>[] : [bouteille(enCave)]),
        mesDegustationsProvider.overrideWith((ref) async => journal),
        currentCellarIdProvider.overrideWith((ref) => _Cave('c1')),
      ],
      child: MaterialApp(home: ecran),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('Consulter : zéro formulaire, verdict, déjà en cave, déjà goûté, garde, sorties ; gardé dans l\'historique',
      (tester) async {
    await monter(
      tester,
      const ConsultationVinScreen(initialScanResult: gigondas),
      enCave: 2,
      journal: [
        TastingEntry(
            id: 't1', wineId: 'w1', userId: null, wineName: 'Gigondas', producer: 'Santa Duc', vintage: 2019, rating: 8, consumedAt: DateTime(2026, 6, 14)),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsNothing, reason: 'une fiche à lire, pas un formulaire');
    expect(find.text('Gigondas'), findsWidgets);
    expect(find.byKey(const ValueKey('consulter-dessiner-palais')), findsOneWidget, reason: 'palais vide : l\'invitation');
    expect(find.textContaining('Déjà dans votre cave (×2)'), findsOneWidget);
    expect(find.textContaining('Déjà goûté le 14/06/2026 — 8/10'), findsOneWidget);
    expect(find.text('Un Gigondas dense, garrigue et fruits noirs.'), findsOneWidget);
    for (final cle in ['consulter-deguster', 'consulter-ajouter', 'consulter-autre', 'consulter-sommelier']) {
      expect(find.byKey(ValueKey(cle)), findsOneWidget);
    }
    final h = HistoriqueConsultations(await SharedPreferences.getInstance());
    expect(h.lire().single.vin.name, 'Gigondas');
  });

  testWidgets('Consulter un vin cherché par son nom (24/12) : son année se précise, pas de magasin, et on revient chercher',
      (tester) async {
    const chablis = ScanResult(name: 'Chablis', wineType: 'white', country: 'France', region: 'Bourgogne', appellation: 'Chablis');
    await monter(tester, const ConsultationVinScreen(initialScanResult: chablis, depuisLaRecherche: true));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('corriger-millesime')), findsOneWidget);
    expect(find.byKey(const ValueKey('preciser-le-millesime')), findsOneWidget);
    expect(find.byKey(const ValueKey('millesime-inconnu')), findsOneWidget, reason: 'sa garde habituelle, comptée depuis la vendange');
    expect(find.textContaining('chef de cave'), findsNothing, reason: 'un Chablis tranquille n\'est pas un champagne d\'assemblage');
    expect(find.byType(MagasinDeLaConsultation), findsNothing);
    expect(find.byKey(const ValueKey('consulter-chercher')), findsOneWidget);
    expect(find.byKey(const ValueKey('consulter-autre')), findsNothing);
  });

  testWidgets('Déguster : une bouteille en cave propose de la sortir ou non ; le rappel par défaut est choisi', (tester) async {
    await monter(tester, const DegustationDiffereeScreen(initialScanResult: gigondas), enCave: 3);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('sortir-de-la-cave')), findsOneWidget);
    expect(find.byKey(const ValueKey('hors-de-la-cave')), findsOneWidget);
    expect(find.textContaining('Il en reste 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('deguster-dehors')), findsNothing);
    final retenir = tester.widget<FilledButton>(find.byKey(const ValueKey('retenir-pour-plus-tard')));
    expect(retenir.onPressed, isNotNull, reason: 'le nom est là : « Retenir » est actif sans attendre la description');
    final choisis = [
      for (final c in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)))
        if (c.selected && c.key is ValueKey<String> && (c.key! as ValueKey<String>).value.startsWith('rappel-')) c.key,
    ];
    expect(choisis.length, 1);
  });

  for (final echelle in [1.0, 1.3]) {
    testWidgets('« À noter » : un nom sur deux lignes tient à ×$echelle', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(echelle)),
            child: Scaffold(
              body: BandeauANoter(aNoter: [
                TastingEntry(
                  id: 't1',
                  wineId: 'w1',
                  wineName: 'Château Pichon Longueville Comtesse de Lalande, Réserve de la Comtesse',
                  vintage: 2016,
                  locationName: 'Le Vagabond, rue des Martyrs',
                  consumedAt: DateTime(2026, 12, 4),
                ),
              ]),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'aucun débordement');
      expect(find.byKey(const ValueKey('noter-t1')), findsOneWidget);
    });
  }

  testWidgets('Déguster sans photo : la saisie manuelle, « Dehors » par défaut, « Retenir » attend un nom', (tester) async {
    await monter(tester, const DegustationDiffereeScreen());
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('deguster-dehors')), findsOneWidget);
    expect(find.byKey(const ValueKey('sortir-de-la-cave')), findsNothing);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('retenir-pour-plus-tard'))).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('deguster-nom')), 'Brouilly');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('retenir-pour-plus-tard'))).onPressed, isNotNull);
    expect(find.text('Rouge'), findsOneWidget, reason: 'la couleur se choisit en saisie manuelle');
  });
}

class _PasDeLieux extends Fake implements NearbyPlacesService {
  @override
  Future<List<NearbyPlace>> getNearbyPlaces({double? latitude, double? longitude, int maxResults = 12}) async => const [];
}

class _Cave extends StateNotifier<String?> implements CurrentCellarNotifier {
  _Cave(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
