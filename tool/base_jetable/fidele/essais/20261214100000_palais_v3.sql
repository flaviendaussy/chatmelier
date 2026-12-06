-- Palais V3 (Cycle 2 · v1.23) sur la base fidèle : RLS stricte entre deux membres + purge RGPD.
\set QUIET on
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000c221', 'alice-v3@exemple.fr', '{"display_name":"Alice V3"}'),
 ('00000000-0000-0000-0000-00000000c222', 'bob-v3@exemple.fr',   '{"display_name":"Bob V3"}');
RESET ROLE;

DO $$
DECLARE
  alice uuid := '00000000-0000-0000-0000-00000000c221';
  bob   uuid := '00000000-0000-0000-0000-00000000c222';
  n     int;
  ok    boolean;
BEGIN
  -- 1. Alice insère sa comparaison en tant que authenticated.
  PERFORM public.essai_session(alice); SET LOCAL ROLE authenticated;
  INSERT INTO public.tasting_comparisons (user_id, famille, winner_vector, loser_vector, context, weight)
  VALUES (alice, 'rouge', '{"body":7.5,"tannin":7.0}', '{"body":4.0,"tannin":3.5}', 'onboarding_duel', 1.00);
  RESET ROLE;

  -- 2. Bob ne voit pas la comparaison d'Alice et ne peut pas insérer sous le nom d'Alice.
  PERFORM public.essai_session(bob); SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.tasting_comparisons WHERE user_id = alice;
  IF n <> 0 THEN RAISE EXCEPTION 'Palais V3 RLS : Bob lit les comparaisons d''Alice (% lignes)', n; END IF;

  ok := false;
  BEGIN
    INSERT INTO public.tasting_comparisons (user_id, famille, winner_vector, loser_vector, context)
    VALUES (alice, 'rouge', '{}'::jsonb, '{}'::jsonb, 'onboarding_duel');
  EXCEPTION WHEN insufficient_privilege THEN ok := true; END;
  RESET ROLE;
  IF NOT ok THEN RAISE EXCEPTION 'Palais V3 RLS : Bob a pu insérer une comparaison pour Alice'; END IF;

  -- 3. Purge RGPD d'Alice : sa comparaison disparaît sans erreur.
  PERFORM public.purger_donnees_utilisateur(alice);
  SELECT count(*) INTO n FROM public.tasting_comparisons WHERE user_id = alice;
  IF n <> 0 THEN RAISE EXCEPTION 'Palais V3 RGPD : comparaison d''Alice encore présente après purge'; END IF;

  RAISE NOTICE '✓ base fidèle Palais V3 : RLS stricte entre membres + purge RGPD';
END $$;
