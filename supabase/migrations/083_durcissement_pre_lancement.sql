-- 083 · Le durcissement d'avant la sortie (audit du 01/12).
--
-- Ce qu'elle ferme : la prise de contrôle d'une cave par une invitation, les écritures directes dans
-- les amitiés, les notifications et les demandes d'accès (l'ancienne 076, jamais livrée), l'annuaire
-- public des comptes, le blocage qui n'était pas respecté partout, les ouvertures de la phase de test.
-- Ce qu'elle répare : le pseudo qui perdait sa photo (046), la suppression de compte, deux entrées de
-- journal pour un même verre. Ce qu'elle ajoute : les favoris et les corrections de la carte des goûts.
--
-- **Compatible avec l'app 88 déjà installée** : ses écritures directes d'amitiés passent déjà par les
-- fonctions de la 074 ; ses notifications d'accès à une cave, refusées, sont remplacées par le serveur.
--
-- À coller APRÈS la 081 et la 082, dans le SQL Editor. Idempotente. Ne supprime aucune donnée.
-- Vérification : la dernière requête doit rendre « tout est en place » partout.

DO $$
BEGIN
  IF to_regclass('public.blocages') IS NULL THEN RAISE EXCEPTION 'Collez d''abord la 081 (signaler et bloquer).'; END IF;
  IF to_regprocedure('public.nom_de_depart(jsonb,boolean)') IS NULL THEN RAISE EXCEPTION 'Collez d''abord la 082 (inscriptions réparées).'; END IF;
END $$;

-- ═════════════════════════════════════════════════════════════════════════════
-- 1. Bloqué : la même réponse partout
-- ═════════════════════════════════════════════════════════════════════════════
-- Interne : l'appeler directement dirait à quelqu'un qu'il est bloqué.
CREATE OR REPLACE FUNCTION public.est_bloque(a UUID, b UUID)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT a IS NOT NULL AND b IS NOT NULL AND EXISTS (
    SELECT 1 FROM blocages x WHERE (x.bloqueur = a AND x.bloque = b) OR (x.bloqueur = b AND x.bloque = a));
$$;
REVOKE ALL ON FUNCTION public.est_bloque(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.sont_amis(a UUID, b UUID)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM friendships f WHERE f.status = 'accepted'
                  AND ((f.user_id = a AND f.friend_id = b) OR (f.user_id = b AND f.friend_id = a)));
$$;
REVOKE ALL ON FUNCTION public.sont_amis(UUID, UUID) FROM PUBLIC, anon, authenticated;

-- Bloquer défait tout ce qui relie deux personnes, pas seulement l'amitié.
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
  -- Chacun quitte les caves de l'autre ; une cave tierce où ils sont tous deux reste à son propriétaire.
  DELETE FROM cellar_members m USING cellars c
   WHERE m.cellar_id = c.id
     AND ((c.owner_id = v_moi AND m.user_id = p_cible) OR (c.owner_id = p_cible AND m.user_id = v_moi));
  DELETE FROM cellar_invites i USING cellars c
   WHERE i.cellar_id = c.id AND i.status = 'pending'
     AND ((i.invited_by = v_moi AND i.invited_user_id = p_cible) OR (i.invited_by = p_cible AND i.invited_user_id = v_moi)
       OR (c.owner_id = v_moi AND i.invited_user_id = p_cible) OR (c.owner_id = p_cible AND i.invited_user_id = v_moi));
  DELETE FROM cellar_access_requests
   WHERE (owner_id = v_moi AND requester_id = p_cible) OR (owner_id = p_cible AND requester_id = v_moi);
  DELETE FROM degustations_proposees
   WHERE statut = 'a_accepter'
     AND ((auteur_id = v_moi AND pour_id = p_cible) OR (auteur_id = p_cible AND pour_id = v_moi));
  DELETE FROM user_notifications
   WHERE (user_id = v_moi AND actor_id = p_cible)
      OR (user_id = p_cible AND actor_id = v_moi AND type IN ('friend_request', 'cellar_request', 'invitation_a_noter', 'degustation_a_accepter'));
END;
$$;
REVOKE ALL ON FUNCTION public.bloquer(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bloquer(UUID) TO authenticated;

-- Les signalements : jamais de soi-même, cinq par jour, et les comptes d'administration prévenus.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'signalements_pas_soi' AND conrelid = 'public.signalements'::regclass) THEN
    ALTER TABLE public.signalements ADD CONSTRAINT signalements_pas_soi CHECK (cible IS NULL OR auteur <> cible) NOT VALID;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.signalement_recu()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF TG_WHEN = 'BEFORE' THEN
    IF (SELECT count(*) FROM signalements s WHERE s.auteur = NEW.auteur AND s.cree_le > now() - INTERVAL '1 day') >= 5 THEN
      RAISE EXCEPTION 'trop_de_signalements';
    END IF;
    RETURN NEW;
  END IF;
  -- Sous vingt-quatre heures (App Store, 1.2) : chaque compte d'administration reçoit l'avis, donc un
  -- push. Rien de ce qui a été écrit : le détail se lit dans la console ou par feedback.sh.
  INSERT INTO user_notifications (user_id, actor_id, type, title, body, data)
  SELECT p.id, NULL, 'signalement', 'Un signalement à traiter', 'Motif : ' || NEW.motif || '. À traiter sous 24 heures.',
         jsonb_build_object('signalement_id', NEW.id, 'motif', NEW.motif)
    FROM profiles p WHERE p.is_admin;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  IF SQLERRM = 'trop_de_signalements' THEN RAISE; END IF;
  RETURN NEW; -- un signalement s'enregistre toujours, même si l'avis ne part pas
END;
$$;
REVOKE ALL ON FUNCTION public.signalement_recu() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS signalements_plafond ON public.signalements;
CREATE TRIGGER signalements_plafond BEFORE INSERT ON public.signalements FOR EACH ROW EXECUTE FUNCTION public.signalement_recu();
DROP TRIGGER IF EXISTS signalements_avis ON public.signalements;
CREATE TRIGGER signalements_avis AFTER INSERT ON public.signalements FOR EACH ROW EXECUTE FUNCTION public.signalement_recu();

-- ═════════════════════════════════════════════════════════════════════════════
-- 2. Les invitations à une cave
-- ═════════════════════════════════════════════════════════════════════════════
-- Un invité pouvait modifier son invitation : en changer la cave ou le rôle, puis l'accepter, c'était
-- entrer dans n'importe quelle cave. Seuls les admins de la cave la modifient, et jamais sa cave.
ALTER TABLE public.cellar_invites ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Invited users can respond to invites." ON public.cellar_invites;
DROP POLICY IF EXISTS "Admins can revoke invites." ON public.cellar_invites;
DROP POLICY IF EXISTS "Admins can update invites." ON public.cellar_invites;
CREATE POLICY "Admins can update invites." ON public.cellar_invites FOR UPDATE TO authenticated
  USING (public.is_cellar_admin(cellar_id, auth.uid())) WITH CHECK (public.is_cellar_admin(cellar_id, auth.uid()));
DROP POLICY IF EXISTS "Admins can create invites." ON public.cellar_invites;
CREATE POLICY "Admins can create invites." ON public.cellar_invites FOR INSERT TO authenticated
  WITH CHECK (invited_by = auth.uid() AND public.is_cellar_admin(cellar_id, auth.uid()) AND status = 'pending' AND NOT public.est_anonyme());

CREATE OR REPLACE FUNCTION public.invitation_intouchable()
RETURNS trigger LANGUAGE plpgsql SET search_path = public
AS $$
BEGIN
  IF NEW.cellar_id IS DISTINCT FROM OLD.cellar_id OR NEW.invited_by IS DISTINCT FROM OLD.invited_by
     OR NEW.invite_code IS DISTINCT FROM OLD.invite_code OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'invitation_intouchable';
  END IF;
  -- Une invitation close ne se rouvre pas par une écriture directe.
  IF current_user IN ('authenticated', 'anon') AND OLD.status <> 'pending' AND NEW.status = 'pending' THEN
    RAISE EXCEPTION 'invitation_close';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.invitation_intouchable() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS invitation_intouchable ON public.cellar_invites;
CREATE TRIGGER invitation_intouchable BEFORE UPDATE ON public.cellar_invites FOR EACH ROW EXECUTE FUNCTION public.invitation_intouchable();

-- L'entrée dans une cave par une invitation, pour les deux chemins : trente jours, pas entre deux
-- personnes dont l'une a bloqué l'autre, et sans jamais rétrograder personne.
CREATE OR REPLACE FUNCTION public.entrer_par_invitation(p_invite UUID, p_moi UUID)
RETURNS JSON LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE i cellar_invites%ROWTYPE; v_role TEXT; v_proprio UUID;
BEGIN
  SELECT * INTO i FROM cellar_invites WHERE id = p_invite AND status = 'pending' FOR UPDATE;
  IF NOT FOUND THEN RETURN json_build_object('error', 'Invite not found or already responded'); END IF;
  SELECT owner_id INTO v_proprio FROM cellars WHERE id = i.cellar_id;
  IF i.created_at < now() - INTERVAL '30 days' THEN
    RETURN json_build_object('error', 'Invalid or expired invite code');
  END IF;
  -- Qui a bloqué, ou est bloqué, reçoit la réponse d'une invitation qui n'existe pas.
  IF public.est_bloque(i.invited_by, p_moi) OR public.est_bloque(v_proprio, p_moi) THEN
    RETURN json_build_object('error', 'Invite not found or already responded');
  END IF;

  IF v_proprio = p_moi THEN
    v_role := 'admin'; -- chez soi : son adhésion ne change pas, et l'invitation reste à qui la mérite
    RETURN json_build_object('success', true, 'cellar_id', i.cellar_id, 'role', v_role);
  END IF;
  INSERT INTO cellar_members (cellar_id, user_id, role) VALUES (i.cellar_id, p_moi, i.role)
  ON CONFLICT (cellar_id, user_id) DO UPDATE
    SET role = CASE WHEN cellar_members.role = 'admin' THEN 'admin'
                    WHEN cellar_members.role = 'editor' THEN 'editor' ELSE EXCLUDED.role END
  RETURNING role INTO v_role;
  UPDATE cellar_invites SET status = 'accepted', invited_user_id = p_moi, responded_at = now() WHERE id = i.id;
  RETURN json_build_object('success', true, 'cellar_id', i.cellar_id, 'role', v_role);
END;
$$;
REVOKE ALL ON FUNCTION public.entrer_par_invitation(UUID, UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.accept_invite(p_invite_id UUID)
RETURNS JSON LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid(); v_email TEXT;
BEGIN
  IF v_moi IS NULL OR public.est_anonyme() THEN RETURN json_build_object('error', 'compte_requis'); END IF;
  -- L'adresse n'ouvre une invitation que si elle est confirmée : sinon, s'inscrire avec celle d'un
  -- autre suffirait à recevoir les siennes.
  SELECT lower(u.email) INTO v_email FROM auth.users u WHERE u.id = v_moi AND u.email_confirmed_at IS NOT NULL;
  IF NOT EXISTS (SELECT 1 FROM cellar_invites i WHERE i.id = p_invite_id AND i.status = 'pending'
                  AND (i.invited_user_id = v_moi OR lower(i.invited_email) = v_email)) THEN
    RETURN json_build_object('error', 'Invite not found or already responded');
  END IF;
  RETURN public.entrer_par_invitation(p_invite_id, v_moi);
END;
$$;

CREATE OR REPLACE FUNCTION public.accept_invite_by_code(p_code TEXT)
RETURNS JSON LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid(); v_id UUID;
BEGIN
  IF v_moi IS NULL THEN RETURN json_build_object('error', 'session_requise'); END IF;
  IF public.est_anonyme() THEN RETURN json_build_object('error', 'compte_requis'); END IF;
  IF p_code IS NULL OR length(btrim(p_code)) < 12 THEN RETURN json_build_object('error', 'code_invalide'); END IF;
  SELECT id INTO v_id FROM cellar_invites WHERE invite_code = btrim(p_code) AND status = 'pending';
  IF v_id IS NULL THEN RETURN json_build_object('error', 'Invalid or expired invite code'); END IF;
  RETURN public.entrer_par_invitation(v_id, v_moi);
END;
$$;

CREATE OR REPLACE FUNCTION public.decline_invite(p_invite_id UUID)
RETURNS JSON LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid(); v_email TEXT;
BEGIN
  IF v_moi IS NULL THEN RETURN json_build_object('error', 'session_requise'); END IF;
  SELECT lower(u.email) INTO v_email FROM auth.users u WHERE u.id = v_moi AND u.email_confirmed_at IS NOT NULL;
  UPDATE cellar_invites SET status = 'declined', invited_user_id = v_moi, responded_at = now()
   WHERE id = p_invite_id AND status = 'pending' AND (invited_user_id = v_moi OR lower(invited_email) = v_email);
  IF NOT FOUND THEN RETURN json_build_object('error', 'Invite not found or already responded'); END IF;
  RETURN json_build_object('success', true);
END;
$$;
REVOKE ALL ON FUNCTION public.accept_invite(UUID), public.accept_invite_by_code(TEXT), public.decline_invite(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_invite(UUID), public.accept_invite_by_code(TEXT), public.decline_invite(UUID) TO authenticated;

-- ═════════════════════════════════════════════════════════════════════════════
-- 3. Les membres d'une cave : on n'y ajoute que ses amis, ou qui l'a demandé
-- ═════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.peut_partager_avec(p_cave UUID, p_personne UUID)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT NOT public.est_bloque(auth.uid(), p_personne)
     AND (public.sont_amis(auth.uid(), p_personne)
          OR EXISTS (SELECT 1 FROM cellar_access_requests r WHERE r.cellar_id = p_cave AND r.requester_id = p_personne)
          OR EXISTS (SELECT 1 FROM cellar_members m WHERE m.cellar_id = p_cave AND m.user_id = p_personne)
          -- Les demandes d'avant la table : il n'en reste que la notification.
          OR EXISTS (SELECT 1 FROM user_notifications n WHERE n.user_id = auth.uid() AND n.actor_id = p_personne AND n.type = 'cellar_request'));
$$;
REVOKE ALL ON FUNCTION public.peut_partager_avec(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peut_partager_avec(UUID, UUID) TO authenticated;

DROP POLICY IF EXISTS "Admins or owner can insert cellar members." ON public.cellar_members;
CREATE POLICY "Admins or owner can insert cellar members." ON public.cellar_members FOR INSERT TO authenticated
  WITH CHECK (
    (user_id = auth.uid() AND public.est_proprietaire_cave(cellar_id, auth.uid()))
    OR (user_id <> auth.uid() AND public.is_cellar_admin(cellar_id, auth.uid()) AND public.peut_partager_avec(cellar_id, user_id)));

-- Le serveur prévient qui vient d'être ajouté : une notification écrite par l'app ne l'est plus.
CREATE OR REPLACE FUNCTION public.prevenir_du_partage()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid(); v_nom TEXT; v_cave TEXT; v_langue TEXT;
BEGIN
  IF v_moi IS NULL OR v_moi = NEW.user_id THEN RETURN NEW; END IF;
  SELECT coalesce(nullif(btrim(display_name), ''), 'Un ami') INTO v_nom FROM profiles WHERE id = v_moi;
  SELECT coalesce(nullif(btrim(nickname), ''), name) INTO v_cave FROM cellars WHERE id = NEW.cellar_id;
  SELECT a.langue INTO v_langue FROM appareils_push a WHERE a.user_id = NEW.user_id ORDER BY a.maj_le DESC LIMIT 1;
  INSERT INTO user_notifications (user_id, actor_id, type, title, body, data)
  VALUES (NEW.user_id, v_moi, 'cellar_granted',
          CASE coalesce(v_langue, 'fr') WHEN 'en' THEN 'A cellar is shared with you' WHEN 'es' THEN 'Comparten una bodega contigo'
                                        WHEN 'it' THEN 'Una cantina condivisa con te' ELSE 'Une cave partagée avec vous' END,
          CASE coalesce(v_langue, 'fr')
            WHEN 'en' THEN format('%s gave you access to the cellar “%s”.', v_nom, v_cave)
            WHEN 'es' THEN format('%s te ha dado acceso a la bodega «%s».', v_nom, v_cave)
            WHEN 'it' THEN format('%s ti ha dato accesso alla cantina «%s».', v_nom, v_cave)
            ELSE format('%s vous ouvre sa cave « %s ».', v_nom, v_cave) END,
          jsonb_build_object('cellar_id', NEW.cellar_id, 'role', NEW.role, 'cellar_name', coalesce(v_cave, ''), 'actor_name', v_nom));
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RETURN NEW; -- le partage se fait toujours, même si l'avis ne part pas
END;
$$;
REVOKE ALL ON FUNCTION public.prevenir_du_partage() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS prevenir_du_partage ON public.cellar_members;
CREATE TRIGGER prevenir_du_partage AFTER INSERT ON public.cellar_members FOR EACH ROW EXECUTE FUNCTION public.prevenir_du_partage();

-- Accorder l'accès à un ami, ou répondre à sa demande : les deux gestes de l'app, en une fois.
CREATE OR REPLACE FUNCTION public.accorder_acces_cave(p_cave UUID, p_ami UUID, p_role TEXT DEFAULT 'viewer')
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid();
BEGIN
  IF v_moi IS NULL OR public.est_anonyme() THEN RAISE EXCEPTION 'session_requise'; END IF;
  IF p_role NOT IN ('viewer', 'editor') THEN RAISE EXCEPTION 'role_invalide'; END IF;
  IF NOT public.is_cellar_admin(p_cave, v_moi) THEN RAISE EXCEPTION 'pas_admin' USING ERRCODE = '42501'; END IF;
  IF p_ami IS NULL OR p_ami = v_moi OR public.est_proprietaire_cave(p_cave, p_ami) THEN RAISE EXCEPTION 'destinataire_invalide'; END IF;
  IF NOT public.peut_partager_avec(p_cave, p_ami) THEN RAISE EXCEPTION 'pas_ami'; END IF;
  INSERT INTO cellar_members (cellar_id, user_id, role) VALUES (p_cave, p_ami, p_role)
  ON CONFLICT (cellar_id, user_id) DO UPDATE SET role = EXCLUDED.role;
  RETURN jsonb_build_object('success', true, 'cellar_id', p_cave, 'role', p_role);
END;
$$;

CREATE OR REPLACE FUNCTION public.repondre_acces_cave(
  p_demandeur UUID, p_accepter BOOLEAN, p_role TEXT DEFAULT 'viewer', p_demande UUID DEFAULT NULL, p_cave UUID DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_moi UUID := auth.uid(); v_cave UUID; v_demande UUID; v_nom TEXT; v_langue TEXT; r JSONB;
BEGIN
  IF v_moi IS NULL OR public.est_anonyme() THEN RAISE EXCEPTION 'session_requise'; END IF;
  SELECT id, cellar_id INTO v_demande, v_cave FROM cellar_access_requests
   WHERE requester_id = p_demandeur AND (id = p_demande OR cellar_id = p_cave)
     AND (owner_id = v_moi OR public.is_cellar_admin(cellar_id, v_moi))
   ORDER BY (id = p_demande) DESC NULLS LAST LIMIT 1;
  -- Une demande d'avant la table : il n'en reste que la notification, dans ma boîte.
  IF v_cave IS NULL AND EXISTS (SELECT 1 FROM user_notifications n WHERE n.user_id = v_moi AND n.actor_id = p_demandeur AND n.type = 'cellar_request') THEN
    v_cave := p_cave;
    IF v_cave IS NULL THEN SELECT id INTO v_cave FROM cellars WHERE owner_id = v_moi ORDER BY created_at LIMIT 1; END IF;
  END IF;
  IF v_cave IS NULL THEN RAISE EXCEPTION 'aucune_demande'; END IF;

  IF p_accepter THEN
    r := public.accorder_acces_cave(v_cave, p_demandeur, p_role);
  ELSE
    SELECT coalesce(nullif(btrim(display_name), ''), 'Un ami') INTO v_nom FROM profiles WHERE id = v_moi;
    SELECT a.langue INTO v_langue FROM appareils_push a WHERE a.user_id = p_demandeur ORDER BY a.maj_le DESC LIMIT 1;
    IF NOT public.est_bloque(v_moi, p_demandeur) THEN
      INSERT INTO user_notifications (user_id, actor_id, type, title, body, data)
      VALUES (p_demandeur, v_moi, 'cellar_rejected',
              CASE coalesce(v_langue, 'fr') WHEN 'en' THEN 'Access request declined' WHEN 'es' THEN 'Solicitud de acceso rechazada'
                                            WHEN 'it' THEN 'Richiesta di accesso rifiutata' ELSE 'Demande d''accès refusée' END,
              CASE coalesce(v_langue, 'fr') WHEN 'en' THEN format('%s declined your request for access to their cellar.', v_nom)
                                            WHEN 'es' THEN format('%s ha rechazado tu solicitud de acceso a su bodega.', v_nom)
                                            WHEN 'it' THEN format('%s ha rifiutato la tua richiesta di accesso alla sua cantina.', v_nom)
                                            ELSE format('%s a décliné votre demande d''accès à sa cave.', v_nom) END,
              jsonb_build_object('actor_name', v_nom));
    END IF;
    r := jsonb_build_object('success', true);
  END IF;
  UPDATE cellar_access_requests SET status = CASE WHEN p_accepter THEN 'accepted' ELSE 'rejected' END, responded_at = now() WHERE id = v_demande;
  DELETE FROM user_notifications WHERE user_id = v_moi AND actor_id = p_demandeur AND type = 'cellar_request';
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.accorder_acces_cave(UUID, UUID, TEXT), public.repondre_acces_cave(UUID, BOOLEAN, TEXT, UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accorder_acces_cave(UUID, UUID, TEXT), public.repondre_acces_cave(UUID, BOOLEAN, TEXT, UUID, UUID) TO authenticated;

-- ═════════════════════════════════════════════════════════════════════════════
-- 4. L'ancienne 076 : amitiés, notifications, demandes d'accès
-- ═════════════════════════════════════════════════════════════════════════════
-- « FOR ALL » laissait n'importe qui se déclarer ami accepté de n'importe qui, et écrire une fausse
-- notification dans la boîte d'un autre.
ALTER TABLE public.friendships            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_notifications     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cellar_access_requests ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "friendships_access_policy" ON public.friendships;
DROP POLICY IF EXISTS amities_lire ON public.friendships;
DROP POLICY IF EXISTS amities_retirer ON public.friendships;
CREATE POLICY amities_lire ON public.friendships FOR SELECT TO authenticated USING (auth.uid() IN (user_id, friend_id));
CREATE POLICY amities_retirer ON public.friendships FOR DELETE TO authenticated USING (auth.uid() IN (user_id, friend_id));
REVOKE ALL ON public.friendships FROM anon;
REVOKE INSERT, UPDATE, TRUNCATE ON public.friendships FROM authenticated;

DROP POLICY IF EXISTS "user_notifications_policy" ON public.user_notifications;
DROP POLICY IF EXISTS "user_notifications_delete_policy" ON public.user_notifications;
DROP POLICY IF EXISTS notifications_lire ON public.user_notifications;
DROP POLICY IF EXISTS notifications_effacer ON public.user_notifications;
DROP POLICY IF EXISTS notifications_lues ON public.user_notifications;
CREATE POLICY notifications_lire ON public.user_notifications FOR SELECT TO authenticated USING (auth.uid() = user_id);
CREATE POLICY notifications_effacer ON public.user_notifications FOR DELETE TO authenticated USING (auth.uid() = user_id);
CREATE POLICY notifications_lues ON public.user_notifications FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
REVOKE ALL ON public.user_notifications FROM anon;
REVOKE INSERT, UPDATE, TRUNCATE ON public.user_notifications FROM authenticated;
GRANT UPDATE (is_read) ON public.user_notifications TO authenticated;

DROP POLICY IF EXISTS "cellar_access_requests_policy" ON public.cellar_access_requests;
DROP POLICY IF EXISTS demandes_lire ON public.cellar_access_requests;
DROP POLICY IF EXISTS demandes_repondre ON public.cellar_access_requests;
DROP POLICY IF EXISTS demandes_retirer ON public.cellar_access_requests;
CREATE POLICY demandes_lire ON public.cellar_access_requests FOR SELECT TO authenticated USING (auth.uid() IN (owner_id, requester_id));
CREATE POLICY demandes_repondre ON public.cellar_access_requests FOR UPDATE TO authenticated USING (auth.uid() = owner_id) WITH CHECK (auth.uid() = owner_id);
CREATE POLICY demandes_retirer ON public.cellar_access_requests FOR DELETE TO authenticated USING (auth.uid() IN (owner_id, requester_id));
REVOKE ALL ON public.cellar_access_requests FROM anon;
REVOKE INSERT, UPDATE, TRUNCATE ON public.cellar_access_requests FROM authenticated;
GRANT UPDATE (status, responded_at) ON public.cellar_access_requests TO authenticated;

-- ═════════════════════════════════════════════════════════════════════════════
-- 5. Le blocage, respecté par les fonctions de partage
-- ═════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.chercher_des_membres(p_texte TEXT)
RETURNS TABLE(id UUID, display_name TEXT, avatar_url TEXT)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth
AS $$
DECLARE
  v_q    TEXT := lower(btrim(replace(coalesce(p_texte, ''), '@', '')));
  v_like TEXT;
BEGIN
  IF auth.uid() IS NULL OR public.est_anonyme() THEN RAISE EXCEPTION 'compte_requis'; END IF;
  IF char_length(v_q) < 2 OR char_length(v_q) > 60 THEN RETURN; END IF;
  -- Les jokers tapés (%, _) sont des caractères, pas des jokers.
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  RETURN QUERY
    SELECT p.id, p.display_name, p.avatar_url
    FROM public.profiles p
    WHERE p.id <> auth.uid()
      AND NOT public.est_bloque(p.id, auth.uid())
      AND (lower(coalesce(p.display_name, '')) LIKE v_like
           OR coalesce(public.pseudo_du_profil(p.avatar_url), '') LIKE v_like)
    ORDER BY (public.pseudo_du_profil(p.avatar_url) = v_q) DESC NULLS LAST,
             (lower(p.display_name) = v_q) DESC NULLS LAST,
             p.display_name
    LIMIT 20;
END;
$$;

-- Les quatre fonctions suivantes gardent leur corps (066, 067, 069, 074, 075) ; le blocage s'ajoute en tête.
DO $$
DECLARE
  r RECORD; v_def TEXT; v_apres TEXT;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('public.proposer_degustation(uuid,jsonb,numeric,jsonb,text,text,text,jsonb,text)', 'p_pour', $x$RAISE EXCEPTION 'pas_ami';$x$),
      ('public.palais_d_un_ami(uuid)',                                                    'p_ami',  $x$RAISE EXCEPTION 'pas_ami';$x$),
      ('public.inviter_a_noter(uuid,jsonb,text)',                                         'p_ami',  $x$RAISE EXCEPTION 'pas_ami';$x$),
      ('public.request_friend_cellar_access(uuid,text,uuid,text)',                        'p_target_owner_id', $x$RAISE EXCEPTION 'pas_ami';$x$)
    ) AS f(signature, cible, refus)
  LOOP
    v_def := pg_get_functiondef(to_regprocedure(r.signature));
    IF v_def IS NULL THEN RAISE EXCEPTION 'fonction absente : %', r.signature; END IF;
    IF position('est_bloque' IN v_def) > 0 THEN CONTINUE; END IF;
    -- Le premier BEGIN du corps : la garde passe avant tout le reste.
    v_apres := regexp_replace(v_def, E'\\nBEGIN\\n',
                 format(E'\nBEGIN\n  IF public.est_bloque(auth.uid(), %s) THEN\n    %s\n  END IF;\n', r.cible, r.refus));
    IF v_apres = v_def THEN RAISE EXCEPTION 'garde non posée sur %', r.signature; END IF;
    EXECUTE v_apres;
  END LOOP;

  -- L'avis « a ajouté des bouteilles » : pas entre deux personnes dont l'une a bloqué l'autre.
  v_def := pg_get_functiondef(to_regprocedure('public.signaler_ajout_en_cave()'));
  IF position('est_bloque' IN v_def) = 0 THEN
    v_apres := regexp_replace(v_def, E'  LOOP\\n', E'  LOOP\n    CONTINUE WHEN public.est_bloque(v_membre, v_acteur);\n');
    IF v_apres = v_def THEN RAISE EXCEPTION 'garde non posée sur signaler_ajout_en_cave'; END IF;
    EXECUTE v_apres;
  END IF;
END $$;

-- ═════════════════════════════════════════════════════════════════════════════
-- 6. L'annuaire : on ne voit que les siens
-- ═════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.peut_voir_le_profil(p_id UUID)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT p_id = auth.uid() OR (NOT public.est_bloque(p_id, auth.uid()) AND (
    EXISTS (SELECT 1 FROM friendships f WHERE (f.user_id = auth.uid() AND f.friend_id = p_id) OR (f.friend_id = auth.uid() AND f.user_id = p_id))
    OR EXISTS (SELECT 1 FROM cellar_members a JOIN cellar_members b ON b.cellar_id = a.cellar_id WHERE a.user_id = auth.uid() AND b.user_id = p_id)
    OR EXISTS (SELECT 1 FROM cellars c JOIN cellar_members m ON m.cellar_id = c.id WHERE m.user_id = auth.uid() AND c.owner_id = p_id)
    OR EXISTS (SELECT 1 FROM user_notifications n WHERE n.user_id = auth.uid() AND n.actor_id = p_id)
    OR EXISTS (SELECT 1 FROM cellar_access_requests r WHERE r.status = 'pending' AND ((r.owner_id = auth.uid() AND r.requester_id = p_id) OR (r.requester_id = auth.uid() AND r.owner_id = p_id)))
    OR EXISTS (SELECT 1 FROM degustations_proposees d WHERE d.statut = 'a_accepter' AND ((d.pour_id = auth.uid() AND d.auteur_id = p_id) OR (d.auteur_id = auth.uid() AND d.pour_id = p_id)))
    -- Une invitation close ne laisse rien voir : acceptée, on est déjà membres de la même cave.
    OR EXISTS (SELECT 1 FROM cellar_invites i WHERE i.status = 'pending' AND i.invited_by = p_id AND (i.invited_user_id = auth.uid()
               OR lower(i.invited_email) = lower(coalesce(auth.jwt() ->> 'email', ''))))
    OR EXISTS (SELECT 1 FROM cellar_invites i WHERE i.status = 'pending' AND i.invited_by = auth.uid() AND i.invited_user_id = p_id)));
$$;
REVOKE ALL ON FUNCTION public.peut_voir_le_profil(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peut_voir_le_profil(UUID) TO authenticated;

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public profiles are viewable by everyone." ON public.profiles;
DROP POLICY IF EXISTS profils_des_siens ON public.profiles;
CREATE POLICY profils_des_siens ON public.profiles FOR SELECT TO authenticated USING (public.peut_voir_le_profil(id));
REVOKE ALL ON public.profiles FROM anon;

-- Un pseudo est-il libre ? Sans parcourir l'annuaire.
CREATE OR REPLACE FUNCTION public.pseudo_disponible(p_pseudo TEXT)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT CASE WHEN auth.uid() IS NULL OR length(btrim(replace(coalesce(p_pseudo, ''), '@', ''))) < 3 THEN false
    ELSE NOT EXISTS (SELECT 1 FROM profiles p WHERE p.id <> auth.uid()
                      AND public.pseudo_du_profil(p.avatar_url) = lower(btrim(replace(p_pseudo, '@', '')))) END;
$$;
REVOKE ALL ON FUNCTION public.pseudo_disponible(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pseudo_disponible(TEXT) TO authenticated;

-- L'annuaire fermé, l'app 88 ne voit plus les pseudos pris : c'est le serveur qui refuse un doublon.
CREATE OR REPLACE FUNCTION public.pseudo_unique()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_nouveau TEXT := public.pseudo_du_profil(NEW.avatar_url);
BEGIN
  IF v_nouveau IS NULL THEN RETURN NEW; END IF;
  -- Un upsert passe par INSERT même quand la ligne existe : c'est alors l'UPDATE qui juge.
  IF TG_OP = 'INSERT' AND EXISTS (SELECT 1 FROM profiles WHERE id = NEW.id) THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND v_nouveau IS NOT DISTINCT FROM public.pseudo_du_profil(OLD.avatar_url) THEN RETURN NEW; END IF;
  IF EXISTS (SELECT 1 FROM profiles p WHERE p.id <> NEW.id AND public.pseudo_du_profil(p.avatar_url) = v_nouveau) THEN
    RAISE EXCEPTION 'pseudo_pris' USING ERRCODE = '23505';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.pseudo_unique() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS pseudo_unique ON public.profiles;
CREATE TRIGGER pseudo_unique BEFORE INSERT OR UPDATE OF avatar_url ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.pseudo_unique();

-- La 046 retirait le téléphone et l'adresse, et la photo avec : choisir un pseudo effaçait son avatar.
CREATE OR REPLACE FUNCTION public.profiles_sans_coordonnees()
RETURNS trigger LANGUAGE plpgsql SET search_path = public
AS $$
DECLARE v_pseudo TEXT; v_avatar TEXT;
BEGIN
  IF NEW.avatar_url LIKE 'meta://%' THEN
    v_pseudo := substring(NEW.avatar_url from '[?&]u=([^&]*)');
    v_avatar := substring(NEW.avatar_url from '[?&]avatar=([^&]*)');
    NEW.avatar_url := 'meta://?u=' || coalesce(v_pseudo, '')
      || CASE WHEN coalesce(v_avatar, '') <> '' AND v_avatar NOT ILIKE 'meta%' AND length(v_avatar) <= 400000 THEN '&avatar=' || v_avatar ELSE '' END;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS profiles_sans_coordonnees ON public.profiles;
CREATE TRIGGER profiles_sans_coordonnees BEFORE INSERT OR UPDATE OF avatar_url ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.profiles_sans_coordonnees();

-- ═════════════════════════════════════════════════════════════════════════════
-- 7. Supprimer un compte, entièrement
-- ═════════════════════════════════════════════════════════════════════════════
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tasting_log_bottle_id_fkey' AND confdeltype <> 'n') THEN
    ALTER TABLE public.tasting_log DROP CONSTRAINT tasting_log_bottle_id_fkey;
    ALTER TABLE public.tasting_log ADD CONSTRAINT tasting_log_bottle_id_fkey FOREIGN KEY (bottle_id) REFERENCES public.bottles(id) ON DELETE SET NULL;
  END IF;
END $$;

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

-- ═════════════════════════════════════════════════════════════════════════════
-- 8. Les journaux : sous son nom seulement
-- ═════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS "insert_diagnostic_logs" ON public.app_diagnostic_logs;
CREATE POLICY "insert_diagnostic_logs" ON public.app_diagnostic_logs FOR INSERT TO anon, authenticated
  WITH CHECK (
    ((auth.uid() IS NULL AND user_id IS NULL) OR (auth.uid() IS NOT NULL AND (user_id IS NULL OR user_id = auth.uid())))
    AND length(coalesce(tag, '')) BETWEEN 1 AND 120
    AND length(coalesce(level, '')) BETWEEN 1 AND 20
    AND length(coalesce(message, '')) <= 8000
    AND (error_details IS NULL OR length(error_details) <= 20000)
    AND (platform IS NULL OR length(platform) <= 60)
    AND (app_version IS NULL OR length(app_version) <= 60)
    AND (device_id IS NULL OR length(device_id) <= 256)
    AND (metadata IS NULL OR length(metadata::text) <= 20000));
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.app_diagnostic_logs FROM anon;
REVOKE UPDATE, TRUNCATE, REFERENCES, TRIGGER ON public.app_diagnostic_logs FROM authenticated;

-- ═════════════════════════════════════════════════════════════════════════════
-- 9. Les fonctions héritées : chemin de recherche fixé, rien d'ouvert par défaut
-- ═════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS f FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
      LEFT JOIN pg_depend d ON d.objid = p.oid AND d.deptype = 'e'
     WHERE n.nspname = 'public' AND p.prosecdef AND p.prokind = 'f' AND d.objid IS NULL
       AND NOT EXISTS (SELECT 1 FROM unnest(coalesce(p.proconfig, '{}')) c WHERE c LIKE 'search_path=%')
  LOOP
    EXECUTE format('ALTER FUNCTION %s SET search_path = public, extensions', r.f);
  END LOOP;

  -- Les fonctions des déclencheurs ne s'appellent pas à la main.
  FOR r IN
    SELECT p.oid::regprocedure AS f FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
      LEFT JOIN pg_depend d ON d.objid = p.oid AND d.deptype = 'e'
     WHERE n.nspname = 'public' AND p.prorettype = 'trigger'::regtype AND d.objid IS NULL
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.f);
  END LOOP;

  -- Les aides de la 074, lues par les politiques : à ceux qui en ont besoin, pas à tous.
  FOR r IN
    SELECT p.oid::regprocedure AS f FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname IN ('is_cellar_member', 'is_cellar_admin', 'is_cellar_editor_or_admin', 'est_proprietaire_cave', 'est_anonyme', 'pseudo_du_profil')
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC', r.f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon, authenticated, service_role', r.f);
  END LOOP;

  -- La revalorisation du catalogue lit les bouteilles de tout le monde : au serveur seul.
  FOR r IN
    SELECT p.oid::regprocedure AS f FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname IN ('get_wines_needing_revaluation', 'record_wine_valuation')
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.f);
  END LOOP;
END $$;

-- ═════════════════════════════════════════════════════════════════════════════
-- 10. Les ouvertures de la phase de test se referment
-- ═════════════════════════════════════════════════════════════════════════════
INSERT INTO public.app_config (cle, valeur) VALUES ('ia_session_obligatoire', 'true'::jsonb), ('admin_detail_nominatif', 'false'::jsonb)
ON CONFLICT (cle) DO UPDATE SET valeur = EXCLUDED.valeur;

-- Le rôle d'analyse (tool/feedback.sh) : les journaux, l'usage, les coûts, les signalements, le
-- catalogue. Plus les palais, ni le contenu des dégustations, ni ce qui se dit au sommelier d'une carte.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'chatmelier_feedback_ro') THEN RETURN; END IF;
  DROP POLICY IF EXISTS palais_utilisateur_analyse ON public.palais_utilisateur;
  REVOKE ALL ON public.palais_utilisateur FROM chatmelier_feedback_ro;
  REVOKE ALL ON public.tasting_log FROM chatmelier_feedback_ro;
  GRANT SELECT (id, wine_id, consumed_at) ON public.tasting_log TO chatmelier_feedback_ro; -- feedback.sh --couverture
  DROP POLICY IF EXISTS feedback_ro_select ON public.app_diagnostic_logs;
  CREATE POLICY feedback_ro_select ON public.app_diagnostic_logs FOR SELECT TO chatmelier_feedback_ro USING (tag <> 'MENU_CHAT');
END $$;

-- ═════════════════════════════════════════════════════════════════════════════
-- 11. Le push : signé par un secret du coffre
-- ═════════════════════════════════════════════════════════════════════════════
-- Le secret vit dans Vault (nom « push_secret »), jamais dans app_config. Sans lui, rien ne change :
-- la fonction `envoyer-push` ne l'exige qu'une fois posé de son côté (PUSH_SECRET).
CREATE OR REPLACE FUNCTION public.demander_le_push()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_reglage JSONB; v_secret TEXT; v_entetes JSONB := '{"Content-Type": "application/json"}'::jsonb;
BEGIN
  SELECT valeur INTO v_reglage FROM app_config WHERE cle = 'push';
  IF v_reglage IS NULL OR coalesce((v_reglage ->> 'actif')::boolean, true) IS FALSE
     OR v_reglage ->> 'url' IS NULL OR to_regnamespace('net') IS NULL THEN
    RETURN NEW;
  END IF;
  IF to_regclass('vault.decrypted_secrets') IS NOT NULL THEN
    BEGIN
      EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1 LIMIT 1' INTO v_secret USING 'push_secret';
    EXCEPTION WHEN OTHERS THEN v_secret := NULL; -- coffre illisible : le push part sans secret
    END;
  END IF;
  IF coalesce(v_secret, '') <> '' THEN v_entetes := v_entetes || jsonb_build_object('x-push-secret', v_secret); END IF;
  -- Dynamique : la fonction se crée même là où pg_net n'existe pas.
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_reglage ->> 'url', jsonb_build_object('notification_id', NEW.id), v_entetes;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- Jamais au prix de la notification : elle reste dans la boîte.
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.demander_le_push() FROM PUBLIC, anon, authenticated;

-- ═════════════════════════════════════════════════════════════════════════════
-- 12. Un verre, une ligne de journal (Caro, 06/11)
-- ═════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.accepter_degustation(p_id UUID)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_moi      UUID := auth.uid();
  d          public.degustations_proposees%ROWTYPE;
  v_vin      UUID := gen_random_uuid();
  v_log      UUID := gen_random_uuid();
  v_auteur   TEXT;
  v_moi_nom  TEXT;
  v_convives JSONB;
  v_cepages  JSONB;
  v_annee    INT;
  v_deja     RECORD;
BEGIN
  IF v_moi IS NULL THEN RAISE EXCEPTION 'session_requise'; END IF;
  SELECT * INTO d FROM public.degustations_proposees WHERE id = p_id AND pour_id = v_moi FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'proposition_introuvable'; END IF;
  IF d.statut <> 'a_accepter' THEN RAISE EXCEPTION 'deja_decidee'; END IF;

  SELECT coalesce(nullif(btrim(p.display_name), ''), 'Chatmelier') INTO v_auteur FROM public.profiles p WHERE p.id = d.auteur_id;
  SELECT coalesce(btrim(p.display_name), '') INTO v_moi_nom FROM public.profiles p WHERE p.id = v_moi;
  v_annee := CASE WHEN (d.vin ->> 'millesime') ~ '^[0-9]{4}$' THEN (d.vin ->> 'millesime')::int END;
  -- « Vu avec Caro » : l'auteur parmi les convives, une fois, sans le destinataire lui-même, et sans
  -- « Moi », le nom que porte le profil de l'auteur chez lui.
  SELECT coalesce(jsonb_agg(c ORDER BY c), '[]'::jsonb) INTO v_convives
    FROM (SELECT DISTINCT btrim(x) AS c
            FROM jsonb_array_elements_text(d.convives || to_jsonb(coalesce(v_auteur, 'Chatmelier'))) x
           WHERE btrim(x) <> '' AND btrim(x) <> coalesce(v_moi_nom, '')
             AND lower(btrim(x)) NOT IN ('moi', 'me', 'yo', 'io')) t;

  -- Déjà au journal, le même soir (une invitation à noter ouverte avant) : c'est elle qu'on complète,
  -- au lieu d'en écrire une seconde. La même règle que l'app (`MemeVerre`, dix-huit heures).
  SELECT t.id, t.rating, t.wine_id, t.co_tasters INTO v_deja
    FROM public.tasting_log t JOIN public.wines w ON w.id = t.wine_id
   WHERE t.user_id = v_moi
     AND t.consumed_at BETWEEN d.degustee_le - INTERVAL '18 hours' AND d.degustee_le + INTERVAL '18 hours'
     AND lower(btrim(w.name)) = lower(btrim(d.vin ->> 'nom'))
     AND (w.vintage IS NULL OR v_annee IS NULL OR w.vintage = v_annee)
     AND (coalesce(btrim(w.producer), '') = '' OR coalesce(btrim(d.vin ->> 'producteur'), '') = ''
          OR lower(btrim(w.producer)) = lower(btrim(d.vin ->> 'producteur')))
   ORDER BY (t.rating IS NULL), abs(extract(epoch FROM t.consumed_at - d.degustee_le)) LIMIT 1;

  IF v_deja.id IS NOT NULL THEN
    v_log := v_deja.id; v_vin := v_deja.wine_id;
    UPDATE public.tasting_log t
       SET rating       = coalesce(t.rating, d.note),
           rating_scale = CASE WHEN t.rating IS NULL THEN 10 ELSE t.rating_scale END,
           fault        = coalesce(t.fault, d.defaut),
           food_paired  = coalesce(nullif(btrim(t.food_paired), ''), d.plat),
           location_name = coalesce(nullif(btrim(t.location_name), ''), d.lieu),
           bottle_owner_name = coalesce(t.bottle_owner_name, d.proprietaire_nom),
           co_tasters   = (SELECT coalesce(jsonb_agg(DISTINCT c), '[]'::jsonb)
                             FROM jsonb_array_elements_text((CASE WHEN jsonb_typeof(to_jsonb(t.co_tasters)) = 'array' THEN to_jsonb(t.co_tasters) ELSE '[]'::jsonb END) || v_convives) c
                            WHERE lower(btrim(c)) NOT IN ('moi', 'me', 'yo', 'io'))
     WHERE t.id = v_log;
  ELSE
    v_cepages := CASE WHEN jsonb_typeof(d.vin -> 'cepages') = 'array'
                      THEN (SELECT coalesce(jsonb_agg(jsonb_build_object('name', g)), '[]'::jsonb)
                              FROM jsonb_array_elements_text(d.vin -> 'cepages') g)
                      ELSE '[]'::jsonb END;
    INSERT INTO public.wines (id, name, producer, vintage, wine_type, region, appellation, country, grapes, image_url, created_by)
    VALUES (v_vin, d.vin ->> 'nom', nullif(d.vin ->> 'producteur', ''), v_annee,
            nullif(d.vin ->> 'couleur', ''), nullif(d.vin ->> 'region', ''), nullif(d.vin ->> 'appellation', ''),
            nullif(d.vin ->> 'pays', ''), v_cepages, nullif(d.vin ->> 'photo', ''), v_moi);
    INSERT INTO public.tasting_log (id, wine_id, user_id, rating, rating_scale, occasion, food_paired, photo_url,
                                    consumed_at, co_tasters, bottle_owner_name, location_name, is_external, fault)
    VALUES (v_log, v_vin, v_moi, d.note, 10, d.lieu, d.plat, nullif(d.vin ->> 'photo', ''), d.degustee_le, v_convives,
            d.proprietaire_nom, d.lieu, true, d.defaut);
  END IF;

  UPDATE public.degustations_proposees SET statut = 'acceptee', decidee_le = now(), tasting_log_id = v_log WHERE id = p_id;
  UPDATE public.user_notifications SET is_read = true
   WHERE user_id = v_moi AND type = 'degustation_a_accepter' AND data ->> 'degustation_id' = p_id::text;

  -- Elle l'a déjà noté elle-même : le palais a appris d'elle, pas de ce qu'un ami a répondu à sa place.
  RETURN jsonb_build_object('tasting_log_id', v_log, 'wine_id', v_vin,
                            'questionnaire', CASE WHEN v_deja.id IS NOT NULL AND v_deja.rating IS NOT NULL THEN NULL ELSE d.questionnaire END,
                            'defaut', d.defaut, 'vin', d.vin, 'auteur', v_auteur, 'deja', v_deja.id IS NOT NULL);
END;
$$;
REVOKE ALL ON FUNCTION public.accepter_degustation(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accepter_degustation(UUID) TO authenticated;

-- ═════════════════════════════════════════════════════════════════════════════
-- 13. Les favoris, et les corrections de la carte des goûts, gardés au serveur
-- ═════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.vins_favoris (
  user_id UUID NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  cle     TEXT NOT NULL CHECK (length(cle) BETWEEN 1 AND 120),
  cree_le TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, cle)
);
ALTER TABLE public.vins_favoris ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS vins_favoris_les_miens ON public.vins_favoris;
CREATE POLICY vins_favoris_les_miens ON public.vins_favoris FOR ALL TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid() AND NOT public.est_anonyme());
REVOKE ALL ON public.vins_favoris FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.vins_favoris TO authenticated;
GRANT ALL ON public.vins_favoris TO service_role;

ALTER TABLE public.palais_utilisateur ADD COLUMN IF NOT EXISTS corrections JSONB NOT NULL DEFAULT '{}'::jsonb;

-- ═════════════════════════════════════════════════════════════════════════════
-- 14. La facture de l'IA : une suite de scan ne sert qu'une fois, les tâches chères moins souvent
-- ═════════════════════════════════════════════════════════════════════════════
-- `scan-label` rend le vin lu avec une suite signée, qui permet d'en demander la description. Sans
-- mémoire, une même suite se rejouait dix minutes, hors quota. Au serveur seul ; vidée d'elle-même.
CREATE TABLE IF NOT EXISTS public.suites_de_scan (
  jti     UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  le      TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.suites_de_scan ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.suites_de_scan FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.suites_de_scan TO service_role;

CREATE OR REPLACE FUNCTION public.consommer_suite_de_scan(p_jti UUID, p_user UUID)
RETURNS BOOLEAN LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  DELETE FROM suites_de_scan WHERE le < now() - INTERVAL '1 hour';
  INSERT INTO suites_de_scan (jti, user_id) VALUES (p_jti, p_user) ON CONFLICT DO NOTHING;
  RETURN FOUND;
END;
$$;
REVOKE ALL ON FUNCTION public.consommer_suite_de_scan(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consommer_suite_de_scan(UUID, UUID) TO service_role;

-- Ce qui cherche sur Google ou parle est le plus cher. Fusion : les autres plafonds restent.
INSERT INTO public.app_config (cle, valeur) VALUES ('quotas_ia', '{}'::jsonb) ON CONFLICT (cle) DO NOTHING;
UPDATE public.app_config
   SET valeur = valeur || '{
         "cepages":         {"compte": 15, "anonyme": 3},
         "recit":           {"compte": 10, "anonyme": 2},
         "voix":            {"compte": 10, "anonyme": 0},
         "fiche_recherche": {"compte": 5,  "anonyme": 0}
       }'::jsonb
 WHERE cle = 'quotas_ia';

-- ═════════════════════════════════════════════════════════════════════════════
-- 15. Le ménage de chaque nuit (053, 061, 063) : replanifié s'il en manque
-- ═════════════════════════════════════════════════════════════════════════════
-- pg_cron est actif en production (vu le 01/12). Pour regarder :
--   SELECT jobname, schedule, active FROM cron.job ORDER BY 1;
DO $$
DECLARE r RECORD; v_la BOOLEAN;
BEGIN
  IF to_regclass('cron.job') IS NULL THEN RETURN; END IF;
  FOR r IN SELECT * FROM (VALUES
      ('chatmelier_purge_anonymes', '17 3 * * *', 'SELECT public.purge_comptes_anonymes(30)'),
      ('chatmelier_purge_tables',   '7 * * * *',  'SELECT public.purge_expired_table_sessions()'),
      ('chatmelier_menage',         '37 3 * * *', 'SELECT public.menage_quotidien()'),
      ('chatmelier_durees',         '47 3 * * *', 'SELECT public.purger_selon_les_durees()'),
      ('purge-cartes-de-lieux',     '23 4 * * *', 'DELETE FROM public.cartes_de_lieux WHERE deposee_le < now() - INTERVAL ''180 days''')
    ) AS j(nom, quand, quoi)
  LOOP
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM cron.job WHERE jobname = $1)' INTO v_la USING r.nom;
    IF NOT v_la THEN EXECUTE 'SELECT cron.schedule($1, $2, $3)' USING r.nom, r.quand, r.quoi; END IF;
  END LOOP;
EXCEPTION WHEN insufficient_privilege THEN
  RAISE NOTICE 'ménage non planifié : %', SQLERRM;
END $$;

SELECT point, CASE WHEN fait THEN 'tout est en place' ELSE '❌ À REGARDER' END AS etat FROM (VALUES
  ('invitations réservées aux admins',  NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'cellar_invites' AND policyname LIKE 'Invited users%')),
  ('écritures directes fermées',        NOT has_table_privilege('authenticated', 'public.friendships', 'INSERT') AND NOT has_table_privilege('authenticated', 'public.user_notifications', 'INSERT')),
  ('annuaire fermé',                    NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'profiles' AND policyname LIKE 'Public profiles%')),
  ('blocage respecté partout',          (SELECT bool_and(position('est_bloque' IN pg_get_functiondef(p.oid)) > 0) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                                          WHERE n.nspname = 'public' AND p.proname IN ('proposer_degustation', 'palais_d_un_ami', 'inviter_a_noter', 'request_friend_cellar_access', 'signaler_ajout_en_cave', 'chercher_des_membres'))),
  ('chemins de recherche fixés',        NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace LEFT JOIN pg_depend d ON d.objid = p.oid AND d.deptype = 'e'
                                          WHERE n.nspname = 'public' AND p.prosecdef AND p.prokind = 'f' AND d.objid IS NULL
                                            AND NOT EXISTS (SELECT 1 FROM unnest(coalesce(p.proconfig, '{}')) c WHERE c LIKE 'search_path=%'))),
  ('phase de test refermée',            (SELECT count(*) FROM app_config WHERE (cle = 'ia_session_obligatoire' AND valeur = 'true'::jsonb) OR (cle = 'admin_detail_nominatif' AND valeur = 'false'::jsonb)) = 2),
  ('facture de l''IA',                   to_regprocedure('public.consommer_suite_de_scan(uuid,uuid)') IS NOT NULL
                                          AND EXISTS (SELECT 1 FROM app_config WHERE cle = 'quotas_ia' AND valeur ? 'fiche_recherche')),
  ('ménage de nuit planifié',           CASE WHEN to_regclass('cron.job') IS NULL THEN true ELSE
                                          (xpath('/row/n/text()', query_to_xml('SELECT count(*) AS n FROM cron.job WHERE jobname IN (''chatmelier_purge_anonymes'', ''chatmelier_purge_tables'', ''chatmelier_menage'', ''chatmelier_durees'', ''purge-cartes-de-lieux'')', false, true, '')))[1]::text::int = 5 END),
  ('favoris et corrections',            to_regclass('public.vins_favoris') IS NOT NULL AND EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'palais_utilisateur' AND column_name = 'corrections'))
) AS v(point, fait);
