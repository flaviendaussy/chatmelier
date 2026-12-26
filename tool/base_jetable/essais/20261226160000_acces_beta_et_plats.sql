-- Essai de la migration 20261226160000_acces_beta_et_plats.sql sur base jetable.

DO $$
DECLARE
  v_admin UUID := '11111111-1111-4111-8111-111111111111';
  v_user  UUID := '22222222-2222-4222-8222-222222222222';
  v_res   TEXT[];
BEGIN
  -- 1. Tables + RLS + droits stricts (jamais anon, jamais INSERT direct par authenticated)
  IF to_regclass('public.acces_fonctionnalites') IS NULL THEN
    RAISE EXCEPTION 'Table acces_fonctionnalites absente';
  END IF;
  IF to_regclass('public.profils_plats_communautaires') IS NULL THEN
    RAISE EXCEPTION 'Table profils_plats_communautaires absente';
  END IF;
  IF has_table_privilege('anon', 'public.acces_fonctionnalites', 'SELECT') THEN
    RAISE EXCEPTION 'anon ne doit pas lire acces_fonctionnalites';
  END IF;
  IF has_table_privilege('authenticated', 'public.acces_fonctionnalites', 'INSERT') THEN
    RAISE EXCEPTION 'authenticated ne doit pas insérer directement dans acces_fonctionnalites';
  END IF;
  IF has_table_privilege('anon', 'public.profils_plats_communautaires', 'SELECT') THEN
    RAISE EXCEPTION 'anon ne doit pas lire profils_plats_communautaires';
  END IF;
  IF has_table_privilege('authenticated', 'public.profils_plats_communautaires', 'INSERT') THEN
    RAISE EXCEPTION 'authenticated ne doit pas insérer dans profils_plats_communautaires';
  END IF;

  -- 2. Préparation de 2 utilisateurs de test (admin + testeur)
  INSERT INTO auth.users (id, email)
  VALUES (v_admin, 'admin_beta_test@example.com'), (v_user, 'user_beta_test@example.com')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.profiles (id, is_admin)
  VALUES (v_admin, true), (v_user, false)
  ON CONFLICT (id) DO UPDATE SET is_admin = excluded.is_admin;

  -- 3. Un non-admin est refusé
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  BEGIN
    PERFORM public.admin_definir_fonctionnalite(v_user, 'scan_rayon', true);
    RAISE EXCEPTION 'Un non-admin ne doit pas pouvoir s''offrir scan_rayon';
  EXCEPTION WHEN OTHERS THEN
    IF position('reserve_admin' IN SQLERRM) = 0 THEN
      RAISE;
    END IF;
  END;

  -- 4. L'admin offre puis retire scan_rayon
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_res := public.admin_definir_fonctionnalite(v_user, 'scan_rayon', true);
  IF NOT ('scan_rayon' = ANY(v_res)) THEN
    RAISE EXCEPTION 'scan_rayon devrait être présent après activation';
  END IF;

  v_res := public.admin_fonctionnalites_personne(v_user);
  IF array_length(v_res, 1) <> 1 OR v_res[1] <> 'scan_rayon' THEN
    RAISE EXCEPTION 'Lecture admin_fonctionnalites_personne inattendue : %', v_res;
  END IF;

  v_res := public.admin_definir_fonctionnalite(v_user, 'scan_rayon', false);
  IF coalesce(array_length(v_res, 1), 0) <> 0 THEN
    RAISE EXCEPTION 'scan_rayon devrait être retiré';
  END IF;

  -- 5. Insertion service_role dans profils_plats_communautaires
  INSERT INTO public.profils_plats_communautaires (cle_plat, libelle_fr, libelle_en, couleurs, cible, raison_fr)
  VALUES (
    'fondue savoyarde',
    'Fondue savoyarde',
    'Savoyard cheese fondue',
    '{"white": 1.0, "sparkling": 0.85, "red": 0.35}'::jsonb,
    '{"acidity": 8.5, "minerality": 7.5, "body": 5.0, "tannins": 1.0, "oak": 2.0}'::jsonb,
    'Un blanc vif et minéral tranche le gras du fromage fondu.'
  )
  ON CONFLICT (cle_plat) DO NOTHING;

  DELETE FROM public.profils_plats_communautaires WHERE cle_plat = 'fondue savoyarde';
  DELETE FROM public.acces_fonctionnalites WHERE user_id = v_user;
END $$;
