# Passation Antigravity → Claude (30/12/2026)

Ce fichier fait le point exact sur l'état de **Chatmelier** au **30/12/2026** après la livraison des chantiers
**AR V11 → V17 (« Œil bionique », SLAM, Boîte Noire V3)**, **catalogue supermarchés massif (103 → 11 476 vins, Open Food Facts ODbL 1.0)**,
**Mode Photo hybride 3 étages (V18)**, **stockage privé temporaire des zips AR (`ar-debug-sessions`)**, **déblocage TestFlight iPhone (`macos-26`)**
**AR V20 (`1.39.1+131`)** et **AR V21 + V22 (`1.39.1+132`, livrée par Claude, § 3)**.

À lire en complément :
1. `CLAUDE.md` : garde-fous, commandes GitHub Actions, règles base et sécurité.
2. `VERSIONING_AND_RELEASE_RULES.md` et `CHANGELOG.md`.
3. **Le dépôt `flaviendaussy/chatmelier` est encore PUBLIC** : jamais de secret, jamais d'identifiant utilisateur ou email en dur, jamais de donnée privée de production dans le code, les docs ou les journaux CI. *(Flavien souhaite passer le dépôt en privé plus tard — le garder en tête.)*

---

## 1. État exact des environnements (30/12/2026)

| Plateforme | Version | Commit / Run CI | État |
|---|---|---|---|
| **Android (piste interne Play Store)** | **`1.39.1+132`** | `d39ece9` · run `52851569853` | **`success`** — AR V21 + V22 (§ 3) |
| **iPhone (TestFlight interne)** | **`1.39.1+132`** | `d39ece9` · run `52851574642` (`macos-26`) | **`success`** — AR V21 + V22 (§ 3) ; photos en couleur à confirmer sur l'appareil |
| **Web (GitHub Pages)** | **`1.39.1+131`** | `68de5fe` | Inchangé : V22 poussée avec `[skip ci]`, la Loupe AR ne tourne pas sur le web |
| **Supabase (prod)** | À jour (116 migrations) | `68de5fe` · run `52833406929` | **`success`** — `scan_rayon_ar = {"compte": 150, "anonyme": 10}`, `23` lignes bruitées purgées, `11 453` vins |
| **Testeurs externes / Site officiel / Store prod** | Non promus | — | Aucune promotion sans accord explicite de Flavien |

**Numéro marketing :** garder **`1.39.1`** hors gros changement majeur (incrémenter uniquement `+build`, selon la consigne de Flavien).

**État live de la base rayons & stockage AR :**
- `public.catalogue_rayons_communautaire` : **11 476 vins** (**9 235** codes-barres EAN-8/EAN-13 GS1 valides, **90** empreintes `vecteur_visuel` collectées dont +10 nouvelles le 30/12, table ~11 Mo / base ~70 Mo) :
  - `openfoodfacts` : **9 218** (licence ODbL 1.0, FR/UK/EU/Monde)
  - `terroir_chatmelier` : **1 442** (domaines & grandes cuvées embarqués)
  - `communaute` : **806+** (best-sellers supermarchés FR/UK + backfill `public.wines` + vrais scans)
- Bucket privé Supabase Storage **`ar-debug-sessions`** (`public: false`, limite 50 Mo, MIME `zip` uniquement, RLS propriétaire + admin, purge 14 j) : **1er zip déjà reçu en production le 30/12/2026 à 17h56 UTC**.

---

## 2. Ce qui a été bâti du 26 au 30/12/2026 (`+112` → `+130`)

### A. Expérience & Console admin
- **Bouton flottant Chat Sommelier** (design A2, police Cormorant) + correctif yeux/oreilles du chameau en thème clair.
- **Journal de dégustation** : suppression possible d'une tuile dans la zone « À noter ».
- **Droits par personne (`public.acces_fonctionnalites`)** : activation/retrait des fonctionnalités `scan_rayon` et `boite_noire_ar` depuis la console admin (helper SQL `public.peut_deposer_ar_debug()`).

### B. Moteur AR V11 → V17 (« Œil bionique » + SLAM + Boîte Noire V3)
- **Détecteurs neuronaux natifs embarqués (`0 €`, hors-ligne) :**
  - Android : LiteRT `1.4.2` + `efficientdet_lite0.tflite` (~4,5 Mo en assets, ordre tenseurs `classes`/`scores` corrigé dans `882ccd0`).
  - iOS : Apple `Vision` (`VNDetectRectanglesRequest`, zéro CocoaPods).
- **Fusion native 1 seul décodage image `analyserTrameAr(bytes)`** :
  - Android (`app/android/app/src/main/kotlin/com/chatmelier/chatmelier/MainActivity.kt`) : 1 `Bitmap` partagé entre EfficientDet-Lite0 et ML Kit en parallèle (`AtomicInteger(2)` + `AtomicReference`, jamais `@Volatile` sur variable locale Kotlin).
  - iOS (`app/ios/Runner/AppDelegate.swift`) : 1 `CGImage` dans `VNImageRequestHandler.perform([rectRequest, textRequest])`.
  - Pont Dart Web-safe (`detecteur_bouteilles_ar_service.dart`) avec repli transparent vers les 2 appels séparés.
- **Suiveur & stabilité optique :**
  - `SuiveurBoitesBouteillesAr` (ByteTrack 2 passes) + `TrackerArRayon` (gyro 50 Hz, **9 patchs NCC `3×3`** — ne pas passer en `4×3`, régression doublons mesurée sur banc AR).
  - Horizon gravitaire (`integrerAccelerometre`) et **Visual SLAM loop closure** (`banque_images_cles_ar.dart`) avec garde anti-doublon (`!_suiviValide`, `zncc >= 0.82`, dérive `>= 0.08`, collision `IoU >= 0.30`).
- **Voie OCR-First hybride (`scan-menu/index.ts`, `mode: 'rayon_ar_ocr'`) :**
  - Pré-résolution serveur **`0 €`** via `pg_trgm` GIN (`idx_catalogue_rayons_trgm`, `rechercher_vins_rayon_par_texte`) + `pgvector` HNSW (`idx_catalogue_rayons_vecteur_hnsw`, `rechercher_vins_rayon_par_vecteur`).
  - Repli mini-crops collage Gemini uniquement sur les colonnes non résolues.
  - Pré-chauffe réseau TLS `keep-alive` (`prechaufferReseauAr()` via `OPTIONS`, timeout 4 s) à l'ouverture de la Loupe AR.
- **Parser prix & promos sur bandeau d'étagère (`moteur_reconnaissance_locale_ar.dart`) :**
  - Extraction `prixBarre`, `mentionPromo`, `promoLot` (`Was £14 / £10`, `Sparks`, `Clubcard`, `Nectar`, `-25%`, `2 for £18`, `3 pour 2`, jusqu'à `+0.24` Y sous la bouteille).
  - Retire le segment de lot (`2 for £18`) avant d'extraire les prix unitaires pour éviter les faux prix barrés.
- **Boîte Noire AR V3 (`BoiteNoireAr`, format 3) & banc de rejeu (`tool/ar_bench/bench_ar.py`) :**
  - Enregistre `accel.bin`, `ocr_local` (`lignes` + `boites_neurales` rejouables), `blq`, `ev`, `slam_k`, `modele`, `nb_db_hits`, `eviction_ancre`.
  - Sessions privées **hors dépôt public** dans `~/Documents/Chatmelier/ar_sessions/` ; `bench_ar.py` (`run`, `audit`, `export-dataset`) refuse tout chemin à l'intérieur du dépôt.
  - **Récupération autonome Storage :** `tool/ar_bench/pull_ar_sessions.py` (lit `~/.chatmelier/ar_storage.env` hors dépôt, chmod 600 ; options `--init`, `--list`, `--audit`, `--purge-days`, `--delete-after-pull`).
  - **Score agrégé (7 sessions dont la 1re vraie session iPhone V3 `chatmelier_ar_debug_2026-12-30T17-56-22`) :**
    - Avant V21 (sur `68de5fe`) : `dup 10.869%` (iPhone **`74.51%`**), `hors-champ 11.37%`, `rescan_err 10.221%` (iPhone `45.94%`), `inliers 5.571`, `suivi valide 75.543%`.
    - **Après V21 (mesuré sur banc AR 7 sessions, 0 régression Android) :** `dup` **`0.224%`** (**✅ iPhone `74.51% → 0.0%`**), `hors-champ` **`6.779%`** (**`-40%`**), `rescan_err 10.511%` (p95 `12.837%`, iPhone `47.97%`), `IoU 0.092`, `gigue 0.216%`, `inliers 5.571`, `suivi valide 75.543%`, `bloated 0`, `fovSpan 0.38`.
- **Correctifs AR V21 (embarqués dans `+132`, puis resserrés par la V22, § 3) :**
  1. **Déduplication des facings supermarché (`tracker_ar_rayon.dart`) :** ajout de `_memeIdentiteStricteFacing` (même nom/producteur/couleur/millésime normalisés) ; dans `_memeAncre` pour une même capture, fusionne les facings strictement identiques (sans jamais fusionner deux producteurs distincts comme deux Bandol voisins) et garde la boîte du facing le plus proche de `x = 0.5`.
  2. **Garde recalage global sur génériques (`tracker_ar_rayon.dart`) :** le recalage global de dérive (`snapDx, snapDy` appliqué aux voisines d'une ancienne zone) exige désormais `EmpreinteEtiquette.estIdentiteFiable(nom, producteur)` — un `Malbec`/`Rioja` seul ne téléporte plus les autres ancres hors écran.
  - Tests ajoutés : `app/test/features/rayon_scan/v21_facings_et_recalage_test.dart` (`152/152` tests `rayon_scan/` verts, `flutter analyze` 0 issue).
- **Correctifs AR V20 (`1.39.1+131`) issus de l'analyse réelle iPhone V3 :**
  1. **Quota dédié `scan_rayon_ar` (`150/j` compte, `10/j` anonyme)** dans `20261230200000_quota_ar_et_hygiene_catalogue.sql` + `scan-menu/index.ts` (`rayon_ar` et `rayon_ar_ocr` consommaient `scan_carte` = 12/j ; `public.est_admin()` exempte les admins).
  2. **Verrou anti-spam `LimiteIaAtteinte`** dans `rayon_capture_screen.dart` (`_quotaArAtteint` + helper `_signalerQuotaArAtteint` + `SnackBar` unique `persist: false` + coupe Passe B / Passe C1 collage / Passe C2 SSE).
  3. **Resync complète cache `< 200` entrées** dans `CacheCollectifRayon.precharger()` (`seuilSyncComplete = 200` : contourne le TTL et `p_depuis` si le cache local est resté bloqué à ~80 vins).
  4. **OCR Apple Vision iPhone** dans `app/ios/Runner/AppDelegate.swift` : `minimumTextHeight = 0.012` ajouté sur `reconnaitreTexte` et `analyserTrameAr` (avant : défaut `0.03125` ≈ 25 px, ne lisait que les bandeaux `SAVE`/`20%`).
  5. **Hygiène génériques renforcée** (SQL `est_nom_vin_rayon_fiable` + purge bruit communautaire, `scan-menu/index.ts` `nomsGeneriquesServeur`, `EmpreinteEtiquette._nomsGeneriques`).
  6. **Zip Boîte Noire compact + timeout upload 90 s** (`maxGrillesOptiques = 340`, `intervalleGrilleMs = 100`, timeout Storage `30 s -> 90 s`).
  - Tests ajoutés : `app/test/features/rayon_scan/v20_ar_ios_quota_cache_test.dart`.
- **Upload automatique des zips `Rec` vers Supabase (`20261230190000_bucket_ar_debug_sessions.sql`) :**
  - Dès l'arrêt de **Rec** dans `rayon_capture_screen.dart`, le `.zip` est envoyé dans `<user_id>/<fichier>.zip` du bucket privé `ar-debug-sessions` (timeout **90 s** depuis `+131`, `SnackBar` avec `persist: false` + action `Partager`).
  - Repli automatique vers la feuille de partage native (`Share.shareXFiles`) si hors-ligne ou erreur.
  - RPCs admin : `public.admin_lister_ar_debug_sessions()` et `public.admin_purger_ar_debug_expires(14)`.

### C. Catalogue massif (103 → 11 476 vins) & Mode Photo hybride 3 étages (V18)
- **Pré-peuplement FR/UK + backfill `public.wines`** (`20261230150000_prepeuplement_catalogue_rayons_supermarche.sql`, `103 → 643`).
- **Import propre Open Food Facts (ODbL 1.0, zéro image, zéro scraping de sites de supermarchés)** :
  - `tool/off_import/importer_vins_off.py` + `tool/off_import/test_importer_vins_off.py` (`7/7` tests verts).
  - API Search-a-licious (`search.openfoodfacts.org/search`), validation clé GS1 EAN-8/EAN-13, filtres anti-bruit multilingues (FR/EN/DE/IT/ES/CH/BE : sans alcool, vinaigres, confitures, mirin, sangria, cubis, aromatisés, OCR prix cassés), déduction couleur/appellation/cépages/métriques.
  - Migrations idempotentes : `20261230160000_import_vins_openfoodfacts_fr_uk.sql` (`+3 483`) et `20261230180000_import_vins_openfoodfacts_elargi_delta.sql` (`+5 742` delta).
- **Best-sellers UK + Terroir Chatmelier + index GIN `pg_trgm`** :
  - `tool/off_import/exporter_terroir_catalogue.py` → `20261230170000_catalogue_gin_uk_terroir.sql` (`+183` UK curatés, `+1 442` domaines/cuvées embarqués).
  - `rechercher_vins_rayon_par_texte` utilise désormais `%` + `Bitmap Index Scan on idx_catalogue_rayons_trgm` (`~20,1 ms` à froid sur 11 466 lignes).
  - `charger_catalogue_rayon_compact` priorise en **4 paliers** : `0` empreinte visuelle → `1` communauté / observés → `2` Open Food Facts → `3` `terroir_chatmelier` (déjà embarqué dans l'app mobile).
- **Mode Photo hybride 3 étages (`V18`)** :
  - `CacheCollectifRayon.chargerDisqueSiBesoin()` + `AnalyseurPhotoRayonLocal` (`analyseur_photo_rayon_local.dart`, pur Dart Web-safe).
  - `RayonScanService.analyserPhotosEnFlux` :
    1. **Étage 1 (Offline instantané, `< 0,6 s`, `0 €`)** : détecteur natif + OCR + cache local 2 500 vins sur chaque bande 1536 px.
    2. **Étage 2 (Serveur `pg_trgm` + `pgvector`, `0 €`)** : résout les colonnes inconnues sur 11 476 vins.
    3. **Étage 3 (Gemini SSE ciblé)** : saute toute bande prudemment couverte à 100 % (`>= 4` détections, `0` inconnue) ; vrai repli hors-ligne (`rayon_bandeau_hors_ligne` dans `RayonAugmenteScreen`) si le réseau coupe.
  - Mention légale *Open Food Facts (licence ODbL 1.0 — world.openfoodfacts.org)* ajoutée dans les CGU (`profile_screen.dart` + ES/IT).
  - Tests dédiés : `v17_prechauffe_fusion_prix_test.dart` et `v18_photo_hybride_offline_test.dart` (**151/151** tests rayon + ES/IT verts).

---

## 3. AR V22 (`1.39.1+132`, 30/12/2026) — ce qui est fait, ce qui reste

### Fait, et comment c'est prouvé
Banc de rejeu sur les 7 sessions, 21 essais dans `v22_rayon_large_et_couleur_iphone_test.dart`, chaque correction vérifiée
en la retirant (l'essai doit alors échouer).

| Constat de la session iPhone `17-56-22` | Correction | Mesure |
|---|---|---|
| **Photos iPhone en noir et blanc** (constat ajouté : les 9 scans ont R = G = B) — iOS livre 2 plans (NV12), le code en attendait 3 | `TrameCameraBrute.depuisPlans`, plage vidéo BT.709, partagé par le JPEG, le collage et l'empreinte | essais de couleur ; **à confirmer sur un vrai iPhone** |
| Étiquettes de 35×45 px sur rayon large | `bandeRayonLargeALire()` : deux étagères à 1080 px (~84 px par étiquette), 720 px en réseau lent, cadre entier à 1280 px après un scan vide | bande contrôlée à l'œil sur 5 sessions ; **lecture par l'IA non mesurable hors ligne** (les scans enregistrés font 450×800) |
| « Malbec » fusionné entre trois étagères | `_memeVinSurLaRangee` : même rangée (`dy <= 0.14`), et même prix si le nom est générique | bulles visibles iPhone 1,04 → 1,47 en moyenne |
| 11,4 s sans bulle | un scan vide : 0,8 s puis 2,2 s ; pas de requête pour « SAVE 20% » ; vitesse relue dès que le suivi revient | prêt après scan vide : 2 536 → 1 105 ms |
| Évictions `balayage_obsolete` / `template_perdu` | une étiquette encore vue n'est plus balayée ; le bord de l'écran ne compte plus comme une perte ; recherche large avant d'effacer | Android 28/12 : 19 → 18 évictions ; bulles visibles 2,13 → 2,22, dont 54,0 → 52,4 % sur leur étiquette, soit autant de bulles justes |

### Ce que l'analyse a écarté
- **`rescan_err` 47,97 %** : aucune observation fiable dans les 7 sessions. Il compare des « Malbec » et des « Rioja » voisins, ce
  n'est pas de la dérive. Lire `re_scan_fiable_median_pct`.
- **`slam = 0` sur iPhone** : normal. La banque d'images reconnaît 61 vues, mais les bulles étaient déjà à moins de 6 % de leur place.
  Le recalage continu a été essayé puis **retiré** : Android passait de 62,9 à 60,5 % de bulles sur leur étiquette (mesuré avant la correction du banc du 30/12 au soir : à refaire si on y revient).
- **Seuil de stabilité de 240 ms** : inchangé. Le téléphone bougeait vraiment jusqu'à 2 s (gyroscope à 2,7 rad/s).

### Lire le banc
- `duplicate_frame_rate` **remonte sur l'iPhone (13,8 %) par définition** : il compte comme doublon le même nom sur deux étagères.
  Regarder `dup_rangee_rate` (0 partout).
- `offscreen_leak_rate` iPhone 34,9 → 58,1 % : des bulles gardées en mémoire après leur sortie du cadre, invisibles à l'écran.
- Avant V22, le rejeu mélangeait l'heure réelle et celle de la session : la gigue n'était pas mesurée après le premier scan.
  C'est la seule alerte côté Android : session du 27/12, `anchor_jitter_pct` 0 → 1,313, une première mesure sur une archive à une
  image par seconde, pas une dégradation. Les autres mesures Android sont égales ou meilleures.

- **Correction du 30/12 au soir, à connaître avant de citer un ancien chiffre** : la boîte noire note l'heure d'ENVOI d'une photo, 0,1 à 1,3 s après
  la prise de vue. Le banc posait les bulles à l'heure d'envoi : toutes étaient décalées (6,9 % de l'écran sur l'iPhone). Il retrouve
  maintenant l'instant de la photo en la comparant aux grilles ; `ecart_au_direct_pct` est à 0,14 % sur l'iPhone, 5 % sur Android 28/12.
  Les chiffres du tableau ci-dessus sont ceux du banc corrigé, ancien suivi contre nouveau ; ceux d'avant (V20, V21) sont faussés.
- `nb_scans_simules` : le banc déclenche lui-même, comme l'écran, avec 3 s de réponse. Session iPhone : 8 photos en 45 s, jamais deux fois les mêmes étagères.

### `1.44.0+138` (01/01/2027) : Loupe AR, les premiers noms bien plus tôt
- Contenu et raisons : `CHANGELOG.md`. Rien à déployer sur Supabase.
- **L'émulateur ne dit rien de la vitesse d'un vrai téléphone** : ML Kit y est rapide. Sur un Pixel 7, compter 1,2 à 2 s par morceau, **un à la
  fois** : sa file est unique pour toute l'application (`TextRecognizerTaskWithResource`), et une lecture occupe déjà quatre cœurs. Ni un second
  client ni un second processus n'iraient plus vite. Juger toute nouvelle lecture à ce rythme, puis dans les `mesures` d'un « Rec ».
- **`PhotoRayonAr.largeurDuSurvol` (170 points)** est mesuré sur de vraies photos : à 205 et plus, presque toutes les étiquettes se lisent à moitié
  de la finesse ; à 150, une sur trois.
- **Une étiquette de prix au-dessus des bouteilles** (`SensDesPrix.dessus`) : ne jamais le décider sur la position, qui est ambiguë, mais sur les
  noms. Une photo qui n'en dit rien garde le sens des précédentes.
- **Le singe** se lance aussi avec `SURVOL=20` (le premier coup d'œil perd les lettres de moins de 20 points), et **toujours avec `LARGES=1`** : sans
  lui il ne voyait que des magasins aux prix accrochés dessous, et en laissait passer 47 bulles mal placées sur 120 rayons. Après toute retouche du
  rangement, `RANGER=1 LARGES=1 FORMES=1 BRUIT=3 N=200` répond en dix secondes.
- **`AppDelegate.swift`** ne se compile que sur GitHub (`gh workflow run ios.yml`) : le lancer sans envoi d'abord.

### `1.43.0+137` (01/01/2027) : Loupe AR, lire en marchant, et des prix auxquels se fier
- Contenu et raisons : `CHANGELOG.md`. Rien à déployer sur Supabase. **La 1.42.0 n'avait été essayée que sur un faux rayon trop propre** :
  de vraies photos et une vraie vidéo de rayon étaient déjà sur le PC (hors dépôt, à y laisser). S'en servir avant toute livraison de la Loupe.
- **La pose courte sur Android** passe par CameraX, hors de l'extension `camera` : dans `build.gradle.kts`, la version de `androidx.camera` doit
  rester celle qu'embarque `camera_android_camerax` (1.6.1 aujourd'hui).
- **Une pose imposée survit à la fermeture de la caméra** : CameraX la met de côté, puis la remet à la réouverture, sur n'importe quel écran.
  `PoseCourte.kt` l'ôte donc tout de suite ET à la réouverture, et `PoseCourte.relacher()` la redemande toujours. « Caméra fermée » n'est que
  partie remise (`PoseRemise`) ; abandonner à ce moment-là laissait la pose en place pour toute l'application.
- **L'essayer sur l'émulateur** : avec `-camera-back emulated` seulement (le décor virtuel refuse le réglage manuel), en passant par l'accueil
  en cours de route.
- **iPhone** : trois retouches dans `packages/camera_avfoundation` (voir son `README`). Qualité JPEG 90 = photo entière, pose limitée ;
  95 = photo entière, pose libre ; 100 = caméra ordinaire.
- **`BouteilleEnRayon.prixApproche`** : les pence sont un doute. Un tel prix s'affiche « ~£14 », ne se compare pas et n'entre pas dans la
  mémoire commune des prix.
- **Les boîtes de la Loupe sortent de [0..1]** : la photo montre plus large que l'écran. Ne jamais les y ramener avant de les poser ou de les
  comparer : la bouteille d'à côté prendrait la bulle de sa voisine, au bord de l'écran.
- **Avant de livrer la Loupe, la confier au singe** : `BRUIT=3 N=100 flutter test --run-skipped --tags bench test/_bench/singe_de_la_loupe_test.dart`
  (gestes au hasard, pannes, lettres mal lues ; `FORMES=1`, `MAISON=1`, `DETAIL=1`). Il doit finir sans vin sur un autre ni en double. C'est
  ainsi que six défauts de cette version ont été trouvés.
- **La photo montre un tiers de plus que le viseur** : une étiquette lue dans cette marge ne se compare pas à la carte (`CarteRayon._motifDe`).
- **« Rec » n'envoie plus dès l'arrêt** (ce que dit encore la partie 1.39 plus bas) : une séance de 45 s pèse jusqu'à 50 Mo et prendrait le réseau
  de la Loupe. Elle attend dans `cache/ar_seances` (dossier temporaire sur iPhone) et part quand on quitte la Loupe (`EnvoiSeancesAr`), quatre
  gardées au plus. `BoiteNoireAr.maxOctets` la tient sous la limite du bucket : d'abord le suivi et le viseur, puis autant de photos qu'il en
  tient, réparties sur la marche. Le singe ne touche ni à « Rec » ni aux écrans : ces deux défauts-là, c'est l'émulateur qui les a montrés.
- **Un essai de la Loupe ne doit pas dépendre de la vitesse de l'ordinateur** : `RayonVivant` fait tourner une horloge seize fois plus rapide
  que la vraie. Ce qui tourne à part (`compute`) s'y remplace, et on attend la fin de la lecture, pas une durée.
- **Une marche de 30 s coûte une vingtaine d'appels à l'IA.** Les testeurs « sans limite » n'en voient rien ; avec 150 lectures par jour et par
  compte, c'est 7 visites. À décider avant d'ouvrir la Loupe à d'autres.

### `1.42.0+136` (31/12/2026) : Loupe AR, la photo lit, la carte tient, le direct montre
- **Piste interne Android et TestFlight interne seulement** (accord de Flavien, 31/12). Rien à déployer sur Supabase, ni testeurs externes, ni site officiel.
- **Le chemin d'une lecture** : `LecteurRayonAr` (quand photographier, dans quel ordre lire, quoi demander à l'IA) → `AppareilPhotoRayon` →
  `CarteRayon.situer` → `LecteurDeTuiles` (natif) → `AgencementRayon` → `PlancheEtiquettes`. L'écran ne fait que l'écouter.
- **Ne jamais montrer un nom sans producteur comme une identité** (`IdentiteBouteilleAr.estFiable`), et ne jamais poser une bulle quand
  deux places se valent : Flavien préfère une bulle absente à une bulle fausse.
- **Avant et après toute retouche du suivi** : les trois mesures de `test/_bench/banc_ar_verite_test.dart`, une à la fois (`--plain-name`).
- **Essayer la vraie application sans magasin** : `tool/ar_bench/emulateur/LISEZMOI.md`. Il a trouvé des défauts qu'aucun essai ne montrait.
- **`app/packages/camera_avfoundation`** est une copie corrigée de la 0.10.2 (photo en pleine définition, sans son ni arrêt du flux) : la
  reporter à la main si on monte `camera`. Elle n'agit que dans la Loupe (qualité JPEG sous 100).
- **À partir d'avril 2027, Apple demande le SDK iOS 27** (Xcode 27) ; `ios.yml` construit avec iOS 26.5.

### `1.41.0+135` (31/12/2026), publiée sur la piste interne Android et TestFlight interne (accords de Flavien le 31/12) ; pas le site officiel
- **Loupe AR : le suivi est neuf** (`carte_rayon.dart`, `recalage_ar.dart`, `tracker_ar_rayon.dart` réécrit dessus). Ne pas remettre de
  correction au cas par cas (motifs, aimantage, recalage de zone) : tout passe par la carte. Avant de toucher au suivi, puis après :
  `flutter test --run-skipped --tags bench test/_bench/banc_ar_verite_test.dart`. La lecture (photo haute définition, tuiles, planche
  d'étiquettes) est venue avec la 1.42.0.
- Contenu et raisons : `CHANGELOG.md`. Rien à déployer sur Supabase. **Le site officiel compte cette fois** : les invités sans l'app
  ouvrent `https://chatmelier.github.io/table/`, et une page d'avant leur montrerait les notes avant la révélation.
- **Dégustation à plusieurs** = le comptoir (`ComptoirScreen`) avec `ScannedMenu.notesCachees`. L'hôte seul révèle (`GuestProfile.revele`,
  porté par sa place). Les règles sont écrites deux fois, dans `BilanDuComptoir` et dans `web/table/table.js` : changer l'une, c'est
  changer l'autre (`degustation_a_plusieurs_test.dart`).
- **`/checkout` finit à l'accueil, sauf `?retour=1`** : il rend alors `true` à l'écran qui l'a ouvert. `context.go('/')` ferme tout écran
  ouvert au-dessus d'un onglet.
- **`GuestProfile.accords`** : la note V3 de chaque vin, calculée par le téléphone de chacun. Ne pas recalculer un accord à table pour
  quelqu'un qui les a envoyés. Les invités sans compte restent estimés par `MenuTableMatcherEngine`.
- `AccrocheTerroir` est la seule entrée vers le Carnet Terroir hors du Carnet : un fait tiré des fiches, rien si aucune ne parle du vin.
- Le questionnaire de dégustation ne connaît pas le pays du vin : il le laisse vide, la région suffit à `WineWorld`.
- **Noter un vin = `NoteSurDix`, afficher une note = `surDix`** (`shared/widgets/note_sur_dix.dart`). Flavien, 31/12 : « je veux juste des
  notes sur 10, oublie complètement les emojis », puis « les notes doivent être un slider, comme dans le reste ». Un curseur de 1 à 10 au
  demi-point, pâle tant que personne n'y a touché ; ne jamais poser une note d'avance. La page des invités a le même (`curseurDeNote`).
- **Renoter corrige la même dégustation** (`DegustationRapide.renoter`, `NoteDonnee`) ; la page des invités fait un `PATCH` de sa ligne.
- La consigne de `supabase/functions/taches-ia` demande encore `emoji_impression` : jamais montré, lu par les anciennes versions. À retirer
  au prochain déploiement voulu par Flavien, pas avant.

### `1.40.0+134` (31/12/2026), publiée (Android interne, TestFlight, site miroir)
- Contenu et raisons : `CHANGELOG.md`. Rien à déployer sur Supabase.
- **`FunctionException` de statut 0 = réseau coupé** (`FonctionsIa` rend `reseau`, `estUneCoupureReseau` rend vrai). Avant, l'écran
  accusait la photo. Tout nouvel appel à une fonction du serveur doit faire la différence.
- `EtiquettesEnAttente` (`features/scan/data/`) : la sonde de `ConnectivityService` lance la lecture. Une étiquette lue reste dans la
  liste jusqu'à l'enregistrement. La photo se nomme par son empreinte, jamais par un chemin (celui d'iOS change à chaque mise à jour).
- `PageWebAJour` : l'adresse du site vient de `document.baseURI`. `Uri.base` est l'adresse de la page, et `version.json` ne s'y trouve pas.

### `1.39.1+133` (30/12/2026), publiée (Android interne, TestFlight)
- Demande de Flavien : **plus de plafond de scans par session** « pour l'instant » (`TrackerArRayon(maxZonesParSession: …)` pour le remettre).
  Garde-fous qui restent : la limite du serveur (`scan_rayon_ar`, 150 par jour, admins exemptés), la règle des étagères déjà lues
  (`choisirEtageres`), et `prochainScanEnPhoto` après une lecture par texte incomplète.
- **Le dab** : `estDegustationParfaite(acuite:, defaut:)` = 100 % d'acuité sur un vin sain. Flavien, 30/12 : « Le dab ne doit pas sortir sur
  le 10/10 de note donné à un vin ! » Seul le questionnaire le lance (un essai le vérifie) ; le badge `degust_perfection` reste lié à la note.
- **Testeur sans limite du jour** : migration `20261230210000_testeurs_sans_limite.sql` (`consommer_quota_ia` dispense aussi l'accès
  `sans_limite`), interrupteur « Sans limite par jour » sur la fiche d'une personne dans la console. Ne jamais passer un testeur
  administrateur pour ça : il verrait la console. Déployée le 30/12 ; à allumer par Flavien.
- Bases jetables : `pg_trgm` manquait à la base fidèle, et l'essai `20261226160000` ne posait pas sa session (il échouait) ; réparés.
  `base_fidele.sh a_venir` bute encore sur `20261230160000` (table temporaire hors transaction) : nommer les migrations neuves.
- Limite connue : une bulle posée sur une étiquette cachée par une collerette « SAVE » est perdue en ~0,7 s (le « Malbec £8 » du bas, à 27 s).

### À faire ensuite
1. **Une session iPhone et une Android en `+132`, devant un rayon large**, puis `pull_ar_sessions.py --audit` : couleurs présentes,
   événements `rayon_large` et `bande`, producteurs lus, lignes OCR en hausse, `cache_local_taille` à 2500.
2. L'OCR embarqué tourne à 640 px sur le cadre entier : il ne lit presque rien sur un rayon large. Le passer sur la bande est la suite logique.
3. **Décisions en attente de Flavien** : dépôt en privé (coût des minutes macOS), ouverture du scan de rayon à d'autres testeurs,
   promotion externe (`promouvoir.yml`) et site officiel, petit backlog (`phone_dial_code.dart`, garde Vin Jaune, prénoms dans des
   logs, `taste_evidence_sheet.dart`).

---

## 4. Pièges & règles critiques à respecter

- **`app/l10n_catalogues/--stat.json`** : fichier non suivi parasite — **NE JAMAIS commiter**.
- **`ios.yml` (`xcode-27` saturé)** : 6 échecs d'affilée avec `The job was not acquired by Runner of type hosted`. Tant que l'échéance Apple SDK iOS 27 (**avril 2027**) n'est pas arrivée, lancer avec :
  `gh workflow run ios.yml -R flaviendaussy/chatmelier -f envoyer=true -f runner=macos-26` (repli `macos-15` disponible).
- **`android.yml`** : toujours passer `-f piste=internal -f statut=completed`.
- **`supabase-deploy.yml`** : **ne se déclenche pas sur push** — toujours lancer manuellement :
  `gh workflow run supabase-deploy.yml -R flaviendaussy/chatmelier -f dry_run=false -f migrations=true -f fonctions=`.
- **Tests garde-fous CI :**
  - `bandeaux_qui_se_ferment_test.dart` exige `persist: false` sur tout `SnackBar` contenant une `action:`.
  - `catalogue_es_test.dart` / `catalogue_it_test.dart` + `python3 tool/langues/convertir.py --essai` exigent les traductions ES/IT (tutoiement) de chaque `tr()` / `trSi()` / `Phrase()` ajoutée (`catalogue_{es,it}.g.dart` + `app/l10n_catalogues/{es,it}.json`).
  - `python3 tool/verifier_droits_des_tables.py` contrôle les **117 migrations**.
- **Gradle local vs CI :** le JDK 21 local fait échouer `./gradlew` sur `:file_picker` ; la CI Android utilise JDK 17 et passe au vert.
- **Conventions :**
  - `export PATH=~/snap/flutter/common/flutter/bin:$PATH`
  - Toujours passer `-R flaviendaussy/chatmelier` à `gh`.
  - Jamais `dart format` sur fichiers existants ; jamais deux commandes `flutter` en parallèle dans `app/`.
  - Toute modification de `wine_world/` ou `qualite_millesime.dart` exige `python3 tool/reference/compiler_ancre.py` + redéploiement de `scan-label,taches-ia`.
