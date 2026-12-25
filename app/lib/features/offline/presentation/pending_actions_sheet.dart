import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../domain/offline_action.dart';
import 'sync_provider.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/langue.dart';

class PendingActionsSheet extends ConsumerStatefulWidget {
  const PendingActionsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const PendingActionsSheet(),
    );
  }

  @override
  ConsumerState<PendingActionsSheet> createState() => _PendingActionsSheetState();
}

class _PendingActionsSheetState extends ConsumerState<PendingActionsSheet> {
  bool _isProcessing = false;

  String _formatActionType(OfflineActionType type, [bool isFr = true]) {
    switch (type) {
      case OfflineActionType.addBottle:
        return trSi(isFr, 'Ajout de bouteille', 'Add bottle');
      case OfflineActionType.consumeBottle:
        return trSi(isFr, 'Dégustation / Sortie', 'Tasting / Checkout');
      case OfflineActionType.updateBottle:
        return trSi(isFr, 'Modification bouteille', 'Edit bottle');
      case OfflineActionType.updateWine:
        return trSi(isFr, 'Modification fiche vin', 'Edit wine details');
      case OfflineActionType.deleteBottle:
        return trSi(isFr, 'Suppression bouteille', 'Delete bottle');
      case OfflineActionType.createCellar:
        return trSi(isFr, 'Création de cave', 'Create cellar');
      case OfflineActionType.updateCellar:
        return trSi(isFr, 'Modification cave', 'Edit cellar');
      case OfflineActionType.moveBottle:
        return trSi(isFr, 'Déplacement de cave', 'Move bottle');
      case OfflineActionType.updateTasting:
        return trSi(isFr, 'Note d\'une dégustation', 'Tasting rating');
      case OfflineActionType.deleteTasting:
        return trSi(isFr, 'Suppression d\'une dégustation', 'Delete tasting');
    }
  }

  IconData _getActionIcon(OfflineActionType type) {
    switch (type) {
      case OfflineActionType.addBottle:
        return Icons.add_circle_outline;
      case OfflineActionType.consumeBottle:
        return Icons.wine_bar;
      case OfflineActionType.updateBottle:
      case OfflineActionType.updateWine:
        return Icons.edit_outlined;
      case OfflineActionType.deleteBottle:
      case OfflineActionType.deleteTasting:
        return Icons.delete_outline;
      case OfflineActionType.createCellar:
      case OfflineActionType.updateCellar:
        return Icons.home_work_outlined;
      case OfflineActionType.moveBottle:
        return Icons.move_to_inbox_outlined;
      case OfflineActionType.updateTasting:
        return Icons.star_outline;
    }
  }

  String _getActionDescription(OfflineAction action, [bool isFr = true]) {
    final data = action.data;
    if (data.containsKey('wine_name')) return data['wine_name'].toString();
    if (data.containsKey('name')) return data['name'].toString();
    if (data.containsKey('bottle_id')) return '${trSi(isFr, "Bouteille ID", "Bottle ID")}: ${data['bottle_id']}';
    return trSi(isFr, 'Action locale enregistrée', 'Local action recorded');
  }

  Future<void> _syncAll() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    setState(() => _isProcessing = true);
    final storage = conteneur.read(offlineStorageServiceProvider);
    await storage.retryFailedActions();

    final syncService = conteneur.read(syncServiceProvider);
    final result = await syncService.processPendingActions();

    // Refresh state
    conteneur.read(pendingSyncCountProvider.notifier).state = storage.pendingActionCount;
    conteneur.read(pendingResolutionWinesProvider.notifier).state = storage.getPendingResolutionWines();

    conteneur.invalidate(userCellarsProvider);
    final currentCellarId = conteneur.read(currentCellarIdProvider);
    if (currentCellarId != null) {
      conteneur.invalidate(bottlesProvider(currentCellarId));
    }

    if (!mounted) return;
    setState(() => _isProcessing = false);

    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    if (result.errors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trSi(isFr, '⚠️ {errors_length} erreur(s) lors de la synchronisation', '⚠️ {errors_length} error(s) during synchronization', {'errors_length': result.errors.length}),
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    } else if (result.succeeded > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trSi(isFr, '✨ {succeeded} action(s) synchronisée(s) !', '✨ {succeeded} action(s) synced!', {'succeeded': result.succeeded}),
          ),
          backgroundColor: const Color(0xFF2E7D32),
        ),
      );
      Navigator.of(context).pop();
    }
  }

  Future<void> _deleteAction(String actionId) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final storage = conteneur.read(offlineStorageServiceProvider);
    await storage.removeAction(actionId);
    conteneur.read(pendingSyncCountProvider.notifier).state = storage.pendingActionCount;
    if (mounted) setState(() {});
  }

  Future<void> _clearFailed() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final storage = conteneur.read(offlineStorageServiceProvider);
    await storage.clearFailedActions();
    conteneur.read(pendingSyncCountProvider.notifier).state = storage.pendingActionCount;
    if (mounted) setState(() {});
  }

  Future<void> _clearAll() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trSi(isFr, 'Vider la file d\'attente ?', 'Clear pending queue?')),
        content: Text(
          trSi(isFr, 'Les actions hors-ligne non synchronisées seront définitivement supprimées de la mémoire locale.', 'Unsynchronized offline actions will be permanently deleted from local memory.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(trSi(isFr, 'Annuler', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: Text(trSi(isFr, 'Vider', 'Clear')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final storage = conteneur.read(offlineStorageServiceProvider);
      final queue = storage.getQueue();
      for (final a in queue) {
        await storage.removeAction(a.id);
      }
      conteneur.read(pendingSyncCountProvider.notifier).state = 0;
      if (mounted) {
        setState(() {});
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final storage = ref.watch(offlineStorageServiceProvider);
    final queue = storage.getQueue();
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E2A) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade400,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.cloud_sync, color: Color(0xFFD97706), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trSi(isFr, 'Actions en attente', 'Pending actions'),
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        queue.length > 1
                            ? trSi(isFr, '{n} actions dans la file locale', '{n} actions in local queue', {'n': queue.length})
                            : trSi(isFr, '{n} action dans la file locale', '{n} action in local queue', {'n': queue.length}),
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (queue.isNotEmpty)
                  TextButton.icon(
                    onPressed: _clearAll,
                    icon: const Icon(Icons.delete_sweep, size: 18, color: Colors.redAccent),
                    label: Text(trSi(isFr, 'Vider', 'Clear'), style: const TextStyle(color: Colors.redAccent)),
                  ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Failed actions alert banner
          if (queue.any((a) => a.status == OfflineActionStatus.failed))
            Container(
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trSi(isFr, '{v1} action(s) en échec', '{v1} failed action(s)', {'v1': queue.where((a) => a.status == OfflineActionStatus.failed).length}),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.redAccent),
                    ),
                  ),
                  TextButton(
                    onPressed: _clearFailed,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      trSi(isFr, 'Effacer les erreurs', 'Clear errors'),
                      style: const TextStyle(fontSize: 12, color: Colors.redAccent, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),

          // Actions List
          if (queue.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
              child: Column(
                children: [
                  const Icon(Icons.check_circle_outline, size: 48, color: Color(0xFF10B981)),
                  const SizedBox(height: 12),
                  Text(
                    trSi(isFr, 'File de synchronisation vide', 'Sync queue empty'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    trSi(isFr, 'Toutes vos modifications sont à jour sur le serveur.', 'All your changes are up to date on the server.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                  ),
                ],
              ),
            )
          else
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shrinkWrap: true,
                itemCount: queue.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final action = queue[i];
                  final isFailed = action.status == OfflineActionStatus.failed;
                  final isSyncing = action.status == OfflineActionStatus.syncing;

                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isFailed
                          ? Colors.red.withValues(alpha: 0.08)
                          : (isDark ? const Color(0xFF2A2A3C) : Colors.grey.shade100),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isFailed
                            ? Colors.redAccent.withValues(alpha: 0.4)
                            : (isDark ? Colors.white12 : Colors.grey.shade300),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _getActionIcon(action.type),
                          size: 24,
                          color: isFailed ? Colors.redAccent : theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    _formatActionType(action.type, isFr),
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  const Spacer(),
                                  Text(
                                    DateFormat('HH:mm - d MMM', trSi(isFr, 'fr_FR', 'en_US')).format(action.createdAt),
                                    style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _getActionDescription(action, isFr),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark ? Colors.white70 : Colors.black87,
                                ),
                              ),
                              if (isFailed && action.errorMessage != null) ...[
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.red.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.error_outline, size: 14, color: Colors.redAccent),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          action.errorMessage!,
                                          style: const TextStyle(fontSize: 11, color: Colors.redAccent),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (isSyncing)
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          IconButton(
                            icon: Icon(Icons.close, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            tooltip: trSi(isFr, 'Supprimer cette action', 'Delete this action'),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => _deleteAction(action.id),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),

          // Bottom Sync Action Button
          if (queue.isNotEmpty)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isProcessing ? null : _syncAll,
                    icon: _isProcessing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.sync),
                    label: Text(
                      _isProcessing
                          ? (trSi(isFr, 'Synchronisation en cours...', 'Syncing in progress...'))
                          : (trSi(isFr, 'Synchroniser maintenant ({queue_length})', 'Sync now ({queue_length})', {'queue_length': queue.length})),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF8B1E3F),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
