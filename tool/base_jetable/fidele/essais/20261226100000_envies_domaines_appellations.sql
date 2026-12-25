-- Lot 3 sur la base fidèle : envies_vins étendue aux domaines & appellations + RLS intacte.
DO $$
DECLARE
  u UUID[] := ARRAY[gen_random_uuid(), gen_random_uuid()];
  n INT;
BEGIN
  INSERT INTO auth.users (id, email) VALUES (u[1], 'lot3_u1@test.local'), (u[2], 'lot3_u2@test.local');
  INSERT INTO public.profiles (id, display_name) VALUES (u[1], 'lot3_u1'), (u[2], 'lot3_u2') ON CONFLICT DO NOTHING;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', u[1]::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  INSERT INTO public.envies_vins (user_id, nom_libre, type_envie, domaine_id, pays, source)
  VALUES (u[1], 'Quinta dos Roques', 'domaine', 'pt_quinta_dos_roques', 'Portugal', 'decouverte');

  INSERT INTO public.envies_vins (user_id, nom_libre, type_envie, terroir_id, pays, couleur, source)
  VALUES (u[1], 'Dão DOC', 'appellation', 'pt_dao', 'Portugal', 'red', 'atlas');

  SELECT count(*) INTO n FROM public.envies_vins WHERE user_id = u[1] AND type_envie IN ('domaine', 'appellation');
  IF n <> 2 THEN RAISE EXCEPTION 'Attendu 2 envies domaine/appellation, vu %', n; END IF;

  -- Isolation RLS U2
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u[2]::text, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO n FROM public.envies_vins WHERE user_id = u[1];
  IF n <> 0 THEN RAISE EXCEPTION 'Fuite RLS envies_vins Lot 3 (% lignes)', n; END IF;

  RESET ROLE;
  DELETE FROM public.envies_vins WHERE user_id = ANY(u);
  RAISE NOTICE '✓ base fidèle Lot 3 : envies_vins domaines & appellations + RLS OK';
END $$;
