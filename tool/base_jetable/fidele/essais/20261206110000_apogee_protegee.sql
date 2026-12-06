-- La fenêtre vérifiée protégée (06/12) : l'ancien rattrapage n'y touche plus ; l'édition manuelle, « Vérifier en
-- ligne » (deux requêtes) et le serveur passent.
\set QUIET on
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000ab01', 'ap@exemple.fr', '{"display_name":"Ap"}');
RESET ROLE;
DO $$
DECLARE
  moi uuid := '00000000-0000-0000-0000-00000000ab01';
  w uuid := gen_random_uuid(); l uuid := gen_random_uuid(); r record;
BEGIN
  INSERT INTO public.wines (id, name, vintage, wine_type, created_by, ideal_drinking_start, ideal_drinking_end,
                            peak_drinking_start, peak_drinking_end, external_links)
  VALUES (w, 'Pur Ju', 2024, 'red', moi, 2025, 2028, 2025, 2027, '{"apogee_source": "ia_sommelier", "apogee_calculee_le": "2026-12-06"}'),
         (l, 'Libre', 2020, 'red', moi, 2022, 2030, 2024, 2028, '{}');
  PERFORM public.essai_session(moi); SET LOCAL ROLE authenticated;

  -- 1. L'ancien rattrapage (1.15) : les années seules → rien ne bouge.
  UPDATE public.wines SET ideal_drinking_start = 2027, ideal_drinking_end = 2042, peak_drinking_start = 2030, peak_drinking_end = 2038 WHERE id = w;
  SELECT * INTO r FROM public.wines WHERE id = w;
  IF (r.ideal_drinking_start, r.ideal_drinking_end) IS DISTINCT FROM (2025, 2028) THEN
    RAISE EXCEPTION 'Apogée : le rattrapage a réécrit %–%', r.ideal_drinking_start, r.ideal_drinking_end; END IF;
  IF r.external_links ->> 'apogee_source' <> 'ia_sommelier' THEN RAISE EXCEPTION 'Apogée : source perdue'; END IF;

  -- 2. « Vérifier en ligne » (1.21) : la fenêtre, puis ses métadonnées (fusionnées) → la nouvelle fenêtre.
  UPDATE public.wines SET ideal_drinking_start = 2026, ideal_drinking_end = 2030, peak_drinking_start = 2027, peak_drinking_end = 2029 WHERE id = w;
  UPDATE public.wines SET external_links = external_links || '{"apogee_source": "sources_web", "apogee_calculee_le": "2026-12-07"}' WHERE id = w;
  SELECT * INTO r FROM public.wines WHERE id = w;
  IF (r.ideal_drinking_start, r.ideal_drinking_end, r.peak_drinking_start, r.peak_drinking_end) IS DISTINCT FROM (2026, 2030, 2027, 2029)
     OR r.external_links ? 'apogee_en_attente' OR r.external_links ->> 'apogee_source' <> 'sources_web' THEN
    RAISE EXCEPTION 'Apogée : la vérification en ligne ne passe pas (% %)', r.ideal_drinking_start, r.external_links; END IF;

  -- 3. L'édition manuelle (1.15 et 1.21) : le champ dans user_overrides → passe.
  UPDATE public.wines SET ideal_drinking_end = 2035, user_overrides = '["ideal_drinking_end"]',
         external_links = external_links || '{"user_overrides": ["ideal_drinking_end"]}' WHERE id = w;
  IF (SELECT ideal_drinking_end FROM public.wines WHERE id = w) <> 2035 THEN RAISE EXCEPTION 'Apogée : édition manuelle refusée'; END IF;

  -- 4. Un vin sans source : rien n'est protégé.
  UPDATE public.wines SET ideal_drinking_end = 2033 WHERE id = l;
  IF (SELECT ideal_drinking_end FROM public.wines WHERE id = l) <> 2033 THEN RAISE EXCEPTION 'Apogée : vin libre bloqué'; END IF;

  -- 5. Une fenêtre mise de côté trop ancienne ne s'applique plus.
  UPDATE public.wines SET user_overrides = '[]', external_links = (external_links - 'user_overrides') || '{"apogee_source": "ia_sommelier"}' WHERE id = w;
  UPDATE public.wines SET ideal_drinking_end = 2099 WHERE id = w;
  RESET ROLE;
  UPDATE public.wines SET external_links = jsonb_set(external_links, '{apogee_en_attente,le}', to_jsonb(now() - interval '1 hour')) WHERE id = w;
  PERFORM public.essai_session(moi); SET LOCAL ROLE authenticated;
  UPDATE public.wines SET external_links = external_links || '{"apogee_calculee_le": "2026-12-08"}' WHERE id = w;
  IF (SELECT ideal_drinking_end FROM public.wines WHERE id = w) = 2099 THEN RAISE EXCEPTION 'Apogée : fenêtre périmée appliquée'; END IF;
  RESET ROLE;

  -- 6. Le serveur (service_role) passe toujours.
  SET LOCAL ROLE service_role;
  UPDATE public.wines SET ideal_drinking_end = 2031 WHERE id = w;
  RESET ROLE;
  IF (SELECT ideal_drinking_end FROM public.wines WHERE id = w) <> 2031 THEN RAISE EXCEPTION 'Apogée : le serveur bloqué'; END IF;
  RAISE NOTICE '✓ apogée protégée : rattrapage bloqué, vérification en ligne, édition manuelle, vin libre, attente périmée, serveur';
END $$;
