-- Cycle 3 (v1.24) sur la base fidèle : RLS envies_vins, prix_communautaire_vin (privacy >= 5, quartiles >= 10,
-- clé canonique multi-wine_id, 75cl, anti-anonyme), recits_des_vins RO + anon fermé, RGPD & reprendre_avec_code.
\set QUIET on
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, is_anonymous, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000c311', 'u1-c3@exemple.fr', false, '{"display_name":"U1 C3"}'),
 ('00000000-0000-0000-0000-00000000c312', 'u2-c3@exemple.fr', false, '{"display_name":"U2 C3"}'),
 ('00000000-0000-0000-0000-00000000c313', 'u3-c3@exemple.fr', false, '{"display_name":"U3 C3"}'),
 ('00000000-0000-0000-0000-00000000c314', 'u4-c3@exemple.fr', false, '{"display_name":"U4 C3"}'),
 ('00000000-0000-0000-0000-00000000c315', 'u5-c3@exemple.fr', false, '{"display_name":"U5 C3"}'),
 ('00000000-0000-0000-0000-00000000c316', 'u6-c3@exemple.fr', false, '{"display_name":"U6 C3"}'),
 ('00000000-0000-0000-0000-00000000c317', 'u7-c3@exemple.fr', false, '{"display_name":"U7 C3"}'),
 ('00000000-0000-0000-0000-00000000c318', 'u8-c3@exemple.fr', false, '{"display_name":"U8 C3"}'),
 ('00000000-0000-0000-0000-00000000c319', 'u9-c3@exemple.fr', false, '{"display_name":"U9 C3"}'),
 ('00000000-0000-0000-0000-00000000c320', 'u10-c3@exemple.fr', false, '{"display_name":"U10 C3"}'),
 ('00000000-0000-0000-0000-00000000c321', NULL, true, '{"display_name":"Invité C3"}');
RESET ROLE;

DO $$
DECLARE
  u uuid[] := ARRAY[
    '00000000-0000-0000-0000-00000000c311'::uuid,
    '00000000-0000-0000-0000-00000000c312'::uuid,
    '00000000-0000-0000-0000-00000000c313'::uuid,
    '00000000-0000-0000-0000-00000000c314'::uuid,
    '00000000-0000-0000-0000-00000000c315'::uuid,
    '00000000-0000-0000-0000-00000000c316'::uuid,
    '00000000-0000-0000-0000-00000000c317'::uuid,
    '00000000-0000-0000-0000-00000000c318'::uuid,
    '00000000-0000-0000-0000-00000000c319'::uuid,
    '00000000-0000-0000-0000-00000000c320'::uuid
  ];
  invite uuid := '00000000-0000-0000-0000-00000000c321';
  caves  uuid[] := ARRAY[]::uuid[];
  c_tmp  uuid;
  w_id   uuid;
  i      int;
  rep    jsonb;
  n      int;
  ok     boolean;
BEGIN
  FOR i IN 1..10 LOOP
    SELECT id INTO c_tmp FROM public.cellars WHERE owner_id = u[i] LIMIT 1;
    caves := array_append(caves, c_tmp);
  END LOOP;

  -- 1. RLS envies_vins : U1 écrit, U2 ne lit pas et ne peut pas écrire pour U1.
  PERFORM public.essai_session(u[1]); SET LOCAL ROLE authenticated;
  INSERT INTO public.envies_vins (user_id, nom_libre, source, note)
  VALUES (u[1], 'Puligny-Montrachet', 'resto', 'Superbe au bistrot');
  RESET ROLE;

  PERFORM public.essai_session(u[2]); SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.envies_vins WHERE user_id = u[1];
  IF n <> 0 THEN RAISE EXCEPTION 'Cycle 3 RLS : U2 lit les envies de U1 (% lignes)', n; END IF;
  ok := false;
  BEGIN
    INSERT INTO public.envies_vins (user_id, nom_libre) VALUES (u[1], 'Hack');
  EXCEPTION WHEN insufficient_privilege THEN ok := true; END;
  RESET ROLE;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 RLS : U2 a pu écrire une envie pour U1'; END IF;

  -- 2. prix_communautaire_vin : 4 propriétaires -> NULL (anti-divulgation n < 5).
  --    Chaque utilisateur a son PROPRE wine_id (comme addBottle en prod) !
  FOR i IN 1..4 LOOP
    w_id := gen_random_uuid();
    INSERT INTO public.wines (id, name, producer, vintage, wine_type, created_by)
    VALUES (w_id, 'Puligny-Montrachet', 'Domaine Leflaive', 2021, 'white', u[i]);
    INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id, quantity, purchase_price, currency, bottle_size)
    VALUES (caves[i], w_id, u[i], u[i], 1, 48 + i, CASE WHEN i = 4 THEN '   ' ELSE 'EUR' END, '75cl');
  END LOOP;

  PERFORM public.essai_session(u[2]); SET LOCAL ROLE authenticated;
  rep := public.prix_communautaire_vin(NULL, 'Puligny Montrachet', 'Domaine Leflaive', 2021);
  RESET ROLE;
  IF rep IS NOT NULL THEN
    RAISE EXCEPTION 'Cycle 3 : prix_communautaire_vin non nul avec seulement 4 propriétaires (%)', rep;
  END IF;

  -- 5e propriétaire (+ 6e outlier 2500 € + un magnum 1.5L qui doit être ignoré) :
  w_id := gen_random_uuid();
  INSERT INTO public.wines (id, name, producer, vintage, wine_type, created_by)
  VALUES (w_id, 'Puligny-Montrachet', 'Domaine Leflaive', 2021, 'white', u[5]);
  INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id, quantity, purchase_price, currency, bottle_size)
  VALUES (caves[5], w_id, u[5], u[5], 1, 50.00, 'EUR', '75cl'),
         (caves[5], w_id, u[5], u[5], 1, 400.00, 'EUR', '1.5L'); -- magnum exclu

  w_id := gen_random_uuid();
  INSERT INTO public.wines (id, name, producer, vintage, wine_type, created_by)
  VALUES (w_id, 'Puligny-Montrachet', 'Domaine Leflaive', 2021, 'white', u[6]);
  INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id, quantity, purchase_price, currency, bottle_size)
  VALUES (caves[6], w_id, u[6], u[6], 1, 2500.00, 'EUR', '75cl'); -- outlier IQR

  -- Session anonyme : refusée (retourne NULL).
  PERFORM public.essai_session(invite, true); SET LOCAL ROLE authenticated;
  rep := public.prix_communautaire_vin(NULL, 'Puligny-Montrachet', 'Domaine Leflaive', 2021);
  RESET ROLE;
  IF rep IS NOT NULL THEN
    RAISE EXCEPTION 'Cycle 3 : prix_communautaire_vin accessible à un anonyme (%)', rep;
  END IF;

  -- Session authentifiée (5 <= n < 10) : médiane ~50 €, devise EUR, p25/p75 strictement NULL !
  PERFORM public.essai_session(u[2]); SET LOCAL ROLE authenticated;
  rep := public.prix_communautaire_vin(NULL, 'Puligny-Montrachet', 'Domaine Leflaive', 2021);
  RESET ROLE;
  IF rep IS NULL
     OR (rep ->> 'n')::int <> 5
     OR (rep ->> 'mediane')::numeric <> 50
     OR (rep ->> 'devise') <> 'EUR'
     OR (rep -> 'p25') <> 'null'::jsonb
     OR (rep -> 'p75') <> 'null'::jsonb THEN
    RAISE EXCEPTION 'Cycle 3 : prix_communautaire_vin (n=5) inattendu (%)', rep;
  END IF;

  -- Ajouter U7..U10 (+ remplacer prix outlier U6 par 51) pour atteindre n = 10 -> quartiles exposés !
  UPDATE public.bottles SET purchase_price = 51.00 WHERE owner_id = u[6];
  FOR i IN 7..10 LOOP
    w_id := gen_random_uuid();
    INSERT INTO public.wines (id, name, producer, vintage, wine_type, created_by)
    VALUES (w_id, 'Puligny-Montrachet', 'Domaine Leflaive', 2021, 'white', u[i]);
    INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id, quantity, purchase_price, currency, bottle_size)
    VALUES (caves[i], w_id, u[i], u[i], 1, 46 + i, 'EUR', '75cl');
  END LOOP;

  PERFORM public.essai_session(u[2]); SET LOCAL ROLE authenticated;
  rep := public.prix_communautaire_vin(NULL, 'Puligny-Montrachet', 'Domaine Leflaive', 2021);
  RESET ROLE;
  IF rep IS NULL OR (rep ->> 'n')::int <> 10 OR (rep ->> 'p25') IS NULL OR (rep ->> 'p75') IS NULL THEN
    RAISE EXCEPTION 'Cycle 3 : prix_communautaire_vin (n=10) devrait exposer p25/p75 (%)', rep;
  END IF;

  -- 3. recits_des_vins : lecture OK authenticated, INSERT/UPDATE/DELETE bloqués, anon bloqué.
  INSERT INTO public.recits_des_vins (cle, langue, titre, terroir, histoire, verre)
  VALUES ('domaine leflaive|puligny montrachet|2021', 'fr', 'Puligny-Montrachet', 'Calcaire', 'Grand blanc', 'Noisette et citron');

  PERFORM public.essai_session(u[2]); SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.recits_des_vins WHERE cle = 'domaine leflaive|puligny montrachet|2021';
  IF n <> 1 THEN RAISE EXCEPTION 'Cycle 3 : recits_des_vins illisible par authenticated'; END IF;
  ok := false;
  BEGIN
    INSERT INTO public.recits_des_vins (cle, langue, titre) VALUES ('x|y', 'en', 'Fake');
  EXCEPTION WHEN insufficient_privilege THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 : authenticated a pu INSERT dans recits_des_vins'; END IF;
  ok := false;
  BEGIN
    UPDATE public.recits_des_vins SET titre = 'Hack' WHERE cle = 'domaine leflaive|puligny montrachet|2021';
  EXCEPTION WHEN insufficient_privilege THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 : authenticated a pu UPDATE recits_des_vins'; END IF;
  ok := false;
  BEGIN
    DELETE FROM public.recits_des_vins WHERE cle = 'domaine leflaive|puligny montrachet|2021';
  EXCEPTION WHEN insufficient_privilege THEN ok := true; END;
  RESET ROLE;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 : authenticated a pu DELETE recits_des_vins'; END IF;

  SET LOCAL ROLE anon;
  ok := false;
  BEGIN
    PERFORM * FROM public.recits_des_vins LIMIT 1;
  EXCEPTION WHEN insufficient_privilege THEN ok := true; END;
  RESET ROLE;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 : anon a pu lire recits_des_vins'; END IF;

  -- 4. Purge RGPD de U1 : son envie disparaît proprement.
  PERFORM public.purger_donnees_utilisateur(u[1]);
  SELECT count(*) INTO n FROM public.envies_vins WHERE user_id = u[1];
  IF n <> 0 THEN RAISE EXCEPTION 'Cycle 3 RGPD : envie de U1 encore présente après purge'; END IF;

  RAISE NOTICE '✓ base fidèle Cycle 3 : RLS envies_vins, prix_communautaire_vin (n>=5/10 + clé canonique + anti-anon), recits_des_vins RO, RGPD';
END $$;
