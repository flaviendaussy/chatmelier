-- 05/12/2026 — La console « vue fondateur » (DEMANDE_console_fondateur_2026-12-04.md).
--
-- 1. « Hors moi » : `p_exclure_admins` (défaut faux, rétrocompatible) sur les chiffres de la console ; vrai,
--    les lignes des comptes administrateurs (profiles.is_admin) sont écartées.
-- 2. Les tendances (période précédente) et les dernières 24 h : `admin_tendances`.
-- 3. La navigation croisée (user_id des retours et des occurrences, nul hors mode nominatif) et le suivi
--    des erreurs (table `admin_erreurs_acquittees`, `admin_acquitter_erreur`, statut renvoyé par
--    `admin_erreurs`).
-- 4. `admin_activation` : l'entonnoir d'activation et les personnes en difficulté.
-- 5. `admin_sante_catalogue` : le cache du catalogue, les sources d'apogée, la recherche Google et les
--    relais de modèles, les dernières fiches du serveur.
-- Toutes vérifient est_admin() et respectent admin_nominatif(). Une signature qui change se supprime puis se
-- recrée ; les droits : authenticated et service_role seulement (jamais anon, 05/12). Idempotente.

-- ─── L'exclusion des administrateurs ─────────────────────────────────────────────────────────────
-- Appelée à chaque ligne de journal : SQL simple (ni SECURITY DEFINER, ni SET), pour que le planificateur la
-- déplie et retire le filtre quand « Hors moi » n'est pas demandé. Les fonctions de la console, SECURITY DEFINER,
-- l'appellent avec les droits de leur propriétaire : personne d'autre n'a à l'appeler.
CREATE OR REPLACE FUNCTION public.admin_exclu(p_user uuid, p_exclure boolean)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT coalesce(p_exclure, false) AND p_user IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = p_user AND p.is_admin);
$function$;
REVOKE ALL ON FUNCTION public.admin_exclu(uuid, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_exclu(uuid, boolean) TO service_role;

-- ─── Le résumé ───────────────────────────────────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.admin_resume(integer);
CREATE OR REPLACE FUNCTION public.admin_resume(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(utilisateurs_total integer, anonymes integer, actifs_periode integer, nouveaux_periode integer, degustations_periode integer, bouteilles_total integer, caves_total integer, vins_total integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN QUERY SELECT
    (SELECT count(*)::int FROM auth.users u WHERE NOT public.admin_exclu(u.id, p_exclure_admins)),
    (SELECT count(*)::int FROM auth.users u WHERE u.is_anonymous IS TRUE AND NOT public.admin_exclu(u.id, p_exclure_admins)),
    (SELECT count(DISTINCT uid)::int FROM (
        SELECT user_id AS uid FROM public.tasting_log WHERE consumed_at >= v_depuis
        UNION ALL SELECT added_by FROM public.bottles WHERE created_at >= v_depuis
        UNION ALL SELECT user_id FROM public.chat_messages WHERE created_at >= v_depuis
        UNION ALL SELECT user_id FROM public.app_diagnostic_logs WHERE created_at >= v_depuis
     ) x WHERE uid IS NOT NULL AND NOT public.admin_exclu(uid, p_exclure_admins)),
    (SELECT count(*)::int FROM auth.users u WHERE u.created_at >= v_depuis AND NOT public.admin_exclu(u.id, p_exclure_admins)),
    (SELECT count(*)::int FROM public.tasting_log t WHERE t.consumed_at >= v_depuis AND NOT public.admin_exclu(t.user_id, p_exclure_admins)),
    (SELECT count(*)::int FROM public.bottles b WHERE NOT public.admin_exclu(b.added_by, p_exclure_admins)),
    (SELECT count(*)::int FROM public.cellars c WHERE NOT public.admin_exclu(c.owner_id, p_exclure_admins)),
    (SELECT count(*)::int FROM public.wines);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_resume(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resume(integer, boolean) TO authenticated, service_role;

-- ─── Les tendances : la période précédente, et les dernières 24 h ──────────────────────────────────
-- Le coût IA s'y compte comme dans admin_economie (cout_ia_usd × usd_eur, versions de test écartées sauf
-- demande), pour la période en cours et la précédente : l'écart compare deux chiffres de même nature. Les
-- scans : étiquettes lues et cartes commencées, comme admin_personnes.
CREATE OR REPLACE FUNCTION public.admin_tendances(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false,
    p_inclure_tests boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_jours  INTEGER := greatest(p_jours, 1);
  v_debut  TIMESTAMPTZ := now() - (2 * v_jours || ' days')::interval;
  v_fin    TIMESTAMPTZ := now() - (v_jours || ' days')::interval;
  v_veille TIMESTAMPTZ := now() - interval '24 hours';
  v_rech   JSONB := coalesce((SELECT c.valeur FROM public.app_config c WHERE c.cle = 'recherche_ia'),
                             '{"prix_usd": 0.014, "franchise_mensuelle": 5000, "usd_eur": 0.92}'::jsonb);
  v_usd_eur NUMERIC := coalesce((v_rech ->> 'usd_eur')::numeric, 0.92);
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;
  RETURN (
  WITH rangs AS (
    -- Le rang de chaque appel groundé dans son mois, tous comptes confondus (la franchise est celle du projet).
    SELECT e.id,
           row_number() OVER (PARTITION BY date_trunc('month', e.occurred_at) ORDER BY e.occurred_at, e.id) AS rang
      FROM public.ai_cost_events e
     WHERE e.grounded AND e.occurred_at >= date_trunc('month', v_debut)
  ),
  couts AS (
    SELECT e.occurred_at AS quand,
           ( public.cout_ia_usd(e.model, e.prompt_tokens, e.output_tokens, e.occurred_at)
             + CASE WHEN e.grounded AND coalesce(r.rang, 0) > coalesce((v_rech ->> 'franchise_mensuelle')::int, 5000)
                    THEN coalesce((v_rech ->> 'prix_usd')::numeric, 0.014) ELSE 0 END
           ) * v_usd_eur AS eur
      FROM public.ai_cost_events e
      LEFT JOIN rangs r ON r.id = e.id
     WHERE e.occurred_at >= v_debut
       AND (p_inclure_tests OR e.build_mode = 'release')
       AND NOT public.admin_exclu(e.user_id, p_exclure_admins)
  )
  SELECT jsonb_build_object(
    'actifs_precedent', (SELECT count(DISTINCT uid) FROM (
        SELECT user_id AS uid FROM public.tasting_log WHERE consumed_at >= v_debut AND consumed_at < v_fin
        UNION ALL SELECT added_by FROM public.bottles WHERE created_at >= v_debut AND created_at < v_fin
        UNION ALL SELECT user_id FROM public.chat_messages WHERE created_at >= v_debut AND created_at < v_fin
        UNION ALL SELECT user_id FROM public.app_diagnostic_logs WHERE created_at >= v_debut AND created_at < v_fin
      ) x WHERE uid IS NOT NULL AND NOT public.admin_exclu(uid, p_exclure_admins)),
    'nouveaux_precedent', (SELECT count(*) FROM auth.users u
        WHERE u.created_at >= v_debut AND u.created_at < v_fin AND NOT public.admin_exclu(u.id, p_exclure_admins)),
    'degustations_precedent', (SELECT count(*) FROM public.tasting_log t
        WHERE t.consumed_at >= v_debut AND t.consumed_at < v_fin AND NOT public.admin_exclu(t.user_id, p_exclure_admins)),
    'erreurs_precedent', (SELECT count(*) FROM public.app_diagnostic_logs l
        WHERE l.level = 'error' AND l.created_at >= v_debut AND l.created_at < v_fin AND NOT public.admin_exclu(l.user_id, p_exclure_admins)),
    'erreurs_courant', (SELECT count(*) FROM public.app_diagnostic_logs l
        WHERE l.level = 'error' AND l.created_at >= v_fin AND NOT public.admin_exclu(l.user_id, p_exclure_admins)),
    'cout_ia_precedent', (SELECT coalesce(round(sum(c.eur), 4), 0) FROM couts c WHERE c.quand < v_fin),
    'cout_ia_courant', (SELECT coalesce(round(sum(c.eur), 4), 0) FROM couts c WHERE c.quand >= v_fin),
    'aujourd_hui', jsonb_build_object(
      'actifs_24h', (SELECT count(DISTINCT uid) FROM (
          SELECT user_id AS uid FROM public.tasting_log WHERE consumed_at >= v_veille
          UNION ALL SELECT added_by FROM public.bottles WHERE created_at >= v_veille
          UNION ALL SELECT user_id FROM public.chat_messages WHERE created_at >= v_veille
          UNION ALL SELECT user_id FROM public.app_diagnostic_logs WHERE created_at >= v_veille
        ) x WHERE uid IS NOT NULL AND NOT public.admin_exclu(uid, p_exclure_admins)),
      'scans_24h', (SELECT count(*) FROM public.app_diagnostic_logs l
          WHERE l.created_at >= v_veille AND NOT public.admin_exclu(l.user_id, p_exclure_admins)
            AND ((l.tag = 'SCAN_AI' AND l.message LIKE 'Starting label analysis%')
              OR (l.tag = 'MENU_SCAN' AND l.message LIKE 'Starting multi-page%'))),
      'erreurs_24h', (SELECT count(*) FROM public.app_diagnostic_logs l
          WHERE l.level = 'error' AND l.created_at >= v_veille AND NOT public.admin_exclu(l.user_id, p_exclure_admins)),
      'cout_ia_24h', (SELECT coalesce(round(sum(c.eur), 4), 0) FROM couts c WHERE c.quand >= v_veille)
    )
  ));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_tendances(integer, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_tendances(integer, boolean, boolean) TO authenticated, service_role;

-- ─── Les métriques quotidiennes ──────────────────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.admin_metriques_quotidiennes(integer);
CREATE OR REPLACE FUNCTION public.admin_metriques_quotidiennes(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(jour date, actifs integer, nouveaux integer, degustations integer, bouteilles integer, messages integer, vins_decouverts integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN QUERY
  WITH calendrier AS (
    SELECT generate_series(v_depuis::date, now()::date, '1 day')::date AS j
  ),
  gestes AS (
    SELECT * FROM (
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
    ) g0 WHERE NOT public.admin_exclu(g0.uid, p_exclure_admins)
  )
  SELECT
    cal.j,
    (SELECT count(DISTINCT g.uid)::int FROM gestes g
      WHERE g.quand::date = cal.j AND g.uid IS NOT NULL),
    (SELECT count(*)::int FROM auth.users u WHERE u.created_at::date = cal.j AND u.created_at >= v_depuis
        AND NOT public.admin_exclu(u.id, p_exclure_admins)),
    (SELECT count(*)::int FROM gestes g WHERE g.quand::date = cal.j AND g.quoi = 'degustation'),
    (SELECT count(*)::int FROM gestes g WHERE g.quand::date = cal.j AND g.quoi = 'bouteille'),
    (SELECT count(*)::int FROM gestes g WHERE g.quand::date = cal.j AND g.quoi = 'message'),
    (SELECT count(*)::int FROM public.wines w WHERE w.created_at::date = cal.j AND w.created_at >= v_depuis
        AND NOT public.admin_exclu(w.created_by, p_exclure_admins))
  FROM calendrier cal
  ORDER BY cal.j;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_metriques_quotidiennes(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_metriques_quotidiennes(integer, boolean) TO authenticated, service_role;

-- ─── Les répartitions ────────────────────────────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.admin_repartitions(integer);
CREATE OR REPLACE FUNCTION public.admin_repartitions(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(famille text, libelle text, valeur integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN QUERY
    SELECT 'plateforme', coalesce(nullif(trim(l.platform), ''), 'inconnue'), count(*)::int
      FROM public.app_diagnostic_logs l
     WHERE l.created_at >= v_depuis AND NOT public.admin_exclu(l.user_id, p_exclure_admins)
     GROUP BY 2
  UNION ALL
    SELECT 'geste', 'Dégustations', count(*)::int
      FROM public.tasting_log t WHERE t.consumed_at >= v_depuis AND NOT public.admin_exclu(t.user_id, p_exclure_admins)
  UNION ALL
    SELECT 'geste', 'Bouteilles ajoutées', count(*)::int
      FROM public.bottles b WHERE b.created_at >= v_depuis AND NOT public.admin_exclu(b.added_by, p_exclure_admins)
  UNION ALL
    SELECT 'geste', 'Messages sommelier', count(*)::int
      FROM public.chat_messages c WHERE c.created_at >= v_depuis AND NOT public.admin_exclu(c.user_id, p_exclure_admins)
  UNION ALL
    SELECT 'geste', 'Vins découverts', count(*)::int
      FROM public.wines w WHERE w.created_at >= v_depuis AND NOT public.admin_exclu(w.created_by, p_exclure_admins)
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
     WHERE b.quantity > 0 AND NOT public.admin_exclu(b.added_by, p_exclure_admins)
     GROUP BY 2
  UNION ALL
    SELECT 'pays', coalesce(nullif(trim(w.country), ''), 'Inconnu'), count(*)::int
      FROM public.bottles b JOIN public.wines w ON w.id = b.wine_id
     WHERE b.quantity > 0 AND NOT public.admin_exclu(b.added_by, p_exclure_admins)
     GROUP BY 2;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_repartitions(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_repartitions(integer, boolean) TO authenticated, service_role;

-- ─── Les personnes ───────────────────────────────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.admin_personnes(integer);
CREATE OR REPLACE FUNCTION public.admin_personnes(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(user_id uuid, prenom text, anonyme boolean, arrive_le timestamp with time zone, derniere_activite timestamp with time zone, plateforme text, version text, degustations integer, bouteilles integer, scans_etiquette integer, scans_carte integer, messages integer, tables integer, erreurs integer, ouvertures integer, recherches integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;

  RETURN QUERY
  SELECT
    u.id,
    public.admin_nom(u.id, p.display_name),
    coalesce(u.is_anonymous, false),
    u.created_at,
    greatest(
      (SELECT max(public.instant_du_journal(l.created_at, l.metadata)) FROM public.app_diagnostic_logs l WHERE l.user_id = u.id),
      (SELECT max(t.consumed_at) FROM public.tasting_log t WHERE t.user_id = u.id),
      (SELECT max(b.created_at) FROM public.bottles b WHERE b.added_by = u.id),
      (SELECT max(m.created_at) FROM public.chat_messages m WHERE m.user_id = u.id)
    ),
    dernier.platform,
    dernier.app_version,
    (SELECT count(*)::int FROM public.tasting_log t WHERE t.user_id = u.id AND t.consumed_at >= v_depuis),
    (SELECT count(*)::int FROM public.bottles b WHERE b.added_by = u.id AND b.created_at >= v_depuis),
    (SELECT count(*)::int FROM public.app_diagnostic_logs l
      WHERE l.user_id = u.id AND l.created_at >= v_depuis
        AND l.tag = 'SCAN_AI' AND l.message LIKE 'Starting label analysis%'),
    (SELECT count(*)::int FROM public.app_diagnostic_logs l
      WHERE l.user_id = u.id AND l.created_at >= v_depuis
        AND l.tag = 'MENU_SCAN' AND l.message LIKE 'Starting multi-page%'),
    (SELECT count(*)::int FROM public.chat_messages m
      WHERE m.user_id = u.id AND m.role = 'user' AND m.created_at >= v_depuis),
    (SELECT count(*)::int FROM public.table_session_guests g WHERE g.user_id = u.id AND g.created_at >= v_depuis)
      + (SELECT count(*)::int FROM public.table_sessions s WHERE s.host_user_id = u.id AND s.created_at >= v_depuis),
    (SELECT count(*)::int FROM public.app_diagnostic_logs l
      WHERE l.user_id = u.id AND l.created_at >= v_depuis AND l.level = 'error'),
    (SELECT count(*)::int FROM public.app_diagnostic_logs l
      WHERE l.user_id = u.id AND l.created_at >= v_depuis
        AND l.tag = 'SYSTEM' AND l.message LIKE 'Chatmelier app launched%'),
    (SELECT count(*)::int FROM public.app_diagnostic_logs l
      WHERE l.user_id = u.id AND l.created_at >= v_depuis
        AND l.tag = 'SCAN_AI' AND l.message LIKE 'Analyzing wine from text%')
  FROM auth.users u
  LEFT JOIN public.profiles p ON p.id = u.id
  LEFT JOIN LATERAL (
    SELECT l.platform, l.app_version
      FROM public.app_diagnostic_logs l
     WHERE l.user_id = u.id
     ORDER BY public.instant_du_journal(l.created_at, l.metadata) DESC
     LIMIT 1
  ) dernier ON true
  WHERE NOT public.admin_exclu(u.id, p_exclure_admins)
  ORDER BY 5 DESC NULLS LAST;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_personnes(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_personnes(integer, boolean) TO authenticated, service_role;

-- ─── Le suivi des erreurs ────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.admin_erreurs_acquittees (
  niveau           TEXT NOT NULL DEFAULT 'error' CHECK (niveau IN ('error', 'warning')),
  tag              TEXT NOT NULL,
  forme            TEXT NOT NULL,
  statut           TEXT NOT NULL CHECK (statut IN ('acquittee', 'corrigee')),
  version_corrigee TEXT,
  note             TEXT,
  maj_le           TIMESTAMPTZ NOT NULL DEFAULT now(),
  par              UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  PRIMARY KEY (niveau, tag, forme)
);
ALTER TABLE public.admin_erreurs_acquittees ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admin_erreurs_acquittees FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.admin_erreurs_acquittees TO authenticated;
GRANT ALL ON public.admin_erreurs_acquittees TO service_role;
DROP POLICY IF EXISTS admin_erreurs_acquittees_admin ON public.admin_erreurs_acquittees;
CREATE POLICY admin_erreurs_acquittees_admin ON public.admin_erreurs_acquittees
  FOR ALL TO authenticated USING (public.est_admin()) WITH CHECK (public.est_admin());
-- Le dépouillement (tool/feedback.sh, rôle en lecture seule) lit les erreurs déjà traitées.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'chatmelier_feedback_ro') THEN
    GRANT SELECT ON public.admin_erreurs_acquittees TO chatmelier_feedback_ro;
    DROP POLICY IF EXISTS admin_erreurs_acquittees_lecture_ro ON public.admin_erreurs_acquittees;
    CREATE POLICY admin_erreurs_acquittees_lecture_ro ON public.admin_erreurs_acquittees
      FOR SELECT TO chatmelier_feedback_ro USING (true);
  END IF;
END $$;

-- Une version comparable : « 1.20.0+95 » → {1,20,0,95}, « 1.21.0 » → {1,21,0} (un tableau se compare
-- élément par élément).
CREATE OR REPLACE FUNCTION public.admin_cle_de_version(p_version text)
 RETURNS integer[]
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT coalesce(array_agg(x::int ORDER BY o), '{}')
    FROM regexp_split_to_table(regexp_replace(coalesce(p_version, ''), '[^0-9.+]', '', 'g'), '[.+]')
         WITH ORDINALITY AS t(x, o)
   WHERE x <> '' AND length(x) < 9;
$function$;
REVOKE ALL ON FUNCTION public.admin_cle_de_version(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cle_de_version(text) TO authenticated, service_role;

-- Acquitter (« connue, on n'y touche pas »), dire corrigée (en quelle version), ou rouvrir (NULL ou
-- « rouvrir » : la ligne disparaît).
DROP FUNCTION IF EXISTS public.admin_acquitter_erreur(text, text, text, text, text);
CREATE OR REPLACE FUNCTION public.admin_acquitter_erreur(p_tag text, p_forme text, p_statut text,
    p_version_corrigee text DEFAULT NULL, p_note text DEFAULT NULL, p_niveau text DEFAULT 'error')
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ce suivi demande un compte administrateur.';
  END IF;
  IF p_tag IS NULL OR p_forme IS NULL THEN
    RAISE EXCEPTION 'erreur_inconnue' USING HINT = 'Une erreur se désigne par son tag et sa forme.';
  END IF;
  IF coalesce(p_niveau, 'error') NOT IN ('error', 'warning') THEN
    RAISE EXCEPTION 'niveau_inconnu' USING HINT = 'error ou warning.';
  END IF;
  IF p_statut IS NULL OR p_statut = 'rouvrir' THEN
    DELETE FROM public.admin_erreurs_acquittees a
     WHERE a.niveau = coalesce(p_niveau, 'error') AND a.tag = p_tag AND a.forme = p_forme;
    RETURN;
  END IF;
  IF p_statut NOT IN ('acquittee', 'corrigee') THEN
    RAISE EXCEPTION 'statut_inconnu' USING HINT = 'acquittee, corrigee ou rouvrir.';
  END IF;
  INSERT INTO public.admin_erreurs_acquittees AS a (niveau, tag, forme, statut, version_corrigee, note, maj_le, par)
  VALUES (coalesce(p_niveau, 'error'), p_tag, p_forme, p_statut,
          CASE WHEN p_statut = 'corrigee' THEN nullif(btrim(p_version_corrigee), '') END,
          nullif(btrim(p_note), ''), now(), auth.uid())
  ON CONFLICT (niveau, tag, forme) DO UPDATE
    SET statut = EXCLUDED.statut, version_corrigee = EXCLUDED.version_corrigee, note = EXCLUDED.note,
        maj_le = EXCLUDED.maj_le, par = EXCLUDED.par;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_acquitter_erreur(text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_acquitter_erreur(text, text, text, text, text, text) TO authenticated, service_role;

-- Les erreurs groupées par forme, avec leur suivi. `reapparitions` : les occurrences depuis le suivi (pour une
-- erreur corrigée, seulement celles des versions égales ou postérieures à la version de la correction — les
-- anciennes installations continuent d'en envoyer).
DROP FUNCTION IF EXISTS public.admin_erreurs(integer);
CREATE OR REPLACE FUNCTION public.admin_erreurs(p_jours integer DEFAULT 7, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(niveau text, tag text, forme text, n integer, qui text, derniere timestamp with time zone, versions text,
               statut_suivi text, version_corrigee text, note_suivi text, reapparitions integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;

  RETURN QUERY
  WITH l AS (
    -- `created_at` du journal est l'heure de l'appareil, sans fuseau (`utc_offset_min` dans metadata) :
    -- instant_du_journal la ramène en UTC, la seule comparable à `maj_le` du suivi.
    SELECT l.level, l.tag, public.instant_du_journal(l.created_at, l.metadata) AS created_at,
           l.app_version, l.user_id,
           -- Les identifiants et les nombres varient d'une occurrence à l'autre : on les
           -- efface pour regrouper les messages de même forme.
           public.forme_du_message(l.message) AS forme
      FROM public.app_diagnostic_logs l
     WHERE l.created_at >= v_depuis AND l.level IN ('warning', 'error')
       AND NOT public.admin_exclu(l.user_id, p_exclure_admins)
  )
  SELECT l.level, l.tag, l.forme, count(*)::int,
         string_agg(DISTINCT public.admin_nom(l.user_id, p.display_name), ', ')
           FILTER (WHERE l.user_id IS NOT NULL),
         max(l.created_at),
         string_agg(DISTINCT coalesce(l.app_version, '?'), ', '),
         max(a.statut),
         max(a.version_corrigee),
         max(a.note),
         (count(*) FILTER (
            WHERE a.statut IS NOT NULL AND l.created_at > a.maj_le
              AND (a.statut <> 'corrigee' OR a.version_corrigee IS NULL
                   OR public.admin_cle_de_version(l.app_version) >= public.admin_cle_de_version(a.version_corrigee))))::int
    FROM l
    LEFT JOIN public.profiles p ON p.id = l.user_id
    LEFT JOIN public.admin_erreurs_acquittees a ON a.niveau = l.level AND a.tag = l.tag AND a.forme = l.forme
   GROUP BY l.level, l.tag, l.forme
   ORDER BY (l.level = 'error') DESC, count(*) DESC
   LIMIT 150;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_erreurs(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_erreurs(integer, boolean) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.admin_erreurs_par_jour(integer);
CREATE OR REPLACE FUNCTION public.admin_erreurs_par_jour(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(jour date, erreurs integer, alertes integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;
  RETURN QUERY
  SELECT d::date,
         (SELECT count(*)::int FROM public.app_diagnostic_logs l
           WHERE l.level = 'error' AND l.created_at >= greatest(d, v_depuis) AND l.created_at < d + interval '1 day'
             AND NOT public.admin_exclu(l.user_id, p_exclure_admins)),
         (SELECT count(*)::int FROM public.app_diagnostic_logs l
           WHERE l.level = 'warning' AND l.created_at >= greatest(d, v_depuis) AND l.created_at < d + interval '1 day'
             AND NOT public.admin_exclu(l.user_id, p_exclure_admins))
    FROM generate_series(date_trunc('day', v_depuis), date_trunc('day', now()), interval '1 day') d
   ORDER BY 1;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_erreurs_par_jour(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_erreurs_par_jour(integer, boolean) TO authenticated, service_role;

-- ─── Les usages ──────────────────────────────────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.admin_usages(integer);
CREATE OR REPLACE FUNCTION public.admin_usages(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(jour date, fonctionnalite text, user_id uuid, prenom text, usages integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;

  RETURN QUERY
  WITH gestes AS (
      -- Heures serveur (UTC) ramenées au jour de Paris ; heures des journaux : celles de
      -- l'appareil, déjà locales.
      SELECT (t.consumed_at AT TIME ZONE 'Europe/Paris')::date AS j,
             CASE WHEN t.is_external THEN 'Dégustation hors cave' ELSE 'Dégustation' END AS f,
             t.user_id AS uid
        FROM public.tasting_log t WHERE t.consumed_at >= v_depuis
    UNION ALL
      SELECT (b.created_at AT TIME ZONE 'Europe/Paris')::date, 'Bouteille ajoutée', b.added_by
        FROM public.bottles b WHERE b.created_at >= v_depuis
    UNION ALL
      SELECT (b.gifted_at AT TIME ZONE 'Europe/Paris')::date, 'Bouteille offerte', b.added_by
        FROM public.bottles b WHERE b.gifted_at >= v_depuis
    UNION ALL
      SELECT (m.created_at AT TIME ZONE 'Europe/Paris')::date, 'Sommelier de la cave', m.user_id
        FROM public.chat_messages m WHERE m.role = 'user' AND m.created_at >= v_depuis
    UNION ALL
      SELECT (s.created_at AT TIME ZONE 'Europe/Paris')::date, 'Table ouverte', s.host_user_id
        FROM public.table_sessions s WHERE s.created_at >= v_depuis
    UNION ALL
      SELECT (g.created_at AT TIME ZONE 'Europe/Paris')::date, 'Table rejointe', g.user_id
        FROM public.table_session_guests g
        JOIN public.table_sessions s ON s.id = g.session_id
       WHERE g.created_at >= v_depuis AND g.user_id IS DISTINCT FROM s.host_user_id
    UNION ALL
      SELECT l.created_at::date,
             CASE
               WHEN l.tag = 'SCAN_AI'       THEN 'Scan d''étiquette'
               WHEN l.tag = 'MENU_SCAN'     THEN 'Scan de carte'
               WHEN l.tag = 'MENU_CHAT'     THEN 'Sommelier de la carte'
               WHEN l.tag = 'USER_FEEDBACK' THEN 'Retour envoyé'
               WHEN l.tag = 'USAGE'         THEN initcap(replace(l.message, '_', ' '))
             END,
             l.user_id
        FROM public.app_diagnostic_logs l
       WHERE l.created_at >= v_depuis
         AND ((l.tag = 'SCAN_AI' AND l.message LIKE 'Starting label analysis%')
           OR (l.tag = 'MENU_SCAN' AND l.message LIKE 'Starting multi-page%')
           OR (l.tag = 'MENU_CHAT' AND l.level = 'info' AND l.message LIKE 'menu-chat answered%')
           OR l.tag = 'USER_FEEDBACK'
           OR l.tag = 'USAGE')
  )
  SELECT g.j, g.f, g.uid, public.admin_nom(g.uid, p.display_name), count(*)::int
    FROM gestes g LEFT JOIN public.profiles p ON p.id = g.uid
   WHERE g.uid IS NOT NULL AND g.f IS NOT NULL AND NOT public.admin_exclu(g.uid, p_exclure_admins)
   GROUP BY g.j, g.f, g.uid, p.display_name
   ORDER BY g.j DESC, 5 DESC;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_usages(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_usages(integer, boolean) TO authenticated, service_role;

-- ─── L'économie ──────────────────────────────────────────────────────────────────────────────────
-- Le rang d'un appel groundé dans le mois reste compté sur tous les comptes : la franchise est celle du projet.
DROP FUNCTION IF EXISTS public.admin_economie(integer, boolean);
CREATE OR REPLACE FUNCTION public.admin_economie(p_jours integer DEFAULT 30, p_inclure_tests boolean DEFAULT false,
    p_exclure_admins boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_depuis TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_ecpm   JSONB := coalesce(
    (SELECT c.valeur FROM public.app_config c WHERE c.cle = 'ecpm_eur_estime'),
    '{}'::jsonb);
  v_rech   JSONB := coalesce(
    (SELECT c.valeur FROM public.app_config c WHERE c.cle = 'recherche_ia'),
    '{"prix_usd": 0.014, "franchise_mensuelle": 5000, "usd_eur": 0.92}'::jsonb);
  v_usd_eur NUMERIC := coalesce((v_rech ->> 'usd_eur')::numeric, 0.92);
  v_nominatif BOOLEAN := public.admin_nominatif();
  v_res    JSONB;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;

  WITH
    rangs AS (
      SELECT e.id,
             row_number() OVER (PARTITION BY date_trunc('month', e.occurred_at) ORDER BY e.occurred_at, e.id) AS rang
        FROM public.ai_cost_events e
       WHERE e.grounded
         AND e.occurred_at >= date_trunc('month', v_depuis)
    ),
    couts AS (
      SELECT e.user_id, e.platform, e.feature, e.grounded,
             e.cost_eur AS cout_app_eur,
             ( public.cout_ia_usd(e.model, e.prompt_tokens, e.output_tokens, e.occurred_at)
               + CASE WHEN e.grounded AND coalesce(r.rang, 0) > coalesce((v_rech ->> 'franchise_mensuelle')::int, 5000)
                      THEN coalesce((v_rech ->> 'prix_usd')::numeric, 0.014) ELSE 0 END
             ) * v_usd_eur AS cost_eur
        FROM public.ai_cost_events e
        LEFT JOIN rangs r ON r.id = e.id
       WHERE e.occurred_at >= v_depuis
         AND (p_inclure_tests OR e.build_mode = 'release')
         AND NOT public.admin_exclu(e.user_id, p_exclure_admins)
    ),
    pubs AS (
      SELECT i.user_id, i.platform, i.ad_format, i.placement,
             coalesce((v_ecpm ->> i.ad_format)::numeric, 0) / 1000.0 AS revenu_eur
        FROM public.ad_impressions i
       WHERE i.occurred_at >= v_depuis
         AND (p_inclure_tests OR i.build_mode = 'release')
         AND NOT public.admin_exclu(i.user_id, p_exclure_admins)
    ),
    personnes AS (
      SELECT uid,
             sum(cout) AS cout_eur, sum(appels)::int AS appels,
             sum(revenu) AS revenu_eur, sum(impressions)::int AS impressions
        FROM (
          SELECT c.user_id AS uid, c.cost_eur AS cout, 1 AS appels, 0::numeric AS revenu, 0 AS impressions FROM couts c
          UNION ALL
          SELECT p.user_id, 0, 0, p.revenu_eur, 1 FROM pubs p
        ) t
       GROUP BY uid
    )
  SELECT jsonb_build_object(
    'jours', greatest(p_jours, 1),
    'inclut_tests', p_inclure_tests,
    'hors_admins', coalesce(p_exclure_admins, false),
    'ecpm_eur_estime', v_ecpm,
    'cout_ia_eur', coalesce((SELECT sum(cost_eur) FROM couts), 0),
    'cout_ia_eur_app', coalesce((SELECT sum(cout_app_eur) FROM couts), 0),
    'appels_ia', (SELECT count(*) FROM couts),
    'appels_groundes', (SELECT count(*) FROM couts WHERE grounded),
    'revenu_pub_eur_estime', coalesce((SELECT sum(revenu_eur) FROM pubs), 0),
    'impressions', (SELECT count(*) FROM pubs),
    'par_fonctionnalite', coalesce((
      SELECT jsonb_agg(jsonb_build_object('fonctionnalite', feature, 'appels', n, 'cout_eur', c, 'cout_moyen_eur', c / greatest(n, 1)) ORDER BY c DESC)
        FROM (SELECT feature, count(*) AS n, sum(cost_eur) AS c FROM couts GROUP BY feature) f), '[]'::jsonb),
    'par_emplacement', coalesce((
      SELECT jsonb_agg(jsonb_build_object('format', ad_format, 'emplacement', placement, 'impressions', n, 'revenu_eur', r) ORDER BY n DESC)
        FROM (SELECT ad_format, placement, count(*) AS n, sum(revenu_eur) AS r FROM pubs GROUP BY ad_format, placement) e), '[]'::jsonb),
    'par_plateforme', coalesce((
      SELECT jsonb_agg(jsonb_build_object('plateforme', plat, 'cout_eur', c, 'revenu_eur', r) ORDER BY plat)
        FROM (
          SELECT plat, sum(c) AS c, sum(r) AS r FROM (
            SELECT platform AS plat, cost_eur AS c, 0::numeric AS r FROM couts
            UNION ALL
            SELECT platform, 0, revenu_eur FROM pubs
          ) u GROUP BY plat
        ) pl), '[]'::jsonb),
    'par_personne', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'user_id', CASE WHEN v_nominatif THEN pe.uid END,
               'prenom', public.admin_nom(pe.uid, pr.display_name),
               'cout_eur', pe.cout_eur, 'appels', pe.appels,
               'revenu_eur', pe.revenu_eur, 'impressions', pe.impressions)
             ORDER BY pe.cout_eur DESC)
        FROM personnes pe LEFT JOIN public.profiles pr ON pr.id = pe.uid), '[]'::jsonb)
  ) INTO v_res;

  RETURN v_res;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_economie(integer, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_economie(integer, boolean, boolean) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.admin_economie_detail(integer, boolean);
CREATE OR REPLACE FUNCTION public.admin_economie_detail(p_jours integer DEFAULT 30, p_inclure_tests boolean DEFAULT false,
    p_exclure_admins boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis  TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_ecpm    JSONB := coalesce((SELECT c.valeur FROM public.app_config c WHERE c.cle = 'ecpm_eur_estime'), '{}'::jsonb);
  v_rech    JSONB := coalesce((SELECT c.valeur FROM public.app_config c WHERE c.cle = 'recherche_ia'),
                              '{"prix_usd": 0.014, "franchise_mensuelle": 5000, "usd_eur": 0.92}'::jsonb);
  v_usd_eur NUMERIC := coalesce((v_rech ->> 'usd_eur')::numeric, 0.92);
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;

  RETURN (
    WITH
      rangs AS (
        SELECT e.id,
               row_number() OVER (PARTITION BY date_trunc('month', e.occurred_at) ORDER BY e.occurred_at, e.id) AS rang
          FROM public.ai_cost_events e
         WHERE e.grounded AND e.occurred_at >= date_trunc('month', v_depuis)
      ),
      couts AS (
        SELECT e.occurred_at::date AS jour, e.feature, e.model, e.prompt_tokens, e.output_tokens,
               ( public.cout_ia_usd(e.model, e.prompt_tokens, e.output_tokens, e.occurred_at)
                 + CASE WHEN e.grounded AND coalesce(r.rang, 0) > coalesce((v_rech ->> 'franchise_mensuelle')::int, 5000)
                        THEN coalesce((v_rech ->> 'prix_usd')::numeric, 0.014) ELSE 0 END
               ) * v_usd_eur AS cout_eur
          FROM public.ai_cost_events e
          LEFT JOIN rangs r ON r.id = e.id
         WHERE e.occurred_at >= v_depuis
           AND (p_inclure_tests OR e.build_mode = 'release')
           AND NOT public.admin_exclu(e.user_id, p_exclure_admins)
      ),
      pubs AS (
        SELECT i.occurred_at::date AS jour,
               coalesce((v_ecpm ->> i.ad_format)::numeric, 0) / 1000.0 AS revenu_eur
          FROM public.ad_impressions i
         WHERE i.occurred_at >= v_depuis
           AND (p_inclure_tests OR i.build_mode = 'release')
           AND NOT public.admin_exclu(i.user_id, p_exclure_admins)
      ),
      jours AS (
        SELECT d::date AS jour FROM generate_series(v_depuis::date, now()::date, interval '1 day') d
      )
    SELECT jsonb_build_object(
      'par_jour', (
        SELECT jsonb_agg(jsonb_build_object(
                 'jour', j.jour,
                 'cout_eur', coalesce((SELECT sum(c.cout_eur) FROM couts c WHERE c.jour = j.jour), 0),
                 'appels', (SELECT count(*) FROM couts c WHERE c.jour = j.jour),
                 'revenu_eur', coalesce((SELECT sum(p.revenu_eur) FROM pubs p WHERE p.jour = j.jour), 0),
                 'impressions', (SELECT count(*) FROM pubs p WHERE p.jour = j.jour),
                 -- Une page de carte, une étiquette (lecture et description) : le coût moyen
                 -- du jour, à comparer à l'objectif de 0,8 c€ par page.
                 'carte_moyen_eur', (SELECT avg(c.cout_eur) FROM couts c WHERE c.jour = j.jour AND c.feature = 'menu_scan_vision'),
                 'etiquette_moyen_eur', (
                   SELECT sum(c.cout_eur) / nullif(count(*) FILTER (WHERE c.feature = 'scan_vision'), 0)
                     FROM couts c WHERE c.jour = j.jour AND c.feature IN ('scan_vision', 'scan_enrichment'))
               ) ORDER BY j.jour)
          FROM jours j),
      'par_modele', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
                 'modele', m.model, 'appels', m.n, 'cout_eur', m.c, 'cout_moyen_eur', m.c / greatest(m.n, 1),
                 'entree_moyenne', m.entree, 'sortie_moyenne', m.sortie) ORDER BY m.c DESC)
          FROM (SELECT c.model, count(*) AS n, sum(c.cout_eur) AS c,
                       round(avg(c.prompt_tokens)) AS entree, round(avg(c.output_tokens)) AS sortie
                  FROM couts c GROUP BY c.model) m), '[]'::jsonb),
      -- La franchise se compte sur tout le projet : ces deux chiffres n'écartent personne.
      'recherches_du_mois', (SELECT count(*) FROM public.ai_cost_events e
                              WHERE e.grounded AND e.occurred_at >= date_trunc('month', now())),
      'franchise_mensuelle', coalesce((v_rech ->> 'franchise_mensuelle')::int, 5000),
      'prix_recherche_usd', coalesce((v_rech ->> 'prix_usd')::numeric, 0.014)
    )
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_economie_detail(integer, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_economie_detail(integer, boolean, boolean) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.admin_revenus_pub(integer, boolean);
CREATE OR REPLACE FUNCTION public.admin_revenus_pub(p_jours integer DEFAULT 30, p_inclure_tests boolean DEFAULT false,
    p_exclure_admins boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_depuis  TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_ecpm    JSONB := coalesce((SELECT c.valeur FROM public.app_config c WHERE c.cle = 'ecpm_eur_estime'), '{}'::jsonb);
  v_taux    JSONB := coalesce((SELECT c.valeur FROM public.app_config c WHERE c.cle = 'taux_de_change'), '{}'::jsonb);
  v_usd_eur NUMERIC := coalesce(
    ((SELECT c.valeur FROM public.app_config c WHERE c.cle = 'recherche_ia') ->> 'usd_eur')::numeric, 0.92);
  v_res     JSONB;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;

  WITH
    paiements AS (
      SELECT r.ad_format, r.placement, r.devise, r.precision_type,
             (r.occurred_at AT TIME ZONE 'Europe/Paris')::date AS jour,
             r.valeur_micros / 1000000.0 AS valeur,
             CASE r.devise
               WHEN 'EUR' THEN 1::numeric
               WHEN 'USD' THEN coalesce((v_taux ->> 'USD')::numeric, v_usd_eur)
               ELSE (v_taux ->> r.devise)::numeric
             END AS taux
        FROM public.ad_revenus r
       WHERE r.occurred_at >= v_depuis
         AND (p_inclure_tests OR r.build_mode = 'release')
         AND NOT public.admin_exclu(r.user_id, p_exclure_admins)
    ),
    impressions AS (
      SELECT i.ad_format, count(*) AS n
        FROM public.ad_impressions i
       WHERE i.occurred_at >= v_depuis
         AND (p_inclure_tests OR i.build_mode = 'release')
         AND NOT public.admin_exclu(i.user_id, p_exclure_admins)
       GROUP BY i.ad_format
    )
  SELECT jsonb_build_object(
    'jours', greatest(p_jours, 1),
    'inclut_tests', p_inclure_tests,
    'paiements', (SELECT count(*) FROM paiements),
    'impressions', coalesce((SELECT sum(n) FROM impressions), 0),
    'revenu_eur', (SELECT sum(valeur * taux) FROM paiements WHERE taux IS NOT NULL),
    'par_devise', coalesce((
      SELECT jsonb_agg(jsonb_build_object('devise', devise, 'total', t, 'paiements', n, 'converti', c) ORDER BY devise)
        FROM (SELECT devise, sum(valeur) AS t, count(*) AS n, bool_and(taux IS NOT NULL) AS c
                FROM paiements GROUP BY devise) d), '[]'::jsonb),
    'par_format', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'format', f.ad_format,
               'impressions', coalesce(i.n, 0),
               'paiements', f.n,
               'revenu_eur', f.r,
               'ecpm_reel_eur', CASE WHEN f.n_converti > 0 THEN f.r / f.n_converti * 1000 END,
               'ecpm_estime_eur', (v_ecpm ->> f.ad_format)::numeric)
             ORDER BY f.ad_format)
        FROM (SELECT ad_format, count(*) AS n, count(*) FILTER (WHERE taux IS NOT NULL) AS n_converti,
                     sum(valeur * taux) AS r
                FROM paiements GROUP BY ad_format) f
        LEFT JOIN impressions i ON i.ad_format = f.ad_format), '[]'::jsonb),
    'par_jour', coalesce((
      SELECT jsonb_agg(jsonb_build_object('jour', jour, 'revenu_eur', r, 'paiements', n) ORDER BY jour)
        FROM (SELECT jour, sum(valeur * taux) AS r, count(*) AS n FROM paiements GROUP BY jour) j), '[]'::jsonb),
    'precision', coalesce((
      SELECT jsonb_object_agg(precision_type, n)
        FROM (SELECT precision_type, count(*) AS n FROM paiements GROUP BY precision_type) p), '{}'::jsonb)
  ) INTO v_res;

  RETURN v_res;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_revenus_pub(integer, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_revenus_pub(integer, boolean, boolean) TO authenticated, service_role;

-- ─── Les retours et les occurrences : qui, pour ouvrir sa fiche (nul hors mode nominatif) ──────────────
DROP FUNCTION IF EXISTS public.admin_retours(integer);
CREATE OR REPLACE FUNCTION public.admin_retours(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(id uuid, quand timestamp with time zone, qui text, plateforme text, version text, commentaire text, capture text, annotations boolean, statut text, note text, maj_le timestamp with time zone, user_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_nominatif BOOLEAN := public.admin_nominatif();
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;
  RETURN QUERY
  SELECT l.id,
         public.instant_du_journal(l.created_at, l.metadata),
         public.admin_nom(l.user_id, p.display_name),
         l.platform,
         l.app_version,
         coalesce(substring(l.message FROM 'Commentaire: (.*?) \| Capture:'), l.message),
         nullif(substring(l.message FROM '\| Capture: ([^ |]+)'), 'aucune'),
         coalesce(substring(l.message FROM 'Annotations: ([a-z]+)'), 'non') = 'oui',
         coalesce(s.statut, 'a_traiter'),
         s.note,
         s.maj_le,
         CASE WHEN v_nominatif THEN l.user_id END
    FROM public.app_diagnostic_logs l
    LEFT JOIN public.profiles p ON p.id = l.user_id
    LEFT JOIN public.retours_suivis s ON s.log_id = l.id
   WHERE l.tag = 'USER_FEEDBACK'
     AND l.created_at >= now() - (greatest(p_jours, 1) || ' days')::interval
     AND NOT public.admin_exclu(l.user_id, p_exclure_admins)
   ORDER BY l.created_at DESC
   LIMIT 500;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_retours(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_retours(integer, boolean) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.admin_occurrences(text, text, integer);
CREATE OR REPLACE FUNCTION public.admin_occurrences(p_tag text, p_forme text, p_jours integer DEFAULT 30,
    p_exclure_admins boolean DEFAULT false)
 RETURNS TABLE(quand timestamp with time zone, qui text, plateforme text, version text, message text, details text, user_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
#variable_conflict use_column
DECLARE
  v_nominatif BOOLEAN := public.admin_nominatif();
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;
  RETURN QUERY
  SELECT public.instant_du_journal(l.created_at, l.metadata),
         public.admin_nom(l.user_id, p.display_name),
         l.platform,
         l.app_version,
         left(l.message, 1000),
         left(l.error_details, 2000),
         CASE WHEN v_nominatif THEN l.user_id END
    FROM public.app_diagnostic_logs l
    LEFT JOIN public.profiles p ON p.id = l.user_id
   WHERE l.tag = p_tag
     AND l.level IN ('warning', 'error')
     AND l.created_at >= now() - (greatest(p_jours, 1) || ' days')::interval
     AND public.forme_du_message(l.message) = p_forme
     AND NOT public.admin_exclu(l.user_id, p_exclure_admins)
   ORDER BY l.created_at DESC
   LIMIT 100;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_occurrences(text, text, integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_occurrences(text, text, integer, boolean) TO authenticated, service_role;

-- ─── L'activation : la cohorte arrivée sur la période, et les personnes en difficulté ──────────────
-- « Revenu à J+7 » : une activité (journal, dégustation, bouteille, message) sept jours ou plus après
-- l'arrivée, parmi ceux arrivés depuis sept jours au moins. « En difficulté » : une erreur dans les
-- sept derniers jours (ou la période, si plus courte), ou un compte (pas un invité) qui a ouvert l'app
-- deux fois sur la période sans jamais ajouter de bouteille.
CREATE OR REPLACE FUNCTION public.admin_activation(p_jours integer DEFAULT 30, p_exclure_admins boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis    TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_recentes  TIMESTAMPTZ := now() - (least(greatest(p_jours, 1), 7) || ' days')::interval;
  v_nominatif BOOLEAN := public.admin_nominatif();
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN (
    WITH cohorte AS (
      SELECT u.id, u.created_at, coalesce(u.is_anonymous, false) AS anonyme
        FROM auth.users u
       WHERE u.created_at >= v_depuis AND NOT public.admin_exclu(u.id, p_exclure_admins)
    ),
    etats AS (
      SELECT c.anonyme,
             EXISTS (SELECT 1 FROM public.bottles b WHERE b.added_by = c.id)
               OR EXISTS (SELECT 1 FROM public.app_diagnostic_logs l
                           WHERE l.user_id = c.id AND l.tag = 'SCAN_AI' AND l.message LIKE 'Starting label analysis%') AS bouteille,
             EXISTS (SELECT 1 FROM public.tasting_log t WHERE t.user_id = c.id) AS degustation,
             c.created_at <= now() - interval '7 days' AS eligible,
             EXISTS (SELECT 1 FROM public.app_diagnostic_logs l WHERE l.user_id = c.id AND l.created_at >= c.created_at + interval '7 days')
               OR EXISTS (SELECT 1 FROM public.tasting_log t WHERE t.user_id = c.id AND t.consumed_at >= c.created_at + interval '7 days')
               OR EXISTS (SELECT 1 FROM public.bottles b WHERE b.added_by = c.id AND b.created_at >= c.created_at + interval '7 days')
               OR EXISTS (SELECT 1 FROM public.chat_messages m WHERE m.user_id = c.id AND m.created_at >= c.created_at + interval '7 days') AS revenu
        FROM cohorte c
    ),
    -- Les journaux de la période, agrégés une fois par personne (au lieu de trois sous-requêtes par compte).
    journaux AS (
      SELECT l.user_id,
             count(*) FILTER (WHERE l.level = 'error' AND l.created_at >= v_recentes)::int AS erreurs,
             count(*) FILTER (WHERE l.tag = 'SYSTEM' AND l.message LIKE 'Chatmelier app launched%')::int AS ouvertures,
             max(l.created_at) AS dernier_journal
        FROM public.app_diagnostic_logs l
       WHERE l.created_at >= v_depuis AND l.user_id IS NOT NULL
       GROUP BY l.user_id
    ),
    actifs AS (
      SELECT u.id, coalesce(u.is_anonymous, false) AS anonyme, p.display_name, j.erreurs, j.ouvertures, j.dernier_journal,
             (SELECT count(*) FROM public.bottles b WHERE b.added_by = u.id)::int AS bouteilles
        FROM journaux j
        JOIN auth.users u ON u.id = j.user_id
        LEFT JOIN public.profiles p ON p.id = u.id
       WHERE NOT public.admin_exclu(u.id, p_exclure_admins)
    ),
    retenus AS (
      SELECT a.*, CASE WHEN a.erreurs >= 1 THEN 'erreur' ELSE 'sans_bouteille' END AS raison
        FROM actifs a
       WHERE a.erreurs >= 1 OR (NOT a.anonyme AND a.ouvertures >= 2 AND a.bouteilles = 0)
       ORDER BY a.erreurs DESC, a.dernier_journal DESC NULLS LAST
       LIMIT 15
    ),
    -- La version et la dernière activité, pour ces quinze-là seulement.
    difficiles AS (
      SELECT r.*, dernier.app_version AS version,
             greatest(dernier.quand,
                      (SELECT max(t.consumed_at) FROM public.tasting_log t WHERE t.user_id = r.id),
                      (SELECT max(b.created_at) FROM public.bottles b WHERE b.added_by = r.id),
                      (SELECT max(m.created_at) FROM public.chat_messages m WHERE m.user_id = r.id)) AS derniere_activite
        FROM retenus r
        LEFT JOIN LATERAL (
          SELECT l.app_version, public.instant_du_journal(l.created_at, l.metadata) AS quand
            FROM public.app_diagnostic_logs l
           WHERE l.user_id = r.id
           ORDER BY l.created_at DESC
           LIMIT 1
        ) dernier ON true
    )
    SELECT jsonb_build_object(
      'jours', greatest(p_jours, 1),
      'arrives', (SELECT count(*) FROM etats),
      'comptes_crees', (SELECT count(*) FROM etats WHERE NOT anonyme),
      'avec_bouteille', (SELECT count(*) FROM etats WHERE bouteille),
      'avec_degustation', (SELECT count(*) FROM etats WHERE degustation),
      'eligibles_j7', (SELECT count(*) FROM etats WHERE eligible),
      'revenus_j7', (SELECT count(*) FROM etats WHERE eligible AND revenu),
      'en_difficulte', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
                 'user_id', CASE WHEN v_nominatif THEN d.id END,
                 'prenom', public.admin_nom(d.id, d.display_name),
                 'raison', d.raison,
                 'erreurs', d.erreurs,
                 'ouvertures', d.ouvertures,
                 'version', d.version,
                 'derniere_activite', d.derniere_activite)
               ORDER BY d.erreurs DESC, d.derniere_activite DESC NULLS LAST)
          FROM difficiles d), '[]'::jsonb)
    )
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_activation(integer, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_activation(integer, boolean) TO authenticated, service_role;

-- ─── La santé du catalogue et de l'IA ────────────────────────────────────────────────────────────
-- Le cache : une étiquette lue (scan_vision) sans description demandée (scan_enrichment) a trouvé sa fiche au
-- catalogue. Les apogées : tout le catalogue, sans période. Les relais : un appel servi par un autre modèle que
-- celui réglé dans app_config.modeles_ia (rien à compter quand le réglage est une famille : « flash »…).
CREATE OR REPLACE FUNCTION public.admin_sante_catalogue(p_jours integer DEFAULT 30, p_inclure_tests boolean DEFAULT false,
    p_exclure_admins boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
DECLARE
  v_depuis  TIMESTAMPTZ := now() - (greatest(p_jours, 1) || ' days')::interval;
  v_modeles JSONB := coalesce((SELECT c.valeur FROM public.app_config c WHERE c.cle = 'modeles_ia'), '{}'::jsonb);
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces chiffres demandent un compte administrateur.';
  END IF;

  RETURN (
    WITH evenements AS (
      SELECT e.feature, e.model, e.grounded
        FROM public.ai_cost_events e
       WHERE e.occurred_at >= v_depuis
         AND (p_inclure_tests OR e.build_mode = 'release')
         AND NOT public.admin_exclu(e.user_id, p_exclure_admins)
    ),
    vins AS (
      SELECT w.vintage, w.ideal_drinking_start AS debut, w.ideal_drinking_end AS fin,
             w.peak_drinking_start AS debut_apogee, w.peak_drinking_end AS fin_apogee,
             nullif(w.external_links ->> 'apogee_source', '') AS source,
             w.vintage IS NULL
               OR lower(btrim(coalesce(w.wine_type, ''))) IN (
                    'spirit', 'spiritueux', 'liqueur', 'whisky', 'whiskey', 'bourbon', 'scotch', 'gin', 'rum', 'rhum', 'vodka',
                    'tequila', 'mezcal', 'cognac', 'armagnac', 'calvados', 'grappa', 'eau-de-vie', 'eau de vie', 'pisco', 'brandy',
                    'aperitif', 'bitter', 'vermouth')
               OR (lower(coalesce(w.wine_type, '')) ~ '(fortifi|mut[eé]|vdn|porto|sherry|dessert|sweet|moelleux|liquoreux)'
                   AND lower(replace(concat_ws(' ', w.name, w.producer, w.cuvee_parcel, w.appellation, w.classification,
                                               w.region, w.sub_region, w.wine_type), '’', ''''))
                       ~ '\m(tawny|colheita|mad[eè]re|madeira|sercial|verdelho|bual|boal|malmsey|sherry|x[eé]r[eè]s|jerez|fino|manzanilla|amontillado|oloroso|palo cortado|pedro xim[eé]nez|marsala|rancio|hors d.?[aâ]ge|ambr[eé]|tuil[eé]|vermouth|vermut|pineau des charentes|floc de gascogne|macvin|ratafia|[0-9]{2}[ -]*(ans|years?|anos|años|anni)([ -]*old)?)\M')
               AS sans_fenetre
        FROM public.wines w
    ),
    taches AS (
      SELECT * FROM (VALUES ('verifier_apogee', 'verifier_apogee', 1), ('scan_enrichment', 'scan_etiquette_description', 2),
                            ('recit_source', 'recit_source', 3), ('cepages', 'cepages', 4)) t(tache, cle, rang)
    ),
    reglees AS (
      SELECT t.tache, t.rang,
             CASE jsonb_typeof(v_modeles -> t.cle)
               WHEN 'string' THEN v_modeles ->> t.cle
               WHEN 'object' THEN v_modeles -> t.cle ->> 'modele'
             END AS principal
        FROM taches t
    ),
    par_tache AS (
      SELECT r.tache, r.rang, r.principal,
             lower(coalesce(r.principal, '')) IN ('', 'flash', 'flash-lite', 'pro') AS famille,
             count(e.feature) AS appels,
             count(e.feature) FILTER (WHERE e.grounded) AS groundes,
             count(e.feature) FILTER (WHERE e.model IS NOT NULL AND r.principal IS NOT NULL
                                      AND lower(e.model) NOT LIKE '%' || lower(r.principal) || '%') AS relais
        FROM reglees r
        LEFT JOIN evenements e ON e.feature = r.tache
       GROUP BY r.tache, r.rang, r.principal
    )
    SELECT jsonb_build_object(
      'jours', greatest(p_jours, 1),
      'cache', (
        SELECT jsonb_build_object(
                 'scans_vision', v, 'scans_enrichis', en, 'hits_catalogue', greatest(0, v - en),
                 'taux', CASE WHEN v > 0 THEN round(greatest(0, v - en)::numeric / v, 3) END)
          FROM (SELECT count(*) FILTER (WHERE feature = 'scan_vision') AS v,
                       count(*) FILTER (WHERE feature = 'scan_enrichment') AS en
                  FROM evenements) x),
      'apogees', (
        SELECT jsonb_build_object(
                 'total', count(*),
                 'sources_web', count(*) FILTER (WHERE NOT sans_fenetre AND source = 'sources_web'),
                 'ia_sommelier', count(*) FILTER (WHERE NOT sans_fenetre AND source = 'ia_sommelier'),
                 'estimation_style', count(*) FILTER (WHERE NOT sans_fenetre AND source = 'estimation_style'),
                 'utilisateur', count(*) FILTER (WHERE NOT sans_fenetre AND source = 'utilisateur'),
                 'sans_source', count(*) FILTER (WHERE NOT sans_fenetre AND source IS NULL),
                 'sans_apogee', count(*) FILTER (WHERE sans_fenetre),
                 'anomalies', count(*) FILTER (
                   WHERE NOT sans_fenetre AND coalesce(source, '') <> 'utilisateur'
                     AND (vintage < 1900 OR debut < vintage OR fin < debut
                          OR debut_apogee < 1900 OR debut_apogee < vintage OR fin_apogee < debut_apogee)))
          FROM vins),
      'modeles', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
                 'tache', p.tache, 'modele_principal', p.principal, 'appels', p.appels, 'groundes', p.groundes,
                 'relais', CASE WHEN NOT p.famille THEN p.relais END,
                 'taux_relais', CASE WHEN NOT p.famille AND p.appels > 0 THEN round(p.relais::numeric / p.appels, 3) END)
               ORDER BY p.rang)
          FROM par_tache p), '[]'::jsonb),
      'dernieres_fiches', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
                 'id', f.id, 'name', f.name, 'producer', f.producer, 'vintage', f.vintage, 'wine_type', f.wine_type,
                 'ideal_drinking_start', f.ideal_drinking_start, 'ideal_drinking_end', f.ideal_drinking_end,
                 'apogee_source', f.external_links ->> 'apogee_source', 'updated_at', f.updated_at)
               ORDER BY f.updated_at DESC NULLS LAST)
          FROM (SELECT w.* FROM public.wines w WHERE w.decrite_par_serveur
                 ORDER BY w.updated_at DESC NULLS LAST LIMIT 10) f), '[]'::jsonb)
    )
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_sante_catalogue(integer, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_sante_catalogue(integer, boolean, boolean) TO authenticated, service_role;
