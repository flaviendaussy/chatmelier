import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/data/degustation_rapide.dart';
import 'package:chatmelier/features/journal/domain/questionnaire_de_degustation.dart';
import 'package:chatmelier/features/offline/domain/offline_action.dart';
import 'package:chatmelier/features/journal/domain/tasting_questionnaire_result.dart';
import 'package:chatmelier/features/offline/data/offline_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Ce qu'on garde d'un vin bu dehors (V2.3 · E2) : le service commun à « Déguster
/// ailleurs » et à la fin de soirée d'une table. Sans session ni réseau ici : la
/// dégustation doit partir dans la file, s'afficher tout de suite, et apprendre au palais.
class _Palais extends Fake implements TasteProfileService {
  final appris = <String>[];
  final corriges = <String>[];
  final vinsAppris = <Wine>[];
  final parQuestionnaire = <String>[];
  final vinsQuestionnaire = <Wine?>[];
  final cepagesQuestionnaire = <List<String>?>[];
  TasteProfile profilPrincipal = const TasteProfile(id: 'moi', name: 'Moi', isPrimary: true);

  @override
  Future<TasteProfile> getPrimaryProfile() async => profilPrincipal;

  @override
  Future<TasteProfile> addOrGetProfileByName(String name) async => TasteProfile(id: name.toLowerCase(), name: name);

  @override
  Future<void> recordTastingExperience({
    required String nameOrId,
    required Wine wine,
    required double rating,
    bool hadFault = false,
    String? tastingId,
    bool correction = false,
    Set<String> sansCibles = const {},
  }) async {
    appris.add('$nameOrId:${wine.name}:$rating');
    vinsAppris.add(wine);
  }

  @override
  Future<void> corrigerLaNote({required String tastingId, required Wine vin, required double note}) async =>
      corriges.add('$tastingId:${vin.name}:$note');

  @override
  Future<void> applyQuestionnaireResult({
    required TastingQuestionnaireResult result,
    String? wineRegion,
    List<String>? wineGrapes,
    String? wineType,
    String? tastingId,
    String? wineName,
    Wine? vin,
    DateTime? le,
  }) async {
    parQuestionnaire.add('${result.profileId}:${result.mouthfeelTexture}');
    vinsQuestionnaire.add(vin);
    cepagesQuestionnaire.add(wineGrapes);
  }
}

void main() {
  late OfflineStorageService horsLigne;
  late _Palais palais;
  late DegustationRapide service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    horsLigne = OfflineStorageService(await SharedPreferences.getInstance());
    palais = _Palais();
    // Un client sans session : aucune requête ne part.
    service = DegustationRapide(SupabaseClient('http://localhost:1', 'cle-de-test'), horsLigne, palais);
  });

  test('sans réseau : la file, le cache marqué en attente, et le palais', () async {
    final r = await service.enregistrer(const VinBuDehors(
      nom: 'Morgon',
      producteur: 'Marcel Lapierre',
      millesime: 2022,
      couleur: 'red',
      note: 8,
      lieu: 'The Kitchin',
      convives: ['Caro'],
    ));

    expect(r.enLigne, isFalse);
    final file = horsLigne.getQueue();
    expect(file.single.id, r.id);
    expect(file.single.data['is_external'], isTrue);
    expect(file.single.data['location_name'], 'The Kitchin');

    final cache = horsLigne.getCachedTastings().single;
    expect(cache[OfflineStorageService.pendingSyncKey], isTrue);
    expect((cache['wines'] as Map)['name'], 'Morgon');

    expect(palais.appris, ['moi:Morgon:8.0'],
        reason: 'un convive qui n\'a pas répondu lui-même ne doit jamais être contaminé par la note de l\'hôte');
  });

  test('la fiche complète (cépages, appellation, élevage, alcool, garde) est transmise à _apprendre et snapshotée', () async {
    palais.profilPrincipal = const TasteProfile(
      id: 'moi',
      name: 'Moi',
      isPrimary: true,
      favoriteTypes: ['Rouge'],
      favoriteRegions: ['Bourgogne'],
      favoriteGrapes: ['Pinot Noir'],
    );
    await service.enregistrer(const VinBuDehors(
      nom: 'Gevrey-Chambertin',
      producteur: 'Domaine Armand Rousseau',
      millesime: 2020,
      region: 'Bourgogne',
      pays: 'France',
      couleur: 'red',
      appellation: 'Gevrey-Chambertin',
      elevageType: 'barrique',
      elevageMois: 18,
      alcool: 13.5,
      debutGarde: 2025,
      finGarde: 2038,
      grapes: [Grape(name: 'Pinot Noir', pct: 100)],
      note: 9.0,
      texture: 'silky_lacy',
      convives: ['Caro', 'Dimitri'],
    ));

    expect(palais.parQuestionnaire, ['moi:silky_lacy']);
    expect(palais.cepagesQuestionnaire.single, ['Pinot Noir']);
    final vin = palais.vinsQuestionnaire.single!;
    expect(vin.appellation, 'Gevrey-Chambertin');
    expect(vin.elevageType, 'barrique');
    expect(vin.elevageMois, 18);
    expect(vin.alcoholPct, 13.5);
    expect(vin.drinkStart, 2025);
    expect(vin.drinkEnd, 2038);
    expect(vin.grapes.single.name, 'Pinot Noir');

    final action = horsLigne.getQueue().single;
    expect(action.data['sensory_signals'], isA<Map>());
    expect((action.data['sensory_signals'] as Map)['texture'], 'silky_lacy');
    expect(action.data['predicted_match_score'], isA<num>());
    expect(action.data['wine_vector_snapshot'], isA<Map>());
    expect((action.data['wine_vector_snapshot'] as Map)['famille'], 'rouge');
  });

  test('avec une gorgée, le palais apprend par le chemin du questionnaire', () async {
    await service.enregistrer(const VinBuDehors(nom: 'Chablis', couleur: 'white', note: 7, texture: 'crisp_salivating'));
    expect(palais.parQuestionnaire, ['moi:crisp_salivating']);
    expect(palais.appris, isEmpty, reason: 'jamais les deux chemins : le compteur doublerait');
  });

  test('changer sa note corrige la même dégustation : une seule au journal, et le palais la réapprend (31/12)', () async {
    const verre = VinBuDehors(nom: 'Morgon', producteur: 'Foillard', couleur: 'red', note: 8, lieu: 'Le Bar à Vins');
    final id = (await service.enregistrer(verre)).id;
    await service.renoter(
        id, const VinBuDehors(nom: 'Morgon', producteur: 'Foillard', couleur: 'red', note: 5.5, lieu: 'Le Bar à Vins', racheter: 'no'));

    expect(horsLigne.getCachedTastings().single['rating'], 5.5);
    final file = horsLigne.getQueue().single;
    expect((file.data['rating'], file.data['wine_name']), (5.5, 'Morgon'), reason: 'la ligne qui attend le réseau prend la nouvelle note');
    expect(file.data['sensory_signals'], isNotNull, reason: '« vous en reprendriez ? », répondu cette fois');
    expect(palais.appris, ['moi:Morgon:8.0']);
    expect(palais.corriges, ['$id:Morgon:5.5']);
  });

  test('sans note, rien n\'est appris : on n\'invente pas un avis', () async {
    await service.enregistrer(const VinBuDehors(nom: 'Bandol', texture: 'silky'));
    expect(palais.appris, isEmpty);
    expect(palais.parQuestionnaire, isEmpty);
    expect(horsLigne.getCachedTastings(), hasLength(1), reason: 'la dégustation est gardée quand même');
  });

  group('la note arrive après la ligne (22/10 : vingt et une dégustations « Non noté »)', () {
    TastingQuestionnaireResult resultat(double note, {Set<String> aromes = const {}}) => TastingQuestionnaireResult(
          noteOutOf10: note,
          perceivedAromas: aromes,
          aromaIntensity: 0.5,
          length: 0.5,
          wouldBuyAgain: 'maybe',
          idealMoment: '',
          whatLikedMost: const {},
          whatDislikedMost: const {},
          profileId: 'moi',
          profileName: 'Moi',
        );

    test('le complément : la note, les arômes à la suite des notes déjà écrites', () {
      final c = complementDuJournal(resultat: resultat(8.5, aromes: {'agrumes'}), notesDeja: 'Au verre, au comptoir');
      expect(c['rating'], 8.5);
      expect(c['rating_scale'], 10);
      expect(c.containsKey('fault'), isFalse);
      expect(c['tasting_notes'], startsWith('Au verre, au comptoir\n'));
    });

    test('une bouteille défectueuse : le défaut, et pas de note (le Bio Tinto oxydé)', () {
      final c = complementDuJournal(resultat: resultat(1.0), defaut: 'oxidation');
      expect(c['fault'], 'oxidation');
      expect(c['rating'], isNull);
    });

    test('la ligne attend encore le réseau : la note entre dans la même action', () async {
      final r = await service.enregistrer(const VinBuDehors(nom: 'Ungrafted - Muscat', couleur: 'white', lieu: 'Vagabond'));
      await service.completer(r.id, complementDuJournal(resultat: resultat(9.5)));
      final file = horsLigne.getQueue();
      expect(file, hasLength(1), reason: 'une mise à jour partie avant la ligne ne trouverait rien');
      expect(file.single.data['rating'], 9.5);
      expect(file.single.data['location_name'], 'Vagabond');
      expect(horsLigne.getCachedTastings().single['rating'], 9.5, reason: 'le journal affiche la note tout de suite');
    });

    test('la ligne est partie mais le réseau manque pour la note : une action de mise à jour', () async {
      await horsLigne.addCachedTasting({'id': 'deja-en-ligne', 'rating': null});
      await service.completer('deja-en-ligne', complementDuJournal(resultat: resultat(7.0)));
      final action = horsLigne.getQueue().single;
      expect(action.type, OfflineActionType.updateTasting);
      expect(action.data['tasting_id'], 'deja-en-ligne');
      expect(action.data['rating'], 7.0);
      expect(horsLigne.getCachedTastings().single['rating'], 7.0);
    });
  });
}
