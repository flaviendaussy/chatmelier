import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/pays.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/widgets/wine_type_badge.dart';
import '../../cellar/domain/bottle.dart';
import '../../envies/data/envies_repository.dart';
import '../../envies/domain/envie_vin.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/external_tasting_dialog.dart';
import '../../journal/presentation/journal_screen.dart' show mesDegustationsProvider;
import '../../journal/presentation/tasting_entry_detail_screen.dart';
import '../../scan/data/historique_consultations.dart';
import '../../scan/domain/scan_result.dart';
import '../../scan/presentation/demander_la_couleur.dart';
import '../../terroir/presentation/carnet_terroir_sheet.dart';
import '../domain/recherche_de_vin.dart';

/// « Un vin, un domaine, un cépage… » (24/12) : retrouver un vin sans son étiquette sous les yeux.
///
/// Tout se cherche dans le téléphone (`RechercheDeVin`) : sans réseau, et sans rien coûter. L'IA n'arrive qu'en
/// bas, quand la personne la demande.
class RechercheDeVinScreen extends ConsumerStatefulWidget {
  const RechercheDeVinScreen({super.key});

  @override
  ConsumerState<RechercheDeVinScreen> createState() => _RechercheDeVinScreenState();
}

class _RechercheDeVinScreenState extends ConsumerState<RechercheDeVinScreen> {
  static const _montresDAbord = 5;

  final _champ = TextEditingController();
  final _curseur = FocusNode();
  final _depliees = <OrigineDuResultat>{};

  /// La dernière recherche : l'écran se redessine aussi quand le clavier bouge, elle ne se refait pas.
  (String, List<Bottle>, List<TastingEntry>, List<EnvieVin>, List<GroupeDeResultats>)? _derniere;

  @override
  void initState() {
    super.initState();
    Usage.trace('recherche_vin');
    unawaited(RechercheDeVin.preparer());
    _champ.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _champ.dispose();
    _curseur.dispose();
    super.dispose();
  }

  String get _requete => _champ.text.trim();

  /// Un compte absent, un serveur muet : la recherche garde ce que l'app embarque.
  List<T> _lu<T>(FutureProvider<List<T>> source) {
    try {
      return ref.watch(source).valueOrNull ?? const [];
    } catch (_) {
      return const [];
    }
  }

  List<GroupeDeResultats> _chercher() {
    final cave = _lu(bouteillesDeMesCavesProvider), journal = _lu(mesDegustationsProvider), envies = _lu(enviesProvider);
    final d = _derniere;
    if (d != null && d.$1 == _requete && identical(d.$2, cave) && identical(d.$3, journal) && identical(d.$4, envies)) {
      return d.$5;
    }
    if (d?.$1 != _requete) _depliees.clear();
    final groupes = RechercheDeVin.chercher(_requete, cave: cave, journal: journal, envies: envies);
    _derniere = (_requete, cave, journal, envies, groupes);
    return groupes;
  }

  void _essayer(String texte) {
    _champ.value = TextEditingValue(text: texte, selection: TextSelection.collapsed(offset: texte.length));
    _curseur.unfocus();
  }

  Future<void> _ouvrir(ResultatDeRecherche r) async {
    _curseur.unfocus();
    if (r.bouteille case final b?) {
      await context.push('/bottle/${b.id}');
    } else if (r.degustation case final d?) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TastingEntryDetailScreen(entry: d)));
    } else if (r.domaine case final d?) {
      await CarnetTerroirSheet.montrerDomaine(context, d);
    } else {
      var couleur = r.type;
      if (couleur == null) {
        // Une appellation dont on ne sait pas la couleur : on demande, on n'invente pas.
        couleur = await DemanderLaCouleur.montrer(context, r.fiche('')!, depuisLaRecherche: true);
        if (couleur == null || !mounted) return;
      }
      _consulter(r.fiche(couleur)!);
    }
  }

  void _consulter(ScanResult fiche) {
    _curseur.unfocus();
    context.push('/scan/consulter', extra: {'scanResult': fiche, 'recherche': true});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vide = _requete.length < 2;
    final lignes = vide ? _accueil(theme) : _resultats(theme);
    return Scaffold(
      appBar: AppBar(
        // Ouverte par un lien, il n'y a rien derrière elle.
        leading: BackButton(onPressed: () => context.canPop() ? context.pop() : context.go('/')),
        titleSpacing: 0,
        title: TextField(
          key: const ValueKey('recherche-de-vin'),
          controller: _champ,
          focusNode: _curseur,
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          style: theme.textTheme.titleMedium,
          decoration: InputDecoration(
            hintText: tr('Un vin, un domaine, un cépage…', 'A wine, an estate, a grape…'),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            suffixIcon: _champ.text.isEmpty
                ? null
                : IconButton(
                    key: const ValueKey('effacer-la-recherche'),
                    icon: const Icon(Icons.close),
                    tooltip: tr('Effacer', 'Clear'),
                    onPressed: () {
                      _champ.clear();
                      _curseur.requestFocus();
                    },
                  ),
          ),
        ),
      ),
      body: ListView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(top: 4, bottom: 32),
        itemCount: lignes.length,
        itemBuilder: (_, i) => lignes[i],
      ),
    );
  }

  // ─── Avant de taper ─────────────────────────────────────────────────────────────────────────────

  List<Widget> _accueil(ThemeData theme) {
    final gris = theme.colorScheme.onSurfaceVariant;
    final recents = _lu(historiqueConsultationsProvider);
    final exemples = [
      'Bandol ${DateTime.now().year - 5}', 'Nebbiolo', 'Château Musar', Pays.nom('Nouvelle-Zélande'), //
    ];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
          tr('Dans votre cave, votre journal et vos envies d\'abord, puis parmi des milliers de vins, d\'appellations et de domaines. Fonctionne sans réseau.',
              'In your cellar, journal and wishlist first, then among thousands of wines, appellations and estates. Works offline.'),
          style: theme.textTheme.bodyMedium?.copyWith(color: gris, height: 1.4),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Wrap(
          spacing: 8,
          children: [
            for (final e in exemples)
              ActionChip(label: Text(e), avatar: const Icon(Icons.search, size: 16), onPressed: () => _essayer(e)),
          ],
        ),
      ),
      if (recents.isNotEmpty) _titre(theme, tr('Consultés récemment', 'Recently looked up')),
      for (final f in recents.take(6))
        _Ligne(
          type: f.vin.wineType,
          titre: [f.vin.name, if (f.vin.vintage != null) '${f.vin.vintage}'].join(' '),
          detail: [f.vin.producer, f.magasin == null ? f.vin.appellation : tr('chez {m}', 'at {m}', {'m': f.magasin})]
              .whereType<String>()
              .where((t) => t.trim().isNotEmpty && t.trim() != f.vin.name.trim())
              .toSet()
              .join(' · '),
          onTap: () => _consulter(f.vin),
        ),
    ];
  }

  // ─── Les résultats ──────────────────────────────────────────────────────────────────────────────

  List<Widget> _resultats(ThemeData theme) {
    final groupes = _chercher();
    return [
      if (groupes.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(tr('Rien sous « {q} ».', 'Nothing for “{q}”.', {'q': _requete}),
              key: const ValueKey('recherche-sans-resultat'), style: theme.textTheme.titleMedium),
        ),
      for (final (origine, trouves) in groupes) ...[
        _titre(theme, titreDeLOrigine(origine)),
        for (final r in trouves.take(_depliees.contains(origine) ? trouves.length : _montresDAbord))
          _Ligne(
            type: r.type,
            icone: r.domaine == null ? null : Icons.villa_outlined,
            titre: r.titre,
            detail: r.detail,
            fin: r.bouteille == null ? null : '×${r.bouteille!.quantity}',
            onTap: () => _ouvrir(r),
          ),
        if (trouves.length > _montresDAbord && !_depliees.contains(origine))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton(
                key: ValueKey('plus-${origine.name}'),
                onPressed: () => setState(() => _depliees.add(origine)),
                child: Text(tr('Voir plus', 'Show more')),
              ),
            ),
          ),
      ],
      _pasTrouve(theme),
    ];
  }

  /// Un vin que personne ne connaît encore : la photo de son étiquette, la note sans photo, ou le sommelier.
  Widget _pasTrouve(ThemeData theme) {
    Widget sortie(String cle, IconData icone, String texte, VoidCallback onTap) => ListTile(
          key: ValueKey(cle),
          dense: true,
          leading: Icon(icone, color: accentLisible(context, const Color(0xFF8B1E3F))),
          title: Text(texte, style: theme.textTheme.bodyMedium),
          onTap: () {
            _curseur.unfocus();
            onTap();
          },
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(tr('Pas trouvé ?', 'Not found?'),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
            ),
            sortie('recherche-photo', Icons.photo_camera_outlined,
                tr('Photographier son étiquette', 'Take a photo of its label'), () => context.push('/scan?mode=consulter')),
            sortie('recherche-noter', Icons.rate_review_outlined, tr('Le noter sans photo', 'Rate it without a photo'),
                () => ExternalTastingDialog.show(context, wineName: _requete)),
            sortie(
              'recherche-sommelier',
              Icons.chat_bubble_outline,
              tr('Demander au sommelier', 'Ask the sommelier'),
              () => context.push('/chat',
                  extra: tr('Que peux-tu me dire de « {q} », et est-ce que ça me plairait ?',
                      'What can you tell me about “{q}”, and would I like it?', {'q': _requete})),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _titre(ThemeData theme, String texte) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
        child: Text(texte.toUpperCase(),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: theme.colorScheme.onSurfaceVariant)),
      );
}

/// Un résultat : la pastille de sa couleur, son nom, ce qui le distingue.
class _Ligne extends StatelessWidget {
  final String? type;
  final IconData? icone;
  final String titre;
  final String detail;
  final String? fin;
  final VoidCallback onTap;

  const _Ligne({required this.titre, required this.detail, required this.onTap, this.type, this.icone, this.fin});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant;
    return ListTile(
      dense: true,
      minLeadingWidth: 20,
      leading: SizedBox(
        width: 20,
        child: icone != null
            ? Icon(icone, size: 20, color: gris)
            : (type ?? '').isEmpty
                ? Icon(Icons.circle_outlined, size: 14, color: gris)
                : Icon(Icons.circle, size: 14, color: WineTypeBadge.pastille(context, type!)),
      ),
      title: Text(titre,
          maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: detail.isEmpty
          ? null
          : Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: gris)),
      trailing: fin == null
          ? const Icon(Icons.chevron_right, size: 18)
          : Text(fin!, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
      onTap: onTap,
    );
  }
}
