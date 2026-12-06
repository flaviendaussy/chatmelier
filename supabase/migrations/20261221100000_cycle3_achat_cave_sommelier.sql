-- Cycle 3 (v1.24 · Compagnon d'achat, Cave proactive & Sommelier IA 2.0) :
--   1. Table public.envies_vins (liste d'envies synchronisée, RLS stricte).
--   2. RPC SECURITY DEFINER public.prix_communautaire_vin(...) : médiane caviste anonymisée
--      par clé canonique (nom + producteur + millésime, format 75 cl), uniquement si >= 5
--      propriétaires distincts non anonymes (+ IQR), quartiles exposés uniquement si >= 10.
--   3. Condition de stockage sur public.cellars (`storage_condition`, `storage_temp_c`) et
--      suivi de bouteille entamée sur public.bottles (`opened_at`, `preservation_mode`).
--   4. Cache partagé public.recits_des_vins indexé par clé canonique `(cle, langue)`.
--   5. Mise à jour RGPD de public.purger_donnees_utilisateur(UUID) et transfert dans
--      public.reprendre_avec_code(TEXT).

-- 1. Liste d'envies synchronisée
CREATE TABLE IF NOT EXISTS public.envies_vins (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  wine_id UUID REFERENCES public.wines(id) ON DELETE SET NULL,
  nom_libre TEXT CHECK (nom_libre IS NULL OR length(nom_libre) <= 200),
  producteur TEXT CHECK (producteur IS NULL OR length(producteur) <= 160),
  millesime INT CHECK (millesime IS NULL OR millesime BETWEEN 1850 AND 2100),
  couleur TEXT CHECK (couleur IS NULL OR length(couleur) <= 40),
  region TEXT CHECK (region IS NULL OR length(region) <= 120),
  source TEXT NOT NULL DEFAULT 'manuel'
    CHECK (source IN ('resto', 'consulter', 'angle_mort', 'chat', 'manuel')),
  note TEXT CHECK (note IS NULL OR length(note) <= 1000),
  prix_cible NUMERIC(10,2) CHECK (prix_cible IS NULL OR (prix_cible >= 0 AND prix_cible <= 100000)),
  devise TEXT NOT NULL DEFAULT 'EUR' CHECK (length(devise) BETWEEN 3 AND 6),
  achete_le TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT envies_vins_identifiable CHECK (
    wine_id IS NOT NULL OR length(trim(coalesce(nom_libre, ''))) > 0
  )
);

CREATE INDEX IF NOT EXISTS envies_vins_user_idx
  ON public.envies_vins(user_id, created_at DESC);

ALTER TABLE public.envies_vins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.envies_vins FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.envies_vins TO authenticated;
GRANT ALL ON TABLE public.envies_vins TO service_role;

DROP POLICY IF EXISTS envies_vins_soi ON public.envies_vins;
CREATE POLICY envies_vins_soi ON public.envies_vins
  FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

-- 2. Indice de prix communautaire anonymisé (privacy-safe : >= 5 propriétaires non anonymes + IQR,
--    quartiles exposés uniquement si >= 10, format 75 cl, matching par clé canonique ou wine_id).
DROP FUNCTION IF EXISTS public.prix_communautaire_vin(UUID);

CREATE OR REPLACE FUNCTION public.prix_communautaire_vin(
  p_wine_id UUID DEFAULT NULL,
  p_nom TEXT DEFAULT NULL,
  p_producteur TEXT DEFAULT NULL,
  p_millesime INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_norm_nom TEXT;
  v_norm_prod TEXT;
  v_millesime INT := p_millesime;
  v_devise TEXT;
  v_n INT;
  v_mediane NUMERIC;
  v_p25 NUMERIC;
  v_p75 NUMERIC;
BEGIN
  -- Réservé aux sessions authentifiées non anonymes (ou service_role en diagnostic interne).
  IF current_user <> 'service_role' AND (auth.uid() IS NULL OR public.est_anonyme()) THEN
    RETURN NULL;
  END IF;

  -- Si seul p_wine_id est fourni, résoudre ses métadonnées pour agréger aussi les fiches
  -- équivalentes créées par d'autres utilisateurs.
  IF p_wine_id IS NOT NULL AND (p_nom IS NULL OR length(trim(p_nom)) = 0) THEN
    SELECT w.name, w.producer, coalesce(v_millesime, w.vintage)
      INTO p_nom, p_producteur, v_millesime
      FROM public.wines w
     WHERE w.id = p_wine_id;
  END IF;

  v_norm_nom := trim(regexp_replace(
    translate(lower(coalesce(p_nom, '')),
      'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
      'aaaaaaceeeeiiiinooooouuuuyy'),
    '[^a-z0-9]+', ' ', 'g'
  ));
  v_norm_prod := trim(regexp_replace(
    translate(lower(coalesce(p_producteur, '')),
      'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
      'aaaaaaceeeeiiiinooooouuuuyy'),
    '[^a-z0-9]+', ' ', 'g'
  ));

  IF p_wine_id IS NULL AND length(v_norm_nom) < 3 THEN
    RETURN NULL;
  END IF;

  -- Passe unique : filtrage vins correspondants + format 75 cl + propriétaires non anonymes +
  -- devise dominante (>= 5 propriétaires distincts) + médiane par propriétaire + filtre IQR Tukey.
  WITH vins_cibles AS (
    SELECT w.id
    FROM public.wines w
    WHERE (p_wine_id IS NOT NULL AND w.id = p_wine_id)
       OR (
         length(v_norm_nom) >= 3
         AND trim(regexp_replace(
               translate(lower(coalesce(w.name, '')),
                 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
                 'aaaaaaceeeeiiiinooooouuuuyy'),
               '[^a-z0-9]+', ' ', 'g'
             )) = v_norm_nom
         AND (
           length(v_norm_prod) < 2
           OR coalesce(btrim(w.producer), '') = ''
           OR trim(regexp_replace(
                translate(lower(coalesce(w.producer, '')),
                  'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
                  'aaaaaaceeeeiiiinooooouuuuyy'),
                '[^a-z0-9]+', ' ', 'g'
              )) = v_norm_prod
         )
         AND (v_millesime IS NULL OR w.vintage IS NULL OR w.vintage = v_millesime)
       )
  ),
  brut AS (
    SELECT b.owner_id,
           b.purchase_price::numeric AS prix,
           coalesce(nullif(upper(trim(b.currency)), ''), 'EUR') AS devise
    FROM public.bottles b
    JOIN vins_cibles vc ON vc.id = b.wine_id
    JOIN auth.users u ON u.id = b.owner_id AND NOT coalesce(u.is_anonymous, false)
    WHERE b.purchase_price IS NOT NULL
      AND b.purchase_price > 0
      AND b.purchase_price <= 10000000
      AND coalesce(lower(trim(b.bottle_size)), '75cl') IN ('75cl', '750ml', '75 cl', '0.75l', 'standard')
  ),
  devise_dom AS (
    SELECT devise
    FROM brut
    GROUP BY devise
    HAVING count(DISTINCT owner_id) >= 5
    ORDER BY count(DISTINCT owner_id) DESC, devise ASC
    LIMIT 1
  ),
  par_proprio AS (
    SELECT br.owner_id,
           br.devise,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY br.prix)::numeric AS prix
    FROM brut br
    JOIN devise_dom dd ON dd.devise = br.devise
    GROUP BY br.owner_id, br.devise
  ),
  bornes AS (
    SELECT min(devise) AS devise,
           percentile_cont(0.25) WITHIN GROUP (ORDER BY prix)::numeric AS q1,
           percentile_cont(0.75) WITHIN GROUP (ORDER BY prix)::numeric AS q3
    FROM par_proprio
  ),
  filtres AS (
    SELECT p.owner_id, p.prix, b.devise
    FROM par_proprio p
    CROSS JOIN bornes b
    WHERE p.prix BETWEEN (b.q1 - 1.5 * coalesce(b.q3 - b.q1, 0))
                     AND (b.q3 + 1.5 * coalesce(b.q3 - b.q1, 0))
  )
  SELECT min(devise),
         count(DISTINCT owner_id)::int,
         percentile_cont(0.5) WITHIN GROUP (ORDER BY prix)::numeric,
         percentile_cont(0.25) WITHIN GROUP (ORDER BY prix)::numeric,
         percentile_cont(0.75) WITHIN GROUP (ORDER BY prix)::numeric
    INTO v_devise, v_n, v_mediane, v_p25, v_p75
  FROM filtres;

  IF v_n IS NULL OR v_n < 5 OR v_mediane IS NULL OR v_devise IS NULL THEN
    RETURN NULL;
  END IF;

  -- Arrondi protecteur (évite d'exposer les centimes exacts) ; quartiles uniquement dès n >= 10.
  v_mediane := CASE WHEN v_mediane >= 10 THEN round(v_mediane, 0) ELSE round(v_mediane, 1) END;
  IF v_n >= 10 THEN
    v_p25 := CASE WHEN v_p25 >= 10 THEN round(v_p25, 0) ELSE round(v_p25, 1) END;
    v_p75 := CASE WHEN v_p75 >= 10 THEN round(v_p75, 0) ELSE round(v_p75, 1) END;
  ELSE
    v_p25 := NULL;
    v_p75 := NULL;
  END IF;

  RETURN jsonb_build_object(
    'mediane', v_mediane,
    'p25', v_p25,
    'p75', v_p75,
    'n', v_n,
    'devise', v_devise
  );
END;
$$;
REVOKE ALL ON FUNCTION public.prix_communautaire_vin(UUID, TEXT, TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prix_communautaire_vin(UUID, TEXT, TEXT, INT) TO authenticated, service_role;

-- 3. Condition de stockage par cave & suivi de bouteille entamée
ALTER TABLE public.cellars
  ADD COLUMN IF NOT EXISTS storage_condition TEXT NOT NULL DEFAULT 'cellar_cool',
  ADD COLUMN IF NOT EXISTS storage_temp_c NUMERIC(4,1);

ALTER TABLE public.bottles
  ADD COLUMN IF NOT EXISTS opened_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS preservation_mode TEXT;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'cellars_storage_condition_valide' AND conrelid = 'public.cellars'::regclass
  ) THEN
    ALTER TABLE public.cellars ADD CONSTRAINT cellars_storage_condition_valide
      CHECK (storage_condition IN ('cellar_cool', 'wine_fridge', 'apartment'));
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'cellars_storage_temp_valide' AND conrelid = 'public.cellars'::regclass
  ) THEN
    ALTER TABLE public.cellars ADD CONSTRAINT cellars_storage_temp_valide
      CHECK (storage_temp_c IS NULL OR storage_temp_c BETWEEN 4.0 AND 30.0);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'bottles_preservation_mode_valide' AND conrelid = 'public.bottles'::regclass
  ) THEN
    ALTER TABLE public.bottles ADD CONSTRAINT bottles_preservation_mode_valide
      CHECK (preservation_mode IS NULL OR preservation_mode IN ('cork', 'vacuvin', 'coravin'));
  END IF;
END $$;

-- 4. Cache partagé des récits sourcés (`recits_des_vins`), indexé par clé canonique `(cle, langue)`
--    afin d'être réellement partagé entre tous les utilisateurs (comme `cepages_des_vins`).
CREATE TABLE IF NOT EXISTS public.recits_des_vins (
  cle TEXT NOT NULL CHECK (length(cle) BETWEEN 2 AND 320),
  langue TEXT NOT NULL CHECK (langue IN ('fr', 'en', 'es', 'it')),
  titre TEXT NOT NULL DEFAULT '',
  terroir TEXT NOT NULL DEFAULT '',
  histoire TEXT NOT NULL DEFAULT '',
  verre TEXT NOT NULL DEFAULT '',
  sources JSONB NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(sources) = 'array'),
  genere_le TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (cle, langue)
);

ALTER TABLE public.recits_des_vins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.recits_des_vins FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.recits_des_vins TO authenticated;
GRANT ALL ON TABLE public.recits_des_vins TO service_role;

DROP POLICY IF EXISTS recits_des_vins_lecture ON public.recits_des_vins;
CREATE POLICY recits_des_vins_lecture ON public.recits_des_vins
  FOR SELECT TO authenticated
  USING (true);

-- 5. RGPD : ajouter public.envies_vins à public.purger_donnees_utilisateur
CREATE OR REPLACE FUNCTION public.purger_donnees_utilisateur(p_user_id UUID)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth
AS $$
BEGIN
  IF p_user_id IS NULL THEN RAISE EXCEPTION 'purger_donnees_utilisateur: identifiant manquant'; END IF;

  -- Ce qui est à la personne.
  DELETE FROM app_diagnostic_logs    WHERE user_id = p_user_id;
  DELETE FROM chat_messages          WHERE user_id = p_user_id;
  DELETE FROM tasting_log            WHERE user_id = p_user_id;

  -- Ce que les autres ont écrit et qui la désignait : on garde, on détache.
  UPDATE tasting_log SET bottle_id = NULL
   WHERE bottle_id IN (SELECT id FROM bottles WHERE owner_id = p_user_id OR cellar_id IN (SELECT id FROM cellars WHERE owner_id = p_user_id));
  UPDATE tasting_log SET bottle_owner_id = NULL WHERE bottle_owner_id = p_user_id;
  UPDATE tasting_log SET cellar_id = NULL WHERE cellar_id IN (SELECT id FROM cellars WHERE owner_id = p_user_id);

  DELETE FROM friendships            WHERE user_id = p_user_id OR friend_id = p_user_id;
  DELETE FROM user_notifications     WHERE user_id = p_user_id OR actor_id = p_user_id;
  DELETE FROM cellar_access_requests WHERE requester_id = p_user_id OR owner_id = p_user_id;
  DELETE FROM cellar_invites         WHERE invited_by = p_user_id OR invited_user_id = p_user_id;

  -- Les tables venues plus tard, ou absentes d'une base en retard. Les convives d'une table : sa place
  -- et son palais partent, même à la table d'un autre.
  IF to_regclass('public.bar_pantry') IS NOT NULL THEN EXECUTE format('DELETE FROM public.bar_pantry WHERE user_id = %L', p_user_id); END IF;
  IF to_regclass('public.user_overrides') IS NOT NULL THEN EXECUTE format('DELETE FROM public.user_overrides WHERE user_id = %L', p_user_id); END IF;
  IF to_regclass('public.tentatives_de_reprise') IS NOT NULL THEN EXECUTE format('DELETE FROM public.tentatives_de_reprise WHERE user_id = %L', p_user_id); END IF;
  IF to_regclass('public.table_session_guests') IS NOT NULL THEN EXECUTE format('DELETE FROM public.table_session_guests WHERE user_id = %L', p_user_id); END IF;
  IF to_regclass('public.tasting_comparisons') IS NOT NULL THEN EXECUTE format('DELETE FROM public.tasting_comparisons WHERE user_id = %L', p_user_id); END IF;
  IF to_regclass('public.envies_vins') IS NOT NULL THEN EXECUTE format('DELETE FROM public.envies_vins WHERE user_id = %L', p_user_id); END IF;

  -- Les bouteilles qu'elle a rangées dans la cave d'un autre restent à leur propriétaire.
  UPDATE bottles SET added_by = owner_id WHERE added_by = p_user_id AND owner_id <> p_user_id;
  DELETE FROM bottles WHERE owner_id = p_user_id;          -- photos : en cascade

  -- Ses caves (bouteilles, membres, invitations, meubles, demandes : en cascade).
  DELETE FROM cellar_members WHERE user_id = p_user_id;
  DELETE FROM cellars        WHERE owner_id = p_user_id;
  DELETE FROM profiles       WHERE id = p_user_id;

  -- Palais, favoris, codes de reprise, coûts, impressions, blocages, signalements : en cascade.
  DELETE FROM auth.users WHERE id = p_user_id;
END;
$$;
REVOKE ALL ON FUNCTION public.purger_donnees_utilisateur(UUID) FROM PUBLIC, anon, authenticated;

-- 6. Reprise de compte anonyme (`reprendre_avec_code`) : transférer aussi `tasting_comparisons`
--    et `envies_vins` avant de purger la session source.
DO $$
BEGIN
  IF to_regclass('public.codes_de_reprise') IS NULL THEN
    RETURN;
  END IF;

  EXECUTE $fn$
    CREATE OR REPLACE FUNCTION public.reprendre_avec_code(p_code TEXT)
    RETURNS JSONB
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path = public, auth
    AS $body$
    DECLARE
      v_moi    UUID := auth.uid();
      v_code   TEXT := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
      v_source UUID;
      v_deg    INTEGER := 0;
      v_msg    INTEGER := 0;
      v_tab    INTEGER := 0;
      v_palais BOOLEAN := false;
    BEGIN
      IF v_moi IS NULL THEN
        RETURN jsonb_build_object('erreur', 'non_connecte');
      END IF;

      DELETE FROM public.tentatives_de_reprise WHERE le < now() - interval '1 day';

      IF (SELECT count(*) FROM public.tentatives_de_reprise
          WHERE user_id = v_moi AND le > now() - interval '1 hour') >= 5 THEN
        RETURN jsonb_build_object('erreur', 'trop_de_tentatives');
      END IF;
      IF (SELECT count(*) FROM public.tentatives_de_reprise
          WHERE le > now() - interval '10 minutes') >= 300 THEN
        RETURN jsonb_build_object('erreur', 'reprise_suspendue');
      END IF;

      SELECT user_id INTO v_source
      FROM public.codes_de_reprise
      WHERE empreinte = extensions.digest(v_code, 'sha256')
        AND utilise_le IS NULL
        AND expire_le > now()
      FOR UPDATE;

      IF v_source IS NULL THEN
        INSERT INTO public.tentatives_de_reprise (user_id) VALUES (v_moi);
        RETURN jsonb_build_object('erreur', 'code_invalide');
      END IF;

      IF v_source = v_moi THEN
        RETURN jsonb_build_object('deja', true);
      END IF;

      IF EXISTS (SELECT 1 FROM public.tasting_log WHERE user_id = v_moi)
         OR EXISTS (SELECT 1 FROM public.palais_utilisateur
                    WHERE user_id = v_moi
                      AND jsonb_path_exists(profils, '$[*] ? (@.questionnaires_completed > 0)')) THEN
        RETURN jsonb_build_object('erreur', 'compte_deja_utilise');
      END IF;

      INSERT INTO public.profiles (id, display_name) VALUES (v_moi, 'Invité')
      ON CONFLICT (id) DO NOTHING;

      UPDATE public.tasting_log SET user_id = v_moi WHERE user_id = v_source;
      GET DIAGNOSTICS v_deg = ROW_COUNT;
      UPDATE public.chat_messages SET user_id = v_moi WHERE user_id = v_source;
      GET DIAGNOSTICS v_msg = ROW_COUNT;
      UPDATE public.table_session_guests SET user_id = v_moi WHERE user_id = v_source;
      GET DIAGNOSTICS v_tab = ROW_COUNT;

      IF to_regclass('public.ai_cost_events') IS NOT NULL THEN
        EXECUTE 'UPDATE public.ai_cost_events SET user_id = $1 WHERE user_id = $2' USING v_moi, v_source;
      END IF;
      IF to_regclass('public.ad_impressions') IS NOT NULL THEN
        EXECUTE 'UPDATE public.ad_impressions SET user_id = $1 WHERE user_id = $2' USING v_moi, v_source;
      END IF;
      IF to_regclass('public.tasting_comparisons') IS NOT NULL THEN
        EXECUTE 'UPDATE public.tasting_comparisons SET user_id = $1 WHERE user_id = $2' USING v_moi, v_source;
      END IF;
      IF to_regclass('public.envies_vins') IS NOT NULL THEN
        EXECUTE 'UPDATE public.envies_vins SET user_id = $1 WHERE user_id = $2' USING v_moi, v_source;
      END IF;

      IF EXISTS (SELECT 1 FROM public.palais_utilisateur WHERE user_id = v_source) THEN
        DELETE FROM public.palais_utilisateur WHERE user_id = v_moi;
        UPDATE public.palais_utilisateur SET user_id = v_moi, maj_le = now() WHERE user_id = v_source;
        v_palais := true;
      END IF;

      PERFORM public.purger_donnees_utilisateur(v_source);

      RETURN jsonb_build_object('degustations', v_deg, 'messages', v_msg, 'tables', v_tab, 'palais', v_palais);
    END;
    $body$;
  $fn$;

  REVOKE ALL ON FUNCTION public.reprendre_avec_code(TEXT) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.reprendre_avec_code(TEXT) TO authenticated;
END $$;
