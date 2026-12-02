-- Les coûts écrits par le serveur : le service seul, au prix de tarifs_ia, un event_id par appel ;
-- l'interrupteur reste éteint (les 1.16 écrivent encore elles-mêmes).
DO $$
DECLARE
  v_u UUID := '00000000-0000-0000-0000-0000000c4040'; v_ids JSONB; r RECORD;
BEGIN
  INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES (v_u, 'c4040@x.fr', now(), '{"display_name":"Inès"}');
  IF (SELECT valeur FROM public.app_config WHERE cle = 'couts_par_le_serveur') IS DISTINCT FROM 'false'::jsonb THEN
    RAISE EXCEPTION 'Coûts par le serveur : l''interrupteur devait rester éteint';
  END IF;
  IF has_function_privilege('authenticated', 'public.noter_couts_ia(uuid, jsonb, jsonb)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.noter_couts_ia(uuid, jsonb, jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAILLE : noter_couts_ia appelable depuis l''app';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.noter_couts_ia(uuid, jsonb, jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Coûts par le serveur : le service ne peut pas les écrire';
  END IF;

  SET LOCAL ROLE service_role;
  v_ids := public.noter_couts_ia(v_u, '{"plateforme":"android","version":"1.17.0+90","build":"release"}'::jsonb,
    '[{"fonction":"cote_a_la_demande","modele":"gemini-4-hydrogen","entree":100000,"sortie":100000,"recherche":true,"requetes":2},
      {"fonction":"scan_vision","modele":"gemini-3.5-flash-lite","entree":2000,"sortie":300,"recherche":false,"requetes":0}]'::jsonb);
  RESET ROLE;
  IF jsonb_array_length(v_ids) IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'deux appels, deux identifiants : %', v_ids; END IF;

  SELECT * INTO r FROM public.ai_cost_events WHERE event_id = (v_ids ->> 0)::uuid;
  -- 0,1 M × 1,50 $ + 0,1 M × 7,50 $ + 2 recherches × 0,014 $ = 0,928 $.
  IF r.cost_usd IS DISTINCT FROM 0.928::numeric OR r.cost_eur IS DISTINCT FROM round(0.928 * 0.92, 6)
     OR r.platform IS DISTINCT FROM 'android' OR r.app_version IS DISTINCT FROM '1.17.0+90' OR r.user_id IS DISTINCT FROM v_u
     OR r.grounded IS DISTINCT FROM true OR r.output_tokens IS DISTINCT FROM 100000 THEN
    RAISE EXCEPTION 'Hydrogen mal noté : % $, % €, %, %', r.cost_usd, r.cost_eur, r.platform, r.app_version;
  END IF;
  -- L'app renvoie la même ligne (une 1.17 qui l'aurait gardée en file) : la table l'ignore.
  INSERT INTO public.ai_cost_events (event_id, user_id, occurred_at, platform, build_mode, feature, model, cost_usd, cost_eur)
  VALUES ((v_ids ->> 0)::uuid, v_u, now(), 'android', 'release', 'cote_a_la_demande', 'gemini-4-hydrogen', 1, 1)
  ON CONFLICT (event_id) DO NOTHING;
  IF (SELECT count(*) FROM public.ai_cost_events WHERE user_id = v_u) IS DISTINCT FROM 2::bigint THEN
    RAISE EXCEPTION 'un appel compté deux fois';
  END IF;
  RAISE NOTICE '✓ Coûts par le serveur : le service seul, au prix de tarifs_ia, sans double compte ; interrupteur éteint';
END $$;
