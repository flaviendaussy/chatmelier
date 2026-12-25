import 'dart:convert';

import 'package:chatmelier/features/cellar/data/excel_import_service.dart';
import 'package:chatmelier/features/cellar/domain/lecteur_de_classeur.dart';
import 'package:chatmelier/features/cellar/domain/liste_de_cave.dart';
import 'package:chatmelier/features/cellar/domain/vin_importe.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Le sommelier du serveur ne lit que ce que l'app n'a pas su lire, et ne peut rien inventer (24/12).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  FeuilleComprise feuille(String texte) =>
      ListeDeCave.comprendre(LecteurDeClasseur.lire(utf8.encode(texte), nomDuFichier: 'liste.csv'), cetteAnnee: 2026).single;

  const melangee = 'Vin;Année;Nb\nChâteau Talbot;2005;3\n263;Latour de papa;1\nChâteau Meyney;2010;6';

  test('il ne reçoit que les lignes sans vin, chaque case avec son titre', () {
    expect(ExcelImportService.lignesPourLIa(feuille(melangee)), ['Vin : 263 | Année : Latour de papa | Nb : 1']);
    expect(ExcelImportService.lignesPourLIa(feuille('Semaine;Heures\n1;12\n2;14')), hasLength(3), reason: 'rien de reconnu : il voit tout');
  });

  test('ce qu\'il lit est à vérifier, et ses inventions sont écartées', () async {
    final demandes = <Map<String, dynamic>>[];
    final service = ExcelImportService(ia: FonctionsIa.pourEssai((f, corps) async {
      demandes.add({'fonction': f, ...corps});
      return {
        'resultat': {
          'wines': [
            {'name': 'Latour', 'vintage': '1990', 'quantity': 1, 'rack': 3},
            {'name': 'Château Margaux Selection 2024', 'vintage': 2024},
            {'name': 'Unknown Wine ID 38-263'},
          ],
        },
      };
    }));
    final lus = await service.faireLire(feuille(melangee));
    expect([for (final v in lus) (v.name, v.vintage, v.rack)], [('Latour', 1990, '3')]);
    expect(lus.single.doutes, {DouteDImport.lecture});
    expect((demandes.single['fonction'], demandes.single['tache'], (demandes.single['lignes'] as List).length), ('taches-ia', 'import_cave', 1));
    expect(service.derniereErreur, isNull);
  });

  test('cent lignes en trois demandes ; la limite du jour arrête tout de suite', () async {
    final longue = feuille('Semaine;Heures\n${[for (var i = 1; i < 100; i++) '$i;${i % 9}'].join('\n')}');
    var demandes = 0;
    await ExcelImportService(ia: FonctionsIa.pourEssai((_, __) async {
      demandes++;
      return {'resultat': const []};
    })).faireLire(longue);
    expect(demandes, 3);

    demandes = 0;
    final service = ExcelImportService(ia: FonctionsIa.pourEssai((_, __) async {
      demandes++;
      throw const FunctionException(status: 429, details: {'error': 'limite_du_jour', 'limite': 20});
    }));
    expect(await service.faireLire(longue), isEmpty);
    expect((demandes, service.derniereErreur), (1, 'limite_du_jour'));
  });
}
