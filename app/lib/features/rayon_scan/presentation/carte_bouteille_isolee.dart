import 'package:flutter/material.dart';

import '../../../shared/utils/langue.dart';
import '../../auth/domain/palais.dart';
import '../../auth/domain/taste_profile.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../menu_scan/presentation/pastille_du_vin.dart';
import '../domain/rayon_scanne.dart';

/// Carte flottante détaillée d'une bouteille isolée (Photo & Loupe AR V5) :
/// - **Anti-masquage automatique** : si la bouteille est dans la moitié basse (`ancreNormY > 0.48`,
///   ex. un Fitou sur l'étagère du bas), la carte se place en **haut** pour ne jamais la cacher ;
///   sinon elle se place en **bas** ;
/// - Compare visuellement le vin au profil de goûts de l'utilisateur (« Ton palais vs Ce vin ») ;
/// - Affiche l'accord mets-vins actif (ou les meilleurs accords) + accès 1 tap à la fiche complète.
class CarteBouteilleIsolee extends StatelessWidget {
  final BouteilleEnRayon bouteille;
  final double ancreNormY;
  final TasteProfile? palais;
  final String? platActif;
  final VoidCallback onOuvrirFiche;
  final VoidCallback onFermer;
  final VoidCallback? onComparer;
  final VoidCallback? onAjouterPanier;
  final bool estAuPanier;

  const CarteBouteilleIsolee({
    super.key,
    required this.bouteille,
    required this.ancreNormY,
    this.palais,
    this.platActif,
    required this.onOuvrirFiche,
    required this.onFermer,
    this.onComparer,
    this.onAjouterPanier,
    this.estAuPanier = false,
  });

  /// Vrai si la bouteille est dans la moitié basse → la carte doit s'afficher EN HAUT.
  bool get afficherEnHaut => ancreNormY > 0.48;

  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF26D0A8);

  @override
  Widget build(BuildContext context) {
    final v = bouteille.vin;
    final ecoMonnaie = _economieMonnaie(bouteille);

    return Material(
      key: const Key('carte_bouteille_isolee'),
      color: const Color(0xFF17131A).withValues(alpha: 0.96),
      borderRadius: BorderRadius.circular(18),
      elevation: 16,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _or.withValues(alpha: 0.55), width: 1.2),
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // En-tête sobre : pastille couleur cave + nom/domaine/appellation + score + fermer
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: pastilleDuVin(v),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (v.producer.trim().isNotEmpty &&
                              !v.name.toLowerCase().contains(v.producer.trim().toLowerCase()))
                            v.producer.trim(),
                          if ((v.appellation ?? '').trim().isNotEmpty) v.appellation!.trim(),
                          if ((v.bottlePrice ?? 0) > 0) v.formaterPrix(v.bottlePrice!),
                          if (ecoMonnaie != null) ecoMonnaie,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (v.userMatchScore != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: (v.userMatchScore! >= 82 ? _emeraude : _or).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: (v.userMatchScore! >= 82 ? _emeraude : _or).withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      '${v.userMatchScore!.round()} %',
                      style: TextStyle(
                        color: v.userMatchScore! >= 82 ? _emeraude : const Color(0xFFF7DC8B),
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 2),
                IconButton(
                  key: const Key('fermer_carte_isolee'),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  icon: const Icon(Icons.close_rounded, size: 18, color: Colors.white70),
                  onPressed: onFermer,
                ),
              ],
            ),

            // Comparaison rapide « Ton palais vs Ce vin » (3 axes clés)
            if (palais != null && palais!.isWellProvided) ...[
              const SizedBox(height: 9),
              _MiniComparaisonPalais(vin: v, palais: palais!),
            ],

            // Accord mets-vins actif ou suggestions principales
            if ((platActif ?? '').trim().isNotEmpty && bouteille.scoreAccordPlat != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Text('🍽', style: TextStyle(fontSize: 12)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${platActif!.trim()} · ${bouteille.scoreAccordPlat!.round()} %${bouteille.raisonAccordPlat != null ? ' — ${bouteille.raisonAccordPlat!}' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFF7DC8B), fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (v.foodPairings.isNotEmpty) ...[
              const SizedBox(height: 7),
              Text(
                '🍽 ${v.foodPairings.take(3).join(' · ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11),
              ),
            ],

            const SizedBox(height: 10),
            Row(
              children: [
                if (bouteille.apogee?.statut == StatutApogeeRayon.apogee)
                  _badgeDiscret(tr('Apogée', 'Peak'), _emeraude)
                else if (bouteille.apogee?.estPretPourCeSoir == true)
                  _badgeDiscret(tr('Prêt ce soir', 'Ready tonight'), Colors.white70)
                else if (bouteille.apogee?.statut == StatutApogeeRayon.aEncaver)
                  _badgeDiscret(tr('À encaver', 'Cellar'), _or),
                if (bouteille.envie != null) ...[
                  const SizedBox(width: 6),
                  _badgeDiscret('★ ${tr('Envie', 'Wishlist')}', _or),
                ],
                if (bouteille.badgeBioCourt case final bio?) ...[
                  const SizedBox(width: 6),
                  _badgeDiscret(bio, const Color(0xFF4CAF50)),
                ],
                if ((bouteille.promoLot ?? '').trim().isNotEmpty) ...[
                  const SizedBox(width: 6),
                  _badgeDiscret(bouteille.promoLot!.trim(), const Color(0xFFFFB74D)),
                ],
                if (v.pontDeCave?.type == TypeDeLien.dejaGoute && v.pontDeCave?.noteSur10 != null) ...[
                  const SizedBox(width: 6),
                  if (v.pontDeCave!.etaitDecevant)
                    _badgeDiscret(
                      '⚠ ${tr('Déjà noté', 'Rated')} ${_fmtNote(v.pontDeCave!.noteSur10!)}/10',
                      const Color(0xFFFF9800),
                    )
                  else if (v.pontDeCave!.etaitAime)
                    _badgeDiscret(
                      '♥ ${_fmtNote(v.pontDeCave!.noteSur10!)}/10',
                      _emeraude,
                    ),
                ],
                const Spacer(),
                if (onAjouterPanier != null) ...[
                  IconButton(
                    key: const Key('carte_isolee_panier'),
                    tooltip: estAuPanier ? tr('Au panier', 'In basket') : tr('+ Panier', '+ Basket'),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    icon: Icon(
                      estAuPanier ? Icons.shopping_basket_rounded : Icons.add_shopping_cart_rounded,
                      size: 18,
                      color: estAuPanier ? _emeraude : Colors.white70,
                    ),
                    onPressed: onAjouterPanier,
                  ),
                  const SizedBox(width: 2),
                ],
                if (onComparer != null) ...[
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white70,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onComparer,
                    child: Text(tr('Duel', 'Duel'), style: const TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 4),
                ],
                FilledButton(
                  key: const Key('carte_isolee_ouvrir_fiche'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _or,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onOuvrirFiche,
                  child: Text(tr('Fiche complète →', 'Full sheet →'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _badgeDiscret(String label, Color couleur) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(color: couleur, fontSize: 10.5, fontWeight: FontWeight.w700),
        ),
      );

  static String _fmtNote(double n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

  /// Affiche l'économie en monnaie (`-5 £`) plutôt qu'un second pourcentage confus.
  static String? _economieMonnaie(BouteilleEnRayon b) {
    final p = b.vin.bottlePrice;
    final barre = b.prixBarre;
    if (p != null && barre != null && barre > p + 0.05) {
      final eco = barre - p;
      return '-${b.vin.formaterPrix(eco)}';
    }
    return b.mentionPromo;
  }
}

class _MiniComparaisonPalais extends StatelessWidget {
  final MenuWine vin;
  final TasteProfile palais;

  const _MiniComparaisonPalais({required this.vin, required this.palais});

  @override
  Widget build(BuildContext context) {
    final fam = TasteProfile.familleDe(vin.wineType) ?? 'rouge';
    final axes = vin.isRed
        ? [
            (tr('Corps', 'Body'), vin.metrics.body, palais.valeurPalais(fam, AxesDuPalais.corps)),
            (tr('Tanins', 'Tannins'), vin.metrics.tannins, palais.valeurPalais(fam, AxesDuPalais.tanins)),
            (tr('Boisé', 'Oak'), vin.metrics.oak, palais.valeurPalais(fam, AxesDuPalais.boise)),
          ]
        : [
            (tr('Fraîcheur', 'Freshness'), vin.metrics.acidity, palais.valeurPalais(fam, AxesDuPalais.fraicheur)),
            (tr('Corps', 'Body'), vin.metrics.body, palais.valeurPalais(fam, AxesDuPalais.corps)),
            (tr('Boisé', 'Oak'), vin.metrics.oak, palais.valeurPalais(fam, AxesDuPalais.boise)),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              tr('Ton palais (zone or) vs ce vin (point blanc)', 'Your palate (gold zone) vs this wine (dot)'),
              style: TextStyle(color: Colors.white.withValues(alpha: 0.52), fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 5),
        for (final (label, valVin, pref01) in axes)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  child: Text(
                    label,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 10.5),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, c) {
                      final w = c.maxWidth;
                      final vinFrac = (valVin / 10.0).clamp(0.04, 0.96);
                      final prefFrac = pref01?.clamp(0.12, 0.88);
                      return SizedBox(
                        height: 12,
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            if (prefFrac != null)
                              Positioned(
                                left: ((prefFrac - 0.16).clamp(0.0, 1.0)) * w,
                                width: ((prefFrac + 0.16).clamp(0.0, 1.0) - (prefFrac - 0.16).clamp(0.0, 1.0)) * w,
                                child: Container(
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFC9A84C).withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            Positioned(
                              left: (vinFrac * w - 4.5).clamp(0.0, w - 9),
                              child: Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: const Color(0xFF17131A), width: 1.2),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
