# Essayer la Loupe AR sans supermarché

Un faux rayon de deux mètres (114 bouteilles, 34 vins, des prix) est accroché au mur de la scène virtuelle de
l'émulateur. Un faux serveur, sur le PC, joue l'IA : il reconnaît les textes par leurs mots, et les planches d'images par
le petit code de couleurs imprimé sous chaque étiquette. Aucun compte, aucun appel payant, aucune donnée réelle.

Ce banc vérifie toute la chaîne de la vraie application : la photo prise par le téléphone, le lecteur de texte d'Android,
la carte du rayon, les bulles, « Figer », « Rec ». Il ne dit rien du flou d'une vraie main, des reflets, ni de l'iPhone.

```
cd tool/ar_bench/emulateur
./essai.sh rayon            # une fois : fabrique rayon.png et verite.json
./essai.sh serveur          # à laisser tourner
./essai.sh emulateur        # à laisser tourner ; l'AVD par défaut est medium_phone, ouvert sans rien y enregistrer
./essai.sh construire       # l'application d'essai, à côté de la vraie (identifiant « .essai »)
./essai.sh installer
./essai.sh bouger '[[900,-60,20,48,0,0]]'      # 48 cm devant le rayon, main qui tremble un peu
./essai.sh ouvrir           # puis « Loupe AR »
./essai.sh bouger '[[12,-60,20,48,0,0],[2.5,-30,20,48,2,0],[600,-30,20,48,0,0]]'
./essai.sh suite balayage 5 8                  # cinq captures côte à côte
./essai.sh seance s1                           # l'archive de « Rec », ouverte
```

Sur un PC lent, le lecteur de texte d'Android met dix à trente secondes par photo. Au bout de quatre, la Loupe passe la main
à l'IA : le journal dit « 0 lignes en null ms », et rien du chemin normal n'est vérifié. Pour le voir, allonger `patienceTexte`
et `_patienceTelephoneLent` (`LecteurRayonAr`) le temps d'une construction, puis les remettre.

Un mouvement est une liste d'étapes `[secondes, x cm, y cm, distance cm, lacet°, tangage°]`. Le rayon va de -100 à
100 cm ; à 48 cm, l'émulateur (960 × 1280 points) voit les étiquettes comme un vrai téléphone à 85 cm.

Les fichiers vont dans `$BANC_AR` (par défaut un dossier temporaire). Ne jamais lancer ce banc sur `chatmelier_pixel7`.
