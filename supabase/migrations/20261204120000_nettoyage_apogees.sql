-- 04/12/2026 — Nettoyage des apogées (refonte, DEMANDE_apogees_2026-12-04.md).
--
-- Vide les quatre années d'apogée là où elles n'ont pas de sens :
--   * un vin sans millésime (24 fiches en production portaient des années figées, « 2023–2026 ») ;
--   * un spiritueux, une liqueur, un vin muté oxydatif (tawny, madère, xérès, marsala, rancio…) ;
--   * une fenêtre absurde : une année avant 1900 (« 4–8 »), un début avant la vendange, une fin avant le début.
-- L'app recalcule alors la fenêtre (estimation locale) ou le serveur la décrit à nouveau ; le script
-- tool/recalculer_apogees_base.py réévalue ensuite toute la base, à blanc d'abord.
--
-- Ne touche JAMAIS une fiche dont la personne a écrit l'apogée (`user_overrides`, colonne ou
-- `external_links.user_overrides`). Idempotente : rejouée, elle ne trouve plus rien à vider.

UPDATE public.wines AS w
SET ideal_drinking_start = NULL,
    ideal_drinking_end = NULL,
    peak_drinking_start = NULL,
    peak_drinking_end = NULL
WHERE (w.ideal_drinking_start IS NOT NULL OR w.ideal_drinking_end IS NOT NULL
       OR w.peak_drinking_start IS NOT NULL OR w.peak_drinking_end IS NOT NULL)
  -- La fenêtre écrite par la personne est sacrée : la liste des champs corrigés (colonne ou liens), et la
  -- source « utilisateur ».
  AND coalesce(w.external_links ->> 'apogee_source', '') <> 'utilisateur'
  AND NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements_text(
           CASE WHEN jsonb_typeof(to_jsonb(w) -> 'user_overrides') = 'array' THEN to_jsonb(w) -> 'user_overrides' ELSE '[]'::jsonb END
           || CASE WHEN jsonb_typeof(w.external_links -> 'user_overrides') = 'array' THEN w.external_links -> 'user_overrides' ELSE '[]'::jsonb END
         ) AS o(champ)
    WHERE o.champ IN ('ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end')
  )
  AND (
    -- Sans millésime (ou un millésime qui n'en est pas un) : la garde compte depuis l'achat.
    w.vintage IS NULL
    OR w.vintage < 1900
    -- Un spiritueux ou une liqueur.
    OR lower(btrim(coalesce(w.wine_type, ''))) IN (
      'spirit', 'spiritueux', 'liqueur', 'whisky', 'whiskey', 'bourbon', 'scotch', 'gin', 'rum', 'rhum', 'vodka',
      'tequila', 'mezcal', 'cognac', 'armagnac', 'calvados', 'grappa', 'eau-de-vie', 'eau de vie', 'pisco', 'brandy',
      'aperitif', 'bitter', 'vermouth')
    -- Un muté (ou un doux) oxydatif, en mots entiers : « Chambre d'Amour », « Ambroise », « Domaine de la
    -- Tuilerie » ne sont ni ambrés ni tuilés.
    OR (lower(coalesce(w.wine_type, '')) ~ '(fortifi|mut[eé]|vdn|porto|sherry|dessert|sweet|moelleux|liquoreux)'
        AND lower(replace(concat_ws(' ', w.name, w.producer, w.cuvee_parcel, w.appellation, w.classification,
                                    w.region, w.sub_region, w.wine_type), '’', ''''))
            ~ '\m(tawny|colheita|mad[eè]re|madeira|sercial|verdelho|bual|boal|malmsey|sherry|x[eé]r[eè]s|jerez|fino|manzanilla|amontillado|oloroso|palo cortado|pedro xim[eé]nez|marsala|rancio|hors d.?[aâ]ge|ambr[eé]|tuil[eé]|vermouth|vermut|pineau des charentes|floc de gascogne|macvin|ratafia|[0-9]{2}[ -]*(ans|years?|anos|años|anni)([ -]*old)?)\M')
    -- Une fenêtre absurde.
    OR least(coalesce(w.ideal_drinking_start, 9999), coalesce(w.ideal_drinking_end, 9999),
             coalesce(w.peak_drinking_start, 9999), coalesce(w.peak_drinking_end, 9999)) < 1900
    OR (w.ideal_drinking_start IS NULL) <> (w.ideal_drinking_end IS NULL)
    OR w.ideal_drinking_start < w.vintage
    OR w.ideal_drinking_end < w.vintage
    OR w.peak_drinking_start < w.vintage
    OR w.peak_drinking_end < w.vintage
    OR w.ideal_drinking_end < w.ideal_drinking_start
    OR w.ideal_drinking_end - w.vintage < 1
  );
