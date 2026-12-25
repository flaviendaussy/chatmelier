-- Lot 3 : Étendre la liste d'envies (public.envies_vins) aux domaines et aux appellations.
-- Idempotent et rétrocompatible : toutes les lignes existantes reçoivent type_envie = 'vin'.

ALTER TABLE public.envies_vins
  ADD COLUMN IF NOT EXISTS type_envie TEXT NOT NULL DEFAULT 'vin';

ALTER TABLE public.envies_vins
  ADD COLUMN IF NOT EXISTS terroir_id TEXT;

ALTER TABLE public.envies_vins
  ADD COLUMN IF NOT EXISTS domaine_id TEXT;

ALTER TABLE public.envies_vins
  ADD COLUMN IF NOT EXISTS pays TEXT;

DO $$
DECLARE
  v_nom TEXT;
BEGIN
  -- Contrainte type_envie
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.envies_vins'::regclass
      AND conname = 'envies_vins_type_envie_check'
  ) THEN
    ALTER TABLE public.envies_vins
      ADD CONSTRAINT envies_vins_type_envie_check
      CHECK (type_envie IN ('vin', 'domaine', 'appellation'));
  END IF;

  -- Bornes de longueur
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.envies_vins'::regclass
      AND conname = 'envies_vins_terroir_id_check'
  ) THEN
    ALTER TABLE public.envies_vins
      ADD CONSTRAINT envies_vins_terroir_id_check
      CHECK (terroir_id IS NULL OR length(terroir_id) <= 120);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.envies_vins'::regclass
      AND conname = 'envies_vins_domaine_id_check'
  ) THEN
    ALTER TABLE public.envies_vins
      ADD CONSTRAINT envies_vins_domaine_id_check
      CHECK (domaine_id IS NULL OR length(domaine_id) <= 120);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.envies_vins'::regclass
      AND conname = 'envies_vins_pays_check'
  ) THEN
    ALTER TABLE public.envies_vins
      ADD CONSTRAINT envies_vins_pays_check
      CHECK (pays IS NULL OR length(pays) <= 80);
  END IF;

  -- Élargir la contrainte source pour accepter decouverte, atlas et terroir
  FOR v_nom IN
    SELECT conname FROM pg_constraint
    WHERE conrelid = 'public.envies_vins'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%source%'
  LOOP
    EXECUTE format('ALTER TABLE public.envies_vins DROP CONSTRAINT %I', v_nom);
  END LOOP;

  ALTER TABLE public.envies_vins
    ADD CONSTRAINT envies_vins_source_check
    CHECK (source IN ('resto', 'consulter', 'angle_mort', 'chat', 'manuel', 'decouverte', 'atlas', 'terroir'));
END $$;
