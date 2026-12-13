import 'wine_world_model.dart';

/// Allemagne, Autriche, Hongrie, Grèce, Angleterre.
///
/// Le riesling germanique et le Tokaji sont les deux catégories dont la longévité est le
/// plus souvent sous-estimée : on les prend pour des blancs, alors qu'un Riesling Auslese
/// et un Aszú vivent plus longtemps que la plupart des rouges.
const List<RegionVin> regionsEurope = [
  // ═══════════════ ALLEMAGNE ═══════════════
  RegionVin(
    id: 'de_mosel',
    pays: 'Allemagne',
    nom: 'Mosel',
    elevages: {'white': Elevage(ContenantElevage.foudre, 8)},
    alias: ['mosella', 'mosel', 'moselle', 'saar', 'ruwer', 'bernkastel', 'piesport',
      'wehlen', 'urzig', 'graach'],
    cepages: ['Riesling'],
    longevites: {
      'white': AgingProfile(id: 'mosel', libelle: 'Riesling de Mosel',
          debut: 1, picDebut: 3, picFin: 14, fin: 22),
      'sweet': AgingProfile(id: 'mosel_doux', libelle: 'Riesling doux',
          debut: 3, picDebut: 10, picFin: 35, fin: 60),
    },
    references: [
      // 13/12 : les 70 ans visent les liquoreux (Auslese Goldkapsel / BA / TBA) ; le Kabinett sec ou demi-sec
      // (white) a sa propre garde de 35 ans, pas 70.
      ReferenceVin(nom: 'Egon Müller', alias: ['egon muller', 'scharzhofberger'],
          certitude: Certitude.verifiee,
          couleurs: {'sweet'},
          longevite: AgingProfile(id: 'egon_muller', libelle: 'Egon Müller',
              debut: 5, picDebut: 15, picFin: 45, fin: 70),
          longevitesParCouleur: {
            'white': AgingProfile(id: 'egon_muller_kabinett', libelle: 'Egon Müller Kabinett',
                debut: 3, picDebut: 8, picFin: 24, fin: 35),
          },
          elevage: Elevage(ContenantElevage.foudre, 8),
          source: 'Berry Bros. & Rudd (bbr.com) & VDP Mosel',
          revuLe: '2026-12-13'),
      ReferenceVin(nom: 'Joh. Jos. Prüm', alias: ['jj prum', 'prum']),
      ReferenceVin(nom: 'Dr. Loosen', alias: ['loosen'],
          raison: RaisonDePresence.lesDeux),
      ReferenceVin(nom: 'Markus Molitor'),
    ],
  ),
  RegionVin(
    id: 'de_rheingau',
    pays: 'Allemagne',
    nom: 'Rheingau, Nahe & Pfalz',
    elevages: {'white': Elevage(ContenantElevage.foudre, 8)},
    alias: ['rheingau', 'nahe', 'pfalz', 'rheinhessen', 'johannisberg',
      'rudesheim', 'forst', 'deidesheim', 'franken', 'deutscher sekt'],
    cepages: ['Riesling', 'Spätburgunder'],
    longevites: {
      'white': AgingProfile(id: 'rheingau', libelle: 'Riesling du Rhin',
          debut: 1, picDebut: 3, picFin: 13, fin: 20),
      'red': AgingProfile(id: 'spatburgunder', libelle: 'Spätburgunder',
          debut: 1, picDebut: 3, picFin: 7, fin: 10),
      'sparkling': AgingProfile(id: 'deutscher_sekt', libelle: 'Deutscher Sekt',
          debut: 0, picDebut: 1, picFin: 4, fin: 6),
    },
    references: [
      ReferenceVin(nom: 'Robert Weil'),
      ReferenceVin(nom: 'Dönnhoff', alias: ['donnhoff']),
      ReferenceVin(nom: 'Keller'),
      ReferenceVin(nom: 'Müller-Catoir', alias: ['muller catoir']),
      ReferenceVin(nom: 'Blue Nun', raison: RaisonDePresence.grandVolume,
          longevite: AgingProfile(id: 'blue_nun', libelle: 'Blue Nun',
              debut: 0, picDebut: 1, picFin: 3, fin: 4),
          source: 'Consensus guides — marque d\'assemblage à boire jeune',
          revuLe: '2026-12-13'),
    ],
  ),
  RegionVin(
    id: 'de_baden',
    pays: 'Allemagne',
    nom: 'Baden & Württemberg',
    alias: ['baden', 'wurttemberg', 'kaiserstuhl'],
    cepages: ['Spätburgunder', 'Grauburgunder'],
    longevites: {
      'red': AgingProfile(id: 'baden_rouge', libelle: 'Baden rouge',
          debut: 1, picDebut: 2, picFin: 7, fin: 10),
      'white': AgingProfile(id: 'baden_blanc', libelle: 'Baden blanc',
          debut: 1, picDebut: 2, picFin: 7, fin: 11),
    },
  ),

  // ═══════════════ AUTRICHE ═══════════════
  RegionVin(
    id: 'at_wachau',
    pays: 'Autriche',
    nom: 'Wachau, Kamptal & Kremstal',
    elevages: {'white': Elevage(ContenantElevage.inox, 8)},
    alias: ['wachau', 'kamptal', 'kremstal', 'traisental', 'smaragd',
      'federspiel', 'niederosterreich', 'osterreich'],
    cepages: ['Grüner Veltliner', 'Riesling'],
    longevites: {
      'white': AgingProfile(id: 'wachau', libelle: 'Wachau & Kamptal',
          debut: 1, picDebut: 2, picFin: 8, fin: 12),
      'red': AgingProfile(id: 'at_rouge', libelle: 'Autriche rouge',
          debut: 1, picDebut: 2, picFin: 6, fin: 9),
    },
    references: [
      ReferenceVin(nom: 'F.X. Pichler', alias: ['fx pichler']),
      ReferenceVin(nom: 'Emmerich Knoll', alias: ['knoll']),
      ReferenceVin(nom: 'Bründlmayer', alias: ['brundlmayer']),
      ReferenceVin(nom: 'Hirsch'),
    ],
  ),
  RegionVin(
    id: 'at_burgenland',
    pays: 'Autriche',
    nom: 'Burgenland & Styrie',
    alias: ['mittelburgenland', 'sudsteiermark', 'weststeiermark', 'vulkanland steiermark', 'burgenland', 'neusiedlersee', 'blaufrankisch', 'steiermark',
      'styrie', 'leithaberg'],
    cepages: ['Blaufränkisch', 'Zweigelt', 'Sauvignon Blanc'],
    longevites: {
      'red': AgingProfile(id: 'blaufrankisch', libelle: 'Blaufränkisch',
          debut: 1, picDebut: 3, picFin: 8, fin: 12),
      'sweet': AgingProfile(id: 'burgenland_doux', libelle: 'Liquoreux du Burgenland',
          debut: 3, picDebut: 8, picFin: 25, fin: 40),
    },
    references: [
      ReferenceVin(nom: 'Kracher',
          longevite: AgingProfile(id: 'kracher', libelle: 'Kracher TBA',
              debut: 4, picDebut: 12, picFin: 35, fin: 38),
          source: 'https://www.kracher.at/',
          revuLe: '2026-12-13'),
      ReferenceVin(nom: 'Moric'),
    ],
  ),

  // ═══════════════ SUISSE ═══════════════
  RegionVin(
    id: 'ch_suisse',
    pays: 'Suisse',
    nom: 'Suisse — Valais, Vaud & Tessin',
    alias: ['valais', 'wallis', 'fendant', 'dole', 'vaud', 'lavaux', 'dezaley',
      'calamin', 'epesses', 'yvorne', 'aigle', 'ticino', 'tessin'],
    cepages: ['Chasselas', 'Pinot Noir', 'Merlot', 'Petite Arvine'],
    longevites: {
      'white': AgingProfile(id: 'suisse_blanc', libelle: 'Suisse blanc',
          debut: 0, picDebut: 1, picFin: 5, fin: 8),
      'red': AgingProfile(id: 'suisse_rouge', libelle: 'Suisse rouge',
          debut: 1, picDebut: 3, picFin: 8, fin: 12),
    },
  ),

  // ═══════════════ HONGRIE ═══════════════
  RegionVin(
    id: 'hu_tokaj',
    pays: 'Hongrie',
    nom: 'Tokaj',
    elevages: {'sweet': Elevage(ContenantElevage.barrique, 18, impose: true)},
    alias: ['tokaj', 'tokaji', 'aszu', 'eszencia', 'szamorodni'],
    cepages: ['Furmint', 'Hárslevelű'],
    longevites: {
      'sweet': AgingProfile(id: 'tokaji_aszu', libelle: 'Tokaji Aszú',
          debut: 5, picDebut: 15, picFin: 50, fin: 80),
      'white': AgingProfile(id: 'furmint_sec', libelle: 'Furmint sec',
          debut: 1, picDebut: 2, picFin: 6, fin: 10),
    },
    references: [
      ReferenceVin(nom: 'Royal Tokaji', certitude: Certitude.verifiee,
          source: 'Consensus guides & Royal Tokaji (Tokaj-Hegyalja)',
          revuLe: '2026-12-13'),
      ReferenceVin(nom: 'Disznókő', alias: ['disznoko']),
      ReferenceVin(nom: 'Oremus'),
    ],
  ),
  RegionVin(
    id: 'hu_autres',
    pays: 'Hongrie',
    nom: 'Villány, Eger & Balaton',
    alias: ['villany', 'eger', 'bikaver', 'balaton', 'szekszard'],
    cepages: ['Kékfrankos', 'Kadarka'],
    longevites: {
      'red': AgingProfile(id: 'hu_rouge', libelle: 'Rouge hongrois',
          debut: 1, picDebut: 2, picFin: 7, fin: 10),
      'white': AgingProfile(id: 'hu_blanc', libelle: 'Blanc hongrois',
          debut: 1, picDebut: 2, picFin: 6, fin: 9),
    },
  ),

  // ═══════════════ GRÈCE ═══════════════
  RegionVin(
    id: 'gr_santorin',
    pays: 'Grèce',
    nom: 'Santorin',
    elevages: {'white': Elevage(ContenantElevage.inox, 6)},
    alias: ['santorini', 'santorin', 'assyrtiko', 'vinsanto'],
    cepages: ['Assyrtiko'],
    longevites: {
      'white': AgingProfile(id: 'assyrtiko', libelle: 'Assyrtiko de Santorin',
          debut: 0, picDebut: 2, picFin: 7, fin: 10),
      'sweet': AgingProfile(id: 'vinsanto_gr', libelle: 'Vinsanto',
          debut: 3, picDebut: 10, picFin: 35, fin: 55),
    },
    references: [
      ReferenceVin(nom: 'Domaine Sigalas', alias: ['sigalas']),
      ReferenceVin(nom: 'Argyros'),
    ],
  ),
  RegionVin(
    id: 'gr_nord',
    pays: 'Grèce',
    nom: 'Naoussa, Nemea & continent',
    alias: ['naoussa', 'nemea', 'xinomavro', 'agiorgitiko', 'amyndeon',
      'macedoine', 'peloponnese', 'epanomi'],
    cepages: ['Xinomavro', 'Agiorgitiko'],
    longevites: {
      'red': AgingProfile(id: 'xinomavro', libelle: 'Xinomavro & Agiorgitiko',
          debut: 2, picDebut: 4, picFin: 10, fin: 15),
      'white': AgingProfile(id: 'gr_continent_blanc', libelle: 'Blanc grec',
          debut: 0, picDebut: 1, picFin: 4, fin: 6),
    },
    references: [
      ReferenceVin(nom: 'Kir-Yianni', alias: ['kir yianni']),
      ReferenceVin(nom: 'Thymiopoulos'),
    ],
  ),
  RegionVin(
    id: 'gr_cretes_iles',
    pays: 'Grèce',
    nom: 'Crète & îles',
    alias: ['crete', 'creta', 'samos', 'rhodes', 'cephalonie', 'robola'],
    cepages: ['Vidiano', 'Liatiko', 'Muscat'],
    longevites: {
      'white': AgingProfile(id: 'gr_iles_blanc', libelle: 'Blanc des îles',
          debut: 0, picDebut: 2, picFin: 6, fin: 9),
      'fortified': AgingProfile(id: 'samos', libelle: 'Muscat de Samos',
          debut: 1, picDebut: 4, picFin: 18, fin: 30),
    },
  ),

  // ═══════════════ ANGLETERRE ═══════════════
  RegionVin(
    id: 'gb_sparkling',
    pays: 'Angleterre',
    nom: 'Effervescent anglais',
    elevages: {'sparkling': Elevage(ContenantElevage.bouteille, 15)},
    alias: ['sussex', 'kent', 'hampshire', 'england sparkling',
      'english sparkling'],
    cepages: ['Chardonnay', 'Pinot Noir', 'Pinot Meunier'],
    longevites: {'sparkling': AgingProfile(id: 'gb_sparkling',
        libelle: 'Effervescent anglais', debut: 1, picDebut: 3, picFin: 10, fin: 15)},
    references: [
      ReferenceVin(nom: 'Nyetimber', raison: RaisonDePresence.lesDeux),
      ReferenceVin(nom: 'Chapel Down', raison: RaisonDePresence.grandVolume),
      ReferenceVin(nom: 'Gusbourne'),
      ReferenceVin(nom: 'Ridgeview'),
    ],
  ),
  RegionVin(
    id: 'gb_tranquille',
    pays: 'Angleterre',
    nom: 'Vins tranquilles anglais',
    alias: ['england', 'angleterre', 'surrey', 'essex', 'cornwall'],
    cepages: ['Bacchus', 'Chardonnay', 'Pinot Noir'],
    longevites: {
      'white': AgingProfile(id: 'gb_blanc', libelle: 'Blanc anglais',
          debut: 0, picDebut: 1, picFin: 4, fin: 6),
      'red': AgingProfile(id: 'gb_rouge', libelle: 'Rouge anglais',
          debut: 1, picDebut: 2, picFin: 6, fin: 9),
    },
  ),

  // ═══════════════ MÉDITERRANÉE ORIENTALE & CAUCASE (04/12) ═══════════════
  // Absents jusqu'ici : un Château Musar 2001 tombait dans le rouge générique (neuf ans), puis l'enveloppe
  // de 1,5 le bornait à 2002–2010, quand il se boit de 2009 à 2043.
  RegionVin(
    id: 'lb_bekaa',
    pays: 'Liban',
    nom: 'Vallée de la Bekaa',
    alias: ['bekaa', 'vallee de la bekaa', 'bekaa valley', 'liban', 'lebanon', 'batroun', 'mont liban'],
    cepages: ['Cabernet Sauvignon', 'Cinsault', 'Carignan', 'Obaideh', 'Merwah'],
    longevites: {
      'red': AgingProfile(id: 'bekaa_rouge', libelle: 'Bekaa rouge',
          debut: 2, picDebut: 4, picFin: 10, fin: 15),
      'white': AgingProfile(id: 'bekaa_blanc', libelle: 'Bekaa blanc',
          debut: 0, picDebut: 1, picFin: 3, fin: 5),
      'rose': AgingProfile(id: 'bekaa_rose', libelle: 'Bekaa rosé',
          debut: 0, picDebut: 0, picFin: 1, fin: 3),
    },
    references: [
      // Musar sort ses rouges sept ans après la vendange et ils vivent des décennies ; le blanc (obaideh,
      // merwah) aussi. « Musar Jeune » et « Hochar Père et Fils » sont les vins de jeunesse de la maison.
      ReferenceVin(nom: 'Château Musar', alias: ['musar'],
          certitude: Certitude.verifiee,
          exclus: ['jeune', 'hochar'],
          // Le rouge, et le blanc par sa propre garde : un Musar rosé n'a pas quarante ans (05/12).
          couleurs: {'red'},
          longevite: AgingProfile(id: 'musar', libelle: 'Château Musar',
              debut: 8, picDebut: 15, picFin: 32, fin: 42),
          longevitesParCouleur: {
            'white': AgingProfile(id: 'musar_blanc', libelle: 'Château Musar blanc',
                debut: 5, picDebut: 10, picFin: 22, fin: 30),
          },
          elevage: Elevage(ContenantElevage.barrique, 12),
          source: 'https://chateaumusar.com/wines/chateau-musar-red/',
          revuLe: '2026-12-13'),
      // La cuvée phare de Ksara (18 mois de barrique) : un rouge de garde, pas un rouge courant de la Bekaa.
      // Rangée au rang standard, elle était « à l'apogée » à quatre ans (Flavien, 12/12). Estimée : 2–18 ans,
      // apogée 5–12.
      ReferenceVin(nom: 'Cuvée du Troisième Millénaire', alias: ['troisieme millenaire', '3eme millenaire'],
          longevite: AgingProfile(id: 'ksara_troisieme_millenaire', libelle: 'Ksara, Cuvée du Troisième Millénaire',
              debut: 2, picDebut: 5, picFin: 12, fin: 18),
          elevage: Elevage(ContenantElevage.barrique, 18),
          source: 'https://www.chateauksara.com/',
          revuLe: '2026-12-13'),
      // Et le rouge courant de la maison : « Réserve » le rangeait « supérieur », quinze ans et plus (12/12).
      ReferenceVin(nom: 'Réserve du Couvent', alias: ['reserve du couvent'],
          longevite: AgingProfile(id: 'ksara_reserve_du_couvent', libelle: 'Ksara, Réserve du Couvent',
              debut: 1, picDebut: 2, picFin: 5, fin: 8),
          source: 'https://www.chateauksara.com/',
          revuLe: '2026-12-13'),
      ReferenceVin(nom: 'Château Ksara', alias: ['ksara'], raison: RaisonDePresence.lesDeux),
      ReferenceVin(nom: 'Château Kefraya', alias: ['kefraya'], raison: RaisonDePresence.lesDeux),
    ],
  ),
  RegionVin(
    id: 'ge_kakheti',
    pays: 'Géorgie',
    nom: 'Kakhétie',
    alias: ['kakheti', 'kakhetie', 'kakhetia', 'kindzmarauli', 'mukuzani', 'napareuli', 'tsinandali', 'khvanchkara',
      'teliani', 'akhasheni', 'saperavi', 'georgie', 'georgia'],
    cepages: ['Saperavi', 'Rkatsiteli', 'Mtsvane', 'Kisi'],
    longevites: {
      // Le saperavi, rouge tinctorial et acide, se garde ; le blanc en qvevri (ambré) se lit comme un orange.
      'red': AgingProfile(id: 'saperavi', libelle: 'Saperavi',
          debut: 2, picDebut: 4, picFin: 10, fin: 15),
      'white': AgingProfile(id: 'kakheti_blanc', libelle: 'Kakhétie blanc',
          debut: 0, picDebut: 1, picFin: 3, fin: 5),
      'orange': AgingProfile(id: 'kakheti_qvevri', libelle: 'Ambré en qvevri',
          debut: 1, picDebut: 3, picFin: 8, fin: 12),
      'sweet': AgingProfile(id: 'kindzmarauli', libelle: 'Rouge demi-doux',
          debut: 0, picDebut: 1, picFin: 4, fin: 6),
    },
  ),
  RegionVin(
    id: 'ma_maroc',
    pays: 'Maroc',
    nom: 'Maroc — Meknès & Benslimane',
    alias: ['maroc', 'morocco', 'benslimane', 'zenata', 'guerrouane', 'meknes', 'boulaouane'],
    cepages: ['Syrah', 'Cabernet Sauvignon', 'Grenache', 'Cinsault'],
    longevites: {
      'red': AgingProfile(id: 'maroc_rouge', libelle: 'Maroc rouge',
          debut: 1, picDebut: 2, picFin: 5, fin: 8),
      'rose': AgingProfile(id: 'maroc_rose', libelle: 'Gris du Maroc',
          debut: 0, picDebut: 0, picFin: 2, fin: 3),
    },
  ),
];
