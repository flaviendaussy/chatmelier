DO $$
DECLARE textes text[];
BEGIN
  INSERT INTO public.app_diagnostic_logs (device_id, tag, level, message) VALUES
    ('essai-suite', 'NEARBY_PLACES', 'info', 'Created new custom place "Chez mes parents" at (12.3456789, -1.2345678)'),
    ('essai-suite', 'EXTERNAL_TASTING', 'info', 'Remembered place: "Chez mes parents"'),
    ('essai-suite', 'EXTERNAL_TASTING', 'warning', 'Could not save custom place: délai dépassé'),
    ('essai-suite', 'MERCHANTS', 'info', 'Saved wine merchant: "Cave de Lou" (Lyon)'),
    ('essai-suite', 'CARTE_DU_LIEU', 'info', 'Carte de « Chez Lou » déposée (42 vins)'),
    ('essai-suite', 'CARTE_DU_LIEU', 'warning', 'Dépôt de la carte de « Chez Lou » impossible : délai dépassé'),
    ('essai-suite', 'CARTE_DU_LIEU', 'warning', 'Carte du lieu nom:chez-lou@12.346,-1.235 illisible : délai dépassé'),
    ('essai-suite', 'CARTE_DU_LIEU', 'warning', 'Cartes proches illisibles : délai dépassé'),
    ('essai-suite', 'CHAT_AI', 'info', 'User asked Chatmelier: "Que boire avec Lou ?" (Cellar: x)'),
    ('essai-suite', 'CHAT_AI', 'info', 'User asked Chatmelier (streaming): "Que boire avec Lou ?" (Cellar: x)'),
    ('essai-suite', 'CHAT_AI', 'info', 'Réponse en 812 ms'),
    ('essai-suite', 'MENU_CHAT', 'info', 'menu-chat answered in 812ms via modele-x — Q : Un rouge pour Lou ? — R : Le Bandol.'),
    ('essai-suite', 'SCAN_AI', 'info', 'Remembered place: un autre sujet, on n''y touche pas');
  SELECT array_agg(message ORDER BY message COLLATE "C") INTO textes FROM public.app_diagnostic_logs WHERE device_id = 'essai-suite';
  IF textes IS DISTINCT FROM ARRAY(SELECT m FROM unnest(ARRAY['Lieu personnel mémorisé', 'Lieu retenu pour une dégustation',
       'Could not save custom place: délai dépassé', 'Caviste enregistré', 'Carte d''un lieu déposée (42 vins)',
       'Dépôt de la carte d''un lieu impossible : délai dépassé', 'Carte d''un lieu illisible : délai dépassé',
       'Cartes proches illisibles : délai dépassé', 'Question au sommelier', 'Question au sommelier', 'Réponse en 812 ms',
       'menu-chat answered in 812ms via modele-x', 'Remembered place: un autre sujet, on n''y touche pas']) AS m ORDER BY m COLLATE "C") THEN
    RAISE EXCEPTION 'journaux sans lieu ni question : %', textes;
  END IF;
  IF has_function_privilege('authenticated', 'public.journal_sans_lieu()', 'EXECUTE') THEN
    RAISE EXCEPTION 'journal_sans_lieu : ouverte aux comptes';
  END IF;
  DELETE FROM public.app_diagnostic_logs WHERE device_id = 'essai-suite';
  RAISE NOTICE '✓ journal : ni lieu, ni question au sommelier';
END $$;
