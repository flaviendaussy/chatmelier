-- Palais V3 (Cycle 2 · v1.23) :
--   1. Vecteur sensoriel exact et signatures stylistiques sur public.wines.
--   2. Table public.tasting_comparisons pour les comparaisons relatives (Bradley-Terry,
--      préféré de soirée, choix Consulter / Table) avec RLS stricte.
--   3. Intégration dans public.purger_donnees_utilisateur (conformité RGPD).

-- 1. Colonnes sensorielles sur public.wines
ALTER TABLE public.wines
  ADD COLUMN IF NOT EXISTS sensory_vector JSONB,
  ADD COLUMN IF NOT EXISTS style_tags TEXT[] DEFAULT '{}'::text[];

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'wines_sensory_vector_objet' AND conrelid = 'public.wines'::regclass
  ) THEN
    ALTER TABLE public.wines ADD CONSTRAINT wines_sensory_vector_objet
      CHECK (
        sensory_vector IS NULL
        OR (jsonb_typeof(sensory_vector) = 'object' AND octet_length(sensory_vector::text) <= 2048)
      );
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'wines_style_tags_valides' AND conrelid = 'public.wines'::regclass
  ) THEN
    ALTER TABLE public.wines ADD CONSTRAINT wines_style_tags_valides
      CHECK (
        style_tags IS NULL
        OR style_tags <@ ARRAY[
          'herbace_vegetal', 'epice_poivre', 'salin_mineral',
          'beurre_lacte', 'floral_parfume', 'nature_sauvage', 'tertiaire_sousbois'
        ]::text[]
      );
  END IF;
END $$;

-- 2. Comparaisons relatives (duels Bradley-Terry, préféré de la soirée, choix)
CREATE TABLE IF NOT EXISTS public.tasting_comparisons (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  famille TEXT NOT NULL CHECK (famille IN ('rouge', 'blanc_sec', 'bulles', 'doux')),
  winner_wine_id UUID REFERENCES public.wines(id) ON DELETE SET NULL,
  loser_wine_id UUID REFERENCES public.wines(id) ON DELETE SET NULL,
  winner_vector JSONB NOT NULL CHECK (jsonb_typeof(winner_vector) = 'object' AND octet_length(winner_vector::text) <= 2048),
  loser_vector JSONB NOT NULL CHECK (jsonb_typeof(loser_vector) = 'object' AND octet_length(loser_vector::text) <= 2048),
  context TEXT NOT NULL CHECK (context IN ('onboarding_duel', 'soiree_prefere', 'consulter_choix', 'table_choix')),
  weight NUMERIC(3,2) NOT NULL DEFAULT 1.00 CHECK (weight > 0 AND weight <= 3.0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS tasting_comparisons_user_idx
  ON public.tasting_comparisons(user_id, created_at DESC);

ALTER TABLE public.tasting_comparisons ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.tasting_comparisons FROM PUBLIC, anon;
GRANT SELECT, INSERT, DELETE ON TABLE public.tasting_comparisons TO authenticated;
GRANT ALL ON TABLE public.tasting_comparisons TO service_role;

DROP POLICY IF EXISTS tasting_comparisons_soi ON public.tasting_comparisons;
CREATE POLICY tasting_comparisons_soi ON public.tasting_comparisons
  FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

-- 3. RGPD : nettoyer aussi public.tasting_comparisons lors de la suppression de compte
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
