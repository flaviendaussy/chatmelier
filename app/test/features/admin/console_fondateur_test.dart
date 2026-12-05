import 'package:chatmelier/features/admin/data/admin_console_service.dart';
import 'package:chatmelier/features/admin/data/admin_metrics_service.dart';
import 'package:chatmelier/features/admin/data/admin_personnes_service.dart';
import 'package:chatmelier/features/admin/domain/admin_console.dart';
import 'package:chatmelier/features/admin/domain/admin_economie.dart';
import 'package:chatmelier/features/admin/domain/admin_metrics.dart';
import 'package:chatmelier/features/admin/domain/admin_personnes.dart';
import 'package:chatmelier/features/admin/domain/console_fondateur.dart';
import 'package:chatmelier/features/admin/domain/contexte_de_retour.dart';
import 'package:chatmelier/features/admin/presentation/admin_catalogue_onglet.dart';
import 'package:chatmelier/features/admin/presentation/admin_dashboard_screen.dart';
import 'package:chatmelier/features/admin/presentation/admin_graphes.dart';
import 'package:chatmelier/features/admin/presentation/admin_onglets.dart';
import 'package:chatmelier/features/admin/presentation/admin_personne_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// La console « vue fondateur » (05/12) : copie pour debug, tendances, activation, santé du catalogue, filtres.
void main() {
  group('copier pour debug', () {
    final retour = RetourSuivi(
      id: 'r-1',
      quand: DateTime(2026, 12, 4, 21, 7),
      qui: 'Caro',
      plateforme: 'android',
      version: '1.20.0+95',
      commentaire: 'Le scan tourne sans fin\nsur la carte du Vagabond',
      capture: 'retours/r-1.png',
      annotations: true,
      statut: StatutDeRetour.enCours,
      note: 'reproduit',
    );

    test('un retour seul : en-tête, champs, commentaire cité', () {
      final md = formaterRetourPourDebug(retour);
      expect(md, startsWith('## Retour de Caro — 2026-12-04 21:07'));
      expect(md, contains('- Plateforme : android · version 1.20.0+95'));
      expect(md, contains('- Statut : En cours — note : reproduit'));
      expect(md, contains('- Capture : oui, annotée'));
      expect(md, contains('> Le scan tourne sans fin\n> sur la carte du Vagabond'));
      expect(md, isNot(contains('### Contexte')));
    });

    test('avec son contexte : écran, derniers pas, journaux en bloc de code sans clôture parasite', () {
      final md = formaterRetourPourDebug(
        retour,
        contexte: ContexteDeRetour(
          ecran: '/scan/menu',
          fil: const ['ouvre la carte', 'scanne 3 pages'],
          reseau: '4G',
          langue: 'fr',
          texte: 1.3,
          journaux: [
            (quand: DateTime(2026, 12, 4, 21, 6), niveau: 'error', tag: 'MENU_SCAN', message: 'Timeout ```après 45 s'),
          ],
        ),
      );
      expect(md, contains('### Contexte'));
      expect(md, contains('- Écran : /scan/menu'));
      expect(md, contains('- Affichage : langue fr · texte à 130 %'));
      expect(md, contains('1. ouvre la carte\n1. scanne 3 pages'));
      expect(md, contains('```\n2026-12-04 21:06 error MENU_SCAN : Timeout \'\'\'après 45 s\n```'));
      expect('```'.allMatches(md).length, 2, reason: 'un seul bloc, bien fermé');
    });

    test('une erreur : forme, suivi, les dix plus récentes occurrences avec leur détail', () {
      const e = ErreurGroupee(
        niveau: 'error',
        tag: 'SCAN_AI',
        forme: 'Timeout après # s',
        n: 12,
        qui: 'Caro, Axel',
        versions: '1.19.0+90, 1.20.0+95',
        statutSuivi: 'corrigee',
        versionCorrigee: '1.20.0',
        noteSuivi: 'délai porté à 60 s',
      );
      final occurrences = [
        for (var i = 0; i < 12; i++)
          Occurrence(
            quand: DateTime(2026, 12, 4, 10, i),
            qui: 'Caro',
            plateforme: 'ios',
            version: '1.20.0+95',
            message: 'Timeout après ${40 + i} s',
            details: i == 0 ? 'at ScanService.lire (scan_service.dart:120)' : null,
          ),
      ];
      final md = formaterErreurPourDebug(e, occurrences);
      expect(md, startsWith('## Erreur SCAN_AI ×12'));
      expect(md, contains('- Forme : `Timeout après # s`'));
      expect(md, contains('- Suivi : Corrigée en 1.20.0 — délai porté à 60 s'));
      expect(md, contains('### Occurrences (10 sur 12)'));
      expect('#### '.allMatches(md).length, 10);
      expect(md, contains('Timeout après 40 s\n---\nat ScanService.lire (scan_service.dart:120)\n```'));
      expect(md, isNot(contains('Timeout après 51 s')), reason: 'la onzième et la douzième restent dehors');
    });
  });

  group('les tendances', () {
    final t = Tendances.fromJson({
      'actifs_precedent': 100,
      'nouveaux_precedent': 0,
      'degustations_precedent': 40,
      'erreurs_precedent': 100,
      'erreurs_courant': 85,
      'cout_ia_precedent': 1.0,
      'cout_ia_courant': 1.5,
      'aujourd_hui': {'actifs_24h': 3, 'scans_24h': 5, 'erreurs_24h': 0, 'cout_ia_24h': 0.012},
    });

    test('une hausse d\'actifs est verte, une baisse d\'erreurs aussi, une hausse de coût rouge', () {
      final actifs = t.actifs(122)!;
      expect(actifs.texte, '+22 %');
      expect(actifs.couleur, vertConsole);
      final erreurs = t.erreurs!;
      expect(erreurs.texte, '−15 %');
      expect(erreurs.favorable, isTrue);
      final cout = t.coutIa!;
      expect(cout.texte, '+50 %');
      expect(cout.couleur, rougeConsole);
      expect(t.degustations(30)!.texte, '−25 %');
      expect(t.degustations(30)!.favorable, isFalse);
    });

    test('rien à comparer, ou rien n\'a bougé : pas d\'écart', () {
      expect(t.nouveaux(7), isNull, reason: 'période précédente vide');
      expect(t.actifs(100), isNull);
    });

    test('les dernières 24 h se lisent, et se taisent quand tout est à zéro', () {
      expect(t.aujourdHui.scans, 5);
      expect(t.aujourdHui.coutIaEur, 0.012);
      expect(t.aujourdHui.vide, isFalse);
      expect(Tendances.fromJson(const {}).aujourdHui.vide, isTrue);
    });
  });

  group('l\'activation', () {
    final b = BilanActivation.fromJson({
      'arrives': 20,
      'comptes_crees': 12,
      'avec_bouteille': 9,
      'avec_degustation': 5,
      'eligibles_j7': 8,
      'revenus_j7': 2,
      'en_difficulte': [
        {'user_id': null, 'prenom': 'Personne a1b2c3', 'raison': 'erreur', 'erreurs': 3, 'ouvertures': 4, 'version': '1.20.0+95'},
        {'user_id': 'u-2', 'prenom': 'Béa', 'raison': 'sans_bouteille', 'erreurs': 0, 'ouvertures': 2},
      ],
    });

    test('l\'entonnoir : chaque marche sur les arrivés, le retour à J+7 sur ceux qui ont eu sept jours', () {
      final m = b.marches;
      expect(m.map((x) => x.libelle), ['Arrivés', 'Compte créé', '≥ 1 bouteille', '≥ 1 dégustation', 'Revenu à J+7']);
      expect(m[1].pourcent, '60 %');
      expect(m[3].pourcent, '25 %');
      expect(m[4].base, 8);
      expect(m[4].pourcent, '25 %');
      expect(m[4].precision, 'sur 8 arrivés depuis 7 j ou plus');
      expect(const BilanActivation().marches.first.pourcent, '—');
    });

    test('les personnes en difficulté : identifiant masqué en mode opacifié, raison lisible', () {
      expect(b.enDifficulte.first.userId, isNull);
      expect(b.enDifficulte.first.pourquoi, '3 erreurs récentes');
      expect(b.enDifficulte.last.userId, 'u-2');
      expect(b.enDifficulte.last.pourquoi, '2 ouvertures, aucune bouteille');
    });
  });

  group('la santé du catalogue', () {
    final s = SanteCatalogue.fromJson({
      'cache': {'scans_vision': 3, 'scans_enrichis': 1, 'hits_catalogue': 2, 'taux': 0.667},
      'apogees': {
        'total': 8, 'sources_web': 1, 'ia_sommelier': 1, 'estimation_style': 1, 'utilisateur': 1,
        'sans_source': 1, 'sans_apogee': 3, 'anomalies': 1,
      },
      'modeles': [
        {'tache': 'verifier_apogee', 'modele_principal': 'gemini-4-hydrogen', 'appels': 2, 'groundes': 1, 'relais': 1, 'taux_relais': 0.5},
        {'tache': 'cepages', 'modele_principal': 'flash', 'appels': 4, 'groundes': 2, 'relais': null, 'taux_relais': null},
      ],
      'dernieres_fiches': [
        {'id': 'w1', 'name': 'Clos Rougeard', 'producer': 'Foucault', 'vintage': 2017, 'wine_type': 'red',
         'ideal_drinking_start': 2024, 'ideal_drinking_end': 2040, 'apogee_source': 'sources_web', 'updated_at': '2026-12-05T08:00:00Z'},
        {'id': 'w2', 'name': 'Brut Réserve', 'vintage': null, 'apogee_source': null},
        {'id': 'w3', 'name': 'Whisky 12 ans', 'vintage': 2012},
      ],
    });

    test('le cache, les apogées, les relais et les fiches se lisent', () {
      expect(s.cache.taux, closeTo(0.667, 0.001));
      expect(const CacheDuCatalogue().taux, isNull);
      expect(s.apogees.lignes.map((l) => l.$2), [1, 1, 1, 1, 1, 3]);
      expect(s.apogees.anomalies, 1);
      expect(s.modeles.first.libelle, 'Vérifier une apogée');
      expect(s.modeles.first.tauxRelais, 0.5);
      expect(s.modeles.last.relais, isNull, reason: 'une famille ne se distingue pas de ses relais');
      expect(s.dernieresFiches.map((f) => f.fenetre), ['2024–2040', 'NM', 'Sans apogée']);
      expect(s.dernieresFiches.first.pastille.$1, 'Vérifié');
      expect(s.dernieresFiches[1].pastille.$1, 'Sans source');
    });

    test('le prix d\'une recherche vient du serveur, 0,014 \$ à défaut', () {
      DetailEconomique lire(Map<String, dynamic> j) => DetailEconomique.fromJson({'par_jour': [], 'par_modele': [], ...j});
      expect(lire({'prix_recherche_usd': 0.035}).prixRechercheUsd, 0.035);
      expect(lire({}).prixRechercheUsd, 0.014);
      expect(lire({'prix_recherche_usd': 0}).prixRechercheUsd, 0.014);
    });
  });

  group('le suivi et les filtres des erreurs', () {
    final erreurs = [
      ErreurGroupee.fromJson({'niveau': 'error', 'tag': 'A', 'forme': 'ouverte', 'n': 3, 'versions': '1.20.0+95'}),
      ErreurGroupee.fromJson({'niveau': 'warning', 'tag': 'B', 'forme': 'alerte', 'n': 1, 'versions': '1.9.9+99'}),
      ErreurGroupee.fromJson({
        'niveau': 'error', 'tag': 'C', 'forme': 'acquittée', 'n': 5, 'versions': '1.10.0+3, ?', 'statut_suivi': 'acquittee',
      }),
      ErreurGroupee.fromJson({
        'niveau': 'error', 'tag': 'D', 'forme': 'corrigée', 'n': 2, 'versions': '1.19.0+90',
        'statut_suivi': 'corrigee', 'version_corrigee': '1.20.0', 'reapparitions': 0,
      }),
      ErreurGroupee.fromJson({
        'niveau': 'error', 'tag': 'E', 'forme': 'revenue', 'n': 4, 'versions': '1.20.0+96',
        'statut_suivi': 'corrigee', 'version_corrigee': '1.20.0', 'reapparitions': 2,
      }),
    ];
    List<String> tags(FiltreDesErreurs f) => [for (final e in erreurs) if (f.garde(e)) e.tag];

    test('ouvertes : jamais suivies, ou revenues après leur correction', () {
      expect(tags(const FiltreDesErreurs()), ['A', 'B', 'E']);
      expect(tags(const FiltreDesErreurs(suivi: SuiviDesErreurs.acquittees)), ['C', 'D']);
      expect(tags(const FiltreDesErreurs(suivi: SuiviDesErreurs.toutes)).length, 5);
      expect(erreurs[4].libelleDuSuivi, 'Revenue ×2 après 1.20.0');
      expect(erreurs[3].libelleDuSuivi, 'Corrigée en 1.20.0');
      expect(erreurs[2].libelleDuSuivi, 'Acquittée');
    });

    test('erreurs seules, et une version précise', () {
      expect(tags(const FiltreDesErreurs(erreursSeules: true)), ['A', 'E']);
      expect(tags(const FiltreDesErreurs(suivi: SuiviDesErreurs.toutes, version: '1.10.0+3')), ['C']);
      expect(const FiltreDesErreurs(version: 'x').avec(sansVersion: true).version, isNull);
    });

    test('les versions, de la plus récente à la plus ancienne, nombre par nombre', () {
      expect(versionsDesErreurs(erreurs), ['1.20.0+96', '1.20.0+95', '1.19.0+90', '1.10.0+3', '1.9.9+99']);
      expect(comparerVersions('1.10.0', '1.9.9+99'), greaterThan(0));
      expect(comparerVersions('1.20.0+95', '1.20.0'), greaterThan(0));
    });

    test('le fil d\'une personne, par famille', () {
      final fil = [
        for (final g in ['degustation', 'erreur', 'alerte', 'scan_etiquette', 'recherche', 'question', 'retour', 'ouverture'])
          EvenementDuFil(genre: g, titre: g),
      ];
      List<String> garde(FiltreDuFil f) => [for (final e in fil) if (f.garde(e)) e.genre];
      expect(garde(FiltreDuFil.tout).length, 8);
      expect(garde(FiltreDuFil.erreurs), ['erreur', 'alerte']);
      expect(garde(FiltreDuFil.scans), ['scan_etiquette', 'recherche']);
      expect(garde(FiltreDuFil.questions), ['question', 'retour']);
    });
  });

  group('les écrans', () {
    Future<void> telephone(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    testWidgets('l\'onglet Erreurs : ouvertes d\'abord, acquittées à part, erreurs seules, version', (tester) async {
      await telephone(tester);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          adminErreursProvider.overrideWith((ref) async => [
                const ErreurGroupee(niveau: 'error', tag: 'SCAN_AI', forme: 'Timeout # s', n: 3, versions: '1.20.0+95'),
                const ErreurGroupee(niveau: 'warning', tag: 'RESEAU', forme: 'Lent # ms', n: 9, versions: '1.19.0+90'),
                const ErreurGroupee(
                    niveau: 'error', tag: 'SYNC', forme: 'Conflit #', n: 2, versions: '1.19.0+90', statutSuivi: 'acquittee'),
              ]),
          adminErreursParJourProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: Scaffold(body: OngletErreurs())),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Ouvertes (2)'), findsOneWidget);
      expect(find.text('Acquittées (1)'), findsOneWidget);
      expect(find.text('Timeout # s'), findsOneWidget);
      expect(find.text('Lent # ms'), findsOneWidget);
      expect(find.text('Conflit #'), findsNothing);

      await tester.tap(find.text('Erreurs seules'));
      await tester.pumpAndSettle();
      expect(find.text('Lent # ms'), findsNothing);

      await tester.tap(find.text('Acquittées (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Conflit #'), findsOneWidget);
      expect(find.text('Acquittée'), findsOneWidget);
      expect(find.text('Timeout # s'), findsNothing);

      await tester.tap(find.text('Toutes (3)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Toutes versions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.20.0+95').last);
      await tester.pumpAndSettle();
      expect(find.text('Timeout # s'), findsOneWidget);
      expect(find.text('Conflit #'), findsNothing);
    });

    testWidgets('le fil d\'une personne se filtre par famille', (tester) async {
      // Un grand téléphone : l'en-tête de la fiche (neuf compteurs) laisse peu de place au fil.
      tester.view.physicalSize = const Size(412 * 3, 1500 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          adminNominatifProvider.overrideWith((ref) async => true),
          adminFilProvider.overrideWith((ref, id) async => [
                EvenementDuFil(quand: DateTime(2026, 12, 4, 20), genre: 'scan_etiquette', titre: 'Étiquette lue'),
                EvenementDuFil(quand: DateTime(2026, 12, 4, 19), genre: 'erreur', titre: 'Le scan a échoué'),
                EvenementDuFil(quand: DateTime(2026, 12, 4, 18), genre: 'question', titre: 'Que boire ce soir ?'),
              ]),
          adminConversationsProvider.overrideWith((ref, id) async => const []),
        ],
        child: const MaterialApp(home: AdminPersonneScreen(personne: Personne(userId: 'u-1', prenom: 'Caro'))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Tout (3)'), findsOneWidget);
      expect(find.text('Étiquette lue'), findsOneWidget);
      expect(find.text('Que boire ce soir ?'), findsOneWidget);
      await tester.tap(find.text('Erreurs & alertes (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Le scan a échoué'), findsOneWidget);
      expect(find.text('Étiquette lue'), findsNothing);
      expect(find.text('Que boire ce soir ?'), findsNothing);
    });

    testWidgets('l\'onglet Catalogue & IA tient sur un téléphone', (tester) async {
      await telephone(tester);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          adminSanteCatalogueProvider.overrideWith((ref) async => SanteCatalogue.fromJson({
                'cache': {'scans_vision': 120, 'scans_enrichis': 30, 'hits_catalogue': 90},
                'apogees': {'total': 900, 'sources_web': 120, 'ia_sommelier': 400, 'estimation_style': 200,
                  'utilisateur': 30, 'sans_source': 50, 'sans_apogee': 100, 'anomalies': 12},
                'modeles': [
                  {'tache': 'verifier_apogee', 'modele_principal': 'gemini-4-hydrogen', 'appels': 40, 'groundes': 31,
                   'relais': 9, 'taux_relais': 0.225},
                  {'tache': 'cepages', 'modele_principal': 'flash', 'appels': 4, 'groundes': 2},
                ],
                'dernieres_fiches': [
                  {'id': 'w1', 'name': 'Château Rayas Réservé Châteauneuf-du-Pape, une cuvée au nom interminable',
                   'producer': 'Emmanuel Reynaud', 'vintage': 2016, 'ideal_drinking_start': 2024,
                   'ideal_drinking_end': 2045, 'apogee_source': 'ia_sommelier', 'updated_at': '2026-12-05T08:00:00Z'},
                ],
              })),
        ],
        child: const MaterialApp(home: Scaffold(body: OngletCatalogueIa())),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'aucun débordement à 360 px');
      expect(find.text('75 %'), findsOneWidget);
      expect(find.text('90 sur 120 étiquettes lues'), findsOneWidget);
      expect(find.text('12 anomalies'), findsOneWidget);
      expect(find.textContaining('Relais : 23 %'), findsOneWidget);
      expect(find.textContaining('relais non mesurable'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('2024–2045'), 200);
      expect(find.textContaining('2024–2045'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('l\'entonnoir d\'activation tient sur un téléphone', (tester) async {
      await telephone(tester);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: EntonnoirDActivation(
              bilan: BilanActivation(
                  arrives: 1250, comptesCrees: 800, avecBouteille: 512, avecDegustation: 300, eligiblesJ7: 900, revenusJ7: 333),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1250 · 100 %'), findsOneWidget);
      expect(find.text('333 · 37 %'), findsOneWidget);
      expect(find.text('sur 900 arrivés depuis 7 j ou plus'), findsOneWidget);
    });

    testWidgets('la vue d\'ensemble : 24 h, écarts, badges, activation, sans débordement', (tester) async {
      await telephone(tester);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          adminNominatifProvider.overrideWith((ref) async => true),
          adminTableauProvider.overrideWith((ref) async => TableauDeBord(
                resume: const ResumeDUsage(
                  utilisateursTotal: 40, anonymes: 10, actifsPeriode: 12, nouveauxPeriode: 5,
                  degustationsPeriode: 30, bouteillesTotal: 300, cavesTotal: 20, vinsTotal: 900,
                ),
                jours: [
                  for (var i = 0; i < 7; i++)
                    JourDUsage(
                        jour: DateTime(2026, 11, 29 + i), actifs: 3 + i, nouveaux: 1, degustations: 2,
                        bouteilles: 1, messages: 4, vinsDecouverts: 1),
                ],
                parts: const [
                  Part(famille: 'couleur', libelle: 'Rouge', valeur: 120),
                  Part(famille: 'pays', libelle: 'France', valeur: 200),
                ],
              )),
          adminTendancesProvider.overrideWith((ref) async => Tendances.fromJson({
                'actifs_precedent': 10, 'nouveaux_precedent': 5, 'degustations_precedent': 40,
                'erreurs_precedent': 10, 'erreurs_courant': 4, 'cout_ia_precedent': 1, 'cout_ia_courant': 2,
                'aujourd_hui': {'actifs_24h': 3, 'scans_24h': 7, 'erreurs_24h': 1, 'cout_ia_24h': 0.05},
              })),
          adminRetoursProvider.overrideWith((ref) async => const [
                RetourSuivi(id: '1', qui: 'Caro', commentaire: 'bug', statut: StatutDeRetour.aTraiter),
                RetourSuivi(id: '2', qui: 'Axel', commentaire: 'idée', statut: StatutDeRetour.resolu),
              ]),
          adminErreursProvider.overrideWith((ref) async => const [
                ErreurGroupee(niveau: 'error', tag: 'A', forme: 'x', n: 4),
                ErreurGroupee(niveau: 'error', tag: 'B', forme: 'y', n: 9, statutSuivi: 'acquittee'),
              ]),
          adminEconomieProvider.overrideWith((ref) async => BilanEconomique.fromJson(const {'cout_ia_eur': 2.0})),
          adminActivationProvider.overrideWith((ref) async => BilanActivation.fromJson({
                'arrives': 5, 'comptes_crees': 3, 'avec_bouteille': 2, 'avec_degustation': 1, 'eligibles_j7': 2,
                'revenus_j7': 1,
                'en_difficulte': [
                  {'user_id': 'u-1', 'prenom': 'Béa', 'raison': 'sans_bouteille', 'ouvertures': 3},
                ],
              })),
          adminVersionsProvider.overrideWith((ref) async => const []),
          adminReglagesProvider.overrideWith((ref) async => ReglagesDeLaConsole.fromJson(const {})),
        ],
        child: const MaterialApp(home: AdminDashboardScreen()),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'barre, périodes et onglets tiennent à 360 px');
      expect(find.text('24 h'), findsOneWidget);
      expect(find.text('Hors moi'), findsOneWidget);
      expect(find.text('Catalogue & IA'), findsOneWidget);
      expect(find.textContaining('3 actifs · 7 scans · 1 erreur'), findsOneWidget);
      expect(find.text('+20 %'), findsOneWidget, reason: 'actifs : 12 contre 10');
      expect(find.text('−25 %'), findsOneWidget, reason: 'dégustations : 30 contre 40');
      expect(find.text('−60 % vs avant'), findsNothing,
          reason: 'une erreur est acquittée : l\'écart brut ne dirait pas la même chose que la tuile des ouvertes');
      expect(find.text('4'), findsWidgets, reason: 'seules les erreurs ouvertes comptent (l\'acquittée non)');
      final liste = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Béa'), 300, scrollable: liste);
      expect(find.text('5 · 100 %'), findsOneWidget);
      expect(find.text('Composition des caves'), findsNothing, reason: 'plus bas, replié');
      await tester.scrollUntilVisible(find.text('Composition des caves'), 300, scrollable: liste);
      expect(find.text('Pays représentés'), findsNothing, reason: 'replié par défaut');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Catalogue & IA à zéro appel : une seule ligne, puis « Aucun appel · réglé sur … »', (tester) async {
      Future<void> avec(List<Map<String, dynamic>> modeles) async {
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [
            adminSanteCatalogueProvider.overrideWith((ref) async => SanteCatalogue.fromJson({'modeles': modeles})),
          ],
          child: const MaterialApp(home: Scaffold(body: OngletCatalogueIa())),
        ));
        await tester.pumpAndSettle();
      }

      await avec([
        {'tache': 'verifier_apogee', 'modele_principal': 'gemini-4-hydrogen', 'appels': 0, 'groundes': 0},
        {'tache': 'cepages', 'modele_principal': 'flash', 'appels': 0, 'groundes': 0},
      ]);
      expect(find.text('Aucun appel sur cette période.'), findsOneWidget);
      expect(find.textContaining('0/0'), findsNothing);
      expect(find.textContaining('relais non mesurable'), findsNothing);

      await avec([
        {'tache': 'verifier_apogee', 'modele_principal': 'gemini-4-hydrogen', 'appels': 0, 'groundes': 0},
        {'tache': 'cepages', 'modele_principal': 'flash', 'appels': 3, 'groundes': 1},
      ]);
      expect(find.text('Aucun appel sur cette période.'), findsNothing);
      expect(find.text('Aucun appel · réglé sur gemini-4-hydrogen'), findsOneWidget);
      expect(find.textContaining('relais non mesurable'), findsOneWidget);
    });

    testWidgets('la fiche d\'une personne : un identifiant précis ne s\'ouvre jamais sur un homonyme', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          adminNominatifProvider.overrideWith((ref) async => true),
          adminPersonnesProvider.overrideWith((ref) async => const [Personne(userId: 'u-1', prenom: 'Caro', plateforme: 'ios')]),
          adminFilProvider.overrideWith((ref, id) async => const []),
          adminConversationsProvider.overrideWith((ref, id) async => const []),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => AdminPersonneScreen.ouvrirDepuis(context, ref, userId: 'u-2', prenom: 'Caro'),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminPersonneScreen), findsOneWidget);
      expect(find.textContaining('ios'), findsNothing, reason: 'la fiche de u-2, pas celle de la Caro sur iPhone');
    });

    testWidgets('la jauge de recherche dit le prix réglé', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: JaugeDeRecherche(utilisees: 120, franchise: 5000, prixUsd: 0.035)),
      ));
      expect(find.text('120 sur 5000 offertes ; au-delà, 0,035 \$ chacune.'), findsOneWidget);
    });

    testWidgets('une erreur passe le message d\'échec en clair dans une phrase réutilisable', (tester) async {
      expect(MessageDEchec.texteDe('PGRST202', migration: '20261205090000'),
          'Fonction absente : la migration 20261205090000 n\'est pas encore appliquée.');
    });
  });
}
