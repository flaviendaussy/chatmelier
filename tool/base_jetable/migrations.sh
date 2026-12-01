# Où sont les migrations (chargé par base_jetable.sh et base_fidele.sh ; DEPOT doit être posé).
#
# supabase/migrations_archive/ : déjà en production, posées à la main (001 à 080). `supabase db push` ne les voit pas.
# supabase/migrations/         : celles qu'il envoie, et que l'historique de la base retient.

# Le fichier d'une migration, par son début : 083, ou 20261201233000.
migration() {
  local d f
  for d in migrations_archive migrations; do
    for f in "$DEPOT/supabase/$d/$1"_*.sql; do
      [ -f "$f" ] && { echo "$f"; return 0; }
    done
  done
  echo "migration $1 introuvable (ni dans l'archive, ni dans supabase/migrations)" >&2
  return 1
}

# Les arguments, « a_venir » remplacé par toutes celles de supabase/migrations/, dans l'ordre où elles partent.
migrations_nommees() {
  local n f
  for n in "$@"; do
    if [ "$n" = a_venir ]; then
      for f in "$DEPOT"/supabase/migrations/[0-9]*_*.sql; do
        [ -f "$f" ] && basename "$f" | sed 's/_.*//'
      done
    else
      migration "$n" >/dev/null || return 1
      echo "$n"
    fi
  done
}
