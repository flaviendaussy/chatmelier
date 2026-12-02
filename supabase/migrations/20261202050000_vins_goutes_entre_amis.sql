-- 20261202050000 · Les vins goûtés d'un ami, pour le radar de la table (02/12).
--
-- La maquette « table en quatre temps » (validée par Flavien le 02/12) : dans le radar détaillé, chacun en nuage
-- avec ses vins goûtés, « puisque les vins goûtés se partagent entre amis » (sa décision du 02/12). Jusqu'ici,
-- `tasting_log` n'est lisible que par les membres d'une cave : rien ne passait d'un ami à l'autre.
--
-- Cette fonction rend, à la personne connectée, les dégustations notées de l'un de ses amis — le strict
-- nécessaire pour placer chaque vin sur le radar : le vin (nom, producteur, millésime, couleur, origine,
-- cépages, élevage), la note, la date, le cœur. Jamais ses notes écrites, le lieu, les convives, la photo,
-- ni le propriétaire de la bouteille. Rien pour un compte anonyme, un non-ami ou une personne bloquée (dans un
-- sens ou dans l'autre), et rien des 48 dernières heures : la note d'un vin bu ensemble attend la sienne
-- (`NoteMasquee.fenetre`). Les 80 dernières, une bouteille défectueuse en moins.
--
-- Envoyée par supabase-deploy.yml, après la 083 (`sont_amis`, `est_bloque`, `est_anonyme`). Idempotente.
--
-- Vérification : SELECT public.vins_goutes_d_un_ami(gen_random_uuid());   -- [] dans le SQL Editor (aucune session)

CREATE OR REPLACE FUNCTION public.vins_goutes_d_un_ami(p_ami UUID)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT COALESCE(jsonb_agg(x.ligne ORDER BY x.quand DESC), '[]'::jsonb)
    FROM (
      SELECT t.consumed_at AS quand,
             jsonb_build_object(
               'id', t.id,
               'wine_id', t.wine_id,
               'rating', t.rating,
               'rating_scale', t.rating_scale,
               'consumed_at', t.consumed_at,
               'is_favorite', t.is_favorite,
               'wines', jsonb_build_object(
                 'name', w.name, 'producer', w.producer, 'vintage', w.vintage, 'wine_type', w.wine_type,
                 'country', w.country, 'region', w.region, 'sub_region', w.sub_region, 'appellation', w.appellation,
                 'classification', w.classification, 'grapes', w.grapes, 'alcohol_pct', w.alcohol_pct,
                 'barrel_aging', w.barrel_aging, 'elevage_type', w.elevage_type, 'elevage_months', w.elevage_months)
             ) AS ligne
        FROM tasting_log t
        JOIN wines w ON w.id = t.wine_id
       WHERE auth.uid() IS NOT NULL
         AND NOT public.est_anonyme()
         AND p_ami IS NOT NULL
         AND p_ami <> auth.uid()
         AND public.sont_amis(auth.uid(), p_ami)
         AND NOT public.est_bloque(auth.uid(), p_ami)
         AND t.user_id = p_ami
         AND t.rating IS NOT NULL
         AND t.fault IS NULL
         AND t.consumed_at < now() - interval '48 hours'
       ORDER BY t.consumed_at DESC
       LIMIT 80
    ) x;
$$;
REVOKE ALL ON FUNCTION public.vins_goutes_d_un_ami(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.vins_goutes_d_un_ami(UUID) TO authenticated;

SELECT CASE WHEN to_regprocedure('public.vins_goutes_d_un_ami(uuid)') IS NOT NULL
             AND NOT has_function_privilege('anon', 'public.vins_goutes_d_un_ami(uuid)', 'EXECUTE')
            THEN 'tout est en place' ELSE '❌ À REGARDER' END AS etat;
