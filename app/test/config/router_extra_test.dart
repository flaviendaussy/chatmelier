import 'dart:typed_data';

import 'package:chatmelier/config/router.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GoRouter extra safe deserialization (écran gris 12/12)', () {
    test('octetsDepuisExtra accepte Uint8List et List<dynamic> issue de la restauration d\'état', () {
      final direct = Uint8List.fromList([137, 80, 78, 71]);
      expect(octetsDepuisExtra(direct), same(direct));

      // Cas exact du plantage iOS du 12/12 : GoRouter restaure les octets en List<dynamic>.
      final restaure = <dynamic>[255, 216, 255, 224];
      final converti = octetsDepuisExtra(restaure);
      expect(converti, isA<Uint8List>());
      expect(converti, orderedEquals([255, 216, 255, 224]));

      expect(octetsDepuisExtra(const <dynamic>[]), isEmpty);
      expect(octetsDepuisExtra(null), isNull);
      expect(octetsDepuisExtra('pas-des-octets'), isNull);
      expect(octetsDepuisExtra(<dynamic>[1, 'x']), isNull);
      expect(octetsDepuisExtra(<dynamic>[0, 256]), isNull);
      expect(octetsDepuisExtra(<dynamic>[-1, 10]), isNull);
    });

    test('carteDepuisExtra accepte Map<String, dynamic> et Map<Object?, Object?>', () {
      final raw = <Object?, Object?>{'path': '/tmp/a.jpg', 'bytes': <dynamic>[1, 2, 3], 'depuisLeScan': true};
      final carte = carteDepuisExtra(raw);
      expect(carte['path'], '/tmp/a.jpg');
      expect(carte['depuisLeScan'], isTrue);
      expect(octetsDepuisExtra(carte['bytes']), orderedEquals([1, 2, 3]));

      expect(carteDepuisExtra(null), isEmpty);
      expect(carteDepuisExtra('/tmp/a.jpg'), isEmpty);
    });

    test('bouteilleDepuisExtra accepte Bottle et Map restauré', () {
      final b = Bottle(
        id: 'b-1',
        cellarId: 'c-1',
        wineId: 'w-1',
        addedBy: 'u-1',
        ownerId: 'u-1',
        createdAt: DateTime(2026, 12, 12),
      );
      expect(bouteilleDepuisExtra(b), same(b));

      final restauree = bouteilleDepuisExtra(<Object?, Object?>{
        'id': 'b-2',
        'cellar_id': 'c-1',
        'wine_id': 'w-1',
        'added_by': 'u-1',
        'owner_id': 'u-1',
        'created_at': '2026-12-12T20:00:00Z',
      });
      expect(restauree, isNotNull);
      expect(restauree!.id, 'b-2');
      expect(bouteilleDepuisExtra('invalide'), isNull);
    });

    test('scanResultDepuisExtra accepte ScanResult et Map restauré', () {
      const sr = ScanResult(name: 'Pura Vida', wineType: 'red', country: 'France', region: 'Bourgogne');
      expect(scanResultDepuisExtra(sr), same(sr));

      final restaure = scanResultDepuisExtra(<Object?, Object?>{
        'name': 'Pura Vida',
        'wine_type': 'red',
        'country': 'France',
        'region': 'Bourgogne',
      });
      expect(restaure, isNotNull);
      expect(restaure!.name, 'Pura Vida');
      expect(scanResultDepuisExtra(42), isNull);
    });

    test('textesDepuisExtra accepte List<String> et List<dynamic>', () {
      expect(textesDepuisExtra(const ['Caro', 'Axel']), orderedEquals(['Caro', 'Axel']));
      expect(textesDepuisExtra(<dynamic>['Caro', 123, 'Axel']), orderedEquals(['Caro', 'Axel']));
      expect(textesDepuisExtra(null), isEmpty);
      expect(textesDepuisExtra('Caro'), isEmpty);
    });
  });
}
