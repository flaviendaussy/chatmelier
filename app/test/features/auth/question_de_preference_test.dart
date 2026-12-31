import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/auth/domain/v3/modele_palais_v3.dart';
import 'package:chatmelier/features/auth/domain/v3/question_de_preference.dart';
import 'package:chatmelier/features/cellar/domain/wine.dart';
import 'package:chatmelier/features/journal/domain/tasting_entry.dart';
import 'package:flutter_test/flutter_test.dart';

final _ceSoir = DateTime(2026, 12, 31, 22);

Wine _vin(String nom, String appellation, String region, String cepage, [String type = 'red']) => Wine(
    id: nom, name: nom, appellation: appellation, region: region, country: 'France', type: type, vintage: 2019,
    grapes: [Grape(name: cepage)]);

final _madiran = _vin('Madiran', 'Madiran', 'Sud-Ouest', 'Tannat');
final _fleurie = _vin('Fleurie', 'Fleurie', 'Beaujolais', 'Gamay');
final _pauillac = _vin('Pauillac', 'Pauillac', 'Bordeaux', 'Cabernet Sauvignon');
final _chablis = _vin('Chablis', 'Chablis', 'Bourgogne', 'Chardonnay', 'white');

TastingEntry _note(Wine v, double note, {Duration ilYA = const Duration(days: 5), String? id}) => TastingEntry(
    id: id ?? 'd-${v.name}', wineId: v.id, wineName: v.name, appellation: v.appellation, region: v.region, country: v.country,
    wineType: v.type, vintage: v.vintage, grapes: v.grapes, rating: note, consumedAt: _ceSoir.subtract(ilYA));

QuestionDePreference? _question(List<TastingEntry> journal, {double note = 7.5, Set<String> deja = const {}, Wine? vin}) =>
    QuestionDePreference.trouver(vin: vin ?? _madiran, note: note, journal: journal, dejaDemandees: deja, idDegustation: 'en-cours', maintenant: _ceSoir);

void main() {
  test('deux rouges différents, notés presque pareil : la question se pose', () {
    expect(_question([_note(_fleurie, 7)])?.autre.wineName, 'Fleurie');
  });

  test('rien à demander quand la réponse n\'apprendrait rien', () {
    expect(_question([]), isNull, reason: 'premier vin');
    expect(_question([_note(_fleurie, 5)]), isNull, reason: 'les notes ont déjà répondu');
    expect(_question([_note(_chablis, 7.5)]), isNull, reason: 'un blanc et un rouge');
    expect(_question([_note(_fleurie, 7, ilYA: const Duration(days: 90))]), isNull, reason: 'trop loin pour s\'en souvenir');
    expect(_question([_note(_madiran, 7)]), isNull, reason: 'le même vin');
    expect(_question([_note(_fleurie, 7, id: 'en-cours')]), isNull, reason: 'la dégustation en cours');
    expect(_question([for (var i = 0; i < 13; i++) _note(_fleurie, 7, id: 'n$i')]), isNull, reason: 'assez de notes dans cette couleur');
  });

  test('la même paire ne se redemande pas, dans un sens ni dans l\'autre', () {
    final cle = _question([_note(_fleurie, 7)])!.cle;
    expect(_question([_note(_fleurie, 7)], deja: {cle}), isNull);
    expect(_question([_note(_madiran, 7)], vin: _fleurie, deja: {cle}), isNull);
  });

  test('le vin de la même soirée passe devant', () {
    final q = _question([
      _note(_fleurie, 7),
      _note(_vin('Rioja', 'Rioja', 'Rioja', 'Tempranillo'), 7.5, ilYA: const Duration(hours: 1)),
    ]);
    // S'il ressemble trop au vin du soir, il ne passe pas : la question reste sur le Fleurie.
    expect(q, isNotNull);
    final memeSoir = _question([_note(_pauillac, 7), _note(_fleurie, 7.5, ilYA: const Duration(hours: 1), id: 'soir')]);
    expect(memeSoir?.autre.id, 'soir');
  });

  test('la réponse porte le palais vers le vin choisi, sans rien envoyer du vin', () {
    final journal = [_note(_fleurie, 7.5), _note(_madiran, 7.5, ilYA: Duration.zero)];
    final q = _question([journal.first])!;
    double ecart(bool prefereLeMadiran) {
      final r = q.reponse(prefereCeVin: prefereLeMadiran, quand: _ceSoir);
      expect(r.context, 'soiree_prefere');
      final m = ModelePalaisV3.entrainer(
          profil: const TasteProfile(id: 'moi', name: 'Moi', isPrimary: true), journal: journal, comparaisons: [r], maintenant: _ceSoir);
      return m.evaluerWine(_madiran)!.score - m.evaluerWine(_fleurie)!.score;
    }

    expect(ecart(true), greaterThan(ecart(false) + 2));
  });
}
