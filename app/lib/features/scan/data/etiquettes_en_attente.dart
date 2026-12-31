import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/providers/premium_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/accord_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../monetization/domain/reglages_de_la_pub.dart';
import '../domain/mode_de_scan.dart';
import '../domain/scan_result.dart';
import 'scan_service.dart';

/// Une étiquette photographiée sans réseau, gardée sur le téléphone.
class EtiquetteEnAttente {
  /// L'empreinte de la photo : la même photo ne se garde pas deux fois.
  final String id;
  final ModeDeScan mode;
  final DateTime prise;

  /// Les lectures tentées en arrière-plan et refusées par le serveur.
  final int essais;

  /// Le vin, une fois l'étiquette lue.
  final String? nom;
  final bool lue;

  /// Lue pendant que la personne faisait autre chose : à annoncer.
  final bool lueEnFond;

  /// En train d'être lue ; jamais écrit.
  final bool enLecture;

  const EtiquetteEnAttente({
    required this.id,
    required this.mode,
    required this.prise,
    this.essais = 0,
    this.nom,
    this.lue = false,
    this.lueEnFond = false,
    this.enLecture = false,
  });

  EtiquetteEnAttente copie({int? essais, String? nom, bool? lue, bool? lueEnFond, bool? enLecture}) => EtiquetteEnAttente(
        id: id,
        mode: mode,
        prise: prise,
        essais: essais ?? this.essais,
        nom: nom ?? this.nom,
        lue: lue ?? this.lue,
        lueEnFond: lueEnFond ?? this.lueEnFond,
        enLecture: enLecture ?? this.enLecture,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'mode': mode.code,
        'prise': prise.toIso8601String(),
        if (essais > 0) 'essais': essais,
        if (nom != null) 'nom': nom,
        if (lue) 'lue': true,
        if (lueEnFond) 'lue_en_fond': true,
      };

  static EtiquetteEnAttente? depuis(Object? json) {
    if (json is! Map) return null;
    final id = '${json['id'] ?? ''}';
    if (!RegExp(r'^[0-9a-f]{16,64}$').hasMatch(id)) return null;
    return EtiquetteEnAttente(
      id: id,
      mode: ModeDeScan.depuis(json['mode']?.toString()),
      prise: DateTime.tryParse('${json['prise']}') ?? DateTime.now(),
      essais: json['essais'] is int ? json['essais'] as int : 0,
      nom: json['nom']?.toString(),
      lue: json['lue'] == true,
      lueEnFond: json['lue_en_fond'] == true,
    );
  }
}

/// Les étiquettes photographiées sans réseau (31/12).
///
/// Le 28/12, une étiquette photographiée dans une cave sans réseau n'a pas été lue, et la photo était perdue : il a
/// fallu la reprendre. Elle se garde maintenant sur le téléphone, et se lit au retour du réseau. Un geste suffit alors
/// pour ouvrir la fiche dans le mode où elle avait été prise (cave, consulter, déguster).
///
/// Dans un navigateur, rien n'est gardé : il n'y a pas de dossier où l'écrire.
class EtiquettesEnAttente extends StateNotifier<List<EtiquetteEnAttente>> {
  EtiquettesEnAttente({
    required Future<ScanResult?> Function(Uint8List photo) lire,
    Future<Directory> Function()? dossier,
    bool? surLeWeb,
    DateTime Function()? maintenant,
  })  : _lire = lire,
        _parent = dossier ?? getApplicationSupportDirectory,
        _surLeWeb = surLeWeb ?? kIsWeb,
        _maintenant = maintenant ?? DateTime.now,
        super(const []) {
    pret = _charger();
  }

  /// Suit le compte (`NettoyageDeSession.clesDuCompte`).
  static const cle = 'chatmelier_etiquettes_en_attente_v1';

  /// Une cave entière photographiée d'affilée, sans remplir le téléphone.
  static const auPlus = 30;
  static const _essaisAuPlus = 3;
  static const _entreDeuxPasses = Duration(minutes: 1);

  /// Rend le vin lu ; `null` si la lecture ne peut pas partir seule (accord, compte, vidéo).
  final Future<ScanResult?> Function(Uint8List photo) _lire;
  final Future<Directory> Function() _parent;
  final bool _surLeWeb;
  final DateTime Function() _maintenant;

  late final Future<void> pret;
  Directory? _dossier;
  bool _enPasse = false;
  DateTime? _dernierePasse;

  Future<Directory> _ouvrirLeDossier() async =>
      _dossier ??= await Directory('${(await _parent()).path}/etiquettes').create(recursive: true);

  Future<void> _charger() async {
    if (_surLeWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(cle);
      final liste = brut == null ? null : jsonDecode(brut);
      final dossier = await _ouvrirLeDossier();
      final lues = <EtiquetteEnAttente>[
        if (liste is List)
          for (final j in liste)
            if (EtiquetteEnAttente.depuis(j) case final e?)
              if (File('${dossier.path}/${e.id}.jpg').existsSync()) e,
      ];
      if (mounted) state = lues;
      _balayer(dossier, prefs);
    } catch (e) {
      AppLogger.warning('SCAN_ATTENTE', 'Étiquettes gardées illisibles : $e');
    }
  }

  /// Les photos que plus aucune liste ne nomme, celles des autres comptes de ce téléphone comprises.
  void _balayer(Directory dossier, SharedPreferences prefs) {
    final nommees = [for (final k in prefs.getKeys()) if (prefs.get(k) case final String v) v].join('\n');
    for (final f in dossier.listSync().whereType<File>()) {
      final id = f.uri.pathSegments.last.split('.').first;
      if (!nommees.contains(id)) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _ecrire(List<EtiquetteEnAttente> liste) async {
    if (!mounted) return;
    state = liste;
    try {
      await (await SharedPreferences.getInstance()).setString(cle, jsonEncode([for (final e in liste) e.toJson()]));
    } catch (e) {
      AppLogger.warning('SCAN_ATTENTE', 'Liste des étiquettes non écrite : $e');
    }
  }

  static String empreinte(Uint8List photo) => sha256.convert(photo).toString().substring(0, 32);

  static Future<Uint8List?> _photo(Uint8List? octets, String chemin) async {
    if (octets != null && octets.isNotEmpty) return octets;
    if (chemin.isEmpty || chemin.startsWith('http')) return null;
    try {
      return await File(chemin).readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// Garde la photo. Rend faux quand rien n'a pu l'être : l'écran ne promet alors rien.
  Future<bool> garder({Uint8List? octets, String chemin = '', required ModeDeScan mode}) async {
    if (_surLeWeb) return false;
    try {
      await pret;
      final photo = await _photo(octets, chemin);
      if (photo == null) return false;
      final id = empreinte(photo);
      if (state.any((e) => e.id == id)) return true;
      if (state.length >= auPlus) {
        AppLogger.info('SCAN_ATTENTE', 'Déjà $auPlus étiquettes en attente : celle-ci n\'est pas gardée');
        return false;
      }
      await File('${(await _ouvrirLeDossier()).path}/$id.jpg').writeAsBytes(photo, flush: true);
      await _ecrire([EtiquetteEnAttente(id: id, mode: mode, prise: _maintenant()), ...state]);
      AppLogger.info('SCAN_ATTENTE', 'Étiquette gardée sans réseau (${mode.code}), ${state.length} en attente');
      return true;
    } catch (e) {
      AppLogger.warning('SCAN_ATTENTE', 'Étiquette non gardée : $e');
      return false;
    }
  }

  /// Le fichier d'une étiquette, pour sa vignette.
  File? fichier(String id) => _dossier == null ? null : File('${_dossier!.path}/$id.jpg');

  Future<Uint8List?> octets(String id) async => _photo(null, '${(await _ouvrirLeDossier()).path}/$id.jpg');

  /// Lue à l'écran. Elle reste dans la liste jusqu'à ce que la bouteille ou la dégustation soit enregistrée :
  /// refermer la fiche ne perd pas la photo.
  Future<void> noterLue(ScanResult vin, {Uint8List? octets, String chemin = ''}) async {
    final id = await _idConnu(octets, chemin);
    if (id == null) return;
    await _ecrire([for (final e in state) e.id == id ? e.copie(lue: true, nom: titre(vin)) : e]);
  }

  /// Enregistrée, ou consultée : la photo n'attend plus.
  Future<void> ranger({Uint8List? octets, String chemin = ''}) async {
    final id = await _idConnu(octets, chemin);
    if (id != null) await supprimer(id);
  }

  Future<String?> _idConnu(Uint8List? octets, String chemin) async {
    await pret;
    // Rien en attente, le cas de presque tous les scans : la photo n'est même pas relue.
    if (state.isEmpty) return null;
    final photo = await _photo(octets, chemin);
    final id = photo == null ? null : empreinte(photo);
    return state.any((e) => e.id == id) ? id : null;
  }

  Future<void> supprimer(String id) async {
    await _ecrire([for (final e in state) if (e.id != id) e]);
    try {
      final f = fichier(id);
      if (f != null && f.existsSync()) f.deleteSync();
    } catch (_) {/* le prochain balayage */}
  }

  static String? titre(ScanResult vin) {
    final nom = vin.name.trim();
    if (nom.isEmpty || const {'inconnu', 'unknown', 'non reconnu', 'vin inconnu', 'vin'}.contains(nom.toLowerCase())) return null;
    return [nom, if (vin.vintage != null) '${vin.vintage}'].join(' ');
  }

  bool _aLire(EtiquetteEnAttente e) => !e.lue && e.essais < _essaisAuPlus;

  /// Le réseau est là : ce qui attend se lit, l'une après l'autre. Appelé à chaque sonde qui répond ; une passe par
  /// minute au plus.
  Future<void> lireCeQuiAttend() async {
    if (_surLeWeb || _enPasse || !mounted) return;
    await pret;
    final maintenant = _maintenant();
    final avant = _dernierePasse;
    if (_enPasse || !mounted || !state.any(_aLire)) return;
    if (avant != null && maintenant.difference(avant) < _entreDeuxPasses) return;
    _enPasse = true;
    _dernierePasse = maintenant;
    try {
      final ids = [for (final e in state) if (_aLire(e)) e.id];
      state = [for (final e in state) ids.contains(e.id) ? e.copie(enLecture: true) : e];
      for (final id in ids) {
        if (!mounted) return;
        if (!state.any((e) => e.id == id && !e.lue)) continue;
        final photo = await octets(id);
        if (photo == null) {
          await supprimer(id);
          continue;
        }
        try {
          final vin = await _lire(photo);
          if (vin == null) break;
          await _remplacer(id, (e) => e.copie(lue: true, lueEnFond: true, nom: titre(vin), enLecture: false));
          AppLogger.info('SCAN_ATTENTE', 'Étiquette gardée lue au retour du réseau');
        } on EtiquetteSansReseau {
          break;
        } on CouleurADemander catch (e) {
          await _remplacer(id, (x) => x.copie(lue: true, lueEnFond: true, nom: titre(e.lu), enLecture: false));
        } catch (_) {
          await _remplacer(id, (e) => e.copie(essais: e.essais + 1, enLecture: false));
        }
      }
    } finally {
      _enPasse = false;
      if (mounted) state = [for (final e in state) e.enLecture ? e.copie(enLecture: false) : e];
    }
  }

  Future<void> _remplacer(String id, EtiquetteEnAttente Function(EtiquetteEnAttente) par) =>
      _ecrire([for (final e in state) e.id == id ? par(e) : e]);
}

final etiquettesEnAttenteProvider = StateNotifierProvider<EtiquettesEnAttente, List<EtiquetteEnAttente>>((ref) {
  return EtiquettesEnAttente(lire: (photo) async {
    final supabase = ref.read(supabaseProvider);
    if (supabase.auth.currentUser == null || !await AccordIa.donne()) return null;
    // Une lecture financée par une vidéo ne part pas toute seule : elle attend que la personne l'ouvre.
    if (ReglagesDeLaPub.pubActive && !ref.read(premiumProvider)) return null;
    return ScanService(supabase).analyzeBottleImage(
      imageBytes: photo,
      languageCode: Langue.code,
      onLecture: (_) {},
      demanderLaCouleur: (lu) => throw CouleurADemander(lu),
    );
  });
});
