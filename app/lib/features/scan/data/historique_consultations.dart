import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/scan_result.dart';
import '../../../shared/providers/auth_provider.dart';

/// Une fiche consultée : ce que la lecture a rendu, quand, et chez quel magasin (07/12).
class FicheConsultee {
  final ScanResult vin;
  final DateTime quand;
  final String? magasin;
  const FicheConsultee(this.vin, this.quand, {this.magasin});

  Map<String, dynamic> toJson() => {
        'vin': vin.toJson(),
        'quand': quand.toIso8601String(),
        if (magasin != null) 'magasin': magasin,
      };

  static FicheConsultee? depuis(Object? j) {
    if (j is! Map) return null;
    try {
      final vin = ScanResult.fromJson(Map<String, dynamic>.from(j['vin'] as Map));
      if (vin.name.trim().isEmpty) return null;
      final magasin = j['magasin'] is String && (j['magasin'] as String).trim().isNotEmpty ? (j['magasin'] as String).trim() : null;
      return FicheConsultee(vin, DateTime.tryParse('${j['quand']}') ?? DateTime.now(), magasin: magasin);
    } catch (_) {
      return null;
    }
  }
}

/// Les vins consultés récemment (05/12) : sur ce téléphone seulement, jamais en base, quarante au plus (07/12 :
/// de quoi retrouver ce qu'un magasin avait conseillé), sans
/// doublon (même nom, même domaine, même millésime : la plus récente reste), vidés à la déconnexion
/// (`NettoyageDeSession.clesDuCompte`). Revoir la fiche d'un vin déjà lu ne coûte aucune lecture.
class HistoriqueConsultations {
  static const cle = 'chatmelier_consultations_recentes_v1';
  static const maximum = 40;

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

  /// En tête de liste ; un vin déjà là remonte au lieu de se répéter. Sans [magasin] dit, il garde le sien.
  Future<List<FicheConsultee>> ajouter(ScanResult vin, {DateTime? quand, String? magasin}) async {
    if (vin.name.trim().isEmpty) return lire();
    final identite = _identite(vin);
    final avant = lire();
    final deja = avant.where((f) => _identite(f.vin) == identite).firstOrNull;
    final liste = [
      FicheConsultee(vin, quand ?? DateTime.now(), magasin: magasin ?? deja?.magasin),
      for (final f in avant)
        if (_identite(f.vin) != identite) f,
    ].take(maximum).toList();
    await _ecrire(liste);
    return liste;
  }

  Future<void> _ecrire(List<FicheConsultee> liste) =>
      _prefs.setString(cle, jsonEncode([for (final f in liste) f.toJson()]));

  /// Le magasin noté pour ce vin, s'il y en a un.
  String? magasinDe(ScanResult vin) {
    final identite = _identite(vin);
    return lire().where((f) => _identite(f.vin) == identite).firstOrNull?.magasin;
  }

  /// Note le magasin de ce vin ; s'il n'est pas encore dans la liste, il y entre.
  Future<void> noterLeMagasin(ScanResult vin, String magasin) async {
    final identite = _identite(vin);
    final avant = lire();
    if (!avant.any((f) => _identite(f.vin) == identite)) {
      await ajouter(vin, magasin: magasin);
      return;
    }
    await _ecrire([
      for (final f in avant)
        _identite(f.vin) == identite ? FicheConsultee(f.vin, f.quand, magasin: magasin) : f,
    ]);
  }

  /// Les magasins de la liste, du plus récent au plus ancien, sans doublon.
  static List<String> magasins(List<FicheConsultee> fiches) => {
        for (final f in fiches)
          if (f.magasin != null) f.magasin!,
      }.toList();

  Future<void> vider() => _prefs.remove(cle);
}

final historiqueConsultationsProvider = FutureProvider<List<FicheConsultee>>((ref) async {
  // Un autre compte sur ce téléphone : la liste se relit (la clé a été vidée à la déconnexion).
  try {
    ref.watch(currentUserProvider);
  } catch (_) {}
  return HistoriqueConsultations(await SharedPreferences.getInstance()).lire();
});
