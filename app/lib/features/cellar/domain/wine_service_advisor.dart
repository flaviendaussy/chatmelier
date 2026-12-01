import 'dart:math' as math;
import 'aging_reference.dart';
import 'wine_world/wine_world.dart';
import '../../../shared/utils/langue.dart';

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
  static WineServiceAdvice computeAdvice({
    required String? wineType,
    required int? vintage,
    required String? region,
    required String? appellation,
    required String? producer,
    required String? wineName,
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

      if (isPowerfulRed) {
        if (age != null && age >= 20) {
          return WineServiceAdvice(
            minTemp: 17,
            maxTemp: 18,
            tempLabel: '17°C - 18°C',
            carafeMinutes: 0,
            carafeLabel: trSi(isFr, 'Pas de carafage', 'No decanting needed'),
            decantingAdvice: trSi(isFr, 'Débouchage délicat 30-45 min avant le service. Éviter le carafage pour ne pas épuiser ses arômes tertiaires fragiles.', 'Delicate uncorking 30-45 min before service. Avoid decanting to preserve fragile tertiary aromas.'),
            glasswareType: trSi(isFr, 'Grand verre Bordeaux / Verre tulipe généreux', 'Large Bordeaux glass / Generous tulip glass'),
            detailedTip: trSi(isFr, 'Un grand vin ancien a besoin de douceur. Versez lentement en laissant le dépôt au fond de la bouteille.', 'A great mature wine requires gentleness. Pour slowly, leaving the fine sediment in the bottle.'),
          );
        }

        // Le temps de carafe suit la garde de l'appellation, pas la seule région. Le 16/10,
        // Flavien : « vérifie s'il faut vraiment le carafer 2h » — un crozes-hermitage 2024
        // de Combier, pris pour un hermitage (« hermitage » est dans « crozes-hermitage ») et
        // carafé comme lui, comme tout rouge du Rhône ou de Bordeaux de moins de huit ans.
        // Deux heures pour un grand vin de garde encore jeune ; une heure pour un vin de
        // garde moyenne avant son apogée ; une aération pour un vin fait pour être bu jeune.
        final garde = AgingReference.chercher(region: region, appellation: appellation, type: wineType)?.pourRang(
            AgingReference.rangDe(nom: wineName, appellation: appellation, producteur: producer));
        final avantLApogee = age == null || garde == null || age < garde.picDebut;
        final longue = (garde?.fin ?? 0) >= 15;
        if (longue && avantLApogee) {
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
        if (longue || (age != null && age >= 8)) {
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
        if ((garde?.fin ?? 0) >= 8 && avantLApogee) {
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

      final isDelicateRed = reg.contains('bourgogne') ||
          reg.contains('burgundy') ||
          reg.contains('loire') ||
          reg.contains('beaujolais') ||
          reg.contains('jura') ||
          reg.contains('alsace') ||
          name.contains('pinot') ||
          name.contains('gamay') ||
          name.contains('trouss') ||
          name.contains('plouss');

      if (isDelicateRed) {
        if (age != null && age >= 15) {
          return WineServiceAdvice(
            minTemp: 15,
            maxTemp: 16,
            tempLabel: '15°C - 16°C',
            carafeMinutes: 0,
            carafeLabel: trSi(isFr, 'Service direct au verre', 'Direct pour by the glass'),
            decantingAdvice: trSi(isFr, 'Ouvrir 30 min avant sans carafer. Le Pinot Noir âgé révèle sa complexité directement dans un grand calice.', 'Open 30 min ahead without decanting. Mature Pinot Noir reveals its complexity directly in a large bowl glass.'),
            glasswareType: trSi(isFr, 'Grand verre Bourgogne (forme ballon)', 'Large Burgundy glass (balloon bowl)'),
            detailedTip: trSi(isFr, 'La délicatesse du sous-bois et de la truffe s\'exprime pleinement sans passage en carafe.', 'Delicate forest floor and truffle notes express themselves best without decanting.'),
          );
        } else {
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
      }

      return WineServiceAdvice(
        minTemp: 15,
        maxTemp: 17,
        tempLabel: '15°C - 17°C',
        carafeMinutes: 45,
        carafeLabel: trSi(isFr, '45 min en carafe', '45 min in decanter'),
        decantingAdvice: trSi(isFr, 'Ouvrir 45 min à 1h avant la dégustation.', 'Uncork 45 min to 1 hour before serving.'),
        glasswareType: trSi(isFr, 'Verre à vin rouge standard ou tulipe', 'Standard red wine or tulip glass'),
        detailedTip: trSi(isFr, 'Servir légèrement rafraîchi pour sublimer l\'équilibre.', 'Serve slightly cool to enhance balance and freshness.'),
      );
    }

    // 2. White Wines
    if (type.contains('white') || type.contains('blanc')) {
      final isRichWhite = reg.contains('bourgogne') ||
          reg.contains('burgundy') ||
          reg.contains('rhône') ||
          reg.contains('rhone') ||
          app.contains('meursault') ||
          app.contains('montrachet') ||
          app.contains('corton') ||
          app.contains('hermitage') ||
          app.contains('pessac') ||
          name.contains('chardonnay') ||
          name.contains('viognier');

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

    // 5. Sweet / Fortified (Sauternes, Port, Tokaji)
    if (type.contains('sweet') || type.contains('liquoreux') || type.contains('porto') || type.contains('fortified')) {
      return WineServiceAdvice(
        minTemp: 7,
        maxTemp: 9,
        tempLabel: '7°C - 9°C',
        carafeMinutes: 15,
        carafeLabel: trSi(isFr, '15 min d\'aération fraîche', '15 min cool aeration'),
        decantingAdvice: trSi(isFr, 'Servir très frais. Le froid compense la richesse en sucres et sublime la fraîcheur acidulée.', 'Serve very cold. Chill balances residual sweetness and brings forward refreshing acidity.'),
        glasswareType: trSi(isFr, 'Petit verre tulipe ou verre à digestif', 'Small tulip or dessert wine glass'),
        detailedTip: trSi(isFr, 'Laissez le vin tempérer lentement dans le verre pour libérer les arômes de miel, d\'abricot et d\'épices.', 'Let wine warm gently in the glass to release intoxicating aromas of honey, candied apricot, and saffron.'),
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

  const WineDrinkingWindowData({
    required this.vintage,
    required this.drinkStart,
    required this.drinkEnd,
    required this.peakStart,
    required this.peakEnd,
    required this.maxYear,
    required this.agingPotentialText,
  });
}

class WineOenologyAdvisor {
  static WineDrinkingWindowData computeDrinkingWindow({
    required String? wineType,
    int? vintage,
    String? country,
    String? region,
    String? appellation,
    String? classification,
    String? wineName,
    String? producer,
    List<String> grapes = const [],
    int? explicitDrinkStart,
    int? explicitDrinkEnd,
    int? explicitPeakStart,
    int? explicitPeakEnd,
  }) {
    final currentYear = DateTime.now().year;
    final v = vintage ?? (currentYear - 3);

    // ═══════════════════════════════════════════════════════════════════════
    // Contrôle de plausibilité de la fenêtre fournie par l'enrichissement.
    //
    // Constaté sur une cave réelle de 41 bouteilles : 78 % des fenêtres renvoyées par
    // l'IA sont plus courtes que ce que la catégorie du vin implique, de 4,3 ans en
    // moyenne. Un Margaux 1987 y recevait une apogée 1989-1991 — deux ans après la
    // vendange — et un Château Mazetier 2019 sept ans de vie contre vingt-deux.
    //
    // Le code acceptait cette fenêtre dès qu'elle était cohérente AVEC ELLE-MÊME
    // (`debut >= millesime`), sans jamais la confronter à l'appellation. Le savoir
    // métier n'était consulté que si l'IA ne répondait rien — l'inverse de ce qu'il
    // faudrait.
    //
    // La référence sert donc d'ENVELOPPE : on garde la réponse de l'IA quand elle
    // tombe dans la fourchette de sa catégorie, parce qu'elle peut connaître le
    // domaine et le millésime ; on retient la référence quand l'écart est tel que
    // l'IA se trompe plus probablement qu'elle ne sait quelque chose.
    // ═══════════════════════════════════════════════════════════════════════
    // Un vin sans millésime n'a pas de courbe de garde : l'assemblage est fait pour être
    // bu à sa sortie. Le code invente pourtant un millésime (`annee - 3`) et applique la
    // fenêtre de la catégorie — d'où un champagne brut sans année crédité de vingt-cinq
    // ans, alors qu'un brut non millésimé se boit dans les trois à cinq ans.
    //
    // On ne peut pas supprimer la courbe ici sans toucher la fiche ; on borne donc la
    // catégorie à ce qu'un assemblage sans année peut raisonnablement tenir.
    final sansMillesime = vintage == null;

    // Un domaine nommé prime sur sa catégorie : « Bandol rosé » donne quatorze ans, mais
    // Terrebrune en tient vingt. C'est le seul niveau qui permette de ne pas se limiter
    // à des moyennes d'appellation.
    final refNommee = WineWorld.reference(nom: wineName, producteur: producer, pays: country);
    final longeviteNommee = refNommee?.longevitePour(AgingReference.couleurDe(wineType));

    // Une fiche sans appellation la porte souvent dans son nom : « Châteauneuf-du-Pape »,
    // région « Vallée du Rhône ». Sans ce repli, la catégorie retenue était celle de toute
    // la vallée, et le vin passait pour un côtes-du-rhône à boire dans les sept ans (30/09).
    final appellationRetenue = (appellation ?? '').trim().isNotEmpty
        ? appellation
        : (WineWorld.appellationDansLeNom(wineName, pays: country) ? wineName : null);

    final reference = longeviteNommee ??
        AgingReference.chercher(
      pays: country,
      region: region,
      appellation: appellationRetenue,
      type: wineType,
      cepages: grapes,
        )?.pourRang(AgingReference.rangDe(
          nom: wineName,
          classification: classification,
          appellation: appellation,
          producteur: producer,
        ));

    // Une fenêtre qui commence avant la vendange est impossible, pas discutable.
    // Constaté en cave : un « Pur Ju 2024 » avec un début en 2023.
    final debutValide = explicitDrinkStart != null && explicitDrinkStart >= v;
    var iaUtilisable = debutValide &&
        explicitDrinkEnd != null &&
        explicitDrinkEnd >= explicitDrinkStart;

    if (iaUtilisable && reference != null) {
      final vieIa = explicitDrinkEnd - v;
      final vieRef = reference.fin;
      // Tolérance large vers le bas, plus serrée vers le haut : la référence décrit une
      // catégorie, pas un vin, et un domaine sérieux justifie un écart. Mais une garde
      // trop longue trompe davantage qu'une garde trop courte — on attend en vain un vin
      // qui décline. À 1,8, un Chorey-lès-Beaune gardait vingt ans (30/09).
      final rapport = vieRef == 0 ? 1.0 : vieIa / vieRef;
      // Vers le bas, 0,65 : un Margaux « mort » à douze ans (0,6 de sa catégorie) reste
      // hors fourchette maintenant que les catégories décrivent le vin ordinaire.
      if (rapport < 0.65 || rapport > 1.5) {
        iaUtilisable = false;
      }
    }

    if (!iaUtilisable && reference != null) {
      final borne = sansMillesime
          ? AgingProfile(
              id: '${reference.id}:nm',
              libelle: reference.libelle,
              debut: 0,
              picDebut: math.min(reference.picDebut, 1),
              picFin: math.min(reference.picFin, 3),
              fin: math.min(reference.fin, 5),
            )
          : reference;
      final start = v + borne.debut;
      final pStart = v + borne.picDebut;
      final pEnd = v + borne.picFin;
      final end = v + borne.fin;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 4, currentYear + 2),
        agingPotentialText: sansMillesime
            ? tr('Sans millésime — à boire dans les {fin} ans', 'No vintage — drink within {fin} years', {'fin': borne.fin})
            : tr('{debut} à {fin} ans (Apogée optimale : {pStart} - {pEnd})', '{debut} to {fin} years (peak: {pStart} - {pEnd})', {'debut': borne.debut, 'fin': borne.fin, 'pStart': pStart, 'pEnd': pEnd}),
      );
    }

    // If explicit start and end are provided in the wine model and are consistent with vintage
    if (iaUtilisable &&
        explicitDrinkStart != null &&
        explicitDrinkEnd != null &&
        explicitDrinkStart >= v &&
        explicitDrinkEnd >= explicitDrinkStart) {
      final start = explicitDrinkStart;
      final end = explicitDrinkEnd;
      final span = (end - start).clamp(1, 60);
      final pStart = (explicitPeakStart != null && explicitPeakStart >= v)
          ? explicitPeakStart
          : (start + (span * 0.35).round());
      final pEnd = (explicitPeakEnd != null && explicitPeakEnd >= pStart)
          ? explicitPeakEnd
          : (start + (span * 0.65).round());
      final maxY = math.max(end + 4, currentYear + 2);
      final minYears = math.max(1, start - v);
      final maxYears = math.max(minYears, end - v);

      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: maxY,
        agingPotentialText: tr('{minYears} à {maxYears} ans (Apogée optimale : {pStart} - {pEnd})', '{minYears} to {maxYears} years (peak: {pStart} - {pEnd})', {'minYears': minYears, 'maxYears': maxYears, 'pStart': pStart, 'pEnd': pEnd}),
      );
    }

    final normName = (wineName ?? '').toLowerCase();
    final normApp = (appellation ?? '').toLowerCase();
    final normReg = (region ?? '').toLowerCase();
    final type = (wineType ?? 'red').toLowerCase();

    // 1. Grands Crus de Bordeaux Rouges
    if (normApp.contains('margaux') ||
        normApp.contains('pauillac') ||
        normApp.contains('saint-julien') ||
        normApp.contains('saint-estèphe') ||
        normApp.contains('pessac') ||
        normApp.contains('pomerol') ||
        normApp.contains('saint-émilion') ||
        (normReg.contains('bordeaux') && type.contains('red'))) {
      final isPremierOrGrandCru = normName.contains('premier') ||
          normName.contains('grand cru') ||
          normName.contains('château margaux') ||
          normName.contains('lafite') ||
          normName.contains('latour') ||
          normName.contains('mouton') ||
          normName.contains('haut-brion');

      if (isPremierOrGrandCru) {
        final start = v + 10;
        final pStart = v + 15;
        final pEnd = v + 25;
        final end = v + 38;
        return WineDrinkingWindowData(
          vintage: v,
          drinkStart: start,
          drinkEnd: end,
          peakStart: pStart,
          peakEnd: pEnd,
          maxYear: math.max(end + 5, currentYear + 2),
          agingPotentialText: tr('20 à 40 ans (Apogée optimale : {pStart} - {pEnd})', '20 to 40 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
        );
      } else {
        final start = v + 5;
        final pStart = v + 8;
        final pEnd = v + 14;
        final end = v + 20;
        return WineDrinkingWindowData(
          vintage: v,
          drinkStart: start,
          drinkEnd: end,
          peakStart: pStart,
          peakEnd: pEnd,
          maxYear: math.max(end + 4, currentYear + 2),
          agingPotentialText: tr('10 à 20 ans (Apogée optimale : {pStart} - {pEnd})', '10 to 20 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
        );
      }
    }

    // 2. Grands Blancs de Bourgogne
    if (normApp.contains('chablis') ||
        normApp.contains('meursault') ||
        normApp.contains('montrachet') ||
        normApp.contains('corton-charlemagne') ||
        (normReg.contains('bourgogne') && type.contains('white'))) {
      final isGrandCru = normName.contains('grand cru') || normName.contains('premier cru') || normApp.contains('grand cru');
      if (isGrandCru) {
        final start = v + 4;
        final pStart = v + 7;
        final pEnd = v + 15;
        final end = v + 25;
        return WineDrinkingWindowData(
          vintage: v,
          drinkStart: start,
          drinkEnd: end,
          peakStart: pStart,
          peakEnd: pEnd,
          maxYear: math.max(end + 4, currentYear + 2),
          agingPotentialText: tr('10 à 25 ans (Apogée optimale : {pStart} - {pEnd})', '10 to 25 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
        );
      } else {
        final start = v + 2;
        final pStart = v + 4;
        final pEnd = v + 8;
        final end = v + 12;
        return WineDrinkingWindowData(
          vintage: v,
          drinkStart: start,
          drinkEnd: end,
          peakStart: pStart,
          peakEnd: pEnd,
          maxYear: math.max(end + 3, currentYear + 2),
          agingPotentialText: tr('5 à 12 ans (Apogée optimale : {pStart} - {pEnd})', '5 to 12 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
        );
      }
    }

    // 3. Grands Rouges de Bourgogne
    if ((normReg.contains('bourgogne') && type.contains('red')) ||
        normApp.contains('gevrey') ||
        normApp.contains('vosne') ||
        normApp.contains('chambolle') ||
        normApp.contains('pommard') ||
        normApp.contains('volnay') ||
        normApp.contains('nuits')) {
      final isGrandCru = normName.contains('grand cru') || normName.contains('premier cru');
      if (isGrandCru) {
        final start = v + 6;
        final pStart = v + 10;
        final pEnd = v + 20;
        final end = v + 30;
        return WineDrinkingWindowData(
          vintage: v,
          drinkStart: start,
          drinkEnd: end,
          peakStart: pStart,
          peakEnd: pEnd,
          maxYear: math.max(end + 4, currentYear + 2),
          agingPotentialText: tr('15 à 30 ans (Apogée optimale : {pStart} - {pEnd})', '15 to 30 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
        );
      } else {
        final start = v + 3;
        final pStart = v + 5;
        final pEnd = v + 10;
        final end = v + 15;
        return WineDrinkingWindowData(
          vintage: v,
          drinkStart: start,
          drinkEnd: end,
          peakStart: pStart,
          peakEnd: pEnd,
          maxYear: math.max(end + 3, currentYear + 2),
          agingPotentialText: tr('8 à 15 ans (Apogée optimale : {pStart} - {pEnd})', '8 to 15 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
        );
      }
    }

    // 4. Vallée du Rhône
    if (normReg.contains('rhône') ||
        normReg.contains('rhone') ||
        normApp.contains('châteauneuf') ||
        normApp.contains('côte-rôtie') ||
        normApp.contains('hermitage') ||
        normApp.contains('saint-joseph')) {
      final start = v + 5;
      final pStart = v + 8;
      final pEnd = v + 16;
      final end = v + 25;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 4, currentYear + 2),
        agingPotentialText: tr('12 à 25 ans (Apogée optimale : {pStart} - {pEnd})', '12 to 25 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
      );
    }

    // 5. Blancs Frais & Minéraux (Sancerre, Loire, Alsace)
    if (normApp.contains('sancerre') ||
        normApp.contains('pouilly') ||
        normReg.contains('loire') ||
        normReg.contains('alsace')) {
      final start = v + 1;
      final pStart = v + 2;
      final pEnd = v + 5;
      final end = v + 7;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 3, currentYear + 2),
        agingPotentialText: tr('3 à 7 ans (Apogée optimale : {pStart} - {pEnd})', '3 to 7 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
      );
    }

    // 6. Champagne & Effervescents
    if (type.contains('sparkling') || type.contains('effervescent') || normApp.contains('champagne')) {
      final start = v + 3;
      final pStart = v + 5;
      final pEnd = v + 10;
      final end = v + 15;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 3, currentYear + 2),
        agingPotentialText: tr('5 à 15 ans (Apogée optimale : {pStart} - {pEnd})', '5 to 15 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
      );
    }

    // 7. Vins Rouges Internationaux & Nouveaux Mondes
    if (normApp.contains('barolo') || normApp.contains('brunello') || normApp.contains('rioja')) {
      final start = v + 6;
      final pStart = v + 10;
      final pEnd = v + 18;
      final end = v + 30;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 4, currentYear + 2),
        agingPotentialText: tr('15 à 30 ans (Apogée optimale : {pStart} - {pEnd})', '15 to 30 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
      );
    }

    // 8. Générique selon couleur
    if (type.contains('red') || type.contains('rouge')) {
      final start = v + 2;
      final pStart = v + 4;
      final pEnd = v + 8;
      final end = v + 12;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 3, currentYear + 2),
        agingPotentialText: tr('5 à 12 ans (Apogée optimale : {pStart} - {pEnd})', '5 to 12 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
      );
    } else if (type.contains('rose') || type.contains('rosé')) {
      final start = v;
      final pStart = v;
      final pEnd = v + 2;
      final end = v + 3;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 2, currentYear + 2),
        agingPotentialText: tr('2 à 3 ans (Fraîcheur optimale : {v} - {v1})', '2 to 3 years (freshest: {v} - {v1})', {'v': v, 'v1': v + 2}),
      );
    } else {
      final start = v + 1;
      final pStart = v + 2;
      final pEnd = v + 4;
      final end = v + 6;
      return WineDrinkingWindowData(
        vintage: v,
        drinkStart: start,
        drinkEnd: end,
        peakStart: pStart,
        peakEnd: pEnd,
        maxYear: math.max(end + 3, currentYear + 2),
        agingPotentialText: tr('3 à 6 ans (Apogée optimale : {pStart} - {pEnd})', '3 to 6 years (peak: {pStart} - {pEnd})', {'pStart': pStart, 'pEnd': pEnd}),
      );
    }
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
  }) {
    final window = computeDrinkingWindow(
      wineType: wineType,
      vintage: vintage,
      region: region,
      appellation: appellation,
      wineName: wineName,
      explicitDrinkStart: explicitDrinkStart,
      explicitDrinkEnd: explicitDrinkEnd,
      explicitPeakStart: explicitPeakStart,
      explicitPeakEnd: explicitPeakEnd,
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
