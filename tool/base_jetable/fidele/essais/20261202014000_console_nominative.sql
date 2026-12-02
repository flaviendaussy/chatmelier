-- Console nominative : éteinte par la 083, rallumée ; les prénoms reviennent, la session IA reste obligatoire.
INSERT INTO public.app_config (cle, valeur) VALUES ('admin_detail_nominatif', 'false'::jsonb), ('ia_session_obligatoire', 'true'::jsonb)
ON CONFLICT (cle) DO UPDATE SET valeur = EXCLUDED.valeur;
DO $$
BEGIN
  IF public.admin_nom('11111111-1111-1111-1111-111111111111', 'Axel') = 'Axel' THEN
    RAISE EXCEPTION 'Console nominative : le prénom sortait déjà, interrupteur éteint';
  END IF;
END $$;
\i supabase/migrations/20261202014000_console_nominative.sql
\i supabase/migrations/20261202014000_console_nominative.sql
DO $$
BEGIN
  IF NOT public.admin_nominatif() THEN
    RAISE EXCEPTION 'Console nominative : toujours masquée';
  END IF;
  IF public.admin_nom('11111111-1111-1111-1111-111111111111', 'Axel') IS DISTINCT FROM 'Axel' THEN
    RAISE EXCEPTION 'Console nominative : « % » au lieu du prénom', public.admin_nom('11111111-1111-1111-1111-111111111111', 'Axel');
  END IF;
  IF (SELECT valeur FROM public.app_config WHERE cle = 'ia_session_obligatoire') IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'Console nominative : la session IA obligatoire a bougé';
  END IF;
  RAISE NOTICE '✓ Console nominative : les prénoms reviennent, la session IA reste obligatoire';
END $$;
