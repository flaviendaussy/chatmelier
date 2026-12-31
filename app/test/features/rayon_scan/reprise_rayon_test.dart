import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/rayon_scan/data/file_attente_photos_rayon.dart';
import 'package:chatmelier/features/rayon_scan/data/rayons_recents_store.dart';
import 'package:chatmelier/features/rayon_scan/data/reprise_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/shared/services/nettoyage_de_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 31/12 : un rayon photographié sans réseau se lit tout seul quand il revient.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dossier;
  final ici = DateTime(2026, 12, 31, 15);

  setUp(() {
    dossier = Directory.systemTemp.createTempSync('reprise_rayon');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dossier.path);
  });
  tearDown(() => dossier.deleteSync(recursive: true));

  Future<ProviderContainer> avec(List<({String id, Duration age})> lots, {bool photos = true}) async {
    SharedPreferences.setMockInitialValues({
      FileAttentePhotosRayonNotifier.clePrefs: jsonEncode([
        for (final l in lots)
          LotPhotosRayonEnAttente(id: l.id, chemins: ['${dossier.path}/${l.id}.jpg'], creeLe: ici.subtract(l.age)).toJson(),
      ]),
    });
    if (photos) {
      for (final l in lots) {
        File('${dossier.path}/${l.id}.jpg').writeAsBytesSync([1, 2, 3]);
      }
    }
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(fileAttentePhotosRayonProvider.notifier).charger();
    // La lecture lancée par le constructeur finit après celle-ci.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return c;
  }

  RayonScanne rayon([int n = 2]) => RayonScanne(id: 'r', scanneLe: ici, photos: const [], bouteilles: [
        for (var i = 0; i < n; i++) BouteilleEnRayon(vin: MenuWine(id: 'v$i', name: 'Vin $i', producer: '', wineType: 'red')),
      ]);

  test('lu une fois, rangé dans les rayons récents, retiré de l\'attente et annoncé', () async {
    final c = await avec([(id: 'a', age: const Duration(minutes: 20))]);
    var lectures = 0;
    final reprise = c.read(repriseRayonProvider.notifier);
    await reprise.reprendre(maintenant: ici, lire: (_) async { lectures++; return rayon(); });
    expect(c.read(repriseRayonProvider)?.bouteilles, hasLength(2));
    expect(c.read(fileAttentePhotosRayonProvider), isEmpty);
    expect((await RayonsRecentsStore.ouvrir()).dernier?.id, 'r');
    await reprise.reprendre(maintenant: ici.add(const Duration(minutes: 5)), lire: (_) async { lectures++; return rayon(); });
    expect(lectures, 1);
  });

  test('une nouvelle coupure garde les photos et ne compte pas ; une vraie panne s\'arrête après trois essais', () async {
    final c = await avec([(id: 'a', age: Duration.zero)]);
    final reprise = c.read(repriseRayonProvider.notifier);
    var lectures = 0;
    for (var i = 0; i < 5; i++) {
      await reprise.reprendre(maintenant: ici.add(Duration(minutes: 2 * i)), lire: (_) async { lectures++; throw const SocketException('coupé'); });
    }
    expect(lectures, 5);
    for (var i = 5; i < 12; i++) {
      await reprise.reprendre(maintenant: ici.add(Duration(minutes: 2 * i)), lire: (_) async { lectures++; throw Exception('serveur'); });
    }
    expect(lectures, 8);
    expect(c.read(fileAttentePhotosRayonProvider), hasLength(1), reason: 'les photos restent, à lire d\'un geste');
  });

  test('jamais deux lectures à la fois, ni plus d\'une par minute, ni le lot que l\'écran lit déjà', () async {
    final c = await avec([(id: 'a', age: Duration.zero), (id: 'b', age: const Duration(minutes: 1))]);
    final reprise = c.read(repriseRayonProvider.notifier);
    final lus = <String>[];
    final fin = Completer<RayonScanne?>();
    final premiere = reprise.reprendre(maintenant: ici, lire: (l) { lus.add(l.id); return fin.future; });
    await Future<void>.delayed(Duration.zero);
    expect(reprise.lit('a'), isTrue);
    await reprise.reprendre(maintenant: ici.add(const Duration(minutes: 3)), lire: (l) async { lus.add(l.id); return null; });
    fin.complete(rayon());
    await premiere;
    await reprise.reprendre(maintenant: ici.add(const Duration(seconds: 30)), lire: (l) async { lus.add(l.id); return null; });
    expect(lus, ['a']);
    reprise.reserver('b');
    await reprise.reprendre(maintenant: ici.add(const Duration(minutes: 5)), lire: (l) async { lus.add(l.id); return null; });
    expect(lus, ['a']);
    reprise.reserver(null);
    await reprise.reprendre(maintenant: ici.add(const Duration(minutes: 7)), lire: (l) async { lus.add(l.id); return null; });
    expect(lus, ['a', 'b']);
  });

  test('un rayon de la veille attend un geste ; un lot dont les photos ont disparu s\'en va', () async {
    final vieux = await avec([(id: 'v', age: const Duration(hours: 5))]);
    var lectures = 0;
    await vieux.read(repriseRayonProvider.notifier).reprendre(maintenant: ici, lire: (_) async { lectures++; return rayon(); });
    expect(lectures, 0);
    expect(vieux.read(fileAttentePhotosRayonProvider), hasLength(1));

    final vide = await avec([(id: 'x', age: Duration.zero)], photos: false);
    await vide.read(repriseRayonProvider.notifier).reprendre(maintenant: ici, lire: (_) async { lectures++; return rayon(); });
    expect(lectures, 0);
    expect(vide.read(fileAttentePhotosRayonProvider), isEmpty);
  });

  test('changer de compte efface les rayons en attente, les rayons lus et les paires demandées', () {
    expect(
        NettoyageDeSession.clesDuCompte,
        containsAll([FileAttentePhotosRayonNotifier.clePrefs, 'chatmelier_rayons_recents_v1', 'chatmelier_preferences_demandees_v1']));
  });
}
