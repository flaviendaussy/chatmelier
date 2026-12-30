-- AR V14 (« Œil bionique ») : Recherche visuelle HNSW `pgvector` + sync catalogue compact 2 500 vins
-- 1. `rechercher_vins_rayon_par_vecteur` : recherche cosinus HNSW sur `vecteur_visuel` (usage secondaire
--    de confirmation / reranking aux côtés de l'OCR, jamais autonome).
-- 2. `charger_catalogue_rayon_compact` : synchronise jusqu'à 2 500 vins fiables (y compris sans
--    empreinte visuelle pour la reconnaissance OCR locale hors-ligne en supermarché sans 4G).
-- Idempotente.

CREATE OR REPLACE FUNCTION public.rechercher_vins_rayon_par_vecteur(
  p_vecteur JSONB,
  p_limit INTEGER DEFAULT 5,
  p_seuil REAL DEFAULT 0.88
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
  score_visuel REAL
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_vec public.vector(48);
  v_lim INTEGER := LEAST(GREATEST(COALESCE(p_limit, 5), 1), 15);
  v_seuil REAL := GREATEST(LEAST(COALESCE(p_seuil, 0.88), 0.999), 0.50);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;
  v_vec := public.jsonb_vers_vector48(p_vecteur);
  IF v_vec IS NULL THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT c.cle_vin,
         c.nom,
         c.producteur,
         c.millesime,
         c.type_vin,
         c.appellation,
         c.region,
         c.pays,
         c.cepages,
         c.metriques,
         c.est_mdd,
         c.prix_median,
         c.prix_min,
         c.devise,
         c.nb_observations,
         (1.0 - (c.vecteur_visuel <=> v_vec))::REAL AS score_visuel
  FROM public.catalogue_rayons_communautaire c
  WHERE c.vecteur_visuel IS NOT NULL
    AND public.est_nom_vin_rayon_fiable(c.nom, c.producteur)
    AND (1.0 - (c.vecteur_visuel <=> v_vec)) >= v_seuil
  ORDER BY c.vecteur_visuel <=> v_vec ASC, c.nb_observations DESC
  LIMIT v_lim;
END;
$$;

REVOKE ALL ON FUNCTION public.rechercher_vins_rayon_par_vecteur(JSONB, INTEGER, REAL) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.rechercher_vins_rayon_par_vecteur(JSONB, INTEGER, REAL) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.charger_catalogue_rayon_compact(
  p_limit INTEGER DEFAULT 2500,
  p_devise TEXT DEFAULT NULL,
  p_pays TEXT DEFAULT NULL,
  p_depuis TIMESTAMPTZ DEFAULT NULL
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
  v_lim INTEGER := LEAST(GREATEST(COALESCE(p_limit, 2500), 1), 2500);
  v_dev TEXT := CASE WHEN p_devise ~ '^[A-Za-z]{3}$' THEN upper(p_devise) ELSE NULL END;
  v_pays TEXT := NULLIF(trim(coalesce(p_pays, '')), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise';
  END IF;

  RETURN QUERY
  SELECT c.cle_vin,
         c.nom,
         c.producteur,
         c.millesime,
         c.type_vin,
         c.appellation,
         c.region,
         c.pays,
         c.cepages,
         c.metriques,
         c.est_mdd,
         c.prix_median,
         c.prix_min,
         c.devise,
         c.nb_observations,
         c.empreinte_visuelle,
         c.vu_derniere_fois
  FROM public.catalogue_rayons_communautaire c
  WHERE public.est_nom_vin_rayon_fiable(c.nom, c.producteur)
    AND (p_depuis IS NULL OR c.vu_derniere_fois >= p_depuis)
  ORDER BY
    CASE
      WHEN v_dev IS NOT NULL AND c.devise = v_dev THEN 0
      WHEN v_pays IS NOT NULL AND lower(coalesce(c.pays, '')) = lower(v_pays) THEN 1
      ELSE 2
    END ASC,
    c.nb_observations DESC,
    c.vu_derniere_fois DESC
  LIMIT v_lim;
END;
$$;

REVOKE ALL ON FUNCTION public.charger_catalogue_rayon_compact(INTEGER, TEXT, TEXT, TIMESTAMPTZ) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.charger_catalogue_rayon_compact(INTEGER, TEXT, TEXT, TIMESTAMPTZ) TO authenticated, service_role;
