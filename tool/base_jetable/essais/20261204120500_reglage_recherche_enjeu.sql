-- 20261204120500 : la recherche des vins à enjeu se règle depuis la console (oui/non), et la vérification
-- en ligne de l'apogée reçoit son modèle sans écraser un réglage déjà choisi.
DO $$
BEGIN
  INSERT INTO public.app_config (cle, valeur) VALUES ('modeles_ia', '{"chat": {"modele": "flash", "reflexion": "low"}}'::jsonb)
    ON CONFLICT (cle) DO UPDATE SET valeur = EXCLUDED.valeur;
END $$;
\i supabase/migrations/20261204120500_reglage_recherche_enjeu.sql
\i supabase/migrations/20261204120500_reglage_recherche_enjeu.sql
DO $$
DECLARE v JSONB := (SELECT valeur FROM public.app_config WHERE cle = 'modeles_ia');
BEGIN
  IF public.reglage_invalide('scan_recherche_vins_a_enjeu', 'false'::jsonb) IS NOT NULL THEN
    RAISE EXCEPTION 'réglage refusé : %', public.reglage_invalide('scan_recherche_vins_a_enjeu', 'false'::jsonb);
  END IF;
  IF public.reglage_invalide('scan_recherche_vins_a_enjeu', '"oui"'::jsonb) IS NULL THEN
    RAISE EXCEPTION 'une chaîne passe pour un oui/non';
  END IF;
  IF public.reglage_invalide('push', '{"url": "https://x", "actif": true}'::jsonb) IS NOT NULL THEN
    RAISE EXCEPTION 'un réglage existant (push) a été perdu';
  END IF;
  IF v -> 'verifier_apogee' IS DISTINCT FROM '{"modele": "gemini-4-hydrogen", "reflexion": "medium"}'::jsonb
     OR v -> 'chat' IS DISTINCT FROM '{"modele": "flash", "reflexion": "low"}'::jsonb THEN
    RAISE EXCEPTION 'modèles : %', v;
  END IF;
  UPDATE public.app_config SET valeur = jsonb_set(valeur, '{verifier_apogee}', '{"modele": "flash", "reflexion": "high"}') WHERE cle = 'modeles_ia';
END $$;
\i supabase/migrations/20261204120500_reglage_recherche_enjeu.sql
DO $$
BEGIN
  IF (SELECT valeur -> 'verifier_apogee' ->> 'reflexion' FROM public.app_config WHERE cle = 'modeles_ia') <> 'high' THEN
    RAISE EXCEPTION 'un réglage choisi depuis la console a été écrasé';
  END IF;
  RAISE NOTICE '✓ recherche des vins à enjeu réglable ; modèle de verifier_apogee posé une fois, jamais écrasé';
END $$;
