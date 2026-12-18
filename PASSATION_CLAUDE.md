# Passation Antigravity → Claude (18/12/2026)

Antigravity repasse la main à Claude Code. Ce fichier résume exactement tout ce qui s'est passé
depuis ta passation du 12/12 (`de85008`, `PASSATION_ANTIGRAVITY.md`), l'état déployé en production
au 18/12, les nouveaux pièges découverts et les pistes ouvertes.

À lire en complément :
1. `CLAUDE.md` et `HANDOVER.md` (inchangés dans leurs règles de fond).
2. `~/Documents/Chatmelier/JOURNAL_AUTONOME.md` — tenu à jour jusqu'à l'entrée **`AH`** (18/12).
3. `~/Documents/Chatmelier/BASE_VINS_ETAPES_1_3_2026-12-13.md` et `MESURE_LOT_C_DOMAINES_2026-12-13.md`
   (mesures détaillées sur le référentiel vins et les fiches domaines).

Le dépôt reste **public** : zéro secret, zéro identifiant d'utilisateur, zéro donnée de production.

---

## 1. État exact au 18/12/2026

**Code**
- `master` = **`680c219`** + ce fichier de passation, synchronisé avec `origin/master` (16 commits de code/release depuis `de85008`).
- Arbre propre, aucune modification en suspens.

**App déployée partout en `1.27.0+103`**

| Plateforme | État | Runs / Commits |
|---|---|---|
| **Web officiel** (`chatmelier.github.io`) | ✅ En ligne (`1.27.0+103`) | `50517fb` (`./build_and_sync_web.sh`) |
| **Miroir GitHub Pages** (`flaviendaussy.github.io/chatmelier`) | ✅ En ligne (`1.27.0+103-pages`) | `deploy.yml` sur `680c219` (`2m16`) |
| **Android Play Store — tests fermés** | ✅ Promu à tous les testeurs | Build `50360099809` (`18m37`) → Promo `50363601188` (`14s`) |
| **iPhone TestFlight — testeurs externes** | ✅ Promu à tous les testeurs | Build signé `50362956223` (`13m28`) → Promo `50365489714` (`4m18`) |
| **App Store / Play production** | ⏸️ Non soumis | Toujours uniquement sur feu vert explicite de Flavien (`A_FAIRE.md` § 6) |

**Serveur Supabase (production à jour)**
- **Migration SQL appliquée** (`49386899295`, après dry-run `49386753934`) :
  - `supabase/migrations/20261222100000_console_fondateur_perf.sql` — index couvrant `idx_logs_console_couvrant` + `idx_logs_user_created_at`, réécriture `GROUP BY` en 1 passage des RPC admin (`admin_metriques_quotidiennes`, `admin_erreurs_par_jour`, `admin_resume`, `admin_repartitions`). Vérifiée sur `base_jetable.sh`, `base_fidele.sh` et `verifier_droits_des_tables.py`.
  - Mesuré en prod (`EXPLAIN ANALYZE`) : `Index Only Scan` en **19,9 ms** (vs 1 774 ms avant, **×90**).
- **Edge Functions déployées** :
  - `scan-label` (`49388844223`, 14/12) : `ancre_du_vin.js` recompilé (**517 Ko**, 25 sources dont les **1 177 AOP européennes**), Lot B conforme Google Search, Lot C `fiche_domaine.ts` en tâche de fond (`waitUntil`).
  - `taches-ia` (`49182165617`, 14/12) : Lot B/C conformes (`verifier_apogee` et `recit_source` ne stockent/partagent plus Google Search et renvoient `suggestions_google` ; `cepages` lit catalogue + `fiche_domaine.ts` sans écrire de résultat Google Search dans `cepages_des_vins`).
  - `update-wine-values` (`49180153009`, 13/12) : Lot B conforme (n'écrit plus de résultat Google Search dans le catalogue partagé).
- **Nettoyage prod Lot B exécuté** (`recalcul-apogees.yml -f nettoyage_lot_b=true -f apply=true`, run `49182169168`) : 12/12 anciennes fiches `sources_web` recalculées par `ancre_du_vin.js`, 1 récit purgé de `recits_des_vins`.

**Suite de vérification (18/12 sur `680c219`)**
- `flutter analyze --no-pub` : **0 issue**.
- `flutter test --no-pub` : **2 208 tests verts** (+3 bench sautés, 0 échec).
- Catalogues ES/IT : **5 232 / 5 232** (`python3 tool/langues/convertir.py app/lib --essai` = 0).
- 5 suites Node vertes : `tool/fonctions/essais_apogee.mjs`, `tool/fonctions/essais_lot_b.mjs`, `tool/reference/essais_reperes.mjs`, `tool/reference/essais_page_domaine.mjs`, `tool/reference/essais_lot_c_serveur.mjs`.

---

## 2. Ce qui a été livré depuis ta passation (`de85008` → `680c219`)

### `1.24.0+100` (12–13/12 : `e3b95cc`, `fece1c8`, `fc5dd94`)
- Correctifs retours 12/12 : écran gris après dégustation (désérialisation sûre `GoRouter extra` + `router_extra_test.dart`), mémorisation du dernier meuble de cave, multi-casiers.
- **Badges V2** : 64 paliers, 25 médailles sculptées, opt-out complet dans les réglages, plus nouvelle animation de scan de menu.

### `1.25.0+101` (13–14/12 : `de011bb`, `6b05cf6`, `30e650f`, `5753215`, `100eea9`, `629aff4`, `6de677a`)
- **Dab 10/10** : sur toute dégustation parfaite (`10/10` sans défaut), animation WebP 360×360 (`app/assets/animations/chatmelier_dab_square.webp`) où le Chatmelier présente son verre, le jette derrière son épaule et fait un dab (`PerfectTastingDabDialog`, file coordonnée avec `BadgeUnlockTracker`, respecte `disableAnimations`).
- **Plan complet de la base de vins (étapes 1 à 5 de `PASSATION_ANTIGRAVITY.md § 5`)** :
  1. **Jeu de vérité (131 vins réels)** : `app/test/features/cellar/jeu_de_verite_apogees.json` + `jeu_de_verite_test.dart` (fenêtres lues directement sur `bbr.com`, zéro grounding). Erreur moyenne fin **8,9 → 6,8 ans (−24 %)**, P90 **20 → 16 ans (−20 %)**, max **63 → 33 ans (−48 %)**.
  2. **Provenance obligatoire** : `source` + `revuLe` sur `ReferenceVin` et `RegionVin` (`60/60` entrées renseignées + test bloquant).
  3. **25 zones millésimes** (`qualite_millesime.dart`, +12 zones : Loire, Alsace, Beaujolais, Provence, Languedoc, Douro/Porto, Autriche, Mendoza, Chili, Afrique du Sud…), couverture IGP/Suisse/Maroc/Uruguay/Canada (**100 %** sur `public.wines`), correctifs seconds vins (`Sassicaia`/`Pingus`/`_estUnSecondVin`), `Egon Müller`, rangs `GG`/`Smaragd`/`Erste Lage`.
  4. **Boucle écarts utilisateurs** : `./tool/feedback.sh --ecarts-apogees` + `tool/reference/ecarts_apogees.mjs` (lecture seule, zéro PII).
  5. **Conformité Lot B (Google Search)** : zéro écriture/partage en catalogue commun (`public.wines`, `cepages_des_vins`, `recits_des_vins`), barre `GoogleSearchSuggestionsBar` branchée sur `BottleDetailScreen`, `ConsultationVinScreen` et `SommelierStorytellerDialog`.
  6. **Fiches officielles domaines (Lot C)** : `fiche_domaine.ts` (SSRF strict, `robots.txt` RFC 9309, vérification d'identité, faits textuels + URL canonique) dans `scan-label` et `taches-ia`, lien cliquable « Fiche vérifiée sur le site du domaine » sur `BottleDetailScreen` (`Wine.ficheDomaineUrl`).

### `1.26.0+102` (14/12 : `f869ee3`, `4fcc758`)
- **Chrono d'aération persistant** (retour Flavien 13/12) : `ActiveAerationTimer` + `ActiveAerationTimerNotifier` (`SharedPreferences`, alerte `zonedSchedule` qui sonne même si la notif est balayée, isolé par compte dans `NettoyageDeSession` & `oublierLeCompte`), bandeau persistant `ActiveAerationTimerBanner` dans `AdaptiveAppShell` avec bouton « Rafficher la notification » + `BottleAerationTimerControl` dans `BottleDetailScreen`.
- **Acuité sensorielle expliquée** (retour Flavien 13/12) : `TastingPedagogyEngine` (`DetailAcuite` **Nez /60 + Bouche /40 = /100**), suppression des pénalités cachées sur champs non collectés et note de plaisir, affichage axe par axe dans `TastingQuestionnaireSheet._acuite`.
- **Voisinage Palais V3** (retour Flavien 13/12) : recalibrage `cote rotie` vs `bandol` dans `ProfilDuVinDeCave` + filtre œnologique `ModelePalaisV3._affinitePourCitation` (ne cite plus « Proche de Bandol » pour une Côte-Rôtie 100 % Syrah).
- **Stabilité & perf** : capture avant `await` dans `LectureDEtiquette.lire` (fin crash `SCAN_LECTURE` `ref` disposé) + migration SQL `20261222100000_console_fondateur_perf.sql` (×90) + réessai unique sur `57014` dans `AdminMetricsService`.

### `1.27.0+103` (14–18/12 : `fbbafb4`, `5aac076`, `680c219`)
- **1 177 AOP viticoles européennes** (`fbbafb4`) : générateur `tool/reference/generer_aop_europe.py` (Candiago et al. 2022 **CC0** + 92 transcriptions latines officielles eAmbrosia BG/GR/CY **CC BY 4.0** dans `tool/reference/transcriptions_eambrosia.json`) → `aop_europe.g.dart` + `aop_europe.dart`, branché en repli (sans jamais écraser nos 483 appellations calibrées) dans `WineWorld`, `VinsConnus`, `AgingReference`, `AncreDuVin` et `scan-label/ancre_du_vin.js` (`app/test/features/aop_europe_test.dart`).
- **Retour Flavien 18/12 + 3 finitions capture (`5aac076`)** :
  - Section *« Dans votre cave, pour préciser votre carte »* (`ExplorationDeLaCarte.proposer`, `aExplorerProvider`) restreinte **strictement aux bouteilles en cave** (`enCave == true`, jusqu'à 3 d'appellations distinctes ; suppression de `_vinsConnusPlacesProvider` et de son `compute` de 2 000 vins hors cave).
  - Fin du doublon producteur/nom dans `ExplorationDeLaCarte._detail` (ex. `Château Mayne Laborie · Bordeaux`).
  - `valeurs_rangees.dart` : ajout des 24 traductions manquantes (aversions apprises de `TasteProfileService`, styles, régions françaises dont `Vallée de la Loire`), ajout de `valeursAfficheesUniques` (déduplique après traduction et synonymes `Val de Loire` / `Vallée de la Loire`) appliqué sur `TasteProfileRadarScreen`, `TasteProfilesDialog` et `FriendTasteCardSheet`, et titre « Vos préférences » / « Your preferences » sur le profil principal.

---

## 3. Santé production au 18/12 (dernier tour prod 14–18/12)

- **Stabilité `1.26.0+102`** : **0 erreur** sur 5 jours (14–18/12).
  - Timeout console fondateur (`57014`) : **0** depuis la migration du 14/12.
  - Crash `SCAN_LECTURE` : **0** sur `1.26.0+102`.
  - Bruit résiduel à ignorer : quelques `AUTH: Apple login failed` (`utc_offset ±480`) viennent uniquement d'anciennes builds (`1.21`–`1.25`) ou de sessions de review Apple.
- **Coûts IA (7 j, 11–18/12)** : **0,36 € au total** (41 appels).
  - `scan_enrichment` (`gemini-4-hydrogen`, `grounded = f`) : **0,0146 €/appel** (divisé par 2 depuis la coupure du réglage recherche sur l'étiquette par Flavien !). Scan photo complet ≈ **0,020 €**.
  - `vin_depuis_texte` : **0,0083 €/appel** (~8,5–9 s).
- **Catalogue `public.wines`** : **402 vins**, **0** `sources_web`, **0** `is_verified_online` (Lot B 100 % propre).
- **Lot C (`fiche_domaine`)** : encore **0** entrée en prod au 18/12 simplement parce qu'aucun scan photo n'a encore tourné sur `1.26.0+102` (uniquement 2 recherches texte `vin_depuis_texte`). À vérifier après les premiers scans photo sur `1.27.0+103`.

---

## 4. Nouveaux pièges découverts (à garder en tête)

1. **`ios.yml` : TOUJOURS passer `-f envoyer=true`** — par défaut `envoyer` vaut `false` (compile sans signer ni déposer sur TestFlight). Commande exacte :
   `gh workflow run -R flaviendaussy/chatmelier ios.yml -f envoyer=true`
   (et si le runner Mac `xcode-27` répond *« The job was not acquired by Runner of type hosted »*, relancer simplement le workflow).
2. **`ActiveAerationTimerNotifier.lazy` et D-Bus en test** — ne jamais lire `localNotificationServiceProvider` de façon avide au montage d'`AdaptiveAppShell` : `flutter_local_notifications_linux` ouvre une socket D-Bus qui empêche `flutter test` de rendre la main après les tests widget. Le constructeur lazy règle le problème.
3. **SQL `NULL = ANY(v_admins)` (logique ternaire)** — dans toute requête/RPC admin qui filtre `p_exclure_admins = true` sur une colonne nullable (`user_id`), écrire `coalesce(col = ANY(v_admins), false)`, jamais `NOT (col = ANY(v_admins))`.
4. **AOP européennes et `scan-label`** :
   - `aop_europe.dart` / `aop_europe.g.dart` doivent rester 100 % Dart pur (compilés dans `ancre_du_vin.js`).
   - Après toute modification du référentiel vins, recompiler `python3 tool/reference/compiler_ancre.py` et vérifier `node tool/reference/essais_reperes.mjs` + `flutter test test/outils/ancre_du_vin_js_test.dart`.
   - Dans `supabase/functions/scan-label/index.ts`, garder `&& !r.appellation_generique` dans `niveauDesReperes` pour que les grandes AOP régionales (`Bordeaux`, etc.) restent `'catégorie'` et non `'appellation'`.
   - En Python (`generer_aop_europe.py`), `unicodedata.normalize('NFKD', 'ß')` laisse `ß` intact : faire `.replace('ß', 'ss')` avant NFKD.
5. **Caches locaux hors dépôt** : `/home/flavien-daussy/.cache/chatmelier/` conserve `candiago/` (CSVs CC0 + transcriptions eAmbrosia), `captures/` (captures feedback récentes) et `schema_prod.sql`.

---

## 5. Pistes ouvertes / prochains sujets possibles

- **Suivi `1.27.0+103` en prod** : au prochain tour (`./tool/feedback.sh`), vérifier les premiers vrais retours sur les 1 177 AOP UE, l'alimentation réelle de `external_links->'fiche_domaine'` (Lot C sur scans photo) et la nouvelle section radar 100 % cave.
- **Lot C sur `vin_depuis_texte` (optionnel)** : `vin_depuis_texte` dans `taches-ia/index.ts` utilise encore `recherche: true` (sans écrire dans le catalogue partagé) et ne sonde pas `fiche_domaine.ts`. Laissé intact volontairement pour ne pas alourdir sa latence ; à évaluer avec Flavien si le besoin se présente.
- **Sujets toujours chez Flavien** : soumission App Store / Play production (`A_FAIRE.md` § 6, `APP_STORE_VOS_ETAPES.md`), rotation mot de passe keystore (`HANDOVER.md`), réactivation éventuelle de la pub (`tool/pub_ios.py activer`).
