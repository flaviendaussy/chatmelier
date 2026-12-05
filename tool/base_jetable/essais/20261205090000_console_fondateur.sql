-- Console « vue fondateur » (05/12), sur le socle : les objets, les signatures, les deux aides pures. Les chiffres
-- se vérifient sur la base fidèle (tool/base_jetable/fidele/essais/20261205090000_console_fondateur.sql), qui a
-- toutes les tables de la production.
DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.admin_resume(integer, boolean)', 'public.admin_tendances(integer, boolean, boolean)',
    'public.admin_metriques_quotidiennes(integer, boolean)', 'public.admin_repartitions(integer, boolean)',
    'public.admin_personnes(integer, boolean)', 'public.admin_erreurs(integer, boolean)',
    'public.admin_erreurs_par_jour(integer, boolean)', 'public.admin_usages(integer, boolean)',
    'public.admin_economie(integer, boolean, boolean)', 'public.admin_economie_detail(integer, boolean, boolean)',
    'public.admin_revenus_pub(integer, boolean, boolean)', 'public.admin_retours(integer, boolean)',
    'public.admin_occurrences(text, text, integer, boolean)', 'public.admin_acquitter_erreur(text, text, text, text, text, text)',
    'public.admin_activation(integer, boolean)', 'public.admin_sante_catalogue(integer, boolean, boolean)'] LOOP
    IF to_regprocedure(f) IS NULL THEN RAISE EXCEPTION 'Console : % absente', f; END IF;
    IF has_function_privilege('public', f, 'EXECUTE') THEN RAISE EXCEPTION 'Console : % ouverte à PUBLIC', f; END IF;
    IF has_function_privilege('anon', f, 'EXECUTE') THEN RAISE EXCEPTION 'Console : % ouverte à anon', f; END IF;
    IF NOT has_function_privilege('authenticated', f, 'EXECUTE') THEN RAISE EXCEPTION 'Console : % fermée à authenticated', f; END IF;
    IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = to_regprocedure(f)) THEN
      RAISE EXCEPTION 'Console : % sans SECURITY DEFINER', f; END IF;
  END LOOP;
  IF to_regprocedure('public.admin_resume(integer)') IS NOT NULL THEN RAISE EXCEPTION 'Console : ancienne signature restée'; END IF;
  IF has_function_privilege('authenticated', 'public.admin_exclu(uuid, boolean)', 'EXECUTE')
     OR (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = 'public.admin_exclu(uuid, boolean)'::regprocedure) THEN
    RAISE EXCEPTION 'Console : admin_exclu appelable par un client, ou non dépliable'; END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.admin_erreurs_acquittees'::regclass) THEN
    RAISE EXCEPTION 'Console : suivi des erreurs sans RLS'; END IF;
  IF NOT has_table_privilege('authenticated', 'public.admin_erreurs_acquittees', 'SELECT')
     OR has_table_privilege('anon', 'public.admin_erreurs_acquittees', 'SELECT') THEN
    RAISE EXCEPTION 'Console : droits du suivi des erreurs'; END IF;

  -- Les versions se comparent nombre par nombre, pas comme du texte.
  IF NOT public.admin_cle_de_version('1.20.0+95') >= public.admin_cle_de_version('1.20.0')
     OR NOT public.admin_cle_de_version('1.10.0') > public.admin_cle_de_version('1.9.9+99')
     OR public.admin_cle_de_version('1.19.0+90') >= public.admin_cle_de_version('1.20.0')
     OR public.admin_cle_de_version(NULL) <> '{}'::int[]
     OR public.admin_cle_de_version('v2.0 (beta)') <> '{2,0}'::int[] THEN
    RAISE EXCEPTION 'Console : clé de version'; END IF;

  -- « Hors moi » : seul un administrateur demandé est écarté.
  INSERT INTO auth.users (id) VALUES ('00000000-0000-0000-0000-0000000000d1'), ('00000000-0000-0000-0000-0000000000d2')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.profiles (id, display_name, is_admin) VALUES
    ('00000000-0000-0000-0000-0000000000d1', 'Chef', true), ('00000000-0000-0000-0000-0000000000d2', 'Axel', false)
    ON CONFLICT (id) DO UPDATE SET is_admin = EXCLUDED.is_admin;
  IF NOT public.admin_exclu('00000000-0000-0000-0000-0000000000d1', true)
     OR public.admin_exclu('00000000-0000-0000-0000-0000000000d1', false)
     OR public.admin_exclu('00000000-0000-0000-0000-0000000000d2', true)
     OR public.admin_exclu(NULL, true) OR public.admin_exclu('00000000-0000-0000-0000-0000000000d1', NULL) THEN
    RAISE EXCEPTION 'Console : admin_exclu'; END IF;
  RAISE NOTICE '✓ console fondateur : signatures, droits, RLS du suivi, versions, exclusion des administrateurs';
END $$;
