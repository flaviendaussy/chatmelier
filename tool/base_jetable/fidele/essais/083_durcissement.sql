-- La 083 sur le schéma réel de production : les essais communs, puis la suppression complète d'un
-- compte qui partage tout avec d'autres (caves croisées, bouteilles prêtées, notes sur les bouteilles
-- de l'autre, tables, propositions, invitations). Ensuite : plus une ligne du schéma public ne le porte.
\ir ../../essais/083_durcissement.sql

DO $$
DECLARE
  v_f UUID := '00000000-0000-0000-0000-0000000f1083'; v_c UUID := '00000000-0000-0000-0000-0000000c1083';
  v_cf UUID; v_cc UUID; v_vin UUID := gen_random_uuid(); v_bf UUID := gen_random_uuid(); v_bc UUID := gen_random_uuid(); v_bcf UUID := gen_random_uuid(); v_bfc UUID := gen_random_uuid();
  v_table UUID; v_code TEXT; v_n BIGINT; v_total BIGINT := 0; v_txt TEXT := ''; r RECORD;
BEGIN
  INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
    (v_f, 'f1083@x.fr', now(), '{"display_name":"Flavien"}'), (v_c, 'c1083@x.fr', now(), '{"display_name":"Caro"}');
  SELECT id INTO v_cf FROM public.cellars WHERE owner_id = v_f; SELECT id INTO v_cc FROM public.cellars WHERE owner_id = v_c;
  IF v_cf IS NULL OR v_cc IS NULL THEN RAISE EXCEPTION 'chaque compte devait recevoir sa cave'; END IF;
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (v_f, v_c, 'accepted');
  -- Les caves croisées.
  INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES (v_cf, v_c, 'editor'), (v_cc, v_f, 'editor');
  INSERT INTO public.wines (id, name, wine_type, created_by) VALUES (v_vin, 'Bandol', 'red', v_f);
  INSERT INTO public.bottles (id, cellar_id, wine_id, added_by, owner_id) VALUES
    (v_bf, v_cf, v_vin, v_f, v_f),   -- à Flavien, chez lui
    (v_bcf, v_cf, v_vin, v_c, v_c),  -- à Caro, chez Flavien
    (v_bc, v_cc, v_vin, v_f, v_c),   -- à Caro, chez elle, rangée par Flavien
    (v_bfc, v_cc, v_vin, v_f, v_f);  -- à Flavien, chez Caro
  INSERT INTO public.bottle_photos (bottle_id, wine_id, storage_path) VALUES (v_bf, v_vin, 'x/1.jpg'), (v_bfc, v_vin, 'x/2.jpg');
  INSERT INTO public.cellar_furniture (cellar_id, name) VALUES (v_cf, 'Meuble');
  -- Caro a bu et noté la bouteille de Flavien (le 23503 d'avant) ; Flavien, celle de Caro.
  INSERT INTO public.tasting_log (bottle_id, wine_id, user_id, cellar_id, rating, bottle_owner_id, bottle_owner_name) VALUES
    (v_bf, v_vin, v_c, v_cf, 8, v_f, 'Flavien'), (v_bcf, v_vin, v_c, v_cf, 7, v_c, 'Caro'), (v_bfc, v_vin, v_c, v_cc, 6, v_f, 'Flavien'),
    (v_bc, v_vin, v_f, v_cc, 9, v_c, 'Caro'), (v_bf, v_vin, v_f, v_cf, 9, v_f, 'Moi');
  INSERT INTO public.chat_messages (user_id, role, content, cellar_id) VALUES (v_f, 'user', 'bonjour', v_cf), (v_f, 'user', 'sans cave', NULL), (v_c, 'user', 'chez Flavien', v_cf);
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_user_id) VALUES (v_cc, v_c, v_f);
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_email) VALUES (v_cf, v_f, 'x@y.fr');
  INSERT INTO public.cellar_access_requests (cellar_id, owner_id, requester_id) VALUES (v_cc, v_c, v_f), (v_cf, v_f, v_c);
  INSERT INTO public.user_notifications (user_id, actor_id, type, title, body) VALUES (v_c, v_f, 'x', 'x', 'x'), (v_f, v_c, 'x', 'x', 'x');
  INSERT INTO public.degustations_proposees (auteur_id, pour_id, vin) VALUES (v_f, v_c, '{"nom":"Bandol"}'), (v_c, v_f, '{"nom":"Morgon"}');
  INSERT INTO public.palais_utilisateur (user_id, corrections) VALUES (v_f, '{"tanin":"plus"}');
  INSERT INTO public.vins_favoris (user_id, cle) VALUES (v_f, 'w:1');
  INSERT INTO public.appareils_push (jeton, user_id, plateforme) VALUES ('jeton-1083-0123456789abcdef', v_f, 'ios');
  INSERT INTO public.tentatives_de_reprise (user_id) VALUES (v_f);
  INSERT INTO public.codes_de_reprise (user_id, empreinte, expire_le) VALUES (v_f, '\x01', now() + INTERVAL '1 day');
  INSERT INTO public.bar_pantry (user_id) VALUES (v_f);
  INSERT INTO public.blocages (bloqueur, bloque) VALUES (v_f, v_c);
  INSERT INTO public.signalements (auteur, cible, motif) VALUES (v_f, v_c, 'spam'), (v_c, v_f, 'spam');
  INSERT INTO public.app_diagnostic_logs (user_id, tag, level, message) VALUES (v_f, 'E1083', 'info', 'x');
  INSERT INTO public.table_sessions (code, host_user_id, menu) VALUES ('ABCDEF', v_c, '{}') RETURNING id INTO v_table;
  INSERT INTO public.table_session_guests (session_id, user_id, guest_name, profile) VALUES (v_table, v_f, 'Flavien', '{"tanin":7}'), (v_table, v_c, 'Caro', '{}');
  INSERT INTO public.table_sessions (code, host_user_id, menu) VALUES ('ABCDEG', v_f, '{}');

  -- Le geste de l'app : `delete_user_account()`, avec ses propres droits.
  PERFORM public.essai_session(v_f); SET LOCAL ROLE authenticated; PERFORM public.delete_user_account(); RESET ROLE;

  IF EXISTS (SELECT 1 FROM auth.users WHERE id = v_f) THEN RAISE EXCEPTION 'le compte existe encore'; END IF;
  -- Dans TOUT le schéma public, aucune colonne uuid ne porte encore son identifiant.
  FOR r IN SELECT c.relname AS t, a.attname AS col FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped AND a.atttypid = 'uuid'::regtype LOOP
    EXECUTE format('SELECT count(*) FROM public.%I WHERE %I = $1', r.t, r.col) INTO v_n USING v_f;
    IF v_n > 0 THEN v_total := v_total + v_n; v_txt := v_txt || format(' %s.%s (%s)', r.t, r.col, v_n); END IF;
  END LOOP;
  IF v_total > 0 THEN RAISE EXCEPTION 'après la suppression, il reste % ligne(s) :%', v_total, v_txt; END IF;

  -- Ce que Caro avait écrit reste à Caro, détaché de ce qui a disparu.
  SELECT count(*) INTO v_n FROM public.tasting_log WHERE user_id = v_c; IF v_n IS DISTINCT FROM 3 THEN RAISE EXCEPTION 'les trois notes de Caro devaient rester (%)', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.tasting_log WHERE user_id = v_c AND bottle_id IS NULL AND cellar_id IS NULL AND bottle_owner_id IS NULL; IF v_n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'la note sur la bouteille de Flavien devait être détachée (%)', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.bottles WHERE id = v_bc AND added_by = v_c; IF v_n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'la bouteille de Caro, rangée par Flavien, devait rester à Caro'; END IF;
  SELECT count(*) INTO v_n FROM public.cellars WHERE id = v_cc; IF v_n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'la cave de Caro devait rester'; END IF;
  SELECT count(*) INTO v_n FROM public.table_session_guests WHERE session_id = v_table; IF v_n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'la place de Flavien à la table de Caro devait disparaître, la sienne rester (%)', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.signalements WHERE auteur = v_c AND cible IS NULL; IF v_n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'le signalement de Caro devait rester, sans cible'; END IF;
  RAISE NOTICE '✓ 083 : le compte supprimé ne laisse aucune ligne ; ce que les autres ont écrit reste à eux';
  PERFORM public.essai_session(NULL);
  PERFORM public.purger_donnees_utilisateur(v_c);
  DELETE FROM public.table_sessions WHERE code IN ('ABCDEF', 'ABCDEG');
END $$;
