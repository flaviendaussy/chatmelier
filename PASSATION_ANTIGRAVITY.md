# Passation Claude → Antigravity (12/12/2026)

Claude Code passe la main faute de crédits. Ce fichier dit où en est Chatmelier, comment on y
travaille, et ce qu'il faut faire de la base de vins si l'app doit s'appuyer dessus.

À lire ensuite, dans cet ordre :
1. `CLAUDE.md` : ses garde-fous valent pour tout agent, pas seulement pour Claude.
2. `HANDOVER.md` : l'historique depuis septembre (sécurité, migrations, échelle des notes).
3. Le journal de travail, hors du dépôt : `~/Documents/Chatmelier/JOURNAL_AUTONOME.md`. Une
   entrée par demande de Flavien, avec ses mots, cochée quand elle est finie.
4. `VERSIONING_AND_RELEASE_RULES.md` avant toute livraison.

Le dépôt est **public** : ni secret, ni identifiant d'utilisateur, ni donnée de production dans un
fichier suivi ou dans un journal de flux GitHub.

---

## 1. Où on en est

**Code** : `master` = `de85008`, poussé. Arbre propre.

**Versions de l'app**

| Build | Où |
|---|---|
| 1.23.0+99 (11/12) | Tests internes : Android piste interne, TestFlight interne |
| 1.21.1+97 (06/12) | Promu aux testeurs : Android alpha, TestFlight externe |
| App Store | Pas soumis. Build 89 et fiche déposés ; étapes dans `~/Documents/Chatmelier/A_FAIRE.md` § 6 et `APP_STORE_VOS_ETAPES.md` |
| Play production | Jamais lancée. Seulement si Flavien la nomme |

**Pas encore dans une version de l'app** (à livrer en **1.24.0**, pas commencée) :

| Commit | Quoi |
|---|---|
| `a9b76f6` | Plantage du menu « + » de la cave |
| `4885e70` | Connexion Apple refusée : message clair, code par e-mail |
| `8c614c4` | Scan d'étiquette : « Ajouter » n'attend plus la description |
| `1cb837a` | Console : budget IA du mois |
| `8174daf`, `29ceb9b`, `48c5387` | Repères de la base (serveur déjà déployé) ; Alsace grand cru et vendanges tardives |
| `de85008` | Aversions (voir plus bas), même score au scan et sur la fiche, Ksara, liste d'envies dans le « + » |

Effet de `de85008` sur le palais :
- un défaut coché en dégustation (« trop tannique »…) ne crée plus d'aversion ;
- une aversion contredite par au moins trois vins aimés ne compte plus ;
- une aversion apprise toute seule puis contredite est retirée, avec un message (`nettoyage_des_aversions.dart`).

**Serveur** : `scan-label` v27 (12/12). La description d'étiquette reçoit les repères de la base
(appellation, cépages, élevage, fenêtre de garde) et n'attribue plus rien au producteur sans
recherche.

**Suite** : 2 143 tests verts, `flutter analyze` à 0 (12/12, environ 7 min).

## 2. Ce qui attend Flavien (ne pas le faire à sa place)

- **Couper « Recherche Google pour l'étiquette »** dans la console d'administration. Tant que ce
  réglage est allumé, la description d'étiquette passe en réflexion « medium » : 0,03 € et
  25 s au lieu de 0,01 € et 5 s, sans jamais chercher. Changer `app_config` en production
  demande son accord explicite.
- **Dire si l'on prépare la 1.24.0** (piste interne).
- **Connexion Apple, erreur 1000** (09/12, 25 essais d'une même personne) : la tester sur son
  iPhone. Détail dans `~/Documents/Chatmelier/REVUE_USAGE_2026-12-11.md`.
- **Sortie App Store** : ses étapes (A_FAIRE § 6).
- **Pub** : l'app sort sans pub ni suivi. Le jour où elle revient : `python3 tool/pub_ios.py activer` et sa liste (A_FAIRE § 8).

## 3. Comment on travaille ici (ce que Claude avait appris)

**Avec Flavien**
- Messages courts, en français : une douzaine de lignes. Ce qui est fait, ce qu'il doit faire,
  puis « Questions » avec seulement ce qui bloque, numéroté. Le détail va dans un fichier de
  `~/Documents/Chatmelier/`.
- Son feu vert vaut pour ce qu'il nomme, pas pour la fois d'après. Commit et push sur demande.
- Juger chaque texte affiché comme un sommelier : pas de « minéralité » pour départager des
  rouges, pas de tanins pour un blanc, pas de « le plus doux » pour un vin sec.
- Un seul graphique pour la carte des goûts (le radar) : l'enrichir plutôt qu'en ajouter un.
- Le scan d'une carte des vins part pendant la vidéo récompensée. Si ça bloque, corriger le
  transport, jamais l'ordre.

**Code**
- Jamais `dart format` sur un fichier existant (le code est mis en forme à la main, environ
  120 colonnes). Écrire dans le style du fichier.
- Chaque phrase visible passe par `tr('fr', 'en')`. L'espagnol et l'italien sont dans
  `app/l10n_catalogues/{es,it}.json` (liste d'objets `fr`/`en`/`es`/`ou`, indentation 1), puis
  `python3 tool/langues/generer.py es` et `it`. Des tests échouent s'il manque une phrase.
- Livraison : monter `version:` (X.Y.Z ET +N) dans `app/pubspec.yaml`, plus le `CHANGELOG.md` et
  `app/android/whatsnew/` (500 caractères par langue).
- Jamais un build Android release pendant la suite complète (le Gradle manque de mémoire). Les
  builds se font par GitHub Actions.

**Déployer** : tout passe par GitHub Actions (tableau dans `CLAUDE.md`). Toujours à blanc d'abord.
Une migration passe par `tool/base_jetable/base_jetable.sh` **et** `tool/base_jetable/base_fidele.sh`
(vrai schéma, vrais droits) avant de partir. Le socle écrit à la main a déjà caché deux pannes.

**Production**
- `./tool/feedback.sh` : lecture seule (journaux, retours, `wines`, `ai_cost_events`, schéma
  par `pg_catalog`). `app_config` et le palais ne sont pas lisibles. Sur le Wi-Fi invité, les
  ports 5432 et 6543 sont bloqués : prendre le partage de connexion.
- `python3 tool/capture.py --recents 20` : les captures jointes aux retours. Le jeton est dans
  `~/.config/chatmelier/supabase_token` : ne jamais l'afficher. Un retour flou se lit avec sa
  capture et `./tool/feedback.sh --around "AAAA-MM-JJ HH:MM" 4 <prénom>`.
- Un plantage Android en release : télécharger l'artefact `symboles-<version>` du run
  `android.yml`, puis `nm -n`. `flutter symbolize` plante.
- Clés Supabase historiques désactivées depuis le 14/09 : un script serveur prend la clé
  `sb_secret_…`, qu'une fonction en `verify_jwt = true` refuse.
- Un résultat de recherche Google (grounding Gemini) ne se stocke ni ne se partage. Il ne va
  jamais dans le catalogue commun (conditions de l'API Gemini).
- Modèle : `gemini-4-hydrogen` partout, niveau de réflexion fixé par tâche (« low » par défaut).
  Jamais Neon, Carbon ou Argon. La réflexion coûte plus que le modèle.

**Émulateur** : AVD `chatmelier_pixel7`, `tool/devtest.sh up`, toujours avec fenêtre (Flavien
veut voir).
- L'app y est connectée au **compte réel de Flavien** : n'y enregistrer rien, et ne lancer aucun
  appel d'IA payant sans le dire.
- N'y lancer qu'un build debug ou profile. Un APK release ne s'installe pas par-dessus, et
  désinstaller perdrait la session. Une version trop vieille écraserait le palais au lancement.
- `tool/screen.sh` lit l'écran en texte (build `CHATMELIER_SEMANTICS=on`).

**Essayer une fonction edge en local** : runtime Docker
`public.ecr.aws/supabase/edge-runtime:v1.74.3` et faux Gemini (`GEMINI_API_KEY=factice`,
`GEMINI_BASE_URL`). Le banc `tool/banc_ia/banc_description.py` sait le faire.

## 4. La base de vins : ce qu'elle est

Tout est du **code Dart**, sans table : `app/lib/features/cellar/domain/`.

| Couche | Fichiers | Taille |
|---|---|---|
| Régions et garde | `wine_world/regions_*.dart` | 105 régions, un profil de garde par couleur |
| Domaines de référence | `ReferenceVin` dans les mêmes fichiers | 296 domaines ; 57 avec leur propre fenêtre, **34 seulement « vérifiés »** |
| Appellations et cuvées | `vins_connus/*.dart` | 304 appellations, environ 2 000 cuvées avec cépages |
| Rang | `aging_reference.dart` (`AgingProfile.pourRang`) | entrée × 0,6 · standard × 1 · supérieur × 1,15 · 1er cru × 1,3 · sommet × 1,55 |
| Millésimes | `qualite_millesime.dart` | **13 zones** seulement, trois paliers (× 0,85 / 1 / 1,15) |

**Qui s'en sert**
- L'app, pour l'estimation hors ligne : import, ajout rapide, et quand ni la personne ni le sommelier n'ont donné de fenêtre.
- Le serveur, depuis le 11/12 :
  - `AncreDuVin` est compilé en JavaScript (`python3 tool/reference/compiler_ancre.py` donne `supabase/functions/scan-label/ancre_du_vin.js`) ;
  - `scan-label` en tire les repères donnés au modèle ;
  - l'app et le serveur font donc le même calcul.

**Après chaque changement de la base**, recompiler, sinon `test/outils/ancre_du_vin_js_test.dart`
échoue. Puis lancer :
- `node tool/reference/essais_reperes.mjs`
- `flutter test test/features/cellar`

**Le catalogue de production** (`public.wines`, environ 375 vins) :
- chaque fenêtre porte sa source : la personne, une recherche, le sommelier IA, ou nos règles ;
- le déclencheur `wines_apogee_protegee` empêche l'app de réécrire en douce une fenêtre vérifiée ou donnée par le sommelier ;
- `tool/recalculer_apogees_base.py` recalcule tout, mais **jamais `--apply` sans relire le `--dry-run` avec Flavien**.

**Couverture mesurée le 11/12** sur 86 vins entrés récemment :

| Ce que la base reconnaît | Part des vins |
|---|---|
| Domaine ou cuvée | 34 % |
| Appellation précise | 74 % |
| Région pour la garde | 84 % |
| Cépages proposés | 93 % |

Détail et sources ouvertes possibles : `~/Documents/Chatmelier/PROPOSITION_FICHE_SOURCEE_2026-12-11.md`.

**Ses défauts, vus en vrai cette semaine**
- Les fenêtres de domaine sont presque toutes estimées à la main. Deux exemples :
  - le grand cru d'Alsace s'arrêtait à 10 ans (corrigé : 2021–2040 pour un Brand 2018) ;
  - la cuvée phare de Ksara était lue comme le domaine générique (corrigé).
- Aucune source n'est notée par entrée : impossible de savoir d'où vient un chiffre ni de le
  revérifier.
- Le banc des apogées (`test/features/cellar/apogees_benchmark_test.dart`, 37 cas) vérifie des
  fourchettes larges. Ce n'est pas une mesure d'erreur.
- La table des millésimes ne connaît ni la Loire, ni le Languedoc, ni la Provence et Bandol, ni
  l'Alsace, ni le Portugal, ni l'Autriche, ni le Liban.

## 5. L'améliorer, si l'app doit en dépendre

Dans cet ordre. Rien ici n'appelle l'IA en production, et rien ne change la production sans Flavien.

**1. Un jeu de vérité, et une mesure d'erreur (d'abord)**
- 100 à 150 vins réels : les vins du catalogue les plus scannés, plus les grands archétypes.
- Pour chacun, la fenêtre publiée par le domaine (fiche technique) ou par un guide, avec l'adresse
  de la page. Seulement des pages lues nous-mêmes, jamais un résultat de recherche Gemini.
- Un test qui calcule `AncreDuVin` sur ces vins et donne l'écart médian et les pires cas, à
  l'année près.
- Chaque correction de la base doit faire baisser ce chiffre, sans en casser un autre. C'est ce
  qui a manqué : Alsace et Ksara ont été trouvés par Flavien, pas par un test.

**2. La provenance de chaque entrée**
- Sur `ReferenceVin` et les profils de région : `source` (adresse ou ouvrage) et `revu_le` (date).
  `certitude` existe déjà.
- Passer en « vérifiée » les domaines du jeu de vérité.
- Un test qui refuse une fenêtre propre de domaine sans source.

**3. Les trous les plus visibles**
- Millésimes : ajouter Loire, Languedoc-Roussillon, Provence et Bandol, Alsace, Douro et Porto,
  Autriche, Liban, Mendoza. Seulement les années au consensus des guides, comme aujourd'hui.
- Appellations : les IGP (Méditerranée, Pays d'Oc, Mont-Caume), le Vin de France et les
  génériques (Bordeaux, Côtes du Rhône) n'ont pas d'appellation précise.
- Rangs : relire les cuvées « sommet » et « supérieur » des régions de garde (Rhône nord, Bandol,
  Piémont, Rioja, Douro). L'erreur Ksara venait d'un rang par défaut.

**4. Écouter les corrections des utilisateurs**
- Quand une personne corrige une fenêtre (le champ apparaît alors dans `wines.user_overrides`),
  noter l'écart avec la base.
- Un rapport hebdomadaire via `feedback.sh` des écarts récurrents par appellation ou par domaine
  dit où la base se trompe.
- Lecture seule : aucune donnée personnelle dans le rapport, seulement des vins.

**5. Plus tard, une fois 1 à 4 faits** (plan de `PROPOSITION_FICHE_SOURCEE_2026-12-11.md`)
- Lot B, conformité : `scan-label`, `taches-ia` (`verifier_apogee`) et `update-wine-values`
  n'écrivent plus de résultat de recherche Google dans le catalogue partagé. Douze fenêtres
  « sources_web » sont à rendre à leur propriétaire ou à recalculer : à décider avec Flavien.
- Lot C : la page du domaine lue par nous (respect de `robots.txt`, chaque fait retrouvé dans le
  texte), stockée avec son adresse. C'est elle qui fera grandir la longue traîne des domaines.
- Sources ouvertes pour les appellations : eAmbrosia (registre européen) et Candiago et al.
  2022 (1 177 AOP avec leurs cépages). **Vérifier les licences avant d'importer.** X-Wines
  (tiré de Vivino, sans licence) est à écarter.
- Si la base devient trop grosse pour du code : la sortir en fichiers de données (JSON) et
  générer à la fois le Dart et le JavaScript. Une seule vérité, comme aujourd'hui. Pas de
  table SQL qui recalculerait les règles de son côté : deux implémentations divergeraient
  (raison dans `apogee_backfill.dart`).
