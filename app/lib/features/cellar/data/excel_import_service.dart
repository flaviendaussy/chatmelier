import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/fonctions_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../domain/liste_de_cave.dart';
import '../domain/vin_importe.dart';
import '../domain/vins_connus/vins_connus.dart';

/// Le sommelier du serveur, pour ce que l'appareil n'a pas su lire d'une liste (24/12).
///
/// Il lisait toute la liste jusqu'à la 1.31. C'est lent (dix secondes pour quarante lignes), il en oublie, et il invente
/// quand une ligne est illisible. [ListeDeCave] lit maintenant le fichier sur l'appareil ; lui ne voit que les lignes
/// restées sans vin, si la personne le demande.
class ExcelImportService {
  ExcelImportService({FonctionsIa? ia}) : _iaInjecte = ia;

  /// Depuis la V2.3, la lecture passe par la fonction `taches-ia` : l'app n'a plus de clé.
  final FonctionsIa? _iaInjecte;

  FonctionsIa? get _ia {
    if (_iaInjecte != null) return _iaInjecte;
    try {
      return FonctionsIa(Supabase.instance.client);
    } catch (_) {
      return null;
    }
  }

  /// Le serveur en lit soixante au plus par demande.
  static const lignesParLot = 40;

  /// Pourquoi des lignes n'ont pas pu être lues : `limite_du_jour`, `sans_accord`, `reseau` ou `serveur`. Nulle sinon.
  String? derniereErreur;

  /// Les lignes d'une feuille restées sans vin, chaque case avec le titre de sa colonne. Toutes, quand la feuille n'en a
  /// donné aucun.
  static List<String> lignesPourLIa(FeuilleComprise f) {
    final titres = {for (final c in f.colonnes) if (c.titre.isNotEmpty) c.index: c.titre};
    final sansVin = {for (final n in f.nonLues) n.ligne};
    return [
      for (final l in f.feuille.lignes)
        if (f.vins.isEmpty || sansVin.contains(l.numero))
          [
            for (final (i, texte) in l.cases.indexed)
              if (texte.isNotEmpty) titres[i] == null || titres[i] == texte ? texte : '${titres[i]} : $texte',
          ].join(' | '),
    ];
  }

  /// Les vins que le sommelier reconnaît dans ces lignes : à relire, et seulement ceux dont le nom s'y trouve.
  Future<List<ImportedWineCandidate>> faireLire(
    FeuilleComprise feuille, {
    void Function(double part)? progres,
    bool Function()? continuer,
  }) async {
    derniereErreur = null;
    final ia = _ia;
    if (ia == null) {
      derniereErreur = 'reseau';
      return const [];
    }
    final lignes = lignesPourLIa(feuille);
    final lus = <ImportedWineCandidate>[];
    for (var i = 0; i < lignes.length; i += lignesParLot) {
      if (continuer != null && !continuer()) break;
      progres?.call(i / lignes.length);
      final lot = lignes.sublist(i, (i + lignesParLot).clamp(0, lignes.length));
      final r = await ia.appeler('taches-ia', {'tache': 'import_cave', 'lignes': lot}, delai: const Duration(seconds: 75));
      if (!r.ok) {
        derniereErreur = r.limiteAtteinte ? 'limite_du_jour' : (r.erreur ?? 'serveur');
        AppLogger.warning('EXCEL_IMPORT', 'Lignes non lues par le sommelier : $derniereErreur');
        // Refusé une fois, refusé pour toutes : les lots suivants le seraient aussi.
        if (r.limiteAtteinte || r.sansAccord) break;
        continue;
      }
      final brut = r.donnees!['resultat'];
      final liste = brut is List ? brut : (brut is Map && brut['wines'] is List ? brut['wines'] as List : const []);
      final texte = ' ${VinsConnus.normaliser(lot.join(' '))} ';
      for (final x in liste.whereType<Map>()) {
        final v = ImportedWineCandidate.fromJson(Map<String, dynamic>.from(x))..doutes.add(DouteDImport.lecture);
        if (!ListeDeCave.sansNom(v.name) && _estDansCesLignes(v, texte)) lus.add(v);
      }
    }
    return lus;
  }

  /// Il a fait de lignes illisibles un « Château Margaux Selection 2024 » : un nom doit avoir un mot à lui dans le lot.
  static bool _estDansCesLignes(ImportedWineCandidate v, String texte) => VinsConnus.normaliser('${v.producer ?? ''} ${v.name}')
      .split(' ')
      .any((m) => m.length >= 3 && !const {'chateau', 'domaine', 'vin', 'wine', 'les', 'cru', 'grand', 'cuvee', 'selection'}.contains(m) && texte.contains(' $m '));
}
