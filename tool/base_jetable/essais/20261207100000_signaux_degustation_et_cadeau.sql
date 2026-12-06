-- Signaux structurés de dégustation & quantité offerte (Cycle 1 · Palais V2.7), sur le socle.
DO $$
DECLARE
  u uuid := '00000000-0000-0000-0000-00000000c101';
  c uuid := gen_random_uuid();
  w uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  t uuid := gen_random_uuid();
  ok boolean;
BEGIN
  -- 1. Présence des colonnes.
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'tasting_log'
         AND column_name IN ('sensory_signals', 'predicted_match_score', 'wine_vector_snapshot', 'surprise_reason')) <> 4 THEN
    RAISE EXCEPTION 'Signaux : colonnes manquantes sur tasting_log';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'bottles' AND column_name = 'gifted_quantity') THEN
    RAISE EXCEPTION 'Signaux : gifted_quantity absente sur bottles';
  END IF;

  INSERT INTO auth.users (id) VALUES (u) ON CONFLICT DO NOTHING;
  INSERT INTO public.profiles (id, display_name) VALUES (u, 'Testeur') ON CONFLICT DO NOTHING;
  INSERT INTO public.cellars (id, name, owner_id) VALUES (c, 'Cave', u);
  INSERT INTO public.wines (id, name, wine_type) VALUES (w, 'Morgon', 'red');

  -- 2. Insertion valide avec signaux, score prédit, snapshot et surprise_reason.
  INSERT INTO public.tasting_log (id, wine_id, user_id, rating, sensory_signals, predicted_match_score, wine_vector_snapshot, surprise_reason)
  VALUES (t, w, u, 8.5, '{"v":1,"jugements":{"tanins":"juste"}}', 82.5, '{"famille":"rouge","axes":{"tanins":5.2}}', 'style_aromes');

  -- 3. Contraintes CHECK : score hors bornes, JSON non-objet, surprise inconnue rejetés.
  ok := false;
  BEGIN
    INSERT INTO public.tasting_log (wine_id, user_id, predicted_match_score) VALUES (w, u, 105);
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Signaux : predicted_match_score > 100 accepté'; END IF;

  ok := false;
  BEGIN
    INSERT INTO public.tasting_log (wine_id, user_id, sensory_signals) VALUES (w, u, '[]'::jsonb);
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Signaux : sensory_signals tableau accepté'; END IF;

  ok := false;
  BEGIN
    INSERT INTO public.tasting_log (wine_id, user_id, surprise_reason) VALUES (w, u, 'autre_chose');
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Signaux : surprise_reason inconnue acceptée'; END IF;

  -- 4. Bouteille offerte partielle : quantity = 0, gifted_quantity >= 1 valide, 0 rejeté.
  INSERT INTO public.bottles (id, cellar_id, wine_id, added_by, owner_id, quantity, status, gifted_quantity)
  VALUES (b, c, w, u, u, 0, 'gifted', 2);

  ok := false;
  BEGIN
    INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id, quantity, status, gifted_quantity)
    VALUES (c, w, u, u, 0, 'gifted', 0);
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Signaux : gifted_quantity = 0 accepté'; END IF;

  RAISE NOTICE '✓ signaux de dégustation et gifted_quantity : colonnes et garde-fous CHECK conformes';
END $$;
