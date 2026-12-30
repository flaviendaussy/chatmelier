-- AR V13 : Fondations Postgres `pgvector` (HNSW) + `pg_trgm` (GIN) pour le catalogue collectif des rayons
-- 1. Active `vector` (déjà installé dans `public`) et `pg_trgm` ;
-- 2. Ajoute `vecteur_visuel public.vector(48)` + index HNSW cosinus + index trigramme GIN ;
-- 3. Backfill idempotent depuis `empreinte_visuelle` via `jsonb_vers_vector48` ;
-- 4. Met à jour `enrichir_catalogue_rayon_client` (exacte même signature & droits) pour synchroniser `vecteur_visuel` ;
-- 5. Ajoute la RPC `rechercher_vins_rayon_par_texte` (recherche floue serveur < 5 ms, zéro bruit).
-- Idempotente.

CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;

ALTER TABLE public.catalogue_rayons_communautaire
  ADD COLUMN IF NOT EXISTS vecteur_visuel public.vector(48);

CREATE OR REPLACE FUNCTION public.jsonb_vers_vector48(p_emp JSONB)
RETURNS public.vector(48)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_txt TEXT;
BEGIN
  IF p_emp IS NULL OR jsonb_typeof(p_emp) <> 'array' OR jsonb_array_length(p_emp) <> 48 THEN
    RETURN NULL;
  END IF;
  SELECT '[' || string_agg((elem.value #>> '{}'), ',' ORDER BY elem.ord) || ']'
    INTO v_txt
    FROM jsonb_array_elements(p_emp) WITH ORDINALITY AS elem(value, ord);
  IF v_txt IS NULL THEN
    RETURN NULL;
  END IF;
  RETURN v_txt::public.vector(48);
EXCEPTION WHEN others THEN
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.jsonb_vers_vector48(JSONB) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.jsonb_vers_vector48(JSONB) TO service_role;

-- Backfill idempotent des vecteurs déjà stockés en JSONB.
UPDATE public.catalogue_rayons_communautaire
   SET vecteur_visuel = public.jsonb_vers_vector48(empreinte_visuelle)
 WHERE vecteur_visuel IS NULL
   AND empreinte_visuelle IS NOT NULL
   AND jsonb_typeof(empreinte_visuelle) = 'array'
   AND jsonb_array_length(empreinte_visuelle) = 48;

CREATE INDEX IF NOT EXISTS idx_catalogue_rayons_vecteur_hnsw
  ON public.catalogue_rayons_communautaire
  USING hnsw (vecteur_visuel public.vector_cosine_ops)
  WHERE vecteur_visuel IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_catalogue_rayons_trgm
  ON public.catalogue_rayons_communautaire
  USING gin ((coalesce(producteur, '') || ' ' || nom) public.gin_trgm_ops);

-- Met à jour `enrichir_catalogue_rayon_client` pour garder `vecteur_visuel` synchronisé.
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
  v_vec public.vector(48) := public.jsonb_vers_vector48(v_emp);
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
    nb_observations, ean13, empreinte_visuelle, vecteur_visuel, vu_premiere_fois, vu_derniere_fois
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
    1, v_ean, v_emp, v_vec, now(), now()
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
    vecteur_visuel = CASE
      WHEN EXCLUDED.empreinte_visuelle IS NULL THEN public.catalogue_rayons_communautaire.vecteur_visuel
      ELSE public.jsonb_vers_vector48(
        public.fusionner_empreintes_rayon(public.catalogue_rayons_communautaire.empreinte_visuelle, EXCLUDED.empreinte_visuelle)
      )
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

-- Recherche textuelle floue trigramme (`pg_trgm`) sur les vins fiables du catalogue collectif.
CREATE OR REPLACE FUNCTION public.rechercher_vins_rayon_par_texte(
  p_requete TEXT,
  p_limit INTEGER DEFAULT 5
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
  score_similarite REAL
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_req TEXT := left(trim(coalesce(p_requete, '')), 180);
  v_lim INTEGER := LEAST(GREATEST(COALESCE(p_limit, 5), 1), 20);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;
  IF length(v_req) < 3 THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT c.cle_vin, c.nom, c.producteur, c.millesime, c.type_vin, c.appellation,
         c.region, c.pays, c.cepages, c.metriques, c.est_mdd,
         c.prix_median, c.prix_min, c.devise, c.nb_observations,
         public.similarity(coalesce(c.producteur, '') || ' ' || c.nom, v_req) AS score_similarite
  FROM public.catalogue_rayons_communautaire c
  WHERE public.est_nom_vin_rayon_fiable(c.nom, c.producteur)
    AND public.similarity(coalesce(c.producteur, '') || ' ' || c.nom, v_req) >= 0.32
  ORDER BY score_similarite DESC, c.nb_observations DESC
  LIMIT v_lim;
END;
$$;

REVOKE ALL ON FUNCTION public.rechercher_vins_rayon_par_texte(TEXT, INTEGER) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.rechercher_vins_rayon_par_texte(TEXT, INTEGER) TO authenticated, service_role;
