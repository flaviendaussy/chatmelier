-- 14/12/2026 — Performance de la console fondateur (timeout Postgres 57014 observé le 13/12 à 23h52).
--
-- Sur 32 000 lignes de `app_diagnostic_logs` (29 Mo de tas) :
-- 1. `idx_logs_created_at` ne couvrait que `created_at` : chaque RPC de la console lisait 2 000 pages
--    de tas (y compris metadata/message) juste pour compter `user_id`, `platform`, `level`, `tag`.
--    L'index couvrant `idx_logs_console_couvrant` permet un Index-Only Scan (~1 Mo au lieu de 29 Mo).
-- 2. `admin_metriques_quotidiennes` et `admin_erreurs_par_jour` exécutaient 2 à 6 sous-requêtes
--    corrélées par jour de calendrier (jusqu'à 540 parcours complets sur 90 jours, ~1 800 ms à chaud,
--    > 8 s à froid → `57014`). Un seul passage `GROUP BY` + `LEFT JOIN` les ramène à ~20 ms.
-- 3. La liste des comptes administrateurs (`v_admins`) est lue une seule fois par appel au lieu
--    d'évaluer `EXISTS (SELECT 1 FROM public.profiles ...)` 30 000 fois par requête.
-- Signatures, retours, `est_admin()` et droits (`authenticated`, `service_role`, jamais `anon`) inchangés.

CREATE INDEX IF NOT EXISTS idx_logs_console_couvrant
  ON public.app_diagnostic_logs (created_at DESC)
  INCLUDE (user_id, platform, level, tag);

CREATE INDEX IF NOT EXISTS idx_logs_user_created_at
  ON public.app_diagnostic_logs (user_id, created_at DESC)
  WHERE user_id IS NOT NULL;

-- ─── Le résumé ───────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_resume(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(utilisateurs_total integer, anonymes integer, actifs_periode integer, nouveaux_periode integer, degustations_periode integer, bouteilles_total integer, caves_total integer, vins_total integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_excl   BOOLEAN := coalesce(p_exclure_admins, false);
  v_admins UUID[] := CASE
    WHEN v_excl THEN coalesce((SELECT array_agg(p.id) FROM public.profiles p WHERE p.is_admin), '{}'::uuid[])
    ELSE '{}'::uuid[]
  END;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN QUERY SELECT
    (SELECT count(*)::int FROM auth.users u WHERE NOT (v_excl AND coalesce(u.id = ANY(v_admins), false))),
    (SELECT count(*)::int FROM auth.users u WHERE u.is_anonymous IS TRUE AND NOT (v_excl AND coalesce(u.id = ANY(v_admins), false))),
    (SELECT count(DISTINCT uid)::int FROM (
        SELECT user_id AS uid FROM public.tasting_log WHERE consumed_at >= v_depuis
        UNION ALL SELECT added_by FROM public.bottles WHERE created_at >= v_depuis
        UNION ALL SELECT user_id FROM public.chat_messages WHERE created_at >= v_depuis
        UNION ALL SELECT user_id FROM public.app_diagnostic_logs WHERE created_at >= v_depuis
     ) x WHERE uid IS NOT NULL AND NOT (v_excl AND coalesce(uid = ANY(v_admins), false))),
    (SELECT count(*)::int FROM auth.users u WHERE u.created_at >= v_depuis AND NOT (v_excl AND coalesce(u.id = ANY(v_admins), false))),
    (SELECT count(*)::int FROM public.tasting_log t WHERE t.consumed_at >= v_depuis AND NOT (v_excl AND coalesce(t.user_id = ANY(v_admins), false))),
    (SELECT count(*)::int FROM public.bottles b WHERE NOT (v_excl AND coalesce(b.added_by = ANY(v_admins), false))),
    (SELECT count(*)::int FROM public.cellars c WHERE NOT (v_excl AND coalesce(c.owner_id = ANY(v_admins), false))),
    (SELECT count(*)::int FROM public.wines);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_resume(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resume(integer, boolean) TO authenticated, service_role;

-- ─── Les métriques quotidiennes (1 seul passage GROUP BY par table au lieu de 6 sous-plans × N jours) ──
CREATE OR REPLACE FUNCTION public.admin_metriques_quotidiennes(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(jour date, actifs integer, nouveaux integer, degustations integer, bouteilles integer, messages integer, vins_decouverts integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_excl   BOOLEAN := coalesce(p_exclure_admins, false);
  v_admins UUID[] := CASE
    WHEN v_excl THEN coalesce((SELECT array_agg(p.id) FROM public.profiles p WHERE p.is_admin), '{}'::uuid[])
    ELSE '{}'::uuid[]
  END;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN QUERY
  WITH calendrier AS (
    SELECT generate_series(v_depuis::date, now()::date, '1 day')::date AS j
  ),
  gestes AS (
    SELECT g0.uid, g0.quand::date AS j, g0.quoi FROM (
      SELECT t.user_id AS uid, t.consumed_at AS quand, 'degustation' AS quoi
        FROM public.tasting_log t WHERE t.consumed_at >= v_depuis
      UNION ALL
      SELECT b.added_by, b.created_at, 'bouteille'
        FROM public.bottles b WHERE b.created_at >= v_depuis
      UNION ALL
      SELECT c.user_id, c.created_at, 'message'
        FROM public.chat_messages c WHERE c.created_at >= v_depuis
      UNION ALL
      SELECT l.user_id, l.created_at, 'trace'
        FROM public.app_diagnostic_logs l WHERE l.created_at >= v_depuis
    ) g0
    WHERE NOT (v_excl AND coalesce(g0.uid = ANY(v_admins), false))
  ),
  par_jour AS (
    SELECT g.j,
           count(DISTINCT g.uid) FILTER (WHERE g.uid IS NOT NULL)::int AS actifs,
           count(*) FILTER (WHERE g.quoi = 'degustation')::int AS degustations,
           count(*) FILTER (WHERE g.quoi = 'bouteille')::int AS bouteilles,
           count(*) FILTER (WHERE g.quoi = 'message')::int AS messages
      FROM gestes g
     GROUP BY g.j
  ),
  nouveaux_j AS (
    SELECT u.created_at::date AS j, count(*)::int AS n
      FROM auth.users u
     WHERE u.created_at >= v_depuis
       AND NOT (v_excl AND coalesce(u.id = ANY(v_admins), false))
     GROUP BY 1
  ),
  vins_j AS (
    SELECT w.created_at::date AS j, count(*)::int AS n
      FROM public.wines w
     WHERE w.created_at >= v_depuis
       AND NOT (v_excl AND coalesce(w.created_by = ANY(v_admins), false))
     GROUP BY 1
  )
  SELECT
    cal.j,
    coalesce(pj.actifs, 0),
    coalesce(nj.n, 0),
    coalesce(pj.degustations, 0),
    coalesce(pj.bouteilles, 0),
    coalesce(pj.messages, 0),
    coalesce(vj.n, 0)
  FROM calendrier cal
  LEFT JOIN par_jour pj ON pj.j = cal.j
  LEFT JOIN nouveaux_j nj ON nj.j = cal.j
  LEFT JOIN vins_j vj ON vj.j = cal.j
  ORDER BY cal.j;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_metriques_quotidiennes(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_metriques_quotidiennes(integer, boolean) TO authenticated, service_role;

-- ─── Les répartitions ────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_repartitions(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(famille text, libelle text, valeur integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_excl   BOOLEAN := coalesce(p_exclure_admins, false);
  v_admins UUID[] := CASE
    WHEN v_excl THEN coalesce((SELECT array_agg(p.id) FROM public.profiles p WHERE p.is_admin), '{}'::uuid[])
    ELSE '{}'::uuid[]
  END;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN QUERY
    SELECT 'plateforme', coalesce(nullif(trim(l.platform), ''), 'inconnue'), count(*)::int
      FROM public.app_diagnostic_logs l
     WHERE l.created_at >= v_depuis AND NOT (v_excl AND coalesce(l.user_id = ANY(v_admins), false))
     GROUP BY 2
  UNION ALL
    SELECT 'geste', 'Dégustations', count(*)::int
      FROM public.tasting_log t WHERE t.consumed_at >= v_depuis AND NOT (v_excl AND coalesce(t.user_id = ANY(v_admins), false))
  UNION ALL
    SELECT 'geste', 'Bouteilles ajoutées', count(*)::int
      FROM public.bottles b WHERE b.created_at >= v_depuis AND NOT (v_excl AND coalesce(b.added_by = ANY(v_admins), false))
  UNION ALL
    SELECT 'geste', 'Messages sommelier', count(*)::int
      FROM public.chat_messages c WHERE c.created_at >= v_depuis AND NOT (v_excl AND coalesce(c.user_id = ANY(v_admins), false))
  UNION ALL
    SELECT 'geste', 'Vins découverts', count(*)::int
      FROM public.wines w WHERE w.created_at >= v_depuis AND NOT (v_excl AND coalesce(w.created_by = ANY(v_admins), false))
  UNION ALL
    SELECT 'couleur',
           CASE
             WHEN lower(coalesce(w.wine_type,'')) LIKE '%blanc%'
               OR lower(coalesce(w.wine_type,'')) LIKE '%white%'  THEN 'Blanc'
             WHEN lower(coalesce(w.wine_type,'')) LIKE '%ros%'    THEN 'Rosé'
             WHEN lower(coalesce(w.wine_type,'')) LIKE '%spark%'
               OR lower(coalesce(w.wine_type,'')) LIKE '%eff%'    THEN 'Effervescent'
             WHEN lower(coalesce(w.wine_type,'')) IN ('dessert','fortified') THEN 'Doux & mutés'
             WHEN coalesce(w.wine_type,'') = ''                   THEN 'Non précisé'
             ELSE 'Rouge'
           END,
           count(*)::int
      FROM public.bottles b JOIN public.wines w ON w.id = b.wine_id
     WHERE b.quantity > 0 AND NOT (v_excl AND coalesce(b.added_by = ANY(v_admins), false))
     GROUP BY 2
  UNION ALL
    SELECT 'pays', coalesce(nullif(trim(w.country), ''), 'Inconnu'), count(*)::int
      FROM public.bottles b JOIN public.wines w ON w.id = b.wine_id
     WHERE b.quantity > 0 AND NOT (v_excl AND coalesce(b.added_by = ANY(v_admins), false))
     GROUP BY 2;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_repartitions(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_repartitions(integer, boolean) TO authenticated, service_role;

-- ─── Les erreurs par jour (1 seul passage GROUP BY au lieu de 2 sous-plans × N jours) ─────────────
CREATE OR REPLACE FUNCTION public.admin_erreurs_par_jour(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(jour date, erreurs integer, alertes integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_excl   BOOLEAN := coalesce(p_exclure_admins, false);
  v_admins UUID[] := CASE
    WHEN v_excl THEN coalesce((SELECT array_agg(p.id) FROM public.profiles p WHERE p.is_admin), '{}'::uuid[])
    ELSE '{}'::uuid[]
  END;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;

  RETURN QUERY
  WITH calendrier AS (
    SELECT d::date AS j
      FROM generate_series(date_trunc('day', v_depuis), date_trunc('day', now()), interval '1 day') d
  ),
  par_jour AS (
    SELECT l.created_at::date AS j,
           count(*) FILTER (WHERE l.level = 'error')::int AS erreurs,
           count(*) FILTER (WHERE l.level = 'warning')::int AS alertes
      FROM public.app_diagnostic_logs l
     WHERE l.created_at >= v_depuis
       AND l.level IN ('error', 'warning')
       AND NOT (v_excl AND coalesce(l.user_id = ANY(v_admins), false))
     GROUP BY 1
  )
  SELECT cal.j, coalesce(pj.erreurs, 0), coalesce(pj.alertes, 0)
    FROM calendrier cal
    LEFT JOIN par_jour pj ON pj.j = cal.j
   ORDER BY 1;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_erreurs_par_jour(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_erreurs_par_jour(integer, boolean) TO authenticated, service_role;
