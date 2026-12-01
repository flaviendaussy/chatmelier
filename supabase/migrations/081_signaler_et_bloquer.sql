-- 081 · Signaler et bloquer (29/10).
--
-- Ce que l'App Store demande à une app où des personnes peuvent se joindre (règle 1.2 de la
-- revue) : demandes d'ami, palais et notes partagés, invitations à noter. Il faut pouvoir
-- signaler quelqu'un et le bloquer, et l'équipe doit traiter un signalement sous
-- vingt-quatre heures.
--
--   • blocages : qui a bloqué qui. Bloquer retire l'amitié et les demandes en cours, efface
--     ses notifications de ma boîte, et empêche toute nouvelle demande, dans un sens comme
--     dans l'autre — sans rien dire à la personne bloquée.
--   • signalements : ce que quelqu'un signale d'une autre personne. Personne ne les relit
--     depuis l'app ; Flavien, par le SQL Editor ou `tool/feedback.sh` (rôle d'analyse).
--
-- À coller dans le SQL Editor. Idempotente.
--
-- Vérification :
--   SELECT * FROM public.signalements ORDER BY cree_le DESC LIMIT 20;

CREATE TABLE IF NOT EXISTS public.blocages (
  bloqueur UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  bloque   UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  cree_le  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (bloqueur, bloque),
  CHECK (bloqueur <> bloque)
);
ALTER TABLE public.blocages ENABLE ROW LEVEL SECURITY;
-- On voit et on lève ses propres blocages ; on bloque par bloquer(), qui retire aussi l'amitié.
DROP POLICY IF EXISTS blocages_les_miens ON public.blocages;
CREATE POLICY blocages_les_miens ON public.blocages FOR SELECT USING (bloqueur = auth.uid());
DROP POLICY IF EXISTS blocages_lever ON public.blocages;
CREATE POLICY blocages_lever ON public.blocages FOR DELETE USING (bloqueur = auth.uid());
-- Depuis le 30/10, Supabase n'ouvre plus d'office les nouvelles tables à l'API : on le dit.
GRANT SELECT, DELETE ON public.blocages TO authenticated;
GRANT ALL ON public.blocages TO service_role;

CREATE TABLE IF NOT EXISTS public.signalements (
  id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  auteur    UUID NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  cible     UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  motif     TEXT NOT NULL CHECK (motif IN ('offensant', 'harcelement', 'usurpation', 'spam', 'autre')),
  detail    TEXT CHECK (detail IS NULL OR char_length(detail) <= 1000),
  cree_le   TIMESTAMPTZ NOT NULL DEFAULT now(),
  traite_le TIMESTAMPTZ
);
ALTER TABLE public.signalements ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS signalements_ecrire ON public.signalements;
CREATE POLICY signalements_ecrire ON public.signalements FOR INSERT
  WITH CHECK (auteur = auth.uid() AND NOT public.est_anonyme());
-- Écrire seulement : personne ne relit les signalements depuis l'app.
GRANT INSERT ON public.signalements TO authenticated;
GRANT ALL ON public.signalements TO service_role;

CREATE OR REPLACE FUNCTION public.bloquer(p_cible UUID)
RETURNS VOID LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid();
BEGIN
  IF v_moi IS NULL THEN RAISE EXCEPTION 'session_requise'; END IF;
  IF p_cible IS NULL OR p_cible = v_moi THEN RAISE EXCEPTION 'destinataire_invalide'; END IF;
  INSERT INTO blocages (bloqueur, bloque) VALUES (v_moi, p_cible) ON CONFLICT DO NOTHING;
  DELETE FROM friendships
   WHERE (user_id = v_moi AND friend_id = p_cible) OR (user_id = p_cible AND friend_id = v_moi);
  DELETE FROM user_notifications WHERE user_id = v_moi AND actor_id = p_cible;
END;
$$;
REVOKE ALL ON FUNCTION public.bloquer(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bloquer(UUID) TO authenticated;

-- demander_amitie (074), avec le blocage : plus de demande entre deux personnes dont l'une a
-- bloqué l'autre. La réponse est celle d'une demande déjà en cours : rien ne dit à qui
-- demande qu'il est bloqué.
CREATE OR REPLACE FUNCTION public.demander_amitie(p_ami UUID)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid(); v_nom TEXT; v_id UUID;
BEGIN
  IF v_moi IS NULL THEN RAISE EXCEPTION 'session_requise'; END IF;
  IF public.est_anonyme() THEN RAISE EXCEPTION 'anonyme_interdit'; END IF;
  IF p_ami IS NULL OR p_ami = v_moi THEN RAISE EXCEPTION 'destinataire_invalide'; END IF;

  IF EXISTS (
    SELECT 1 FROM blocages b
    WHERE (b.bloqueur = v_moi AND b.bloque = p_ami) OR (b.bloqueur = p_ami AND b.bloque = v_moi)
  ) THEN
    RETURN jsonb_build_object('success', true, 'deja', true);
  END IF;

  -- Déjà liés, ou une demande déjà en cours dans un sens ou l'autre : ne rien dupliquer.
  IF EXISTS (
    SELECT 1 FROM friendships f
    WHERE ((f.user_id = v_moi AND f.friend_id = p_ami) OR (f.user_id = p_ami AND f.friend_id = v_moi))
      AND f.status IN ('pending', 'accepted')
  ) THEN
    RETURN jsonb_build_object('success', true, 'deja', true);
  END IF;

  INSERT INTO friendships (user_id, friend_id, status) VALUES (v_moi, p_ami, 'pending')
  ON CONFLICT (user_id, friend_id) DO UPDATE SET status = 'pending', updated_at = now()
  RETURNING id INTO v_id;

  SELECT display_name INTO v_nom FROM profiles WHERE id = v_moi;
  INSERT INTO user_notifications (user_id, actor_id, type, title, body, data)
  VALUES (p_ami, v_moi, 'friend_request', 'Nouvelle demande d''ami',
          COALESCE(v_nom, 'Quelqu''un') || ' souhaite vous ajouter en ami.',
          jsonb_build_object('friendship_id', v_id, 'requester_id', v_moi, 'requester_name', COALESCE(v_nom, '')));
  RETURN jsonb_build_object('success', true, 'friendship_id', v_id);
END;
$$;

-- Le rôle d'analyse (tool/feedback.sh) lit les signalements, pour y répondre vite.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'chatmelier_feedback_ro') THEN
    RAISE NOTICE 'Pas de rôle chatmelier_feedback_ro ici : rien à faire.';
    RETURN;
  END IF;
  GRANT SELECT ON public.signalements TO chatmelier_feedback_ro;
  DROP POLICY IF EXISTS signalements_analyse ON public.signalements;
  CREATE POLICY signalements_analyse ON public.signalements FOR SELECT TO chatmelier_feedback_ro USING (true);
END $$;
