// ignore_for_file: avoid_print
@Tags(['bench'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:chatmelier/features/rayon_scan/data/ocr_ar_service.dart';
import 'package:chatmelier/features/rayon_scan/domain/lecteur_rayon_ar.dart';
import 'package:chatmelier/features/rayon_scan/domain/photo_rayon_ar.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/rayon_vivant.dart';

/// La Loupe entre les mains d'un singe : des rayons inventés, des gestes au hasard, des photos ratées, des coupures de
/// réseau, des étiquettes qui la font planter. À la fin, tout s'arrange : elle doit avoir tout lu, au bon endroit, une
/// seule fois. Une graine redonne toujours le même rayon et les mêmes gestes.
///
/// `flutter test --run-skipped --tags bench test/_bench/singe_de_la_loupe_test.dart`, avec dans l'environnement :
/// `N` rayons à partir de la graine `G`, `PAS` gestes chacun, `BRUIT` lettres mal lues sur cent ; `FORMES=1` fait varier
/// les bouteilles et le cadrage, `MAISON=1` ne montre que quelques bouteilles sans prix ; `DETAIL=1` raconte tout.
///
/// Une bulle « sur null » est à plus de 3 centièmes de photo du centre de son étiquette : de près, avec des lettres mal
/// lues, c'est encore la bonne bouteille.
int _env(String nom, int sinon) => int.parse(Platform.environment[nom] ?? '$sinon');
final _detail = _env('DETAIL', 0) > 0;

const _cave = {
  'TRIVENTO': 'RESERVE MALBEC',
  'CATENA': 'HIGH MOUNTAIN VINES',
  'CAMPO VIEJO': 'RIOJA TEMPRANILLO',
  'BAROSSA INK': 'SHIRAZ',
  'CASILLERO': 'DEL DIABLO MERLOT',
  'ROUVIERE': 'BANDOL 2019',
  'PORTA SEIS': 'LISBOA',
  'PESQUIE': 'VENTOUX TERRASSES',
  'TELEGRAPHE': 'CHATEAUNEUF DU PAPE',
  'GUIGAL': 'COTES DU RHONE 2020',
  'KANONKOP': 'KADETTE PINOTAGE',
  'PENFOLDS': 'KOONUNGA HILL',
  'RUFFINO': 'RISERVA DUCALE',
  'MIRAVAL': 'STUDIO ROSE',
  'TRIMBACH': 'RIBEAUPIERRE',
  'FARINELLI': 'TOSCANA ROSSO',
  'DROUHIN': 'POUILLY VINZELLES',
  'JADOT': 'MACON VILLAGES',
  'LAROCHE': 'CHABLIS PREMIER CRU',
  'BROCARD': 'CHABLIS SAINTE CLAIRE',
  'HUGEL': 'GENTIL ALSACE',
  'PALACIOS': 'LA MONTESA',
  'MARQUES': 'DE RISCAL RESERVA',
  'ANTINORI': 'PEPPOLI CHIANTI',
  'GAJA': 'CA MARCANDA',
  'OVERNOY': 'ARBOIS PUPILLIN',
  'CHAPOUTIER': 'BILA HAUT',
};

class _Singe {
  final int graine;
  final Random r;
  late final RayonVivant rayon;
  late final LecteurRayonAr lecteur;
  late final Set<String> _imprevus;
  final Directory _dossier = Directory.systemTemp.createTempSync('singe_');
  final List<String> gestes = [], soucis = [];
  bool _coupe = false, _lent = false;
  int fausses = 0, doubles = 0, aVoir = 0, trouves = 0;

  _Singe(this.graine) : r = Random(graine) {
    rayon = _inventer();
    _imprevus = _semerLesPannes();
    lecteur = LecteurRayonAr(
      tracker: rayon.tracker,
      moyens: _quiLitMal(rayon.moyens),
      maintenant: () => rayon.heure,
      dossier: _dossier,
      surDevise: rayon.tracker.appliquerDeviseManquante,
      attentesReseauMs: const [200, 400, 800],
    );
    rayon.viser();
  }

  RayonVivant _inventer() {
    final noms = _cave.keys.toList()..shuffle(r);
    final grande = r.nextBool(), formes = _env('FORMES', 0) > 0, maison = _env('MAISON', 0) > 0;
    String prix() => '£${5 + r.nextInt(60)}.${['00', '50', '99'][r.nextInt(3)]}';
    final etageres = [
      for (var e = maison ? 1 : 2 + r.nextInt(2), i = 0; e > 0; e--)
        [
          for (var k = maison ? 2 + r.nextInt(4) : 3 + r.nextInt(3); k > 0 && i < noms.length; k--, i++)
            RayonVivant.vin(
              [noms[i], ..._cave[noms[i]]!.split(' ')],
              prix: maison || r.nextInt(5) == 0 ? null : prix(),
              facings: maison ? 1 : 1 + r.nextInt(3),
            ),
        ],
    ];
    return RayonVivant(
      etageres,
      largeur: grande ? 3072 : 1536,
      hauteur: grande ? 4096 : 2048,
      largeurCm: maison ? 50 + r.nextDouble() * 45 : (formes ? 70 + r.nextDouble() * 60 : 100),
      ecart: maison ? 8 + r.nextDouble() * 10 : (formes ? 7.4 + r.nextDouble() * 3.5 : 8.2),
      hautEtiquette: maison || formes ? 10 + r.nextDouble() * 6 : 13,
    );
  }

  Set<String> _semerLesPannes() {
    final tous = [for (final e in rayon.etageres) for (final v in e) v.etiquette.first];
    Set<String> part(int surCent) => {for (final t in tous) if (r.nextInt(100) < surCent) t};
    rayon
      ..connus = part(25)
      ..embarques = part(25)
      ..imprevus = r.nextInt(4) == 0 ? part(15) : {}
      ..reponsesImprevues = r.nextInt(4) == 0 ? part(15) : {}
      ..photosImprevues = r.nextInt(5) == 0 ? {1 + r.nextInt(4)} : {}
      ..lisiblesParTexte = r.nextBool() ? null : part(70)
      ..recadrage = [1.0, 1.0, 1.12, 1.25][r.nextInt(4)]
      ..prixDeLIa = r.nextInt(3) == 0 ? 9.95 : null
      ..avantReponse = ((_) async {
        if (_lent) await Future<void>.delayed(Duration(milliseconds: 50 + r.nextInt(150)));
        if (_coupe) throw const SocketException('coupé');
      })
      ..dureeTexte = (_) => Duration(milliseconds: _lent ? r.nextInt(80) : 0);
    return {...rayon.imprevus, ...rayon.reponsesImprevues};
  }

  /// Le même rayon, dont le téléphone lit mal quelques lettres, et pas les mêmes d'une photo à l'autre.
  MoyensDeLecture _quiLitMal(MoyensDeLecture m) {
    final surCent = _env('BRUIT', 0);
    String abimer(String t) => [
          for (final x in t.split(''))
            x != ' ' && r.nextInt(100) < surCent ? 'ABCDEFGHIKLMNOPRSTUVXYZ10'[r.nextInt(25)] : x,
        ].join();
    return MoyensDeLecture(
      photographier: m.photographier,
      imageDuViseur: m.imageDuViseur,
      lireTuile: (c, t) async => [
        for (final l in await m.lireTuile(c, t))
          LigneOcrAr(
            texte: l.texte.contains('£') ? l.texte : abimer(l.texte),
            ymin: l.ymin,
            xmin: l.xmin,
            ymax: l.ymax,
            xmax: l.xmax,
          ),
      ],
      ranger: m.ranger,
      reconnaitre: m.reconnaitre,
      reconnaitreSansReseau: m.reconnaitreSansReseau,
      corriger: m.corriger,
      enrichir: m.enrichir,
      lireTextes: m.lireTextes,
      lireImage: m.lireImage,
      taille: m.taille,
      ouvrir: m.ouvrir,
    );
  }

  /// [f], sans jamais l'attendre pour toujours.
  Future<T?> _garde<T>(String quoi, Future<T?> f) async {
    var fini = false;
    T? x;
    await Future.any([
      f.then((v) {
        x = v;
        fini = true;
      }),
      Future<void>.delayed(const Duration(seconds: 12)),
    ]);
    if (!fini) soucis.add('BLOQUÉ : $quoi');
    return x;
  }

  Future<void> _unGeste() async {
    switch (r.nextInt(20)) {
      case < 6:
        final vers = r.nextInt(50);
        gestes.add('glisse $vers');
        rayon.glisser(vers);
      case < 11:
        gestes.add('photo${lecteur.pret ? '' : ' (pas prête)'}');
        if (lecteur.pret) await _garde('photographier', lecteur.photographier(manuelle: r.nextInt(5) == 0));
      case < 14:
        gestes.add('lit');
        await _garde('lire', rayon.laisserLire(lecteur, ms: 200 + r.nextInt(4000)));
      case 14:
        _coupe = !_coupe;
        gestes.add(_coupe ? 'réseau coupé' : 'réseau revenu');
      case 15:
        _lent = !_lent;
        gestes.add(_lent ? 'lent' : 'rapide');
      case 16:
        gestes.add('fige');
        lecteur.vinsFiges(await _garde('figer', lecteur.photoAFiger()));
      // Un téléphone qui recadre son viseur ne se reconnaît que sur de bonnes photos.
      case 17 when rayon.recadrage == 1:
        rayon.photoFloue = !rayon.photoFloue;
        gestes.add(rayon.photoFloue ? 'photos floues' : 'photos nettes');
      case 18 when rayon.recadrage == 1:
        rayon.appareilEnPanne = !rayon.appareilEnPanne;
        gestes.add(rayon.appareilEnPanne ? 'appareil en panne' : 'appareil réparé');
      case 19 when r.nextInt(3) == 0:
        gestes.add('recommence');
        lecteur.reinitialiser();
        rayon.tracker.reinitialiser();
        rayon.viser();
      default:
        return;
    }
    if (_detail) print('· ${gestes.last} (${rayon.photos} photos) : $_bulles');
    for (final b in rayon.bulles) {
      if (b.affiche != b.vrai) soucis.add('« ${b.affiche} » sur « ${b.vrai} » après ${gestes.last}');
    }
  }

  String get _bulles => [
        for (final a in rayon.tracker.ancres)
          '${a.bouteille.vin.producer}@${a.centreEtiquette.dx.toStringAsFixed(2)},${a.centreEtiquette.dy.toStringAsFixed(2)} '
              '×${a.bouteille.nbFacings} photo ${a.zoneId}${a.estVisible ? '' : ' (cachée)'}',
      ].join(' | ');

  Future<void> _finirDeLire() async {
    for (var i = 0; i < 400 && (lecteur.lit || lecteur.sansReseau); i++) {
      rayon.viser(66);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> jouer() async {
    for (var i = _env('PAS', 14); i > 0; i--) {
      await _unGeste();
    }
    _coupe = _lent = rayon.photoFloue = rayon.appareilEnPanne = false;
    await _finirDeLire();
    for (var i = 0; i < 3; i++) {
      rayon.viser(1500);
      if (!lecteur.pret) soucis.add('plus prête à la fin');
      await _garde('dernière photo', lecteur.photographier(manuelle: true));
      await _finirDeLire();
    }
    if (lecteur.lit || lecteur.sansReseau) soucis.add('ne finit pas de lire');
    _juger();
    lecteur.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (_dossier.existsSync()) soucis.add('des photos sont restées sur le téléphone');
  }

  void _juger() {
    if (_detail) print('fin : $_bulles');
    if (_detail) {
      String place(ui.Offset p) => '${p.dx.toStringAsFixed(2)},${p.dy.toStringAsFixed(2)}';
      print('rayon : ${[for (final v in rayon.base.verite) '${v.nom} ${place(ui.Offset(v.x, v.y))}'].join(', ')}');
      print('recadrage ${rayon.recadrage}, glissé de ${rayon.glisse}, couvre ${rayon.largeurCm.round()} cm');
      print('connus ${rayon.connus}, par texte ${rayon.lisiblesParTexte}, imprévus $_imprevus');
      print('marques : ${[for (final m in rayon.tracker.masques) '${place(m.centre)} ${rayon.veriteA(m.centre)}'].join(' | ')}');
    }
    final vues = rayon.bulles;
    for (final b in vues.where((b) => b.affiche != b.vrai)) {
      fausses++;
      soucis.add('à la fin, « ${b.affiche} » sur « ${b.vrai} »');
    }
    final noms = [for (final a in rayon.tracker.ancres) a.bouteille.vin.producer];
    doubles = noms.length - noms.toSet().length;
    if (doubles > 0) soucis.add('en double : $_bulles');
    // Ceux que l'écran montre en entier, sous le bandeau.
    final photo = PhotoRayonAr(id: 0, largeur: rayon.largeur, hauteur: rayon.hauteur, recadrageVue: rayon.recadrage);
    final attendus = {
      for (final v in rayon.base.verite)
        if (photo.versVue(ui.Offset(v.x - rayon.glisse / 120 * 0.75 / rayon.recadrage, v.y)) case final p
            when p.dx > 0.1 && p.dx < 0.9 && p.dy > 0.13 && p.dy < 0.9)
          v.nom,
    }.difference(_imprevus);
    final manquent = attendus.difference({for (final b in vues) b.affiche});
    aVoir = attendus.length;
    trouves = aVoir - manquent.length;
    if (manquent.length > 1) soucis.add('manquent : $manquent');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('le singe', () async {
    var bulles = 0, fausses = 0, doubles = 0, aVoir = 0, trouves = 0, photos = 0, textes = 0, planches = 0;
    final n = _env('N', 60), depart = _env('G', 0);
    for (var g = depart; g < depart + n; g++) {
      late final _Singe s;
      await runZonedGuarded(() async {
        s = _Singe(g);
        try {
          await s.jouer();
        } catch (e, pile) {
          s.soucis.add('PLANTE : $e\n$pile');
        }
      }, (e, pile) => s.soucis.add('PLANTE À PART : $e\n$pile'));
      bulles += s.rayon.bulles.length;
      fausses += s.fausses;
      doubles += s.doubles;
      aVoir += s.aVoir;
      trouves += s.trouves;
      photos += s.rayon.photos;
      textes += s.rayon.textesDemandes.length;
      planches += s.rayon.planchesDemandees.length;
      if (s.soucis.isNotEmpty) {
        print('SOUCI graine $g : ${s.soucis.toSet().take(4).join(' | ')}\n      gestes : ${s.gestes.join(', ')}');
      }
    }
    print('$n rayons : $bulles bulles, $fausses mal placées, $doubles en double ; $trouves vins trouvés sur $aVoir ; '
        '$photos photos, $textes demandes de texte, $planches planches');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
