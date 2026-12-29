-- AR V11 : Hygiène stricte du cache visuel collectif des rayons
-- 1. Fonction pure `est_nom_vin_rayon_fiable` rejetant les noms génériques/tronqués (« Chateau », « White Wine », « Bandol » seul) ;
-- 2. Nettoyage idempotent des lignes déjà polluées dans `catalogue_rayons_communautaire` ;
-- 3. Filtrage à l'écriture (`enrichir_catalogue_rayon_client`) et à la lecture (`charger_empreintes_rayons_populaires`).
-- Idempotente.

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
    'grand cru', 'premier cru', 'appellation controlee'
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

-- Purge les lignes génériques / tronquées déjà mémorisées dans le catalogue collectif.
DELETE FROM public.catalogue_rayons_communautaire
 WHERE NOT public.est_nom_vin_rayon_fiable(nom, producteur);

-- Met à jour `enrichir_catalogue_rayon_client` pour refuser les noms génériques/incomplets.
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
  IF NOT public.est_nom_vin_rayon_fiable(v_nom, p_producteur) THEN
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

-- Met à jour `charger_empreintes_rayons_populaires` pour ne renvoyer que les entrées fiables.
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
    AND public.est_nom_vin_rayon_fiable(c.nom, c.producteur)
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
