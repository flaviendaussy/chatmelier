-- AR V20 : Quota dédié `scan_rayon_ar` + hygiène renforcée du catalogue collectif
-- 1. Ajoute `"scan_rayon_ar": {"compte": 150, "anonyme": 10}` dans `public.app_config` (`cle = 'quotas_ia'`)
--    afin d'éviter que les passes temps réel de la Loupe AR n'épuisent le quota `scan_carte` (12/jour).
-- 2. Renforce `public.est_nom_vin_rayon_fiable(p_nom, p_producteur)` pour rejeter les noms de cépages
--    ou d'appellations génériques isolés sans producteur (Malbec, Shiraz, Rioja, Chianti, Pinot Grigio…).
-- 3. Purge les lignes communautaires bruitées (noms génériques seuls ou coquilles OCR connues).
-- Idempotente.

UPDATE public.app_config
   SET valeur = jsonb_set(
     coalesce(valeur, '{}'::jsonb),
     '{scan_rayon_ar}',
     '{"compte": 150, "anonyme": 10}'::jsonb,
     true
   )
 WHERE cle = 'quotas_ia';

CREATE OR REPLACE FUNCTION public.est_nom_vin_rayon_fiable(
  p_nom TEXT,
  p_producteur TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_generiques CONSTANT TEXT[] := ARRAY[
    'chateau', 'domaine', 'clos', 'maison', 'cuvee', 'bandol', 'bordeaux',
    'bourgogne', 'champagne', 'chablis', 'sancerre', 'provence', 'alsace',
    'loire', 'rhone', 'cassis', 'rouge', 'blanc', 'rose', 'wine', 'vin',
    'red', 'white', 'aligote', 'chardonnay', 'sauvignon', 'pinot', 'merlot',
    'syrah', 'grenache', 'cabernet', 'riesling', 'chenin',
    'white wine', 'red wine', 'rose wine', 'vin rouge', 'vin blanc', 'vin rose',
    'sauvignon blanc', 'pinot noir', 'pinot gris', 'cotes du rhone',
    'bandol rouge', 'bandol blanc', 'bandol rose', 'chilean red', 'french red',
    'grand cru', 'premier cru', 'appellation controlee',
    'malbec', 'shiraz', 'rioja', 'chianti', 'chianti riserva', 'pinot grigio',
    'prosecco', 'cava', 'valpolicella', 'primitivo', 'tempranillo', 'zinfandel',
    'viognier', 'gewurztraminer', 'muscadet', 'sauternes', 'barolo', 'barbaresco',
    'amarone', 'cabernet sauvignon', 'vinho verde', 'albarino', 'gavi', 'soave',
    'chateauneuf du pape', 'cotes du rhone villages', 'cotes de provence',
    'margaux', 'asti', 'blanquette de limoux'
  ];
  v_nom TEXT;
  v_prod TEXT;
BEGIN
  v_nom := trim(regexp_replace(
    translate(
      lower(coalesce(p_nom, '')),
      'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
      'aaaaaaceeeeiiiinooooouuuuyy'
    ),
    '[^a-z0-9]+',
    ' ',
    'g'
  ));
  IF length(v_nom) < 3 OR v_nom ~ '^[0-9]+$' THEN
    RETURN FALSE;
  END IF;

  IF v_nom = ANY(v_generiques) THEN
    v_prod := trim(regexp_replace(
      translate(
        lower(coalesce(p_producteur, '')),
        'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
        'aaaaaaceeeeiiiinooooouuuuyy'
      ),
      '[^a-z0-9]+',
      ' ',
      'g'
    ));
    IF length(v_prod) < 4 OR v_prod = v_nom OR v_prod = ANY(v_generiques) THEN
      RETURN FALSE;
    END IF;
  END IF;

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION public.est_nom_vin_rayon_fiable(TEXT, TEXT) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.est_nom_vin_rayon_fiable(TEXT, TEXT) TO authenticated, service_role;

DELETE FROM public.catalogue_rayons_communautaire
 WHERE NOT public.est_nom_vin_rayon_fiable(nom, producteur)
    OR (
      source_catalogue = 'communaute'
      AND lower(coalesce(producteur, '')) IN ('malpourn', 'malfourn')
    );
