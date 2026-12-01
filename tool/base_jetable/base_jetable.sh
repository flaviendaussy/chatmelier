#!/usr/bin/env bash
# Une base Postgres jetable pour essayer les migrations avant la production.
#
#   tool/base_jetable/base_jetable.sh 047 051 052     # socle, puis ces migrations, puis les essais
#   tool/base_jetable/base_jetable.sh 074 a_venir     # « a_venir » : toutes celles de supabase/migrations/
#
# Une migration se nomme par son début : trois chiffres (074) ou un horodatage (20261201233000). Elle est
# cherchée dans supabase/migrations_archive/ (déjà en production, posées à la main jusqu'à la 080), puis
# dans supabase/migrations/ (que `supabase db push` envoie).
#
# Postgres 17, la version de la production (pgvector/pgvector:pg17). Écoute sur 127.0.0.1:55432 seulement,
# sans mot de passe, et disparaît à la fin (`--rm`).
# Les essais sont les fichiers tool/base_jetable/essais/<début>_*.sql des migrations
# demandées : chacun lève une exception au premier écart, ce qui arrête tout.
set -euo pipefail

ICI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPOT="$(cd "$ICI/../.." && pwd)"
NOM=chatmelier_base_jetable
PORT=55432
IMAGE=pgvector/pgvector:pg17
. "$ICI/migrations.sh"

docker rm -f "$NOM" >/dev/null 2>&1 || true
docker run -d --rm --name "$NOM" -p 127.0.0.1:$PORT:5432 \
  -e POSTGRES_HOST_AUTH_METHOD=trust "$IMAGE" >/dev/null
trap 'docker rm -f "$NOM" >/dev/null 2>&1 || true' EXIT

for _ in $(seq 1 60); do
  docker exec "$NOM" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 0.5
done
sleep 1

psql_() { PGOPTIONS="${PGOPTIONS:--c client_min_messages=warning}" psql "postgresql://postgres@127.0.0.1:$PORT/postgres" -X -q -v ON_ERROR_STOP=1 "$@"; }

echo "▸ socle"
psql_ -f "$ICI/socle.sql" >/dev/null

NOMS=$(migrations_nommees "$@") || exit 1; set -- $NOMS
for n in "$@"; do
  f=$(migration "$n")
  echo "▸ migration $(basename "$f")"
  psql_ -f "$f"
  echo "▸ rejouée (idempotence)"
  psql_ -f "$f" >/dev/null
done

for n in "$@"; do
  for e in "$ICI"/essais/"$n"_*.sql; do
    [ -f "$e" ] || continue
    echo "▸ essais $(basename "$e")"
    PGOPTIONS="-c client_min_messages=notice" psql_ -f "$e"
  done
done
echo "✅ tout est passé"
