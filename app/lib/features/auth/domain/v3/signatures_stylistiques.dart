import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/sans_accents.dart';
import '../../../cellar/domain/wine.dart';
import '../../../journal/domain/tasting_entry.dart';
import '../../../menu_scan/domain/menu_wine.dart';

/// Les 7 signatures stylistiques clivantes du Palais V3 (Cycle 2 · v1.23).
///
/// Elles captent des préférences orthogonales aux 6 axes structuraux (deux blancs secs
/// vifs peuvent être l'un salin-minéral et l'autre floral-parfumé ou herbacé-végétal).
/// Les clés SQL correspondent exactement à la contrainte `wines_style_tags_valides`.
enum SignatureStylistique {
  herbaceVegetal('herbace_vegetal'),
  epicePoivre('epice_poivre'),
  salinMineral('salin_mineral'),
  beurreLacte('beurre_lacte'),
  floralParfume('floral_parfume'),
  natureSauvage('nature_sauvage'),
  tertiaireSousbois('tertiaire_sousbois');

  final String cleSql;
  const SignatureStylistique(this.cleSql);

  String get libelle => switch (this) {
        herbaceVegetal => tr('Herbacé & végétal', 'Herbal & vegetal'),
        epicePoivre => tr('Épicé & poivré', 'Spicy & peppery'),
        salinMineral => tr('Salin & minéral', 'Saline & mineral'),
        beurreLacte => tr('Beurré & lacté', 'Buttery & creamy'),
        floralParfume => tr('Floral & parfumé', 'Floral & aromatic'),
        natureSauvage => tr('Nature & sauvage', 'Natural & wild'),
        tertiaireSousbois => tr('Tertiaire & sous-bois', 'Earthy & tertiary'),
      };

  static SignatureStylistique? depuisCle(String? cle) {
    if (cle == null) return null;
    final c = cle.trim().toLowerCase();
    for (final s in values) {
      if (s.cleSql == c) return s;
    }
    return null;
  }

  static final _reHerbace = RegExp(
    r'\b(poivron|vegetal|herbace|herbe|buis|bourgeon de cassis|asperge|menthol|eucalyptus|feuille|sauvignon blanc|cabernet franc|carmenere|gruner veltliner|pyrazin\w*|grassy|bell pepper|herbal)\b',
  );
  static final _reEpice = RegExp(
    r'\b(poivre|poivre noir|poivre blanc|epice|epices|girofle|reglisse|garrigue|thym|romarin|syrah|shiraz|cote rotie|saint joseph|cornas|crozes hermitage|hermitage|mondeuse|pineau d aunis|pepper|spicy|clove|licorice)\b',
  );
  static final _reSalin = RegExp(
    r'\b(salin|iode|mineral|craie|pierre a fusil|silex|huitre|coquille|calcaire|chablis|muscadet|sancerre|pouilly fume|assyrtiko|albarino|etna bianco|salty|saline|chalk|flint|oyster|wet stone)\b',
  );
  static final _reBeurre = RegExp(
    r'\b(beurre|brioche|lacte|creme|cremeux|noisette grillee|patisserie|meursault|puligny montrachet|chassagne montrachet|montrachet|pouilly fuisse|buttery|creamy|toasted hazelnut)\b',
  );
  static final _reMaloPositif = RegExp(r'\b(malolactique|malolactic)\b');
  static final _reMaloNegatif = RegExp(r'\b(sans|non|no|pas de|aucune|bloquee?)\s+(fermentation\s+)?(malolactique|malolactic)\b');
  static final _reFloral = RegExp(
    r'\b(floral|fleur|fleurs|violette|petales? de rose|rose fanee|rose ancienne|litchi|jasmin|acacia|bergamote|fleur d oranger|parfume|gewurztraminer|viognier|condrieu|muscat|torrontes|malvasia|lychee|blossom|perfumed|honeysuckle)\b',
  );
  static final _reNature = RegExp(
    r'\b(vin nature|vins nature|vin naturel|vins naturels|sans soufre|sans sulfite|non filtre|biodynam\w*|sauvage|brett|ecurie|cidre|oxydatif|sous voile|vin jaune|vin orange|maceration pelliculaire|orange wine|skin contact|natural wine|unfiltered|funky)\b',
  );
  static final _reTertiaire = RegExp(
    r'\b(sous bois|truffe|champignon|cuir|tabac|humus|gibier|feuilles mortes|rancio|figue seche|noix|moka|tertiaire|forest floor|mushroom|leather|tobacco|truffle|earthy|savory)\b',
  );

  static Set<SignatureStylistique> _extraireTexte(String brut, {double? evolutionSur10, double? butteriness}) {
    final t = sansAccents(brut).replaceAll(RegExp(r'[-_/]+'), ' ');
    final out = <SignatureStylistique>{};
    if (_reHerbace.hasMatch(t)) out.add(herbaceVegetal);
    if (_reEpice.hasMatch(t)) out.add(epicePoivre);
    if (_reSalin.hasMatch(t)) out.add(salinMineral);
    final maloPositive = _reMaloPositif.hasMatch(t) && !_reMaloNegatif.hasMatch(t);
    if (_reBeurre.hasMatch(t) || maloPositive || (butteriness != null && butteriness >= 6.0)) {
      out.add(beurreLacte);
    }
    if (_reFloral.hasMatch(t)) out.add(floralParfume);
    if (_reNature.hasMatch(t)) out.add(natureSauvage);
    if (_reTertiaire.hasMatch(t) || (evolutionSur10 != null && evolutionSur10 >= 7.0)) {
      out.add(tertiaireSousbois);
    }
    return out;
  }

  /// Extrait les signatures stylistiques d'un [Wine] (tags explicites prioritaires + métadonnées).
  static Set<SignatureStylistique> depuisVin(Wine vin, {double? evolutionSur10}) {
    final out = <SignatureStylistique>{
      for (final raw in vin.styleTags)
        if (depuisCle(raw) case final s?) s,
    };
    final texte = [
      vin.name,
      vin.appellation ?? '',
      vin.region,
      vin.subRegion ?? '',
      vin.tastingNotes ?? '',
      vin.vinificationMethod ?? '',
      vin.malolacticFermentation ?? '',
      vin.terroirSoil ?? '',
      if (sansAccents(vin.type).contains('orange')) 'vin orange',
      for (final g in vin.grapes) g.name,
    ].join(' ');
    out.addAll(_extraireTexte(texte, evolutionSur10: evolutionSur10));
    return out;
  }

  /// Extrait les signatures stylistiques d'un [MenuWine] (carte scannée ou cave à table).
  static Set<SignatureStylistique> depuisVinDeCarte(MenuWine vin, {double? evolutionSur10}) {
    final out = <SignatureStylistique>{
      for (final raw in vin.styleTags)
        if (depuisCle(raw) case final s?) s,
    };
    final texte = [
      vin.name,
      vin.appellation ?? '',
      vin.region ?? '',
      if (sansAccents(vin.wineType).contains('orange')) 'vin orange',
      vin.sommelierComment ?? '',
      ...vin.tags,
      ...vin.grapes,
    ].join(' ');
    out.addAll(
      _extraireTexte(
        texte,
        evolutionSur10: evolutionSur10,
        butteriness: vin.metrics.butteriness,
      ),
    );
    return out;
  }

  /// Extrait les signatures stylistiques d'une [TastingEntry] (fiche vin + arômes perçus + notes).
  static Set<SignatureStylistique> depuisDegustation(TastingEntry e, {double? evolutionSur10}) {
    final out = depuisVin(e.enVin, evolutionSur10: evolutionSur10);
    final aromes = <String>[];
    final sig = e.sensorySignals;
    if (sig != null) {
      if (sig['aromes'] is List) {
        aromes.addAll((sig['aromes'] as List).map((x) => x.toString()));
      }
      if (sig['aromes_libres'] is List) {
        aromes.addAll((sig['aromes_libres'] as List).map((x) => x.toString()));
      }
      if (sig['fruit'] != null) aromes.add(sig['fruit'].toString());
    }
    final texte = [
      e.tastingNotes ?? '',
      ...aromes,
    ].join(' ');
    out.addAll(_extraireTexte(texte, evolutionSur10: evolutionSur10));
    return out;
  }
}
