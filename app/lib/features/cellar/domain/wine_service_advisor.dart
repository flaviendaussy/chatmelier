import 'dart:math' as math;
import 'aging_reference.dart';
import 'apogee.dart';
import 'bottle_size.dart';
import 'estimation_locale.dart';
import 'wine.dart';
import '../../../shared/utils/langue.dart';

export 'apogee.dart' show SourceApogee, Apogee;

class WineServiceAdvice {
  final int minTemp;
  final int maxTemp;
  final String tempLabel;
  final int carafeMinutes;
  final String carafeLabel;
  final String decantingAdvice;
  final String glasswareType;
  final String detailedTip;

  const WineServiceAdvice({
    required this.minTemp,
    required this.maxTemp,
    required this.tempLabel,
    required this.carafeMinutes,
    required this.carafeLabel,
    required this.decantingAdvice,
    required this.glasswareType,
    required this.detailedTip,
  });
}

class WineServiceAdvisor {
  /// Le conseil d'un vin de l'app (24/12) : la fiche, la table, la sortie de cave et la feuille de température
  /// donnent la même réponse, depuis la garde que la fiche affiche. Flavien, sur un bandol 2019 : « là il dit
  /// 20 min de carafe alors qu'il dit 45 sur la page précédente ».
  static WineServiceAdvice pour(Wine vin, {bool? isFr}) => computeAdvice(
        wineType: vin.type,
        vintage: vin.vintage,
        region: vin.region,
        appellation: vin.appellation,
        producer: vin.producer,
        wineName: vin.name,
        fenetre: vin.sansFenetreDeGarde ? null : vin.fenetreEffective,
        isFr: isFr ?? Langue.estFr,
      );

  /// [fenetre] : la garde connue du vin ; sans elle, celle de son appellation.
  static WineServiceAdvice computeAdvice({
    required String? wineType,
    required int? vintage,
    required String? region,
    required String? appellation,
    required String? producer,
    required String? wineName,
    WineDrinkingWindowData? fenetre,
    bool isFr = true,
  }) {
    final currentYear = DateTime.now().year;
    final age = vintage != null ? (currentYear - vintage).clamp(0, 100) : null;
    final type = (wineType ?? 'red').toLowerCase();
    final reg = (region ?? '').toLowerCase();
    final app = (appellation ?? '').toLowerCase();
    final name = '${wineName ?? ""} ${producer ?? ""}'.toLowerCase();

    // 0. Spirits & Liqueurs
    final isSpirit = type.contains('spirit') ||
        type.contains('liqueur') ||
        type.contains('whisky') ||
        type.contains('whiskey') ||
        type.contains('rhum') ||
        type.contains('rum') ||
        type.contains('gin') ||
        type.contains('vodka') ||
        type.contains('cognac') ||
        type.contains('armagnac') ||
        type.contains('calvados') ||
        type.contains('tequila') ||
        type.contains('mezcal') ||
        type.contains('bourbon');

    if (isSpirit) {
      return WineServiceAdvice(
        minTemp: 18,
        maxTemp: 20,
        tempLabel: '18°C - 20°C',
        carafeMinutes: 0,
        carafeLabel: trSi(isFr, 'Service direct au verre', 'Direct pour in tumbler/tulip'),
        decantingAdvice: trSi(isFr, 'Servir à température ambiante dans un verre tulipe ou Glencairn pour canaliser les vapeurs d\'alcool et concentrer les arômes sans brûlure.', 'Serve at cool room temperature in a tulip or Glencairn glass to concentrate delicate aromatics without excessive alcohol burn.'),
        glasswareType: trSi(isFr, 'Verre tulipe à spiritueux / Verre Glencairn', 'Spirits tulip glass / Glencairn glass'),
        detailedTip: trSi(isFr, 'Laisser respirer 2 à 3 minutes dans le verre avant la dégustation. Quelques gouttes d\'eau pure et fraîche peuvent ouvrir les arômes les plus complexes.', 'Let rest 2-3 minutes in the glass before tasting. A few drops of pure spring water can unlock hidden aromatic complexity.'),
      );
    }

    // Les mutés (24/12) : un porto vintage servi à 8 °C, comme un sauternes, n'avait plus de goût.
    if (type.contains('fortified') || type.contains('porto') || type.contains('mut')) {
      final texte = '$app $name';
      if (RegExp(r'\bfino\b|manzanilla').hasMatch(texte)) {
        return WineServiceAdvice(
          minTemp: 7,
          maxTemp: 9,
          tempLabel: '7°C - 9°C',
          carafeMinutes: 0,
          carafeLabel: trSi(isFr, 'Service direct frais', 'Direct chilled service'),
          decantingAdvice: trSi(isFr, 'Bien frais, dans un verre à blanc plutôt qu\'un petit verre à liqueur. Une fois ouvert, il se boit en quelques jours.', 'Well chilled, in a white wine glass rather than a small liqueur glass. Once open, drink it within a few days.'),
          glasswareType: trSi(isFr, 'Verre à blanc élancé', 'Slender white wine glass'),
          detailedTip: trSi(isFr, 'Une belle fraîcheur fait ressortir les notes d\'agrumes et la vivacité minérale.', 'Crisp coolness highlights citrus zest and mineral vitality.'),
        );
      }
      if (RegExp(r'muscat|moscatel|samos').hasMatch(texte)) {
        return WineServiceAdvice(
          minTemp: 8,
          maxTemp: 10,
          tempLabel: '8°C - 10°C',
          carafeMinutes: 0,
          carafeLabel: trSi(isFr, 'Service direct frais', 'Direct chilled service'),
          decantingAdvice: trSi(isFr, 'Bien frais et sans carafe, pour garder au muscat son parfum de raisin et de fleur.', 'Well chilled and not decanted, to keep the grape and flower scent of the muscat.'),
          glasswareType: trSi(isFr, 'Petit verre tulipe ou verre à digestif', 'Small tulip or dessert wine glass'),
          detailedTip: trSi(isFr, 'Idéal pour préserver le croquant du fruit et la vivacité florale.', 'Ideal to preserve crisp berry fruit and floral brightness.'),
        );
      }
      if (vintage != null && !Apogee.muteOxydatif(texte)) {
        return WineServiceAdvice(
          minTemp: 16,
          maxTemp: 18,
          tempLabel: '16°C - 18°C',
          carafeMinutes: 60,
          carafeLabel: trSi(isFr, '1h en carafe', '1h in decanter'),
          decantingAdvice: trSi(isFr, 'Décanter une heure avant le service, lentement : un muté millésimé laisse un dépôt au fond de la bouteille.', 'Decant slowly one hour before serving: a vintage fortified wine throws a sediment.'),
          glasswareType: trSi(isFr, 'Verre à vin tulipe, peu rempli', 'Tulip wine glass, lightly filled'),
          detailedTip: trSi(isFr, 'Versez lentement, en laissant le dépôt au fond de la bouteille.', 'Pour slowly, leaving the sediment in the bottle.'),
        );
      }
      return WineServiceAdvice(
        minTemp: 12,
        maxTemp: 14,
        tempLabel: '12°C - 14°C',
        carafeMinutes: 0,
        carafeLabel: trSi(isFr, 'Service direct au verre', 'Direct pour by the glass'),
        decantingAdvice: trSi(isFr, 'Légèrement rafraîchi et sans carafe : le frais équilibre l\'alcool et le sucre.', 'Slightly chilled and not decanted: the coolness balances the alcohol and the sugar.'),
        glasswareType: trSi(isFr, 'Petit verre tulipe ou verre à digestif', 'Small tulip or dessert wine glass'),
        detailedTip: trSi(isFr, 'Servir à température de cave fraîche.', 'Serve at cool cellar temperature.'),
      );
    }

    // Un liquoreux avant les blancs : un « blanc liquoreux » se sert à 8 °C.
    if (type.contains('sweet') || type.contains('liquoreux') || type.contains('moelleux') || type.contains('doux')) {
      return WineServiceAdvice(
        minTemp: 7,
        maxTemp: 9,
        tempLabel: '7°C - 9°C',
        carafeMinutes: 15,
        carafeLabel: trSi(isFr, '15 min d\'aération fraîche', '15 min cool aeration'),
        decantingAdvice: trSi(isFr, 'Servir très frais. Le froid compense la richesse en sucres et sublime la fraîcheur acidulée.', 'Serve very cold. Chill balances residual sweetness and brings forward refreshing acidity.'),
        glasswareType: trSi(isFr, 'Verre à vin tulipe, peu rempli', 'Tulip wine glass, lightly filled'),
        detailedTip: trSi(isFr, 'Laissez le vin tempérer lentement dans le verre pour libérer les arômes de miel, d\'abricot et d\'épices.', 'Let wine warm gently in the glass to release intoxicating aromas of honey, candied apricot, and saffron.'),
      );
    }

    // 1. Red Wines
    if (type.contains('red') || type.contains('rouge')) {
      final isPowerfulRed = reg.contains('bordeaux') ||
          reg.contains('rhône') ||
          reg.contains('rhone') ||
          reg.contains('piémont') ||
          reg.contains('piemonte') ||
          reg.contains('toscane') ||
          reg.contains('tuscany') ||
          reg.contains('rioja') ||
          reg.contains('napa') ||
          app.contains('madiran') ||
          app.contains('cahors') ||
          app.contains('bandol') ||
          app.contains('cornas') ||
          app.contains('hermitage') ||
          app.contains('barolo') ||
          app.contains('barbaresco') ||
          app.contains('brunello') ||
          app.contains('priorat') ||
          name.contains('cabernet') ||
          name.contains('syrah') ||
          name.contains('malbec');

      final isDelicateRed = !isPowerfulRed &&
          (reg.contains('bourgogne') ||
              reg.contains('burgundy') ||
              reg.contains('loire') ||
              reg.contains('beaujolais') ||
              reg.contains('jura') ||
              reg.contains('alsace') ||
              name.contains('pinot') ||
              name.contains('gamay') ||
              name.contains('trouss') ||
              name.contains('plouss'));

      // La garde du vin (24/12), sinon celle de l'appellation : un vin a l'âge que lui donne sa fenêtre.
      final connue = vintage != null && fenetre != null && !fenetre.sansMillesime;
      final garde = connue
          ? null
          : AgingReference.chercher(region: region, appellation: appellation, type: wineType)
              ?.pourRang(AgingReference.rangDe(nom: wineName, appellation: appellation, producteur: producer));
      final int pic = connue ? fenetre.peakStart - vintage : garde?.picDebut ?? 2;
      final int fin = connue ? fenetre.drinkEnd - vintage : garde?.fin ?? 9;
      final avantLApogee = age != null && age < pic;

      if (!isDelicateRed) {
        // À vingt ans un grand vin encore avant son apogée se carafe ; passé sa garde, plus aucun.
        if (age != null && !avantLApogee && (age >= 20 || age > fin)) {
          return WineServiceAdvice(
            minTemp: 17,
            maxTemp: 18,
            tempLabel: '17°C - 18°C',
            carafeMinutes: 0,
            carafeLabel: trSi(isFr, 'Pas de carafage', 'No decanting needed'),
            decantingAdvice: trSi(isFr, 'Débouchage délicat 30-45 min avant le service. Éviter le carafage pour ne pas épuiser ses arômes tertiaires fragiles.', 'Delicate uncorking 30-45 min before service. Avoid decanting to preserve fragile tertiary aromas.'),
            glasswareType: trSi(isFr, 'Grand verre Bordeaux / Verre tulipe généreux', 'Large Bordeaux glass / Generous tulip glass'),
            detailedTip: trSi(isFr, 'Versez lentement, en laissant le dépôt au fond de la bouteille.', 'Pour slowly, leaving the sediment in the bottle.'),
          );
        }

        // Le temps de carafe suit la garde de l'appellation, pas la seule région. Le 16/10,
        // Flavien : « vérifie s'il faut vraiment le carafer 2h » — un crozes-hermitage 2024
        // de Combier, pris pour un hermitage (« hermitage » est dans « crozes-hermitage ») et
        // carafé comme lui, comme tout rouge du Rhône ou de Bordeaux de moins de huit ans.
        // Deux heures pour un grand vin de garde encore jeune ; une heure pour un vin de
        // garde moyenne avant son apogée ; une aération pour un vin fait pour être bu jeune.
        // À un an ou deux de l'apogée, une heure aussi (24/12, un bandol 2019).
        final longue = fin >= 15;
        final encoreFerme = age != null && pic - age >= 3;
        if (longue && encoreFerme) {
          return WineServiceAdvice(
            minTemp: 16,
            maxTemp: 17,
            tempLabel: '16°C - 17°C',
            carafeMinutes: 120,
            carafeLabel: trSi(isFr, '2h en carafe évasée', '2h in wide-bottom decanter'),
            decantingAdvice: trSi(isFr, 'Carafage vigoureux 2 heures avant le repas dans une carafe à large base pour aérer et assouplir des tanins encore serrés.', 'Vigorous decanting 2 hours before the meal in a broad-base decanter to aerate and soften tight tannins.'),
            glasswareType: trSi(isFr, 'Verre Bordeaux grand format', 'Large-format Bordeaux glass'),
            detailedTip: trSi(isFr, 'L\'oxygénation intensive va réveiller les arômes de fruits noirs et fondre la trame tannique.', 'Intensive aeration awakens dark fruit aromas and melts the youthful tannic structure.'),
          );
        }
        if (age != null && !avantLApogee && (longue || age >= 8)) {
          return WineServiceAdvice(
            minTemp: 16,
            maxTemp: 18,
            tempLabel: '16°C - 18°C',
            carafeMinutes: 45,
            carafeLabel: trSi(isFr, '45 min en carafe', '45 min in decanter'),
            decantingAdvice: trSi(isFr, 'Carafage doux 45 minutes avant le service pour épanouir le bouquet sans brutaliser la texture soyeuse.', 'Gentle decanting 45 minutes before service to unfurl the bouquet without jarring its silky texture.'),
            glasswareType: trSi(isFr, 'Verre Bordeaux ample', 'Broad Bordeaux glass'),
            detailedTip: trSi(isFr, 'Laissez respirer à température ambiante fraîche (16-17°C).', 'Let it breathe at a cool room temperature (16-17°C).'),
          );
        }
        // Un vin de garde dont on ne sait pas le millésime prend le temps du milieu.
        if (longue || (fin >= 8 && avantLApogee)) {
          return WineServiceAdvice(
            minTemp: 16,
            maxTemp: 17,
            tempLabel: '16°C - 17°C',
            carafeMinutes: 60,
            carafeLabel: trSi(isFr, '1h en carafe', '1h in decanter'),
            decantingAdvice: trSi(isFr, 'Carafage 1 heure avant le service : assez pour ouvrir le fruit et arrondir des tanins encore jeunes.', 'Decant 1 hour before serving: enough to open up the fruit and round out still-young tannins.'),
            glasswareType: trSi(isFr, 'Verre Bordeaux ample', 'Broad Bordeaux glass'),
            detailedTip: trSi(isFr, 'Goûtez-le à l\'ouverture, puis après une heure : le fruit s\'ouvre et la finale s\'arrondit.', 'Taste it when opened, then after an hour: the fruit opens up and the finish rounds out.'),
          );
        }
        return WineServiceAdvice(
          minTemp: 15,
          maxTemp: 17,
          tempLabel: '15°C - 17°C',
          carafeMinutes: 30,
          carafeLabel: trSi(isFr, '30 min d\'aération', '30 min aeration'),
          decantingAdvice: trSi(isFr, 'Une aération de 30 minutes, en carafe ou simplement dans le verre : un vin jeune et fruité n\'en demande pas plus.', 'Thirty minutes of air, in a decanter or simply in the glass: a young, fruity wine needs no more.'),
          glasswareType: trSi(isFr, 'Verre à vin rouge standard ou tulipe', 'Standard red wine or tulip glass'),
          detailedTip: trSi(isFr, 'Servir légèrement rafraîchi pour sublimer l\'équilibre.', 'Serve slightly cool to enhance balance and freshness.'),
        );
      }

      if (age != null && (age >= 15 || age > fin)) {
        return WineServiceAdvice(
          minTemp: 15,
          maxTemp: 16,
          tempLabel: '15°C - 16°C',
          carafeMinutes: 0,
          carafeLabel: trSi(isFr, 'Service direct au verre', 'Direct pour by the glass'),
          decantingAdvice: trSi(isFr, 'Ouvrir 30 min avant, sans carafer : à cet âge, le vin se révèle directement dans un grand verre.', 'Open 30 min ahead without decanting: at this age the wine shows itself directly in a large glass.'),
          glasswareType: trSi(isFr, 'Grand verre Bourgogne (forme ballon)', 'Large Burgundy glass (balloon bowl)'),
          detailedTip: trSi(isFr, 'La délicatesse du sous-bois et de la truffe s\'exprime pleinement sans passage en carafe.', 'Delicate forest floor and truffle notes express themselves best without decanting.'),
        );
      }
      return WineServiceAdvice(
        minTemp: 14,
        maxTemp: 16,
        tempLabel: '14°C - 16°C',
        carafeMinutes: 30,
        carafeLabel: trSi(isFr, '30 min d\'aération', '30 min aeration'),
        decantingAdvice: trSi(isFr, 'Aération douce 30 minutes en bouteille ou carafe étroite pour libérer la pureté du fruit rouge.', 'Gentle aeration 30 minutes in bottle or slender decanter to release vibrant red fruit purity.'),
        glasswareType: trSi(isFr, 'Verre Bourgogne ballon', 'Burgundy balloon glass'),
        detailedTip: trSi(isFr, 'Température idéale légèrement fraîche pour préserver l\'éclat et la tension aromatique.', 'Ideal slightly cool temperature to preserve brightness and aromatic tension.'),
      );
    }

    // 2. White Wines
    if (type.contains('white') || type.contains('blanc')) {
      // Le vin jaune (24/12) se servait à 9 °C, débouché à la minute : c'est l'inverse.
      if (RegExp(r'vin jaune|ch[âa]teau[- ]chalon').hasMatch('$app $name')) {
        return WineServiceAdvice(
          minTemp: 13,
          maxTemp: 15,
          tempLabel: '13°C - 15°C',
          carafeMinutes: 120,
          carafeLabel: trSi(isFr, '2h d\'aération', '2h aeration'),
          decantingAdvice: trSi(isFr, 'Ouvrir au moins deux heures avant, la veille si possible : le vin jaune aime l\'air, et une bouteille entamée se garde des semaines.', 'Open it at least two hours ahead, the day before if you can: vin jaune loves air, and an open bottle keeps for weeks.'),
          glasswareType: trSi(isFr, 'Verre grand blanc / Bourgogne blanc', 'Large white wine / White Burgundy glass'),
          detailedTip: trSi(isFr, 'Servir à température de cave fraîche.', 'Serve at cool cellar temperature.'),
        );
      }
      // Vifs et sans bois, un chablis, un aligoté ou un saint-bris se servent frais et sans carafe (24/12 : on leur
      // prêtait des notes de brioche). Leurs grands crus, eux, gagnent à respirer.
      final vif = ['chablis', 'aligot', 'bouzeron', 'saint-bris'].any((a) => '$app $name'.contains(a)) &&
          !RegExp(r'grand cru|premier cru|1er cru').hasMatch('$app $name');
      final isRichWhite = !vif &&
          (reg.contains('bourgogne') ||
              reg.contains('burgundy') ||
              reg.contains('rhône') ||
              reg.contains('rhone') ||
              app.contains('meursault') ||
              app.contains('montrachet') ||
              app.contains('corton') ||
              app.contains('hermitage') ||
              app.contains('pessac') ||
              name.contains('chardonnay') ||
              name.contains('viognier'));

      if (isRichWhite) {
        return WineServiceAdvice(
          minTemp: 11,
          maxTemp: 13,
          tempLabel: '11°C - 13°C',
          carafeMinutes: 30,
          carafeLabel: trSi(isFr, '30 min en carafe fraîche', '30 min in chilled decanter'),
          decantingAdvice: trSi(isFr, 'Un passage en carafe fraîche 30 minutes libère les notes de noisette, brioche et fruits mûrs.', 'Decanting 30 minutes in a chilled decanter releases notes of hazelnut, brioche, and ripe orchard fruit.'),
          glasswareType: trSi(isFr, 'Verre grand blanc / Bourgogne blanc', 'Large white wine / White Burgundy glass'),
          detailedTip: trSi(isFr, 'Ne servez jamais un grand blanc glacé, le froid anesthésie sa minéralité et sa rondeur.', 'Never serve a great white ice cold; excessive chill numbs minerality and roundness.'),
        );
      }

      return WineServiceAdvice(
        minTemp: 9,
        maxTemp: 11,
        tempLabel: '9°C - 11°C',
        carafeMinutes: 0,
        carafeLabel: trSi(isFr, 'Service direct frais', 'Direct chilled service'),
        decantingAdvice: trSi(isFr, 'Déboucher à la minute et maintenir au seau frais.', 'Uncork upon serving and keep cool in an ice bucket.'),
        glasswareType: trSi(isFr, 'Verre à blanc élancé', 'Slender white wine glass'),
        detailedTip: trSi(isFr, 'Une belle fraîcheur fait ressortir les notes d\'agrumes et la vivacité minérale.', 'Crisp coolness highlights citrus zest and mineral vitality.'),
      );
    }

    // 3. Sparkling / Champagne
    if (type.contains('sparkling') || type.contains('champagne') || type.contains('effervescent') || type.contains('bulles')) {
      if (age != null && (age >= 8 || '$reg $app'.contains('champagne'))) {
        return WineServiceAdvice(
          minTemp: 10,
          maxTemp: 12,
          tempLabel: '10°C - 12°C',
          carafeMinutes: 0,
          carafeLabel: trSi(isFr, 'Service direct frais', 'Direct chilled service'),
          decantingAdvice: trSi(isFr, 'Un peu moins froid qu\'un brut sans année : trop glacé, il cache ses arômes.', 'Slightly less cold than a non-vintage brut: iced, it hides its aromas.'),
          glasswareType: trSi(isFr, 'Verre tulipe à Champagne (éviter les flûtes trop étroites ou coupes)', 'Champagne tulip glass (avoid overly narrow flutes or saucers)'),
          detailedTip: trSi(isFr, 'Pour un grand millésimé vineux, servez plutôt à 10-11°C pour révéler toute son ampleur.', 'For a rich vintage Champagne, serve slightly warmer at 10-11°C to unlock full complexity.'),
        );
      }
      return WineServiceAdvice(
        minTemp: 8,
        maxTemp: 10,
        tempLabel: '8°C - 10°C',
        carafeMinutes: 0,
        carafeLabel: trSi(isFr, 'Service immédiat au seau', 'Immediate service from ice bucket'),
        decantingAdvice: trSi(isFr, 'Servir frais dans un verre tulipe pour laisser les bulles fines s\'exprimer sans perdre leur effervescence.', 'Serve chilled in a tulip glass to allow fine bubbles to breathe without flattening effervescence.'),
        glasswareType: trSi(isFr, 'Verre tulipe à Champagne (éviter les flûtes trop étroites ou coupes)', 'Champagne tulip glass (avoid overly narrow flutes or saucers)'),
        detailedTip: trSi(isFr, 'Pour un grand millésimé vineux, servez plutôt à 10-11°C pour révéler toute son ampleur.', 'For a rich vintage Champagne, serve slightly warmer at 10-11°C to unlock full complexity.'),
      );
    }

    // 4. Rosé
    if (type.contains('rosé') || type.contains('rose')) {
      return WineServiceAdvice(
        minTemp: 8,
        maxTemp: 10,
        tempLabel: '8°C - 10°C',
        carafeMinutes: 0,
        carafeLabel: trSi(isFr, 'Service direct', 'Direct chilled service'),
        decantingAdvice: trSi(isFr, 'Servir bien frais directement au seau à glace.', 'Serve well chilled directly from the wine bucket.'),
        glasswareType: trSi(isFr, 'Verre à vin blanc universel', 'Universal white wine glass'),
        detailedTip: trSi(isFr, 'Idéal pour préserver le croquant du fruit et la vivacité florale.', 'Ideal to preserve crisp berry fruit and floral brightness.'),
      );
    }

    return WineServiceAdvice(
      minTemp: 14,
      maxTemp: 16,
      tempLabel: '14°C - 16°C',
      carafeMinutes: 30,
      carafeLabel: trSi(isFr, '30 min de repos', '30 min rest'),
      decantingAdvice: trSi(isFr, 'Ouvrir 30 minutes avant le service.', 'Uncork 30 minutes before serving.'),
      glasswareType: trSi(isFr, 'Verre à vin universel', 'Universal wine glass'),
      detailedTip: trSi(isFr, 'Servir à température de cave fraîche.', 'Serve at cool cellar temperature.'),
    );
  }
}

/// Dit l'élevage, à partir du contenant et de la durée.
///
/// Renvoie nul si on ne sait rien : la fiche affiche alors « non fourni », ce qui est
/// vrai, plutôt qu'une phrase creuse.
String? _phraseDElevage(String? type, int? mois) {
  final nom = _nomDuContenant(type);
  if (nom == null && mois == null) return null;
  if (nom == null) return tr('{mois} mois', '{mois} months', {'mois': mois});
  if (mois == null || mois <= 0) return nom;
  return tr('{mois} mois en {nom}', '{mois} months in {nom}', {'mois': mois, 'nom': nom});
}

String? _nomDuContenant(String? type) => switch (type) {
      'inox' => tr('cuve inox', 'stainless steel tank'),
      'beton' => tr('cuve béton', 'concrete tank'),
      'barrique' => tr('barrique de chêne', 'oak barrel'),
      'foudre' => tr('foudre de chêne', 'large oak cask'),
      'amphore' => tr('amphore', 'amphora'),
      'oeuf' => tr('œuf béton', 'concrete egg'),
      'bouteille' => tr('bouteille (sur lattes)', 'bottle (on laths)'),
      _ => null,
    };

class OenologyAdvice {
  final String? barrelAgingDuration;
  final String? barrelType;
  final String? vinificationMethod;
  final String? malolacticFermentation;
  final String? harvestMethod;
  final String? terroirSoil;
  final String agingPotential;
  final double? estimatedAlcoholPct;
  final bool hasTechnicalData;

  const OenologyAdvice({
    this.barrelAgingDuration,
    this.barrelType,
    this.vinificationMethod,
    this.malolacticFermentation,
    this.harvestMethod,
    this.terroirSoil,
    required this.agingPotential,
    this.estimatedAlcoholPct,
    this.hasTechnicalData = false,
  });
}

class WineDrinkingWindowData {
  final int vintage;
  final int drinkStart;
  final int drinkEnd;
  final int peakStart;
  final int peakEnd;
  final int maxYear;
  final String agingPotentialText;

  /// D'où vient la fenêtre (04/12) : la personne, une recherche, le sommelier, ou l'estimation locale.
  final SourceApogee source;

  /// Ce que la source en dit : 'haute', 'moyenne' ou 'faible' ; nulle si elle ne le dit pas.
  final String? confiance;

  /// Une phrase qui dit pourquoi (millésime, élevage, délai de sortie, garde du domaine).
  final String? note;

  /// Un vin sans millésime : la fenêtre compte depuis l'entrée en cave, pas depuis une vendange.
  final bool sansMillesime;

  /// Le format pour lequel la fenêtre a été ajustée (« 1.5L »), nul pour une bouteille de 75 cl.
  final String? format;

  const WineDrinkingWindowData({
    required this.vintage,
    required this.drinkStart,
    required this.drinkEnd,
    required this.peakStart,
    required this.peakEnd,
    required this.maxYear,
    required this.agingPotentialText,
    this.source = SourceApogee.estimationStyle,
    this.confiance,
    this.note,
    this.sansMillesime = false,
    this.format,
  });

  /// Une fenêtre aux bornes rangées : millésime ≤ début ≤ début du pic ≤ fin du pic ≤ fin (04/12). Une
  /// apogée qui déborde la fenêtre y est ramenée, un pic à l'envers redressé.
  factory WineDrinkingWindowData.ordonnee({
    required int vintage,
    required int drinkStart,
    required int drinkEnd,
    required int peakStart,
    required int peakEnd,
    required int annee,
    required String agingPotentialText,
    SourceApogee source = SourceApogee.estimationStyle,
    String? confiance,
    String? note,
    bool sansMillesime = false,
    String? format,
  }) {
    final (debut, fin, pic1, pic2) = EstimationLocale.ordonner(
        vintage: vintage, debut: drinkStart, fin: drinkEnd, picDebut: peakStart, picFin: peakEnd);
    return WineDrinkingWindowData(
      vintage: vintage,
      drinkStart: debut,
      drinkEnd: fin,
      peakStart: pic1,
      peakEnd: pic2,
      maxYear: math.max(fin + 4, annee + 2),
      agingPotentialText: agingPotentialText,
      source: source,
      confiance: confiance,
      note: note,
      sansMillesime: sansMillesime,
      format: format,
    );
  }

  /// Le texte d'une garde : « 8 à 42 ans (Apogée optimale : 2016 - 2033) », depuis les années mêmes de la
  /// fenêtre — jamais des pics hors d'elle, toujours ceux du format.
  static String texteDeGarde(int vintage, int debut, int fin, int p1, int p2) => tr(
      '{minYears} à {maxYears} ans (Apogée optimale : {pStart} - {pEnd})', '{minYears} to {maxYears} years (peak: {pStart} - {pEnd})',
      {'minYears': math.max(1, debut - vintage), 'maxYears': math.max(1, fin - vintage), 'pStart': p1, 'pEnd': p2});

  /// La même fenêtre, son texte recomposé sur ses propres années.
  WineDrinkingWindowData avecSonTexte() =>
      _avec(drinkStart: drinkStart, drinkEnd: drinkEnd, peakStart: peakStart, peakEnd: peakEnd);

  WineDrinkingWindowData _avec({
    required int drinkStart,
    required int drinkEnd,
    required int peakStart,
    required int peakEnd,
    String? format,
  }) =>
      WineDrinkingWindowData(
        vintage: vintage,
        drinkStart: drinkStart,
        drinkEnd: drinkEnd,
        peakStart: peakStart,
        peakEnd: peakEnd,
        // Un magnum ou un jéroboam ne coupe plus sa courbe à droite (05/12).
        maxYear: math.max(drinkEnd + 4, maxYear),
        agingPotentialText: sansMillesime ? agingPotentialText : texteDeGarde(vintage, drinkStart, drinkEnd, peakStart, peakEnd),
        source: source,
        confiance: confiance,
        note: note,
        sansMillesime: sansMillesime,
        format: format ?? this.format,
      );

  /// Où en est le vin en [annee] (04/12) :
  ///  - avant le début : trop jeune, ou « en garde » s'il s'ouvre dans moins de trois ans (garde longue) ;
  ///  - avant le pic : en garde ; pendant le pic : à l'apogée ;
  ///  - après le pic : « à boire vite » seulement dans le dernier tiers qui reste avant la fin (deux ans
  ///    au moins) — plus quinze ans avant la fin d'un grand vin —, sinon toujours à l'apogée ;
  ///  - après la fin : passé.
  DrinkWindowStatus statutEn(int annee) {
    if (annee < drinkStart) {
      return drinkEnd - drinkStart > 5 && drinkStart - annee < 3 ? DrinkWindowStatus.aging : DrinkWindowStatus.tooYoung;
    }
    if (annee < peakStart) return DrinkWindowStatus.aging;
    if (annee <= peakEnd) return DrinkWindowStatus.inPeak;
    if (annee > drinkEnd) return DrinkWindowStatus.pastPeak;
    final dernierTiers = math.max(2, ((drinkEnd - peakEnd) / 3).round());
    return drinkEnd - annee <= dernierTiers ? DrinkWindowStatus.drinkSoon : DrinkWindowStatus.inPeak;
  }

  /// Le facteur de garde d'un format (04/12) : une demi-bouteille vieillit plus vite, un magnum plus
  /// lentement. 37,5 cl × 0,72 ; 75 cl × 1 ; magnum × 1,35 ; 3 L et plus × 1,55 ; entre deux, au prorata.
  static double facteurDeFormat(String? bottleSize) {
    final litres = BottleSize.fromCode(bottleSize ?? BottleSize.defaultCode).volumeLiters;
    const points = [(0.375, 0.72), (0.75, 1.0), (1.5, 1.35), (3.0, 1.55)];
    if (litres <= points.first.$1) return points.first.$2;
    if (litres >= points.last.$1) return points.last.$2;
    for (var i = 0; i + 1 < points.length; i++) {
      final (l1, f1) = points[i];
      final (l2, f2) = points[i + 1];
      if (litres <= l2) return f1 + (f2 - f1) * (litres - l1) / (l2 - l1);
    }
    return 1.0;
  }

  /// La même fenêtre pour une bouteille de [bottleSize] : ses durées depuis le millésime multipliées par
  /// [facteurDeFormat]. Une fenêtre écrite par la personne, ou sans millésime, ne bouge pas.
  WineDrinkingWindowData fenetrePourFormat(String? bottleSize) {
    final f = facteurDeFormat(bottleSize);
    if (f == 1.0 || source == SourceApogee.utilisateur || sansMillesime) return this;
    int e(int annee) => vintage + ((annee - vintage) * f).round();
    final debut = e(drinkStart);
    final fin = math.max(e(drinkEnd), debut);
    final pic1 = e(peakStart).clamp(debut, fin);
    final pic2 = e(peakEnd).clamp(pic1, fin);
    return _avec(drinkStart: debut, drinkEnd: fin, peakStart: pic1, peakEnd: pic2, format: bottleSize);
  }

  /// La courbe du même vin gardé en appartement ou dans un placard, entre 18 et 20 °C (04/12) : il s'ouvre
  /// plus tôt (× 0,72 sur le délai d'ouverture) et décline plus vite (× 0,65 sur le pic et la fin), toujours
  /// avant la courbe de la cave fraîche — millésime ≤ début ≤ pic ≤ fin du pic ≤ fin < fin en cave.
  WineDrinkingWindowData pourAppartement() {
    int e(int annee, double f) => vintage + ((annee - vintage) * f).round();
    final cave = drinkEnd - vintage;
    // La fin recule toujours d'un an au moins, sans précéder le millésime.
    final fin = cave >= 1 ? math.min(e(drinkEnd, 0.65), drinkEnd - 1).clamp(vintage, drinkEnd) : drinkEnd;
    final debut = math.min(e(drinkStart, 0.72), fin).clamp(vintage, fin);
    final pic2 = math.min(e(peakEnd, 0.65), fin).clamp(debut, fin);
    final pic1 = math.min(e(peakStart, 0.65), pic2).clamp(debut, pic2);
    return _avec(drinkStart: debut, drinkEnd: fin, peakStart: pic1, peakEnd: pic2);
  }

  /// Ajuste la fenêtre à la condition de stockage de la cave (`cellar_cool`, `wine_fridge`,
  /// `apartment`). Une fenêtre écrite manuellement par la personne ou sans millésime reste intacte.
  WineDrinkingWindowData fenetrePourStockage(String? storageCondition) {
    if (storageCondition != 'apartment' || source == SourceApogee.utilisateur || sansMillesime) {
      return this;
    }
    return pourAppartement();
  }
}

class WineOenologyAdvisor {
  /// La fenêtre de garde d'un vin, selon la hiérarchie de vérité (04/12) :
  ///
  ///  1. la fenêtre écrite par la personne ([userOverrides]) est sacrée : seulement vérifié que rien ne
  ///     commence avant la vendange et que la fin suit le début ;
  ///  2. la fenêtre en base, vérifiée en ligne ou estimée par le sommelier, est acceptée telle quelle tant
  ///     qu'elle tient physiquement ([Apogee.plausible]). Plus d'enveloppe d'appellation × 0,65–1,5 : sur
  ///     37 fenêtres qu'elle réécrivait en production, une trentaine cassaient une bonne estimation (un
  ///     Château Musar 2001 ramené à 2002–2010, un Gavi DOCG poussé à huit ans) ;
  ///  3. sinon, l'estimation locale : le domaine nommé, ou l'appellation et son rang, modulés par la
  ///     qualité du millésime. Une fenêtre déjà écrite par cette estimation est recalculée : la table
  ///     progresse, une ancienne estimation ne doit pas se figer.
  ///
  /// Un vin sans millésime n'a pas d'années à lui : sa fenêtre compte depuis [annee] (l'app la recale sur
  /// l'entrée en cave, bouteille par bouteille), sur [gardeNmAns] ou la garde de sa catégorie.
  static WineDrinkingWindowData computeDrinkingWindow({
    required String? wineType,
    int? vintage,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? wineName,
    String? producer,
    String? cuveeParcel,
    List<String> grapes = const [],
    int? explicitDrinkStart,
    int? explicitDrinkEnd,
    int? explicitPeakStart,
    int? explicitPeakEnd,
    List<String> userOverrides = const [],
    String? apogeeSource,
    String? apogeeConfidence,
    String? apogeeNote,
    int? gardeNmAns,
    String? elevageType,
    int? annee,
  }) {
    final currentYear = annee ?? DateTime.now().year;
    final couleur = AgingReference.couleurDe(wineType);

    if (vintage == null) {
      return fenetreSansMillesime(
        depuis: currentYear,
        garde: gardeNmAns ??
            Apogee.gardeSansMillesime(type: wineType, nom: wineName, appellation: appellation, region: region),
        source: gardeNmAns != null ? (SourceApogee.depuis(apogeeSource) ?? SourceApogee.iaSommelier) : SourceApogee.estimationStyle,
        annee: currentYear,
        note: apogeeNote,
      );
    }
    final v = vintage;

    WineDrinkingWindowData explicite(SourceApogee source) {
      final debut = explicitDrinkStart!;
      final fin = explicitDrinkEnd!;
      final span = (fin - debut).clamp(1, 100);
      final p1 = explicitPeakStart != null && explicitPeakStart >= v ? explicitPeakStart : debut + (span * 0.35).round();
      final p2 = explicitPeakEnd != null && explicitPeakEnd >= p1 ? explicitPeakEnd : debut + (span * 0.65).round();
      // Le texte après le rangement des bornes : jamais un pic hors de la fenêtre (05/12).
      return WineDrinkingWindowData.ordonnee(
        vintage: v,
        drinkStart: debut,
        drinkEnd: fin,
        peakStart: p1,
        peakEnd: p2,
        annee: currentYear,
        agingPotentialText: '',
        source: source,
        confiance: source == SourceApogee.utilisateur ? null : apogeeConfidence,
        note: source == SourceApogee.utilisateur ? null : apogeeNote,
      ).avecSonTexte();
    }

    // 1. La personne.
    if (Apogee.saisieParLaPersonne(userOverrides) &&
        explicitDrinkStart != null &&
        explicitDrinkEnd != null &&
        explicitDrinkStart >= v &&
        explicitDrinkEnd >= explicitDrinkStart) {
      return explicite(SourceApogee.utilisateur);
    }

    // 2. La base : une recherche, ou le sommelier — sauf une estimation locale d'autrefois, recalculée.
    final sourceLue = SourceApogee.depuis(apogeeSource);
    if (sourceLue != SourceApogee.estimationStyle &&
        Apogee.plausible(
          vintage: v,
          debut: explicitDrinkStart,
          fin: explicitDrinkEnd,
          picDebut: explicitPeakStart,
          picFin: explicitPeakEnd,
          couleur: couleur,
          appellation: appellation,
          classification: classification,
          elevageType: elevageType,
        )) {
      return explicite(sourceLue == SourceApogee.sourcesWeb ? SourceApogee.sourcesWeb : SourceApogee.iaSommelier);
    }

    // 3. L'estimation locale.
    final profil = estimationLocale(
      couleur: couleur,
      vintage: v,
      country: country,
      region: region,
      subRegion: subRegion,
      appellation: appellation,
      classification: classification,
      wineName: wineName,
      producer: producer,
      cuveeParcel: cuveeParcel,
      grapes: grapes,
      wineType: wineType,
    );
    final debut = v + profil.debut;
    final fin = v + profil.fin;
    final p1 = v + profil.picDebut;
    final p2 = v + profil.picFin;
    return WineDrinkingWindowData.ordonnee(
      vintage: v,
      drinkStart: debut,
      drinkEnd: fin,
      peakStart: p1,
      peakEnd: p2,
      annee: currentYear,
      agingPotentialText: '',
      source: SourceApogee.estimationStyle,
      confiance: 'faible',
    ).avecSonTexte();
  }

  /// La longévité estimée localement : voir [EstimationLocale], en Dart pur (le serveur en a la copie
  /// compilée).
  static AgingProfile estimationLocale({
    required String couleur,
    required int vintage,
    String? country,
    String? region,
    String? subRegion,
    String? appellation,
    String? classification,
    String? wineName,
    String? producer,
    String? cuveeParcel,
    List<String> grapes = const [],
    String? wineType,
  }) =>
      EstimationLocale.calculer(
        couleur: couleur,
        vintage: vintage,
        country: country,
        region: region,
        subRegion: subRegion,
        appellation: appellation,
        classification: classification,
        wineName: wineName,
        producer: producer,
        cuveeParcel: cuveeParcel,
        grapes: grapes,
        wineType: wineType,
      );

  /// La fenêtre d'un vin sans millésime, comptée depuis [depuis] (son entrée en cave) sur [garde] ans :
  /// prêt à boire tout de suite, à son meilleur pendant les trois cinquièmes de sa garde.
  static WineDrinkingWindowData fenetreSansMillesime({
    required int depuis,
    required int garde,
    required int annee,
    SourceApogee source = SourceApogee.estimationStyle,
    String? note,
  }) {
    final g = garde.clamp(1, 10);
    return WineDrinkingWindowData.ordonnee(
      vintage: depuis,
      drinkStart: depuis,
      drinkEnd: depuis + g,
      peakStart: depuis,
      peakEnd: depuis + math.max(1, (g * 0.6).round()),
      annee: annee,
      agingPotentialText: tr('Sans millésime — à boire dans les {fin} ans', 'No vintage — drink within {fin} years', {'fin': g}),
      source: source,
      note: note,
      sansMillesime: true,
    );
  }

  static OenologyAdvice computeAdvice({
    required String? wineType,
    int? vintage,
    String? region,
    String? appellation,
    String? producer,
    String? wineName,
    double? existingAlcoholPct,
    int? explicitDrinkStart,
    int? explicitDrinkEnd,
    int? explicitPeakStart,
    int? explicitPeakEnd,
    String? explicitBarrelAging,

    /// L'élevage structuré, tel que la migration 034 le stocke et que le backfill le
    /// remplit depuis la table des 90 régions.
    ///
    /// Sans ces deux paramètres, les colonnes étaient écrites et jamais lues : la fiche
    /// continuait d'afficher « données techniques non fournies par le domaine » sur un
    /// Bandol dont le cahier des charges impose dix-huit mois de foudre.
    String? elevageType,
    int? elevageMois,
    String? explicitVinification,
    String? explicitMalolactic,
    String? explicitHarvest,
    String? explicitTerroirSoil,
    bool isVerified = false,

    /// La fenêtre que la fiche affiche déjà (`Bottle.fenetreEffective`, 04/12) : le potentiel de garde dit
    /// alors exactement ce que dit la courbe, au lieu d'un second calcul sur une identité partielle.
    WineDrinkingWindowData? fenetre,
  }) {
    final window = fenetre ??
        computeDrinkingWindow(
          wineType: wineType,
          vintage: vintage,
          region: region,
          appellation: appellation,
          wineName: wineName,
          producer: producer,
          explicitDrinkStart: explicitDrinkStart,
          explicitDrinkEnd: explicitDrinkEnd,
          explicitPeakStart: explicitPeakStart,
          explicitPeakEnd: explicitPeakEnd,
          elevageType: elevageType,
        );

    // Le texte libre du domaine prime quand il existe : il est plus précis que la règle
    // d'appellation. Sinon on compose la phrase à partir du contenant et de la durée.
    final elevageDit = explicitBarrelAging ?? _phraseDElevage(elevageType, elevageMois);

    final hasData = elevageDit != null ||
        explicitVinification != null ||
        explicitMalolactic != null ||
        explicitHarvest != null ||
        explicitTerroirSoil != null;

    return OenologyAdvice(
      barrelAgingDuration: elevageDit,
      barrelType: _nomDuContenant(elevageType),
      vinificationMethod: explicitVinification,
      malolacticFermentation: explicitMalolactic,
      harvestMethod: explicitHarvest,
      terroirSoil: explicitTerroirSoil,
      agingPotential: window.agingPotentialText,
      estimatedAlcoholPct: existingAlcoholPct,
      hasTechnicalData: hasData,
    );
  }
}
