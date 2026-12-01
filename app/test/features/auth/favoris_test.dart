// Caro, 24/10 : une catégorie « Favoris » dans le profil, et plus de poids dans le palais. Ils ne
// vivaient que sur le téléphone : réinstaller l'app les perdait.

import 'dart:convert';

import 'package:chatmelier/features/auth/domain/carte_des_gouts.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/vin_favori.dart';
import 'package:chatmelier/features/auth/presentation/mes_favoris_screen.dart';
import 'package:chatmelier/features/cellar/data/favorite_wines_service.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/journal/presentation/journal_screen.dart';
import 'package:chatmelier/shared/providers/cellar_provider.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

TastingEntry d(String id, String nom, {double note = 8, String? wine, DateTime? le, String type = 'red', List<String> cepages = const ['Syrah']}) =>
    TastingEntry(
        id: id, wineId: wine ?? 'w$id', wineName: nom, producer: 'Domaine', vintage: 2019, rating: note, wineType: type,
        region: 'Rhône', country: 'France', cepages: cepages, consumedAt: le ?? DateTime(2026, 11, 1));

Bottle b(String id, String nom, {int n = 2, String? wine}) => Bottle(
    id: id, cellarId: 'c', wineId: wine ?? 'w$id', addedBy: 'u', ownerId: 'u', quantity: n, createdAt: DateTime(2026),
    wine: Wine(id: wine ?? 'w$id', name: nom, producer: 'Domaine', vintage: 2019, type: 'red', country: 'France', region: 'Rhône'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Langue.code = 'fr');

  group('la liste', () {
    test('goûté et en cave : une seule ligne, sa note et ses bouteilles', () {
      final v = VinFavori.dresser({'w1'}, journal: [d('1', 'Cornas')], bouteilles: [b('9', 'Cornas', wine: 'w1')]);
      expect(v.single.titre, 'Cornas 2019');
      expect(v.single.note, 8);
      expect(v.single.enCave, 2);
      expect(v.single.cles, {'w1'});
    });

    test('le cœur d\'une bouteille retrouve la dégustation du même vin, même sous un autre identifiant', () {
      final v = VinFavori.dresser({'w1'}, journal: [d('1', 'Cornas')], bouteilles: [b('9', 'CORNAS', wine: 'w77')]);
      expect(v, hasLength(1));
      expect(v.single.enCave, 2);
    });

    test('le dernier goûté d\'abord, puis la cave ; rien d\'autre que les favoris', () {
      final v = VinFavori.dresser({'w1', 'w2', '9'}, journal: [
        d('1', 'Cornas', le: DateTime(2026, 9, 1)),
        d('2', 'Bandol', le: DateTime(2026, 11, 1)),
        d('3', 'Chablis'),
      ], bouteilles: [b('9', 'Aloxe'), b('8', 'Volnay')]);
      expect(v.map((x) => x.nom), ['Bandol', 'Cornas', 'Aloxe']);
    });

    testWidgets('l\'écran : un favori se retire, et « Annuler » le rend', (t) async {
      SharedPreferences.setMockInitialValues({FavoriteWinesNotifier.storageKey: ['w1']});
      await t.pumpWidget(ProviderScope(
        overrides: [
          mesDegustationsProvider.overrideWith((ref) async => [d('1', 'Cornas')]),
          bouteillesDeMesCavesProvider.overrideWith((ref) async => <Bottle>[]),
        ],
        child: const MaterialApp(home: MesFavorisScreen()),
      ));
      await t.pumpAndSettle();
      expect(find.text('Cornas 2019'), findsOneWidget);
      await t.tap(find.byTooltip('Retirer des favoris'));
      await t.pumpAndSettle();
      expect(find.text('Cornas 2019'), findsNothing);
      await t.tap(find.text('Annuler'));
      await t.pumpAndSettle();
      expect(find.text('Cornas 2019'), findsOneWidget);
    });
  });

  test('un favori pèse une fois et demie dans la carte des goûts', () {
    const moi = TasteProfile(id: 'm', name: 'Moi', isPrimary: true);
    // Deux vins de même place sur l'axe du corps, l'un adoré, l'autre non.
    final journal = [d('1', 'Cornas', note: 10), d('2', 'Hermitage', note: 4)];
    double plaisir(Set<String> f) {
      final axe = CarteDesGouts.pour(moi, FamillesDeVins.rouge, journal, favoris: f)[AxesDuPalais.corps]!;
      return axe.plaisirEn(axe.vins.first.position);
    }

    expect(plaisir({'w1'}), greaterThan(plaisir({}) + 0.2));
    expect(plaisir({'w2'}), lessThan(plaisir({}) - 0.2));
    final axe = CarteDesGouts.pour(moi, FamillesDeVins.rouge, journal, favoris: {'w1'})[AxesDuPalais.corps]!;
    expect(axe.vins.map((v) => v.poids), [1.5, 1.0]);
  });

  group('au serveur', () {
    late Set<String> serveur;
    late bool horsLigne, tableAbsente;

    SupabaseClient client() => SupabaseClient('https://t.supabase.co', 'c',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((req) async {
          http.Response r(Object? c, [int s = 200]) =>
              http.Response(jsonEncode(c), s, headers: {'content-type': 'application/json; charset=utf-8'}, request: req);
          if (horsLigne) throw http.ClientException('Failed host lookup');
          if (tableAbsente) return r({'code': 'PGRST205', 'message': "Could not find the table 'public.vins_favoris'"}, 404);
          if (req.method == 'POST') {
            for (final l in jsonDecode(req.body) as List) {
              serveur.add((l as Map)['cle'] as String);
            }
            return r(null, 201);
          }
          if (req.method == 'DELETE') {
            final cles = RegExp(r'\((.*)\)').firstMatch(Uri.decodeFull(req.url.query))![1]!.split(',').map((s) => s.replaceAll('"', ''));
            serveur.removeAll(cles);
            return r(null, 204);
          }
          return r([for (final c in serveur) {'cle': c}]);
        }));

    setUp(() {
      serveur = {};
      horsLigne = false;
      tableAbsente = false;
    });

    Future<FavoriteWinesNotifier> ouvrir(Map<String, Object> telephone) async {
      SharedPreferences.setMockInitialValues(telephone);
      final n = FavoriteWinesNotifier(client: client(), moi: 'u');
      await n.pret;
      return n;
    }

    test('les cœurs du téléphone montent au serveur la première fois, sans rien perdre', () async {
      serveur = {'ancien'};
      final n = await ouvrir({FavoriteWinesNotifier.storageKey: ['w1', 'w2']});
      expect(n.state, {'w1', 'w2', 'ancien'});
      expect(serveur, {'w1', 'w2', 'ancien'});
    });

    test('un téléphone neuf les retrouve', () async {
      serveur = {'w1', 'w2'};
      expect((await ouvrir({})).state, {'w1', 'w2'});
    });

    test('un cœur retiré ailleurs disparaît ici', () async {
      serveur = {'w1'};
      final n = await ouvrir({FavoriteWinesNotifier.storageKey: ['w1', 'w2'], FavoriteWinesNotifier.cleVerses: 'u'});
      expect(n.state, {'w1'});
    });

    test('hors ligne : le geste compte tout de suite, et part plus tard', () async {
      serveur = {'w1'};
      final n = await ouvrir({FavoriteWinesNotifier.storageKey: ['w1'], FavoriteWinesNotifier.cleVerses: 'u'});
      horsLigne = true;
      await n.toggleFavorite('w1');
      await n.toggleFavorite('w9');
      await n.synchroniser();
      expect(n.state, {'w9'});
      expect(serveur, {'w1'});
      horsLigne = false;
      await n.synchroniser();
      expect(serveur, {'w9'});
      expect(n.state, {'w9'});
    });

    test('sans la table (083 pas collée), tout reste sur le téléphone', () async {
      tableAbsente = true;
      final n = await ouvrir({FavoriteWinesNotifier.storageKey: ['w1']});
      await n.toggleFavorite('w2');
      await n.synchroniser();
      expect(n.state, {'w1', 'w2'});
    });

    test('les favoris d\'un autre compte ne montent pas dans celui-ci', () async {
      final n = await ouvrir({FavoriteWinesNotifier.storageKey: ['w1'], FavoriteWinesNotifier.cleVerses: 'un-autre'});
      expect(serveur, isEmpty);
      expect(n.state, isEmpty);
    });
  });
}
