-- Rayon WOW V4 : contrôle mémoire collective rayons (RLS, droits, EAN-13, empreinte 48 floats).
DO $$
DECLARE
  v_uid UUID := gen_random_uuid();
  v_ok BOOLEAN;
  v_nom TEXT;
  v_prix NUMERIC;
  v_obs INT;
  v_emp JSONB := (SELECT jsonb_agg(round((i::numeric / 48.0), 4)) FROM generate_series(1, 48) AS i);
BEGIN
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.catalogue_rayons_communautaire'::regclass) THEN
    RAISE EXCEPTION 'RLS désactivée sur catalogue_rayons_communautaire';
  END IF;
  IF has_table_privilege('anon', 'public.catalogue_rayons_communautaire', 'SELECT') THEN
    RAISE EXCEPTION 'anon ne doit pas lire catalogue_rayons_communautaire';
  END IF;
  IF has_table_privilege('authenticated', 'public.catalogue_rayons_communautaire', 'INSERT') THEN
    RAISE EXCEPTION 'authenticated ne doit pas écrire directement dans catalogue_rayons_communautaire';
  END IF;

  INSERT INTO auth.users (id, email) VALUES (v_uid, 'rayonv4@test.local');
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_uid::text, 'role', 'authenticated')::text, true);

  v_ok := public.enrichir_catalogue_rayon_client(
    'domaine test|gigondas|2022|red', 'Gigondas Test', 'Domaine Test', 2022, 'red',
    'Gigondas', 'Vallée du Rhône', 'France', '["Grenache","Syrah"]'::jsonb,
    '{"tannins":7}'::jsonb, false, 18.00, 'EUR', '3760123456789', v_emp
  );
  IF NOT v_ok THEN RAISE EXCEPTION 'Insertion initiale échouée'; END IF;

  v_ok := public.enrichir_catalogue_rayon_client(
    'domaine test|gigondas|2022|red', 'Gigondas Test', 'Domaine Test', 2022, 'red',
    NULL, NULL, NULL, '[]'::jsonb, NULL, false, 14.00, 'EUR', NULL, NULL
  );

  SELECT nom, prix_median, nb_observations INTO v_nom, v_prix, v_obs
  FROM public.rechercher_vin_rayon_par_ean('3760123456789');

  IF v_nom <> 'Gigondas Test' OR v_obs <> 2 OR v_prix <> 16.80 THEN
    RAISE EXCEPTION 'Résultat EAN inattendu: nom=%, prix=%, obs=%', v_nom, v_prix, v_obs;
  END IF;

  DELETE FROM public.catalogue_rayons_communautaire WHERE cle_vin = 'domaine test|gigondas|2022|red';
  RAISE NOTICE '✓ Rayon WOW V4 mémoire collective & EAN OK';
END $$;
