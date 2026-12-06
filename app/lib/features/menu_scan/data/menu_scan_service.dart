import 'dart:async';
import '../../auth/domain/description_du_palais.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../config/constants.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/accord_ia.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/ai_cost_tracker_service.dart';
import '../../auth/domain/taste_profile.dart';
import '../../scan/data/label_image_optimizer.dart';
import '../domain/menu_flagging_engine.dart';
import '../domain/menu_wine.dart';
import 'wine_knowledge_cache_service.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/services/envoi_par_lots.dart';

final menuScanServiceProvider = Provider<MenuScanService>((ref) {
  final cache = ref.read(wineKnowledgeCacheServiceProvider);
  final client = ref.read(supabaseProvider);
  return MenuScanService(cache, client);
});

class MenuScanService {
  final WineKnowledgeCacheService _knowledgeCache;
  final SupabaseClient? _supabaseClient;

  /// Fabrique une connexion HTTP neuve par appel à scan-menu (voir [_appelScanMenu]).
  final http.Client Function() _nouveauTransport;

  MenuScanService(this._knowledgeCache, [this._supabaseClient, http.Client Function()? nouveauTransport])
      : _nouveauTransport = nouveauTransport ?? (() => http.Client());

  /// Helper to load bytes from a path (local file, XFile, or blob/network)
  static Future<Uint8List> _readImageBytes(String imagePath) async {
    if (kIsWeb || imagePath.startsWith('blob:') || imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      try {
        final xfile = XFile(imagePath);
        return await xfile.readAsBytes();
      } catch (_) {
        final uri = Uri.parse(imagePath);
        final res = await http.get(uri);
        if (res.statusCode == 200) return res.bodyBytes;
        throw Exception('Impossible de charger l\'image : HTTP ${res.statusCode}');
      }
    } else {
      try {
        final xfile = XFile(imagePath);
        return await xfile.readAsBytes();
      } catch (_) {
        return await File(imagePath).readAsBytes();
      }
    }
  }

  /// 📸 Analyze multiple menu pages in ONE SINGLE Gemini multimodal request
  Future<ScannedMenu> analyzeMenuPages({
    required List<String> imagePaths,
    List<Uint8List>? imageBytesList,
    String? restaurantNameHint,
    TasteProfile? userTasteProfile,
    String languageCode = 'fr',
    void Function(String step)? onStepUpdate,
    // Les noms des lieux proches, jamais la position (V2.5 · F9) : la carte dit-elle d'où
    // elle vient ?
    List<String> lieuxProches = const [],
  }) async {
    if (!await AccordIa.obtenir()) throw ErreurDite(AccordIa.refus);
    final startTime = DateTime.now();
    AppLogger.info('MENU_SCAN', 'Starting multi-page restaurant menu analysis (${imagePaths.length} pages, lang=$languageCode)');
    final isEn = languageCode.toLowerCase().startsWith('en');
    onStepUpdate?.call(isEn ? 'Chatmelier is analyzing the wine menu...' : 'Chatmelier analyse le menu...');


    final parts = <Map<String, dynamic>>[];

    // 1. Convert all captured pages into inlineData parts
    final count = imageBytesList != null && imageBytesList.isNotEmpty
        ? imageBytesList.length
        : imagePaths.length;

    // Les pages se préparent ensemble et hors du fil de l'écran : une à une sur le fil
    // principal, deux pages prenaient deux secondes, l'écran figé au départ de la vidéo.
    final pages = await Future.wait([
      for (int i = 0; i < count; i++)
        () async {
          var bytes = imageBytesList != null && i < imageBytesList.length
              ? imageBytesList[i]
              : await _readImageBytes(imagePaths[i]);
          // Optimize & downsample image to prevent HTTP 413 / huge payloads while keeping text ultra-crisp
          try {
            bytes = (await LabelImageOptimizer.optimiserEnArrierePlan(bytes, autoCrop: false, maxDimension: 2560)).bytes;
          } catch (e) {
            AppLogger.warning('MENU_SCAN', 'Image optimization skipped for page $i: $e');
          }
          return bytes;
        }(),
    ]);
    for (final bytes in pages) {
      parts.add({
        'inlineData': {
          'mimeType': 'image/jpeg',
          'data': base64Encode(bytes),
        }
      });
    }

    Map<String, dynamic>? parsedJson;
    String? usedModel;

    // Depuis la V2.3, seul le serveur lit la carte (scan-menu) : l'app n'a plus de clé.
    onStepUpdate?.call(isEn ? 'Analyzing wine list via Chatmelier Cloud...' : 'Analyse de la carte des vins via le Cloud Chatmelier...');
    _coupureVue = false;
    _causeServeur = null;
    parsedJson = await _analyserPagesEnParallele(parts, languageCode, restaurantNameHint, onStepUpdate, isEn,
        lieuxProches: lieuxProches);
    usedModel = parsedJson?['modele'] as String?;

    if (parsedJson == null) {
      if (_causeServeur == 'lecture_illisible') {
        throw ErreurDite(tr(
            'Le sommelier n\'a pas réussi à lire cette carte : sa réponse était incomplète. Vos photos sont gardées : réessayez.',
            'The sommelier could not read this menu: its answer was incomplete. Your photos are kept: try again.'));
      }
      if (_causeServeur == 'image_trop_lourde' || _causeServeur == 'image_refusee' || _causeServeur == 'requete_trop_lourde') {
        throw ErreurDite(tr(
            'Cette photo ne peut pas être lue : trop lourde, ou dans un format inconnu. Reprenez-la avec l\'appareil photo.',
            'This photo can\'t be read: too large, or in an unknown format. Take it again with the camera.'));
      }
      if (_causeServeur != null) {
        throw ErreurDite(tr(
            'Le service de lecture des cartes est momentanément indisponible. Vos photos sont gardées : réessayez dans un instant.',
            'The menu reading service is briefly unavailable. Your photos are kept: try again in a moment.'));
      }
      if (_coupureVue) {
        throw ErreurDite(tr(
            'La connexion s\'est interrompue pendant la lecture de la carte. Vos photos sont gardées : réessayez.',
            'The connection dropped while the menu was being read. Your photos are kept: try again.'));
      }
      throw ErreurDite(isEn
          ? 'The wines on this menu could not be read. Check your photos and try again.'
          : 'Les vins de cette carte n\'ont pas pu être lus. Vérifiez vos photos et réessayez.');
    }

    onStepUpdate?.call('Vérification dans la cave de connaissances Chatmelier...');

    // Le lieu proche dont la carte porte le nom l'emporte : c'est le nom du lieu, tel que la
    // carte des lieux l'écrit, et la carte se partage sous lui (V2.5 · F9).
    final detectedRestaurant = (parsedJson['lieu_reconnu'] as String?) ??
        (parsedJson['restaurant_name'] as String?) ??
        restaurantNameHint ??
        'Restaurant';
    final devise = ScannedMenu.normaliserDevise(parsedJson['currency']);
    final pagesNonLues = (parsedJson['pages_non_lues'] as num?)?.toInt() ?? 0;
    final rawWinesList = (parsedJson['wines'] as List?) ?? [];
    final extractedWines = <MenuWine>[];
    const uuid = Uuid();

    for (final raw in rawWinesList) {
      final map = Map<String, dynamic>.from(raw as Map);
      final id = uuid.v4();
      final name = (map['name'] ?? 'Vin').toString();
      final producer = (map['producer'] ?? 'Domaine').toString();
      final vintage = map['vintage'] as int?;
      final type = (map['wine_type'] ?? 'red').toString();

      // Check if we already have this wine in our persistent Wine Knowledge Database!
      final cachedKnowledge = await _knowledgeCache.findWine(name, producer, vintage, type);

      MenuWineRadarMetrics metrics;
      List<String> tags;
      List<String> grapes;
      String? sommelierComment;
      List<String> foodPairings;

      if (cachedKnowledge != null) {
        // Reuse cached sensory attributes!
        metrics = cachedKnowledge.metrics;
        tags = cachedKnowledge.tags;
        grapes = cachedKnowledge.grapes;
        sommelierComment = cachedKnowledge.sommelierComment;
        foodPairings = cachedKnowledge.foodPairings;
      } else {
        metrics = map['metrics'] != null
            ? MenuWineRadarMetrics.fromJson(Map<String, dynamic>.from(map['metrics'] as Map))
            : const MenuWineRadarMetrics();
        tags = (map['tags'] as List?)?.map((e) => e.toString().toLowerCase()).toList() ?? [];
        grapes = (map['grapes'] as List?)?.map((e) => e.toString()).toList() ?? [];
        sommelierComment = map['sommelier_comment'] as String?;
        foodPairings = (map['food_pairings'] as List?)?.map((e) => e.toString()).toList() ?? [];
      }

      final glassPrices = (map['glass_prices'] as List?)
              ?.map((g) => MenuWineGlassPrice.fromJson(Map<String, dynamic>.from(g as Map)))
              .toList() ??
          [];

      final bottlePrice = (map['bottle_price'] as num?)?.toDouble();
      final isGem = (map['is_gem'] as bool?) ?? false;
      final gemReason = map['gem_reason'] as String?;
      final isDeal = (map['is_deal'] as bool?) ?? false;
      final dealReason = map['deal_reason'] as String?;
      final estimatedRetailPrice = (map['estimated_retail_price'] as num?)?.toDouble();

      var wine = MenuWine(
        id: id,
        name: name,
        producer: producer,
        vintage: vintage,
        wineType: type,
        appellation: map['appellation'] as String?,
        region: map['region'] as String?,
        country: map['country'] as String?,
        grapes: grapes,
        bottlePrice: bottlePrice,
        glassPrices: glassPrices,
        metrics: metrics,
        tags: tags,
        sommelierComment: sommelierComment,
        foodPairings: foodPairings,
        isGem: isGem,
        gemReason: gemReason,
        isDeal: isDeal,
        dealReason: dealReason,
        estimatedRetailPrice: estimatedRetailPrice,
        devise: devise,
        contenanceMl: MenuWine.contenanceDepuis(map['bottle_ml']),
      );

      // If user has a taste profile, compute personalized match score!
      if (userTasteProfile != null) {
        final matchScore = MenuWineMatchCalculator.computeMatchScore(wine, userTasteProfile);
        wine = wine.copyWith(userMatchScore: matchScore);
      }

      extractedWines.add(wine);
    }

    // Apply smart sommelier highlight flags (Deals, Gems, Taste Matches) with quota
    final flaggedWines = MenuFlaggingEngine.applyFlags(extractedWines, userTasteProfile);

    // Persist all recognized wines into the persistent database
    await _knowledgeCache.bulkCache(flaggedWines);

    final duration = DateTime.now().difference(startTime).inMilliseconds;
    AppLogger.info('MENU_SCAN',
        'Menu analysis finished in ${duration}ms via $usedModel! Extracted ${flaggedWines.length} wines '
        '(currency: ${devise ?? 'unknown'}, unread pages: $pagesNonLues).');

    return ScannedMenu(
      id: uuid.v4(),
      restaurantName: detectedRestaurant,
      scannedAt: DateTime.now(),
      pagePhotoPaths: imagePaths,
      wines: flaggedWines,
      currency: devise,
      pagesNonLues: pagesNonLues,
    );
  }

  /// Une page par appel à `scan-menu`, toutes en parallèle, puis fusion.
  ///
  /// La durée d'un scan suit le nombre de vins, pas le nombre de photos : 12 vins en
  /// 12 à 18 s, 27 à 29 vins en 38 à 50 s (journaux du 04/09 au 26/09). Envoyées ensemble,
  /// les pages d'une longue carte dépassaient le délai d'abandon du client — les échecs du
  /// 18/09 et du 25/09. Séparément, chacune reste dans la fourchette courte, et le tout
  /// dure le temps de la plus lente. Une page illisible n'emporte plus les autres : elle est
  /// comptée dans `pages_non_lues` et l'écran de résultat le signale.
  Future<Map<String, dynamic>?> _analyserPagesEnParallele(
    List<Map<String, dynamic>> parts,
    String languageCode,
    String? restaurantNameHint,
    void Function(String step)? onStepUpdate,
    bool isEn, {
    List<String> lieuxProches = const [],
  }) async {
    final pages = parts.where((p) => p['inlineData'] != null).toList();
    if (pages.length <= 1) {
      return _invokeEdgeFunction(pages, languageCode, restaurantNameHint, lieuxProches: lieuxProches);
    }

    var lues = 0;
    final resultats = await Future.wait(pages.map((page) async {
      final r = await _invokeEdgeFunction([page], languageCode, restaurantNameHint, lieuxProches: lieuxProches);
      lues++;
      onStepUpdate?.call(isEn
          ? 'Page $lues of ${pages.length} read…'
          : 'Page $lues sur ${pages.length} déchiffrée…');
      return r;
    }));

    final valides = resultats.whereType<Map<String, dynamic>>().toList();
    if (valides.isEmpty) return null;
    return fusionnerPagesDeCarte(valides, pagesDemandees: pages.length);
  }

  /// Fusionne les lectures page par page d'une même carte.
  ///
  /// Un vin présent sur deux pages — la liste au verre et la liste à la bouteille — n'est
  /// gardé qu'une fois, avec ses deux prix. Sa demi-bouteille, elle, reste un autre vin de
  /// la carte : un autre prix pour une autre contenance.
  @visibleForTesting
  static Map<String, dynamic> fusionnerPagesDeCarte(
    List<Map<String, dynamic>> pages, {
    required int pagesDemandees,
  }) {
    final vins = <String, Map<String, dynamic>>{};
    for (final page in pages) {
      for (final brut in (page['wines'] as List?) ?? const []) {
        final vin = Map<String, dynamic>.from(brut as Map);
        final cle = [vin['name'], vin['producer'], vin['vintage'], vin['bottle_ml']]
            .map((v) => (v ?? '').toString().trim().toLowerCase())
            .join('|');
        final deja = vins[cle];
        if (deja == null) {
          vins[cle] = vin;
          continue;
        }
        if (deja['bottle_price'] == null && vin['bottle_price'] != null) {
          deja['bottle_price'] = vin['bottle_price'];
          deja['bottle_ml'] = vin['bottle_ml'];
        }
        final verres = [...?(deja['glass_prices'] as List?), ...?(vin['glass_prices'] as List?)];
        final formats = <String>{};
        deja['glass_prices'] = [
          for (final g in verres)
            if (formats.add('${(g as Map)['format']}')) g,
        ];
      }
    }

    String? premier(String cle) => pages
        .map((p) => p[cle])
        .whereType<String>()
        .where((v) => v.trim().isNotEmpty)
        .firstOrNull;

    return {
      'restaurant_name': premier('restaurant_name'),
      'lieu_reconnu': premier('lieu_reconnu'),
      'currency': premier('currency'),
      'modele': premier('modele'),
      'wines': vins.values.toList(),
      'pages_non_lues': pagesDemandees - pages.length,
    };
  }

  /// La carte telle que le sommelier la lit, dans la langue de la conversation.
  ///
  /// Écrite en français d'office, elle faisait recopier « (Prix non indiqué) » dans une
  /// réponse anglaise (carte de salon sans aucun prix, 01/10). Sans prix, on n'en dit
  /// rien ; une carte qui n'en affiche aucun est annoncée comme telle.
  @visibleForTesting
  static String carteLueParLeSommelier(ScannedMenu menu, String languageCode) {
    final fr = languageCode.toLowerCase().startsWith('fr');
    return [
      if (menu.sansPrix)
        fr
            ? '(Carte sans aucun prix — salon, avion ou formule tout compris : ne parle ni de prix ni de rapport qualité-prix.)'
            : '(This list shows no prices at all — a lounge, a flight or an all-inclusive offer: do not mention prices or value for money.)',
      for (final w in menu.wines)
        '- "${w.name}" (${w.vintage ?? "NM"}), ${w.producer} [${w.wineType}, ${w.region ?? w.appellation ?? ""}]'
            '${w.aUnPrix ? ' - ${w.prixAffiche(fr)}' : ''}. ${trSi(fr, 'Profil', 'Profile')}: ${w.tags.join(', ')}. '
            'Style: ${w.sommelierComment ?? ""}',
    ].join('\n');
  }

  /// 💬 Contextual Sommelier Chat grounded specifically in this scanned menu
  ///
  /// [habitudes] : ce que la personne a bu ces derniers mois (`HabitudesDuPalais`), pour
  /// que le sommelier situe un vin à son niveau plutôt que d'en faire l'éloge (13/10).
  Future<String> askMenuSommelier({
    required ScannedMenu menu,
    required String userQuestion,
    TasteProfile? userProfile,
    String languageCode = 'fr',
    String habitudes = '',
    String table = '',
    List<({String role, String texte})> historique = const [],
  }) async {
    if (!await AccordIa.obtenir()) return AccordIa.refus;
    final wineListText = carteLueParLeSommelier(menu, languageCode);

    String profileContext = '';
    if (userProfile != null) {
      final lignes = DescriptionDuPalais.lignes(userProfile, retrait: '');
      final zones = DescriptionDuPalais.zones(userProfile, retrait: '');
      final topAromes = (userProfile.aromaPreferences.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)))
          .take(4)
          .map((e) => e.key.replaceAll('_', ' '))
          .toList();
      final garde = userProfile.questionnairesCompleted <= 1 && !userProfile.isWellProvided
          ? DescriptionDuPalais.garde(userProfile.name, userProfile.questionnairesCompleted)
          : '';
      profileContext = [
        'Profil de l\'utilisateur :',
        '- Aime : ${userProfile.favoriteTypes.join(', ')} / Régions : ${userProfile.favoriteRegions.join(', ')} / Cépages : ${userProfile.favoriteGrapes.join(', ')}',
        '- N\'aime pas : ${userProfile.dislikedCharacteristics.join(', ')}',
        ...lignes,
        ...zones,
        if (topAromes.isNotEmpty) '- Arômes préférés : ${topAromes.join(', ')}',
        if (garde.isNotEmpty) '- $garde',
        '- Notes : ${userProfile.notes.isNotEmpty ? userProfile.notes : 'Non précisé'}',
      ].join('\n');
    }


    // Sans clé embarquée (tous les builds publiés depuis le 14/09), seule la fonction edge
    // peut répondre. L'appel direct ci-dessous n'existe plus que pour le développement :
    // c'est lui qui échouait en silence le 23/09 à 19h07.
    final isEn = languageCode.toLowerCase().startsWith('en');
    final injoignable = isEn
        ? 'Sorry, the sommelier cannot be reached right now. Please check your connection and try again.'
        : 'Désolé, impossible de joindre le sommelier IA pour le moment. Vérifiez votre connexion et réessayez.';
    return await _demanderAuSommelierDistant(
          menu: menu,
          question: userQuestion,
          carte: wineListText,
          profil: profileContext,
          habitudes: habitudes,
          table: table,
          historique: historique,
          languageCode: languageCode,
        ) ??
        injoignable;
  }

  /// Version streaming SSE mot-à-mot de [askMenuSommelier] (P1-5 / P1-12).
  ///
  /// Émet la réponse cumulée à chaque fragment reçu depuis `menu-chat` (`stream: true`),
  /// et se replie silencieusement sur [_demanderAuSommelierDistant] en JSON si le flux SSE
  /// n'est pas disponible.
  Stream<String> askMenuSommelierStream({
    required ScannedMenu menu,
    required String userQuestion,
    TasteProfile? userProfile,
    String languageCode = 'fr',
    String habitudes = '',
    String table = '',
    List<({String role, String texte})> historique = const [],
  }) async* {
    if (!await AccordIa.obtenir()) {
      yield AccordIa.refus;
      return;
    }
    final wineListText = carteLueParLeSommelier(menu, languageCode);
    var profileContext = '';
    if (userProfile != null) {
      final lignes = DescriptionDuPalais.lignes(userProfile, retrait: '');
      final zones = DescriptionDuPalais.zones(userProfile, retrait: '');
      final topAromes = (userProfile.aromaPreferences.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)))
          .take(4)
          .map((e) => e.key.replaceAll('_', ' '))
          .toList();
      final garde = userProfile.questionnairesCompleted <= 1 && !userProfile.isWellProvided
          ? DescriptionDuPalais.garde(userProfile.name, userProfile.questionnairesCompleted)
          : '';
      profileContext = [
        'Profil de l\'utilisateur :',
        '- Aime : ${userProfile.favoriteTypes.join(', ')} / Régions : ${userProfile.favoriteRegions.join(', ')} / Cépages : ${userProfile.favoriteGrapes.join(', ')}',
        '- N\'aime pas : ${userProfile.dislikedCharacteristics.join(', ')}',
        ...lignes,
        ...zones,
        if (topAromes.isNotEmpty) '- Arômes préférés : ${topAromes.join(', ')}',
        if (garde.isNotEmpty) '- $garde',
        '- Notes : ${userProfile.notes.isNotEmpty ? userProfile.notes : 'Non précisé'}',
      ].join('\n');
    }

    final client = _supabaseClient ?? (Supabase.instance.isInitialized ? Supabase.instance.client : null);
    final isEn = languageCode.toLowerCase().startsWith('en');
    final injoignable = isEn
        ? 'Sorry, the sommelier cannot be reached right now. Please check your connection and try again.'
        : 'Désolé, impossible de joindre le sommelier IA pour le moment. Vérifiez votre connexion et réessayez.';

    if (client != null) {
      final corps = <String, dynamic>{
        'question': userQuestion,
        'carte': wineListText,
        'profil': profileContext,
        if (habitudes.isNotEmpty) 'habitudes': habitudes,
        if (table.isNotEmpty) 'table': table,
        if (historique.isNotEmpty)
          'historique': [
            for (final m in historique.length > 10 ? historique.sublist(historique.length - 10) : historique)
              {'role': m.role, 'texte': m.texte},
          ],
        'restaurantName': menu.restaurantName,
        'languageCode': languageCode,
        'stream': true,
      };
      var sseTermine = false;
      var texteCumule = '';
      var repliNecessaire = false;
      final transport = _nouveauTransport();
      try {
        var session = client.auth.currentSession;
        if (session != null && session.isExpired) {
          try {
            session = (await client.auth.refreshSession()).session;
          } catch (_) {}
        }
        var jeton = session?.accessToken;
        if (jeton == null) {
          try {
            jeton = (await client.auth.signInAnonymously()).session?.accessToken;
          } catch (_) {}
        }
        final req = http.Request('POST', Uri.parse('${AppConstants.supabaseUrl}/functions/v1/menu-chat'));
        req.headers.addAll({
          'apikey': AppConstants.supabaseAnonKey,
          'Authorization': 'Bearer ${jeton ?? AppConstants.supabaseAnonKey}',
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream, application/json',
          ...EnvoiParLots.enteteDuClient,
        });
        req.body = jsonEncode(corps);
        final res = await transport.send(req).timeout(const Duration(seconds: 60));
        if (res.statusCode == 429) {
          final bodyBytes = await res.stream.toBytes();
          final err = jsonDecode(utf8.decode(bodyBytes));
          if (err is Map && err['error'] == 'limite_du_jour') {
            throw LimiteIaAtteinte(
              limite: (err['limite'] as num?)?.toInt(),
              anonyme: err['anonyme'] == true,
            );
          }
          repliNecessaire = true;
        } else if (res.statusCode == 200) {
          final ct = (res.headers['content-type'] ?? '').toLowerCase();
          if (ct.contains('text/event-stream')) {
            final lignes = res.stream.transform(utf8.decoder).transform(const LineSplitter());
            await for (final ligne in lignes.timeout(const Duration(seconds: 30))) {
              if (!ligne.startsWith('data:')) continue;
              final payload = ligne.substring(5).trim();
              if (payload.isEmpty || payload == '[DONE]') continue;
              try {
                final map = jsonDecode(payload);
                if (map is! Map) continue;
                if (map['error'] != null) {
                  repliNecessaire = true;
                  break;
                }
                final delta = map['delta'];
                if (delta is String && delta.isNotEmpty) {
                  texteCumule += delta;
                  yield texteCumule;
                }
                if (map['done'] == true) {
                  sseTermine = true;
                  final finalRep = (map['reponse'] is String && (map['reponse'] as String).trim().isNotEmpty)
                      ? (map['reponse'] as String).trim()
                      : texteCumule.trim();
                  if (finalRep.isNotEmpty) {
                    texteCumule = finalRep;
                    yield finalRep;
                  }
                  unawaited(noterLesCoutsDeLaQuestion(
                    Map<String, dynamic>.from(map),
                    client.auth.currentUser?.id,
                  ));
                  break;
                }
              } catch (_) {}
            }
          } else {
            final bodyStr = await res.stream.bytesToString();
            final data = jsonDecode(bodyStr);
            if (data is Map && data['reponse'] is String && (data['reponse'] as String).trim().isNotEmpty) {
              sseTermine = true;
              final rep = (data['reponse'] as String).trim();
              unawaited(noterLesCoutsDeLaQuestion(Map<String, dynamic>.from(data), client.auth.currentUser?.id));
              yield rep;
              return;
            }
            repliNecessaire = true;
          }
        } else {
          repliNecessaire = true;
        }
      } on LimiteIaAtteinte {
        rethrow;
      } catch (e) {
        AppLogger.warning('SOMMELIER_CARTE', 'menu-chat SSE repli JSON : $e');
        repliNecessaire = true;
      } finally {
        transport.close();
      }

      if (sseTermine && texteCumule.trim().isNotEmpty) return;
      if (!repliNecessaire && texteCumule.trim().isNotEmpty) {
        // Flux interrompu sans `done`: tenter un repli JSON propre si rien n'a été livré.
        repliNecessaire = true;
      }
      if (repliNecessaire) {
        final rep = await _demanderAuSommelierDistant(
          menu: menu,
          question: userQuestion,
          carte: wineListText,
          profil: profileContext,
          habitudes: habitudes,
          table: table,
          historique: historique,
          languageCode: languageCode,
        );
        yield rep ?? (texteCumule.trim().isNotEmpty ? texteCumule.trim() : injoignable);
        return;
      }
    }

    yield injoignable;
  }

  /// Pose la question à la fonction edge `menu-chat`, qui détient la clé Gemini.
  ///
  /// Chaque échec est journalisé avec sa cause : le 23/09, l'écran affichait « injoignable »
  /// sans une ligne dans les journaux, et l'incident était indiagnosticable.
  Future<String?> _demanderAuSommelierDistant({
    required ScannedMenu menu,
    required String question,
    required String carte,
    required String profil,
    String habitudes = '',
    String table = '',
    List<({String role, String texte})> historique = const [],
    required String languageCode,
  }) async {
    final client = _supabaseClient ?? (Supabase.instance.isInitialized ? Supabase.instance.client : null);
    if (client == null) {
      AppLogger.error('SOMMELIER_CARTE', 'Supabase client not available for menu-chat');
      return null;
    }
    final debut = DateTime.now();
    try {
      final res = await client.functions.invoke('menu-chat', headers: EnvoiParLots.enteteDuClient, body: {
        'question': question,
        'carte': carte,
        'profil': profil,
        if (habitudes.isNotEmpty) 'habitudes': habitudes,
        if (table.isNotEmpty) 'table': table,
        // L'échange en cours sur cette carte (V2.5 · F4) : le sommelier s'en souvient.
        if (historique.isNotEmpty)
          'historique': [
            for (final m in historique.length > 10 ? historique.sublist(historique.length - 10) : historique)
              {'role': m.role, 'texte': m.texte},
          ],
        'restaurantName': menu.restaurantName,
        'languageCode': languageCode,
      }).timeout(const Duration(seconds: 60));

      final data = res.data;
      final reponse = data is Map ? data['reponse'] as String? : null;
      if (reponse == null || reponse.trim().isEmpty) {
        AppLogger.error('SOMMELIER_CARTE', 'menu-chat returned no answer (status ${res.status}) : ${data is Map ? data['error'] : data.runtimeType}');
        return null;
      }
      final modele = data['modele'] as String?;
      unawaited(noterLesCoutsDeLaQuestion(Map<String, dynamic>.from(data), client.auth.currentUser?.id));
      // La durée et le modèle, rien de ce qui se dit (audit du 01/12). Une autre étiquette que
      // `MENU_CHAT`, sous laquelle les versions de test écrivaient questions et réponses.
      AppLogger.info('SOMMELIER_CARTE', 'menu-chat : réponse en ${DateTime.now().difference(debut).inMilliseconds} ms ($modele)');
      return reponse.trim();
    } catch (e, stack) {
      AppLogger.error('SOMMELIER_CARTE',
          'menu-chat failed after ${DateTime.now().difference(debut).inMilliseconds}ms: $e', e, stack);
      return null;
    }
  }

  Future<Map<String, dynamic>?> _invokeEdgeFunction(
    List<Map<String, dynamic>> parts,
    String languageCode,
    String? restaurantNameHint, {
    List<String> lieuxProches = const [],
  }) async {
    final client = _supabaseClient ?? (Supabase.instance.isInitialized ? Supabase.instance.client : null);
    if (client == null) {
      AppLogger.warning('MENU_SCAN', 'Supabase client not available for scan-menu fallback');
      return null;
    }

    try {
      final imagesBase64 = <String>[];
      for (final part in parts) {
        final inlineData = part['inlineData'];
        if (inlineData is Map && inlineData['data'] is String) {
          imagesBase64.add(inlineData['data'] as String);
        }
      }

      if (imagesBase64.isEmpty) {
        AppLogger.warning('MENU_SCAN', 'No base64 image data found for scan-menu edge function');
        return null;
      }

      AppLogger.info('MENU_SCAN', 'Invoking Supabase Edge Function scan-menu with ${imagesBase64.length} image(s)...');
      final debut = DateTime.now();
      final corps = {
        'imagesBase64': imagesBase64,
        'languageCode': languageCode,
        'restaurantNameHint': restaurantNameHint,
        if (lieuxProches.isNotEmpty) 'lieux_proches': lieuxProches.take(20).toList(),
      };
      // 150 s : la limite de durée d'une fonction edge. Abandonner avant ne fait rien
      // gagner — le serveur va au bout et facture l'appel quand même (18/09, 25/09).
      final data = await appelerAvecRelance(
        (delai) => _appelScanMenu(client, corps, delai),
        total: _delaiScanMenu,
        relance: _relanceScanMenu,
        siRelance: () => AppLogger.warning(
            'MENU_SCAN',
            'scan-menu silencieux après ${_relanceScanMenu.inSeconds} s '
                '(${SchedulerBinding.instance.lifecycleState?.name}) : seconde tentative sur une connexion neuve'),
        estUneCoupure: estUneCoupure,
        siCoupure: (e) => AppLogger.warning(
            'MENU_SCAN',
            'scan-menu coupé (${SchedulerBinding.instance.lifecycleState?.name}) : $e — '
                'seconde tentative sur une connexion neuve'),
      );

      if (data != null) {
        final modele = data['modele'] as String?;
        // Comme menu-chat depuis la 90 (03/12) : les coûts que le serveur a déjà écrits (`couts[].id`) ne
        // repartent pas ; un serveur d'avant `couts`, l'ancien relevé.
        unawaited(noterLesCouts(Map<String, dynamic>.from(data), client.auth.currentUser?.id, fonction: 'menu_scan_vision'));
        AppLogger.info('MENU_SCAN',
            'scan-menu answered in ${DateTime.now().difference(debut).inMilliseconds}ms via $modele '
            '(${(data['wines'] as List?)?.length ?? 0} wines)');
        return data;
      }
      AppLogger.warning('MENU_SCAN', 'scan-menu returned no usable body');
    } on LimiteIaAtteinte {
      // La limite du jour n'est pas une panne : l'écran doit la dire telle quelle.
      rethrow;
    } catch (e, stack) {
      if (estUneCoupure(e)) _coupureVue = true;
      AppLogger.error('MENU_SCAN', 'Edge function scan-menu error: $e', e, stack);
    }
    return null;
  }

  /// Une page au moins a échoué sur une coupure de connexion, pendant cette analyse : le
  /// message d'échec doit le dire plutôt que d'accuser les photos (01/10).
  bool _coupureVue = false;

  /// La cause qu'a nommée le serveur (`lecture_illisible`, `erreur_serveur`), pour un
  /// message clair plutôt que « vérifiez vos photos » (05/10).
  String? _causeServeur;

  static const _delaiScanMenu = Duration(seconds: 150);

  /// Au-delà, une page silencieuse est relancée. Une page répond en 12 à 25 s ; les plus
  /// chargées (près de trente vins) en 50 s au plus.
  static const _relanceScanMenu = Duration(seconds: 45);

  /// Un appel à scan-menu sur une connexion NEUVE, refermée après.
  ///
  /// Le client Supabase recycle ses connexions. Le 29/09 au matin, deux scans sont restés
  /// figés jusqu'au délai de 150 s pendant que les journaux, envoyés au même serveur par
  /// le même client, passaient : la signature d'une connexion réutilisée, morte en
  /// silence sur un réseau qui venait de hoqueter (lecture des notifications en échec à
  /// 06:05:43). Une connexion ouverte pour l'appel ne peut pas l'être.
  Future<Map<String, dynamic>?> _appelScanMenu(
    SupabaseClient client,
    Map<String, dynamic> corps,
    Duration delai,
  ) async {
    // Une session, anonyme au besoin : le serveur peut l'exiger (V2.3 · B2), et elle porte
    // le quota du jour de la personne.
    var jeton = client.auth.currentSession?.accessToken;
    if (jeton == null) {
      try {
        jeton = (await client.auth.signInAnonymously()).session?.accessToken;
      } catch (e) {
        AppLogger.warning('MENU_SCAN', 'Session anonyme impossible avant scan-menu : $e');
      }
    }
    final transport = _nouveauTransport();
    try {
      final res = await transport
          .post(
            Uri.parse('${AppConstants.supabaseUrl}/functions/v1/scan-menu'),
            headers: {
              'apikey': AppConstants.supabaseAnonKey,
              'Authorization': 'Bearer ${jeton ?? AppConstants.supabaseAnonKey}',
              'Content-Type': 'application/json',
              // Qui appelle : le serveur rend ses coûts avec leur `id` (voir [noterLesCouts]).
              ...EnvoiParLots.enteteDuClient,
            },
            body: jsonEncode(corps),
          )
          .timeout(delai);
      if (res.statusCode == 429) {
        final corpsErreur = jsonDecode(utf8.decode(res.bodyBytes));
        if (corpsErreur is Map && corpsErreur['error'] == 'limite_du_jour') {
          throw LimiteIaAtteinte(
            limite: (corpsErreur['limite'] as num?)?.toInt(),
            anonyme: corpsErreur['anonyme'] == true,
          );
        }
      }
      if (res.statusCode != 200) {
        try {
          final corps = jsonDecode(utf8.decode(res.bodyBytes));
          if (corps is Map && corps['error'] is String) _causeServeur = corps['error'] as String;
        } catch (_) {
          _causeServeur = 'erreur_serveur';
        }
        final extrait = res.body.length > 200 ? res.body.substring(0, 200) : res.body;
        throw http.ClientException('scan-menu HTTP ${res.statusCode} : $extrait');
      }
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } finally {
      transport.close();
    }
  }

  /// Lance [appel] ; sans réponse après [relance], en lance un second, et rend la
  /// première RÉPONSE des deux — une erreur ne l'emporte que si les deux échouent. Les
  /// deux s'arrêtent au même instant, [total] après le départ : la relance ne rallonge
  /// jamais l'attente, elle la raccourcit quand le premier appel s'est perdu.
  ///
  /// Une erreur rapide remonte sans relance (429, réponse d'erreur du serveur), SAUF une
  /// coupure de transport ([estUneCoupure]) : la seconde tentative part alors après
  /// [pauseApresCoupure], s'il reste au moins [tempsMinimal]. Le 01/10, une page est morte
  /// ainsi vingt secondes après le départ, pendant la vidéo : sans elle, la personne avait
  /// regardé la pub pour rien, et la relance manuelle aurait coûté le même second appel.
  /// La pause laisse le téléphone finir de changer de réseau (Wi-Fi du restaurant → 4G) :
  /// relancée cent millisecondes après la coupure, la seconde tentative trouvait le réseau
  /// « injoignable » sur l'émulateur.
  @visibleForTesting
  static Future<T> appelerAvecRelance<T>(
    Future<T> Function(Duration delai) appel, {
    required Duration total,
    required Duration relance,
    void Function()? siRelance,
    bool Function(Object erreur)? estUneCoupure,
    void Function(Object erreur)? siCoupure,
    Duration tempsMinimal = const Duration(seconds: 20),
    Duration pauseApresCoupure = const Duration(seconds: 2),
  }) async {
    final issue = Completer<T>();
    final depart = DateTime.now();
    var enCours = 0;
    var relancee = false;
    Timer? minuteur;

    late final void Function(Future<T>) suivre;
    void relancer(Duration delai) {
      relancee = true;
      minuteur?.cancel();
      suivre(appel(delai));
    }

    suivre = (essai) {
      enCours++;
      essai.then((v) {
        if (!issue.isCompleted) issue.complete(v);
      }, onError: (Object e, StackTrace pile) {
        enCours--;
        if (issue.isCompleted) return;
        final reste = total - DateTime.now().difference(depart) - pauseApresCoupure;
        if (!relancee && (estUneCoupure?.call(e) ?? false) && reste >= tempsMinimal) {
          siCoupure?.call(e);
          relancee = true;
          minuteur?.cancel();
          enCours++; // la seconde tentative compte dès maintenant : l'erreur ne remonte pas
          Future<void>.delayed(pauseApresCoupure, () {
            enCours--;
            if (!issue.isCompleted) suivre(appel(reste));
          });
          return;
        }
        if (enCours == 0) issue.completeError(e, pile);
      });
    };

    suivre(appel(total));
    minuteur = Timer(relance, () {
      if (issue.isCompleted || relancee) return;
      siRelance?.call();
      relancer(total - relance);
    });
    try {
      return await issue.future;
    } finally {
      minuteur.cancel();
    }
  }

  /// Une coupure de transport — connexion interrompue, poignée de main TLS ratée — et non
  /// une réponse d'erreur du serveur (HTTP 4xx/5xx, limite du jour), qui ne se retente pas.
  @visibleForTesting
  static bool estUneCoupure(Object e) => e is http.ClientException && !e.message.startsWith('scan-menu HTTP');

  /// Le coût d'une question à la carte, comme pour les autres fonctions IA : `couts` du serveur, et
  /// un coût qu'il a déjà écrit (`couts[].id`, quand `couts_par_le_serveur` sera rallumé) n'est pas
  /// renvoyé — sinon la question serait comptée deux fois. Un serveur d'avant `couts` : l'ancien relevé.
  @visibleForTesting
  static Future<void> noterLesCoutsDeLaQuestion(Map<String, dynamic> data, String? uid, {AiCostTrackerService? suivi}) =>
      noterLesCouts(data, uid, fonction: 'menu_chat_assistant', suivi: suivi);

  /// Les coûts d'un appel à une fonction de la carte (`menu-chat`, `scan-menu`) : `couts` du serveur,
  /// sans renvoyer ceux qu'il a déjà écrits ; l'ancien relevé pour un serveur d'avant `couts`.
  @visibleForTesting
  static Future<void> noterLesCouts(Map<String, dynamic> data, String? uid,
      {required String fonction, AiCostTrackerService? suivi}) async {
    final service = suivi ?? AiCostTrackerService();
    try {
      if (data['couts'] is List) {
        await Future.wait(service.enregistrerCoutsServeur(data, uid));
        return;
      }
      final modele = data['modele'];
      if (modele is String && data['usageMetadata'] is Map) {
        await service.recordRawResponse(
          model: modele,
          feature: fonction,
          responseJson: {'usageMetadata': data['usageMetadata']},
          userId: uid,
        );
      }
    } catch (e) {
      AppLogger.warning('AI_COST', 'Coût de $fonction non noté : $e');
    }
  }
}
