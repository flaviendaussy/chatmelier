import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/providers/supabase_provider.dart';
import '../../shared/services/liens_des_stores.dart';
import '../../shared/utils/app_logger.dart';
import '../../shared/utils/langue.dart';

/// La version que l'app propose d'installer (`app_config.version_disponible`, migration 072).
///
/// Elle se refuse toujours : une app publiée ne bloque personne. (Pendant la phase de test, jusqu'à
/// la 88, `version_minimale_test` arrêtait les anciennes versions et renvoyait l'iPhone à TestFlight.)
///
/// Une version par plateforme (08/10) : Android lit `build` et `lien` (Play Store) ; l'iPhone lit
/// `build_ios`. Les deux magasins ne publient pas le même jour : sans `build_ios`, ou tant que le
/// lien de l'App Store n'est pas connu, aucun iPhone n'est sollicité.
class VersionDisponible {
  final int build;
  final String lien;
  final String? message;
  final int? buildIos;
  final String? lienIos;

  static const playStore = 'https://play.google.com/store/apps/details?id=com.chatmelier.chatmelier';

  const VersionDisponible({required this.build, this.lien = playStore, this.message, this.buildIos, this.lienIos});

  static bool _estUnLienPlayStore(Object? l) =>
      l is String && (l.startsWith('https://play.google.com/') || l.startsWith('market://'));
  static bool _estUnLienAppStore(Object? l) => l is String && l.startsWith('https://apps.apple.com/');

  /// [appStore] : le lien de `app_config.liens_stores`, quand le réglage n'en porte pas un vrai.
  static VersionDisponible? depuis(Object? valeur, {String? appStore}) {
    if (valeur is! Map) return null;
    final build = valeur['build'];
    if (build is! num) return null;
    final lien = valeur['lien'];
    final buildIos = valeur['build_ios'];
    final lienIos = valeur['lien_ios'];
    return VersionDisponible(
      build: build.toInt(),
      lien: _estUnLienPlayStore(lien) ? lien as String : playStore,
      message: valeur['message'] as String?,
      buildIos: buildIos is num ? buildIos.toInt() : null,
      lienIos: _estUnLienAppStore(lienIos) ? lienIos as String : (_estUnLienAppStore(appStore) ? appStore : null),
    );
  }

  /// Le build proposé sur cette plateforme, ou nul : rien à proposer.
  int? pour({required bool iphone}) => iphone ? (lienIos == null ? null : buildIos) : build;

  String? lienPour({required bool iphone}) => iphone ? lienIos : lien;
}

/// Le numéro de build d'une version « 1.4.0+70 » ; nul pour un build de développement.
int? numeroDeBuild(String version) {
  final plus = version.lastIndexOf('+');
  if (plus < 0) return null;
  return int.tryParse(version.substring(plus + 1));
}

/// Une version plus récente est-elle disponible ? Jamais sans réglage lu, ni pour un build sans
/// numéro (développement) : dans le doute, on ne dit rien.
bool plusRecenteDisponible(String version, VersionDisponible? disponible, {bool iphone = false}) {
  final build = numeroDeBuild(version);
  final propose = disponible?.pour(iphone: iphone);
  if (propose == null || build == null) return false;
  return build < propose;
}

/// L'app installée tourne sur un iPhone.
bool get surIphone => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

final versionDisponibleProvider = FutureProvider<VersionDisponible?>((ref) async {
  // Le web n'a pas de magasin : une page restée ouverte se voit proposer de se recharger (`PageWebAJour`).
  if (kIsWeb) return null;
  try {
    final client = ref.read(supabaseProvider);
    final ligne = await client
        .from('app_config')
        .select('valeur')
        .eq('cle', 'version_disponible')
        .maybeSingle()
        .timeout(const Duration(seconds: 6));
    return VersionDisponible.depuis(ligne?['valeur'], appStore: surIphone ? await LiensDesStores.appStore(client) : null);
  } catch (e) {
    AppLogger.info('VERSION', 'Version disponible illisible : $e');
    return null;
  }
});

/// « Une nouvelle version est disponible », sans bloquer (V2.5, 17/10).
///
/// Flavien : « est-ce que tu peux implémenter maintenant le prompt qui prévient qu'une
/// nouvelle version est dispo ? jld semble en utiliser une vieille » — la 74, deux semaines
/// après la 81. Une fois par jour au plus, jusqu'à la mise à jour ; jamais pour un build de
/// développement ; sur l'iPhone, seulement si une version iPhone est annoncée.
class PropositionDeMiseAJour {
  static const cle = 'maj_proposee';

  static String _marque(int build, DateTime jour) => '$build|${jour.year}-${jour.month}-${jour.day}';

  /// Faut-il la proposer ? Une version plus récente est disponible sur cette plateforme, et
  /// on ne l'a pas déjà proposée aujourd'hui.
  static bool aProposer(
    String versionInstallee,
    VersionDisponible? disponible, {
    required bool iphone,
    required DateTime maintenant,
    String? dejaProposee,
  }) {
    if (!plusRecenteDisponible(versionInstallee, disponible, iphone: iphone)) return false;
    return dejaProposee != _marque(disponible!.pour(iphone: iphone)!, maintenant);
  }

  /// La propose si besoin ; vrai si elle s'est affichée.
  static Future<bool> montrerSiBesoin(
    BuildContext context,
    VersionDisponible? disponible, {
    String versionInstallee = versionApp,
    bool? iphone,
    DateTime? maintenant,
  }) async {
    final surUnIphone = iphone ?? surIphone;
    final jour = maintenant ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    if (!aProposer(versionInstallee, disponible,
        iphone: surUnIphone, maintenant: jour, dejaProposee: prefs.getString(cle))) {
      return false;
    }
    if (!context.mounted) return false;
    final build = disponible!.pour(iphone: surUnIphone)!;
    await prefs.setString(cle, _marque(build, jour));
    AppLogger.info('VERSION', 'Mise à jour proposée : installée $versionInstallee, disponible build $build');
    if (!context.mounted) return false;
    final accepte = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => FeuilleDeMiseAJour(
        disponible: disponible,
        versionInstallee: versionInstallee,
        iphone: surUnIphone,
      ),
    );
    AppLogger.info('VERSION', accepte == true ? 'Mise à jour : vers le magasin' : 'Mise à jour : plus tard');
    if (accepte == true) {
      await launchUrl(Uri.parse(disponible.lienPour(iphone: surUnIphone)!), mode: LaunchMode.externalApplication);
    }
    return true;
  }
}

/// La feuille « Une nouvelle version est disponible ». Rend vrai pour mettre à jour.
class FeuilleDeMiseAJour extends StatelessWidget {
  final VersionDisponible disponible;
  final String versionInstallee;
  final bool iphone;

  const FeuilleDeMiseAJour({super.key, required this.disponible, required this.versionInstallee, required this.iphone});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final message = (disponible.message ?? '').trim();
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1724) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(Icons.system_update, color: Color(0xFF8B1E3F), size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(tr('Une nouvelle version est disponible', 'A new version is available'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              message.isNotEmpty
                  ? message
                  : tr('Chatmelier a changé depuis votre version : la mise à jour apporte les dernières nouveautés et corrections.',
                      'Chatmelier has changed since your version: the update brings the latest features and fixes.'),
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Installée : {installee} · disponible : build {build}', 'Installed: {installee} · available: build {build}',
                  {'installee': versionInstallee, 'build': disponible.pour(iphone: iphone)}),
              style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white54 : Colors.black45),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(tr('Plus tard', 'Later')),
                ),
                const Spacer(),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
                  onPressed: () => Navigator.of(context).pop(true),
                  icon: Icon(iphone ? Icons.apple : Icons.shop, size: 18),
                  label: Text(iphone ? tr('Ouvrir l\'App Store', 'Open the App Store') : tr('Mettre à jour', 'Update')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
