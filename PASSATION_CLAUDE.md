# Passation Antigravity → Claude (23/12/2026)

Antigravity repasse la main à Claude Code. Ce fichier résume l'état exact déployé en production
(`1.30.0+107`), le **pilote témoin déjà prêt et validé dans l'arbre de travail (non commité)**,
les pièges techniques importants et la **feuille de route validée avec Flavien** (Chantiers 1 & 2).

À lire en complément :
- `CLAUDE.md` et `HANDOVER.md` (règles de fond, déploiement, sécurité).
- `CHANGELOG.md` (historique des versions).
- **Dépôt public** : zéro secret, zéro identifiant utilisateur, zéro donnée de production.

---

## 1. État exact au 23/12/2026

### Production : `1.30.0+107` (`56b0575`) déployé 5/5 au vert ✅

| Plateforme | État | Détails / Runs |
|---|---|---|
| **Git `origin/master`** | ✅ `56b0575` | `Version 1.30.0+107 : Carnet Terroir vérifié (362 AOC, 698 domaines) & Palais V4` |
| **Supabase (prod)** | ✅ Déployé (`#50798833134`) | Migration `20261224100000_palais_v4_famille_rose.sql` appliquée + `scan-label` & `taches-ia` à jour |
| **Web officiel** (`chatmelier.github.io`) | ✅ En ligne | Commit `780a56a` |
| **GitHub Pages** | ✅ En ligne (`#50798800498`) | `deploy.yml` vert |
| **Android Play Store (interne)** | ✅ Publié (`#50798838843`) | `1.30.0+107` |
| **iPhone TestFlight** | ✅ Publié (`#50810348382`) | Relancé après annulation file macOS (`#50798844444`) → **success** |

### Ce qui a été livré depuis l'ancienne passation (`680c219` → `56b0575`)
- **`1.28.0+104` & `1.28.1+105` (`8614faf`)** : Mode **Mon Atlas** (carte du monde à gratter cave/dégustés/les deux, granularités continent → domaine), thème léger Noël (flocons cristallins, badges fêtes dont Beaujolais Nouveau strict), notifications admins sur retours/bugs, correctif bouton retour console sur Android, audit global erreurs/warnings.
- **`1.29.0+106` (`3e064ca`)** : Enrichissement massif base apogées V2 (avec snapshot témoin), **import Vivino** multi-langues testé sur export réel, **partage d'un vin vers Wishlist** (fallback webapp + lien téléchargement si sans app), **Mon Atlas V2** + retours Lot 1.
- **`1.30.0+107` (`56b0575`)** :
  - **Carnet Terroir vérifié (vagues 1 à 6)** : **362 appellations** sourcées (`FichesAppellations`), **698 domaines vérifiés** embarqués (0 appel réseau, dont 100 % Bandol, 100 % Cassis, Ouest Var hors Bandol, Vallée du Rhône complète + grands domaines du monde), 6 coupes géologiques WebP, couche 2 paresseuse anti-hallucination (`taches-ia` action `fiche_domaine_culture` exigeant des sources réelles).
  - **Palais V4 (Vagues 1 à 3)** : profil **multi-modal** par famille (`red` / `white` / `rose` / `sparkling` / `sweet`) — permet d'aimer *à la fois* un vin très boisé et un vin sans bois sans les moyenner ; nouvelle famille `rose` en base (`20261224100000_palais_v4_famille_rose.sql`) ; scoring & probabilités calibrés.

---

## 2. Arbre de travail actuel (NON COMMITÉ — Pilote témoin Bandol 100 % vert)

Flavien a validé le résultat (« *C'est parfait mais tu continueras plus tard* »). **Rien n'est encore commité ni déployé** : tu peux soit commiter ce pilote à part, soit directement enchaîner le rollout des autres régions dessus.

### Ce qui a été bâti (architecture systémique + pilote Bandol & Environs)
1. **Remontée historique avant 1998 + chroniques météo/style interactives** :
   - `app/lib/features/cellar/domain/qualite_millesime.dart` : zone `'provence'` étendue jusqu'à **1970** (`1970–2024`) + méthode publique `QualiteMillesime.zoneEffectiveDe(...)`.
   - `app/lib/features/terroir/domain/chroniques_millesimes.dart` *(nouveau)* : modèle générique `ProfilClimatMillesime` (`solaire`, `canicule`, `equilibre`, `frais`, `pluvieux`, `contraste`), `ChroniqueMillesime`, `ChroniquesMillesimesResolver`.
   - `app/lib/features/terroir/domain/chroniques_millesimes_provence.dart` *(nouveau)* : **36 millésimes sourcés (1970–2024)** pour Bandol/Provence.
2. **Système générique Grandes Cuvées & Parcellaires (garde + culture + anti-homonymie)** :
   - `app/lib/features/cellar/domain/wine_world/wine_world_model.dart` : nouveaux champs `estCuvee` (`bool`) et `requisDomaine` (`List<String>`) sur `ReferenceVin`.
   - `app/lib/features/cellar/domain/wine_world/wine_world.dart` : une cuvée/parcellaire calibrée prime sur le domaine générique (via `nom` ou `cuvee_parcel`), tout en préservant **100 % l'invariant de monotonie** (`producteur` n'écrase jamais un match déjà trouvé par `nom`) et en restreignant `exclus` sur `producteur` au cas où `producteur` mentionne bien le domaine (sinon `'Domaine de La Bastide Blanche'` excluait `'Jean-Louis Chave'` à cause du mot `'blanche'`).
   - `app/lib/features/cellar/domain/wine_world/regions_france.dart` : 25+ domaines et parcellaires de Bandol & environs calibrés en garde et élevage.
   - `app/lib/features/terroir/domain/fiches_cuvees_resolver.dart` *(nouveau)* + `app/lib/features/terroir/domain/fiches_cuvees_bandol_provence.dart` *(nouveau)* : **23 parcellaires & grandes cuvées vérifiées** (Bandol, Cassis, Palette, Côtes de Provence, Alpilles).
   - `supabase/functions/{scan-label,taches-ia}/ancre_du_vin.js` : recompilés (**581 Ko, 27 sources**).
3. **UI Carnet Terroir** :
   - `app/lib/features/terroir/domain/fiche_terroir_models.dart` & `carnet_terroir_resolver.dart` : résolution de `chroniqueMillesimeVin`, `chroniquesMillesimes`, `cuveeVerifiee`.
   - `app/lib/features/terroir/presentation/carnet_terroir_sheet.dart` :
     - Onglet 3 « Le domaine » : carte dédiée **`CETTE CUVÉE · …`** (`Key('carnet-carte-cuvee-verifiee')`) au-dessus du domaine (0 appel réseau).
     - Onglet 4 « Grandes années » : badge climat + résumé météo automatique pour le millésime de la bouteille + **chaque pastille d'année est cliquable** (`Key('pilule-annee-$annee')` → déplie `Key('chronique-millesime-$annee')`).
4. **Cas témoin validé (avant/après)** : *Domaine de la Tour du Bon — Bandol Rouge Saint-Ferréol 2002* → résout `fr_cuvee_tour_du_bon_saint_ferreol` (même avec faute « Saint Féréol »), apogée calibrée **2006–2023** (`5–25 ans × 0,85` sur 2002), badge `Pluies de septembre`, pastilles cliquables jusqu'en **1970**, carte `CETTE CUVÉE · SAINT-FERRÉOL`.
5. **Traductions & tests (100 % verts au 21/12)** :
   - `app/l10n_catalogues/{es,it}.json` et `app/lib/shared/langues/catalogue_{es,it}.g.dart` : **11 098 / 11 098** chaînes (`+201` nouvelles chaînes traduites, 0 manquante).
   - `app/test/features/terroir/carnet_terroir_test.dart` (`15/15`) + `app/test/features/wine_world_invariants_test.dart` (nouvel invariant anti-homonymie `requisDomaine` inclus) + `catalogue_es_test` + `catalogue_it_test` + `ancre_du_vin_js_test` + `jeu_de_verite_test` + `aging_reference_test` + `elevage_test` : **tous verts**.
   - `flutter analyze --no-pub lib/features/terroir/ lib/features/cellar/domain/ test/features/terroir/ test/features/wine_world_invariants_test.dart` : **0 issue**.

---

## 3. Feuille de route validée avec Flavien (à faire ensuite)

### Chantier 1 — Étendre le pilote Bandol à toutes les grandes régions du monde
En suivant exactement la même architecture (règle **zéro bullshit** : uniquement des données vérifiées/sourcées) :
1. **Millésimes historiques pré-1998** dans `qualite_millesime.dart` :
   - **1945–2024** là où la garde a un sens réel : Bordeaux (rive gauche / droite / Sauternes), Bourgogne (rouge & blanc), Champagne, Porto Vintage, Piémont (Barolo/Barbaresco), Toscane (Brunello).
   - **1970–2024** : Rhône Nord & Sud, Loire (Chenin / Cabernet Franc), Alsace, Jura, Rioja / Ribera del Duero, Mosel / Rheingau, Napa / Barossa.
2. **Chroniques météo/style sourcées** (`chroniques_millesimes_<zone>.dart`) raccordées dans `ChroniquesMillesimesResolver` (pluie, canicule, gel, millésime frais/tendu, solaire, classique…).
3. **Grandes cuvées & parcellaires phares** (calibrage `WineWorld` + fiches `FichesCuveesResolver`) : ex. Guigal *La-La's*, Jamet *Côte Brune*, Rayas / Pignan, Bonneau *Célestins*, Trimbach *Clos Sainte Hune*, Krug *Clos du Mesnil*, Giacomo Conterno *Monfortino*, Vega Sicilia *Unico*, López de Heredia *Viña Tondonia Gran Reserva*, etc.
4. Recompiler `ancre_du_vin.js`, traduire ES/IT, passer tous les tests, puis **commit + push + release** (quand Flavien le demande).

### Chantier 2 — « Vos prochaines découvertes » (Passeport Sommelier) + Wishlist étendue
Validé avec Flavien (spécification complète dans le brief de la conversation) :
1. **Moteur 100 % local / déterministe (0 coût IA)** exploitant **Palais V4 multi-modal** + **362 appellations** + **698 domaines vérifiés** dans 35+ pays :
   - Table de profils sensoriels vérifiés par appellation/région (`profils_sensoriels_appellations.dart`).
   - Scoring contre les **clusters réels** du `PalateProfile` (par famille : rouge/blanc/rosé/bulles/doux) → si l'utilisateur aime à la fois les blancs vifs sans bois *et* les blancs riches boisés, proposer les **deux pistes séparément**.
   - **Ponts gustatifs concrets ancrés sur les vrais vins aimés par l'utilisateur** : ex. *« Dão DOC (Portugal) — Proche de vos Bandols rouges (ex. Domaine de la Tour du Bon) et de vos Syrahs du Rhône Nord : fraîcheur d'altitude, tanins fins mais structurés, fruit noir épicé sans bois dominant. Domaines vérifiés à guetter : Quinta dos Roques, Niepoort… »*.
   - Priorité aux appellations **pas encore goûtées / pas encore grattées dans Mon Atlas**.
   - Garde-fou d'honnêteté : pas de faux pourcentage si < 3 vins notés dans une couleur.
2. **Expérience utilisateur** :
   - Section/onglet **« À découvrir » dans le Profil Palais** : sélecteur de **pays** (idéal en voyage : ex. Portugal, Italie, Espagne, Grèce, Autriche…), filtre couleur, curseur **Valeur sûre vs Pas de côté**.
   - **Mode « Mémo Voyage » hors-ligne par pays** : 3–5 appellations à viser + cépages locaux à reconnaître sur une carte de resto + domaines vérifiés.
   - **Passerelle depuis « Mon Atlas »** : toucher un pays/région encore vierge propose les 2–3 meilleures appellations locales pour son palais.
3. **Wishlist étendue aux Appellations & Domaines** (idée validée par Flavien) :
   - 3 types d'entrées dans la Wishlist (`kind: 'wine' | 'domain' | 'appellation'`, avec `terroir_id` / `domain_id` optionnels), filtrables par puces (*Tous · Vins · Domaines · Appellations* + pays).
   - Ajout 1-clic depuis *À découvrir*, *Carnet Terroir* et *Mon Atlas*.
   - **Synergie scan bouteille & carte de restaurant** : si un vin scanné correspond à un **domaine** ou une **appellation** de la Wishlist, badge immédiat **« Sur votre Wishlist ! »** (même sans avoir noté cette cuvée exacte), puis proposition de cocher comme goûté après dégustation / mise en cave.
   - Compatible avec le partage Wishlist entre amis.

---

## 4. Règles & commandes essentielles à garder en tête

- **`wine_world/` et `qualite_millesime.dart` doivent rester 100 % Dart pur** (zéro import Flutter/UI) pour que `python3 tool/reference/compiler_ancre.py` compile `ancre_du_vin.js` dans `supabase/functions/{scan-label,taches-ia}/`.
- **Règle zéro bullshit** : jamais de donnée inventée (millésime, domaine, cépage, élevage, règle AOC). Si une info n'est pas sourcée, laisser `null` / omettre.
- **Traductions ES & IT** :
  ```bash
  python3 tool/langues/extraire.py es && python3 tool/langues/extraire.py it
  # remplir app/l10n_catalogues/{es,it}.json (en italien : toujours "cantina"/"tenuta", JAMAIS "bodega" !)
  python3 tool/langues/generer.py es && python3 tool/langues/generer.py it
  ```
- **Vérification rapide après modif Terroir / WineWorld** :
  ```bash
  python3 tool/reference/compiler_ancre.py
  cd app && flutter test --no-pub \
    test/features/terroir/carnet_terroir_test.dart \
    test/features/wine_world_invariants_test.dart \
    test/shared/catalogue_es_test.dart \
    test/shared/catalogue_it_test.dart \
    test/outils/ancre_du_vin_js_test.dart \
    test/features/cellar/ancre_du_vin_test.dart \
    test/features/cellar/jeu_de_verite_test.dart
  ```
- **Note pour le déploiement futur** : ne pas oublier que `scan-label` et `taches-ia` doivent être redéployées dès que `ancre_du_vin.js` change, et vérifier le versioning (`VERSIONING_AND_RELEASE_RULES.md`) avant toute release.
