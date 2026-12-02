-- Les vins goûtés d'un ami : à ses amis seulement, sans rien de personnel, rien des 48 dernières heures.
DO $$
DECLARE
  v_flav UUID := '00000000-0000-0000-0000-0000000a5050'; v_caro UUID := '00000000-0000-0000-0000-0000000b5050';
  v_inconnu UUID := '00000000-0000-0000-0000-0000000c5050'; v_bloque UUID := '00000000-0000-0000-0000-0000000d5050';
  v_vin UUID := gen_random_uuid(); v_vin2 UUID := gen_random_uuid(); v_lu JSONB;
BEGIN
  INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
    (v_flav, 'f5050@x.fr', now(), '{"display_name":"Flavien"}'), (v_caro, 'c5050@x.fr', now(), '{"display_name":"Caro"}'),
    (v_inconnu, 'i5050@x.fr', now(), '{"display_name":"Inès"}'), (v_bloque, 'b5050@x.fr', now(), '{"display_name":"Bob"}');
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES
    (v_flav, v_caro, 'accepted'), (v_bloque, v_flav, 'accepted');
  INSERT INTO public.blocages (bloqueur, bloque) VALUES (v_bloque, v_flav);
  INSERT INTO public.wines (id, name, producer, vintage, wine_type, region, created_by)
    VALUES (v_vin, 'Morgon Côte du Py', 'Foillard', 2021, 'red', 'Beaujolais', v_caro),
           (v_vin2, 'Chablis', 'Fèvre', 2022, 'white', 'Bourgogne', v_caro);
  INSERT INTO public.tasting_log (wine_id, user_id, rating, consumed_at, tasting_notes, location_name, co_tasters) VALUES
    (v_vin, v_caro, 9, now() - interval '5 days', 'secret de Caro', 'Chez Paul', '["Flavien"]'::jsonb),
    (v_vin2, v_caro, 7, now() - interval '1 hour', null, null, '["Flavien"]'::jsonb),  -- bu ce soir : la note attend
    (v_vin2, v_caro, null, now() - interval '9 days', null, null, '[]'::jsonb), -- pas notée
    (v_vin, v_inconnu, 8, now() - interval '5 days', null, null, '[]'::jsonb),
    (v_vin, v_bloque, 8, now() - interval '5 days', null, null, '[]'::jsonb);
  INSERT INTO public.tasting_log (wine_id, user_id, rating, consumed_at, fault)
    VALUES (v_vin, v_caro, 3, now() - interval '6 days', 'cork');                -- défectueuse

  -- Flavien lit Caro, son amie : une seule dégustation, sans rien de personnel.
  PERFORM public.essai_session(v_flav); SET LOCAL ROLE authenticated;
  v_lu := public.vins_goutes_d_un_ami(v_caro);
  RESET ROLE;
  IF jsonb_array_length(v_lu) <> 1 THEN RAISE EXCEPTION 'une seule dégustation de Caro attendue, % lues : %', jsonb_array_length(v_lu), v_lu; END IF;
  IF (v_lu->0->>'rating')::numeric <> 9 OR v_lu->0->'wines'->>'name' <> 'Morgon Côte du Py' OR v_lu->0->'wines'->>'wine_type' <> 'red' THEN
    RAISE EXCEPTION 'la dégustation lue est fausse : %', v_lu;
  END IF;
  IF v_lu::text LIKE '%secret%' OR v_lu::text LIKE '%Chez Paul%' OR (v_lu->0) ? 'co_tasters' OR (v_lu->0) ? 'tasting_notes' THEN
    RAISE EXCEPTION 'FAILLE : des données personnelles de Caro sont parties : %', v_lu;
  END IF;

  -- Un inconnu, une personne bloquée (même « amie »), soi-même : rien.
  PERFORM public.essai_session(v_flav); SET LOCAL ROLE authenticated;
  v_lu := public.vins_goutes_d_un_ami(v_inconnu);
  IF v_lu <> '[]'::jsonb THEN RAISE EXCEPTION 'FAILLE : les vins d''un inconnu sont lisibles : %', v_lu; END IF;
  v_lu := public.vins_goutes_d_un_ami(v_bloque);
  IF v_lu <> '[]'::jsonb THEN RAISE EXCEPTION 'FAILLE : les vins d''une personne qui m''a bloqué sont lisibles : %', v_lu; END IF;
  RESET ROLE;
  PERFORM public.essai_session(v_inconnu); SET LOCAL ROLE authenticated;
  v_lu := public.vins_goutes_d_un_ami(v_caro);
  IF v_lu <> '[]'::jsonb THEN RAISE EXCEPTION 'FAILLE : Inès lit Caro sans être son amie : %', v_lu; END IF;
  RESET ROLE;
  -- Un compte anonyme (un invité de passage) : rien, même avec l'identifiant d'un ami.
  PERFORM public.essai_session(v_flav, true); SET LOCAL ROLE authenticated;
  v_lu := public.vins_goutes_d_un_ami(v_caro);
  IF v_lu <> '[]'::jsonb THEN RAISE EXCEPTION 'FAILLE : un compte anonyme lit les vins d''un ami : %', v_lu; END IF;
  RESET ROLE;
  IF has_function_privilege('anon', 'public.vins_goutes_d_un_ami(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAILLE : vins_goutes_d_un_ami ouverte aux anonymes';
  END IF;
  RAISE NOTICE '✓ Vins goûtés d''un ami : à ses amis seulement, sans rien de personnel, rien des 48 dernières heures';
END $$;
