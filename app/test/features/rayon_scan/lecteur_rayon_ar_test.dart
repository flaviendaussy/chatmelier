import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:ui' as ui;

import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/agencement_rayon.dart';
import 'package:chatmelier/features/rayon_scan/domain/lecteur_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/photo_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/prix_de_rail.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/shared/services/accord_ia.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart' show LimiteIaAtteinte;
import 'package:chatmelier/shared/utils/message_derreur.dart' show ErreurDite;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/rayon_synthetique.dart' show VinDuFauxRayon;
import '../../helpers/rayon_vivant.dart';

const _v = RayonVivant.vin;

/// Trois étagères d'un supermarché : des noms que tout le monde connaît, d'autres que personne ne connaît.
List<List<({List<String> etiquette, List<String> rail, int facings})>> _etageres() => [
      [
        _v(['TRIVENTO', 'RESERVE', 'MALBEC'], prix: '£8.50', facings: 2),
        _v(['CATENA', 'HIGH MOUNTAIN VINES'], prix: '£13.00'),
        _v(['CAMPO VIEJO', 'RIOJA', 'TEMPRANILLO'], prix: '£9.00', facings: 2),
        _v(['BAROSSA INK', 'SHIRAZ'], prix: '£11.50'),
      ],
      [
        _v(['CASILLERO', 'DEL DIABLO', 'MERLOT'], prix: '£7.25', facings: 2),
        _v(['ROUVIERE', 'BANDOL', '2019'], prix: '£24.00'),
        _v(['PORTA SEIS', 'LISBOA'], prix: '£10.00', facings: 2),
      ],
      [
        _v(['PESQUIE', 'VENTOUX', 'TERRASSES'], prix: '£12.00', facings: 2),
        _v(['TELEGRAPHE', 'CHATEAUNEUF DU PAPE'], prix: '£52.00'),
        _v(['GUIGAL', 'COTES DU RHONE', '2020'], prix: '£12.50', facings: 2),
      ],
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RayonVivant rayon;
  late LecteurRayonAr lecteur;
  late Directory dossier;
  final arrets = <Object>[];
  final appris = <BouteilleEnRayon>[];
  final evenements = <(String, Map<String, Object?>)>[];

  void preparer([RayonVivant? r, Duration patience = const Duration(seconds: 4), bool unMorceauALaFois = false]) {
    rayon = r ?? RayonVivant(_etageres());
    arrets.clear();
    appris.clear();
    evenements.clear();
    lecteur = LecteurRayonAr(
      tracker: rayon.tracker,
      moyens: rayon.moyens,
      maintenant: () => rayon.heure,
      dossier: dossier,
      surArret: arrets.add,
      surPhotoLue: appris.addAll,
      surDevise: rayon.tracker.appliquerDeviseManquante,
      attentesReseauMs: const [200, 400],
      patienceTexte: patience,
      unMorceauALaFois: unMorceauALaFois,
    )..surEvenement = (quoi, details, {jpeg, fichier}) => evenements.add((quoi, details));
    rayon.viser();
  }

  /// Le même, avec un autre lecteur de texte.
  LecteurRayonAr lecteurAvec(
    Future<List<LigneOcrAr>> Function(String, ui.Rect) lireTuile, {
    required Future<List<EtiquetteVue>> Function(List<LigneOcrAr>, PhotoRayonAr) ranger,
  }) {
    lecteur.dispose();
    final m = rayon.moyens;
    return LecteurRayonAr(
      tracker: rayon.tracker,
      moyens: MoyensDeLecture(
        photographier: m.photographier,
        imageDuViseur: m.imageDuViseur,
        lireTuile: lireTuile,
        ranger: (lignes, photo, _) async => (etiquettes: await ranger(lignes, photo), sens: null),
        reconnaitre: m.reconnaitre,
        reconnaitreSansReseau: m.reconnaitreSansReseau,
        corriger: m.corriger,
        enrichir: m.enrichir,
        lireTextes: m.lireTextes,
        lireImage: m.lireImage,
        taille: m.taille,
        ouvrir: m.ouvrir,
      ),
      maintenant: () => rayon.heure,
      dossier: dossier,
    );
  }

  void toutesJustes() {
    for (final b in rayon.bulles) {
      expect(b.affiche, b.vrai, reason: 'la bulle « ${b.affiche} » est posée sur « ${b.vrai} »');
    }
  }

  Set<String> noms() => {for (final b in rayon.bulles) b.affiche};

  setUp(() => dossier = Directory.systemTemp.createTempSync('lecteur_ar_'));
  tearDown(() {
    lecteur.dispose();
    if (dossier.existsSync()) dossier.deleteSync(recursive: true);
  });

  group('Une photo, puis tout le rayon', () {
    test('chaque bulle est sur sa bouteille, avec son prix', () async {
      preparer();
      expect(await lecteur.photographier(), isTrue);
      await rayon.laisserLire(lecteur);

      expect(rayon.photos, 1);
      expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE']));
      toutesJustes();
      final prix = {for (final a in rayon.tracker.ancres) a.bouteille.vin.producer: a.bouteille.vin.bottlePrice};
      expect(prix['Catena'], 13.0);
      expect(prix['Rouviere'], 24.0);
      expect(prix['Telegraphe'], 52.0);
      // « Catena » seul ne nomme personne à coup sûr : celle-là passe par l'image, les autres par leur texte.
      expect(rayon.planchesDemandees.fold(0, (a, b) => a + b), lessThanOrEqualTo(2), reason: '${rayon.textesDemandes}');
      expect(rayon.textesDemandes.expand((t) => t).length, lessThanOrEqualTo(10));
      expect(rayon.tracker.zoneCentraleDejaCouverte(), isTrue);
    });

    test('un prix au symbole mal lu est dans la devise du rayon', () async {
      preparer(RayonVivant([
        [
          _v(['CATENA', 'HIGH MOUNTAIN VINES'], prix: '£13.00'),
          _v(['ROUVIERE', 'BANDOL', '2019'], prix: 'E24.00'),
          _v(['PORTA SEIS', 'LISBOA'], prix: '10.00'),
        ],
      ]));
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final vins = {for (final a in rayon.tracker.ancres) a.bouteille.vin.producer: a.bouteille.vin};
      expect(vins['Rouviere']?.bottlePrice, 24.0);
      expect({for (final v in vins.values) v.devise}, {'GBP'});
    });

    test('une rangée du même vin fait une bulle, et dit combien il y en a', () async {
      preparer();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final rioja = rayon.tracker.ancres.where((a) => a.bouteille.vin.producer == 'Campo Viejo');
      expect(rioja, hasLength(1));
      expect(rioja.single.bouteille.nbFacings, 2);
    });

    test('ce que le téléphone connaît ne part pas à l’IA', () async {
      preparer(RayonVivant(_etageres())..connus = {'CATENA', 'CAMPO VIEJO', 'ROUVIERE'});
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final demandes = rayon.textesDemandes.expand((t) => t).toList();
      expect(demandes.where((t) => t.startsWith('CATENA') || t.startsWith('ROUVIERE')), isEmpty);
      expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE']));
      toutesJustes();
    });

    test('ce que le texte ne suffit pas à nommer est lu sur l’image, et posé au bon endroit', () async {
      preparer(RayonVivant(_etageres())..lisiblesParTexte = {'CATENA', 'GUIGAL'});
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.planchesDemandees, isNotEmpty);
      expect(rayon.planchesDemandees.every((n) => n <= 8), isTrue, reason: '${rayon.planchesDemandees}');
      expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE', 'PORTA SEIS']));
      toutesJustes();
    });

    test('beaucoup d’étiquettes : ce que les deux demandes de texte ont laissé tient sur une seule planche', () async {
      const vins = {
        'TRIVENTO': 'WHITE ORCHID', 'CATENA': 'HIGH MOUNTAIN', 'CAMPO VIEJO': 'GARNACHA', 'BAROSSA INK': 'SHIRAZ', //
        'CASILLERO': 'DEL DIABLO', 'ROUVIERE': 'MOULIN DES COSTES', 'PORTA SEIS': 'LISBOA', 'PESQUIE': 'TERRASSES',
        'TELEGRAPHE': 'VIEUX MAS', 'GUIGAL': 'SAINT PIERRE', 'KANONKOP': 'KADETTE PINOTAGE', 'PENFOLDS': 'KOONUNGA HILL',
        'RUFFINO': 'RISERVA DUCALE', 'MIRAVAL': 'STUDIO', 'TRIMBACH': 'RIBEAUPIERRE',
      };
      final noms = vins.keys.toList();
      final muets = {'CATENA', 'ROUVIERE', 'KANONKOP', 'MIRAVAL'};
      preparer(RayonVivant([
        for (var e = 0; e < 3; e++)
          [for (final (i, n) in noms.skip(e * 5).take(5).indexed) _v([n, vins[n]!], prix: '£${9 + i}.00')],
      ])
        ..lisiblesParTexte = noms.toSet().difference(muets));
      // La deuxième réponse arrive un peu après la première.
      var n = 0;
      rayon.avantReponse = (voie) async {
        if (voie == 'texte' && n++ == 1) {
          for (var t = 0; t < 400; t += 66) {
            rayon.viser(66);
            await Future<void>.delayed(const Duration(milliseconds: 3));
          }
        }
      };
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.textesDemandes, hasLength(2));
      expect(rayon.planchesDemandees, hasLength(1));
      expect(rayon.planchesDemandees.single, greaterThanOrEqualTo(muets.length));
      expect({for (final a in rayon.tracker.ancres) a.bouteille.vin.producer.toUpperCase()}, noms.toSet());
      toutesJustes();
    });

    test('le centre de l’écran passe avant les bords', () async {
      preparer(RayonVivant(_etageres(), largeur: 3072, hauteur: 4096)..connus = {'CATENA'});
      final ordre = <double>[];
      rayon.dureeTexte = (t) {
        ordre.add(double.parse((t.center - const ui.Offset(0.5, 0.5)).distance.toStringAsFixed(4)));
        return const Duration(milliseconds: 10);
      };
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(ordre.length, 12);
      expect(ordre, orderedEquals([...ordre]..sort()));
      toutesJustes();
    });

    test('ce que l’IA a appris est retenu, pas ce que le téléphone savait déjà', () async {
      preparer(RayonVivant(_etageres())..connus = {'CATENA'});
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final sus = {for (final b in appris) b.vin.producer};
      expect(sus, contains('Rouviere'));
      expect(sus, isNot(contains('Catena')));
    });
  });

  group('Pendant que la photo se lit encore', () {
    test('les morceaux arrivent dans n’importe quel ordre : les mêmes bulles, et jamais deux demandes pour une bouteille',
        () async {
      for (final graine in [1, 2, 3, 4]) {
        final alea = Random(graine);
        preparer(RayonVivant(_etageres(), largeur: 3072, hauteur: 4096)
          ..dureeTexte = (_) => Duration(milliseconds: 5 + alea.nextInt(60)));
        // Un téléphone lent range le rayon en un quart de seconde.
        lecteur = lecteurAvec(rayon.moyens.lireTuile, ranger: (lignes, photo) async {
          final vues = AgencementRayon.ranger(lignes, photo);
          await Future<void>.delayed(Duration(milliseconds: alea.nextInt(250)));
          return vues;
        });
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
        final demandes = rayon.textesDemandes.expand((t) => t).toList();
        for (final v in _etageres().expand((e) => e)) {
          expect(demandes.where((t) => t.startsWith(v.etiquette.first)).length, lessThanOrEqualTo(1),
              reason: '$graine : ${v.etiquette.first} parmi $demandes');
        }
        expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE', 'PORTA SEIS']), reason: '$graine');
        final prix = {for (final a in rayon.tracker.ancres) a.bouteille.vin.producer: a.bouteille.vin.bottlePrice};
        expect((prix['Catena'], prix['Rouviere'], prix['Telegraphe']), (13.0, 24.0, 52.0), reason: '$graine');
        toutesJustes();
        lecteur.dispose();
      }
      preparer();
    });

    test('un autre prix, une fois tout lu : la bulle le prend', () async {
      final r = RayonVivant(_etageres());
      preparer(r);
      final vrai = rayon.moyens.lireTuile;
      // Le premier morceau a mal lu les prix ; les suivants, non.
      var n = 0;
      lecteur = lecteurAvec((chemin, t) async {
        final lignes = await vrai(chemin, t);
        if (n++ > 0) await Future<void>.delayed(const Duration(milliseconds: 250));
        return lignes;
      }, ranger: (lignes, photo) async {
        final vues = AgencementRayon.ranger(lignes, photo);
        final complet = lignes.where((l) => l.texte.startsWith('£')).length >= 12;
        return [
          for (final v in vues)
            complet || v.prix?.prix == null
                ? v
                : EtiquetteVue(
                    cadre: v.cadre,
                    lignes: v.lignes,
                    bouteille: v.bouteille,
                    cadrePrix: v.cadrePrix,
                    lignesPrix: v.lignesPrix,
                    prix: const PrixDuRail(prix: 99, devise: 'GBP'),
                    places: v.places,
                  ),
        ];
      });
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final prix = {for (final a in rayon.tracker.ancres) a.bouteille.vin.producer: a.bouteille.vin.bottlePrice};
      expect(prix['Rouviere'], 24.0);
      expect(prix['Telegraphe'], 52.0);
      expect(prix.values, isNot(contains(99.0)));
    });

    test('une étiquette dont une ligne déborde sur la voisine ne lui prend pas sa bulle', () async {
      preparer(RayonVivant([
        [
          _v(['GUIGAL', 'COTES', 'DU', 'RHONE'], prix: '£12.45'),
          _v(['DROUHIN', 'POUILLY', 'VINZELLES'], prix: '£28.50'),
          _v(['JADOT', 'MACON', 'VILLAGES'], prix: '£14.00'),
          _v(['ANTINORI', 'PEPPOLI', 'CHIANTI'], prix: '£16.00'),
        ],
      ]));
      lecteur = lecteurAvec(rayon.moyens.lireTuile, ranger: (lignes, photo) async {
        final vues = AgencementRayon.ranger(lignes, photo);
        final d = vues.where((v) => v.texte.startsWith('DROUHIN')).firstOrNull;
        final j = vues.where((v) => v.texte.startsWith('JADOT')).firstOrNull;
        if (d == null || j == null) return vues;
        return [
          EtiquetteVue(
            cadre: d.cadre.expandToInclude(j.cadre),
            lignes: d.lignes,
            bouteille: d.bouteille,
            cadrePrix: d.cadrePrix,
            lignesPrix: d.lignesPrix,
            prix: d.prix,
            places: d.places,
          ),
          for (final v in vues)
            if (v != d) v,
        ];
      });
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect({for (final a in rayon.tracker.ancres) a.bouteille.vin.producer}, {'Guigal', 'Drouhin', 'Jadot', 'Antinori'});
    });

    test('une fiche prise pour une étiquette s’efface, avec sa marque, et sans laisser de demande en route', () async {
      preparer(RayonVivant(_etageres(), largeur: 3072, hauteur: 4096));
      final morceaux = const PhotoRayonAr(id: 0, largeur: 3072, hauteur: 4096).tuiles().length;
      // Entre deux étagères, là où il n'y a pas de bouteille.
      const fiche = EtiquetteVue(
        cadre: ui.Rect.fromLTRB(0.45, 0.61, 0.53, 0.63),
        bouteille: ui.Rect.fromLTRB(0.45, 0.46, 0.53, 0.66),
        lignes: [LigneOcrAr(texte: 'Maison Lutrand Chardonnay', ymin: 0.61, xmin: 0.45, ymax: 0.63, xmax: 0.53)],
        places: [ui.Offset(0.49, 0.62)],
      );
      final porte = Completer<void>();
      rayon.avantReponse = (_) => rayon.textesDemandes.last.contains(fiche.texte) ? porte.future : null;
      var lus = 0, tous = 0;
      lecteur = lecteurAvec(
        (chemin, t) async {
          final dernier = ++tous == morceaux;
          final lignes = await rayon.moyens.lireTuile(chemin, t);
          if (dernier) await Future<void>.delayed(const Duration(milliseconds: 900));
          lus++;
          return lignes;
        },
        ranger: (lignes, photo) async => [...AgencementRayon.ranger(lignes, photo), if (lus < morceaux) fiche],
      );
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 3000);
      porte.complete();
      await rayon.laisserLire(lecteur);
      final photo = lecteur.photoDe(1)!;
      expect(rayon.textesDemandes.expand((t) => t), contains(fiche.texte), reason: 'elle était partie à l’IA');
      expect(rayon.tracker.marqueA(1, photo.versVue(const ui.Offset(0.49, 0.62)), 0.1), isNull);
      expect(lecteur.lit, isFalse, reason: 'aucune réponse attendue pour rien');
      toutesJustes();
    });
  });

  group('Un premier coup d’œil, avant les détails', () {
    /// Une vraie photo : assez fine pour être regardée deux fois. [cm] : ce qu'elle couvre.
    RayonVivant grand(List<List<VinDuFauxRayon>> etageres, {double cm = 100}) =>
        RayonVivant(etageres, largeur: 3072, hauteur: 4096, largeurCm: cm)..survolPerdSous = 20;
    late int morceaux;
    void compter() {
      morceaux = 0;
      final avant = rayon.dureeTexte;
      rayon.dureeTexte = (t) {
        morceaux++;
        return avant(t);
      };
    }

    Map<String, Object?> lue([int n = 0]) => [for (final (q, d) in evenements) if (q == 'lue') d][n];

    test('de près, il suffit presque : trois morceaux relus au plus, et tout est juste', () async {
      preparer(grand(_etageres()));
      compter();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.survols, 2);
      expect(morceaux - rayon.survols, lessThanOrEqualTo(3));
      expect(lue()['dePres'], isTrue);
      expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE']));
      toutesJustes();
      final prix = {for (final a in rayon.tracker.ancres) a.bouteille.vin.producer: a.bouteille.vin.bottlePrice};
      expect((prix['Catena'], prix['Rouviere'], prix['Telegraphe']), (13.0, 24.0, 52.0));
    });

    test('les étiquettes entières du premier morceau n’attendent pas le second', () async {
      preparer(grand(_etageres()));
      rayon.connus = {for (final e in rayon.etageres) for (final v in e) v.etiquette.first};
      var n = 0;
      rayon.dureeTexte = (_) => Duration(milliseconds: ++n == 2 ? 1200 : 5);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 600);
      expect(n, 2, reason: 'le second morceau n’est pas encore lu');
      final tot = noms();
      expect(tot, isNotEmpty);
      toutesJustes();
      await rayon.laisserLire(lecteur);
      expect(noms(), containsAll({...tot, 'CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE'}));
      toutesJustes();
    });

    test('un téléphone qui ne lit qu’un morceau à la fois : aucun détail ne part d’avance', () async {
      for (final un in [false, true]) {
        preparer(grand(_etageres(), cm: 170), const Duration(seconds: 4), un);
        final depuis = Stopwatch()..start();
        var fin = 0, enAvance = 0;
        rayon.dureeTexte = (t) {
          // Un morceau de détail ne couvre que la moitié de la photo.
          if (t.width < 0.6 && depuis.elapsedMilliseconds < fin) enAvance++;
          fin = depuis.elapsedMilliseconds + 15;
          return const Duration(milliseconds: 15);
        };
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
        expect(enAvance, un ? 0 : greaterThan(3));
        toutesJustes();
      }
    });

    test('une bouteille dont on n’a lu qu’un mot est relue de près ; un vin déjà su ne l’est plus', () async {
      // Le premier coup d'œil n'y voit que la première ligne de chaque étiquette.
      preparer(grand([
        [_v(['CATENA', 'HIGH MOUNTAIN VINES'], prix: '£13.00', facings: 3), _v(['ROUVIERE', 'BANDOL'], prix: '£24.00', facings: 3)],
        [_v(['GAJA', 'CA MARCANDA'], facings: 5), _v(['HUGEL', 'GENTIL ALSACE'], facings: 5)],
      ])
        ..survolPerdSous = 24);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(noms(), containsAll(['CATENA', 'ROUVIERE', 'GAJA', 'HUGEL']));
      toutesJustes();

      // La même vue, deux fois de plus : ceux qui n'ont pas de prix ne sont pas relus sans fin.
      compter();
      for (var i = 0; i < 4; i++) {
        rayon.viser(1500);
        await lecteur.photographier(manuelle: true);
        await rayon.laisserLire(lecteur);
      }
      final avant = morceaux;
      rayon.viser(1500);
      await lecteur.photographier(manuelle: true);
      await rayon.laisserLire(lecteur);
      expect(morceaux - avant, 2, reason: 'le premier coup d’œil, et rien de plus');
    });

    test('de loin, tout est relu ; la photo suivante ne perd pas de temps à un premier coup d’œil', () async {
      preparer(grand(_etageres(), cm: 170));
      compter();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(lue()['dePres'], isFalse);
      expect(rayon.survols, 2);
      expect(morceaux - rayon.survols, greaterThan(6));
      toutesJustes();

      rayon.glisser(40);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.survols, 2);
      toutesJustes();
    });

    test('un mot que le bord d’un morceau coupe ne remplace pas le mot entier', () async {
      // « PENFOLDS » est à cheval sur le bord d'un morceau : relu, il n'en reste que « PENF ».
      preparer(grand([
        [_v(['GAJA', 'CA MARCANDA'], prix: '£43.99', facings: 2), _v(['PENFOLDS', 'KOONUNGA HILL'], facings: 2), _v(['MIRAVAL', 'STUDIO ROSE'], facings: 2)],
        [_v(['HUGEL', 'GENTIL ALSACE'], facings: 3), _v(['LAROCHE', 'CHABLIS PREMIER CRU'], facings: 3), _v(['ANTINORI', 'PEPPOLI CHIANTI'], facings: 3)],
        [_v(['BROCARD', 'CHABLIS SAINTE CLAIRE']), _v(['GUIGAL', 'COTES DU RHONE']), _v(['CATENA', 'HIGH MOUNTAIN VINES'])],
      ]));
      for (var glisse = 0; glisse < 40; glisse += 5) {
        rayon.glisser(glisse);
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
      }
      toutesJustes();
      final debuts = [for (final e in rayon.etageres) for (final v in e) v.etiquette.first];
      for (final t in rayon.textesDemandes.expand((t) => t)) {
        expect(debuts.any(t.startsWith), isTrue, reason: '« $t » n’est le début d’aucune étiquette entière');
      }
    });

    test('trop lent même pour cela : l’IA regarde la photo sans l’attendre', () async {
      preparer(grand(_etageres()), const Duration(milliseconds: 100));
      rayon.dureeTexte = (_) => const Duration(milliseconds: 900);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.planchesDemandees, isNotEmpty);
      expect(noms(), isNotEmpty);
      toutesJustes();
    });
  });

  group('Un rayon où le texte ne nomme presque personne', () {
    test('les photos suivantes partent tout de suite en images', () async {
      const maisons = [
        'TRIVENTO', 'CATENA', 'CAMPO VIEJO', 'BAROSSA INK', 'GAJA', 'MIRAVAL', 'HUGEL', 'PALACIOS', 'LAROCHE', 'ANTINORI',
        'CASILLERO', 'ROUVIERE', 'PORTA SEIS', 'PENFOLDS', 'JADOT', 'DROUHIN', 'RUFFINO', 'TRIMBACH', 'OVERNOY', 'MARQUES',
      ];
      preparer(RayonVivant([
        [for (final (i, m) in maisons.indexed) _v([m, 'VENTOUX', 'TERRASSES'], prix: '£${8 + i}.50')],
      ]));
      rayon.lisiblesParTexte = {};
      for (final ou in [0, 25]) {
        rayon.glisser(ou);
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
      }
      final textes = rayon.textesDemandes.expand((t) => t).length;
      expect(textes, greaterThanOrEqualTo(10));
      final images = rayon.planchesDemandees.length;
      rayon.glisser(65);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.planchesDemandees.length, greaterThan(images));
      expect(rayon.textesDemandes.expand((t) => t).length, textes);
      toutesJustes();
    });
  });

  group('Le nom que le magasin a imprimé', () {
    List<List<VinDuFauxRayon>> sansMaison() => [
          [
            _v(['PORTA SEIS', 'LISBOA'], prix: '£10.00', facings: 3),
            _v(['CORTE AURELIO', 'NERO D AVOLA'], rail: ["Nero d'Avola Sicilia"], prix: '£5.99', facings: 2),
            _v(['ROUVIERE', 'BANDOL', '2019'], prix: '£24.00'),
          ],
        ];

    test('donne une bulle sans attendre l’IA, qui la complète ensuite', () async {
      preparer(RayonVivant(sansMaison()));
      final reponse = Completer<void>();
      rayon.avantReponse = (_) => reponse.future;
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1500);
      final avant = rayon.tracker.ancres.single.bouteille.vin;
      expect((avant.name, avant.producer, avant.bottlePrice), ("Nero d'Avola Sicilia", '', 5.99));

      reponse.complete();
      await rayon.laisserLire(lecteur);
      expect(noms(), {'PORTA SEIS', 'CORTE AURELIO', 'ROUVIERE'});
      toutesJustes();
    });

    test('reste quand il n’y a pas de réseau, et ne se retient pas', () async {
      preparer(RayonVivant(sansMaison()));
      rayon.avantReponse = (_) => throw const SocketException('hors ligne');
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 3000);
      expect(rayon.tracker.ancres.map((a) => a.bouteille.vin.name), contains("Nero d'Avola Sicilia"));
      expect(appris, isEmpty);
    });
  });

  group('Les demandes', () {
    test('une image qui n’en finit pas n’arrête pas les textes', () async {
      // Ceux que le texte suffit à nommer ; les quatre autres attendent une image.
      const parTexte = {'Trivento', 'Catena', 'Porta Seis', 'Pesquie', 'Guigal', 'Telegraphe'};
      preparer(RayonVivant(_etageres(), largeur: 3072, hauteur: 4096)
        ..lisiblesParTexte = {for (final n in parTexte) n.toUpperCase()}
        ..dureeTexte = (t) => Duration(milliseconds: t.top > 0.4 ? 900 : 10));
      Set<String> poses() => {for (final a in rayon.tracker.ancres) a.bouteille.vin.producer};
      final images = Completer<void>();
      rayon.avantReponse = (voie) => voie == 'image' ? images.future : null;
      await lecteur.photographier();
      for (var i = 0; i < 400 && poses().length < parTexte.length; i++) {
        rayon.viser(66);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(evenements.where((e) => e.$1 == 'demande' && e.$2['voie'] == 'image'), isNotEmpty);
      expect(poses(), parTexte);
      images.complete();
      await rayon.laisserLire(lecteur);
      expect(poses(), containsAll(['Campo Viejo', 'Casillero', 'Rouviere', 'Barossa Ink']));
      toutesJustes();
    });
  });

  group('Un prix qu’on n’a pas lu en entier', () {
    List<List<({List<String> etiquette, List<String> rail, int facings})>> rayonFlou() => [
          [
            _v(['CATENA', 'HIGH MOUNTAIN VINES'], prix: '£13.00'),
            _v(['ROUVIERE', 'BANDOL', '2019']),
            _v(['PORTA SEIS', 'LISBOA'], prix: '£10.00'),
          ],
        ];

    test('celui que l’IA devine reste approché, celui du téléphone est sûr', () async {
      preparer(RayonVivant(rayonFlou())..prixDeLIa = 23.7);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final b = {for (final a in rayon.tracker.ancres) a.bouteille.vin.producer: a.bouteille};
      expect(b['Rouviere']!.prixAffiche, '~£24');
      expect(b['Rouviere']!.prixSur, isNull);
      expect(b['Porta Seis']!.prixAffiche, '£10');
      expect(b['Porta Seis']!.prixSur, 10.0);
    });
  });

  group('Jamais un nom que l’étiquette contredit', () {
    test('l’IA qui prend une bouteille pour une autre n’est pas crue', () async {
      preparer(RayonVivant(_etageres())
        ..lisiblesParTexte = {}
        ..confusions = {'ROUVIERE': 'TELEGRAPHE', 'CATENA': 'GUIGAL'});
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      toutesJustes();
      expect(noms(), isNot(contains('ROUVIERE')));
      expect(evenements.where((e) => e.$1 == 'reponse').map((e) => e.$2['ecartees'] as int? ?? 0).fold(0, (a, b) => a + b),
          greaterThan(0));
    });

    test('l’étiquette restée sans réponse garde une marque creuse, et n’est pas redemandée au même endroit', () async {
      preparer(RayonVivant(_etageres())
        ..lisiblesParTexte = {}
        ..confusions = {'ROUVIERE': 'TELEGRAPHE'});
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.tracker.masques.where((m) => !m.enLecture), isNotEmpty);
      final n = rayon.planchesDemandees.length;
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.planchesDemandees.length, n);
    });
  });

  group('Le long du rayon', () {
    test('on glisse, on relit : les anciennes bulles tiennent, seules les nouvelles bouteilles sont demandées', () async {
      final r = RayonVivant(_etageres());
      preparer(r);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final avant = r.textesDemandes.expand((t) => t).toList();
      final connues = noms();

      rayon.glisser(24);
      toutesJustes();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      toutesJustes();
      final apres = r.textesDemandes.expand((t) => t).skip(avant.length).toList();
      for (final n in connues) {
        expect(apres.where((t) => t.startsWith(n)), isEmpty, reason: '« $n » a été redemandé');
      }
    });

    test('la main part avant la réponse : la bulle se pose quand même sur sa bouteille', () async {
      preparer();
      final porte = Completer<void>();
      rayon.avantReponse = (_) => porte.future;
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1500);
      expect(rayon.bulles, isEmpty);
      expect(rayon.tracker.masques.where((m) => m.enLecture), isNotEmpty, reason: 'on voit ce qui est en train d’être lu');
      rayon.glisser(15);
      porte.complete();
      await rayon.laisserLire(lecteur);
      expect(rayon.bulles, isNotEmpty);
      toutesJustes();
    });

    test('le même vin, plus loin dans le rayon, ne coûte pas une demande de plus', () async {
      final e = _etageres();
      e[2].add(_v(['ROUVIERE', 'BANDOL', '2021'], prix: '£26.00'));
      preparer(RayonVivant(e));
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      rayon.glisser(18);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final demandes = rayon.textesDemandes.expand((t) => t).where((t) => t.startsWith('ROUVIERE'));
      expect(demandes.length, lessThanOrEqualTo(2));
      toutesJustes();
      final prix = {
        for (final a in rayon.tracker.ancres)
          if (a.bouteille.vin.producer == 'Rouviere') a.bouteille.vin.bottlePrice,
      };
      expect(prix, {24.0, 26.0}, reason: 'chacune a son prix');
    });
  });

  test('un nom court, lu morceau par morceau : une rangée du même vin n’a qu’une bulle', () async {
    for (final glisse in [0, 20, 35]) {
      preparer(RayonVivant([
        [
          _v(['TRIVENTO', 'RESERVE', 'MALBEC'], prix: '£8.50'),
          _v(['PALACIOS', 'LA', 'MONTESA'], prix: '£19.00', facings: 2),
          _v(['ANTINORI', 'PEPPOLI', 'CHIANTI'], prix: '£16.00', facings: 2),
        ],
        [
          _v(['CASILLERO', 'DEL', 'DIABLO', 'MERLOT'], prix: '£7.25'),
          _v(['CHAPOUTIER', 'BILA', 'HAUT'], prix: '£11.00', facings: 2),
          _v(['DROUHIN', 'POUILLY', 'VINZELLES'], prix: '£28.50'),
          _v(['KANONKOP', 'KADETTE', 'PINOTAGE'], prix: '£13.00'),
          _v(['GAJA', 'CA', 'MARCANDA'], prix: '£30.00', facings: 3),
        ],
      ], largeur: 3072, hauteur: 4096)
        ..glisse = glisse
        ..dureeTexte = (t) => Duration(milliseconds: 10 + (t.left * 70 + t.top * 30).round()));
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      final noms = [for (final a in rayon.tracker.ancres) a.bouteille.vin.producer]..sort();
      expect(noms, noms.toSet().toList(), reason: 'glissé de $glisse');
      toutesJustes();
    }
  });

  test('une bouteille de la rangée mal lue, et que personne ne sait nommer : la rangée n’a qu’une bulle', () async {
    preparer(RayonVivant([
      [
        _v(['GUIGAL', 'COTES', 'DU', 'RHONE'], prix: '£12.45'),
        _v(['DROUHIN', 'POUILLY', 'VINZELLES'], prix: '£28.50'),
        _v(['DRQVHJN', 'PXVILZY', 'VJNZFLLFS']),
        _v(['DROUHIN', 'POUILLY', 'VINZELLES']),
        _v(['ANTINORI', 'PEPPOLI', 'CHIANTI'], prix: '£16.00'),
      ],
    ]));
    rayon.confusions = {'DRQVHJN': 'GUIGAL'};
    rayon.lisiblesParTexte = {'GUIGAL', 'DROUHIN', 'ANTINORI'};
    await lecteur.photographier();
    await rayon.laisserLire(lecteur);
    expect([for (final a in rayon.tracker.ancres) a.bouteille.vin.producer]..sort(), ['Antinori', 'Drouhin', 'Guigal']);
    toutesJustes();
  });

  group('Quand quelque chose manque', () {
    test('une photo qu’on ne retrouve pas dans le viseur ne pose aucune bulle ; à la deuxième, on lit le viseur', () async {
      preparer();
      rayon.photoFloue = true;
      for (var i = 0; i < 2; i++) {
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
        rayon.viser(1200);
        expect(rayon.bulles, isEmpty);
      }
      expect(rayon.photos, 2);
      expect(rayon.textesDemandes, isEmpty, reason: 'rien ne part pour une photo mal placée');
      rayon.photoFloue = false;
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.photos, 2);
      expect(rayon.imagesDuViseur, 1);
      expect(rayon.bulles, isNotEmpty);
      toutesJustes();
    });

    test('un départ raté ne condamne pas les photos : une vraie est retentée, et la Loupe y revient', () async {
      preparer();
      rayon.photoFloue = true;
      for (var i = 0; i < 2; i++) {
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
        rayon.viser(1200);
      }
      rayon.photoFloue = false;
      for (var i = 0; i < 7; i++) {
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
        rayon.viser(1200);
      }
      expect(rayon.imagesDuViseur, 4);
      expect(rayon.photos, 2 + 3, reason: 'la cinquième, puis toutes les suivantes');
      toutesJustes();
    });

    test('des photos ratées à la suite n’y changent rien, quand une autre a déjà été retrouvée', () async {
      preparer();
      // L'IA tarde : la première photo, déjà placée, n'est pas finie quand les suivantes ratent.
      final reponse = Completer<void>();
      rayon.avantReponse = (_) => reponse.future;
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1500);
      rayon.photoFloue = true;
      for (var i = 0; i < 3; i++) {
        rayon.viser(1200);
        await lecteur.photographier();
        await rayon.laisserLire(lecteur, ms: 1500);
      }
      rayon.photoFloue = false;
      reponse.complete();
      rayon.viser(1200);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect((rayon.photos, rayon.imagesDuViseur), (5, 0));
      expect(rayon.bulles, isNotEmpty);
      toutesJustes();
    });

    test('l’appareil photo en panne : l’image du viseur le remplace', () async {
      preparer(RayonVivant(_etageres())..appareilEnPanne = true);
      expect(await lecteur.photographier(), isTrue);
      await rayon.laisserLire(lecteur);
      expect(rayon.imagesDuViseur, 1);
      expect(rayon.bulles, isNotEmpty);
      toutesJustes();
    });

    test('sans réseau, l’application dit ce qu’elle sait seule, puis se rattrape', () async {
      preparer(RayonVivant(_etageres())..embarques = {'ROUVIERE'});
      var coupe = true;
      rayon.avantReponse = (_) {
        if (coupe) throw const SocketException('pas de réseau');
      };
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1500);
      expect(lecteur.sansReseau, isTrue);
      expect(lecteur.nbEnAttente, greaterThan(3));
      expect(noms(), {'ROUVIERE'});
      coupe = false;
      for (var i = 0; i < 60 && lecteur.sansReseau; i++) {
        rayon.viser(66);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await rayon.laisserLire(lecteur);
      expect(lecteur.sansReseau, isFalse);
      expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE']));
      expect(rayon.tracker.ancres.where((a) => a.bouteille.vin.producer == 'Rouviere'), hasLength(1));
      toutesJustes();
    });

    test('un nom de secours qui se trompe laisse sa place au bon, sans deuxième bulle', () async {
      preparer(RayonVivant(_etageres())..meprises = {'CATENA': 'BAROSSA INK'});
      var coupe = true;
      rayon.avantReponse = (_) {
        if (coupe) throw const SocketException('pas de réseau');
      };
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1500);
      expect([for (final a in rayon.tracker.ancres) a.bouteille.vin.producer], ['Barossa Ink']);
      coupe = false;
      for (var i = 0; i < 60 && lecteur.sansReseau; i++) {
        rayon.viser(66);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await rayon.laisserLire(lecteur);
      final tous = [for (final a in rayon.tracker.ancres) a.bouteille.vin.producer];
      expect(tous.where((p) => p == 'Catena'), hasLength(1));
      expect(tous.where((p) => p == 'Barossa Ink'), hasLength(1), reason: 'le vrai, à sa place');
      toutesJustes();
    });

    test('la limite du jour arrête l’IA, pas la Loupe', () async {
      preparer(RayonVivant(_etageres())
        ..connus = {'CATENA'}
        ..embarques = {'ROUVIERE'});
      rayon.avantReponse = (_) => throw const LimiteIaAtteinte(limite: 12);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(arrets, hasLength(1));
      expect(lecteur.arret, isA<LimiteIaAtteinte>());
      expect(noms(), {'CATENA', 'ROUVIERE'});
      toutesJustes();
      final n = rayon.textesDemandes.length;
      rayon.glisser(18);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.textesDemandes.length, n, reason: 'plus rien ne part');
      expect(arrets, hasLength(1), reason: 'on ne le dit qu’une fois');
    });

    test('sans accord pour l’IA, rien ne part et on le dit', () async {
      preparer();
      rayon.avantReponse = (_) => throw ErreurDite(AccordIa.refus);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(arrets, hasLength(1));
      expect(lecteur.sansReseau, isFalse);
    });

    test('une étiquette, ou une réponse, qui fait planter l’application ne coûte qu’elle', () async {
      preparer(RayonVivant(_etageres())
        ..imprevus = {'ROUVIERE'}
        ..reponsesImprevues = {'TELEGRAPHE'});
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'PORTA SEIS']));
      expect(noms().intersection({'ROUVIERE', 'TELEGRAPHE'}), isEmpty);
      toutesJustes();
      expect(rayon.tracker.masques.where((m) => !m.enLecture), hasLength(2), reason: 'on voit qu’il reste à lire');
      expect(lecteur.sansReseau, isFalse, reason: 'le réseau n’y est pour rien');
      final demandes = rayon.textesDemandes.expand((t) => t).toList();
      expect(demandes.toSet(), hasLength(demandes.length), reason: 'rien n’est redemandé : $demandes');
      expect((lecteur.pret, lecteur.lit), (true, false));
    });

    test('des photos entières qui font planter le rangement n’empêchent pas les suivantes', () async {
      preparer(RayonVivant(_etageres())..photosImprevues = {1, 2, 3});
      for (var i = 0; i < 3; i++) {
        expect(await lecteur.photographier(), isTrue);
        await rayon.laisserLire(lecteur);
        expect((lecteur.pret, lecteur.lit), (true, false), reason: 'photo ${i + 1}');
      }
      expect(rayon.bulles, isEmpty);
      expect(await lecteur.photographier(), isTrue);
      await rayon.laisserLire(lecteur);
      expect(noms(), containsAll(['CATENA', 'CAMPO VIEJO', 'ROUVIERE', 'TELEGRAPHE']));
      toutesJustes();
    });

    test('un téléphone qui ne sait pas lire : l’IA regarde la photo entière', () async {
      preparer();
      rayon.base.lignes.clear();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.planchesDemandees, hasLength(1));
      expect(rayon.bulles.length, greaterThan(5));
      toutesJustes();
    });

    test('un téléphone trop lent à lire : l’IA regarde la photo sans l’attendre', () async {
      preparer(null, const Duration(milliseconds: 60));
      rayon.dureeTexte = (_) => const Duration(minutes: 2);
      final t = Stopwatch()..start();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(t.elapsed.inMinutes, 0);
      expect(rayon.planchesDemandees, hasLength(1));
      expect(rayon.textesDemandes, isEmpty);
      expect(rayon.bulles.length, greaterThan(5));
      toutesJustes();
    });

    test('devant un mur, deux photos partent à l’IA, pas une de plus', () async {
      preparer(RayonVivant(const [[]]));
      for (var i = 0; i < 5; i++) {
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
      }
      expect(rayon.photos, 5);
      expect(rayon.planchesDemandees, hasLength(2));
      expect(rayon.tracker.ancres, isEmpty);
    });

    test('on ferme la Loupe : ce qui arrive après ne pose plus rien', () async {
      preparer();
      final porte = Completer<void>();
      rayon.avantReponse = (_) => porte.future;
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1000);
      lecteur.reinitialiser();
      rayon.tracker.reinitialiser();
      porte.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rayon.tracker.ancres, isEmpty);
      expect(lecteur.lit, isFalse);
      expect(dossier.existsSync(), isFalse, reason: 'les photos ne restent pas sur le téléphone');
    });
  });

  test('un viseur recadré par le téléphone : les bulles restent sur leurs bouteilles', () async {
    for (final r in [1.12, 1.25, 1.33]) {
      preparer(RayonVivant(_etageres())..recadrage = r);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(rayon.bulles.length, greaterThan(1), reason: 'viseur recadré de $r');
      toutesJustes();
      rayon.glisser(24);
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      toutesJustes();
      expect(rayon.photos, 2);
      expect(rayon.imagesDuViseur, 0);
    }
  });

  group('Figer', () {
    test('la photo qu’on vient de lire sert, si l’écran montre encore la même chose', () async {
      preparer();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1500);
      final p = await lecteur.photoAFiger();
      expect(p, isNotNull);
      expect(rayon.photos, 1);
      expect(rayon.tracker.vinsSur(p!.id), isNotEmpty);
    });

    test('sinon, une autre est prise : ses vins à leur place dessus, ceux d’ailleurs dans la liste', () async {
      for (final r in [1.0, 1.25]) {
        preparer(RayonVivant(_etageres())..recadrage = r);
        await lecteur.photographier();
        await rayon.laisserLire(lecteur);
        rayon.glisser(40);
        final p = await lecteur.photoAFiger();
        expect(p, isNotNull);
        expect(rayon.photos, 2);
        await rayon.laisserLire(lecteur);
        toutesJustes();

        final gardes = lecteur.vinsFiges(p);
        expect(gardes, hasLength(rayon.tracker.ancres.length));
        final places = [for (final b in gardes) if (b.boite != null) b];
        expect(places.length, greaterThan(3));
        expect(places.length, lessThan(gardes.length), reason: 'le bord gauche du rayon n’est pas sur cette photo');
        for (final b in places) {
          final c = b.boite!, haut = c.ymin + (c.ymax - c.ymin) * 0.6;
          expect(rayon.vraiSurLaPhoto(ui.Offset((c.xmin + c.xmax) / 2, haut)), b.vin.producer.toUpperCase());
        }
        expect(gardes.where((b) => b.photoIndex != 0), isEmpty);
      }
    });

    test('la photo figée a le temps d’être lue ; le reste du rayon ne retient pas l’écran', () async {
      preparer();
      final reponse = Completer<void>();
      rayon.avantReponse = (_) => reponse.future;
      await lecteur.photographier();
      await rayon.laisserLire(lecteur, ms: 1500);
      final photo = lecteur.photoDe(1)!;
      expect(lecteur.lit, isTrue, reason: 'l’IA n’a pas encore répondu');

      const jamais = Duration(hours: 1);
      await lecteur.attendre(null, max: jamais, autour: Duration.zero);
      await lecteur.attendre(photo, max: Duration.zero, autour: Duration.zero);
      expect(lecteur.vinsFiges(photo), isEmpty);

      final attente = lecteur.attendre(photo, max: jamais, autour: Duration.zero);
      reponse.complete();
      await rayon.laisserLire(lecteur);
      await attente;
      expect(lecteur.vinsFiges(photo).where((b) => b.boite != null).length, greaterThan(3));
      toutesJustes();
    });

    test('deux photos en route, toutes deux ratées : on fige quand même', () async {
      preparer();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      rayon.photoFloue = true;
      for (var i = 0; i < 2; i++) {
        rayon.viser(300);
        await lecteur.photographier();
      }
      final p = await lecteur.photoAFiger();
      expect(p?.id, 1, reason: 'la seule qu’on sache placer');
      expect(lecteur.vinsFiges(p).where((b) => b.boite != null), isNotEmpty);
    });

    test('la photo rate : la dernière du rayon sert encore ; aucune photo, il reste la liste', () async {
      preparer();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      rayon
        ..glisser(24)
        ..photoFloue = true;
      final p = await lecteur.photoAFiger();
      expect(p?.id, isNotNull);
      expect(lecteur.vinsFiges(p).where((b) => b.boite != null), isNotEmpty);
      final sansPhoto = lecteur.vinsFiges(null);
      expect(sansPhoto, hasLength(rayon.tracker.ancres.length));
      expect(sansPhoto.where((b) => b.boite != null), isEmpty);
    });
  });
}
