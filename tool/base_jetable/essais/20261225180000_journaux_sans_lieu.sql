DO $$
DECLARE textes text[];
BEGIN
  INSERT INTO public.app_diagnostic_logs (device_id, tag, level, message) VALUES
    ('essai-lieu', 'NEARBY_PLACES', 'info', 'Created new custom place "Chez mes parents" at (12.3456789, -1.2345678)'),
    ('essai-lieu', 'NEARBY_PLACES', 'info', 'Updated custom place "Chez mes parents" (visits: 3)'),
    ('essai-lieu', 'LOCATION', 'info', 'Matched cellar "Cave de Lou" by GPS (12 m)'),
    ('essai-lieu', 'LOCATION', 'info', 'Matched cellar "Cave de Lou" by Wi-Fi SSID: Box-de-Lou'),
    ('essai-lieu', 'SCAN', 'info', 'Created new custom place : un autre sujet, on n''y touche pas');
  SELECT array_agg(message ORDER BY tag, message COLLATE "C") INTO textes FROM public.app_diagnostic_logs WHERE device_id = 'essai-lieu';
  IF textes IS DISTINCT FROM ARRAY['Cave reconnue par la position', 'Cave reconnue par le Wi-Fi', 'Lieu personnel mémorisé',
       'Lieu personnel revu', 'Created new custom place : un autre sujet, on n''y touche pas'] THEN
    RAISE EXCEPTION 'journaux sans lieu : %', textes;
  END IF;
  IF has_function_privilege('authenticated', 'public.journal_sans_lieu()', 'EXECUTE') THEN
    RAISE EXCEPTION 'journal_sans_lieu : ouverte aux comptes';
  END IF;
  DELETE FROM public.app_diagnostic_logs WHERE device_id = 'essai-lieu';
  RAISE NOTICE '✓ journal : ni position, ni nom de lieu privé';
END $$;
