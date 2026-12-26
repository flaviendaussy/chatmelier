import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import '../../cellar/domain/wine.dart';
import '../../cellar/domain/wine_world/wine_world.dart';
import 'fiches_cuvees_bandol_provence.dart';
import 'fiches_cuvees_france_classiques.dart';
import 'fiches_cuvees_monde.dart';

/// Fiche encyclopédique vérifiée d'une grande cuvée ou d'un parcellaire emblématique
/// (ex. « Saint-Ferréol » de La Tour du Bon, « La Migoua » / « Cabassaou » de Tempier,
/// « La Brûlade » / « L'Irréductible » de La Bégude, « Bel-Arme » du Clos Sainte Magdeleine).
///
/// Règle « zéro bullshit » : uniquement des faits vérifiés auprès du domaine ou de sources
/// viticoles reconnues, avec contrôle strict d'appartenance au domaine ([requisDomaine])
/// pour interdire toute confusion sur des noms de lieux-dits partagés.
class FicheCuveeEmbarquee {
  final String id;
  final String domaineId;
  final String nomDomaine;
  final String nomCuvee;
  final String pays;

  /// Mots-clés normalisés identifiant la cuvée (dans le nom ou `cuvee_parcel`).
  final List<String> alias;

  /// Mots-clés du domaine exigés dans `producer + name` (vide seulement pour un nom unique au monde).
  final List<String> requisDomaine;

  /// Couleurs concernées (`'red'`, `'white'`, `'rose'`, `'sparkling'`, `'sweet'`), vide = toutes.
  final Set<String> couleurs;

  final Phrase cepages;
  final Phrase parcelleTerroir;
  final Phrase elevage;
  final Phrase gardeIndicative;
  final Phrase style;
  final String source;
  final String? sourceUrl;
  final String verifieLe;

  const FicheCuveeEmbarquee({
    required this.id,
    required this.domaineId,
    required this.nomDomaine,
    required this.nomCuvee,
    required this.pays,
    required this.alias,
    this.requisDomaine = const [],
    this.couleurs = const {},
    required this.cepages,
    required this.parcelleTerroir,
    required this.elevage,
    required this.gardeIndicative,
    required this.style,
    required this.source,
    this.sourceUrl,
    required this.verifieLe,
  });
}

/// Résolveur strict (anti-homonymie, 0 ms hors-ligne) des grandes cuvées et parcellaires vérifiés.
class FichesCuveesResolver {
  FichesCuveesResolver._();

  static const List<FicheCuveeEmbarquee> toutesCuvees = [
    ...fichesCuveesBandolProvence,
    ...fichesCuveesFranceClassiques,
    ...fichesCuveesMonde,
  ];

  static final RegExp _horsMots = RegExp(r'[^a-z0-9]+');
  static String _norm(String? s) =>
      s == null || s.isEmpty ? '' : sansAccents(s).replaceAll(_horsMots, ' ').trim();

  static bool _contientMot(String textePad, String cible) =>
      cible.isNotEmpty && textePad.contains(' $cible ');

  static String _couleur(String? type) {
    final t = _norm(type);
    if (t.contains('sweet') || t.contains('dessert') || t.contains('liquoreux') || t.contains('moelleux')) {
      return 'sweet';
    }
    if (t.contains('spark') || t.contains('champagne') || t.contains('effervescent') || t.contains('cremant')) {
      return 'sparkling';
    }
    if (t.contains('rose')) return 'rose';
    if (t.contains('white') || t.contains('blanc') || t.contains('orange')) return 'white';
    return 'red';
  }

  static FicheCuveeEmbarquee? trouverPourVin(Wine vin) {
    if (vin.isSpirit) return null;
    return trouver(
      nom: vin.name,
      producteur: vin.producer,
      cuvee: vin.cuveeParcel,
      pays: vin.country,
      type: vin.type,
    );
  }

  static FicheCuveeEmbarquee? trouver({
    String? nom,
    String? producteur,
    String? cuvee,
    String? pays,
    String? type,
  }) {
    final cible = _norm('${cuvee ?? ''} ${nom ?? ''}');
    if (cible.length < 4) return null;
    final contexte = _norm('${producteur ?? ''} ${nom ?? ''} ${cuvee ?? ''}');
    final ciblePad = ' $cible ';
    final contextePad = ' $contexte ';
    final couleur = type == null || type.trim().isEmpty ? null : _couleur(type);

    FicheCuveeEmbarquee? meilleure;
    var bestLen = 0;

    for (final f in toutesCuvees) {
      if (!WineWorld.memePays(f.pays, pays)) continue;
      if (couleur != null && f.couleurs.isNotEmpty && !f.couleurs.contains(couleur)) continue;
      if (f.requisDomaine.isNotEmpty &&
          !f.requisDomaine.any((req) => _contientMot(contextePad, _norm(req)))) {
        continue;
      }
      for (final al in f.alias) {
        final a = _norm(al);
        if (a.length < 4 || a.length <= bestLen) continue;
        if (_contientMot(ciblePad, a) || _contientMot(contextePad, a)) {
          meilleure = f;
          bestLen = a.length;
        }
      }
    }
    return meilleure;
  }
}
