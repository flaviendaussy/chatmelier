# camera_avfoundation 0.10.2, avec une retouche

Copie de l'extension officielle ([flutter/packages](https://github.com/flutter/packages/tree/main/packages/camera/camera_avfoundation),
licence BSD, voir `LICENSE`), sans ses essais ni son exemple.

**La retouche** : `DefaultCamera.swift`, fonction `captureToFile`, repérée par `CHATMELIER`. Quand l'app règle elle-même
la qualité du JPEG (seule la Loupe du rayon le fait), la photo est prise à la pleine définition du capteur, sans bruit
de déclencheur. Sur un iPhone qui ne sait pas se taire (avant iOS 18), elle rend l'erreur `ShutterSoundRequired` et la
Loupe lit une image du viseur.

L'extension officielle ne prend la pleine définition qu'avec `ResolutionPreset.max`, qui passe aussi le viseur et le
flux d'images à douze millions de points.

**Mettre à jour** : recopier `lib/` et `ios/` de la nouvelle version, refaire la retouche, changer la version ici et
dans `pubspec.yaml`. Si l'extension officielle sait un jour le faire, supprimer ce dossier et son `dependency_overrides`.
