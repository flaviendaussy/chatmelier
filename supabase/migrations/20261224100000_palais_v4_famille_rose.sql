-- Palais V4 : autorise la famille dédiée 'rose' dans public.tasting_comparisons
-- (évite qu'un rosé contamine le palais des blancs secs).

ALTER TABLE public.tasting_comparisons
  DROP CONSTRAINT IF EXISTS tasting_comparisons_famille_check;

ALTER TABLE public.tasting_comparisons
  ADD CONSTRAINT tasting_comparisons_famille_check
  CHECK (famille IN ('rouge', 'blanc_sec', 'rose', 'bulles', 'doux'));
