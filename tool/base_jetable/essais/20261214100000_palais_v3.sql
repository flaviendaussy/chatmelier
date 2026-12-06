-- Palais V3 (Cycle 2 · v1.23) : colonnes wines, table tasting_comparisons, contraintes CHECK et droits.
DO $$
DECLARE
  u uuid := '00000000-0000-0000-0000-00000000c210';
  w1 uuid := gen_random_uuid();
  w2 uuid := gen_random_uuid();
  ok boolean;
BEGIN
  -- 1. Présence des colonnes et table.
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'wines'
         AND column_name IN ('sensory_vector', 'style_tags')) <> 2 THEN
    RAISE EXCEPTION 'Palais V3 : colonnes sensory_vector/style_tags manquantes sur wines';
  END IF;
  IF to_regclass('public.tasting_comparisons') IS NULL THEN
    RAISE EXCEPTION 'Palais V3 : table tasting_comparisons absente';
  END IF;

  -- 2. Droits : anon bloqué, authenticated limité à SELECT/INSERT/DELETE.
  IF has_table_privilege('anon', 'public.tasting_comparisons', 'SELECT')
     OR has_table_privilege('anon', 'public.tasting_comparisons', 'INSERT') THEN
    RAISE EXCEPTION 'Palais V3 : tasting_comparisons accessible à anon';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.tasting_comparisons', 'SELECT')
     OR NOT has_table_privilege('authenticated', 'public.tasting_comparisons', 'INSERT')
     OR NOT has_table_privilege('authenticated', 'public.tasting_comparisons', 'DELETE') THEN
    RAISE EXCEPTION 'Palais V3 : droits authenticated insuffisants sur tasting_comparisons';
  END IF;
  IF has_table_privilege('authenticated', 'public.tasting_comparisons', 'UPDATE') THEN
    RAISE EXCEPTION 'Palais V3 : UPDATE ne doit pas être ouvert à authenticated';
  END IF;
  IF has_function_privilege('authenticated', 'public.purger_donnees_utilisateur(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Palais V3 : purger_donnees_utilisateur ouverte à authenticated';
  END IF;

  INSERT INTO auth.users (id) VALUES (u) ON CONFLICT DO NOTHING;
  INSERT INTO public.profiles (id, display_name) VALUES (u, 'Testeur V3') ON CONFLICT DO NOTHING;

  -- 3. Insertion valide sur wines (sensory_vector + style_tags).
  INSERT INTO public.wines (id, name, wine_type, sensory_vector, style_tags)
  VALUES (w1, 'Meursault', 'white', '{"body":7.2,"acidity":7.5,"oak":7.0,"sweetness":1.0,"evolution":4.0}', ARRAY['beurre_lacte','salin_mineral']);
  INSERT INTO public.wines (id, name, wine_type) VALUES (w2, 'Chablis', 'white');

  -- 4. CHECKs sur wines : style_tag inconnu et sensory_vector non-objet rejetés.
  ok := false;
  BEGIN
    INSERT INTO public.wines (name, wine_type, style_tags) VALUES ('Invalide', 'red', ARRAY['tag_inconnu']);
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Palais V3 : style_tag inconnu accepté'; END IF;

  ok := false;
  BEGIN
    INSERT INTO public.wines (name, wine_type, sensory_vector) VALUES ('Invalide2', 'red', '[]'::jsonb);
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Palais V3 : sensory_vector tableau accepté'; END IF;

  -- 5. Insertion valide sur tasting_comparisons + CHECKs.
  INSERT INTO public.tasting_comparisons (user_id, famille, winner_wine_id, loser_wine_id, winner_vector, loser_vector, context, weight)
  VALUES (u, 'blanc_sec', w1, w2, '{"body":7.2,"acidity":7.5}', '{"body":4.5,"acidity":8.5}', 'onboarding_duel', 1.00);

  ok := false;
  BEGIN
    INSERT INTO public.tasting_comparisons (user_id, famille, winner_vector, loser_vector, context)
    VALUES (u, 'spiritueux', '{}'::jsonb, '{}'::jsonb, 'onboarding_duel');
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Palais V3 : famille invalide acceptée'; END IF;

  ok := false;
  BEGIN
    INSERT INTO public.tasting_comparisons (user_id, famille, winner_vector, loser_vector, context)
    VALUES (u, 'rouge', '{}'::jsonb, '{}'::jsonb, 'autre_contexte');
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Palais V3 : context invalide accepté'; END IF;

  ok := false;
  BEGIN
    INSERT INTO public.tasting_comparisons (user_id, famille, winner_vector, loser_vector, context, weight)
    VALUES (u, 'rouge', '{}'::jsonb, '{}'::jsonb, 'soiree_prefere', 5.0);
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Palais V3 : weight > 3 accepté'; END IF;

  RAISE NOTICE '✓ Palais V3 : colonnes wines, tasting_comparisons, CHECKs et droits conformes';
END $$;
