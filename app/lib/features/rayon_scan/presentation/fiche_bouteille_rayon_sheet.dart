import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/palais_v3_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/presentation/widgets/vin_sur_mes_courbes.dart';
import '../../cellar/domain/wine.dart';
import '../../sommelier/domain/profil_du_vin.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../menu_scan/domain/cellar_bridge.dart';
import '../../menu_scan/domain/explication_du_score.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../terroir/domain/carnet_terroir_resolver.dart';
import '../../terroir/domain/fiches_domaines_resolver.dart';
import '../../terroir/presentation/carnet_terroir_sheet.dart';
import '../data/panier_rayon_provider.dart';
import '../data/rayon_scan_service.dart';
import '../domain/rayon_scanne.dart';
import 'scanner_ean_rayon_sheet.dart';

/// Écran 3 — Fiche bouteille en 1 tap depuis une bulle (ou la liste) d'un rayon scanné.
class FicheBouteilleRayonSheet extends ConsumerStatefulWidget {
  final BouteilleEnRayon bouteille;
  final PhotoDuRayon? photo;
  final String? platActif;
  final String? nomMagasin;
  final ValueChanged<BouteilleEnRayon>? onCorriger;

  const FicheBouteilleRayonSheet({
    super.key,
    required this.bouteille,
    this.photo,
    this.platActif,
    this.nomMagasin,
    this.onCorriger,
  });

  static Future<void> montrer(
    BuildContext context, {
    required BouteilleEnRayon bouteille,
    PhotoDuRayon? photo,
    String? platActif,
    String? nomMagasin,
    ValueChanged<BouteilleEnRayon>? onCorriger,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => FicheBouteilleRayonSheet(
          bouteille: bouteille,
          photo: photo,
          platActif: platActif,
          nomMagasin: nomMagasin,
          onCorriger: onCorriger,
        ),
      );

  @override
  ConsumerState<FicheBouteilleRayonSheet> createState() => _FicheBouteilleRayonSheetState();
}

class _FicheBouteilleRayonSheetState extends ConsumerState<FicheBouteilleRayonSheet> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFC9A84C);
  static const _emeraude = Color(0xFF00897B);

  bool _ajoutEnvieEnCours = false;
  bool _ajouteEnEnvieLocal = false;
  bool _eanLieLocal = false;
  late BouteilleEnRayon _bCourante = widget.bouteille;

  BouteilleEnRayon get _b => _bCourante;
  MenuWine get _vin => _b.vin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final profils = ref.watch(tasteProfilesListProvider);
    final palais = switch (profils) {
      AsyncData(:final value) when value.isNotEmpty =>
        value.firstWhere((p) => p.isPrimary, orElse: () => value.first),
      _ => null,
    };
    final modeleV3 = ref.watch(modelePalaisV3Provider);
    final envies = ref.watch(enviesProvider).valueOrNull ?? const <EnvieVin>[];
    final envieLive = CorrespondanceEnvie.pourVinDeCarte(_vin, envies) ?? _b.envie;
    final dejaEnEnvie = envieLive != null || _ajouteEnEnvieLocal;
    ref.watch(panierRayonProvider);
    final auPanier = ref.read(panierRayonProvider.notifier).contient(_b);

    final explication = palais != null && _vin.userMatchScore != null
        ? ExplicationDuScore.expliquerAvecModele(_vin, palais, modeleV3)
        : null;

    final ficheTerroir = _b.ficheTerroirId != null
        ? CarnetTerroirResolver.ficheParId(_b.ficheTerroirId)
        : CarnetTerroirResolver.trouverFiche(
            appellation: _vin.appellation,
            region: _vin.region,
            pays: _vin.country,
            nom: _vin.name,
          );
    final ficheDomaine = _b.ficheDomaineId != null
        ? FichesDomainesResolver.parId(_b.ficheDomaineId)
        : FichesDomainesResolver.trouver(
            producteur: _vin.producer,
            nom: _vin.name,
            appellation: _vin.appellation ?? _vin.region,
            pays: _vin.country,
          );

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1720) : const Color(0xFFFAF7F2),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _enteteBouteille(theme, isDark),
                    if (_b.badgeBioCourt != null ||
                        ((_b.promoLot ?? '').trim().isNotEmpty && _b.badgePromoCourt != _b.promoLot!.trim()) ||
                        _b.comparaisonPrixCave != null) ...[
                      const SizedBox(height: 10),
                      _badgesRayonV11(isDark),
                    ],
                    if (_b.prixConstateMedian != null && _b.prixConstateMedian! > 0) ...[
                      const SizedBox(height: 10),
                      _bandeauPrixConstate(isDark),
                    ],
                    if (envieLive != null) ...[
                      const SizedBox(height: 12),
                      _bandeauEnvie(envieLive, isDark),
                    ],
                    if (_vin.pontDeCave case final pont?) ...[
                      const SizedBox(height: 10),
                      _bandeauCave(pont, isDark),
                    ],
                    if (_vin.userMatchScore != null) ...[
                      const SizedBox(height: 12),
                      _cartePalais(theme, isDark, explication),
                    ],
                    const SizedBox(height: 12),
                    _cartesApogeeEtAccord(theme, isDark),
                    if (palais != null && _vin.userMatchScore != null) ...[
                      Builder(builder: (_) {
                        final profil = ProfilDuVin.deLaCarte(_vin);
                        if (!VinSurMesCourbes.possible(profil)) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: VinSurMesCourbes(profil: profil, palais: palais),
                        );
                      }),
                    ],
                    if ((_vin.sommelierComment ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        _vin.sommelierComment!.trim(),
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.38,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ],
                    if (ficheTerroir != null || ficheDomaine != null) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: TextButton.icon(
                          key: const Key('rayon_fiche_terroir'),
                          onPressed: () {
                            final vinTerroir = Wine(
                              id: _vin.id,
                              name: _vin.name,
                              producer: _vin.producer.trim().isEmpty ? null : _vin.producer.trim(),
                              vintage: _vin.vintage,
                              type: _vin.wineType,
                              country: _vin.country ?? '',
                              region: _vin.region ?? '',
                              appellation: _vin.appellation,
                            );
                            if (ficheTerroir == null && ficheDomaine != null) {
                              CarnetTerroirSheet.montrerDomaine(context, ficheDomaine);
                            } else {
                              CarnetTerroirSheet.montrer(context, vin: vinTerroir);
                            }
                          },
                          icon: Icon(Icons.auto_stories_outlined,
                              size: 18, color: accentLisible(context, _or)),
                          label: Text(
                            tr('Ouvrir le Carnet Terroir →', 'Open Terroir Notebook →'),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: accentLisible(context, _or),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Center(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 4,
                        children: [
                          TextButton.icon(
                            key: const Key('rayon_lier_ean'),
                            onPressed: _eanLieLocal ? null : _lierCodeBarres,
                            icon: Icon(
                              _eanLieLocal ? Icons.check_circle_outline : Icons.qr_code_2_rounded,
                              size: 17,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                            label: Text(
                              _eanLieLocal
                                  ? tr('Code-barres mémorisé ✓', 'Barcode saved ✓')
                                  : tr('Associer code-barres', 'Link barcode'),
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('rayon_corriger_vin'),
                            onPressed: _ouvrirCorrection,
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                            label: Text(
                              tr('Corriger ce vin / ce prix', 'Fix wine / price'),
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: FilledButton(
                      key: const Key('rayon_je_la_prends'),
                      style: FilledButton.styleFrom(
                        backgroundColor: _bordeaux,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _choisirActionAchat,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            tr('Je la prends', 'I\'ll take this one'),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            tr('cave / ce soir', 'cellar / tonight'),
                            style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.85)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      key: const Key('rayon_ajouter_panier'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: auPanier ? _emeraude : accentLisible(context, _bordeaux),
                        side: BorderSide(color: (auPanier ? _emeraude : _bordeaux).withValues(alpha: 0.7)),
                        minimumSize: const Size.fromHeight(50),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        ref.read(panierRayonProvider.notifier).ajouter(_b, nomMagasin: widget.nomMagasin);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            duration: const Duration(milliseconds: 1400),
                            content: Text(tr('Ajouté au panier de courses.', 'Added to shopping basket.')),
                          ),
                        );
                      },
                      icon: Icon(
                        auPanier ? Icons.shopping_basket_rounded : Icons.add_shopping_cart_rounded,
                        size: 17,
                      ),
                      label: Text(
                        auPanier ? tr('Panier ✓', 'Basket ✓') : tr('+ Panier', '+ Basket'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      key: const Key('rayon_ajouter_envie'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: accentLisible(context, _or),
                        side: BorderSide(color: _or.withValues(alpha: 0.7)),
                        minimumSize: const Size.fromHeight(50),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: (dejaEnEnvie || _ajoutEnvieEnCours) ? null : _ajouterEnEnvie,
                      icon: Icon(dejaEnEnvie ? Icons.bookmark : Icons.bookmark_add_outlined, size: 17),
                      label: Text(
                        dejaEnEnvie ? tr('Envie ✓', 'Saved ✓') : tr('+ Envie', '+ Wishlist'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _enteteBouteille(ThemeData theme, bool isDark) {
    final sousTitreParts = <String>[
      if ((_vin.appellation ?? '').trim().isNotEmpty)
        _vin.appellation!.trim()
      else if ((_vin.region ?? '').trim().isNotEmpty)
        _vin.region!.trim(),
      _libelleCouleur(_vin.wineType),
      if (_b.estDomaineIdentifie)
        tr('Domaine identifié', 'Verified estate')
      else if (_b.estMarqueDistributeur)
        tr('Marque distributeur', 'Store brand'),
    ];
    final prix = _vin.bottlePrice;
    final promoBadge = _b.badgePromoCourt;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _vignetteBouteille(isDark),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_vin.name}${_vin.vintage != null ? ' ${_vin.vintage}' : ''}',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  height: 1.18,
                ),
              ),
              if (_vin.producer.trim().isNotEmpty &&
                  !_vin.name.toLowerCase().contains(_vin.producer.trim().toLowerCase()))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    _vin.producer.trim(),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: accentLisible(context, _bordeaux),
                    ),
                  ),
                ),
              if (sousTitreParts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    sousTitreParts.join(' · '),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ),
              if (prix != null && prix > 0) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _vin.formaterPrix(prix),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    if (_b.prixBarre != null && _b.prixBarre! > prix)
                      Text(
                        _vin.formaterPrix(_b.prixBarre!),
                        style: TextStyle(
                          fontSize: 13.5,
                          decoration: TextDecoration.lineThrough,
                          color: isDark ? Colors.white54 : Colors.black45,
                        ),
                      ),
                    if (promoBadge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _emeraude,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          promoBadge,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Vignette recadrée en temps réel autour de `boite` sur la photo du rayon (pour retrouver
  /// instantanément la bouteille sur l'étagère).
  Widget _vignetteBouteille(bool isDark) {
    final photo = widget.photo;
    final boite = _b.boite;
    final provider = _providerPhoto(photo);
    const w = 68.0;
    const h = 94.0;
    if (provider == null || boite == null) {
      return Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.wine_bar_outlined, color: accentLisible(context, _bordeaux), size: 30),
      );
    }
    // Centre la fenêtre de recadrage sur la boîte détectée avec un zoom doux.
    final cx = ((boite.xmin + boite.xmax) / 2).clamp(0.05, 0.95);
    final cy = ((boite.ymin + boite.ymax) / 2).clamp(0.05, 0.95);
    final zoom = (0.75 / boite.hauteur.clamp(0.14, 0.85)).clamp(1.4, 4.5);

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: w,
        height: h,
        color: Colors.black,
        child: LayoutBuilder(
          builder: (_, c) => Transform.scale(
            scale: zoom,
            alignment: Alignment(cx * 2 - 1, cy * 2 - 1),
            child: Image(
              image: provider,
              width: c.maxWidth,
              height: c.maxHeight,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(Icons.wine_bar_outlined, color: Colors.white54),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bandeauEnvie(EnvieVin envie, bool isDark) {
    final precision = switch (envie.typeEnvie) {
      TypeEnvie.appellation => tr('Appellation {n}', 'Appellation {n}', {'n': envie.nomLibre}),
      TypeEnvie.domaine => tr('Domaine {n}', 'Estate {n}', {'n': envie.nomLibre}),
      TypeEnvie.vin => envie.titreAffiche,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: _or.withValues(alpha: isDark ? 0.18 : 0.16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _or.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.star_rounded, color: _or, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('Sur votre liste d\'envies ({p})', 'On your wishlist ({p})', {'p': precision}),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isDark ? const Color(0xFFF3D88B) : const Color(0xFF6B4F08),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bandeauCave(LienAvecMaCave pont, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(pont.emoji, style: const TextStyle(fontSize: 15)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              pont.detail != null && pont.detail!.isNotEmpty
                  ? '${pont.libelle} · ${pont.detail}'
                  : pont.libelle,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bandeauPrixConstate(bool isDark) {
    final med = _b.prixConstateMedian!;
    final obs = _b.nbObservationsComm ?? 1;
    final pct = _b.ecartPrixConstatePct;
    final bonneAffaire = _b.estSousPrixConstate;
    final prixMedStr = _vin.formaterPrix(med);
    final texte = bonneAffaire && pct != null
        ? tr(
            'Vraie bonne affaire : -{p} % sous le prix constaté ({m} · {n} obs.)',
            'Verified deal: -{p}% below observed price ({m} · {n} obs.)',
            {'p': pct, 'm': prixMedStr, 'n': obs},
          )
        : tr(
            'Prix médian constaté ailleurs : {m} ({n} obs.)',
            'Observed median price elsewhere: {m} ({n} obs.)',
            {'m': prixMedStr, 'n': obs},
          );
    return Container(
      key: const Key('rayon_bandeau_prix_constate'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bonneAffaire
            ? _emeraude.withValues(alpha: isDark ? 0.20 : 0.14)
            : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: bonneAffaire ? Border.all(color: _emeraude.withValues(alpha: 0.45)) : null,
      ),
      child: Row(
        children: [
          Icon(
            bonneAffaire ? Icons.verified_outlined : Icons.insights_outlined,
            size: 17,
            color: bonneAffaire ? _emeraude : (isDark ? Colors.white60 : Colors.black54),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              texte,
              style: TextStyle(
                fontSize: 12,
                fontWeight: bonneAffaire ? FontWeight.w700 : FontWeight.w500,
                color: bonneAffaire
                    ? (isDark ? const Color(0xFF7CE7D7) : const Color(0xFF005B50))
                    : (isDark ? Colors.white70 : Colors.black87),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cartePalais(ThemeData theme, bool isDark, ExplicationDuScore? explication) {
    final score = _vin.userMatchScore!.round();
    final estConsensus = _b.scoresConvives.length >= 2;
    final raison = (explication != null && explication.raisons.isNotEmpty)
        ? explication.raisons.first.phrase
        : (explication?.libellePole ?? _vin.sommelierComment ?? '');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF271D26) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _bordeaux.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            estConsensus
                ? tr('{n} % de consensus pour le groupe', '{n}% group consensus', {'n': score})
                : tr('{n} % pour votre palais', '{n}% for your palate', {'n': score}),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: accentLisible(context, _bordeaux),
            ),
          ),
          if (estConsensus) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in _b.scoresConvives.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _bordeaux.withValues(alpha: isDark ? 0.24 : 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${e.key} : ${e.value.round()} %',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : _bordeaux,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (raison.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              raison.trim(),
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cartesApogeeEtAccord(ThemeData theme, bool isDark) {
    final apogee = _b.apogee;
    final libelleApogee = switch (apogee?.statut ?? StatutApogeeRayon.inconnu) {
      StatutApogeeRayon.apogee => tr('À son apogée', 'At peak'),
      StatutApogeeRayon.pretCeSoir => tr('Prêt ce soir', 'Ready tonight'),
      StatutApogeeRayon.aEncaver => tr('À encaver', 'Cellar first'),
      StatutApogeeRayon.aOuvrirVite => tr('À ouvrir vite', 'Drink soon'),
      StatutApogeeRayon.inconnu => tr('Non précisé', 'Not specified'),
    };
    final detailApogee = apogee?.plage != null ? '$libelleApogee (${apogee!.plage})' : libelleApogee;
    final accords = _vin.foodPairings.isNotEmpty
        ? _vin.foodPairings.take(3).join(', ')
        : (_b.raisonAccordPlat ?? tr('À table ou en apéritif', 'At the table or aperitif'));

    Widget bloc(String titre, String corps) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF252028) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.18)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titre,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white54 : Colors.black54,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  corps,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bloc(tr('Apogée :', 'Window:'), detailApogee),
        const SizedBox(width: 10),
        bloc(
          widget.platActif != null && widget.platActif!.trim().isNotEmpty
              ? tr('Accord ({p}) :', 'Pairing ({p}):', {'p': widget.platActif!.trim()})
              : tr('Accords :', 'Pairings:'),
          accords,
        ),
      ],
    );
  }

  /// Choix validé avec Flavien : « Je la prends » propose Ajouter à ma cave ou Déguster ce soir
  /// (zéro nouvel appel IA : on passe le [ScanResult] prérempli).
  Future<void> _choisirActionAchat() async {
    final choix = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _vin.name,
                style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              ListTile(
                key: const Key('rayon_action_cave'),
                leading: const Icon(Icons.inventory_2_outlined, color: _bordeaux),
                title: Text(tr('Ajouter à ma cave', 'Add to my cellar')),
                subtitle: Text(tr('Ouvre la fiche préremplie avec le prix et l\'apogée',
                    'Opens the prefilled bottle sheet with price and window')),
                onTap: () => Navigator.pop(c, 'cave'),
              ),
              ListTile(
                key: const Key('rayon_action_deguster'),
                leading: const Icon(Icons.wine_bar_outlined, color: Color(0xFFE65100)),
                title: Text(tr('Déguster ce soir', 'Taste tonight')),
                subtitle: Text(tr('Retenir pour la noter après ouverture',
                    'Save to rate after opening')),
                onTap: () => Navigator.pop(c, 'deguster'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choix == null) return;
    final scanResult = _b.versScanResult();
    final extra = <String, dynamic>{
      'path': widget.photo?.cheminLocal ?? '',
      'scanResult': scanResult,
      'initialScanResult': scanResult,
    };
    final routeur = GoRouter.of(context);
    Navigator.of(context).pop();
    if (choix == 'cave') {
      routeur.push('/review', extra: extra);
    } else {
      routeur.push('/scan/deguster', extra: extra);
    }
  }

  Future<void> _lierCodeBarres() async {
    final res = await ScannerEanRayonSheet.ouvrir(context, pourLierNom: _vin.name);
    if (!mounted || res == null) return;
    final ok = await ref.read(rayonScanServiceProvider).enregistrerEnCatalogueCollectif(
          _b,
          ean13: res.ean13,
        );
    if (!mounted) return;
    if (ok) {
      setState(() => _eanLieLocal = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(
            'Code-barres {ean} associé ! Les prochains scans seront instantanés.',
            'Barcode {ean} linked! Future lookups will be instant.',
            {'ean': res.ean13},
          )),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(
            'Impossible d\'enregistrer ce code-barres pour le moment.',
            'Couldn\'t save this barcode right now.',
          )),
        ),
      );
    }
  }

  Future<void> _ajouterEnEnvie() async {
    setState(() => _ajoutEnvieEnCours = true);
    try {
      await ref.read(enviesRepositoryProvider).ajouter(
            nomLibre: _vin.name,
            producteur: _vin.producer.trim().isEmpty ? null : _vin.producer.trim(),
            millesime: _vin.vintage,
            region: _vin.appellation ?? _vin.region,
            couleur: _vin.wineType,
            source: 'consulter',
            pays: _vin.country,
            terroirId: _b.ficheTerroirId,
            domaineId: _b.ficheDomaineId,
          );
      ref.invalidate(enviesProvider);
      if (mounted) {
        setState(() => _ajouteEnEnvieLocal = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Ajouté à votre liste d\'envies.', 'Added to your wishlist.'))),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Impossible d\'enregistrer cette envie.', 'Couldn\'t save to wishlist.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _ajoutEnvieEnCours = false);
    }
  }

  static ImageProvider? _providerPhoto(PhotoDuRayon? photo) {
    if (photo == null || photo.cheminLocal.isEmpty) return null;
    if (photo.cheminLocal.startsWith('mem://')) {
      final bytes = RayonScanService.apercuEnMemoire(photo.cheminLocal);
      return bytes != null ? MemoryImage(bytes) : null;
    }
    if (kIsWeb) return null;
    final file = File(photo.cheminLocal);
    return file.existsSync() ? FileImage(file) : null;
  }

  Widget _badgesRayonV11(bool isDark) {
    final bio = _b.badgeBioCourt;
    final lot = (_b.promoLot ?? '').trim();
    final afficherPromoLot = lot.isNotEmpty && _b.badgePromoCourt != lot;
    final compCave = _b.comparaisonPrixCave;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (bio != null)
          _badgeCompact(bio, const Color(0xFF2E7D32), Icons.eco_outlined),
        if (afficherPromoLot)
          _badgeCompact(lot, const Color(0xFFE65100), Icons.local_offer_outlined),
        if (compCave != null)
          _badgeCompact(
            compCave.ecartPct < 0
                ? tr('Moins cher qu\'en cave ({p} %)', 'Cheaper than cellar ({p}%)', {'p': compCave.ecartPct})
                : (compCave.ecartPct > 0
                    ? tr('+{p} % vs votre cave', '+{p}% vs your cellar', {'p': compCave.ecartPct})
                    : tr('Même prix qu\'en cave', 'Same price as cellar')),
            compCave.ecartPct <= 0 ? _emeraude : const Color(0xFFE65100),
            Icons.home_outlined,
          ),
      ],
    );
  }

  Widget _badgeCompact(String label, Color couleur, IconData icone) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: couleur.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 13, color: couleur),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: couleur),
            ),
          ],
        ),
      );

  Future<void> _ouvrirCorrection() async {
    final corrigee = await showDialog<BouteilleEnRayon>(
      context: context,
      builder: (_) => _DialogCorrectionVinRayon(bouteille: _b),
    );
    if (!mounted || corrigee == null) return;
    final ancienneCle = _b.cleVin;
    setState(() => _bCourante = corrigee);
    widget.onCorriger?.call(corrigee);
    try {
      await ref.read(rayonScanServiceProvider).corrigerEnCatalogueCollectif(
            ancienneCle: ancienneCle,
            corrigee: corrigee,
          );
    } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Correction enregistrée ✓', 'Correction saved ✓'))),
    );
  }

  static String _libelleCouleur(String type) => switch (type.toLowerCase()) {
        'white' || 'blanc' => tr('Blanc', 'White'),
        'rose' || 'rosé' => tr('Rosé', 'Rosé'),
        'sparkling' => tr('Effervescent', 'Sparkling'),
        'dessert' || 'sweet' => tr('Doux', 'Sweet'),
        'fortified' => tr('Muté', 'Fortified'),
        _ => tr('Rouge', 'Red'),
      };
}

class _DialogCorrectionVinRayon extends StatefulWidget {
  final BouteilleEnRayon bouteille;
  const _DialogCorrectionVinRayon({required this.bouteille});

  @override
  State<_DialogCorrectionVinRayon> createState() => _DialogCorrectionVinRayonState();
}

class _DialogCorrectionVinRayonState extends State<_DialogCorrectionVinRayon> {
  late final TextEditingController _nomCtrl;
  late final TextEditingController _prodCtrl;
  late final TextEditingController _milCtrl;
  late final TextEditingController _prixCtrl;
  late String _typeVin;

  @override
  void initState() {
    super.initState();
    final v = widget.bouteille.vin;
    _nomCtrl = TextEditingController(text: v.name);
    _prodCtrl = TextEditingController(text: v.producer);
    _milCtrl = TextEditingController(text: v.vintage?.toString() ?? '');
    _prixCtrl = TextEditingController(
      text: v.bottlePrice != null && v.bottlePrice! > 0 ? v.bottlePrice!.toStringAsFixed(2) : '',
    );
    _typeVin = v.wineType;
  }

  @override
  void dispose() {
    _nomCtrl.dispose();
    _prodCtrl.dispose();
    _milCtrl.dispose();
    _prixCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Corriger ce vin / ce prix', 'Fix wine / price')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('corr_nom'),
              controller: _nomCtrl,
              decoration: InputDecoration(labelText: tr('Nom du vin', 'Wine name')),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('corr_prod'),
              controller: _prodCtrl,
              decoration: InputDecoration(labelText: tr('Domaine / producteur', 'Estate / producer')),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('corr_millesime'),
                    controller: _milCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr('Millésime', 'Vintage')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('corr_prix'),
                    controller: _prixCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('Prix', 'Price')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: const ['red', 'white', 'rose', 'sparkling', 'dessert', 'fortified'].contains(_typeVin)
                  ? _typeVin
                  : 'red',
              decoration: InputDecoration(labelText: tr('Couleur', 'Color')),
              items: [
                DropdownMenuItem(value: 'red', child: Text(tr('Rouge', 'Red'))),
                DropdownMenuItem(value: 'white', child: Text(tr('Blanc', 'White'))),
                DropdownMenuItem(value: 'rose', child: Text(tr('Rosé', 'Rosé'))),
                DropdownMenuItem(value: 'sparkling', child: Text(tr('Effervescent', 'Sparkling'))),
                DropdownMenuItem(value: 'dessert', child: Text(tr('Doux', 'Sweet'))),
                DropdownMenuItem(value: 'fortified', child: Text(tr('Muté', 'Fortified'))),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _typeVin = v);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Annuler', 'Cancel')),
        ),
        FilledButton(
          key: const Key('corr_valider'),
          onPressed: () {
            final nom = _nomCtrl.text.trim();
            if (nom.length < 2) return;
            final mil = int.tryParse(_milCtrl.text.trim());
            final prix = double.tryParse(_prixCtrl.text.trim().replaceAll(',', '.'));
            final v = widget.bouteille.vin;
            final nouvVin = v.copyWith(
              name: nom,
              producer: _prodCtrl.text.trim(),
              vintage: (mil != null && mil >= 1900 && mil <= 2035) ? mil : v.vintage,
              wineType: _typeVin,
              bottlePrice: (prix != null && prix > 0) ? prix : v.bottlePrice,
            );
            Navigator.of(context).pop(widget.bouteille.copyWith(vin: nouvVin));
          },
          child: Text(tr('Enregistrer', 'Save')),
        ),
      ],
    );
  }
}
