import 'dart:convert';

import 'package:chatmelier/features/auth/domain/apprentissage_du_palais.dart';
import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/v3/modele_palais_v3.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/menu_scan/domain/carte_de_la_cave.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:chatmelier/features/menu_scan/data/accords_de_la_carte.dart';
import 'package:chatmelier/features/menu_scan/domain/explication_du_score.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:chatmelier/features/sommelier/domain/profil_du_vin.dart';
import 'package:flutter_test/flutter_test.dart';

/// 31/12 : la carte et la table notaient chacune à leur façon. Un Fleurie qu'un amateur de vins puissants avait noté
/// 5 valait 28 sur sa carte et 70 à table, au niveau du Bandol qu'il avait noté 9,5.
Wine _vin(String nom, String appellation, String region, String type, String cepage, int annee) => Wine(
    id: nom, name: nom, appellation: appellation, region: region, country: 'France', type: type, vintage: annee,
    grapes: [Grape(name: cepage)]);

final _vins = {
  for (final v in [
    _vin('Chablis 1er Cru', 'Chablis', 'Bourgogne', 'white', 'Chardonnay', 2022),
    _vin('Meursault', 'Meursault', 'Bourgogne', 'white', 'Chardonnay', 2020),
    _vin('Sancerre', 'Sancerre', 'Loire', 'white', 'Sauvignon Blanc', 2023),
    _vin('Fleurie', 'Fleurie', 'Beaujolais', 'red', 'Gamay', 2022),
    _vin('Bandol rouge', 'Bandol', 'Provence', 'red', 'Mourvèdre', 2018),
    _vin('Pauillac', 'Pauillac', 'Bordeaux', 'red', 'Cabernet Sauvignon', 2016),
    _vin('Madiran', 'Madiran', 'Sud-Ouest', 'red', 'Tannat', 2019),
    _vin('Bourgogne Pinot Noir', 'Bourgogne', 'Bourgogne', 'red', 'Pinot Noir', 2021),
  ])
    v.name: v,
};

/// La carte telle qu'un scan la rend : chaque vin avec ses mesures (tanins, corps, fraîcheur, boisé).
final _carte = [for (final v in _vins.values) CarteDeLaCave.depuisLeVin(v, id: v.id, annee: 2026)];

({TasteProfile palais, ModelePalaisV3 modele, GuestProfile convive}) _personne(String nom, Map<String, double> notes,
    {List<String> types = const [], List<String> aversions = const []}) {
  var palais = TasteProfile(id: nom, name: nom, isPrimary: true, favoriteTypes: types, dislikedCharacteristics: aversions);
  final journal = <TastingEntry>[];
  for (final (i, n) in notes.entries.indexed) {
    final v = _vins[n.key]!;
    journal.add(TastingEntry(id: '$nom$i', wineId: v.id, wineName: v.name, appellation: v.appellation, region: v.region,
        country: v.country, wineType: v.type, vintage: v.vintage, grapes: v.grapes, rating: n.value,
        consumedAt: DateTime(2026, 11, 1 + i)));
    for (final c in ApprentissageDuPalais.apprendre(
        profil: palais, famille: TasteProfile.familleDe(v.type)!, note: n.value, vin: ProfilDuVin.deLaCave(v, le: DateTime(2026, 12)))) {
      final k = palais.observationsSur(c.famille, c.axe);
      palais = palais.avecAxeDuPalais(c.famille, c.axe, c.apres, observations: c.compte ? k + 1 : k);
    }
  }
  final modele = ModelePalaisV3.entrainer(profil: palais, journal: journal, maintenant: DateTime(2026, 12, 31));
  final convive = GuestProfile.fromTasteProfile(palais).copie(accords: AccordsDeLaCarte.calculer(_carte, modele));
  return (palais: palais, modele: modele, convive: convive);
}

final _puissant = _personne('Arthur', {'Bandol rouge': 9.5, 'Pauillac': 9, 'Madiran': 8.5, 'Fleurie': 5, 'Bourgogne Pinot Noir': 6, 'Sancerre': 5, 'Meursault': 7.5},
    types: ['Rouge']);
final _souple = _personne('Camille', {'Chablis 1er Cru': 9, 'Sancerre': 8.5, 'Fleurie': 9, 'Bourgogne Pinot Noir': 8.5, 'Meursault': 6, 'Madiran': 3.5, 'Pauillac': 5},
    types: ['Rouge', 'Blanc'], aversions: ['Tanins trop durs']);

Map<String, MenuTableMatchResult> _classer(List<GuestProfile> convives) =>
    {for (final r in MenuTableMatcherEngine.classerLaCarte(menuWines: _carte, guests: convives)) r.menuWine.id: r};

void main() {
  test('chacun a à table la note que sa carte lui montre, pour chaque vin', () {
    final r = _classer([_puissant.convive, _souple.convive]);
    for (final p in [_puissant, _souple]) {
      for (final v in _carte) {
        final carte = ExplicationDuScore.expliquerAvecModele(v, p.palais, p.modele)!.score;
        expect(r[v.id]!.guestScores[p.palais.id], closeTo(carte.clamp(10, 100), 0.51), reason: '${p.palais.name} · ${v.name}');
      }
    }
    expect(r['Fleurie']!.guestScores['Arthur']!, lessThan(r['Bandol rouge']!.guestScores['Arthur']! - 30));
  });

  test('seul à choisir : la note de la carte, sans compter ses aversions deux fois', () {
    final r = _classer([_souple.convive]);
    for (final v in _carte) {
      final carte = ExplicationDuScore.expliquerAvecModele(v, _souple.palais, _souple.modele)!.score;
      expect(r[v.id]!.harmonyScore, closeTo(carte.clamp(10, 100), 0.51), reason: v.name);
    }
  });

  test('à deux palais opposés, le vin choisi n\'est le rejet de personne', () {
    final premier = MenuTableMatcherEngine.classerLaCarte(menuWines: _carte, guests: [_puissant.convive, _souple.convive]).first;
    expect(['Bourgogne Pinot Noir', 'Meursault', 'Fleurie'], contains(premier.menuWine.id));
    expect(['Madiran', 'Pauillac', 'Bandol rouge'], isNot(contains(premier.menuWine.id)));
  });

  test('les notes voyagent avec le profil, en peu de place, et tiennent aux changements de plat', () {
    final json = jsonEncode(_puissant.convive.toJson());
    final relu = GuestProfile.fromJson('Arthur', jsonDecode(json) as Map<String, dynamic>);
    expect(relu.accords, _puissant.convive.accords);
    expect(relu.copie(plat: 'poisson').accords, _puissant.convive.accords);
    expect(jsonEncode(_puissant.convive.accords).length / _carte.length, lessThan(14), reason: 'octets par vin');
    expect(json, isNot(contains('Pauillac')), reason: 'aucun nom de vin de son journal ne part à la table');
  });

  test('un profil sans ces notes (page web, version d\'avant) est estimé comme avant ; un profil abîmé ne casse rien', () {
    final ancien = GuestProfile.fromTasteProfile(_souple.palais);
    expect(ancien.toJson().containsKey('accords'), isFalse);
    expect(ancien.accordAvec(_carte.first), isNull);
    final abime = GuestProfile.fromJson('x', {'name': 'X', 'accords': {'a': 'zz', 'b': 'NaN', 'c': 250}});
    expect(abime.accords, {'c': 100});
    expect(GuestProfile.fromJson('x', {'name': 'X', 'accords': 'non'}).accords, isEmpty);
    expect(_classer([ancien, _puissant.convive]), hasLength(_carte.length));
  });

  test('la clé courte ne dépend ni du téléphone ni du navigateur, et ne se répète pas sur une grande carte', () {
    expect(GuestProfile.cleAccord('chablis__raveneau__2020__white'), GuestProfile.cleAccord('chablis__raveneau__2020__white'));
    final cles = {for (var i = 0; i < 400; i++) GuestProfile.cleAccord('château n°${i}__domaine ${i % 7}__${1990 + i % 35}__red')};
    expect(cles, hasLength(400));
  });
}
