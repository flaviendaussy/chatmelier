import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../features/cellar/domain/bottle.dart';
import '../../features/cellar/domain/cellar_furniture.dart';
import '../../features/cellar/domain/wine.dart';
import '../../features/cellar/domain/wine_service_advisor.dart';
import '../../features/cellar/domain/wine_image_service.dart';
import '../../features/cellar/data/favorite_wines_service.dart';
import '../utils/currency_helper.dart';
import 'wine_type_badge.dart';
import 'maturity_colorbar.dart';
import 'spirit_fill_bar.dart';
import 'bottle_image_view.dart';
import '../../shared/utils/langue.dart';
import '../utils/accent_lisible.dart';

class BottleCard extends StatelessWidget {
  final Bottle bottle;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const BottleCard({
    super.key,
    required this.bottle,
    this.onTap,
    this.onLongPress,
  });

  String _getMaturityLabel(DrinkWindowStatus status, bool isFr) {
    switch (status) {
      case DrinkWindowStatus.inPeak:
        return trSi(isFr, 'Apogée ✨', 'In Peak ✨');
      case DrinkWindowStatus.drinkSoon:
        return trSi(isFr, 'À boire ⏰', 'Drink Soon ⏰');
      case DrinkWindowStatus.aging:
        return trSi(isFr, 'En garde ⏳', 'Aging ⏳');
      case DrinkWindowStatus.tooYoung:
        return trSi(isFr, 'Trop jeune', 'Too Young');
      case DrinkWindowStatus.pastPeak:
        return trSi(isFr, 'Passé', 'Past Peak');
      case DrinkWindowStatus.notApplicable:
        return trSi(isFr, 'Sans apogée', 'No peak');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final wine = bottle.wine;
    final wineName = wine?.name ?? (trSi(isFr, 'Vin', 'Wine'));
    final producer = wine?.producer;
    final String vintageStr;
    if (wine?.vintage != null && wine!.vintage! > 0) {
      vintageStr = '${wine.vintage}';
    } else if (bottle.purchaseDate != null) {
      vintageStr = trSi(isFr, 'NM ({v1})', 'NV ({v1})', {'v1': bottle.purchaseDate!.year});
    } else {
      vintageStr = trSi(isFr, 'NM', 'NV');
    }
    final photo = WineImageService.resolveBottleDisplayImage(bottle, wine);
    final status = wine == null ? DrinkWindowStatus.inPeak : bottle.windowStatus;
    // La jauge d'un vin millésimé qui a une garde (04/12) : ni spiritueux, ni muté oxydatif, ni sans millésime.
    final fenetre = wine != null && wine.vintage != null && status.aUneGarde ? bottle.fenetreEffective : null;
    // Sur la photo assombrie : les couleurs claires du statut, celles de la jauge.
    final maturityColor = status.color;
    final maturityText = _getMaturityLabel(status, isFr);
    final displayPrice = bottle.purchasePrice ?? wine?.valeurFiable;
    final hasAppellation = wine != null && (wine.appellation?.isNotEmpty ?? false);
    final hasRegion = wine != null && wine.region.isNotEmpty;
    final hasRack = bottle.rack != null && bottle.rack!.isNotEmpty;
    final hasSlot = bottle.furnitureSlot != null && bottle.furnitureSlot!.isNotEmpty;
    final hasLocationInfo = hasAppellation || hasRegion || hasRack || hasSlot || bottle.hasLocation;

    return Card(
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: isDark ? 0.3 : 0.4),
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => context.push('/cellar/${bottle.id}'),
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Header Image Banner with Overlay Badges
            Stack(
              children: [
                SizedBox(
                  height: 120,
                  width: double.infinity,
                  child: BottleImageView(
                    imagePath: photo,
                    wineType: wine?.type,
                    width: double.infinity,
                    height: 120,
                    borderRadius: 0,
                    fit: BoxFit.cover,
                  ),
                ),
                // Gradient for contrast
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.45),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.6),
                        ],
                      ),
                    ),
                  ),
                ),
                // En haut : la couleur à gauche, l'apogée (ou le niveau) à droite, dans une même
                // rangée : un libellé long (« In invecchiamento », « Demasiado joven ») s'abrège au
                // lieu de passer sous le badge de couleur.
                Positioned(
                  top: 8,
                  left: 8,
                  right: 8,
                  child: Row(
                    children: [
                      if (wine != null) WineTypeBadge(type: wine.type),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          // Le niveau pour ce qui se boit à son rythme ; un porto vintage montre sa garde (05/12).
                          child: ((bottle.tracksFillLevel || (wine?.tracksFillLevel ?? false)) && (wine?.sansFenetreDeGarde ?? true))
                              ? Builder(
                                  builder: (context) {
                                    final fillLevel = bottle.fillLevel;
                                    final fillColor = fillLevel <= 20
                                        ? Colors.redAccent
                                        : fillLevel <= 50
                                            ? Colors.orangeAccent
                                            : Colors.amber.shade400;
                                    final borderColor = fillLevel <= 20
                                        ? Colors.red.shade700
                                        : fillLevel <= 50
                                            ? Colors.orange.shade700
                                            : Colors.amber.shade700;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.75),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: borderColor.withValues(alpha: 0.85), width: 1),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.local_bar, size: 10, color: fillColor),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              trSi(isFr, '{fillLevel}% plein', '{fillLevel}% full',
                                                  {'fillLevel': fillLevel}),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                                color: fillColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                )
                              : Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: maturityColor.withValues(alpha: 0.8), width: 1),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: maturityColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          maturityText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                            color: maturityColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Bottom-Left: Favorite Heart Toggle Button
                Positioned(
                  bottom: 6,
                  left: 6,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: FavoriteHeartButton(
                      wineOrBottleId: wine?.id ?? bottle.id,
                      size: 18,
                    ),
                  ),
                ),
                // Bottom-Right: Quantity Capsule
                Positioned(
                  bottom: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B1E3F),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Text(
                      '${bottle.quantity} btl',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // 2. Card Body with Content
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Producer
                    if (producer != null && producer.isNotEmpty)
                      Text(
                        producer,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: accentLisible(context, theme.colorScheme.primary),
                          letterSpacing: 0.2,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),

                    const SizedBox(height: 2),

                    // Wine Name & Vintage
                    Text(
                      '$wineName ($vintageStr)',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        height: 1.15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),

                    const SizedBox(height: 4),

                    if (hasLocationInfo)
                      Row(
                        children: [
                          Icon(Icons.place, size: 11, color: isDark ? Colors.white60 : Colors.black54),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Text(
                              [
                                if (hasAppellation)
                                  wine.appellation!
                                else if (hasRegion)
                                  wine.region,
                                if (hasSlot)
                                  CellarFurniture.describeSlotCode(bottle.furnitureSlot!, isFr)
                                else if (hasRack)
                                  Bottle.nomDuCasier(bottle.rack!, isFr)
                                else if (bottle.furnitureId != null && bottle.furnitureId!.isNotEmpty)
                                  trSi(isFr, 'En meuble', 'In furniture'),
                              ].join(' • '),
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? Colors.white70 : Colors.black87,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),

                    const Spacer(),

                    // Maturity Color Bar (wines only - spirits do not age in bottle)
                    if (wine != null && fenetre != null) ...[
                      // Les années au bout de la ligne de l'état, et la jauge sur toute la
                      // largeur de la tuile (retours du 08/10). Ce sont les années de la
                      // fenêtre effective — celle que dessine la jauge — et non les valeurs
                      // brutes, qui peuvent la contredire.
                      MaturityColorbar(
                        wine: wine,
                        fenetre: fenetre,
                        statut: status,
                        width: double.infinity,
                        height: 5,
                        // Les années de la fenêtre effective, même quand la fiche n'en porte pas (04/12).
                        fin: _finDeLaJauge(fenetre, status),
                      ),
                      const SizedBox(height: 6),
                    ] else if (bottle.tracksFillLevel || (wine?.tracksFillLevel ?? false)) ...[
                      Row(
                        children: [
                          Expanded(
                            child: SpiritFillBar(
                              fillLevel: bottle.fillLevel,
                              spiritType: wine?.type,
                              wineName: wine?.name,
                              width: double.infinity,
                              height: 5,
                              showLabel: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],

                    // Bottom Row: Price & Rating / Details hint
                    Row(
                      children: [
                        if (displayPrice != null && displayPrice > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD4AF37).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              CurrencyHelper.formatPrice(displayPrice, currency: bottle.currency),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: accentLisible(context, const Color(0xFFD4AF37)),
                              ),
                            ),
                          )
                        else
                          Text(
                            tr('En cave', 'In the cellar'),
                            style: TextStyle(
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        const Spacer(),
                        Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ce qu'on lit au bout de la jauge : les années de l'apogée, sauf pour un vin qui l'a
/// passée mais se boit encore — « À boire vite · 2018-2023 » se lisait comme une
/// contradiction en 2026 (revue du 20/10) : on dit jusqu'à quand.
String _finDeLaJauge(WineDrinkingWindowData f, DrinkWindowStatus statut) {
  if (statut == DrinkWindowStatus.drinkSoon) {
    return tr('d\'ici {an}', 'by {an}', {'an': f.drinkEnd});
  }
  return '${f.peakStart}-${f.peakEnd}';
}
