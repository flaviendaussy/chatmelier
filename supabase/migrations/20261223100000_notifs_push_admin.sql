-- Notifications push aux administrateurs : retours utilisateurs, erreurs prod (anti-spam)
-- et nouvelles inscriptions (19/12/2026).
--
-- S'appuie directement sur la tuyauterie push existante (migration 075 + `envoyer-push`) :
-- toute ligne écrite dans `public.user_notifications` par une fonction SECURITY DEFINER
-- reçoit `par_le_serveur = true` via `push_origine`, puis `push_envoi` appelle `envoyer-push`
-- de façon asynchrone (pg_net) dans la langue et selon les réglages de chaque appareil admin.
--
-- Garde-fous :
--   1. `admin_push_cooldown` est strictement interne (RLS activé, aucun droit anon/authenticated).
--   2. Erreurs prod : au plus 1 push par `tag` toutes les 30 minutes ET plafond global de
--      6 alertes bug par heure glissante (impossible de saturer le téléphone en cas d'incident).
--   3. Chaque déclencheur avale ses erreurs (`EXCEPTION WHEN OTHERS`) : un retour, un log ou
--      une inscription ne peut jamais échouer à cause d'une notification.

-- ─── 1. Table interne d'anti-spam (aucun accès client) ───────────────────────────────
CREATE TABLE IF NOT EXISTS public.admin_push_cooldown (
  cle           TEXT PRIMARY KEY,
  dernier_envoi TIMESTAMPTZ NOT NULL DEFAULT now(),
  occurrences   INTEGER NOT NULL DEFAULT 1
);
ALTER TABLE public.admin_push_cooldown ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admin_push_cooldown FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.admin_push_cooldown TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'chatmelier_feedback_ro') THEN
    REVOKE ALL ON public.admin_push_cooldown FROM chatmelier_feedback_ro;
  END IF;
END $$;

-- ─── 2. Retours utilisateurs et erreurs prod (`app_diagnostic_logs`) ─────────────────
CREATE OR REPLACE FUNCTION public.alerter_admins_log()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_tag       TEXT;
  v_apercu    TEXT;
  v_version   TEXT;
  v_platef    TEXT;
  v_cle_tag   TEXT;
  v_dernier   TIMESTAMPTZ;
  v_glob_deb  TIMESTAMPTZ;
  v_glob_nb   INTEGER;
BEGIN
  v_tag     := upper(coalesce(nullif(btrim(NEW.tag), ''), 'APP'));
  v_version := coalesce(nullif(btrim(NEW.app_version), ''), '?');
  v_platef  := coalesce(nullif(btrim(NEW.platform), ''), '?');
  v_apercu  := left(btrim(regexp_replace(coalesce(NEW.message, ''), '\s+', ' ', 'g')), 110);

  -- Cas A : retour utilisateur (« secouer pour commenter ») → alerte immédiate aux admins.
  IF v_tag = 'USER_FEEDBACK' THEN
    INSERT INTO public.user_notifications (user_id, actor_id, type, title, body, data)
    SELECT p.id, NULL, 'admin_feedback',
           'Nouveau retour (' || v_version || ')',
           coalesce(nullif(v_apercu, ''), 'Un utilisateur vient d''envoyer un retour.'),
           jsonb_build_object(
             'log_id', NEW.id,
             'version', v_version,
             'platform', v_platef,
             'apercu', v_apercu,
             'route', '/admin/console'
           )
      FROM public.profiles p
     WHERE p.is_admin;
    RETURN NEW;
  END IF;

  -- Cas B : erreur / bug critique → anti-spam 30 min par catégorie + plafond 6 alertes / heure.
  IF lower(coalesce(NEW.level, '')) IN ('error', 'fatal', 'critical') THEN
    v_cle_tag := 'bug:' || v_tag;

    -- 1. Refroidissement 30 minutes par catégorie (`tag`)
    SELECT dernier_envoi INTO v_dernier
      FROM public.admin_push_cooldown
     WHERE cle = v_cle_tag
       FOR UPDATE;

    IF v_dernier IS NOT NULL AND v_dernier > now() - INTERVAL '30 minutes' THEN
      UPDATE public.admin_push_cooldown
         SET occurrences = occurrences + 1
       WHERE cle = v_cle_tag;
      RETURN NEW;
    END IF;

    -- 2. Plafond global : 6 alertes bug maximum par heure glissante
    SELECT dernier_envoi, occurrences INTO v_glob_deb, v_glob_nb
      FROM public.admin_push_cooldown
     WHERE cle = 'bug_global_heure'
       FOR UPDATE;

    IF v_glob_deb IS NOT NULL AND v_glob_deb > now() - INTERVAL '1 hour' AND coalesce(v_glob_nb, 0) >= 6 THEN
      UPDATE public.admin_push_cooldown
         SET occurrences = occurrences + 1
       WHERE cle = 'bug_global_heure';
      RETURN NEW;
    END IF;

    INSERT INTO public.admin_push_cooldown (cle, dernier_envoi, occurrences)
    VALUES (v_cle_tag, now(), 1)
    ON CONFLICT (cle) DO UPDATE
      SET dernier_envoi = now(), occurrences = 1;

    IF v_glob_deb IS NULL OR v_glob_deb <= now() - INTERVAL '1 hour' THEN
      INSERT INTO public.admin_push_cooldown (cle, dernier_envoi, occurrences)
      VALUES ('bug_global_heure', now(), 1)
      ON CONFLICT (cle) DO UPDATE
        SET dernier_envoi = now(), occurrences = 1;
    ELSE
      UPDATE public.admin_push_cooldown
         SET occurrences = occurrences + 1
       WHERE cle = 'bug_global_heure';
    END IF;

    INSERT INTO public.user_notifications (user_id, actor_id, type, title, body, data)
    SELECT p.id, NULL, 'admin_bug',
           'Bug prod · ' || v_tag || ' (' || v_version || ')',
           coalesce(nullif(v_apercu, ''), 'Erreur détectée en production.'),
           jsonb_build_object(
             'log_id', NEW.id,
             'tag', v_tag,
             'version', v_version,
             'platform', v_platef,
             'apercu', v_apercu,
             'route', '/admin/console'
           )
      FROM public.profiles p
     WHERE p.is_admin;
  END IF;

  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- Un retour ou un log s'enregistre toujours, même si la notification échoue.
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.alerter_admins_log() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_alerter_admins_log ON public.app_diagnostic_logs;
CREATE TRIGGER trg_alerter_admins_log
  AFTER INSERT ON public.app_diagnostic_logs
  FOR EACH ROW
  WHEN (NEW.tag = 'USER_FEEDBACK' OR lower(coalesce(NEW.level, '')) IN ('error', 'fatal', 'critical'))
  EXECUTE FUNCTION public.alerter_admins_log();

-- ─── 3. Nouvelles inscriptions (`profiles`) ──────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.alerter_admins_inscription()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_nom TEXT;
BEGIN
  IF coalesce(NEW.is_admin, false) THEN
    RETURN NEW;
  END IF;

  v_nom := left(coalesce(nullif(btrim(NEW.display_name), ''), 'Nouveau membre'), 60);

  INSERT INTO public.user_notifications (user_id, actor_id, type, title, body, data)
  SELECT p.id, NULL, 'admin_inscription',
         'Nouvel utilisateur',
         v_nom || ' vient de rejoindre Chatmelier.',
         jsonb_build_object(
           'actor_name', v_nom,
           'route', '/admin/console'
         )
    FROM public.profiles p
   WHERE p.is_admin AND p.id <> NEW.id;

  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.alerter_admins_inscription() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_alerter_admins_inscription ON public.profiles;
CREATE TRIGGER trg_alerter_admins_inscription
  AFTER INSERT ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.alerter_admins_inscription();
