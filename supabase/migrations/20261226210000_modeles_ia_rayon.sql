-- Modèles IA dédiés aux modes Rayon Supermarché (26/12/2026) :
-- - `scan_rayon_ar` (Loupe AR Live) -> `gemini-3.5-flash-lite` en réflexion `minimal` :
--   accepte `minimal` dès le 1er essai (zéro 400 + repli `low`), 1re bulle streamée en ~1,2-2 s
--   au lieu de 9 s sur `gemini-3.8-flash`, et 3x moins cher.
-- - `scan_rayon` (Photo / Balayage) -> `gemini-4-hydrogen` en réflexion `low` :
--   lecture ultra-fidèle des étiquettes, couleurs et prix, conforme au contrôle `controle_de_la_base.sql`.
--
-- Idempotente : n'écrase pas les autres clés de `app_config.modeles_ia`.

UPDATE public.app_config
   SET valeur = coalesce(valeur, '{}'::jsonb) || jsonb_build_object(
         'scan_rayon_ar', jsonb_build_object('modele', 'gemini-3.5-flash-lite', 'reflexion', 'minimal'),
         'scan_rayon',    jsonb_build_object('modele', 'gemini-4-hydrogen',     'reflexion', 'low')
       ),
       maj_le = now()
 WHERE cle = 'modeles_ia';
