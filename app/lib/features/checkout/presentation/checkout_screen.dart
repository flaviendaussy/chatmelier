import 'package:flutter/material.dart';

import '../../../shared/widgets/chatmelier_waiting_stage.dart';
import 'package:uuid/uuid.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/bouteille_ouverte.dart';
import '../../cellar/domain/horizon_de_garde.dart';
import '../../cellar/data/favorite_wines_service.dart';
import '../../journal/domain/tasting_entry.dart';
import 'gift_exit_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/services/cellar_location_service.dart';
import '../../cellar/domain/cellar.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../../../l10n/app_localizations.dart';
import '../../offline/domain/offline_action.dart';
import '../../offline/presentation/sync_provider.dart';
import '../../journal/presentation/journal_screen.dart';
import '../../journal/presentation/tasting_questionnaire_sheet.dart';
import '../../journal/presentation/widgets/perfect_tasting_dab_dialog.dart';
import '../../friends/data/friends_repository.dart';
import '../../friends/domain/friend.dart';
import '../../auth/domain/taste_profile.dart';
import '../domain/convives_de_la_table.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_service_advisor.dart';
import '../../notifications/data/active_aeration_timer.dart';
import '../../journal/data/tasting_ai_assistant_service.dart';
import '../../journal/domain/signaux_de_degustation.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import '../../../config/router.dart';
import '../data/post_tasting_notification_service.dart';
import '../../offline/data/offline_storage_service.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../cellar/domain/type_de_vin.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/utils/toutes_les_lignes.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  final String? bottleId;

  /// Les convives d'une table « Choisir ensemble » : cochés d'office s'ils sont un profil ou
  /// un ami, proposés d'un geste sinon.
  final List<String> convives;
  const CheckoutScreen({super.key, this.bottleId, this.convives = const []});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  bool _isLoading = true;
  Map<String, dynamic>? _selectedBottle;
  List<Map<String, dynamic>> _cellarBottles = [];
  String _searchQuery = '';

  // Friends & Co-tasters
  List<Friend> _friends = [];
  List<TasteProfile> _companionProfiles = [];
  final Set<String> _selectedCoTasters = {};

  // Dégustation form fields
  int _consumeCount = 1;
  double _rating = 8.5;

  /// Vrai dès que la personne a touché le curseur. Tant qu'il est faux, aucune note
  /// n'est enregistrée : 8,5 n'était que la position de départ du curseur, et une sortie
  /// rapide l'écrivait comme une vraie note — la « fausse dégustation » du Penfolds.
  bool _noteTouchee = false;
  double? get _noteSaisie => _noteTouchee ? _rating : null;
  final _foodController = TextEditingController();
  final _notesController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    Usage.trace('deboucher');
    _loadData();
  }

  @override
  void dispose() {
    _foodController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  bool _isValidUuid(String? id) {
    if (id == null || id.isEmpty) return false;
    final uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    return uuidRegex.hasMatch(id);
  }

  Future<void> _loadData() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    setState(() => _isLoading = true);
    final supabase = conteneur.read(supabaseProvider);
    var cellarId = conteneur.read(currentCellarIdProvider);
    final friendsRepo = conteneur.read(friendsRepositoryProvider);
    final tasteService = conteneur.read(tasteProfileServiceProvider);

    // Phase 1 — Hydratation instantanée depuis le cache mémoire/local (0 ms réseau) :
    // indispensable dans une cave sans réseau (retour « très lent !!! » du 27/12).
    var afficheDepuisCache = false;
    try {
      final cachedFriends = await friendsRepo.getCachedFriends();
      final cachedProfiles = await tasteService.getProfiles();
      final cachedBottles = conteneur.read(bottlesProvider(cellarId)).valueOrNull ??
          conteneur.read(bottlesProvider(null)).valueOrNull;
      if (mounted) {
        _friends = cachedFriends;
        _companionProfiles = cachedProfiles;
        _selectedCoTasters.addAll(ConvivesDeLaTable.coches(widget.convives, _companionProfiles, _friends));
        if (cachedBottles != null && cachedBottles.isNotEmpty) {
          if (widget.bottleId != null && widget.bottleId!.isNotEmpty) {
            final match = cachedBottles.where((b) => b.id == widget.bottleId).firstOrNull;
            if (match != null) {
              _selectedBottle = match.toJson();
              afficheDepuisCache = true;
            }
          } else {
            _cellarBottles = [
              for (final b in cachedBottles)
                if (b.isInCellar) b.toJson(),
            ];
            if (_cellarBottles.isNotEmpty) {
              afficheDepuisCache = true;
            }
          }
        }
        if (afficheDepuisCache) {
          setState(() => _isLoading = false);
        }
      }
    } catch (e) {
      debugPrint('Checkout cache hydration skipped: $e');
    }

    // Phase 2 — Rafraîchissement réseau borné (silencieux si l'écran est déjà affiché).
    Future<void> rafraichirAmis() async {
      try {
        final remoteFriends = await friendsRepo.getFriends().timeout(const Duration(seconds: 5));
        if (!mounted) return;
        setState(() {
          _friends = remoteFriends;
          _selectedCoTasters.addAll(ConvivesDeLaTable.coches(widget.convives, _companionProfiles, _friends));
        });
      } catch (e) {
        debugPrint('Checkout remote friends skipped: $e');
      }
    }

    Future<void> rafraichirBouteilles() async {
      if (widget.bottleId != null && widget.bottleId!.isNotEmpty) {
        try {
          final res = await supabase
              .from('bottles')
              .select('*, wines(*), profiles!bottles_owner_id_fkey(display_name)')
              .eq('id', widget.bottleId!)
              .single()
              .timeout(const Duration(seconds: 6));
          if (mounted) setState(() => _selectedBottle = res);
        } catch (_) {
          final res = await supabase
              .from('bottles')
              .select('*, wines(*)')
              .eq('id', widget.bottleId!)
              .single()
              .timeout(const Duration(seconds: 6));
          if (mounted) setState(() => _selectedBottle = res);
        }
      } else {
        if (cellarId == null) {
          final members = await supabase
              .from('cellar_members')
              .select('cellar_id')
              .limit(1)
              .timeout(const Duration(seconds: 5));
          if (members.isNotEmpty) {
            cellarId = members.first['cellar_id'] as String?;
          }
        }

        if (cellarId != null) {
          try {
            final rows = await toutesLesLignes((de, a) => supabase
                .from('bottles')
                .select('*, wines(*), profiles!bottles_owner_id_fkey(display_name)')
                .eq('cellar_id', cellarId!)
                .eq('status', 'in_cellar')
                .order('created_at', ascending: false)
                .order('id')
                .range(de, a)).timeout(const Duration(seconds: 6));
            if (mounted) setState(() => _cellarBottles = rows);
          } catch (_) {
            final rows = await toutesLesLignes((de, a) => supabase
                .from('bottles')
                .select('*, wines(*)')
                .eq('cellar_id', cellarId!)
                .eq('status', 'in_cellar')
                .order('created_at', ascending: false)
                .order('id')
                .range(de, a)).timeout(const Duration(seconds: 6));
            if (mounted) setState(() => _cellarBottles = rows);
          }
        } else {
          try {
            final res = await supabase
                .from('bottles')
                .select('*, wines(*), profiles!bottles_owner_id_fkey(display_name)')
                .eq('status', 'in_cellar')
                .order('created_at', ascending: false)
                .timeout(const Duration(seconds: 6));
            if (mounted) setState(() => _cellarBottles = List<Map<String, dynamic>>.from(res));
          } catch (_) {
            final res = await supabase
                .from('bottles')
                .select('*, wines(*)')
                .eq('status', 'in_cellar')
                .order('created_at', ascending: false)
                .timeout(const Duration(seconds: 6));
            if (mounted) setState(() => _cellarBottles = List<Map<String, dynamic>>.from(res));
          }
        }
      }
    }

    if (afficheDepuisCache) {
      // L'utilisateur voit déjà sa bouteille et ses amis : aucun blocage réseau.
      rafraichirAmis().ignore();
      rafraichirBouteilles().catchError((Object e) {
        debugPrint('Error refreshing checkout bottle: $e');
      }).ignore();
      return;
    }

    try {
      await Future.wait([
        rafraichirAmis(),
        rafraichirBouteilles(),
      ]);
    } catch (e) {
      debugPrint('Error loading checkout bottle: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showAddCompanionDialog() async {
    final l10n = AppLocalizations.of(context);
    final nameCtrl = TextEditingController();
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => LibereALaFermeture(controleurs: [nameCtrl], child: AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.person_add, color: Color(0xFF8B1E3F)),
            const SizedBox(width: 8),
            Text(l10n?.checkoutAddGuest ?? tr('Ajouter un convive', 'Add a guest')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n?.checkoutAddGuestDialogDesc ??
                  tr('Ajoutez un proche ou membre de la famille présent à cette dégustation (ex: Papa, Maman, Sophie...).', 'Add a friend or family member who shared this bottle (e.g. Dad, Mum, Sophie...).'),
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l10n?.checkoutAddGuestNameLabel ?? tr('Prénom / Nom', 'First name / name'),
                hintText: l10n?.checkoutAddGuestHint ?? tr('ex: Papa', 'e.g. Dad'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n?.cancel ?? tr('Annuler', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
            onPressed: () {
              final text = nameCtrl.text.trim();
              if (text.isNotEmpty) Navigator.pop(ctx, text);
            },
            child: Text(l10n?.add ?? tr('Ajouter', 'Add')),
          ),
        ],
      )),
    );

    if (newName != null && newName.isNotEmpty && mounted) await _ajouterLeConvive(newName);
  }

  /// Un convive devient un profil du foyer (ses goûts s'enrichiront de cette bouteille), coché.
  Future<void> _ajouterLeConvive(String nom) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final service = conteneur.read(tasteProfileServiceProvider);
    await service.addOrGetProfileByName(nom);
    final fresh = await service.getProfiles();
    conteneur.invalidate(tasteProfilesListProvider);
    if (mounted) {
      setState(() {
        _companionProfiles = fresh;
        _selectedCoTasters.add(nom);
      });
    }
  }

  Future<bool> _checkDistantCellarProceed(String? cellarId) async {
    if (cellarId == null) return true;
    final allRawCellars = await ref.read(cellarRepositoryProvider).getUserCellarsWithRole();
    final allCellars = allRawCellars.map((m) {
      final cMap = m['cellars'];
      if (cMap is Map<String, dynamic>) {
        return Cellar.fromJson(cMap);
      }
      return null;
    }).whereType<Cellar>().toList();

    Cellar? targetCellar;
    for (final c in allCellars) {
      if (c.id == cellarId) {
        targetCellar = c;
        break;
      }
    }

    if (targetCellar != null) {
      final distCheck = await CellarLocationService.checkDistantCellar(
        targetCellar: targetCellar,
        allCellars: allCellars,
      );

      if (distCheck.isDistant && mounted) {
        final l10n = AppLocalizations.of(context);
        final warning = distCheck.formatWarning(l10n);
        final proceed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.location_off_outlined, color: Colors.orange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n?.distantCellarTitle ?? tr('Cave distante détectée', 'Remote cellar detected'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: Text(
              l10n?.distantCellarCheckoutConfirm(warning, targetCellar!.displayName) ??
                  tr('{warning}\n\nSouhaitez-vous quand même enregistrer la sortie de cette bouteille depuis la cave "{v1}" ?', '{warning}\n\nDo you still want to take this bottle out of the cellar "{v1}"?', {'warning': warning, 'v1': targetCellar!.displayName}),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l10n?.cancel ?? tr('Annuler', 'Cancel')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF8B1E3F),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(
                  l10n?.continueAnyway ?? tr('Continuer quand même', 'Continue anyway'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );

        return proceed == true;
      }
    }
    return true;
  }

  Future<void> _startGuidedTasting({bool isExpress = false}) async {
    if (_selectedBottle == null) return;
    final cellarId = _selectedBottle!['cellar_id'] as String?;
    final canProceed = await _checkDistantCellarProceed(cellarId);
    if (!canProceed || !mounted) return;

    final wine = _selectedBottle!['wines'] as Map<String, dynamic>? ?? {};
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final wineName = wine['name'] ?? (trSi(isFr, 'Vin', 'Wine'));
    final vintage = (wine['vintage'] as num?)?.toInt() ?? int.tryParse(wine['vintage']?.toString() ?? '');
    final producer = wine['producer'] as String?;
    final region = wine['region'] as String?;
    final wineType = (wine['type'] ?? wine['wine_type'] ?? 'red').toString();
    final wineGrapes = Grape.nomsDepuisJson(wine['grapes']);
    final wineId = _selectedBottle!['wine_id'] as String? ?? wine['id'] as String?;
    final bottleId = _selectedBottle!['id'] as String?;

    final supabase = ref.read(supabaseProvider);
    final user = supabase.auth.currentUser;
    final profilesData = _selectedBottle!['profiles'] as Map<String, dynamic>?;
    final bottleOwnerDisplayName = profilesData?['display_name'] as String?;
    final userDisplayName = (user?.userMetadata?['display_name'] as String?) ??
        (user?.userMetadata?['full_name'] as String?);
    final ownerName = bottleOwnerDisplayName ?? userDisplayName ?? 'Moi';
    final rawOwnerId = _selectedBottle!['owner_id']?.toString() ?? user?.id;
    final ownerId = _isValidUuid(rawOwnerId) ? rawOwnerId : (_isValidUuid(user?.id) ? user!.id : null);

    await TastingQuestionnaireSheet.show(
      context,
      wineName: wineName,
      vintage: vintage,
      producer: producer,
      region: region,
      wineType: wineType,
      wineGrapes: wineGrapes,
      wineId: wineId,
      bottleId: bottleId,
      cellarId: cellarId,
      quantityToConsume: _consumeCount,
      preselectedTasters: _selectedCoTasters.toList(),
      bottleOwnerId: ownerId,
      bottleOwnerName: ownerName,
      initialIsExpress: isExpress,
      onFinished: () {
        if (mounted) {
          context.go('/');
        }
      },
    );
  }

  Future<void> _submitCheckout() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    if (_selectedBottle == null || _isSubmitting) return;

    setState(() => _isSubmitting = true);
    final supabase = conteneur.read(supabaseProvider);
    final user = supabase.auth.currentUser;
    final bottleId = _selectedBottle!['id'] as String;
    final currentQty = _selectedBottle!['quantity'] as int? ?? 1;
    final cellarId = _selectedBottle!['cellar_id'] as String?;

    final canProceed = await _checkDistantCellarProceed(cellarId);
    if (!canProceed || !mounted) {
      setState(() => _isSubmitting = false);
      return;
    }

    final profilesData = _selectedBottle!['profiles'] as Map<String, dynamic>?;
    final bottleOwnerDisplayName = profilesData?['display_name'] as String?;
    final userDisplayName = (user?.userMetadata?['display_name'] as String?) ??
        (user?.userMetadata?['full_name'] as String?);
    final ownerName = bottleOwnerDisplayName ?? userDisplayName ?? 'Moi';
    final rawOwnerId = _selectedBottle!['owner_id']?.toString() ?? user?.id;
    final ownerId = _isValidUuid(rawOwnerId) ? rawOwnerId : (_isValidUuid(user?.id) ? user!.id : null);

    try {
      bool tastingSavedOnline = false;
      bool bottleSavedOnline = false;
      final offlineStorage = conteneur.read(offlineStorageServiceProvider);
      final wineMap = _selectedBottle!['wines'] as Map<String, dynamic>?;
      final wineId = _selectedBottle!['wine_id'] as String? ?? wineMap?['id'] as String?;
      final effectiveCellarId = cellarId ?? conteneur.read(currentCellarIdProvider);
      final wineName = wineMap?['name'] as String? ?? tr('Vin dégusté', 'Wine tasted');
      final vintage = (wineMap?['vintage'] as num?)?.toInt() ?? int.tryParse(wineMap?['vintage']?.toString() ?? '');

      // Un identifiant décidé ici, et non par le serveur : c'est lui qui relie la ligne
      // distante, l'entrée du cache et les traces laissées au registre de goût. Sans cette
      // identité commune, supprimer une dégustation ne pourrait pas défaire ce qu'elle a fait.
      final tastingId = const Uuid().v4();

      // Prédiction et vecteur du vin figés AVANT l'apprentissage (Cycle 1 · W3).
      final wineObj = wineMap != null ? Wine.fromJson(wineMap) : null;
      final wineVectorSnapshot = wineObj != null ? SignauxDeDegustation.snapshotVin(wineObj) : null;
      double? predictedMatchScore;
      TasteProfile? primaryProfileForLearning;
      try {
        final tasteService = conteneur.read(tasteProfileServiceProvider);
        primaryProfileForLearning = await tasteService.getPrimaryProfile();
        final modeleV3 = conteneur.read(modelePalaisV3Provider);
        if (wineObj != null) {
          predictedMatchScore = ExplicationDuScore.scorePreditAvecModele(
            wineObj,
            primaryProfileForLearning,
            modeleV3,
          );
        }
      } catch (_) {}

      final localTastingEntry = <String, dynamic>{
        OfflineStorageService.pendingSyncKey: true,
        'id': tastingId,
        'wine_id': wineId ?? '',
        if (_isValidUuid(bottleId)) 'bottle_id': bottleId,
        'user_id': user?.id,
        if (_isValidUuid(effectiveCellarId)) 'cellar_id': effectiveCellarId,
        'rating': _noteSaisie,
        'rating_scale': 10,
        'food_paired': _foodController.text.trim(),
        'tasting_notes': _notesController.text.trim(),
        'co_tasters': _selectedCoTasters.toList(),
        if (ownerId != null) 'bottle_owner_id': ownerId,
        'bottle_owner_name': ownerName,
        'is_external': false,
        if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
        if (wineVectorSnapshot != null) 'wine_vector_snapshot': wineVectorSnapshot,
        'consumed_at': DateTime.now().toIso8601String(),
        'wines': wineMap ?? {
          'name': wineName,
          'vintage': vintage,
          'region': wineMap?['region'],
          'country': wineMap?['country'],
          'appellation': wineMap?['appellation'],
          'type': wineMap?['type'],
        },
      };

      // 1. Record tasting log
      if (user != null && wineId != null && wineId.isNotEmpty) {
        final payload = <String, dynamic>{
          'id': tastingId,
          'wine_id': wineId,
          if (_isValidUuid(bottleId)) 'bottle_id': bottleId,
          'user_id': user.id,
          if (_isValidUuid(effectiveCellarId)) 'cellar_id': effectiveCellarId,
          'rating': _noteSaisie,
          'rating_scale': 10,
          'food_paired': _foodController.text.trim(),
          'tasting_notes': _notesController.text.trim(),
          'co_tasters': _selectedCoTasters.toList(),
          if (ownerId != null) 'bottle_owner_id': ownerId,
          'bottle_owner_name': ownerName,
          'is_external': false,
          if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
          if (wineVectorSnapshot != null) 'wine_vector_snapshot': wineVectorSnapshot,
          'consumed_at': DateTime.now().toIso8601String(),
        };

        final corePayload = <String, dynamic>{
          'id': tastingId,
          'wine_id': wineId,
          if (_isValidUuid(bottleId)) 'bottle_id': bottleId,
          'user_id': user.id,
          if (_isValidUuid(effectiveCellarId)) 'cellar_id': effectiveCellarId,
          'rating': _noteSaisie,
          'food_paired': _foodController.text.trim(),
          'tasting_notes': _notesController.text.trim(),
          'consumed_at': payload['consumed_at'],
        };
        final sansSignaux = SignauxDeDegustation.sansColonnesRecentes(payload);
        final essais = <Map<String, dynamic>>[
          payload,
          if (sansSignaux.length < payload.length) sansSignaux,
          corePayload,
          {
            ...corePayload,
            if (_noteSaisie != null) 'rating': (_noteSaisie! / 2.0).clamp(0.0, 5.0),
          },
        ];
        for (var i = 0; i < essais.length && !tastingSavedOnline; i++) {
          try {
            final inserted = await supabase
                .from('tasting_log')
                .insert(essais[i])
                .select('*, wines(*)')
                .maybeSingle();
            if (inserted != null) {
              if (i == essais.length - 1 && _noteSaisie != null) {
                inserted['rating'] = _noteSaisie;
              }
              await offlineStorage.addCachedTasting(inserted);
            } else {
              await offlineStorage.addCachedTasting(localTastingEntry);
            }
            tastingSavedOnline = true;
          } catch (err) {
            debugPrint('Tasting log insert attempt ${i + 1} notice: $err');
          }
        }
        if (!tastingSavedOnline) {
          await offlineStorage.addCachedTasting(localTastingEntry);
        }
      } else {
        await offlineStorage.addCachedTasting(localTastingEntry);
      }

      // 2. Decrement bottle quantity or mark as consumed
      try {
        if (currentQty > _consumeCount) {
          await supabase.from('bottles').update({
            'quantity': currentQty - _consumeCount,
            'opened_at': null,
            'preservation_mode': null,
          }).eq('id', bottleId);
        } else {
          await supabase.from('bottles').update({
            'quantity': 0,
            'status': 'consumed',
            'consumed_at': DateTime.now().toIso8601String(),
            'opened_at': null,
            'preservation_mode': null,
          }).eq('id', bottleId);
        }
        bottleSavedOnline = true;
      } catch (e) {
        debugPrint('Checkout offline fallback: $e');
        bottleSavedOnline = false;
      }

      // Apply immediate local cache update
      if (cellarId != null) {
        await offlineStorage.applyOfflineConsume(cellarId, bottleId);
      }

      // Only queue offline sync action if remote bottle push failed or tasting push failed
      // L'action porte l'identifiant de la dégustation : rejouée, elle retrouve la ligne déjà
      // écrite (ou celle du cache) au lieu d'en créer une seconde. Et une bouteille déjà
      // décomptée en ligne ne l'est pas une seconde fois.
      if (!bottleSavedOnline || !tastingSavedOnline) {
        await offlineStorage.queueAction(OfflineAction(
          id: tastingId,
          type: OfflineActionType.consumeBottle,
          cellarId: cellarId,
          status: OfflineActionStatus.pending,
          data: {
            if (bottleSavedOnline) OfflineAction.bouteilleDecompteeKey: true,
            'bottle_id': bottleId,
            'cellar_id': cellarId,
            'wine_id': _selectedBottle!['wine_id'] as String? ?? '',
            'wine_name': wineName,
            'vintage': vintage,
            'region': wineMap?['region'] as String?,
            'country': wineMap?['country'] as String?,
            'appellation': wineMap?['appellation'] as String?,
            'rating': _noteSaisie,
            'rating_scale': 10,
            'food_paired': _foodController.text.trim(),
            'tasting_notes': _notesController.text.trim(),
            'co_tasters': _selectedCoTasters.toList(),
            if (ownerId != null) 'bottle_owner_id': ownerId,
            'bottle_owner_name': ownerName,
            'is_external': false,
            if (predictedMatchScore != null) 'predicted_match_score': predictedMatchScore,
            if (wineVectorSnapshot != null) 'wine_vector_snapshot': wineVectorSnapshot,
            'quantity': _consumeCount,
          },
          createdAt: DateTime.now(),
        ));
      }

      // 3. Invalidate cellar & journal cache
      notifyCellarChangedIn(conteneur, cellarId);
      conteneur.invalidate(tastingLogProvider);

      // Reinforce taste profile for primary user only (never copy own rating into co-tasters' profiles).
      // Sans note, rien à apprendre : une sortie sans noter ne touche pas au profil.
      final note = _noteSaisie;
      try {
        if (wineObj != null && note != null) {
          final tasteService = conteneur.read(tasteProfileServiceProvider);
          final primaryProfile = primaryProfileForLearning ?? await tasteService.getPrimaryProfile();
          await tasteService.recordTastingExperience(
            nameOrId: primaryProfile.id,
            wine: wineObj,
            rating: note,
            tastingId: tastingId,
          );
          conteneur.invalidate(tasteProfilesListProvider);
        }
      } catch (e) {
        debugPrint('Taste profile reinforcement notice: $e');
      }

      // 4. Schedule post-tasting feedback notification (1h after checkout)
      try {
        final notifService = conteneur.read(postTastingNotificationProvider);
        await notifService.schedulePostCheckout(
          bottleId: bottleId,
          wineName: wineMap?['name'] as String? ?? 'Vin',
          vintage: (wineMap?['vintage'] as num?)?.toInt() ?? int.tryParse(wineMap?['vintage']?.toString() ?? ''),
          producer: wineMap?['producer'] as String?,
          region: wineMap?['region'] as String?,
          wineType: wineMap?['type'] as String?,
        );
      } catch (e) {
        debugPrint('Post-tasting notification scheduling notice: $e');
      }

      if (mounted) {
        final l10n = AppLocalizations.of(context);
        final wineName = wineMap?['name'] as String? ?? 'Vin';
        final vintage = (wineMap?['vintage'] as num?)?.toInt() ?? int.tryParse(wineMap?['vintage']?.toString() ?? '');
        final producer = wineMap?['producer'] as String?;
        final region = wineMap?['region'] as String?;
        final wineType = wineMap?['type'] as String?;

        final isFr = Localizations.localeOf(context).languageCode == 'fr';
        final advice = WineServiceAdvisor.pour(Wine.fromJson(wineMap ?? const {}), isFr: isFr);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Text('🥂 ', style: TextStyle(fontSize: 18)),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n?.checkoutSuccess ?? tr('Dégustation enregistrée !', 'Tasting saved!'),
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      Text(
                        advice.carafeMinutes > 0
                            ? (l10n?.checkoutAdviceAerationSnack(advice.carafeMinutes) ??
                                tr('Conseil Sommelier : carafer {carafeMinutes} min. Chrono lockscreen prêt.', 'Sommelier\'s tip: decant for {carafeMinutes} min. Lock-screen timer ready.', {'carafeMinutes': advice.carafeMinutes}))
                            : (l10n?.checkoutAdviceReminderSnack ??
                                tr('Rappel pour noter vos impressions prévu après dégustation.', 'A reminder to note your impressions is set for after the tasting.')),
                        style: const TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            action: advice.carafeMinutes > 0
                ? SnackBarAction(
                    label: l10n?.checkoutStartTimerAction(advice.carafeMinutes) ?? tr('Chrono {carafeMinutes}m ⏱️', 'Timer {carafeMinutes}m ⏱️', {'carafeMinutes': advice.carafeMinutes}),
                    textColor: const Color(0xFFD4AF37),
                    onPressed: () {
                      conteneur.read(activeAerationTimerProvider.notifier).start(
                        wineName: wineName,
                        vintage: vintage,
                        durationSeconds: advice.carafeMinutes * 60,
                        bottleId: bottleId,
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(l10n?.checkoutAerationTimerActive ?? tr('⏱️ Compte à rebours d\'aération actif sur votre écran de verrouillage !', '⏱️ Breathing-time countdown running on your lock screen!')),
                          backgroundColor: const Color(0xFFD4AF37),
                        ),
                      );
                    },
                  )
                : SnackBarAction(
                    label: l10n?.checkoutRateWine ?? tr('Noter le vin', 'Rate the wine'),
                    textColor: const Color(0xFFD4AF37),
                    onPressed: () {
                      final targetCtx = rootNavigatorKey.currentContext;
                      if (targetCtx != null && targetCtx.mounted) {
                        TastingQuestionnaireSheet.show(
                          targetCtx,
                          wineName: wineName,
                          vintage: vintage,
                          producer: producer,
                          region: region,
                          wineType: wineType,
                          wineId: wineMap?['id'] as String?,
                          bottleId: bottleId,
                          cellarId: cellarId,
                          preselectedTasters: _selectedCoTasters.toList(),
                          bottleOwnerId: ownerId,
                          bottleOwnerName: ownerName,
                        );
                      }
                    },
                  ),
            backgroundColor: const Color(0xFF8B1E3F),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 7),
            persist: false,
          ),
        );
        context.go('/');
        if (estDegustationParfaite(note: note)) {
          PerfectTastingDabDialog.planifierSiParfaite(
            null,
            note: note,
            nomDuVin: '$wineName${vintage != null ? ' $vintage' : ''}',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Erreur : {e}', 'Error: {e}', {'e': messageDErreur(e)})), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _submitDeferredCheckout({DateTime? customReminderTime}) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    if (_selectedBottle == null || _isSubmitting) return;

    setState(() => _isSubmitting = true);
    final supabase = conteneur.read(supabaseProvider);
    final user = supabase.auth.currentUser;
    final bottleId = _selectedBottle!['id'] as String;
    final currentQty = _selectedBottle!['quantity'] as int? ?? 1;
    final cellarId = _selectedBottle!['cellar_id'] as String?;

    final canProceed = await _checkDistantCellarProceed(cellarId);
    if (!canProceed || !mounted) {
      setState(() => _isSubmitting = false);
      return;
    }

    final profilesData = _selectedBottle!['profiles'] as Map<String, dynamic>?;
    final bottleOwnerDisplayName = profilesData?['display_name'] as String?;
    final userDisplayName = (user?.userMetadata?['display_name'] as String?) ??
        (user?.userMetadata?['full_name'] as String?);
    final ownerName = bottleOwnerDisplayName ?? userDisplayName ?? 'Moi';
    final rawOwnerId = _selectedBottle!['owner_id']?.toString() ?? user?.id;
    final ownerId = _isValidUuid(rawOwnerId) ? rawOwnerId : (_isValidUuid(user?.id) ? user!.id : null);
    final wineMap = _selectedBottle!['wines'] as Map<String, dynamic>?;
    final wineName = wineMap?['name'] as String? ?? 'Vin';
    final vintage = (wineMap?['vintage'] as num?)?.toInt() ?? int.tryParse(wineMap?['vintage']?.toString() ?? '');
    final producer = wineMap?['producer'] as String?;
    final region = wineMap?['region'] as String?;
    final wineType = wineMap?['type'] as String?;

    try {
      bool tastingSavedOnline = false;
      bool bottleSavedOnline = false;
      final offlineStorage = conteneur.read(offlineStorageServiceProvider);
      final wineId = _selectedBottle!['wine_id'] as String? ?? wineMap?['id'] as String?;
      final effectiveCellarId = cellarId ?? conteneur.read(currentCellarIdProvider);
      final deferredNotes = _notesController.text.trim().isNotEmpty
          ? _notesController.text.trim()
          : tr('Débouché • Dégustation à noter ultérieurement', 'Opened • Tasting notes to add later');
      // Décidé ici, comme pour une sortie notée : la ligne distante, l'entrée du cache et
      // l'action en file portent la même identité, et ne font qu'une une fois synchronisées.
      final tastingId = const Uuid().v4();

      final localDeferredEntry = <String, dynamic>{
        OfflineStorageService.pendingSyncKey: true,
        'id': tastingId,
        'wine_id': wineId ?? '',
        if (_isValidUuid(bottleId)) 'bottle_id': bottleId,
        'user_id': user?.id,
        if (_isValidUuid(effectiveCellarId)) 'cellar_id': effectiveCellarId,
        'rating': _noteSaisie,
        'food_paired': _foodController.text.trim(),
        'tasting_notes': deferredNotes,
        'co_tasters': _selectedCoTasters.toList(),
        if (ownerId != null) 'bottle_owner_id': ownerId,
        'bottle_owner_name': ownerName,
        'is_external': false,
        'consumed_at': DateTime.now().toIso8601String(),
        'wines': wineMap ?? {
          'name': wineName,
          'vintage': vintage,
          'region': region,
          'type': wineType,
        },
      };

      // 1. Insert deferred placeholder tasting log
      if (user != null && wineId != null && wineId.isNotEmpty) {
        final payload = <String, dynamic>{
          'id': tastingId,
          'wine_id': wineId,
          if (_isValidUuid(bottleId)) 'bottle_id': bottleId,
          'user_id': user.id,
          if (_isValidUuid(effectiveCellarId)) 'cellar_id': effectiveCellarId,
          'rating': _noteSaisie,
          'food_paired': _foodController.text.trim(),
          'tasting_notes': deferredNotes,
          'co_tasters': _selectedCoTasters.toList(),
          if (ownerId != null) 'bottle_owner_id': ownerId,
          'bottle_owner_name': ownerName,
          'is_external': false,
          'consumed_at': DateTime.now().toIso8601String(),
        };

        try {
          final inserted = await supabase
              .from('tasting_log')
              .insert(payload)
              .select('*, wines(*)')
              .maybeSingle();
          if (inserted != null) {
            await offlineStorage.addCachedTasting(inserted);
          } else {
            await offlineStorage.addCachedTasting(localDeferredEntry);
          }
          tastingSavedOnline = true;
        } catch (insertErr) {
          debugPrint('Deferred tasting log insert notice ($insertErr), retrying with core schema...');
          final corePayload = <String, dynamic>{
            'id': tastingId,
            'wine_id': wineId,
            if (_isValidUuid(bottleId)) 'bottle_id': bottleId,
            'user_id': user.id,
            if (_isValidUuid(effectiveCellarId)) 'cellar_id': effectiveCellarId,
            'rating': _noteSaisie,
            'food_paired': _foodController.text.trim(),
            'tasting_notes': deferredNotes,
            'consumed_at': payload['consumed_at'],
          };
          try {
            final inserted = await supabase
                .from('tasting_log')
                .insert(corePayload)
                .select('*, wines(*)')
                .maybeSingle();
            if (inserted != null) {
              await offlineStorage.addCachedTasting(inserted);
            } else {
              await offlineStorage.addCachedTasting(localDeferredEntry);
            }
            tastingSavedOnline = true;
          } catch (retryErr) {
            debugPrint('Deferred tasting log retry insert notice: $retryErr');
            await offlineStorage.addCachedTasting(localDeferredEntry);
            tastingSavedOnline = false;
          }
        }
      } else {
        await offlineStorage.addCachedTasting(localDeferredEntry);
      }

      // 2. Decrement bottle quantity or mark as consumed
      try {
        if (currentQty > _consumeCount) {
          await supabase.from('bottles').update({
            'quantity': currentQty - _consumeCount,
            'opened_at': null,
            'preservation_mode': null,
          }).eq('id', bottleId);
        } else {
          await supabase.from('bottles').update({
            'quantity': 0,
            'status': 'consumed',
            'consumed_at': DateTime.now().toIso8601String(),
            'opened_at': null,
            'preservation_mode': null,
          }).eq('id', bottleId);
        }
        bottleSavedOnline = true;
      } catch (e) {
        debugPrint('Deferred checkout offline fallback: $e');
        bottleSavedOnline = false;
      }

      if (cellarId != null) {
        await offlineStorage.applyOfflineConsume(cellarId, bottleId);
      }

      if (!bottleSavedOnline || !tastingSavedOnline) {
        await offlineStorage.queueAction(OfflineAction(
          id: tastingId,
          type: OfflineActionType.consumeBottle,
          cellarId: cellarId,
          status: OfflineActionStatus.pending,
          data: {
            if (bottleSavedOnline) OfflineAction.bouteilleDecompteeKey: true,
            'bottle_id': bottleId,
            'cellar_id': cellarId,
            'wine_id': _selectedBottle!['wine_id'] as String? ?? '',
            'wine_name': wineName,
            'vintage': vintage,
            'region': region,
            'rating': _noteSaisie,
            'tasting_notes': deferredNotes,
            'co_tasters': _selectedCoTasters.toList(),
            if (ownerId != null) 'bottle_owner_id': ownerId,
            'bottle_owner_name': ownerName,
            'is_external': false,
            'quantity': _consumeCount,
          },
          createdAt: DateTime.now(),
        ));
      }

      notifyCellarChanged(ref, cellarId);
      conteneur.invalidate(tastingLogProvider);

      // 3. Schedule reminder notification
      DateTime scheduledTarget = customReminderTime ?? DateTime.now().add(const Duration(hours: 14));
      try {
        final notifService = conteneur.read(postTastingNotificationProvider);
        if (customReminderTime != null) {
          scheduledTarget = await notifService.scheduleAtCustomTime(
            bottleId: bottleId,
            wineName: wineName,
            vintage: vintage,
            producer: producer,
            region: region,
            wineType: wineType,
            targetTime: customReminderTime,
          );
        } else {
          scheduledTarget = await notifService.scheduleNextMorning(
            bottleId: bottleId,
            wineName: wineName,
            vintage: vintage,
            producer: producer,
            region: region,
            wineType: wineType,
          );
        }
      } catch (e) {
        debugPrint('Deferred notification scheduling notice: $e');
      }

      if (mounted) {
        final l10n = AppLocalizations.of(context);
        final timeStr = '${scheduledTarget.hour}h${scheduledTarget.minute.toString().padLeft(2, '0')}';
        final dateLabel = scheduledTarget.day == DateTime.now().day
            ? (l10n?.checkoutDateTonightLabel(timeStr) ?? tr('ce soir à {timeStr}', 'tonight at {timeStr}', {'timeStr': timeStr}))
            : (scheduledTarget.day == DateTime.now().day + 1
                ? (l10n?.checkoutDateTomorrowLabel(timeStr) ?? tr('demain à {timeStr}', 'tomorrow at {timeStr}', {'timeStr': timeStr}))
                : (l10n?.checkoutDateCustomLabel('${scheduledTarget.day}/${scheduledTarget.month}', timeStr) ??
                    tr('le {day}/{month} à {timeStr}', 'on {day}/{month} at {timeStr}', {'day': scheduledTarget.day, 'month': scheduledTarget.month, 'timeStr': timeStr})));

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1B1622),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
            content: Row(
              children: [
                const Text('🌙 ', style: TextStyle(fontSize: 22)),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n?.checkoutBottleRemovedSuccess ?? tr('Bouteille sortie de cave !', 'Bottle taken out of the cellar!'),
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      Text(
                        l10n?.checkoutBottleRemovedReminder(dateLabel) ??
                            tr('Profitez de votre dégustation. Rappel prévu {dateLabel} pour noter vos impressions.', 'Enjoy your tasting. A reminder to note your impressions is set for {dateLabel}.', {'dateLabel': dateLabel}),
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        context.go('/');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Erreur : {e}', 'Error: {e}', {'e': messageDErreur(e)})), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showDeferredReminderSelector() {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final isEvening = now.hour >= 20;

    final tonight = isEvening
        ? now.add(const Duration(hours: 2))
        : DateTime(now.year, now.month, now.day, 21, 0);

    final tomorrowMorning = DateTime(now.year, now.month, now.day + 1, 11, 0);

    int daysUntilSaturday = (DateTime.saturday - now.weekday) % 7;
    if (daysUntilSaturday <= 0) daysUntilSaturday += 7;
    final weekend = DateTime(now.year, now.month, now.day + daysUntilSaturday, 11, 0);

    final inTwoHours = now.add(const Duration(hours: 2));

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Text('🌙', style: TextStyle(fontSize: 24)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n?.checkoutDelayedSheetTitle ?? tr('Déboucher & Noter plus tard', 'Open now & rate later'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                        ),
                        Text(
                          l10n?.checkoutDelayedSheetSubtitle ?? tr('Quand souhaitez-vous recevoir un rappel pour vos impressions ?', 'When would you like a reminder to note your impressions?'),
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x228B1E3F),
                  child: Icon(Icons.nightlight_round, color: Color(0xFF8B1E3F)),
                ),
                title: Text(isEvening
                    ? (l10n?.checkoutDelayedTonightTime('${tonight.hour}h${tonight.minute.toString().padLeft(2, '0')}') ??
                        'Ce soir dans 2 heures (${tonight.hour}h${tonight.minute.toString().padLeft(2, '0')})')
                    : (l10n?.checkoutDelayedTonightFixed ?? tr('Ce soir à 21h00', 'Tonight at 9 pm'))),
                subtitle: Text(l10n?.checkoutDelayedTonightSub ?? tr('Idéal après le repas pour savourer le moment', 'Ideal after the meal, to savour the moment')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () {
                  Navigator.pop(ctx);
                  _submitDeferredCheckout(customReminderTime: tonight);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x22D4AF37),
                  child: Icon(Icons.wb_sunny_outlined, color: Color(0xFFD4AF37)),
                ),
                title: Text(l10n?.checkoutDelayedTomorrow ?? tr('Demain matin à 11h00', 'Tomorrow at 11 am')),
                subtitle: Text(l10n?.checkoutDelayedTomorrowSub ?? tr('Pour vous remémorer vos impressions au calme', 'To recall your impressions at leisure')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () {
                  Navigator.pop(ctx);
                  _submitDeferredCheckout(customReminderTime: tomorrowMorning);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x2238BDF8),
                  child: Icon(Icons.weekend_outlined, color: Color(0xFF38BDF8)),
                ),
                title: Text(l10n?.checkoutDelayedWeekend ?? tr('Ce week-end (Samedi à 11h00)', 'This weekend (Saturday at 11 am)')),
                subtitle: Text(l10n?.checkoutDelayedWeekendSub ?? tr('Prenez le temps pendant votre temps libre', 'Take your time when you\'re free')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () {
                  Navigator.pop(ctx);
                  _submitDeferredCheckout(customReminderTime: weekend);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x2210B981),
                  child: Icon(Icons.timer_outlined, color: Color(0xFF10B981)),
                ),
                title: Text(l10n?.checkoutDelayedInTwoHours('${inTwoHours.hour}h${inTwoHours.minute.toString().padLeft(2, '0')}') ??
                    'Dans 2 heures (${inTwoHours.hour}h${inTwoHours.minute.toString().padLeft(2, '0')})'),
                subtitle: Text(l10n?.checkoutDelayedInTwoHoursSub ?? tr('Rappel rapide en fin de dégustation', 'Quick reminder at the end of the tasting')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () {
                  Navigator.pop(ctx);
                  _submitDeferredCheckout(customReminderTime: inTwoHours);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x228B1E3F),
                  child: Icon(Icons.edit_calendar, color: Color(0xFF8B1E3F)),
                ),
                title: Text(l10n?.checkoutDelayedCustom ?? tr('Choisir une date & heure personnalisée...', 'Choose a custom date & time...')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () async {
                  Navigator.pop(ctx);
                  final pickedDate = await showDatePicker(
                    context: context,
                    initialDate: now,
                    firstDate: now,
                    lastDate: now.add(const Duration(days: 30)),
                  );
                  if (pickedDate != null && mounted) {
                    final pickedTime = await showTimePicker(
                      context: context,
                      initialTime: const TimeOfDay(hour: 21, minute: 0),
                    );
                    if (pickedTime != null && mounted) {
                      final customTarget = DateTime(
                        pickedDate.year,
                        pickedDate.month,
                        pickedDate.day,
                        pickedTime.hour,
                        pickedTime.minute,
                      );
                      _submitDeferredCheckout(customReminderTime: customTarget);
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submitDecantingCheckout(int defaultMinutes) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    if (_selectedBottle == null || _isSubmitting) return;
    final l10n = AppLocalizations.of(context);

    int selectedMinutes = defaultMinutes > 0 ? defaultMinutes : 30;

    final confirmedMinutes = await showDialog<int>(
      context: context,
      builder: (ctx) {
        int tempMin = selectedMinutes;
        return StatefulBuilder(
          builder: (ctx, setDlgState) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                const Icon(Icons.timer_outlined, color: Color(0xFFD4AF37)),
                const SizedBox(width: 10),
                Text(l10n?.checkoutAerationTimerTitle ?? tr('Minuteur d\'aération', 'Breathing timer'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n?.checkoutAerationDialogPrompt ??
                      tr('La bouteille sera immédiatement débouchée et sortie de cave. Confirmez la durée d\'aération avant dégustation :', 'The bottle will be opened and taken out of the cellar right away. Confirm how long it should breathe before tasting:'),
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(tooltip: tr('Un de moins', 'One less'), 
                        icon: const Icon(Icons.remove_circle_outline, color: Color(0xFFD4AF37)),
                        onPressed: tempMin > 10 ? () => setDlgState(() => tempMin -= 5) : null,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$tempMin min',
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFFD4AF37))),
                      ),
                      const SizedBox(width: 8),
                      IconButton(tooltip: tr('Un de plus', 'One more'), 
                        icon: const Icon(Icons.add_circle_outline, color: Color(0xFFD4AF37)),
                        onPressed: tempMin < 180 ? () => setDlgState(() => tempMin += 5) : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: Text(l10n?.cancel ?? tr('Annuler', 'Cancel')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD4AF37),
                  foregroundColor: Colors.black87,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => Navigator.pop(ctx, tempMin),
                child: Text(l10n?.checkoutStartAerationTimer ?? tr('Lancer le minuteur ⏱️', 'Start the timer ⏱️'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      },
    );

    if (confirmedMinutes == null || !mounted) return;

    setState(() => _isSubmitting = true);
    final supabase = conteneur.read(supabaseProvider);
    final bottleId = _selectedBottle!['id'] as String;
    final currentQty = _selectedBottle!['quantity'] as int? ?? 1;
    final cellarId = _selectedBottle!['cellar_id'] as String?;
    final wineMap = _selectedBottle!['wines'] as Map<String, dynamic>?;
    final wineName = wineMap?['name'] as String? ?? 'Vin';
    final vintage = (wineMap?['vintage'] as num?)?.toInt() ?? int.tryParse(wineMap?['vintage']?.toString() ?? '');

    try {
      if (currentQty > _consumeCount) {
        await supabase.from('bottles').update({
          'quantity': currentQty - _consumeCount,
          'opened_at': null,
          'preservation_mode': null,
        }).eq('id', bottleId);
      } else {
        await supabase.from('bottles').update({
          'quantity': 0,
          'status': 'consumed',
          'consumed_at': DateTime.now().toIso8601String(),
          'opened_at': null,
          'preservation_mode': null,
        }).eq('id', bottleId);
      }

      if (cellarId != null) {
        final offlineStorage = conteneur.read(offlineStorageServiceProvider);
        await offlineStorage.applyOfflineConsume(cellarId, bottleId);
      }

      notifyCellarChangedIn(conteneur, cellarId);
      conteneur.invalidate(tastingLogProvider);

      conteneur.read(activeAerationTimerProvider.notifier).start(
        wineName: wineName,
        vintage: vintage,
        durationSeconds: confirmedMinutes * 60,
        bottleId: bottleId,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1B1622),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
            content: Row(
              children: [
                const Text('⏱️ ', style: TextStyle(fontSize: 22)),
                Expanded(
                  child: Text(
                    l10n?.checkoutBottleUncorkedAerationSuccess(confirmedMinutes) ??
                        tr('Bouteille débouchée ! Minuteur d\'aération ({confirmedMinutes} min) lancé sur votre écran.', 'Bottle opened! Breathing timer ({confirmedMinutes} min) running on your screen.', {'confirmedMinutes': confirmedMinutes}),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
        context.go('/');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Erreur : {e}', 'Error: {e}', {'e': messageDErreur(e)})), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _showStorytellingSheet() async {
    if (_selectedBottle == null) return;
    final wine = _selectedBottle!['wines'] as Map<String, dynamic>? ?? {};
    final wineName = wine['name']?.toString() ?? 'Vin';
    final vintage = (wine['vintage'] as num?)?.toInt() ?? int.tryParse(wine['vintage']?.toString() ?? '');
    final producer = wine['producer']?.toString();
    final region = wine['region']?.toString();
    final appellation = wine['appellation']?.toString();
    final wineType = (wine['type'] ?? wine['wine_type'] ?? 'red').toString();
    final grapes = Grape.nomsDepuisJson(wine['grapes']);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _WineStorytellingSheet(
        wineName: wineName,
        vintage: vintage,
        producer: producer,
        region: region,
        appellation: appellation,
        wineType: wineType,
        grapes: grapes,
      ),
    );
  }


  /// Offrir plutôt que boire.
  ///
  /// La feuille est délibérément ailleurs : la sortie pour dégustation demande une note,
  /// des convives, des arômes ; l'offrande demande un nom et une décision. Fondre les deux
  /// dans cet écran aurait imposé le premier formulaire à la seconde intention.
  Future<void> _offrirCetteBouteille() async {
    final b = _selectedBottle;
    if (b == null) return;
    final wine = b['wines'] as Map<String, dynamic>? ?? {};
    final offert = await GiftExitSheet.show(
      context,
      bottle: Bottle.fromJson(b),
      wineName: wine['name']?.toString() ?? 'Vin',
      vintage: (wine['vintage'] as num?)?.toInt() ??
          int.tryParse(wine['vintage']?.toString() ?? ''),
      producer: wine['producer']?.toString(),
      region: wine['region']?.toString(),
      wineType: (wine['type'] ?? wine['wine_type'])?.toString(),
    );
    if (offert != true || !mounted) return;

    final cellarId = b['cellar_id']?.toString() ?? ref.read(currentCellarIdProvider);
    if (cellarId != null) notifyCellarChanged(ref, cellarId);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(trSi(isFr, 'Bouteille offerte 🎁', 'Bottle given 🎁')),
    ));
    if (mounted) Navigator.of(context).maybePop();
  }

  /// Marque la bouteille comme « Entamée (à finir) » avec choix du mode de conservation (Cycle 3).
  Future<void> _marquerCommeEntamee() async {
    final brute = _selectedBottle;
    if (brute == null) return;
    final bObj = Bottle.fromJson(brute);
    final modes = BouteilleOuverte.estEffervescent(bObj.wine)
        ? const [BouteilleOuverte.modeBouchon]
        : const [
            BouteilleOuverte.modeBouchon,
            BouteilleOuverte.modeVacuVin,
            BouteilleOuverte.modeCoravin,
          ];
    final mode = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                tr('Comment conservez-vous cette bouteille entamée ?', 'How are you preserving this opened bottle?'),
                style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            for (final m in modes)
              ListTile(
                leading: Icon(Icons.wine_bar_outlined, color: accentLisible(c, const Color(0xFF8B1E3F))),
                title: Text(BouteilleOuverte.libelleMode(m)),
                subtitle: Text(
                  tr(
                    'À savourer sous {j} jours',
                    'Best enjoyed within {j} days',
                    {'j': BouteilleOuverte.dureeConseilleeJours(bObj.wine, preservationMode: m)},
                  ),
                ),
                onTap: () => Navigator.pop(c, m),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (mode == null || !mounted) return;
    final conteneur = ProviderScope.containerOf(context, listen: false);
    try {
      final enLigne = await conteneur.read(cellarRepositoryProvider).marquerBouteilleEntamee(
            bObj.id,
            cellarId: bObj.cellarId,
            openedAt: DateTime.now().toUtc(),
            preservationMode: mode,
          );
      notifyCellarChangedIn(conteneur, bObj.cellarId);
      conteneur.invalidate(bottleDetailProvider(bObj.id));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enLigne
                ? tr(
                    'Bouteille marquée comme entamée ({mode}).',
                    'Bottle marked as opened ({mode}).',
                    {'mode': BouteilleOuverte.libelleMode(mode)},
                  )
                : tr(
                    'Enregistrée hors ligne comme entamée ({mode}).',
                    'Saved offline as opened ({mode}).',
                    {'mode': BouteilleOuverte.libelleMode(mode)},
                  ),
          ),
        ),
      );
      if (context.canPop()) context.pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(messageDErreur(e)), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n?.checkoutTitle ?? tr('Déguster & Sortir de la Cave', 'Taste & take out of the cellar'))),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    // Bottle Selection View (if not preselected)
    if (_selectedBottle == null) {
      final filteredList = _cellarBottles.where((b) {
        if (_searchQuery.isEmpty) return true;
        final wine = b['wines'] as Map<String, dynamic>? ?? {};
        final name = (wine['name'] ?? '').toString().toLowerCase();
        final producer = (wine['producer'] ?? '').toString().toLowerCase();
        final vintage = (wine['vintage'] ?? '').toString();
        final q = _searchQuery.toLowerCase();
        return name.contains(q) || producer.contains(q) || vintage.contains(q);
      }).toList();

      return Scaffold(
        appBar: AppBar(
          title: Text(l10n?.checkoutTitle ?? tr('Déguster & Sortir de la Cave', 'Taste & take out of the cellar')),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: l10n?.searchWinePlaceholder ?? tr('Rechercher une bouteille dans votre cave...', 'Search your cellar for a bottle...'),
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
            Expanded(
              child: filteredList.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.wine_bar_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withAlpha(100)),
                          const SizedBox(height: 12),
                          Text(l10n?.emptyCellarTitle ?? tr('Aucune bouteille disponible', 'No bottle available'), style: theme.textTheme.titleMedium),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: filteredList.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final b = filteredList[index];
                        return LigneASortir(bouteille: b, onTap: () => setState(() => _selectedBottle = b));
                      },
                    ),
            ),
          ],
        ),
      );
    }

    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final wine = _selectedBottle!['wines'] as Map<String, dynamic>? ?? {};
    final wineName = wine['name'] ?? (trSi(isFr, 'Vin', 'Wine'));
    final vintage = wine['vintage'] != null ? '${wine['vintage']}' : (trSi(isFr, 'NM', 'NV'));
    final producer = wine['producer'] ?? 'Domaine';
    final region = wine['region'] as String? ?? '';
    final wineType = (wine['type'] ?? wine['wine_type'] ?? 'red').toString();
    final isWhite = wineType.toLowerCase().contains('blanc') || wineType.toLowerCase().contains('white');
    final isRose = wineType.toLowerCase().contains('rose') || wineType.toLowerCase().contains('rosé');
    final isSparkling = wineType.toLowerCase().contains('effervescent') ||
        wineType.toLowerCase().contains('champagne') ||
        wineType.toLowerCase().contains('petillant') ||
        wineType.toLowerCase().contains('sparkling');
    final isRed = !isWhite && !isRose && !isSparkling;
    final maxQty = _selectedBottle!['quantity'] as int? ?? 1;

    final profilesData = _selectedBottle!['profiles'] as Map<String, dynamic>?;
    final ownerDisplayName = profilesData?['display_name'] as String?;

    final advice = WineServiceAdvisor.pour(Wine.fromJson(wine), isFr: isFr);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n?.checkoutTitle ?? tr('Déguster & Sortir de la Cave', 'Taste & take out of the cellar')),
        leading: widget.bottleId == null
            ? IconButton(tooltip: tr('Retour', 'Back'), 
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _selectedBottle = null),
              )
            : null,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Selected Bottle Banner
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF8B1E3F).withAlpha(15),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF8B1E3F).withAlpha(60)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B1E3F),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.wine_bar, color: Colors.white, size: 32),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            WineTypeBadge(type: wineType),
                            if (ownerDisplayName != null && ownerDisplayName.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  l10n?.checkoutCellarOf(ownerDisplayName) ?? tr('Cave de {ownerDisplayName}', '{ownerDisplayName}\'s cellar', {'ownerDisplayName': ownerDisplayName}),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                            const Spacer(),
                            Text(
                              l10n?.checkoutStockBout(maxQty) ?? tr('Stock : {maxQty} bout.', 'Stock: {maxQty} btl.', {'maxQty': maxQty}),
                              style: TextStyle(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$wineName ($vintage)',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          producer,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Une bouteille peut sortir de la cave sans être bue. Jusqu'ici le seul chemin
            // passait par ici, donc par une note : on notait un vin qu'on n'avait pas
            // goûté, et cette note partait nourrir le profil de goût. Un lien discret
            // plutôt qu'un second bouton — l'immense majorité des sorties sont des
            // dégustations, et cet écran ne doit pas se dédoubler pour l'exception.
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: _offrirCetteBouteille,
                  icon: const Icon(Icons.card_giftcard, size: 16),
                  label: Text(
                    trSi(isFr, 'Vous l\'offrez plutôt ? →', 'Giving it away instead? →'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('marquer-entamee'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: _marquerCommeEntamee,
                  icon: const Icon(Icons.wine_bar_outlined, size: 16),
                  label: Text(
                    trSi(isFr, 'Entamée (à finir) →', 'Opened (to finish) →'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            // Rappel d'évolution sur une même cuvée (≥ 90 j) & garde-fou dernière bouteille (Cycle 3).
            Builder(builder: (context) {
              final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
              final favoris = ref.watch(favoriteWineIdsProvider);
              final bObj = Bottle.fromJson(_selectedBottle!);
              final evolution = EvolutionDeCaisse.dernierEssaiAncien(bObj.wineId, journal);
              final derniere = EvolutionDeCaisse.estDerniereBouteillePrecieuse(
                bObj,
                journal: journal,
                favorisIds: favoris,
              );
              if (evolution == null && !derniere) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (evolution != null)
                    Container(
                      key: const ValueKey('rappel-evolution-caisse'),
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.history_rounded, size: 18, color: Color(0xFFD4AF37)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(evolution.phrase, style: theme.textTheme.bodySmall?.copyWith(height: 1.35))),
                        ],
                      ),
                    ),
                  if (derniere)
                    Container(
                      key: const ValueKey('alerte-derniere-bouteille'),
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B1E3F).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.auto_awesome, size: 18, color: accentLisible(context, const Color(0xFF8B1E3F))),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr(
                                'C\'est votre dernière bouteille de ce vin que vous adorez.',
                                'This is your last bottle of a wine you love.',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            }),
            const SizedBox(height: 8),

            // =========================================================================
            // HERO TASTING CARD ("Taste this wine" / tr("Déguster ce vin", 'Taste this wine'))
            // Format Express ⚡ vs Format Sommelier 🎓 - Placed first at the top
            // =========================================================================
            _buildHeroTastingCard(theme, l10n),
            const SizedBox(height: 16),

            // Sommelier Immediate Service Advice & Storytelling Card
            _buildSommelierServiceCard(theme, wine, wineName, vintage, producer, region, wineType),
            const SizedBox(height: 20),

            // Number of bottles consumed
            if (maxQty > 1) ...[
              Text(l10n?.checkoutQtyOpened ?? tr('Nombre de bouteilles ouvertes', 'Number of bottles opened'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton.filledTonal(tooltip: tr('Un de moins', 'One less'), 
                    onPressed: _consumeCount > 1 ? () => setState(() => _consumeCount--) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('$_consumeCount', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  IconButton.filledTonal(tooltip: tr('Un de plus', 'One more'), 
                    onPressed: _consumeCount < maxQty ? () => setState(() => _consumeCount++) : null,
                    icon: const Icon(Icons.add),
                  ),
                  const SizedBox(width: 12),
                  Text(l10n?.checkoutQtyOfTotal(maxQty) ?? tr('sur {maxQty} en cave', 'of {maxQty} in the cellar', {'maxQty': maxQty}), style: theme.textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 20),
            ],

            // Convives, Famille & Amis Co-dégustateurs
            Row(
              children: [
                const Icon(Icons.people_alt, color: Color(0xFF8B1E3F), size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n?.checkoutWhoTasted ?? tr('Qui a dégusté ce vin avec vous ?', 'Who shared this wine with you?'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: _showAddCompanionDialog,
                  icon: const Icon(Icons.person_add, size: 15, color: Color(0xFF8B1E3F)),
                  label: Text(
                    '+ ${l10n?.checkoutAddGuest ?? tr("Ajouter un convive", 'Add a guest')}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F))),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l10n?.checkoutWhoTastedSubtitle ?? tr('Les goûts de chaque participant seront automatiquement enrichis dans son profil.', 'Each person\'s palate profile will learn from this tasting automatically.'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 11),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                // Companion / Family profiles (excluding primary "Moi")
                ..._companionProfiles.where((p) => !p.isPrimary).map((p) {
                  final isSelected = _selectedCoTasters.contains(p.name);
                  return FilterChip(
                    avatar: CircleAvatar(
                      backgroundColor: const Color(0xFFD4AF37),
                      radius: 10,
                      child: Text(
                        p.name.isNotEmpty ? p.name[0].toUpperCase() : '?',
                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                      ),
                    ),
                    label: Text(p.name),
                    selected: isSelected,
                    selectedColor: const Color(0xFF8B1E3F).withValues(alpha: 0.18),
                    checkmarkColor: const Color(0xFF8B1E3F),
                    labelStyle: TextStyle(
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? const Color(0xFF8B1E3F) : null,
                    ),
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _selectedCoTasters.add(p.name);
                        } else {
                          _selectedCoTasters.remove(p.name);
                        }
                      });
                    },
                  );
                }),
                // Registered Friends
                ..._friends.where((f) => !_companionProfiles.any((p) => p.name.toLowerCase() == f.displayName.toLowerCase())).map((f) {
                  final isSelected = _selectedCoTasters.contains(f.displayName);
                  return FilterChip(
                    avatar: const Text('🍷', style: TextStyle(fontSize: 13)),
                    label: Text('${f.displayName} (${f.handle})'),
                    selected: isSelected,
                    selectedColor: const Color(0xFF8B1E3F).withValues(alpha: 0.18),
                    checkmarkColor: const Color(0xFF8B1E3F),
                    labelStyle: TextStyle(
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? const Color(0xFF8B1E3F) : null,
                    ),
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _selectedCoTasters.add(f.displayName);
                        } else {
                          _selectedCoTasters.remove(f.displayName);
                        }
                      });
                    },
                  );
                }),
                // Les convives de la table sans fiche : un geste, et ils trinquent au journal.
                for (final nom in ConvivesDeLaTable.sansFiche(widget.convives, _companionProfiles, _friends))
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16, color: Color(0xFF8B1E3F)),
                    label: Text(nom),
                    onPressed: () => _ajouterLeConvive(nom),
                  ),
                // Quick add ActionChip
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16, color: Color(0xFF8B1E3F)),
                  label: Text(l10n?.checkoutAddGuestHint ?? tr('Ajouter (Papa, Maman...)', 'Add (Dad, Mum...)')),
                  onPressed: _showAddCompanionDialog,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Food paired
            TextField(
              controller: _foodController,
              decoration: InputDecoration(
                labelText: l10n?.checkoutFoodPairing ?? tr('Mets & Accords associés (optionnel)', 'Food pairing (optional)'),
                hintText: l10n?.checkoutFoodHint ?? tr('Ex: Côte de bœuf grillée, Risotto aux truffes...', 'E.g. grilled rib of beef, truffle risotto...'),
                prefixIcon: const Icon(Icons.restaurant),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 16),

            // Tasting Impressions / Notes
            TextField(
              controller: _notesController,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n?.checkoutNotes ?? tr('Impressions & Commentaires de dégustation', 'Impressions & tasting notes'),
                hintText: isRed
                    ? (l10n?.checkoutNotesHint ?? tr('Arômes, équilibre des tanins, fraîcheur, moment partagé...', 'Aromas, tannin balance, freshness, the moment shared...'))
                    : tr('Arômes, minéralité, vivacité, fraîcheur, accords mets...', 'Aromas, minerality, acidity, freshness, food pairings...'),
                prefixIcon: const Padding(
                  padding: EdgeInsets.only(bottom: 40),
                  child: Icon(Icons.edit_note),
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 16),

            // 10-point Rating (Placed last, as requested by user)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFF221C2B)
                    : const Color(0xFFF9F6F0),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n?.checkoutRating ?? tr('Note de dégustation', 'Rating'),
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            l10n?.checkoutRatingSubtitle ?? tr('Attribuez votre note globale après dégustation', 'Give your overall rating after tasting'),
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 11),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Du brun foncé sur l'or (03/12) : le blanc n'y avait que 2 de contraste.
                            const Icon(Icons.star, size: 16, color: Color(0xFF2B1D0E)),
                            const SizedBox(width: 4),
                            Text(
                              _noteTouchee ? '${aUneDecimale(_rating)} / 10' : '— / 10',
                              style: const TextStyle(color: Color(0xFF2B1D0E), fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Slider(
                    value: _rating,
                    min: 1.0,
                    max: 10.0,
                    divisions: 18,
                    activeColor: const Color(0xFFD4AF37),
                    label: '${aUneDecimale(_rating)} / 10',
                    onChanged: (val) {
                      setState(() {
                        _rating = val;
                        _noteTouchee = true;
                      });
                    },
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('1.0', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      Text(
                        !_noteTouchee
                            ? tr('Touchez le curseur pour noter', 'Move the slider to rate')
                            : _rating >= 9.5
                            ? (l10n?.ratingExceptional ?? tr('🏆 Exceptionnel', '🏆 Exceptional'))
                            : (_rating >= 8.5
                                ? (l10n?.ratingRemarkable ?? tr('✨ Remarquable', '✨ Remarkable'))
                                : (_rating >= 7.5
                                    ? (l10n?.ratingVeryGood ?? tr('🍷 Très bon', '🍷 Very good'))
                                    : (_rating >= 6.0
                                        ? (l10n?.ratingPleasant ?? tr('👍 Agréable', '👍 Pleasant'))
                                        : (l10n?.ratingPassable ?? tr('Passable', 'Fair'))))),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accentLisible(context, const Color(0xFFD4AF37))),
                      ),
                      Text('10.0', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Reassuring clarification for beginners / forgetful users
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.auto_stories_outlined, size: 18, color: Color(0xFF8B1E3F)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n?.checkoutJournalArchivedNotice ??
                          tr('Rassurez-vous : cette bouteille sera précieusement archivée dans votre Journal de Dégustation avec vos photos et notes.', 'Don\'t worry: this bottle will be kept safe in your tasting journal, with your photos and notes.'),
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // =========================================================================
            // SORTIE DE CAVE SIMPLE / RAPIDE
            // =========================================================================
            Container(
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFF221C28)
                    : const Color(0xFFF7F5F0),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: theme.brightness == Brightness.dark
                      ? Colors.white12
                      : Colors.black12,
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('📦', style: TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Text(
                        l10n?.checkoutFastRatingTitle ?? tr('Sortie de cave rapide', 'Quick take-out'),
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Primary fast exit button
                  FilledButton.tonalIcon(
                    onPressed: _isSubmitting ? null : _submitCheckout,
                    icon: _isSubmitting
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.bolt, color: Color(0xFFF59E0B), size: 20),
                    label: Text(
                      _isSubmitting
                          ? (l10n?.checkoutFastExitSubmitting ?? tr('Sortie en cours...', 'Taking out...'))
                          : !_noteTouchee
                              ? tr('Sortir sans noter ⚡', 'Exit without rating ⚡')
                              : (l10n?.checkoutFastExit ?? tr('Sortie rapide sans questionnaire ⚡', 'Quick take-out, no questionnaire ⚡')),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: theme.brightness == Brightness.dark ? Colors.white : Colors.black87,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.brightness == Brightness.dark
                          ? const Color(0xFF2E2A36)
                          : const Color(0xFFE9E4DC),
                      side: BorderSide(
                        color: theme.brightness == Brightness.dark
                            ? Colors.white24
                            : Colors.black12,
                      ),
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Compact 2-column actions for later / aeration timer
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isSubmitting ? null : _showDeferredReminderSelector,
                          icon: const Icon(Icons.nightlight_round, size: 15, color: Color(0xFFD4AF37)),
                          label: Text(
                            l10n?.checkoutActionDeferredRemind ?? tr('Rappel plus tard', 'Remind me later'),
                            style: const TextStyle(fontSize: 11.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isSubmitting
                              ? null
                              : () => _submitDecantingCheckout(advice.carafeMinutes > 0 ? advice.carafeMinutes : 30),
                          icon: const Icon(Icons.timer_outlined, size: 15, color: Color(0xFF38BDF8)),
                          label: Text(
                            l10n?.checkoutActionAerationTimer ?? tr('Chrono aération', 'Breathing timer'),
                            style: const TextStyle(fontSize: 11.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroTastingCard(ThemeData theme, AppLocalizations? l10n) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF8B1E3F), Color(0xFF5A1328)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFD4AF37), width: 1.6),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF8B1E3F).withValues(alpha: 0.35),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4AF37),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.stars, color: Colors.black87, size: 13),
                    const SizedBox(width: 4),
                    Text(
                      l10n?.checkoutRecommendedBadge ?? tr('Recommandé', 'Recommended'),
                      style: const TextStyle(
                        color: Colors.black87,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Text('🍷', style: TextStyle(fontSize: 20)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            l10n?.checkoutActionTastingTitle ?? tr('Déguster ce vin', 'Taste this wine'),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            _selectedCoTasters.isNotEmpty
                ? (l10n?.checkoutGuidedTastingShared ??
                    tr('Partagez vos impressions chacun son tour ou ensemble', 'Share your impressions one at a time or together'))
                : (l10n?.checkoutActionTastingSubtitle ??
                    tr('Analysez vos sensations & enrichissez votre carnet', 'Analyse what you taste & build up your journal')),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              // Format Express ⚡
              Expanded(
                child: Material(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: _isSubmitting ? null : () => _startGuidedTasting(isExpress: true),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.bolt, color: Color(0xFFF59E0B), size: 18),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  l10n?.tastingFormatExpress ?? 'Format Express',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            l10n?.tastingFormatExpressDesc ?? tr('1 page • 30 secondes', '1 page • 30 seconds'),
                            style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Format Sommelier 🎓
              Expanded(
                child: Material(
                  color: const Color(0xFFD4AF37).withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: _isSubmitting ? null : () => _startGuidedTasting(isExpress: false),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.school, color: Color(0xFFD4AF37), size: 18),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  l10n?.tastingFormatSommelier ?? 'Format Sommelier',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            l10n?.tastingFormatSommelierDesc ?? tr('5 étapes • Analyse complète', '5 steps • Full analysis'),
                            style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSommelierServiceCard(
    ThemeData theme,
    Map<String, dynamic> wine,
    String wineName,
    String vintage,
    String producer,
    String region,
    String wineType,
  ) {
    final l10n = AppLocalizations.of(context);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final vInt = int.tryParse(vintage);
    final advice = WineServiceAdvisor.pour(Wine.fromJson(wine), isFr: isFr);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.35)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4AF37).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.wine_bar, color: Color(0xFFD4AF37), size: 16),
              ),
              const SizedBox(width: 8),
              Text(
                l10n?.checkoutSommelierServiceAdvice ?? tr('Conseils Sommelier de Service', 'Sommelier\'s serving tips'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accentLisible(context, const Color(0xFFD4AF37))),
              ),
              const Spacer(),
              InkWell(
                onTap: _showStorytellingSheet,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF8B1E3F).withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.auto_stories, size: 13, color: Color(0xFF8B1E3F)),
                      const SizedBox(width: 4),
                      Text(
                        l10n?.checkoutHistoryAnecdotes ?? tr('Histoire & Anecdotes', 'History & anecdotes'),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F))),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Badges
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _serviceBadge(Icons.thermostat, advice.tempLabel, Colors.blue.shade300),
              _serviceBadge(
                Icons.hourglass_bottom,
                advice.carafeMinutes > 0 ? advice.carafeLabel : (l10n?.checkoutNoDecanting ?? tr('Pas de carafage', 'No decanting')),
                advice.carafeMinutes > 0 ? Colors.amber.shade400 : Colors.green.shade400,
              ),
              _serviceBadge(Icons.wine_bar_outlined, advice.glasswareType, Colors.purple.shade300),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            advice.decantingAdvice,
            style: TextStyle(fontSize: 11.5, height: 1.35, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          if (advice.carafeMinutes > 0) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                  foregroundColor: accentLisible(context, const Color(0xFF8B1E3F)),
                ),
                onPressed: () {
                  ref.read(activeAerationTimerProvider.notifier).start(
                    wineName: wineName,
                    vintage: vInt,
                    durationSeconds: advice.carafeMinutes * 60,
                    bottleId: _selectedBottle?['id'] as String?,
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n?.checkoutBottleUncorkedAerationSuccess(advice.carafeMinutes) ??
                          tr('⏱️ Chrono d\'aération ({carafeMinutes} min) lancé sur l\'écran de verrouillage !', '⏱️ Breathing timer ({carafeMinutes} min) started on the lock screen!', {'carafeMinutes': advice.carafeMinutes})),
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 3),
                    ),
                  );
                },
                icon: const Icon(Icons.timer_outlined, size: 15),
                label: Text(l10n?.checkoutStartTimerAction(advice.carafeMinutes) ?? tr('Lancer le chrono ({carafeMinutes}m) ⏱️', 'Start the timer ({carafeMinutes}m) ⏱️', {'carafeMinutes': advice.carafeMinutes}), style: const TextStyle(fontSize: 11.5)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _serviceBadge(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}

class _WineStorytellingSheet extends ConsumerStatefulWidget {
  final String wineName;
  final int? vintage;
  final String? producer;
  final String? region;
  final String? appellation;
  final String? wineType;
  final List<String>? grapes;

  const _WineStorytellingSheet({
    required this.wineName,
    this.vintage,
    this.producer,
    this.region,
    this.appellation,
    this.wineType,
    this.grapes,
  });

  @override
  ConsumerState<_WineStorytellingSheet> createState() => _WineStorytellingSheetState();
}

class _WineStorytellingSheetState extends ConsumerState<_WineStorytellingSheet> {
  WineStorytellingData? _storyData;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchStory();
  }

  Future<void> _fetchStory() async {
    try {
      final ai = ref.read(tastingAiAssistantServiceProvider);
      final data = await ai.generateWineStorytelling(
        wineName: widget.wineName,
        vintage: widget.vintage,
        producer: widget.producer,
        region: widget.region,
        appellation: widget.appellation,
        wineType: widget.wineType,
        grapes: widget.grapes,
      );
      if (mounted) {
        setState(() {
          _storyData = data;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _storyData = WineStorytellingData.fallback(
            wineName: widget.wineName,
            vintage: widget.vintage,
            region: widget.region ?? widget.appellation,
            grape: widget.grapes?.isNotEmpty == true ? widget.grapes!.first : null,
          );
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);

    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B1622) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withAlpha(80),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4AF37).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.auto_stories, color: Color(0xFFD4AF37), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n?.checkoutStoryTitle ?? tr('L\'Histoire de cette Bouteille 📖', 'The story of this bottle 📖'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      l10n?.checkoutStorySubtitle ?? tr('Anecdotes captivantes à raconter à table', 'Stories worth telling at the table'),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            // Le sommelier qui rédige (03/12), plutôt qu'un rond.
            child: _isLoading
                ? Center(
                    child: SingleChildScrollView(
                      child: ChatmelierWaitingStage(mascotte: Mascotte.sommelier, phrases: [
                        Phrase(l10n?.checkoutSommelierThinking ?? tr('Le sommelier prépare les anecdotes de dégustation...', 'The sommelier is preparing the stories...'),
                            l10n?.checkoutSommelierThinking ?? tr('Le sommelier prépare les anecdotes de dégustation...', 'The sommelier is preparing the stories...')),
                        const Phrase('Il raconte le terroir et les cépages…', 'Telling the terroir and the grapes…'),
                        const Phrase('Il retrouve l\'histoire du millésime…', 'Finding the story of the vintage…'),
                      ]),
                    ),
                  )
                : ListView(
                    children: [
                      _storyCard(
                        icon: Icons.landscape,
                        title: l10n?.checkoutStoryTerroir ?? tr('Terroir & Cépages', 'Terroir & grapes'),
                        content: _storyData!.terroirAndGrape,
                        color: Colors.green.shade400,
                      ),
                      const SizedBox(height: 12),
                      _storyCard(
                        icon: Icons.wb_sunny_outlined,
                        title: l10n?.checkoutStoryVintage ?? tr('L\'Histoire du Millésime', 'The story of the vintage'),
                        content: _storyData!.vintageClimate,
                        color: Colors.amber.shade400,
                      ),
                      const SizedBox(height: 12),
                      _storyCard(
                        icon: Icons.wine_bar,
                        title: l10n?.checkoutStoryTastingSecret ?? tr('Le Secret de Dégustation', 'The tasting secret'),
                        content: _storyData!.sommelierTip,
                        color: const Color(0xFF8B1E3F),
                      ),
                      const SizedBox(height: 12),
                      _storyCard(
                        icon: Icons.lightbulb_outline,
                        title: l10n?.checkoutStoryTableAnecdote ?? tr('L\'Anecdote de Table', 'The table anecdote'),
                        content: _storyData!.funFact,
                        color: Colors.blue.shade400,
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B1E3F),
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n?.checkoutCloseAndTaste ?? tr('Fermer & Déguster 🍷', 'Close & taste 🍷'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _storyCard({
    required IconData icon,
    required String title,
    required String content,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: color)),
                const SizedBox(height: 4),
                Text(content, style: const TextStyle(fontSize: 12.5, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Une bouteille de la liste « Déguster & Sortir » (02/12 : « cette vue est très moche » — un bouton large
/// écrasait le nom sur trois ou quatre lignes, et le domaine répétait le nom). Toute la carte se touche ; le
/// nom prend la largeur ; une pastille dit la couleur, ou que c'est un spiritueux.
class LigneASortir extends StatelessWidget {
  final Map<String, dynamic> bouteille;
  final VoidCallback onTap;

  const LigneASortir({super.key, required this.bouteille, required this.onTap});

  static (Color, IconData) _teinte(String type) {
    final t = type.toLowerCase();
    if (!TypeDeVin.estUnVin(t)) return (const Color(0xFF8D8D8D), Icons.liquor);
    if (t.contains('blanc') || t.contains('white')) return (const Color(0xFFE6C65C), Icons.wine_bar);
    if (t.contains('ros')) return (const Color(0xFFF48FB1), Icons.wine_bar);
    if (t.contains('spark') || t.contains('effervescent')) return (const Color(0xFFD4AF37), Icons.celebration);
    if (t.contains('moelleux') || t.contains('liquoreux') || t.contains('sweet') || t.contains('dessert')) {
      return (const Color(0xFFC77C02), Icons.wine_bar);
    }
    return (const Color(0xFF9B1B30), Icons.wine_bar);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vin = bouteille['wines'] as Map<String, dynamic>? ?? const {};
    final nom = (vin['name'] as String?)?.trim().isNotEmpty == true ? (vin['name'] as String).trim() : tr('Vin', 'Wine');
    final domaine = (vin['producer'] as String?)?.trim() ?? '';
    final millesime = vin['vintage'];
    final quantite = bouteille['quantity'] as int? ?? 1;
    final (couleur, icone) = _teinte((vin['type'] ?? vin['wine_type'] ?? 'red').toString());
    // Le domaine qui répète le nom (« Château Musset Chevalier » des deux côtés) ne se dit qu'une fois.
    final repete = domaine.isEmpty || nom.toLowerCase().contains(domaine.toLowerCase());
    final detail = [
      if (!repete) domaine,
      if (millesime != null) '$millesime',
    ].join(' · ');
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: tr('Sortir {vin}', 'Take out {vin}', {'vin': nom}),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: couleur.withAlpha(45), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icone, color: accentLisible(context, couleur), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nom, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                      if (detail.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        ),
                    ],
                  ),
                ),
                if (quantite > 1)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text('×$quantite', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ),
                Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
