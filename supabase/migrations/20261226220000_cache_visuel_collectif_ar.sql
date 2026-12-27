-- Rayon AR V6 : Cache visuel collectif (« Shazam d'étiquettes » cross-utilisateurs)
-- 1. Index dédié aux empreintes 48 floats les plus observées ;
-- 2. RPC `charger_empreintes_rayons_populaires` (préchargement compact ~90 Ko, delta incrémental `p_depuis`, 0 PII) ;
-- 3. Moyenne mobile L2 des empreintes dans `enrichir_catalogue_rayon_client` : chaque nouveau scan d'un autre
--    utilisateur affine l'empreinte collective au lieu de figer la toute première observation !
-- Idempotente.

CREATE INDEX IF NOT EXISTS idx_catalogue_rayons_empreintes_pop
  ON public.catalogue_rayons_communautaire (nb_observations DESC, vu_derniere_fois DESC)
  WHERE empreinte_visuelle IS NOT NULL;

-- Moyenne pondérée L2 (0,75 ancienne + 0,25 nouvelle) de deux empreintes 48 floats.
CREATE OR REPLACE FUNCTION public.fusionner_empreintes_rayon(p_ancienne JSONB, p_nouvelle JSONB)
RETURNS JSONB
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_vals NUMERIC[] := ARRAY[]::NUMERIC[];
  v_norm NUMERIC := 0;
  v_i INTEGER;
  v_a NUMERIC;
  v_b NUMERIC;
  v_m NUMERIC;
  v_out JSONB := '[]'::jsonb;
BEGIN
  IF p_nouvelle IS NULL OR jsonb_typeof(p_nouvelle) <> 'array' OR jsonb_array_length(p_nouvelle) <> 48 THEN
    RETURN p_ancienne;
  END IF;
  IF p_ancienne IS NULL OR jsonb_typeof(p_ancienne) <> 'array' OR jsonb_array_length(p_ancienne) <> 48 THEN
    RETURN p_nouvelle;
  END IF;

  FOR v_i IN 0..47 LOOP
    v_a := COALESCE((p_ancienne ->> v_i)::numeric, 0);
    v_b := COALESCE((p_nouvelle ->> v_i)::numeric, 0);
    v_m := v_a * 0.75 + v_b * 0.25;
    v_vals := array_append(v_vals, v_m);
    v_norm := v_norm + (v_m * v_m);
  END LOOP;

  IF v_norm <= 1e-9 THEN
    RETURN p_ancienne;
  END IF;
  v_norm := sqrt(v_norm);

  FOR v_i IN 1..48 LOOP
    v_out := v_out || to_jsonb(round((v_vals[v_i] / v_norm)::numeric, 4));
  END LOOP;
  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.fusionner_empreintes_rayon(JSONB, JSONB) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.fusionner_empreintes_rayon(JSONB, JSONB) TO service_role;

-- Met à jour `enrichir_catalogue_rayon_client` pour raffiner l'empreinte collective par moyenne mobile L2.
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
  IF length(v_cle) < 3 OR length(v_nom) < 3 THEN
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
    empreinte_visuelle = CASE
      WHEN EXCLUDED.empreinte_visuelle IS NULL THEN public.catalogue_rayons_communautaire.empreinte_visuelle
      ELSE public.fusionner_empreintes_rayon(public.catalogue_rayons_communautaire.empreinte_visuelle, EXCLUDED.empreinte_visuelle)
    END,
    nb_observations = public.catalogue_rayons_communautaire.nb_observations + 1,
    vu_derniere_fois = now();

  RETURN TRUE;
EXCEPTION WHEN unique_violation THEN
  RETURN FALSE;
END;
$$;

REVOKE ALL ON FUNCTION public.enrichir_catalogue_rayon_client(
  TEXT, TEXT, TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, JSONB, JSONB, BOOLEAN, NUMERIC, TEXT, TEXT, JSONB
) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.enrichir_catalogue_rayon_client(
  TEXT, TEXT, TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, JSONB, JSONB, BOOLEAN, NUMERIC, TEXT, TEXT, JSONB
) TO authenticated, service_role;

-- Télécharge le lot compact des empreintes collectives les plus observées pour reconnaissance
-- locale < 1 ms en Loupe AR (et rafraîchissement incrémental via `p_depuis`), priorisées par
-- devise puis pays afin que les marchés (FR/EUR, UK/GBP, CH/CHF, US/USD...) ne s'évincent pas.
DROP FUNCTION IF EXISTS public.charger_empreintes_rayons_populaires(INTEGER, TIMESTAMPTZ);
CREATE OR REPLACE FUNCTION public.charger_empreintes_rayons_populaires(
  p_limit INTEGER DEFAULT 400,
  p_depuis TIMESTAMPTZ DEFAULT NULL,
  p_devise TEXT DEFAULT NULL,
  p_pays TEXT DEFAULT NULL
)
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
  devise TEXT,
  nb_observations INTEGER,
  empreinte_visuelle JSONB,
  vu_derniere_fois TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_lim INTEGER := LEAST(GREATEST(COALESCE(p_limit, 400), 1), 600);
  v_dev TEXT := CASE WHEN p_devise ~ '^[A-Z]{3}$' THEN p_devise ELSE NULL END;
  v_pays TEXT := NULLIF(left(trim(coalesce(p_pays, '')), 80), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;

  RETURN QUERY
  SELECT c.cle_vin, c.nom, c.producteur, c.millesime, c.type_vin, c.appellation,
         c.region, c.pays, c.cepages, c.metriques, c.est_mdd,
         c.prix_median, c.prix_min, c.devise, c.nb_observations,
         c.empreinte_visuelle, c.vu_derniere_fois
  FROM public.catalogue_rayons_communautaire c
  WHERE c.empreinte_visuelle IS NOT NULL
    AND jsonb_typeof(c.empreinte_visuelle) = 'array'
    AND jsonb_array_length(c.empreinte_visuelle) = 48
    AND (p_depuis IS NULL OR c.vu_derniere_fois > p_depuis)
  ORDER BY
    CASE WHEN v_dev IS NOT NULL AND c.devise = v_dev THEN 0 ELSE 1 END,
    CASE WHEN v_pays IS NOT NULL AND lower(coalesce(c.pays, '')) = lower(v_pays) THEN 0 ELSE 1 END,
    c.nb_observations DESC,
    c.vu_derniere_fois DESC
  LIMIT v_lim;
END;
$$;

REVOKE ALL ON FUNCTION public.charger_empreintes_rayons_populaires(INTEGER, TIMESTAMPTZ, TEXT, TEXT) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.charger_empreintes_rayons_populaires(INTEGER, TIMESTAMPTZ, TEXT, TEXT) TO authenticated, service_role;

-- Correction anti-pollution du catalogue collectif lorsqu'un utilisateur corrige un vin / un prix :
-- décrémente l'ancienne entrée erronée (et la supprime uniquement si nb_observations <= 1),
-- puis crée ou met à jour l'entrée corrigée.
CREATE OR REPLACE FUNCTION public.corriger_vin_rayon_client(
  p_ancienne_cle TEXT,
  p_nouvelle_cle TEXT,
  p_nom TEXT,
  p_producteur TEXT DEFAULT NULL,
  p_millesime INTEGER DEFAULT NULL,
  p_type_vin TEXT DEFAULT 'red',
  p_prix NUMERIC DEFAULT NULL,
  p_devise TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_anc_cle TEXT := left(trim(coalesce(p_ancienne_cle, '')), 220);
  v_nouv_cle TEXT := left(trim(coalesce(p_nouvelle_cle, '')), 220);
  v_nom TEXT := left(trim(coalesce(p_nom, '')), 180);
  v_type TEXT := CASE WHEN p_type_vin IN ('red', 'white', 'rose', 'sparkling', 'dessert', 'fortified') THEN p_type_vin ELSE 'red' END;
  v_dev TEXT := CASE WHEN p_devise ~ '^[A-Z]{3}$' THEN p_devise ELSE NULL END;
  v_prix NUMERIC(8, 2) := CASE WHEN p_prix IS NOT NULL AND p_prix > 0 AND p_prix <= 100000 THEN round(p_prix::numeric, 2) ELSE NULL END;
  v_emp_anc JSONB := NULL;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;
  IF length(v_nouv_cle) < 3 OR length(v_nom) < 3 THEN
    RETURN FALSE;
  END IF;

  IF v_anc_cle <> '' AND v_anc_cle <> v_nouv_cle THEN
    SELECT empreinte_visuelle INTO v_emp_anc
      FROM public.catalogue_rayons_communautaire
     WHERE cle_vin = v_anc_cle;

    DELETE FROM public.catalogue_rayons_communautaire
     WHERE cle_vin = v_anc_cle
       AND nb_observations <= 1;

    UPDATE public.catalogue_rayons_communautaire
       SET nb_observations = GREATEST(0, nb_observations - 1)
     WHERE cle_vin = v_anc_cle
       AND nb_observations > 1;
  END IF;

  INSERT INTO public.catalogue_rayons_communautaire (
    cle_vin, nom, producteur, millesime, type_vin,
    prix_median, prix_min, prix_max, devise,
    nb_observations, empreinte_visuelle, vu_premiere_fois, vu_derniere_fois
  )
  VALUES (
    v_nouv_cle,
    v_nom,
    NULLIF(left(trim(coalesce(p_producteur, '')), 140), ''),
    CASE WHEN p_millesime BETWEEN 1900 AND 2035 THEN p_millesime ELSE NULL END,
    v_type,
    v_prix, v_prix, v_prix, v_dev,
    1, v_emp_anc, now(), now()
  )
  ON CONFLICT (cle_vin) DO UPDATE SET
    nom = EXCLUDED.nom,
    producteur = COALESCE(EXCLUDED.producteur, public.catalogue_rayons_communautaire.producteur),
    millesime = COALESCE(EXCLUDED.millesime, public.catalogue_rayons_communautaire.millesime),
    type_vin = EXCLUDED.type_vin,
    prix_median = CASE
      WHEN EXCLUDED.prix_median IS NULL THEN public.catalogue_rayons_communautaire.prix_median
      WHEN public.catalogue_rayons_communautaire.prix_median IS NULL THEN EXCLUDED.prix_median
      WHEN public.catalogue_rayons_communautaire.devise IS NOT NULL AND EXCLUDED.devise IS NOT NULL AND public.catalogue_rayons_communautaire.devise <> EXCLUDED.devise THEN public.catalogue_rayons_communautaire.prix_median
      ELSE EXCLUDED.prix_median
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
    devise = COALESCE(EXCLUDED.devise, public.catalogue_rayons_communautaire.devise),
    empreinte_visuelle = COALESCE(public.catalogue_rayons_communautaire.empreinte_visuelle, EXCLUDED.empreinte_visuelle),
    vu_derniere_fois = now();

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION public.corriger_vin_rayon_client(TEXT, TEXT, TEXT, TEXT, INTEGER, TEXT, NUMERIC, TEXT) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.corriger_vin_rayon_client(TEXT, TEXT, TEXT, TEXT, INTEGER, TEXT, NUMERIC, TEXT) TO authenticated, service_role;
