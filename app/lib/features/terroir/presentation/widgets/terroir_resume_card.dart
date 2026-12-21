import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/fiche_terroir_models.dart';

/// Pilule inline discrète cliquable (`Bandol AOC ⓘ` ou `Domaine Tempier ⓘ`) — Piste C.
class PiluleInfoInline extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool accentOr;

  const PiluleInfoInline({
    super.key,
    required this.label,
    required this.onTap,
    this.accentOr = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final couleur = accentOr
        ? (isDark ? const Color(0xFFE6C574) : const Color(0xFF8C691F))
        : (isDark ? const Color(0xFFE58A9E) : const Color(0xFF6B1D2F));
    final fond = accentOr
        ? const Color(0xFFC8A253).withValues(alpha: isDark ? 0.14 : 0.10)
        : const Color(0xFF6B1D2F).withValues(alpha: isDark ? 0.18 : 0.07);
    final bord = accentOr
        ? const Color(0xFFC8A253).withValues(alpha: isDark ? 0.45 : 0.55)
        : const Color(0xFF6B1D2F).withValues(alpha: isDark ? 0.45 : 0.25);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: fond,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: bord),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: couleur,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.info_outline_rounded, size: 13.5, color: couleur),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pilule discrète d'action secondaire sur l'écran de scan (« Carnet terroir & règles »).
class PiluleCarnetTerroir extends StatelessWidget {
  final VoidCallback onTap;
  final String? sousLibelle;

  const PiluleCarnetTerroir({
    super.key,
    required this.onTap,
    this.sousLibelle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const or = Color(0xFFC8A253);
    final texte = isDark ? const Color(0xFFF3E5AB) : const Color(0xFF5D4312);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('bouton-carnet-terroir'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: or.withValues(alpha: isDark ? 0.14 : 0.11),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: or.withValues(alpha: isDark ? 0.48 : 0.62)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.menu_book_outlined, size: 16, color: texte),
              const SizedBox(width: 7),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Carnet terroir & règles', 'Terroir & appellation guide'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: texte,
                      ),
                    ),
                    if ((sousLibelle ?? '').trim().isNotEmpty)
                      Text(
                        sousLibelle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: texte.withValues(alpha: 0.8),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 17, color: texte),
            ],
          ),
        ),
      ),
    );
  }
}

/// Grille factuelle 2×2 + CTA insérée sous la carte Terroir en cave (`BottleDetailScreen`).
///
/// N'affiche QUE des faits réellement présents dans [fiche] — jamais de case vide ou inventée.
class ResumeTerroirCaveCard extends StatelessWidget {
  final FicheTerroirResolue fiche;
  final VoidCallback onOuvrirCarnet;

  const ResumeTerroirCaveCard({
    super.key,
    required this.fiche,
    required this.onOuvrirCarnet,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const bordeaux = Color(0xFF6B1D2F);
    const or = Color(0xFFC8A253);

    final tuiles = <({IconData icone, String titre, String valeur})>[];

    if ((fiche.solDetail ?? '').trim().isNotEmpty) {
      tuiles.add((
        icone: Icons.layers_outlined,
        titre: tr('Sol & géologie', 'Soil & geology'),
        valeur: fiche.solDetail!.trim(),
      ));
    }

    // 1re règle notable (élevage, irrigation ou vendanges en priorité)
    final regleCle = fiche.regles.where((r) =>
        r.categorie == CategorieRegle.elevage ||
        r.categorie == CategorieRegle.vendanges ||
        r.categorie == CategorieRegle.irrigation).firstOrNull ??
        fiche.regles.firstOrNull;
    if (regleCle != null) {
      tuiles.add((
        icone: Icons.gavel_outlined,
        titre: tr('Cahier des charges', 'Appellation rule'),
        valeur: regleCle.texte.texte,
      ));
    }

    if (fiche.rendementMaxHl != null) {
      tuiles.add((
        icone: Icons.speed_outlined,
        titre: tr('Rendement max', 'Max yield'),
        valeur: '${fiche.rendementMaxHl} hl/ha',
      ));
    } else if ((fiche.climat ?? '').trim().isNotEmpty) {
      tuiles.add((
        icone: Icons.wb_sunny_outlined,
        titre: tr('Climat', 'Climate'),
        valeur: fiche.climat!.trim(),
      ));
    }

    if (fiche.grandesAnnees.isNotEmpty) {
      tuiles.add((
        icone: Icons.star_outline_rounded,
        titre: tr('Grandes années', 'Great vintages'),
        valeur: fiche.grandesAnnees.take(4).join(', '),
      ));
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tuiles.isNotEmpty)
            LayoutBuilder(
              builder: (context, constraints) {
                final largeur = (constraints.maxWidth - 8) / 2;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in tuiles.take(4))
                      SizedBox(
                        width: largeur,
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFFAF6F0),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDark ? Colors.white12 : const Color(0xFFE6DAC7),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(t.icone, size: 14, color: or),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      t.titre,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: isDark ? const Color(0xFFE6C574) : const Color(0xFF8C691F),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                t.valeur,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.8,
                                  height: 1.3,
                                  color: isDark ? Colors.white.withValues(alpha: 0.88) : const Color(0xFF2B211F),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 10),
          InkWell(
            key: const ValueKey('ouvrir-carnet-terroir-cave'),
            onTap: onOuvrirCarnet,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: bordeaux.withValues(alpha: isDark ? 0.24 : 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: bordeaux.withValues(alpha: isDark ? 0.45 : 0.22),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.menu_book_outlined,
                    size: 16,
                    color: isDark ? const Color(0xFFE88A9E) : bordeaux,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      tr('Ouvrir le Carnet complet (Appellation & Domaine)',
                          'Open full guide (Appellation & Estate)'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? const Color(0xFFE88A9E) : bordeaux,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 15,
                    color: isDark ? const Color(0xFFE88A9E) : bordeaux,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
