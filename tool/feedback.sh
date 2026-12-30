#!/usr/bin/env bash
# ==============================================================================
# Chatmelier — dépouillement des remontées « secouer pour commenter »
# ==============================================================================
#
#   ./tool/feedback.sh              les 50 dernières remontées
#   ./tool/feedback.sh 200          les 200 dernières
#   ./tool/feedback.sh --count      combien il y en a, par mois
#   ./tool/feedback.sh --sql "…"    une requête libre (lecture seule de toute façon)
#   ./tool/feedback.sh --usage [jours]  ce qui sert : par fonction, fois et personnes (défaut 30 j)
#   ./tool/feedback.sh --couverture     ce que l'app sait des vins (cépages, élevage), goûtés et catalogue
#   ./tool/feedback.sh --ecarts-apogees écarts entre apogées corrigées/catalogue et les règles (ancre_du_vin.js)
#   ./tool/feedback.sh --sante [jours]  ce qui bloque des gens : comptes sans profil, refus du serveur,
#                                       inscriptions ratées, erreurs montrées (défaut 14 j) ; sort en
#                                       erreur s'il y a quelque chose de grave
#   ./tool/feedback.sh --signalements [jours]  les personnes signalées (défaut 30 j) — à traiter sous 24 h
#   ./tool/feedback.sh --imports [jours]       les listes importées dont un extrait est arrivé (défaut 30 j)
#   ./tool/feedback.sh --rejouer [extrait|fichier]  relit un extrait (le dernier, sinon ses premiers
#                                       caractères), ou une liste entière, avec le code du dépôt
#
#   Depuis la migration 043 (phase de test) — tous les niveaux, et qui :
#   ./tool/feedback.sh --errors [jours]              WARNING + ERROR groupés (défaut 10 j)
#   ./tool/feedback.sh --user <prénom> [jours]       fil chronologique d'une personne
#   ./tool/feedback.sh --around "2026-09-23 19:07" [minutes] [prénom]
#                                                    tout ce qui s'est passé autour d'un instant
#
# ⚠️  HEURES : `created_at` est l'heure MURALE de l'appareil (AppLogger l'envoie sans
#     fuseau, et la base la range comme de l'UTC). Chercher « 19:07 » en Écosse, c'est
#     donc chercher 19:07 tel quel, sans conversion.
#
# La chaîne de connexion vit dans ~/.chatmelier/feedback.env, HORS du dépôt, qui est
# public. Le rôle utilisé (`chatmelier_feedback_ro`) lit les journaux, l'usage, les coûts, les
# signalements et le catalogue. Depuis la migration 083 (sortie sur l'App Store), plus les palais,
# ni le contenu des dégustations, ni ce qui se dit au sommelier d'une carte (`MENU_CHAT`) ; jamais
# les adresses e-mail, ni les caves, sauf cinquante lignes au plus d'une liste importée (25/12), que
# la personne peut refuser et qui s'effacent au bout de 180 jours.
#
# LES CAPTURES. Depuis la migration 036, le champ « Capture: » n'est plus une URL mais un
# CHEMIN dans le bucket PRIVÉ `feedback` (`<user_id>/<uuid>.png`). C'est voulu : une
# capture d'écran montre tout ce que la personne avait sous les yeux, et un nom de fichier
# aléatoire dans un bucket public rendait l'URL indevinable, pas privée.
#   · à la main : Dashboard → Storage → bucket `feedback` → coller le chemin
#   · par programme : la fonction edge `sign-feedback-capture` signe une URL de 5 minutes
#     après avoir vérifié `profiles.is_admin` côté serveur.
# Les remontées antérieures portent encore une URL publique du bucket `labels` : elles
# restent ouvrables telles quelles.
#
# Mise en place :
#   1. sudo apt install postgresql-client
#   2. SQL Editor :  CREATE ROLE chatmelier_feedback_ro LOGIN PASSWORD '…';
#   3. appliquer supabase/migrations_archive/033_feedback_readonly_role.sql
#   4. URI du **Session pooler** (Dashboard → Connect), pas la connexion directe : celle-ci
#      n'est plus joignable qu'en IPv6, et un réseau sans IPv6 échoue avec « réseau non
#      accessible ». Utilisateur : chatmelier_feedback_ro.<ref du projet>.
#      mkdir -p ~/.chatmelier && chmod 700 ~/.chatmelier
#      echo 'CHATMELIER_FEEDBACK_URL="postgresql://chatmelier_feedback_ro.fvnybncauhbpsnikzeeq:…@aws-….pooler.supabase.com:5432/postgres"' \
#        > ~/.chatmelier/feedback.env
#      chmod 600 ~/.chatmelier/feedback.env
# ==============================================================================
set -euo pipefail

ENV_FILE="${CHATMELIER_FEEDBACK_ENV:-$HOME/.chatmelier/feedback.env}"

if [ ! -r "$ENV_FILE" ]; then
  echo "❌ $ENV_FILE introuvable ou illisible." >&2
  echo "   Voir la procédure de mise en place en tête de ce script." >&2
  exit 1
fi
# shellcheck disable=SC1090
source "$ENV_FILE"

if [ -z "${CHATMELIER_FEEDBACK_URL:-}" ]; then
  echo "❌ CHATMELIER_FEEDBACK_URL n'est pas défini dans $ENV_FILE." >&2
  exit 1
fi

if ! command -v psql > /dev/null 2>&1; then
  echo "❌ psql absent :  sudo apt install postgresql-client" >&2
  exit 1
fi

# `-v ON_ERROR_STOP=1` pour que le script échoue franchement plutôt qu'à moitié.
run() { psql "$CHATMELIER_FEEDBACK_URL" -v ON_ERROR_STOP=1 -X -q "$@"; }

case "${1:---last}" in
  --count)
    run -c "SELECT date_trunc('month', created_at)::date AS mois, count(*) AS remontees
            FROM public.app_diagnostic_logs
            WHERE tag = 'USER_FEEDBACK'
            GROUP BY 1 ORDER BY 1 DESC;"
    ;;

  --sql)
    [ $# -ge 2 ] || { echo "❌ --sql attend une requête" >&2; exit 1; }
    run -c "$2"
    ;;

  --errors)
    jours="${2:-10}"
    case "$jours" in ''|*[!0-9]*) echo "❌ « $jours » n'est pas un nombre de jours" >&2; exit 1 ;; esac
    # Un message par forme : identifiants et nombres remplacés par « # », sinon chaque
    # occurrence d'une même panne serait sa propre ligne.
    run -P pager=off -c "
      WITH l AS (
        SELECT l.level, l.tag, l.created_at, l.app_version,
               coalesce(p.display_name, left(l.user_id::text, 8), '—') AS qui,
               left(regexp_replace(l.message,
                 '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9]+', '#', 'g'), 150) AS forme
        FROM public.app_diagnostic_logs l
        LEFT JOIN public.profiles p ON p.id = l.user_id
        WHERE l.level IN ('warning', 'error', 'WARNING', 'ERROR')
          AND l.created_at >= now() - interval '$jours days')
      SELECT level, tag, count(*) AS n,
             string_agg(DISTINCT qui, ', ') AS qui,
             to_char(max(created_at), 'DD/MM HH24:MI') AS derniere,
             string_agg(DISTINCT app_version, ',') AS versions,
             forme
      FROM l GROUP BY level, tag, forme
      ORDER BY level DESC, n DESC
      LIMIT 80;"
    ;;

  --usage)
    # Ce qui sert vraiment (28/10) : les traces `Usage.trace` (et les anciennes
    # « AppLogger.info('USAGE', …) »), par fonction — combien de fois, combien de personnes,
    # quand pour la dernière fois —, puis les fonctions tracées dans le code que personne
    # n'a ouvertes sur la période.
    jours="${2:-30}"
    case "$jours" in ''|*[!0-9]*) echo "❌ « $jours » n'est pas un nombre de jours" >&2; exit 1 ;; esac
    run -P pager=off -c "
      SELECT message AS fonction, count(*) AS fois,
             count(DISTINCT coalesce(user_id::text, device_id)) AS personnes,
             to_char(max(created_at), 'DD/MM') AS derniere,
             string_agg(DISTINCT platform, ',') AS plateformes
      FROM public.app_diagnostic_logs
      WHERE tag = 'USAGE' AND created_at >= now() - interval '$jours days'
      GROUP BY message ORDER BY personnes DESC, fois DESC;"
    vues=$(run -A -t -c "SELECT DISTINCT message FROM public.app_diagnostic_logs
                         WHERE tag = 'USAGE' AND created_at >= now() - interval '$jours days';")
    tracees=$(grep -rhoE "Usage\.trace\(('[a-z_]+'|[^)]*)\)|'USAGE', *(menu\.cave \? )?'[a-z_]+'( : '[a-z_]+')?" "$(dirname "$0")/../app/lib" \
              | grep -oE "'[a-z_]+'" | tr -d "'" | grep -vx 'usage' | sort -u)
    jamais=$(comm -23 <(echo "$tracees") <(echo "$vues" | sort -u) | tr '\n' ' ')
    echo
    echo "Jamais ouvertes en $jours jours : ${jamais:-aucune}"
    ;;

  --couverture)
    # Ce que l'app sait vraiment des vins de la production (28/10) : leurs cépages (fiche,
    # base des vins connus), leur élevage (fiche, appellation, étiquette), pour les vins
    # goûtés — ceux de la carte des goûts — puis pour tout le catalogue. Les vins sont
    # exportés le temps du banc, puis effacés ; c'est le code de l'app qui juge.
    sortie="$(mktemp "${TMPDIR:-/tmp}/chatmelier_vins_XXXXXX.json")"
    trap 'rm -f "$sortie"' EXIT
    colonnes="w.id, w.name, w.producer, w.cuvee_parcel, w.wine_type, w.country, w.region, w.sub_region,
              w.appellation, w.classification, w.vintage, w.alcohol_pct, w.grapes, w.barrel_aging,
              w.elevage_type, w.elevage_months"
    run -A -t -c "SELECT json_build_object(
        'goutes', (SELECT coalesce(json_agg(x), '[]') FROM
                    (SELECT DISTINCT ON (w.id) $colonnes FROM public.tasting_log t JOIN public.wines w ON w.id = t.wine_id) x),
        'catalogue', (SELECT coalesce(json_agg(x), '[]') FROM (SELECT $colonnes FROM public.wines w) x));" > "$sortie"
    (cd "$(dirname "$0")/../app" && CHATMELIER_VINS_JSON="$sortie" CHATMELIER_VINS_DETAIL="${CHATMELIER_VINS_DETAIL:-}" \
      flutter test --run-skipped --tags bench test/_bench/couverture_des_vins_test.dart 2>&1 \
      | grep -vE '^[0-9]{2}:[0-9]{2} \+|^$|All tests passed')
    ;;

  --ecarts-apogees)
    # Boucle de recalibrage des règles de garde (13/12) : compare les fenêtres corrigées
    # par les utilisateurs (`user_overrides` / `apogee_source='utilisateur'`) et celles du
    # catalogue à `ancre_du_vin.js`, regroupées par appellation/domaine. Zéro PII.
    sortie="$(mktemp "${TMPDIR:-/tmp}/chatmelier_ecarts_XXXXXX.json")"
    trap 'rm -f "$sortie"' EXIT
    run -A -t -c "SELECT coalesce(json_agg(x), '[]') FROM (
        SELECT w.name, w.producer, w.cuvee_parcel, w.vintage, w.wine_type,
               w.country, w.region, w.sub_region, w.appellation, w.classification,
               w.ideal_drinking_start, w.ideal_drinking_end,
               w.peak_drinking_start, w.peak_drinking_end,
               w.user_overrides,
               w.external_links->'user_overrides' AS ext_user_overrides,
               w.external_links->>'apogee_source' AS apogee_source
        FROM public.wines w
      ) x;" > "$sortie"
    node "$(dirname "$0")/reference/ecarts_apogees.mjs" "$sortie"
    ;;

  --sante)
    # L'alarme (30/11) : la 074 a cassé toute inscription par e-mail pendant six semaines, et rien ne
    # sonnait. Ces requêtes l'auraient dit dès le premier compte, le 21/10.
    jours="${2:-14}"
    case "$jours" in ''|*[!0-9]*) echo "❌ « $jours » n'est pas un nombre de jours" >&2; exit 1 ;; esac
    grave=0
    compter() { run -A -t -c "$1"; }
    depuis="created_at >= now() - interval '$jours days'"

    n=$(compter "SELECT count(DISTINCT l.user_id) FROM public.app_diagnostic_logs l
                 LEFT JOIN public.profiles p ON p.id = l.user_id
                 WHERE l.user_id IS NOT NULL AND p.id IS NULL AND l.$depuis")
    if [ "$n" -gt 0 ]; then
      grave=1; echo "🔴 $n compte(s) actif(s) SANS PROFIL : ni cave, ni bouteille, ni journal. Coller la 082."
      run -P pager=off -c "
        SELECT left(l.user_id::text, 8) AS compte, l.platform, max(l.app_version) AS version, count(*) AS lignes,
               to_char(min(l.created_at), 'DD/MM HH24:MI') AS premiere, to_char(max(l.created_at), 'DD/MM HH24:MI') AS derniere
        FROM public.app_diagnostic_logs l LEFT JOIN public.profiles p ON p.id = l.user_id
        WHERE l.user_id IS NOT NULL AND p.id IS NULL AND l.$depuis
        GROUP BY 1, 2 ORDER BY max(l.created_at) DESC LIMIT 20;"
    else echo "🟢 Tous les comptes actifs ont un profil."; fi

    n=$(compter "SELECT count(*) FROM public.app_diagnostic_logs WHERE tag = 'INSCRIPTION' AND $depuis")
    if [ "$n" -gt 0 ]; then
      grave=1; echo "🔴 $n étape(s) d'inscription ratée(s) :"
      run -P pager=off -c "SELECT to_char(created_at, 'DD/MM HH24:MI') AS quand, left(message, 140) AS message
                           FROM public.app_diagnostic_logs WHERE tag = 'INSCRIPTION' AND $depuis ORDER BY created_at DESC LIMIT 15;"
    else echo "🟢 Aucune inscription ratée (082 : tag INSCRIPTION)."; fi

    n=$(compter "SELECT count(*) FROM public.app_diagnostic_logs
                 WHERE (message LIKE '%23503%' OR message LIKE '%42501%' OR message LIKE '%permission denied%') AND $depuis")
    if [ "$n" -gt 0 ]; then
      grave=1; echo "🔴 $n refus du serveur (clé étrangère, droit) :"
      run -P pager=off -c "
        SELECT count(*) AS n, string_agg(DISTINCT coalesce(p.display_name, left(l.user_id::text, 8), '—'), ', ') AS qui,
               to_char(max(l.created_at), 'DD/MM HH24:MI') AS derniere, l.tag,
               left(regexp_replace(l.message, '[0-9a-f]{8}-[0-9a-f-]{27}', '#', 'g'), 130) AS refus
        FROM public.app_diagnostic_logs l LEFT JOIN public.profiles p ON p.id = l.user_id
        WHERE (l.message LIKE '%23503%' OR l.message LIKE '%42501%' OR l.message LIKE '%permission denied%') AND l.$depuis
        GROUP BY l.tag, refus ORDER BY n DESC LIMIT 15;"
    else echo "🟢 Aucun refus de clé étrangère ni de droit."; fi

    n=$(compter "SELECT count(*) FROM public.app_diagnostic_logs WHERE tag = 'ERREUR_MONTREE' AND message NOT LIKE 'réseau :%' AND $depuis")
    if [ "$n" -gt 0 ]; then
      echo "🟠 $n erreur(s) montrée(s) à quelqu'un (hors réseau) :"
      run -P pager=off -c "
        SELECT count(*) AS n, string_agg(DISTINCT coalesce(p.display_name, '—'), ', ') AS qui,
               left(regexp_replace(l.message, '[0-9a-f]{8}-[0-9a-f-]{27}|[0-9]{3,}', '#', 'g'), 130) AS erreur
        FROM public.app_diagnostic_logs l LEFT JOIN public.profiles p ON p.id = l.user_id
        WHERE l.tag = 'ERREUR_MONTREE' AND l.message NOT LIKE 'réseau :%' AND l.$depuis GROUP BY 3 ORDER BY 1 DESC LIMIT 15;"
    else echo "🟢 Aucune erreur montrée (depuis la 89)."; fi

    n=$(compter "SELECT count(*) FROM public.app_diagnostic_logs WHERE tag = 'COMPTE' AND level = 'warning' AND message LIKE 'Compte réparé%' AND $depuis")
    [ "$n" -gt 0 ] && echo "🟠 $n compte(s) réparé(s) par l'app à la connexion." || true

    if [ "$(compter "SELECT to_regclass('public.signalements') IS NOT NULL")" = "t" ]; then
      n=$(compter "SELECT count(*) FROM public.signalements WHERE traite_le IS NULL" 2>/dev/null || echo 0)
      if [ "${n:-0}" -gt 0 ]; then grave=1; echo "🔴 $n signalement(s) à traiter (sous 24 h) : ./tool/feedback.sh --signalements"
      else echo "🟢 Aucun signalement en attente."; fi
    else echo "⚪ Signalements : migration 081 pas encore collée."; fi
    exit $grave
    ;;

  --signalements)
    # Les signalements (081, 29/10) : l'App Store demande d'y répondre sous vingt-quatre
    # heures. Le rôle d'analyse ne fait que lire : marquer `traite_le`, ou supprimer un
    # compte, se fait dans le SQL Editor.
    jours="${2:-30}"
    case "$jours" in ''|*[!0-9]*) echo "❌ « $jours » n'est pas un nombre de jours" >&2; exit 1 ;; esac
    run -P pager=off -c "
      SELECT to_char(s.cree_le, 'DD/MM HH24:MI') AS quand, s.motif,
             coalesce(a.display_name, '?') AS par, coalesce(c.display_name, '(compte supprimé)') AS qui,
             s.cible, left(coalesce(s.detail, ''), 120) AS detail,
             CASE WHEN s.traite_le IS NULL THEN '⚠️  à traiter' ELSE to_char(s.traite_le, 'DD/MM') END AS traite
      FROM public.signalements s
      LEFT JOIN public.profiles a ON a.id = s.auteur
      LEFT JOIN public.profiles c ON c.id = s.cible
      WHERE s.cree_le >= now() - interval '$jours days'
      ORDER BY s.traite_le IS NOT NULL, s.cree_le DESC;"
    ;;

  --imports)
    # Un extrait de chaque liste importée (25/12, `extraits_d_import.dart`) : le 24/12, deux cents
    # lignes ont été lues de travers, et rien n'en restait pour comprendre.
    jours="${2:-30}"
    case "$jours" in ''|*[!0-9]*) echo "❌ « $jours » n'est pas un nombre de jours" >&2; exit 1 ;; esac
    run -P pager=off -c "
      SELECT left(l.id::text, 8) AS extrait, to_char(l.created_at, 'DD/MM HH24:MI') AS quand,
             coalesce(p.display_name, left(l.user_id::text, 8), '—') AS qui, l.platform, l.app_version,
             left(l.message, 200) AS lecture
      FROM public.app_diagnostic_logs l LEFT JOIN public.profiles p ON p.id = l.user_id
      WHERE l.tag = 'EXTRAIT_IMPORT' AND l.created_at >= now() - interval '$jours days'
      ORDER BY l.created_at DESC LIMIT 60;"
    ;;

  --rejouer)
    # Ce qui vient de la base est ouvert dans un dossier temporaire, effacé ensuite : une cave ne reste
    # pas sur le poste, et n'entre jamais dans le dépôt, qui est public.
    quoi="${2:-dernier}"
    if [ -f "$quoi" ]; then
      fichier="$(realpath "$quoi")"; nom="$(basename "$quoi")"
    else
      filtre=""
      case "$quoi" in
        dernier) ;;
        *[!0-9a-f-]*) echo "❌ « $quoi » : ni un fichier, ni un extrait. Les extraits : $0 --imports" >&2; exit 1 ;;
        *) filtre="AND id::text LIKE '$quoi%'" ;;
      esac
      extrait() { run -A -t -c "SELECT metadata->>'$1' FROM public.app_diagnostic_logs
                                WHERE tag = 'EXTRAIT_IMPORT' $filtre ORDER BY created_at DESC LIMIT 1;"; }
      serre="$(extrait extrait)"; nom="$(extrait nom)"
      [ -n "$serre" ] || { echo "❌ Aucun extrait de ce nom n'est arrivé. Les extraits : $0 --imports" >&2; exit 1; }
      dossier="$(mktemp -d "${TMPDIR:-/tmp}/chatmelier_import_XXXXXX")"
      trap 'rm -rf "$dossier"' EXIT
      fichier="$dossier/liste"
      printf '%s' "$serre" | base64 -d | gunzip > "$fichier"
    fi
    (cd "$(dirname "$0")/../app" && CHATMELIER_IMPORT="$fichier" CHATMELIER_IMPORT_NOM="$nom" \
      flutter test --no-pub --run-skipped --tags bench test/_bench/rejouer_import_test.dart 2>&1 \
      | grep -vE '^[0-9]{2}:[0-9]{2} \+|^$|All tests passed')
    ;;

  --user)
    [ $# -ge 2 ] || { echo "❌ --user attend un prénom" >&2; exit 1; }
    nom="${2//\'/\'\'}"; jours="${3:-10}"
    case "$jours" in ''|*[!0-9]*) echo "❌ « $jours » n'est pas un nombre de jours" >&2; exit 1 ;; esac
    run -P pager=off -c "
      SELECT to_char(l.created_at, 'DD/MM HH24:MI:SS') AS quand, l.level, l.tag,
             l.platform, l.app_version, left(l.message, 170) AS message
      FROM public.app_diagnostic_logs l
      JOIN public.profiles p ON p.id = l.user_id
      WHERE p.display_name ILIKE '%$nom%'
        AND l.created_at >= now() - interval '$jours days'
      ORDER BY l.created_at
      LIMIT 400;"
    ;;

  --around)
    [ $# -ge 2 ] || { echo "❌ --around attend un instant : \"2026-09-23 19:07\"" >&2; exit 1; }
    instant="${2//\'/}"; minutes="${3:-15}"; nom="${4:-}"; nom="${nom//\'/\'\'}"
    case "$minutes" in ''|*[!0-9]*) echo "❌ « $minutes » n'est pas un nombre de minutes" >&2; exit 1 ;; esac
    filtre=""
    [ -n "$nom" ] && filtre="AND p.display_name ILIKE '%$nom%'"
    run -P pager=off -c "
      SELECT to_char(l.created_at, 'DD/MM HH24:MI:SS') AS quand,
             coalesce(p.display_name, left(l.user_id::text, 8), '—') AS qui,
             l.level, l.tag, left(l.message, 150) AS message,
             left(coalesce(l.error_details, ''), 120) AS detail
      FROM public.app_diagnostic_logs l
      LEFT JOIN public.profiles p ON p.id = l.user_id
      WHERE l.created_at BETWEEN timestamptz '$instant' - interval '$minutes minutes'
                             AND timestamptz '$instant' + interval '$minutes minutes'
        $filtre
      ORDER BY l.created_at
      LIMIT 400;"
    ;;

  --help|-h)
    sed -n '3,49p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'
    ;;

  *)
    limit="${1:-50}"
    [ "$limit" = "--last" ] && limit=50
    case "$limit" in
      ''|*[!0-9]*) echo "❌ « $limit » n'est pas un nombre" >&2; exit 1 ;;
    esac
    # Format étendu : les commentaires sont longs et tiennent mal en colonnes.
    # Les retours seulement : depuis 043 le rôle voit tout, et le mode par défaut doit
    # rester ce qu'il a toujours été.
    run -x -c "SELECT created_at, platform, app_version, device_id, message
               FROM public.app_diagnostic_logs
               WHERE tag = 'USER_FEEDBACK'
               ORDER BY created_at DESC
               LIMIT $limit;"
    ;;
esac
