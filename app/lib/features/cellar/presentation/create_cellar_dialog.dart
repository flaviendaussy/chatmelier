import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../domain/cellar.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/services/cellar_location_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/widgets/erreur_dans_le_dialogue.dart';

class CreateCellarDialog extends ConsumerStatefulWidget {
  const CreateCellarDialog({super.key});

  @override
  ConsumerState<CreateCellarDialog> createState() => _CreateCellarDialogState();
}

class _CreateCellarDialogState extends ConsumerState<CreateCellarDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _locationController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _wifiController = TextEditingController();
  final _latController = TextEditingController();
  final _lonController = TextEditingController();

  int _radiusMeters = 300;
  String _storageCondition = 'cellar_cool';
  bool _isCreating = false;

  /// Pourquoi la cave n'a pas été créée, dit dans le dialogue.
  String? _erreur;

  /// La cave tout juste créée : le dialogue propose alors de la partager (16/10 : « il
  /// faudrait leur demander s'ils veulent la partager avec quelqu'un, et leur dire qu'ils
  /// peuvent quand même le faire après »).
  Cellar? _creee;
  bool _isLocatingGps = false;
  bool _isDetectingWifi = false;

  @override
  void dispose() {
    _nameController.dispose();
    _nicknameController.dispose();
    _locationController.dispose();
    _descriptionController.dispose();
    _wifiController.dispose();
    _latController.dispose();
    _lonController.dispose();
    super.dispose();
  }

  Future<void> _captureCurrentWifi() async {
    setState(() => _isDetectingWifi = true);
    final l10n = AppLocalizations.of(context);
    try {
      final ssid = await CellarLocationService.getCurrentWifiSsid();
      if (ssid != null && ssid.isNotEmpty) {
        if (mounted) setState(() => _wifiController.text = ssid);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n?.cellarWifiDetectedSuccess(ssid) ?? '📡 Wi-Fi détecté et associé : "$ssid"'),
              backgroundColor: const Color(0xFF2E7D32),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n?.cellarWifiDetectionFailed ?? 'Impossible de détecter le Wi-Fi (activez la localisation ou saisissez le nom manuellement)'),
              backgroundColor: Colors.orange,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isDetectingWifi = false);
    }
  }

  Future<void> _captureCurrentGps() async {
    setState(() => _isLocatingGps = true);
    final l10n = AppLocalizations.of(context);
    try {
      final pos = await CellarLocationService.getCurrentPosition();
      if (pos != null) {
        if (!mounted) return;
        setState(() {
          _latController.text = pos.latitude.toStringAsFixed(6);
          _lonController.text = pos.longitude.toStringAsFixed(6);
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n?.cellarGpsCoordsCaptured(pos.latitude.toStringAsFixed(4), pos.longitude.toStringAsFixed(4)) ??
                  '📍 Coordonnées GPS capturées (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})'),
              backgroundColor: const Color(0xFF2E7D32),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n?.cellarGpsInaccessible ?? 'Position GPS inaccessible. Vérifiez les autorisations de localisation.'),
              backgroundColor: Colors.orange,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isLocatingGps = false);
    }
  }

  Future<void> _submit() async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    if (!_formKey.currentState!.validate()) return;
    final l10n = AppLocalizations.of(context);

    setState(() {
      _isCreating = true;
      _erreur = null;
    });

    try {
      final repo = conteneur.read(cellarRepositoryProvider);
      final lat = double.tryParse(_latController.text.trim());
      final lon = double.tryParse(_lonController.text.trim());

      final newCellar = await repo.createCellar(
        name: _nameController.text.trim(),
        nickname: _nicknameController.text.trim().isEmpty ? null : _nicknameController.text.trim(),
        locationName: _locationController.text.trim().isEmpty ? null : _locationController.text.trim(),
        description: _descriptionController.text.trim().isEmpty ? null : _descriptionController.text.trim(),
        latitude: lat,
        longitude: lon,
        wifiSsid: _wifiController.text.trim().isEmpty ? null : _wifiController.text.trim(),
        radiusMeters: _radiusMeters,
        storageCondition: _storageCondition,
      );

      // Select new cellar
      conteneur.read(currentCellarIdProvider.notifier).state = newCellar.id;
      conteneur.invalidate(userCellarsProvider);
      conteneur.invalidate(bottlesProvider(newCellar.id));

      if (mounted) {
        setState(() {
          _isCreating = false;
          _creee = newCellar;
        });
      }
    } catch (e) {
      // Dans le dialogue : un SnackBar s'affichait derrière lui (Axel, 29/11).
      if (mounted) {
        setState(() {
          _isCreating = false;
          _erreur = l10n?.cellarCreationError(messageDErreur(e)) ?? messageDErreur(e);
        });
      }
    }
  }

  /// Partager la cave tout de suite, ou plus tard depuis son menu.
  Widget _proposerLePartage(Cellar cave) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tr('Cave « {nom} » créée', 'Cellar “{nom}” created', {'nom': cave.name}),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('La partager avec quelqu\'un ? Votre conjoint, un ami : vous choisissez s\'il peut seulement la consulter ou aussi y ajouter des bouteilles.',
              'Share it with someone? Your partner, a friend: you choose whether they can only browse it or also add bottles.')),
          const SizedBox(height: 12),
          Text(
            tr('Vous pourrez toujours le faire plus tard : touchez le nom de la cave en haut de l\'écran, puis ⋮ → Partages & Accès.',
                'You can always do it later: tap the cellar name at the top of the screen, then ⋮ → Sharing & Access.'),
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(cave),
          child: Text(tr('Plus tard', 'Later')),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B1E3F)),
          icon: const Icon(Icons.share_outlined, size: 18),
          label: Text(tr('Partager', 'Share')),
          onPressed: () {
            final routeur = GoRouter.of(context);
            Navigator.of(context).pop(cave);
            routeur.push('/sharing/${cave.id}?name=${Uri.encodeComponent(cave.name)}');
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (_creee != null) return _proposerLePartage(_creee!);
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.add_home_work, color: Color(0xFF8B1E3F)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n?.cellarCreateTitle ?? 'Créer une nouvelle cave',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_erreur != null) ...[
                  ErreurDansLeDialogue(_erreur!),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: l10n?.cellarNameLabel ?? 'Nom de la cave *',
                    hintText: l10n?.cellarNameHint ?? 'ex : Cave principale, Maison de campagne',
                    prefixIcon: const Icon(Icons.wine_bar),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty ? (l10n?.cellarNameRequired ?? 'Veuillez saisir un nom') : null,
                  autofocus: true,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _locationController,
                  decoration: InputDecoration(
                    labelText: l10n?.cellarLocationLabel ?? 'Lieu / Ville (optionnel)',
                    hintText: l10n?.cellarLocationHint ?? 'ex : Paris, Beaune',
                    prefixIcon: const Icon(Icons.location_on_outlined),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nicknameController,
                  decoration: InputDecoration(
                    labelText: l10n?.cellarNicknameLabel ?? 'Surnom / Pièce (optionnel)',
                    hintText: l10n?.cellarNicknameHint ?? 'ex: Sous-sol, Cave à vin principale',
                    prefixIcon: const Icon(Icons.label_outline),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: l10n?.cellarDescriptionLabel ?? 'Description (optionnel)',
                    hintText: l10n?.cellarDescriptionHint ?? 'ex: Cave enterrée fraîche, hygrométrie 70%',
                    prefixIcon: const Icon(Icons.notes),
                    border: const OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.thermostat_outlined, color: accentLisible(context, const Color(0xFF8B1E3F)), size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('Conditions de stockage', 'Storage conditions'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: accentLisible(context, const Color(0xFF8B1E3F)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  tr(
                    'Ajuste automatiquement vos fenêtres de garde et la température initiale de service.',
                    'Automatically adjusts drinking windows and initial serving temperature.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final entry in [
                      ('cellar_cool', tr('Cave fraîche (12 °C)', 'Cool cellar (12°C)')),
                      ('wine_fridge', tr('Cave à vin (13 °C)', 'Wine fridge (13°C)')),
                      ('apartment', tr('Appartement (~20 °C)', 'Apartment (~20°C)')),
                    ])
                      ChoiceChip(
                        key: ValueKey('create-stockage-${entry.$1}'),
                        label: Text(entry.$2),
                        selected: _storageCondition == entry.$1,
                        onSelected: (_) => setState(() => _storageCondition = entry.$1),
                      ),
                  ],
                ),

                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),

                // Wi-Fi SSID
                TextFormField(
                  controller: _wifiController,
                  decoration: InputDecoration(
                    labelText: l10n?.cellarWifiLabel ?? 'Wi-Fi associé (optionnel)',
                    hintText: l10n?.cellarWifiHint ?? 'ex: Livebox-Cave',
                    prefixIcon: const Icon(Icons.wifi),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: _isDetectingWifi
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.my_location, color: Color(0xFF8B1E3F)),
                      tooltip: l10n?.cellarLinkCurrentWifi ?? 'Associer au Wi-Fi actuel',
                      onPressed: _isDetectingWifi ? null : _captureCurrentWifi,
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // GPS button
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _isLocatingGps ? null : _captureCurrentGps,
                    icon: _isLocatingGps
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.gps_fixed, size: 16),
                    label: Text(
                      _latController.text.isNotEmpty
                          ? 'GPS: ${_latController.text.substring(0, 7)}...'
                          : (l10n?.cellarUseCurrentGps ?? 'Définir position GPS actuelle'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // Detection Radius
                // isExpanded : le libellé du rayon débordait de 20 pixels (vu le 17/10).
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _radiusMeters,
                  decoration: InputDecoration(
                    labelText: l10n?.cellarRadiusLabel ?? 'Rayon de détection GPS',
                    prefixIcon: const Icon(Icons.radar),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem(value: 100, child: Text(l10n?.cellarRadiusPrecise ?? '100 mètres (très précis)')),
                    DropdownMenuItem(value: 300, child: Text(l10n?.cellarRadiusRecommended ?? '300 mètres (recommandé)')),
                    DropdownMenuItem(value: 500, child: Text(l10n?.cellarRadius500m ?? '500 mètres')),
                    DropdownMenuItem(value: 1000, child: Text(l10n?.cellarRadius1km ?? '1 kilomètre')),
                    DropdownMenuItem(value: 3000, child: Text(l10n?.cellarRadius3km ?? '3 kilomètres')),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _radiusMeters = val);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n?.cancel ?? 'Annuler'),
        ),
        FilledButton(
          onPressed: _isCreating ? null : _submit,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF8B1E3F),
            foregroundColor: Colors.white,
          ),
          child: _isCreating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(l10n?.cellarCreateButton ?? 'Créer la cave', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
