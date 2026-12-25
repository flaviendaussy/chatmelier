import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/notifications_push.dart';
import '../data/local_notification_service.dart';
import '../data/notification_preferences_service.dart';
import '../../../shared/utils/langue.dart';

/// Educational dialog displayed BEFORE the OS notification prompt.
/// Explains why permissions are requested to maximize opt-in rate.
class NotificationPrePermissionDialog extends ConsumerWidget {
  /// Le téléphone les a déjà refusées : le système ne redemandera pas (l'iPhone dès le
  /// premier refus). Le bouton ouvre alors les réglages de l'app — sans quoi il ne faisait
  /// rien, et Caro, sur iPhone, n'aurait jamais pu les rouvrir depuis l'app (23/10).
  final bool refusees;

  const NotificationPrePermissionDialog({super.key, this.refusees = false});

  static Future<bool?> show(BuildContext context, {bool refusees = false}) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => NotificationPrePermissionDialog(refusees: refusees),
    );
  }

  static const _cleDerniereDemande = 'chatmelier_notif_permission_derniere_demande_v1';

  /// Au bon moment (lot N, revu le 22/10) : juste après un geste qui appelle une réponse —
  /// une demande d'ami, une cave partagée, une invitation à noter envoyée ou reçue.
  ///
  /// Tant que les notifications ne sont pas permises, et au plus une fois par semaine. Le
  /// dialogue ne venait qu'une fois par installation, et « Plus tard » valait « jamais » :
  /// Caro, le 22/10, n'a reçu aucune des invitations de la soirée (« pas encore permises » à
  /// chacun de ses lancements).
  static Future<void> auBonMoment(BuildContext context, [WidgetRef? _]) async {
    if (kIsWeb) return;
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final permises = await NotificationsPush.permises() ??
        await conteneur.read(localNotificationServiceProvider).areNotificationsEnabled();
    if (permises) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final derniere = prefs.getInt(_cleDerniereDemande);
      final maintenant = DateTime.now().millisecondsSinceEpoch;
      if (derniere != null && maintenant - derniere < const Duration(days: 7).inMilliseconds) return;
      await prefs.setInt(_cleDerniereDemande, maintenant);
    } catch (_) {}
    final refusees = await NotificationsPush.refusees() ?? false;
    if (!context.mounted) return;
    await show(context, refusees: refusees);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.notifications_active, color: Color(0xFF8B1E3F), size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              tr('Restez informé au bon moment', 'Hear about it at the right moment'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Chatmelier utilise des alertes bien ciblées pour prendre soin de votre cave sans jamais vous spammer :', 'Chatmelier uses a few well-timed alerts to look after your cellar, never to spam you:'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: isDark ? Colors.white70 : Colors.black87,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          _buildFeatureRow(
            context,
            icon: Icons.wine_bar,
            color: const Color(0xFF8B1E3F),
            title: tr('Rappels post-dégustation', 'After-tasting reminders'),
            subtitle: tr('Noter vos impressions après le repas tant que le souvenir est frais.', 'Note your impressions after the meal, while they\'re fresh.'),
          ),
          const SizedBox(height: 12),
          _buildFeatureRow(
            context,
            icon: Icons.hourglass_top,
            color: const Color(0xFFD4AF37),
            title: tr('Alertes d\'apogée', 'Peak alerts'),
            subtitle: tr('Ouvrir vos grands crus au sommet de leur maturité, sans les oublier.', 'Open your best wines at their peak, and never forget them.'),
          ),
          const SizedBox(height: 12),
          _buildFeatureRow(
            context,
            icon: Icons.people_outline,
            color: const Color(0xFF10B981),
            title: tr('Caves partagées & Amis', 'Shared cellars & friends'),
            subtitle: tr('Être prévenu quand un proche ouvre une bouteille ou vous invite.', 'Know when someone close opens a bottle or invites you.'),
          ),
          if (refusees) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF8B1E3F).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.35)),
              ),
              child: Text(
                tr('Elles sont coupées dans les réglages de ce téléphone, qui ne les redemandera plus : '
                    'Réglages → Chatmelier → Notifications → les autoriser.',
                    'They are turned off in this phone\'s settings, which won\'t ask again: '
                    'Settings → Chatmelier → Notifications → allow them.'),
                style: TextStyle(fontSize: 12.5, height: 1.35, color: isDark ? Colors.white : Colors.black87),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.tune, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Vous pouvez désactiver chaque type d\'alerte à tout moment dans votre Profil.', 'You can turn off each kind of alert at any time in your Profile.'),
                    style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        TextButton(
          onPressed: () {
            ref.read(notificationPreferencesProvider.notifier).markPermissionPrompted();
            Navigator.of(context).pop(false);
          },
          child: Text(tr('Plus tard', 'Later'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF8B1E3F),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
          onPressed: () async {
            await ref.read(notificationPreferencesProvider.notifier).markPermissionPrompted();
            if (refusees) {
              // Au retour dans l'app, NotificationsPush.auRetour() inscrit le téléphone.
              await Geolocator.openAppSettings();
              if (context.mounted) Navigator.of(context).pop(false);
              return;
            }
            final service = ref.read(localNotificationServiceProvider);
            final granted = await service.requestPermissions();
            if (context.mounted) {
              Navigator.of(context).pop(granted);
            }
          },
          icon: Icon(refusees ? Icons.settings_outlined : Icons.check, size: 18),
          label: Text(refusees ? tr('Ouvrir les réglages', 'Open settings') : tr('Activer les alertes', 'Turn on alerts'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _buildFeatureRow(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.25),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
