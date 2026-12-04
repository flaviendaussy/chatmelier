-- 20261204120000 : les apogées absurdes, des vins sans millésime et des spiritueux sont vidées ;
-- une fenêtre saisie par la personne, et une fenêtre plausible, ne bougent pas.
-- En production, `external_links` peut être nul (le socle écrit à la main l'interdisait) : comme en production.
ALTER TABLE public.wines ALTER COLUMN external_links DROP NOT NULL;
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
    ('Essai apogée saisie absurde', 2015, 'red', 2018, 2035, 4, 8, '{"user_overrides": ["peak_drinking_start"]}'::jsonb),
    ('Essai apogée source utilisateur', NULL, 'red', 2023, 2026, 2024, 2025, '{"apogee_source": "utilisateur"}'::jsonb),
    ('Essai apogée Sauternes Domaine de la Tuilerie', 2015, 'sweet', 2020, 2045, 2025, 2040, '{}'::jsonb),
    ('Essai apogée Sauternes Chambre d''Amour', 2016, 'dessert', 2021, 2046, 2026, 2041, NULL),
    ('Essai apogée Jerez', 2010, 'fortified', 2011, 2030, 2015, 2025, NULL),
    ('Essai apogée Banyuls Hors d’Âge', 2005, 'fortified', 2006, 2040, 2010, 2030, '{}'::jsonb),
    ('Essai apogée fin seule', 2018, 'red', NULL, 2030, NULL, NULL, '{}'::jsonb),
    ('Essai apogée finie au millésime', 2020, 'red', 2020, 2020, 2020, 2020, '{}'::jsonb),
    ('Essai apogée pic fin avant millésime', 2019, 'red', 2021, 2030, 2022, 2018, '{}'::jsonb);
  UPDATE public.wines SET region = 'Jerez' WHERE name = 'Essai apogée Jerez';
END $$;
\i supabase/migrations/20261204120000_nettoyage_apogees.sql
\i supabase/migrations/20261204120000_nettoyage_apogees.sql
DO $$
DECLARE vides TEXT[]; gardes TEXT[];
BEGIN
  SELECT array_agg(name ORDER BY name COLLATE "C") INTO vides FROM public.wines
    WHERE name LIKE 'Essai apogée %' AND ideal_drinking_start IS NULL AND ideal_drinking_end IS NULL
      AND peak_drinking_start IS NULL AND peak_drinking_end IS NULL;
  SELECT array_agg(name ORDER BY name COLLATE "C") INTO gardes FROM public.wines
    WHERE name LIKE 'Essai apogée %' AND ideal_drinking_start IS NOT NULL;
  IF vides IS DISTINCT FROM ARRAY['Essai apogée Banyuls Hors d’Âge', 'Essai apogée Jerez', 'Essai apogée NM',
                                  'Essai apogée avant vendange', 'Essai apogée fin avant début', 'Essai apogée fin seule',
                                  'Essai apogée finie au millésime', 'Essai apogée pic en années',
                                  'Essai apogée pic fin avant millésime', 'Essai apogée tawny Porto Tawny 10 ans',
                                  'Essai apogée whisky'] THEN
    RAISE EXCEPTION 'apogées vidées : %', vides;
  END IF;
  IF gardes IS DISTINCT FROM ARRAY['Essai apogée Sauternes Chambre d''Amour', 'Essai apogée Sauternes Domaine de la Tuilerie',
                                   'Essai apogée plausible', 'Essai apogée saisie NM', 'Essai apogée saisie absurde',
                                   'Essai apogée source utilisateur', 'Essai apogée vintage port'] THEN
    RAISE EXCEPTION 'apogées gardées : %', gardes;
  END IF;
  DELETE FROM public.wines WHERE name LIKE 'Essai apogée %';
  RAISE NOTICE '✓ nettoyage des apogées : absurdes, sans millésime, spiritueux et mutés oxydatifs vidés ; saisies et plausibles gardées';
END $$;
