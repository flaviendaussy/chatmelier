import 'package:chatmelier/features/auth/data/taste_profile_service.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/envies/data/envies_repository.dart';
import 'package:chatmelier/features/envies/domain/envie_vin.dart';
import 'package:chatmelier/features/envies/presentation/ajouter_une_envie_sheet.dart';
import 'package:chatmelier/features/scan/data/scan_service.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:chatmelier/features/scan/presentation/est_ce_pour_moi.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ce qu'on aurait enregistré, sans base.
class _Envies extends Fake implements EnviesRepository {
  final recues = <Map<String, Object?>>[];

  @override
  Future<EnvieVin> ajouter({
    String? wineId,
    TypeEnvie typeEnvie = TypeEnvie.vin,
    String? terroirId,
    String? domaineId,
    String? pays,
    required String nomLibre,
    String? producteur,
    int? millesime,
    String? couleur,
    String? region,
    String source = 'manuel',
    String? note,
    double? prixCible,
    String devise = 'EUR',
  }) async {
    recues.add({
      'nom': nomLibre,
      'producteur': producteur,
      'millesime': millesime,
      'couleur': couleur,
      'region': region,
      'note': note,
    });
    return EnvieVin(
      id: 'e',
      typeEnvie: typeEnvie,
      terroirId: terroirId,
      domaineId: domaineId,
      pays: pays,
      nomLibre: nomLibre,
      source: source,
      createdAt: DateTime(2026),
    );
  }

  @override
  Future<List<EnvieVin>> lister() async => const [];
}

const _amateurDeRouges = TasteProfile(
  id: 'moi',
  name: 'Moi',
  isPrimary: true,
  questionnairesCompleted: 6,
  favoriteTypes: ['Rouge'],
  favoriteRegions: ['Provence'],
);

const _tempier = ScanResult(
  name: 'Bandol',
  producer: 'Domaine Tempier',
  vintage: 2019,
  wineType: 'red',
  country: 'France',
  region: 'Provence',
  appellation: 'Bandol',
);

/// Retours du 07/12 : une envie se tape (« tempier bandol rouge 2019 »), l'IA la trouve et dit si elle irait.
void main() {
  test('le millésime tapé, facultatif', () {
    expect(AjouterUneEnvieSheet.millesimeDans('tempier bandol rouge 2019'), 2019);
    expect(AjouterUneEnvieSheet.millesimeDans('tempier bandol rouge'), isNull);
    expect(AjouterUneEnvieSheet.millesimeDans('cuvée 2099'), isNull, reason: 'pas un millésime à venir');
  });

  Future<_Envies> ouvrir(WidgetTester t, Future<ScanResult> Function(String) chercher) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final envies = _Envies();
    await t.pumpWidget(ProviderScope(
      overrides: [
        tasteProfilesListProvider.overrideWith((ref) async => [_amateurDeRouges]),
        enviesRepositoryProvider.overrideWithValue(envies),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: AjouterUneEnvieSheet(chercher: chercher)),
      ),
    ));
    await t.enterText(find.byKey(const ValueKey('envie-texte')), 'tempier bandol rouge 2019');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('chercher-envie')));
    await t.pumpAndSettle();
    return envies;
  }

  testWidgets('trouvé : la fiche, le pourcentage pour votre palais, et l\'envie complète', (t) async {
    final envies = await ouvrir(t, (_) async => _tempier);
    expect(find.byKey(const ValueKey('envie-trouvee')), findsOneWidget);
    final attendu = EstCePourMoi.juger(AjouterUneEnvieSheet.commeVin(_tempier, 'tempier bandol rouge 2019'), _amateurDeRouges)!;
    expect(find.textContaining('Pour votre palais : ${attendu.score.round()} %'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ajouter-envie')));
    await t.pumpAndSettle();
    expect(envies.recues.single, {
      'nom': 'Bandol',
      'producteur': 'Domaine Tempier',
      'millesime': 2019,
      'couleur': 'red',
      'region': 'Bandol',
      'note': null,
    });
  });

  testWidgets('introuvable : on l\'ajoute tel quel, sans rien inventer', (t) async {
    final envies = await ouvrir(t, (_) async => throw VinNonReconnu());
    expect(find.textContaining('pas trouvé avec certitude'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ajouter-envie')));
    await t.pumpAndSettle();
    expect(envies.recues.single, {
      'nom': 'tempier bandol rouge 2019',
      'producteur': null,
      'millesime': 2019,
      'couleur': null,
      'region': null,
      'note': null,
    });
  });
}
