-- Rayon WOW V4 : Mémoire collective anonymisée des vins, prix constatés, empreintes visuelles (48 floats)
-- et codes-barres EAN-13 observés en rayon.
-- Zéro donnée personnelle (ni user_id, ni position GPS, ni photo brute stockée). Idempotent.

CREATE TABLE IF NOT EXISTS public.catalogue_rayons_communautaire (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cle_vin             TEXT NOT NULL UNIQUE,
  nom                 TEXT NOT NULL,
  producteur          TEXT,
  millesime           INTEGER,
  type_vin            TEXT NOT NULL DEFAULT 'red',
  appellation         TEXT,
  region              TEXT,
  pays                TEXT,
  cepages             JSONB NOT NULL DEFAULT '[]'::jsonb,
  metriques           JSONB,
  est_mdd             BOOLEAN NOT NULL DEFAULT FALSE,
  prix_median         NUMERIC(8, 2),
  prix_min            NUMERIC(8, 2),
  prix_max            NUMERIC(8, 2),
  devise              TEXT,
  nb_observations     INTEGER NOT NULL DEFAULT 1,
  ean13               TEXT,
  empreinte_visuelle  JSONB,
  vu_premiere_fois    TIMESTAMPTZ NOT NULL DEFAULT now(),
  vu_derniere_fois    TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT catalogue_rayons_cle_len CHECK (length(cle_vin) BETWEEN 3 AND 220),
  CONSTRAINT catalogue_rayons_nom_len CHECK (length(nom) BETWEEN 1 AND 180),
  CONSTRAINT catalogue_rayons_type_chk CHECK (type_vin IN ('red', 'white', 'rose', 'sparkling', 'dessert', 'fortified')),
  CONSTRAINT catalogue_rayons_millesime_chk CHECK (millesime IS NULL OR millesime BETWEEN 1900 AND 2035),
  CONSTRAINT catalogue_rayons_prix_chk CHECK (
    (prix_median IS NULL OR (prix_median > 0 AND prix_median <= 100000))
    AND (prix_min IS NULL OR (prix_min > 0 AND prix_min <= 100000))
    AND (prix_max IS NULL OR (prix_max > 0 AND prix_max <= 100000))
  ),
  CONSTRAINT catalogue_rayons_devise_chk CHECK (devise IS NULL OR devise ~ '^[A-Z]{3}$'),
  CONSTRAINT catalogue_rayons_ean_chk CHECK (ean13 IS NULL OR ean13 ~ '^[0-9]{8,14}$'),
  CONSTRAINT catalogue_rayons_obs_chk CHECK (nb_observations >= 1)
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_catalogue_rayons_ean13
  ON public.catalogue_rayons_communautaire (ean13)
  WHERE ean13 IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_catalogue_rayons_derniere_vue
  ON public.catalogue_rayons_communautaire (vu_derniere_fois DESC);

ALTER TABLE public.catalogue_rayons_communautaire ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.catalogue_rayons_communautaire FROM anon, public;
REVOKE INSERT, UPDATE, DELETE ON public.catalogue_rayons_communautaire FROM authenticated;
GRANT SELECT ON public.catalogue_rayons_communautaire TO authenticated;
GRANT ALL ON public.catalogue_rayons_communautaire TO service_role;

DROP POLICY IF EXISTS "Lecture catalogue rayons authentifiés" ON public.catalogue_rayons_communautaire;
CREATE POLICY "Lecture catalogue rayons authentifiés"
  ON public.catalogue_rayons_communautaire
  FOR SELECT
  TO authenticated
  USING (true);

-- Recherche instantanée par code-barres EAN-13 (20 ms, 0 € IA).
CREATE OR REPLACE FUNCTION public.rechercher_vin_rayon_par_ean(p_ean TEXT)
RETURNS TABLE (
  cle_vin TEXT,
  nom TEXT,
  producteur TEXT,
  millesime INTEGER,
  type_vin TEXT,
  appellation TEXT,
  region TEXT,
  pays TEXT,
  cepages JSONB,
  metriques JSONB,
  est_mdd BOOLEAN,
  prix_median NUMERIC,
  prix_min NUMERIC,
  prix_max NUMERIC,
  devise TEXT,
  nb_observations INTEGER,
  ean13 TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_clean TEXT := regexp_replace(coalesce(p_ean, ''), '[^0-9]', '', 'g');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;
  IF length(v_clean) < 8 OR length(v_clean) > 14 THEN
    RETURN;
  END IF;
  RETURN QUERY
  SELECT c.cle_vin, c.nom, c.producteur, c.millesime, c.type_vin, c.appellation,
         c.region, c.pays, c.cepages, c.metriques, c.est_mdd,
         c.prix_median, c.prix_min, c.prix_max, c.devise, c.nb_observations, c.ean13
  FROM public.catalogue_rayons_communautaire c
  WHERE c.ean13 = v_clean
  LIMIT 1;
END;
$$;

REVOKE ALL ON FUNCTION public.rechercher_vin_rayon_par_ean(TEXT) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.rechercher_vin_rayon_par_ean(TEXT) TO authenticated, service_role;

-- Associe un code-barres EAN-13 et/ou une empreinte visuelle compacte (48 floats) à un vin observé en rayon.
CREATE OR REPLACE FUNCTION public.enrichir_catalogue_rayon_client(
  p_cle_vin TEXT,
  p_nom TEXT,
  p_producteur TEXT DEFAULT NULL,
  p_millesime INTEGER DEFAULT NULL,
  p_type_vin TEXT DEFAULT 'red',
  p_appellation TEXT DEFAULT NULL,
  p_region TEXT DEFAULT NULL,
  p_pays TEXT DEFAULT NULL,
  p_cepages JSONB DEFAULT '[]'::jsonb,
  p_metriques JSONB DEFAULT NULL,
  p_est_mdd BOOLEAN DEFAULT FALSE,
  p_prix NUMERIC DEFAULT NULL,
  p_devise TEXT DEFAULT NULL,
  p_ean13 TEXT DEFAULT NULL,
  p_empreinte JSONB DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_cle TEXT := left(trim(coalesce(p_cle_vin, '')), 220);
  v_nom TEXT := left(trim(coalesce(p_nom, '')), 180);
  v_type TEXT := CASE WHEN p_type_vin IN ('red', 'white', 'rose', 'sparkling', 'dessert', 'fortified') THEN p_type_vin ELSE 'red' END;
  v_ean TEXT := NULLIF(regexp_replace(coalesce(p_ean13, ''), '[^0-9]', '', 'g'), '');
  v_dev TEXT := CASE WHEN p_devise ~ '^[A-Z]{3}$' THEN p_devise ELSE NULL END;
  v_prix NUMERIC(8, 2) := CASE WHEN p_prix IS NOT NULL AND p_prix > 0 AND p_prix <= 100000 THEN round(p_prix::numeric, 2) ELSE NULL END;
  v_emp JSONB := CASE WHEN p_empreinte IS NOT NULL AND jsonb_typeof(p_empreinte) = 'array' AND jsonb_array_length(p_empreinte) = 48 THEN p_empreinte ELSE NULL END;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;
  IF length(v_cle) < 3 OR length(v_nom) < 1 THEN
    RETURN FALSE;
  END IF;
  IF v_ean IS NOT NULL AND (length(v_ean) < 8 OR length(v_ean) > 14) THEN
    v_ean := NULL;
  END IF;

  INSERT INTO public.catalogue_rayons_communautaire (
    cle_vin, nom, producteur, millesime, type_vin, appellation, region, pays,
    cepages, metriques, est_mdd, prix_median, prix_min, prix_max, devise,
    nb_observations, ean13, empreinte_visuelle, vu_premiere_fois, vu_derniere_fois
  )
  VALUES (
    v_cle, v_nom, NULLIF(left(trim(coalesce(p_producteur, '')), 140), ''),
    CASE WHEN p_millesime BETWEEN 1900 AND 2035 THEN p_millesime ELSE NULL END,
    v_type, NULLIF(left(trim(coalesce(p_appellation, '')), 120), ''),
    NULLIF(left(trim(coalesce(p_region, '')), 100), ''),
    NULLIF(left(trim(coalesce(p_pays, '')), 80), ''),
    CASE WHEN jsonb_typeof(coalesce(p_cepages, '[]'::jsonb)) = 'array' THEN coalesce(p_cepages, '[]'::jsonb) ELSE '[]'::jsonb END,
    CASE WHEN p_metriques IS NOT NULL AND jsonb_typeof(p_metriques) = 'object' THEN p_metriques ELSE NULL END,
    coalesce(p_est_mdd, FALSE),
    v_prix, v_prix, v_prix, v_dev,
    1, v_ean, v_emp, now(), now()
  )
  ON CONFLICT (cle_vin) DO UPDATE SET
    producteur = COALESCE(public.catalogue_rayons_communautaire.producteur, EXCLUDED.producteur),
    appellation = COALESCE(public.catalogue_rayons_communautaire.appellation, EXCLUDED.appellation),
    region = COALESCE(public.catalogue_rayons_communautaire.region, EXCLUDED.region),
    pays = COALESCE(public.catalogue_rayons_communautaire.pays, EXCLUDED.pays),
    cepages = CASE WHEN jsonb_array_length(public.catalogue_rayons_communautaire.cepages) = 0 THEN EXCLUDED.cepages ELSE public.catalogue_rayons_communautaire.cepages END,
    metriques = COALESCE(public.catalogue_rayons_communautaire.metriques, EXCLUDED.metriques),
    est_mdd = public.catalogue_rayons_communautaire.est_mdd OR EXCLUDED.est_mdd,
    prix_median = CASE
      WHEN EXCLUDED.prix_median IS NULL THEN public.catalogue_rayons_communautaire.prix_median
      WHEN public.catalogue_rayons_communautaire.prix_median IS NULL THEN EXCLUDED.prix_median
      WHEN public.catalogue_rayons_communautaire.devise IS NOT NULL AND EXCLUDED.devise IS NOT NULL AND public.catalogue_rayons_communautaire.devise <> EXCLUDED.devise THEN public.catalogue_rayons_communautaire.prix_median
      ELSE round((public.catalogue_rayons_communautaire.prix_median * 0.7 + EXCLUDED.prix_median * 0.3)::numeric, 2)
    END,
    prix_min = CASE
      WHEN EXCLUDED.prix_min IS NULL THEN public.catalogue_rayons_communautaire.prix_min
      WHEN public.catalogue_rayons_communautaire.prix_min IS NULL THEN EXCLUDED.prix_min
      WHEN public.catalogue_rayons_communautaire.devise IS NOT NULL AND EXCLUDED.devise IS NOT NULL AND public.catalogue_rayons_communautaire.devise <> EXCLUDED.devise THEN public.catalogue_rayons_communautaire.prix_min
      ELSE LEAST(public.catalogue_rayons_communautaire.prix_min, EXCLUDED.prix_min)
    END,
    prix_max = CASE
      WHEN EXCLUDED.prix_max IS NULL THEN public.catalogue_rayons_communautaire.prix_max
      WHEN public.catalogue_rayons_communautaire.prix_max IS NULL THEN EXCLUDED.prix_max
      WHEN public.catalogue_rayons_communautaire.devise IS NOT NULL AND EXCLUDED.devise IS NOT NULL AND public.catalogue_rayons_communautaire.devise <> EXCLUDED.devise THEN public.catalogue_rayons_communautaire.prix_max
      ELSE GREATEST(public.catalogue_rayons_communautaire.prix_max, EXCLUDED.prix_max)
    END,
    devise = COALESCE(public.catalogue_rayons_communautaire.devise, EXCLUDED.devise),
    ean13 = COALESCE(public.catalogue_rayons_communautaire.ean13, EXCLUDED.ean13),
    empreinte_visuelle = COALESCE(public.catalogue_rayons_communautaire.empreinte_visuelle, EXCLUDED.empreinte_visuelle),
    nb_observations = public.catalogue_rayons_communautaire.nb_observations + 1,
    vu_derniere_fois = now();

  RETURN TRUE;
EXCEPTION WHEN unique_violation THEN
  -- Si cet EAN est déjà rattaché à une autre entrée, on ignore silencieusement l'EAN sans échouer.
  RETURN FALSE;
END;
$$;

REVOKE ALL ON FUNCTION public.enrichir_catalogue_rayon_client(
  TEXT, TEXT, TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, JSONB, JSONB, BOOLEAN, NUMERIC, TEXT, TEXT, JSONB
) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.enrichir_catalogue_rayon_client(
  TEXT, TEXT, TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, JSONB, JSONB, BOOLEAN, NUMERIC, TEXT, TEXT, JSONB
) TO authenticated, service_role;
