# Journal des Modifications (CHANGELOG) — Chatmelier

Toutes les modifications notables apportées au projet Chatmelier sont consignées dans ce document selon la norme [SemVer](https://semver.org/lang/fr/) et les directives de `VERSIONING_AND_RELEASE_RULES.md`.

## [v1.44.0+138] — 2027-01-01 — Loupe AR : les premiers noms bien plus tôt

### 🍷 Ce qui change pour vous
- **Les premiers noms arrivent bien plus tôt** (essais privés) : certains téléphones mettaient vingt à trente secondes à lire une photo. La Loupe y jette maintenant un premier coup d'œil, et ne relit de près que ce qui manque.
- **Une bulle sans attendre l'IA** : quand le magasin imprime le nom du vin sur l'étiquette de prix (« Nero d'Avola Sicilia »), la Loupe le montre tout de suite, avec son prix et son goût habituel, même sans réseau. L'IA ajoute ensuite la maison.
- **Les magasins qui accrochent leurs prix au-dessus des bouteilles** : la Loupe le comprend d'après les noms, et ne donne plus à un vin le prix de celui d'en dessous. Une seule grande étiquette pour toute une rangée, un prix sans « £ » ni « € » : elle les lit aussi.
- **Les vins sans maison** (« Primitivo Puglia », « Merlot Chile ») ont leur bulle : ils étaient refusés.
- **Bien moins d'erreurs dans ces magasins-là** : un nom écrit gros sur l'étiquette de prix, un bandeau « Red Wine », un panneau accroché au mur ou un prix coupé par le bord de la photo ne donnent plus de fausse bouteille ni de faux prix. Le petit prix au litre ne passe plus pour le prix.
- **Des bouteilles jamais lues** : celles dont la Loupe ne voyait qu'un mot restaient sans bulle, quel que soit le nombre de photos. Elle les relit maintenant de près.
- **Plus d'année impossible** : « 202 » ou un millésime de l'an prochain ne s'affichent plus, et « Spicy » n'est plus pris pour un producteur.

### 🔧 Sous le capot
- **D'où ça vient** : deux vraies séances dans un supermarché. Lire une photo de près demandait douze morceaux, et chacun coûte 1,2 à 2 secondes à un Pixel 7, quoi qu'il contienne. Ouvrir la photo, lui, ne coûte presque rien.
- **Un morceau à la fois sur Android** (`unMorceauALaFois`) : ML Kit n'en lit qu'un, même si on lui en donne deux, et le second retenait la photo suivante. Seul le premier coup d'œil part d'avance ; de près, ses étiquettes entières s'affichent dès sa première moitié.
- **Le premier coup d'œil** (`PhotoRayonAr.survol`, `_Lecture`) : deux morceaux à moitié de la finesse. Si une bouteille fait au moins 170 points de large, il suffit, et trois morceaux au plus sont relus, là où il manque le plus de prix et de noms ; une nouvelle photo les annule. De loin, tout est relu comme avant, et la photo suivante saute ce premier coup d'œil. Un mot coupé par le bord d'un morceau relu ne remplace pas le mot entier. Android et iPhone (`lireTuile`, `echelle`).
- **Que relire de près** (`_aRelire`) : aussi les mots seuls, qu'aucune étiquette n'explique ; plus les vins déjà nommés avec leur prix, et deux fois au plus ceux qui n'en ont pas.
- **Le rangement des prix accrochés au-dessus** (`AgencementRayon`) : le nom peut faire jusqu'aux deux tiers de la hauteur du prix (mesuré : 0,62 au plus) ; panneaux au mur (`_Etagere.auMur`) ; bandeaux mal lus (« Red WVine ») ; voisines lues de travers réunies par leur allure (`ressembleALOeil`) ; une bulle reste sur le mot lu.
- **Un prix** (`PrixDuRail`, `_moitieDePrix`) : un « £ » écrit petit ne passe plus devant un grand prix nu, et « 7.99 » au bord de la photo n'est plus cru s'il peut être la fin de « 27.99 ».
- **Le nom imprimé par le magasin** (`NomDuRail`) : sans le pays, la contenance, le goût ni les prix ; un mot inconnu doit aussi être sur la bouteille. Une telle bulle est provisoire.
- **Le sens des prix** (`SensDesPrix`) : les noms écrits des deux côtés le disent, et les photos suivantes s'en souviennent jusqu'au changement de rayon. Une étiquette pour toute une rangée n'est donnée qu'aux bouteilles qui portent son nom.
- **Un vin sans maison se montre mais ne se retient pas** (`EmpreinteEtiquette.estNomme`) : « Merlot USA » en mémoire passerait ailleurs pour un autre.
- **Quand le texte ne nomme presque personne** (moins d'une étiquette sur quatre, après dix), les suivantes partent directement en images.
- **« Rec »** dit ce que coûte chaque morceau à ce téléphone (`mesures`).
- **Essais** : trente-cinq de plus. Le singe connaît le premier coup d'œil (`SURVOL=20`) et les prix accrochés au-dessus (`LARGES=1`), vérifie les prix, et peut ne faire que ranger (`RANGER=1`, 200 rayons en dix secondes). Sur ce genre de rayon, il est passé de 47 bulles mal placées et 21 prix faux sur 120 rayons à quelques-unes.

## [v1.43.0+137] — 2027-01-01 — Loupe AR : lire en marchant, et des prix auxquels se fier

### 🍷 Ce qui change pour vous
- **La Loupe lit pendant que vous avancez** (essais privés) : plus besoin de s'arrêter devant chaque étagère. Elle photographie quand votre main ralentit, assez vite pour que la photo soit nette. Si vous allez trop vite, elle vous le dit.
- **Bien moins de doublons** : cinq fois moins sur de vraies photos. Une rangée dont une bouteille se lit mal n'a qu'une bulle. Deux maisons de la même appellation ne se confondent plus, et un vin présent à deux endroits du rayon a ses deux bulles.
- **Plus de nom emprunté à la bouteille d'à côté** : au bord de l'écran, un vin hors champ pouvait prendre la bulle de son voisin.
- **Des prix auxquels se fier** : sur une étiquette électronique, les pence sont minuscules. Quand ils ne sont pas sûrs, la bulle dit « ~£14 » ; un tel prix ne sert à aucune comparaison et n'entre pas dans la mémoire commune des prix. Un vin dont l'étiquette de prix ne se lit pas reste sans prix : il ne prend plus celui du voisin.
- **Des bulles qui restent** : celles du bord de la photo s'effaçaient à tort. Une étiquette restée illisible a une seconde chance.
- **Chez vous ou chez un caviste**, devant quelques bouteilles toutes différentes, la Loupe ne les croit plus un tiers trop étroites : elle cadre mieux leurs étiquettes.
- **Les deux étagères à l'écran ont leurs noms** : celle du bas n'avait que des points, ses noms disparaissaient derrière les boutons.
- **« Figer » montre sa photo tout de suite**, et lui laisse le temps d'être lue : elle pouvait s'ouvrir sans une seule bulle. Vous pouvez baisser le bras.

### 🔧 Sous le capot
- **D'où ça vient** : les essais de la 1.42.0 se faisaient sur un faux rayon trop propre. Rejouée sur de vraies photos et une vraie vidéo de rayon, elle ne prenait qu'une photo en vingt secondes de marche, et voyait presque chaque vin deux fois.
- **La pose courte** (`PoseCourte`, `PoseCourte.kt`) : laissé à lui-même, le téléphone pose un centième de seconde, et la main qui glisse efface les petites lignes. La première photo dit la lumière du rayon ; les suivantes posent jusqu'à 1/600 s, à la même clarté. L'appareil reprend la main si ses photos n'en tiennent pas compte, si l'image reste sombre ou si la lumière clignote (`Clignotement`). Quand la caméra se ferme, CameraX met le réglage de côté, et le lui rend quand elle rouvre : `PoseCourte.kt` l'efface donc aussi à la réouverture, pour que les autres écrans photo n'en héritent pas. Sur iPhone, l'exposition automatique se limite elle-même (`packages/camera_avfoundation`, trois retouches, voir son `README`).
- **Photographier en marchant** (`TrackerArRayon`, `EtatSuiviAr.enPassant`) : la vitesse lisible se déduit de la pose (2,5 points de flou au plus). Une photo prise en marchant est refaite quand la main se pose.
- **Ranger le rayon** (`AgencementRayon`, réécrit) : les étiquettes de prix disent où passent les étagères, la distance entre deux bouteilles identiques donne la largeur des colonnes, et toutes les bouteilles d'une étagère reçoivent leur prix d'un coup, dans l'ordre. Fiches de dégustation, écriteaux, antivols et collerettes ne sont plus pris pour des vins. Le rangement se fait à part, sans à-coup pour les bulles.
- **Lire un prix** (`prix_de_rail.dart`) : « E2860 », « E28 » ou « £28.60 » sont le même prix ; `BouteilleEnRayon.prixApproche` dit quand les pence sont un doute.
- **Une bulle ne disparaît plus à tort** : une photo montre un tiers de plus que le viseur, et une étiquette lue dans cette marge se comparait à du vide (`CarteRayon._motifDe`). Là où une étiquette a été lue, un fond uni ne suffit plus à conclure qu'il n'y a rien.
- **Même vin ou pas** : il faut un nom propre en commun (`MotsDuVin.memeMaison`), et la même rangée (`IdentiteBouteilleAr.memeRangee`).
- **L'IA** : quatre demandes à la fois, dont deux planches au plus ; une planche lente ne retient plus les textes. Une planche montre l'étiquette entière, même quand le téléphone n'en a lu qu'un bout, et perd un cinquième de sa surface : du blanc de moins (`PlancheEtiquettes`, `EtiquetteVue.aMontrer`).
- **Ce que des gestes au hasard ont trouvé** (un millier de rayons inventés, avec coupures de réseau, photos ratées et lettres mal lues) :
  - la boîte d'une bouteille hors de l'écran était ramenée dedans, et prenait la bulle de sa voisine (`TrackerArRayon._poser`) ;
  - une rangée coupée en deux par une bouteille mal lue se réunit, jamais par-dessus un autre vin (`_reunirLesRangees`) ;
  - l'échelle du rayon, sans deux bouteilles pareilles pour la donner, vient de l'écart entre étiquettes voisines (`AgencementRayon._pasDesEtiquettes`) ;
  - une étiquette ou une réponse imprévue n'efface plus les autres bulles de la photo ;
  - « Figer » plantait quand les deux photos en route étaient ratées ;
  - deux photos ratées de suite condamnaient la Loupe à lire le viseur jusqu'à sa fermeture : elle retente maintenant une vraie photo.
- **L'étagère du bas** : une étiquette flottante se cachait dès que le milieu de sa bouteille passait sous les boutons. Elle reste maintenant tant qu'il en dépasse de quoi la porter, entre le bandeau et les boutons (`LoupeArRayonOverlay._aSonEtiquette`). Et dans une rangée, la bouteille en plein écran passe avant celle qui touche le bord (`AgencementRayon._laMeilleure`).
- **« Rec »** garde aussi les photos abandonnées, la pose et la vitesse de la main. Figer ou quitter la Loupe ne jette plus l'enregistrement en cours. L'archive tient toujours sous les 50 Mo que le serveur accepte, et ses photos couvrent toute la marche. Elle part une fois la Loupe quittée (`EnvoiSeancesAr`), pour ne pas lui prendre le réseau ; sans réseau, elle attend la fois d'après.
- **Le conseil d'allumer la torche** ne sort plus en pleine lumière : une image plate ou floue suffisait à le déclencher.
- **Essais** : deux essais d'apogée avaient des années écrites en dur et ne passaient plus depuis le 1er janvier ; ceux du lecteur ne dépendent plus de la vitesse de l'ordinateur.

## [v1.42.0+136] — 2026-12-31 — Loupe AR : la photo lit, la carte tient, le direct montre

### 🍷 Ce qui change pour vous
- **La Loupe AR prend de vraies photos** (essais privés) : pendant que vous parcourez le rayon, le téléphone photographie en haute définition, sans quitter le direct. Les étiquettes se lisent enfin ; les bulles arrivent derrière vous pendant que vous avancez.
- **Chaque bulle est sur sa bouteille, avec son prix** : l'étiquette flottante surplombe le vin qu'elle décrit, jamais le voisin. Le prix vient de l'étiquette de rail placée dessous.
- **Plus de « Malbec » tout court** : un vin dont on ne sait lire que le cépage n'est pas affiché comme une réponse. Un petit cercle dit « à regarder de plus près ».
- **« Figer »** montre la vraie photo, nette, avec tous les vins déjà lus.
- **Les fiches, le duel et le rayon gardent l'image du vin** prise sur le rayon.

### 🔧 Sous le capot
- **Le principe** : une photo de 12 Mpx donne 22 points à un nom d'étiquette, la vidéo 4 à 10, et le lecteur de texte en demande 16. `LecteurRayonAr` prend une photo quand la main se pose (`AppareilPhotoRayon`), la situe sur la carte (`CarteRayon.situer`), la lit par morceaux sur le téléphone (`LecteurDeTuiles`, natif), range le texte en étiquettes, prix et rangées (`AgencementRayon`), reconnaît ce qu'il connaît déjà, puis demande le reste à l'IA : en texte d'abord, en planche d'étiquettes découpées ensuite. Une photo coûte 2 à 4 appels, tous dans des modes que le serveur connaît déjà : rien à déployer.
- **Android** : photo, flux et aperçu ensemble (`CameraAndroidRayon`), sans son ni arrêt de l'image. **iPhone** : une copie corrigée de `camera_avfoundation` (`app/packages/`), photo à la plus grande taille, sans son ; si le son ne peut pas être coupé, on garde l'image du viseur. Hors de la Loupe, rien ne change.
- **La carte ne se trompe plus de bouteille.** Devant des bouteilles identiques, une photo, un trou dans les images ou un retour pouvaient se caler une bouteille à côté. Toutes les places possibles sont maintenant essayées, et la carte se tait quand deux se valent. Au banc, sur deux vraies visites : 98,7 % et 97,9 % de bulles justes, aucune fausse ; 98,9 % et 97,4 % en coupant l'image 1,5 seconde après chaque photo.
- **Téléphone lent** : le lecteur de texte est chargé dès l'ouverture de la Loupe (`prechauffer`) ; sans la moindre étiquette au bout de 4 secondes, l'IA lit la photo à sa place. Un prix au symbole mal lu prend la devise du rayon.
- **Identités** : un nom sans producteur n'est jamais montré comme une identité (`IdentiteBouteilleAr.estFiable`). Au banc de précision, 20 noms faux sur 34 étiquettes avant, 0 après.
- **Étiquettes flottantes** (`BullesDuRayon`) : chacune se mesure puis se pose au-dessus de sa bouteille, et y reste ; elles ne clignotent plus quand l'ordre des vins change ou que la main tremble au bord de l'écran. Une bouteille cachée sous le bandeau garde sa pastille, sans étiquette.
- **« Rec » enregistre de quoi tout rejouer** (format 4) : photos, étapes de lecture, planches envoyées, accéléromètre, retard de l'image.
- **Un faux rayon pour l'émulateur** (`tool/ar_bench/emulateur/`) : toute la chaîne s'essaie sans magasin, sans compte et sans appel payant.
- Retirés : `banque_images_cles_ar.dart` et `suiveur_boites_bouteilles_ar.dart`, que la carte remplace, et l'ancienne lecture de la Loupe.
- **Jamais encore essayé sur un vrai téléphone** ; l'iPhone n'est vérifié que par la compilation.

## [v1.41.0+135] — 2026-12-31 — Déguster à plusieurs, le Carnet Terroir à portée de main

### 🍷 Ce qui change pour vous
- **Déguster à plusieurs** (« Ce soir » → « À plusieurs », ou en haut de la cave) : choisissez jusqu'à huit de vos bouteilles, vos amis scannent le code, chacun note sur son téléphone, sans compte. Personne ne voit les notes des autres. Vous les révélez à la fin : le vin qui met tout le monde d'accord, celui qui divise, le préféré de chacun. Vos bouteilles se sortent de la cave depuis cet écran, avec votre note et vos convives. Si le réseau coupe ou si l'app se ferme en route, vous reprenez où vous en étiez.
- **Le Carnet Terroir se montre** : un vrai fait sur le vin (son millésime, son domaine, l'histoire du lieu) s'affiche dans un cadre doré sur la fiche d'une bouteille, un vin scanné, un vin de la carte et une dégustation. Un toucher ouvre le Carnet au bon endroit.
- **« Lequel avez-vous préféré ? »** : après une dégustation, l'app demande parfois de choisir entre deux vins notés presque pareil. Un geste, facultatif, et seulement si la réponse précise votre palais.
- **Le bilan d'une dégustation reconnaît les vins étrangers** : un Malbec d'Argentine ou un Riesling de Moselle n'y est plus jugé comme un vin français.
- **La même note à table que sur la carte** : à plusieurs, l'app estimait vos goûts à part, et presque tous les vins se valaient. Elle reprend maintenant la note que votre propre palais donne à chaque vin.
- **Noter un vin : un curseur, une note sur 10**, au demi-point. Le même partout, aussi pour vos amis sans l'app ; plus de visages ni de pouces. Tant que vous n'y avez pas touché, il dit « — / 10 » : l'app demande la note au lieu d'enregistrer un 7 à votre place.
- **Changer une note corrige la dégustation** : au comptoir et à table, le vin entrait une deuxième fois au journal.
- **La note donnée en sortant une bouteille vous suit** dans le questionnaire : plus besoin de la redonner.

### 🔧 Sous le capot
- **Loupe AR (essais privés) : le suivi est refait sur une carte du rayon.** Chaque image de la caméra se cale directement sur les
  images clés déjà vues (`CarteRayon`, `recalage_ar.dart`), jamais sur la seule image précédente : l'erreur ne s'additionne plus, et
  revenir sur ses pas retrouve la même bouteille. Une bulle est posée une fois, par son étiquette. Au banc, sur deux vraies visites en
  magasin : 98,7 % et 97,9 % de bulles justes, aucun fantôme. **Jamais encore essayé sur un téléphone.** La lecture des étiquettes ne
  change pas dans cette version.
- Loupe AR : les bulles suivent l'aperçu à chaque image de l'écran (`avanceAffichage`), le gyroscope est lu à l'heure du capteur
  (`HorlogeCapteur`), et le suivi perdu éteint les bulles au lieu de désigner la mauvaise bouteille. Une bulle posée sur une zone vide
  est retirée après 2,5 s. Les règles « même vin ou pas » sont à part (`IdentiteBouteilleAr`).
- `banc_ar_verite_test.dart` : la tenue des bulles face à une vérité relevée à part. Les enregistrements restent hors du dépôt.
- `GuestProfile.accords` : chaque convive qui a l'app emporte à table la note V3 de chaque vin de la carte, sous une clé de six caractères (la table se relit toutes les six secondes). Une version d'avant l'ignore ; un invité sans compte reste estimé comme avant.
- Dégustation à plusieurs : le comptoir (`ComptoirScreen`) avec `ScannedMenu.notesCachees`, et `GuestProfile.revele` porté par la place de l'hôte. Aucune migration. `DegustationEnCours` garde la table de l'hôte sur son téléphone (quatre heures), lui seul pouvant révéler ; `/checkout?retour=1` y revient au lieu de finir à l'accueil ; une note partie pendant une coupure repart au sondage suivant. La page des invités (`web/table/table.js`) suit la même règle ; une page d'avant montrerait les notes tout de suite.
- Labo Rayon (essais privés) : un rayon photographié sans réseau se lit tout seul quand la connexion revient. `RepriseRayon` : un rayon à la fois, une passe par minute, trois essais, moins de quatre heures ; jamais en même temps que « Analyser ».
- `NoteSurDix` et `surDix` (`shared/widgets/note_sur_dix.dart`) ; `curseurDeNote` fait pareil dans `web/table/table.js`. `note_sur_dix_test.dart` refuse un visage ou un pouce ailleurs. `TastingQuestionnaireResult` n'en porte plus ; la clé `emoji_impression` s'écrit encore, déduite de la note, pour les versions d'avant.
- `DegustationRapide.renoter` et `NoteDonnee` (la note et sa ligne de journal) : renoter corrige au lieu d'ajouter.
- Retirés : `match_confirm_screen.dart` et `consumption_review_screen.dart`, deux écrans d'essai que rien n'ouvrait.
- `QuestionDePreference` : douze vins notés au plus dans la couleur, un point d'écart au plus, moins de soixante jours, deux vins vraiment différents ; jamais deux fois la même paire.
- Les rayons en attente, les rayons récents et les paires demandées s'effacent avec le compte ; les photos qu'aucun lot ne réclame aussi.

## [v1.40.0+134] — 2026-12-31 — Scanner sans réseau, corriger une couleur, « À découvrir » sans attente

### 🍷 Ce qui change pour vous
- **Scanner sans réseau** : une étiquette photographiée en cave sans connexion est gardée sur le téléphone, puis lue dès que le réseau revient (« Réseau revenu : Morgon 2021 », avec « Voir »). Vous pouvez photographier les bouteilles à la suite : elles vous attendent sur l'écran du scan, dans « Étiquettes gardées ».
- **Corriger la couleur d'un vin** depuis une dégustation : menu ⋮, « Corriger la couleur ». La fiche, l'apogée et vos goûts suivent.
- **Un vin repéré s'ouvre** : toucher un vin de la liste d'envies ouvre sa fiche.
- **« À découvrir » s'ouvre tout de suite** dans les courbes de goût, et changer de pays ou de couleur ne fait plus attendre.
- **Journal** : la bulle du sommelier ne cache plus « Noter un vin ».
- **Sur le web** : une page restée ouverte propose de se recharger quand une nouvelle version est en ligne.

### 🔧 Sous le capot
- **Une coupure de réseau n'est plus prise pour une panne** : sans réponse, la bibliothèque Supabase rend un « HTTP 0 » (`FunctionsFetchException`) que `FonctionsIa` classait en erreur du serveur. L'écran conseillait alors de reprendre une photo « trop sombre ». Vaut aussi pour les cartes et le rayon.
- `EtiquettesEnAttente` : 30 photos au plus, une passe de lecture par minute, trois refus du serveur au plus, rangement par compte ; une étiquette qui ne dit pas sa couleur attend votre réponse au lieu d'être devinée. Rien n'est gardé dans un navigateur.
- `CorrectionDeCouleur` : la bouteille, le vecteur du vin et le palais sont recalculés comme si la bonne couleur avait été connue.
- `DecouverteTerroirsService` : les domaines ne se cherchent que pour les terroirs affichés, mêmes résultats sur huit filtres (en débogage, première ouverture de 8,0 à 1,6 s ; filtres de 0,5–7 s à 0,05–0,17 s). Banc : `test/_bench/banc_onglets_du_palais_test.dart`.

## [v1.39.1+133] — 2026-12-30 — Loupe AR : plus de plafond de scans par session (Labo Rayon)

### 🍷 Ce qui change pour vous
- **Le dab du Chatmelier salue votre dégustation, plus la note du vin** : il sort quand votre acuité sensorielle atteint 100 % (nez et bouche sans une faute), que le vin vous ait plu ou non. Un 10/10 ne le déclenche plus nulle part.

### 🔧 Essais privés (Labo Rayon) — rien ne change pour les autres écrans
- **Plus de plafond de 12 scans par session**, le temps des essais (`TrackerArRayon.maxZonesParSession`, `null` par défaut). La limite du serveur reste.
- **Jamais deux fois la même photo** : sur un rayon large, l'app choisit les deux étagères les moins lues, compte aussi les bouteilles des bords, et ne repart que si au moins 3 bouteilles et un quart de la paire restent à lire.
- **Après une lecture par texte incomplète, le scan suivant est une photo** : une étiquette relue en boucle ne relance plus de requêtes.
- **Un testeur peut être dispensé des limites du jour** sans devenir administrateur : accès anticipé « Sans limite par jour » dans la console (`sans_limite`, migration `20261230210000_testeurs_sans_limite.sql`).
- **Banc de rejeu** : chaque photo est replacée à l'instant où elle a été prise, et non à son envoi (0,1 à 1,3 s plus tard). L'écart avec les bulles du téléphone passe de 6,9 à 0,14 % de l'écran sur l'iPhone. Les déclenchements sont aussi simulés (`nb_scans_simules`).

## [v1.39.1+132] — 2026-12-30 — Loupe AR : les photos de l'iPhone en couleur, et un rayon large enfin lisible (Labo Rayon)

### 🔧 Essais privés (Labo Rayon) — rien ne change pour les autres écrans
- **iPhone : les photos partaient en noir et blanc.** iOS livre la couleur en deux plans, le code en attendait trois. La couleur du vin et l'empreinte des étiquettes reviennent (`TrameCameraBrute.depuisPlans`, plage vidéo BT.709).
- **Rayon large : deux étagères à la fois, à 1080 px** au lieu de quatre étagères à 800 px (au moins 14 petites bouteilles sur 3 étagères). Les étagères voisines partent au scan suivant ; seule la bande envoyée compte comme lue. Après un scan vide, le cadre entier part en 1280 px.
- **Réduction d'image par moyenne** et non plus un point sur deux : les petites lettres restent lisibles et les photos pèsent environ 25 % de moins à taille égale.
- **Un nom générique (« Malbec », « Rioja ») ne se regroupe plus que sur sa rangée et à prix égal** : trois étagères de Malbec font trois bulles.
- **Une bulle dont l'étiquette est encore à l'écran ne disparaît plus** parce que l'IA ne l'a pas recitée, ni parce qu'elle touche le bord ; une étiquette « perdue » est cherchée plus loin avant d'être effacée.
- **Démarrage plus rapide** : 0,8 s au lieu de 2,2 s après un premier scan vide ; une collerette « SAVE 20% » ne part plus à l'IA.
- **Banc de rejeu** : l'heure de la session remplace l'heure réelle (la gigue n'était pas mesurée après le premier scan), régressions affichées par session, nouvelles mesures (`dup_rangee_rate`, `ancres_calees_pct`, `re_scan_fiable_median_pct`, évictions par raison).

## [v1.38.0+116] — 2026-12-27 — Ouverture instantanée « Déboucher », chameau détective en consultation et AR anti-dérive

### 🍷 Ce qui change pour vous
- **Ouverture instantanée de « Déboucher » même sans réseau** : vos bouteilles et vos amis s'affichent immédiatement depuis le cache local, puis se rafraîchissent en silence en arrière-plan (fin de l'attente de 8 s en cave).
- **Chameau détective en mode « Consulter » et « Déguster »** : l'animation emblématique du sommelier vous accompagne désormais aussi pendant la lecture d'une étiquette hors ajout en cave.

### 🔧 Sous le capot & essais privés (Labo Rayon)
- **Streaming SSE temps réel dans `scan-menu`** : padding initial de 2 Ko, `Cache-Control: no-cache, no-transform` et `X-Accel-Buffering: no` pour casser le tampon Cloudflare/Envoy (1re bulle AR livrée dès ~1,2–2 s au lieu de 4–15 s groupées).
- **Tracker AR anti-dérive** (`tracker_ar_rayon.dart`) : compteur `echecsTemplate` avec éviction automatique des ancres obsolètes (`≥ 6` vérifications infructueuses), balayage des anciennes ancres recouvertes par un nouveau scan IA, déduplication floue (`Menuda` ↔ `Menude`), bornage strict de la taille des boîtes, du FOV (`[0.55..1.15]`) et de l'échelle radiale (résistant aux carrelages répétitifs).
- **Panorama horizontal assemblé en mode Balayage** (`rayon_augmente_screen.dart`) : les sections multi-photos sont assemblées côte à côte dans un ruban navigable au doigt et zoomable d'un seul geste (`_VuePanoramaAssemblee`).
- **Cache amis instantané** (`FriendsRepository.getCachedFriends()` + hydratation `Bottle.toJson()` dans `CheckoutScreen`).

## [v1.37.0+115] — 2026-12-27 — Scan en rafale, groupes de convives enregistrés, ponts Atlas ↔ Terroir et finitions

### 🍷 Ce qui change pour vous
- **Scan en rafale pour la cave (`/scan/rafale`)** : photographiez jusqu'à 10 bouteilles d'affilée (caméra ou sélection multiple depuis la galerie), modifiez les fiches reconnues et ajoutez-les toutes en lot dans votre cave.
- **Groupes de convives enregistrés** : mémorisez vos tablées habituelles (`GroupesConvives`) pour les réutiliser en un geste dans *Choisir ensemble* (cave) et *Consensus table* (restaurant).
- **Ponts directs Mon Atlas ↔ Carnet Terroir & Fiches domaines** : ouvrez le Carnet Terroir d'une région ou appellation explorée ou à découvrir, consultez la fiche d'un domaine et ajoutez-le en liste d'envies depuis la carte.
- **Finitions & correctifs** : indicatif téléphonique GPS européen affiné, libellé `NM · 2026` sans doubles parenthèses, et libellés du profil gustatif traduits.

### 🔧 Sous le capot & essais privés
- **Confidentialité des journaux** : suppression des prénoms dans les journaux techniques (`gift_exit_sheet`, `tasting_questionnaire_sheet`, `taste_profile_service`, `friends_repository`).
- **Labo Rayon (AR & Photo)** : intégration des groupes de convives enregistrés, et duel 2 bouteilles affiché sur les courbes de goût (`CourbesDeGout`) en cohérence avec le reste de l'app (retour du 26/12).
- **Correctif serveur `scan-label`** : correction de `apogeeSpiritueuxOuOxydatif` dans `verifierFicheDomainePourCatalogue` (débloquage de l'enrichissement Lot C du catalogue).
- **Correctifs de garde CI** : repli `REGLAGE_PAR_DEFAUT.modele` dans `supabase/functions/scan-menu/index.ts` (garde V2.3 · K8) et traductions EN/ES/IT complètes pour Salta & Patagonie (`terroir_geo_data_en.dart`, `0 à traduire`).

## [v1.36.0+114] — 2026-12-27 — Accords 3 042 plats unifiés (cave & resto), correctifs Atlas et Labo Rayon V6–V11

### 🍷 Ce qui change pour vous
- **Accords mets-vins enrichis partout (cave & restaurant)** : plus de 3 000 plats, fromages et cuisines du monde sont désormais reconnus instantanément dans la recherche d'accords de votre cave et à table au restaurant, avec autocomplétion et analyse intelligente pour les plats inédits.
- **Mon Atlas affiné** : affichage plus net des zones explorées et meilleure reconnaissance de vos pays et régions (notamment en Argentine).
- **Correspondance cave & journal plus fiable** : les bouteilles sont comparées en tenant compte de la couleur afin d'éviter toute confusion entre cuvées voisines.

### 🔧 Sous le capot & essais privés (Labo Rayon V5.1–V11)
- **Migrations Supabase** : `20261226210000_modeles_ia_rayon.sql` (`scan_rayon_ar` → `gemini-3.5-flash-lite` / `minimal`, `scan_rayon` → `gemini-4-hydrogen` / `low`) et `20261226220000_cache_visuel_collectif_ar.sql` (index, `fusionner_empreintes_rayon`, `charger_empreintes_rayons_populaires` priorisée par devise/pays, `corriger_vin_rayon_client` anti-pollution).
- **Edge Function `scan-menu`** : détection optionnelle `certification_bio` (`bio`/`biodynamie`/`hve`), `promo_lot` (`2+1`, `-25% x6`), fallback SSE et garde anti-pollution.
- **AR Live & Photo V6–V11** : suivi 4-DOF (roulis `omegaZ`), auto-calibration FOV live, garde anti-vide, préchauffage TLS, détecteur contours 60 fps + templates 15×19 ZNCC + cache visuel collectif 48 floats (local & serveur), « Domaines indépendants », « Avec qui ce soir ? » en direct, panier de courses avec partage & ajout groupé en cave, comparaison au prix payé en cave, correction anti-pollution, repli gratuit OpenFoodFacts sur code-barres EAN, file d'attente hors-ligne Photo et boîte noire USB `adb pull`.

## [v1.35.0+113] — 2026-12-26 — Journal « À noter » épurable, 3 000+ plats et Labo Rayon V5 (AR rapide + Meuble Virtuel + accès bêta)

### 🍷 Ce qui change pour vous
- **Journal « À noter »** : retirez en un geste toute tuile que vous ne souhaitez pas noter (avec bouton « Annuler » immédiat), sans supprimer la dégustation de votre historique.
- **Accords mets-vins exhaustifs (3 042 plats)** : fondue savoyarde, moitié-moitié, bourguignonne, raclette, blanquette, cuisines du monde et repli IA en cache communautaire pour tout plat inédit.

### 🔧 Sous le capot & essais privés
- **Console admin — accès anticipés par utilisateur** : migration `20261226160000_acces_beta_et_plats.sql` (`acces_fonctionnalites`, `admin_fonctionnalites_personne`, `admin_definir_fonctionnalite`) permettant d'offrir ou retirer `scan_rayon` et `boite_noire_ar` à des testeurs choisis.
- **Labo Rayon V4/V5 (admin + testeurs autorisés)** :
  - Streaming SSE bouteille par bouteille en mode `rayon_ar` (`streamGenerateContent?alt=sse`, réflexion `minimal`, capture RAM `800 px` sans coupure vidéo) et bande par bande en mode Photo.
  - Correctifs géométrie AR Android : rotation capteur `sensorOrientation` (90°) dans `TrackerArRayon.echantillonnerGrille`, projection exacte `ProjectionPreviewAr.pourBoxFitCover`, déduplication renforcée, boîtes serrées 1 bouteille.
  - Design V5 sobre (`PastilleDeCouleur`, verre fumé sombre, `✨ Halo` continu, `Domaines uniquement`), pastilles rondes directement cliquables (`36×36`), carte flottante isolée anti-masquage (placée en haut si bouteille en bas), Meuble Virtuel honnête (`X/Y` + emplacements masqués) et Boîte noire AR (`REC` → `.zip` images + télémétrie).
  - Mémoire collective rayons anonymisée (`20261226140000_memoire_collective_rayons.sql`), consensus multi-palais, Duel 2 bouteilles et lecteur EAN-13.
- Traductions ES & IT complètes (`12 149 / 12 149`, 0 manquante).

## [v1.34.0+112] — 2026-12-26 — Carnet Terroir mondial sourcé (1945–2024 & 78 grandes cuvées)

### 🍷 Ce qui change pour vous
- **Grandes années expliquées dans le monde entier (1945–2024)** : 257 chroniques météo et style cliquables couvrant 20 grandes zones (Bordeaux Rive Gauche/Droite/Blancs/Sauternes, Bourgogne rouge & blanc, Champagne, Rhône Nord & Sud, Loire, Alsace, Jura, Provence/Bandol, Piémont, Toscane, Vénétie, Rioja, Ribera del Duero, Porto Vintage, Moselle, Napa Valley et Barossa).
- **78 grandes cuvées et parcellaires emblématiques** : fiche dédiée dans l'onglet « Le domaine » (Guigal *La-La's*, Jamet *Côte Brune*, Krug *Clos du Mesnil*, Trimbach *Clos Sainte Hune*, Giacomo Conterno *Monfortino*, Sassicaia, Masseto, Vega Sicilia *Único*, López de Heredia *Viña Tondonia Gran Reserva*, Quinta do Noval *Nacional*, Egon Müller *Scharzhofberger*, Penfolds *Grange*, Ridge *Monte Bello*…).
- **Une adresse vérifiée par fait** : chaque chronique de millésime et chaque cuvée vérifiée affiche désormais un lien officiel cliquable (interprofession ou site du domaine) pour recouper l'information en un geste.
- **« À découvrir », liste d'envies étendue et confidentialité renforcée** (embarqués depuis la 1.33.0).

### 🔧 Sous le capot
- `qualite_millesime.dart` étendu jusqu'en 1945 (Bordeaux, Sauternes, Bourgogne, Champagne, Porto, Piémont, Toscane) et 1970 (Rhône, Loire, Alsace, Jura, Rioja, Ribera, Moselle, Napa, Barossa) + recompilation de `supabase/functions/{scan-label,taches-ia}/ancre_du_vin.js` (`582 Ko, 27 sources`).
- Nouveaux modules sourcés : `chroniques_millesimes_{bordeaux,bourgogne_champagne,rhone_loire_alsace_jura,italie,europe_monde}.dart` et `fiches_cuvees_{france_classiques,monde}.dart`, plus rétro-sourçage `sourceUrl` sur le pilote Bandol/Provence (100 % des URLs vérifiées HTTP 200, zéro URL Google Search).
- `CarnetTerroirSheet._piedSource` rend un lien externe vérifié (`Icons.verified_outlined` + `launchUrl`) uniquement lorsqu'une `sourceUrl` https officielle existe.
- Correctif cycle de vie `TextEditingController` dans les feuilles modales du labo rayon interne (`_FeuilleChoixPlatRayon`, `_FeuilleRepasBudgetRayon`) validé par `dialogues_liberes_a_la_fermeture_test.dart`.
- Traductions ES & IT complètes (`12 069 / 12 069`, 0 manquante, tutoiement vérifié).

## [v1.33.0+111] — 2026-12-26 — « À découvrir », liste d'envies étendue et confidentialité renforcée

### 🍷 Ce qui change pour vous
- **« À découvrir » dans votre profil** : Chatmelier propose des appellations et domaines du monde entier (filtrables par pays) accordés à vos courbes de goût, en expliquant le lien avec vos vins préférés — 100 % sur votre téléphone, sans attente réseau.
- **Liste d'envies étendue** : enregistrez désormais une appellation ou un domaine entier en plus d'un vin précis ; lors d'un scan de carte, Chatmelier reconnaît aussi vos domaines et appellations désirés.
- **698 domaines officiels reconnus** : résolution harmonisée de tous les noms officiels (Planeta, A. & P. de Villaine, Domaine Richoux, etc.).
- **Confidentialité renforcée** : position arrondie sur l'appareil, jeton de notification créé uniquement si vous l'autorisez, et journaux de diagnostic purgés des lieux personnels et anciennes questions.

### 🔧 Sous le capot
- Lot 3 : moteur local de recommandations `RecommandationsPalais` (honnêteté stricte sous 3 dégustations notées par couleur), migration `20261226100000_envies_domaines_appellations.sql` (`type_envie`, `terroir_id`, `domaine_id`), et résolution complète des 698 domaines du Carnet Terroir.
- Confidentialité : migration `20261225190000_journaux_sans_lieu_ni_question.sql`, `inscription_push.dart`, arrondi de coordonnées dans `nearby_places_service.dart`.
- Laboratoire interne (strictement verrouillé côté administrateur via `isAdminProvider` / `profiles.is_admin`, invisible pour les testeurs) : scan de rayon supermarché/caviste V1 Photo (tuilage parallèle + solveur bulles 2D anti-collision + projecteur + zoom vers bouteille), V2 Balayage continu (détecteur 5 Hz + ruban sections + Top 5 de l'allée) et V3 Loupe AR Live (gyroscope 50 Hz + 9 patchs NCC 15 Hz + compensation de latence + mode serveur `rayon_ar` sous `gemini-3.8-flash`), `+0 ko` DEX.

## [v1.32.1+110] — 2026-12-25 — Une liste mal lue se corrige sans la redemander

> Demande de Flavien le 25/12 : garder les premières lignes, les dernières et quelques-unes au hasard de chaque liste importée, pour la rejouer si quelque chose cloche.

### 🍷 Ce qui change pour vous
- **Un extrait de la liste importée**, cinquante lignes au plus, nous sert à corriger l'app quand elle lit mal un fichier. L'écran d'import le dit avant que vous en choisissiez un, et un interrupteur le refuse. Il s'efface au bout de 180 jours, ou avec votre compte.
- **Les faux « .xls »** : bien des sites donnent ce nom à une page web ou au vieux format XML d'Excel. Ils se lisent comme les autres.
- **Fournisseurs, adresses, mode d'emploi** : à côté de votre cave, ces feuilles ne donnent plus de faux vins. L'écran dit pourquoi elles sont décochées, et un appui les reprend.

### 🔧 Sous le capot
- `ExtraitDeListe` ôte des lignes d'un xlsx, d'un ods, d'une page web, d'un XML de 2003 ou d'un texte sans toucher à celles qui restent, ni à leur numéro : relu, l'extrait se trompe comme le fichier entier. Sans auteur, commentaire, formule, feuille masquée ni chemin. Il part dans `metadata`, avec le journal de diagnostic (tag `EXTRAIT_IMPORT`) : aucune migration.
- `tool/feedback.sh --imports` énumère les extraits reçus ; `--rejouer` en relit un, ou un fichier entier, avec le code du dépôt (`test/_bench/rejouer_import_test.dart`).
- `LecteurDeClasseur` lit le HTML et le XML de 2003 ; `FeuilleAPart.pasDesVins` met de côté une feuille où presque rien ne dit un vin.
- Le journal de diagnostic ne se bloque plus sur une ligne trop longue : la base la refusait, et tout ce que l'app écrivait ensuite se perdait avec elle jusqu'à la fermeture. Les erreurs d'affichage, les plus longues, n'arrivaient plus depuis octobre. `AppLogger` coupe à la taille que la base accepte, et une ligne refusée ne retient plus les autres.
- Page de confidentialité, en français et en anglais : l'extrait, sa durée, comment le refuser.

## [v1.32.0+109] — 2026-12-24 — Vos courbes de goût, la recherche dans « Ce soir », et toute une cave importée d'un fichier

> Maquettes choisies par Flavien le 24/12 : une courbe par trait à la place du radar, et « Ce soir » qui commence par une recherche.
> L'import d'une liste est refait le même jour : celle d'un testeur, un vrai fichier de tableur, n'avait pas été lue.

### 🍷 Ce qui change pour vous
- **Vos courbes de goût** : une courbe par trait (corps, tanins, boisé, fraîcheur, évolution, sucre). Plus c'est haut, plus vous aimez ; des goûts larges dessinent un plateau ; pâle, c'est encore une supposition. Les vins que vous avez notés s'y posent, et les mêmes courbes servent pour un ami, une table et la page web des invités.
- **Chercher un vin** en haut de « Ce soir » : un vin, un domaine, une appellation ou un cépage. Votre cave, votre journal et vos envies répondent d'abord, puis des milliers de vins connus, même sans réseau ; la fiche dit s'il est pour vous.
- **Importer toute une cave** : un fichier Excel, LibreOffice, Google Sheets ou CSV, ou une liste collée, est lu en entier et toutes feuilles comprises. L'app reconnaît les colonnes, retrouve domaine, appellation, région et couleur, puis montre tout avant de ranger ; ce dont elle doute, elle le demande. Cinq cents vins entrent en quelques secondes, et un import se retire d'un geste.
- **« Ce soir » plus simple** : une bouteille, une carte des vins, votre plat, à plusieurs. Les cartes déjà lues se rouvrent sans rescanner.
- **Un vin sans millésime** donne sa garde habituelle et propose de préciser l'année.
- **Plus juste au service** : un chablis ou un aligoté se sert frais et sans carafe ; les appellations de rosé et de blanc gardent leur couleur ; les cépages portent celle de leur raisin.
- **Un seul minuteur, un seul conseil** : le temps de carafe est le même partout, le minuteur de fraîcheur continue quand on ferme sa page, et les temps au réfrigérateur ou au seau suivent des mesures publiées (ils étaient deux à trois fois trop courts).
- **Les bandeaux se ferment** : seuls, ou d'une croix.
- **Lisible en clair comme en sombre** : prix, domaines, notes, étiquettes, liens et boutons ; sur une carte des vins, le nom s'affiche en entier. La table reste sombre pour tout le monde.
- **Espagnol et italien** : l'app tutoie partout (43 phrases reprises).

### 🔧 Sous le capot
- `CourbeDeGout` (domaine) remplace les trois radars du palais ; le radar d'un vin seul reste dans le comparatif.
- `RechercheDeVin` : cave, journal, envies, `VinsConnus`, appellations et domaines du Carnet Terroir, sans appel réseau ; route `/recherche`, traces `recherche_vin` et `recherche_fiche`.
- `LecteurDeClasseur` (xlsx, ods, csv, texte) et `ListeDeCave` lisent la liste sur l'appareil ; le serveur ne voit plus que les lignes restées sans vin, sur demande. L'ancien lecteur ne reconnaissait les textes d'un tableur que si `r` précédait `t` dans chaque case, ce que ni Excel, ni LibreOffice, ni Google n'écrivent.
- `rangerUnLot` : cinquante fiches et cinquante bouteilles par envoi, sans doublon si le même lot repart.
- `toutesLesLignes` : la cave, l'export et le choix d'une bouteille se lisent page par page ; au-delà de mille lignes, le serveur coupait sans le dire.
- `WineServiceAdvisor.pour` : la seule source du service (température, carafe, verre), d'après la garde du vin ; `WineThermalEngine` s'y accorde.
- `accentLisible` et `AppTheme` : quatre et demi de contraste au moins pour un texte de couleur, dans les deux thèmes, vérifié par des essais. Mesuré sur 32 écrans : les prix d'une carte étaient à 1,8 en sombre, ceux de la cave à 1,7 en clair.

## [v1.31.0+108] — 2026-12-24 — L'app s'ouvre sans réseau, et demande quand elle ne sait pas

> Retours du 22 et du 23/12 : démarrage lent et écrans vides sans réseau, blanc lu rosé, vin choisi à la carte sans moyen de le dire.

### 🍷 Ce qui change pour vous
- **La cave et le journal tout de suite** : ils s'affichent depuis le téléphone, le serveur les met à jour derrière. Sans réseau, un bandeau le dit une fois pour tous les onglets, et rien n'est perdu.
- **« Rouge, blanc ou rosé ? »** : quand l'étiquette ne dit pas la couleur, Chatmelier la demande avant de décrire le vin.
- **« Je prends celui-ci »** dans l'aide au choix et le comparatif d'une carte : le vin rejoint « Mes verres », prêt à être noté.
- **« Au verre »** : un filtre sur la carte, avec des budgets comptés au verre.
- **Carnet Terroir** : pilote Bandol et Provence (cuvées, chroniques de millésimes, garde par parcellaire) ; seize sites de domaines corrigés, six liens morts retirés, et une fiche sans site officiel ne se dit plus « vérifiée ».

### 🔧 Sous le capot
- `copiePuisServeur` et `LecturesDuServeur` : la copie d'abord, 12 s au plus pour le serveur, reprise au retour du réseau ; une copie périmée ne réécrit aucune fiche en base.
- `scan-label` : `demandeCouleur` et `couleur_incertaine` à l'étape de lecture, `couleur` (liste fermée) à la description ; les versions installées gardent leur comportement.
- Traces d'usage : Atlas, Carnet Terroir, badges, liste d'envies. Banc `tool/essai_scan` remis à la règle du 14/12 sur les cépages.

## [v1.30.0+107] — 2026-12-21 — Carnet Terroir & Palais V4

### 🍷 Ce qui change pour vous
- **Carnet Terroir** : 362 appellations et 698 domaines, coupes géologiques, règles d'appellation et grandes années, depuis le scan et la cave.
- **Palais V4** : goûts multiples (avec et sans bois), famille Rosé à part, duels nuancés, contextes de dégustation (Apéro, À table, Découverte) et fourchettes de certitude.

## [v1.29.0+106] — 2026-12-20 — Import Vivino, partage d'envies & Mon Atlas V2

### 🍷 Ce qui change pour vous
- **Import Vivino** (.zip RGPD et .csv), avec un guide pas à pas.
- **Partage d'un vin** à un ami, vers sa liste d'envies, avec une page web.
- **Mon Atlas V2** : zoom fluide, régions enrichies, affiche en haute définition.
- **Apogées** : grands crus de Bourgogne et d'Alsace, classements de Bordeaux, 149 appellations hors d'Europe, 46 zones de millésimes.

## [v1.28.1+105] — 2026-12-20 — Finitions des Fêtes

- Flocons cristallins, badge du Beaujolais Nouveau, retour vers la console et tri des erreurs et avertissements des journaux.

## [v1.28.0+104] — 2026-12-20 — Mon Atlas & habillage de Noël

### 🍷 Ce qui change pour vous
- **Mon Atlas** : une carte viticole à gratter (en cave, goûté ou les deux), du continent au domaine.
- **Habillage de Noël**, à désactiver dans le profil, et six badges des Fêtes.

## [v1.27.0+103] — 2026-12-18 — 1 177 AOP européennes & radar 100 % cave

> Couverture viticole étendue à 1 177 appellations européennes protégées (AOP), suggestions du radar strictement limitées aux bouteilles de votre cave, et finitions multilingues sur les cartes de préférences.

### 🍷 Ce qui change pour vous
- **1 177 appellations européennes reconnues** : Chatmelier s'appuie désormais sur l'inventaire complet des AOP viticoles européennes (France, Italie, Espagne, Portugal, Allemagne, Autriche, Grèce, Bulgarie, Chypre, Europe centrale…) pour mieux identifier cépages et potentiel de garde dès le scan.
- **Suggestions du radar 100 % cave** : la section *« Dans votre cave, pour préciser votre carte »* ne propose désormais strictement que des bouteilles que vous possédez réellement en cave (jusqu'à 3 bouteilles d'appellations distinctes), sans jamais suggérer de vins extérieurs et sans répéter le nom du domaine.
- **Préférences plus claires dans toutes les langues** : traduction complète des aversions apprises et des régions françaises (anglais, espagnol, italien), fin des pastilles régionales en double (ex. Loire) et titre *« Vos préférences »* pour votre profil principal.

### 🔧 Sous le capot
- `AopEurope` (`aop_europe.dart`, `aop_europe.g.dart`, `generer_aop_europe.py` — Candiago 2022 CC0 + eAmbrosia CC BY 4.0) branché en repli dans `WineWorld`, `VinsConnus`, `AgingReference`, `AncreDuVin` et `scan-label/ancre_du_vin.js`.
- `ExplorationDeLaCarte.proposer` & `aExplorerProvider` : filtrage strict `enCave == true` (suppression de `_vinsConnusPlacesProvider` / `compute` inutile) et déduplication producteur/nom dans `_detail`.
- `valeurs_rangees.dart` (`valeursAfficheesUniques` + 24 nouvelles clés ES/IT → 5 232/5 232), appliqué sur `TasteProfileRadarScreen`, `TasteProfilesDialog` et `FriendTasteCardSheet`.

## [v1.26.0+102] — 2026-12-14 — Chrono d'aération dans l'app, acuité expliquée & fiabilité

> Retours du 13/12 : chrono d'aération persistant avec réaffichage de la notification, score d'acuité sensorielle expliqué axe par axe (100 % atteignable), voisinage Palais V3 plus juste en œnologie, correctif crash scan et console fondateur ×90 plus rapide.

### 🍷 Ce qui change pour vous
- **Chrono d'aération toujours visible** : si vous balayez la notification Android par erreur, le compte à rebours reste en direct dans un bandeau de l'app et sur la fiche bouteille, avec un bouton pour réafficher la notification ou arrêter le chrono (et l'alerte « Prêt à servir » sonne quand même à l'heure).
- **Acuité sensorielle expliquée** : la carte d'acuité détaille désormais votre score **Nez /60 + Bouche /40** (avec les écarts précis sur l'acidité, les tanins, le corps ou la finale) — 100 % atteignable sans pénalité cachée sur la note de plaisir.
- **Voisinage du palais plus juste** : les comparaisons « Proche de… » respectent désormais la parenté œnologique (cépages et terroirs) — une Côte-Rôtie 100 % Syrah ne se compare plus à un Bandol Mourvèdre.
- **Fiabilité** : correction d'un crash lorsqu'on quitte l'écran pendant l'analyse d'une étiquette, et accélération majeure du tableau de bord administrateur.

### 🔧 Sous le capot
- `ActiveAerationTimer` + `ActiveAerationTimerBanner` + `BottleAerationTimerControl` (persistance `SharedPreferences`, alerte `zonedSchedule`, fournisseur lazy, isolé par compte dans `NettoyageDeSession` et `oublierLeCompte`).
- `TastingPedagogyEngine` (`DetailAcuite`), `ProfilDuVinDeCave` (Côte-Rôtie vs Bandol), `ModelePalaisV3._affinitePourCitation`, `LectureDEtiquette.lire` (capture avant `await`), `AdminMetricsService` (réessai unique sur `57014`).
- Migration `20261222100000_console_fondateur_perf.sql` : index couvrant `idx_logs_console_couvrant` + réécriture `GROUP BY` en un passage (`admin_metriques_quotidiennes`, `admin_erreurs_par_jour`, `admin_resume`, `admin_repartitions`) vérifiée sur `base_jetable` et `base_fidele` ; 5 210/5 210 ES/IT ; 2 198 tests Flutter verts.

## [v1.25.0+101] — 2026-12-13 — Dab 10/10, base de vins enrichie (étapes 1–5) & fiches domaines vérifiées

> Animation du Chatmelier qui fait un dab sur chaque dégustation parfaite (10/10), base de vins calibrée sur un jeu de vérité de 131 vins (25 zones millésimes, couverture 100 % prod), mise en conformité Google Search complète (Lot B) et vérification des fiches officielles de domaines (Lot C).

### 🍷 Ce qui change pour vous
- **Célébration 10/10** : sur toute dégustation parfaite (10/10 sur un vin sans défaut), le Chatmelier présente son verre, le jette derrière lui et enchaîne sur un dab triomphal — coordonné avec les médailles pour ne jamais superposer deux fenêtres.
- **Base de vins & apogées** : 25 zones de millésimes (au lieu de 13), couverture complète des IGP, de la Suisse, du Maroc, de l'Uruguay, du Canada et de la Valtellina, distinction des seconds vins (Sassicaia, Pingus, Cheval Blanc, Margaux…) et 60 références majeures sourcées.
- **Fiches officielles des domaines** : lorsqu'un vin est vérifié sur le site officiel du producteur (cépages et élevage), un lien direct « Fiche vérifiée sur le site du domaine » apparaît sur la fiche bouteille.
- **Vérification en ligne & récits** : les recherches en ligne restent strictement personnelles à votre session, avec des puces « Rechercher sur Google » cliquables.

### 🔧 Sous le capot
- Jeu de vérité public de 131 vins (26 régions) + seuils de régression (`jeu_de_verite_test.dart`) : erreur de fin moyenne réduite de 8,9 à 6,8 ans (−24 %), max de 63 à 33 ans (−48 %), `ancre_du_vin.js` recompilé.
- Conformité Lot B : `scan-label`, `taches-ia` (`verifier_apogee`, `cepages`, `recit_source`) et `update-wine-values` n'écrivent ni ne redistribuent plus de résultats Google Search en tables partagées ; `GoogleSearchSuggestionsBar` branché sur fiche bouteille, consultation et récit ; nettoyage en prod des 12 fiches `sources_web` par nos règles.
- Lot C : `fiche_domaine.ts` (SSRF strict, `robots.txt` RFC 9309, identité vérifiée, extraction textuelle) branché en `waitUntil` dans `scan-label` et dans `taches-ia` (`cepages`) ; boucle `./tool/feedback.sh --ecarts-apogees` ; 5 175/5 175 phrases FR/EN/ES/IT ; 2 185 tests Flutter + 5 suites Node verts.

## [v1.24.0+100] — 2026-12-13 — Badges V2, rangement multi-casiers, scan express et retours du 11–12/12

> Badges V2 (64 paliers / 25 médailles sculptées avec opt-out complet), nouvelle animation d'analyse de carte des vins, scan express, multi-casiers et correctifs du 11–12/12. Diffusé à tous les testeurs (Android interne + tests fermés, TestFlight interne + externe).

### 🍷 Ce qui change pour vous
- **Badges & Médailles V2** : 64 paliers (Bronze · Argent · Or · Diamant) répartis sur 25 médailles gravées du chameau sommelier (cave, scans, dégustations, terroirs, garde et autodérision), carte discrète sous le radar, célébration animée et bouton franc « Ne plus voir les badges » à tout moment.
- **Analyse des menus & scan d'étiquette** : nouvelle animation fluide du chameau détective sur les cartes des vins ; « Ajouter » n'attend plus la fin de la description, qui complète ensuite la fiche ; le score « Pour votre palais » est désormais identique au scan et sur la fiche.
- **Rangement en cave** : un lot de plusieurs bouteilles peut occuper plusieurs casiers distincts (`A8, B8`) avec libération automatique à l'ouverture ou au don ; le dernier meuble utilisé par cave est mémorisé ; « Ma liste d'envies » est accessible depuis le menu « + » de la cave.
- **Palais & aversions** : un défaut de bouteille (bouchonné, oxydé) ne crée plus d'aversion ; une aversion contredite par vos vins aimés s'efface proprement.
- **Fiabilité** : correction du plantage écran gris après dégustation, du menu « + » de la cave, et message clair avec bascule code e-mail en cas d'échec de connexion Apple.

### 🔧 Sous le capot
- `features/badges/` : calcul 100 % client (zéro migration SQL), 4 clés locales isolées par compte dans `NettoyageDeSession` et `oublierLeCompte`, 241 phrases ES/IT.
- `router.dart` : lecture sûre des paramètres `extra` (corrige le cast `List<dynamic>` → `Uint8List?`).
- `CellarFurniture` / `ShelfGridViewSheet` / `DernierMeubleUtilise` : multi-casiers sérialisés dans `furniture_slot` sans migration SQL, persistance du dernier meuble par cave.
- `scan-label` v27 (déployé le 12/12) : repères de la base de vins (Ksara, Alsace Grand Cru / Vendanges Tardives) et interdiction de citer un producteur sans recherche ; console : budget IA du mois.

## [v1.23.0+99] — 2026-12-11 — Les retours du 02 au 08/12

> Les cinq lots du plan des retours et les retours lus sur leurs captures. Tests internes seulement (Android piste interne, TestFlight).

### 🍷 Ce qui change pour vous
- **Choisir à plusieurs** : des questions par axe (rouge ou pas, tannique ou pas, frais ou pas…, oui / non / peu importe) au lieu d'un vin après l'autre.
- **Palais** : un avertissement avant de redessiner un palais déjà établi ; le radar dit quand un vin n'a pas de profil ; « Partager ma cave » ne se propose plus à qui y a déjà accès.
- **Cave** : « Pour votre palais : X % » sur la fiche d'une bouteille, ses raisons au toucher ; toutes mes caves ensemble.
- **Liste d'envies** : une envie se tape (« tempier bandol rouge 2019 »), l'IA la trouve et dit si elle vous irait.
- **Magasins** : le magasin où l'on consulte un vin est proposé et retenu ; « Consultés récemment » se filtre par magasin.
- **Apogée** : une apogée vérifiée en ligne ne se revérifie pas avant un an ; une vérification sans recherche ne change plus la fiche.
- **Finitions** : le verdict et sa raison ne se contredisent plus ; prix au verre des parcours plus justes ; douze appellations espagnoles dans l'atlas ; liste « Déguster & Sortir » lisible.

### 🔧 Sous le capot
- Fonction `taches-ia` : apogée déjà vérifiée servie sans appel ni quota ; la vérification insiste une fois si le modèle n'a pas cherché (0 recherche sur 5 du 05 au 09/12). Aucune migration.

## [v1.22.0+98] — 2026-12-07 — Palais V3, cave proactive, liste d'envies, sommelier en direct

> Cycles 1 à 3 et leurs corrections de revue. Tests internes seulement (Android piste interne, TestFlight).

### 🍷 Ce qui change pour vous
- **Palais V3** : votre goût en quatre familles, affiné par des duels de départ et des signatures stylistiques.
- **Liste d'envies** : un vin désiré est repéré tout seul au scan de son étiquette.
- **Import de facture** de caviste en une photo.
- **Cave proactive** : suivi des bouteilles entamées, conditions de stockage prises en compte dans la garde.
- **Indice de marge communautaire** sur les cartes des vins.
- **Sommelier IA 2.0** : réponses en direct (streaming) et actions en un geste.

### 🔧 Sous le capot
- Migrations `20261207100000_signaux_degustation_et_cadeau`, `20261214100000_palais_v3`, `20261221100000_cycle3_achat_cave_sommelier` (base jetable et base fidèle au vert, droits vérifiés) ; fonctions `chat`, `menu-chat`, `taches-ia` mises à jour.

## [v1.21.1+97] — 2026-12-05 — Finitions de la revue senior

> Correctif de la 1.21.0 (aucune migration, aucune fonction edge) : les finitions P2 de la revue et ce qui restait ouvert.

### 🍷 Ce qui change pour vous
- **Consulter → « Demander au sommelier »** ouvre une conversation propre à ce vin (comme depuis la fiche d'une bouteille), retrouvée à la prochaine consultation du même vin.
- **Déguster** : une bouteille de n'importe laquelle de vos caves est reconnue, et sort de sa propre cave ; le rappel annonce son heure réelle (« demain à 11h00 ») ; « Noter tout de suite » présélectionne vos convives.
- **Caméra** : le déclencheur et les boutons prennent la couleur du mode ; « Consultés récemment » aussi sans caméra.
- **Console** : « Corrigée en… » plus sûr, console relue quand on opacifie les données, jours du fil d'une personne justes.

### 🔧 Sous le capot
- `SujetDeChat.identifiantDeConsultation` (FNV-1a, stable) et `SujetDeChat.adresse` ; `scheduleForTasting` rend l'heure effective ; essais : Journal (Quiz sommelier sur ses dégustations seulement, « À noter »), fiche gardée (élevage borné, cépages avec leur part), rappel groupé éteint, sujet du sommelier.

## [v1.21.0+96] — 2026-12-05 — Consulter et Déguster au scan, la console « vue fondateur »

> Les modes de scan (texte : `DEMANDE_modes_de_scan_2026-12-05.md`, sans migration ni fonction edge) et la console demandée le 04/12 au soir (texte : `DEMANDE_console_fondateur_2026-12-04.md`, réservée au compte administrateur). Ni poussés, ni déployés.

### 🍷 Ce qui change pour vous
- **Trois modes au scan** : Cave (comme avant), **Consulter** et **Déguster**, au-dessus du déclencheur ; la consigne et la couleur suivent le mode. « Vérifier une bouteille » (Ce soir, en magasin) ouvre Consulter ; « Scanner une bouteille bue » (Ce soir) et l'appareil photo du Journal ouvrent Déguster.
- **Consulter** : la fiche d'un vin vu chez le caviste ou au rayon, sans formulaire ni enregistrement — pour votre palais (ou l'invitation à le dessiner), « Déjà dans votre cave (×N) » et « Déjà goûté le … — X/10 », la courbe de garde (millésime corrigeable, vérification en ligne), cépages, notes, accords et service. D'un geste et sans nouvelle lecture : « Je le déguste », « Ajouter à ma cave », « Scanner une autre », « Demander au sommelier ». Les quinze dernières fiches se rouvrent depuis la caméra (« Consultés récemment », sur le téléphone seulement, effacées à la déconnexion).
- **Déguster** : retenir en quelques secondes un vin bu pour le noter plus tard. « Retenir » est actif dès que l'étiquette est lue ; la description complète la fiche ensuite. Une bouteille de votre cave peut en sortir d'un geste (ou rester : « Bue hors de ma cave ») ; sinon « Dehors » (lieu facultatif, lieux proches) ou « À la maison » ; avec qui ; un rappel (dans 2 h, ce soir 21 h, demain 11 h, sans). Sans photo et hors ligne aussi.
- **À noter** : en tête du Journal, les vins retenus attendent leur note ; sur Ce soir, « N vins dégustés à noter » ; sur la fiche d'une dégustation, « Noter cette dégustation ». La relance « Alors, cette dégustation ? » dit « goûté » pour un vin bu dehors, ouvre le questionnaire de CETTE dégustation, et se tait une fois le vin noté ou supprimé.
- **Corrections** : « Donner mon avis » depuis une relance et le « Quiz sommelier » du Journal complétaient une seconde dégustation au lieu de la vôtre ; le questionnaire d'une dégustation déjà au journal ne l'insère plus une seconde fois ; « Je le bois maintenant » n'écrit plus un chemin du téléphone comme photo.

### 🩹 Revue senior (05/12)
- **Déguster** : la description arrivée après « Retenir » enrichit bien la fiche ; le Journal et Ce soir se relisent ; une bouteille sortie de la cave garde ses convives et apparaît hors ligne dans « À noter » ; « Noter tout de suite » ne programme plus de relance ; vos nom, domaine et millésime ne sont jamais réécrits ; l'élevage et les cépages (avec leur part) sont gardés tels que la base les accepte.
- **Vidéo** : une lecture n'est montrée qu'une fois la vidéo regardée ; coupée ou déclinée, rien ne reste.
- **Relances** : toucher la notification ouvre aussitôt le questionnaire ; le rappel groupé s'éteint quand il n'en reste qu'une ; noter ou supprimer éteint aussi la relance de la bouteille ; « Vous avez goûté » pour un vin bu dehors ; textes traduits.
- **Journal** : le bandeau « À noter » tient avec un nom sur deux lignes et un texte agrandi ; le « Quiz sommelier » n'apparaît que sur vos dégustations et garde vos notes ; la fiche se met à jour sur place après la note.
- **Cave** : Côte-Rôtie et Cote-Rotie, Champagne Blanc de Blancs (bulles, pas blanc), cuvées distinguées ; une bouteille offerte ou vendue n'est plus « dans votre cave ».
- **Caméra** : zoom, modes et déclencheur empilés depuis le bas ; « Consultés récemment » sous la barre ; pas de « Manuel » en Consulter ; écran sans caméra défilable.
- **Console** : réapparitions comptées à l'heure UTC réelle ; erreur et alerte suivies séparément ; « Hors moi » aussi sur les retours, les occurrences et les caves ; fonctions fermées au rôle anonyme ; identifiants masqués dans l'économie hors mode nominatif ; vue d'ensemble jamais vide ; tendance des erreurs cachée quand elle contredirait la tuile ; « Aucun appel » au lieu de « relais non mesurable » ; jamais un homonyme à la place d'une personne précise.
- Un compte qui succède à un autre sur le téléphone ne voit plus ses « Consultés récemment ».

### 🔧 Sous le capot (scan)
- `ModeDeScan`, `/scan?mode=…`, `/scan/consulter`, `/scan/deguster`, `/review` avec une fiche déjà lue ; `LectureDEtiquette` (vidéo selon la politique de pub, lecture en deux temps, comme l'ajout) ; `HistoriqueConsultations`, `CorrespondanceEnCave`, `RappelDeDegustation`, `degustationsANoter` (fonctions pures, essais).
- `VinBuDehors` garde la fiche du scan (appellation, garde, élevage, métadonnées d'apogée…) en ligne et dans la file hors ligne ; photo envoyée au stockage en arrière-plan ; `consumeBottle` accepte l'identifiant et le lieu de la dégustation ; relances par dégustation (`scheduleForTasting`, JSON d'avant relu tel quel), textes de la relance traduits.
- Essais : modes, historique, correspondance, rappel, « À noter », fiche gardée, relances ; écrans Consulter et Déguster.

### 🔧 Sous le capot (console d'administration, demande du 04/12)
- **Hors moi** : une puce près des périodes écarte les comptes administrateurs de tous les chiffres (résumé, métriques, répartitions, personnes, erreurs, usages, économie, revenus pub, activation, catalogue) ; la période « 24 h » rejoint 7 j, 30 j, 90 j et 1 an.
- **Vue d'ensemble** : bandeau « Dernières 24 h » (actifs, scans, erreurs, coût IA ; masqué quand tout est à zéro), écarts avec la période précédente sur les grands nombres et « À surveiller » (une baisse d'erreurs ou de coût en vert), section « Activation & rétention » (entonnoir arrivés → compte créé → une bouteille → une dégustation → revenu à J+7, et les personnes en difficulté), « Composition des caves » repliée ; tirer pour actualiser relit toute la console.
- **Badges** sur les onglets Retours (à traiter) et Erreurs (ouvertes) ; huitième onglet **Catalogue & IA** : taux de cache du catalogue, santé des apogées par source (avec les anomalies), recherche Google et part des relais de modèles par tâche, dix dernières fiches écrites par le serveur.
- **Erreurs suivies** : Acquitter, « Corrigée en… » (version et note), Rouvrir ; une erreur corrigée qui revient dans la version du correctif ou une plus récente se rouvre d'elle-même ; puces Ouvertes / Acquittées / Toutes, « Erreurs seules », choix de la version.
- **Copier pour debug** (Markdown) : un retour avec son contexte, une erreur avec ses dix dernières occurrences.
- **Navigation croisée** : la fiche d'une personne s'ouvre depuis un retour, une occurrence, une ligne d'économie ou l'activation ; son fil se filtre (Tout, Erreurs & alertes, Scans, Questions & retours).
- La jauge de recherche lit le prix réglé (`app_config.recherche_ia`) au lieu de « 0,014 $ » écrit en dur.
- **Base** : migration `20261205090000_console_fondateur.sql` (`p_exclure_admins` sur dix fonctions, `admin_tendances`, `admin_activation`, `admin_sante_catalogue`, table `admin_erreurs_acquittees` et `admin_acquitter_erreur`, `user_id` des retours et des occurrences masqué hors mode nominatif) ; base jetable, base fidèle (`a_venir`) et contrôle des droits au vert ; une ligne au contrôle de la CI. Une app à jour reste lisible par un serveur d'avant la migration tant que « Hors moi » n'est pas demandé ; une app 1.20.0 lit le nouveau serveur sans changement.
- **À déployer avec la version suivante** : la migration `20261205090000` (`supabase-deploy.yml`, à blanc d'abord).

## [v1.20.0+95] — 2026-12-04 — Les apogées refaites, les régions de la cave, le contexte du sommelier

> Les deux sujets gardés par Flavien pour la 1.20.0, la fin du lot 2 du plan du 02/12, et la refonte complète des apogées demandée le 04/12 (texte : `DEMANDE_apogees_2026-12-04.md`) après l'audit des 336 fiches de production.

### 🍷 Ce qui change pour vous
- **Apogées crédibles** : une seule hiérarchie de vérité — la fenêtre que vous écrivez (jamais réécrite), puis celle vérifiée en ligne, puis celle du sommelier (gardée telle quelle si elle tient physiquement), et seulement en dernier l'estimation de l'app. Fini l'enveloppe qui cassait les bonnes fenêtres : Château Musar 2001 se boit de 2009 à 2043 (et non 2002–2010), un Gavi DOCG ou un Saint-Émilion grand cru gardent la fenêtre du sommelier.
- **Deux courbes** sur la fiche : la cave fraîche (12–14 °C) en trait plein et l'appartement (18–20 °C) en pointillés ambrés, avec leur légende et leurs années ; la fin de l'apogée sur l'axe ; « Ajusté pour Magnum » quand le format compte ; sous la courbe, d'où vient la fenêtre (« Modifié par vous », « Vérifié en ligne », « Estimé par Chatmelier », « Estimation indicative »), sa justification, et **« Vérifier l'apogée en ligne »**.
- **Le format compte** (demi-bouteille plus tôt, magnum et jéroboam plus tard) ; **la qualité du millésime** aussi dans l'estimation (Bordeaux 2013 < 2016).
- **Sans millésime** : plus d'années figées ; la garde compte depuis l'achat (« À boire d'ici 4 ans après achat » pour un champagne brut), et le rendez-vous d'apogée ne le cite qu'en fin de garde.
- **Spiritueux, liqueurs, mutés oxydatifs** (tawny, madère, xérès) : « Sans apogée », hors des statistiques, tris, résumés du sommelier et rendez-vous d'apogée. Un porto vintage, lui, garde sa courbe.
- **Statuts justes** : plus de « À boire vite » quinze ans avant la fin ; le simulateur de garde suit l'âge réel du vin (un Pauillac 1982 est tuilé et tertiaire, plus « pourpre, tanins mordants ») ; la jauge des cartes est bleue à gauche, plus rouge.
- **Après un scan sans millésime**, le millésime saisi relance l'apogée côté serveur avec lui. La feuille de modification n'invente plus « France / Bordeaux » et ne marque plus « saisie » une valeur calculée.
- **Équilibre de ma cave → « Vos régions »** : la part de chaque région et de chaque pays, une phrase quand un pays ou une région domine, et trois grandes régions classiques absentes (Bourgogne, Piémont, Rioja, Douro, Mendoza…), choisies d'abord hors du pays qui domine, chacune avec sa raison d'être goûtée.
- **Les régions à découvrir suivent votre palais** : jamais une région dont tous les vins heurtent une aversion dite (tanins, bois, sucre, acidité), d'abord celles qui ressemblent à vos goûts, avec une mention discrète « Selon vos goûts ». « Italy » et « Italie », « Burgundy » et « Bourgogne » ne font plus deux lignes ; une cave sans régions renseignées montre ses pays.
- **Sommelier du chat** : le contexte qu'il reçoit est compacté section par section et allégé (7 000 caractères au lieu de 12 000, environ 40 % de jetons d'entrée en moins) : 8 dernières dégustations, 6 bouteilles de la cave (4 quand la conversation porte sur un vin), et les fiches des amis seulement quand la question les concerne — un ami nommé, ou un repas, une soirée, un cadeau.

### 🔧 Sous le capot
- `CarteDesRegions` (styles représentatifs par région, affinité au palais, garde des aversions, pays par code, régions par alias), `ContexteDuSommelier` (budget par section, coupe à la ligne, report de ce qui n'est pas dépensé, `selectionnerAmis`) ; essais.
- Dépendances de génération de code retirées (aucun code généré) ; verrou sans changement de version.
- `android.yml` : contrôle « Textes traduisibles » (`convertir.py --essai` = 0) ; option `apk` : un APK par architecture en artefact.
- **Apogées, l'app** : `apogee.dart` (sources, garde-fou physique, vin à enjeu, garde sans millésime, validation et métadonnées), `WineDrinkingWindowData` (bornes rangées, `statutEn`, `fenetrePourFormat`, `pourAppartement`), `computeDrinkingWindow` réécrit, `QualiteMillesime`, `Bottle.fenetreEffective` / `windowStatus` lus partout (statistiques, résumé, équilibre, RAG, tris, groupes, rendez-vous, exports), `DrinkWindowStatus.notApplicable`, `ApogeeBackfill` (jamais une apogée saisie, décalage à durée égale), `AgingReference` (rangs 1,15 / 1,3 / 1,55, mots revus, orange, muté, LBV), `WineWorld` (plus de région devinée par le cépage, références cohérentes avec le pays et l'appellation, `exclus`, alias risqués retirés, Liban et Château Musar, Géorgie, Jura, Savoie, Corse, crémants en tête, Alentejo, Bandol, Oyster Bay recalibrés), `external_links` fusionné et non plus remplacé.
- **Apogées, le serveur** : bloc commun `tool/fonctions/bloc_apogee.ts` (validation, vin à enjeu, consignes) recopié dans `chat`, `scan-label`, `taches-ia` ; identité complète et température 0,15 ; cépages et élevage dans la même réponse ; recherche automatique pour un vin à enjeu (`app_config.scan_recherche_vins_a_enjeu = false` la coupe) ; fiches du catalogue à fenêtre absurde redécrites ; nouvelle tâche `verifier_apogee` (recherche, quota `fiche_recherche`, garde le résultat au catalogue partagé).
- **Base** : migration `20261204120000_nettoyage_apogees.sql` (vide les apogées sans millésime, spiritueux, mutés oxydatifs et absurdes ; jamais une apogée saisie ; idempotente, base jetable et base fidèle au vert) ; script `tool/recalculer_apogees_base.py` (`--estimer`, à blanc par défaut avec rapport et plan hors du dépôt, `--apply --depuis PLAN` ; jamais lancé).
- **Essais** : banc `apogees_benchmark_test.dart` (49 cas réels et archétypes), courbes cave/appartement en clair et sombre, rattrapage, règles partagées ; essais de l'ancienne enveloppe réécrits pour la nouvelle hiérarchie.
- **Durcissement (05/12, revue et essais sur les 336 fiches)** : bloc serveur sans caractères combinants bruts, apostrophes typographiques et âges à tiret reconnus, vin à enjeu dans l'ordre icônes → prix → vins de pays sans faux amis (Crozes-Hermitage, AOC Saint-Émilion grand cru, crus classés de Provence en blanc/rosé) ; `taches-ia` lit un objet JSON précédé d'une note « [1] » et n'écrit au catalogue ni sans domaine, ni sur une apogée saisie, ni sur une fiche déjà vérifiée ; `scan-label` sert le catalogue aux vins sans fenêtre à avoir, renvoie fidèlement une fiche vérifiée, écrit les quatre années ensemble, et ne cherche d'elle-même que pour un compte (réflexion « medium ») ; migration de nettoyage en mots entiers (Tuilerie, Chambre d'Amour gardés) et nouvelle migration `20261204120500_reglage_recherche_enjeu.sql` (interrupteur console, modèle de `verifier_apogee`) ; script : clé de vin complète, prix d'achat lus, écriture robuste ; app : `ApogeeSaisie` / `ApogeeDuScan` (fonctions pures), porto vintage avec sa courbe, statuts de bouteille partout, hors ligne qui garde la source ; essais Node du bloc, 17 essais de non-régression.
- **À déployer avec la version** : les migrations `20261204120000` et `20261204120500`, et les fonctions `chat`, `scan-label`, `taches-ia` (`supabase-deploy.yml`, à blanc d'abord).

## [v1.19.2+94] — 2026-12-03 — Micro-lot avant les testeurs externes

> La passe demandée par Flavien après la revue de la `+93` et les tests terrain. Hors périmètre, gardés pour la 1.20.0 : les régions et pays dans l'équilibre de la cave, la compaction du contexte cave du sommelier.

### 🍷 Ce qui change pour vous
- **Statistiques (P0, production)** : plus de plantage sur une ligne de cave à zéro bouteille (0 / 0 = NaN) ; un prix NaN ou infini ne s'affiche plus.
- **Profil** : le numéro de téléphone est retiré (plus enregistré depuis la migration 046, utilisé nulle part).
- **Comptoir par lien ou QR** : une seule place, sous le bon prénom, et les verres déjà notés restent.
- **Mots** : plus de « flacon » (bouteille, vin) ni de « moléculaire » dans les textes.
- **Polis** : anneaux blancs lisibles sur les boutons qui travaillent ; « Rejoindre une table » se referme même en cas d'erreur ; millésime jamais répété au comptoir ; « Pour la garder, créez votre compte ».

### 🔧 Sous le capot
- Essais ajoutés : statistiques à zéro bouteille (prix, valeur saisie), `formatPrice` NaN/∞, comptoir par lien (prénom vide, un seul `rejoindre()`, verres gardés).
- `convertir.py --essai` : 0 ; `grep flacon` : plus aucun texte visible.
- Aucune migration, aucune fonction edge modifiée.

## [v1.19.1+93] — 2026-12-03 — Finitions avant les testeurs externes

> La passe demandée par Flavien le 03/12 au matin, après la revue de la 1.19.0+92 : deux P0 du comptoir et les bugs P1/P2 repérés.

### 🍷 Ce qui change pour vous
- **Comptoir** : sur la page web, les notes des autres et « Qui a aimé quoi » se mettent à jour à chaque sondage ; dans l'app, revenir au comptoir garde ses verres notés, « Je ne bois pas » et son plat ; plus de « Moi » quand on n'a pas tapé de prénom.
- **Table rouverte** : l'hôte n'y compte plus deux fois ; son plat et ses avis retrouvés comptent tout de suite ; « Inviter » reste là quand il a déjà pris une bouteille.
- **Radar** : un ami venu par QR retrouve ses plages et ses vins ; le profil s'ouvre en vue simple ; sur le radar d'un ami, ni « À goûter » ni vins à replacer.
- **Sans compte dans l'app** : le QR lu par l'appareil photo mène à la table ; « Garder ma soirée » s'affiche au retour ; après un code de reprise, « Garder ma soirée avec un compte ».
- **« Est-ce pour moi ? »** : pas de pourcentage sur un whisky ou un gin, seulement les trois sorties.
- **Premières minutes** : pas de question d'usage pour qui avait déjà l'app ; le palais d'un compte revient avant de juger qu'il est vierge.
- **Mode rafale** : retour direct à la caméra déjà ouverte.
- **Lisibilité** : boutons occupés lisibles en thème clair ; export qui dit son échec ; dictée et conteur défilants ; pastilles sans hauteur figée.
- **Retiré** : le décryptage moléculaire & science (débriefing, carte de la fiche de dégustation, « Science & Molécules » des accords).

### 🔧 Sous le capot
- Lecteur de QR robuste (démarrage de la caméra, « % » mal formé) ; fraîcheur des résultats jugée à l'horloge du serveur ; alerte sucre en cave ; animations d'attente resynchronisées ; verrous de la page web qui survivent au sondage.
- Essais ajoutés : comptoir (place gardée, un seul rejoindre, page web), reprise sans doublon, spiritueux, export en erreur, `didUpdateWidget`, QR mal formé, sucre en cave, premières minutes des habitués.
- Aucune migration, aucune fonction edge modifiée.

## [v1.19.0+92] — 2026-12-03 — Une app évidente pour tous

> Les quatre chantiers demandés par Flavien le 02/12 au soir, après la revue des 1.17 et 1.18 : finitions de la table, attentes animées, une app évidente dès les premières minutes, et le ménage des fonctions mortes.

### 🍷 Ce qui change pour vous
- **Les premières minutes, dans l'ordre** : âge, connexion, prénom, puis une question (« J'ai une cave » / « Surtout resto & achats » / « Les deux »), le palais de départ, et l'écran d'arrivée qui va avec ; le guide ensuite, jamais par-dessus. L'app ne se monte plus derrière l'écran du prénom.
- **« Est-ce pour moi ? »** : une étiquette photographiée en magasin dit tout de suite « Pour votre palais : X % » et pourquoi, avec trois sorties — Ajouter à ma cave, Je le bois maintenant, Juste vérifier. Sur « Ce soir », une cave vide propose « Vérifier une bouteille ».
- **Rejoindre une table sans compte**, aussi dans l'app installée ; slogan élargi au restaurant et au magasin.
- **Débutants** : les mots du goût expliqués par des sensations (citron, thé trop infusé, lait ou crème, vanille), dans l'app et sur la page de la table ; « Scanner ma première bouteille » sur une cave vide ; « Enregistrer & scanner la suivante ».
- **Dégustation Express** : un bouton Retour, la case Bouchonné ou défaut, plus de question en double ni de fausse page avant le premier tour.
- **Le sommelier** propose la suite (« Carafage ? », « Une autre idée ? », « Plus léger ? ») et des questions adaptées à une cave vide.
- **Radar** : « Vue simple | Détaillée » partout ; les vins goûtés de vos amis dans leur nuage.
- **Attentes** : les mascottes animées remplacent les ronds gris ; squelettes de chargement ; boutons verrouillés pendant leur travail (plus de double envoi).
- **Accessibilité** : contrastes corrigés, cibles de 44 dp, pastilles de couleur lettrées (R / B / Ro / Bu), lecteur d'écran (radar, garde, boutons), grands caractères sans texte coupé.
- **Vocabulaire unifié** (FR/EN/ES/IT) : Ouvrir une bouteille, Noter un vin, Demander au sommelier, Aide au choix / Donner son avis, Mes étagères, Parcours en 3 verres, Équilibre de ma cave, Lecteur / Co-gestionnaire…
- **Pépites remontées** : Amis & proches sur Ce soir et sous le palais ; Équilibre de ma cave dans le menu du + ; simulateur de garde dans la carte Garde de la fiche ; « Voir la fiche › » au journal ; un crayon par vin dans le détail d'un axe.
- **Retirés** : badges, bataille à l'aveugle, carte à gratter, scan « ardoise » (le comptoir reste, ouvert depuis n'importe quelle carte).

### 🔧 Sous le capot
- Aversions progressives partout (plus de falaise), douceur unique y compris pour les vins mutés ; tanins comptés sur les rouges seulement.
- Table : reprise de l'hôte (choix, plat, votes), pas de republication sans changement, scanner QR fiabilisé (lampe, Réglages, fragment), page web partielle à l'arrivée, coûts de scan-menu dédupliqués.
- Aucune migration, aucune fonction edge modifiée.

## [v1.18.0+91] — 2026-12-03 — La table en quatre temps

> La maquette `table_en_quatre_temps.html`, validée par Flavien le 02/12 avec six ajustements : un seul écran pour l'hôte, l'invité dans l'app et la page web — le choix en haut, « À table », puis « Ce soir, on boit ».

### 🍷 Ce qui change pour vous
- **Le choix de la table, en haut** : une bouteille mise en avant (couleur, appellation, « 71 % d'accord », pourquoi en une phrase, un visage par convive) ; les autres repliées sous « Autres choix », avec « À deux bouteilles ». Seul l'hôte prend la bouteille (« On prend celle-ci ») ; ensuite, pour tout le monde, **« Ce soir, on boit »** et un gros bouton « Noter ce vin ».
- **Seul, l'hôte invite d'abord** : le code et le QR tout de suite visibles, le lien à partager, ses amis à asseoir d'un geste.
- **« À table (n) »** : une ligne par convive (ses goûts en mots, son plat) ; toucher la sienne ouvre « Mes goûts et mon plat », « Je ne bois pas ce soir » compris ; l'hôte retire un invité depuis sa ligne.
- **Quand quelqu'un arrive**, ça se voit : « Arthur vient d'arriver à table », une vibration, sa ligne qui s'allume ; la pastille « En direct » dit que la table suit. Rien ne bouge si le téléphone coupe les animations.
- **Le même chiffre partout** : l'invité voit le classement que l'hôte a calculé et publié, dans sa langue.
- **Le radar de la table** : Rouges | Blancs, Vue simple | Détaillée (une personne à la fois, deux au plus) ; en détail, un ami assis montre le nuage de ses vins goûtés (partagés entre amis : la note, le vin, rien de personnel).
- **Les pénalités sont progressives** : un vin un peu tannique gêne un peu Camille, un vin très tannique beaucoup (plus de malus fixe).
- **« Inviter sur la carte »** sur toute carte scannée : choisir une bouteille ensemble, ou noter nos verres à plusieurs (le comptoir n'est plus réservé aux ardoises).
- **Rejoindre une table en scannant son QR**, depuis l'app.
- Fermer puis rouvrir la table garde le même code ; « Actualiser », chez l'invité, relit vraiment la table.

### 🛠️ Notes Techniques (Développeurs)
- **SQL** : `20261202050000_vins_goutes_entre_amis` (`vins_goutes_d_un_ami` : amis acceptés seulement, ni bloqué ni anonyme, sans notes écrites, lieu ni convives, rien des 48 dernières heures, 80 au plus) ; essai fidèle ; ajoutée au contrôle « blocage respecté partout ».
- **App** : `table_en_quatre_temps.dart` (`ChoixAffiche.duMoteur` / `.publie`, `CarteHerosDuChoix`, `LeChoixDeLaTable`, `AutresChoixDeLaTable`, `CarteAutreChoix`, `CeSoirOnBoit`, `EnTeteATable`, `LigneDeConvive`, mixin `ArriveesALaTable`) partagé par `MenuTableConsensusSheet` et `MenuTableConsensusGuestScreen` ; `en_direct.dart` ; `radar_de_la_table.dart` ; `scanner_de_table.dart` (`codeDeTableDepuisQr`) ; cache `MenuTableConsensusSheet._tablesOuvertes` ; `Aversion.partReveillee` (rampes confort → plein) ; `ScannedMenu.copie(ardoise:)`.
- **Dépendance** : `mobile_scanner` 7.5.0 (figée) ; Android en ML Kit non embarqué (`dev.steenbakker.mobile_scanner.useUnbundled=true`) ; libellé de la permission caméra iOS mis à jour (4 langues).
- **Page invité** (`web/table/table.js`, `table.css`) : même ordre, pastille « En direct », arrivées (bandeau, halo, « Nouveau », vibration après un premier toucher), « Ce soir, on boit », `prefers-reduced-motion` respecté ; 15 mots neufs × 4 langues.
- Retirés : « Consensus de Table Multi-Palais », « Harmonie », le « ≈ » du palais deviné à l'écran, les médailles du podium.
- Traductions : 50 phrases neuves en espagnol et en italien.

## [v1.17.0+90] — 2026-12-02 — Les amis à table, un « pour vous » plus juste, rien ne se perd

> L'audit du 01/12, lot 1 : la fiabilité hors ligne, la vidéo qui ne fait plus payer deux fois, les retours du terrain d'octobre et novembre, et la page des invités au niveau de l'app.

### 🍷 Ce qui change pour vous
- **Au restaurant, vos amis s'assoient d'un geste**, avec leurs vrais goûts ; ceux que vous ajoutez à la main apparaissent aussi chez les invités. Un invité retiré ne revient plus, et les convives vous suivent quand vous débouchez la bouteille.
- **Le « pour vous » est plus juste** : un vin loin de ce que vous aimez perd vraiment des points (un Barolo pour qui aime les rouges souples passe de 74 % à 60 %).
- **Le radar** : vos vins goûtés ont une forme — point, anneau, croix — lisible sans les couleurs ; toucher un axe ouvre son détail.
- **La carte** : les blocs du haut se replient quand vous descendez dans la liste.
- **La note de l'autre** attend la vôtre quand vous avez bu un vin ensemble.
- **Personnes bloquées** : la liste, et le déblocage, dans Profil → Compte et dans Amis.
- **Hors ligne, rien ne se perd** : une réponse perdue ne crée plus de doublon, une bouteille ajoutée sans réseau est remplacée partout par la vraie.
- **La page des invités** (sans l'app) : la question de l'âge, la mention de modération, et les mêmes cinq curseurs que l'app.
- En espagnol et en italien, tout est traduit.
- **Le sommelier ne se présente plus** à chaque réponse : l'écran vous a déjà accueilli.
- **Déboucher une bouteille ne bloque plus** sur certains vins (dégustation express, dégustation avec le sommelier, histoire du vin).
- **La cote est retirée pour l'instant** : la chercher coûtait près d'une minute et environ 0,11 $ par vin. La fiche ne montre plus que la valeur que vous avez saisie vous-même.

### 🛠️ Notes Techniques (Développeurs)
- **SQL** : `20261202020000_personnes_bloquees` (`mes_blocages`), `20261202030000_retirer_un_convive` (`retirer_de_la_table`, l'hôte seul), `20261202040000_couts_ia_par_le_serveur` (`noter_couts_ia`, service seul ; `app_config.couts_par_le_serveur` éteint jusqu'à ce que plus personne ne soit en 1.16). Essais fidèles pour chacune ; ligne de contrôle des coûts.
- **Fonctions** : `bloc_garde_ia.ts` — `avecLesCouts` enveloppe les six fonctions IA (coûts écrits par le serveur et rendus avec leur `id`, en-tête `x-chatmelier-client`) ; `update-wine-values` impose la recherche et insiste une fois.
- **App** : `ConvivesDeLaTable` (débouchage), `TableSessionService.retirerConvive`, `_asseoirAuServeur` ; `ExplicationDuScore` (hors des plages, −2 × poids × écart) ; `AvisDuVin`, `GlypheDuVin`, `WineTasteRadarChart.surAxe` / `axeTouche`, animation rejouée seulement si les valeurs changent ; `_Repliable` (carte) ; `AiPricingCalculator` connaît Gemini 4 ; un coût porteur d'`id` n'est plus renvoyé.
- **Page invité** (`web/table/table.js`) : porte de l'âge, modération, curseurs de `PalaisSaisi` (seuls les touchés partent, `palais` par famille), « Vins sucrés », lien App Store sans attente, sans session sur 400/429, plus de clé publique en `Bearer`.
- Lot 1.1 et 1.2 : file hors ligne (identifiants choisis par l'app, `_Attend`, reprise espacée), liens de connexion expirés, reprise d'un invité après Google/Apple, push, rappels en UTC ; vidéo (crédit gardé, analyse mise de côté, cote introuvable non comptée).
- **Correctifs de livraison** : `Grape.nomsDepuisJson` (les cépages en objets JSONB faisaient planter le débouchage en 1.16.0+89, ASYNC_UNCAUGHT du 01/12) ; `menu-chat` : rôle, carte et règles en `systemInstruction`, le message n'est que la question, règle « ne jamais se présenter ni dire bonjour » en 4 langues ; `chat` : plus de présentation au premier message ; `historiqueAvantLEchange` (une question posée avant la fin du chargement reste à l'écran) ; `MenuScanService.noterLesCoutsDeLaQuestion` (coûts de menu-chat par `couts[].id`, sans doublon).
- **Cote retirée** (Flavien, 02/12) : `coteActive = false` (`wine.dart`) — `valeurFiable` ne compte plus que la valeur saisie (fiche, tris, regroupements, exports) ; plus de bouton « Chercher sa cote », de badge ni de verdict qualité-prix ; `update-wine-values` (`COTE_ACTIVE`) répond sans appeler Gemini, déjà déployé le 02/12 (v24). Le code de la recherche reste.
- Essais : suite complète 1 821 verts.

## [v1.16.0+89] — 2026-12-01 — Choisir ensemble dans la cave, la carte des goûts, l'iPhone sur l'App Store

> Le 29/11, Axel, nouveau sur iPhone, n'a pu ni créer sa cave, ni ajouter une bouteille, ni lire une erreur : elles s'affichaient derrière les fenêtres, en anglais de base de données. Le 30/11, une revue ; le 01/12, un audit complet avant la sortie. Cette version porte les trois.

### 🍷 Ce qui change pour vous — corrigé avant la sortie
- **Un compte neuf marche du premier coup** : inscription par lien, code, mot de passe, Google ou Apple, chacune donne un profil et une cave ; si l'un manque, l'app le répare. Un nom est demandé à l'arrivée (plus de « User »).
- **Les erreurs se lisent** : devant la fenêtre ouverte, en une phrase, dans votre langue — jamais une exception.
- **Hors ligne** : une bouteille ajoutée sans cave ou sans réseau attend sur le téléphone et se range dès que possible, avec son lieu d'achat, son format, ses cépages et son meuble.
- **Vos dégustations sont les vôtres** : dans une cave partagée, celles des autres n'entrent plus dans votre palais, vos badges ni vos terroirs ; le journal montre « Toute la cave » ou les vôtres.
- **Changer sa note** après coup : votre palais suit, ce que vous aviez dit du vin reste.
- **Mes favoris** : le cœur d'un vin le range, en cave comme au journal ; un favori noté pèse une fois et demie dans la carte des goûts. Gardés au serveur.
- **Un verre, une ligne** : accepter une dégustation proposée par un ami complète la vôtre au lieu d'en ajouter une seconde ; on ne vous demande plus ce que vous avez déjà noté.
- **À table** : qui a l'app vient avec son vrai palais, dit sur son radar ; en express, le nez, le goût, puis la note.
- **Les lieux** : cinquante autour de vous, en une recherche ; « Tous (n) » pour chercher par nom.
- **La carte** : « Je ne lis qu'un vin : c'est une étiquette ? » ; les gestes de la carte et du comptoir, regroupés et nommés.
- **Importer sa cave** (Excel, CSV) : tout ce qui est coché est rangé. Jusqu'ici, au-delà de quinze vins, le reste était perdu sans un mot. Une panne ne double plus rien.
- **Partager ses caves** : une cave décochée n'est plus ouverte quand même, et le droit choisi l'emporte sur celui demandé. On n'ajoute que ses amis, ou qui l'a demandé.
- **Plusieurs comptes sur un téléphone** : chacun le sien — cave, journal, palais, corrections, file d'attente. Rien de ce qui n'était pas encore envoyé n'est perdu.
- **Vos aversions comptent** : « tanin » ne pesait rien dans le pourcentage d'une carte ; « framboise » passait pour du bois ; deux phrases sur les tanins comptaient double à table.
- **Le bon endroit** : Castilla y León n'est plus dans l'Asti, le Jurançon dans le Jura, Porto-Vecchio dans le Porto ; Château Lagrange n'est plus le Grange de Penfolds, ni Carillon de l'Angélus Château Angélus.
- **Le profil d'un vin** lit sa fiche entière (élevage, degré, proportions des cépages) ; « unoaked » n'est plus du bois, un Bandol rosé n'a plus de tanins, Crozes-Hermitage n'est plus l'Hermitage.
- **Supprimer son compte** efface tout, révoque Apple d'abord, et dit si Apple ne répond pas.
- **Votre vie privée** : l'annuaire des comptes est fermé (on ne vous trouve que par votre nom ou votre pseudo), bloquer quelqu'un défait tout ce qui vous relie, les questions au sommelier ne sont plus journalisées.
- **L'IA, avec votre accord** (iPhone) : avant le premier envoi, l'app dit ce qui part à Google (Gemini) et pourquoi ; on peut dire non, et changer d'avis dans Profil → Compte.
- **La carte, dans votre langue** : lue en anglais, en espagnol ou en italien, ses filtres de goût (« Fruity », « Mineral »…) et les questions du matchmaker ne trouvaient aucun vin par leurs mots ; ils les trouvent. Nombres et guillemets de chaque langue.
- **On lit tout** : le sommelier dans le thème clair comme dans le sombre, l'apogée sur la photo d'une bouteille, les titres de la carte (« Discuter avec la Ca… ») ; la première feuille d'un compte neuf passe devant le bouton « + » ; à table, « Rouges fruit croquant » ne s'affiche plus « Blancs minéraux ».
- Aucune publicité, aucun suivi, sur iPhone comme sur le site. Plus de mise à jour imposée : elle se propose, et se refuse.

### 🍷 Ce qui change pour vous
- **Continuer avec Apple** : sur iPhone, on se connecte avec son identifiant Apple, au-dessus de Google, en masquant son adresse si on le souhaite. Supprimer son compte révoque aussi l'accès donné à Chatmelier.
- **Signaler ou bloquer un membre** : depuis le menu d'un ami (⋮) ou une demande d'ami reçue. Une personne bloquée disparaît de vos amis, ne peut plus vous envoyer de demande, et n'en sait rien ; un signalement est lu sous vingt-quatre heures.
- **La carte des goûts, sur le radar** : votre radar n'est plus un polygone mais un nuage de chaleur tiré de vos vins notés — sombre là où les vins vous ont moins plu, doré là où vous les adorez, pâle là où aucun vin ne le dit encore. Les couleurs se calent sur vos propres notes : le nuage ne sature jamais, que vous ayez goûté deux vins ou deux cents. Vos vins y sont placés en brin serré le long de chaque axe, verts s'ils vous ont plu, ambre s'ils vous ont laissé tiède, rouges sinon (les quarante derniers en points, les plus anciens en grains). On peut préférer les vins peu boisés et aimer encore les très boisés : le nuage le montre, et les tuiles sous le radar le disent (« 1–4 · 7–9 ») ; touchez-en une pour lire ce que vos vins disent de l'axe.
- **Les accords en tiennent compte partout** : un vin dans ce qui vous plaît n'est plus compté loin de vos goûts parce qu'il est loin de votre point préféré — dans le pourcentage d'une carte, à la table des amis, dans la cave. Votre palais envoyé à table emporte ces plages.
- **À goûter pour préciser votre carte** : sous le radar, trois vins qui devraient vous plaire et ne ressemblent à aucun des vôtres — d'abord dans votre cave, sinon parmi deux mille vins connus (« un Gattinara : moins boisé que Barolo 2015 »).
- **Placer un vin soi-même** : dans le détail d'un axe, touchez un vin mal placé pour le mettre où vous l'avez senti ; votre carte et vos accords suivent.
- **Le bois, quand on ne le connaît pas** : si l'élevage d'un vin n'est connu ni par sa fiche, ni par son appellation, ni par son étiquette, le questionnaire demande « Son bois, vous l'avez senti ? » (pas senti, discret, marqué) ; la réponse place le vin sur votre carte et instruit votre palais.
- **L'étiquette lue pour l'élevage** : Crianza, Reserva et Gran Reserva (Espagne), Riserva (Italie), Garrafeira (Portugal), « élevé en fût », « barrique », « oak aged » — et « non boisé », « unoaked », « cuve inox ». Le Médoc a son élevage.
- **Partager et comparer** : l'image de votre empreinte montre le nuage ; la comparaison de deux palais dit, axe par axe, où vous vous retrouvez (« Boisé : 3–4 pour vous deux »).
- Sur iPhone, une unité publicitaire manquante ne montre plus jamais une pub d'essai de Google.
- **Choisir ensemble dans la cave** (Cave → « Choisir ensemble ») : la table du restaurant, sur vos bouteilles. Vos amis la rejoignent par le code ou le QR, avec ou sans l'app ; chacun donne son avis au matchmaker et dit ce qu'il mange, et les trois bouteilles qui vont le mieux à tous s'affichent chez chacun. À accord égal, une bouteille à son apogée passe devant une trop jeune, et la raison le dit. « On ouvre celle-ci » : vos invités la notent d'un geste, vous la débouchez — elle sort du stock et entre au journal. Vos amis s'assoient aussi d'un geste avec leur vrai palais, présents ou non. Ni le prix payé ni le nombre de bouteilles ne quittent votre téléphone.
- Remplace l'« Accord Multi-Palais » de la cave, qui ne connaissait que les convives saisis sur votre téléphone.
- À la table du restaurant aussi, un convive ajouté à la main l'est avec un style déclaré (« Blancs tendres ou doux » en plus), qui compte pleinement, comme les curseurs de la page invité.

### 🛠️ Notes Techniques (Développeurs)
- *Après la 89, serveur seul (02/12)* : **Gemini 4 Hydrogen** pour toutes les tâches Flash (`20261202013000`, tarifs Neon/Carbon/Argon notés). **Console nominative rallumée** (`20261202014000`, retour « je ne vois plus les noms ») : la phase de test continue, à éteindre à la sortie publique ; le contrôle d'après déploiement ne vérifie plus que `ia_session_obligatoire`. **Cote à la demande** (`update-wine-values`) : la consigne impose la recherche Google et insiste une fois si le modèle n'a pas cherché (0 recherche sur 4 en 45 jours) ; le vin passe en JSON nettoyé ; la nuit, un seul appel. **iPhone** : `ios.yml` sur `xcode-27`, refus d'un SDK < 27 (ITMS-90725, exigé à partir d'avril 2027).
- **Déploiement** : `.github/workflows/supabase-deploy.yml` (migrations et fonctions, à blanc par défaut, plan vérifié par `tool/ci/supabase_deploiement.py`) et `android.yml` (analyse, essais, signature, symboles, Play Store). Migrations 001 à 080 dans `supabase/migrations_archive/` ; les bancs lisent les deux dossiers et tournent sur Postgres 17, la version de la production. La coupure de la pub est une migration (`20261201233000`). L'analyse ne rend plus aucune remarque.
- *Audit du 01/12, lot 0.* **SQL** : 082 (inscriptions réparées : `nom_de_depart`, `assurer_mon_compte`, adhésion automatique, conversation sans cave) ; 083 (invitations durcies — `entrer_par_invitation` —, écritures directes fermées sur `friendships`, `user_notifications`, `cellar_access_requests`, `est_bloque` partout, `accorder_acces_cave` / `repondre_acces_cave`, annuaire fermé — `peut_voir_le_profil`, `pseudo_disponible`, `pseudo_unique` —, purge complète, journaux sous son nom, phase de test refermée, `accepter_degustation` fusionnée, `vins_favoris`, `palais_utilisateur.corrections`, `suites_de_scan`, plafonds des tâches chères, ménage de nuit replanifié). **Essais** : `tool/base_jetable/base_fidele.sh` (le vrai schéma de production, les droits exacts du SQL Editor), `essais/083_durcissement.sql`, `fidele/essais/083_durcissement.sql`, `tool/essai_apple/essai.py`.
- **Fonctions** : `tool/fonctions/bloc_garde_ia.ts`, recopié dans les six fonctions IA — session obligatoire sauf `ia_session_obligatoire = false` explicite, quota illisible = 503, images jugées sur leurs octets (JPEG, PNG, WebP ; 5 Mo, 12 Mo), corps borné, aucune erreur interne rendue. `scan-label` : suite liée à la personne et à usage unique (`SCAN_SUITE_HMAC_SECRET`, sinon la clé de service), catalogue d'abord. `taches-ia` · cépages : données isolées, noms filtrés, cache commun seulement si une recherche a lu une page. `revoquer-apple` : identité et `sub` vérifiés. `envoyer-push` : `x-push-secret` (Vault `push_secret` et `PUSH_SECRET`). `config.toml` : `verify_jwt` par fonction.
- **App** : `pub_compilee.dart` et `tool/pub_ios.py` (la pub iPhone, d'un geste), `PrivacyInfo.xcprivacy`, `InfoPlist.strings` en quatre langues ; âge → consentement → suivi → SDK ; `message_derreur.dart` (`messageDErreur`, `ErreurDite`), `messages_devant.dart` ; `compte_complet.dart`, `PorteDuNom` ; `NettoyageDeSession` (coffre par compte), `OfflineAction.userId` ; `monIdentifiantProvider`, `mesDegustationsProvider` ; `version_disponible.dart` (remplace `garde_de_version.dart`) ; `FriendsRepository` par fonctions seulement ; `Aversion` (auth/domain) ; `WineWorld` par mots entiers et par pays (comparé sur 289 fiches et 4 197 noms) ; `TastingEntry.enVin` (fiche entière), `ProfilDuVinDeCave.duCepage` (104 cépages ajoutés) ; `ImportDeCave` ; `client_qui_rejoue.dart` ; `nearby_places_service.dart` (Photon, Overpass, Nominatim).
- **L'accord de l'IA** (`shared/services/accord_ia.dart`, App Store 5.1.2(i)) : iPhone seulement, par compte et par téléphone ; `FonctionsIa.appeler`, `analyzeMenuPages`, `askMenuSommelier` et le chat l'attendent, les travaux de fond (`enFond`) s'abstiennent sans le demander ; `ReponseIa.aDire`. Test : `test/shared/accord_ia_test.dart`.
- *Vu en préparant les captures des magasins* : `MenuWine.aLeGout` (les mots de `GOUTS` de scan-menu, quatre langues, sans accents) à la place de `tags.contains('fruité')` dans les filtres et le matchmaker — essai `gouts_dans_les_quatre_langues_test.dart`, qui lit le code de la fonction ; `guillemets`, `aUneDecimale` (langue.dart) ; `PalaisSaisi.archetype` lit les couleurs ; `useRootNavigator` pour le palais de départ.
- **Android** : `allowBackup=false`, règles d'extraction, plus d'alarme exacte, plus de version publiable signée de la clé de développement, plus de clé Gemini au build.
- `CarteDeLaCave` (menu_scan/domain) : la cave en `ScannedMenu(cave: true)` — vins en stock, une fois chacun, sans spiritueux ni mutés, profil estimé par `ProfilDuVinDeCave` et `DouceurDuVin`. `MenuWine.maturite` / `aBoireDes` (JSON `maturite`, `a_boire_des` ; `k` dans le QR hors ligne). `MenuTableMatcherEngine.bonusDeMaturite` départage l'ordre sans toucher au pourcentage, `phraseDeMaturite` complète la raison ; un vin de carte n'a pas de maturité.
- *Carte des goûts* : `CarteDesGouts` / `AxeDeLaCarte` (auth/domain) — régression à noyau (largeur 1 point) des notes du journal sur la place de chaque vin (`ProfilDuVin.deLaCave` au jour bu), le palais appris comme a priori là où aucun vin ne parle ; seuil = moyenne − 0,25 (6,5–8) ; plages, phrase. `PalaisDeFamille.zones` + `ecartA` (distance à la plage la plus proche + 0,3 × écart au point préféré ; sans plage, comme avant) et `plait` ; `TasteProfile.zonesPalais` (`zones_palais`), axes renseignés par trois vins au moins, reportés par `zonesDuPalaisSyncProvider` (profil, radar, journal). `ecartA` remplace `v − valeur` dans `MenuTableMatcherEngine`, `GuestMatcherEngine` et `ExplicationDuScore`. Radar : `DensiteDAxe` (plaisir normalisé par `CarteDesGouts.plaisirsDuNuage` — 10e et 97e centiles, puissance 1,5 —, présence, vins du plus ancien au plus récent), nuage en maillage de triangles colorés par sommet (`drawVertices`, palette `CouleursDuPlaisir`), vins en brin serré ; le polygone, ses moustaches et ses plages ne se dessinent plus quand le nuage est là. `RadarChartDataset.plages` (palais d'un ami), `LegendeDuRadar(densites:, plages:)`, `DetailDeLAxeSheet`. `TastingEntry.cepages` (lus de `wines.grapes`). Tests : `test/features/auth/carte_des_gouts_test.dart`.
- *Suites de la carte* : `ExplorationDeLaCarte` / `VinAExplorer` / `VinCandidat` (nouveauté = écart quadratique moyen au vin goûté le plus proche, tous axes ensemble ; attendu = plaisir relatif ; écarté seulement là où des vins ont déplu ; un vin par appellation), places des vins connus calculées par `compute` (`aExplorerProvider`) ; `TerrainCommun` ; `CorrectionsDeLaCarte` (SharedPreferences, `correctionsDeLaCarteProvider`, clé `CarteDesGouts.cleDuVin`) prises par `CarteDesGouts.pour/zones` (`VinSurLAxe.cle`, `corrige`). `ProfilDuVinDeCave.mentionDElevage` et `elevageConnu` ; `ReponsesDuConvive.boise` / `oublier`, `TastingQuestionnaireResult.oak` (mesure `oak` pour le palais, correction de carte pour le palais principal). `AdMobConfig` : en production, pas d'identifiant iOS = pas de pub. Tests : `test/features/auth/carte_des_gouts_suite_test.dart`.
- *Mesure* : `Usage.trace` (shared/utils) à l'ouverture de trente fonctions ; `tool/feedback.sh --usage [jours]` (par fonction : fois, personnes, plateformes ; et les fonctions jamais ouvertes) et `--couverture` (cépages et élevage connus des vins goûtés et du catalogue, jugés par le code de l'app : banc `test/_bench/couverture_des_vins_test.dart`).
- *App Store* : `AuthRepository.signInWithApple` (`sign_in_with_apple` 8.2, nonce SHA-256 → `signInWithIdToken(OAuthProvider.apple)`, nom reporté dans les métadonnées à la première connexion) et `_revoquerApple` à la suppression du compte (fonction edge `revoquer-apple` : secret client ES256 signé avec la clé .p8, `/auth/token` puis `/auth/revoke`) ; droit `com.apple.developer.applesignin`. ATT : `app_tracking_transparency` demandé avant le SDK des pubs (`NSUserTrackingUsageDescription`). `LiensDesStores` / `lienAppStoreProvider` et `web/table/table.js` lisent `app_config.liens_stores.app_store` : la page invité et la bataille à l'aveugle mènent à l'App Store dès qu'il est posé, sans nouvelle version (l'ancien lien d'App Store inventé et le mauvais identifiant Android sont retirés). Migration 081 (`blocages`, `signalements`, `bloquer()`, `demander_amitie` refuse sans le dire entre personnes bloquées ; GRANT explicites, Supabase n'en donnant plus d'office aux nouvelles tables depuis le 30/10) ; `FriendsRepository.bloquer/signaler`, `SignalerOuBloquer` (amis, demandes reçues, boîte de réception) ; `AccordDesConditions` sous la connexion et l'inscription ; CGU (section « Respect entre membres », version anglaise) et confidentialité (Apple, ATT, signalements) du site ; `tool/feedback.sh --signalements`. Tests : `test/features/sortie_app_store_test.dart`, `tool/base_jetable/essais/081_moderation.sql`.
- `ChoisirEnsemble.ouvrir` (cellar/presentation) ; `GuestMatcherSheet` supprimée (`GuestMatcherEngine` reste). Aucune migration : les tables de restaurant (038, 054, 057) servent telles quelles, et la page invité web lit « La cave de … » comme un nom de lieu. Tests : `test/features/menu_scan/choisir_ensemble_cave_test.dart`.

## [v1.15.0+88] — 2026-10-23 — Déguster depuis la carte

> La soirée du 22/10 au Vagabond (Londres), deux personnes, vingt et un verres, trente-huit retours : la carte scannée savait tout des verres commandés, et il a fallu photographier chaque étiquette pour les déguster ; les notes ne sont jamais arrivées au journal ; « trop puissant » rendait plus amateur de vins puissants.

### 🍷 Ce qui change pour vous
- **Mes verres** : sur une carte scannée, le verre de chaque vin le met dans « Mes verres » (aussi depuis sa fiche : « Je le goûte »). Avec qui et le format se choisissent une fois pour la soirée ; un verre touché ouvre ses questions directement — ni photo, ni formulaire. Le lieu est celui de la carte, les cépages aussi ; l'ami qui a l'app reçoit chaque verre à noter. La liste survit à l'app fermée.
- **Les notes arrivent au journal** : la note, le défaut et les arômes du questionnaire complètent la dégustation (le 22/10, vingt et une sont restées « Non noté »). Une bouteille défectueuse s'affiche « Défaut », sans note.
- **« Trop » et « pas assez » dans le bon sens** : un palais déjà du bon côté est confirmé, il n'est plus tiré vers le vin ; une déception dont vous avez dit la cause n'éloigne plus les autres axes.
- **Le questionnaire** : d'abord qui goûte et comment (Express ou Sommelier, retenu), puis les questions seules, en plein écran. Trois questions « pour vous » au lieu d'une, la quatrième sous « Aller plus loin » ; jamais le boisé d'un rosé ou d'une bulle ; « Décrire le vin » toujours ouvert en Sommelier ; « Quel moment idéal » retiré.
- **La fin d'une dégustation** : le défaut en grand ; l'acuité sensorielle en tête ; ce que vous avez bien vu, manqué ou cherché à côté, sans clic ; « Ce que ce verre a appris à votre palais », axe par axe, animé ; « D'où viennent ses goûts » replié.
- **Noter un vin bu dehors** : lieu, avec qui, le vin, le format — puis « Déguster ». La note et la gorgée ne sont plus demandées deux fois ; « X recevra ce vin à noter » est dit avant ; la photo et la saisie s'expliquent.
- **Une invitation à noter** ouvre les questions directement, vin figé, sans proposer d'inviter en retour celui qui vous a invité ; une fois noté, elle dit « Noté · 8/10 ».
- **Ce soir** : la cloche des notifications ; un bandeau « Caro vous invite à noter » ; « Rejoindre une table » et « Noter un vin bu dehors » en haut ; « Au bar » retiré — une ardoise se scanne comme une carte.
- **Les notifications** : l'autorisation est redemandée (une fois par semaine au plus) tant qu'elle manque, au moment d'une invitation à noter ; le bouton de test la demande, et dit si le téléphone la bloque. Sur iPhone, l'écran des notifications disait toujours « Autorisation accordée » et cachait « Autoriser » : la demande d'Apple ne pouvait jamais venir (Caro, 23/10) ; il dit désormais la vérité. Une permission refusée, que l'iPhone ne redemande jamais, se rouvre par « Ouvrir les réglages », et le téléphone s'inscrit aux push dès le retour dans l'app.
- **Les retours partent en arrière-plan** : l'écran se ferme tout de suite, réseau ou pas.
- **Les étiquettes lues plus vite** : le vin lu s'affiche dès que l'étiquette est lue (environ cinq secondes au lieu de quinze), la description — notes, cépages, garde — arrive pendant qu'on vérifie le millésime ; mêmes consignes, mêmes modèles, même fiche. La photo n'est plus décodée en pleine taille sur le téléphone (deux secondes, écran figé), elle part pendant la lecture, et les pages d'une carte se préparent ensemble, hors de l'écran.
- **Les cépages qu'on ne connaît pas, cherchés sur le web, une fois pour tous** : un vin bu dehors, un verre de la carte ou une invitation sans cépages les fait chercher pendant qu'on répond — le cache commun d'abord, puis les fiches du catalogue, puis le web ; ce qui est trouvé sert au suivant, sans rien payer. Rien n'est deviné : un vin introuvable reste sans cépages.
- **Les vins sans cépages** : le cépage écrit dans le nom compte (un « Ungrafted Cinsault » n'est plus lu comme un cabernet de la Maipo, ni un Tannat à 0,55 de tanins) ; le Muscat est connu ; Riesling, Muscat, Gewurztraminer et Albariño sont lus sans bois.
- **Opportunités de cave** : trois styles de vin absents de votre cave et très différents de ce qu'elle contient (et l'un de l'autre) — un vin de voile, un nebbiolo, un riesling… —, chacun avec ce qui le rend singulier, le style de votre cave qui s'en approche le moins mal, ce qu'il m'apprendrait de votre palais, et trois vins pour le goûter. Puis **votre angle mort** (ce que le palais ignore et qu'aucune bouteille ne lui dirait), **votre cave en styles**, et les conseils d'équilibre (couleurs, bulles, apogées). Jamais un style qui heurte une aversion déclarée.
- **Une base de 2 200 vins connus** dans 300 appellations du monde : les cépages des cuvées qui les fixent (Château Margaux, Gran Reserva 904, Grange, Masseto, Cristal, Musar), sinon ceux de l'appellation pour la couleur du vin. Sur le catalogue du 23/10, 239 des 267 vins ont désormais des cépages (198 n'en avaient aucun) ; une cuvée connue ne déclenche plus de recherche sur le web.
- Corrigé en chemin : la liste « Les bouteilles qui m'apprendraient » suit la famille du radar ; « palais connu à 0 % » nomme la famille ; un bâtiment voisin n'est plus proposé d'office comme lieu ; moins d'émoticônes dans les titres et les explications.

### 🛠️ Notes Techniques (Développeurs)
- *Journal* : `TastingQuestionnaireSheet.tastingLogId` (+ `notesDeja`, `lieu`, `invitePar`, `demarrerDirectement`, `onNote`, `initialIsExpress` nullable) ; `complementDuJournal` ; `DegustationRapide.completer` (fusion dans l'action en file si la ligne attend, sinon mise à jour, sinon `OfflineActionType.updateTasting`) ; la synchro hors ligne d'un vin bu dehors transmet `fault`, `rating_scale`, `is_blind`. `LigneDuQuestionnaire.note` nulle avec un défaut.
- *Palais* : `ApprentissageDuPalais` (jugement d'un côté ; déception expliquée) ; `ProfilDuVinDeCave` lit le cépage du nom ; `QuestionPourVous.ordre` / `dEmblee` / `sansBoisPour`. Rejeu de la soirée : `test/features/auth/soiree_vagabond_test.dart`.
- *Carte* : `SoireeDeVerres` / `VerreDeLaSoiree` (domaine), `VerresDeLaSoireeStore` et `verresDeLaSoireeProvider` (par carte et lieu), `MesVerresSheet` ; rejeu : `test/features/menu_scan/soiree_au_vagabond_test.dart`.
- *Notifications* : `InvitationsNotees`, `noterUneInvitation`, `invitationsNoteesProvider` ; `NotificationsPush.permises()` ; `NotificationPrePermissionDialog.auBonMoment` hebdomadaire tant que non permis.
- *Retours* : `RetoursEnAttente.deposer(attendreLEnvoi: false)`.
- *Scan d'étiquette* : `scan-label` en deux temps (`etape: 'lecture'` puis `'description'` avec une suite signée HMAC, dix minutes, un seul quota) ; sans `etape`, comme avant (versions d'avant la 88). Écriture au catalogue après la réponse (`EdgeRuntime.waitUntil`). App : `analyzeBottleImage(onLecture:)`, `LabelImageOptimizer.optimiserEnArrierePlan` (isolat), photo du formulaire hors cave à 2048 px. Banc local : `tool/essai_scan/essai.sh` (edge runtime, faux Supabase et Gemini).
- *Cépages* : migration **080** (`cepages_des_vins`, lu et écrit par la seule fonction ; plafond `cepages`) ; `taches-ia`, tâche `cepages` (cache → catalogue → recherche Google) ; app : `CepagesDuVin`, `TastingQuestionnaireSheet.cepagesAVenir` (attendus trois secondes au plus, les questions ne changent pas en route), `VinBuDehors.cepages`.
- *Vins connus* : `lib/features/cellar/domain/vins_connus/` — `AppellationConnue` (encépagement par couleur, `generique`), `VinConnu` (cépages du dominant au moindre, `de` exigé quand le nom seul est ambigu), `VinsConnus.trouver` / `appellation` / `cepagesPour` (index par mot-clé, couleur compatible, appellation de la fiche qui contredit, pays). `ProfilDuVinDeCave` : cuvée → cépage du nom → appellation (pondérés 1, ½, ⅓…) → `WineWorld` ; soixante cépages de plus dans ses tables. `CepagesDuVin` répond sans réseau pour une cuvée connue. `WineWorld.memePays` : Suisse, Liban, Géorgie, Maroc.
- *Opportunités* : `StylesDeVin` (29 styles sur neuf dimensions : les six axes du palais, l'aromatique, la bulle, l'oxydation ; classement par lieu en Europe, par cépage ailleurs) ; `OpportunitesDeCave.analyser` (point le plus éloigné, un style singulier au plus, prime au gain de frontière et à l'angle mort, aversions écartées) ; `CellarGapAnalyzerSheet` réécrit. Tests : `vins_connus_test.dart`, `opportunites_de_cave_test.dart`.
- *Bloc commun des modèles (six fonctions)* : le niveau de réflexion retenu l'est pour un modèle **et** un niveau demandé — il l'était par modèle seul, si bien qu'un réglage changé dans la console n'agissait pas tant que la fonction vivait, et qu'une tâche en « low » imposait son niveau aux autres (essai en production du 23/10).
- *Serveur* : 078 (lecture de ses propres photos pour l'upsert, format `native`) et 079 (lecture des palais pour l'analyse), appliquées le 22/10 ; **080** et six fonctions à recoller.

## [v1.14.0+87] — 2026-10-21 — La pub paie l'IA, le reste est gratuit

> Étude du 21/10 (« vivre de la publicité, sans version payante ») : chaque personne active coûtait plus d'IA qu'elle ne rapportait de pub. Désormais, la pub paie l'IA ; tout ce qui n'en demande pas reste gratuit et sans pub.

### 🍷 Ce qui change pour vous
- **Le sommelier** : cinq questions offertes chaque jour ; au-delà, une courte vidéo choisie en ouvre huit de plus.
- **Au restaurant, une vidéo pour la soirée** : la vidéo qui lit la carte ouvre aussi, pendant quatre heures, les questions sur la carte. Une carte rouverte ou celle du lieu : trois questions offertes, puis une vidéo pour la soirée.
- **La cote d'un vin** : trois recherches offertes par jour, puis une vidéo par recherche (chacune est une recherche payante sur le web).
- **Jamais au détriment de la personne** : sans vidéo disponible (réseau du restaurant, web), le geste passe ; une vidéo se choisit, toujours après avoir dit ce qu'elle ouvre.
- **Une carte « Annonce » discrète dans le Journal**, toutes les douze dégustations — jamais à table ni parmi les vins recommandés (activée depuis la console, une fois les blocs AdMob créés).

### 🛠️ Notes Techniques (Développeurs)
- *App* : `ReglagesDeLaPub` (`app_config.politique_pub`, copie sur le téléphone, valeurs par défaut sans la migration), `CreditsIa` (compteurs du jour par compte, soirée qui passe minuit), `PasserParUneVideo` (offert → vidéo choisie → crédit ; sans pub possible, le geste passe), `AnnonceNative` (gabarit « small », mesure `native`, revenu par impression). Console : section « Publicité et IA offerte » (interrupteur des vidéos, quantités offertes, blocs natifs) et interrupteur des push.
- *Push, après coup* : configuration publique de Firebase en ressources Android au build (le SDK natif démarre avec le processus : un push reçu app fermée), `duplicate-app` repris côté Dart ; l'avis d'activité de cave (075) écrit dans la langue du téléphone du destinataire. Vu à l'émulateur : Firebase démarre, l'inscription n'attend que la 075.
- *Serveur* : migration **077** — plafonds par jour baissés (garde-fous : carte 12, chat 30, questions 40, cote 10), `politique_pub`, eCPM estimé du format natif, la console sait régler `politique_pub` et `push`. Essai de la 052 lu dans la configuration plutôt qu'en dur.

## [v1.13.0+86] — 2026-10-21 — Les notifications push

> Décision de Flavien (16/10) : « des notifications push réelles tout de suite », à commencer par « Caro a ajouté des bouteilles à votre cave », au moment exact.

### 🍷 Ce qui change pour vous
- **Les notifications push** : quand un proche ajoute des bouteilles à une cave que vous partagez, vous demande en ami, accepte votre demande, demande à voir votre cave, vous invite à noter un vin ou note une dégustation pour vous — sur l'écran verrouillé, dans votre langue. Une seule alerte par demi-heure pour une série d'ajouts (« Caro a ajouté 6 bouteilles à « London » »).
- **Rien la nuit** : les heures calmes de vos réglages valent aussi pour les push ; chaque type se coupe dans Profil → Notifications.
- **Le toucher ouvre le bon écran** : la cave concernée, vos amis, ou la boîte des notifications. App ouverte, un bandeau « Voir » au lieu d'une alerte.
- **La permission, au bon moment** : demandée une fois, juste après une demande d'ami, une amitié acceptée ou une cave partagée — plus jamais au hasard.

### 🛠️ Notes Techniques (Développeurs)
- *Serveur* : migration **075** — `appareils_push` (accès par `enregistrer_appareil_push` / `oublier_appareil_push`, droits explicites : changement Supabase du 30/10), `user_notifications.par_le_serveur` et `pousse_le` (un client ne peut ni se dire serveur ni marquer un envoi), envoi par pg_net vers la fonction **`envoyer-push`** (FCM HTTP v1, jeton Google signé RS256, textes en quatre langues, heures calmes et préférences de chaque appareil, pastille des non lues sur l'iPhone, jetons morts oubliés), activité des caves partagées par déclencheur (une notification par demi-heure, complétée). Interrupteur : `app_config.push.actif`. Essais : base jetable (075) et edge runtime local avec faux Google et faux Firebase (`tool/essai_push/essai.sh`).
- *App* : `NotificationsPush` (firebase_core 5, firebase_messaging 17 — jeton d'enregistrement classique, `getToken` étant déprécié au profit des FID), options Firebase passées au build (`~/.chatmelier/firebase.env`, secrets du workflow iPhone), `aps-environment` sur l'iPhone ; demandes et acceptations d'amitié par `demander_amitie` / `accepter_amitie` (074, Q1b), l'ancien chemin en relais si la fonction manque.

## [v1.12.0+85] — 2026-10-21 — Un palais par famille

> « Le radar suffit-il pour connaître un palais ? » (Flavien, 19/10) — non : il disait « moyen » de qui aime les blancs légers et les rouges puissants, ignorait la douceur et l'âge, et demandait six curseurs pour l'apprendre. Avec la revue du 20/10 et la 84 (jamais distribuée, ses nouveautés sont plus bas).

### 🍷 Ce qui change pour vous
- **Deux palais : les rouges, et les blancs, rosés et bulles.** Chaque famille apprend à part ; le radar, la carte du profil, l'empreinte et la fiche d'un ami ont un choix Rouges / Blancs.
- **Les axes qui comptent** : fraîcheur, douceur, corps, tanins (rouges), boisé, évolution — cinq par radar. La douceur arrive (le Sancerre détesté de qui aime les vins tendres n'est plus « taillé pour vous ») ; l'âge d'un vin se lit sur son millésime (une Gran Reserva n'est plus l'égale d'une Crianza de l'année). Le fruit, les épices et la minéralité deviennent des étiquettes : les arômes que vous citez le plus.
- **Une question au lieu des curseurs** : « Ses tanins, pour vous ? » — trop, juste, pas assez —, sur l'axe que votre palais connaît le moins, là où le vin tranche. Le reste se précise si l'on veut ; décrire le vin reste possible, replié, et un curseur qu'on ne touche pas ne compte plus. La Gorgée pose la même question ; le moment ne se suppose plus.
- **Le palais de départ et la page invité en mots simples** : sec ou doux, rond ou vif, léger ou puissant, tanins souples ou fermes, sans bois ou boisé — pas de vins à connaître. Un curseur pas touché ne déclare rien. Nouveau point de départ « Blancs tendres ou doux », nouvelle aversion « Vins sucrés » ; « Personnaliser » déclare un point de départ au lieu de réécrire le palais appris.
- **Comparer deux palais honnêtement** : famille par famille, sur ce qu'on sait des deux seulement (« Affinité à venir » plutôt qu'un 99 % inventé), les goûts partagés, les écarts dits à la personne (« Caro aime les blancs plus doux que vous ») et un vin pour le duo.
- **L'empreinte partagée** : celle des rouges ou des blancs ; « J'aime les tanins fermes et les rouges puissants » — un goût franc d'un côté comme de l'autre (« les blancs sans bois »).
- **Les scores des cartes** : chaque vin face au palais de sa famille ; la couleur, la région ou le cépage ne suffisent plus à faire un « Taillé pour vous ».
- **Plus rapide** : la cave triée par « Prêt à boire », le profil et les badges ne figent plus l'écran — la fenêtre de garde de chaque vin se calculait des milliers de fois par tri, les badges près de trois secondes pour une grande cave ; les vignettes en chargement ne tournent plus, et une photo n'est plus redécodée à chaque affichage.
- Corrigé en chemin : une déception poussait d'autant plus un axe qu'il était proche du vin ; l'invite du sommelier prêtait à tout proche peu connu « un seul vin (un blanc) » et la Galice.
- **Vos retours (17-19/10)** : un balayage dans le Journal demande confirmation avant de supprimer une dégustation ; la carte d'un restaurant se range du plus au moins « pour vous » (ou dans l'ordre de la carte, au choix) ; le rappel « À consommer avec modération » en pied de connexion et de profil ; « Bavette steak » en anglais ; un gin n'est plus placé au centre de Londres — « London Dry » est un style, pas un lieu.
- **Les % des cartes dès le palais de départ** : « Profil à compléter » ne s'affiche plus quand le palais déclaré ou appris suffit.
- **La cave plus lisible et plus fluide** : « À boire vite · d'ici 2027 » au lieu des années d'une apogée déjà passée ; les sections groupées se construisent au fil du défilement, et la recherche ne refait plus filtre, tri et regroupement à chaque frappe.
- **Les vidéos s'annoncent** : le bouton d'analyse d'une carte le dit (« courte vidéo ») ; au-delà des 30 premières étiquettes, Chatmelier demande avant d'en lancer une, et l'on peut saisir le vin à la main. La vidéo est chargée dès l'ouverture de l'écran, pour être prête au restaurant.
- **Le chenin de Loire** (Vouvray, Montlouis, Savennières…) est supposé élevé en foudre ou vieux bois, plus en barrique neuve : un Vouvray ordinaire n'apprend plus le boisé à votre palais.

### 🛠️ Notes Techniques (Développeurs)
- *Modèle* : `TasteProfile.palais` / `observationsPalais` (JSON `palais`, `observations_palais`) ; `avg…Preference` et `axis_observations` figés, repris par famille (`valeurPalais`, `observationsSur` : part selon les couleurs aimées, les tanins en entier aux rouges). `PalaisDeFamille.connaissance` sur les axes du radar (`AxesDuPalais.duRadar`).
- *Apprentissage* : `ApprentissageDuPalais` — « pour vous », défauts nommés, bouche décrite, demi-pas déduit d'un vin aimé, axes sûrs (millésime, douceur écrite) ; registre `axe:<famille>:<axe>`, annulable.
- *Vin* : `ProfilDuVin` (cave et carte), `DouceurDuVin`, `EvolutionDuVin`.
- *Moteurs par famille* : explication du score, table (`GuestProfile.palaisPour`, `palaisDistants` envoyés avec le convive, `radar` gardé pour les hôtes d'avant), accueil, frontière, angle mort, carte des terroirs, parcours ; archétype lu sur les palais par famille.
- *Questionnaire* : `QuestionPourVous`, `ReponsesDuConvive.jugements` / `decrits`, `TastingQuestionnaireResult.jugements` ; `PalaisSaisi` (domaine) pour l'accueil, la page invité et les convives de démonstration.
- *Historique* : instantanés par famille (`rouge:tannin`), dérive continue avec ceux d'avant. *Palais distant* : un palais appris par famille n'est plus « vierge ».
- *Traductions* : espagnol et italien à jour (4 069 phrases).
- *Publicité* (modèle économique, phase 0) : `ProposerUneVideo` (une vidéo récompensée se choisit, règle d'AdMob) ; `AdMobService.assurerUnePubPrete` (vidéo périmée après 55 min remplacée, préchargée à l'ouverture des écrans de scan) ; « Vidéo indisponible : <emplacement> » journalisé, pour mesurer le revenu perdu.
- *Serveur* : migration 074 (sécurité des caves, appliquée le 18/10) et ses essais versés au dépôt ; `tool/verifier_droits_des_tables.py` (tables sans `GRANT`, changement Supabase du 30/10).
- *Journaux* (revue du 20/10) : chaque ligne part avec son identifiant ; un doublon refusé (23505) est tenu pour rangé — chaque ligne arrivait deux ou trois fois, un lot « expiré » au bout de 5 s étant souvent arrivé quand même. Version suffixée `-debug`/`-profile` hors release ; « Version minimale illisible » en information quand c'est le réseau.
- *Robustesse* : `ref` après un `await` passe par le conteneur de l'app (`ProviderScope.containerOf`) — l'invalidation se fait même si la fiche a été fermée entre-temps ; `setState` gardés par `mounted` ; plus de `BuildContext` après `await` ; l'initialisation de la racine (rappels de dégustation, secousse, pub d'ouverture) ne se relance plus à chaque reconstruction. `RadioGroup`, `withValues`, `activeThumbColor` : plus aucune API dépréciée.
- *Performances* (revue du 20/10) : `WineWorld` normalisé une fois et mémorisé ; `Wine.fenetreEffective`, `isSpirit`, `isFortified`, `ProfilDuVin.deLaCave` gardés par vin (et par année) ; tri par maturité en une passe ; badges et `TypeDeVin` sans regex recompilées ; vignettes sans animation d'attente, octets « data: » décodés une fois. Banc `test/_bench` (hors suite) et profileur `app/tool/profil_cpu.dart` (service VM d'un build profile).

## [v1.11.0+84] — 2026-10-19

> Les demandes du 11 au 17/10 (Flavien, Caro, Gandalf, jld), la connexion de Camille (18/10) et la revue complète du 18/10.

### 🍷 Ce qui change pour vous
- **Se connecter avec le code de l'e-mail** : un lien de connexion ouvert dans un autre navigateur que celui qui l'a demandé (celui d'une messagerie, par exemple) ramenait à l'adresse e-mail sans rien dire. L'écran le dit désormais, et le code à 6 chiffres de l'e-mail connecte où que l'on soit.
- **La fiche de chaque vin d'une carte** : le toucher ouvre sa fiche — pourquoi il vous va ou non, raison par raison, son radar face au vôtre, ses détails.
- **Un sommelier par vin et par carte** : ouvert depuis une bouteille ou une carte, Chatmelier tient une conversation à part, avec son historique ; « Effacer » efface vraiment, et seulement la conversation ouverte. Une bouteille de votre cave citée par son nom a sa carte.
- **Ce que votre cave apprendrait au radar** : axe par axe, la bouteille prête à boire qui trancherait ce que le palais devine encore ; à deux, l'axe qu'aucun de vous n'a montré.
- **Un palais plus honnête** : une dégustation ne compte qu'une fois par axe ; le cépage ne fait plus que supposer (en pointillés sur le radar) ; une déception apprend aussi ; vos favoris suivent ce que vous avez aimé récemment.
- **Le terroir en deux cartes fixes** : le pays, puis la zone de l'appellation — plus de carte qu'on fait glisser jusqu'à la perdre. Un vin n'emprunte plus le terroir d'un autre pays (un Cahors n'est plus à Mendoza).
- **Accords mets-vins** : 217 plats au lieu de 123, salades, soupes, légumes, œufs et tartes salées compris.
- **Partager une cave par lien** marche de bout en bout : l'invité rejoint la cave, au besoin après s'être connecté.
- **Une cave créée sans réseau garde ses bouteilles** : elle est recréée au retour du réseau, et ses bouteilles la suivent.
- **Le type d'un vin** : ce qui est enregistré l'emporte sur le nom (un Valtellina « Grumello » n'est plus un rhum, un Clos du Maury plus un vin muté).
- **Journal** : le drapeau de chaque vin, et des filtres (pays, couleur, note, appellation, lieu).
- **La cote d'un vin non coté**, cherchée à la demande et donnée avec sa source — jamais de valeur sans source.
- **Le nom d'une carte** vient du lieu où vous êtes quand la carte l'imprime ; il reste modifiable.
- **« Une nouvelle version est disponible »** : l'app le propose, une fois par jour au plus, sans bloquer.
- **Des cases vides** : plus de nom prérempli ni d'exemple qui cite quelqu'un ; plus de provenance « Acheté au domaine » cochée d'office.
- **Le carafage** suit la garde de l'appellation (un crozes-hermitage n'est plus carafé deux heures comme un hermitage), et la lecture à voix haute ne prononce plus la consigne donnée à la voix.
- Corrigé en chemin : la grille de la cave compactée ; les années de la courbe de garde qui se chevauchaient ; le choix « Couleur / Type » de la fiche à modifier qui débordait ; « Ce soir » en liste déroulante.

### 🛠️ Notes Techniques (Développeurs)
- *Migrations* : 071 (`chat_messages.sujet`, suppression de ses messages), 072 (fil complet d'une personne dans la console, `app_config.version_disponible`), 073 (provenances « Acheté au domaine » mises d'office remises à « non dit » — **à rejouer juste avant d'installer la 84**), 074 (accès et partage ; colonnes `wines.user_overrides`, `cellars.wifi_ssid`, `cellars.radius_meters` ; `accept_invite_by_code`). 070 à 074 appliquées le 18/10.
- *Fonctions* (redéployées le 18/10) : `chat`, `menu-chat`, `scan-menu`, `taches-ia`, `update-wine-values`.
- *Connexion* : `{{ .Token }}` à ajouter aux modèles d'e-mail « Magic Link » et « Confirm signup » ; l'échec d'un lien est journalisé (`AUTH`).
- *Invitations* : route `/invite/:code`, ouverte dans l'app sur Android ; iPhone : `/invite*` dans `apple-app-site-association` quand la 84 sera la version minimale.
- *Hors ligne* : repli sur une coupure du réseau seulement (`estUneCoupureReseau`) ; caves provisoires « temp_ » remplacées partout à la synchronisation (`SyncService.cavesRecreees`).
- *Modèle de goût* : un pas par axe et par dégustation ; a priori de cépage non comptés ; `TasteProfile.copyWith(clearAxes:)` (défaire une dégustation vide l'axe qu'elle avait renseigné).
- *Cartes du terroir* : `CadrageDuTerroir` ; centre et zoom calculés (`initialCameraFit` de flutter_map 8.3 laissait la carte vide avec des tuiles en cache) ; atlas borné au pays du vin.
- *Traductions* : espagnol et italien à jour (3 911 phrases).

## [v1.10.0+83] — 2026-10-17

> Les retours du 11 au 17/10 (Flavien, Pascal), et les deux vins introuvables du 16/10 au soir.

### 🍷 Ce qui change pour vous
- **Un vin que l'étiquette ne suffit pas à trouver est cherché sur le web** : quand la fiche reste sans région ni cépages, Chatmelier cherche le vin sur Google à partir de ce que dit l'étiquette, et ne complète que ce qui manque (« Trouvé sur le web : appellation, région, cépages… »). Vérifié avec La Rosa Mayor 2019 (Ribera del Duero) et Menudo 2021 (Bodegas Luzón, Jumilla). Les cépages lus au scan sont enfin enregistrés dans la cave.
- **« Me montrer » montre la chose** : pour l'apogée, une cave de démonstration s'ouvre, une bouteille aussi, et sa courbe de garde s'éclaire ; pour les autres astuces, l'élément dont elles parlent s'éclaire à l'écran.
- **Vos retours se suffisent** : sans réseau, la capture attend sur le téléphone et part avec son retour dès que le réseau revient ; chaque retour dit d'où il vient (écran, derniers pas, réseau).
- **Les mignonnettes d'avion** : « 8 £ / 187 ml », et dans un parcours une mignonnette est un service à son prix (plus de verre estimé au cinquième).
- **Le sommelier ne flatte plus** : un vin simple est dit simple, et situé par rapport à ce que vous buvez d'habitude.
- **On vous vouvoie au radar** : « Vous appréciez davantage… que Caro », « Votre compatibilité avec Caro ».
- **Vos terroirs** : la prochaine région à explorer vient d'abord d'une bouteille de votre cave jamais goûtée (« Ouvrez votre Pol Roger… ») ; plus de spiritueux parmi les goûts ; une cuvée n'est plus un terroir (« Bandol », pas « Bandol Pour Lulu »).
- **La cave** : plus jamais de vin à 0 bouteille, ni d'option pour les revoir (le Journal garde l'historique) ; une cave tout juste créée se propose au partage.
- **Ce soir** : les cartes passées tiennent en une ligne et une liste déroulante.
- **Le comparatif d'une carte** : la couleur de chaque vin, et l'on glisse des rouges aux autres.
- **La pub du scan de carte expliquée**, jusqu'à « Ne plus montrer » ; le **plafond de notifications** devient un interrupteur, coché d'office.
- **« Hors ligne » à tort** : le réseau se vérifie d'abord auprès du serveur de l'app (un réseau Wi-Fi qui bloquait une sonde vous disait hors ligne) ; l'écran hors ligne montre le Chatmelier animé.
- **Le pseudo** s'écrit comme il sera enregistré (« pascal_l_ecureuil »), message d'erreur entier et traduit.
- **Plus fluide** : les vignettes de la cave se décodent à leur taille, la cave ne se réenregistre plus à l'identique à chaque chargement, et l'app s'ouvre sans attendre la pub.
- Corrigé en chemin : le millésime coupé (« 202 ») et le dialogue du millésime qui plantait au scan, la galerie quand la caméra ne démarre pas, le rayon GPS qui débordait à la création d'une cave.

### 🛠️ Notes Techniques (Développeurs)
- *Migration 070* : `admin_contexte_du_retour` (contexte d'un retour et journaux des trois minutes d'avant, pour l'administrateur).
- *Fonctions à redéployer* : `scan-menu` (contenance `bottle_ml`), `menu-chat` et `chat` (consignes contre les éloges, habitudes de la personne), `scan-label` (étapes rendues et journalisées, réponse illisible comptée, origine complétée par la recherche). L'app fonctionne avec les versions déployées : ce qui dépend des redéploiements s'active à leur arrivée.
- *Connectivité* : sondes serveur (`/auth/v1/health`), Cloudflare et Google en parallèle ; passage hors ligne journalisé (`CONNECTIVITE`).
- *Recherche web au scan* : `CompletionParLeWeb` (vides seulement, domaine recopié du nom compté comme vide, autre vin écarté), journal `SCAN_WEB`.
- *Traductions* : espagnol et italien à jour (3 710 phrases).

## [v1.9.1+82] — 2026-10-11

> iPhone et site seulement : l'app Android reste en 1.9.0+81, dont le code ne change pas.

### 🍷 Ce qui change pour vous
- **Le lien d'une table s'ouvre aussi dans l'app iPhone**, et dans l'app Android installée depuis le Play Store.

### 🛠️ Notes Techniques (Développeurs)
- *iPhone* : `Runner.entitlements` (`applinks:chatmelier.github.io`, capacité « Associated Domains » cochée sur l'identifiant le 11/10), `CODE_SIGN_ENTITLEMENTS` des trois configurations de Runner, `FlutterDeepLinkingEnabled` explicite ; `/.well-known/apple-app-site-association` (`729FLBQ9B6.com.chatmelier.chatmelier`, chemins `/table*`).
- *Android* : `assetlinks.json` porte la clé de signature Play (`D2:E9:18:…`) en plus de la clé d'importation.

## [v1.9.0+81] — 2026-10-09

> Remplace la 1.8.0+79 (jamais publiée sur le Play Store) : tout ce qu'annonce la 79 y est, avec en plus ce qui suit. Le site web reste en 1.8.1+80 jusqu'à sa prochaine publication (le partage de connexion coupait l'envoi).

### 🍷 Ce qui change pour vous
- **Demander à un ami de noter lui-même** : dans « Qui déguste ? », un ami qui a l'app porte « Lui demander de noter sur son téléphone ». Il reçoit le vin à noter, et vous ne répondez plus à sa place ; chez lui, « Noter ce vin » ouvre la dégustation avec le vin et vous parmi les convives.
- **Le lien d'une table s'ouvre dans l'app** (Android), avec votre prénom et votre palais, au lieu du site.
- **Texte agrandi du téléphone** : la cave, la fiche d'une bouteille, le profil et « Noter un vin bu dehors » ne débordent plus ; les titres et les boutons passent à la ligne.
- **La valeur de votre cave dans votre devise** : plus de livres additionnées à des euros sous « € » ; les prix s'écrivent « 24,50 € » en français, en espagnol et en italien.
- **Vos amis vous trouvent par votre pseudo**, même avec une photo de profil ; choisir son pseudo n'efface plus la photo.
- **Le domaine dans le journal** : sous le nom du vin, son domaine (« Côtes du Rhône Blanc — Domaine Jamet ») ; la recherche du journal le trouve aussi.

### 🛠️ Notes Techniques (Développeurs)
- *Migration 069* : `inviter_a_noter` (entre amis ou membres d'une même cave, le vin seul, trente par jour, une par ami et par vin dans le quart d'heure), notification `invitation_a_noter`. Base jetable : 047 → 069 verts.
- *Liens* : route `/table?t=`, filtre Android vérifié pour `chatmelier.github.io/table` (l'ancien `chatmelier.app/invite` visait un domaine inexistant), `/.well-known/assetlinks.json` (clé d'envoi ; clé de signature Play à ajouter), copie de `.well-known` dans `build_and_sync_web.sh`. iPhone : capacité « Associated Domains » à venir.
- *Grandes tailles de texte* : vérifié à 150 % et 200 % ; `FittedBox`, `Wrap` et `Expanded` là où ça débordait ; hauteur des cartes de la grille selon le texte ; en-tête du profil sorti de la barre (sa hauteur fixe écrasait le titre).
- *Profil* : `AvatarEtPseudo` (`meta://?u=…&avatar=…`), un seul envoi vers `profiles` sans les colonnes absentes, `OwnerAvatar` qui lit l'image rangée avec le pseudo.
- *Cave* : `valeurDesBouteilles` (cote en euros, prix d'achat dans sa devise, vers la devise du compte) ; `CurrencyHelper.formatPrice` à virgule décimale hors anglais.
- *Fiche* : les puces « Service » et « Terroir » traduites.

## [v1.8.1+80] — 2026-10-09

> Site web seulement (la page invité) : l'app Android et iPhone reste en 1.8.0+79.

### 🍷 Ce qui change pour vous
- **Rejoindre une table depuis le site marche à nouveau** : un invité arrivé sur un navigateur neuf restait à la porte (« serveur indisponible », le « pas de réseau » de Gianpaolo le 05/10). Il rejoint la table, voit les bouteilles et note les verres au comptoir ; tant que les sessions anonymes restent coupées, ses notes restent sur son téléphone, et la page le dit au lieu de promettre un code de reprise.

### 🛠️ Notes Techniques (Développeurs)
- *Page invité* (`web/table/table.js`) : les connexions anonymes sont coupées en production (`/auth/v1/settings` : `anonymous_users: false` ; journaux : refusées depuis au moins le 29/09). Un refus 422 de `signup` devient `SansSession`, retenu six heures ; `rpc(…, { connecte: true })` passe alors par la clé publique, que `join_table_session` accepte (`user_id` nul) ; journal, code de reprise et mesure J6 se taisent, textes « sans compte » dans les quatre langues.

## [v1.8.0+79] — 2026-10-08

> La 1.7.0+78 n'a pas été publiée seule : la 79 la contient, avec en plus ce qui suit. Version affichée 1.8 (le récit du vin, la prise en main, la dégustation pour un ami et le plat à table sont des nouveautés à part entière).

### 🍷 Ce qui change pour vous
- **« À prix égal, je prendrais celui-ci »** (idée de Robin) : sur une carte, entre vins de même couleur au même prix, le sommelier désigne celui qui ira le mieux à vos goûts, s'il en devance vraiment un autre ; « % pour vous » remplace « % Match ».
- **Ce que vous mangez compte à table** : chacun choisit son plat (viande rouge, poisson, volaille, fromage, pâtes, dessert), sur la page invité comme dans l'app ; il pèse pour un tiers dans son vote, ses goûts restent l'essentiel. L'hôte dit le sien en touchant son nom.
- **L'histoire du vin, à la demande** : « Récit Audio » écrit le récit d'un vin quand vous le demandez, appuyé sur des pages que l'app cite (« Sources ») ; sans réseau, un récit simplifié qui ne dit que ce que la fiche et l'appellation garantissent. Lu par la voix du téléphone, dans la langue de l'app.
- **Une dégustation notée pour vous par un ami arrive « à accepter »** : une notification (« Caro a noté avec vous Bardos Reserva 2020 »), Refuser ou Ajouter à mon journal ; rien n'entre dans votre journal sans votre accord, et une bouteille défectueuse ne touche pas à votre palais.
- **Vos amis** : leur carte de goût montre enfin leur palais ; ils sont proposés dans la superposition du radar ; « Retirer » un proche de vos profils.
- **Prise en main** : un guide d'une minute au premier lancement, sur de fausses bouteilles (« Passer » à chaque étape), puis « Le saviez-vous ? » à l'ouverture, une fonction à la fois, coupable d'un geste (Profil → Réglages).
- **Chaque fiche dans votre langue** : une description ou des accords écrits dans une autre langue sont traduits, avec « Voir l'original ».
- **Vos retours, corrigés** : la bulle du sommelier se lit comme une conversation ; sur la carte d'une bouteille, les années au niveau de l'état et la jauge sur toute la largeur ; le pays affiché, dans votre langue ; les vins bus jusqu'à la dernière bouteille quittent l'étagère ; « Vue rayonnage » sur une ligne ; statistiques plus lisibles ; « Simulateur de vieillissement » ; « Non cotée » expliqué ; formats 70 cl et 1 L ; la secousse demande un geste franc ; « Noter un vin bu dehors » ne redemande plus ce que vous venez de dire.
- **À table** : plus de « vous en avez en cave » sous un vin d'un autre domaine du même producteur ; un échec pour rejoindre dit sa vraie cause (réseau, Wi-Fi d'hôtel, serveur).
- **Hors ligne** : les polices sont dans l'app (plus de texte de secours, plus d'appel à Google à chaque lancement).

### 🛠️ Notes Techniques (Développeurs)
- *Migrations 065 à 068* : `ad_revenus` et `admin_revenus_pub` (065, revenu réel `onPaidEvent`, remplace J7) ; `degustations_proposees`, `proposer_degustation`, `accepter_degustation`, `refuser_degustation` (066, remplace 025, à ne pas appliquer) ; `palais_d_un_ami` (067) ; `voix_naturelle` (éteinte), tarifs TTS dans `tarifs_ia`, `reglage_invalide` pour `voix_naturelle` et `taux_de_change` (068). Base jetable : 047 → 068 verts.
- *taches-ia* : `traduire_fiche` (Flash-Lite, quota « traduction »), `recit_source` (Flash, réflexion basse, recherche Google, `sources` dans la réponse, quota « recit »), `voix` (Gemini TTS, WAV, quota « voix », seulement si `voix_naturelle`). Aucun nom de modèle TTS écrit en dur (K8).
- *App* : `APrixEgal`, `GuestProfile.plat` et `FoodPairingEngine.scoreDeLAccord` (`MenuTableMatcherEngine.poidsDuPlat` = 0,3 ; un convive « juste mon prénom » qui dit son plat vote par son plat seul) ; `RecitDuVin`, `ServiceDuRecit`, `VoixDuRecit` (`audioplayers`) ; `SommelierStorytellerEngine` : mots entiers, prise de mousse et vendange tardive seulement quand l'appellation les impose, rien sur la vendange sans élevage sur la fiche, vins mutés et spiritueux sans actes 2 et 3, typicité du cépage principal ; `DegustationsPartagees` ; `PriseEnMainAuDemarrage`, `GuideDePriseEnMain`, `LeSaviezVous` ; `Pays` ; `MesureDesPubs.revenu`.
- *Console* : capture chargée pas à pas avec la vraie cause d'un échec ; « Revenu réel (AdMob) » ; interrupteur `voix_naturelle`, taux de change.
- *Page invité* (`web/table`) : le plat du convive (quatre langues), la cause d'un échec nommée et journalisée.
- *Polices* : Inter et Playfair Display embarquées (OFL), `allowRuntimeFetching = false`.

## [v1.7.0+78] — 2026-10-08

> La 1.6.0+77, construite le même jour, n'a pas été distribuée : la 1.7.0+78 la remplace, au contenu identique. La version affichée passe à 1.7 (l'italien, la carte du lieu, le compte obligatoire et l'export de vos données sont des nouveautés à part entière), le build à 78 (la 77 a déjà été envoyée chez Apple).

### 🍷 Ce qui change pour vous
- **En italien** : l'app parle désormais français, anglais, espagnol et italien (Profil → Réglages → Langue), jusqu'à la page invité, aux raisons de la table et aux réponses du sommelier.
- **La carte du restaurant, sans rescanner** : après un scan, l'app demande où vous êtes (le restaurant le plus proche, ou un nom tapé). La personne suivante, au même endroit, retrouve la carte récente du lieu sans la scanner ; « Ce soir » propose les trois dernières cartes et « les cartes autour de moi ».
- **Vos données** : « Télécharger mes données » (compte, caves, dégustations, palais, conversations, en un fichier) ; l'app vérifie à l'ouverture que vous avez l'âge légal ; la politique de confidentialité est réécrite, avec les durées de conservation réellement appliquées.
- **Le rapport qualité-prix** d'une bouteille, seulement face à une cote dont la source est connue.
- **Rien d'inventé, encore** : une note n'est plus doublée ni inventée sur la fiche d'une dégustation ; l'origine d'un vin n'est plus remplie à « France » ; la carte des terroirs ne place plus un vin inconnu à Pauillac ; « Quel vin pour mon plat ? » ne propose plus un rouge puissant pour un poulet rôti ou des gambas, et le bourguignon appelle un Bourgogne.
- **Correctifs** : supprimer ou quitter une cave rafraîchit bien la liste ; l'app n'affiche plus « Créer ma première cave » pendant le chargement ; les étiquettes des bouteilles ne se chevauchent plus ; la recherche des restaurants proches patiente davantage et dit quand elle ne trouve rien.
- **Plus jamais un vin inventé** : un vin que le sommelier ne reconnaît pas avec certitude reste « non reconnu », à compléter à la main. Une étiquette déjà lue n'est plus écrasée par une recherche sur le nom, et ni le pays, ni la région, ni la couleur, ni les cépages ne sont devinés.
- **Un compte dès la première ouverture de l'app** : l'app installée demande de créer son compte (lien par e-mail), et une invitation à une table reprend après la connexion. Le site web reste ouvert sans compte pour les invités.
- **Aller très vite** : « Enregistrer sans noter » dans le questionnaire ; plus rien de pré-rempli que vous n'avez pas choisi (la description du sommelier se reprend d'un geste) ; balayer une dégustation du journal la supprime, avec « Annuler » ; le clavier se ferme en touchant ailleurs.
- **Déguster à plusieurs sans rien perdre** : revenir en arrière ne fait plus tout recommencer ; l'app annonce à qui c'est le tour ; « Bouteille défectueuse » passe en bas de l'étape du nez, et une bouteille défectueuse ne touche à aucun palais ; une réponse neutre, « Rien de particulier ».
- **La bonne version** : « À propos » affiche la version installée.

### 🛠️ Notes Techniques (Développeurs)
- *R1, serveur* : `taches-ia` — `vin_depuis_texte` sur Flash avec recherche Google, `fiche_texte` sur Flash (réflexion basse), consignes « ne jamais deviner » et sortie `{"reconnu": false}`, plus de « France par défaut » (migration 059) ; `scan-label` — pays et région `null` plutôt que devinés ; `scan-menu` — cépages vides et profil `null` pour un vin inconnu. *App* : `VinNonReconnu`, `FicheDepuisTexte.aEcrire` (une étiquette lue n'est jamais écrasée ; sans étiquette, ce qu'un texte précédent avait rempli est remplacé) ; relecture, import Excel et synchronisation sans « France » ni « Bordeaux » par défaut. *Banc* : « Identifier un vin depuis son nom », 19 vins hors de France dont 3 fictifs.
- *R2* : `GardeDesRoutes.redirection` — app installée : tout exige un compte non anonyme ; les parcours invités reprennent après la connexion (`/login?suite=`) ; web inchangé ; un compte anonyme se convertit en gardant son historique.
- *R3* : `TastingQuestionnaireSheet(dejaAuJournal)` ; reprise au premier convive incomplet ; `PopScope` ; journal en `Dismissible`, suppression différée jusqu'à la fermeture du bandeau (`persist: false`) ; `ClavierQuiSeFerme` à la racine ; `reponsesSansTrait` (« Rien de particulier », « Décevant » et « Rien, c'était parfait ! » ne sont plus comptés comme des goûts).
- *R9, console (migration 060)* : onglets Retours (statut, note, capture) et Réglages (interrupteurs, modèle et réflexion par tâche d'IA, version minimale, eCPM, quotas, journal des changements) ; Économie et Erreurs jour par jour, coût par modèle, occurrences d'une erreur, versions installées, « À surveiller ».
- *K10* : « À propos » lisait 1.2.1 écrit en dur ; le site construit par `deploy.yml` envoie sa version (suffixe `-pages`).
- *K6, la carte du lieu (migration 061)* : `cartes_de_lieux` (une carte par lieu, 30 jours), `cartes_proches`, `carte_du_lieu`, `deposer_carte` (lieu OpenStreetMap ou nom normalisé à la position arrondie, jamais celle de la personne ; ni photos ni identifiant d'appareil) ; `LieuDeLaCarte`, `CarteDuLieu`, `CartesDeLieuxService`, bloc « Où êtes-vous ? » de la capture, « Ce soir ».
- *Sécurité (migration 064)* : le bucket `labels` acceptait en écriture et effacement tout rôle, `anon` compris (« Public Access Labels ») ; chacun n'écrit plus que dans son dossier (`photo_a_moi`). La suppression de compte efface d'abord ses fichiers. Recherche des membres par une fonction serveur (062, `chercher_des_membres`) au lieu d'une lecture de toute la table des profils.
- *RGPD (migration 063)* : `purger_selon_les_durees`, chaque nuit : journaux de diagnostic 180 jours, retours un an, coûts d'IA et impressions publicitaires 400 jours ; `export_des_donnees.dart` ; `PorteDeLAge` ; `privacy.html` et `terms.html` réécrits (FR et EN).
- *Version minimale* : une exigence par plateforme (`build_ios`, `lien_ios` ; TestFlight sur iPhone, jamais le Play Store), réglable dans la console (060).
- *Langues* : catalogue italien complet (3 544 phrases, test de couverture), `app_it.arb` ; écrans à cinq langues codées à la main (catalan, latin) passés à `tr()` ; `FormesDuVerbe` en italien ; `deuxPoints()` ; fonctions `scan-label`, `scan-menu`, `menu-chat`, `chat`, `taches-ia` en italien ; page invité en italien.
- *Accords mets et vins* : mots reconnus en début de mot, mijotés et plats épicés avant la viande, veau espagnol, accents espagnols et italiens, conseil sans bouteille dans les quatre langues (test : chaque plat proposé, dans chaque langue, trouve un vin).
- *Consignes du modèle* : plus de « Type : Rouge », « Non millésimé », « Standard » par défaut (`taches-ia`, `scan-label`, `update-wine-values`).
- *Base jetable* (`tool/base_jetable/`) : les migrations 047 à 064 passent à la suite, rejouées deux fois, avec leurs essais.
- *Web* : plus d'artefacts de build suivis à la racine du dépôt ; `build_and_sync_web.sh` vérifie la présence de `privacy.html`, `terms.html` et `app-ads.txt`.

## [v1.6.0+76] — 2026-10-05

### 🍷 Ce qui change pour vous
- **Scan de carte plus solide** : une réponse illisible du sommelier est relue par un autre modèle, et un échec dit enfin sa vraie cause.

### 🛠️ Notes Techniques (Développeurs)
- *scan-menu* : JSON malformé → modèle suivant (`utilisable`) ; erreurs nommées `lecture_illisible` (502) et `erreur_serveur` (500). *Client* : `_causeServeur`, messages FR/EN/ES.

## [v1.6.0+75] — 2026-10-03

> iPhone seulement (Android reste en 74) : la première version iPhone pour les testeurs, avec AdMob.

### 🛠️ Notes Techniques (Développeurs)
- *AdMob iPhone* : identifiant d'application et bloc « Avec récompense » réels ; les 50 réseaux SKAdNetwork recommandés par Google.
- *Info.plist* : `NSLocationAlwaysAndWhenInUseUsageDescription`, exigée par Apple (ITMS-90683) ; sans effet pour l'utilisateur.

## [v1.6.0+74] — 2026-10-03

> La 74 reprend la 73, jamais envoyée, et c'est la première version pour iPhone. Les testeurs Android passent directement de la 71 à la 74 : tout ce que décrit la 73 les concerne aussi.

### 🍷 Ce qui change pour vous
- **Chatmelier sur iPhone** : la même app, le même compte et les mêmes caves. Sur iPhone, on se connecte par lien e-mail.
- **Un palais encore deviné le dit** : tant que l'app vous connaît peu, vos accords à table s'affichent « ≈ 73 % », une ligne dit à quel point votre palais est connu, et ne rien savoir ne gonfle plus les pourcentages.
- **Des pépites qui veulent dire quelque chose** : une ou deux par carte au plus, aucune sur une carte banale ; de même pour les bons plans.

### 🛠️ Notes Techniques (Développeurs)
- *Palais deviné (K5)* : `GuestProfile.ecartSurLAxe` / `ecartCarreSurLAxe` — un axe deviné compte pour un tiers son écart et pour le reste un écart d'ignorance de 2 points (`ecartDIgnorance`), au lieu de réduire l'écart seul ; `connaissance` (moyenne des huit axes) et `palaisDevine` (sous 0,35) ; `PalaisDevine.pourcentage`, `prefixe` (l'accord de toute la table) et `legende` (table, accord à la maison, page de secours) ; seul à table, un palais deviné lit « Sans doute dans vos goûts » ; le résultat publié porte `devine` et `connu`, la page invité les affiche (`table.js`).
- *iPhone* : icône et écran de lancement Chatmelier ; `Info.plist` — langues (fr, en, es), micro et position (« pendant l'utilisation » seulement) décrits au plus juste, `ITSAppUsesNonExemptEncryption` ; iPhone seulement (`TARGETED_DEVICE_FAMILY = 1`) ; rappels affichés app ouverte (`AppDelegate`) ; connexion Google masquée sur iOS tant que « Se connecter avec Apple » n'existe pas (règle 4.8 de l'App Store) ; construction et envoi sur TestFlight par GitHub Actions (`.github/workflows/ios.yml`).
- *Serveur, sans nouveau build (K9, sécurité des modèles)* : `scan-menu` note pépites et bons plans de 0 à 2 et n'en garde que les mieux notés (deux pépites, cinq au plus sur une carte exceptionnelle ; deux ou trois bons plans, jamais sans prix ni sans raison), et retire le millésime recopié à la fin du nom ; un modèle que Google ne connaît plus (404) est écarté six heures et signalé au journal des erreurs de la console (`IA_MODELE`).
- *Banc d'essai (K3b)* : références corrigées (cuvée et producteur séparés, pas d'appellation « Texas »), pépites jugées carte par carte (`pepites_au_plus`, `pepite_possible`), millésime recopié dans le nom ignoré, `--rejuger` (rejuge les réponses gardées, sans clé).

## [v1.6.0+73] — 2026-10-02

> La 73 reprend tout ce que contenait la 72, construite le même jour, avec en plus une note de table plus honnête, la source des installations et deux petits correctifs.

### 🍷 Ce qui change pour vous
- **L'onglet « Ce soir »** : le restaurant et le bar passent en tête de l'app. On y scanne une carte ou l'ardoise des vins au verre, on ouvre ou rejoint une table, on rouvre la dernière carte.
- **La table jusqu'au bout** : « Je ne bois pas ce soir », la carte « À deux bouteilles » quand un seul vin ne réunit pas la table, et en fin de soirée chacun note la bouteille choisie d'un geste.
- **Des invités sans application** : le QR ouvre une page légère où l'on rejoint la table, voit le choix et note le vin. Le QR ne porte plus que le code de la table : il s'affiche même pour une longue carte.
- **Le comptoir** : autour d'une ardoise, chacun note chaque verre sur son téléphone, et le comptoir dit qui a aimé quoi. Le parcours de dégustation peut choisir les verres qui vous apprennent quelque chose.
- **Votre palais, mieux connu** : les terroirs goûtés, ceux qui attendent en cave, le prochain à explorer, et ce qui manque à votre cave pour mieux vous connaître. Le sommelier du chat connaît votre palais.
- **En espagnol** : l'app en français, anglais et espagnol, et chacun lit ses notifications dans sa langue.
- **Rien d'affirmé sans preuve** : plus de valeur de marché sans source, plus de badge « vérifié », plus d'histoire de terroir inventée ; des apogées plausibles.
- **Moins de publicité** : plus de publicité au lancement, ni pendant vos premiers scans d'étiquette.
- **Une table qui sait ce qu'elle ignore** : vos goûts encore devinés comptent moins que ceux que vos dégustations ont montrés, la minéralité et le bois entrent dans l'accord, et votre étiquette à table reprend le style que vous avez déclaré tant que votre palais se dessine.
- **Correctifs** : l'import Excel, les notes de dégustation dictées et le récit d'un vin fonctionnent à nouveau ; la carte rouverte est bien la dernière ; le scan de carte survit à une coupure pendant la vidéo ; une sortie de cave hors ligne n'est plus perdue ni comptée deux fois ; une carte sans prix (salon, avion) ne montre plus « 0 € ».

### 🛠️ Notes Techniques (Développeurs)
- *Base (migrations 051 à 057)* : `tarifs_ia` et `cout_ia_usd`, `admin_economie` recalculé depuis les jetons (051) ; catalogue `wines` modifiable par les siens seulement, `decrite_par_serveur`, `quotas_ia` et `consommer_quota_ia`, valeurs de marché sans source effacées (052) ; `pg_cron` : purge des anonymes (épargne les codes de reprise valides), tables expirées, ménage quotidien, et `evenements_croissance` (053) ; `lire_carte_de_table`, relecture de `ai_cost_events` et `ad_impressions` (054) ; catalogue corrigé (055, nettoyage `supabase/nettoyage/055b_*`) ; `instant_du_journal` (056) ; `table_sessions.choix/resultat`, `choisir_vins_de_table`, `publier_resultat_table`, `lire_etat_table` (057).
- *Fonctions edge* : `scan-label`, `scan-menu` (mode `ardoise`, sortie compacte reconstruite côté serveur), `menu-chat`, `chat` (contexte du palais borné), `update-wine-values` (recherche et source obligatoires) ; nouvelle `taches-ia` (notes de dégustation, récit, synthèse de table, meuble, import de cave, fiches) ; `drinking-window-alerts` supprimée. Réflexion réglée (`thinkingConfig`), modèles lus dans `app_config.modeles_ia`, `couts` renvoyés, session et quotas (`garder`), mode strict par `app_config.ia_session_obligatoire`.
- *IA côté client* : plus aucun appel direct à Google (`fonctions_ia.dart`) ; `ai_cost_event.dart` aux tarifs réels datés.
- *Langues* : `shared/utils/langue.dart` (`Langue.code`, `tr`, `trSi`, `trDonnee`, `dansLaLangue`), catalogues `lib/l10n/catalogues/<langue>.json` générés par `tool/langues/` ; valeurs stockées affichées traduites (`valeurs_rangees.dart`) ; `supportedLocales` fr, en, es (les dix autres `.arb` dans `lib/l10n/plus_tard/`).
- *Table et bar* : onglet « Ce soir » (`adaptive_app_shell.dart`, `ce_soir_screen.dart`) ; `GuestProfile.neBoitPas`, `MenuTableMatcherEngine.meilleuresPaires`, `fin_de_soiree.dart`, `degustation_rapide.dart` ; page invité `app/web/table/` (HTML et JS, `config.js` écrit au build) ; `ScannedMenu.ardoise`, `MenuFlightEngine.buildFrontierFlight`, `comptoir.dart` et `comptoir_screen.dart`.
- *Palais* : `angle_mort_de_la_cave.dart`, `carte_des_terroirs.dart`, `taste_frontier_engine.dart` ; logique du questionnaire dans `questionnaire_de_degustation.dart`, minéralité apprise ; départage des accords à la maison par les fiches.
- *Fiabilité* : sondage des convives espacé (`SondageEspace`), rappels d'apogée locaux hebdomadaires, journaux dédoublonnés et sans contenu personnel, AdMob en debug ; `PolitiquePub` ; Blind Battle masqué ; fichiers morts supprimés.
- *Build* : le web reçoit `CHATMELIER_VERSION` comme l'app ; les scripts de la page invité portent la version dans leur adresse (fin du cache de dix minutes après publication).
- *Note de table (K1)* : `GuestProfile.confianceParAxe` et `poidsDeLAxe` (0,35 à 1), envoyés avec le profil ; minéralité pour les blancs, rosés et bulles, bois pour tous (`MenuTableMatcherEngine`) ; même pesée à la maison (`GuestMatcherEngine`) ; étiquettes « Amateur de Rouges / Blancs / Rosés / Bulles » pour un palais deviné.
- *Install Referrer (K2)* : `play_install_referrer` 0.5.0 ; `Croissance.lireLeReferrer` à la première ouverture Android ; console, onglet Économie : « Du web à l'app » et coût du web par installation obtenue.
- *Image (K4)* : une photo JPEG ni recadrée ni réduite part telle quelle quand le ré-encodage la grossirait.
- *Relevé sur l'émulateur, en production, avant envoi* : sur une ardoise, la frontière se borne au prix du verre (`MenuFlightEngine.prixPourApprendre`), comme le parcours ; un vin sans bois n'apprend plus rien du boisé, ni un vin peu minéral de la minéralité (`TasteFrontierEngine.nettete`) ; la page invité d'un comptoir parle du comptoir.

---

## [v1.3.2+65] — 2026-09-13

### 🍷 Ce qui change pour vous / What's New for You
- **🎬 Cérémonie Vidéo du Chatmelier & Révélation des Badges** :
  - Intégration cinématographique du Chatmelier dévoilant ses médailles brodées sous son gilet de sommelier en velours bordeaux.
  - Lecteur vidéo immersif avec halo or champagne, commandes de lecture/pause, sourdine et boucle continue.
  - Accessible directement depuis la célébration de déblocage ou depuis chaque fiche de badge de la galerie.
- **🏆 Expérience Gamifiée & Pop-up de Célébration Sommelière** :
  - Nouvelle célébration animée haute définition lors du déblocage d'un badge : halo tournant or sommelier, rayons d'effervescence champagne et retours haptiques subtils.
  - Possibilité de rejouer la célébration à tout moment depuis la galerie des badges.
- **🍾 Moteur de Flacons Contributeurs (Zéro-Bloat)** :
  - Découvrez exactement quelles bouteilles ou dégustations ont débloqué chaque badge.
  - Volet coulissant avec recherche instantanée et pagination optimisée, conçu pour rester ultra-fluide même avec 500+ flacons.
- **⚙️ Contrôle Total des Animations** :
  - Option *"Ne plus afficher ces animations"* directement accessible sur la pop-up de célébration.
  - Interrupteur dédié dans les Réglages du Profil pour activer ou désactiver les célébrations à volonté.

### 🛠️ Notes Techniques (Développeurs)
- *Vidéo & Multimédia (`chatmelier_badge_video_dialog.dart`, `video_player`)* : Ajout du package `video_player: ^2.9.2`, configuration du contrôleur d'assets vidéo `assets/videos/chatmelier_badge_reveal.mp4` avec boucle, mute, gestion d'erreurs et aspect ratio dynamique.
- *Célébration (`badge_unlock_celebration_dialog.dart`, `badge_unlock_tracker.dart`)* : Moteur de suivi persistant dans `SharedPreferences` (`chatmelier_badge_celebration_animations_enabled`), détection sélective des nouveaux déblocages, prévention des alertes multiples lors de la première installation.
- *Flacons contributeurs (`badge_evaluator.dart`)* : Récolte et conservation des `contributingItems` (titre du vin, millésime, appellation, catégorie) lors de l'évaluation des badges.
- *Réglages (`profile_screen.dart`)* : Synchronisation de l'état d'animation des badges avec persistance locale instantanée.

---

## [v1.3.1+64] — 2026-09-13

### 🍷 Ce qui change pour vous / What's New for You
- **🏅 Catalogue Complet des 119 Badges Sommelier** :
  - Intégration à 100% des médaillons 3D sculptés en bas-relief générés par Gemini en WebP haute définition.
  - Nouveaux badges d'élite : *Dolce Vita Amaretto*, *Flight Découverte*, *Le Dernier Trait* (niveau bouteille $\le 25\%$), *Maître de Table* (consensus de groupe), *Alchimiste du Chenin*, *L'Exotisme Épicé* (Gewurztraminer), *Collectionneur de Grands Crus*, et *Cave Patrimoniale* (500+ flacons).
- **🧪 Évaluateurs Métier Connectés** :
  - Détection automatique des marques emblématiques (Disaronno pour l'Amaretto, spiritueux rares, accords mets-vins).

---

## [v1.2.2+62] — 2026-09-13

### 🍷 Ce qui change pour vous / What's New for You
- **Protection de la Vie Privée & Sélecteur de Photos Système Android** :
  - Suppression intégrale des demandes d'accès à l'ensemble de votre galerie (`READ_MEDIA_IMAGES` / `READ_EXTERNAL_STORAGE`).
  - L'importation d'étiquettes de bouteilles et de menus s'effectue exclusivement via le Sélecteur de Photos sécurisé natif d'Android (aucun accès persistant à vos photos privées).

### 🛠️ Notes Techniques (Développeurs)
- *Manifest Android (`AndroidManifest.xml`)* : Suppression de `READ_MEDIA_IMAGES` et `READ_EXTERNAL_STORAGE`. Conformité totale avec le règlement Google Play Console relatif aux autorisations de photos et vidéos (utilisation du système Photo Picker d'Android via `image_picker`).

---

## [v1.2.2+61] — 2026-09-13

### 🍷 Ce qui change pour vous / What's New for You
- **Radar de Goûts Personnalisé à 8 Axes Orthogonaux** :
  - Décomposition haute précision de votre profil œnologique (Structure tannique, Densité, Boisé/Élevage, Fruit solaire, Épices/Sauvage, Fruit croquant, Minéralité, Tension/Vivacité).
  - Élimination des profils jumeaux : les amateurs de vins denses et épicés (ex: Cornas, Bandol) et de vins vifs et minéraux (ex: Chablis, Sancerre) ont désormais des radars géométriquement très distincts.
- **⚡ Dégustation Express en 3 Micro-Taps (< 5s)** :
  - Qualification instantanée sans interrompre le repas : Toucher de bouche (Soyeux, Vif, Dense) et Éclat du fruit (Croquant, Profond, Épicé).
  - Profilage implicite passif : vos ajouts en cave et en liste d'envies calibrent automatiquement votre palais sans questionnaire redondant.
- **🌐 Expérience Multilingue Authentique (13 Langues à 100%)** :
  - Complétude absolue (551 clés par langue) sur les 13 langues officielles avec terminologie sommelière certifiée (J.S.A., AIS, etc.).
  - Zéro terme anglais résiduel dans les écritures non-latines (japonais, chinois, coréen).
- **🎨 Identité Webapp & Écran de Chargement** :
  - Remplacement du verre de vin par le logo officiel Chatmelier avec pulsation dorée élégante dès le premier affichage.

### 🛠️ Notes Techniques (Développeurs)
- *Localisation (`app_*.arb`)* : Synchronisation de 551 clés sur les 13 locales, validation par la suite `translation_proximity_and_l10n_test.dart` avec hachage inter-familles linguistiques et intégrité ICU.
- *Profil & Radar (`wine_taste_radar_metrics.dart`, `taste_profile_service.dart`)* : Implémentation du radar à 8 axes, distance euclidienne normalisée, tests de non-gémellité Flavien vs Caro.
- *Webapp (`index.html`, `404.html`)* : Intégration de `logo_transparent.png`, balise `preload` et styling CSS optimisé.

---

## [v1.2.2+56] — 2026-09-11

### 🍷 Ce qui change pour vous / What's New for You
- **Sortie de Cave Épurée & Décisionnelle (Zero Clutter)** :
  - Fin des cartes empilées : l'écran de sortie de cave propose désormais 2 blocs de décision clairs et lisibles (Dégustation immédiate vs Outils de sortie rapide).
- **Expérience de Dégustation Multi-Personas** :
  - **⚡ Format Express (30 secondes chrono)** : Formulaire fluide sur une seule page scrollable pour noter un vin sans interrompre la fête ou l'apéro.
  - **🎓 Format Sommelier (5 étapes guidées)** : Analyse sensorielle complète (œil, nez, bouche, persistance, verdict).
  - **🧐 Arômes sur-mesure pour palais pointilleux** : Possibilité d'ajouter des descripteurs précis libres (`Sous-bois`, `Garrigue`, `Pivoine`...) récompensés par le moteur d'acuité.
  - **ℹ️ Démystification des Caudalies** : Infobulle explicative simple au niveau du curseur de longueur (1 caudalie = 1 seconde de plaisir en bouche).
  - **🍽️ Accord & Synergie Mets-Vin** : Évaluation directe de l'alchimie du vin avec le repas (`Sublimé`, `Harmonieux`, `Neutre`, `Conflit`).
- **Nouveaux Badges Régionaux Illustrés par IA** :
  - ⚔️ **Chevalier du Rhône** : Médaillon d'argent, armure médiévale et coteaux escarpés du Rhône.
  - 🌿 **Poète du Val de Loire** : Château Renaissance, pierre de tuffeau et Chenin doré.

### 🛠️ Notes Techniques (Développeurs)
- *Checkout (`checkout_screen.dart`)* : Réduction de la complexité visuelle à 2 blocs primaires, routage direct vers le mode Express ou Sommelier.
- *Questionnaire (`tasting_questionnaire_sheet.dart`, `tasting_questionnaire_result.dart`)* : Support du mode `isExpressMode`, champs `customAromas` et `foodPairingSynergy`, constructeur `fromJson` avec rétrocompatibilité totale.
- *Moteur d'acuité (`tasting_pedagogy_engine.dart`)* : Détection et valorisation des arômes libres dans le calcul du score sensoriel.
- *Catalogue de badges (`badge_catalog.dart`)* : Intégration des assets 512x512 WebP & PNG pour `region_rhone` et `region_loire`.

---

## [v1.2.1+50] — 2026-09-11

### 🍷 Ce qui change pour vous / What's New for You
- **Finalisation de la Localisation Anglaise Complète (Complete English Experience)** :
  - **Bar & Cocktails** : Traduction intégrale de la fiche détaillée des cocktails (verrerie, méthode, glaçons, portions, dosages cuisine maison, shaker vs bocal hermétique, conseils du mixologue, garnitures), du dialogue de personnalisation de recettes, et du garde-manger du bar (tous les ingrédients et unités de mesure).
  - **Statistiques & Valorisation** : Traduction des sélecteurs de périmètre (« All my cellars (Overall) »), graphiques de répartition par couleur/région/millésime, barres de progression de maturité (« Aging & Young », « At Peak », « Drink Soon », « Past Peak »), conseils et insights du sommelier, tranches de valorisation, et carte interactive des terroirs.
  - **Navigation & Barre d'Actions Web/Desktop** : Actions rapides (« Furniture & Shelves », « Voice Sommelier », « Taste / Checkout wine », « Taste Out of Cellar », « World Terroirs Map »), sélecteur de cave (« My Wine Cellars »), gestion des accès (« Owner », « Read & Write », « Read-only »), menus d'options et boîtes de confirmation.
  - **File d'attente hors-ligne & Synchronisation** : Écran « Pending actions » entièrement bilingue (types d'actions, statut de synchronisation, messages d'erreurs et purge).
- **Sécurisation Maximale de l'API Gemini** :
  - Éradication absolue de toute clé API codée en dur dans le code source client et les fonctions Cloud.
  - Toutes les requêtes AI passent exclusivement par les variables d'environnement / secrets Supabase sans fuite sur le bundle public JavaScript.

### 🛠️ Notes Techniques (Développeurs)
- *Localisation (`cocktail_detail_sheet.dart`, `save_cocktail_dialog.dart`, `bar_cocktails_hub_screen.dart`, `stats_screen.dart`, `adaptive_app_shell.dart`, `cellar_switcher_sheet.dart`, `pending_actions_sheet.dart`)* :
  - Conditionnement dynamique précis basé sur `isFr = Localizations.localeOf(context).languageCode == 'fr'`.
  - Passage en `Wrap` adaptatif sur l'en-tête cocktail pour éliminer tout débordement de mise en page.
- *Résilience & Parsing Hors-Ligne (`tasting_ai_assistant_service.dart`)* :
  - Extraction automatique par expression régulière des notes dictées (ex: « 8.5 sur 10 ») en mode hors-ligne sans dépendance à l'API externe.
- *Sécurité API (`constants.dart`, `gemini_model_registry.dart`, `scan-label/index.ts`)* :
  - Purge des clés compromises et bascule sur des valeurs par défaut vides.

---

## [v1.2.1+49] — 2026-09-07

### 🍷 Ce qui change pour vous / What's New for You
- **Localisation Intégrale en Anglais (Full English Localization)** : Lorsque vous choisissez l'anglais dans les réglages (ou sur un appareil configuré en anglais), l'ensemble de l'application est désormais traduit dans un anglais œnologique authentique et naturel.
- **Toutes les sections traduites** :
  - **Cave / Cellar** : Tri (« Vintage », « Estimated Value », etc.), groupements (« Type / Color », « Maturity / Peak », etc.), filtres (« Furniture & Shelves », « Pair wine with dish », « Favorites », etc.), puces d'étagères, menus d'actions, et bannière de valorisation.
  - **Fiche Bouteille / Bottle Details** : Carte d'évaluation, fenêtre de garde et d'apogée, accords mets & vins, conseils de service et carafage, notes techniques de vinification, terroirs et histoire, gestion des stocks et mouvements.
  - **Bar & Cocktails** : Ingrédients du bar (Glaçons, Agrumes, Herbes, Mixers, Sirops, etc.), filtres du bar et du catalogue, tri et recherche, équipement du barman et alternatives maison (Shaker, Jigger, Passoire, Pilon, Cuillère).
  - **Carnet de Dégustation / Journal** : Cartes et filtres de dégustation (« My Cellar », « Out-of-Cellar », « Favorites », « Top Rated »), badges œnologiques et progression, options de dégustation rapide et raccourcis.
  - **Profil Utilisateur / Profile** : Onglets (« Palate », « Settings », « Tools », « Account »), radar de profil gustatif, export de cave CSV/PDF, gestion des amis et préférences.
- **Traductions dynamiques instantanées** : Le basculement de langue met à jour instantanément tous les écrans, boîtes de dialogue et fiches sans nécessiter de redémarrage.

### 🛠️ Notes Techniques (Développeurs)
- *Localisation dynamique (`cellar_screen.dart`, `bottle_detail_screen.dart`, `bar_cocktails_hub_screen.dart`, `journal_screen.dart`, `profile_screen.dart`)* :
  - Support systématique de `isFr = Localizations.localeOf(context).languageCode != 'en'` sur toutes les vues de présentation.
  - Découplage des clés de filtres internes (`all`, `ready`, `almost`, `custom`, `gin`, `rhum`, etc.) des libellés affichés.
- *Modèles de domaine localisés (`bottle.dart`, `cellar_sort_by.dart`, `cellar_group_by.dart`, `cellar_furniture.dart`, `bar_pantry_item.dart`)* :
  - Ajout des méthodes `localizedLabel(bool isFr)`, `getLocationSummary(bool isFr)`, `getProvenanceDisplay([bool isFr])`, `describeSlotCode(code, [bool isFr])`, et `label([bool isFr])`.
- *Validation et Tests (`multi_language_dynamic_switching_test.dart`)* :
  - Couverture complète des 12 langues supportées, des enums de tri et groupement, et des descriptions d'emplacements.

---

## [v1.2.1+48] — 2026-09-07

### 🍷 Ce qui change pour vous
- **Accès direct « Meubles & Rayonnages » sur Ordinateur & Mobile** : Un bouton dédié « Meubles & Rayonnages » est désormais directement accessible dans la barre latérale sur grand écran (ordinateur) et dans la barre de filtres principale de la cave. Plus besoin de chercher dans les sous-menus de l'en-tête !
- **Synchronisation automatique des deux domaines Web** : Les deux adresses web officielles (`chatmelier.github.io` et `flaviendaussy.github.io`) sont désormais rigoureusement synchronisées à la même version, évitant tout décalage d'affichage selon le lien utilisé.
- **Purge automatique du cache navigateur** : L'application web invalide et recharge automatiquement ses composants (scripts principaux et cache de service) pour garantir que vous ayez toujours la dernière version sans manipulation manuelle de l'historique du navigateur.

### 🛠️ Notes Techniques (Développeurs)
- *Ergonomie Desktop & Cave (`adaptive_app_shell.dart`, `cellar_screen.dart`)* :
  - Ajout de `_SidebarActionItem` avec `Icons.shelves` dans les « ACTIONS RAPIDES » du shell Bureau / Desktop.
  - Ajout d'une `ActionChip` dorée « Meubles & Rayonnages » dans `_buildFilterRow` de `CellarScreen`.
- *PWA & Cache-Busting (`app/web/index.html`, `build_and_sync_web.sh`)* :
  - Désenregistrement automatique des anciens Service Workers et purge des caches `CacheStorage` dans l'en-tête HTML.
  - Injection dynamique d'un suffixe d'invalidation d'URL `main.dart.js?v=${VERSION}-${BUILD_TIME}` dans `flutter_bootstrap.js`.
- *Déploiement Dual-Domain (`build_and_sync_web.sh`)* :
  - Déploiement automatique vers `chatmelier.github.io` (`Chatmelier/chatmelier.github.io.git`) et vers `flaviendaussy.github.io` (`user-pages`) à chaque build.

---

## [v1.2.1+47] — 2026-09-07

### 🍷 Ce qui change pour vous
- **Affichage instantané des meubles & emplacements sur la Web App** : Résolution du délai d'affichage et du cache navigateur mobile : lorsque vous rangez une bouteille dans un meuble ou une étagère, l'emplacement apparaît immédiatement et ne reste plus bloqué sur "Ranger dans un meuble".
- **Libellés naturels « Étagère 1, 2... » pour les placards** : Les étagères libres ne sont plus affichées sous la forme de coordonnées matricielles (A1, A2...) mais avec un libellé clair et naturel (« Étagère 1 », « Étagère 2 »).
- **Puces d'emplacements dans la cave** : Les filtres et résumés d'emplacements dans la cave prennent désormais en compte les meubles et leurs étagères au lieu de classer les bouteilles en « Non classé ».
- **Cache-Busting Web PWA** : Chargement systématique de la dernière version de l'application web sans rétention de vieux fichiers par le cache du navigateur mobile.

### 🛠️ Notes Techniques (Développeurs)
- *Synchronisation Offline & Cache (`cellar_repository.dart`, `offline_storage_service.dart`, `bottle_detail_screen.dart`)* :
  - `applyOfflineUpdateBottle` intègre désormais `furniture_id` et `furniture_slot`.
  - `assignBottleToSlot` et `getBottleById` synchronisent instantanément les modifications dans le cache local hors-ligne.
  - `_loadBottleDetails` met à jour le cache local dès réception de la réponse Supabase.
- *Web PWA Cache-Busting (`app/web/index.html`, `index.html`, `404.html`)* :
  - Chargement dynamique de `flutter_bootstrap.js` avec paramètre d'invalidation de cache `?v=`.
- *Résumé d'emplacements (`cellar_screen.dart`)* :
  - `_buildLocationSummaryChips` intègre désormais les identifiants et libellés de meubles et étagères.

---

## [v1.2.1+46] — 2026-09-07

### 🍷 Ce qui change pour vous
- **Placard & Étagères libres sans largeur ni contrainte** : Le mode « Placard / Rangement libre » n'impose plus aucune largeur ni nombre de colonnes ni de min/max de bouteilles. Vous choisissez uniquement votre nombre d'étagères/niveaux, et chaque niveau accueille vos bouteilles en toute liberté et sans limite de quantité.
- **Aperçu visuel épuré du placard** : L'éditeur de meuble affiche directement des étagères ouvertes en bois sans alvéoles rigides, illustrant parfaitement le rangement en vrac de style placard de cuisine.
- **Emplacement visible en vue liste** : Dans la liste de vos bouteilles, l'emplacement en meuble ou étagère s'affiche désormais instantanément avec l'icône de repère géographique.
- **Synchronisation & Déploiement Web App** : Recompilation complète de la Web App et synchronisation directe des fichiers de déploiement en ligne.

### 🛠️ Notes Techniques (Développeurs)
- *Éditeur de Meuble (`furniture_editor_dialog.dart`)* :
  - Masquage intégral des contrôles de largeur/colonnes pour le type `cupboard`. Colonne fixée à 1 et étagères configurables de 1 à 14.
  - Suppression de l'affichage de capacité par case ; affichage de la mention « Capacité libre & indéfinie ».
  - Rendu d'aperçu spécifique en étagères horizontales ouvertes sans colonnes A/B/C ni grilles de cases.
- *Vue Liste Bouteille (`bottle_list_item.dart`)* :
  - Utilisation de `bottle.hasLocation` et de `bottle.locationSummary` pour garantir la visibilité des rangements meubles et étagères au même titre que les coordonnées manuelles.

---

## [v1.2.1+45] — 2026-09-07

### 🍷 Ce qui change pour vous
- **Correction de l'import Excel / CSV** : Résolution de l'erreur SQL `invalid input syntax for type uuid: "import-excel"` qui empêchait l'accès à l'outil d'importation.
- **Affichage fiable de l'emplacement et du meuble** : Vos bouteilles rangées affichent immédiatement et sans délai leur meuble, leur étagère ou case ainsi que le schéma visuel dès l'attribution.
- **Bouton « Retirer du meuble » & « Déplacer » fluides** : Possibilité de retirer une bouteille d'un meuble en un clic pour la remettre en stockage libre, ou de la déplacer instantanément vers un autre meuble.
- **Repères de cave dans la liste de vos vins** : Vos cartes de vins dans la vue principale indiquent désormais aussi l'étagère ou l'alvéole de chaque bouteille.

### 🛠️ Notes Techniques (Développeurs)
- *Routing (`router.dart`)* :
  - Déplacement de la route `/cellar/import-excel` avant `/cellar/:id` pour éviter la capture erronée du chemin littéral par le paramètre d'URL dynamique. Ajout de l'alias direct `/cellar-import-excel`.
- *Fiche Bouteille (`bottle_detail_screen.dart`)* :
  - Injection des attributs `furnitureId`, `furnitureSlot`, `purchaseLocation`, `sourceType`, `sourceDetails`, `bottleSize`, etc., lors de la reconstruction de `bottleObj` et dans le repli hors-ligne.
  - Rafraîchissement automatique de la vue via `await _loadBottleDetails()` dès la fermeture de `ShelfGridViewSheet`.
  - Intégration du bouton et dialogue de désassignation (`onUnassignRequested`).
- *Composants UI (`furniture_graphic_card.dart`, `bottle_card.dart`)* :
  - `FurnitureGraphicCard` gère élégamment le cas où le meuble est en cours de chargement avec un repli textuel enrichi.
  - `BottleCard` affiche la localisation (étagère ou slot) sur chaque carte de la grille de cave.

---

## [v1.2.1+44] — 2026-09-07

### 🍷 Ce qui change pour vous
- **Nouveau meuble « Placard / Rangement libre »** : Vous pouvez désormais créer des meubles sans alvéoles strictes (comme un placard de cuisine ou une étagère verticale) où les bouteilles se déplacent librement et coexistent sur chaque niveau sans conflit de place ni alerte de collision.
- **Graphique visuel du meuble dans la fiche vin** : Chaque fiche de vin affiche désormais un rendu graphique immersif de son meuble (armoire avec étagères en bois ou casier matriciel avec halo doré sur l'emplacement) accompagné du détail sommelier textuel clair.
- **Correction d'affichage de l'emplacement** : Finie l'invitation permanente *"Ranger dans un meuble"* qui s'affichait même lorsque votre bouteille avait déjà un emplacement défini.

### 🛠️ Notes Techniques (Développeurs)
- *Cellar Furniture & Domain (`cellar_furniture.dart`, `bottle.dart`)* :
  - Ajout du type de forme `shapeCupboard = 'cupboard'` et du getter `isCupboard`.
  - Prise en charge des codes d'étagères sans collision et description sommelier des rangements libres.
  - Ajout des getters unifiés `hasLocation` et `locationSummary` sur `Bottle`.
- *UI (`furniture_graphic_card.dart`, `bottle_detail_screen.dart`, `shelf_grid_view_sheet.dart`)* :
  - Création du widget dédié `FurnitureGraphicCard` avec visualisation adaptative (étagères de placard avec capsules colorées ou grille 2D avec alvéole pulsante).
  - Conditionnement de l'état vide dans `BottleDetailScreen` par `bottleObj.hasLocation`.
  - Vue `_buildCupboardView` avec dépôt direct par étagère sans modale de Swap.

---

## [v1.2.0+43] — 2026-09-06

### 🍷 Ce qui change pour vous
- **Médailles & Badges Chatmelier illustrés** : 31 de vos plus beaux badges arborent désormais leur illustration exclusive réalisée sur-mesure dans l'univers visuel du Chatmelier (médaillons ciselés de pampres de vigne, tenue de sommelier et verres de dégustation dédiés).
- **Attribution des badges 100% fidèle à votre cave** : Fini les faux déblocages ! Le calcul des badges distingue désormais rigoureusement vos vins authentiques de vos spiritueux et liqueurs, élimine les doublons de comptage et valide avec une précision œnologique chaque région, cépage et palier d'apogée.
- **Historique et dégustations harmonisés** : Vos notes de dégustation alimentent désormais avec une parfaite justesse votre profil œnologique et vos succès de dégustateur.

### 🛠️ Notes Techniques (Développeurs)
- *Badges System (`badge_evaluator.dart`, `badge_catalog.dart`)* :
  - Implémentation du discriminateur strict `_isWine` éliminant les faux positifs sur les spiritueux et liqueurs (e.g. Gin, Vodka, Pisco, Liqueurs de plantes, Crèmes de fruits enregistrées en vin fortifié).
  - Déduplication rigoureuse des bouteilles et dégustations par `matchedWineIds` et `matchedWineNames` pour éviter tout double-comptage.
  - Remplacement des recherches par sous-chaîne (`cot` pour Malbec, `voile` pour l'élevage sous voile, `nature` pour Pasteur) par des expressions complètes et rigoureuses.
  - Intégration de 31 illustrations haute résolution WebP 512x512 dans `assets/badges/` et enregistrement dans `BadgeCatalog`.
- *Qualité & Tests* :
  - 353 tests unitaires et d'intégration validés avec succès (`flutter test`).

---

## [v1.2.0+42] — 2026-09-05

### 🍷 Ce qui change pour vous
- **Journal de Dégustation fidèle** : Vos dégustations enregistrées (comme votre dernière bouteille dégustée hier soir) s'affichent désormais immédiatement dans votre historique, avec leur note exacte sur 10/10 (fini le 5/10 par erreur pour un 10/10 mérité !).
- **Interface de Cave épurée et aérée** : L'accès "Quel vin pour mon plat ?" est désormais direct en haut de cave. Les boutons redondants ont été retirés pour laisser tout l'espace nécessaire au nom de vos caves (comme "Londres" visible en entier).
- **Onglet "Degust." et recherche optimisée** : L'onglet de l'historique s'appelle désormais "Degust." et la loupe de recherche se place idéalement à gauche des sélecteurs pour les vins, spiritueux et cocktails.
- **Fluidité des annonces** : L'annonce d'ouverture s'affiche désormais proprement au lancement de l'application et ne vous interrompt plus lorsque vous déverrouillez simplement votre téléphone.

### 🛠️ Notes Techniques (Développeurs)
- *Monetization (`admob_service.dart`, `app.dart`)* :
  - `preloadAppOpenAd` retourne désormais un `Future<bool>` piloté par un `Completer<bool>` pour permettre un `await` sécurisé.
  - Implémentation de `showAppOpenAdOnLaunch(timeout: 2.5s)` évitant l'échec de la vérification initiale de 50ms sur démarrage à froid.
  - Ajout des écouteurs `onPause` et `onHide` avec enregistrement de `_lastPausedTime`. Conditionnement de `onResume` à une absence en arrière-plan d'au moins 30 secondes pour bloquer l'affichage au simple verrouillage/déverrouillage d'écran.
- *Journal & Tasting (`tasting_entry.dart`, `journal_screen.dart`, `sync_service.dart`)* :
  - Normalisation unifiée de la note via les getters `displayRating` (remise à l'échelle 0..10 si <= 5.0) et `formattedRating`.
  - Intégration de la lecture de secours des colonnes plates (`wine_name`, `vintage`, `region`, etc.) dans `TastingEntry.fromJson` pour le parsing direct de la file hors-ligne.
  - Fallback automatique dans `_resilientInsertTastingLog` en cas d'erreur de schéma `PGRST204` sur les colonnes étendues (`bottle_owner_id`), avec sauvegarde immédiate dans le cache local `addCachedTasting`.
- *UI & Navigation (`cellar_screen.dart`, `cocktails_screen.dart`, `main_screen.dart`)* :
  - Suppression de l'AppBar supérieure de cave : retrait de l'icône profil, des 3 points et du bouton de statistiques redondant avec la barre inférieure.
  - Sélecteur de cave agrandi en largeur dynamique sans contrainte de troncature.
  - Bouton "Quel vin pour mon plat ?" placé en bannière d'accès direct en haut de cave.
  - Raccourci recherche positionné à gauche du toggle "Vins / Spiritueux" et ajusté dans le module cocktails.
  - Renommage de l'onglet de navigation en "Degust.".
- *Tests & Qualité* :
  - 353 tests unitaires et widgets validés sans aucune régression (`flutter test`).

---

## [v1.2.0+41] — 2026-09-05
- Refonte des filtres de cave, ajout du système de badges de dégustation, support de l'export d'accords mets-vins et intégration initiale AdMob UMP.
