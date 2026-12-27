import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/utils/app_logger.dart';

/// Groupe de convives mémorisé (ex. « Parents », « Amis du vendredi »), réutilisable
/// en un tap dans *Choisir ensemble* (cave), *Consensus de table* (resto) et *Avec qui ?* (rayon).
class GroupeConvives {
  final String id;
  final String nom;
  final List<String> membresIds;
  final List<String> nomsMembres;
  final DateTime creeLe;

  const GroupeConvives({
    required this.id,
    required this.nom,
    required this.membresIds,
    this.nomsMembres = const [],
    required this.creeLe,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'membresIds': membresIds,
        'nomsMembres': nomsMembres,
        'creeLe': creeLe.toIso8601String(),
      };

  factory GroupeConvives.fromJson(Map<String, dynamic> json) => GroupeConvives(
        id: (json['id'] ?? '').toString(),
        nom: (json['nom'] ?? '').toString().trim(),
        membresIds: [for (final x in (json['membresIds'] as List? ?? const [])) '$x'],
        nomsMembres: [for (final x in (json['nomsMembres'] as List? ?? const [])) '$x'],
        creeLe: DateTime.tryParse('${json['creeLe'] ?? ''}') ?? DateTime.now(),
      );
}

/// Stocke localement jusqu'à 12 groupes de convives dans `SharedPreferences`.
class GroupesConvivesNotifier extends StateNotifier<List<GroupeConvives>> {
  static const String clePrefs = 'chatmelier_groupes_convives_v1';
  static const int maxGroupes = 12;

  GroupesConvivesNotifier({bool autoCharger = true}) : super(const []) {
    if (autoCharger) charger();
  }

  Future<void> charger() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final brut = prefs.getString(clePrefs);
      if (brut == null || brut.isEmpty) {
        state = const [];
        return;
      }
      final liste = jsonDecode(brut);
      if (liste is! List) return;
      final groupes = <GroupeConvives>[];
      for (final item in liste) {
        if (item is! Map) continue;
        final g = GroupeConvives.fromJson(Map<String, dynamic>.from(item));
        if (g.id.isNotEmpty && g.nom.isNotEmpty && g.membresIds.isNotEmpty) {
          groupes.add(g);
        }
      }
      state = groupes;
    } catch (e) {
      AppLogger.warning('GROUPES_CONVIVES', 'Groupes illisibles : $e');
    }
  }

  Future<GroupeConvives?> enregistrerGroupe({
    required String nom,
    required List<String> membresIds,
    List<String> nomsMembres = const [],
  }) async {
    final propre = nom.trim();
    if (propre.isEmpty || membresIds.isEmpty) return null;
    final idsUniques = <String>{...membresIds}.toList();
    final existants = [
      for (final g in state)
        if (g.nom.trim().toLowerCase() != propre.toLowerCase()) g,
    ];
    final nouveau = GroupeConvives(
      id: const Uuid().v4(),
      nom: propre,
      membresIds: idsUniques,
      nomsMembres: nomsMembres,
      creeLe: DateTime.now(),
    );
    final misAJour = [nouveau, ...existants].take(maxGroupes).toList();
    state = misAJour;
    await _sauvegarder(misAJour);
    return nouveau;
  }

  Future<void> supprimerGroupe(String id) async {
    final restants = [for (final g in state) if (g.id != id) g];
    state = restants;
    await _sauvegarder(restants);
  }

  Future<void> _sauvegarder(List<GroupeConvives> groupes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(clePrefs, jsonEncode([for (final g in groupes) g.toJson()]));
    } catch (e) {
      AppLogger.warning('GROUPES_CONVIVES', 'Sauvegarde impossible : $e');
    }
  }
}

final groupesConvivesProvider =
    StateNotifierProvider<GroupesConvivesNotifier, List<GroupeConvives>>(
  (_) => GroupesConvivesNotifier(),
);
