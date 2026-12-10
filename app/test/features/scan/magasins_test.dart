import 'package:chatmelier/features/scan/data/historique_consultations.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:chatmelier/features/scan/presentation/magasin_de_la_consultation.dart';
import 'package:chatmelier/shared/services/nearby_places_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScanResult _vin(String nom, {int? millesime}) =>
    ScanResult(name: nom, producer: 'Domaine', vintage: millesime, wineType: 'red', country: 'France', region: 'Rhône');

/// Retour du 07/12 : « enregistrer des magasins, comme ça on pourrait aller dans l'historique quand on est au
/// magasin et retrouver ce qu'ils nous avaient conseillé ».
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('le magasin se note sur la fiche, se garde quand le vin revient, et filtre la liste', () async {
    final h = HistoriqueConsultations(await SharedPreferences.getInstance());
    await h.ajouter(_vin('Gigondas', millesime: 2019));
    await h.ajouter(_vin('Cornas', millesime: 2018));
    await h.noterLeMagasin(_vin('Gigondas', millesime: 2019), 'Nicolas');
    expect(h.magasinDe(_vin('Gigondas', millesime: 2019)), 'Nicolas');
    expect(h.magasinDe(_vin('Cornas', millesime: 2018)), isNull);

    // Revu sans magasin dit : il garde le sien.
    await h.ajouter(_vin('Gigondas', millesime: 2019));
    expect(h.lire().first.magasin, 'Nicolas');
    await h.noterLeMagasin(_vin('Cornas', millesime: 2018), 'Majestic');
    expect(HistoriqueConsultations.magasins(h.lire()), ['Nicolas', 'Majestic']);

    // Un vin noté avant d'être dans la liste y entre.
    await h.noterLeMagasin(_vin('Bandol'), 'Lavinia');
    expect(h.lire().first.vin.name, 'Bandol');
    expect(h.lire().first.magasin, 'Lavinia');
  });

  testWidgets('le magasin le plus proche est proposé, un restaurant ne l\'est pas, un geste suffit', (t) async {
    final vin = _vin('Gigondas', millesime: 2019);
    await HistoriqueConsultations(await SharedPreferences.getInstance()).ajouter(vin);
    String? choisi;
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: MagasinDeLaConsultation(
            vin: vin,
            onChoisi: (m) => choisi = m,
            lieux: () async => const [
              NearbyPlace(id: 'r', name: 'Chez Paul', type: 'restaurant', distanceMeters: 20),
              NearbyPlace(id: 'c', name: 'Nicolas', type: 'caviste', distanceMeters: 80, latitude: 51.5, longitude: -0.1),
              NearbyPlace(id: 'm', name: 'Majestic', type: 'custom', isCustom: true, distanceMeters: 300, latitude: 51.5, longitude: -0.12),
            ],
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Chez Nicolas ?'), findsOneWidget);
    expect(find.text('Chez Paul'), findsNothing);
    expect(find.text('Majestic'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('magasin-propose')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('magasin-choisi')), findsOneWidget);
    expect(choisi, 'Nicolas');
    final prefs = await SharedPreferences.getInstance();
    expect(HistoriqueConsultations(prefs).magasinDe(vin), 'Nicolas');
    final retenus = await NearbyPlacesService().getCustomPlaces();
    expect(retenus.map((p) => p.name), ['Nicolas'], reason: 'retenu pour la fois suivante');
  });
}
