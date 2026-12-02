-- 20261202020000 : on voit ceux qu'on a bloqués, par leur nom ; jamais qui nous a bloqués.
DO $$
DECLARE a UUID := gen_random_uuid(); b UUID := gen_random_uuid(); c UUID := gen_random_uuid(); n INTEGER; v_nom TEXT;
BEGIN
  INSERT INTO auth.users (id, email) VALUES (a, 'a84@x.fr'), (b, 'b84@x.fr'), (c, 'c84@x.fr');
  INSERT INTO profiles (id, display_name) VALUES (a, 'Alice'), (b, 'Bob'), (c, 'Chloé')
    ON CONFLICT (id) DO UPDATE SET display_name = EXCLUDED.display_name;
  INSERT INTO blocages (bloqueur, bloque) VALUES (a, b), (c, a);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  SELECT count(*), max(nom) INTO n, v_nom FROM mes_blocages();
  IF n IS DISTINCT FROM 1 OR v_nom IS DISTINCT FROM 'Bob' THEN RAISE EXCEPTION 'personnes bloquées : % ligne(s), « % »', n, v_nom; END IF;
  RAISE NOTICE '✓ personnes bloquées : seulement ses propres blocages, par leur nom';
END $$;
DO $$
BEGIN
  IF has_function_privilege('anon', 'public.mes_blocages()', 'EXECUTE') THEN RAISE EXCEPTION 'personnes bloquées : ouverte sans session'; END IF;
  RAISE NOTICE '✓ personnes bloquées : fermée sans session';
END $$;
