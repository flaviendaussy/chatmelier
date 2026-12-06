-- Cycle 3 (v1.24) sur le socle : envies_vins, prix_communautaire_vin, stockage, bouteille ouverte, recits_des_vins.
DO $$
DECLARE
  u1 uuid := '00000000-0000-0000-0000-00000000c301';
  u2 uuid := '00000000-0000-0000-0000-00000000c302';
  c1 uuid := gen_random_uuid();
  w  uuid := gen_random_uuid();
  ok boolean;
BEGIN
  -- 1. Présence des tables et droits.
  IF to_regclass('public.envies_vins') IS NULL OR to_regclass('public.recits_des_vins') IS NULL THEN
    RAISE EXCEPTION 'Cycle 3 : table envies_vins ou recits_des_vins absente';
  END IF;
  IF has_table_privilege('anon', 'public.envies_vins', 'SELECT')
     OR has_table_privilege('anon', 'public.recits_des_vins', 'SELECT')
     OR has_function_privilege('anon', 'public.prix_communautaire_vin(uuid,text,text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Cycle 3 : accès anon ouvert';
  END IF;
  IF has_table_privilege('authenticated', 'public.recits_des_vins', 'INSERT')
     OR has_table_privilege('authenticated', 'public.recits_des_vins', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.recits_des_vins', 'DELETE') THEN
    RAISE EXCEPTION 'Cycle 3 : recits_des_vins doit rester en lecture seule pour authenticated';
  END IF;

  INSERT INTO auth.users (id) VALUES (u1), (u2) ON CONFLICT DO NOTHING;
  INSERT INTO public.profiles (id, display_name) VALUES (u1, 'A'), (u2, 'B') ON CONFLICT DO NOTHING;
  INSERT INTO public.cellars (id, name, owner_id, storage_condition, storage_temp_c)
  VALUES (c1, 'Cave Appart', u1, 'apartment', 20.5);
  INSERT INTO public.wines (id, name, wine_type) VALUES (w, 'Côte-Rôtie', 'red');

  -- 2. CHECKs stockage et bouteille ouverte.
  ok := false;
  BEGIN
    INSERT INTO public.cellars (name, owner_id, storage_condition) VALUES ('Bad', u1, 'garage');
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 : storage_condition invalide acceptée'; END IF;

  INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id, quantity, opened_at, preservation_mode)
  VALUES (c1, w, u1, u1, 1, now(), 'coravin');

  ok := false;
  BEGIN
    INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id, quantity, preservation_mode)
    VALUES (c1, w, u1, u1, 1, 'inconnu');
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 : preservation_mode invalide accepté'; END IF;

  -- 3. prix_communautaire_vin : signature 4 arguments & droits (calcul complet IQR >= 5 testé sur base fidèle).
  IF to_regprocedure('public.prix_communautaire_vin(uuid,text,text,integer)') IS NULL THEN
    RAISE EXCEPTION 'Cycle 3 : fonction prix_communautaire_vin(uuid,text,text,integer) absente';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.prix_communautaire_vin(uuid,text,text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Cycle 3 : prix_communautaire_vin doit être exécutable par authenticated';
  END IF;

  -- 4. envies_vins : insertion valide et rejet sans wine_id ni nom_libre.
  INSERT INTO public.envies_vins (user_id, nom_libre, producteur, millesime, source, prix_cible)
  VALUES (u1, 'Meursault Les Narvaux', 'Domaine Vincent Girardin', 2021, 'resto', 55.00);

  ok := false;
  BEGIN
    INSERT INTO public.envies_vins (user_id, nom_libre) VALUES (u1, '   ');
  EXCEPTION WHEN check_violation THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'Cycle 3 : envie sans vin ni nom acceptée'; END IF;

  -- 5. recits_des_vins : insertion cache partagé par clé canonique.
  INSERT INTO public.recits_des_vins (cle, langue, titre, terroir, histoire, verre, sources)
  VALUES ('guigal|cote rotie|2019', 'fr', 'Côte-Rôtie', 'Schistes', 'Syrah historique', 'Poivre et violette', '[{"titre":"RVF","url":"https://larvf.com"}]'::jsonb);

  RAISE NOTICE '✓ Cycle 3 (socle) : envies_vins, prix_communautaire_vin droits, stockage, ouverte, recits_des_vins conformes';
END $$;
