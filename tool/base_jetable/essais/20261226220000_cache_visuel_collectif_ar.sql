-- Essai de la migration 20261226220000_cache_visuel_collectif_ar.sql sur base jetable.

DO $$
DECLARE
  v_user UUID := '33333333-3333-4333-8333-333333333333';
  v_emp  JSONB;
  v_fus  JSONB;
  v_dev1 TEXT;
  v_cnt  INTEGER;
BEGIN
  IF has_function_privilege('anon', 'public.charger_empreintes_rayons_populaires(integer,timestamp with time zone,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon ne doit pas exécuter charger_empreintes_rayons_populaires';
  END IF;
  IF has_function_privilege('anon', 'public.corriger_vin_rayon_client(text,text,text,text,integer,text,numeric,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon ne doit pas exécuter corriger_vin_rayon_client';
  END IF;
  IF has_function_privilege('anon', 'public.fusionner_empreintes_rayon(jsonb,jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon ne doit pas exécuter fusionner_empreintes_rayon';
  END IF;

  SELECT jsonb_agg(round((1.0 / sqrt(48))::numeric, 4)) INTO v_emp FROM generate_series(1, 48);
  v_fus := public.fusionner_empreintes_rayon(v_emp, v_emp);
  IF jsonb_array_length(v_fus) <> 48 THEN
    RAISE EXCEPTION 'fusionner_empreintes_rayon longueur invalide : %', jsonb_array_length(v_fus);
  END IF;

  INSERT INTO auth.users (id, email)
  VALUES (v_user, 'user_cache_test@example.com')
  ON CONFLICT (id) DO NOTHING;
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);

  PERFORM public.enrichir_catalogue_rayon_client(
    'test|eur|2021|red', 'Vin Test EUR', 'Domaine EUR', 2021, 'red',
    NULL, NULL, 'France', '[]'::jsonb, NULL, FALSE, 14.5, 'EUR', NULL, v_emp
  );
  PERFORM public.enrichir_catalogue_rayon_client(
    'test|gbp|2021|red', 'Vin Test GBP', 'Estate GBP', 2021, 'red',
    NULL, NULL, 'Royaume-Uni', '[]'::jsonb, NULL, FALSE, 12.0, 'GBP', NULL, v_emp
  );

  SELECT devise INTO v_dev1
    FROM public.charger_empreintes_rayons_populaires(50, NULL, 'GBP', 'Royaume-Uni')
   LIMIT 1;
  IF v_dev1 <> 'GBP' THEN
    RAISE EXCEPTION 'Priorité devise GBP non respectée : %', v_dev1;
  END IF;

  PERFORM public.corriger_vin_rayon_client(
    'test|eur|2021|red', 'test|corrige|2021|red', 'Vin Corrigé', 'Domaine EUR', 2021, 'red', 15.0, 'EUR'
  );
  SELECT count(*) INTO v_cnt FROM public.catalogue_rayons_communautaire WHERE cle_vin = 'test|eur|2021|red';
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'L''ancienne entrée unique erronée aurait dû être supprimée';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.catalogue_rayons_communautaire WHERE cle_vin = 'test|corrige|2021|red';
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'L''entrée corrigée est absente';
  END IF;

  DELETE FROM public.catalogue_rayons_communautaire
   WHERE cle_vin IN ('test|eur|2021|red', 'test|gbp|2021|red', 'test|corrige|2021|red');
END $$;
