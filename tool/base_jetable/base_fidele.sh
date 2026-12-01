#!/usr/bin/env bash
# La base d'essai FIDÈLE : le schéma réel de production (tables, politiques, fonctions, droits ;
# aucune donnée), les droits exacts du SQL Editor, et les essais de parcours.
#
#   tool/base_jetable/base_fidele.sh a_venir         # tout supabase/migrations/, deux fois chacune, puis les essais
#   tool/base_jetable/base_fidele.sh 081 082 083     # celles-ci seulement (archive ou à venir)
#   FRAIS=1 tool/base_jetable/base_fidele.sh 083     # relit d'abord le schéma de production
#   GARDER=1 tool/base_jetable/base_fidele.sh        # laisse la base ouverte (127.0.0.1:55433)
#
# Pourquoi : le socle écrit à la main (`socle.sql`) laissait `display_name` facultatif et `auth.users`
# lisible. Il a caché deux pannes de production pendant des mois (inscriptions, partage de cave).
# À passer AVANT de coller une migration, en plus de `base_jetable.sh`.
#
# Le schéma vient de pg_catalog, par le rôle d'analyse en lecture seule ; il est gardé hors du dépôt
# (~/.cache/chatmelier), et relu au bout d'un jour.
set -euo pipefail
ICI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; F="$ICI/fidele"; DEPOT="$(cd "$ICI/../.." && pwd)"
CACHE="$HOME/.cache/chatmelier"; SCHEMA="$CACHE/schema_prod.sql"; NOM=chatmelier_base_fidele; PORT=55433
. "$ICI/migrations.sh"
NOMS=$(migrations_nommees "$@") || exit 1; set -- $NOMS
mkdir -p "$CACHE"
if [ -n "${FRAIS:-}" ] || [ ! -s "$SCHEMA" ] || [ -n "$(find "$SCHEMA" -mmin +1440)" ]; then
  echo "▸ lecture du schéma de production"
  if python3 "$F/cloner_schema.py" "$SCHEMA.neuf"; then mv "$SCHEMA.neuf" "$SCHEMA"; else
    [ -s "$SCHEMA" ] && echo "  (illisible : on garde celui de $(date -r "$SCHEMA" +%d/%m))" || exit 1; fi
fi
docker rm -f $NOM >/dev/null 2>&1 || true
# Le superutilisateur s'appelle `supabase_admin`, comme chez Supabase ; `postgres`, le rôle du SQL Editor
# et le propriétaire des tables, n'en est pas un (des déclencheurs regardent `current_user`).
docker run -d --rm --name $NOM -p 127.0.0.1:$PORT:5432 -e POSTGRES_HOST_AUTH_METHOD=trust \
  -e POSTGRES_USER=supabase_admin -e POSTGRES_DB=postgres pgvector/pgvector:pg17 >/dev/null
[ -n "${GARDER:-}" ] || trap 'docker rm -f $NOM >/dev/null 2>&1 || true' EXIT
for _ in $(seq 1 60); do docker exec $NOM pg_isready -U supabase_admin >/dev/null 2>&1 && break; sleep 0.5; done; sleep 1
U="postgresql://supabase_admin@127.0.0.1:$PORT/postgres"; E="postgresql://postgres@127.0.0.1:$PORT/postgres"
P() { PGOPTIONS="-c client_min_messages=warning" psql "$U" -X -q -v ON_ERROR_STOP=1 "$@"; }
P -f "$F/socle_supabase.sql"
P -f "$SCHEMA" 2>"$CACHE/chargement.err" || { echo "échec du chargement :"; head -5 "$CACHE/chargement.err"; exit 1; }
P -f "$F/droits_du_sql_editor.sql"
P <<'SQL'
-- Une session comme PostgREST la pose.
CREATE FUNCTION public.essai_session(p uuid, p_anonyme boolean DEFAULT false, p_role text DEFAULT 'authenticated') RETURNS void LANGUAGE sql AS
$$ SELECT set_config('request.jwt.claims', CASE WHEN p IS NULL THEN jsonb_build_object('role','anon')::text
     ELSE jsonb_build_object('sub', p, 'role', p_role, 'is_anonymous', p_anonyme)::text END, false) $$;
GRANT EXECUTE ON FUNCTION public.essai_session(uuid, boolean, text) TO PUBLIC;
SQL
echo "▸ base fidèle prête ($(grep -c '^CREATE TABLE' "$SCHEMA") tables, $(grep -c '^CREATE POLICY' "$SCHEMA") politiques)"
for n in "$@"; do
  f=$(migration "$n")
  for passage in 1 2; do
    PGOPTIONS="-c client_min_messages=warning" psql "$E" -X -q -v ON_ERROR_STOP=1 -f "$f" >/dev/null
    echo "▸ $(basename "$f") collée comme dans le SQL Editor, passage $passage"
  done
done
if [ -n "${ESSAIS:-oui}" ] && [ "$#" -gt 0 ]; then
  for n in "$@"; do
    for e in "$F"/essais/"$n"_*.sql; do
      [ -f "$e" ] || continue
      echo "▸ essais fidèles $(basename "$e")"
      PGOPTIONS="-c client_min_messages=notice" psql "$U" -X -q -v ON_ERROR_STOP=1 -f "$e" 2>&1 | sed 's/^psql:[^ ]* NOTICE: */  /'
      [ "${PIPESTATUS[0]}" = 0 ] || exit 1
    done
  done
  echo "▸ chaque façon de s'inscrire"
  psql "$U" -X -q -v ON_ERROR_STOP=1 -t -f "$F/comptes.sql" 2>&1 | sed 's/^psql:[^ ]* NOTICE: */  /' | grep -v "^ *$" ; [ "${PIPESTATUS[0]}" = 0 ] || exit 1
  echo "▸ le parcours à deux comptes"
  python3 "$F/parcours.py"
fi
echo "✅ base fidèle : tout est passé"
