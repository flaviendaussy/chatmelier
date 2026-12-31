import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chatmelier/features/rayon_scan/domain/lecteur_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/rayon_scanne.dart';
import 'package:chatmelier/shared/services/accord_ia.dart';
import 'package:chatmelier/shared/services/fonctions_ia.dart' show LimiteIaAtteinte;
import 'package:chatmelier/shared/utils/message_derreur.dart' show ErreurDite;
import 'package:flutter_test/flutter_test.dart';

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

  void preparer([RayonVivant? r, Duration patience = const Duration(seconds: 4)]) {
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
    )..surEvenement = (quoi, details, {jpeg, fichier}) => evenements.add((quoi, details));
    rayon.viser();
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
      rayon.dureeTexte = (_) => const Duration(seconds: 3);
      final t = Stopwatch()..start();
      await lecteur.photographier();
      await rayon.laisserLire(lecteur);
      expect(t.elapsedMilliseconds, lessThan(2500));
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
