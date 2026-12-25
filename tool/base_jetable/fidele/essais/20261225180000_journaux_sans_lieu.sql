-- Le journal ne garde ni position ni nom de lieu privé, quelle que soit la version de l'app (25/12).
\set QUIET on
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000c251', 'lieu@exemple.fr', '{"display_name":"Lou"}');
RESET ROLE;

DO $$
DECLARE
  lou uuid := '00000000-0000-0000-0000-00000000c251';
  restes int;
  textes text[];
BEGIN
  -- 1. Une version d'avant écrit encore, connectée : la ligne arrive, sans le lieu.
  PERFORM public.essai_session(lou); SET LOCAL ROLE authenticated;
  INSERT INTO public.app_diagnostic_logs (user_id, platform, app_version, tag, level, message) VALUES
    (lou, 'android', '1.28.1+105', 'NEARBY_PLACES', 'info', 'Created new custom place "Chez mes parents" at (12.3456789, -1.2345678)'),
    (lou, 'android', '1.28.1+105', 'NEARBY_PLACES', 'info', 'Updated custom place "Chez mes parents" (visits: 3)'),
    (lou, 'android', '1.28.1+105', 'LOCATION', 'info', 'Matched cellar "Cave de Lou" by GPS (12 m)'),
    (lou, 'android', '1.28.1+105', 'LOCATION', 'info', 'Matched cellar "Cave de Lou" by Wi-Fi SSID: Box-de-Lou'),
    (lou, 'android', '1.28.1+105', 'NEARBY_PLACES', 'info', 'Overpass indisponible, repli Nominatim : 504'),
    (lou, 'android', '1.28.1+105', 'SCAN', 'info', 'Created new custom place : un autre sujet, on n''y touche pas');
  RESET ROLE;
  SELECT array_agg(message ORDER BY message) INTO textes FROM public.app_diagnostic_logs WHERE user_id = lou;
  IF textes IS DISTINCT FROM ARRAY(SELECT unnest(ARRAY['Cave reconnue par la position', 'Cave reconnue par le Wi-Fi', 'Lieu personnel mémorisé',
      'Lieu personnel revu', 'Overpass indisponible, repli Nominatim : 504', 'Created new custom place : un autre sujet, on n''y touche pas']) AS m ORDER BY m) THEN
    RAISE EXCEPTION 'journal : %', textes; END IF;

  -- 2. Ce qui était déjà en base (écrit sans le déclencheur) se nettoie par la mise à jour de la migration.
  ALTER TABLE public.app_diagnostic_logs DISABLE TRIGGER journal_sans_lieu;
  INSERT INTO public.app_diagnostic_logs (user_id, tag, level, message)
    VALUES (lou, 'NEARBY_PLACES', 'info', 'Created new custom place "Chez Papa" at (12.3456789, -1.2345678)');
  ALTER TABLE public.app_diagnostic_logs ENABLE TRIGGER journal_sans_lieu;
  UPDATE public.app_diagnostic_logs SET message = message
   WHERE tag IN ('NEARBY_PLACES', 'LOCATION')
     AND (message LIKE 'Created new custom place %' OR message LIKE 'Updated custom place %' OR message LIKE 'Matched cellar %');
  SELECT count(*) INTO restes FROM public.app_diagnostic_logs WHERE tag <> 'SCAN' AND message ~ 'Papa|parents|Lou|12\.34';
  IF restes <> 0 THEN RAISE EXCEPTION 'journal : % ligne(s) disent encore un lieu', restes; END IF;

  -- 3. Une app sans compte écrit toujours son journal.
  PERFORM public.essai_session(NULL); SET LOCAL ROLE anon;
  INSERT INTO public.app_diagnostic_logs (tag, level, message) VALUES ('LOCATION', 'info', 'Matched cellar "X" by GPS (5 m)');
  RESET ROLE;
  RAISE NOTICE '✓ journal : ni position, ni nom de lieu, même des versions d''avant ; le reste intact';
END $$;
