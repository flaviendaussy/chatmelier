-- Le journal ne garde ni nom de lieu, ni question au sommelier, quelle que soit la version de l'app (25/12).
\set QUIET on
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000c252', 'question@exemple.fr', '{"display_name":"Lou"}');
RESET ROLE;

DO $$
DECLARE
  lou uuid := '00000000-0000-0000-0000-00000000c252';
  restes int;
  comptees int;
BEGIN
  -- 1. Les versions d'avant écrivent encore, connectées : les lignes arrivent, sans le lieu ni la question.
  PERFORM public.essai_session(lou); SET LOCAL ROLE authenticated;
  INSERT INTO public.app_diagnostic_logs (user_id, platform, app_version, tag, level, message) VALUES
    (lou, 'android', '1.32.1+110', 'EXTERNAL_TASTING', 'info', 'Remembered place: "Chez mes parents"'),
    (lou, 'android', '1.32.1+110', 'CARTE_DU_LIEU', 'info', 'Carte de « Chez Papa » déposée (42 vins)'),
    (lou, 'android', '1.32.1+110', 'CARTE_DU_LIEU', 'warning', 'Carte du lieu nom:chez-papa@12.346,-1.235 illisible : 504'),
    (lou, 'android', '1.4.0+70', 'CHAT_AI', 'info', 'User asked Chatmelier (streaming): "Que boire avec Papa ?" (Cellar: x)'),
    (lou, 'android', '1.15.0+88', 'MENU_CHAT', 'info', 'menu-chat answered in 812ms via modele-x — Q : Un rouge pour Papa ? — R : Le Bandol de Papa.');
  RESET ROLE;

  -- 2. Ce qui était déjà en base (écrit sans le déclencheur) se nettoie par la mise à jour de la migration.
  ALTER TABLE public.app_diagnostic_logs DISABLE TRIGGER journal_sans_lieu;
  INSERT INTO public.app_diagnostic_logs (user_id, tag, level, message) VALUES
    (lou, 'EXTERNAL_TASTING', 'info', 'Remembered place: "Chez Papa"'),
    (lou, 'MERCHANTS', 'info', 'Saved wine merchant: "Cave de Papa" (Lyon)'),
    (lou, 'CARTE_DU_LIEU', 'warning', 'Dépôt de la carte de « Chez Papa » impossible : 504'),
    (lou, 'CHAT_AI', 'info', 'User asked Chatmelier: "Que boire avec Papa ?" (Cellar: x)'),
    (lou, 'MENU_CHAT', 'info', 'menu-chat answered in 640ms via modele-x — Q : Un blanc pour Papa ? — R : Le chablis.');
  ALTER TABLE public.app_diagnostic_logs ENABLE TRIGGER journal_sans_lieu;
  UPDATE public.app_diagnostic_logs SET message = message
   WHERE (tag = 'EXTERNAL_TASTING' AND message LIKE 'Remembered place: %')
      OR (tag = 'MERCHANTS' AND message LIKE 'Saved wine merchant: %')
      OR (tag = 'CARTE_DU_LIEU' AND (message LIKE 'Carte de « %' OR message LIKE 'Dépôt de la carte de « %' OR message LIKE 'Carte du lieu %'))
      OR (tag = 'CHAT_AI' AND message LIKE 'User asked Chatmelier%')
      OR (tag = 'MENU_CHAT' AND message LIKE 'menu-chat answered% — Q : %');
  SELECT count(*) INTO restes FROM public.app_diagnostic_logs WHERE user_id = lou AND message ~ 'Papa|papa|parents|Lyon|12\.34|Que boire';
  IF restes <> 0 THEN RAISE EXCEPTION 'journal : % ligne(s) disent encore un lieu ou une question', restes; END IF;
  SELECT count(*) INTO restes FROM public.app_diagnostic_logs WHERE user_id = lou;
  IF restes <> 10 THEN RAISE EXCEPTION 'journal : % ligne(s) au lieu de 10, rien ne doit disparaître', restes; END IF;

  -- 3. La console compte toujours les réponses du sommelier de la carte.
  SELECT count(*) INTO comptees FROM public.app_diagnostic_logs
   WHERE user_id = lou AND tag = 'MENU_CHAT' AND level = 'info' AND message LIKE 'menu-chat answered%';
  IF comptees <> 2 THEN RAISE EXCEPTION 'journal : la console ne compte plus que % réponse(s)', comptees; END IF;
  RAISE NOTICE '✓ journal : ni lieu, ni question au sommelier ; aucune ligne perdue, la console compte toujours';
END $$;
