import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/auth_provider.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/domain/user_profile.dart';
import '../../menu_scan/domain/carte_de_la_cave.dart';
import '../../menu_scan/presentation/menu_table_consensus_sheet.dart';
import '../domain/bottle.dart';

/// Choisir ensemble dans la cave (28/10) : la table du restaurant, sur les bouteilles
/// qu'on a chez soi. Les amis rejoignent par le code ou le QR, chacun donne son avis au
/// matchmaker, et l'hôte ouvre la bouteille choisie.
///
/// Remplace l'accord multi-palais de la cave, qui ne connaissait que les convives saisis à
/// la main sur le téléphone de l'hôte.
class ChoisirEnsemble {
  ChoisirEnsemble._();

  static Future<void> ouvrir(
    BuildContext context,
    WidgetRef ref, {
    required List<Bottle> bouteilles,
    required String nomDeLaCave,
  }) async {
    final messager = ScaffoldMessenger.of(context);
    final carte = CarteDeLaCave.depuis(bouteilles, nom: await _nomDeLaTable(ref, nomDeLaCave));
    if (!context.mounted) return;
    if (carte.wines.isEmpty) {
      messager.showSnackBar(SnackBar(
        content: Text(tr('Aucune bouteille de vin en stock dans cette cave.', 'No bottle of wine in stock in this cellar.')),
      ));
      return;
    }
    await MenuTableConsensusSheet.show(context, menu: carte);
  }

  /// Ce que les invités liront en tête de la table : « La cave de Flavien », plutôt que le
  /// nom que l'hôte donne à sa cave (« Ma cave », qui se lirait chez eux comme la leur).
  static Future<String> _nomDeLaTable(WidgetRef ref, String nomDeLaCave) async {
    String? prenom;
    try {
      final compte = ref.read(currentUserProvider);
      if (compte != null && !compte.isAnonymous) {
        final profil = await ref.read(authRepositoryProvider).getProfile(compte.id).timeout(const Duration(seconds: 3));
        prenom = profil?.displayName.trim();
        if (UserProfile.estUnNomParDefaut(prenom)) prenom = (compte.userMetadata?['display_name'] as String?)?.trim();
      }
    } catch (_) {
      // Sans réseau ni profil lisible : le nom de la cave.
    }
    if (UserProfile.estUnNomParDefaut(prenom)) return nomDeLaCave;
    return tr('La cave de {prenom}', '{prenom}\'s cellar', {'prenom': prenom});
  }
}
