# Passation Claude → Antigravity (25/12/2026)

Claude Code passe la main à la demande de Flavien, une fois la Play Console en règle. Ce fichier dit où en est
Chatmelier, ce qui est dans le dépôt sans être publié, la suite validée avec lui, et comment on travaille ici.

À lire ensuite, dans cet ordre :
1. `CLAUDE.md` : ses garde-fous valent pour tout agent, pas seulement pour Claude.
2. `~/Documents/Chatmelier/PLAN_2026-12-23.md` : les quatre lots, et où on en est (hors du dépôt).
3. `PASSATION_CLAUDE.md` § 3 : le détail des deux chantiers qui restent (vous l'avez écrit le 23/12, il vaut toujours).
4. `~/Documents/Chatmelier/JOURNAL_AUTONOME.md`, entrées AK à AP : chaque demande de Flavien, avec ses mots.
5. `VERSIONING_AND_RELEASE_RULES.md` avant toute livraison.

Le dépôt est **public** : ni secret, ni identifiant ou nom d'utilisateur, ni donnée de production dans un fichier suivi ou dans
un journal de flux GitHub.

---

## 1. Où on en est

| Version | Où |
|---|---|
| **1.32.1+110** (`4de104f`, 25/12) | Piste interne Android, TestFlight interne, site officiel, miroir |
| **1.28.1+105** | Les testeurs (tests fermés Android, TestFlight externe). Rien ne leur a été promu depuis |
| App Store, Play production | Jamais soumis. Seulement si Flavien le nomme |

**Livré depuis votre passation du 23/12** (détail dans `CHANGELOG.md`) :

| Version | Quoi |
|---|---|
| (`57caaf5`) | Votre pilote Bandol, commité à part |
| 1.31.0 | La copie locale s'affiche d'abord, le réseau rafraîchit derrière ; « Rouge, blanc ou rosé ? » quand l'étiquette ne dit pas la couleur ; « Je prends celui-ci » et « Au verre » sur une carte ; traces d'usage |
| 1.32.0 | « Vos courbes de goût » à la place du radar ; « Ce soir » refait, avec une recherche hors ligne ; l'import d'une cave entière (xlsx, ods, csv, texte) ; lisibilité mesurée dans les deux thèmes |
| 1.32.1 | Un extrait de chaque liste importée, pour rejouer une mauvaise lecture ; le journal de diagnostic ne se bloque plus sur une ligne trop longue |

**Serveur** : toutes les fonctions déployées le 25/12, migrations jusqu'à `20261225180000`.

**Play Console** : en règle le 25/12. Treize déclarations traitées (dont la sécurité des données, la position et le statut de
professionnel), rien en attente. Une fonction qui collecte ou envoie une donnée neuve oblige à revoir ensemble la déclaration, la
page de confidentialité et le manifeste Apple. Échéance à tenir : au 15/02/2027, une app de plus de 10 Mo de code DEX doit être
optimisée à 25 % au moins. La 110 fait 9,76 Mo et environ 70 % ; à revérifier dans l'explorateur d'app bundles quand une
bibliothèque Android s'ajoute. Détail : `~/Documents/Chatmelier/PLAY_DECLARATIONS_2026-12-25.md`.

## 2. Dans le dépôt, mais dans aucune version

En remplissant les déclarations, trois écarts sont apparus entre ce que dit la page de confidentialité et ce que fait l'app. Le code
est corrigé et essayé ; Flavien a demandé de ne pas publier de version pour autant.

| Avant | Maintenant | Où |
|---|---|---|
| La position exacte partait chez Photon et OpenStreetMap | Arrondie à une centaine de mètres ; les distances se calculent sur le téléphone | `nearby_places_service.dart`, `phone_dial_code.dart` |
| Sur Android, le jeton de notification partait dès la connexion | Créé seulement si les notifications sont permises, effacé quand on les coupe | `inscription_push.dart` (nouveau), `notifications_push.dart`, manifeste Android, `Info.plist` |
| Le journal gardait des noms de lieux, des positions et d'anciennes questions au sommelier | L'app ne les écrit plus. La base les ôte aussi de ce qu'envoient les versions d'avant, en deux migrations : la première est **en production depuis le 25/12**, la seconde **attend l'accord de Flavien** | `20261225180000_journaux_sans_lieu.sql`, puis `20261225190000_journaux_sans_lieu_ni_question.sql` |

**Vérifié** : suite complète 2 504 verts, 4 sautés, 0 échec (25/12) ; les essais neufs échouent sur l'ancien code ; sur un émulateur
Android avec le vrai Firebase, aucun identifiant n'est créé sans permission ; en production, le journal ne porte plus ni position, ni
nom de cave, ni lieu personnel sous ses deux étiquettes d'origine.

**La seconde migration** ôte le reste : le lieu d'une dégustation, le restaurant d'une carte, les questions d'avant octobre. Elle
est essayée sur les deux bases. Pour l'envoyer seule, à blanc d'abord :
`gh workflow run supabase-deploy.yml -f dry_run=false -f fonctions=,` (la virgule compte, voir § 5).

**Pour livrer** (avec son accord) :
1. Seules, ces corrections font une 1.32.2+111 ; sinon elles partent avec la version suivante. CHANGELOG et `whatsnew` à écrire.
2. Le site officiel **avec** l'app, pas avant : sa page de confidentialité décrit le nouveau comportement.
3. **À vérifier sur un iPhone** (TestFlight) : après « Autoriser », le journal doit dire « Téléphone inscrit aux notifications ».
   C'est le seul point qui n'a pas pu être essayé ici.
4. Une fois cette version chez tous, « ID de l'appareil » pourra repasser à « facultatif » dans la Play Console (à demander).

## 3. Ce qui attend Flavien (ne pas le faire à sa place)

- **Essayer la 1.32.1**, puis dire « promeus la 110 » : `gh workflow run promouvoir.yml -f build=110`. Tant que les testeurs ont la
  1.28.1, on n'a **aucune mesure d'usage** de l'Atlas, du Carnet Terroir, des badges ni des envies (les traces datent de la 1.31.0).
- **Dire quand livrer** les corrections du § 2.
- **L'App Store** : ses étapes, dans `~/Documents/Chatmelier/A_FAIRE.md` § 4 et § 6.

## 4. La suite

L'ordre vient du plan validé avec lui. **Avant d'écrire du code pour un écran neuf, lui montrer une maquette** : c'est ce qui a
marché pour les courbes de goût et pour « Ce soir ».

### Lot 3 : « À découvrir », et la liste d'envies étendue

Votre Chantier 2 (`PASSATION_CLAUDE.md` § 3). Rien n'est commencé. Ce qui a changé depuis que vous l'avez écrit :
- `RechercheDeVin` et la route `/recherche` savent déjà chercher vins, appellations et domaines hors ligne : s'en servir plutôt que
  d'écrire un second index.
- « Courbes de goût » est le nom choisi par Flavien. Jamais « courbes de plaisir ». Et **un seul type de graphique** pour le palais :
  les courbes. « À découvrir » s'explique en texte, pas par un nouveau graphe.
- L'honnêteté d'abord : sous trois vins notés dans une couleur, pas de pourcentage.
- Sept domaines ne sont pas reconnus par leur nom officiel (Planeta, A. & P. de Villaine, Richoux…) : à corriger au passage, une
  liste d'envies par domaine en dépend.

### Lot 4 : le Carnet Terroir du monde entier

Votre Chantier 1. Flavien, le 24/12 : « OK pour le faire plus tard, mais c'est important de le faire vu que c'est très
différenciant ». Une condition en plus, trouvée en contrôlant les fiches le 23/12 : **une adresse par fait**. Les appellations,
les cuvées et les chroniques du pilote citent une source sans lien (« Archives du domaine ») : impossible à revérifier. Depuis la
1.31.0, une fiche de domaine sans site ne se dit plus « vérifiée ». Un résultat de recherche Google (Gemini) ne peut pas servir de
source : ses conditions interdisent de le stocker.

### Petites choses trouvées en route, pas corrigées

- **Indicatif téléphonique** : `phone_dial_code.dart` essaie d'abord un rectangle trop large pour la France ; Barcelone, Bruxelles,
  Genève et Turin reçoivent +33.
- **Vin jaune** : garde bien trop courte (2014 → 2033). La table est commune à l'app et au serveur ; il faut une source.
- **Le journal écrit encore des prénoms** : `gift_exit_sheet.dart`, `tasting_questionnaire_sheet.dart` (trois lignes),
  `taste_profile_service.dart` (« Applied questionnaire for … ») et `friends_repository.dart`. La page de confidentialité n'en parle
  pas. Les ôter, ou le dire sur la page : à demander à Flavien, ils servent à savoir quel palais a changé.
- `taste_evidence_sheet.dart` : des traces restent en français dans les autres langues.
- Les alertes d'administration montrent « | Capture: … » : le texte vient d'une fonction SQL, donc d'une migration.
- Titre d'un vin sans millésime : « Blanc de Blancs Extra-Brut (NM (2026)) ».
- Import : plusieurs vins sur une même ligne collée ne se séparent pas ; l'écran Vivino range encore un vin à la fois.
- Une correction faite à la main sur une courbe change la courbe, pas le score d'un vin (`correctionsDeLaCarteProvider`).
- `WineServiceAdvisor.detailedTip` ne s'affiche nulle part.
- Un rosé affiché à 10 % (retour du 23/12) : jamais reproduit. La règle du plateau est à vérifier sur ses vraies dégustations.
- Les captures des magasins datent de la 1.16 : `~/Documents/Chatmelier/captures/outil` les refait en dix minutes, sans émulateur.

## 5. Comment on travaille ici

**Avec Flavien**
- Messages courts, en français, « tu » : une douzaine de lignes. Ce qui est fait, ce qu'il doit faire, puis seulement les questions
  qui bloquent. Le détail va dans un fichier de `~/Documents/Chatmelier/`.
- Son accord vaut pour ce qu'il nomme, pas pour la fois d'après : commit, push, déploiement, version, promotion, site officiel,
  Play Console, écriture en production.
- « Quand t'es pas sûr, demande. »
- Juger chaque texte affiché comme un sommelier : un chablis en carafe avec des notes de brioche est un bogue.

**Code**
- Jamais `dart format` sur un fichier existant. Écrire dans le style du fichier.
- Chaque phrase visible passe par `tr('fr', 'en')`, puis depuis `app/` : `python3 ../tool/langues/extraire.py es` (et `it`), remplir
  `l10n_catalogues/`, `python3 ../tool/langues/generer.py es` (et `it`). Le français vouvoie, l'espagnol et l'italien tutoient.
- La base de vins (`cellar/domain/wine_world`, `vins_connus`, `qualite_millesime.dart`, `aging_reference.dart`…) est aussi compilée
  pour le serveur : après chaque changement, `python3 tool/reference/compiler_ancre.py`, et les fonctions `scan-label` et
  `taches-ia` à redéployer. `ancre_du_vin_js_test.dart` échoue si on l'oublie.

**Livrer**
- Tout passe par GitHub Actions (tableau dans `CLAUDE.md`), toujours à blanc d'abord pour la base.
- Piège de `supabase-deploy.yml` : laisser `fonctions` vide ne les saute pas, GitHub remet « all » et les neuf repartent (vu le
  25/12, sans effet : leur code n'avait pas changé). Pour une migration seule : `-f fonctions=,` (liste vide pour le script).
- Un push sur `master` reconstruit le site miroir, dont des testeurs se servent. Pour garder du code sans rien publier :
  `[skip ci]` dans le message du dernier commit.

**Essais**
- `flutter` n'est pas sur le PATH : `export PATH=~/snap/flutter/common/flutter/bin:$PATH`.
- Jamais deux `flutter test` à la fois dans le même dossier. La suite entière tourne dans une copie de l'arbre, en quatre parts
  parallèles (`--total-shards 4 --shard-index N -j 2`), environ un quart d'heure. Pas de build Android pendant ce temps.
- Un écran se juge vite en le dessinant dans un essai, avec le vrai `AppTheme`, puis en regardant l'image. Pour le web, comparer
  aussi dans le moteur de Safari : des testeurs passent par le site miroir.
- Une migration neuve : la passer **seule** par `tool/base_jetable/base_jetable.sh <horodatage>`, puis toutes par
  `tool/base_jetable/base_fidele.sh a_venir`, puis `python3 tool/verifier_droits_des_tables.py`. (`base_jetable.sh a_venir` échoue
  tout seul : la 083 a besoin des archives, dont les vieux essais contredisent les réglages d'aujourd'hui.)

**Production** (lecture seule)
- `./tool/feedback.sh` : retours, `--usage`, `--sante`, `--errors`, `--around "AAAA-MM-JJ HH:MM"`, et depuis la 1.32.1 `--imports` et
  `--rejouer`, pour relire une liste qui a mal été importée. Les heures sont celles du téléphone, sans fuseau.
- « Aucune erreur » n'est pas une preuve : du 21/10 à la 1.32.1, les erreurs les plus longues n'arrivaient pas.
- `python3 tool/capture.py --recents 20` : les captures jointes aux retours.

**Émulateurs**, toujours avec leur fenêtre
- `chatmelier_pixel7` est connecté au **compte réel de Flavien** : n'y enregistrer rien, et pas d'appel d'IA payant sans le dire.
- Pour un essai sans compte : `medium_phone`, lancé avec `-read-only`, et un identifiant d'application à part.

**Disque** : `/` est plein à 97 %. Environ 35 Go de caches de construction peuvent se refaire ; demander avant de vider.

## 6. La base de vins, depuis la passation du 12/12

- **Le jeu de vérité existe** : 131 vins, chacun avec l'adresse de la page lue (`test/features/cellar/jeu_de_verite_apogees.json`).
  Erreur sur la fin de garde au 13/12 : 5 ans en médiane, 6,8 en moyenne (8,9 avant). Toute correction doit la faire baisser.
- **Les étapes 1 à 3** du plan d'alors sont faites : `~/Documents/Chatmelier/BASE_VINS_ETAPES_1_3_2026-12-13.md`.
- **Reste l'étape 4**, écouter les corrections des utilisateurs : `./tool/feedback.sh --ecarts-apogees` les mesure déjà, personne ne
  les relit régulièrement.
- `tool/recalculer_apogees_base.py` : jamais `--apply` sans relire le `--dry-run` avec Flavien.
