import 'package:chatmelier/features/auth/domain/wine_taste_radar.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_table_matcher_engine.dart';
import 'package:chatmelier/features/menu_scan/domain/menu_wine.dart';
import 'package:chatmelier/features/menu_scan/domain/questions_par_axe.dart';
import 'package:chatmelier/features/menu_scan/domain/table_matchmaker.dart';
import 'package:chatmelier/features/menu_scan/presentation/table_matchmaker_sheet.dart';
import 'package:chatmelier/features/sommelier/domain/guest_matcher_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MenuWine vin(String nom, String type, {double tanins = 0, double acidite = 5}) => MenuWine(
      id: nom,
      name: nom,
      producer: 'Domaine',
      wineType: type,
      bottlePrice: 40,
      metrics: MenuWineRadarMetrics(tannins: tanins, acidity: acidite, body: 6),
    );

const amateurDeRouge = GuestProfile(
  id: 'flavien',
  name: 'Flavien',
  favoriteTypes: ['Rouge'],
  radarDistant: WineTasteRadarMetrics(
      tannin: 7, body: 7, oak: 5, ripeFruit: 6, spice: 5, freshFruit: 5, minerality: 5, acidity: 5),
);

void main() {
  final carte = [
    vin('Barolo', 'red', tanins: 8),
    vin('Rioja', 'red', tanins: 7),
    vin('Cahors', 'red', tanins: 8),
    vin('Madiran', 'red', tanins: 9),
    vin('Chinon', 'red', tanins: 6),
    vin('Sancerre', 'white', acidite: 8),
    vin('Tavel', 'rosé', acidite: 6),
  ];

  test('non éliminatif : une table d\'amateurs de rouge voit aussi le blanc et le rosé', () {
    final candidats = TableMatchmaker.candidats(carte, const [amateurDeRouge], nombre: 5);
    expect(candidats.any((w) => w.isWhite), isTrue);
    expect(candidats.any((w) => w.isRose), isTrue);
    expect(candidats, hasLength(5));
  });

  test('un blanc proposé à un amateur de rouge est expliqué (retour du 28/09)', () {
    final sancerre = carte.firstWhere((w) => w.name == 'Sancerre');
    expect(TableMatchmaker.horsDeSesCouleurs(sancerre, amateurDeRouge), isTrue);
    expect(TableMatchmaker.horsDeSesCouleurs(carte.first, amateurDeRouge), isFalse);
    expect(TableMatchmaker.pourquoiCeVin(sancerre, amateurDeRouge, true),
        allOf(contains('Vous préférez le rouge'), contains('blanc')));
  });

  test('un « non » fait tomber le vin préféré, un « j\'adore » fait monter un autre', () {
    final avant = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: carte, guests: const [amateurDeRouge]);
    final premier = avant.first.menuWine;
    final chinon = carte.firstWhere((w) => w.name == 'Chinon');

    final avecAvis = amateurDeRouge.copie(avis: {
      premier.cacheKey: AvisDeTable.non.name,
      chinon.cacheKey: AvisDeTable.adore.name,
    });
    final apres = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: carte, guests: [avecAvis]);

    expect(apres.first.menuWine.name, 'Chinon');
    expect(apres.map((r) => r.menuWine.name), isNot(contains(premier.name)));
  });

  test('un convive « juste son prénom » qui donne des avis vote enfin', () {
    final sancerre = carte.firstWhere((w) => w.name == 'Sancerre');
    final paul = GuestProfile(
      id: 'paul',
      name: 'Paul',
      sansPreferences: true,
      avis: {for (final w in carte) w.cacheKey: (w == sancerre ? AvisDeTable.adore : AvisDeTable.non).name},
    );
    final top = MenuTableMatcherEngine.rankTop3WinesForTable(menuWines: carte, guests: [amateurDeRouge, paul]);
    expect(top.map((r) => r.menuWine.name), contains('Sancerre'));
  });

  test('les avis voyagent avec le profil envoyé à la table', () {
    final avecAvis = amateurDeRouge.copie(avis: {'barolo__domaine__0__red': 'adore'});
    final relu = GuestProfile.fromJson('flavien', avecAvis.toJson());
    expect(relu.avis, {'barolo__domaine__0__red': 'adore'});
  });

  // Des rouges souples et charpentés, pour que les tanins départagent.
  final carteAxes = [...carte, vin('Fleurie', 'red', tanins: 3)];

  test('questions par axe (07/12) : la couleur d\'abord, puis ce qui sépare encore les vins', () {
    final premiere = QuestionsParAxe.prochaine(carteAxes, const {});
    expect(premiere?.id, 'color_red');
    // Oui au rouge : les tanins départagent les rouges ; le rosé et les bulles ne se posent plus.
    final ensuite = QuestionsParAxe.prochaine(carteAxes, const {'color_red': ReponseDAxe.oui});
    expect(ensuite?.id, 'tannins');
  });

  test('rien n\'est écarté : un « non » au rouge éloigne les rouges sans les fermer', () {
    final reponses = {'color_red': ReponseDAxe.non, 'minerality': ReponseDAxe.oui};
    final avis = QuestionsParAxe.avisSurLesVins(carte, reponses);
    final sancerre = carte.firstWhere((w) => w.name == 'Sancerre');
    final barolo = carte.first;
    expect(avis[sancerre.cacheKey], AvisDeTable.adore, reason: 'blanc vif : deux réponses en sa faveur');
    expect(avis[barolo.cacheKey], AvisDeTable.non, reason: 'rouge et pas vif : tout contre');
    // Une seule réponse ne fait pas adorer : le rouge dit seul donne « ça me va ».
    expect(QuestionsParAxe.avis(barolo, const {'color_red': ReponseDAxe.oui}), AvisDeTable.ok);
    // « Peu importe » ne dit rien.
    expect(QuestionsParAxe.avis(barolo, const {'color_red': ReponseDAxe.peuImporte}), isNull);
  });

  test('les tanins ne parlent que des rouges', () {
    final sancerre = carte.firstWhere((w) => w.name == 'Sancerre');
    expect(QuestionsParAxe.avis(sancerre, const {'tannins': ReponseDAxe.non}), isNull);
    final chinon = carte.firstWhere((w) => w.name == 'Chinon');
    expect(QuestionsParAxe.avis(chinon, const {'tannins': ReponseDAxe.oui}), AvisDeTable.ok);
  });

  testWidgets('la feuille pose des questions par axe et rend un avis sur chaque vin', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Map<String, AvisDeTable>? rendus;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                rendus = await TableMatchmakerSheet.show(context, candidats: carteAxes, moi: amateurDeRouge, isFr: false);
              },
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();

    expect(find.text('Craving Red wine tonight?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reponse-oui')));
    await tester.pumpAndSettle();
    expect(find.text('Looking for Tannins & Structure?'), findsOneWidget);
    // Glisser à droite vaut oui.
    await tester.drag(find.byKey(const ValueKey('question-d-axe')), const Offset(300, 0));
    await tester.pumpAndSettle();

    // Fermer en cours de route rend déjà les avis.
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    final barolo = carte.first;
    final sancerre = carte.firstWhere((w) => w.name == 'Sancerre');
    expect(rendus?[barolo.cacheKey], AvisDeTable.adore);
    expect(rendus?[sancerre.cacheKey], AvisDeTable.non);
  });
}
