import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/wine.dart';
import '../domain/fiche_terroir_models.dart';
import '../domain/fiches_domaines_resolver.dart';

/// Récupère à la demande la fiche culturelle vérifiée d'un domaine (`taches-ia` →
/// `fiche_domaine_culture`), et la garde localement sur l'appareil (30 jours) pour éviter
/// tout double appel réseau.
///
/// Conformité Lot B : les résultats issus de Google Search restent strictement locaux à
/// l'appareil de l'utilisateur et affichent `suggestions_google` via `GoogleSearchSuggestionsBar`.
class FicheDomaineService {
  final FonctionsIa? _iaInjecte;
  static const _prefixe = 'carnet_domaine_v1_';
  static const _ttlJours = 30;

  FicheDomaineService({FonctionsIa? ia}) : _iaInjecte = ia;

  static String cleLocale(Wine vin, String langue) {
    final base = sansAccents(
      '${vin.producer ?? ''}|${vin.appellation ?? ''}|${vin.region}|${vin.country}',
    ).replaceAll(RegExp(r'[^a-z0-9|]+'), '_');
    return '$_prefixe${langue}_$base';
  }

  Future<FicheDomaineCulture?> lireCacheLocal(Wine vin, {String? langue}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(cleLocale(vin, langue ?? Langue.code));
      if (brut == null || brut.isEmpty) return null;
      final map = jsonDecode(brut) as Map<String, dynamic>;
      final sauveLe = DateTime.tryParse('${map['sauve_le'] ?? ''}');
      if (sauveLe == null || DateTime.now().difference(sauveLe).inDays > _ttlJours) {
        return null;
      }
      return FicheDomaineCulture.lire(map['fiche']);
    } catch (e) {
      AppLogger.debug('CARNET_DOMAINE', 'Lecture cache local ignorée : $e');
      return null;
    }
  }

  Future<void> _ecrireCacheLocal(Wine vin, String langue, FicheDomaineCulture fiche) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        cleLocale(vin, langue),
        jsonEncode({
          'sauve_le': DateTime.now().toIso8601String(),
          'fiche': fiche.toJson(),
        }),
      );
    } catch (e) {
      AppLogger.debug('CARNET_DOMAINE', 'Écriture cache local ignorée : $e');
    }
  }

  Future<FicheDomaineCulture?> charger(Wine vin, {bool forcer = false}) async {
    if (!forcer) {
      final embarquee = FichesDomainesResolver.trouverPourVin(vin);
      if (embarquee != null) return embarquee.versFicheCulture();
    }
    final producteur = (vin.producer ?? '').trim();
    if (producteur.isEmpty) return null;
    final langue = Langue.code;
    if (!forcer) {
      final cache = await lireCacheLocal(vin, langue: langue);
      if (cache != null) return cache;
    }

    final ia = _iaInjecte ?? FonctionsIa(Supabase.instance.client);
    try {
      final rep = await ia.appeler(
        'taches-ia',
        {
          'tache': 'fiche_domaine_culture',
          'producteur': producteur,
          'nom': vin.name,
          'appellation': vin.appellation,
          'region': vin.region,
          'pays': vin.country,
          'type': vin.type,
          if (vin.vintage != null) 'millesime': vin.vintage,
          if (vin.ficheDomaineUrl != null) 'fiche_domaine_url': vin.ficheDomaineUrl,
          'langue': langue,
        },
        delai: const Duration(seconds: 40),
      );
      if (!rep.ok || rep.donnees == null) {
        if (rep.limiteAtteinte) {
          throw LimiteIaAtteinte(limite: rep.limite, anonyme: rep.anonyme);
        }
        return null;
      }
      final r = rep.donnees!;
      final fiche = FicheDomaineCulture.lire(
        r['resultat'],
        sourcesBrutes: r['sources'],
        suggestionsGoogle: r['suggestions_google'],
      );
      if (fiche != null && fiche.verifie) {
        await _ecrireCacheLocal(vin, langue, fiche);
      }
      return fiche;
    } catch (e) {
      AppLogger.warning('CARNET_DOMAINE', 'Échec chargement fiche domaine : $e');
      rethrow;
    }
  }
}
