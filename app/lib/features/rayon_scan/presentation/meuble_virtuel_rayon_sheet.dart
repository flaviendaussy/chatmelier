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
  final double? budgetMax;
  final String? devise;
  final ValueChanged<double?>? onChangerBudget;
  final bool domainesIndependantsSeulement;
  final ValueChanged<bool>? onChangerDomainesIndependants;
  final int panierCount;
  final VoidCallback? onOuvrirPanier;
  final ValueChanged<BouteilleEnRayon> onOuvrirFiche;
  final VoidCallback onCompleterManquantes;
  final VoidCallback onChoisirPlat;

  const MeubleVirtuelRayonSheet({
    super.key,
    required this.ancres,
    required this.masques,
    this.platActif,
    this.budgetMax,
    this.devise,
    this.onChangerBudget,
    this.domainesIndependantsSeulement = false,
    this.onChangerDomainesIndependants,
    this.panierCount = 0,
    this.onOuvrirPanier,
    required this.onOuvrirFiche,
    required this.onCompleterManquantes,
    required this.onChoisirPlat,
  });

  static Future<void> ouvrir(
    BuildContext context, {
    required List<AncreBouteilleAr> ancres,
    required List<AncreMasqueeAr> masques,
    String? platActif,
    double? budgetMax,
    String? devise,
    ValueChanged<double?>? onChangerBudget,
    bool domainesIndependantsSeulement = false,
    ValueChanged<bool>? onChangerDomainesIndependants,
    int panierCount = 0,
    VoidCallback? onOuvrirPanier,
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
          budgetMax: budgetMax,
          devise: devise,
          onChangerBudget: onChangerBudget,
          domainesIndependantsSeulement: domainesIndependantsSeulement,
          onChangerDomainesIndependants: onChangerDomainesIndependants,
          panierCount: panierCount,
          onOuvrirPanier: onOuvrirPanier,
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
  late double? _budgetMax = widget.budgetMax;
  late bool _domainesIndependants = widget.domainesIndependantsSeulement;

  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF26D0A8);

  static String _symboleDevise(String? code) => switch ((code ?? '').toUpperCase()) {
        'GBP' => '£',
        'USD' => r'$',
        'CHF' => 'CHF',
        _ => '€',
      };

  void _cyclerBudget() {
    HapticFeedback.selectionClick();
    const paliers = <double?>[null, 10.0, 15.0, 20.0, 30.0, 50.0];
    final idx = paliers.indexWhere((p) => p == _budgetMax);
    final suivant = paliers[(idx + 1) % paliers.length];
    setState(() => _budgetMax = suivant);
    widget.onChangerBudget?.call(suivant);
  }

  bool _passerFiltres(BouteilleEnRayon b) {
    if (_domainesIndependants && b.estMarqueDistributeur) return false;
    if (_filtreCouleur != 'all' && !_matchCouleur(b, _filtreCouleur)) return false;
    if (_budgetMax != null && b.vin.bottlePrice != null && b.vin.bottlePrice! > _budgetMax!) {
      return false;
    }
    return true;
  }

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
        if (_passerFiltres(a.bouteille))
          _SlotMeuble(x: a.centre.dx, y: a.centre.dy, ancre: a),
      if (_filtreCouleur == 'all' && _budgetMax == null && !_domainesIndependants)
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
    final filtrees = [for (final a in widget.ancres) if (_passerFiltres(a.bouteille)) a];
    final aUnPlat = (widget.platActif ?? '').isNotEmpty;
    final top3 = ([...filtrees]
          ..sort((a, b) => EnrichisseurRayon.scoreComposite(b.bouteille, platActif: aUnPlat)
              .compareTo(EnrichisseurRayon.scoreComposite(a.bouteille, platActif: aUnPlat))))
        .take(3)
        .toList();
    final etageres = _construireEtageres();
    final meilleurId = top3.isNotEmpty ? top3.first.bouteille.vin.id : null;
    final afficherPodium = top3.length >= 2;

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
                    if (widget.panierCount > 0 && widget.onOuvrirPanier != null) ...[
                      GestureDetector(
                        key: const Key('meuble_ouvrir_panier'),
                        onTap: () {
                          Navigator.pop(context);
                          widget.onOuvrirPanier!();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: _or,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.shopping_basket_rounded, size: 14, color: Colors.black),
                              const SizedBox(width: 4),
                              Text(
                                '${widget.panierCount}',
                                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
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
                    KeyedSubtree(
                      key: const Key('meuble_filtre_budget'),
                      child: _chipAction(
                        label: _budgetMax != null
                            ? '≤ ${_budgetMax!.round()} ${_symboleDevise(widget.devise)}'
                            : tr('Budget ?', 'Budget?'),
                        actif: _budgetMax != null,
                        onTap: _cyclerBudget,
                      ),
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
                    KeyedSubtree(
                      key: const Key('meuble_domaines_independants'),
                      child: _chipAction(
                        label: tr('Domaines indépendants', 'Independent estates'),
                        actif: _domainesIndependants,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _domainesIndependants = !_domainesIndependants);
                          widget.onChangerDomainesIndependants?.call(_domainesIndependants);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    for (final (code, label) in [
                      ('all', tr('Toutes', 'All')),
                      ('red', tr('Rouge', 'Red')),
                      ('white', tr('Blanc', 'White')),
                      ('rose', tr('Rosé', 'Rosé')),
                      ('sparkling', tr('Bulles', 'Sparkling')),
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
                        itemCount: etageres.length + (afficherPodium ? 1 : 0),
                        itemBuilder: (_, rawIdx) {
                          if (afficherPodium && rawIdx == 0) {
                            return _podiumTop3(top3);
                          }
                          final idx = afficherPodium ? rawIdx - 1 : rawIdx;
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

  Widget _podiumTop3(List<AncreBouteilleAr> top3) {
    return Padding(
      key: const Key('meuble_podium_top3'),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_rounded, size: 15, color: _or),
              const SizedBox(width: 5),
              Text(
                tr('Top 3 du rayon', 'Top 3 on this shelf'),
                style: const TextStyle(
                  color: Color(0xFFF7DC8B),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: top3.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final b = top3[i].bouteille;
                final v = b.vin;
                final score = b.scoreAccordPlat ?? v.userMatchScore;
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onOuvrirFiche(b);
                  },
                  child: Container(
                    width: 148,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          _or.withValues(alpha: i == 0 ? 0.24 : 0.14),
                          const Color(0xFF211C25),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: i == 0 ? _or : _or.withValues(alpha: 0.42),
                        width: i == 0 ? 1.6 : 1.1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '#${i + 1}',
                              style: const TextStyle(color: Color(0xFFF7DC8B), fontSize: 12, fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(width: 5),
                            pastilleDuVin(v),
                            const Spacer(),
                            if (score != null)
                              Text(
                                '${score.round()} %',
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Expanded(
                          child: Text(
                            '${v.name}${v.vintage != null ? ' ${v.vintage}' : ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.12),
                          ),
                        ),
                        if ((v.bottlePrice ?? 0) > 0)
                          Text(
                            v.formaterPrix(v.bottlePrice!),
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 10.5, fontWeight: FontWeight.w600),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _tuileBouteille(AncreBouteilleAr a, {required bool estTop1}) {
    final b = a.bouteille;
    final v = b.vin;
    final score = b.scoreAccordPlat ?? v.userMatchScore;
    final halo = _modeHalo && score != null ? couleurHalo(score) : null;
    final pont = v.pontDeCave;
    final estDecevant = pont?.etaitDecevant == true && pont?.noteSur10 != null;
    final estAime = pont?.etaitAime == true && pont?.noteSur10 != null;
    final estBonPrixComm = b.prixConstateMedian != null &&
        v.bottlePrice != null &&
        v.bottlePrice! > 0 &&
        v.bottlePrice! <= b.prixConstateMedian! * 0.90;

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
            if (estDecevant || estAime)
              Container(
                margin: const EdgeInsets.only(bottom: 3),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: (estDecevant ? const Color(0xFFFF9800) : _emeraude).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: (estDecevant ? const Color(0xFFFF9800) : _emeraude).withValues(alpha: 0.58),
                    width: 0.7,
                  ),
                ),
                child: Text(
                  '${estDecevant ? '⚠' : '♥'} ${_fmtNote(pont!.noteSur10!)}/10',
                  style: TextStyle(
                    color: estDecevant ? const Color(0xFFFFB74D) : _emeraude,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              )
            else if (b.badgeBioCourt != null || (b.promoLot ?? '').trim().isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 3),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: (b.badgeBioCourt != null ? const Color(0xFF4CAF50) : const Color(0xFFFFB74D))
                      .withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  b.badgeBioCourt ?? b.promoLot!.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: b.badgeBioCourt != null ? const Color(0xFF81C784) : const Color(0xFFFFCC80),
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              )
            else if (estBonPrixComm)
              Container(
                margin: const EdgeInsets.only(bottom: 3),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: _emeraude.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: _emeraude.withValues(alpha: 0.55), width: 0.7),
                ),
                child: Text(
                  tr('Bon prix', 'Good price'),
                  style: const TextStyle(color: _emeraude, fontSize: 9, fontWeight: FontWeight.w800),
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

  static String _fmtNote(double n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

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
