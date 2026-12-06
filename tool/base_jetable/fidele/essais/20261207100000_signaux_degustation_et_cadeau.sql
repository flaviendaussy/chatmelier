-- Signaux structurés de dégustation, don partiel et accepter_degustation sur la base fidèle.
\set QUIET on
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000c201', 'alice-c1@exemple.fr', '{"display_name":"Alice"}'),
 ('00000000-0000-0000-0000-00000000c202', 'bob-c1@exemple.fr',   '{"display_name":"Bob"}');
RESET ROLE;

DO $$
DECLARE
  alice uuid := '00000000-0000-0000-0000-00000000c201';
  bob   uuid := '00000000-0000-0000-0000-00000000c202';
  cave  uuid;
  vin   uuid := gen_random_uuid();
  vin2  uuid := gen_random_uuid();
  btl   uuid := gen_random_uuid();
  prop  uuid;
  prop2 uuid;
  rep   jsonb;
  sig   jsonb;
  notifs_avant int;
  notifs_apres int;
BEGIN
  -- 1. Amitié acceptée et cave partagée.
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (alice, bob, 'accepted');
  SELECT id INTO cave FROM public.cellars WHERE owner_id = alice LIMIT 1;
  INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES (cave, bob, 'editor') ON CONFLICT DO NOTHING;
  INSERT INTO public.wines (id, name, vintage, wine_type, created_by) VALUES (vin, 'Saint-Joseph', 2021, 'red', alice);

  -- 2. Don partiel : insérer la ligne cadeau avec quantity = 0 et gifted_quantity = 2 ne déclenche PAS activite_cave_ajout.
  SELECT count(*) INTO notifs_avant FROM public.user_notifications WHERE user_id = bob;
  PERFORM public.essai_session(alice); SET LOCAL ROLE authenticated;
  INSERT INTO public.bottles (id, cellar_id, wine_id, added_by, owner_id, quantity, status, gifted_to, gifted_at, gifted_quantity)
  VALUES (btl, cave, vin, alice, alice, 0, 'gifted', 'Bob', now(), 2);
  RESET ROLE;
  SELECT count(*) INTO notifs_apres FROM public.user_notifications WHERE user_id = bob;
  IF notifs_apres <> notifs_avant THEN
    RAISE EXCEPTION 'Cadeau partiel : a déclenché une notification d''ajout (% -> %)', notifs_avant, notifs_apres;
  END IF;

  -- 3. `accepter_degustation` convertit un vrai TastingQuestionnaireResult.toJson() en SignauxDeDegustation v1
  --    ET supprime strictement toute PII du proposeur (`profile_id`, `profile_name`).
  PERFORM public.essai_session(alice); SET LOCAL ROLE authenticated;
  prop := public.proposer_degustation(
    bob,
    '{"nom":"Chablis","producteur":"Raveneau","millesime":2021,"couleur":"white","cepages":["Chardonnay"]}'::jsonb,
    9.0,
    '{"aromas":["agrumes","mineral"],"would_buy_again":"yes","food_pairing_synergy":"magnified","mouthfeel_texture":"crisp","fruit_profile":"crunchy_tart","acidity":0.85,"jugements":{"fraicheur":"juste"},"profile_id":"secret-p-id","profile_name":"Alice Privé"}'::jsonb,
    NULL, 'Huîtres', 'Chez Alice', '["Alice"]'::jsonb, 'Alice'
  );
  RESET ROLE;

  PERFORM public.essai_session(bob); SET LOCAL ROLE authenticated;
  rep := public.accepter_degustation(prop);
  -- Vérifier aussi `surprise_reason = 'age_evolution'` et `'autre'`.
  UPDATE public.tasting_log SET surprise_reason = 'age_evolution' WHERE id = (rep ->> 'tasting_log_id')::uuid;
  UPDATE public.tasting_log SET surprise_reason = 'autre' WHERE id = (rep ->> 'tasting_log_id')::uuid;
  RESET ROLE;

  SELECT sensory_signals INTO sig FROM public.tasting_log WHERE id = (rep ->> 'tasting_log_id')::uuid;
  IF sig IS NULL
     OR sig -> 'jugements' ->> 'fraicheur' <> 'juste'
     OR sig ->> 'racheter' <> 'yes'
     OR sig ->> 'accord_plat' <> 'magnified'
     OR NOT (sig -> 'aromes' ? 'agrumes')
     OR (sig ? 'profile_id') OR (sig ? 'profile_name') THEN
    RAISE EXCEPTION 'accepter_degustation : conversion sensory_signals invalide ou fuite PII (%)', sig;
  END IF;

  -- 4. Branche de fusion `v_deja.id IS NOT NULL` (Bob avait déjà une entrée sans note pour ce vin).
  INSERT INTO public.wines (id, name, producer, vintage, wine_type, created_by)
  VALUES (vin2, 'Meursault', 'Roulot', 2020, 'white', bob);
  INSERT INTO public.tasting_log (wine_id, user_id, rating, consumed_at, is_external)
  VALUES (vin2, bob, NULL, now(), true);

  PERFORM public.essai_session(alice); SET LOCAL ROLE authenticated;
  prop2 := public.proposer_degustation(
    bob,
    '{"nom":"Meursault","producteur":"Roulot","millesime":2020,"couleur":"white","cepages":["Chardonnay"]}'::jsonb,
    8.5,
    '{"aromas":["beurre_brioche"],"would_buy_again":"yes","profile_name":"Alice"}'::jsonb,
    NULL, 'Turbot', 'Bistrot', '["Alice"]'::jsonb, 'Alice'
  );
  RESET ROLE;

  PERFORM public.essai_session(bob); SET LOCAL ROLE authenticated;
  rep := public.accepter_degustation(prop2);
  RESET ROLE;
  IF (rep ->> 'deja')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'accepter_degustation : branche fusion v_deja non atteinte (%)', rep;
  END IF;
  SELECT sensory_signals INTO sig FROM public.tasting_log WHERE id = (rep ->> 'tasting_log_id')::uuid;
  IF sig IS NULL OR sig ->> 'racheter' <> 'yes' OR (sig ? 'profile_name') THEN
    RAISE EXCEPTION 'accepter_degustation fusion : sensory_signals invalide (%)', sig;
  END IF;

  -- 5. Droits : `anon` n'a pas accès à `accepter_degustation`.
  IF has_function_privilege('anon', 'public.accepter_degustation(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'accepter_degustation ouverte à anon';
  END IF;

  RAISE NOTICE '✓ base fidèle Cycle 1 : don partiel silencieux, accepter_degustation (v1 + sans PII + fusion), surprise_reason, droits';
END $$;
