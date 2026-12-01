# Migrations déjà en production, posées à la main

De 001 à 080 (il n'y a pas de 076), collées dans le SQL Editor jusqu'en octobre 2026, avant que
`.github/workflows/supabase-deploy.yml` n'envoie les migrations. **Elles ne se rejouent jamais** : `supabase db push`
ne lit que `supabase/migrations/`.

Vérifié le 01/12/2026 contre le catalogue de la production : tout ce que créent 028 à 080 y est. De 003 à 026, une
douzaine n'y sont qu'en partie (fonctions et index remplacés depuis) : la 031 a réconcilié le schéma réel. Raison de
plus de ne pas les rejouer.

Elles servent aux bancs d'essai (`tool/base_jetable/`) et à comprendre l'histoire du schéma.
