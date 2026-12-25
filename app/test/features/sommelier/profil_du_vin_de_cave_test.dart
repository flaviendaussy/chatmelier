import 'package:chatmelier/features/auth/domain/carte_des_gouts.dart';
import 'package:chatmelier/features/auth/domain/palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/cellar/domain/vins_connus/vins_connus.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/sommelier/domain/profil_du_vin_de_cave.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit du 01/12 : le profil d'un vin, lu de sa fiche.
void main() {
  Wine vin({String nom = 'Cuvée', String type = 'red', String? appellation, String region = '', String pays = 'France', List<Grape> cepages = const [],
          String? elevage, String? barrique}) =>
      Wine(id: 'v', name: nom, type: type, country: pays, region: region, appellation: appellation, grapes: cepages, elevageType: elevage, barrelAging: barrique);
  double oak(Wine w) => ProfilDuVinDeCave.estimer(w, annee: 2026).oak;
  double tanin(Wine w) => ProfilDuVinDeCave.estimer(w, annee: 2026).tannin;

  group('l\'élevage', () {
    test('« unoaked », « no oak », « non élevé en fût » ne sont pas du bois', () {
      for (final t in ['unoaked', 'no oak', 'Unoaked, stainless steel', 'non élevé en fût', 'Vin non élevé en fûts de chêne', 'sans bois', 'non boisé',
        'pas de passage en barrique', 'aucun passage en fût', 'without oak', 'sin barrica', 'senza legno', 'cuve inox']) {
        expect(oak(vin(type: 'white', cepages: const [Grape(name: 'Chardonnay')], barrique: t)), lessThanOrEqualTo(1.0), reason: t);
      }
    });

    test('le bois, lui, se lit', () {
      for (final t in ['12 mois en fût de chêne', 'French oak, 18 months', 'barrique neuve', 'élevage en fûts', 'barricas de roble']) {
        expect(oak(vin(type: 'white', cepages: const [Grape(name: 'Chardonnay')], barrique: t)), greaterThanOrEqualTo(5.0), reason: t);
      }
      expect(oak(vin(barrique: 'foudre')), inInclusiveRange(3.0, 4.5));
      expect(oak(vin(barrique: '24 mois en demi-muids')), inInclusiveRange(3.0, 4.5));
    });

    test('« cuvée » n\'est pas une cuve', () {
      final sans = oak(vin(type: 'white'));
      expect(oak(vin(type: 'white', barrique: 'cuvée prestige')), sans);
    });
  });

  group('les cépages', () {
    Map<String, double>? lu(String c, {bool blanc = false}) {
      final t = ProfilDuVinDeCave.tablesDesCepages;
      return ProfilDuVinDeCave.duCepage(c, blanc ? [t[1], t[0]] : t);
    }

    test('noir ou blanc : la pastille d\'un cépage a sa couleur (24/12)', () {
      for (final c in ['Chardonnay', 'Grenache Blanc', 'Pinot Gris', 'Sauvignon Blanc', 'Riesling', 'Chenin Blanc']) {
        expect(ProfilDuVinDeCave.cepageBlanc(c), isTrue, reason: c);
      }
      for (final c in ['Mourvèdre', 'Grenache', 'Pinot Noir', 'Cabernet Sauvignon', 'Nebbiolo', 'Syrah']) {
        expect(ProfilDuVinDeCave.cepageBlanc(c), isFalse, reason: c);
      }
      expect(ProfilDuVinDeCave.cepageBlanc('Xyz'), isNull);
    });

    test('chaque cépage de la base des vins connus a sa ligne', () {
      final noms = <String>{};
      for (final a in VinsConnus.appellations) {
        for (final l in a.cepages.values) {
          noms.addAll(l);
        }
        for (final v in a.vins) {
          noms.addAll(v.cepages);
        }
      }
      expect(noms.length, greaterThan(200));
      expect([for (final n in noms) if (lu(n) == null) n], isEmpty);
    });

    test('le nom le plus long l\'emporte : grenache blanc avant grenache, cabernet sauvignon avant sauvignon', () {
      expect(lu('Grenache Blanc'), lu('Grenache Blanc', blanc: true));
      expect(lu('Grenache Blanc'), isNot(lu('Grenache')));
      expect(lu('Cabernet Sauvignon', blanc: true), lu('Cabernet Sauvignon'));
      expect(lu('Sauvignon Blanc'), isNot(lu('Cabernet Sauvignon')));
      expect(lu('Nero d\'Avola'), isNotNull);
      expect(lu('Côt'), isNotNull);
      expect(lu('Côte'), isNull);
    });

    test('un blanc lit la table des blancs : pas de tanins de grenache rouge dans un Châteauneuf blanc', () {
      final w = ProfilDuVinDeCave.estimer(vin(type: 'white', cepages: const [Grape(name: 'Grenache Blanc'), Grape(name: 'Clairette')]), annee: 2026);
      expect(w.spice, lessThanOrEqualTo(3.1), reason: 'les épices du grenache rouge ne s\'y ajoutent pas');
      // Un blanc de noirs : le pinot noir pressé en blanc donne du corps, il n'en retire pas.
      final noirs = ProfilDuVinDeCave.estimer(vin(type: 'sparkling', cepages: const [Grape(name: 'Pinot Noir')]), annee: 2026);
      final neutre = ProfilDuVinDeCave.estimer(vin(type: 'sparkling'), annee: 2026);
      expect(noirs.body, greaterThan(neutre.body));
    });

    test('les proportions pèsent', () {
      final presqueTannat = tanin(vin(cepages: const [Grape(name: 'Tannat', pct: 90), Grape(name: 'Gamay', pct: 10)]));
      final presqueGamay = tanin(vin(cepages: const [Grape(name: 'Tannat', pct: 10), Grape(name: 'Gamay', pct: 90)]));
      final egal = tanin(vin(cepages: const [Grape(name: 'Tannat'), Grape(name: 'Gamay')]));
      expect(presqueTannat, greaterThan(egal));
      expect(egal, greaterThan(presqueGamay));
      // Une proportion tue n'en dit pas plus que la plus petite qu'on connaît.
      final tu = tanin(vin(cepages: const [Grape(name: 'Gamay', pct: 95), Grape(name: 'Tannat')]));
      expect(tu, lessThan(egal));
      expect(tu.isFinite, isTrue);
    });
  });

  group('les lieux', () {
    test('Crozes-Hermitage n\'est pas l\'Hermitage', () {
      const syrah = [Grape(name: 'Syrah')];
      expect(tanin(vin(appellation: 'Crozes-Hermitage', cepages: syrah)), lessThan(tanin(vin(appellation: 'Hermitage', cepages: syrah))));
    });

    test('un Bandol rosé n\'a pas les tanins du rouge, ni un Sancerre rouge la minéralité du blanc', () {
      const mourvedre = [Grape(name: 'Grenache')];
      expect(tanin(vin(type: 'rose', appellation: 'Bandol', cepages: mourvedre)), tanin(vin(type: 'rose', appellation: 'Côtes de Provence', cepages: mourvedre)));
      const pinot = [Grape(name: 'Pinot Noir')];
      expect(ProfilDuVinDeCave.estimer(vin(appellation: 'Sancerre', cepages: pinot), annee: 2026).minerality,
          ProfilDuVinDeCave.estimer(vin(appellation: 'Menetou-Salon', cepages: pinot), annee: 2026).minerality);
    });

    test('le Domaine de l\'Hermitage est à Bandol', () {
      const c = [Grape(name: 'Mourvèdre')];
      expect(tanin(vin(nom: 'Domaine de l\'Hermitage', appellation: 'Bandol', cepages: c)), tanin(vin(nom: 'Cuvée', appellation: 'Bandol', cepages: c)));
    });

    test('une Côte-Rôtie (Rhône Nord, Syrah) est plus fraîche et moins tannique qu\'un Bandol (Provence, Mourvèdre)', () {
      final cr = ProfilDuVinDeCave.estimer(
        vin(appellation: 'Côte-Rôtie', region: 'Vallée du Rhône', cepages: const [Grape(name: 'Syrah', pct: 100)]),
        annee: 2026,
      );
      final bandol = ProfilDuVinDeCave.estimer(
        vin(appellation: 'Bandol', region: 'Provence', cepages: const [Grape(name: 'Mourvèdre', pct: 100)]),
        annee: 2026,
      );
      expect(cr.acidity, greaterThan(bandol.acidity + 0.8));
      expect(bandol.tannin, greaterThan(cr.tannin + 1.0));
      expect(bandol.body, greaterThan(cr.body));
    });
  });

  group('ce qu\'une dégustation sait de son vin', () {
    final json = {
      'id': '11111111-1111-1111-1111-111111111111',
      'wine_id': 'v1',
      'rating': 8,
      'rating_scale': 10,
      'consumed_at': '2026-11-20T20:00:00Z',
      'tasting_notes': 'Ma note à moi',
      'wines': {
        'id': 'v1', 'name': 'Les Perrières', 'producer': 'Domaine Témoin', 'vintage': 2020, 'wine_type': 'white', 'country': 'France',
        'region': 'Bourgogne', 'sub_region': 'Côte de Beaune', 'appellation': 'Meursault', 'classification': '1er Cru', 'cuvee_parcel': 'Les Perrières',
        'alcohol_pct': 13.5, 'elevage_type': 'barrique', 'elevage_months': 18, 'barrel_aging': '18 mois en fût, 30 % neuf',
        'tasting_notes': 'Beurre, noisette, finale saline.', 'grapes': [{'name': 'Chardonnay', 'pct': 100}],
      },
    };

    test('tous les champs de la fiche arrivent, et survivent au cache', () {
      for (final e in [TastingEntry.fromJson(json), TastingEntry.fromJson(TastingEntry.fromJson(json).toJson())]) {
        final w = e.enVin;
        expect((w.elevageType, w.elevageMois, w.barrelAging), ('barrique', 18, '18 mois en fût, 30 % neuf'));
        expect((w.alcoholPct, w.classification, w.subRegion, w.cuveeParcel), (13.5, '1er Cru', 'Côte de Beaune', 'Les Perrières'));
        expect(w.tastingNotes, 'Beurre, noisette, finale saline.', reason: 'la note de la fiche, pas celle de la personne');
        expect(e.tastingNotes, 'Ma note à moi');
        expect((w.grapes.single.name, w.grapes.single.pct), ('Chardonnay', 100.0));
        expect(e.cepages, ['Chardonnay']);
      }
    });

    test('une fiche abîmée ne casse pas le journal', () {
      final e = TastingEntry.fromJson({...json, 'wines': {'id': 'v1', 'name': 'X', 'alcohol_pct': '12,5', 'elevage_months': 'douze', 'grapes': ['Gamay', null, 3, {'pct': 10}]}});
      expect(e.enVin.alcoholPct, 12.5);
      expect(e.enVin.elevageMois, isNull);
      expect(e.cepages, contains('Gamay'));
    });

    test('la carte des goûts place le barrique plus boisé que la cuve', () {
      TastingEntry note(String id, String elevage, int? mois) => TastingEntry.fromJson({
            ...json,
            'id': id,
            'wines': {...json['wines'] as Map, 'name': 'Vin $id', 'elevage_type': elevage, 'elevage_months': mois, 'barrel_aging': null, 'tasting_notes': null},
          });
      const moi = TasteProfile(id: 'moi', name: 'Moi');
      double boise(TastingEntry e) =>
          CarteDesGouts.pour(moi, FamillesDeVins.blanc, [e])[AxesDuPalais.boise]!.vins.single.position;
      expect(boise(note('a', 'barrique', 18)), greaterThan(boise(note('b', 'inox', null)) + 3));
    });
  });
}
