-- Hydrogen : les Flash 3.x passent, les Flash-Lite restent, « minimal » et nul deviennent « low », le prix est le bon.
DO $$
DECLARE v JSONB;
BEGIN
  INSERT INTO public.app_config (cle, valeur) VALUES ('modeles_ia', '{
    "chat":       {"modele": "gemini-3.8-flash", "reflexion": "low"},
    "scan_carte": {"modele": "gemini-3.5-flash-lite", "reflexion": "minimal"},
    "notes":      {"modele": "gemini-3.1-flash-lite", "reflexion": "minimal"},
    "recit":      {"modele": "flash", "reflexion": null},
    "meuble":     {"modele": "gemini-3.6-flash", "reflexion": "minimal"},
    "cote":       {"modele": "gemini-3.8-flash", "reflexion": "medium"}
  }'::jsonb) ON CONFLICT (cle) DO UPDATE SET valeur = EXCLUDED.valeur;
END $$;
\i supabase/migrations/20261202013000_gemini_4_hydrogen.sql
\i supabase/migrations/20261202013000_gemini_4_hydrogen.sql
DO $$
DECLARE v JSONB := (SELECT valeur FROM public.app_config WHERE cle = 'modeles_ia');
BEGIN
  IF v -> 'chat' IS DISTINCT FROM '{"modele": "gemini-4-hydrogen", "reflexion": "low"}'::jsonb
     OR v -> 'recit' IS DISTINCT FROM '{"modele": "gemini-4-hydrogen", "reflexion": "low"}'::jsonb
     OR v -> 'meuble' IS DISTINCT FROM '{"modele": "gemini-4-hydrogen", "reflexion": "low"}'::jsonb
     OR v -> 'cote' IS DISTINCT FROM '{"modele": "gemini-4-hydrogen", "reflexion": "medium"}'::jsonb THEN
    RAISE EXCEPTION 'Hydrogen : tâches mal basculées : %', v;
  END IF;
  IF v -> 'scan_carte' ->> 'modele' IS DISTINCT FROM 'gemini-3.5-flash-lite' OR v -> 'notes' ->> 'modele' IS DISTINCT FROM 'gemini-3.1-flash-lite' THEN
    RAISE EXCEPTION 'Hydrogen : un Flash-Lite a bougé : %', v;
  END IF;
  IF public.cout_ia_usd('gemini-4-hydrogen', 1000000, 1000000, now()) IS DISTINCT FROM 9.00 THEN
    RAISE EXCEPTION 'Hydrogen : prix % au lieu de 9,00 $', public.cout_ia_usd('gemini-4-hydrogen', 1000000, 1000000, now());
  END IF;
  IF public.cout_ia_usd('gemini-3.8-flash', 1000000, 0, TIMESTAMPTZ '2026-12-02') IS DISTINCT FROM 0.75 THEN
    RAISE EXCEPTION 'Hydrogen : le prix de 3.8 Flash a bougé';
  END IF;
  RAISE NOTICE '✓ Hydrogen : les Flash passent en « low » ou gardent leur niveau, les Flash-Lite restent, prix juste';
END $$;
