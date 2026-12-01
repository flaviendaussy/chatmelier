-- Essais de la migration 082 : toute façon de s'inscrire donne un profil (et une cave à un vrai
-- compte). La 074 avait un essai de ce cas, qui comparait un NULL à 'User' et ne levait donc rien :
-- ici, IS DISTINCT FROM partout.
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

DO $$
DECLARE
  r RECORD; v_nom TEXT; v_caves INT; v_res JSONB; v_n INT;
  v_axel UUID := '00000000-0000-0000-0000-0000000a0082';
BEGIN
  -- La production refuse un profil sans nom : l'essai aussi, même si le socle est plus souple.
  -- (NOT VALID : d'autres essais ont laissé des profils sans nom.)
  ALTER TABLE public.profiles ADD CONSTRAINT essai_nom_obligatoire CHECK (display_name IS NOT NULL) NOT VALID;

  FOR r IN SELECT * FROM (VALUES
      ('00000000-0000-0000-0000-0000000a0082'::uuid, 'axel@exemple.fr', '{"email":"axel@exemple.fr"}'::jsonb, false, 'Amateur de Vin', 1),
      ('00000000-0000-0000-0000-0000000b0082'::uuid, 'f@gmail.com', '{"name":"Flavien Daussy"}'::jsonb, false, 'Flavien', 1),
      ('00000000-0000-0000-0000-0000000c0082'::uuid, 'c@gmail.com', '{"display_name":"  Caro "}'::jsonb, false, 'Caro', 1),
      ('00000000-0000-0000-0000-0000000d0082'::uuid, NULL, '{}'::jsonb, true, 'Invité', 0),
      ('00000000-0000-0000-0000-0000000e0082'::uuid, 'x@privaterelay.appleid.com', '{"iss":"https://appleid.apple.com"}'::jsonb, false, 'Amateur de Vin', 1),
      ('00000000-0000-0000-0000-0000000f0082'::uuid, 'v@gmail.com', '{"display_name":"","name":" "}'::jsonb, false, 'Amateur de Vin', 1)
    ) AS t(id, email, meta, anonyme, nom, caves)
  LOOP
    INSERT INTO auth.users (id, email, raw_user_meta_data, is_anonymous) VALUES (r.id, r.email, r.meta, r.anonyme);
    SELECT display_name INTO v_nom FROM public.profiles WHERE id = r.id;
    IF v_nom IS DISTINCT FROM r.nom THEN RAISE EXCEPTION '% : profil « % » attendu, « % » trouvé', r.email, r.nom, v_nom; END IF;
    SELECT count(*) INTO v_caves FROM public.cellars WHERE owner_id = r.id;
    IF v_caves IS DISTINCT FROM r.caves THEN RAISE EXCEPTION '% : % cave(s) attendue(s), % trouvée(s)', r.email, r.caves, v_caves; END IF;
    SELECT count(*) INTO v_n FROM public.cellar_members WHERE user_id = r.id;
    IF v_n IS DISTINCT FROM r.caves THEN RAISE EXCEPTION '% : adhésion à sa cave manquante', r.email; END IF;
  END LOOP;

  -- Le filet de l'app : rejoué, il ne double rien ; un profil effacé revient.
  DELETE FROM public.cellar_members WHERE user_id = v_axel; DELETE FROM public.cellars WHERE owner_id = v_axel;
  DELETE FROM public.profiles WHERE id = v_axel;
  PERFORM public.essai_session(v_axel);
  SET LOCAL ROLE authenticated; v_res := public.assurer_mon_compte(); RESET ROLE;
  IF (v_res ->> 'profil')::boolean IS DISTINCT FROM true OR v_res ->> 'cave' IS NULL THEN RAISE EXCEPTION 'le filet n''a pas réparé : %', v_res; END IF;
  SET LOCAL ROLE authenticated; v_res := public.assurer_mon_compte(); RESET ROLE;
  IF (v_res ->> 'profil')::boolean IS DISTINCT FROM false OR v_res ->> 'cave' IS NOT NULL THEN RAISE EXCEPTION 'rejoué, le filet a doublé : %', v_res; END IF;

  -- Personne n'appelle la fonction interne.
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public.preparer_le_compte(v_axel, NULL, '{}'::jsonb, false);
    RAISE EXCEPTION 'FAILLE : fonction interne appelable par l''app';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;

  -- Créer une cave, c'est en devenir membre, en une fois.
  INSERT INTO public.cellars (owner_id, name) VALUES (v_axel, 'Seconde cave');
  SELECT count(*) INTO v_n FROM public.cellar_members m JOIN public.cellars c ON c.id = m.cellar_id
   WHERE c.owner_id = v_axel AND c.name = 'Seconde cave' AND m.user_id = v_axel AND m.role = 'admin';
  IF v_n IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'le propriétaire n''est pas membre de sa cave'; END IF;

  RAISE NOTICE '✓ 082 : chaque façon de s''inscrire donne un profil';
  DELETE FROM public.cellars WHERE owner_id::text LIKE '%0082'; DELETE FROM public.profiles WHERE id::text LIKE '%0082';
  DELETE FROM auth.users WHERE id::text LIKE '%0082';
END $$;
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS essai_nom_obligatoire;
