-- Accès anticipés (fonctionnalités bêta offertes/retirées par utilisateur depuis la console admin)
-- + Cache communautaire anonymisé des profils d'accords mets-vins résolus par l'IA (zéro donnée personnelle).
-- Idempotent.

-- ─── 1. Accès anticipés par utilisateur (console admin) ───────────────────────────────────────────

CREATE TABLE IF NOT EXISTS public.acces_fonctionnalites (
  user_id        UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  fonctionnalite TEXT NOT NULL,
  accorde_par    UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  accorde_le     TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, fonctionnalite),
  CONSTRAINT acces_fonctionnalites_code_chk CHECK (fonctionnalite ~ '^[a-z0-9_]{2,40}$')
);

CREATE INDEX IF NOT EXISTS idx_acces_fonctionnalites_code
  ON public.acces_fonctionnalites (fonctionnalite);

ALTER TABLE public.acces_fonctionnalites ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.acces_fonctionnalites FROM anon, public;
REVOKE INSERT, UPDATE, DELETE ON public.acces_fonctionnalites FROM authenticated;
GRANT SELECT ON public.acces_fonctionnalites TO authenticated;
GRANT ALL ON public.acces_fonctionnalites TO service_role;

DROP POLICY IF EXISTS "Lecture de ses propres accès anticipés" ON public.acces_fonctionnalites;
CREATE POLICY "Lecture de ses propres accès anticipés"
  ON public.acces_fonctionnalites
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id OR public.est_admin());

CREATE OR REPLACE FUNCTION public.admin_fonctionnalites_personne(p_user_id UUID)
RETURNS TEXT[]
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Réservé au compte administrateur.';
  END IF;
  RETURN coalesce(
    (SELECT array_agg(a.fonctionnalite ORDER BY a.fonctionnalite)
       FROM public.acces_fonctionnalites a
      WHERE a.user_id = p_user_id),
    '{}'::text[]
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_fonctionnalites_personne(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_fonctionnalites_personne(UUID) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_definir_fonctionnalite(
  p_user_id UUID,
  p_fonctionnalite TEXT,
  p_actif BOOLEAN
)
RETURNS TEXT[]
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_code TEXT := lower(trim(coalesce(p_fonctionnalite, '')));
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Réservé au compte administrateur.';
  END IF;
  IF v_code !~ '^[a-z0-9_]{2,40}$' THEN
    RAISE EXCEPTION 'reglage_invalide : code fonctionnalité invalide';
  END IF;

  IF coalesce(p_actif, false) THEN
    INSERT INTO public.acces_fonctionnalites (user_id, fonctionnalite, accorde_par)
    VALUES (p_user_id, v_code, auth.uid())
    ON CONFLICT (user_id, fonctionnalite) DO UPDATE
      SET accorde_par = excluded.accorde_par,
          accorde_le = now();
  ELSE
    DELETE FROM public.acces_fonctionnalites
     WHERE user_id = p_user_id
       AND fonctionnalite = v_code;
  END IF;

  RETURN coalesce(
    (SELECT array_agg(a.fonctionnalite ORDER BY a.fonctionnalite)
       FROM public.acces_fonctionnalites a
      WHERE a.user_id = p_user_id),
    '{}'::text[]
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_definir_fonctionnalite(UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_definir_fonctionnalite(UUID, TEXT, BOOLEAN) TO authenticated, service_role;

-- ─── 2. Cache communautaire anonymisé des profils d'accords mets-vins (repli IA) ──────────────────

CREATE TABLE IF NOT EXISTS public.profils_plats_communautaires (
  cle_plat    TEXT PRIMARY KEY,
  libelle_fr  TEXT NOT NULL,
  libelle_en  TEXT,
  couleurs    JSONB NOT NULL,
  cible       JSONB NOT NULL,
  raison_fr   TEXT,
  raison_en   TEXT,
  nb_requetes INTEGER NOT NULL DEFAULT 1,
  cree_le     TIMESTAMPTZ NOT NULL DEFAULT now(),
  maj_le      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT profils_plats_cle_len CHECK (length(cle_plat) BETWEEN 2 AND 120),
  CONSTRAINT profils_plats_libelle_len CHECK (length(libelle_fr) BETWEEN 1 AND 140),
  CONSTRAINT profils_plats_nb_chk CHECK (nb_requetes >= 1)
);

ALTER TABLE public.profils_plats_communautaires ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.profils_plats_communautaires FROM anon, public;
REVOKE INSERT, UPDATE, DELETE ON public.profils_plats_communautaires FROM authenticated;
GRANT SELECT ON public.profils_plats_communautaires TO authenticated;
GRANT ALL ON public.profils_plats_communautaires TO service_role;

DROP POLICY IF EXISTS "Lecture profils plats authentifiés" ON public.profils_plats_communautaires;
CREATE POLICY "Lecture profils plats authentifiés"
  ON public.profils_plats_communautaires
  FOR SELECT
  TO authenticated
  USING (true);
