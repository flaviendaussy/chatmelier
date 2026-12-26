import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../cellar/domain/wine.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../sommelier/presentation/sommelier_storyteller_dialog.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/google_search_suggestions_bar.dart';
import '../data/fiche_domaine_service.dart';
import '../domain/carnet_terroir_resolver.dart';
import '../domain/chroniques_millesimes.dart';
import '../domain/fiche_terroir_models.dart';
import '../domain/fiches_cuvees_resolver.dart';
import '../domain/fiches_domaines_resolver.dart';
import '../../../shared/utils/usage.dart';
import 'widgets/coupe_geologique_card.dart';

/// Onglets du Carnet Terroir (Proposition 2 — Atlas Visuel).
enum OngletCarnetTerroir {
  appellation,
  solClimat,
  domaine,
  grandesAnnees,
}

/// Feuille modale « Carnet Terroir, Appellation & Domaine » (Proposition 2).
///
/// Affiche en priorité des faits vérifiés et sourcés :
/// 1. `L'appellation` : histoire courte, chiffres établis, règles du cahier des charges & registre officiel ;
/// 2. `Sol & climat` : coupe géologique illustrée (uniquement si établie), topologie, impact dans le verre, climat ;
/// 3. `Le domaine` : chargé à la demande au 1er tap (Lot C + Google Search vérifié, zéro invention) + Storyteller ;
/// 4. `Grandes années` : frise `QualiteMillesime` avec mise en avant du millésime de la bouteille.
class CarnetTerroirSheet extends StatefulWidget {
  final Wine vin;
  final FicheTerroirResolue fiche;
  final OngletCarnetTerroir ongletInitial;
  final FicheDomaineService? serviceDomaine;

  /// Le domaine lui-même, quand on l'a choisi (la recherche) : pas besoin de le reconnaître.
  final FicheDomaineEmbarquee? domaine;

  const CarnetTerroirSheet({
    super.key,
    required this.vin,
    required this.fiche,
    this.ongletInitial = OngletCarnetTerroir.appellation,
    this.serviceDomaine,
    this.domaine,
  });

  static Future<void> montrer(
    BuildContext context, {
    required Wine vin,
    FicheTerroirResolue? fiche,
    OngletCarnetTerroir ongletInitial = OngletCarnetTerroir.appellation,
    FicheDomaineService? serviceDomaine,
  }) {
    final resolue = fiche ?? CarnetTerroirResolver.resoudrePourVin(vin);
    if (resolue == null) return Future.value();
    return _ouvrir(
      context,
      CarnetTerroirSheet(vin: vin, fiche: resolue, ongletInitial: ongletInitial, serviceDomaine: serviceDomaine),
    );
  }

  /// La fiche d'un domaine choisi par son nom (24/12), sur l'onglet « Le domaine ».
  static Future<void> montrerDomaine(BuildContext context, FicheDomaineEmbarquee d) {
    final vin = Wine(id: 'domaine', name: d.nomOfficiel, producer: d.nomOfficiel, type: '', country: d.pays, region: d.region);
    return _ouvrir(
      context,
      CarnetTerroirSheet(
        vin: vin,
        fiche: CarnetTerroirResolver.resoudrePourVin(vin) ??
            FicheTerroirResolue(
              niveau: NiveauDonneesTerroir.domaineSeul,
              titreAppellation: d.nomOfficiel,
              sousTitreLieu: [d.region, d.pays].join(' · '),
            ),
        ongletInitial: OngletCarnetTerroir.domaine,
        domaine: d,
      ),
    );
  }

  static Future<void> _ouvrir(BuildContext context, CarnetTerroirSheet feuille) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => feuille,
      );

  @override
  State<CarnetTerroirSheet> createState() => _CarnetTerroirSheetState();
}

class _CarnetTerroirSheetState extends State<CarnetTerroirSheet> {
  static const _parchemin = Color(0xFFFAF6F0);
  static const _parcheminDark = Color(0xFF1B1618);
  static const _bordeaux = Color(0xFF6B1D2F);
  static const _or = Color(0xFFC8A253);
  static const _bordure = Color(0xFFE5DAC8);

  late final List<OngletCarnetTerroir> _onglets;
  late OngletCarnetTerroir _ongletActif;

  // État paresseux de l'onglet « Le domaine » (jamais appelé tant qu'on n'y clique pas).
  bool _chargementDomaine = false;
  bool _domaineDemande = false;
  FicheDomaineCulture? _ficheDomaine;
  String? _erreurDomaine;
  FicheCuveeEmbarquee? _cuveeVerifiee;
  int? _anneeInspectee;

  bool get _aProducteur => (widget.vin.producer ?? '').trim().isNotEmpty;

  bool _appellationAjouteeEnvie = false;
  bool _domaineAjouteEnvie = false;

  Future<void> _ajouterEnvieTerroir({
    required TypeEnvie typeEnvie,
    required String nom,
    String? terroirId,
    String? domaineId,
    String? pays,
    String? region,
    String? couleur,
  }) async {
    ProviderContainer? conteneur;
    try {
      conteneur = ProviderScope.containerOf(context, listen: false);
    } catch (_) {
      return;
    }
    final messager = ScaffoldMessenger.maybeOf(context);
    await conteneur.read(enviesRepositoryProvider).ajouter(
          typeEnvie: typeEnvie,
          terroirId: terroirId,
          domaineId: domaineId,
          pays: pays,
          nomLibre: nom,
          producteur: typeEnvie == TypeEnvie.domaine ? nom : null,
          region: region,
          couleur: couleur,
          source: 'terroir',
        );
    conteneur.invalidate(enviesProvider);
    if (mounted) {
      setState(() {
        if (typeEnvie == TypeEnvie.appellation) _appellationAjouteeEnvie = true;
        if (typeEnvie == TypeEnvie.domaine) _domaineAjouteEnvie = true;
      });
    }
    messager?.showSnackBar(
      SnackBar(
        content: Text(
          tr('« {n} » ajouté à votre liste d\'envies.', '"{n}" added to your wishlist.', {'n': nom}),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    Usage.trace('carnet_terroir');
    // Couche 1 instantanée hors-ligne (0 ms, 0 €) : si le domaine est dans la base vérifiée
    // embarquée, on pré-remplit immédiatement sans aucun appel réseau.
    final embarquee = widget.domaine ?? FichesDomainesResolver.trouverPourVin(widget.vin);
    if (embarquee != null) {
      _ficheDomaine = embarquee.versFicheCulture();
      _domaineDemande = true;
    }
    _cuveeVerifiee = widget.fiche.cuveeVerifiee ?? FichesCuveesResolver.trouverPourVin(widget.vin);
    _onglets = [
      if (widget.fiche.aDonneesAppellation) OngletCarnetTerroir.appellation,
      if (widget.fiche.aOngletSolClimat) OngletCarnetTerroir.solClimat,
      if (_aProducteur || _ficheDomaine != null) OngletCarnetTerroir.domaine,
      if (widget.fiche.aOngletGrandesAnnees) OngletCarnetTerroir.grandesAnnees,
    ];
    if (_onglets.contains(widget.ongletInitial)) {
      _ongletActif = widget.ongletInitial;
    } else if (_onglets.isNotEmpty) {
      _ongletActif = _onglets.first;
    } else {
      _ongletActif = OngletCarnetTerroir.appellation;
    }
    if (_ongletActif == OngletCarnetTerroir.domaine && !_domaineDemande) {
      _chargerDomaine();
    }
  }

  Future<void> _chargerDomaine({bool forcer = false}) async {
    if (_chargementDomaine || (!_aProducteur)) return;
    setState(() {
      _chargementDomaine = true;
      _domaineDemande = true;
      _erreurDomaine = null;
    });
    try {
      final service = widget.serviceDomaine ?? FicheDomaineService();
      final res = await service.charger(widget.vin, forcer: forcer);
      if (!mounted) return;
      setState(() {
        _ficheDomaine = res;
        _chargementDomaine = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreurDomaine = tr(
          'Impossible de joindre le service pour le moment. Réessayez dans un instant.',
          'Unable to reach the service right now. Please try again in a moment.',
        );
        _chargementDomaine = false;
      });
    }
  }

  void _choisirOnglet(OngletCarnetTerroir o) {
    setState(() => _ongletActif = o);
    if (o == OngletCarnetTerroir.domaine && !_domaineDemande) {
      _chargerDomaine();
    }
  }

  String _libelleOnglet(OngletCarnetTerroir o) => switch (o) {
        OngletCarnetTerroir.appellation => tr('L\'appellation', 'Appellation'),
        OngletCarnetTerroir.solClimat => tr('Sol & climat', 'Soil & climate'),
        OngletCarnetTerroir.domaine => tr('Le domaine', 'Estate'),
        OngletCarnetTerroir.grandesAnnees => tr('Grandes années', 'Great vintages'),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fond = isDark ? _parcheminDark : _parchemin;
    final bord = isDark ? Colors.white12 : _bordure;
    final encre = isDark ? const Color(0xFFF5EFE6) : const Color(0xFF231B1A);
    final encreDouce = isDark ? Colors.white70 : const Color(0xFF6B5D57);

    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.55,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) => Container(
        key: const ValueKey('carnet-terroir-sheet'),
        decoration: BoxDecoration(
          color: fond,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: bord)),
        ),
        child: Column(
          children: [
            // Poignée
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : const Color(0xFFD6C8B4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // En-tête
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 14, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('CARNET TERROIR & RÈGLES', 'TERROIR & APPELLATION GUIDE'),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: _or,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.fiche.titreAppellation,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: encre,
                            height: 1.15,
                          ),
                        ),
                        if ((widget.fiche.sousTitreLieu ?? '').isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            widget.fiche.sousTitreLieu!,
                            style: TextStyle(fontSize: 12.5, color: encreDouce),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.fiche.niveau != NiveauDonneesTerroir.domaineSeul)
                    IconButton(
                      key: const ValueKey('carnet-envie-appellation'),
                      onPressed: _appellationAjouteeEnvie
                          ? null
                          : () {
                              final fEnc = CarnetTerroirResolver.trouverFiche(
                                appellation: widget.vin.appellation,
                                nom: widget.fiche.titreAppellation,
                                region: widget.vin.region,
                                pays: widget.vin.country,
                              );
                              _ajouterEnvieTerroir(
                                typeEnvie: TypeEnvie.appellation,
                                nom: fEnc?.nomOfficiel ?? widget.fiche.titreAppellation,
                                terroirId: fEnc?.id,
                                pays: fEnc?.pays ?? widget.vin.country,
                                region: fEnc?.region ?? widget.vin.region,
                                couleur: widget.vin.type.isEmpty ? null : widget.vin.type,
                              );
                            },
                      icon: Icon(
                        _appellationAjouteeEnvie ? Icons.bookmark_added : Icons.bookmark_add_outlined,
                        color: _or,
                      ),
                      tooltip: tr('Ajouter cette appellation à mes envies', 'Add this appellation to my wishlist'),
                    ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: encreDouce),
                    tooltip: tr('Fermer', 'Close'),
                  ),
                ],
              ),
            ),
            // Barre d'onglets pilules horizontaux
            if (_onglets.length > 1)
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: _onglets.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final o = _onglets[i];
                    final actif = o == _ongletActif;
                    return InkWell(
                      key: ValueKey('onglet-${o.name}'),
                      onTap: () => _choisirOnglet(o),
                      borderRadius: BorderRadius.circular(20),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: actif
                              ? _bordeaux
                              : (isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF0E8DC)),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: actif ? _bordeaux : (isDark ? Colors.white12 : _bordure),
                          ),
                        ),
                        child: Center(
                          child: Text(
                            _libelleOnglet(o),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: actif ? Colors.white : encre,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 10),
            Divider(height: 1, color: bord),
            // Contenu scrollable
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  switch (_ongletActif) {
                    OngletCarnetTerroir.appellation => _ongletAppellation(isDark, encre, encreDouce, bord),
                    OngletCarnetTerroir.solClimat => _ongletSolClimat(isDark, encre, encreDouce, bord),
                    OngletCarnetTerroir.domaine => _ongletDomaine(isDark, encre, encreDouce, bord),
                    OngletCarnetTerroir.grandesAnnees => _ongletGrandesAnnees(isDark, encre, encreDouce, bord),
                  },
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════ ONGLET 1 : L'APPELLATION & SES RÈGLES ═══════════════════
  Widget _ongletAppellation(bool isDark, Color encre, Color encreDouce, Color bord) {
    final f = widget.fiche;
    final stats = <({String valeur, String libelle})>[
      if ((f.nombreDomaines ?? '').isNotEmpty)
        (valeur: f.nombreDomaines!, libelle: tr('Producteurs', 'Estates')),
      if ((f.surfaceHa ?? '').isNotEmpty)
        (valeur: f.surfaceHa!, libelle: tr('Surface', 'Area')),
      if (f.rendementMaxHl != null)
        (valeur: '${f.rendementMaxHl} hl/ha', libelle: tr('Rendement max', 'Max yield')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stats.isNotEmpty) ...[
          Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: bord),
                    ),
                    child: Column(
                      children: [
                        Text(
                          stats[i].valeur,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: encre,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          stats[i].libelle,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: encreDouce),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
        ],
        if ((f.histoire ?? '').isNotEmpty) ...[
          _titreSection(tr('L\'ESSENTIEL & HISTOIRE', 'HISTORY & OVERVIEW')),
          const SizedBox(height: 6),
          Text(
            f.histoire!,
            style: TextStyle(fontSize: 14.5, height: 1.5, color: encre),
          ),
          const SizedBox(height: 18),
        ] else if (f.niveau == NiveauDonneesTerroir.registreOfficiel) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _or.withValues(alpha: isDark ? 0.12 : 0.09),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _or.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified_outlined, size: 18, color: _or),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr(
                      'Fiche issue directement du registre officiel — seules les données réglementaires vérifiées sont affichées.',
                      'Data pulled directly from the official register — only verified regulatory facts are shown.',
                    ),
                    style: TextStyle(fontSize: 12.5, height: 1.35, color: encre),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (f.regles.isNotEmpty) ...[
          _titreSection(tr('RÈGLES DU CAHIER DES CHARGES', 'APPELLATION RULES')),
          const SizedBox(height: 8),
          for (final r in f.regles)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: bord),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _bordeaux.withValues(alpha: isDark ? 0.25 : 0.09),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _iconeRegle(r.categorie),
                        size: 17,
                        color: isDark ? const Color(0xFFE88A9E) : _bordeaux,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        r.texte.texte,
                        style: TextStyle(fontSize: 13, height: 1.35, color: encre),
                      ),
                    ),
                    if (r.badge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _bordeaux.withValues(alpha: isDark ? 0.28 : 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _bordeaux.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          r.badge!.texte,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isDark ? const Color(0xFFF3B2BF) : _bordeaux,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
        if (f.urlRegistreOfficiel != null) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(f.urlRegistreOfficiel!),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 15),
              label: Text(
                tr('Consulter le registre officiel eAmbrosia (UE)', 'View official EU eAmbrosia register'),
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
        if (f.aOngletSolClimat) ...[
          const SizedBox(height: 8),
          InkWell(
            onTap: () => _choisirOnglet(OngletCarnetTerroir.solClimat),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF2EADF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: bord),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('SOL, GÉOLOGIE & CLIMAT →', 'SOIL, GEOLOGY & CLIMATE →'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: isDark ? const Color(0xFFE88A9E) : _bordeaux,
                          ),
                        ),
                        if ((f.solDetail ?? '').isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            f.solDetail!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: encreDouce),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if ((f.sourceOfficielle ?? '').isNotEmpty) ...[
          const SizedBox(height: 16),
          _piedSource(f.sourceOfficielle!, encreDouce),
        ],
      ],
    );
  }

  // ═══════════════════ ONGLET 2 : SOL & CLIMAT (PROPOSITION 2 ATLAS VISUEL) ═══════════════════
  Widget _ongletSolClimat(bool isDark, Color encre, Color encreDouce, Color bord) {
    final f = widget.fiche;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (f.archetypeSol != null && (f.solDetail ?? '').isNotEmpty) ...[
          CoupeGeologiqueCard(
            archetype: f.archetypeSol!,
            solDetail: f.solDetail!,
            altitude: f.altitude,
          ),
          const SizedBox(height: 16),
        ] else if ((f.solDetail ?? '').isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: bord),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titreSection(tr('SOL & GÉOLOGIE', 'SOIL & GEOLOGY')),
                const SizedBox(height: 6),
                Text(f.solDetail!, style: TextStyle(fontSize: 13.5, height: 1.45, color: encre)),
                if ((f.altitude ?? '').isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    tr('Altitude : {a}', 'Elevation: {a}', {'a': f.altitude}),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: encreDouce),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if ((f.topologie ?? '').isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: bord),
            ),
            child: Row(
              children: [
                const Icon(Icons.landscape_outlined, size: 18, color: _or),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('TOPOLOGIE & RELIEF', 'TOPOLOGY & RELIEF'),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: _or,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(f.topologie!, style: TextStyle(fontSize: 13, height: 1.35, color: encre)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (f.impactVerre.isNotEmpty) ...[
          _titreSection(tr('CE QUE ÇA CHANGE DANS LE VERRE', 'WHAT IT MEANS IN THE GLASS')),
          const SizedBox(height: 8),
          for (final imp in f.impactVerre)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: bord),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _couleurImpact(imp.categorie).withValues(alpha: isDark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _iconeImpact(imp.categorie),
                        size: 18,
                        color: _couleurImpact(imp.categorie),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            imp.titre.texte,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: encre),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            imp.detail.texte,
                            style: TextStyle(fontSize: 12.5, height: 1.38, color: encreDouce),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
        if ((f.climat ?? '').isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF2EADF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: bord),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.wb_sunny_outlined, size: 18, color: _or),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: '${tr('Climat', 'Climate')}${deuxPoints()}',
                        style: TextStyle(fontWeight: FontWeight.w800, color: encre),
                      ),
                      TextSpan(text: f.climat!, style: TextStyle(color: encreDouce)),
                    ]),
                    style: const TextStyle(fontSize: 12.8, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
        if ((f.sourceOfficielle ?? '').isNotEmpty) ...[
          const SizedBox(height: 16),
          _piedSource(f.sourceOfficielle!, encreDouce),
        ],
      ],
    );
  }

  // ═══════════════════ ONGLET 3 : LE DOMAINE (À LA DEMANDE, ZERO BULLSHIT) ═══════════════════
  Widget _ongletDomaine(bool isDark, Color encre, Color encreDouce, Color bord) {
    final prod = (widget.vin.producer ?? '').trim();

    if (_chargementDomaine) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(
          children: [
            const CircularProgressIndicator(strokeWidth: 2.5, color: _bordeaux),
            const SizedBox(height: 14),
            Text(
              tr('Vérification des sources publiques sur {d}…',
                  'Checking verified public sources on {d}…', {'d': prod}),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: encreDouce),
            ),
          ],
        ),
      );
    }

    final d = _ficheDomaine;
    final cuvee = _cuveeVerifiee;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cuvee != null) ...[
          _carteCuveeVerifiee(cuvee, isDark, encre, encreDouce, bord),
          const SizedBox(height: 14),
        ],
        // Carte identité du domaine
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: bord),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: _or.withValues(alpha: isDark ? 0.18 : 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _or.withValues(alpha: 0.5)),
                ),
                child: const Icon(Icons.villa_outlined, color: _or, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (d?.nomDomaine.isNotEmpty ?? false) ? d!.nomDomaine : prod,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: encre),
                    ),
                    if (d != null && ((d.lieu ?? '').isNotEmpty || (d.anneeFondation ?? '').isNotEmpty)) ...[
                      const SizedBox(height: 3),
                      Text(
                        [
                          if ((d.lieu ?? '').isNotEmpty) d.lieu!,
                          if ((d.anneeFondation ?? '').isNotEmpty)
                            tr('Depuis {a}', 'Est. {a}', {'a': d.anneeFondation}),
                        ].join(' · '),
                        style: TextStyle(fontSize: 12.5, color: encreDouce),
                      ),
                    ],
                  ],
                ),
              ),
              if (((d?.nomDomaine ?? '').isNotEmpty || prod.isNotEmpty))
                IconButton(
                  key: const ValueKey('carnet-envie-domaine'),
                  onPressed: _domaineAjouteEnvie
                      ? null
                      : () {
                          final nomDom = (d?.nomDomaine.isNotEmpty ?? false) ? d!.nomDomaine : prod;
                          final emb = widget.domaine ??
                              FichesDomainesResolver.trouver(
                                producteur: nomDom,
                                appellation: widget.vin.appellation,
                                pays: widget.vin.country,
                              );
                          _ajouterEnvieTerroir(
                            typeEnvie: TypeEnvie.domaine,
                            nom: emb?.nomOfficiel ?? nomDom,
                            domaineId: emb?.id,
                            pays: emb?.pays ?? widget.vin.country,
                            region: emb?.region ?? widget.vin.region,
                          );
                        },
                  icon: Icon(
                    _domaineAjouteEnvie ? Icons.bookmark_added : Icons.bookmark_add_outlined,
                    color: _or,
                  ),
                  tooltip: tr('Ajouter ce domaine à mes envies', 'Add this estate to my wishlist'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_erreurDomaine != null) ...[
          Text(_erreurDomaine!, style: TextStyle(fontSize: 13, color: encreDouce)),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _chargerDomaine(forcer: true),
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(tr('Réessayer', 'Try again')),
            ),
          ),
        ] else if (d != null && d.aContenuUtile) ...[
          if (d.pratiques.isNotEmpty || (d.surfaceHa ?? '').isNotEmpty) ...[
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                if ((d.surfaceHa ?? '').isNotEmpty) _badgeInfo(Icons.crop_landscape_outlined, d.surfaceHa!, isDark, bord, encre),
                for (final p in d.pratiques.take(4)) _badgeInfo(Icons.eco_outlined, p, isDark, bord, encre),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if ((d.histoire ?? '').isNotEmpty) ...[
            _titreSection(tr('HISTOIRE DU DOMAINE', 'ESTATE HISTORY')),
            const SizedBox(height: 6),
            Text(d.histoire!, style: TextStyle(fontSize: 14, height: 1.5, color: encre)),
            const SizedBox(height: 14),
          ],
          if ((d.specificites ?? '').isNotEmpty) ...[
            _titreSection(tr('SPÉCIFICITÉS & SAVOIR-FAIRE', 'SPECIFICS & WINEMAKING')),
            const SizedBox(height: 6),
            Text(d.specificites!, style: TextStyle(fontSize: 14, height: 1.5, color: encre)),
            const SizedBox(height: 14),
          ],
          if (d.parcellesCles.isNotEmpty) ...[
            _titreSection(tr('PARCELLES & CUVÉES CLÉS', 'KEY PARCELS & CUVÉES')),
            const SizedBox(height: 7),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final parcelle in d.parcellesCles.take(5))
                  _badgeInfo(Icons.place_outlined, parcelle, isDark, bord, encre),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (d.millesimesMarquants.isNotEmpty) ...[
            _titreSection(tr('MILLÉSIMES CITÉS POUR CE DOMAINE', 'STANDOUT VINTAGES CITED')),
            const SizedBox(height: 7),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final annee in d.millesimesMarquants) _piluleAnnee(annee, grande: true, estDuVin: annee == widget.vin.vintage),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (d.estBaseEmbarquee) ...[
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFF00897B).withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF00897B).withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // Sans site officiel, rien ne permet de la vérifier d'ici : elle ne se dit pas vérifiée.
                      Icon((d.urlSiteDomaine ?? '').isNotEmpty ? Icons.verified_outlined : Icons.menu_book_outlined,
                          size: 15, color: const Color(0xFF00897B)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          (d.urlSiteDomaine ?? '').isNotEmpty
                              ? tr('Base vérifiée · Fiche domaine officielle',
                                  'Verified database · Official estate profile')
                              : tr('Fiche Chatmelier · sans site officiel pour la vérifier',
                                  'Chatmelier profile · no official website to check it against'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF00897B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if ((d.sourceEmbarquee ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      tr('Source : {s}', 'Source: {s}', {'s': d.sourceEmbarquee}),
                      style: TextStyle(fontSize: 11.5, color: encreDouce),
                    ),
                  ],
                  if (d.urlSiteDomaine != null) ...[
                    const SizedBox(height: 5),
                    InkWell(
                      onTap: () => launchUrl(
                        Uri.parse(d.urlSiteDomaine!),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.open_in_new_rounded,
                            size: 13.5,
                            color: isDark ? const Color(0xFF80CBC4) : const Color(0xFF00695C),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            tr('Visiter le site officiel du domaine', 'Visit official estate website'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              color: isDark ? const Color(0xFF80CBC4) : const Color(0xFF00695C),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else if (d.sources.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFF00897B).withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF00897B).withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.verified_outlined, size: 15, color: Color(0xFF00897B)),
                      const SizedBox(width: 6),
                      Text(
                        tr('Sources vérifiées ({n})', 'Verified sources ({n})', {'n': d.sources.length}),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF00897B),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final s in d.sources.take(4))
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: InkWell(
                        onTap: () => launchUrl(Uri.parse(s.url), mode: LaunchMode.externalApplication),
                        child: Text(
                          '• ${s.titre}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            decoration: TextDecoration.underline,
                            color: isDark ? const Color(0xFF80CBC4) : const Color(0xFF00695C),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (d.suggestionsGoogle != null) ...[
            const SizedBox(height: 8),
            GoogleSearchSuggestionsBar(suggestionsGoogle: d.suggestionsGoogle),
          ],
        ] else ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF3ECE1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: bord),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.fact_check_outlined, size: 18, color: encreDouce),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('Aucune fiche publique vérifiée pour ce domaine',
                            'No verified public profile found for this estate'),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: encre),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  tr(
                    'Par exigence de fiabilité, Chatmelier préfère ne rien inventer lorsqu\'aucune source publique solide n\'est disponible sur le producteur. Les autres onglets restent fiables pour l\'appellation et le millésime.',
                    'To stay strictly accurate, Chatmelier avoids guessing when no solid public sources are found for this producer. The other tabs still cover the appellation and vintage.',
                  ),
                  style: TextStyle(fontSize: 12.8, height: 1.4, color: encreDouce),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        // Passerelle directe vers le Storyteller audio/texte existant
        OutlinedButton.icon(
          key: const ValueKey('carnet-ouvrir-storyteller'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            backgroundColor: _or.withValues(alpha: isDark ? 0.16 : 0.14),
            side: BorderSide(color: _or.withValues(alpha: 0.7)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: () {
            Navigator.of(context).pop();
            SommelierStorytellerDialog.show(context, wine: widget.vin);
          },
          icon: Icon(Icons.headphones_rounded, size: 18, color: isDark ? const Color(0xFFF3E5AB) : const Color(0xFF5D4312)),
          label: Text(
            tr('Écouter l\'histoire du vin (Storyteller)', 'Listen to the wine\'s story (Storyteller)'),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: isDark ? const Color(0xFFF3E5AB) : const Color(0xFF4A340C),
            ),
          ),
        ),
      ],
    );
  }

  Widget _carteCuveeVerifiee(
    FicheCuveeEmbarquee cuvee,
    bool isDark,
    Color encre,
    Color encreDouce,
    Color bord,
  ) {
    Widget ligne(IconData icone, String label, String valeur) => Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icone, size: 15, color: _or),
              const SizedBox(width: 8),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: TextStyle(fontSize: 12.8, height: 1.4, color: encre),
                    children: [
                      TextSpan(text: '$label : ', style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(text: valeur),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

    return Container(
      key: const ValueKey('carnet-carte-cuvee-verifiee'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _or.withValues(alpha: isDark ? 0.13 : 0.11),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _or.withValues(alpha: isDark ? 0.5 : 0.65)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, size: 16, color: _or),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('CETTE CUVÉE · {c}', 'THIS CUVÉE · {c}', {'c': cuvee.nomCuvee}).toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: _or,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(cuvee.style.texte, style: TextStyle(fontSize: 13.5, height: 1.45, color: encre)),
          ligne(Icons.eco_outlined, tr('Cépages', 'Grapes'), cuvee.cepages.texte),
          ligne(Icons.terrain_outlined, tr('Parcelle & terroir', 'Parcel & terroir'), cuvee.parcelleTerroir.texte),
          ligne(Icons.inventory_2_outlined, tr('Élevage', 'Ageing'), cuvee.elevage.texte),
          ligne(Icons.hourglass_bottom_rounded, tr('Potentiel de garde', 'Cellaring potential'), cuvee.gardeIndicative.texte),
          const SizedBox(height: 8),
          _piedSource(cuvee.source, encreDouce, sourceUrl: cuvee.sourceUrl),
        ],
      ),
    );
  }

  // ═══════════════════ ONGLET 4 : GRANDES ANNÉES ═══════════════════
  Widget _ongletGrandesAnnees(bool isDark, Color encre, Color encreDouce, Color bord) {
    final f = widget.fiche;
    final mil = widget.vin.vintage;
    final fen = (widget.vin.drinkStart != null && widget.vin.drinkEnd != null)
        ? '${widget.vin.drinkStart}–${widget.vin.drinkEnd}'
        : null;
    final chroniqueVin = f.chroniqueMillesimeVin;
    final chroniqueInspectee =
        _anneeInspectee != null ? f.chroniquesMillesimes[_anneeInspectee!] : null;

    String verdictMillesime() => switch (f.qualiteMillesimeVin) {
          'grande_garde' => tr('Grande année de garde', 'Great ageing vintage'),
          'precoce' => tr('Millésime précoce / à boire plus tôt', 'Early-drinking vintage'),
          _ => tr('Millésime équilibré / classique', 'Classic balanced vintage'),
        };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mil != null && mil >= 1900) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _bordeaux.withValues(alpha: isDark ? 0.28 : 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _bordeaux.withValues(alpha: isDark ? 0.55 : 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 18,
                      color: isDark ? const Color(0xFFF3B2BF) : _bordeaux,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Votre bouteille : {m} · {v}', 'Your bottle: {m} · {v}', {
                              'm': mil,
                              'v': verdictMillesime(),
                            }),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? const Color(0xFFF8DCE2) : _bordeaux,
                            ),
                          ),
                          if (fen != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              tr('Fenêtre indicative : {f}', 'Indicative window: {f}', {'f': fen}),
                              style: TextStyle(fontSize: 12.2, color: encreDouce),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (chroniqueVin != null) ...[
                  const SizedBox(height: 10),
                  _badgeClimatMillesime(chroniqueVin, isDark),
                  const SizedBox(height: 6),
                  Text(
                    chroniqueVin.resume.texte,
                    style: TextStyle(fontSize: 12.8, height: 1.45, color: encre),
                  ),
                  const SizedBox(height: 6),
                  _piedSource(chroniqueVin.source, encreDouce, sourceUrl: chroniqueVin.sourceUrl),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (f.chroniquesMillesimes.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              tr(
                'Touchez une année pour consulter sa météo et son profil dans le verre.',
                'Tap any vintage to read its weather profile and style in the glass.',
              ),
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: encreDouce),
            ),
          ),
        ],
        if (f.grandesAnnees.isNotEmpty) ...[
          Row(
            children: [
              const Icon(Icons.star_rounded, size: 15, color: _or),
              const SizedBox(width: 5),
              _titreSection(tr('GRANDES ANNÉES DE GARDE', 'GREAT AGEING VINTAGES')),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in f.grandesAnnees)
                _piluleAnnee(
                  a,
                  grande: true,
                  estDuVin: a == mil,
                  estSelectionnee: a == _anneeInspectee,
                  aChronique: f.chroniquesMillesimes.containsKey(a),
                  onTap: f.chroniquesMillesimes.containsKey(a)
                      ? () => setState(() => _anneeInspectee = _anneeInspectee == a ? null : a)
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        if (mil != null &&
            mil >= 1900 &&
            !f.grandesAnnees.contains(mil) &&
            !f.anneesPrecoces.contains(mil)) ...[
          _titreSection(tr('VOTRE MILLÉSIME (CLASSIQUE)', 'YOUR VINTAGE (CLASSIC)')),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: _piluleAnnee(
              mil,
              grande: false,
              estDuVin: true,
              estSelectionnee: mil == _anneeInspectee,
              aChronique: f.chroniquesMillesimes.containsKey(mil),
              onTap: f.chroniquesMillesimes.containsKey(mil)
                  ? () => setState(() => _anneeInspectee = _anneeInspectee == mil ? null : mil)
                  : null,
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (f.anneesPrecoces.isNotEmpty) ...[
          _titreSection(tr('MILLÉSIMES PLUS PRÉCOCES / DÉLICATS', 'EARLIER-DRINKING VINTAGES')),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in f.anneesPrecoces)
                _piluleAnnee(
                  a,
                  grande: false,
                  estDuVin: a == mil,
                  estSelectionnee: a == _anneeInspectee,
                  aChronique: f.chroniquesMillesimes.containsKey(a),
                  onTap: f.chroniquesMillesimes.containsKey(a)
                      ? () => setState(() => _anneeInspectee = _anneeInspectee == a ? null : a)
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        if (chroniqueInspectee != null) ...[
          Container(
            key: ValueKey('chronique-millesime-${chroniqueInspectee.annee}'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _or.withValues(alpha: 0.6)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      tr('Millésime {a}', 'Vintage {a}', {'a': chroniqueInspectee.annee}),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: encre),
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: _badgeClimatMillesime(chroniqueInspectee, isDark)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  chroniqueInspectee.resume.texte,
                  style: TextStyle(fontSize: 13.2, height: 1.45, color: encre),
                ),
                const SizedBox(height: 8),
                _piedSource(chroniqueInspectee.source, encreDouce, sourceUrl: chroniqueInspectee.sourceUrl),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF3ECE1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: bord),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 16, color: encreDouce),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  tr(
                    'Consensus large des interprofessions, archives de domaines et guides œnologiques. Un grand domaine peut toujours réussir un millésime réputé plus délicat.',
                    'Broad consensus across interprofessions, estate archives and wine charts. Top estates can always shine even in trickier years.',
                  ),
                  style: TextStyle(fontSize: 12.2, height: 1.4, color: encreDouce),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _badgeClimatMillesime(ChroniqueMillesime c, bool isDark) {
    final (icone, couleur) = switch (c.climat) {
      ProfilClimatMillesime.solaire => (Icons.wb_sunny_rounded, const Color(0xFFC56B1E)),
      ProfilClimatMillesime.equilibre => (Icons.balance_rounded, const Color(0xFF2E7D32)),
      ProfilClimatMillesime.frais => (Icons.air_rounded, const Color(0xFF256F85)),
      ProfilClimatMillesime.pluvieux => (Icons.water_drop_rounded, const Color(0xFF3A5FA0)),
      ProfilClimatMillesime.gelGrele => (Icons.ac_unit_rounded, const Color(0xFF7B4B94)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: couleur.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 13, color: isDark ? Colors.white : couleur),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              c.badge.texte,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.2,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : couleur,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _titreSection(String texte) => Text(
        texte,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
          color: _or,
        ),
      );

  Widget _piedSource(String source, Color encreDouce, {String? sourceUrl}) {
    final aLien = sourceUrl != null && sourceUrl.startsWith('https://');
    final ligne = Row(
      children: [
        Icon(aLien ? Icons.verified_outlined : Icons.menu_book_outlined, size: 14, color: encreDouce),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            tr('Source : {s}', 'Source: {s}', {'s': source}),
            style: TextStyle(
              fontSize: 11.5,
              color: encreDouce,
              decoration: aLien ? TextDecoration.underline : null,
            ),
          ),
        ),
        if (aLien) ...[
          const SizedBox(width: 4),
          Icon(Icons.open_in_new_rounded, size: 12.5, color: encreDouce),
        ],
      ],
    );
    if (!aLien) return ligne;
    return InkWell(
      onTap: () => launchUrl(Uri.parse(sourceUrl), mode: LaunchMode.externalApplication),
      borderRadius: BorderRadius.circular(6),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: ligne),
    );
  }

  Widget _badgeInfo(IconData icone, String texte, bool isDark, Color bord, Color encre) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: bord),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 14, color: _or),
            const SizedBox(width: 5),
            // Une pratique tient parfois en une phrase entière : elle passe à la ligne.
            Flexible(child: Text(texte, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: encre))),
          ],
        ),
      );

  Widget _piluleAnnee(
    int annee, {
    required bool grande,
    required bool estDuVin,
    bool estSelectionnee = false,
    bool aChronique = false,
    VoidCallback? onTap,
  }) {
    final fond = grande
        ? _or
        : (estDuVin ? _bordeaux.withValues(alpha: 0.12) : const Color(0xFFE7DFD3));
    final bord = (estDuVin || estSelectionnee)
        ? _bordeaux
        : (grande ? _or : const Color(0xFFD7CCBC));
    final texte = grande
        ? Colors.white
        : (estDuVin ? _bordeaux : const Color(0xFF4F443E));

    final contenu = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: bord, width: (estDuVin || estSelectionnee) ? 2.0 : 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (grande) ...[
            const Icon(Icons.star_rounded, size: 13, color: Colors.white),
            const SizedBox(width: 4),
          ],
          Text(
            '$annee',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: texte,
            ),
          ),
          if (aChronique && onTap != null) ...[
            const SizedBox(width: 4),
            Icon(
              estSelectionnee ? Icons.expand_less_rounded : Icons.info_outline_rounded,
              size: 13,
              color: texte.withValues(alpha: 0.85),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return contenu;
    return InkWell(
      key: ValueKey('pilule-annee-$annee'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: contenu,
    );
  }

  IconData _iconeRegle(CategorieRegle c) => switch (c) {
        CategorieRegle.elevage => Icons.inventory_2_outlined,
        CategorieRegle.irrigation => Icons.water_drop_outlined,
        CategorieRegle.vendanges => Icons.front_hand_outlined,
        CategorieRegle.cepage => Icons.eco_outlined,
        CategorieRegle.rendement => Icons.speed_outlined,
        CategorieRegle.vinification => Icons.science_outlined,
        CategorieRegle.origine => Icons.verified_outlined,
      };

  IconData _iconeImpact(CategorieImpact c) => switch (c) {
        CategorieImpact.tension => Icons.bolt_outlined,
        CategorieImpact.fraicheur => Icons.air_rounded,
        CategorieImpact.structure => Icons.architecture_rounded,
        CategorieImpact.garde => Icons.hourglass_bottom_rounded,
        CategorieImpact.aromatique => Icons.local_florist_outlined,
        CategorieImpact.maturite => Icons.wb_sunny_outlined,
      };

  Color _couleurImpact(CategorieImpact c) => switch (c) {
        CategorieImpact.tension => const Color(0xFF9C7622),
        CategorieImpact.fraicheur => const Color(0xFF2B6F7D),
        CategorieImpact.structure => _bordeaux,
        CategorieImpact.garde => const Color(0xFF7B2438),
        CategorieImpact.aromatique => const Color(0xFF5D7A43),
        CategorieImpact.maturite => const Color(0xFFB56E2A),
      };
}
