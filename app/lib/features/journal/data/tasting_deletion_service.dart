import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/utils/langue.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../checkout/data/post_tasting_notification_service.dart';
import '../../auth/domain/taste_evidence.dart';
import '../../auth/domain/taste_undo.dart';
import '../../offline/data/coupure_reseau.dart';
import '../../offline/data/offline_storage_service.dart';
import '../../offline/domain/offline_action.dart';
import '../../offline/presentation/sync_provider.dart';

/// Ce qu'une suppression a réellement fait.
class ResultatSuppression {
  /// La ligne a disparu du serveur (ou n'y avait jamais été écrite).
  final bool supprimeeEnLigne;

  /// Faute de réseau, la suppression attend dans la file : elle partira avec le reste.
  final bool enAttente;

  /// Profils dont une conviction a été rendue à son état antérieur.
  final int profilsTouches;

  /// Ce qui n'a pas pu être défait, en clair — vide si tout l'a été.
  final List<String> restes;

  const ResultatSuppression({
    required this.supprimeeEnLigne,
    this.enAttente = false,
    required this.profilsTouches,
    required this.restes,
  });

  bool get complete => restes.isEmpty;
}

/// Supprime une dégustation, partout où elle a laissé quelque chose.
///
/// Une dégustation n'est pas une ligne : c'est une ligne, une entrée de cache, parfois une
/// action en attente de synchronisation, et des traces dans un ou plusieurs profils de
/// goût. N'effacer que la ligne laisserait le journal vide et le profil toujours convaincu
/// — le contraire de ce qu'on demande quand on supprime.
class TastingDeletionService {
  final SupabaseClient _client;
  final OfflineStorageService _offline;
  final TasteProfileService _profils;

  /// Après la suppression : éteindre la relance de cette dégustation (05/12). Facultatif (les essais s'en
  /// passent) ; un échec n'empêche rien.
  final Future<void> Function(String tastingId)? apresSuppression;

  TastingDeletionService(this._client, this._offline, this._profils, {this.apresSuppression});

  Future<ResultatSuppression> supprimer(String tastingId) async {
    // La bouteille de la dégustation, lue avant qu'elle disparaisse du cache : sa relance s'éteint aussi.
    String? bouteilleDeLaDegustation;
    try {
      bouteilleDeLaDegustation = _offline
          .getCachedTastings()
          .where((t) => t['id']?.toString() == tastingId)
          .map((t) => t['bottle_id']?.toString())
          .firstOrNull;
    } catch (_) {}
    // 1. Ce qui attend dans la file, sinon la prochaine synchronisation la ressusciterait. La
    //    dégustation y porte l'identifiant de son action, ou le cite (`tasting_id`).
    var enCours = false;
    for (final a in _offline.getQueue()) {
      if (a.id != tastingId && a.data['tasting_id']?.toString() != tastingId) continue;
      if (a.type == OfflineActionType.deleteTasting) continue;
      enCours = enCours || a.status == OfflineActionStatus.syncing;
      final bouteille = a.data['bottle_id']?.toString() ?? '';
      final aDecompter = a.type == OfflineActionType.consumeBottle &&
          bouteille.isNotEmpty &&
          a.data['is_external'] != true &&
          a.data[OfflineAction.bouteilleDecompteeKey] != true;
      if (aDecompter) {
        // La bouteille est bien sortie de la cave : seule la dégustation s'efface.
        await _offline.updateAction(a.copyWith(data: {...a.data, OfflineAction.sansDegustationKey: true}));
      } else {
        await _offline.removeAction(a.id);
      }
    }

    // 2. Le serveur. La RLS borne déjà la suppression aux lignes de la personne ; un échec
    //    réseau ne doit pas empêcher le reste, mais doit être dit.
    var enLigne = false;
    var enAttente = false;
    try {
      await _client.from('tasting_log').delete().eq('id', tastingId);
      enLigne = true;
    } catch (e) {
      AppLogger.warning('TASTING_DELETE', 'Suppression distante impossible ($tastingId): $e');
      enAttente = estUneCoupureReseau(e);
    }
    // Hors ligne, ou la dégustation part en ce moment même : la suppression suit dans la file.
    if (enAttente || enCours) {
      await _offline.queueAction(OfflineAction(type: OfflineActionType.deleteTasting, data: {'tasting_id': tastingId}));
    }

    // 3. Le cache local, sinon le journal continue de l'afficher.
    final cache = _offline.getCachedTastings()
      ..removeWhere((t) => t['id']?.toString() == tastingId);
    await _offline.saveCachedTastings(cache);

    // 4. Les profils de goût. Chaque profil a pu recevoir sa propre part de la dégustation
    //    (les convives goûtent le même vin), donc on les passe tous.
    final registre = await TasteEvidenceLedger.ouvrir();
    final contributions = registre.pourDegustation(tastingId);
    final restes = <String>[];
    var touches = 0;

    if (contributions.isNotEmpty) {
      final profils = await _profils.getProfiles();
      for (final p in profils) {
        final r = TasteUndo.annuler(
          profil: p,
          contributions: contributions,
          registre: registre,
        );
        if (r.defaites.isEmpty && r.nonDefaites.isEmpty) continue;
        if (r.defaites.isNotEmpty) {
          await _profils.updateProfile(r.profil);
          touches++;
        }
        for (final c in r.nonDefaites) {
          if (!restes.contains(c)) restes.add(c);
        }
      }
      await registre.retirer(tastingId);
    }

    AppLogger.info('TASTING_DELETE',
        'Dégustation $tastingId supprimée (en ligne: $enLigne, profils: $touches, '
        'non défait: ${restes.length})');

    try {
      await apresSuppression?.call(tastingId);
      if ((bouteilleDeLaDegustation ?? '').isNotEmpty) await apresSuppression?.call(bouteilleDeLaDegustation!);
    } catch (e) {
      AppLogger.warning('DELETION', 'Relance non éteinte : $e');
    }
    return ResultatSuppression(
      supprimeeEnLigne: enLigne,
      enAttente: enAttente,
      profilsTouches: touches,
      restes: restes,
    );
  }

  /// Dit, en clair, ce qui n'a pas pu être défait.
  ///
  /// Une liste de clés techniques ne dit rien à personne ; et taire la limite ferait croire
  /// à une suppression complète qui n'a pas eu lieu.
  static String? phraseDesRestes(List<String> restes) {
    if (restes.isEmpty) return null;
    final noms = restes.map(_nomDeLaCible).toSet().toList();
    final liste = noms.length == 1 ? noms.first : '${noms.take(noms.length - 1).join(', ')}${tr(' et ', ' and ')}${noms.last}';
    return noms.length == 1
        ? tr('Votre goût pour {liste} a évolué depuis : il reste tel quel.',
            'Your taste for {liste} has changed since: it stays as it is.', {'liste': liste})
        : tr('Vos goûts pour {liste} ont évolué depuis : ils restent tels quels.',
            'Your tastes for {liste} have changed since: they stay as they are.', {'liste': liste});
  }

  /// `axe:acidity` (palais d'avant la V2.6) ou `axe:blanc:acidity` (palais d'une famille).
  static String _nomDeLaCible(String cible) {
    final morceaux = cible.replaceFirst('axe:', '').split(':');
    final nom = switch (morceaux.last) {
      'acidity' => tr('la fraîcheur', 'freshness'),
      'sweetness' => tr('la douceur', 'sweetness'),
      'body' => tr('le corps', 'body'),
      'tannin' => tr('les tanins', 'tannins'),
      'oak' => tr('le boisé', 'oak'),
      'evolution' => tr('l\'évolution', 'maturity'),
      'ripeFruit' => tr('le fruit mûr', 'ripe fruit'),
      'spice' => tr('les épices', 'spice'),
      'freshFruit' => tr('le fruit frais', 'fresh fruit'),
      'minerality' => tr('la minéralité', 'minerality'),
      _ => cible,
    };
    if (morceaux.length < 2) return nom;
    return morceaux.first == 'rouge'
        ? tr('{nom} des rouges', '{nom} in reds', {'nom': nom})
        : tr('{nom} des blancs', '{nom} in whites', {'nom': nom});
  }
}


final tastingDeletionServiceProvider = Provider<TastingDeletionService>((ref) {
  return TastingDeletionService(
    ref.read(supabaseProvider),
    ref.read(offlineStorageServiceProvider),
    ref.read(tasteProfileServiceProvider),
    apresSuppression: (id) => ref.read(postTastingNotificationProvider).dismiss(id),
  );
});
