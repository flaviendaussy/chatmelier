// Flavien, 28/12 : « c'était un rosé. tu peux me modifier ça ? ». Une bouteille bue n'a plus de fiche à corriger :
// la couleur se corrige depuis le journal, et le palais suit.

import 'dart:convert';

import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_evidence.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/data/correction_de_couleur.dart';
import 'package:chatmelier/features/journal/domain/signaux_de_degustation.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/domain/tasting_questionnaire_result.dart';
import 'package:chatmelier/features/journal/presentation/corriger_la_couleur_sheet.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/features/journal/presentation/tasting_entry_detail_screen.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:chatmelier/features/offline/domain/offline_action.dart';
import 'package:chatmelier/features/offline/presentation/sync_provider.dart';
import 'package:chatmelier/shared/providers/supabase_provider.dart';
import 'package:chatmelier/shared/widgets/wine_type_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _rouge = Wine(
  id: 'w1',
  name: 'Bandol',
  producer: 'Domaine Tempier',
  type: 'red',
  country: 'France',
  region: 'Provence',
  vintage: 2021,
  drinkStart: 2025,
  peakStart: 2028,
  peakEnd: 2036,
  drinkEnd: 2042,
  grapes: [Grape(name: 'Mourvèdre', pct: 90)],
);

TastingQuestionnaireResult _dit(String id, String nom) => TastingQuestionnaireResult(
      emojiImpression: 3,
      noteOutOf10: 8,
      perceivedAromas: const {'peche'},
      aromaIntensity: 0.5,
      acidity: null,
      body: null,
      length: 0.5,
      wouldBuyAgain: 'yes',
      idealMoment: '',
      whatLikedMost: const {},
      whatDislikedMost: const {},
      jugements: const {'tannin': 'trop', 'body': 'trop'},
      isExpressMode: true,
      profileId: id,
      profileName: nom,
    );

TastingEntry _entree({String type = 'red', Map<String, dynamic>? signaux, double? note = 8, String? defaut}) => TastingEntry(
      id: 't1',
      wineId: 'w1',
      wineName: 'Bandol',
      producer: 'Domaine Tempier',
      vintage: 2021,
      region: 'Provence',
      country: 'France',
      wineType: type,
      rating: note,
      ratingScale: 10,
      fault: defaut,
      sensorySignals: signaux,
      consumedAt: DateTime(2026, 12, 28),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('le palais', () {
    test('rouge corrigé en blanc : rien ne reste chez les rouges, ce qui a été dit passe aux blancs', () async {
      final s = TasteProfileService();
      final moi = await s.getPrimaryProfile();
      await s.applyQuestionnaireResult(result: _dit(moi.id, moi.name), vin: _rouge, tastingId: 't1');
      final avant = await s.getPrimaryProfile();
      expect(avant.valeurPropre('rouge', 'tannin'), isNotNull);

      await s.corrigerLaCouleur(
        tastingId: 't1',
        avant: _rouge,
        vin: _rouge.copyWith(type: 'white'),
        note: 8,
        signaux: SignauxDeDegustation.depuisQuestionnaire(_dit(moi.id, moi.name)),
      );
      final apres = await s.getPrimaryProfile();
      expect(apres.palais['rouge'] ?? const {}, moi.palais['rouge'] ?? const {}, reason: 'les rouges reviennent à avant');
      expect(apres.valeurPropre('blanc', 'body'), isNotNull, reason: '« trop puissant » se dit maintenant d\'un blanc');
      expect(apres.observationsSur('blanc', 'body'), moi.observationsSur('blanc', 'body') + 1);
      expect(apres.questionnairesCompleted, avant.questionnairesCompleted, reason: 'la même dégustation');
      final traces = (await TasteEvidenceLedger.ouvrir()).pourDegustation('t1', profil: moi.id);
      expect(traces.where((e) => e.cible.startsWith('axe:rouge')), isEmpty);
      expect(traces.where((e) => e.cible == 'axe:blanc:body' && e.compte), hasLength(1));
      expect(traces.where((e) => e.cible.contains('tannin')), isEmpty, reason: 'un blanc n\'apprend pas les tanins');
    });

    test('blanc corrigé en rosé : même famille, ce qui a été dit reste, une seule fois', () async {
      final s = TasteProfileService();
      final moi = await s.getPrimaryProfile();
      final blanc = _rouge.copyWith(type: 'white');
      await s.applyQuestionnaireResult(result: _dit(moi.id, moi.name), vin: blanc, tastingId: 't1');
      final avant = await s.getPrimaryProfile();
      await s.corrigerLaCouleur(tastingId: 't1', avant: blanc, vin: _rouge.copyWith(type: 'rosé'), note: 8);
      final apres = await s.getPrimaryProfile();
      expect(apres.valeurPropre('blanc', 'body'), avant.valeurPropre('blanc', 'body'));
      expect(apres.observationsSur('blanc', 'body'), avant.observationsSur('blanc', 'body'));
      expect(apres.questionnairesCompleted, avant.questionnairesCompleted);
    });
  });

  test('ce que la personne a dit se relit tel qu\'il a été écrit', () {
    final ecrit = SignauxDeDegustation.depuisQuestionnaire(_dit('p', 'Moi'));
    final relu = SignauxDeDegustation.versQuestionnaire(ecrit, note: 8, profileId: 'p', profileName: 'Moi')!;
    expect(SignauxDeDegustation.depuisQuestionnaire(relu), ecrit);
    expect(SignauxDeDegustation.versQuestionnaire(null, note: 8, profileId: 'p', profileName: 'Moi'), isNull);
  });

  test('un whisky n\'a pas de couleur à corriger ; un vin sans couleur, si', () {
    expect(CorrigerLaCouleurSheet.concerne('whisky'), isFalse);
    expect(CorrigerLaCouleurSheet.concerne('white'), isTrue);
    expect(CorrigerLaCouleurSheet.concerne('dessert'), isTrue);
    expect(CorrigerLaCouleurSheet.concerne(null), isTrue);
  });

  group('la fiche, le téléphone et la file', () {
    late List<http.Request> demandes;
    late SupabaseClient client;

    Future<ProviderContainer> conteneur() async {
      demandes = [];
      client = SupabaseClient('https://t.supabase.co', 'c',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((r) async {
            demandes.add(r);
            return http.Response(r.method == 'GET' ? '[]' : '', r.method == 'GET' ? 200 : 204,
                headers: {'content-type': 'application/json'}, request: r);
          }));
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        supabaseProvider.overrideWithValue(client),
        offlineStorageServiceProvider.overrideWithValue(OfflineStorageService(prefs)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    Map<String, dynamic> corps(String table) =>
        jsonDecode(demandes.lastWhere((r) => r.method == 'PATCH' && r.url.path.endsWith('/$table')).body) as Map<String, dynamic>;

    test('la fiche du vin change de couleur, et la garde calculée pour l\'autre couleur avec', () async {
      final c = await conteneur();
      final horsLigne = c.read(offlineStorageServiceProvider);
      await horsLigne.saveCachedTastings([
        {
          'id': 't1',
          'wines': {'name': 'Bandol', 'wine_type': 'red'},
        },
      ]);
      final vin = await CorrectionDeCouleur.appliquer(c, entree: _entree(), fiche: _rouge, type: 'rosé', note: 8);

      final fiche = corps('wines');
      expect(fiche['wine_type'], 'rosé');
      expect(fiche['user_overrides'], contains('wine_type'), reason: 'une vérification en ligne ne la remettra pas en rouge');
      expect(fiche['ideal_drinking_end'], lessThan(2042), reason: 'un rosé ne se garde pas comme un Bandol rouge');
      expect(vin.type, 'rosé');
      expect(vin.drinkEnd, fiche['ideal_drinking_end']);
      expect((horsLigne.getCachedTastings().single['wines'] as Map)['wine_type'], 'rosé');
      expect(TastingEntry.fromJson(horsLigne.getCachedTastings().single).wineType, 'rosé');
      expect((corps('tasting_log')['wine_vector_snapshot'] as Map)['famille'], 'blanc');
    });

    test('une garde écrite par la personne reste la sienne', () async {
      final c = await conteneur();
      await CorrectionDeCouleur.appliquer(c,
          entree: _entree(), fiche: _rouge.copyWith(userOverrides: ['ideal_drinking_end']), type: 'white', note: 8);
      final fiche = corps('wines');
      expect(fiche.containsKey('ideal_drinking_end'), isFalse);
      expect(fiche['user_overrides'], containsAll(['ideal_drinking_end', 'wine_type']));
    });

    test('bue sans réseau : la file crée le vin à la bonne couleur', () async {
      final c = await conteneur();
      final horsLigne = c.read(offlineStorageServiceProvider);
      await horsLigne.queueAction(OfflineAction(
          id: 't1', type: OfflineActionType.consumeBottle, data: const {'tasting_id': 't1', 'wine_type': 'red', 'rating': 8}));
      await CorrectionDeCouleur.appliquer(c, entree: _entree(), type: 'white', note: 8);
      final action = horsLigne.getQueue().firstWhere((a) => a.id == 't1');
      expect(action.data['wine_type'], 'white');
      expect((action.data['wine_vector_snapshot'] as Map)['famille'], 'blanc');
    });

    test('un vin bouchonné change de couleur sans rien apprendre au palais', () async {
      final c = await conteneur();
      final avant = await c.read(tasteProfileServiceProvider).getPrimaryProfile();
      await CorrectionDeCouleur.appliquer(c, entree: _entree(defaut: 'bouchon'), fiche: _rouge, type: 'white', note: 3);
      final apres = await c.read(tasteProfileServiceProvider).getPrimaryProfile();
      expect(corps('wines')['wine_type'], 'white');
      expect(apres.toJson()['palais'], avant.toJson()['palais']);
    });

    testWidgets('depuis la fiche de la dégustation : menu, Rosé, et l\'écran suit', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      // Large : la police des essais est bien plus large que la vraie.
      tester.view.devicePixelRatio = 1.2;
      addTearDown(tester.view.reset);
      final c = await conteneur();
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(home: TastingEntryDetailScreen(entry: _entree(type: 'white'))),
      ));
      await tester.pump(const Duration(seconds: 5));
      expect(tester.widget<WineTypeBadge>(find.byType(WineTypeBadge).first).type, 'white');

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Corriger la couleur'));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('corriger-couleur-white'))).selected, isTrue);
      await tester.tap(find.byKey(const ValueKey('corriger-couleur-rose')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<WineTypeBadge>(find.byType(WineTypeBadge).first).type, 'rosé');
      expect(corps('wines')['wine_type'], 'rosé');
      expect(find.text('Couleur corrigée : rosé.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(c.read(tastingLogProvider), isNotNull);
    });
  });
}
