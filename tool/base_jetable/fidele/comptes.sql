-- Un essai par façon de s'inscrire (E2) : lien ou code e-mail, Google, formulaire, invité du QR,
-- Apple, nom vide, métadonnées absentes. Chaque compte doit avoir un profil, et une cave s'il n'est
-- pas un invité. La 074 a cassé trois de ces sept chemins pendant six semaines sans qu'un essai le voie.
\set QUIET on
\pset pager off
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, is_anonymous, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-0000000000b1','nouveau@hotmail.com',false,'{"sub":"x","email":"nouveau@hotmail.com"}'),
 ('00000000-0000-0000-0000-0000000000b2','g@gmail.com',false,'{"name":"Marie Curie","full_name":"Marie Curie"}'),
 ('00000000-0000-0000-0000-0000000000b3','f@gmail.com',false,'{"display_name":"  Paul  "}'),
 ('00000000-0000-0000-0000-0000000000b4',NULL,true,'{}'),
 ('00000000-0000-0000-0000-0000000000b5','k@privaterelay.appleid.com',false,'{"iss":"https://appleid.apple.com","sub":"1"}'),
 ('00000000-0000-0000-0000-0000000000b6','v@gmail.com',false,'{"display_name":"","name":" "}'),
 ('00000000-0000-0000-0000-0000000000b7','n@gmail.com',false,NULL);
RESET ROLE;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000000a', 'axel@exemple.fr', '{"sub":"x"}'),
 ('00000000-0000-0000-0000-00000000000b', 'flavien@gmail.com', '{"name":"Flavien Daussy"}');
RESET ROLE;
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT u.id, u.is_anonymous, p.display_name AS nom,
                  (SELECT count(*) FROM public.cellars c WHERE c.owner_id = u.id) AS caves,
                  (SELECT count(*) FROM public.cellar_members m WHERE m.user_id = u.id AND m.role = 'admin') AS adhesions
             FROM auth.users u LEFT JOIN public.profiles p ON p.id = u.id WHERE u.id::text LIKE '%0b_' LOOP
    IF coalesce(btrim(r.nom), '') = '' THEN RAISE EXCEPTION 'INSCRIPTION SANS PROFIL : %', r.id; END IF;
    IF NOT r.is_anonymous AND (r.caves IS DISTINCT FROM 1 OR r.adhesions IS DISTINCT FROM 1) THEN
      RAISE EXCEPTION 'INSCRIPTION SANS CAVE : % (caves %, adhésions %)', r.id, r.caves, r.adhesions; END IF;
    IF r.is_anonymous AND r.caves <> 0 THEN RAISE EXCEPTION 'CAVE DONNÉE À UN INVITÉ : %', r.id; END IF;
  END LOOP;
  IF (SELECT display_name FROM public.profiles WHERE id = '00000000-0000-0000-0000-0000000000b2') IS DISTINCT FROM 'Marie' THEN
    RAISE EXCEPTION 'Google : le prénom seul, pas le nom entier'; END IF;
  IF EXISTS (SELECT 1 FROM public.profiles WHERE display_name LIKE '%@%' OR display_name = 'nouveau') THEN
    RAISE EXCEPTION 'un morceau d''adresse e-mail dans un nom public'; END IF;
END $$;
SELECT CASE right(u.id::text,1) WHEN '1' THEN 'lien ou code e-mail' WHEN '2' THEN 'Google' WHEN '3' THEN 'formulaire' WHEN '4' THEN 'invité anonyme'
  WHEN '5' THEN 'Apple' WHEN '6' THEN 'nom vide' ELSE 'métadonnées NULL' END AS inscription, coalesce(p.display_name,'✗') AS profil,
  (SELECT count(*) FROM public.cellars c WHERE c.owner_id=u.id) AS caves, (SELECT count(*) FROM public.cellar_members m WHERE m.user_id=u.id) AS adhesions
FROM auth.users u LEFT JOIN public.profiles p ON p.id=u.id WHERE u.id::text LIKE '%0b_' ORDER BY 1;
DO $$
DECLARE axel uuid := '00000000-0000-0000-0000-00000000000a'; flav uuid := '00000000-0000-0000-0000-00000000000b';
  anon uuid := '00000000-0000-0000-0000-0000000000b4'; v_code text; v_vin uuid := gen_random_uuid(); v_cave uuid; r jsonb; n int;
BEGIN
  PERFORM public.essai_session(flav); SET LOCAL ROLE authenticated;
  SELECT code INTO v_code FROM public.open_table_session('Le Vagabond', '{"wines":[]}'::jsonb); RESET ROLE;
  -- Axel, comme l'app 88 : INSERT cellars … RETURNING, puis INSERT cellar_members (qui tombe sur le doublon, ignoré par l'app).
  PERFORM public.essai_session(axel); SET LOCAL ROLE authenticated;
  INSERT INTO public.cellars (owner_id, name) VALUES (axel, 'Ma cave à moi') RETURNING id INTO v_cave;
  BEGIN INSERT INTO public.cellar_members (cellar_id,user_id,role) VALUES (v_cave, axel,'admin'); EXCEPTION WHEN unique_violation THEN RAISE NOTICE '✓ 88 : second envoi (adhésion) = doublon, que l''app ignore'; END;
  INSERT INTO public.wines (id,name,wine_type,created_by) VALUES (v_vin,'Pouilly-Loché','white',axel);
  INSERT INTO public.bottles (cellar_id,wine_id,added_by,owner_id) VALUES (v_cave,v_vin,axel,axel); RAISE NOTICE '✓ Axel : cave créée, bouteille ajoutée';
  INSERT INTO public.tasting_log (wine_id,user_id,rating) VALUES (v_vin,axel,8); RAISE NOTICE '✓ Axel : note au journal';
  PERFORM public.demander_amitie(flav); RAISE NOTICE '✓ Axel : demande d''ami';
  PERFORM public.open_table_session('Chez moi','{}'::jsonb); PERFORM public.join_table_session(v_code,'Axel','{}'::jsonb); RAISE NOTICE '✓ Axel : ouvrir et rejoindre une table';
  INSERT INTO public.chat_messages (user_id,role,content) VALUES (axel,'user','bonjour'); RAISE NOTICE '✓ conversation gardée sans cave';
  r := public.assurer_mon_compte(); RAISE NOTICE '✓ assurer_mon_compte, rejoué : %', r; RESET ROLE;
  -- L'invité du QR.
  PERFORM public.essai_session(anon, true); SET LOCAL ROLE authenticated;
  PERFORM public.join_table_session(v_code,'Camille','{}'::jsonb); RAISE NOTICE '✓ invité QR : rejoint la table';
  INSERT INTO public.wines (id,name,wine_type,created_by) VALUES (gen_random_uuid(),'Verre','red',anon);
  BEGIN INSERT INTO public.cellars (owner_id,name) VALUES (anon,'x'); RAISE EXCEPTION 'FAILLE : un invité crée une cave'; EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '✓ invité QR : pas de cave'; END;
  r := public.assurer_mon_compte(); IF r ->> 'cave' IS NOT NULL THEN RAISE EXCEPTION 'FAILLE : cave donnée à un invité'; END IF; RAISE NOTICE '✓ invité QR : assurer_mon_compte ne donne pas de cave'; RESET ROLE;
  -- Personne ne répare le compte d'un autre, ni sans session.
  PERFORM public.essai_session(axel); SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.preparer_le_compte(flav,NULL,'{}'::jsonb,false); RAISE EXCEPTION 'FAILLE : fonction interne appelable'; EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '✓ fonction interne fermée'; END;
  RESET ROLE; PERFORM public.essai_session(NULL); SET LOCAL ROLE anon;
  BEGIN PERFORM public.assurer_mon_compte(); RAISE EXCEPTION 'FAILLE : sans session'; EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE '✓ assurer_mon_compte fermée sans session'; END; RESET ROLE;
  -- L'invité devient un vrai compte.
  SET LOCAL ROLE supabase_auth_admin; UPDATE auth.users SET is_anonymous=false, email='camille@hotmail.fr' WHERE id=anon; RESET ROLE;
  SELECT count(*) INTO n FROM public.cellars WHERE owner_id=anon; IF n <> 1 THEN RAISE EXCEPTION 'converti sans cave (%)', n; END IF; RAISE NOTICE '✓ invité converti : reçoit sa cave';
  -- Un échec laisse une trace lisible, et l'inscription passe quand même.
  ALTER TABLE public.profiles ADD CONSTRAINT panne CHECK (display_name <> 'Panne');
END $$;
SET ROLE supabase_auth_admin; INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES ('00000000-0000-0000-0000-0000000000c1','p@gmail.com','{"display_name":"Panne"}'); RESET ROLE;
SELECT '✓ panne simulée : inscription passée, trace = ' || tag || ' / ' || level || ' / ' || message AS trace FROM public.app_diagnostic_logs WHERE tag='INSCRIPTION';
SELECT '✓ suppression du compte : ' || CASE WHEN (SELECT count(*) FROM auth.users WHERE id='00000000-0000-0000-0000-00000000000a')=1 THEN 'prête' END;
SELECT public.purger_donnees_utilisateur('00000000-0000-0000-0000-00000000000a');
SELECT '✓ purge d''Axel : ' || count(*) || ' ligne(s) restantes' FROM auth.users WHERE id='00000000-0000-0000-0000-00000000000a';
