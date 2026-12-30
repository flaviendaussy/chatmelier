-- Stockage temporaire privé des sessions debug AR (`.zip`) envoyées depuis le bouton `Rec`.
-- Permet de récupérer facilement les enregistrements iPhone/Android sans câble ni debug USB.
-- Rétention conseillée : 14 jours via `public.admin_purger_ar_debug_expires(14)`.

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ar-debug-sessions',
  'ar-debug-sessions',
  FALSE,
  52428800,
  ARRAY['application/zip', 'application/x-zip-compressed', 'application/octet-stream']
)
ON CONFLICT (id) DO UPDATE
  SET public = FALSE,
      file_size_limit = 52428800,
      allowed_mime_types = ARRAY['application/zip', 'application/x-zip-compressed', 'application/octet-stream'];

CREATE OR REPLACE FUNCTION public.peut_deposer_ar_debug()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT public.est_admin()
      OR EXISTS (
           SELECT 1
           FROM public.acces_fonctionnalites a
           WHERE a.user_id = auth.uid()
             AND a.fonctionnalite IN ('boite_noire_ar', 'scan_rayon')
         );
$$;

GRANT EXECUTE ON FUNCTION public.peut_deposer_ar_debug() TO authenticated;

-- Politiques RLS strictes sur `storage.objects` (chemin attendu : `<user_id>/<fichier>.zip`).
DROP POLICY IF EXISTS "ar_debug_insert_own" ON storage.objects;
CREATE POLICY "ar_debug_insert_own"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ar-debug-sessions'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND public.peut_deposer_ar_debug()
  );

DROP POLICY IF EXISTS "ar_debug_update_own" ON storage.objects;
CREATE POLICY "ar_debug_update_own"
  ON storage.objects FOR UPDATE TO authenticated
  USING (
    bucket_id = 'ar-debug-sessions'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND public.peut_deposer_ar_debug()
  )
  WITH CHECK (
    bucket_id = 'ar-debug-sessions'
    AND (storage.foldername(name))[1] = auth.uid()::text
    AND public.peut_deposer_ar_debug()
  );

DROP POLICY IF EXISTS "ar_debug_select_own_or_admin" ON storage.objects;
CREATE POLICY "ar_debug_select_own_or_admin"
  ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'ar-debug-sessions'
    AND (
      (storage.foldername(name))[1] = auth.uid()::text
      OR public.est_admin()
    )
  );

DROP POLICY IF EXISTS "ar_debug_delete_own_or_admin" ON storage.objects;
CREATE POLICY "ar_debug_delete_own_or_admin"
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'ar-debug-sessions'
    AND (
      (storage.foldername(name))[1] = auth.uid()::text
      OR public.est_admin()
    )
  );

-- RPCs admin : lister et purger les sessions expirées (14 jours par défaut).
CREATE OR REPLACE FUNCTION public.admin_lister_ar_debug_sessions()
RETURNS TABLE(
  chemin TEXT,
  taille_octets BIGINT,
  cree_le TIMESTAMPTZ,
  testeur TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'storage'
AS $$
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Réservé au compte administrateur.';
  END IF;

  RETURN QUERY
  SELECT
    o.name AS chemin,
    COALESCE(NULLIF(o.metadata->>'size', '')::bigint, 0) AS taille_octets,
    o.created_at AS cree_le,
    COALESCE(NULLIF(trim(p.display_name), ''), left((storage.foldername(o.name))[1], 8)) AS testeur
  FROM storage.objects o
  LEFT JOIN public.profiles p
    ON p.id::text = (storage.foldername(o.name))[1]
  WHERE o.bucket_id = 'ar-debug-sessions'
  ORDER BY o.created_at DESC;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_lister_ar_debug_sessions() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_purger_ar_debug_expires(p_jours INTEGER DEFAULT 14)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'storage'
AS $$
DECLARE
  v_jours INTEGER := GREATEST(COALESCE(p_jours, 14), 1);
  v_nb INTEGER := 0;
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Réservé au compte administrateur.';
  END IF;

  DELETE FROM storage.objects
   WHERE bucket_id = 'ar-debug-sessions'
     AND created_at < now() - make_interval(days => v_jours);

  GET DIAGNOSTICS v_nb = ROW_COUNT;
  RETURN v_nb;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_purger_ar_debug_expires(INTEGER) TO authenticated;
