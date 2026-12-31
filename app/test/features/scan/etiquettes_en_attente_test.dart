// Le 28/12, une étiquette photographiée sans réseau a été perdue : l'écran disait la photo « trop sombre, floue », et il a
// fallu la reprendre. Elle se garde sur le téléphone et se lit au retour du réseau.

import 'dart:io';
import 'dart:typed_data';

import 'package:chatmelier/features/scan/data/etiquettes_en_attente.dart';
import 'package:chatmelier/features/scan/data/scan_service.dart';
import 'package:chatmelier/features/scan/domain/mode_de_scan.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:chatmelier/features/scan/presentation/etiquettes_en_attente_sheet.dart';
import 'package:chatmelier/features/scan/presentation/review_screen.dart';
import 'package:chatmelier/shared/providers/supabase_provider.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Uint8List _photo(int n) {
  final i = img.Image(width: 32, height: 48);
  img.fill(i, color: img.ColorRgb8(90, n, 40));
  return Uint8List.fromList(img.encodeJpg(i));
}

const _morgon = ScanResult(name: 'Morgon Côte du Py', vintage: 2021, wineType: 'red', country: 'France', region: 'Beaujolais');

void main() {
  late Directory dossier;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dossier = Directory.systemTemp.createTempSync('etiquettes_essai');
  });
  tearDown(() => dossier.deleteSync(recursive: true));

  EtiquettesEnAttente file(Future<ScanResult?> Function(Uint8List) lire, {bool web = false, DateTime Function()? maintenant}) {
    final f = EtiquettesEnAttente(lire: lire, dossier: () async => dossier, surLeWeb: web, maintenant: maintenant);
    addTearDown(f.dispose);
    return f;
  }

  int photosSurLeTelephone() =>
      Directory('${dossier.path}/etiquettes').existsSync() ? Directory('${dossier.path}/etiquettes').listSync().length : 0;

  test('la photo survit à la fermeture de l\'app, et ne se garde pas deux fois', () async {
    final f = file((_) async => null);
    expect(await f.garder(octets: _photo(1), mode: ModeDeScan.deguster), isTrue);
    expect(await f.garder(octets: _photo(1), mode: ModeDeScan.deguster), isTrue);
    expect(f.state, hasLength(1));

    final apres = file((_) async => null);
    await apres.pret;
    expect(apres.state.single.mode, ModeDeScan.deguster);
    expect(await apres.octets(apres.state.single.id), _photo(1));
  });

  test('au retour du réseau chacune se lit, une fois', () async {
    var lectures = 0;
    final f = file((_) async {
      lectures++;
      return _morgon;
    });
    await f.garder(octets: _photo(1), mode: ModeDeScan.ajouter);
    await f.garder(octets: _photo(2), mode: ModeDeScan.consulter);
    await f.lireCeQuiAttend();
    await f.lireCeQuiAttend();
    expect(lectures, 2);
    expect(f.state.every((e) => e.lue && e.lueEnFond && !e.enLecture && e.nom == 'Morgon Côte du Py 2021'), isTrue);
  });

  test('réseau encore coupé : rien n\'est perdu, on réessaie une minute après', () async {
    var heure = DateTime(2026, 12, 31, 20);
    var lectures = 0;
    final f = file((_) async {
      if (++lectures == 1) throw EtiquetteSansReseau();
      return _morgon;
    }, maintenant: () => heure);
    await f.garder(octets: _photo(1), mode: ModeDeScan.ajouter);
    await f.garder(octets: _photo(2), mode: ModeDeScan.ajouter);
    await f.lireCeQuiAttend();
    expect(lectures, 1, reason: 'sans réseau, la seconde n\'est pas tentée');
    expect(f.state.every((e) => !e.lue && !e.enLecture && e.essais == 0), isTrue);
    await f.lireCeQuiAttend();
    expect(lectures, 1, reason: 'la sonde passe toutes les quinze secondes');
    heure = heure.add(const Duration(minutes: 2));
    await f.lireCeQuiAttend();
    expect(f.state.every((e) => e.lue), isTrue);
  });

  test('un refus du serveur ne se retente pas sans fin ; la photo reste', () async {
    var heure = DateTime(2026, 12, 31, 20);
    var lectures = 0;
    final f = file((_) async {
      lectures++;
      throw Exception('refus');
    }, maintenant: () => heure);
    await f.garder(octets: _photo(1), mode: ModeDeScan.ajouter);
    for (var i = 0; i < 6; i++) {
      await f.lireCeQuiAttend();
      heure = heure.add(const Duration(minutes: 2));
    }
    expect(lectures, 3);
    expect(f.state, hasLength(1));
  });

  test('une étiquette lue reste jusqu\'à l\'enregistrement, puis sa photo s\'efface', () async {
    final f = file((_) async => null);
    await f.garder(octets: _photo(1), mode: ModeDeScan.ajouter);
    await f.noterLue(_morgon, octets: _photo(1));
    expect((f.state.single.lue, f.state.single.lueEnFond), (true, false));
    expect(photosSurLeTelephone(), 1);
    await f.ranger(octets: _photo(1));
    expect(f.state, isEmpty);
    expect(photosSurLeTelephone(), 0);
  });

  test('les photos d\'un compte rangé restent ; celles que personne ne nomme partent', () async {
    final f = file((_) async => null);
    await f.garder(octets: _photo(1), mode: ModeDeScan.ajouter);
    await f.garder(octets: _photo(2), mode: ModeDeScan.ajouter);
    final id = EtiquettesEnAttente.empreinte(_photo(1));
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(EtiquettesEnAttente.cle);
    await prefs.setString('chatmelier_coffres_v1', '{"autre":{"${EtiquettesEnAttente.cle}":"[{\\"id\\":\\"$id\\"}]"}}');
    await file((_) async => null).pret;
    expect([for (final x in Directory('${dossier.path}/etiquettes').listSync()) x.uri.pathSegments.last], ['$id.jpg']);
  });

  test('dans un navigateur, rien n\'est promis', () async {
    final f = file((_) async => null, web: true);
    expect(await f.garder(octets: _photo(1), mode: ModeDeScan.ajouter), isFalse);
  });

  group('la lecture elle-même', () {
    ScanService service(InvoquerFonction f) => ScanService(SupabaseClient('http://localhost:1', 'cle'), ia: FonctionsIa.pourEssai(f));

    test('une coupure se distingue d\'une étiquette illisible', () async {
      await expectLater(
          service((_, __) async => throw const SocketException('Failed host lookup')).analyzeBottleImage(imageBytes: _photo(3), onLecture: (_) {}),
          throwsA(isA<EtiquetteSansReseau>()));
      await expectLater(
          service((_, __) async => throw const FunctionException(status: 500, details: {'error': 'panne'}))
              .analyzeBottleImage(imageBytes: _photo(4), onLecture: (_) {}),
          throwsA(isNot(isA<EtiquetteSansReseau>())));
    });

    test('une couleur absente de l\'étiquette n\'est pas devinée en fond : la description attend la réponse', () async {
      final etapes = <Object?>[];
      final f = file((photo) => service((_, corps) async {
            etapes.add(corps['etape']);
            return {'name': 'Bandol', 'wine_type': 'rosé', 'country': 'France', 'couleur_incertaine': true, 'complete': false, 'suite': 's'};
          }).analyzeBottleImage(imageBytes: photo, onLecture: (_) {}, demanderLaCouleur: (lu) => throw CouleurADemander(lu)));
      await f.garder(octets: _photo(5), mode: ModeDeScan.consulter);
      await f.lireCeQuiAttend();
      expect(etapes, ['lecture']);
      expect((f.state.single.lue, f.state.single.nom), (true, 'Bandol'));
    });
  });

  testWidgets('au retour du réseau, l\'annonce mène à la liste, et la liste à la fiche', (tester) async {
    late EtiquettesEnAttente f;
    await tester.runAsync(() async {
      f = EtiquettesEnAttente(lire: (_) async => _morgon, dossier: () async => dossier, surLeWeb: false);
      await f.garder(octets: _photo(6), mode: ModeDeScan.consulter);
    });
    Object? recu;
    final routeur = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(
          body: Consumer(builder: (context, ref, _) {
            EtiquettesEnAttenteSheet.ecouter(context, ref);
            return const PastilleEtiquettesEnAttente();
          }),
        ),
      ),
      GoRoute(path: '/scan/consulter', builder: (_, s) {
        recu = s.extra;
        return const Scaffold(body: Text('fiche'));
      }),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [etiquettesEnAttenteProvider.overrideWith((_) => f)],
      child: MaterialApp.router(routerConfig: routeur),
    ));
    expect(find.text('1 étiquette gardée'), findsOneWidget);

    await tester.runAsync(f.lireCeQuiAttend);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Réseau revenu : Morgon Côte du Py 2021'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('etiquettes-gardees')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Morgon Côte du Py 2021'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Morgon Côte du Py 2021'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('fiche'), findsOneWidget);
    expect((recu as Map)['bytes'], _photo(6));
  });

  testWidgets('le réseau lâche pendant la lecture : la photo est gardée, et rien ne dit qu\'elle est mauvaise', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.4;
    addTearDown(tester.view.reset);
    late EtiquettesEnAttente f;
    await tester.runAsync(() async {
      f = EtiquettesEnAttente(lire: (_) async => null, dossier: () async => dossier, surLeWeb: false);
      await f.pret;
    });
    final client = SupabaseClient('http://localhost:1', 'cle',
        httpClient: MockClient((_) async => throw const SocketException('Failed host lookup')),
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    await tester.pumpWidget(ProviderScope(
      overrides: [supabaseProvider.overrideWithValue(client), etiquettesEnAttenteProvider.overrideWith((_) => f)],
      child: MaterialApp(home: ReviewScreen(imagePath: '', imageBytes: _photo(7))),
    ));
    for (var i = 0; i < 30 && f.state.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(f.state.single.mode, ModeDeScan.ajouter);
    expect(find.textContaining('Votre photo est gardée'), findsOneWidget);
    expect(find.byKey(const ValueKey('bouteille-suivante')), findsOneWidget);
    expect(find.textContaining('trop sombre'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
