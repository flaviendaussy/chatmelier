import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import '../data/palais_distant.dart';

/// D'où vient une conviction du modèle de goût.
///
/// Sans registre, le profil est une affirmation sans preuve : il dit « vous aimez la
/// minéralité » et personne, pas même nous, ne peut dire pourquoi. C'est la condition de
/// la lisibilité — un modèle qu'on ne peut pas interroger n'est pas compréhensible, il
/// est seulement affiché.
class TasteEvidenceEntry {
  final DateTime quand;

  /// Ce qui a produit la conviction : 'degustation', 'gorgee', 'rachat', 'cave'.
  final String source;

  /// Ce qui a bougé : un axe ('acidity'), une région ('region:Jura'), un cépage
  /// ('cepage:Syrah').
  final String cible;

  /// L'effet, en clair et lisible par la personne concernée.
  final String effet;

  /// Le vin qui en est à l'origine, quand il y en a un.
  final String? vin;

  /// La dégustation d'origine, quand la contribution en vient d'une.
  ///
  /// C'est ce qui permet de retrouver toutes les traces d'une dégustation qu'on
  /// supprime — sans lui, on saurait qu'un axe a bougé mais pas à cause de quoi.
  final String? tastingId;

  /// Valeur de l'axe AVANT et APRÈS la contribution, quand il s'agit d'un axe.
  ///
  /// Ces deux nombres sont ce qui rend une suppression honnête possible. La moyenne
  /// exponentielle est **irréversible** : connaître 0,83 ne dit pas d'où l'on venait, et
  /// aucun calcul ne le retrouve. Les noter au moment du changement est le seul moyen de
  /// pouvoir revenir en arrière — et seulement si rien n'a bougé l'axe depuis.
  final double? avant;
  final double? apres;

  /// Faux quand le changement d'un axe n'a pas compté comme observation (déduit d'un vin
  /// aimé, V2.6) : l'annuler remet la valeur sans retirer d'observation.
  final bool compte;

  /// Le profil que cette trace a touché. Les convives goûtent le même vin, chacun avec son
  /// palais : sans lui, supprimer une dégustation rendait à chacun l'« avant » d'un autre
  /// (audit, 01/12). Absent des traces d'avant la 90.
  final String? profilId;

  /// La trace dit un retrait des favoris (une déception), pas un ajout : l'annuler remet.
  final bool retire;

  const TasteEvidenceEntry({
    required this.quand,
    required this.source,
    required this.cible,
    required this.effet,
    this.vin,
    this.tastingId,
    this.avant,
    this.apres,
    this.compte = true,
    this.profilId,
    this.retire = false,
  });

  Map<String, dynamic> toJson() => {
        'quand': quand.toIso8601String(),
        'source': source,
        'cible': cible,
        'effet': effet,
        if (vin != null) 'vin': vin,
        if (tastingId != null) 'tasting_id': tastingId,
        if (avant != null) 'avant': avant,
        if (apres != null) 'apres': apres,
        if (!compte) 'compte': false,
        if (profilId != null) 'profil': profilId,
        if (retire) 'retire': true,
      };

  factory TasteEvidenceEntry.fromJson(Map<String, dynamic> j) => TasteEvidenceEntry(
        quand: DateTime.tryParse(j['quand']?.toString() ?? '') ?? DateTime.now(),
        source: j['source']?.toString() ?? 'inconnu',
        cible: j['cible']?.toString() ?? '',
        effet: j['effet']?.toString() ?? '',
        vin: j['vin']?.toString(),
        tastingId: j['tasting_id']?.toString(),
        avant: (j['avant'] as num?)?.toDouble(),
        apres: (j['apres'] as num?)?.toDouble(),
        compte: j['compte'] != false,
        profilId: j['profil']?.toString(),
        // Les traces d'avant la 90 ne le disent que dans leur phrase.
        retire: j['retire'] == true || (j['effet']?.toString().startsWith('retiré') ?? false),
      );

  /// Cette trace peut-elle être celle du profil [id] ? (Une trace ancienne ne le dit pas.)
  bool estDe(String id) => profilId == null || profilId == id;
}

/// Registre des contributions au profil de goût.
///
/// **Pourquoi local et non en base**, contrairement à ce que prévoyait le plan : le
/// profil de goût lui-même est purement local (`SharedPreferences`), aucune ligne n'en
/// part vers Supabase. Écrire ses preuves côté serveur produirait une traçabilité pour
/// un profil que le serveur ne détient pas — les deux doivent déménager ensemble, au
/// moment où les comptes anonymes rendront la synchronisation utile.
///
/// Le registre est **borné** : une cave active produit plusieurs entrées par
/// dégustation, et un journal sans limite finirait par peser sur le démarrage de l'app.
class TasteEvidenceLedger {
  static const String _cle = 'chatmelier_taste_evidence_v1';

  /// Au-delà, les plus anciennes entrées sont oubliées. Deux cents couvre largement ce
  /// qu'on peut vouloir expliquer — « pourquoi ce profil » regarde le récent — sans
  /// laisser le stockage croître indéfiniment.
  static const int tailleMax = 200;

  final SharedPreferences _prefs;
  TasteEvidenceLedger(this._prefs);

  static Future<TasteEvidenceLedger> ouvrir() async =>
      TasteEvidenceLedger(await SharedPreferences.getInstance());

  List<TasteEvidenceEntry> lire() {
    final brut = _prefs.getString(_cle);
    if (brut == null || brut.isEmpty) return const [];
    try {
      final liste = jsonDecode(brut);
      if (liste is! List) return const [];
      return liste
          .whereType<Map<String, dynamic>>()
          .map(TasteEvidenceEntry.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> ajouter(List<TasteEvidenceEntry> entrees) async {
    if (entrees.isEmpty) return;
    // Les plus récentes d'abord : c'est l'ordre dans lequel on les lit.
    final toutes = [...entrees, ...lire()].take(tailleMax).toList();
    await _prefs.setString(
      _cle,
      jsonEncode(toutes.map((e) => e.toJson()).toList()),
    );
    PalaisDistant.planifierEnvoi();
  }

  /// Ce qui explique une cible précise — « pourquoi pensez-vous que j'aime le Jura ? ».
  List<TasteEvidenceEntry> pour(String cible) =>
      lire().where((e) => e.cible == cible).toList();

  /// Tout ce qu'une dégustation a changé ; dans [profil] seulement, s'il est donné.
  List<TasteEvidenceEntry> pourDegustation(String tastingId, {String? profil}) =>
      lire().where((e) => e.tastingId == tastingId && (profil == null || e.estDe(profil))).toList();

  /// La contribution la plus récente sur une cible, s'il y en a une.
  ///
  /// Sert à savoir si une annulation est exacte : ne peut être défait que ce que rien
  /// n'a modifié depuis.
  TasteEvidenceEntry? derniereSur(String cible, {String? profil}) {
    for (final e in lire()) {
      if (e.cible == cible && (profil == null || e.estDe(profil))) return e; // la liste est du plus récent au plus ancien
    }
    return null;
  }

  /// Ne garde, d'une dégustation, que [gardees] : les autres viennent d'être défaites. Avec
  /// [profil], ce qu'elle a appris aux autres reste.
  Future<void> remplacer(String tastingId, List<TasteEvidenceEntry> gardees, {String? profil}) async {
    final cles = {for (final e in gardees) (e.cible, e.quand)};
    final restantes = [
      for (final e in lire())
        if (e.tastingId != tastingId || (profil != null && !e.estDe(profil)) || cles.contains((e.cible, e.quand))) e,
    ];
    await _prefs.setString(_cle, jsonEncode([for (final e in restantes) e.toJson()]));
    PalaisDistant.planifierEnvoi();
  }

  Future<void> retirer(String tastingId) async {
    final restantes =
        lire().where((e) => e.tastingId != tastingId).toList();
    await _prefs.setString(
      _cle,
      jsonEncode(restantes.map((e) => e.toJson()).toList()),
    );
    PalaisDistant.planifierEnvoi();
  }

  Future<void> retirerPourProfil(String profilId) async {
    final restantes = lire().where((e) => !e.estDe(profilId)).toList();
    if (restantes.isEmpty) {
      await _prefs.remove(_cle);
    } else {
      await _prefs.setString(_cle, jsonEncode([for (final e in restantes) e.toJson()]));
    }
    PalaisDistant.planifierEnvoi();
  }

  Future<void> vider() => _prefs.remove(_cle);
}
