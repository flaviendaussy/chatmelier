import '../../auth/domain/palais.dart';
import '../../auth/domain/taste_profile.dart';
import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/douceur_du_vin.dart';
import '../../cellar/domain/type_de_vin.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_service_advisor.dart';
import '../../sommelier/domain/profil_du_vin_de_cave.dart';
import 'menu_wine.dart';

/// Choisir ensemble dans la cave (28/10) : la cave présentée à la table comme une carte.
///
/// Les mêmes convives, le même code et le même QR, le même matchmaker qu'au restaurant,
/// sur les bouteilles qu'on a chez soi. La table et chaque invité classent les vins avec le
/// même moteur : ce qui distingue une cave d'une carte voyage donc avec chaque vin — son
/// profil estimé comme la cave le calcule, et sa maturité.
///
/// Ce qui part au serveur, et chez chaque convive : le vin et son profil. Ni le prix payé,
/// ni le nombre de bouteilles, ni leur emplacement : rien dont la table n'a besoin pour
/// choisir.
class CarteDeLaCave {
  CarteDeLaCave._();

  /// Les vins en stock de [bouteilles], une fois chacun, sous le nom [nom] (« La cave de
  /// Flavien »). Les spiritueux et les mutés, qu'on suit au niveau de la bouteille, restent
  /// à la cave : on ne choisit pas la bouteille du dîner parmi eux.
  static ScannedMenu depuis(List<Bottle> bouteilles, {required String nom, DateTime? le}) {
    final quand = le ?? DateTime.now();
    final vins = <MenuWine>[];
    final vus = <String>{};
    for (final b in bouteilles) {
      final w = b.wine;
      if (w == null || b.quantity <= 0 || !b.isInCellar) continue;
      if (w.tracksFillLevel || !TypeDeVin.estUnVin(w.type)) continue;
      final vin = versLaTable(b, annee: quand.year);
      // Le même vin sur deux lignes (deux emplacements, deux achats) : une fois à table.
      if (vus.add(vin.cacheKey)) vins.add(vin);
    }
    // Un identifiant stable (03/12) : rouvrir « Choisir ensemble » dans la même cave retrouve la même table.
    final caves = {for (final b in bouteilles) b.cellarId}.toList()..sort();
    return ScannedMenu(
      id: caves.isEmpty ? 'cave_${quand.millisecondsSinceEpoch}' : 'cave_${caves.join('+')}',
      restaurantName: nom,
      scannedAt: quand,
      pagePhotoPaths: const [],
      wines: vins,
      cave: true,
    );
  }

  /// Une bouteille de cave, telle que la table la lit. Son identifiant est celui de la
  /// bouteille : l'hôte la retrouve pour l'ouvrir.
  // La maturité de la bouteille servie (format, achat d'un vin sans millésime, 05/12).
  static MenuWine versLaTable(Bottle b, {int? annee}) =>
      depuisLeVin(b.wine!, id: b.id, annee: annee, maturiteDeLaBouteille: b.windowStatus, fenetre: b.fenetreEffective);

  /// Un vin, tel qu'une carte le présenterait, avec le profil que la cave lui estime : une étiquette
  /// qu'on vient de lire se juge alors comme un vin de la carte (« Est-ce pour moi ? », 03/12).
  static MenuWine depuisLeVin(Wine w,
      {required String id, int? annee, DrinkWindowStatus? maturiteDeLaBouteille, WineDrinkingWindowData? fenetre}) {
    final r = ProfilDuVinDeCave.estimer(w, annee: annee);
    final cepages = [for (final g in w.grapes) g.name];
    // La douceur que la cave calcule, classification comprise : une carte ne la connaît pas,
    // et la table la relirait autrement (`ProfilDuVin.deLaCarte`).
    final douceur = DouceurDuVin.estimer(
      type: w.type,
      nom: w.name,
      appellation: w.appellation,
      region: w.region,
      pays: w.country,
      classification: w.classification,
      cepages: cepages,
    );
    final rouge = TasteProfile.familleDe(w.type) == FamillesDeVins.rouge;
    final maturite = maturiteDeLaBouteille ?? w.windowStatus;
    return MenuWine(
      id: id,
      name: w.name,
      producer: w.producer ?? '',
      vintage: w.vintage,
      wineType: w.type,
      appellation: w.appellation,
      region: w.region,
      country: w.country,
      grapes: cepages,
      metrics: MenuWineRadarMetrics(
        tannins: rouge ? r.tannin : 0,
        acidity: r.acidity,
        body: r.body,
        fruit: r.fruit,
        oak: r.oak,
        minerality: r.minerality,
        sweetness: douceur.valeur * 10,
      ),
      maturite: maturite.name,
      aBoireDes: maturite == DrinkWindowStatus.tooYoung ? (fenetre ?? w.fenetreEffective).drinkStart : null,
      alcoholPct: w.alcoholPct,
      styleTags: w.styleTags,
    );
  }
}
