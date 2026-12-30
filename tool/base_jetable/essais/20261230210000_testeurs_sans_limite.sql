-- Essai de la migration 20261230210000 : `sans_limite` dispense un testeur, et rien d'autre.
DO $$
DECLARE
  v_admin   UUID := '31111111-1111-4111-8111-111111111111';
  v_testeur UUID := '32222222-2222-4222-8222-222222222222';
  v_autre   UUID := '33333333-3333-4333-8333-333333333333';
  v_limite  INT;
  r         JSONB;
BEGIN
  INSERT INTO auth.users (id, email)
  VALUES (v_admin, 'admin_limite@example.com'), (v_testeur, 'testeur_limite@example.com'),
         (v_autre, 'autre_limite@example.com')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.profiles (id, display_name, is_admin)
  VALUES (v_admin, 'Admin', true), (v_testeur, 'Testeur', false), (v_autre, 'Voisin', false)
  ON CONFLICT (id) DO UPDATE SET is_admin = excluded.is_admin;

  -- La base fidèle a le schéma réel mais aucune ligne : la limite par défaut du serveur est alors 30.
  SELECT (valeur -> 'scan_carte' ->> 'compte')::int INTO v_limite FROM public.app_config WHERE cle = 'quotas_ia';
  v_limite := coalesce(v_limite, 30);

  -- 1. Sans l'accès, le testeur est limité comme tout le monde.
  PERFORM public.essai_session(v_testeur);
  FOR i IN 1..v_limite LOOP r := public.consommer_quota_ia('scan_carte'); END LOOP;
  IF NOT (r ->> 'autorise')::boolean THEN RAISE EXCEPTION 'refusé avant la limite : %', r; END IF;
  r := public.consommer_quota_ia('scan_carte');
  IF (r ->> 'autorise')::boolean THEN RAISE EXCEPTION 'devrait être limité sans l''accès : %', r; END IF;

  -- 2. Il ne peut pas se l'offrir.
  BEGIN
    PERFORM public.admin_definir_fonctionnalite(v_testeur, 'sans_limite', true);
    RAISE EXCEPTION 'un testeur s''est offert sans_limite';
  EXCEPTION WHEN OTHERS THEN
    IF position('reserve_admin' IN SQLERRM) = 0 THEN RAISE; END IF;
  END;

  -- 3. Un autre accès ne dispense de rien.
  PERFORM public.essai_session(v_admin);
  PERFORM public.admin_definir_fonctionnalite(v_testeur, 'scan_rayon', true);
  PERFORM public.essai_session(v_testeur);
  r := public.consommer_quota_ia('scan_carte');
  IF (r ->> 'autorise')::boolean THEN RAISE EXCEPTION 'scan_rayon ne doit pas dispenser : %', r; END IF;

  -- 4. L'administrateur l'offre : plus de refus, même limite déjà atteinte, sur toutes les fonctions.
  PERFORM public.essai_session(v_admin);
  PERFORM public.admin_definir_fonctionnalite(v_testeur, 'sans_limite', true);
  PERFORM public.essai_session(v_testeur);
  FOR i IN 1..200 LOOP
    r := public.consommer_quota_ia(CASE WHEN i % 2 = 0 THEN 'scan_carte' ELSE 'scan_rayon_ar' END);
    IF NOT (r ->> 'autorise')::boolean THEN RAISE EXCEPTION 'refusé malgré sans_limite (%) : %', i, r; END IF;
  END LOOP;

  -- 5. Il n'est pas devenu administrateur, et son voisin reste limité.
  IF public.est_admin() THEN RAISE EXCEPTION 'sans_limite ne doit pas rendre administrateur'; END IF;
  PERFORM public.essai_session(v_autre);
  FOR i IN 1..v_limite + 1 LOOP r := public.consommer_quota_ia('scan_carte'); END LOOP;
  IF (r ->> 'autorise')::boolean THEN RAISE EXCEPTION 'le voisin devrait être limité : %', r; END IF;

  -- 6. Retiré : la limite revient.
  PERFORM public.essai_session(v_admin);
  PERFORM public.admin_definir_fonctionnalite(v_testeur, 'sans_limite', false);
  PERFORM public.essai_session(v_testeur);
  r := public.consommer_quota_ia('scan_carte');
  IF (r ->> 'autorise')::boolean THEN RAISE EXCEPTION 'la limite devrait revenir : %', r; END IF;

  DELETE FROM public.quotas_ia WHERE user_id IN (v_testeur, v_autre);
  DELETE FROM public.acces_fonctionnalites WHERE user_id = v_testeur;
END $$;
