-- Essai de la migration 20261226210000_modeles_ia_rayon.sql sur base jetable.

DO $$
DECLARE
  v_val JSONB;
BEGIN
  SELECT valeur INTO v_val FROM public.app_config WHERE cle = 'modeles_ia';
  IF v_val IS NULL THEN
    RAISE EXCEPTION 'Clé app_config.modeles_ia absente';
  END IF;
  IF (v_val -> 'scan_rayon_ar' ->> 'modele') <> 'gemini-3.5-flash-lite' THEN
    RAISE EXCEPTION 'scan_rayon_ar inattendu : %', v_val -> 'scan_rayon_ar';
  END IF;
  IF (v_val -> 'scan_rayon' ->> 'modele') <> 'gemini-4-hydrogen' THEN
    RAISE EXCEPTION 'scan_rayon inattendu : %', v_val -> 'scan_rayon';
  END IF;
END $$;
