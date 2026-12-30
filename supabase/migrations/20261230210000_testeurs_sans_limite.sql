-- Un testeur peut être dispensé des limites du jour sans devenir administrateur.
--
-- Jusqu'ici, `consommer_quota_ia` ne dispensait que les administrateurs. Or un administrateur ouvre aussi la
-- console : les prénoms, les retours, les réglages, les accès des autres. Un testeur qui essaie la Loupe AR
-- n'a besoin que de la dispense.
--
-- L'accès anticipé `sans_limite` (table `acces_fonctionnalites`, 20261226160000) la donne. Il s'offre et se
-- retire dans la console, sur la fiche de la personne ; `admin_definir_fonctionnalite` refuse tout autre que
-- l'administrateur, et personne ne peut écrire directement dans la table.
--
-- Une session anonyme garde toujours ses limites. Signature, retour et droits de la fonction sont inchangés.
-- Idempotente.

CREATE OR REPLACE FUNCTION public.consommer_quota_ia(p_fonction TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid     UUID := auth.uid();
  v_anonyme BOOLEAN := public.est_anonyme();
  v_config  JSONB;
  v_limite  INTEGER;
  v_n       INTEGER;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('autorise', false, 'raison', 'sans_session');
  END IF;
  IF p_fonction IS NULL OR length(p_fonction) NOT BETWEEN 1 AND 40 THEN
    RETURN jsonb_build_object('autorise', false, 'raison', 'fonction_invalide');
  END IF;
  -- Les administrateurs ne sont pas limités (bancs d'essai, démonstrations).
  IF public.est_admin() THEN
    RETURN jsonb_build_object('autorise', true, 'restant', NULL);
  END IF;
  -- Ni les testeurs à qui l'administrateur a offert `sans_limite`.
  IF NOT v_anonyme AND EXISTS (
    SELECT 1 FROM public.acces_fonctionnalites a
     WHERE a.user_id = v_uid AND a.fonctionnalite = 'sans_limite'
  ) THEN
    RETURN jsonb_build_object('autorise', true, 'restant', NULL);
  END IF;

  SELECT c.valeur INTO v_config FROM public.app_config c WHERE c.cle = 'quotas_ia';
  v_limite := coalesce(
    (v_config -> p_fonction ->> CASE WHEN v_anonyme THEN 'anonyme' ELSE 'compte' END)::int,
    (v_config -> 'defaut' ->> CASE WHEN v_anonyme THEN 'anonyme' ELSE 'compte' END)::int,
    CASE WHEN v_anonyme THEN 5 ELSE 30 END);

  INSERT INTO public.quotas_ia AS q (user_id, jour, fonction, n)
  VALUES (v_uid, current_date, p_fonction, 1)
  ON CONFLICT (user_id, jour, fonction) DO UPDATE SET n = q.n + 1
  RETURNING q.n INTO v_n;

  IF v_n > v_limite THEN
    RETURN jsonb_build_object('autorise', false, 'raison', 'limite', 'limite', v_limite,
                              'anonyme', v_anonyme, 'restant', 0);
  END IF;
  RETURN jsonb_build_object('autorise', true, 'limite', v_limite, 'anonyme', v_anonyme,
                            'restant', v_limite - v_n);
END;
$$;

REVOKE ALL ON FUNCTION public.consommer_quota_ia(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.consommer_quota_ia(TEXT) TO authenticated;
