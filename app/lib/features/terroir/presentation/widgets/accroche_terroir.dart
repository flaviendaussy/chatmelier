import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../../../shared/utils/usage.dart';
import '../../../cellar/domain/wine.dart';
import '../../domain/carnet_terroir_resolver.dart';
import '../../domain/fiche_terroir_models.dart';
import '../../domain/fiches_domaines_resolver.dart';
import '../carnet_terroir_sheet.dart';

/// Un fait vérifié sur un vin, et l'onglet du Carnet Terroir qui le raconte en entier.
class FaitDeTerroir {
  final IconData icone;
  final String titre;
  final String texte;
  final OngletCarnetTerroir onglet;

  const FaitDeTerroir({required this.icone, required this.titre, required this.texte, required this.onglet});

  /// Ce qu'on sait de ce vin, le plus parlant d'abord : son millésime, son domaine, l'histoire du lieu, ce qu'il donne
  /// dans le verre, et la règle en dernier (« 100 % Chardonnay obligatoire » n'accroche personne). Rien d'écrit ici :
  /// tout vient des fiches.
  static List<FaitDeTerroir> pour(Wine vin, FicheTerroirResolue fiche) {
    String net(String? s) => (s ?? '').trim();
    final chronique = fiche.chroniqueMillesimeVin;
    final domaine = FichesDomainesResolver.trouverPourVin(vin);
    final regle = fiche.regles
            .where((r) =>
                r.categorie == CategorieRegle.elevage ||
                r.categorie == CategorieRegle.vendanges ||
                r.categorie == CategorieRegle.cepage)
            .firstOrNull ??
        fiche.regles.firstOrNull;
    final impact = fiche.impactVerre.firstOrNull;
    return [
      if (chronique != null && net(chronique.resume.texte).isNotEmpty)
        FaitDeTerroir(
          icone: Icons.wb_sunny_outlined,
          titre: '${chronique.annee} · ${chronique.badge.texte}',
          texte: net(chronique.resume.texte),
          onglet: OngletCarnetTerroir.grandesAnnees,
        ),
      if (domaine != null && net(domaine.histoire.texte).isNotEmpty)
        FaitDeTerroir(
          icone: Icons.home_work_outlined,
          titre: domaine.nomOfficiel,
          texte: net(domaine.histoire.texte),
          onglet: OngletCarnetTerroir.domaine,
        ),
      if (net(fiche.histoire).isNotEmpty)
        FaitDeTerroir(
          icone: Icons.history_edu_outlined,
          titre: tr('Son histoire', 'Its story'),
          texte: net(fiche.histoire),
          onglet: OngletCarnetTerroir.appellation,
        ),
      if (impact != null && net(impact.detail.texte).isNotEmpty)
        FaitDeTerroir(
          icone: Icons.wine_bar_outlined,
          titre: impact.titre.texte,
          texte: net(impact.detail.texte),
          onglet: OngletCarnetTerroir.solClimat,
        ),
      if (regle != null && net(regle.texte.texte).isNotEmpty)
        FaitDeTerroir(
          icone: Icons.gavel_outlined,
          titre: tr('La règle de l\'appellation', 'The appellation rule'),
          texte: net(regle.texte.texte),
          onglet: OngletCarnetTerroir.appellation,
        ),
    ];
  }

  /// Le fait à montrer : le plus précis, ou un autre chaque jour ([tournerLe]) là où l'on revient souvent.
  static FaitDeTerroir? choisir(List<FaitDeTerroir> faits, {DateTime? tournerLe}) {
    if (faits.isEmpty) return null;
    if (tournerLe == null) return faits.first;
    return faits[DateTime.utc(tournerLe.year, tournerLe.month, tournerLe.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay %
        faits.length];
  }
}

/// L'accroche du Carnet Terroir (31/12) : un vrai fait sur ce vin, lisible sans rien ouvrir.
///
/// Le Carnet n'avait que des pastilles de même allure que des étiquettes, et un bouton tout en bas des fiches ; il
/// manquait aux dégustations et aux cartes de restaurant. Sans fait vérifié, rien ne s'affiche.
class AccrocheTerroir extends StatelessWidget {
  final Wine vin;

  /// D'où elle s'ouvre, pour la mesure d'usage (`accroche_terroir_cave`…).
  final String lieu;

  /// Vrai là où l'on revient souvent (sa cave) : un autre fait chaque jour.
  final bool tourne;
  final EdgeInsetsGeometry marge;

  const AccrocheTerroir({
    super.key,
    required this.vin,
    required this.lieu,
    this.tourne = false,
    this.marge = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final fiche = CarnetTerroirResolver.resoudrePourVin(vin);
    if (fiche == null) return const SizedBox.shrink();
    final fait = FaitDeTerroir.choisir(FaitDeTerroir.pour(vin, fiche), tournerLe: tourne ? DateTime.now() : null);
    if (fait == null) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    const or = Color(0xFFC8A253);
    final accent = isDark ? const Color(0xFFE6C574) : const Color(0xFF7A5A17);
    final encre = isDark ? const Color(0xFFF5EFE6) : const Color(0xFF231B1A);
    final rayon = BorderRadius.circular(16);

    return Padding(
      padding: marge,
      child: Material(
        color: isDark ? or.withValues(alpha: 0.10) : const Color(0xFFFBF5E8),
        shape: RoundedRectangleBorder(
          borderRadius: rayon,
          side: BorderSide(color: or.withValues(alpha: isDark ? 0.45 : 0.6)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('accroche-terroir'),
          onTap: () {
            Usage.trace('accroche_terroir_$lieu');
            CarnetTerroirSheet.montrer(context, vin: vin, fiche: fiche, ongletInitial: fait.onglet);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(fait.icone, size: 17, color: accent),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            fait.titre,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: accent, height: 1.25),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 5),
                      Text(
                        fait.texte,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, height: 1.4, color: encre),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        tr('Lire le Carnet Terroir', 'Read the Terroir Notebook'),
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: accent),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, size: 22, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
