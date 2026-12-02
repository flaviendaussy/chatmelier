-- Gemini 4 Hydrogen à la place de 3.8 Flash (décision de Flavien, 02/12/2026).
--
-- Google le donne pour successeur de 3.8 Flash ; il coûte 1,50 $ / 7,50 $ le million de jetons (entrée / sortie,
-- réflexion comprise), le prix de 3.8 Flash à partir du 1er janvier 2027. Les tâches sur Flash-Lite ne bougent pas.
--
-- 1. Son prix, et celui des autres Gemini 4, pour que la console compte juste (`cout_ia_usd`, migration 051) : un modèle
--    inconnu y était compté au tarif Flash, soit deux fois moins.
-- 2. Chaque tâche réglée sur un Flash 3.5 à 3.8 passe à `gemini-4-hydrogen`. Hydrogen refuse « minimal » et réfléchit en
--    « high » sans niveau dit : ces tâches passent en « low », comme les autres. Si Hydrogen échoue, le code des fonctions
--    reprend le Flash le plus récent (bloc commun des modèles) : rien ne s'arrête.
--
-- Pour revenir en arrière : une migration qui remet « gemini-3.8-flash » sur les mêmes tâches. Idempotente.

INSERT INTO public.tarifs_ia (motif, priorite, entree_usd, sortie_usd, du, au, note) VALUES
  ('%hydrogen%', 5, 1.50,  7.50, DATE '2000-01-01', NULL, 'Gemini 4 Hydrogen'),
  ('%neon%',     6, 3.00, 15.00, DATE '2000-01-01', NULL, 'Gemini 4 Neon (non utilisé)'),
  ('%carbon%',   7, 4.00, 20.00, DATE '2000-01-01', NULL, 'Gemini 4 Carbon (non utilisé)'),
  ('%argon%',    7, 4.00, 20.00, DATE '2000-01-01', NULL, 'Gemini 4 Argon (non utilisé)')
ON CONFLICT (motif, du) DO NOTHING;

UPDATE public.app_config c
   SET valeur = (
         SELECT jsonb_object_agg(t.key,
                  CASE WHEN t.value ->> 'modele' ~ '^(gemini-3\.[5-8]-flash|flash)$'
                       THEN t.value || jsonb_build_object(
                              'modele', 'gemini-4-hydrogen',
                              'reflexion', CASE WHEN coalesce(t.value ->> 'reflexion', 'minimal') = 'minimal' THEN 'low'
                                                ELSE t.value ->> 'reflexion' END)
                       ELSE t.value END)
           FROM jsonb_each(c.valeur) t),
       maj_le = now()
 WHERE c.cle = 'modeles_ia'
   AND EXISTS (SELECT 1 FROM jsonb_each(c.valeur) t WHERE t.value ->> 'modele' ~ '^(gemini-3\.[5-8]-flash|flash)$');
