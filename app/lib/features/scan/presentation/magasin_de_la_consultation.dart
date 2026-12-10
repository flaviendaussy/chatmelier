import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/services/cellar_location_service.dart';
import '../../../shared/services/nearby_places_service.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';
import '../data/historique_consultations.dart';
import '../domain/scan_result.dart';

/// Le magasin où l'on consulte ce vin (retour du 07/12 : « enregistrer des magasins, comme ça on pourrait
/// aller dans l'historique quand on est au magasin et retrouver ce qu'ils nous avaient conseillé »).
///
/// Le magasin le plus proche est proposé, confirmé d'un geste ; un autre se tape. Le magasin choisi est
/// retenu avec sa position (un lieu à soi, sur ce téléphone) : la fois suivante, il vient en premier. Il
/// s'écrit sur la fiche dans « Consultés récemment », qui se filtre par magasin.
class MagasinDeLaConsultation extends ConsumerStatefulWidget {
  /// La fiche telle qu'elle a été retenue dans l'historique.
  final ScanResult vin;

  /// Les lieux proches ; par défaut le service des lieux. Remplaçable pour les essais.
  final Future<List<NearbyPlace>> Function()? lieux;

  /// Le magasin choisi : l'écran le garde pour la fiche complétée ensuite (nom ou millésime corrigé).
  final ValueChanged<String>? onChoisi;

  const MagasinDeLaConsultation({super.key, required this.vin, this.lieux, this.onChoisi});

  /// Un lieu qui peut être un magasin : un caviste trouvé alentour, ou un lieu que l'on a soi-même retenu.
  static bool estUnMagasin(NearbyPlace p) => p.isCustom || p.type == 'caviste';

  @override
  ConsumerState<MagasinDeLaConsultation> createState() => _MagasinDeLaConsultationState();
}

class _MagasinDeLaConsultationState extends ConsumerState<MagasinDeLaConsultation> {
  List<NearbyPlace> _proches = const [];
  String? _choisi;

  @override
  void initState() {
    super.initState();
    _lire();
  }

  Future<void> _lire() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final deja = HistoriqueConsultations(prefs).magasinDe(widget.vin);
      if (deja != null && mounted) {
        setState(() => _choisi = deja);
        widget.onChoisi?.call(deja);
      }
      final lieux = await (widget.lieux ?? () => ref.read(nearbyPlacesServiceProvider).getNearbyPlaces(maxResults: 12))()
          .timeout(const Duration(seconds: 8));
      final magasins = lieux.where(MagasinDeLaConsultation.estUnMagasin).toList()
        ..sort((a, b) => (a.distanceMeters ?? 1e9).compareTo(b.distanceMeters ?? 1e9));
      if (mounted) setState(() => _proches = magasins.take(3).toList());
    } catch (e) {
      AppLogger.info('CONSULTER', 'Pas de magasin proche : $e');
    }
  }

  Future<void> _choisir(String nom, {double? lat, double? lon}) async {
    final propre = nom.trim();
    if (propre.isEmpty) return;
    final conteneur = ProviderScope.containerOf(context, listen: false);
    setState(() => _choisi = propre);
    widget.onChoisi?.call(propre);
    try {
      await HistoriqueConsultations(await SharedPreferences.getInstance()).noterLeMagasin(widget.vin, propre);
      conteneur.invalidate(historiqueConsultationsProvider);
      var position = lat != null && lon != null ? (lat: lat, lon: lon) : null;
      if (position == null) {
        final p = await CellarLocationService.getCurrentPosition();
        if (p != null) position = (lat: p.latitude, lon: p.longitude);
      }
      // Un rayon serré : un magasin ne doit pas renommer le lieu d'à côté.
      if (position != null) {
        await conteneur
            .read(nearbyPlacesServiceProvider)
            .rememberPlace(name: propre, latitude: position.lat, longitude: position.lon, radiusMeters: 40);
      }
    } catch (e) {
      AppLogger.warning('CONSULTER', 'Magasin non retenu : $e');
    }
  }

  Future<void> _autre() async {
    final ctrl = TextEditingController();
    final nom = await showDialog<String>(
      context: context,
      builder: (c) => LibereALaFermeture(
        controleurs: [ctrl],
        child: AlertDialog(
          title: Text(tr('Quel magasin ?', 'Which shop?')),
          content: TextField(
            key: const ValueKey('nom-du-magasin'),
            controller: ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(hintText: tr('ex. Nicolas Saint-Germain', 'e.g. Majestic Clapham')),
            onSubmitted: (v) => Navigator.pop(c, v.trim()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Annuler', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: Text(tr('Retenir', 'Save'))),
          ],
        ),
      ),
    );
    if (nom != null && nom.isNotEmpty && mounted) await _choisir(nom);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    final choisi = _choisi;
    if (choisi != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          key: const ValueKey('magasin-choisi'),
          children: [
            Icon(Icons.storefront_outlined, size: 18, color: gris),
            const SizedBox(width: 6),
            Expanded(child: Text(tr('Chez {m}', 'At {m}', {'m': choisi}), style: theme.textTheme.bodyMedium)),
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => setState(() => _choisi = null),
              child: Text(tr('Changer', 'Change'), style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    }
    final premier = _proches.firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        key: const ValueKey('magasin-a-choisir'),
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.storefront_outlined, size: 18, color: gris),
          if (premier != null)
            ActionChip(
              key: const ValueKey('magasin-propose'),
              avatar: const Icon(Icons.check, size: 16),
              label: Text(tr('Chez {m} ?', 'At {m}?', {'m': premier.name})),
              onPressed: () => _choisir(premier.name, lat: premier.latitude, lon: premier.longitude),
            ),
          for (final p in _proches.skip(1))
            ActionChip(
              label: Text(p.name),
              onPressed: () => _choisir(p.name, lat: p.latitude, lon: p.longitude),
            ),
          ActionChip(
            key: const ValueKey('autre-magasin'),
            label: Text(premier == null ? tr('Noter le magasin', 'Note the shop') : tr('Autre…', 'Other…')),
            onPressed: _autre,
          ),
        ],
      ),
    );
  }
}
