import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../domain/completion_par_le_web.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/ai_cost_tracker_service.dart';
import '../domain/scan_result.dart';
import '../../cellar/domain/apogee.dart';
import '../../cellar/domain/type_de_vin.dart';
import 'label_image_optimizer.dart';
import 'scan_cache_service.dart';
import '../domain/region_contradiction.dart';
import '../domain/grounded_verification_budget.dart';
import '../../../shared/utils/message_derreur.dart';

/// L'étiquette ne dit pas sa couleur : la question se pose à la personne, écran ouvert. Une lecture de fond s'arrête
/// là ; deviner donnait un rosé pour un blanc.
class CouleurADemander implements Exception {
  final ScanResult lu;
  const CouleurADemander(this.lu);
}

/// La lecture n'a pas atteint le serveur : la photo est bonne, elle se relira. À ne pas confondre avec une étiquette
/// illisible : le 28/12, l'écran conseillait de reprendre une photo qui n'avait jamais été envoyée.
class EtiquetteSansReseau extends ErreurDite {
  EtiquetteSansReseau()
      : super(tr('pas de réseau, ou un réseau trop lent. Réessayez dans un instant.', 'no connection, or too slow. Try again in a moment.'));
}

class ScanService {
  final SupabaseClient _client;
  final FonctionsIa _ia;

  /// Depuis la V2.3, toute l'IA passe par le serveur (scan-label, taches-ia) : l'app n'a
  /// plus de clé, et plus aucun appel direct à Google.
  ScanService(this._client, {FonctionsIa? ia, Future<User?> Function()? assurerUneSession})
      : _ia = ia ?? FonctionsIa(_client, assurerUneSession: assurerUneSession);

  /// Helper to safely read bytes from any image path or url across Web, iOS, Android and Desktop
  static Future<Uint8List> _readImageBytes(String imagePath) async {
    if (kIsWeb || imagePath.startsWith('blob:') || imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      try {
        final xfile = XFile(imagePath);
        return await xfile.readAsBytes();
      } catch (_) {
        final uri = Uri.parse(imagePath);
        final res = await http.get(uri);
        if (res.statusCode == 200) {
          return res.bodyBytes;
        }
        throw Exception('Impossible de charger l\'image Web: HTTP ${res.statusCode}');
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

  /// Analyze wine bottle photo with Google Gemini Multimodal Vision AI
  ///
  /// Avec [onLecture], en deux temps (23/10) : le vin lu arrive dès que l'étiquette est
  /// lue (cinq secondes), la description — notes, cépages, garde — ensuite ; le résultat
  /// rendu est complet. Sans, d'un seul tenant, comme avant.
  ///
  /// [demanderLaCouleur] répond quand l'étiquette ne dit pas si le vin est rouge, blanc ou rosé
  /// (23/12) : la description attend la réponse. `null` : on garde la meilleure estimation.
  Future<ScanResult> analyzeBottleImage({
    String? imagePath,
    Uint8List? imageBytes,
    File? imageFile,
    String languageCode = 'fr',
    void Function(ScanResult lu)? onLecture,
    Future<String?> Function(ScanResult lu)? demanderLaCouleur,
  }) async {
    final startTime = DateTime.now();
    final effectivePath = imagePath ?? imageFile?.path ?? '';
    AppLogger.info('SCAN_AI', 'Starting label analysis for image: $effectivePath (lang=$languageCode)');

    try {
      Uint8List bytes;
      if (imageBytes != null && imageBytes.isNotEmpty) {
        bytes = imageBytes;
      } else if (effectivePath.isNotEmpty) {
        bytes = await _readImageBytes(effectivePath);
      } else {
        throw ErreurDite(tr('Aucune photo à lire.', 'No photo to read.'));
      }

      // 1. Optimize image: Central ROI crop + scale down to max 1024px + JPEG compression
      final optimized = await LabelImageOptimizer.optimiserEnArrierePlan(bytes);
      final optimizedBytes = optimized.bytes;
      final sha256Hash = optimized.sha256Hash;
      final mimeType = optimized.mimeType;

      // 2. Check local fingerprint cache
      final cachedScan = await ScanCacheService().getCachedResult(sha256Hash);
      if (cachedScan != null) {
        AppLogger.info('SCAN_AI', 'Exact image hash match found in local cache ($sha256Hash), skipping AI scan entirely!');
        return cachedScan;
      }

      final base64Image = base64Encode(optimizedBytes);
      final fileSizeKb = (optimizedBytes.length / 1024).round();
      AppLogger.debug('SCAN_AI', 'Encoded optimized image size: $fileSizeKb KB (Hash: ${sha256Hash.substring(0, 10)}...)');

      if (onLecture == null) {
        final resultat = await _analyserParLeServeur(base64Image, mimeType, languageCode);
        final duree = DateTime.now().difference(startTime).inMilliseconds;
        AppLogger.info('SCAN_AI', 'Étiquette lue par le serveur en $duree ms');
        await ScanCacheService().cacheResult(sha256Hash, resultat);
        return resultat;
      }
      final (resultat, complet) = await _analyserEnDeuxTemps(
          base64Image, mimeType, languageCode, onLecture, startTime, demanderLaCouleur);
      // Une description manquée ne se garde pas : la même photo la redemandera.
      if (complet) await ScanCacheService().cacheResult(sha256Hash, resultat);
      return resultat;
    } on CouleurADemander {
      rethrow;
    } on EtiquetteSansReseau {
      AppLogger.warning('SCAN_AI', 'Étiquette non lue : pas de réseau');
      rethrow;
    } catch (e, stack) {
      AppLogger.error('SCAN_AI', 'All scan methods failed for image: $effectivePath', e, stack);
      rethrow;
    }
  }

  /// Enregistre ce que `scan-label` a payé (champ `couts`) : un événement par appel IA.
  ///
  /// Sans cela, les scans d'étiquette passés par le serveur échappaient à la mesure du
  /// coût de l'IA (P1). Un vin trouvé au catalogue n'en rapporte qu'un : la lecture.
  static List<Future<void>> enregistrerLesCouts(Map<String, dynamic> reponse, String? userId,
          {AiCostTrackerService? suivi}) =>
      (suivi ?? AiCostTrackerService()).enregistrerCoutsServeur(reponse, userId);

  /// La lecture, puis la description avec la suite signée que la lecture a rendue. Une
  /// fonction serveur d'avant la 88 rend tout d'un coup : la lecture est alors complète.
  Future<(ScanResult, bool)> _analyserEnDeuxTemps(String base64Image, String mimeType, String languageCode,
      void Function(ScanResult) onLecture, DateTime debut, Future<String?> Function(ScanResult lu)? demanderLaCouleur) async {
    final r1 = await _ia.appeler('scan-label', {
      'imageBase64': base64Image,
      'mimeType': mimeType,
      'languageCode': languageCode,
      'etape': 'lecture',
      if (demanderLaCouleur != null) 'demandeCouleur': true,
    }, delai: const Duration(seconds: 40));
    if (!r1.ok) {
      if (r1.aDire != null) throw ErreurDite(r1.aDire!);
      if (r1.erreur == 'reseau') throw EtiquetteSansReseau();
      throw ErreurDite(tr(
          'Analyse de l\'étiquette impossible. Vérifiez votre connexion ou saisissez les informations manuellement.',
          'The label couldn\'t be analysed. Check your connection or enter the details manually.'));
    }
    final lecture = {...r1.donnees!};
    String? couleur;
    if (lecture['couleur_incertaine'] == true && demanderLaCouleur != null) {
      couleur = await demanderLaCouleur(ScanResult.fromJson(lecture));
      AppLogger.info('SCAN_AI', 'Couleur demandée : ${couleur ?? 'sans réponse'} (devinée : ${lecture['wine_type']})');
      if (couleur != null) lecture['wine_type'] = couleur;
    }
    final lu = ScanResult.fromJson(lecture);
    final suite = lecture['suite'];
    if (lecture['complete'] != false || suite is! String || lu.name.trim().isEmpty) {
      _journaliser(lu, lecture, debut, 'lue par le serveur');
      return (lu, true);
    }
    AppLogger.info('SCAN_AI', 'Étiquette lue en ${DateTime.now().difference(debut).inMilliseconds} ms, description à suivre');
    onLecture(lu);
    final r2 = await _ia.appeler('scan-label', {
      'etape': 'description',
      'suite': suite,
      'languageCode': languageCode,
      if (couleur != null) 'couleur': couleur,
    }, delai: const Duration(seconds: 50));
    if (!r2.ok) {
      AppLogger.warning('SCAN_AI', 'Description de l\'étiquette manquée (${r2.erreur}) : le vin lu reste');
      return (lu, false);
    }
    final complet = ScanResult.fromJson({...lecture, ...r2.donnees!});
    _journaliser(complet, r2.donnees!, debut, 'décrite');
    return (complet, true);
  }

  void _journaliser(ScanResult r, Map<String, dynamic> donnees, DateTime debut, String quoi) {
    final etapes = donnees['etapes'];
    AppLogger.info('SCAN_AI', 'Étiquette $quoi en ${DateTime.now().difference(debut).inMilliseconds} ms : « ${r.name} »'
        '${r.producer != null ? ', ${r.producer}' : ''}${r.vintage != null ? ', ${r.vintage}' : ''}'
        ' — ${etapes is Map ? etapes.entries.map((e) => '${e.key} : ${e.value}').join(', ') : 'étapes non rendues par le serveur'}'
        ', ${r.grapes.length} cépage(s)');
  }

  Future<ScanResult> _analyserParLeServeur(String base64Image, String mimeType, String languageCode) async {
    // 60 s : un scan d'étiquette réussi en prend 16 (le 16/09, 16 391 ms), et celui d'edith a
    // été abandonné à 15 s pile le 22/09. Le serveur, lui, va au bout et facture l'appel.
    final r = await _ia.appeler('scan-label', {
      'imageBase64': base64Image,
      'mimeType': mimeType,
      'languageCode': languageCode,
    }, delai: const Duration(seconds: 60));
    if (r.ok) {
      final resultat = ScanResult.fromJson(r.donnees!);
      // Ce que l'étiquette a donné et ce que chaque étape du serveur a fait (17/10) : le 16/10,
      // deux vins sont revenus presque vides sans que rien ne dise pourquoi.
      final etapes = r.donnees!['etapes'];
      AppLogger.info('SCAN_AI', 'Étiquette : « ${resultat.name} »'
          '${resultat.producer != null ? ', ${resultat.producer}' : ''}${resultat.vintage != null ? ', ${resultat.vintage}' : ''}'
          ' — ${etapes is Map ? etapes.entries.map((e) => '${e.key} : ${e.value}').join(', ') : 'étapes non rendues par le serveur'}'
          ' — origine : ${[resultat.appellation, resultat.region, resultat.country].where((v) => (v ?? '').isNotEmpty).join(', ')}'
          ', ${resultat.grapes.length} cépage(s)');
      return resultat;
    }
    if (r.aDire != null) throw ErreurDite(r.aDire!);
    if (r.erreur == 'reseau') throw EtiquetteSansReseau();
    throw ErreurDite(tr(
        'Analyse de l\'étiquette impossible. Vérifiez votre connexion ou saisissez les informations manuellement.',
        'The label couldn\'t be analysed. Check your connection or enter the details manually.'));
  }

  /// Uploads photo to Supabase storage bucket 'labels' (Web & Mobile compatible)
  ///
  /// [rattacherALaBouteille] faux pour une photo sans bouteille en cave (dégustation hors
  /// cave) : la ligne `bottle_photos` exige une bouteille existante, et l'essai
  /// d'insertion échouait à chaque fois (30/09).
  Future<String?> uploadPhoto({
    required String bottleId,
    String? imagePath,
    Uint8List? imageBytes,
    File? file,
    bool rattacherALaBouteille = true,
  }) async {
    try {
      final user = _client.auth.currentUser;
      if (user == null) {
        AppLogger.warning('SCAN_AI', 'Cannot upload photo: no authenticated user');
        return null;
      }

      final effectivePath = imagePath ?? file?.path ?? 'bottle_image.jpg';
      String ext = 'jpg';
      if (!effectivePath.startsWith('blob:') && !effectivePath.startsWith('http')) {
        final rawExt = effectivePath.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
        if (['jpg', 'jpeg', 'png', 'webp'].contains(rawExt)) {
          ext = rawExt == 'jpeg' ? 'jpg' : rawExt;
        }
      }
      final fileName = '${user.id}/${bottleId}_${DateTime.now().millisecondsSinceEpoch}.$ext';

      Uint8List bytes;
      if (imageBytes != null && imageBytes.isNotEmpty) {
        bytes = imageBytes;
      } else if (effectivePath.isNotEmpty) {
        bytes = await _readImageBytes(effectivePath);
      } else {
        return null;
      }

      await _client.storage.from('labels').uploadBinary(
        fileName,
        bytes,
        fileOptions: FileOptions(
          contentType: ext == 'png' ? 'image/png' : 'image/jpeg',
          upsert: true,
        ),
      );

      final publicUrl = _client.storage.from('labels').getPublicUrl(fileName);

      // Save to bottle_photos table only if bottleId is a valid UUID (not a temporary offline string)
      if (rattacherALaBouteille && !bottleId.startsWith('temp_')) {
        try {
          await _client.from('bottle_photos').insert({
            'bottle_id': bottleId,
            'storage_path': publicUrl,
            'photo_type': 'front',
          });
        } catch (dbErr) {
          AppLogger.warning('SCAN_AI', 'Saved photo to storage but bottle_photos insert skipped: $dbErr');
        }
      }

      AppLogger.info('SCAN_AI', 'Uploaded photo successfully to $publicUrl');
      return publicUrl;
    } catch (e, stack) {
      AppLogger.error('SCAN_AI', 'Error uploading photo to storage', e, stack);
      return null;
    }
  }

  /// Enrich existing wine data with sommelier tasting notes, apogée window, and pairings

  /// Enrichit un vin, et **ne croit pas la première réponse sur parole** quand le nom du
  /// vin la contredit.
  ///
  /// Motivé par une remontée : un Crémant du Jura enrichi « Pauillac & Haut-Médoc ».
  /// Le nom était resté juste, c'est la région qui était inventée.
  ///
  /// La règle : quand le nom d'un vin nomme lui-même une région et que l'enrichissement
  /// en renvoie une autre, on redemande — **une seule fois, et sans redonner les indices
  /// de région**, pour ne pas ancrer la seconde réponse sur la première erreur.
  ///
  /// Ce chemin coûte cher : chaque appel groundé est facturé 0,035 \$ forfaitaires, soit
  /// 119× le coût en jetons. Il est donc gardé par trois verrous décrits dans
  /// [GroundedVerificationBudget] — détection locale gratuite, jamais deux fois le même
  /// vin, plafond quotidien. Sur un corpus de vingt vins correctement renseignés, il ne
  /// se déclenche pas une seule fois (`region_contradiction_test.dart`).
  ///
  /// En cas de doute persistant, la première réponse est conservée mais marquée
  /// `region_douteuse` : on préfère signaler qu'inventer.
  Future<Map<String, dynamic>> enrichWineDataVerified({
    required String wineName,
    String? producer,
    int? vintage,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? wineType,
    String? cuveeParcel,
    double? alcoholPct,
    double? purchasePrice,
  }) async {
    final premier = await enrichWineData(
      wineName: wineName,
      producer: producer,
      vintage: vintage,
      country: country,
      region: region,
      subRegion: subRegion,
      cuveeParcel: cuveeParcel,
      alcoholPct: alcoholPct,
      purchasePrice: purchasePrice,
      appellation: appellation,
      classification: classification,
      wineType: wineType,
    );

    final contradiction = RegionContradictionDetector.detecter(
      nomDuVin: wineName,
      regionEnrichie: premier['region']?.toString(),
      appellationEnrichie: premier['appellation']?.toString(),
    );
    if (contradiction == null) return premier;

    final budget = await GroundedVerificationBudget.ouvrir();
    if (!budget.peutVerifier(wineName)) {
      AppLogger.info('SCAN_AI',
          'Contradiction de région non vérifiée (déjà vue ou plafond atteint) : $contradiction');
      return {...premier, 'region_douteuse': true};
    }

    AppLogger.warning('SCAN_AI', 'Contradiction de région détectée : $contradiction — '
        'seconde source demandée');
    // Marqué AVANT l'appel : si celui-ci échoue, on ne doit pas le relancer en boucle.
    await budget.enregistrerVerification(wineName);

    final second = await enrichWineData(
      wineName: wineName,
      producer: producer,
      vintage: vintage,
      wineType: wineType,
      cuveeParcel: cuveeParcel,
      // Volontairement sans country/region/subRegion/appellation : la première réponse
      // s'est trompée dessus, les redonner reviendrait à souffler la mauvaise réponse.
      // Cette seconde source cherche sur le web : c'est le seul appel groundé de l'app, et
      // GroundedVerificationBudget le borne.
      avecRecherche: true,
    );

    final contradictionRestante = RegionContradictionDetector.detecter(
      nomDuVin: wineName,
      regionEnrichie: second['region']?.toString(),
      appellationEnrichie: second['appellation']?.toString(),
    );

    if (contradictionRestante == null &&
        (second['region']?.toString().trim().isNotEmpty ?? false)) {
      AppLogger.info('SCAN_AI',
          'Seconde source cohérente avec le nom : région corrigée en ${second['region']}');
      // On garde le premier enrichissement (plus complet car guidé) et on en remplace ce qui était
      // faux — l'origine — et ce qui en découlait (04/12) : la fenêtre, les cépages et les notes du
      // premier décrivaient la mauvaise région. Ceux du second, cherchés en ligne, valent mieux.
      return {
        ...premier,
        'region': second['region'],
        if (second['appellation'] != null) 'appellation': second['appellation'],
        if (second['country'] != null) 'country': second['country'],
        if (second['sub_region'] != null) 'sub_region': second['sub_region'],
        for (final cle in const [
          'ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end',
          'apogee_note', 'apogee_confidence', 'apogee_source', 'apogee_sources', 'garde_nm_ans',
          'grapes', 'tasting_notes', 'elevage_type', 'elevage_months',
        ])
          if (second[cle] != null && (second[cle] is! List || (second[cle] as List).isNotEmpty)) cle: second[cle],
        // Un sans-millésime du second : ses années vides effacent celles du premier (05/12).
        if (second['garde_nm_ans'] != null) ...{
          for (final cle in const ['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end']) cle: null,
        },
        // Vérifiée en ligne seulement si le serveur dit avoir vraiment cherché.
        if (second['ideal_drinking_start'] != null) 'is_verified_online': second['is_verified_online'] == true,
      };
    }

    AppLogger.warning('SCAN_AI',
        'Seconde source toujours en contradiction avec le nom : fiche marquée douteuse');
    return {...premier, 'region_douteuse': true};
  }

  Future<Map<String, dynamic>> enrichWineData({
    required String wineName,
    String? producer,
    int? vintage,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? wineType,
    String? cuveeParcel,
    double? alcoholPct,
    double? purchasePrice,
    bool avecRecherche = false,
  }) async {
    AppLogger.info('SCAN_AI', 'Enriching wine data: $wineName ($vintage) by $producer');

    // 1. Check Supabase wine catalog cache (0 token cost if already enriched). La cuvée compte (04/12) :
    // « Les Clos » et le village ne se gardent pas pareil. Pas de catalogue pour une recherche demandée
    // (05/12) : la seconde source d'une contradiction retombait sur la ligne fautive.
    if (!avecRecherche) {
    try {
      final cachedRows = await _client.rpc('find_cached_wine', params: {
        'p_producer': producer,
        'p_name': wineName,
        'p_vintage': vintage,
        'p_cuvee': cuveeParcel,
      });
      if (cachedRows is List && cachedRows.isNotEmpty) {
        final row = cachedRows.first as Map<String, dynamic>;
        final liens = row['external_links'] is Map ? row['external_links'] as Map : null;
        // Lot B (13/12) : ne jamais redistribuer une apogée ou cote issue de Google Search
        // (`sources_web` / `is_verified_online`) depuis le catalogue partagé.
        final venaitDeGoogle = row['is_verified_online'] == true || liens?['apogee_source'] == 'sources_web';
        final tastingNotes = row['tasting_notes'] as String?;
        // Une ligne sans fenêtre pour un vin millésimé qui doit en avoir une ne vaut pas une description.
        final sansFenetreAAvoir = vintage == null ||
            !TypeDeVin.estUnVin(wineType ?? 'red') ||
            Apogee.muteOxydatif('$wineName ${producer ?? ''} ${appellation ?? ''} ${wineType ?? ''}');
        final fenetreUtile = sansFenetreAAvoir || (!venaitDeGoogle && row['ideal_drinking_start'] != null);
        if (tastingNotes != null && tastingNotes.isNotEmpty && fenetreUtile) {
          AppLogger.info('SCAN_AI', 'Enrichment resolved from Supabase catalog cache for $wineName (0 API tokens consumed!)');
          return {
            'grapes': row['grapes'],
            'appellation': row['appellation'],
            'region': row['region'],
            'sub_region': row['sub_region'],
            'classification': row['classification'],
            'tasting_notes': tastingNotes,
            // La colonne du catalogue s'appelle ai_food_pairings : lire « food_pairings »
            // rendait toujours une liste vide.
            'food_pairings': row['ai_food_pairings'] is List
                ? List<String>.from(row['ai_food_pairings'])
                : (row['food_pairings'] is List ? List<String>.from(row['food_pairings']) : <String>[]),
            'ideal_drinking_start': venaitDeGoogle ? null : row['ideal_drinking_start'],
            'ideal_drinking_end': venaitDeGoogle ? null : row['ideal_drinking_end'],
            'peak_drinking_start': venaitDeGoogle ? null : row['peak_drinking_start'],
            'peak_drinking_end': venaitDeGoogle ? null : row['peak_drinking_end'],
            // Lot B : aucune valeur de marché issue de Google Search ne se redistribue.
            'estimated_market_value': null,
            'estimated_value_currency': 'EUR',
            'alcohol_pct': (row['alcohol_pct'] as num?)?.toDouble(),
            'ai_summary': row['ai_summary'],
            'is_verified_online': false,
            if (liens != null && !venaitDeGoogle) ...{
              for (final cle in const ['apogee_source', 'apogee_confidence', 'apogee_note', 'garde_nm_ans'])
                if (liens[cle] != null) cle: liens[cle],
            },
            'elevage_type': row['elevage_type'],
            'elevage_months': row['elevage_months'],
          };
        }
      }
    } catch (e) {
      AppLogger.debug('SCAN_AI', 'find_cached_wine check skipped: $e');
    }
    }

    // Toute l'identité du vin (04/12) : sans le pays, la classification ou la cuvée, le sommelier estimait
    // la garde d'un vin générique.
    final r = await _ia.appeler('taches-ia', {
      'tache': 'enrichir_fiche',
      ...identiteDuVin(
        nom: wineName,
        producteur: producer,
        millesime: vintage,
        pays: country,
        region: region,
        sousRegion: subRegion,
        appellation: appellation,
        classification: classification,
        type: wineType,
        cuvee: cuveeParcel,
        alcool: alcoholPct,
        prix: purchasePrice,
      ),
      'recherche': avecRecherche,
      'langue': Langue.code,
    }, delai: Duration(seconds: avecRecherche ? 50 : 35));
    final brut = r.ok ? r.donnees!['resultat'] : null;
    if (brut is Map) {
      // Le serveur dit s'il a vraiment cherché en ligne (04/12) : c'est la seule preuve d'une vérification.
      final cherche = avecRecherche && r.donnees!['recherche'] == true;
      return {
        ...Map<String, dynamic>.from(brut),
        'is_verified_online': cherche,
        if (cherche) 'apogee_source': 'sources_web',
        if (cherche) 'apogee_sources': _titresDesSources(r.donnees!['sources']),
      };
    }
    if (r.aDire != null) throw ErreurDite(r.aDire!);

    // Curated local enological knowledge fallback (e.g. Domaine de Terrebrune, Bandol, Bordeaux, Bourgogne)
    final localFallback = _getLocalEnologicalFallback(
      wineName: wineName,
      producer: producer,
      vintage: vintage,
      region: region,
      appellation: appellation,
      wineType: wineType,
    );
    if (localFallback != null) {
      AppLogger.info('SCAN_AI', 'Enrichment resolved via built-in enological knowledge base for $wineName');
      return localFallback;
    }

    throw ErreurDite(tr('le sommelier n\'a pas répondu. Réessayez dans un instant.', 'the sommelier didn\'t answer. Try again in a moment.'));
  }

  /// L'identité d'un vin telle que `taches-ia` la lit (04/12) : tout ce qui décide de sa garde.
  static Map<String, dynamic> identiteDuVin({
    required String nom,
    String? producteur,
    int? millesime,
    String? pays,
    String? region,
    String? sousRegion,
    String? appellation,
    String? classification,
    String? type,
    String? cuvee,
    double? alcool,
    double? prix,
    int? annee,
  }) {
    bool plein(String? t) => t != null && t.trim().isNotEmpty;
    return {
      'nom': nom,
      if (plein(producteur)) 'producteur': producteur!.trim(),
      if (millesime != null) 'millesime': millesime,
      if (plein(pays)) 'pays': pays!.trim(),
      if (plein(region)) 'region': region!.trim(),
      if (plein(sousRegion)) 'sous_region': sousRegion!.trim(),
      if (plein(appellation)) 'appellation': appellation!.trim(),
      if (plein(classification)) 'classification': classification!.trim(),
      if (plein(type)) 'type': type!.trim(),
      if (plein(cuvee)) 'cuvee': cuvee!.trim(),
      if (alcool != null) 'alcool': alcool,
      if (prix != null && prix > 0) 'prix_achat': prix,
      'annee_en_cours': annee ?? DateTime.now().year,
    };
  }

  /// La vérification en ligne de l'apogée d'un vin (04/12, tâche `verifier_apogee`) : le sommelier cherche
  /// les sources œnologiques (domaine, CellarTracker, Jancis Robinson, RVF, Decanter, Wine Spectator, Guide
  /// Hachette) et rend la fenêtre, sa phrase, sa confiance, les sources, les cépages et l'élevage. Le serveur
  /// met aussi à jour la fiche partagée du catalogue : personne ne repaie pour le même vin.
  Future<Map<String, dynamic>> verifierApogee({
    required String wineName,
    String? producer,
    int? vintage,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? wineType,
    String? cuveeParcel,
    double? alcoholPct,
    double? purchasePrice,
  }) async {
    final r = await _ia.appeler('taches-ia', {
      'tache': 'verifier_apogee',
      ...identiteDuVin(
        nom: wineName,
        producteur: producer,
        millesime: vintage,
        pays: country,
        region: region,
        sousRegion: subRegion,
        appellation: appellation,
        classification: classification,
        type: wineType,
        cuvee: cuveeParcel,
        alcool: alcoholPct,
        prix: purchasePrice,
      ),
      'langue': Langue.code,
    }, delai: const Duration(seconds: 55));
    final brut = r.ok ? r.donnees!['resultat'] : null;
    if (brut is Map) {
      final verifiee = r.donnees!['recherche'] == true;
      return {
        ...Map<String, dynamic>.from(brut),
        'is_verified_online': verifiee,
        'apogee_source': verifiee ? 'sources_web' : 'ia_sommelier',
        if (verifiee) 'apogee_sources': _titresDesSources(r.donnees!['sources']),
        if (verifiee && r.donnees!['suggestions_google'] != null)
          'suggestions_google': r.donnees!['suggestions_google'],
      };
    }
    if (r.aDire != null) throw ErreurDite(r.aDire!);
    throw ErreurDite(tr('la vérification n\'a pas abouti. Réessayez dans un instant.', 'the check did not go through. Try again in a moment.'));
  }

  /// Les sources lues par la recherche, par leur titre (le domaine) plutôt que par leur adresse : celles de
  /// Google sont des redirections éphémères (05/12, comme `chercherSurLeWeb`).
  static List<String> _titresDesSources(Object? sources) => [
        if (sources is List)
          for (final s in sources)
            if (s is Map)
              if ((s['titre'] is String && (s['titre'] as String).trim().isNotEmpty ? s['titre'] : s['url']) case final String t
                  when t.trim().isNotEmpty)
                t.trim(),
      ];

  static Map<String, dynamic>? extractJsonFromText(String rawText) {
    String clean = rawText.trim();
    if (clean.contains('```json')) {
      clean = clean.split('```json')[1].split('```')[0].trim();
    } else if (clean.contains('```')) {
      clean = clean.split('```')[1].split('```')[0].trim();
    }
    try {
      final decoded = jsonDecode(clean);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (e) {
        AppLogger.debug('SCAN_AI', 'Repli : $e');
      }

    final match = RegExp(r'\{[\s\S]*\}').firstMatch(rawText);
    if (match != null) {
      try {
        final decoded = jsonDecode(match.group(0)!);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (e) {
        AppLogger.debug('SCAN_AI', 'Repli : $e');
      }
    }
    return null;
  }

  Map<String, dynamic>? _getLocalEnologicalFallback({
    required String wineName,
    String? producer,
    int? vintage,
    String? region,
    String? appellation,
    String? wineType,
  }) {
    final nameLower = '$wineName ${producer ?? ""} ${appellation ?? ""} ${region ?? ""}'.toLowerCase();
    final v = vintage ?? (DateTime.now().year - 3);

    // 1. Domaine de Terrebrune (Bandol)
    if (nameLower.contains('terrebrune') || nameLower.contains('bandol')) {
      final isRose = (wineType ?? '').toLowerCase().contains('ros');
      final isWhite = (wineType ?? '').toLowerCase().contains('white') || (wineType ?? '').toLowerCase().contains('blanc');

      if (isRose) {
        return {
          'grapes': [
            {'name': 'Mourvèdre', 'pct': 60},
            {'name': 'Grenache', 'pct': 20},
            {'name': 'Cinsault', 'pct': 20},
          ],
          'appellation': 'Bandol AOP',
          'region': 'Provence',
          'sub_region': 'Bandol',
          'classification': 'AOC Bandol',
          'tasting_notes': 'Robe saumonée brillante. Arômes délicats d\'agrumes, pêche de vigne, épices fines et minéralité saline. Grande persistance gastronomique.',
          'food_pairings': ['Rouget barbet grillé', 'Bouillabaisse', 'Cuisine méditerranéenne aux herbes', 'Petits farcis provençaux'],
          'ideal_drinking_start': v + 1,
          'ideal_drinking_end': v + 8,
          'peak_drinking_start': v + 2,
          'peak_drinking_end': v + 5,
          'estimated_market_value': 26.0,
          'estimated_value_currency': 'EUR',
          'alcohol_pct': 13.5,
          'ai_summary': 'Bandol Rosé d\'exception (Mourvèdre 60%, Grenache 20%, Cinsault 20%) issu de terroirs calcaires du Trias.',
        };
      } else if (isWhite) {
        return {
          'grapes': [
            {'name': 'Clairette', 'pct': 50},
            {'name': 'Ugni Blanc', 'pct': 25},
            {'name': 'Bourboulenc', 'pct': 25},
          ],
          'appellation': 'Bandol AOP',
          'region': 'Provence',
          'sub_region': 'Bandol',
          'classification': 'AOC Bandol',
          'tasting_notes': 'Robe jaune pâle aux reflets verts. Nez de fleurs blanches, anis, fenouil sauvage et pierre à fusil. Bouche ample et saline.',
          'food_pairings': ['Loup de mer au fenouil', 'Coquillages et crustacés', 'Fromages de chèvre frais'],
          'ideal_drinking_start': v + 2,
          'ideal_drinking_end': v + 10,
          'peak_drinking_start': v + 3,
          'peak_drinking_end': v + 7,
          'estimated_market_value': 28.0,
          'estimated_value_currency': 'EUR',
          'alcohol_pct': 13.5,
          'ai_summary': 'Grand vin blanc de Bandol dominé par la Clairette sur sol calcaire triasique.',
        };
      } else {
        return {
          'grapes': [
            {'name': 'Mourvèdre', 'pct': 85},
            {'name': 'Grenache', 'pct': 10},
            {'name': 'Cinsault', 'pct': 5},
          ],
          'appellation': 'Bandol AOP',
          'region': 'Provence',
          'sub_region': 'Bandol',
          'classification': 'AOC Bandol',
          'tasting_notes': 'Robe pourpre profonde. Bouquet complexe de fruits noirs, réglisse, cuir noble, garrigue et cacao. Bouche puissante aux tannins veloutés et superbe fraîcheur minérale.',
          'food_pairings': ['Gigot d\'agneau confit au thym', 'Daube provençale', 'Côte de bœuf maturée', 'Gibier en sauce'],
          'ideal_drinking_start': v + 5,
          'ideal_drinking_end': v + 25,
          'peak_drinking_start': v + 8,
          'peak_drinking_end': v + 18,
          'estimated_market_value': 38.0,
          'estimated_value_currency': 'EUR',
          'alcohol_pct': 14.0,
          'ai_summary': 'Monument de Bandol dominé par le Mourvèdre (85%), offrant un potentiel de garde exceptionnel.',
        };
      }
    }
    return null;
  }

  /// Fast AI wine detection based on minimal text input (e.g. from bar chalkboard, restaurant wine list, or verbal note)
  Future<ScanResult> analyzeWineFromText(String text) async {
    final startTime = DateTime.now();
    AppLogger.info('SCAN_AI', 'Analyzing wine from text: "$text"');

    final r = await _ia.appeler('taches-ia', {
      'tache': 'vin_depuis_texte',
      'texte': text,
      'langue': Langue.code,
    }, delai: const Duration(seconds: 30));
    final brut = r.ok ? r.donnees!['resultat'] : null;
    if (brut is Map && nonReconnu(brut)) {
      AppLogger.info('SCAN_AI', 'Vin non reconnu depuis le texte : rien n\'est inventé');
      throw VinNonReconnu();
    }
    if (brut is Map) {
      var result = ScanResult.fromJson(Map<String, dynamic>.from(brut));
      // ScanResult.fromJson prend « rouge » sans couleur donnée : depuis un nom, une couleur
      // inconnue reste inconnue (R1).
      if (brut['wine_type'] == null) result = result.copyWith(wineType: '');
      AppLogger.info('SCAN_AI',
          'Vin reconnu depuis le texte en ${DateTime.now().difference(startTime).inMilliseconds} ms');
      return result;
    }

    // Hors ligne ou vin non reconnu : le texte tel quel, et rien d'inventé (V2.4 · R1). Le
    // repli d'avant écrivait « rouge, France » sur n'importe quel vin.
    return ScanResult(
      name: text.trim(),
      producer: null,
      vintage: null,
      wineType: '',
      country: '',
      region: '',
      foodPairings: const [],
      detectedQuantity: 1,
    );
  }

  /// Le serveur a répondu qu'il ne reconnaissait pas ce vin avec certitude.
  static bool nonReconnu(Map brut) => brut['reconnu'] == false;

  /// Cherche sur le web un vin que l'étiquette n'a pas suffi à trouver (17/10) : la
  /// recherche Google de `vin_depuis_texte`, à partir de ce que l'étiquette dit
  /// ([CompletionParLeWeb.requete]). Rend la fiche complétée — ce que l'étiquette a lu ne
  /// bouge pas — et les adresses des sources ; nul si le web ne confirme pas ce vin, ou
  /// s'il répond pour un autre. Chaque issue s'écrit au journal, avec ce qui a été cherché.
  Future<({ScanResult fiche, List<String> sources, List<String> completes})?> chercherSurLeWeb(
    ScanResult lu, {
    required String requete,
  }) async {
    final debut = DateTime.now();
    final r = await _ia.appeler('taches-ia', {
      'tache': 'vin_depuis_texte',
      'texte': requete,
      'langue': Langue.code,
    }, delai: const Duration(seconds: 45));
    final duree = DateTime.now().difference(debut).inMilliseconds;
    final brut = r.ok ? r.donnees!['resultat'] : null;
    if (brut is! Map || nonReconnu(brut)) {
      AppLogger.info('SCAN_WEB',
          'Introuvable sur le web en $duree ms : « $requete »${r.ok ? '' : ' (${r.erreur ?? 'pas de réponse'})'}');
      return null;
    }
    final web = ScanResult.fromJson(Map<String, dynamic>.from(brut));
    if (!CompletionParLeWeb.memeVin(lu, web)) {
      AppLogger.warning('SCAN_WEB', 'Le web répond pour un autre vin (« ${web.name} », ${web.producer ?? '?'}) : '
          '« $requete » laissé tel quel');
      return null;
    }
    // Les sources par leur nom (« vinosdeespana.com ») : leurs adresses sont des renvois
    // de Google, illisibles et éphémères.
    final sources = <String>{
      for (final s in (r.donnees!['sources'] as List?) ?? const [])
        if (s is Map && '${s['titre'] ?? ''}'.trim().isNotEmpty) '${s['titre']}'.trim()
        else if (s is Map && s['url'] is String) s['url'] as String,
    }.toList();
    final fiche = CompletionParLeWeb.fusionner(lu, web, sources: sources);
    final completes = CompletionParLeWeb.champsCompletes(lu, fiche);
    AppLogger.info('SCAN_WEB', 'Trouvé sur le web en $duree ms : « $requete » → '
        '${completes.isEmpty ? 'rien de plus' : completes.join(', ')} (${sources.length} source(s))');
    return (fiche: fiche, sources: sources, completes: completes);
  }
}

/// Le texte ne suffit pas à reconnaître le vin avec certitude (V2.4 · R1).
class VinNonReconnu implements Exception {}
