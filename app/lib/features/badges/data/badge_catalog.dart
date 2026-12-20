import '../../../shared/utils/langue.dart';
import '../domain/badge.dart';

/// Catalogue des 64 badges de Chatmelier, organisés en 25 médaillons chameau (paliers Bronze → Diamant
/// et badges d'autodérision), pensé du débutant sans cave jusqu'au collectionneur aguerri.
/// Chaque texte passe par `Phrase` pour couvrir FR, EN, ES et IT automatiquement.
class BadgeCatalog {
  BadgeCatalog._();

  static const _caveStockTitle = Phrase('Gardien de Cave', 'Cellar Keeper');
  static const _caveScansTitle = Phrase('Œil de Lynx', 'Eagle Eye');
  static const _caveRangementTitle = Phrase('Cave au Cordeau', 'Orderly Cellar');
  static const _caveEnviesTitle = Phrase('Liste d\'Envies', 'Wishlist Hunter');
  static const _caveFormatTitle = Phrase('Format Royal', 'Royal Format');

  static const _degustCarnetTitle = Phrase('Carnet de Dégustation', 'Tasting Notebook');
  static const _degustExcellenceTitle = Phrase('Palais d\'Or', 'Golden Palate');
  static const _degustPerfectionTitle = Phrase('Le 10 Absolu', 'Pure Perfection');
  static const _degustDehorsTitle = Phrase('Table & Restos', 'Dining Out');
  static const _degustConviveTitle = Phrase('Grande Tablée', 'Generous Table');
  static const _degustAveugleTitle = Phrase('À l\'Aveugle', 'Blind Taster');

  static const _exploPaysTitle = Phrase('Globe-Trotteur du Vin', 'Wine Globetrotter');
  static const _exploRegionsTitle = Phrase('Tour des Terroirs', 'Terroir Explorer');
  static const _exploCepagesTitle = Phrase('Ampélographe', 'Ampelographer');
  static const _exploVieuxTitle = Phrase('Gardien du Temps', 'Timekeeper');
  static const _exploPaletteTitle = Phrase('Palette Complète', 'Full Palette');
  static const _exploApogeeTitle = Phrase('À Point Nommé', 'Right at Peak');
  static const _exploGrandsCrusTitle = Phrase('Grands Crus & Prestiges', 'Grands Crus & Prestige');
  static const _exploBullesTitle = Phrase('Roi des Bulles', 'King of Bubbles');

  static const _feteNoelTitle = Phrase('Cuvée de Noël', 'Christmas Vintage');
  static const _feteNouvelAnTitle = Phrase('Douze Coups', 'Midnight Toast');
  static const _feteSaintValentinTitle = Phrase('Accord Parfait', 'Perfect Pairing');
  static const _fetePaquesTitle = Phrase('Chasse aux Grands Crus', 'Easter Cellar Hunt');
  static const _feteHalloweenTitle = Phrase('Nuit Pourpre', 'Crimson Night');
  static const _feteBeaujolaisTitle = Phrase('Le Nouveau est Arrivé', 'Beaujolais Nouveau');

  static const _negPiquetteTitle = Phrase('Chasseur de Piquette', 'Bargain Bin Hunter');
  static const _negFiascoTitle = Phrase('Palais Martyr', 'Wounded Palate');
  static const _negBouchonneTitle = Phrase('Malédiction du Liège', 'Curse of the Cork');
  static const _negVinaigreTitle = Phrase('Vinaigre Impérial', 'Imperial Vinegar');
  static const _negImpatientTitle = Phrase('Trop Pressé d\'Ouvrir', 'Opened Too Soon');
  static const _negPlantageTitle = Phrase('Le Sommelier s\'est Planté', 'Sommelier Miss');

  static const List<WineBadge> allBadges = [
    // =========================================================================
    // 1. CAVE & SCANS (5 médaillons · 14 paliers)
    // =========================================================================
    WineBadge(
      id: 'cave_stock_bronze',
      familyId: 'cave_stock',
      category: BadgeCategory.cave,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/cave_stock.webp',
      requiredCount: 3,
      familyTitle: _caveStockTitle,
      title: Phrase('Premières Bouteilles', 'First Bottles'),
      description: Phrase('Avoir au moins 3 bouteilles en cave.', 'Have at least 3 bottles in your cellar.'),
      lore: Phrase(
        'Trois bouteilles en réserve : le tout premier pas d\'une vraie cave personnelle.',
        'Three bottles in reserve: the very first step toward a real personal cellar.',
      ),
    ),
    WineBadge(
      id: 'cave_stock_argent',
      familyId: 'cave_stock',
      category: BadgeCategory.cave,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/cave_stock.webp',
      requiredCount: 25,
      familyTitle: _caveStockTitle,
      title: Phrase('Cave d\'Amateur', 'Connoisseur Cellar'),
      description: Phrase('Avoir au moins 25 bouteilles en cave.', 'Have at least 25 bottles in your cellar.'),
      lore: Phrase(
        'Vingt-cinq bouteilles prêtes pour les dîners improvisés comme pour quelques années de garde.',
        'Twenty-five bottles ready for spontaneous dinners as well as a few years of aging.',
      ),
    ),
    WineBadge(
      id: 'cave_stock_or',
      familyId: 'cave_stock',
      category: BadgeCategory.cave,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/cave_stock.webp',
      requiredCount: 100,
      familyTitle: _caveStockTitle,
      title: Phrase('Cave de Passionné', 'Collector Cellar'),
      description: Phrase('Avoir au moins 100 bouteilles en cave.', 'Have at least 100 bottles in your cellar.'),
      lore: Phrase(
        'Cent bouteilles : votre cave devient une véritable bibliothèque vivante de terroirs.',
        'One hundred bottles: your cellar is now a living library of terroirs.',
      ),
    ),
    WineBadge(
      id: 'cave_stock_diamant',
      familyId: 'cave_stock',
      category: BadgeCategory.cave,
      tier: BadgeTier.diamant,
      assetPath: 'assets/images/badges/cave_stock.webp',
      requiredCount: 300,
      familyTitle: _caveStockTitle,
      title: Phrase('Cave Patrimoniale', 'Heritage Cellar'),
      description: Phrase('Avoir au moins 300 bouteilles en cave.', 'Have at least 300 bottles in your cellar.'),
      lore: Phrase(
        'Trois cents bouteilles en réserve : le Chatmelier s\'incline devant une telle collection.',
        'Three hundred bottles in reserve: Chatmelier bows before such a cellar.',
      ),
    ),

    WineBadge(
      id: 'cave_scans_bronze',
      familyId: 'cave_scans',
      category: BadgeCategory.cave,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/cave_scans.webp',
      requiredCount: 3,
      familyTitle: _caveScansTitle,
      title: Phrase('Premier Coup d\'Œil', 'First Glance'),
      description: Phrase('Scanner au moins 3 étiquettes.', 'Scan at least 3 wine labels.'),
      lore: Phrase(
        'Trois étiquettes passées sous votre objectif : l\'œil du sommelier s\'aiguise déjà.',
        'Three labels already scanned: your sommelier eye is sharpening fast.',
      ),
    ),
    WineBadge(
      id: 'cave_scans_argent',
      familyId: 'cave_scans',
      category: BadgeCategory.cave,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/cave_scans.webp',
      requiredCount: 15,
      familyTitle: _caveScansTitle,
      title: Phrase('Chineur d\'Étiquettes', 'Label Scout'),
      description: Phrase('Scanner au moins 15 étiquettes.', 'Scan at least 15 wine labels.'),
      lore: Phrase(
        'Quinze bouteilles décryptées chez le caviste, au restaurant ou en cave.',
        'Fifteen bottles decoded at the wine shop, at dinner, or in your cellar.',
      ),
    ),
    WineBadge(
      id: 'cave_scans_or',
      familyId: 'cave_scans',
      category: BadgeCategory.cave,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/cave_scans.webp',
      requiredCount: 50,
      familyTitle: _caveScansTitle,
      title: Phrase('Radar à Pépites', 'Hidden-Gem Radar'),
      description: Phrase('Scanner au moins 50 étiquettes.', 'Scan at least 50 wine labels.'),
      lore: Phrase(
        'Cinquante étiquettes passées au crible : aucun rayon ne vous résiste.',
        'Fifty labels inspected: no wine aisle can hide a gem from you.',
      ),
    ),
    WineBadge(
      id: 'cave_scans_diamant',
      familyId: 'cave_scans',
      category: BadgeCategory.cave,
      tier: BadgeTier.diamant,
      assetPath: 'assets/images/badges/cave_scans.webp',
      requiredCount: 150,
      familyTitle: _caveScansTitle,
      title: Phrase('Encyclopédie Vivante', 'Living Encyclopedia'),
      description: Phrase('Scanner au moins 150 étiquettes.', 'Scan at least 150 wine labels.'),
      lore: Phrase(
        'Cent cinquante étiquettes lues : vous connaissez autant de domaines que certains cavistes.',
        'One hundred and fifty labels read: you know as many estates as a seasoned merchant.',
      ),
    ),

    WineBadge(
      id: 'cave_rangement_bronze',
      familyId: 'cave_rangement',
      category: BadgeCategory.cave,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/cave_rangement.webp',
      requiredCount: 5,
      familyTitle: _caveRangementTitle,
      title: Phrase('Premiers Casiers', 'First Racks'),
      description: Phrase('Ranger au moins 5 bouteilles dans un meuble.', 'Place at least 5 bottles in cellar furniture.'),
      lore: Phrase(
        'Chaque bouteille trouve sa case : fini les fouilles avant l\'apéritif.',
        'Every bottle finds its slot: no more digging around before dinner.',
      ),
    ),
    WineBadge(
      id: 'cave_rangement_argent',
      familyId: 'cave_rangement',
      category: BadgeCategory.cave,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/cave_rangement.webp',
      requiredCount: 25,
      familyTitle: _caveRangementTitle,
      title: Phrase('Cave Organisée', 'Organized Cellar'),
      description: Phrase('Ranger au moins 25 bouteilles dans un meuble.', 'Place at least 25 bottles in cellar furniture.'),
      lore: Phrase(
        'Vingt-cinq bouteilles repérées au casier près : vous savez toujours où tendre la main.',
        'Twenty-five bottles mapped to their slots: you always know right where to reach.',
      ),
    ),
    WineBadge(
      id: 'cave_rangement_or',
      familyId: 'cave_rangement',
      category: BadgeCategory.cave,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/cave_rangement.webp',
      requiredCount: 75,
      familyTitle: _caveRangementTitle,
      title: Phrase('Architecte de Cave', 'Cellar Architect'),
      description: Phrase('Ranger au moins 75 bouteilles dans un meuble.', 'Place at least 75 bottles in cellar furniture.'),
      lore: Phrase(
        'Soixante-quinze bouteilles alignées au cordeau : une rigueur de maître de chai.',
        'Seventy-five bottles lined up cleanly: true cellar-master precision.',
      ),
    ),

    WineBadge(
      id: 'cave_envies_bronze',
      familyId: 'cave_envies',
      category: BadgeCategory.cave,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/cave_envies.webp',
      requiredCount: 1,
      familyTitle: _caveEnviesTitle,
      title: Phrase('Première Envie', 'First Wishlist Find'),
      description: Phrase('Ajouter un vin dans votre liste d\'envies.', 'Add a wine to your wishlist.'),
      lore: Phrase(
        'Repérée et notée : si vous la croisez chez un caviste, Chatmelier vous préviendra.',
        'Spotted and saved: if you run into it at a wine shop, Chatmelier will alert you.',
      ),
    ),
    WineBadge(
      id: 'cave_envies_or',
      familyId: 'cave_envies',
      category: BadgeCategory.cave,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/cave_envies.webp',
      requiredCount: 10,
      familyTitle: _caveEnviesTitle,
      title: Phrase('Chasseur de Rêves', 'Dream Cellar Scout'),
      description: Phrase('Avoir au moins 10 vins dans votre liste d\'envies.', 'Have at least 10 wines in your wishlist.'),
      lore: Phrase(
        'Dix bouteilles rêvées sur votre carnet de chasse : de quoi inspirer bien des cadeaux.',
        'Ten dream bottles on your radar: plenty of inspiration for future finds.',
      ),
    ),

    WineBadge(
      id: 'cave_grands_formats_or',
      familyId: 'cave_grands_formats',
      category: BadgeCategory.cave,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/cave_grands_formats.webp',
      requiredCount: 1,
      familyTitle: _caveFormatTitle,
      title: Phrase('Format Royal', 'Royal Format'),
      description: Phrase('Posséder au moins un magnum ou grand format (> 75 cl) en cave.', 'Own at least one magnum or large format (> 75cl) in your cellar.'),
      lore: Phrase(
        'En magnum, le vin vieillit plus lentement et promet des soirées mémorables.',
        'In a magnum, wine ages more gracefully and promises unforgettable evenings.',
      ),
    ),

    // =========================================================================
    // 2. DÉGUSTATION & CONVIVIALITÉ (6 médaillons · 16 paliers)
    // =========================================================================
    WineBadge(
      id: 'degust_carnet_bronze',
      familyId: 'degust_carnet',
      category: BadgeCategory.degustation,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/degust_carnet.webp',
      requiredCount: 1,
      familyTitle: _degustCarnetTitle,
      title: Phrase('Premier Verre', 'First Glass'),
      description: Phrase('Enregistrer votre première dégustation.', 'Log your very first tasting.'),
      lore: Phrase(
        'Le premier verre noté : votre palais commence à raconter ce que vous aimez.',
        'Your first rated glass: your palate is starting to tell its story.',
      ),
    ),
    WineBadge(
      id: 'degust_carnet_argent',
      familyId: 'degust_carnet',
      category: BadgeCategory.degustation,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/degust_carnet.webp',
      requiredCount: 15,
      familyTitle: _degustCarnetTitle,
      title: Phrase('Fin Dégustateur', 'Keen Taster'),
      description: Phrase('Enregistrer au moins 15 dégustations.', 'Log at least 15 tastings.'),
      lore: Phrase(
        'Quinze dégustations consignées : vos goûts deviennent limpides pour le sommelier.',
        'Fifteen tastings recorded: your taste profile is getting sharp.',
      ),
    ),
    WineBadge(
      id: 'degust_carnet_or',
      familyId: 'degust_carnet',
      category: BadgeCategory.degustation,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/degust_carnet.webp',
      requiredCount: 50,
      familyTitle: _degustCarnetTitle,
      title: Phrase('Mémoire de Sommelier', 'Sommelier\'s Memory'),
      description: Phrase('Enregistrer au moins 50 dégustations.', 'Log at least 50 tastings.'),
      lore: Phrase(
        'Cinquante verres gardés en mémoire : un carnet d\'une richesse rare.',
        'Fifty glasses preserved: a tasting notebook of rare depth.',
      ),
    ),
    WineBadge(
      id: 'degust_carnet_diamant',
      familyId: 'degust_carnet',
      category: BadgeCategory.degustation,
      tier: BadgeTier.diamant,
      assetPath: 'assets/images/badges/degust_carnet.webp',
      requiredCount: 150,
      familyTitle: _degustCarnetTitle,
      title: Phrase('Grand Nez', 'Master Nose'),
      description: Phrase('Enregistrer au moins 150 dégustations.', 'Log at least 150 tastings.'),
      lore: Phrase(
        'Cent cinquante verres analysés : rares sont les palais aussi entraînés.',
        'One hundred and fifty glasses analysed: few palates are this finely tuned.',
      ),
    ),

    WineBadge(
      id: 'degust_excellence_bronze',
      familyId: 'degust_excellence',
      category: BadgeCategory.degustation,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/degust_excellence.webp',
      requiredCount: 1,
      familyTitle: _degustExcellenceTitle,
      title: Phrase('Premier Frisson', 'First Thrill'),
      description: Phrase('Donner une note d\'au moins 9/10 à une dégustation.', 'Award a rating of at least 9/10 to a tasting.'),
      lore: Phrase(
        'Un verre qui dépasse 9/10, c\'est la rencontre rare d\'un grand vin et du bon moment.',
        'A glass scoring 9/10 or above is the rare meeting of a great wine and the right moment.',
      ),
    ),
    WineBadge(
      id: 'degust_excellence_argent',
      familyId: 'degust_excellence',
      category: BadgeCategory.degustation,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/degust_excellence.webp',
      requiredCount: 5,
      familyTitle: _degustExcellenceTitle,
      title: Phrase('Collectionneur d\'Émotions', 'Collector of Emotions'),
      description: Phrase('Cumuler 5 dégustations notées au moins 9/10.', 'Log 5 tastings rated 9/10 or higher.'),
      lore: Phrase(
        'Cinq grands coups de cœur : vous reconnaissez d\'instinct les vins qui vous touchent.',
        'Five true standouts: you instinctively recognize the wines that move you.',
      ),
    ),
    WineBadge(
      id: 'degust_excellence_or',
      familyId: 'degust_excellence',
      category: BadgeCategory.degustation,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/degust_excellence.webp',
      requiredCount: 15,
      familyTitle: _degustExcellenceTitle,
      title: Phrase('Chercheur de Pépites', 'Golden Palate'),
      description: Phrase('Cumuler 15 dégustations notées au moins 9/10.', 'Log 15 tastings rated 9/10 or higher.'),
      lore: Phrase(
        'Quinze dégustations d\'exception : un flair redoutable pour les belles bouteilles.',
        'Fifteen extraordinary tastings: an uncanny instinct for great bottles.',
      ),
    ),

    WineBadge(
      id: 'degust_perfection_diamant',
      familyId: 'degust_perfection',
      category: BadgeCategory.degustation,
      tier: BadgeTier.diamant,
      assetPath: 'assets/images/badges/degust_perfection.webp',
      requiredCount: 1,
      familyTitle: _degustPerfectionTitle,
      title: Phrase('Le 10 Absolu', 'The Perfect 10'),
      description: Phrase('Attribuer la note parfaite de 10/10 à un vin inoubliable.', 'Award a perfect 10/10 to an unforgettable wine.'),
      lore: Phrase(
        'Un 10/10 ne se donne pas à la légère : celui-ci restera gravé dans votre mémoire.',
        'A 10/10 is never given lightly: this bottle will stay etched in your memory.',
      ),
    ),

    WineBadge(
      id: 'degust_dehors_bronze',
      familyId: 'degust_dehors',
      category: BadgeCategory.degustation,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/degust_dehors.webp',
      requiredCount: 1,
      familyTitle: _degustDehorsTitle,
      title: Phrase('Première Sortie', 'First Night Out'),
      description: Phrase('Noter un vin dégusté à l\'extérieur ou scanner une carte des vins.', 'Log a wine tasted out or scan a restaurant wine list.'),
      lore: Phrase(
        'Pas besoin d\'une cave immense pour aimer le vin : un bon bistrot suffit.',
        'No need for a huge cellar to love wine: a great bistro is all it takes.',
      ),
    ),
    WineBadge(
      id: 'degust_dehors_argent',
      familyId: 'degust_dehors',
      category: BadgeCategory.degustation,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/degust_dehors.webp',
      requiredCount: 10,
      familyTitle: _degustDehorsTitle,
      title: Phrase('Habitué des Bonnes Tables', 'Bistro Regular'),
      description: Phrase('Cumuler 10 vins goûtés dehors ou cartes des vins scannées.', 'Reach 10 wines tasted out or restaurant menus scanned.'),
      lore: Phrase(
        'Dix découvertes hors les murs : votre meilleur carnet d\'adresses s\'écrit verre en main.',
        'Ten discoveries out on the town: your best address book is written glass in hand.',
      ),
    ),
    WineBadge(
      id: 'degust_dehors_or',
      familyId: 'degust_dehors',
      category: BadgeCategory.degustation,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/degust_dehors.webp',
      requiredCount: 30,
      familyTitle: _degustDehorsTitle,
      title: Phrase('Épicurien Nomade', 'Nomadic Epicure'),
      description: Phrase('Cumuler 30 vins goûtés dehors ou cartes des vins scannées.', 'Reach 30 wines tasted out or restaurant menus scanned.'),
      lore: Phrase(
        'Trente sorties viticoles : du bar à vins au grand restaurant, aucune carte ne vous intimide.',
        'Thirty outings: from wine bars to fine dining, no wine list intimidates you.',
      ),
    ),

    WineBadge(
      id: 'degust_convive_bronze',
      familyId: 'degust_convive',
      category: BadgeCategory.degustation,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/degust_convive.webp',
      requiredCount: 1,
      familyTitle: _degustConviveTitle,
      title: Phrase('Esprit de Partage', 'Spirit of Sharing'),
      description: Phrase('Partager une dégustation avec des convives ou offrir une bouteille.', 'Share a tasting with guests or gift a bottle.'),
      lore: Phrase(
        'Un bon vin est toujours meilleur quand les verres tintent ensemble.',
        'A good wine always tastes better when glasses clink together.',
      ),
    ),
    WineBadge(
      id: 'degust_convive_or',
      familyId: 'degust_convive',
      category: BadgeCategory.degustation,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/degust_convive.webp',
      requiredCount: 10,
      familyTitle: _degustConviveTitle,
      title: Phrase('Hôte d\'Exception', 'Generous Host'),
      description: Phrase('Cumuler 10 moments partagés (dégustations à plusieurs ou cadeaux).', 'Reach 10 shared moments (group tastings or gifted bottles).'),
      lore: Phrase(
        'Dix tablées ou présents : votre cave a le cœur sur la main.',
        'Ten gatherings or gifts: your cellar has a generous heart.',
      ),
    ),

    WineBadge(
      id: 'degust_aveugle_bronze',
      familyId: 'degust_aveugle',
      category: BadgeCategory.degustation,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/degust_aveugle.webp',
      requiredCount: 1,
      familyTitle: _degustAveugleTitle,
      title: Phrase('Sans l\'Étiquette', 'No Label Needed'),
      description: Phrase('Réaliser votre première dégustation à l\'aveugle.', 'Complete your first blind tasting.'),
      lore: Phrase(
        'Sans le prestige de l\'étiquette, seul parle le vin dans le verre.',
        'Without the prestige of the label, only the wine in the glass speaks.',
      ),
    ),
    WineBadge(
      id: 'degust_aveugle_argent',
      familyId: 'degust_aveugle',
      category: BadgeCategory.degustation,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/degust_aveugle.webp',
      requiredCount: 5,
      familyTitle: _degustAveugleTitle,
      title: Phrase('Palais Affranchi', 'Unbiased Palate'),
      description: Phrase('Réaliser au moins 5 dégustations à l\'aveugle.', 'Complete at least 5 blind tastings.'),
      lore: Phrase(
        'Cinq verres jugés uniquement au nez et en bouche : la vraie liberté du dégustateur.',
        'Five glasses judged solely by nose and palate: true tasting freedom.',
      ),
    ),
    WineBadge(
      id: 'degust_aveugle_or',
      familyId: 'degust_aveugle',
      category: BadgeCategory.degustation,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/degust_aveugle.webp',
      requiredCount: 15,
      familyTitle: _degustAveugleTitle,
      title: Phrase('Maître de l\'Aveugle', 'Blind Tasting Master'),
      description: Phrase('Réaliser au moins 15 dégustations à l\'aveugle.', 'Complete at least 15 blind tastings.'),
      lore: Phrase(
        'Quinze dégustations à l\'aveugle : le juge le plus honnête qui soit.',
        'Fifteen blind tastings: the most honest judge there is.',
      ),
    ),

    // =========================================================================
    // 3. TERROIRS & GARDE (8 médaillons · 23 paliers)
    // =========================================================================
    WineBadge(
      id: 'explo_pays_bronze',
      familyId: 'explo_pays',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_pays.webp',
      requiredCount: 2,
      familyTitle: _exploPaysTitle,
      title: Phrase('Curieux des Frontières', 'Border Crosser'),
      description: Phrase('Avoir en cave ou dégusté des vins de 2 pays différents.', 'Stock or taste wines from 2 different countries.'),
      lore: Phrase(
        'Deux pays déjà dans vos verres : le voyage œnologique ne fait que commencer.',
        'Two countries already in your glass: the wine journey has just begun.',
      ),
    ),
    WineBadge(
      id: 'explo_pays_argent',
      familyId: 'explo_pays',
      category: BadgeCategory.exploration,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/explo_pays.webp',
      requiredCount: 5,
      familyTitle: _exploPaysTitle,
      title: Phrase('Grand Voyageur', 'Wine Traveller'),
      description: Phrase('Avoir en cave ou dégusté des vins de 5 pays différents.', 'Stock or taste wines from 5 different countries.'),
      lore: Phrase(
        'Cinq pays dans vos verres : de l\'Ancien au Nouveau Monde, votre palais voyage loin.',
        'Five countries in your glasses: from Old to New World, your palate travels far.',
      ),
    ),
    WineBadge(
      id: 'explo_pays_or',
      familyId: 'explo_pays',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_pays.webp',
      requiredCount: 10,
      familyTitle: _exploPaysTitle,
      title: Phrase('Atlas Viticole', 'World Wine Atlas'),
      description: Phrase('Avoir en cave ou dégusté des vins de 10 pays différents.', 'Stock or taste wines from 10 different countries.'),
      lore: Phrase(
        'Dix pays représentés : un véritable tour du monde des vignobles.',
        'Ten countries represented: a true grand tour of world vineyards.',
      ),
    ),

    WineBadge(
      id: 'explo_regions_bronze',
      familyId: 'explo_regions',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_regions.webp',
      requiredCount: 3,
      familyTitle: _exploRegionsTitle,
      title: Phrase('Route des Vins', 'Wine Route'),
      description: Phrase('Explorer au moins 3 régions viticoles distinctes.', 'Explore at least 3 distinct wine regions.'),
      lore: Phrase(
        'Trois régions déjà goûtées : chaque sol raconte une autre musique.',
        'Three regions already tasted: every soil plays a different melody.',
      ),
    ),
    WineBadge(
      id: 'explo_regions_argent',
      familyId: 'explo_regions',
      category: BadgeCategory.exploration,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/explo_regions.webp',
      requiredCount: 8,
      familyTitle: _exploRegionsTitle,
      title: Phrase('Arpenteur de Terroirs', 'Terroir Roamer'),
      description: Phrase('Explorer au moins 8 régions viticoles distinctes.', 'Explore at least 8 distinct wine regions.'),
      lore: Phrase(
        'Huit terroirs différents : de la fraîcheur septentrionale au soleil méditerranéen.',
        'Eight distinct terroirs: from cool northern slopes to sun-drenched hills.',
      ),
    ),
    WineBadge(
      id: 'explo_regions_or',
      familyId: 'explo_regions',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_regions.webp',
      requiredCount: 15,
      familyTitle: _exploRegionsTitle,
      title: Phrase('Cartographe du Vignoble', 'Vineyard Cartographer'),
      description: Phrase('Explorer au moins 15 régions viticoles distinctes.', 'Explore at least 15 distinct wine regions.'),
      lore: Phrase(
        'Quinze régions viticoles au compteur : votre palais connaît sa géographie sur le bout des lèvres.',
        'Fifteen wine regions counted: your palate knows its geography by heart.',
      ),
    ),

    WineBadge(
      id: 'explo_cepages_bronze',
      familyId: 'explo_cepages',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_cepages.webp',
      requiredCount: 4,
      familyTitle: _exploCepagesTitle,
      title: Phrase('Apprenti Cépages', 'Grape Apprentice'),
      description: Phrase('Découvrir au moins 4 cépages différents.', 'Discover at least 4 different grape varieties.'),
      lore: Phrase(
        'Quatre cépages déjà rencontrés : chaque raisin imprime sa signature dans le verre.',
        'Four grape varieties met: each grape stamps its own signature in the glass.',
      ),
    ),
    WineBadge(
      id: 'explo_cepages_argent',
      familyId: 'explo_cepages',
      category: BadgeCategory.exploration,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/explo_cepages.webp',
      requiredCount: 12,
      familyTitle: _exploCepagesTitle,
      title: Phrase('Curieux de la Vigne', 'Vine Enthusiast'),
      description: Phrase('Découvrir au moins 12 cépages différents.', 'Discover at least 12 different grape varieties.'),
      lore: Phrase(
        'Douze cépages explorés : vous sortez déjà largement des sentiers battus.',
        'Twelve grape varieties explored: you are well beyond the usual suspects.',
      ),
    ),
    WineBadge(
      id: 'explo_cepages_or',
      familyId: 'explo_cepages',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_cepages.webp',
      requiredCount: 25,
      familyTitle: _exploCepagesTitle,
      title: Phrase('Maître Ampélographe', 'Master Ampelographer'),
      description: Phrase('Découvrir au moins 25 cépages différents.', 'Discover at least 25 different grape varieties.'),
      lore: Phrase(
        'Vingt-cinq cépages au compteur : des grands classiques aux variétés autochtones rares.',
        'Twenty-five grape varieties counted: from noble classics to rare indigenous gems.',
      ),
    ),

    WineBadge(
      id: 'explo_vieux_bronze',
      familyId: 'explo_vieux',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_vieux.webp',
      requiredCount: 5,
      familyTitle: _exploVieuxTitle,
      title: Phrase('Première Garde (5 ans)', 'First Aging (5 yrs)'),
      description: Phrase('Avoir en cave ou dégusté un millésime d\'au moins 5 ans.', 'Stock or taste a vintage at least 5 years old.'),
      lore: Phrase(
        'Cinq ans déjà : les tanins s\'assouplissent et le fruit gagne en nuances.',
        'Five years already: tannins soften and the fruit gains depth.',
      ),
    ),
    WineBadge(
      id: 'explo_vieux_argent',
      familyId: 'explo_vieux',
      category: BadgeCategory.exploration,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/explo_vieux.webp',
      requiredCount: 12,
      familyTitle: _exploVieuxTitle,
      title: Phrase('Patience de 12 Ans', 'Twelve Years of Patience'),
      description: Phrase('Avoir en cave ou dégusté un millésime d\'au moins 12 ans.', 'Stock or taste a vintage at least 12 years old.'),
      lore: Phrase(
        'Douze années de patience : les arômes tertiaires commencent à raconter leur histoire.',
        'Twelve years of patience: tertiary aromas are starting to tell their story.',
      ),
    ),
    WineBadge(
      id: 'explo_vieux_or',
      familyId: 'explo_vieux',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_vieux.webp',
      requiredCount: 20,
      familyTitle: _exploVieuxTitle,
      title: Phrase('Millésime de Légende', 'Historic Vintage'),
      description: Phrase('Avoir en cave ou dégusté un millésime d\'au moins 20 ans.', 'Stock or taste a vintage at least 20 years old.'),
      lore: Phrase(
        'Vingt ans d\'âge : ouvrir une telle bouteille, c\'est déboucher une capsule temporelle.',
        'Twenty years old: pulling that cork is opening a time capsule.',
      ),
    ),
    WineBadge(
      id: 'explo_vieux_diamant',
      familyId: 'explo_vieux',
      category: BadgeCategory.exploration,
      tier: BadgeTier.diamant,
      assetPath: 'assets/images/badges/explo_vieux.webp',
      requiredCount: 30,
      familyTitle: _exploVieuxTitle,
      title: Phrase('Trésor de 30 Ans', '30-Year Treasure'),
      description: Phrase('Avoir en cave ou dégusté un millésime d\'au moins 30 ans.', 'Stock or taste a vintage at least 30 years old.'),
      lore: Phrase(
        'Trente ans d\'histoire dans un verre : un privilège rare de collectionneur.',
        'Thirty years of history in a glass: a rare collector\'s privilege.',
      ),
    ),

    WineBadge(
      id: 'explo_palette_bronze',
      familyId: 'explo_palette',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_palette.webp',
      requiredCount: 3,
      familyTitle: _exploPaletteTitle,
      title: Phrase('Trio de Couleurs', 'Color Trio'),
      description: Phrase('Explorer au moins 3 styles différents (rouge, blanc, rosé, bulles…).', 'Explore at least 3 wine styles (red, white, rosé, sparkling…).'),
      lore: Phrase(
        'Rouge, blanc, bulles ou rosé : votre curiosité ne se cantonne pas à une seule robe.',
        'Red, white, bubbles or rosé: your curiosity refuses to stick to one color.',
      ),
    ),
    WineBadge(
      id: 'explo_palette_or',
      familyId: 'explo_palette',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_palette.webp',
      requiredCount: 5,
      familyTitle: _exploPaletteTitle,
      title: Phrase('Arc-en-Ciel du Sommelier', 'Sommelier\'s Rainbow'),
      description: Phrase('Explorer 5 styles (rouge, blanc, rosé, effervescent, doux ou spiritueux).', 'Explore 5 styles (red, white, rosé, sparkling, sweet or spirits).'),
      lore: Phrase(
        'De l\'apéritif pétillant au digestif, toute la palette du sommelier répond présent.',
        'From sparkling aperitif to digestif, the entire sommelier palette is present.',
      ),
    ),

    WineBadge(
      id: 'explo_apogee_bronze',
      familyId: 'explo_apogee',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_apogee.webp',
      requiredCount: 1,
      familyTitle: _exploApogeeTitle,
      title: Phrase('Ouvert à l\'Apogée', 'Opened at Peak'),
      description: Phrase('Boire une bouteille de la cave en pleine apogée.', 'Drink a cellar bottle right at its peak.'),
      lore: Phrase(
        'Ni trop tôt, ni trop tard : vous avez saisi le moment juste.',
        'Neither too early nor too late: you caught the exact right moment.',
      ),
    ),
    WineBadge(
      id: 'explo_apogee_or',
      familyId: 'explo_apogee',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_apogee.webp',
      requiredCount: 10,
      familyTitle: _exploApogeeTitle,
      title: Phrase('Maître de l\'Apogée', 'Master of Timing'),
      description: Phrase('Boire 10 bouteilles de la cave en pleine apogée.', 'Drink 10 cellar bottles right at their peak.'),
      lore: Phrase(
        'Dix bouteilles débouchées au sommet de leur équilibre : la vraie science de la garde.',
        'Ten bottles uncorked at the height of their harmony: the true art of cellaring.',
      ),
    ),

    WineBadge(
      id: 'explo_grands_crus_bronze',
      familyId: 'explo_grands_crus',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_grands_crus.webp',
      requiredCount: 1,
      familyTitle: _exploGrandsCrusTitle,
      title: Phrase('Premier Prestige', 'First Prestige'),
      description: Phrase('Avoir en cave ou dégusté un Grand Cru, Premier Cru ou Cru Classé.', 'Stock or taste a Grand Cru, Premier Cru, or classified growth.'),
      lore: Phrase(
        'Une première grande étiquette : le genre de bouteille qu\'on ouvre pour marquer le coup.',
        'A first prestigious label: the kind of bottle you open to mark an occasion.',
      ),
    ),
    WineBadge(
      id: 'explo_grands_crus_argent',
      familyId: 'explo_grands_crus',
      category: BadgeCategory.exploration,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/explo_grands_crus.webp',
      requiredCount: 5,
      familyTitle: _exploGrandsCrusTitle,
      title: Phrase('Amateur de Crus Classés', 'Fine Wine Lover'),
      description: Phrase('Cumuler 5 Grands Crus, Premiers Crus ou Crus Classés.', 'Reach 5 Grands Crus, Premiers Crus, or classified growths.'),
      lore: Phrase(
        'Cinq grands noms réunis : votre cave commence à avoir sérieusement fière allure.',
        'Five noble names gathered: your collection is looking seriously impressive.',
      ),
    ),
    WineBadge(
      id: 'explo_grands_crus_or',
      familyId: 'explo_grands_crus',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_grands_crus.webp',
      requiredCount: 15,
      familyTitle: _exploGrandsCrusTitle,
      title: Phrase('Garde des Grands Crus', 'Grand Cru Guardian'),
      description: Phrase('Cumuler 15 Grands Crus, Premiers Crus ou Crus Classés.', 'Reach 15 Grands Crus, Premiers Crus, or classified growths.'),
      lore: Phrase(
        'Quinze grands crus : le tastevin d\'honneur vous revient sans discussion.',
        'Fifteen great growths: the honorary tastevin belongs to you.',
      ),
    ),

    WineBadge(
      id: 'explo_bulles_bronze',
      familyId: 'explo_bulles',
      category: BadgeCategory.exploration,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/explo_bulles.webp',
      requiredCount: 1,
      familyTitle: _exploBullesTitle,
      title: Phrase('Premières Bulles', 'First Bubbles'),
      description: Phrase('Avoir en cave ou dégusté un champagne, crémant ou effervescent.', 'Stock or taste a champagne, crémant, or sparkling wine.'),
      lore: Phrase(
        'Il y a toujours une bonne raison de faire sauter un bouchon.',
        'There is always a good reason to pop a cork.',
      ),
    ),
    WineBadge(
      id: 'explo_bulles_argent',
      familyId: 'explo_bulles',
      category: BadgeCategory.exploration,
      tier: BadgeTier.argent,
      assetPath: 'assets/images/badges/explo_bulles.webp',
      requiredCount: 5,
      familyTitle: _exploBullesTitle,
      title: Phrase('Amateur d\'Effervescence', 'Sparkling Fan'),
      description: Phrase('Cumuler 5 vins effervescents en cave ou en dégustation.', 'Reach 5 sparkling wines stocked or tasted.'),
      lore: Phrase(
        'Cinq cuvées pétillantes : vous savez cultiver l\'art de célébrer.',
        'Five sparkling bottles: you certainly know how to celebrate.',
      ),
    ),
    WineBadge(
      id: 'explo_bulles_or',
      familyId: 'explo_bulles',
      category: BadgeCategory.exploration,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/explo_bulles.webp',
      requiredCount: 15,
      familyTitle: _exploBullesTitle,
      title: Phrase('Prince des Bulles', 'Prince of Bubbles'),
      description: Phrase('Cumuler 15 vins effervescents en cave ou en dégustation.', 'Reach 15 sparkling wines stocked or tasted.'),
      lore: Phrase(
        'Quinze effervescents au compteur : des blancs de blancs aux beaux crémants de terroir.',
        'Fifteen sparklers counted: from blanc de blancs to crisp terroir crémants.',
      ),
    ),

    // =========================================================================
    // 4. AUTODÉRISION / BADGES NÉGATIFS (6 médaillons · 11 paliers)
    // =========================================================================
    WineBadge(
      id: 'neg_piquette_bronze',
      familyId: 'neg_piquette',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.bronze,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_piquette.webp',
      requiredCount: 1,
      familyTitle: _negPiquetteTitle,
      title: Phrase('Promo du Rayon Bas', 'Bottom-Shelf Bargain'),
      description: Phrase('Ajouter ou déguster un vin acheté moins de 5 €.', 'Add or taste a wine bought for under €5.'),
      lore: Phrase(
        'À moins de 5 €, le verre et le bouchon pèsent presque autant que le jus. Zéro snobisme !',
        'Under €5, the glass and cork cost nearly as much as the wine. Zero snobbery!',
      ),
    ),
    WineBadge(
      id: 'neg_piquette_or',
      familyId: 'neg_piquette',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.or,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_piquette.webp',
      requiredCount: 5,
      familyTitle: _negPiquetteTitle,
      title: Phrase('Roi du Fond de Rayon', 'King of the Bargain Bin'),
      description: Phrase('Cumuler au moins 5 bouteilles achetées moins de 5 €.', 'Collect at least 5 bottles priced under €5.'),
      lore: Phrase(
        'Cinq trouvailles sous les 5 € : vous défendez vaillamment la démocratisation du vin.',
        'Five finds under €5: you bravely champion budget-friendly drinking.',
      ),
    ),

    WineBadge(
      id: 'neg_fiasco_bronze',
      familyId: 'neg_fiasco',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.bronze,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_fiasco.webp',
      requiredCount: 1,
      familyTitle: _negFiascoTitle,
      title: Phrase('Dégustation Ratée', 'Tasting Gone Wrong'),
      description: Phrase('Mettre une note sévère (≤ 3,5/10) à une dégustation.', 'Give a harsh rating (≤ 3.5/10) to a tasting.'),
      lore: Phrase(
        'Aïe… Au moins, Chatmelier saura ne plus jamais vous recommander ce style !',
        'Ouch… At least Chatmelier now knows never to suggest that style again!',
      ),
    ),
    WineBadge(
      id: 'neg_fiasco_argent',
      familyId: 'neg_fiasco',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.argent,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_fiasco.webp',
      requiredCount: 3,
      familyTitle: _negFiascoTitle,
      title: Phrase('Aimant à Déceptions', 'Disappointment Magnet'),
      description: Phrase('Cumuler 3 dégustations notées ≤ 3,5/10.', 'Log 3 tastings rated ≤ 3.5/10.'),
      lore: Phrase(
        'Trois verres qui ont fait grimacer le Chatmelier : votre franchise force le respect.',
        'Three glasses that made Chatmelier wince: your honesty commands respect.',
      ),
    ),
    WineBadge(
      id: 'neg_fiasco_or',
      familyId: 'neg_fiasco',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.or,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_fiasco.webp',
      requiredCount: 8,
      familyTitle: _negFiascoTitle,
      title: Phrase('Critique Impitoyable', 'Merciless Critic'),
      description: Phrase('Cumuler 8 dégustations notées ≤ 3,5/10.', 'Log 8 tastings rated ≤ 3.5/10.'),
      lore: Phrase(
        'Huit cartons rouges : personne n\'ose plus vous servir un vin médiocre en cachette.',
        'Eight red cards: nobody dares pour you a mediocre wine anymore.',
      ),
    ),

    WineBadge(
      id: 'neg_bouchonne_bronze',
      familyId: 'neg_bouchonne',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.bronze,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_bouchonne.webp',
      requiredCount: 1,
      familyTitle: _negBouchonneTitle,
      title: Phrase('Bouchonné mais Vaillant', 'Corked but Brave'),
      description: Phrase('Rencontrer un vin défectueux (bouchonné, oxydé ou réduit).', 'Encounter a faulty wine (corked, oxidized, or reduced).'),
      lore: Phrase(
        'Le fameux parfum de carton mouillé : le rite de passage de tout amateur de vin.',
        'That unmistakable wet-cardboard whiff: every wine lover\'s rite of passage.',
      ),
    ),
    WineBadge(
      id: 'neg_bouchonne_or',
      familyId: 'neg_bouchonne',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.or,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_bouchonne.webp',
      requiredCount: 3,
      familyTitle: _negBouchonneTitle,
      title: Phrase('Aimant à TCA', 'TCA Magnet'),
      description: Phrase('Subir au moins 3 bouteilles défectueuses ou bouchonnées.', 'Suffer at least 3 faulty or corked bottles.'),
      lore: Phrase(
        'Trois bouteilles touchées par la malchance du liège : la roue va forcément tourner !',
        'Three bottles hit by bad cork luck: your streak is bound to turn around!',
      ),
    ),

    WineBadge(
      id: 'neg_vinaigre_argent',
      familyId: 'neg_vinaigre',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.argent,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_vinaigre.webp',
      requiredCount: 1,
      familyTitle: _negVinaigreTitle,
      title: Phrase('Vinaigre Impérial', 'Imperial Vinegar'),
      description: Phrase('Garder en cave ou boire une bouteille dont l\'apogée est dépassée.', 'Keep or drink a bottle past its drinking window.'),
      lore: Phrase(
        'Oubliée un peu trop longtemps au fond du casier… Parfaite pour la curiosité (ou la vinaigrette).',
        'Forgotten a little too long at the back of the rack… Great for curiosity (or salad dressing).',
      ),
    ),

    WineBadge(
      id: 'neg_impatient_bronze',
      familyId: 'neg_impatient',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.bronze,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_impatient.webp',
      requiredCount: 1,
      familyTitle: _negImpatientTitle,
      title: Phrase('Trop Pressé d\'Ouvrir', 'Opened Too Soon'),
      description: Phrase('Boire une bouteille de la cave avant le début de sa fenêtre de garde.', 'Drink a cellar bottle before its drinking window opens.'),
      lore: Phrase(
        'Elle demandait encore quelques années de sommeil, mais la tentation était trop forte.',
        'It still asked for a few more years of rest, yet temptation won the night.',
      ),
    ),

    WineBadge(
      id: 'neg_plantage_bronze',
      familyId: 'neg_plantage',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.bronze,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_plantage.webp',
      requiredCount: 1,
      familyTitle: _negPlantageTitle,
      title: Phrase('Oups du Sommelier', 'Sommelier Slip-Up'),
      description: Phrase('Noter ≤ 4,5/10 un vin que Chatmelier vous annonçait à ≥ 75 %.', 'Rate ≤ 4.5/10 a wine Chatmelier predicted at ≥ 75%.'),
      lore: Phrase(
        'Promis, le Chatmelier prend note et ajuste sa boussole : même un sommelier peut se tromper !',
        'Promise, Chatmelier takes notes and recalibrates: even a sommelier can miss once!',
      ),
    ),
    WineBadge(
      id: 'neg_plantage_or',
      familyId: 'neg_plantage',
      category: BadgeCategory.autoderision,
      tier: BadgeTier.or,
      isNegative: true,
      assetPath: 'assets/images/badges/neg_plantage.webp',
      requiredCount: 3,
      familyTitle: _negPlantageTitle,
      title: Phrase('Palais Indomptable', 'Untamable Palate'),
      description: Phrase('Contredire 3 fois une prédiction ≥ 75 % par une note ≤ 4,5/10.', 'Contradict a ≥ 75% prediction 3 times with a rating ≤ 4.5/10.'),
      lore: Phrase(
        'Votre palais refuse décidément de rentrer dans les cases — et c\'est très bien comme ça.',
        'Your palate stubbornly refuses to fit in a box — and honestly, fair enough.',
      ),
    ),

    // =========================================================================
    // 5. FÊTES & SAISONS (6 médaillons · 12 paliers)
    // =========================================================================
    WineBadge(
      id: 'fete_noel_bronze',
      familyId: 'fete_noel',
      category: BadgeCategory.fetes,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/fete_noel.webp',
      requiredCount: 1,
      familyTitle: _feteNoelTitle,
      title: Phrase('Verre au Pied du Sapin', 'Glass by the Tree'),
      description: Phrase('Noter une dégustation pendant Noël (24–26 décembre).', 'Log a tasting during Christmas (Dec 24–26).'),
      lore: Phrase(
        'Le Chatmelier sort son bonnet et sa barbe blanche pour célébrer votre table de Noël.',
        'Chatmelier puts on his Santa hat and white beard to toast your Christmas table.',
      ),
    ),
    WineBadge(
      id: 'fete_noel_or',
      familyId: 'fete_noel',
      category: BadgeCategory.fetes,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/fete_noel.webp',
      requiredCount: 3,
      familyTitle: _feteNoelTitle,
      title: Phrase('Père Noël Sommelier', 'Santa Sommelier'),
      description: Phrase('Noter au moins 3 dégustations pendant Noël.', 'Log at least 3 tastings during Christmas.'),
      lore: Phrase(
        'Trois belles bouteilles partagées sous le sapin : la magie des fêtes coule à merveille.',
        'Three memorable bottles shared under the tree: holiday magic poured to perfection.',
      ),
    ),

    WineBadge(
      id: 'fete_nouvel_an_bronze',
      familyId: 'fete_nouvel_an',
      category: BadgeCategory.fetes,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/fete_nouvel_an.webp',
      requiredCount: 1,
      familyTitle: _feteNouvelAnTitle,
      title: Phrase('Premier Toast de l\'An', 'First Toast of the Year'),
      description: Phrase('Noter une dégustation à la Saint-Sylvestre ou au Nouvel An (31 déc.–1er jan.).', 'Log a tasting on New Year\'s Eve or New Year\'s Day (Dec 31–Jan 1).'),
      lore: Phrase(
        'À minuit tapant, la meilleure résolution reste une belle bouteille bien accompagnée.',
        'At the stroke of midnight, the finest resolution is a great bottle in good company.',
      ),
    ),
    WineBadge(
      id: 'fete_nouvel_an_or',
      familyId: 'fete_nouvel_an',
      category: BadgeCategory.fetes,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/fete_nouvel_an.webp',
      requiredCount: 3,
      familyTitle: _feteNouvelAnTitle,
      title: Phrase('Maître du Réveillon', 'Master of Midnight'),
      description: Phrase('Noter au moins 3 dégustations de Nouvel An.', 'Log at least 3 New Year tastings.'),
      lore: Phrase(
        'Les années passent, les bulles et grands millésimes restent gravés dans votre journal.',
        'Years roll by, yet great bubbles and vintages stay etched in your tasting journal.',
      ),
    ),

    WineBadge(
      id: 'fete_saint_valentin_bronze',
      familyId: 'fete_saint_valentin',
      category: BadgeCategory.fetes,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/fete_saint_valentin.webp',
      requiredCount: 1,
      familyTitle: _feteSaintValentinTitle,
      title: Phrase('Tête-à-Tête', 'Candlelit Toast'),
      description: Phrase('Noter une dégustation le jour de la Saint-Valentin (14 février).', 'Log a tasting on Valentine\'s Day (Feb 14).'),
      lore: Phrase(
        'Deux verres, une lueur de bougie et une cuvée choisie avec cœur.',
        'Two glasses, warm candlelight, and a cuvée chosen from the heart.',
      ),
    ),
    WineBadge(
      id: 'fete_saint_valentin_or',
      familyId: 'fete_saint_valentin',
      category: BadgeCategory.fetes,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/fete_saint_valentin.webp',
      requiredCount: 3,
      familyTitle: _feteSaintValentinTitle,
      title: Phrase('Coup de Foudre en Cave', 'Cellar Romance'),
      description: Phrase('Noter au moins 3 dégustations de Saint-Valentin.', 'Log at least 3 Valentine\'s Day tastings.'),
      lore: Phrase(
        'Une tradition de 14 février que le Chatmelier approuve avec une rose au sabot.',
        'A February 14 tradition Chatmelier salutes with a crimson rose in hoof.',
      ),
    ),

    WineBadge(
      id: 'fete_paques_bronze',
      familyId: 'fete_paques',
      category: BadgeCategory.fetes,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/fete_paques.webp',
      requiredCount: 1,
      familyTitle: _fetePaquesTitle,
      title: Phrase('Table de Printemps', 'Spring Feast'),
      description: Phrase('Noter une dégustation le dimanche ou le lundi de Pâques.', 'Log a tasting on Easter Sunday or Easter Monday.'),
      lore: Phrase(
        'Printemps, grande tablée et belle bouteille : la meilleure des chasses aux trésors.',
        'Springtime, a lively table, and a fine bottle: the finest treasure hunt of all.',
      ),
    ),
    WineBadge(
      id: 'fete_paques_or',
      familyId: 'fete_paques',
      category: BadgeCategory.fetes,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/fete_paques.webp',
      requiredCount: 3,
      familyTitle: _fetePaquesTitle,
      title: Phrase('Panier de Grands Crus', 'Grand Cru Basket'),
      description: Phrase('Noter au moins 3 dégustations de Pâques.', 'Log at least 3 Easter tastings.'),
      lore: Phrase(
        'Chaque printemps, votre cave ressort ses plus belles pépites pour célébrer Pâques.',
        'Every spring, your cellar brings out its brightest gems for Easter.',
      ),
    ),

    WineBadge(
      id: 'fete_halloween_bronze',
      familyId: 'fete_halloween',
      category: BadgeCategory.fetes,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/fete_halloween.webp',
      requiredCount: 1,
      familyTitle: _feteHalloweenTitle,
      title: Phrase('Philtre Pourpre', 'Crimson Elixir'),
      description: Phrase('Noter une dégustation le soir d\'Halloween (31 octobre).', 'Log a tasting on Halloween (Oct 31).'),
      lore: Phrase(
        'Même les vampires préfèrent un grand rouge soyeux au clair de lune du 31 octobre.',
        'Even vampires prefer a silky red poured beneath the October 31 moon.',
      ),
    ),
    WineBadge(
      id: 'fete_halloween_or',
      familyId: 'fete_halloween',
      category: BadgeCategory.fetes,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/fete_halloween.webp',
      requiredCount: 3,
      familyTitle: _feteHalloweenTitle,
      title: Phrase('Sommelier de Minuit', 'Midnight Sommelier'),
      description: Phrase('Noter au moins 3 dégustations d\'Halloween.', 'Log at least 3 Halloween tastings.'),
      lore: Phrase(
        'Citrouilles, bougies et cuvées ensorcelantes : Halloween a trouvé son maître de chai.',
        'Pumpkins, candlelight, and spellbinding cuvées: Halloween has found its cellar master.',
      ),
    ),

    WineBadge(
      id: 'fete_beaujolais_bronze',
      familyId: 'fete_beaujolais',
      category: BadgeCategory.fetes,
      tier: BadgeTier.bronze,
      assetPath: 'assets/images/badges/fete_beaujolais.webp',
      requiredCount: 1,
      familyTitle: _feteBeaujolaisTitle,
      title: Phrase('Esprit Primeur', 'Primeur Spirit'),
      description: Phrase('Noter une dégustation lors de la fête du Beaujolais Nouveau (3ᵉ jeudi de nov.).', 'Log a tasting during Beaujolais Nouveau weekend (3rd Thursday of Nov).'),
      lore: Phrase(
        'Le 3ᵉ jeudi de novembre, le verre se lève pour célébrer la nouvelle récolte.',
        'On the third Thursday of November, glasses rise to celebrate the new harvest.',
      ),
    ),
    WineBadge(
      id: 'fete_beaujolais_or',
      familyId: 'fete_beaujolais',
      category: BadgeCategory.fetes,
      tier: BadgeTier.or,
      assetPath: 'assets/images/badges/fete_beaujolais.webp',
      requiredCount: 3,
      familyTitle: _feteBeaujolaisTitle,
      title: Phrase('Ambassadeur du 3ᵉ Jeudi', 'Third-Thursday Ambassador'),
      description: Phrase('Noter au moins 3 dégustations lors du Beaujolais Nouveau.', 'Log at least 3 tastings during Beaujolais Nouveau.'),
      lore: Phrase(
        'Béret vissé, verre levé : aucun mois de novembre ne passe sans célébrer le vin nouveau.',
        'Beret tilted, glass raised: no November passes without toasting the new vintage.',
      ),
    ),
  ];

  /// Identifiants ordonnés des 31 familles de badges.
  static List<String> get familyIds {
    final vus = <String>{};
    return [for (final b in allBadges) if (vus.add(b.familyId)) b.familyId];
  }
}
