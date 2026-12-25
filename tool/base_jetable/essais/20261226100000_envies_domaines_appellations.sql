-- Lot 3 sur le socle : envies_vins étendue aux domaines et appellations.
DO $$
DECLARE
  v_cols INT;
  v_uid UUID := gen_random_uuid();
BEGIN
  SELECT count(*) INTO v_cols
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'envies_vins'
    AND column_name IN ('type_envie', 'terroir_id', 'domaine_id', 'pays');
  IF v_cols <> 4 THEN
    RAISE EXCEPTION 'Colonnes Lot 3 manquantes sur envies_vins (%)', v_cols;
  END IF;

  INSERT INTO auth.users (id, email) VALUES (v_uid, 'lot3@test.local');
  INSERT INTO public.profiles (id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  -- Insertion domaine & appellation depuis decouverte / atlas
  INSERT INTO public.envies_vins (user_id, nom_libre, type_envie, domaine_id, pays, source)
  VALUES (v_uid, 'Quinta dos Roques', 'domaine', 'pt_quinta_dos_roques', 'Portugal', 'decouverte');

  INSERT INTO public.envies_vins (user_id, nom_libre, type_envie, terroir_id, pays, couleur, source)
  VALUES (v_uid, 'Dão DOC', 'appellation', 'pt_dao', 'Portugal', 'red', 'atlas');

  -- Refus d'un type_envie invalide
  BEGIN
    INSERT INTO public.envies_vins (user_id, nom_libre, type_envie)
    VALUES (v_uid, 'Invalide', 'autre');
    RAISE EXCEPTION 'type_envie invalide accepté';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  DELETE FROM public.envies_vins WHERE user_id = v_uid;
  RAISE NOTICE '✓ Lot 3 envies_vins (domaines & appellations) OK';
END $$;
