import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:chatmelier/config/garde_des_routes.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/sharing/domain/vin_partage.dart';
import 'package:chatmelier/features/sharing/presentation/vin_partage_screen.dart';
import 'package:chatmelier/shared/providers/auth_provider.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Langue.code = 'fr';
    SharedPreferences.setMockInitialValues({});
  });

  group('VinPartage — encodage & décodage', () {
    test('aller-retour complet fidèle avec accents, cépages, note et message', () {
      const original = VinPartage(
        nom: 'La Clave',
        producteur: 'Raúl Pérez',
        millesime: 2023,
        type: 'red',
        appellation: 'Bierzo',
        region: 'Castille-et-León',
        pays: 'Espagne',
        cepages: ['Mencía'],
        note: 9.0,
        message: 'Incroyable sur un magret rôti !',
        prixEstime: 24.5,
        devise: 'EUR',
        partagePar: 'Flavien',
      );

      final encoded = original.encoder();
      final lien = original.lienWeb();
      expect(lien, startsWith('https://chatmelier.github.io/vin/?d='));
      expect(lien.length, lessThan(450));

      final decoded = VinPartage.decoder(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.nom, 'La Clave');
      expect(decoded.producteur, 'Raúl Pérez');
      expect(decoded.millesime, 2023);
      expect(decoded.type, 'red');
      expect(decoded.appellation, 'Bierzo');
      expect(decoded.region, 'Castille-et-León');
      expect(decoded.pays, 'Espagne');
      expect(decoded.cepages, ['Mencía']);
      expect(decoded.note, 9.0);
      expect(decoded.message, 'Incroyable sur un magret rôti !');
      expect(decoded.prixEstime, 24.5);
      expect(decoded.partagePar, 'Flavien');
    });

    test('supporte aussi le préfixe z1. compressé gzip', () {
      final jsonBytes = utf8.encode(jsonEncode({'v': 1, 'n': 'Rayas', 'p': 'Château Rayas', 'y': 2016, 't': 'red'}));
      final gz = const GZipEncoder().encode(jsonBytes);
      final token = 'z1.${base64Url.encode(gz).replaceAll('=', '')}';

      final decoded = VinPartage.decoder(token);
      expect(decoded, isNotNull);
      expect(decoded!.nom, 'Rayas');
      expect(decoded.producteur, 'Château Rayas');
      expect(decoded.millesime, 2016);
    });

    test('rejette proprement les payloads vides, tronqués, trop longs ou sans nom', () {
      expect(VinPartage.decoder(null), isNull);
      expect(VinPartage.decoder(''), isNull);
      expect(VinPartage.decoder('!!!pas-du-base64!!!'), isNull);
      expect(VinPartage.decoder('a' * (VinPartage.tailleMaxPayload + 10)), isNull);
      final sansNom = base64Url.encode(utf8.encode(jsonEncode({'v': 1, 'p': 'Domaine'})));
      expect(VinPartage.decoder(sansNom), isNull);
    });

    test('VinPartage.depuisVin construit un texte de partage incluant le producteur et le lien', () {
      const wine = Wine(
        id: 'w1',
        name: 'Pichon Baron',
        producer: 'Château Pichon Baron',
        vintage: 2018,
        type: 'red',
        appellation: 'Pauillac',
        region: 'Bordeaux',
        country: 'France',
      );
      final partage = VinPartage.depuisVin(wine, note: 9.5, message: 'Grand soir', partagePar: 'Flavien');
      final texte = partage.textePartage();
      expect(texte, contains('Pichon Baron 2018 — Château Pichon Baron'));
      expect(texte, contains('https://chatmelier.github.io/vin/?d='));
      expect(partage.notePourEnvie, contains('Partagé par Flavien'));
      expect(partage.notePourEnvie, contains('9,5/10'));
    });

    test('GardeDesRoutes autorise /vin en parcours invité sur le web et préserve suite sur mobile', () {
      expect(
        GardeDesRoutes.redirection(web: true, connecte: false, chemin: '/vin', emplacement: '/vin?d=abc'),
        isNull,
      );
      expect(
        GardeDesRoutes.redirection(web: false, connecte: false, chemin: '/vin', emplacement: '/vin?d=abc'),
        '/login?suite=%2Fvin%3Fd%3Dabc',
      );
      expect(GardeDesRoutes.destinationDUnPush('/vin?d=abc'), isTrue);
    });
  });

  testWidgets('VinPartageScreen enregistre le vin dans la liste d\'envies en 1 tap', (tester) async {
    const vin = VinPartage(
      nom: 'Château Rayas',
      producteur: 'Famille Reynaud',
      millesime: 2016,
      type: 'red',
      appellation: 'Châteauneuf-du-Pape',
      region: 'Vallée du Rhône',
      pays: 'France',
      note: 9.5,
      message: 'Un mythe !',
      partagePar: 'Flavien',
    );
    final repo = EnviesRepository(null, userId: 'user-ami');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          monIdentifiantProvider.overrideWithValue('user-ami'),
          enviesRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(home: VinPartageScreen(donneesBrutes: vin.encoder())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Château Rayas'), findsOneWidget);
    expect(find.text('Famille Reynaud'), findsOneWidget);
    expect(find.text('Recommandé par Flavien'), findsOneWidget);

    await tester.tap(find.byKey(const Key('vin_partage_ajouter_envie')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('vin_partage_enregistre')), findsOneWidget);
    final envies = await repo.lister();
    expect(envies, hasLength(1));
    expect(envies.first.nomLibre, 'Château Rayas');
    expect(envies.first.producteur, 'Famille Reynaud');
    expect(envies.first.millesime, 2016);
    expect(envies.first.note, contains('Partagé par Flavien'));
  });
}
