import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/utils/langue.dart';
import '../../menu_scan/presentation/pastille_du_vin.dart';
import '../domain/enrichisseur_rayon.dart';
import '../domain/rayon_scanne.dart';
import '../domain/tracker_ar_rayon.dart';

/// Élément physique placé dans une étagère du Meuble Virtuel :
/// soit une bouteille identifiée, soit un emplacement masqué/illisible réservé honnêtement.
class _SlotMeuble {
  final double x;
  final double y;
  final AncreBouteilleAr? ancre;
  final AncreMasqueeAr? masque;

  const _SlotMeuble({required this.x, required this.y, this.ancre, this.masque});
  bool get estMasque => ancre == null;
}

/// Meuble Virtuel généré en direct depuis la vue AR (« Poser le bras ») :
/// - Organise physiquement toutes les bouteilles mappées par étagères (haut → bas, gauche → droite) ;
/// - Affiche une **couverture honnête** (`X / Y bouteilles détectées`) avec les emplacements masqués
///   bloqués en silhouettes translucides ;
/// - Permet d'explorer tranquillement (accord mets-vins, ✨ Halo continu, filtres) ou de retourner
///   compléter les bouteilles manquantes sans perdre celles déjà mappées.
class MeubleVirtuelRayonSheet extends StatefulWidget {
  final List<AncreBouteilleAr> ancres;
  final List<AncreMasqueeAr> masques;
  final String? platActif;
  final ValueChanged<BouteilleEnRayon> onOuvrirFiche;
  final VoidCallback onCompleterManquantes;
  final VoidCallback onChoisirPlat;

  const MeubleVirtuelRayonSheet({
    super.key,
    required this.ancres,
    required this.masques,
    this.platActif,
    required this.onOuvrirFiche,
    required this.onCompleterManquantes,
    required this.onChoisirPlat,
  });

  static Future<void> ouvrir(
    BuildContext context, {
    required List<AncreBouteilleAr> ancres,
    required List<AncreMasqueeAr> masques,
    String? platActif,
    required ValueChanged<BouteilleEnRayon> onOuvrirFiche,
    required VoidCallback onCompleterManquantes,
    required VoidCallback onChoisirPlat,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => MeubleVirtuelRayonSheet(
          ancres: ancres,
          masques: masques,
          platActif: platActif,
          onOuvrirFiche: onOuvrirFiche,
          onCompleterManquantes: onCompleterManquantes,
          onChoisirPlat: onChoisirPlat,
        ),
      );

  @override
  State<MeubleVirtuelRayonSheet> createState() => _MeubleVirtuelRayonSheetState();
}

class _MeubleVirtuelRayonSheetState extends State<MeubleVirtuelRayonSheet> {
  bool _modeHalo = false;
  String _filtreCouleur = 'all';

  static const _or = Color(0xFFC9A84C);

  /// Colormap continue 5 paliers (daltonien-friendly) partagée avec le mode ✨ Halo.
  static Color couleurHalo(double score) {
    final s = score.clamp(40.0, 98.0);
    const stops = [
      (40.0, Color(0xFF4B5563)), // ardoise
      (60.0, Color(0xFF7B2D5F)), // prune
      (74.0, Color(0xFFB86B35)), // cuivre
      (84.0, Color(0xFFD4AF37)), // or champagne
      (94.0, Color(0xFF26D0A8)), // émeraude
    ];
    for (var i = 0; i < stops.length - 1; i++) {
      final (s0, c0) = stops[i];
      final (s1, c1) = stops[i + 1];
      if (s <= s1) {
        final t = ((s - s0) / (s1 - s0)).clamp(0.0, 1.0);
        return Color.lerp(c0, c1, t)!;
      }
    }
    return stops.last.$2;
  }

  List<List<_SlotMeuble>> _construireEtageres() {
    final slots = <_SlotMeuble>[
      for (final a in widget.ancres)
        if (_filtreCouleur == 'all' || _matchCouleur(a.bouteille, _filtreCouleur))
          _SlotMeuble(x: a.centre.dx, y: a.centre.dy, ancre: a),
      if (_filtreCouleur == 'all')
        for (final m in widget.masques) _SlotMeuble(x: m.centre.dx, y: m.centre.dy, masque: m),
    ];
    if (slots.isEmpty) return const [];
    slots.sort((a, b) => a.y.compareTo(b.y));

    final etageres = <List<_SlotMeuble>>[];
    for (final s in slots) {
      if (etageres.isEmpty) {
        etageres.add([s]);
      } else {
        final yRef = etageres.last.map((e) => e.y).reduce((a, b) => a + b) / etageres.last.length;
        if ((s.y - yRef).abs() <= 0.18) {
          etageres.last.add(s);
        } else {
          etageres.add([s]);
        }
      }
    }
    for (final row in etageres) {
      row.sort((a, b) => a.x.compareTo(b.x));
    }
    return etageres;
  }

  static bool _matchCouleur(BouteilleEnRayon b, String c) {
    final v = b.vin;
    return switch (c) {
      'red' => v.isRed,
      'white' => v.isWhite,
      'rose' => v.isRose,
      'sparkling' => v.isSparkling,
      _ => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.ancres.length + widget.masques.length;
    final etageres = _construireEtageres();
    final meilleurId = widget.ancres.isEmpty
        ? null
        : ([...widget.ancres]
              ..sort((a, b) => EnrichisseurRayon.scoreComposite(b.bouteille)
                  .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille))))
            .first
            .bouteille
            .vin
            .id;

    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollCtrl) {
        return Container(
          key: const Key('meuble_virtuel_sheet'),
          decoration: const BoxDecoration(
            color: Color(0xFF141117),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Meuble virtuel du rayon', 'Virtual aisle shelf'),
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.masques.isNotEmpty
                                ? tr(
                                    '{n} / {t} bouteilles détectées · {m} masquées',
                                    '{n} / {t} bottles read · {m} hidden',
                                    {'n': widget.ancres.length, 't': total, 'm': widget.masques.length},
                                  )
                                : tr(
                                    '{n} bouteilles mappées · posez le bras pour choisir',
                                    '{n} bottles mapped · browse comfortably arm down',
                                    {'n': widget.ancres.length},
                                  ),
                            style: TextStyle(
                              color: widget.masques.isNotEmpty ? const Color(0xFFF7DC8B) : Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              // Barre sobre : Plat + ✨ Halo + Couleur + Rescanner les manquantes
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(
                  children: [
                    _chipAction(
                      label: (widget.platActif ?? '').isNotEmpty ? '🍽 ${widget.platActif!}' : '🍽 ${tr('Un plat ?', 'A dish?')}',
                      actif: (widget.platActif ?? '').isNotEmpty,
                      onTap: () {
                        Navigator.pop(context);
                        widget.onChoisirPlat();
                      },
                    ),
                    const SizedBox(width: 8),
                    _chipAction(
                      label: '✨ ${tr('Halo', 'Glow')}',
                      actif: _modeHalo,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _modeHalo = !_modeHalo);
                      },
                    ),
                    const SizedBox(width: 8),
                    for (final (code, label) in [
                      ('all', tr('Toutes', 'All')),
                      ('red', tr('Rouge', 'Red')),
                      ('white', tr('Blanc', 'White')),
                      ('rose', tr('Rosé', 'Rosé')),
                    ]) ...[
                      _chipAction(
                        label: label,
                        actif: _filtreCouleur == code,
                        onTap: () => setState(() => _filtreCouleur = code),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Expanded(
                child: etageres.isEmpty
                    ? Center(
                        child: Text(
                          tr('Aucune bouteille sur ce filtre.', 'No bottle matches this filter.'),
                          style: const TextStyle(color: Colors.white54),
                        ),
                      )
                    : ListView.builder(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                        itemCount: etageres.length,
                        itemBuilder: (_, idx) {
                          final row = etageres[idx];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('Étagère {n}', 'Shelf {n}', {'n': idx + 1}),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.45),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                SizedBox(
                                  height: 122,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: row.length,
                                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                                    itemBuilder: (_, j) {
                                      final slot = row[j];
                                      if (slot.estMasque) return _tuileMasquee();
                                      return _tuileBouteille(slot.ancre!, estTop1: slot.ancre!.bouteille.vin.id == meilleurId);
                                    },
                                  ),
                                ),
                                const SizedBox(height: 5),
                                // Planche bois sobre sous chaque étagère
                                Container(
                                  height: 5,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [Color(0xFF4A3322), Color(0xFF6B4B33), Color(0xFF3E291B)],
                                    ),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              if (widget.masques.isNotEmpty)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('meuble_completer_manquantes'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFF7DC8B),
                          side: BorderSide(color: _or.withValues(alpha: 0.55)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onCompleterManquantes();
                        },
                        icon: const Icon(Icons.center_focus_strong_rounded, size: 18),
                        label: Text(
                          tr(
                            'Rescanner les {m} emplacements masqués',
                            'Rescan {m} hidden slots',
                            {'m': widget.masques.length},
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _tuileBouteille(AncreBouteilleAr a, {required bool estTop1}) {
    final b = a.bouteille;
    final v = b.vin;
    final score = b.scoreAccordPlat ?? v.userMatchScore;
    final halo = _modeHalo && score != null ? couleurHalo(score) : null;

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onOuvrirFiche(b);
      },
      child: Container(
        width: 116,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: halo != null ? halo.withValues(alpha: 0.24) : const Color(0xFF211C25),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: halo ?? (estTop1 || b.envie != null ? _or : Colors.white.withValues(alpha: 0.14)),
            width: (estTop1 || b.envie != null || halo != null) ? 1.6 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                pastilleDuVin(v),
                const Spacer(),
                if (score != null)
                  Text(
                    '${score.round()} %',
                    style: TextStyle(
                      color: estTop1 ? const Color(0xFFF7DC8B) : Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Text(
                '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.15),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    (v.bottlePrice ?? 0) > 0 ? v.formaterPrix(v.bottlePrice!) : (v.appellation ?? ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
                if (b.envie != null) const Icon(Icons.star_rounded, size: 13, color: _or),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tuileMasquee() {
    return GestureDetector(
      onTap: () {
        Navigator.pop(context);
        widget.onCompleterManquantes();
      },
      child: Container(
        width: 82,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.help_outline_rounded, size: 22, color: Colors.white.withValues(alpha: 0.45)),
            const SizedBox(height: 6),
            Text(
              tr('Masquée', 'Hidden'),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 10.5, fontWeight: FontWeight.w600),
            ),
            Text(
              tr('Rescanner', 'Rescan'),
              textAlign: TextAlign.center,
              style: TextStyle(color: _or.withValues(alpha: 0.78), fontSize: 9.5, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chipAction({required String label, required bool actif, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: actif ? _or : Colors.white.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: actif ? Colors.black : Colors.white,
            fontSize: 12,
            fontWeight: actif ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
