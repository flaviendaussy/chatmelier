-- Essais de la migration 081 : signaler et bloquer (règle 1.2 de l'App Store, 29/10).
-- Personas dédiés (suffixe 081). La base jetable se comporte comme Supabase après le
-- 30/10 : les tables de 081 n'ont que les droits que 081 leur donne.

DO $$
DECLARE
  v_flavien UUID := '00000000-0000-0000-0000-0000000f0081';
  v_arthur  UUID := '00000000-0000-0000-0000-0000000a0081';
  v_camille UUID := '00000000-0000-0000-0000-0000000c0081';  -- venue sans compte
  v_res     JSONB;
  v_n       INT;
BEGIN
  INSERT INTO auth.users (id) VALUES (v_flavien), (v_arthur) ON CONFLICT DO NOTHING;
  INSERT INTO auth.users (id, is_anonymous) VALUES (v_camille, true) ON CONFLICT DO NOTHING;
  INSERT INTO public.profiles (id, display_name) VALUES
    (v_flavien, 'Flavien'), (v_arthur, 'Arthur'), (v_camille, 'Camille')
    ON CONFLICT DO NOTHING;

  -- (a) Arthur demande Flavien en ami : la demande et sa notification existent.
  PERFORM public.essai_session(v_arthur);
  SET LOCAL ROLE authenticated;
  v_res := public.demander_amitie(v_flavien);
  RESET ROLE;
  IF NOT (v_res ? 'friendship_id') THEN RAISE EXCEPTION 'la demande d''Arthur n''est pas partie : %', v_res; END IF;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE user_id = v_flavien AND actor_id = v_arthur;
  IF v_n <> 1 THEN RAISE EXCEPTION 'notification de la demande attendue, % trouvée(s)', v_n; END IF;

  -- (b) Flavien bloque Arthur : la demande et la notification disparaissent.
  PERFORM public.essai_session(v_flavien);
  SET LOCAL ROLE authenticated;
  PERFORM public.bloquer(v_arthur);
  PERFORM public.bloquer(v_arthur);  -- deux fois : sans erreur
  SELECT count(*) INTO v_n FROM public.blocages WHERE bloqueur = v_flavien;
  IF v_n <> 1 THEN RAISE EXCEPTION 'Flavien devrait voir son blocage (%)', v_n; END IF;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.friendships
   WHERE (user_id = v_arthur AND friend_id = v_flavien) OR (user_id = v_flavien AND friend_id = v_arthur);
  IF v_n <> 0 THEN RAISE EXCEPTION 'l''amitié devait disparaître avec le blocage'; END IF;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE user_id = v_flavien AND actor_id = v_arthur;
  IF v_n <> 0 THEN RAISE EXCEPTION 'les notifications d''Arthur devaient quitter la boîte de Flavien'; END IF;

  -- (c) Arthur ne voit pas qu'il est bloqué, et ses demandes ne passent plus, sans le lui dire.
  PERFORM public.essai_session(v_arthur);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_n FROM public.blocages;
  IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : Arthur voit qui l''a bloqué'; END IF;
  v_res := public.demander_amitie(v_flavien);
  IF (v_res ->> 'deja')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'réponse inattendue : %', v_res; END IF;
  BEGIN
    INSERT INTO public.blocages (bloqueur, bloque) VALUES (v_flavien, v_arthur);
    RAISE EXCEPTION 'FAILLE : écrire un blocage au nom d''un autre';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.friendships WHERE user_id = v_arthur AND friend_id = v_flavien;
  IF v_n <> 0 THEN RAISE EXCEPTION 'une demande est passée malgré le blocage'; END IF;

  -- (d) Dans l'autre sens non plus.
  PERFORM public.essai_session(v_flavien);
  SET LOCAL ROLE authenticated;
  PERFORM public.demander_amitie(v_arthur);
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.friendships WHERE user_id = v_flavien AND friend_id = v_arthur;
  IF v_n <> 0 THEN RAISE EXCEPTION 'la demande de celui qui bloque est passée'; END IF;

  -- (e) Se bloquer soi-même : refusé.
  PERFORM public.essai_session(v_flavien);
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public.bloquer(v_flavien);
    RAISE EXCEPTION 'se bloquer soi-même devait échouer';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'destinataire_invalide' THEN RAISE; END IF;
  END;

  -- (f) Flavien signale Arthur ; il ne relit pas les signalements depuis l'app.
  INSERT INTO public.signalements (cible, motif, detail) VALUES (v_arthur, 'harcelement', 'Des messages insistants');
  BEGIN
    INSERT INTO public.signalements (auteur, cible, motif) VALUES (v_arthur, v_flavien, 'spam');
    RAISE EXCEPTION 'FAILLE : signaler au nom d''un autre';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.signalements (cible, motif) VALUES (v_arthur, 'pas_un_motif');
    RAISE EXCEPTION 'un motif inconnu devait être refusé';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    PERFORM count(*) FROM public.signalements;
    RAISE EXCEPTION 'FAILLE : relire les signalements depuis l''app';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.signalements WHERE auteur = v_flavien AND cible = v_arthur AND motif = 'harcelement';
  IF v_n <> 1 THEN RAISE EXCEPTION 'le signalement de Flavien manque (%)', v_n; END IF;

  -- (g) Venue sans compte : pas de signalement (rien qui permette d'y répondre).
  PERFORM public.essai_session(v_camille, true);
  SET LOCAL ROLE authenticated;
  BEGIN
    INSERT INTO public.signalements (cible, motif) VALUES (v_arthur, 'spam');
    RAISE EXCEPTION 'FAILLE : un compte anonyme a signalé';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;

  -- (h) Flavien lève le blocage : Arthur peut de nouveau demander.
  PERFORM public.essai_session(v_flavien);
  SET LOCAL ROLE authenticated;
  DELETE FROM public.blocages WHERE bloque = v_arthur;
  RESET ROLE;
  PERFORM public.essai_session(v_arthur);
  SET LOCAL ROLE authenticated;
  v_res := public.demander_amitie(v_flavien);
  RESET ROLE;
  IF NOT (v_res ? 'friendship_id') THEN RAISE EXCEPTION 'après le déblocage, la demande devait passer : %', v_res; END IF;

  -- (i) Un compte supprimé emporte ses blocages et ses signalements ; signalé, il laisse
  --     le signalement, sans cible.
  PERFORM public.essai_session(v_flavien);
  SET LOCAL ROLE authenticated;
  PERFORM public.bloquer(v_arthur);
  RESET ROLE;
  DELETE FROM auth.users WHERE id = v_arthur;
  SELECT count(*) INTO v_n FROM public.blocages WHERE bloque = v_arthur;
  IF v_n <> 0 THEN RAISE EXCEPTION 'le blocage d''un compte supprimé devait disparaître'; END IF;
  SELECT count(*) INTO v_n FROM public.signalements WHERE auteur = v_flavien AND cible IS NULL;
  IF v_n <> 1 THEN RAISE EXCEPTION 'le signalement devait rester, sans cible (%)', v_n; END IF;
  DELETE FROM auth.users WHERE id = v_flavien;
  SELECT count(*) INTO v_n FROM public.signalements WHERE auteur = v_flavien;
  IF v_n <> 0 THEN RAISE EXCEPTION 'les signalements d''un compte supprimé devaient disparaître'; END IF;

  RAISE NOTICE '081 : signaler et bloquer tiennent';
END $$;
