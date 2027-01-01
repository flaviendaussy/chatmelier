# camera_avfoundation 0.10.2, avec trois retouches

Copie de l'extension officielle ([flutter/packages](https://github.com/flutter/packages/tree/main/packages/camera/camera_avfoundation),
licence BSD, voir `LICENSE`), sans ses essais ni son exemple.

Les retouches sont dans `DefaultCamera.swift`, repérées par `CHATMELIER`. Elles ne jouent que quand l'app règle elle-même
la qualité du JPEG, ce que seule la Loupe du rayon fait :

| Qualité | Ce que fait la caméra |
|---|---|
| 90 | photo entière et silencieuse, pose limitée |
| 95 | photo entière et silencieuse, pose libre (la lumière clignote) |
| 100 | la caméra ordinaire |

1. **La photo entière et silencieuse** (`captureToFile`) : pleine définition du capteur, sans bruit de déclencheur. Sur un
   iPhone qui ne sait pas se taire (avant iOS 18), elle rend l'erreur `ShutterSoundRequired` et la Loupe lit une image
   du viseur. L'extension officielle ne prend la pleine définition qu'avec `ResolutionPreset.max`, qui passe aussi le
   viseur et le flux d'images à douze millions de points.
2. **Une seule image, tout de suite** (`photoQualityPrioritization = .speed`) : plusieurs images fondues en une, pendant
   que la main bouge, font un flou.
3. **La pose limitée** (`capExposureDuration`) : au plus 1/600 s en pleine lumière, 1/60 s dans la pénombre. L'exposition
   automatique compense par la sensibilité. La limite est revue après chaque photo.

**Mettre à jour** : recopier `lib/` et `ios/` de la nouvelle version, refaire les retouches, changer la version ici et
dans `pubspec.yaml`. Si l'extension officielle sait un jour le faire, supprimer ce dossier et son `dependency_overrides`.
