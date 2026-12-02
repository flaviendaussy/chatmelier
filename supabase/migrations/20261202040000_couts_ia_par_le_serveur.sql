-- =============================================================================
-- Les coûts de l'IA écrits par le serveur (audit 1.2, lot 1)
-- =============================================================================
-- L'app écrivait seule chaque appel payé dans `ai_cost_events` : une app ancienne, coupée ou
-- trafiquée laissait l'IA sans facture. Les fonctions IA (bloc `tool/fonctions/bloc_garde_ia.ts`)
-- écrivent désormais leurs coûts elles-mêmes, par `noter_couts_ia`, quand
-- `app_config.couts_par_le_serveur` vaut vrai, et rendent les `event_id` : l'app 1.17 les garde
-- pour ses statistiques sans les renvoyer (la table refuse déjà un `event_id` en double).
--
-- Éteint ici : tant que des 1.16 tournent, elles écriraient chaque appel une seconde fois, sous
-- leur propre identifiant. À rallumer quand plus personne n'est en 1.16 (A_FAIRE).
--
-- Le prix vient de `tarifs_ia` (`cout_ia_usd`, migration 051), plus 0,014 $ par requête de
-- recherche Google comme dans l'app ; la console applique la franchise mensuelle.
-- =============================================================================

INSERT INTO public.app_config (cle, valeur) VALUES ('couts_par_le_serveur', 'false'::jsonb)
ON CONFLICT (cle) DO NOTHING;

CREATE OR REPLACE FUNCTION public.noter_couts_ia(p_user UUID, p_client JSONB, p_couts JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ids  JSONB := '[]'::jsonb;
  v_c    JSONB;
  v_id   UUID;
  v_usd  NUMERIC;
  v_plateforme TEXT := CASE WHEN p_client ->> 'plateforme' IN ('android', 'ios', 'web') THEN p_client ->> 'plateforme' ELSE 'other' END;
BEGIN
  IF p_user IS NULL OR jsonb_typeof(p_couts) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'couts_illisibles';
  END IF;
  FOR v_c IN SELECT * FROM jsonb_array_elements(p_couts) LOOP
    v_id := gen_random_uuid();
    v_usd := coalesce(public.cout_ia_usd(left(coalesce(v_c ->> 'modele', 'inconnu'), 80),
                                         greatest(coalesce((v_c ->> 'entree')::int, 0), 0),
                                         greatest(coalesce((v_c ->> 'sortie')::int, 0), 0), now()), 0)
           + CASE WHEN (v_c ->> 'recherche')::boolean THEN 0.014 * greatest(coalesce((v_c ->> 'requetes')::int, 0), 1) ELSE 0 END;
    -- Les bornes de la table (un appel à 5 $ ou plus, 5 millions de jetons : une erreur, pas un coût).
    v_usd := least(v_usd, 4.999999);
    INSERT INTO public.ai_cost_events (event_id, user_id, occurred_at, platform, app_version, build_mode, feature, model,
                                       prompt_tokens, output_tokens, grounded, cost_usd, cost_eur)
    VALUES (v_id, p_user, now(), v_plateforme, nullif(p_client ->> 'version', ''), coalesce(nullif(p_client ->> 'build', ''), 'release'),
            left(coalesce(v_c ->> 'fonction', 'ia'), 60), left(coalesce(v_c ->> 'modele', 'inconnu'), 80),
            least(greatest(coalesce((v_c ->> 'entree')::int, 0), 0), 5000000), least(greatest(coalesce((v_c ->> 'sortie')::int, 0), 0), 5000000),
            coalesce((v_c ->> 'recherche')::boolean, false), round(v_usd, 6), round(v_usd * 0.92, 6));
    v_ids := v_ids || to_jsonb(v_id::text);
  END LOOP;
  RETURN v_ids;
END;
$$;

REVOKE ALL ON FUNCTION public.noter_couts_ia(UUID, JSONB, JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.noter_couts_ia(UUID, JSONB, JSONB) TO service_role;
