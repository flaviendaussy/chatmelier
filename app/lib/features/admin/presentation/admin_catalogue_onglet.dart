import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/admin_console_service.dart';
import '../domain/console_fondateur.dart';
import 'admin_onglets.dart';

/// « Catalogue & IA » (05/12) : ce que le catalogue partagé épargne, d'où viennent les apogées, ce que la
/// recherche Google et les relais de modèles font vraiment, et les dernières fiches écrites par le serveur.
class OngletCatalogueIa extends ConsumerWidget {
  const OngletCatalogueIa({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(adminSanteCatalogueProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => MessageDEchec(erreur: '$e', migration: '20261205090000'),
          data: (s) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(adminSanteCatalogueProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
              children: [
                _CarteCache(cache: s.cache),
                _CarteApogees(apogees: s.apogees),
                _CarteModeles(modeles: s.modeles),
                _DernieresFiches(fiches: s.dernieresFiches),
              ],
            ),
          ),
        );
  }
}

class _Carte extends StatelessWidget {
  final String titre;
  final String sousTitre;
  final Widget? badge;
  final List<Widget> enfants;
  const _Carte({required this.titre, required this.sousTitre, this.badge, required this.enfants});

  @override
  Widget build(BuildContext context) {
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(titre, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
              if (badge != null) badge!,
            ]),
            Text(sousTitre, style: TextStyle(fontSize: 12, color: gris)),
            const SizedBox(height: 10),
            ...enfants,
          ],
        ),
      ),
    );
  }
}

Widget _barre(BuildContext context, double part, Color couleur, {double hauteur = 10}) => ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: LinearProgressIndicator(
        value: part.clamp(0.0, 1.0),
        minHeight: hauteur,
        color: couleur,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    );

String _pourcent(double? part) => part == null ? '—' : '${(part * 100).round()} %';

class _CarteCache extends StatelessWidget {
  final CacheDuCatalogue cache;
  const _CarteCache({required this.cache});

  @override
  Widget build(BuildContext context) => _Carte(
        titre: 'Cache du catalogue',
        sousTitre: 'Étiquettes lues dont la fiche existait déjà : aucune description à payer.',
        enfants: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_pourcent(cache.taux),
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: vertConsole)),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text('${cache.hits} sur ${cache.scansVision} étiquettes lues',
                      style: const TextStyle(fontSize: 12.5)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _barre(context, cache.taux ?? 0, vertConsole),
        ],
      );
}

class _CarteApogees extends StatelessWidget {
  final SanteDesApogees apogees;
  const _CarteApogees({required this.apogees});

  @override
  Widget build(BuildContext context) {
    final a = apogees;
    final lignes = a.lignes;
    final total = lignes.fold<int>(0, (s, l) => s + l.$2);
    return _Carte(
      titre: 'Santé des apogées',
      sousTitre: '${a.total} vins au catalogue, par source de leur fenêtre de garde.',
      badge: a.anomalies == 0
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: a.anomalies >= 10 ? rougeConsole : orangeConsole,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('${a.anomalies} anomalie${a.anomalies > 1 ? 's' : ''}',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
            ),
      enfants: [
        for (final (libelle, n, couleur) in lignes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 128,
                  child: Text(libelle, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                ),
                Expanded(child: _barre(context, total == 0 ? 0 : n / total, couleur, hauteur: 8)),
                SizedBox(
                  width: 52,
                  child: Text('$n',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontFeatures: [FontFeature.tabularFigures()])),
                ),
              ],
            ),
          ),
        if (a.anomalies > 0)
          Text(
            'Anomalie : un millésimé (hors fenêtre saisie) avec une année avant 1900, une garde qui commence avant '
            'le millésime, ou qui finit avant de commencer.',
            style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
      ],
    );
  }
}

class _CarteModeles extends StatelessWidget {
  final List<ModeleDeTache> modeles;
  const _CarteModeles({required this.modeles});

  @override
  Widget build(BuildContext context) {
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    return _Carte(
      titre: 'Google Search & modèles',
      sousTitre: 'Par tâche : appels avec recherche, et part servie par un relais plutôt que le modèle réglé.',
      enfants: [
        if (modeles.every((m) => m.appels == 0))
          Text('Aucun appel sur cette période.', style: TextStyle(fontSize: 12.5, color: gris))
        else
        for (final m in modeles)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(child: Text(m.libelle, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                  Text('${m.groundes}/${m.appels} avec recherche', style: const TextStyle(fontSize: 12)),
                ]),
                const SizedBox(height: 4),
                _barre(context, m.appels == 0 ? 0 : m.groundes / m.appels, const Color(0xFF1565C0), hauteur: 7),
                const SizedBox(height: 3),
                Text(
                  m.appels == 0
                      ? 'Aucun appel${m.modelePrincipal == null ? '' : ' · réglé sur ${m.modelePrincipal}'}'
                      : m.relais == null
                          ? 'Réglé sur ${m.modelePrincipal ?? 'une famille'} : relais non mesurable.'
                          : 'Relais : ${_pourcent(m.tauxRelais)} (${m.relais} sur ${m.appels}) · réglé sur ${m.modelePrincipal}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: (m.tauxRelais ?? 0) >= 0.2 ? orangeConsole : gris,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DernieresFiches extends StatelessWidget {
  final List<FicheServeur> fiches;
  const _DernieresFiches({required this.fiches});

  @override
  Widget build(BuildContext context) {
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    return _Carte(
      titre: 'Dernières fiches du serveur',
      sousTitre: 'Les dix dernières fiches décrites par le serveur, les plus récentes d\'abord.',
      enfants: [
        if (fiches.isEmpty) Text('Aucune.', style: TextStyle(fontSize: 12.5, color: gris)),
        for (final f in fiches)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [f.nom, if (f.millesime != null) '${f.millesime}'].join(' '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      Text(
                        [if ((f.producteur ?? '').isNotEmpty) f.producteur!, f.fenetre, ilYA(f.majLe)].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: gris),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: f.pastille.$2.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: f.pastille.$2.withValues(alpha: 0.6)),
                  ),
                  child: Text(f.pastille.$1,
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: f.pastille.$2)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
