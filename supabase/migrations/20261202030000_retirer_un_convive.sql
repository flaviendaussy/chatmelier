-- =============================================================================
-- Retirer un convive de sa table (audit 1.3, lot 1)
-- =============================================================================
-- L'hôte retirait un invité de son écran, pas de la table : les autres téléphones le comptaient
-- encore, et le sondage de l'hôte le rasseyait toutes les six secondes (l'app garde désormais les
-- retirés de côté). Ici, sa place disparaît pour tout le monde.
--
-- L'hôte seul, sur sa table encore ouverte, par le code et le prénom : c'est la clé d'une place
-- (`join_table_session` : ON CONFLICT (session_id, guest_name)). Vrai si une place est partie.
-- =============================================================================

CREATE OR REPLACE FUNCTION public.retirer_de_la_table(p_code TEXT, p_nom TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_session UUID;
  v_n       INTEGER;
BEGIN
  SELECT s.id INTO v_session
    FROM public.table_sessions s
   WHERE s.code = upper(trim(p_code)) AND s.expires_at > now() AND s.host_user_id = auth.uid();
  IF v_session IS NULL THEN
    RAISE EXCEPTION 'table_introuvable' USING HINT = 'Seul l''hôte retire un convive, et de sa table encore ouverte.';
  END IF;
  DELETE FROM public.table_session_guests g WHERE g.session_id = v_session AND g.guest_name = trim(p_nom);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n > 0;
END;
$$;

REVOKE ALL ON FUNCTION public.retirer_de_la_table(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retirer_de_la_table(TEXT, TEXT) TO authenticated;
