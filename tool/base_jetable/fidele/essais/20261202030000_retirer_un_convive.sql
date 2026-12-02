-- Retirer un convive : l'hôte seul, sur sa table ouverte ; la place part pour tout le monde.
DO $$
DECLARE
  v_h UUID := '00000000-0000-0000-0000-0000000a3030'; v_i UUID := '00000000-0000-0000-0000-0000000b3030';
  v_code TEXT := 'RTVWXY'; v_ok BOOLEAN; v_n BIGINT;
BEGIN
  INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
    (v_h, 'h3030@x.fr', now(), '{"display_name":"Hôte"}'), (v_i, 'i3030@x.fr', now(), '{"display_name":"Inès"}');
  INSERT INTO public.table_sessions (code, host_user_id, restaurant_name, menu)
    VALUES (v_code, v_h, 'Chez Paul', '{"wines":[{"id":"1","name":"Morgon"}]}'::jsonb);

  -- L'hôte assoit Marie ; Inès rejoint depuis son téléphone.
  PERFORM public.essai_session(v_h); SET LOCAL ROLE authenticated;
  PERFORM public.join_table_session(v_code, 'Marie', '{}'::jsonb);
  RESET ROLE;
  PERFORM public.essai_session(v_i); SET LOCAL ROLE authenticated;
  PERFORM public.join_table_session(v_code, 'Inès', '{}'::jsonb);
  -- Inès n'est pas l'hôte : elle ne retire personne.
  BEGIN
    PERFORM public.retirer_de_la_table(v_code, 'Marie');
    RAISE EXCEPTION 'FAILLE : une invitée a retiré un convive';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'table_introuvable' THEN RAISE; END IF;
  END;
  RESET ROLE;
  -- Sans session, la fonction n'est même pas appelable.
  IF has_function_privilege('anon', 'public.retirer_de_la_table(text, text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAILLE : retirer_de_la_table ouverte aux anonymes';
  END IF;

  PERFORM public.essai_session(v_h); SET LOCAL ROLE authenticated;
  v_ok := public.retirer_de_la_table(lower(v_code), ' Marie ');
  IF v_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'l''hôte n''a pas pu retirer Marie (%)', v_ok; END IF;
  v_ok := public.retirer_de_la_table(v_code, 'Personne');
  IF v_ok IS DISTINCT FROM false THEN RAISE EXCEPTION 'retirer une place absente devait rendre faux (%)', v_ok; END IF;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.table_session_guests g JOIN public.table_sessions s ON s.id = g.session_id
   WHERE s.code = v_code AND g.guest_name = 'Marie';
  IF v_n IS DISTINCT FROM 0::bigint THEN RAISE EXCEPTION 'Marie est encore à table (%)', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.table_session_guests g JOIN public.table_sessions s ON s.id = g.session_id
   WHERE s.code = v_code AND g.guest_name = 'Inès';
  IF v_n IS DISTINCT FROM 1::bigint THEN RAISE EXCEPTION 'Inès devait rester à table (%)', v_n; END IF;

  -- Une table fermée ne se touche plus.
  UPDATE public.table_sessions SET expires_at = now() - interval '1 minute' WHERE code = v_code;
  PERFORM public.essai_session(v_h); SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public.retirer_de_la_table(v_code, 'Inès');
    RAISE EXCEPTION 'FAILLE : convive retiré d''une table fermée';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'table_introuvable' THEN RAISE; END IF;
  END;
  RESET ROLE;
  RAISE NOTICE '✓ Retirer un convive : l''hôte seul, sur sa table ouverte ; la place part pour tout le monde';
END $$;
