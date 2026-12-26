# Passation Antigravity → Prochain agent (26/12/2026)

Ce fichier fait le point exact sur l'état de **Chatmelier** au 26/12/2026 après la livraison des chantiers
**Lot 3**, **Labo Rayon Supermarché V1 / V2 / V3 (interne admin uniquement)** et **Lot 4 (Carnet Terroir mondial sourcé)**.

À lire en complément :
1. `CLAUDE.md` : garde-fous, commandes GitHub Actions, règles base et sécurité.
2. `VERSIONING_AND_RELEASE_RULES.md` et `CHANGELOG.md`.
3. **Le dépôt `flaviendaussy/chatmelier` est encore PUBLIC** : jamais de secret, jamais d'identifiant utilisateur ou email en dur, jamais de donnée de production dans le code ou les journaux CI. *(Flavien souhaite passer le dépôt en privé plus tard — le garder en tête.)*

---

## 1. État exact des environnements (26/12/2026)

| Plateforme | Version | État |
|---|---|---|
| **Piste interne Android & TestFlight interne iOS** | **`1.34.0+112`** | Embarque confidentialité + Lot 3 + Lot 4 Carnet Terroir mondial + Labo Rayon V1/V2/V3 (verrouillé admin uniquement) |
| **Testeurs externes** (tests fermés Android, TestFlight externe) | `1.28.1+105` | Rien promu sans l'accord explicite de Flavien (`gh workflow run promouvoir.yml -f build=112`) |
| **Site officiel (`chatmelier.github.io`) & miroir GitHub Pages** | `1.32.1+110` | Non mis à jour automatiquement (commits poussés avec `[skip ci]`) — synchroniser le site officiel **avec** la promotion de l'app |
| **Supabase (prod)** | À jour | Toutes migrations jusqu'à `20261226100000_envies_domaines_appellations.sql` appliquées (`51874659886`) ; `scan-menu`, `scan-label` et `taches-ia` redéployées avec `ancre_du_vin.js` 1945–2024 |
| **App Store / Play Store production** | Jamais soumis | Uniquement sur demande explicite de Flavien |

---

## 2. Ce qui a été bâti et validé le 25–26/12/2026

### A. Lot 3 — « À découvrir », liste d'envies étendue & 698 domaines officiels
- **Moteur local `RecommandationsPalais`** (0 € IA, honnêteté stricte : aucun pourcentage sous 3 dégustations notées par couleur, explications en texte reliées aux vins aimés, sélecteur de pays, pas de nouveau graphe — les courbes de goût restent l'unique graphe du palais).
- **Liste d'envies étendue** (`vin` / `domaine` / `appellation`), migration `20261226100000_envies_domaines_appellations.sql` appliquée en production, reconnaissance automatique dans le scan de carte et le scan de rayon.
- **698/698 domaines officiels reconnus** par leur nom officiel.

### B. Laboratoire Rayon Supermarché / Caviste V1 + V2 + V3 (**strictement interne admin**)
- **Verrouillage interne strict (`isAdminProvider` ← `profiles.is_admin` côté serveur)** :
  - Portes masquées pour tous les non-admins dans `ce_soir_screen.dart` et `scan_screen.dart`.
  - Garde de route `_GardeAdminRayon` dans `router.dart` sur `/scan/rayon` et `/scan/rayon/result`.
  - Badge `INTERNE` sur les écrans de capture. Vérifié par `ce_soir_test.dart` (non-admin masqué / admin visible).
- **`+0 ko` DEX** (zéro nouvelle dépendance native, réutilise `camera`, `image`, `sensors_plus`) pour rester sous le seuil Android de 10 Mo DEX (échéance Play Store 15/02/2027).
- **V1 « Photo (1–3) »** :
  - Tuilage parallèle multi-isolats (`Future.wait`, `TuileurPhotoRayon` bandes 1800 px chevauchantes).
  - Prompt serveur compact `mode: 'rayon'` (`scan-menu/index.ts`, `gemini-3.8-flash`, `temperature: 0.1`, omission des champs nuls/vides) : mesuré sur vrai rayon Waitrose 5 étagères en **13,6 s** avec **61 détections, 30 prix, 22 promos, 11 MDD** (contre ~20–24 s avant).
  - Écran `RayonAugmenteScreen` : enrichissement local mémoïsé (Palais V4, Apogée, Cave/Journal, Envies Lot 3, 698 domaines, Carnet Terroir, accords locaux synthétisés par `FoodPairingEngine`), **solveur anti-collision 2D déterministe** (`SolveurBullesRayon`) + filets de liaison + projecteur + micro-points sur toutes les bouteilles + **localisation animée par zoom** (`Localiser sur la photo`) + filtre couleur + recherche instantanée en mode Liste + écran d'analyse laser doré + contrôles caméra pro (torche, zoom optique `1×/1.5×/2×`, tap-to-focus).
- **V2 « Balayage continu (5–10 s) »** :
  - `DetecteurBalayageRayon` 100 % Dart pur (5 Hz, vitesse + netteté + barre de progression horizontale + flash doré & haptique à chaque section capturée `S1..S5`), ruban de sections panoramique et Top 5 unifié de l'allée avec repère d'étagère (`Section 2 · Milieu`).
- **V3a « Loupe AR Live »** :
  - `TrackerArRayon` 100 % Dart pur : gyroscope 50 Hz + 9 patchs NCC 15 Hz avec lissage doux sur corrections optiques + compensation exacte de latence `T(t_capture → t_reponse)` + cache spatial + plafond dur 6 zones/session.
  - Mode serveur dédié `mode: 'rayon_ar'` sous **`gemini-3.8-flash`** (le test empirique sur `flash-lite` a révélé des erreurs de prix et d'hallucinations ; `flash` a livré **10/10 bouteilles et 10/10 prix exacts** ; surchargeable via `app_config.modeles_ia.scan_rayon_ar` sans redéploiement).
  - `LoupeArRayonOverlay` 60 fps : crochets dorés + filets + bulles anti-collision 2D + couronne `#1` + cadre radar doré animé + filtres `Tout | Top | Promos | Envies` + mini-carte 1 tap + bouton **Figer l'écran** + bandeau bascule Photo si réseau lent (`≥ 9,5 s`).

### C. Lot 4 — Carnet Terroir mondial sourcé (« une adresse par fait »)
- **Historique de millésimes étendu dans `qualite_millesime.dart`** :
  - **1945–2024** : Bordeaux (Rive Gauche, Rive Droite, Sauternes), Bourgogne rouge, Champagne, Porto Vintage, Piémont, Toscane (`1959–2024` pour Bourgogne blanc).
  - **1970–2024** : Rhône Nord & Sud, Loire & Loire Doux, Alsace, Jura, Provence/Bandol, Rioja, Ribera del Duero, Moselle, Napa Valley, Barossa.
  - `ancre_du_vin.js` recompilé (`582 Ko, 27 sources`) et déployé dans `scan-label` et `taches-ia`.
- **257 chroniques météo & style sourcées sur 20 zones mondiales** (`chroniques_millesimes_{provence,bordeaux,bourgogne_champagne,rhone_loire_alsace_jura,italie,europe_monde}.dart`), **100 % avec `sourceUrl` vérifiée HTTP 200** (zéro lien Google Search).
- **78 grandes cuvées & parcellaires emblématiques** (`fiches_cuvees_{bandol_provence,france_classiques,monde}.dart`) avec anti-homonymie stricte (`requisDomaine`) et lien officiel vérifié.
- **`CarnetTerroirSheet._piedSource`** affiche désormais un lien officiel cliquable vérifié (`Icons.verified_outlined` + `launchUrl`) uniquement si `sourceUrl` https est présente (`Icons.menu_book_outlined` sinon).
- **Traductions complètes ES & IT** : `12 069 / 12 069` chaînes (`0` manquante, `0` conversion hors `tr()`, tutoiement vérifié, zéro `bodega` hors noms propres en italien).

---

## 3. Ce qui attend Flavien / la suite

1. **Essayer la `1.34.0+112`** sur Android (piste interne) et iPhone (TestFlight) :
   - Tester en conditions réelles devant un rayon les modes **Photo**, **Balayage** et **Loupe AR** (uniquement visibles avec son compte admin).
   - Vérifier sur iPhone que l'inscription push après « Autoriser » écrit bien « Téléphone inscrit aux notifications ».
   - Quand il valide, promouvoir la `112` aux testeurs (`gh workflow run promouvoir.yml -R flaviendaussy/chatmelier -f build=112`) et synchroniser le site officiel (`./build_and_sync_web.sh`) **en même temps** (pour la page de confidentialité).
2. **Passer le dépôt `flaviendaussy/chatmelier` en privé** quand Flavien le décidera (attention : sur GitHub privé, les minutes macOS Actions pour `ios.yml` sont facturées au-delà du quota gratuit ; à vérifier avec lui avant de basculer).
3. **Ouvrir le scan de rayon aux testeurs** uniquement quand Flavien le demandera (retirer `isAdminProvider` / `_GardeAdminRayon` et le badge `INTERNE`).
4. **Petites améliorations toujours au backlog** (issues de `PASSATION_ANTIGRAVITY.md` du 25/12) :
   - Indicatif téléphonique `phone_dial_code.dart` (rectangle France trop large pour Barcelone/Bruxelles/Genève/Turin).
   - Durée de garde Vin Jaune (à sourcer avant d'ajuster).
   - Prénoms encore écrits dans quelques logs (`gift_exit_sheet.dart`, `tasting_questionnaire_sheet.dart`, `taste_profile_service.dart`, `friends_repository.dart`) : demander à Flavien s'il veut les ôter ou les mentionner sur la page de confidentialité.
   - `taste_evidence_sheet.dart` (quelques traces en français dans d'autres langues), alertes admin « | Capture: … », titre vin sans millésime `(NM (2026))`, import multi-vins sur une ligne, `correctionsDeLaCarteProvider`, `WineServiceAdvisor.detailedTip`.
   - Étape 4 apogées (`./tool/feedback.sh --ecarts-apogees`) et captures des magasins (`~/Documents/Chatmelier/captures/outil`).
   - Espace disque local (`/` proche de la saturation : demander avant de purger les caches).

---

## 4. Règles essentielles à conserver

- **Commandes `gh`** : toujours passer `-R flaviendaussy/chatmelier` (3 remotes configurés).
- **`flutter` PATH** : `export PATH=~/snap/flutter/common/flutter/bin:$PATH`.
- **Jamais `dart format`** sur un fichier existant ; jamais deux `flutter test` en parallèle dans `app/`.
- **Jamais libérer un `TextEditingController` juste après `await showModalBottomSheet/showDialog`** (utiliser un `StatefulWidget` dédié ; contrôlé par `dialogues_liberes_a_la_fermeture_test.dart`).
- **Toute modification de `wine_world/` ou `qualite_millesime.dart`** exige `python3 tool/reference/compiler_ancre.py` + redéploiement de `scan-label,taches-ia`.
