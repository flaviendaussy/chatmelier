-- 20261204120000 : les apogées absurdes, des vins sans millésime et des spiritueux sont vidées ;
-- une fenêtre saisie par la personne, et une fenêtre plausible, ne bougent pas.
DO $$
BEGIN
  DELETE FROM public.wines WHERE name LIKE 'Essai apogée %';
  INSERT INTO public.wines (name, vintage, wine_type, ideal_drinking_start, ideal_drinking_end, peak_drinking_start, peak_drinking_end, external_links) VALUES
    ('Essai apogée NM', NULL, 'sparkling', 2023, 2026, 2024, 2025, '{}'::jsonb),
    ('Essai apogée whisky', 2012, 'whisky', 2015, 2030, 2018, 2025, '{}'::jsonb),
    ('Essai apogée tawny Porto Tawny 10 ans', 2014, 'fortified', 2015, 2030, 2018, 2025, '{}'::jsonb),
    ('Essai apogée pic en années', 2015, 'red', 2018, 2035, 4, 8, '{}'::jsonb),
    ('Essai apogée avant vendange', 2022, 'red', 2019, 2025, 2020, 2023, '{}'::jsonb),
    ('Essai apogée fin avant début', 2020, 'red', 2030, 2025, 2026, 2027, '{}'::jsonb),
    ('Essai apogée plausible', 2016, 'red', 2022, 2040, 2026, 2034, '{}'::jsonb),
    ('Essai apogée vintage port', 2017, 'fortified', 2025, 2060, 2035, 2050, '{}'::jsonb),
    ('Essai apogée saisie NM', NULL, 'red', 2023, 2026, 2024, 2025, '{"user_overrides": ["ideal_drinking_start", "ideal_drinking_end"]}'::jsonb),
    ('Essai apogée saisie absurde', 2015, 'red', 2018, 2035, 4, 8, '{"user_overrides": ["peak_drinking_start"]}'::jsonb);
END $$;
\i supabase/migrations/20261204120000_nettoyage_apogees.sql
\i supabase/migrations/20261204120000_nettoyage_apogees.sql
DO $$
DECLARE vides TEXT[]; gardes TEXT[];
BEGIN
  SELECT array_agg(name ORDER BY name COLLATE "C") INTO vides FROM public.wines
    WHERE name LIKE 'Essai apogée %' AND ideal_drinking_start IS NULL AND peak_drinking_start IS NULL;
  SELECT array_agg(name ORDER BY name COLLATE "C") INTO gardes FROM public.wines
    WHERE name LIKE 'Essai apogée %' AND ideal_drinking_start IS NOT NULL;
  IF vides IS DISTINCT FROM ARRAY['Essai apogée NM', 'Essai apogée avant vendange', 'Essai apogée fin avant début',
                                  'Essai apogée pic en années', 'Essai apogée tawny Porto Tawny 10 ans', 'Essai apogée whisky'] THEN
    RAISE EXCEPTION 'apogées vidées : %', vides;
  END IF;
  IF gardes IS DISTINCT FROM ARRAY['Essai apogée plausible', 'Essai apogée saisie NM', 'Essai apogée saisie absurde',
                                   'Essai apogée vintage port'] THEN
    RAISE EXCEPTION 'apogées gardées : %', gardes;
  END IF;
  DELETE FROM public.wines WHERE name LIKE 'Essai apogée %';
  RAISE NOTICE '✓ nettoyage des apogées : absurdes, sans millésime, spiritueux et mutés oxydatifs vidés ; saisies et plausibles gardées';
END $$;
