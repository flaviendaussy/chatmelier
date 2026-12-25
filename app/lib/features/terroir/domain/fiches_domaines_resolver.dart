import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import 'fiche_terroir_models.dart';
import 'fiches_domaines_bandol.dart';
import 'fiches_domaines_cassis_ouest_var.dart';
import 'fiches_domaines_europe_suite.dart';
import 'fiches_domaines_europe_terroirs.dart';
import 'fiches_domaines_europe_v6.dart';
import 'fiches_domaines_france.dart';
import 'fiches_domaines_france_suite.dart';
import 'fiches_domaines_france_terroirs.dart';
import 'fiches_domaines_france_v6.dart';
import 'fiches_domaines_monde.dart';
import 'fiches_domaines_monde_suite.dart';
import 'fiches_domaines_monde_terroirs.dart';
import 'fiches_domaines_monde_v6.dart';
import 'fiches_domaines_rhone.dart';
import 'fiches_domaines_terroirs_v4.dart';

/// Résolveur strict (anti-homonymie, 0 ms hors-ligne) de la base embarquée de domaines vérifiés.
///
/// Priorité :
/// 1. Recherche sur [Wine.producer] (match mot entier, alias le plus long, contrôle de pays) ;
/// 2. En repli prudent sur [Wine.name] uniquement pour les alias complets distinctifs (≥ 7 car.)
///    et jamais si [Wine.producer] désigne explicitement un autre château/domaine/maison.
class FichesDomainesResolver {
  FichesDomainesResolver._();

  static const List<FicheDomaineEmbarquee> tousDomaines = [
    ...fichesDomainesFrance,
    ...fichesDomainesBandol,
    ...fichesDomainesCassisOuestVar,
    ...fichesDomainesRhone,
    ...fichesDomainesFranceTerroirs,
    ...fichesDomainesFranceSuite,
    ...fichesDomainesFranceV6,
    ...fichesDomainesMonde,
    ...fichesDomainesEuropeTerroirs,
    ...fichesDomainesEuropeSuite,
    ...fichesDomainesEuropeV6,
    ...fichesDomainesMondeTerroirs,
    ...fichesDomainesMondeSuite,
    ...fichesDomainesMondeV6,
    ...fichesDomainesTerroirsV4,
  ];

  static final RegExp _horsMots = RegExp(r'[^a-z0-9]+');
  static final RegExp _prefixesDomaine = RegExp(
    r'^(chateau|domaine|maison|clos|mas|champagne|weingut|tenuta|bodega|bodegas|vina|quinta|cantina)\s+',
  );

  static String _norm(String? s) =>
      s == null || s.isEmpty ? '' : sansAccents(s).replaceAll(_horsMots, ' ').trim();

  static bool _contientMot(String textePad, String cible) => textePad.contains(' $cible ');

  static final Map<String, FicheDomaineEmbarquee> _parId = {
    for (final d in tousDomaines) d.id: d,
  };

  /// Retrouve directement une fiche domaine par son identifiant canonique (`fr_domaine_tempier`…).
  static FicheDomaineEmbarquee? parId(String? id) => id == null ? null : _parId[id];

  /// Retourne les domaines vérifiés d'un pays donné (ou d'une appellation/région précise).
  static List<FicheDomaineEmbarquee> pourPays(String pays, {String? regionOuAppellation}) {
    final cible = _norm(regionOuAppellation);
    return [
      for (final d in tousDomaines)
        if (WineWorld.memePays(d.pays, pays) &&
            (cible.isEmpty ||
                _norm(d.region).contains(cible) ||
                _norm(d.lieu.fr).contains(cible) ||
                d.parcellesCles.any((p) => _norm(p).contains(cible))))
          d,
    ];
  }

  /// Cherche la fiche embarquée vérifiée correspondant à ce vin, ou `null` (déclenchant
  /// alors la couche 2 à la demande dans l'onglet « Le domaine »).
  static FicheDomaineEmbarquee? trouverPourVin(Wine vin) {
    if (vin.isSpirit) return null;
    return trouver(
      producteur: vin.producer,
      nom: vin.name,
      appellation: vin.appellation,
      pays: vin.country,
    );
  }

  static FicheDomaineEmbarquee? trouver({
    String? producteur,
    String? nom,
    String? appellation,
    String? pays,
  }) {
    final nProd = _norm(producteur);
    if (nProd.length >= 3) {
      final hitProd = _chercherDans(nProd, pays: pays, minAliasLen: 4);
      if (hitProd != null) return hitProd;

      // 1 bis. Alias désambiguïsés par appellation (ex. « Ferrando » + « Carema » → « ferrando carema »,
      // ou « Domaine de la Garenne » + « Provence — Bandol » → « domaine de la garenne bandol »),
      // uniquement si l'alias ne correspond pas à la seule appellation et ne contredit pas le producteur.
      final nApp = _norm(appellation);
      if (nApp.length >= 3) {
        final candidatsApp = <String>[
          '$nProd $nApp',
          for (final mot in nApp.split(' '))
            if (mot.length >= 4 && !nProd.contains(mot)) '$nProd $mot',
        ];
        for (final combine in candidatsApp) {
          final hitCombine = _chercherDans(combine, pays: pays, minAliasLen: 7);
          if (hitCombine != null &&
              _chercherDans(nApp, pays: pays, minAliasLen: 4)?.id != hitCombine.id &&
              !_producteurContredit(nProd, hitCombine)) {
            return hitCombine;
          }
        }
      }
    }

    final nNom = _norm(nom);
    if (nNom.length >= 6) {
      final hitNom = _chercherDans(nNom, pays: pays, minAliasLen: 7);
      if (hitNom != null && !_producteurContredit(nProd, hitNom)) {
        return hitNom;
      }
    }
    return null;
  }

  /// Empêche par exemple qu'un vin de `producer: "Château Siran"` ayant un mot voisin dans
  /// son nom ne soit jamais rattaché à un autre château de la base.
  static bool _producteurContredit(String nProd, FicheDomaineEmbarquee candidat) {
    if (nProd.isEmpty) return false;
    // Si le producteur nomme explicitement un château/domaine/maison différent qui ne partage
    // aucun mot significatif avec le candidat, on refuse par prudence.
    if (!_prefixesDomaine.hasMatch(nProd)) return false;
    final coeurProd = nProd.replaceFirst(_prefixesDomaine, '').trim();
    if (coeurProd.length < 3) return false;
    final nomsCandidat = [
      _norm(candidat.nomOfficiel),
      ...candidat.alias.map(_norm),
    ];
    return !nomsCandidat.any((c) => c.contains(coeurProd) || coeurProd.contains(c));
  }

  static FicheDomaineEmbarquee? _chercherDans(
    String texteNorm, {
    required String? pays,
    required int minAliasLen,
  }) {
    final pad = ' $texteNorm ';
    FicheDomaineEmbarquee? meilleur;
    var bestLen = 0;
    for (final d in tousDomaines) {
      if (!WineWorld.memePays(d.pays, pays)) continue;
      for (final al in d.alias) {
        final a = _norm(al);
        if (a.length < minAliasLen || a.length <= bestLen) continue;
        if (_contientMot(pad, a)) {
          meilleur = d;
          bestLen = a.length;
        }
      }
    }
    return meilleur;
  }
}
