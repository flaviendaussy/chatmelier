import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/scan_result.dart';
import '../../../shared/providers/auth_provider.dart';

/// Une fiche consultée : ce que la lecture a rendu, et quand.
class FicheConsultee {
  final ScanResult vin;
  final DateTime quand;
  const FicheConsultee(this.vin, this.quand);

  Map<String, dynamic> toJson() => {'vin': vin.toJson(), 'quand': quand.toIso8601String()};

  static FicheConsultee? depuis(Object? j) {
    if (j is! Map) return null;
    try {
      final vin = ScanResult.fromJson(Map<String, dynamic>.from(j['vin'] as Map));
      if (vin.name.trim().isEmpty) return null;
      return FicheConsultee(vin, DateTime.tryParse('${j['quand']}') ?? DateTime.now());
    } catch (_) {
      return null;
    }
  }
}

/// Les vins consultés récemment (05/12) : sur ce téléphone seulement, jamais en base, quinze au plus, sans
/// doublon (même nom, même domaine, même millésime : la plus récente reste), vidés à la déconnexion
/// (`NettoyageDeSession.clesDuCompte`). Revoir la fiche d'un vin déjà lu ne coûte aucune lecture.
class HistoriqueConsultations {
  static const cle = 'chatmelier_consultations_recentes_v1';
  static const maximum = 15;

  final SharedPreferences _prefs;
  HistoriqueConsultations(this._prefs);

  static String _identite(ScanResult v) => [
        v.name,
        v.producer ?? '',
        v.cuveeParcel ?? '',
        '${v.vintage ?? ''}',
        v.wineType,
      ].map((s) => s.trim().toLowerCase()).join('|');

  List<FicheConsultee> lire() {
    final brut = _prefs.getString(cle);
    if (brut == null || brut.isEmpty) return const [];
    try {
      final liste = jsonDecode(brut);
      if (liste is! List) return const [];
      return [
        for (final j in liste)
          if (FicheConsultee.depuis(j) case final f?) f,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// En tête de liste ; un vin déjà là remonte au lieu de se répéter.
  Future<List<FicheConsultee>> ajouter(ScanResult vin, {DateTime? quand}) async {
    if (vin.name.trim().isEmpty) return lire();
    final identite = _identite(vin);
    final liste = [
      FicheConsultee(vin, quand ?? DateTime.now()),
      for (final f in lire())
        if (_identite(f.vin) != identite) f,
    ].take(maximum).toList();
    await _prefs.setString(cle, jsonEncode([for (final f in liste) f.toJson()]));
    return liste;
  }

  Future<void> vider() => _prefs.remove(cle);
}

final historiqueConsultationsProvider = FutureProvider<List<FicheConsultee>>((ref) async {
  // Un autre compte sur ce téléphone : la liste se relit (la clé a été vidée à la déconnexion).
  try {
    ref.watch(currentUserProvider);
  } catch (_) {}
  return HistoriqueConsultations(await SharedPreferences.getInstance()).lire();
});
