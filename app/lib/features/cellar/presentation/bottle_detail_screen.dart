import 'dart:async';
import 'package:flutter/material.dart';
import '../../../shared/widgets/chatmelier_busy_button.dart';
import '../../../shared/widgets/chatmelier_shimmer.dart';
import '../../../shared/widgets/chatmelier_waiting_stage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/providers/premium_provider.dart';
import '../../monetization/domain/credits_ia.dart';
import '../../monetization/passer_par_une_video.dart';
import '../../../shared/services/fonctions_ia.dart';
import '../data/cote_a_la_demande.dart';
import '../data/favorite_wines_service.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/currency_helper.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../../../shared/widgets/drinking_window_badge.dart';
import '../../../shared/widgets/gaussian_drinking_curve.dart';
import '../../../shared/widgets/google_search_suggestions_bar.dart';
import '../../../shared/widgets/grape_chart.dart';
import '../../../shared/widgets/owner_avatar.dart';
import '../../../shared/widgets/bottle_image_view.dart';
import '../domain/verdict_qualite_prix.dart';
import '../domain/bottle.dart';
import '../domain/bouteille_ouverte.dart';
import '../domain/cellar.dart';
import '../domain/horizon_de_garde.dart';
import '../domain/wine.dart';
import '../../scan/presentation/pour_votre_palais.dart';
import '../../journal/presentation/journal_screen.dart';
import '../domain/wine_image_service.dart';
import '../domain/wine_service_advisor.dart';
import '../../../l10n/app_localizations.dart';
import '../../scan/presentation/review_screen.dart';
import '../../scan/data/scan_service.dart';
import '../../notifications/presentation/active_aeration_timer_banner.dart';
import '../../sharing/domain/vin_partage.dart';
import '../../sharing/presentation/partager_vin_sheet.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/presentation/carnet_terroir_sheet.dart';
import '../../terroir/presentation/widgets/accroche_terroir.dart';
import '../../terroir/presentation/widgets/terroir_resume_card.dart';
import 'terroir_map_view.dart';
import 'delete_bottle_dialog.dart';
import 'sommelier_table_mode_sheet.dart';
import 'bottle_edit_sheet.dart';
import 'shelf_grid_view_sheet.dart';
import 'widgets/furniture_graphic_card.dart';
import 'wine_enrichment_diff_dialog.dart';
import 'wine_reverse_food_pairing_sheet.dart';
import 'spirit_bottle_fill_view.dart';
import '../../offline/presentation/sync_provider.dart';
import '../../sommelier/presentation/thermal_aeration_calculator_sheet.dart';
import '../../sommelier/presentation/sommelier_storyteller_dialog.dart';
import 'aging_simulator_sheet.dart';
import 'widgets/fiche_dans_ma_langue.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../scan/domain/description_en_route.dart';

class BottleDetailScreen extends ConsumerStatefulWidget {
  final String id;
  const BottleDetailScreen({super.key, required this.id});

  @override
  ConsumerState<BottleDetailScreen> createState() => _BottleDetailScreenState();
}

class _BottleDetailScreenState extends ConsumerState<BottleDetailScreen> {
  /// « Cote relevée sur exemple-caviste.fr le 12/09/2026 » (V2.3 · B3).
  static String _origineDeLaCote(Wine wine) {
    final site = Uri.tryParse(wine.valeurSource ?? '')?.host;
    final date = wine.lastValuationDate;
    final jour = date == null ? null : DateFormat('dd/MM/yyyy').format(date);
    if (site == null || site.isEmpty) {
      return jour == null
          ? tr('Cote relevée sur le web', 'Price found on the web')
          : tr('Cote relevée sur le web le {date}', 'Price found on the web on {date}', {'date': jour});
    }
    return jour == null
        ? tr('Cote relevée sur {site}', 'Price found on {site}', {'site': site})
        : tr('Cote relevée sur {site} le {date}', 'Price found on {site} on {date}', {'site': site, 'date': jour});
  }

  /// La cote de ce vin, cherchée en ligne et sourcée (V2.5 · F8) : « toucher la valeur (ou
  /// « Non cotée ») lance une recherche Google sourcée pour ce vin ». Jamais de prix sans
  /// page source ; trouvée, elle s'affiche avec son site.
  Future<void> _chercherLaCote(String wineId) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    // Chaque cote est une recherche Google payante : quelques-unes offertes par jour, puis
    // une courte vidéo choisie (modèle économique, 87).
    final uid = conteneur.read(supabaseProvider).auth.currentUser?.id;
    final autorise = await PasserParUneVideo.autoriser(context,
        geste: GesteIa.cote, premium: conteneur.read(premiumProvider), uid: uid);
    if (!autorise || !mounted) return;
    setState(() => _coteEnCours = true);
    final service = CoteALaDemande(FonctionsIa(conteneur.read(supabaseProvider),
        assurerUneSession: conteneur.read(authRepositoryProvider).assurerUneSession));
    final resultat = await service.chercher(wineId);
    // Une cote introuvable n'en consomme pas une.
    if (resultat.trouvee) unawaited(CreditsIa.compterUnGeste(uid, GesteIa.cote));
    if (!mounted) return;
    setState(() => _coteEnCours = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(resultat.message)));
    if (!resultat.trouvee) return;
    await _loadBottleDetails();
    final currentCellar = conteneur.read(currentCellarIdProvider);
    notifyCellarChangedIn(conteneur, currentCellar);
    if (currentCellar != null) conteneur.invalidate(bottlesProvider(currentCellar));
  }

  Map<String, dynamic>? _bottleData;
  String? _labelPhotoUrl;
  bool _isLoading = true;
  bool _isEnriching = false;

  /// « Vérifier l'apogée en ligne » en cours (04/12) et résultat privé à cette session (lot B 13/12).
  bool _verificationApogee = false;
  Map<String, dynamic>? _apogeeEnLigne;

  /// La photo part au serveur (03/12) : le bouton « Photo » montre un anneau et ne se retouche pas.
  bool _photoEnCours = false;
  bool _coteEnCours = false;
  String? _error;

  final _apogeeKey = GlobalKey();
  final _fillLevelKey = GlobalKey();
  final _serviceKey = GlobalKey();
  final _terroirKey = GlobalKey();
  final _grapesKey = GlobalKey();
  final _elevageKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    Usage.trace('fiche_bouteille');
    _loadBottleDetails();
  }

  Future<void> _loadBottleDetails() async {
    setState(() => _isLoading = true);
    final supabase = ref.read(supabaseProvider);

    try {
      final res = await supabase
          .from('bottles')
          .select('*, wines(*), bottle_photos(storage_path), profiles!bottles_owner_id_fkey(display_name, avatar_url), cellars(name, nickname)')
          .eq('id', widget.id)
          .single()
          .timeout(const Duration(seconds: 10));

      // Check for uploaded bottle photo
      String? photoUrl;
      final photosList = res['bottle_photos'] as List?;
      if (photosList != null && photosList.isNotEmpty) {
        photoUrl = (photosList.first as Map<String, dynamic>)['storage_path'] as String?;
      }

      final winesMap = res['wines'] as Map<String, dynamic>?;
      if ((photoUrl == null || photoUrl.isEmpty) && winesMap != null) {
        photoUrl = winesMap['image_url'] as String? ?? 
            (winesMap['external_links'] is Map ? (winesMap['external_links'] as Map)['image_url'] as String? : null);
      }

      final wineObj = winesMap != null ? Wine.fromJson(winesMap) : null;
      if (photoUrl == null || !WineImageService.isValidImagePath(photoUrl)) {
        if (wineObj != null) {
          photoUrl = WineImageService.resolveWineImageUrl(wineObj);
        }
      }

      if (mounted) {
        setState(() {
          _bottleData = res;
          _labelPhotoUrl = photoUrl;
          _isLoading = false;
        });

        try {
          final offline = ref.read(offlineStorageServiceProvider);
          offline.applyOfflineUpdateBottle(widget.id, {
            'furniture_id': res['furniture_id'],
            'furniture_slot': res['furniture_slot'],
            'rack': res['rack'],
            'shelf': res['shelf'],
            'position': res['position'],
            'quantity': res['quantity'],
            'status': res['status'],
            'notes': res['notes'],
          });
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('BottleDetailScreen offline fallback: $e');
      final offline = ref.read(offlineStorageServiceProvider);
      final cellars = offline.getCachedCellars();
      Bottle? foundBottle;
      for (final c in cellars) {
        final cached = offline.getCachedBottles(c.id);
        final match = cached.where((b) => b.id == widget.id);
        if (match.isNotEmpty) {
          foundBottle = match.first;
          break;
        }
      }

      if (foundBottle != null) {
        final resolvedImg = WineImageService.isValidImagePath(foundBottle.photoUrl)
            ? foundBottle.photoUrl
            : (WineImageService.isValidImagePath(foundBottle.wine?.imageUrl)
                ? foundBottle.wine?.imageUrl
                : (foundBottle.wine != null ? WineImageService.resolveWineImageUrl(foundBottle.wine) : null));

        if (mounted) {
          setState(() {
            _bottleData = {
              'id': foundBottle!.id,
              'cellar_id': foundBottle.cellarId,
              'wine_id': foundBottle.wineId,
              'added_by': foundBottle.addedBy,
              'owner_id': foundBottle.ownerId,
              'quantity': foundBottle.quantity,
              'purchase_price': foundBottle.purchasePrice,
              'currency': foundBottle.currency,
              'rack': foundBottle.rack,
              'shelf': foundBottle.shelf,
              'position': foundBottle.position,
              'status': foundBottle.status,
              'notes': foundBottle.notes,
              'created_at': foundBottle.createdAt.toIso8601String(),
              'wines': foundBottle.wine?.toJson() ?? {},
              'profiles': null,
              'cellars': {'name': 'Cave', 'nickname': 'Cave'},
              'fill_level': foundBottle.fillLevel,
              'furniture_id': foundBottle.furnitureId,
              'furniture_slot': foundBottle.furnitureSlot,
              'bottle_size': foundBottle.bottleSize,
              'purchase_location': foundBottle.purchaseLocation,
              'source_type': foundBottle.sourceType,
              'source_details': foundBottle.sourceDetails,
              'purchase_date': foundBottle.purchaseDate?.toIso8601String(),
            };
            _labelPhotoUrl = resolvedImg;
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _error = e.toString();
            _isLoading = false;
          });
        }
      }
    }
  }

  Future<void> _showPhotoOptions(Wine wine) async {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1A1B) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.photo_camera_back, color: Color(0xFF8B1E3F), size: 22),
                ),
                const SizedBox(width: 12),
                Text(
                  trSi(isFr, 'Photo & Étiquette', 'Photo & Label'),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined, color: Color(0xFFD4AF37)),
              title: Text(trSi(isFr, 'Prendre une photo', 'Take a photo')),
              subtitle: Text(trSi(isFr, 'Photographier l\'étiquette de cette bouteille', 'Photograph this bottle\'s label')),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickAndSetPhoto(ImageSource.camera, wine);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: Color(0xFFD4AF37)),
              title: Text(trSi(isFr, 'Choisir depuis la galerie', 'Choose from gallery')),
              subtitle: Text(trSi(isFr, 'Sélectionner une photo existante', 'Select an existing photo')),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickAndSetPhoto(ImageSource.gallery, wine);
              },
            ),
            ListTile(
              leading: const Icon(Icons.auto_awesome, color: Color(0xFF722F37)),
              title: Text(trSi(isFr, 'Restaurer l\'étiquette officielle', 'Restore official label')),
              subtitle: Text(trSi(isFr, 'Appliquer le visuel haute résolution du domaine', 'Apply high-resolution estate visual')),
              onTap: () async {
                final conteneur = ProviderScope.containerOf(context, listen: false);
                Navigator.of(ctx).pop();
                final officialImg = WineImageService.resolveWineImageUrl(wine, forceDomainOrArchetype: true);
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                setState(() {
                  _labelPhotoUrl = officialImg;
                  if (_bottleData != null) {
                    _bottleData!['photo_url'] = null;
                    if (_bottleData!['wines'] is Map) {
                      (_bottleData!['wines'] as Map)['image_url'] = officialImg;
                    }
                  }
                });
                final repo = conteneur.read(cellarRepositoryProvider);
                await repo.updateBottle(widget.id, photoUrl: '');
                await repo.updateWine(wine.id, imageUrl: officialImg);
                final currentCellar = conteneur.read(currentCellarIdProvider);
                notifyCellarChangedIn(conteneur, currentCellar);
                if (mounted) {
                  final snackFr = Localizations.localeOf(context).languageCode == 'fr';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(trSi(snackFr, '✨ Étiquette officielle du domaine appliquée !', '✨ Official estate label applied!')),
                      backgroundColor: const Color(0xFF2E7D32),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndSetPhoto(ImageSource source, Wine wine) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source, imageQuality: 85);
      if (picked == null) return;
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();

      if (!mounted) return;
      setState(() {
        _photoEnCours = true;
        _labelPhotoUrl = picked.path;
        if (_bottleData != null) {
          _bottleData!['photo_url'] = picked.path;
          if (_bottleData!['wines'] is Map) {
            (_bottleData!['wines'] as Map)['image_url'] = picked.path;
          }
        }
      });

      // Save to bottle repo and wine repo
      final repo = conteneur.read(cellarRepositoryProvider);
      await repo.updateBottle(widget.id, photoUrl: picked.path);
      await repo.updateWine(wine.id, imageUrl: picked.path);

      // Upload to Supabase storage if online
      try {
        final scanService = ScanService(conteneur.read(supabaseProvider));
        final bytes = await picked.readAsBytes();
        final publicUrl = await scanService.uploadPhoto(
          bottleId: widget.id,
          imagePath: picked.path,
          imageBytes: bytes,
        );
        if (publicUrl != null) {
          await repo.updateBottle(widget.id, photoUrl: publicUrl);
          await repo.updateWine(wine.id, imageUrl: publicUrl);
          if (mounted) {
            setState(() {
              _labelPhotoUrl = publicUrl;
              if (_bottleData != null) {
                _bottleData!['photo_url'] = publicUrl;
                if (_bottleData!['wines'] is Map) {
                  (_bottleData!['wines'] as Map)['image_url'] = publicUrl;
                }
              }
            });
          }
        }
      } catch (e) {
        debugPrint('Photo upload notice: $e');
      }

      final currentCellar = conteneur.read(currentCellarIdProvider);
      notifyCellarChangedIn(conteneur, currentCellar);

      if (mounted) {
        final snackFr = Localizations.localeOf(context).languageCode == 'fr';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(trSi(snackFr, '📸 Photo de la bouteille enregistrée avec succès !', '📸 Bottle photo saved successfully!')),
            backgroundColor: const Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error picking photo: $e');
    } finally {
      if (mounted && _photoEnCours) setState(() => _photoEnCours = false);
    }
  }

  void _showFullEditSheet(Wine wine, Bottle bottle) {
    BottleEditSheet.show(
      context,
      bottle: bottle,
      wine: wine,
      onSaved: () {
        _loadBottleDetails();
      },
    );
  }

  void _showQuickEditPersonalNotes(Bottle bottleObj) {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final textCtrl = TextEditingController(text: bottleObj.notes ?? '');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return LibereALaFermeture(controleurs: [textCtrl], child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.edit_note, color: Color(0xFF8B1E3F), size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trSi(isFr, 'Mes Notes & Commentaires', 'My Notes & Comments'),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                          ),
                          Text(
                            trSi(isFr, 'Privé • Strictement réservé à votre usage', 'Private • Strictly for your personal use'),
                            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(tooltip: tr('Fermer', 'Close'), 
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: textCtrl,
                  maxLines: 4,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: trSi(isFr, 'Vos impressions, circonstances d\'achat, potentiel ressenti...', 'Your impressions, purchase context, perceived potential...'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (bottleObj.notes != null && bottleObj.notes!.trim().isNotEmpty) ...[
                      TextButton.icon(
                        onPressed: () async {
                          final conteneur = ProviderScope.containerOf(context, listen: false);
                          Navigator.pop(ctx);
                          final repo = conteneur.read(cellarRepositoryProvider);
                          await repo.updateBottle(bottleObj.id, notes: null);
                          if (!mounted) return;
                          setState(() {
                            if (_bottleData != null) _bottleData!['notes'] = null;
                          });
                          await _loadBottleDetails();
                          final currentCellar = conteneur.read(currentCellarIdProvider);
                          notifyCellarChangedIn(conteneur, currentCellar);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(trSi(isFr, '🗑️ Note personnelle effacée', '🗑️ Personal note cleared')),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                        label: Text(trSi(isFr, 'Effacer', 'Clear'), style: const TextStyle(color: Colors.redAccent)),
                      ),
                      const Spacer(),
                    ] else
                      const Spacer(),
                    OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(trSi(isFr, 'Annuler', 'Cancel')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () async {
                        final conteneur = ProviderScope.containerOf(context, listen: false);
                        final val = textCtrl.text.trim();
                        final newNotes = val.isEmpty ? null : val;
                        Navigator.pop(ctx);
                        final repo = conteneur.read(cellarRepositoryProvider);
                        await repo.updateBottle(bottleObj.id, notes: newNotes);
                        if (!mounted) return;
                        setState(() {
                          if (_bottleData != null) _bottleData!['notes'] = newNotes;
                        });
                        await _loadBottleDetails();
                        final currentCellar = conteneur.read(currentCellarIdProvider);
                        notifyCellarChangedIn(conteneur, currentCellar);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(trSi(isFr, '✅ Note personnelle enregistrée !', '✅ Personal note saved!')),
                              backgroundColor: const Color(0xFF2E7D32),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF8B1E3F),
                        foregroundColor: Colors.white,
                      ),
                      child: Text(trSi(isFr, 'Enregistrer', 'Save'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ));
      },
    );
  }

  Future<void> _enrichWineData(Wine wine) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    if (_isEnriching) return;
    setState(() => _isEnriching = true);

    try {
      final supabase = ref.read(supabaseProvider);
      final scanService = ScanService(supabase);

      // Le bandeau du détective reste en haut de la fiche tant que la recherche dure (03/12) : plus d'annonce
      // de quatre secondes qui disparaît avant la réponse.

      // Version vérifiée : si le nom du vin contredit la région renvoyée, une seconde
      // source est interrogée. Gardé par un budget strict — voir
      // GroundedVerificationBudget. C'est ici que la contradiction « Crémant du Jura →
      // Pauillac » remontée par un utilisateur est rattrapée.
      final enriched = await scanService.enrichWineDataVerified(
        wineName: wine.name,
        producer: wine.producer,
        vintage: wine.vintage,
        country: wine.country,
        region: wine.region,
        subRegion: wine.subRegion,
        appellation: wine.appellation,
        classification: wine.classification,
        wineType: wine.type,
        cuveeParcel: wine.cuveeParcel,
        alcoholPct: wine.alcoholPct,
      );

      // Parse grapes
      final rawGrapes = enriched['grapes'] as List<dynamic>?;
      final grapes = rawGrapes?.where((g) => g != null).map((g) => Grape.fromJson(g)).toList() ?? [];

      // Check for conflicts on manually overridden fields
      final overrides = wine.userOverrides.toSet();
      bool hasConflict = false;

      void testConflict(String key, dynamic currentVal, dynamic aiVal) {
        if (aiVal == null) return;
        if (overrides.contains(key)) {
          final s1 = currentVal?.toString().trim().toLowerCase() ?? '';
          final s2 = aiVal.toString().trim().toLowerCase();
          if (s1.isNotEmpty && s2.isNotEmpty && s1 != s2) {
            hasConflict = true;
          }
        }
      }

      testConflict('peak_drinking_start', wine.peakStart, enriched['peak_drinking_start']);
      testConflict('peak_drinking_end', wine.peakEnd, enriched['peak_drinking_end']);
      testConflict('ideal_drinking_start', wine.drinkStart, enriched['ideal_drinking_start']);
      testConflict('ideal_drinking_end', wine.drinkEnd, enriched['ideal_drinking_end']);
      testConflict('alcohol_pct', wine.alcoholPct, enriched['alcohol_pct']);
      testConflict('region', wine.region, enriched['region']);
      testConflict('country', wine.country, enriched['country']);
      testConflict('appellation', wine.appellation, enriched['appellation']);
      testConflict('producer', wine.producer, enriched['producer']);
      testConflict('name', wine.name, enriched['name']);
      testConflict('cuvee_parcel', wine.cuveeParcel, enriched['cuvee_parcel']);
      testConflict('classification', wine.classification, enriched['classification']);
      testConflict('tasting_notes', wine.tastingNotes, enriched['tasting_notes']);

      if (overrides.contains('grapes') && grapes.isNotEmpty) {
        final currentG = wine.grapes.map((g) => g.name).join(', ').toLowerCase();
        final aiG = grapes.map((g) => g.name).join(', ').toLowerCase();
        if (currentG.isNotEmpty && currentG != aiG) {
          hasConflict = true;
        }
      }

      if (hasConflict && mounted) {
        await WineEnrichmentDiffDialog.show(
          context,
          currentWine: wine,
          enrichedData: enriched,
          enrichedGrapes: grapes,
          onApply: (finalPayload, updatedOverrides) async {
            final conteneur = ProviderScope.containerOf(context, listen: false);
            final repo = conteneur.read(cellarRepositoryProvider);
            await repo.updateWine(
              wine.id,
              name: finalPayload['name'] as String?,
              producer: finalPayload['producer'] as String?,
              vintage: (finalPayload['vintage'] as num?)?.toInt() ?? int.tryParse(finalPayload['vintage']?.toString() ?? ''),
              wineType: finalPayload['wine_type'] as String?,
              country: finalPayload['country'] as String?,
              region: finalPayload['region'] as String?,
              subRegion: finalPayload['sub_region'] as String?,
              appellation: finalPayload['appellation'] as String?,
              classification: finalPayload['classification'] as String?,
              cuveeParcel: finalPayload['cuvee_parcel'] as String?,
              alcoholPct: (finalPayload['alcohol_pct'] as num?)?.toDouble(),
              idealDrinkingStart: (finalPayload['ideal_drinking_start'] as num?)?.toInt(),
              idealDrinkingEnd: (finalPayload['ideal_drinking_end'] as num?)?.toInt(),
              peakDrinkingStart: (finalPayload['peak_drinking_start'] as num?)?.toInt(),
              // La fin de l'apogée se perdait ici (04/12).
              peakDrinkingEnd: (finalPayload['peak_drinking_end'] as num?)?.toInt(),
              estimatedMarketValue: (finalPayload['estimated_market_value'] as num?)?.toDouble(),
              tastingNotes: finalPayload['tasting_notes'] as String?,
              foodPairings: (finalPayload['ai_food_pairings'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
              grapes: finalPayload['grapes'] != null
                  ? (finalPayload['grapes'] as List<dynamic>).where((g) => g != null).map((g) => Grape.fromJson(g)).toList()
                  : null,
              userOverrides: updatedOverrides,
            );
            // La fenêtre retenue du sommelier dit d'où elle vient (05/12), sauf si la personne a gardé la sienne.
            if (!Apogee.saisieParLaPersonne(updatedOverrides) &&
                (finalPayload['ideal_drinking_start'] != null || Apogee.gardeLue(enriched['garde_nm_ans']) != null)) {
              await repo.fusionnerLiensExternes(wine.id, Apogee.metadonnees(enriched, source: Apogee.sourceDe(enriched)));
            }
            if (mounted) await _loadBottleDetails();
            final currentCellar = conteneur.read(currentCellarIdProvider);
            notifyCellarChangedIn(conteneur, currentCellar);
            if (mounted) {
              final sFr = Localizations.localeOf(context).languageCode == 'fr';
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    trSi(sFr, '✨ Données et apogée mis à jour avec vos sélections !', '✨ Data and peak window updated with your selections!'),
                  ),
                  backgroundColor: const Color(0xFF2E7D32),
                ),
              );
            }
          },
        );
        return;
      }

      // If no conflict on manual overrides, update all non-override fields directly. La fenêtre ne s'écrit
      // que validée (rangée, physiquement tenable) et jamais sur une apogée écrite par la personne (04/12).
      final elevage = Apogee.elevageLu(enriched['elevage_type']);
      final fenetre = wine.apogeeSaisie
          ? null
          : Apogee.fenetreValidee(enriched,
              vintage: wine.vintage,
              type: wine.type,
              appellation: wine.appellation,
              classification: wine.classification,
              elevageType: wine.elevageType ?? elevage);
      final mois = _moisDElevage(enriched['elevage_months']);
      final updatePayload = <String, dynamic>{
        ...?fenetre,
        if (elevage != null && wine.elevageType == null) 'elevage_type': elevage,
        if (mois != null && wine.elevageMois == null) 'elevage_months': mois,
        if (enriched['estimated_market_value'] != null && !overrides.contains('estimated_market_value'))
          'estimated_market_value': enriched['estimated_market_value'],
        if (enriched['alcohol_pct'] != null && !overrides.contains('alcohol_pct'))
          'alcohol_pct': enriched['alcohol_pct'],
        if (enriched['classification'] != null && !overrides.contains('classification'))
          'classification': enriched['classification'],
        if (enriched['appellation'] != null && !overrides.contains('appellation'))
          'appellation': enriched['appellation'],
        if (enriched['sub_region'] != null && !overrides.contains('sub_region'))
          'sub_region': enriched['sub_region'],
        if (enriched['cuvee_parcel'] != null && !overrides.contains('cuvee_parcel'))
          'cuvee_parcel': enriched['cuvee_parcel'],
        if (enriched['tasting_notes'] != null && !overrides.contains('tasting_notes'))
          'tasting_notes': enriched['tasting_notes'],
        if (enriched['ai_summary'] != null && !overrides.contains('ai_summary'))
          'ai_summary': enriched['ai_summary'],
        if (enriched['food_pairings'] != null && !overrides.contains('ai_food_pairings'))
          'ai_food_pairings': enriched['food_pairings'],
        if (grapes.isNotEmpty && !overrides.contains('grapes'))
          'grapes': grapes.map((g) => g.toJson()).toList(),
      };

      await supabase.from('wines').update(updatePayload).eq('id', wine.id);
      // Par le conteneur après un await : l'écran a pu être quitté (05/12).
      final gardeNm = !wine.apogeeSaisie && wine.vintage == null && Apogee.gardeLue(enriched['garde_nm_ans']) != null;
      if (fenetre != null || gardeNm) {
        await conteneur.read(cellarRepositoryProvider).fusionnerLiensExternes(
            wine.id, Apogee.metadonnees(enriched, source: Apogee.sourceDe(enriched)));
      }

      // Reload bottle details
      if (mounted) await _loadBottleDetails();

      final currentCellar = conteneur.read(currentCellarIdProvider);
      notifyCellarChangedIn(conteneur, currentCellar);

      if (mounted) {
        final sFr = Localizations.localeOf(context).languageCode == 'fr';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trSi(sFr, '✨ Données œnologiques, cépages et apogée enrichis avec succès !', '✨ Oenological data, grapes, and peak window successfully enriched!'),
            ),
            backgroundColor: const Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final sFr = Localizations.localeOf(context).languageCode == 'fr';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trSi(sFr, 'Impossible d\'enrichir les données : {e}', 'Unable to enrich data: {e}', {'e': messageDErreur(e)}),
            ),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isEnriching = false);
    }
  }

  /// « Vérifier l'apogée en ligne » (04/12) : le sommelier cherche les sources œnologiques ; la fenêtre
  /// trouvée remplace celle de la fiche — jamais une fenêtre écrite par la personne —, et le serveur la
  /// garde pour tous dans le catalogue.
  Future<void> _verifierApogeeEnLigne(Wine wine, Bottle bouteille) async {
    if (_verificationApogee || wine.apogeeSaisie) return;
    final conteneur = ProviderScope.containerOf(context, listen: false);
    setState(() => _verificationApogee = true);
    try {
      final supabase = conteneur.read(supabaseProvider);
      final r = await ScanService(supabase).verifierApogee(
        wineName: wine.name,
        producer: wine.producer,
        vintage: wine.vintage,
        country: wine.country,
        region: wine.region,
        subRegion: wine.subRegion,
        appellation: wine.appellation,
        classification: wine.classification,
        wineType: wine.type,
        cuveeParcel: wine.cuveeParcel,
        alcoholPct: wine.alcoholPct,
        purchasePrice: bouteille.purchasePrice,
      );
      // Sans recherche, le modèle répondait de mémoire et la fiche prenait une autre fenêtre à chaque demande
      // (05/12 : « à chaque fois des résultats d'apogée différents », « Aucune source trouvée ») : une réponse
      // qui n'a pas cherché ne change plus rien.
      if (r['is_verified_online'] != true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Rien trouvé en ligne pour ce vin : la fiche garde son estimation.',
                'Nothing found online for this wine: the record keeps its estimate.')),
          ));
        }
        return;
      }
      final elevage = Apogee.elevageLu(r['elevage_type']);
      final fenetre = Apogee.fenetreValidee(r,
          vintage: wine.vintage,
          type: wine.type,
          appellation: wine.appellation,
          classification: wine.classification,
          elevageType: wine.elevageType ?? elevage);
      final gardeNm = wine.vintage == null && Apogee.gardeLue(r['garde_nm_ans']) != null;
      // Lot B (13/12, conformité conditions Gemini API / Grounding with Google Search) :
      // le résultat de la recherche Google s'affiche uniquement à cette personne dans sa session,
      // avec les suggestions Google, et ne s'écrit plus dans le catalogue partagé `public.wines`.
      final resultat = <String, dynamic>{
        ...r,
        if (fenetre != null) ...fenetre,
      };
      if (mounted) {
        final valide = fenetre != null || gardeNm;
        if (valide) setState(() => _apogeeEnLigne = resultat);
        final message = !valide
            ? tr('Aucune fenêtre fiable trouvée en ligne : la fiche garde la sienne.',
                'No reliable window found online: the record keeps its own.')
            : gardeNm
                ? tr('Garde vérifiée en ligne (affichage personnel).', 'Keeping time checked online (personal view).')
                : tr('Apogée vérifiée en ligne (affichage personnel).', 'Drinking window checked online (personal view).');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(message),
          backgroundColor: valide ? const Color(0xFF2E7D32) : null,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Vérification impossible : {e}', 'Check failed: {e}', {'e': messageDErreur(e)})),
          backgroundColor: Colors.redAccent,
        ));
      }
    } finally {
      if (mounted) setState(() => _verificationApogee = false);
    }
  }

  /// Superpose en mémoire le résultat de « Vérifier l'apogée en ligne » pour l'affichage
  /// personnel de cette session, sans écrire dans le catalogue partagé `public.wines`.
  Wine _vinAvecVerificationEnLigne(Wine wine) {
    final r = _apogeeEnLigne;
    if (r == null) return wine;
    return wine.copyWith(
      drinkStart: (r['ideal_drinking_start'] as num?)?.toInt() ?? wine.drinkStart,
      drinkEnd: (r['ideal_drinking_end'] as num?)?.toInt() ?? wine.drinkEnd,
      peakStart: (r['peak_drinking_start'] as num?)?.toInt() ?? wine.peakStart,
      peakEnd: (r['peak_drinking_end'] as num?)?.toInt() ?? wine.peakEnd,
      isVerifiedOnline: true,
      liensExternes: {
        ...wine.liensExternes,
        ...Apogee.metadonnees(r, source: Apogee.sourceDe(r)),
      },
    );
  }

  /// Une durée d'élevage tenable : 0 à 600 mois (la contrainte de la base).
  static int? _moisDElevage(Object? v) => v is int && v >= 0 && v <= 600 ? v : null;

  void _showApogeeExplanationDialog(BuildContext context) {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.hourglass_top, color: Color(0xFFD4AF37), size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                trSi(isFr, 'Qu\'est-ce que l\'Apogée ?', 'What is the Peak Window?'),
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
              trSi(isFr, 'L\'apogée est la période idéale pour déguster un vin. C\'est le moment où il atteint son équilibre parfait entre arômes, tanins et acidité.', 'The peak window is the ideal period to enjoy a wine. It is the moment when it reaches perfect balance between aromas, tannins, and acidity.'),
              style: const TextStyle(fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('⏳ ', style: TextStyle(fontSize: 16)),
                Expanded(
                  child: Text(
                    trSi(isFr, 'Trop jeune / En garde : le vin gagnera en complexité en vieillissant en cave.', 'Too young / Aging: the wine will gain complexity as it ages in cellar.'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('🍷 ', style: TextStyle(fontSize: 16)),
                Expanded(
                  child: Text(
                    trSi(isFr, 'À l\'apogée : le vin est à son sommet gustatif, moment idéal pour l\'ouvrir.', 'At peak: the wine is at its taste peak, perfect time to open it.'),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('⚠️ ', style: TextStyle(fontSize: 16)),
                Expanded(
                  child: Text(
                    trSi(isFr, 'En déclin : le vin approche ou dépasse sa limite de garde, à boire sans tarder.', 'In decline: the wine is nearing or past its aging limit, drink promptly.'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              trSi(isFr, '💡 Chatmelier estime cette fenêtre grâce à l\'IA à partir du domaine, de l\'appellation et du millésime. Vous pouvez la personnaliser à tout moment.', '💡 Chatmelier estimates this window using AI based on producer, appellation, and vintage. You can customize it at any time.'),
              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant, fontStyle: FontStyle.italic),
            ),
          ],
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B1E3F),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(trSi(isFr, 'Compris !', 'Got it!')),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditPriceDialog() async {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final currentPrice = (_bottleData!['purchase_price'] as num?)?.toDouble();
    String currentCurrency = _bottleData!['currency'] as String? ?? 'EUR';
    final priceCtrl = TextEditingController(text: currentPrice != null ? currentPrice.toStringAsFixed(2) : '');

    await showDialog(
      context: context,
      builder: (ctx) => LibereALaFermeture(
        controleurs: [priceCtrl],
        child: StatefulBuilder(
          builder: (context, setDlgState) => AlertDialog(
            title: Text(trSi(isFr, 'Modifier Prix & Devise', 'Edit Price & Currency')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: trSi(isFr, 'Prix d\'achat unitaire', 'Unit purchase price'),
                    prefixText: '${CurrencyHelper.getSymbol(currentCurrency)} ',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: currentCurrency,
                  decoration: InputDecoration(
                    labelText: trSi(isFr, 'Devise d\'achat', 'Purchase currency'),
                    border: const OutlineInputBorder(),
                  ),
                  items: CurrencyHelper.supportedCurrencies.map((c) {
                    return DropdownMenuItem<String>(
                      value: c.code,
                      child: Text('${c.code} (${c.symbol}) - ${c.name}'),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setDlgState(() => currentCurrency = val);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(trSi(isFr, 'Annuler', 'Cancel')),
              ),
              FilledButton(
                onPressed: () async {
                  final conteneur = ProviderScope.containerOf(context, listen: false);
                  final newPrice = double.tryParse(priceCtrl.text.trim().replaceAll(',', '.'));
                  final repo = conteneur.read(cellarRepositoryProvider);
                  await repo.updateBottle(
                    widget.id,
                    purchasePrice: newPrice,
                    currency: currentCurrency,
                  );
                  final cellarId = _bottleData!['cellar_id'] as String?;
                  notifyCellarChanged(ref, cellarId);
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    _loadBottleDetails();
                  }
                },
                child: Text(trSi(isFr, 'Enregistrer', 'Save')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    if (_isLoading) {
      return const Scaffold(
        body: SqueletteDePage(hauteurDuHaut: 260),
      );
    }

    if (_error != null || _bottleData == null) {
      return Scaffold(
        appBar: AppBar(title: Text(trSi(isFr, 'Fiche Bouteille', 'Bottle Details'))),
        body: Center(child: Text(trSi(isFr, 'Erreur : {v1}', 'Error: {v1}', {'v1': _error ?? trSi(isFr, 'Bouteille introuvable', 'Bottle not found')}))),
      );
    }

    final l10n = AppLocalizations.of(context);
    final wineRaw = _bottleData!['wines'] as Map<String, dynamic>;
    final wine = Wine.fromJson(wineRaw);
    final ownerProfile = _bottleData!['profiles'] as Map<String, dynamic>?;

    final quantity = _bottleData!['quantity'] as int? ?? 1;
    final purchasePrice = (_bottleData!['purchase_price'] as num?)?.toDouble();
    final currency = _bottleData!['currency'] as String? ?? 'EUR';
    final status = _bottleData!['status'] as String? ?? 'in_cellar';
    final isConsumed = status == 'consumed';

    final rack = _bottleData!['rack'] as String?;
    final shelf = _bottleData!['shelf'] as String?;
    final position = _bottleData!['position'] as String?;
    final rawUserNotes = _bottleData!['notes'] as String?;
    final isAIPollutedNote = rawUserNotes != null &&
        (rawUserNotes.trim().toLowerCase() == (wine.tastingNotes ?? '').trim().toLowerCase() ||
         rawUserNotes.trim().toLowerCase() == (wine.summary ?? '').trim().toLowerCase() ||
         rawUserNotes.contains('Sortie enregistrée par commande vocale'));
    final userNotes = isAIPollutedNote ? null : rawUserNotes;
    final isViewOnly = ref.watch(currentCellarRoleProvider) == 'viewer';

    final fillLevel = (_bottleData!['fill_level'] as num?)?.toInt() ?? 100;

    final bottleObj = Bottle(
      id: widget.id,
      cellarId: _bottleData!['cellar_id'] as String? ?? '',
      wineId: _bottleData!['wine_id'] as String? ?? '',
      addedBy: _bottleData!['added_by'] as String? ?? '',
      ownerId: _bottleData!['owner_id'] as String? ?? '',
      quantity: quantity,
      purchasePrice: purchasePrice,
      currency: currency,
      rack: rack,
      shelf: shelf,
      position: position,
      status: status,
      notes: userNotes,
      createdAt: DateTime.tryParse(_bottleData!['created_at']?.toString() ?? '') ?? DateTime.now(),
      wine: wine,
      fillLevel: fillLevel,
      furnitureId: (_bottleData!['furniture_id'] ?? _bottleData!['furnitureId'])?.toString(),
      furnitureSlot: (_bottleData!['furniture_slot'] ?? _bottleData!['furnitureSlot'])?.toString(),
      bottleSize: (_bottleData!['bottle_size'] ?? _bottleData!['bottleSize'])?.toString() ?? '75cl',
      purchaseLocation: (_bottleData!['purchase_location'] ?? _bottleData!['purchaseLocation'])?.toString(),
      sourceType: (_bottleData!['source_type'] ?? _bottleData!['sourceType'])?.toString(),
      sourceDetails: (_bottleData!['source_details'] ?? _bottleData!['sourceDetails'])?.toString(),
      purchaseDate: DateTime.tryParse((_bottleData!['purchase_date'] ?? _bottleData!['purchaseDate'])?.toString() ?? ''),
      photoUrl: _labelPhotoUrl,
      ownerName: (_bottleData!['profiles'] as Map<String, dynamic>?)?['display_name'] as String?,
      openedAt: (_bottleData!['opened_at'] ?? _bottleData!['openedAt']) != null
          ? DateTime.tryParse((_bottleData!['opened_at'] ?? _bottleData!['openedAt']).toString())
          : null,
      preservationMode: (_bottleData!['preservation_mode'] ?? _bottleData!['preservationMode'])?.toString(),
    );

    final cavesPourStockage = ref.watch(userCellarsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    String? storageCondition;
    for (final c in cavesPourStockage) {
      final cMap = c['cellars'];
      if (cMap is Map && (cMap['id']?.toString() ?? c['cellar_id']?.toString()) == bottleObj.cellarId) {
        storageCondition = cMap['storage_condition']?.toString();
        break;
      }
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // Sliver Hero App Bar
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            leading: IconButton(tooltip: tr('Retour', 'Back'), 
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/');
                }
              },
            ),
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(
                start: 56,
                end: 180,
                bottom: 14,
              ),
              title: Text(
                wine.vintage != null ? '${wine.name} (${wine.vintage})' : wine.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 8)],
                ),
              ),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  BottleImageView(
                    imagePath: _labelPhotoUrl,
                    wineType: wine.type,
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: 0,
                    fit: BoxFit.cover,
                  ),
                  // Gradient overlay for text readability
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black87],
                      ),
                    ),
                  ),
                  if (!isViewOnly)
                    Positioned(
                      bottom: 16,
                      right: 16,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _photoEnCours ? null : () => _showPhotoOptions(wine),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white38, width: 1),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _photoEnCours
                                    ? const SizedBox(width: 14, height: 14, child: AnneauDeBouton(couleur: Colors.white))
                                    : const Icon(Icons.camera_alt, color: Colors.white, size: 14),
                                const SizedBox(width: 5),
                                const Text(
                                  'Photo',
                                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              IconButton(
                key: const Key('bottle_share_button'),
                icon: const Icon(Icons.share_outlined, color: Colors.white),
                tooltip: trSi(isFr, 'Partager ce vin avec un ami', 'Share this wine with a friend'),
                onPressed: () => PartagerVinSheet.montrer(
                  context,
                  ref,
                  vin: VinPartage.depuisVin(wine),
                ),
              ),
              if (!isViewOnly)
                IconButton(
                  icon: const Icon(Icons.edit_outlined, color: Colors.white),
                  tooltip: trSi(isFr, 'Modifier toutes les informations', 'Edit all details'),
                  onPressed: () => _showFullEditSheet(wine, bottleObj),
                ),
              IconButton(
                icon: _isEnriching
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.auto_awesome, color: Color(0xFFD4AF37)),
                tooltip: trSi(isFr, 'Chercher données manquantes / Vérifier avec l\'IA', 'Find missing data / Verify with AI'),
                onPressed: _isEnriching ? null : () => _enrichWineData(wine),
              ),
            ],
          ),

          // Content body
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_isEnriching)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                      ),
                      child: const ChatmelierWaitingStage.compact(mascotte: Mascotte.detective, phrases: [
                        Phrase('Chatmelier recherche les données et cépages manquants…', 'Chatmelier is searching for missing data and grape varieties…'),
                        Phrase('Il vérifie l\'appellation et la garde…', 'Checking the appellation and ageing…'),
                      ]),
                    ),
                  // Badges Row
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            WineTypeBadge(type: wine.type),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF2C2416) : const Color(0xFFFFF8E7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFD4AF37).withValues(alpha: 0.6),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.wine_bar, size: 12, color: Color(0xFFD4AF37)),
                                  const SizedBox(width: 4),
                                  Text(
                                    bottleObj.sizeObject.localizedLabel(context),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? const Color(0xFFF3E5AB) : const Color(0xFF8C6D05),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (wine.alcoholPct != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isDark ? Colors.white12 : Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isDark ? Colors.white24 : Colors.grey.shade400,
                                  ),
                                ),
                                child: Text(
                                  '${wine.alcoholPct!.toStringAsFixed(wine.alcoholPct! % 1 == 0 ? 0 : 1)}% vol',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? Colors.white70 : Colors.black87,
                                  ),
                                ),
                              ),
                            ],
                            if (BouteilleOuverte.evaluer(bottleObj) case final etatOuverte?)
                              Builder(builder: (context) {
                                final couleurOuverte = accentLisible(
                                  context,
                                  etatOuverte.estUrgente ? const Color(0xFFC62828) : const Color(0xFF8B1E3F),
                                );
                                return Container(
                                  key: const ValueKey('pilule-bouteille-entamee'),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: couleurOuverte.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: couleurOuverte),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        etatOuverte.libelleCourt,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: couleurOuverte,
                                        ),
                                      ),
                                      if (!isViewOnly) ...[
                                        const SizedBox(width: 4),
                                        InkWell(
                                          key: const ValueKey('reinitialiser-bouteille-entamee'),
                                          borderRadius: BorderRadius.circular(10),
                                          onTap: () async {
                                            final conteneur = ProviderScope.containerOf(context, listen: false);
                                            final messager = ScaffoldMessenger.maybeOf(context);
                                            try {
                                              await conteneur.read(cellarRepositoryProvider).marquerBouteilleEntamee(
                                                    bottleObj.id,
                                                    cellarId: bottleObj.cellarId,
                                                    openedAt: null,
                                                    preservationMode: null,
                                                  );
                                              notifyCellarChangedIn(conteneur, bottleObj.cellarId);
                                              if (mounted) {
                                                setState(() {
                                                  _bottleData = {
                                                    ..._bottleData!,
                                                    'opened_at': null,
                                                    'preservation_mode': null,
                                                  };
                                                });
                                              }
                                              messager?.showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    tr('Statut « entamée » retiré.', 'Opened status cleared.'),
                                                  ),
                                                ),
                                              );
                                            } catch (e) {
                                              messager?.showSnackBar(
                                                SnackBar(content: Text(messageDErreur(e)), backgroundColor: Colors.red),
                                              );
                                            }
                                          },
                                          child: Tooltip(
                                            message: tr('Terminée / réinitialiser', 'Finished / clear'),
                                            child: Icon(Icons.close_rounded, size: 14, color: couleurOuverte),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              }),
                            if (wine.sansFenetreDeGarde) ...[
                              Builder(
                                builder: (context) {
                                  final fillLevel = bottleObj.fillLevel;
                                  final fillColor = fillLevel <= 20
                                      ? Colors.redAccent
                                      : fillLevel <= 50
                                          ? Colors.orangeAccent
                                          : Colors.amber.shade400;
                                  final borderColor = fillLevel <= 20
                                      ? Colors.red.shade700
                                      : fillLevel <= 50
                                          ? Colors.orange.shade700
                                          : Colors.amber.shade700;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: isDark ? const Color(0xFF2A2325) : const Color(0xFFFAF0E6),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: borderColor.withValues(alpha: 0.85), width: 1),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.local_bar, size: 12, color: fillColor),
                                        const SizedBox(width: 4),
                                        Text(
                                          '$fillLevel% ${trSi(isFr, "plein", "full")}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: fillColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ] else ...[
                              // L'état de la bouteille : son format, son entrée en cave et son stockage (05/12 + Cycle 3).
                              DrinkingWindowBadge(
                                status: bottleObj.statutEn(DateTime.now().year, storageCondition: storageCondition),
                              ),
                            ],
                            if (!wine.isSpirit)
                              Builder(
                                builder: (context) {
                                  final carnet = CarnetTerroirResolver.resoudrePourVin(wine);
                                  if (carnet == null) return const SizedBox.shrink();
                                  return Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (carnet.aDonneesAppellation)
                                        PiluleInfoInline(
                                          label: carnet.titreAppellation,
                                          onTap: () => CarnetTerroirSheet.montrer(
                                            context,
                                            vin: wine,
                                            fiche: carnet,
                                            ongletInitial: OngletCarnetTerroir.appellation,
                                          ),
                                        ),
                                      if ((wine.producer ?? '').trim().isNotEmpty)
                                        PiluleInfoInline(
                                          label: wine.producer!.trim(),
                                          accentOr: false,
                                          onTap: () => CarnetTerroirSheet.montrer(
                                            context,
                                            vin: wine,
                                            fiche: carnet,
                                            ongletInitial: OngletCarnetTerroir.domaine,
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                      if (ownerProfile != null) ...[
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OwnerAvatar(
                              displayName: ownerProfile['display_name'] ?? 'User',
                              avatarUrl: ownerProfile['avatar_url'],
                              size: 24,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              ownerProfile['display_name'] ?? '',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Rappel d'évolution de caisse, verticale & alerte dernière bouteille précieuse (Cycle 3)
                  Builder(
                    builder: (context) {
                      final journal = ref.watch(mesDegustationsProvider).value ?? const [];
                      final favoris = ref.watch(favoriteWineIdsProvider);
                      final rappel = EvolutionDeCaisse.dernierEssaiAncien(wine.id, journal);
                      final verticale = EvolutionDeCaisse.verticalePour(wine.id, journal);
                      final dernierePrecieuse = EvolutionDeCaisse.estDerniereBouteillePrecieuse(
                        bottleObj,
                        journal: journal,
                        favorisIds: favoris,
                      );
                      if (rappel == null && !dernierePrecieuse && verticale.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          key: const ValueKey('carte-evolution-caisse'),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: (dernierePrecieuse ? Colors.amber : theme.colorScheme.primary)
                                .withValues(alpha: isDark ? 0.14 : 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: (dernierePrecieuse ? Colors.amber.shade700 : theme.colorScheme.primary)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (dernierePrecieuse)
                                Row(
                                  children: [
                                    Icon(Icons.auto_awesome, size: 15, color: Colors.amber.shade700),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        tr(
                                          'Dernière bouteille précieuse de cette cuvée',
                                          'Last treasured bottle of this wine',
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: isDark ? Colors.amber.shade300 : Colors.amber.shade900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              if (dernierePrecieuse && rappel != null) const SizedBox(height: 4),
                              if (rappel != null)
                                Text(
                                  rappel.phrase,
                                  style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                                ),
                              if (verticale.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                ExpansionTile(
                                  tilePadding: EdgeInsets.zero,
                                  childrenPadding: const EdgeInsets.only(top: 4),
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  title: Text(
                                    tr(
                                      'Évolution dans le temps ({n} dégustations)',
                                      'Evolution over time ({n} tastings)',
                                      {'n': verticale.length},
                                    ),
                                    style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  children: [
                                    for (final e in verticale)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              DateFormat('MMM yyyy', trSi(isFr, 'fr', 'en')).format(e.consumedAt),
                                              style: theme.textTheme.bodySmall?.copyWith(
                                                fontWeight: FontWeight.w600,
                                                color: theme.colorScheme.onSurfaceVariant,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (e.displayRating != null)
                                              Text(
                                                '${auPlusUneDecimale(e.displayRating!)}/10',
                                                style: theme.textTheme.bodySmall?.copyWith(
                                                  fontWeight: FontWeight.bold,
                                                  color: accentLisible(context, const Color(0xFF8B1E3F)),
                                                ),
                                              ),
                                            if ((e.tastingNotes ?? '').trim().isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  e.tastingNotes!.trim(),
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme.textTheme.bodySmall,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),

                  // Title & Cuvée / Parcel
                  if (wine.producer != null && wine.producer!.isNotEmpty)
                    Text(
                      wine.producer!,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: accentLisible(context, theme.colorScheme.primary),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  Text(
                    wine.vintage != null && wine.vintage! > 0
                        ? '${wine.name} (${wine.vintage})'
                        : (bottleObj.purchaseDate != null
                            ? '${wine.name} (${trSi(isFr, "NM • Achat {v1}", "NV • Cellared {v1}", {'v1': bottleObj.purchaseDate!.year})})'
                            : (wine.tracksFillLevel ? wine.name : '${wine.name} (${trSi(isFr, "NM", "NV")})')),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (wine.cuveeParcel != null && wine.cuveeParcel!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Cuvée / Parcel: ${wine.cuveeParcel}',
                        style: TextStyle(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],

                  // Ce qu'est devenue la bouteille, quand elle a été offerte.
                  //
                  // « Proposer de log à qui il est offert » ne vaut que si on peut le
                  // relire : une information qu'on saisit et qui n'est jamais réaffichée
                  // n'est pas une trace, c'est un formulaire.
                  if (bottleObj.isGifted && (bottleObj.giftedTo ?? '').isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.card_giftcard, size: 15, color: Color(0xFF8B1E3F)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            bottleObj.giftedAt != null
                                ? (trSi(isFr, 'Offerte à {giftedTo} le {v1}', 'Given to {giftedTo} on {v1}', {'giftedTo': bottleObj.giftedTo, 'v1': _formatDateCourte(bottleObj.giftedAt!)}))
                                : (trSi(isFr, 'Offerte à {giftedTo}', 'Given to {giftedTo}', {'giftedTo': bottleObj.giftedTo})),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: accentLisible(context, const Color(0xFF8B1E3F)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],

                  // Bottle Fill View (Spirits, Liqueurs & Fortified/Mutés)
                  if (wine.tracksFillLevel) ...[
                    const SizedBox(height: 14),
                    Container(
                      key: _fillLevelKey,
                      child: SpiritBottleFillView(
                        fillLevel: bottleObj.fillLevel,
                        spiritType: wine.type,
                        wineName: wine.name,
                        readOnly: isViewOnly,
                        onFillLevelChanged: (newLevel) async {
                          final conteneur = ProviderScope.containerOf(context, listen: false);
                          setState(() {
                            _bottleData!['fill_level'] = newLevel;
                          });
                          final repo = conteneur.read(cellarRepositoryProvider);
                          await repo.updateBottle(bottleObj.id, fillLevel: newLevel);
                          final currentCellar = conteneur.read(currentCellarIdProvider);
                          notifyCellarChangedIn(conteneur, currentCellar);
                        },
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // ================= AGIR SUR CETTE BOUTEILLE =================
                  // Les deux gestes du moment : la boire, ou la servir. Le reste — en ajouter
                  // un exemplaire, la supprimer — relève de la tenue de cave et attend en bas.
                  if (!isConsumed && !ref.watch(currentCellarRoleProvider.select((r) => r == 'viewer'))) ...[
                    // La boire : action principale, la seule en plein contraste.
                    FilledButton.icon(
                      onPressed: () {
                        HapticFeedback.heavyImpact();
                        context.push('/checkout?bottleId=${widget.id}');
                      },
                      icon: const Icon(Icons.wine_bar, color: Colors.white, size: 22),
                      label: Text(
                        '${l10n?.bottleDetailDrinkButton ?? (trSi(isFr, "Sortir cette bouteille", "Checkout this bottle"))} 🍷',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          letterSpacing: 0.3,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF8B1E3F),
                        foregroundColor: Colors.white,
                        elevation: 3,
                        shadowColor: const Color(0xFF8B1E3F).withValues(alpha: 0.4),
                        minimumSize: const Size.fromHeight(54),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // La servir maintenant : température, carafage, notes de service.
                    OutlinedButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        SommelierTableModeSheet.show(context, bottle: bottleObj);
                      },
                      icon: const Icon(Icons.room_service_outlined, color: Color(0xFFD4AF37)),
                      label: Text(
                        trSi(isFr, 'Mode Sommelier à Table (Service & Notes)', 'Table Sommelier Mode (Service & Notes)'),
                        style: TextStyle(color: accentLisible(context, const Color(0xFFD4AF37)), fontWeight: FontWeight.bold),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFD4AF37), width: 1.4),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ] else if (!isConsumed)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.visibility, size: 16, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Text(
                            trSi(isFr, 'Vous êtes lecteur de cette cave', 'You are a viewer of this cellar'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),

                  // « Pour votre palais : X % », et ses raisons au toucher (retour du 08/12).
                  PourVotrePalais(vin: wine),

                  // Discuter de ce vin, près du haut (03/12) : il était sous les notes, tout en bas.
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        final vStr = wine.vintage != null && wine.vintage! > 0 ? '${wine.vintage}' : '';
                        final uri = Uri(
                          path: '/chat',
                          queryParameters: {
                            'bottleId': bottleObj.id,
                            'wineId': wine.id,
                            'wineName': wine.name,
                            'vintage': vStr,
                            'producer': wine.producer ?? '',
                            'region': wine.region,
                            'appellation': wine.appellation ?? '',
                            'wineType': wine.type,
                          },
                        );
                        context.push(uri.toString());
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              const Color(0xFF8B1E3F).withValues(alpha: 0.12),
                              const Color(0xFFD4AF37).withValues(alpha: 0.15),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFD4AF37).withValues(alpha: 0.5),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.chat_bubble_outline, size: 18, color: Color(0xFFD4AF37)),
                            const SizedBox(width: 8),
                            // Texte agrandi du téléphone : le libellé passe à la ligne (79 px de
                            // débordement à 150 %, 09/10).
                            Flexible(
                              child: Text(
                                trSi(isFr, '💬 Discuter de ce vin avec le Chatmelier', '💬 Chat about this wine with Chatmelier'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: accentLisible(context, const Color(0xFFD4AF37)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Un fait sur ce vin, un autre chaque jour : le Carnet Terroir n'était que tout en bas (31/12).
                  AccrocheTerroir(vin: wine, lieu: 'cave', tourne: true, marge: const EdgeInsets.only(bottom: 16)),

                  // ================= QUICK SOMMAIRE NAVIGATION =================
                  _buildQuickNavBar(context, wine, isFr),

                  // ================= SOMMELIER SERVICE & TEMPERATURE ADVICE =================
                  Container(
                    key: _serviceKey,
                    child: Builder(
                      builder: (context) {
                        final advice = WineServiceAdvisor.pour(wine, isFr: isFr);
                        return Card(
                          elevation: 1,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.wine_bar, color: Color(0xFF8B1E3F), size: 22),
                                    const SizedBox(width: 8),
                                    // Texte agrandi du téléphone : le titre passe à la ligne.
                                    Expanded(
                                      child: Text(
                                        trSi(isFr, 'Conseils de Service & Dégustation', 'Service & Tasting Advice'),
                                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    // Température Idéale
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE3F2FD),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(Icons.thermostat, color: Color(0xFF1976D2), size: 18),
                                                const SizedBox(width: 4),
                                                Text(trSi(isFr, 'Température', 'Temperature'), style: const TextStyle(color: Color(0xFF0D47A1), fontWeight: FontWeight.bold, fontSize: 12)),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              advice.tempLabel,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0D47A1)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    // Temps de carafage
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFBE9E7),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(Icons.hourglass_top, color: Color(0xFFD84315), size: 18),
                                                const SizedBox(width: 4),
                                                Text(trSi(isFr, 'Aération', 'Aeration'), style: const TextStyle(color: Color(0xFFBF360C), fontWeight: FontWeight.bold, fontSize: 12)),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              advice.carafeLabel,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFFBF360C)),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                BottleAerationTimerControl(
                                  bottleId: widget.id,
                                  wineName: wine.name,
                                  vintage: wine.vintage,
                                  carafeMinutes: advice.carafeMinutes,
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('${trSi(isFr, "Verre conseillé", "Recommended glassware")}${deuxPoints(isFr)}${advice.glasswareType}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                                      const SizedBox(height: 4),
                                      Text(advice.decantingAdvice, style: theme.textTheme.bodySmall?.copyWith(height: 1.3)),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                // « Mode Sommelier à Table » est en haut de la fiche (03/12) : plus de doublon ici.
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          side: const BorderSide(color: Color(0xFF1976D2)),
                                        ),
                                        icon: const Icon(Icons.thermostat_auto, color: Color(0xFF1976D2), size: 18),
                                        label: Text(
                                          trSi(isFr, 'Thermocourbe', 'Thermal Curve'),
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onPressed: () {
                                          Cellar? cave;
                                          final caves = ref.read(userCellarsProvider).value ?? const [];
                                          for (final item in caves) {
                                            final cMap = item['cellars'];
                                            if (cMap is Map && cMap['id']?.toString() == bottleObj.cellarId) {
                                              cave = Cellar.fromJson(Map<String, dynamic>.from(cMap));
                                              break;
                                            }
                                          }
                                          ThermalAerationCalculatorSheet.show(
                                            context,
                                            bottle: bottleObj,
                                            cellar: cave,
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          side: const BorderSide(color: Color(0xFF722F37)),
                                        ),
                                        icon: const Icon(Icons.record_voice_over, color: Color(0xFF722F37), size: 18),
                                        label: Text(
                                          trSi(isFr, 'Récit Audio', 'Storyteller'),
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onPressed: () {
                                          SommelierStorytellerDialog.show(context, wine: wine);
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),

                  // La description de l'étiquette encore en route (11/12) : la bouteille est entrée en cave sans
                  // l'attendre ; on dit ce qui manque encore, au lieu d'une fiche qui semble vide.
                  ValueListenableBuilder<Set<String>>(
                    valueListenable: DescriptionEnRoute.enRoute,
                    builder: (context, enRoute, _) => !enRoute.contains(wine.id)
                        ? const SizedBox.shrink()
                        : Padding(
                            key: const Key('description-en-route'),
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Center(
                              child: PiluleDAttente(tr('Notes, cépages, accords et garde en route : la fiche se complète d\'elle-même.',
                                  'Notes, grapes, pairings and ageing on their way: the card will fill in by itself.')),
                            ),
                          ),
                  ),

                  // ================= TASTING NOTES & FOOD PAIRINGS =================
                  if (wine.tastingNotes != null || wine.foodPairings.isNotEmpty) ...[
                    Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.menu_book, color: Color(0xFF8B1E3F), size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n?.bottleDetailTastingNotes ?? (trSi(isFr, 'Profil Sommelier', 'Sommelier Profile')),
                                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                      ),
                                      Text(
                                        trSi(isFr, 'Fiche œnologique & aromatique (estimée par l\'IA)', 'Oenological & aromatic profile (AI estimate)'),
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!isViewOnly)
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 18),
                                    tooltip: trSi(isFr, 'Modifier le profil sommelier', 'Edit sommelier profile'),
                                    onPressed: () => _showFullEditSheet(wine, bottleObj),
                                  ),
                              ],
                            ),
                            // Dans la langue de l'app, même quand la fiche a été écrite dans
                            // une autre (V2.4 · R6, trois retours de Caro le 04/10).
                            FicheDansMaLangue(
                              notes: wine.tastingNotes,
                              accords: wine.foodPairings,
                              builder: (context, notes, accords, mention) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (notes != null) ...[
                                    const SizedBox(height: 10),
                                    Text(
                                      notes,
                                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                                    ),
                                  ],
                                  if (accords.isNotEmpty) ...[
                                    const SizedBox(height: 16),
                                    Text(
                                      wine.tracksFillLevel
                                          ? (trSi(isFr, 'Accords & Dégustation conseillés', 'Recommended pairings & tasting'))
                                          : (l10n?.bottleDetailFoodPairings ?? (trSi(isFr, 'Accords Mets & Vins conseillés', 'Recommended Food & Wine Pairings'))),
                                      style: theme.textTheme.labelLarge?.copyWith(
                                        color: theme.brightness == Brightness.dark ? const Color(0xFFE25C74) : const Color(0xFF8B1E3F),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: accords.map((pairing) => Chip(
                                        avatar: const Icon(Icons.restaurant, size: 14),
                                        label: Text(pairing),
                                        visualDensity: VisualDensity.compact,
                                      )).toList(),
                                    ),
                                  ],
                                  if (mention != null) ...[
                                    const SizedBox(height: 6),
                                    mention,
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFD4AF37),
                                  side: const BorderSide(color: Color(0xFFD4AF37), width: 1.2),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Text('👨‍🍳', style: TextStyle(fontSize: 16)),
                                label: Text(
                                  trSi(isFr, 'Que cuisiner avec ?', 'What to cook with it?'),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                onPressed: () => WineReverseFoodPairingSheet.show(context, wine),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // « Histoire & Terroir du Domaine » a été retiré le 30/09 : ce n'était pas une
                  // connaissance mais un gabarit rempli dans l'app, présenté comme « Vérifié le »
                  // (date du jour). Faute de région, il écrivait « au cœur de France (France) »
                  // pour un Jumilla (Clio, Bodegas El Nido). La section « Origine géographique &
                  // terroir » ne montre que des données réelles, tirées de l'appellation.

                  // ================= DRINKING WINDOW GAUSSIAN CURVE (Only for wines) =================
                  // Un porto vintage ou un banyuls rimage ont leur courbe et leur simulateur (05/12).
                  if (!wine.sansFenetreDeGarde) ...[
                    Container(
                      key: _apogeeKey,
                      child: Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome, color: Color(0xFFD4AF37), size: 20),
                                  const SizedBox(width: 8),
                                  // Texte agrandi du téléphone : le titre passe à la ligne, les
                                  // boutons restent à droite (débordement à 150 %, 09/10).
                                  Expanded(
                                    child: Text(
                                      wine.vintage != null && wine.vintage! > 0
                                          ? trSi(isFr, 'Garde & Fenêtre d\'Apogée', 'Aging & Peak Drinking Window')
                                          : trSi(isFr, 'Garde & Maturité (Non Millésimé)', 'Aging & Maturity (Non-Vintage)'),
                                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  if (wine.userOverrides.any((k) => k.contains('drinking') || k.contains('peak'))) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.green.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.lock_outline, size: 11, color: Colors.green),
                                          const SizedBox(width: 3),
                                          Text(trSi(isFr, 'Personnalisé', 'Custom'), style: TextStyle(fontSize: 10, color: accentLisible(context, Colors.green), fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                    ),
                                  ],
                                  IconButton(
                                    icon: Icon(Icons.help_outline, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    tooltip: trSi(isFr, 'Qu\'est-ce que l\'apogée ?', 'What is the peak window?'),
                                    onPressed: () => _showApogeeExplanationDialog(context),
                                  ),
                                  if (!isViewOnly)
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                      tooltip: trSi(isFr, 'Modifier les dates d\'apogée et de garde', 'Edit peak and drinking window dates'),
                                      onPressed: () => _showFullEditSheet(wine, bottleObj),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              GaussianDrinkingCurve(
                                wine: _vinAvecVerificationEnLigne(wine),
                                bouteille: bottleObj,
                                storageCondition: storageCondition,
                                verificationEnCours: _verificationApogee,
                                onVerifierEnLigne: isViewOnly || wine.apogeeSaisie
                                    ? null
                                    : () => _verifierApogeeEnLigne(wine, bottleObj),
                              ),
                              if (_apogeeEnLigne?['suggestions_google'] != null)
                                GoogleSearchSuggestionsBar(suggestionsGoogle: _apogeeEnLigne!['suggestions_google']),
                              if (wine.ficheDomaineUrl != null) ...[
                                const SizedBox(height: 10),
                                InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => launchUrl(
                                    Uri.parse(wine.ficheDomaineUrl!),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF00897B).withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: const Color(0xFF00897B).withValues(alpha: 0.35)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.verified_outlined, size: 15, color: Color(0xFF00897B)),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            tr(
                                              'Fiche vérifiée sur le site du domaine ({hote})',
                                              'Verified on estate website ({hote})',
                                              {'hote': wine.ficheDomaineHote ?? ''},
                                            ),
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: accentLisible(context, const Color(0xFF00897B)),
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        const Icon(Icons.open_in_new_rounded, size: 13, color: Color(0xFF00897B)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                              // Le simulateur de garde vit avec la garde (03/12), plus dans le service.
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton.icon(
                                  key: const ValueKey('simulateur-de-garde'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    side: const BorderSide(color: Color(0xFFD4AF37)),
                                  ),
                                  icon: const Icon(Icons.history_toggle_off, color: Color(0xFFD4AF37), size: 18),
                                  label: Text(trSi(isFr, 'Simulateur de garde', 'Ageing simulator'),
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accentLisible(context, const Color(0xFFD4AF37)))),
                                  onPressed: () => AgingSimulatorSheet.show(
                                    context,
                                    wine: wine,
                                    fenetre: bottleObj.fenetreEffectivePour(storageCondition),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ================= TERROIR & GEOGRAPHY MAP =================
                  Container(
                    key: _terroirKey,
                    child: Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.explore_outlined, size: 18, color: Color(0xFF8B1E3F)),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(trSi(isFr, 'Origine Géographique & Terroir', 'Geographic Origin & Terroir'),
                                      style: theme.textTheme.titleMedium),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TerroirMapView(
                              country: wine.country,
                              region: wine.region,
                              subRegion: wine.subRegion,
                              appellation: wine.appellation,
                              isSpirit: wine.isSpirit,
                              wineType: wine.type,
                              wineName: wine.name,
                              producer: wine.producer,
                            ),
                            if (!wine.isSpirit)
                              Builder(
                                builder: (context) {
                                  final carnet = CarnetTerroirResolver.resoudrePourVin(wine);
                                  if (carnet == null) return const SizedBox.shrink();
                                  return ResumeTerroirCaveCard(
                                    fiche: carnet,
                                    onOuvrirCarnet: () => CarnetTerroirSheet.montrer(
                                      context,
                                      vin: wine,
                                      fiche: carnet,
                                      ongletInitial: OngletCarnetTerroir.appellation,
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ================= GRAPES COMPOSITION (PIE CHART) (Only for wines) =================
                  if (!wine.isSpirit) ...[
                    Container(
                      key: _grapesKey,
                      child: Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.pie_chart, color: Color(0xFF8B1E3F), size: 20),
                                  const SizedBox(width: 8),
                                  Text(
                                    l10n?.bottleDetailGrapes ?? (trSi(isFr, 'Composition & Cépages (Raisin)', 'Composition & Grape Varieties')),
                                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const Spacer(),
                                  if (!isViewOnly)
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                      tooltip: trSi(isFr, 'Modifier les cépages', 'Edit grape varieties'),
                                      onPressed: () => _showFullEditSheet(wine, bottleObj),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              GrapeChart(grapes: wine.grapes, wine: wine),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ================= ÉLEVAGE & VINIFICATION (BARREL AGING & OENOLOGY) (Only for wines) =================
                  if (!wine.sansFenetreDeGarde) ...[
                    Container(
                      key: _elevageKey,
                    child: Builder(
                      builder: (context) {
                        final oenology = WineOenologyAdvisor.computeAdvice(
                          wineType: wine.type,
                          vintage: wine.vintage,
                          region: wine.region,
                          appellation: wine.appellation,
                          producer: wine.producer,
                          wineName: wine.name,
                          existingAlcoholPct: wine.alcoholPct,
                          explicitDrinkStart: wine.drinkStart,
                          explicitDrinkEnd: wine.drinkEnd,
                          explicitPeakStart: wine.peakStart,
                          explicitPeakEnd: wine.peakEnd,
                          explicitBarrelAging: wine.barrelAging,
                          elevageType: wine.elevageType,
                          elevageMois: wine.elevageMois,
                          explicitVinification: wine.vinificationMethod,
                          explicitMalolactic: wine.malolacticFermentation,
                          explicitHarvest: wine.harvestMethod,
                          explicitTerroirSoil: wine.terroirSoil,
                          isVerified: wine.isTechnicalDataVerified,
                          // Le potentiel de garde dit ce que dit la courbe (04/12 + stockage Cycle 3).
                          fenetre: bottleObj.fenetreEffectivePour(storageCondition),
                        );

                        return Card(
                          elevation: 1,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.inventory_2_outlined, color: Color(0xFF8B1E3F), size: 20),
                                    const SizedBox(width: 8),
                                    Text(
                                      trSi(isFr, 'Élevage & Vinification', 'Aging & Vinification'),
                                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                    if (wine.isTechnicalDataVerified) ...[
                                      const SizedBox(width: 8),
                                      const Icon(Icons.verified, color: Colors.blueAccent, size: 16),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 14),

                                if (oenology.barrelAgingDuration != null) ...[
                                  // Barrel Aging Highlight
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF8B1E3F).withAlpha(20),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: const Color(0xFF8B1E3F).withAlpha(50)),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text('🪵', style: TextStyle(fontSize: 24)),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              // Lisible dans les deux thèmes (03/12) : du blanc sur un fond presque blanc
                                              // disparaissait en thème clair, l'or sur crème aussi.
                                              Text(
                                                trSi(isFr, 'Temps passé en fût & Élevage', 'Barrel Aging Duration & Method'),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: accentLisible(context, const Color(0xFFD4AF37)),
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                oenology.barrelAgingDuration!,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                  color: theme.colorScheme.onSurface,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],

                                if (oenology.vinificationMethod != null) ...[
                                  _buildOenologyRow(
                                    context,
                                    icon: Icons.science_outlined,
                                    label: 'Vinification',
                                    value: oenology.vinificationMethod!,
                                  ),
                                  const SizedBox(height: 10),
                                ],

                                if (oenology.malolacticFermentation != null) ...[
                                  _buildOenologyRow(
                                    context,
                                    icon: Icons.bubble_chart_outlined,
                                    label: trSi(isFr, 'Fermentation malolactique', 'Malolactic fermentation'),
                                    value: oenology.malolacticFermentation!,
                                  ),
                                  const SizedBox(height: 10),
                                ],

                                if (oenology.harvestMethod != null) ...[
                                  _buildOenologyRow(
                                    context,
                                    icon: Icons.agriculture_outlined,
                                    label: trSi(isFr, 'Mode de vendanges', 'Harvest method'),
                                    value: oenology.harvestMethod!,
                                  ),
                                  const SizedBox(height: 10),
                                ],

                                _buildOenologyRow(
                                  context,
                                  icon: Icons.hourglass_top_outlined,
                                  label: trSi(isFr, 'Potentiel de garde estimé', 'Estimated aging potential'),
                                  value: oenology.agingPotential,
                                ),

                                if (!oenology.hasTechnicalData) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(Icons.info_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            trSi(isFr, 'Données d\'élevage & vinification non renseignées par le domaine.', 'Aging and vinification technical data not provided by estate.'),
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              color: theme.colorScheme.onSurfaceVariant,
                                              fontStyle: FontStyle.italic,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                  // ================= CRITIC SCORES / RANKINGS =================
                  if (wine.criticScores.isNotEmpty) ...[
                    Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.star, color: Colors.amber, size: 20),
                                const SizedBox(width: 8),
                                Text(
                                  trSi(isFr, 'Notes & Distinctions des Guides ({v1})', 'Ratings & Guide Awards ({v1})', {'v1': wine.vintage ?? trSi(isFr, 'NM', 'NV')}),
                                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ...wine.criticScores.take(5).map((score) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      score.score,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          score.source,
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                        ),
                                        if (score.reviewer != null)
                                          Text(
                                            score.reviewer!,
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              color: theme.colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (score.year != null)
                                    Text(
                                      '${score.year}',
                                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                    ),
                                ],
                              ),
                            )),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ================= VALUATION & PRICE CARD =================
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.trending_up, color: theme.colorScheme.primary, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(trSi(isFr, 'Estimation & Valeur patrimoniale', 'Valuation & Asset Value'),
                                    style: theme.textTheme.titleMedium),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                tooltip: trSi(isFr, 'Modifier prix ou devise', 'Edit price or currency'),
                                onPressed: _showEditPriceDialog,
                              ),
                              Flexible(
                                child: Text(
                                  quantity > 1
                                      ? trSi(isFr, '{n} bouteilles en cave', '{n} bottles in cellar', {'n': quantity})
                                      : trSi(isFr, '{n} bouteille en cave', '{n} bottle in cellar', {'n': quantity}),
                                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 24),
                          Row(
                            children: [
                              // Purchase Price Paid
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n?.bottleDetailPurchasePrice ?? (trSi(isFr, 'Prix d\'achat', 'Purchase price')),
                                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isViewOnly
                                          ? (trSi(isFr, 'Confidentiel', 'Confidential'))
                                          : (purchasePrice != null 
                                              ? CurrencyHelper.formatPrice(purchasePrice, currency: currency, decimals: 2) 
                                              : (trSi(isFr, 'Non renseigné', 'Not set'))),
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: isViewOnly
                                            ? theme.colorScheme.onSurfaceVariant
                                            : (purchasePrice != null ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(height: 40, width: 1, color: theme.dividerColor, margin: const EdgeInsets.symmetric(horizontal: 8)),
                              // Estimated Market Value
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          l10n?.bottleDetailEstimatedValue ?? (trSi(isFr, 'Valeur estimée', 'Estimated value')),
                                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                        ),
                                        // Le badge « vérifié » ne s'affiche que pour une cote sourcée.
                                        if (coteActive && wine.valeurSourcee) ...[
                                          const SizedBox(width: 4),
                                          const Icon(Icons.verified, size: 14, color: Colors.blue),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isViewOnly
                                          ? (trSi(isFr, 'Confidentiel', 'Confidential'))
                                          : (valeurAMontrer(wine)
                                              ? CurrencyHelper.formatPrice(wine.estimatedMarketValue, currency: currency, decimals: 2)
                                              // Avant : « Estimation... », comme si un calcul était en cours.
                                              : coteActive
                                                  ? trSi(isFr, 'Non cotée', 'Not valued')
                                                  : trSi(isFr, 'Non renseignée', 'Not set')),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: isViewOnly ? theme.colorScheme.onSurfaceVariant : accentLisible(context, Colors.green.shade700),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          // « Why not valued? » (Flavien, 04/10) : le dire, et dire quoi faire.
                          if (coteActive && !isViewOnly && !valeurAMontrer(wine)) ...[
                            const SizedBox(height: 12),
                            Text(
                              tr('Aucune cote trouvée avec une source vérifiable, et Chatmelier n\'invente pas de prix. Vous pouvez saisir la vôtre dans « Modifier la fiche ».',
                                  'No market price found with a verifiable source, and Chatmelier doesn\'t make prices up. You can enter your own in “Edit Details”.'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                              ),
                            ),
                            // Une recherche sourcée, à la demande (V2.5 · F8).
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                key: const ValueKey('chercher-la-cote'),
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFF2E7D32),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: _coteEnCours ? null : () => _chercherLaCote(wine.id),
                                icon: _coteEnCours
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.travel_explore, size: 18),
                                label: Text(_coteEnCours
                                    ? tr('Recherche en cours…', 'Searching…')
                                    : tr('Chercher sa cote en ligne', 'Look up its market price')),
                              ),
                            ),
                          ],
                          if (!isViewOnly && valeurAMontrer(wine)) ...[
                            const SizedBox(height: 12),
                            Text(
                              // D'où vient le chiffre, toujours (V2.3 · B3) : une cote relevée sur une
                              // page, ou la valeur que la personne a saisie.
                              wine.valeurSaisie
                                  ? tr('Votre estimation', 'Your own estimate')
                                  : _origineDeLaCote(wine),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                          // Le rapport qualité-prix, seulement face à une cote sourcée.
                          if (!isViewOnly)
                            if (VerdictQualitePrix.depuis(
                                    prixPaye: purchasePrice,
                                    cote: wine.estimatedMarketValue,
                                    coteSourcee: coteActive && wine.valeurSourcee)
                                case final verdict?) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(
                                    switch (verdict) {
                                      VerdictQualitePrix.bonneAffaire => Icons.thumb_up_alt_outlined,
                                      VerdictQualitePrix.justePrix => Icons.balance,
                                      VerdictQualitePrix.auDessus => Icons.trending_up,
                                    },
                                    size: 16,
                                    color: accentLisible(
                                        context,
                                        verdict == VerdictQualitePrix.auDessus
                                            ? Colors.orange.shade800
                                            : Colors.green.shade700),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      verdict.phrase(purchasePrice!, wine.estimatedMarketValue!,
                                          (m) => CurrencyHelper.formatPrice(m, currency: currency, decimals: 2)),
                                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ================= PHYSICAL LOCATION & MODE SHELVES =================
                  if (bottleObj.hasLocation) ...[
                    FurnitureGraphicCard(
                      bottle: bottleObj,
                      onRefreshRequested: () {
                        if (mounted) _loadBottleDetails();
                      },
                      onEditRequested: !isViewOnly
                          ? () async {
                              await ShelfGridViewSheet.show(
                                context,
                                cellarId: bottleObj.cellarId,
                                bottleToPlace: bottleObj,
                                initialFurnitureId: bottleObj.furnitureId,
                              );
                              if (mounted) {
                                await _loadBottleDetails();
                              }
                            }
                          : null,
                      onUnassignRequested: !isViewOnly
                          ? () async {
                            final conteneur = ProviderScope.containerOf(context, listen: false);
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: Text(trSi(isFr, 'Retirer du meuble ?', 'Remove from furniture?')),
                                  content: Text(
                                      trSi(isFr, 'Voulez-vous retirer cette bouteille de son meuble et la replacer en stockage non assigné ?', 'Do you want to remove this bottle from its furniture and return it to unassigned storage?')),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(c, false),
                                      child: Text(trSi(isFr, 'Annuler', 'Cancel')),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.red.shade800,
                                      ),
                                      onPressed: () => Navigator.pop(c, true),
                                      child: Text(trSi(isFr, 'Retirer', 'Remove')),
                                    ),
                                  ],
                                ),
                              );
                              if (confirm == true) {
                                final repo = conteneur.read(cellarRepositoryProvider);
                                await repo.assignBottleToSlot(
                                  bottleId: bottleObj.id,
                                  furnitureId: null,
                                  slot: null,
                                );
                                await repo.updateBottle(bottleObj.id, rawUpdates: {
                                  'rack': null,
                                  'shelf': null,
                                  'position': null,
                                });
                                notifyCellarChanged(ref, bottleObj.cellarId);
                                if (mounted) {
                                  await _loadBottleDetails();
                                }
                              }
                            }
                          : null,
                    ),
                    if (bottleObj.purchaseLocation != null && bottleObj.purchaseLocation!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.place_outlined, size: 18, color: Color(0xFFD4AF37)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${trSi(isFr, "Provenance", "Origin")}${deuxPoints(isFr)}${bottleObj.getProvenanceDisplay(isFr)}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: theme.brightness == Brightness.dark ? const Color(0xFFF3E5AB) : const Color(0xFF722F37),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ] else ...[
                    Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.shelves, color: Color(0xFF8B1E3F), size: 20),
                                const SizedBox(width: 8),
                                Text(l10n?.bottleDetailLocation ?? (trSi(isFr, 'Emplacement & Meuble de cave', 'Location & Cellar Furniture')),
                                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                              ],
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                              label: Text(trSi(isFr, 'Ranger dans un meuble (Mode Rayonnage)', 'Store in furniture (Shelf Mode)')),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: accentLisible(context, const Color(0xFF8B1E3F)),
                                side: BorderSide(color: accentLisible(context, const Color(0xFF8B1E3F))),
                              ),
                              onPressed: () async {
                                await ShelfGridViewSheet.show(
                                  context,
                                  cellarId: bottleObj.cellarId,
                                  bottleToPlace: bottleObj,
                                );
                                if (mounted) {
                                  await _loadBottleDetails();
                                }
                              },
                            ),
                            if (bottleObj.purchaseLocation != null && bottleObj.purchaseLocation!.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.place_outlined, size: 18, color: Color(0xFFD4AF37)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${trSi(isFr, "Provenance", "Origin")}${deuxPoints(isFr)}${bottleObj.getProvenanceDisplay(isFr)}',
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: theme.brightness == Brightness.dark ? const Color(0xFFF3E5AB) : const Color(0xFF722F37),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),

                  // ================= USER PERSONAL NOTES =================
                  if (userNotes != null && userNotes.isNotEmpty) ...[
                    Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: const Color(0xFFD4AF37).withValues(alpha: 0.35)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.edit_note, color: Color(0xFFD4AF37), size: 22),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        trSi(isFr, 'Mes Notes & Commentaires Personnels', 'My Personal Notes & Comments'),
                                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                      ),
                                      Text(
                                        trSi(isFr, 'Privé • Rédigé par vous (non modifiable par l\'IA)', 'Private • Written by you (not modifiable by AI)'),
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!isViewOnly) ...[
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 18),
                                    tooltip: trSi(isFr, 'Modifier ma note', 'Edit my note'),
                                    onPressed: () => _showQuickEditPersonalNotes(bottleObj),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                                    tooltip: trSi(isFr, 'Supprimer ma note', 'Delete my note'),
                                    onPressed: () async {
                                      final conteneur = ProviderScope.containerOf(context, listen: false);
                                      final confirm = await showDialog<bool>(
                                        context: context,
                                        builder: (c) => AlertDialog(
                                          title: Text(trSi(isFr, 'Supprimer votre note ?', 'Delete your note?')),
                                          content: Text(trSi(isFr, 'Voulez-vous effacer vos commentaires personnels pour cette bouteille ?', 'Do you want to erase your personal comments for this bottle?')),
                                          actions: [
                                            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(trSi(isFr, 'Annuler', 'Cancel'))),
                                            FilledButton(
                                              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade800, foregroundColor: Colors.white),
                                              onPressed: () => Navigator.pop(c, true),
                                              child: Text(trSi(isFr, 'Supprimer', 'Delete'), style: const TextStyle(color: Colors.white)),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirm == true) {
                                        final repo = conteneur.read(cellarRepositoryProvider);
                                        await repo.updateBottle(bottleObj.id, notes: null);
                                        if (!mounted) return;
                                        setState(() {
                                          if (_bottleData != null) _bottleData!['notes'] = null;
                                        });
                                        await _loadBottleDetails();
                                        final currentCellar = conteneur.read(currentCellarIdProvider);
                                        notifyCellarChangedIn(conteneur, currentCellar);
                                        if (currentCellar != null) conteneur.invalidate(bottlesProvider(currentCellar));
                                      }
                                    },
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              userNotes,
                              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ] else if (!isViewOnly && !isConsumed) ...[
                    OutlinedButton.icon(
                      onPressed: () => _showQuickEditPersonalNotes(bottleObj),
                      icon: const Icon(Icons.edit_note, size: 18, color: Color(0xFFD4AF37)),
                      label: Text(
                        trSi(isFr, '+ Ajouter une note personnelle (souvenirs, circonstances d\'achat...)', '+ Add a personal note (memories, purchase context...)'),
                        style: TextStyle(fontSize: 13, color: accentLisible(context, const Color(0xFFD4AF37)), fontWeight: FontWeight.w600),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: const Color(0xFFD4AF37).withValues(alpha: 0.5)),
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // « Recherche IA » et « Modifier la fiche » sont dans la barre du haut (03/12) : plus de doublon ici.
                  // ================= TENIR LA CAVE =================
                  if (!isConsumed && !ref.watch(currentCellarRoleProvider.select((r) => r == 'viewer'))) ...[
                    // En ajouter un exemplaire.
                    FilledButton.tonalIcon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        _showAddSiblingOrIncrementSheet(context, bottleObj);
                      },
                      icon: const Icon(Icons.add_circle_outline, color: Color(0xFF8B1E3F)),
                      label: Text(
                        trSi(isFr, '+ 1 Bouteille / Ajouter un exemplaire', '+ 1 Bottle / Add duplicate'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // La retirer de la cave, pour de bon.
                    OutlinedButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        DeleteBottleDialog.show(
                          context,
                          bottle: bottleObj,
                          cellarId: bottleObj.cellarId,
                          onDeleted: () => context.pop(),
                        );
                      },
                      icon: const Icon(Icons.delete_forever, color: Colors.redAccent, size: 18),
                      label: Text(
                        trSi(isFr, 'Supprimer définitivement de la cave', 'Permanently delete from cellar'),
                        style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: Colors.red.shade700.withValues(alpha: 0.5)),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],

                  // ================= SOURCES CITATIONS =================
                  if (wine.sourcesVerified.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'Sources : ${wine.sourcesVerified.join(", ")}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _formatDateCourte(DateTime d) {
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/'
        '${l.month.toString().padLeft(2, '0')}/${l.year}';
  }

  Widget _buildQuickNavBar(BuildContext context, Wine wine, bool isFr) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF221E1F) : const Color(0xFFFAF7F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.3)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (wine.tracksFillLevel) ...[
              _buildQuickNavChip(context, icon: Icons.local_bar, label: trSi(isFr, 'Niveau', 'Fill Level'), targetKey: _fillLevelKey),
              const SizedBox(width: 8),
            ] else ...[
              _buildQuickNavChip(context, icon: Icons.show_chart, label: trSi(isFr, 'Apogée', 'Peak Window'), targetKey: _apogeeKey),
              const SizedBox(width: 8),
            ],
            _buildQuickNavChip(context, icon: Icons.wine_bar, label: tr('Service', 'Service'), targetKey: _serviceKey),
            const SizedBox(width: 8),
            _buildQuickNavChip(context, icon: Icons.explore_outlined, label: tr('Terroir', 'Terroir'), targetKey: _terroirKey),
            if (!wine.isSpirit) ...[
              const SizedBox(width: 8),
              _buildQuickNavChip(context, icon: Icons.pie_chart_outline, label: trSi(isFr, 'Cépages', 'Grapes'), targetKey: _grapesKey),
            ],
            if (!wine.tracksFillLevel) ...[
              const SizedBox(width: 8),
              _buildQuickNavChip(context, icon: Icons.inventory_2_outlined, label: trSi(isFr, 'Élevage', 'Aging'), targetKey: _elevageKey),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuickNavChip(BuildContext context, {required IconData icon, required String label, required GlobalKey targetKey}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        final ctx = targetKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
        }
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: const Color(0xFFD4AF37)),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildOenologyRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: const Color(0xFFD4AF37)),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.white70 : const Color(0xFF334155),
                height: 1.3,
              ),
              children: [
                TextSpan(
                  text: '$label : ',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showAddSiblingOrIncrementSheet(BuildContext context, Bottle bottle) {
    final theme = Theme.of(context);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final initialQty = bottle.quantity;
    int extraQty = 1;
    final addCtrl = TextEditingController(text: '1');
    final totalCtrl = TextEditingController(text: '${initialQty + 1}');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentTotal = initialQty + extraQty;

          void updateByDelta(int delta) {
            setSheetState(() {
              extraQty = (extraQty + delta).clamp(1, 9999);
              addCtrl.text = '$extraQty';
              totalCtrl.text = '${initialQty + extraQty}';
            });
          }

          void updateFromTotal(int newTotal) {
            setSheetState(() {
              final calculatedExtra = newTotal - initialQty;
              extraQty = calculatedExtra.clamp(1, 9999);
              addCtrl.text = '$extraQty';
              totalCtrl.text = '${initialQty + extraQty}';
            });
          }

          return LibereALaFermeture(controleurs: [addCtrl, totalCtrl], child: SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.control_point_duplicate, color: Color(0xFFD4AF37), size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            trSi(isFr, 'Ajuster le stock / Exemplaire', 'Adjust Stock / Add Duplicate'),
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${bottle.wine?.name ?? ""} (${bottle.wine?.vintage ?? "NV"})',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Option 1: Direct Stock Bump with dual steppers and formula
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trSi(isFr, '1. Ajuster le stock de cette fiche', '1. Adjust stock for this entry'),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          const SizedBox(height: 12),

                          // Calculation Summary Badge
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                Column(
                                  children: [
                                    Text(trSi(isFr, 'Stock actuel', 'Current stock'), style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                                    const SizedBox(height: 2),
                                    Text('$initialQty', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                Icon(Icons.add, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                Column(
                                  children: [
                                    Text(trSi(isFr, 'Ajout', 'Added'), style: TextStyle(fontSize: 11, color: accentLisible(context, const Color(0xFFD4AF37)), fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 2),
                                    Text('+$extraQty', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFFD4AF37)))),
                                  ],
                                ),
                                Text('=', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                Column(
                                  children: [
                                    Text(trSi(isFr, 'Nouveau total', 'New total'), style: TextStyle(fontSize: 11, color: accentLisible(context, const Color(0xFF8B1E3F)), fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 2),
                                    Text('$currentTotal', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F)))),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Row 1: Ajout (+/- & direct input)
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(trSi(isFr, 'Quantité ajoutée :', 'Added quantity:'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                              ),
                              IconButton.filledTonal(tooltip: tr('Un de moins', 'One less'), 
                                visualDensity: VisualDensity.compact,
                                onPressed: extraQty > 1 ? () => updateByDelta(-1) : null,
                                icon: const Icon(Icons.remove, size: 18),
                              ),
                              SizedBox(
                                width: 52,
                                child: TextFormField(
                                  controller: addCtrl,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onChanged: (val) {
                                    final p = int.tryParse(val);
                                    if (p != null && p > 0) {
                                      setSheetState(() {
                                        extraQty = p;
                                        totalCtrl.text = '${initialQty + extraQty}';
                                      });
                                    }
                                  },
                                ),
                              ),
                              IconButton.filledTonal(tooltip: tr('Un de plus', 'One more'), 
                                visualDensity: VisualDensity.compact,
                                onPressed: () => updateByDelta(1),
                                icon: const Icon(Icons.add, size: 18),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Row 2: Nouveau stock total (+/- & direct input)
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  trSi(isFr, 'Nouveau stock total :', 'New total stock:'),
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: accentLisible(context, const Color(0xFF8B1E3F))),
                                ),
                              ),
                              IconButton.filledTonal(tooltip: tr('Un de moins', 'One less'), 
                                visualDensity: VisualDensity.compact,
                                onPressed: extraQty > 1 ? () => updateByDelta(-1) : null,
                                icon: const Icon(Icons.remove, size: 18),
                              ),
                              SizedBox(
                                width: 52,
                                child: TextFormField(
                                  controller: totalCtrl,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: accentLisible(context, const Color(0xFF8B1E3F))),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: const BorderSide(color: Color(0xFF8B1E3F)),
                                    ),
                                  ),
                                  onChanged: (val) {
                                    final p = int.tryParse(val);
                                    if (p != null) {
                                      updateFromTotal(p);
                                    }
                                  },
                                ),
                              ),
                              IconButton.filledTonal(tooltip: tr('Un de plus', 'One more'), 
                                visualDensity: VisualDensity.compact,
                                onPressed: () => updateByDelta(1),
                                icon: const Icon(Icons.add, size: 18),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Submit Button
                          FilledButton.icon(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              Navigator.pop(ctx);
                              final repo = ref.read(cellarRepositoryProvider);
                              final finalTotal = initialQty + extraQty;
                              await repo.updateBottleQuantity(bottle.id, finalTotal, cellarId: bottle.cellarId);
                              notifyCellarChanged(ref, bottle.cellarId);
                              _loadBottleDetails();
                              HapticFeedback.mediumImpact();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    trSi(isFr, '🍾 Stock mis à jour : {finalTotal} bouteilles en cave !', '🍾 Stock updated: {finalTotal} bottles in cellar!', {'finalTotal': finalTotal}),
                                  ),
                                  backgroundColor: const Color(0xFF8B1E3F),
                                ),
                              );
                            },
                            icon: const Icon(Icons.check, color: Colors.white),
                            label: Text(
                              trSi(isFr, 'Valider le stock total ({currentTotal} btl • +{extraQty})', 'Confirm total stock ({currentTotal} btl • +{extraQty})', {'currentTotal': currentTotal, 'extraQty': extraQty}),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF8B1E3F),
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(48),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Option 2: Duplicate as separate bottle entry
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ReviewScreen(
                              imagePath: '',
                              prefillBottle: bottle,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy),
                      label: Text(
                        trSi(isFr, '2. Créer une nouvelle entrée (autre casier / prix)', '2. Create a new entry (different slot / price)'),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ));
        },
      ),
    );
  }
}
