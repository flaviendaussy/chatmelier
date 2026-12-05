// Non-régression du durcissement des apogées (05/12, DEMANDE_apogees_durcissement_2026-12-04.md).
import 'package:chatmelier/features/cellar/domain/aging_reference.dart';
import 'package:chatmelier/features/cellar/domain/apogee_saisie.dart';
import 'package:chatmelier/features/cellar/domain/bottle.dart';
import 'package:chatmelier/features/cellar/domain/qualite_millesime.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/cellar/domain/wine_service_advisor.dart';
import 'package:chatmelier/features/cellar/domain/wine_world/wine_world.dart';
import 'package:chatmelier/features/scan/domain/completion_par_le_web.dart';
import 'package:chatmelier/features/scan/domain/scan_result.dart';
import 'package:chatmelier/shared/utils/langue.dart';
import 'package:flutter_test/flutter_test.dart';

const annee = 2026;

Bottle bouteille(Wine w, {String format = '75cl'}) =>
    Bottle(id: 'b', cellarId: 'c', wineId: w.id, addedBy: 'u', ownerId: 'u', createdAt: DateTime(2025), wine: w, bottleSize: format);

Map<String, String> textes(Wine w, {String? debut, String? pic1, String? pic2, String? fin}) => {
      'ideal_drinking_start': debut ?? '${w.drinkStart ?? ''}',
      'peak_drinking_start': pic1 ?? '${w.peakStart ?? ''}',
      'peak_drinking_end': pic2 ?? '${w.peakEnd ?? ''}',
      'ideal_drinking_end': fin ?? '${w.drinkEnd ?? ''}',
    };

void main() {
  setUp(() => Langue.code = 'fr');

  group('vin à enjeu : les icônes et le prix avant les vins de pays, sans faux amis', () {
    bool enjeu(String nom, {String type = 'red', String? appellation, String? classification, double? prix, int vintage = 2023}) =>
        Apogee.estUnVinAEnjeu(
            vintage: vintage, type: type, nom: nom, appellation: appellation, classification: classification, prix: prix, annee: annee);

    test('Sassicaia, Masseto, Tignanello (IGT), Grange des Pères (IGP), Bandol rosé à 25 € → oui', () {
      expect(enjeu('Sassicaia', appellation: 'Bolgheri Sassicaia', classification: 'IGT Toscana'), isTrue);
      expect(enjeu('Masseto', classification: 'IGT Toscana'), isTrue);
      expect(enjeu('Tignanello', classification: 'IGT Toscana', prix: 120), isTrue);
      expect(enjeu('Grange des Pères', appellation: "IGP Pays d'Hérault", prix: 60), isTrue);
      expect(enjeu('Bandol rosé', type: 'rosé', appellation: 'Bandol', prix: 28, vintage: 2024), isTrue);
    });

    test('Crozes-Hermitage à 13 €, Saint-Émilion grand cru à 15 €, Côtes de Provence cru classé blanc, vermouth → non', () {
      expect(enjeu('Crozes-Hermitage', appellation: 'Crozes-Hermitage', prix: 13), isFalse);
      expect(enjeu('Château Truc', appellation: 'Saint-Émilion Grand Cru', prix: 15), isFalse);
      expect(enjeu('Clos Blanc', type: 'white', appellation: 'Côtes de Provence', classification: 'Cru Classé', vintage: 2024), isFalse);
      expect(enjeu('Vermouth rouge', type: 'vermouth', vintage: 2019), isFalse);
      // Les vrais restent : l'Hermitage, un Saint-Émilion grand cru classé, un porto vintage.
      expect(enjeu('Hermitage', appellation: 'Hermitage'), isTrue);
      expect(enjeu('Château Truc', appellation: 'Saint-Émilion Grand Cru Classé'), isTrue);
      expect(enjeu('Porto Vintage', type: 'fortified', appellation: 'Porto Vintage', vintage: 2022), isTrue);
    });
  });

  group('formats', () {
    const pauillac = Wine(id: 'p', name: 'Château X', type: 'red', country: 'France', region: 'Bordeaux', appellation: 'Pauillac', vintage: 2016);
    for (final format in ['1.5L', '3L']) {
      test('$format : la courbe ne se coupe pas et le texte dit ses années', () {
        final f = bouteille(pauillac, format: format).fenetreEffective!;
        expect(f.maxYear, greaterThanOrEqualTo(f.drinkEnd + 4));
        expect(f.agingPotentialText, contains('${f.drinkEnd - 2016} ans'));
        expect(f.agingPotentialText, contains('${f.peakStart} - ${f.peakEnd}'));
      });
    }
  });

  group('références et données', () {
    test('Château Musar rosé ne prend pas quarante ans', () {
      const rose = Wine(id: 'm', name: 'Château Musar Rosé', type: 'rosé', country: 'Liban', region: 'Bekaa Valley', vintage: 2020);
      expect(rose.fenetreEn(annee).drinkEnd - 2020, lessThanOrEqualTo(5));
    });

    test('Château Lynch-Bages 5e cru classé reste Lynch-Bages', () {
      expect(WineWorld.reference(nom: 'Château Lynch-Bages 5e Cru Classé', pays: 'France', appellation: 'Pauillac')?.nom,
          'Château Lynch-Bages');
    });

    test('Porto Vintage 2017 : une courbe, au sommet', () {
      const vintage = Wine(id: 'pv', name: 'Porto Vintage', type: 'fortified', country: 'Portugal', region: 'Douro', appellation: 'Porto', vintage: 2017);
      expect(vintage.sansFenetreDeGarde, isFalse);
      expect(bouteille(vintage).fenetreEffective, isNotNull);
      expect(AgingReference.rangDe(nom: 'Porto Vintage', type: 'fortified'), WineTier.sommet);
    });

    test('Banyuls Hors d’Âge (apostrophe typographique) : sans apogée', () {
      const banyuls = Wine(id: 'b', name: 'Banyuls Hors d’Âge', type: 'fortified', country: 'France', region: 'Roussillon', vintage: 2005);
      expect(banyuls.sansFenetreDeGarde, isTrue);
      expect(Apogee.muteOxydatif('Porto Tawny 20-year-old'), isTrue);
    });

    test('Sauternes 2007 et Bourgogne blanc 2014 sont de grands millésimes', () {
      expect(QualiteMillesime.facteur('fr_sauternes', 2007, couleur: 'sweet'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_cote_de_beaune', 2014, couleur: 'white'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_chablis', 2014, couleur: 'white'), QualiteMillesime.grandeGarde);
      expect(QualiteMillesime.facteur('fr_cote_de_nuits', 2014, couleur: 'red'), QualiteMillesime.precoce);
    });

    test('Wine.fromJson tolère des cépages en chaînes', () {
      final w = Wine.fromJson({'id': 'w', 'name': 'X', 'wine_type': 'red', 'grapes': ['Merlot', null, {'name': 'Cabernet', 'pct': 40}]});
      expect([for (final g in w.grapes) g.name], ['Merlot', 'Cabernet']);
    });
  });

  group('feuille de modification (ApogeeSaisie)', () {
    test('un whisky millésimé : aucune apogée', () {
      const whisky = Wine(id: 'wh', name: 'Balblair 2012', type: 'whisky', country: 'Écosse', region: 'Highlands', vintage: 2012);
      final r = ApogeeSaisie.calculer(avant: whisky, apres: whisky, textes: textes(whisky));
      expect([r.drinkStart, r.peakStart, r.peakEnd, r.drinkEnd], everyElement(isNull));
      expect(r.sansFenetre, isTrue);
    });

    test('un changement de millésime ne fige pas l\'estimation comme saisie', () {
      const avant = Wine(
        id: 'w', name: 'Château X', type: 'red', country: 'France', region: 'Bordeaux', appellation: 'Pauillac', vintage: 2015,
        drinkStart: 2018, drinkEnd: 2030, peakStart: 2020, peakEnd: 2026,
        userOverrides: ['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end'],
      );
      final apres = avant.copyWith(vintage: 2020);
      final r = ApogeeSaisie.calculer(avant: avant, apres: apres, textes: textes(avant));
      expect(r.calculee, isTrue);
      expect(r.drinkStart, greaterThanOrEqualTo(2020));
      expect(r.overrides.intersection({'ideal_drinking_start', 'peak_drinking_start', 'peak_drinking_end'}), isEmpty,
          reason: 'les années recalculées ne sont pas « les siennes »');
    });

    test('une saisie partielle valide reste la sienne', () {
      const avant = Wine(id: 'w', name: 'Château X', type: 'red', country: 'France', appellation: 'Pauillac', region: 'Bordeaux', vintage: 2016);
      final r = ApogeeSaisie.calculer(avant: avant, apres: avant, textes: textes(avant, fin: '2045'));
      expect(r.drinkEnd, 2045);
      expect(r.overrides, contains('ideal_drinking_end'));
      expect(Apogee.saisieParLaPersonne(r.overrides), isTrue, reason: 'la source sera « utilisateur », pas une estimation');
    });

    test('un vin devenu sans millésime sans années écrites : plus d\'années', () {
      const avant = Wine(id: 'w', name: 'Brut', type: 'sparkling', country: 'France', appellation: 'Champagne', region: 'Champagne', vintage: 2018,
          drinkStart: 2021, drinkEnd: 2030, peakStart: 2023, peakEnd: 2027);
      final apres = Wine.fromJson({...avant.toJson()}..remove('vintage'));
      final r = ApogeeSaisie.calculer(avant: avant, apres: apres, textes: textes(avant));
      expect([r.drinkStart, r.drinkEnd], [null, null]);
    });
  });

  group('relecture après scan (ApogeeDuScan) et fusion avec le web', () {
    test('un whisky millésimé scanné : rien d\'enregistré, rien de redemandé', () {
      const scan = ScanResult(name: 'Balblair', wineType: 'whisky', country: 'Écosse', region: 'Highlands', vintage: 2012,
          idealDrinkingStart: 2015, idealDrinkingEnd: 2040);
      final r = ApogeeDuScan.calculer(
          scan: scan, vin: const Wine(id: '', name: 'Balblair', type: 'whisky', country: 'Écosse', region: 'Highlands', vintage: 2013));
      expect(r.fenetre, isNull);
      expect(r.millesimeSaisi, isFalse);
    });

    test('la vraie source du scan est gardée', () {
      final scan = ScanResult.fromJson({
        'name': 'Château Musar', 'wine_type': 'red', 'country': 'Liban', 'region': 'Bekaa', 'vintage': 2001,
        'ideal_drinking_start': 2009, 'ideal_drinking_end': 2043, 'apogee_source': 'sources_web', 'apogee_sources': ['RVF'],
      });
      expect(scan.isVerifiedOnline, isTrue);
      final r = ApogeeDuScan.calculer(
          scan: scan, vin: const Wine(id: '', name: 'Château Musar', type: 'red', country: 'Liban', region: 'Bekaa', vintage: 2001));
      expect(r.apogee?['apogee_source'], 'sources_web');
      expect(r.apogee?['apogee_sources'], ['RVF']);
    });

    test('ScanResult et la fusion avec le web gardent la source et les six champs', () {
      final lu = ScanResult.fromJson({'name': 'Château Musar', 'wine_type': 'red', 'country': 'Liban', 'region': 'Bekaa', 'vintage': 2001});
      final web = ScanResult.fromJson({
        'name': 'Château Musar', 'wine_type': 'red', 'country': 'Liban', 'region': 'Bekaa', 'vintage': 2001,
        'ideal_drinking_start': 2009, 'ideal_drinking_end': 2043, 'apogee_source': 'sources_web', 'apogee_sources': ['Decanter'],
        'apogee_note': 'Sorti sept ans après la vendange.', 'apogee_confidence': 'haute', 'elevage_type': 'barrique', 'elevage_months': 12,
      });
      expect(ScanResult.fromJson(web.toJson()).apogeeSource, 'sources_web');
      final f = CompletionParLeWeb.fusionner(lu, web, sources: const ['Jancis Robinson']);
      expect(f.isVerifiedOnline, isTrue);
      expect(f.apogeeSource, 'sources_web');
      expect(f.apogeeSources, containsAll(['Decanter', 'Jancis Robinson']));
      expect(f.apogeeNote, 'Sorti sept ans après la vendange.');
      expect(f.apogeeConfidence, 'haute');
      expect((f.elevageType, f.elevageMonths), ('barrique', 12));
    });
  });
}
