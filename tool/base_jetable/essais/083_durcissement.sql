-- Essais de la migration 083 : le durcissement d'avant la sortie (audit du 01/12).
-- Le même fichier sert aux deux bases (`base_jetable.sh` et, par \ir, `base_fidele.sh`).
-- Personas dédiés (suffixe 083).

DO $$
DECLARE
  v_flavien UUID := '00000000-0000-0000-0000-0000000f0083';
  v_caro    UUID := '00000000-0000-0000-0000-0000000c0083';   -- amie de Flavien
  v_adrien  UUID := '00000000-0000-0000-0000-0000000a0083';   -- admin de sa cave, sans en être propriétaire
  v_inconnu UUID := '00000000-0000-0000-0000-0000000e0083';
  v_diane   UUID := '00000000-0000-0000-0000-0000000d0083';   -- propriétaire d'une autre cave
  v_invite  UUID := '00000000-0000-0000-0000-0000000b0083';   -- venue par le QR, sans compte
  v_cave    UUID := '00000000-0000-0000-0000-00000000ca83';
  v_cave2   UUID := '00000000-0000-0000-0000-00000000cb83';
  v_invit   UUID; v_n INT; v_json JSON; v_res JSONB; v_role TEXT; v_code TEXT; v_txt TEXT;
BEGIN
  INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
    (v_flavien, 'flavien083@x.fr', now(), '{"display_name":"Flavien"}'), (v_caro, 'Caro083@X.fr', now(), '{"display_name":"Caro"}'),
    (v_adrien, 'adrien083@x.fr', now(), '{"display_name":"Adrien"}'), (v_diane, 'diane083@x.fr', now(), '{"display_name":"Diane"}'),
    (v_inconnu, 'inconnu083@x.fr', NULL, '{"display_name":"Inconnu"}') ON CONFLICT DO NOTHING;
  INSERT INTO auth.users (id, is_anonymous, raw_user_meta_data) VALUES (v_invite, true, '{}') ON CONFLICT DO NOTHING;
  INSERT INTO public.profiles (id, display_name) VALUES (v_flavien, 'Flavien'), (v_caro, 'Caro'), (v_adrien, 'Adrien'),
    (v_inconnu, 'Inconnu'), (v_diane, 'Diane'), (v_invite, 'Invité') ON CONFLICT DO NOTHING;
  INSERT INTO public.cellars (id, owner_id, name) VALUES (v_cave, v_flavien, 'London'), (v_cave2, v_diane, 'Paris');
  INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES (v_cave, v_flavien, 'admin'), (v_cave, v_adrien, 'admin'), (v_cave2, v_diane, 'admin')
    ON CONFLICT (cellar_id, user_id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (v_flavien, v_caro, 'accepted');
  DELETE FROM public.user_notifications WHERE user_id IN (v_flavien, v_caro, v_adrien, v_diane);

  -- ── 1. Les invitations ──────────────────────────────────────────────────────────────
  -- La prise de contrôle : une invitation à soi, dont on change la cave, puis qu'on accepte.
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_user_id, role) VALUES (v_cave2, v_diane, v_inconnu, 'viewer') RETURNING id INTO v_invit;
  PERFORM public.essai_session(v_inconnu); SET LOCAL ROLE authenticated;
  UPDATE public.cellar_invites SET cellar_id = v_cave, role = 'editor' WHERE id = v_invit;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.cellar_invites WHERE id = v_invit AND cellar_id = v_cave2 AND role = 'viewer';
  IF v_n <> 1 THEN RAISE EXCEPTION 'FAILLE : un invité a déplacé son invitation vers une autre cave'; END IF;
  -- Même un admin ne déplace pas une invitation ; il la révoque, et ne la rouvre pas.
  PERFORM public.essai_session(v_diane); SET LOCAL ROLE authenticated;
  BEGIN UPDATE public.cellar_invites SET invite_code = 'choisi' WHERE id = v_invit; RAISE EXCEPTION 'FAILLE : code d''invitation choisi';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'invitation_intouchable' THEN RAISE; END IF; END;
  UPDATE public.cellar_invites SET status = 'revoked', responded_at = now() WHERE id = v_invit;
  BEGIN UPDATE public.cellar_invites SET status = 'pending' WHERE id = v_invit; RAISE EXCEPTION 'FAILLE : une invitation close se rouvre';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'invitation_close' THEN RAISE; END IF; END;
  RESET ROLE;
  SELECT status INTO v_txt FROM public.cellar_invites WHERE id = v_invit;
  IF v_txt IS DISTINCT FROM 'revoked' THEN RAISE EXCEPTION 'l''admin devait pouvoir révoquer (%)', v_txt; END IF;

  -- Par code : le compte sans e-mail est refusé ; l'amie entre ; le code ne sert qu'une fois.
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_email, role, invite_code) VALUES (v_cave, v_flavien, 'lien@chatmelier.app', 'editor', 'code-083-editeur-1') RETURNING id INTO v_invit;
  PERFORM public.essai_session(v_invite, true); SET LOCAL ROLE authenticated; v_json := public.accept_invite_by_code('code-083-editeur-1'); RESET ROLE;
  IF v_json ->> 'error' IS DISTINCT FROM 'compte_requis' THEN RAISE EXCEPTION 'invité sans compte : %', v_json; END IF;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; v_json := public.accept_invite_by_code(' code-083-editeur-1 '); RESET ROLE;
  SELECT role INTO v_role FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro;
  IF v_json ->> 'success' IS DISTINCT FROM 'true' OR v_role IS DISTINCT FROM 'editor' THEN RAISE EXCEPTION 'l''invitation par code : % / %', v_json, v_role; END IF;
  PERFORM public.essai_session(v_diane); SET LOCAL ROLE authenticated; v_json := public.accept_invite_by_code('code-083-editeur-1'); RESET ROLE;
  IF v_json ->> 'error' IS NULL THEN RAISE EXCEPTION 'FAILLE : un code servi deux fois'; END IF;
  -- Une invitation « lecteur » ne rétrograde pas une éditrice, ni le propriétaire.
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_email, role, invite_code) VALUES (v_cave, v_flavien, 'lien@chatmelier.app', 'viewer', 'code-083-lecteur-2');
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated; v_json := public.accept_invite_by_code('code-083-lecteur-2'); RESET ROLE;
  SELECT role INTO v_role FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_flavien;
  IF v_role IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'FAILLE : le propriétaire rétrogradé en %', v_role; END IF;
  SELECT status INTO v_txt FROM public.cellar_invites WHERE invite_code = 'code-083-lecteur-2';
  IF v_txt IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'l''invitation ouverte par le propriétaire doit rester ouverte (%)', v_txt; END IF;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; v_json := public.accept_invite_by_code('code-083-lecteur-2'); RESET ROLE;
  SELECT role INTO v_role FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro;
  IF v_role IS DISTINCT FROM 'editor' OR v_json ->> 'role' IS DISTINCT FROM 'editor' THEN RAISE EXCEPTION 'l''éditrice a été rétrogradée : %', v_json; END IF;
  -- Trente jours.
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_email, role, invite_code, created_at) VALUES (v_cave, v_flavien, 'lien@chatmelier.app', 'viewer', 'code-083-vieux-03', now() - INTERVAL '31 days');
  PERFORM public.essai_session(v_diane); SET LOCAL ROLE authenticated; v_json := public.accept_invite_by_code('code-083-vieux-03'); RESET ROLE;
  IF v_json ->> 'error' IS NULL THEN RAISE EXCEPTION 'une invitation de 31 jours a servi'; END IF;

  -- Par adresse : la casse ne compte pas ; une adresse non confirmée n'ouvre rien.
  DELETE FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro;
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_email, role) VALUES (v_cave, v_flavien, 'CARO083@x.fr', 'viewer') RETURNING id INTO v_invit;
  PERFORM public.essai_session(v_diane); SET LOCAL ROLE authenticated; v_json := public.accept_invite(v_invit); RESET ROLE;
  IF v_json ->> 'error' IS NULL THEN RAISE EXCEPTION 'FAILLE : accepter l''invitation d''une autre'; END IF;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; v_json := public.accept_invite(v_invit); RESET ROLE;
  IF v_json ->> 'success' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'invitation par adresse refusée : %', v_json; END IF;
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_email, role) VALUES (v_cave, v_flavien, 'inconnu083@x.fr', 'viewer') RETURNING id INTO v_invit;
  PERFORM public.essai_session(v_inconnu); SET LOCAL ROLE authenticated; v_json := public.accept_invite(v_invit); RESET ROLE;
  IF v_json ->> 'error' IS NULL THEN RAISE EXCEPTION 'FAILLE : une adresse jamais confirmée ouvre une cave'; END IF;
  UPDATE auth.users SET email_confirmed_at = now() WHERE id = v_inconnu;
  PERFORM public.essai_session(v_diane); SET LOCAL ROLE authenticated; v_json := public.decline_invite(v_invit); RESET ROLE;
  IF v_json ->> 'error' IS NULL THEN RAISE EXCEPTION 'FAILLE : décliner l''invitation d''un autre'; END IF;
  PERFORM public.essai_session(v_inconnu); SET LOCAL ROLE authenticated; v_json := public.decline_invite(v_invit); RESET ROLE;
  SELECT status INTO v_txt FROM public.cellar_invites WHERE id = v_invit;
  IF v_txt IS DISTINCT FROM 'declined' THEN RAISE EXCEPTION 'décliner : %', v_json; END IF;
  RAISE NOTICE '✓ 083 : une invitation ne se déplace pas, expire, ne rétrograde personne, et demande une adresse confirmée';

  -- ── 2. Les écritures directes ────────────────────────────────────────────────────────
  PERFORM public.essai_session(v_inconnu); SET LOCAL ROLE authenticated;
  BEGIN INSERT INTO public.friendships (user_id, friend_id, status) VALUES (v_inconnu, v_diane, 'accepted'); RAISE EXCEPTION 'FAILLE : ami accepté d''office';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.friendships SET status = 'accepted' WHERE user_id = v_inconnu; RAISE EXCEPTION 'FAILLE : accepter sa propre demande';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.user_notifications (user_id, actor_id, type, title, body) VALUES (v_diane, v_inconnu, 'cellar_granted', 'x', 'x'); RAISE EXCEPTION 'FAILLE : fausse notification';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.cellar_access_requests (cellar_id, owner_id, requester_id) VALUES (v_cave2, v_diane, v_inconnu); RAISE EXCEPTION 'FAILLE : demande d''accès directe';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  SELECT count(*) INTO v_n FROM public.friendships WHERE user_id = v_flavien; IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : amitiés d''un autre lisibles'; END IF;
  DELETE FROM public.friendships WHERE user_id = v_flavien;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.friendships WHERE user_id = v_flavien AND friend_id = v_caro; IF v_n <> 1 THEN RAISE EXCEPTION 'FAILLE : amitié d''autrui effacée'; END IF;
  -- Sa propre boîte : lire, marquer lu, effacer ; rien d'autre.
  INSERT INTO public.user_notifications (user_id, actor_id, type, title, body) VALUES (v_diane, v_caro, 'essai', 'T', 'B');
  PERFORM public.essai_session(v_diane); SET LOCAL ROLE authenticated;
  UPDATE public.user_notifications SET is_read = true WHERE type = 'essai';
  BEGIN UPDATE public.user_notifications SET title = 'réécrit' WHERE type = 'essai'; RAISE EXCEPTION 'FAILLE : réécrire une notification';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE type = 'essai' AND is_read; IF v_n <> 1 THEN RAISE EXCEPTION 'marquer lu ne marche plus'; END IF;
  DELETE FROM public.user_notifications WHERE type = 'essai';
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE type = 'essai'; IF v_n <> 0 THEN RAISE EXCEPTION 'effacer sa notification ne marche plus'; END IF;
  RAISE NOTICE '✓ 083 : amitiés, notifications et demandes d''accès ne s''écrivent plus que par le serveur';

  -- ── 3. Les membres d'une cave ────────────────────────────────────────────────────────
  PERFORM public.essai_session(v_adrien); SET LOCAL ROLE authenticated;
  BEGIN INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES (v_cave, v_inconnu, 'editor'); RAISE EXCEPTION 'FAILLE : un inconnu ajouté de force à une cave';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.accorder_acces_cave(v_cave, v_inconnu, 'editor'); RAISE EXCEPTION 'FAILLE : accès accordé à un inconnu';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'pas_ami' THEN RAISE; END IF; END;
  BEGIN PERFORM public.accorder_acces_cave(v_cave2, v_caro, 'editor'); RAISE EXCEPTION 'FAILLE : accès accordé sur la cave d''une autre';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.accorder_acces_cave(v_cave, v_flavien, 'viewer'); RAISE EXCEPTION 'FAILLE : le propriétaire ciblé';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'destinataire_invalide' THEN RAISE; END IF; END;
  RESET ROLE;
  -- L'app 88 : le propriétaire ajoute lui-même son amie ; le serveur prévient (dans sa langue).
  DELETE FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro;
  INSERT INTO public.appareils_push (jeton, user_id, plateforme, langue) VALUES ('jeton-083-caro-0123456789', v_caro, 'ios', 'it');
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated;
  INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES (v_cave, v_caro, 'editor') ON CONFLICT (cellar_id, user_id) DO UPDATE SET role = EXCLUDED.role;
  RESET ROLE;
  SELECT body INTO v_txt FROM public.user_notifications WHERE user_id = v_caro AND type = 'cellar_granted';
  IF v_txt IS DISTINCT FROM 'Flavien ti ha dato accesso alla cantina «London».' THEN RAISE EXCEPTION 'avis de partage : %', v_txt; END IF;
  DELETE FROM public.appareils_push WHERE user_id = v_caro; DELETE FROM public.user_notifications WHERE user_id = v_caro;
  -- L'app 89 : la même chose par la fonction, et le rôle « admin » ne se donne pas.
  DELETE FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro;
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.accorder_acces_cave(v_cave, v_caro, 'admin'); RAISE EXCEPTION 'FAILLE : rôle admin accordé';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'role_invalide' THEN RAISE; END IF; END;
  v_res := public.accorder_acces_cave(v_cave, v_caro, 'viewer');
  RESET ROLE;
  SELECT role INTO v_role FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro;
  IF v_role IS DISTINCT FROM 'viewer' THEN RAISE EXCEPTION 'accorder l''accès : %', v_res; END IF;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE user_id = v_caro AND type = 'cellar_granted' AND body = 'Flavien vous ouvre sa cave « London ».';
  IF v_n <> 1 THEN RAISE EXCEPTION 'l''avis de partage devait partir une fois (%)', v_n; END IF;

  -- Une demande : refusée, puis acceptée ; le demandeur est prévenu, la demande sort de la boîte.
  DELETE FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro; DELETE FROM public.user_notifications WHERE user_id = v_caro;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; PERFORM public.request_friend_cellar_access(v_flavien, 'editor', v_cave, NULL);
  BEGIN UPDATE public.cellar_access_requests SET status = 'accepted' WHERE requester_id = v_caro; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.cellar_access_requests WHERE requester_id = v_caro AND status = 'pending'; IF v_n <> 1 THEN RAISE EXCEPTION 'FAILLE : la demandeuse a accepté sa demande'; END IF;
  PERFORM public.essai_session(v_diane); SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.repondre_acces_cave(v_caro, true, 'editor', NULL, v_cave); RAISE EXCEPTION 'FAILLE : répondre à la place du propriétaire';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'aucune_demande' THEN RAISE; END IF; END;
  RESET ROLE;
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated; v_res := public.repondre_acces_cave(v_caro, false, 'viewer', NULL, v_cave); RESET ROLE;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE user_id = v_caro AND type = 'cellar_rejected'; IF v_n <> 1 THEN RAISE EXCEPTION 'le refus devait prévenir (%)', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE user_id = v_flavien AND type = 'cellar_request'; IF v_n <> 0 THEN RAISE EXCEPTION 'la demande devait sortir de la boîte'; END IF;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; PERFORM public.request_friend_cellar_access(v_flavien, 'editor', v_cave, NULL); RESET ROLE;
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated; v_res := public.repondre_acces_cave(v_caro, true, 'viewer', NULL, v_cave); RESET ROLE;
  SELECT role INTO v_role FROM public.cellar_members WHERE cellar_id = v_cave AND user_id = v_caro;
  IF v_role IS DISTINCT FROM 'viewer' THEN RAISE EXCEPTION 'le rôle choisi par le propriétaire devait l''emporter : % / %', v_res, v_role; END IF;
  SELECT count(*) INTO v_n FROM public.cellar_access_requests WHERE requester_id = v_caro AND status = 'accepted'; IF v_n <> 1 THEN RAISE EXCEPTION 'la demande devait être marquée acceptée'; END IF;
  RAISE NOTICE '✓ 083 : on n''ajoute à une cave que ses amis ou qui l''a demandé, et le serveur prévient';
END $$;

DO $$
DECLARE
  v_flavien UUID := '00000000-0000-0000-0000-0000000f0083'; v_caro UUID := '00000000-0000-0000-0000-0000000c0083';
  v_inconnu UUID := '00000000-0000-0000-0000-0000000e0083'; v_diane UUID := '00000000-0000-0000-0000-0000000d0083';
  v_adrien UUID := '00000000-0000-0000-0000-0000000a0083';
  v_cave UUID := '00000000-0000-0000-0000-00000000ca83'; v_cave2 UUID := '00000000-0000-0000-0000-00000000cb83';
  v_n INT; v_txt TEXT; v_vin UUID; v_json JSON; v_ok BOOLEAN; r RECORD;
BEGIN
  -- ── 4. Le blocage, partout ───────────────────────────────────────────────────────────
  -- Tout ce qui relie Flavien et Caro, dans les deux sens.
  INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES (v_cave2, v_caro, 'viewer');
  INSERT INTO public.cellars (id, owner_id, name) VALUES ('00000000-0000-0000-0000-00000000cc83', v_caro, 'Lyon');
  INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES ('00000000-0000-0000-0000-00000000cc83', v_caro, 'admin'), ('00000000-0000-0000-0000-00000000cc83', v_flavien, 'editor')
    ON CONFLICT (cellar_id, user_id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_user_id, role, invite_code) VALUES (v_cave, v_flavien, v_caro, 'editor', 'code-083-bloque-1');
  INSERT INTO public.cellar_invites (cellar_id, invited_by, invited_email, role, invite_code) VALUES (v_cave, v_flavien, 'lien@chatmelier.app', 'editor', 'code-083-bloque-2');
  INSERT INTO public.degustations_proposees (auteur_id, pour_id, vin) VALUES (v_caro, v_flavien, '{"nom":"Morgon"}');
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated; PERFORM public.bloquer(v_caro); RESET ROLE;
  SELECT count(*) INTO v_n FROM public.cellar_members WHERE (cellar_id = v_cave AND user_id = v_caro) OR (cellar_id = '00000000-0000-0000-0000-00000000cc83' AND user_id = v_flavien);
  IF v_n <> 0 THEN RAISE EXCEPTION 'le blocage devait retirer chacun de la cave de l''autre (%)', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.cellar_members WHERE cellar_id = v_cave2 AND user_id = v_caro; IF v_n <> 1 THEN RAISE EXCEPTION 'la cave d''une tierce personne ne change pas'; END IF;
  SELECT (SELECT count(*) FROM public.cellar_invites WHERE invite_code = 'code-083-bloque-1') + (SELECT count(*) FROM public.cellar_access_requests WHERE requester_id = v_caro AND owner_id = v_flavien)
       + (SELECT count(*) FROM public.degustations_proposees WHERE auteur_id = v_caro AND pour_id = v_flavien AND statut = 'a_accepter')
       + (SELECT count(*) FROM public.friendships WHERE v_caro IN (user_id, friend_id) AND v_flavien IN (user_id, friend_id)) INTO v_n;
  IF v_n <> 0 THEN RAISE EXCEPTION 'il reste % lien(s) après le blocage', v_n; END IF;

  -- Personne ne peut demander « suis-je bloqué ? ».
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.est_bloque(v_flavien, v_caro); RAISE EXCEPTION 'FAILLE : est_bloque appelable'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.sont_amis(v_flavien, v_diane); RAISE EXCEPTION 'FAILLE : sont_amis appelable'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.entrer_par_invitation('00000000-0000-0000-0000-000000000001', v_caro); RAISE EXCEPTION 'FAILLE : entrer_par_invitation appelable'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  SELECT count(*) INTO v_n FROM public.chercher_des_membres('Flavien') m WHERE m.id = v_flavien; IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : le bloqueur se trouve encore par la recherche'; END IF;
  v_json := public.accept_invite_by_code('code-083-bloque-2');
  RESET ROLE;
  IF v_json ->> 'error' IS NULL THEN RAISE EXCEPTION 'FAILLE : entrer par un code dans la cave de qui m''a bloqué'; END IF;
  -- Une amitié qui traînerait (rétablie à la main) ne rouvre rien : le blocage passe d'abord.
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (v_flavien, v_caro, 'accepted');
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated;
  FOR r IN SELECT * FROM (VALUES
    ('proposer', format('SELECT public.proposer_degustation(%L, ''{"nom":"Morgon"}''::jsonb, 8)', v_flavien)),
    ('palais',   format('SELECT public.palais_d_un_ami(%L)', v_flavien)),
    ('inviter',  format('SELECT public.inviter_a_noter(%L, ''{"nom":"Morgon"}''::jsonb)', v_flavien)),
    ('accès',    format('SELECT public.request_friend_cellar_access(%L)', v_flavien))) AS t(nom, q)
  LOOP
    BEGIN EXECUTE r.q; RAISE EXCEPTION 'FAILLE : % passe malgré le blocage', r.nom;
    EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'pas_ami' THEN RAISE; END IF; END;
  END LOOP;
  SELECT count(*) INTO v_n FROM public.profiles WHERE id = v_flavien; IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : le profil de qui m''a bloqué reste lisible'; END IF;
  RESET ROLE;
  -- L'avis d'ajout en cave : pas entre bloqués (tous deux membres de la cave de Diane).
  INSERT INTO public.cellar_members (cellar_id, user_id, role) VALUES (v_cave2, v_flavien, 'editor');
  INSERT INTO public.wines (name) VALUES ('Morgon 083') RETURNING id INTO v_vin;
  DELETE FROM public.user_notifications WHERE type = 'activite_cave' AND user_id IN (v_flavien, v_diane, v_caro);
  PERFORM public.essai_session(v_flavien);
  INSERT INTO public.bottles (cellar_id, wine_id, quantity, added_by, owner_id) VALUES (v_cave2, v_vin, 1, v_flavien, v_flavien);
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE type = 'activite_cave' AND user_id = v_caro; IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : Caro est prévenue de ce que fait qui l''a bloquée'; END IF;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE type = 'activite_cave' AND user_id = v_diane; IF v_n <> 1 THEN RAISE EXCEPTION 'Diane devait être prévenue (%)', v_n; END IF;
  DELETE FROM public.blocages WHERE bloqueur = v_flavien; DELETE FROM public.friendships WHERE v_caro IN (user_id, friend_id) AND v_flavien IN (user_id, friend_id);
  INSERT INTO public.friendships (user_id, friend_id, status) VALUES (v_flavien, v_caro, 'accepted');
  RAISE NOTICE '✓ 083 : le blocage défait tout, et chaque fonction de partage le respecte';

  -- ── 5. Les signalements ──────────────────────────────────────────────────────────────
  ALTER TABLE public.profiles DISABLE TRIGGER USER; UPDATE public.profiles SET is_admin = true WHERE id = v_adrien; ALTER TABLE public.profiles ENABLE TRIGGER USER;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated;
  BEGIN INSERT INTO public.signalements (cible, motif) VALUES (v_caro, 'spam'); RAISE EXCEPTION 'se signaler soi-même devait être refusé'; EXCEPTION WHEN check_violation THEN NULL; END;
  FOR v_n IN 1..5 LOOP INSERT INTO public.signalements (cible, motif, detail) VALUES (v_inconnu, 'spam', 'n° ' || v_n); END LOOP;
  BEGIN INSERT INTO public.signalements (cible, motif) VALUES (v_inconnu, 'spam'); RAISE EXCEPTION 'le sixième signalement du jour devait être refusé';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'trop_de_signalements' THEN RAISE; END IF; END;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM public.user_notifications WHERE user_id = v_adrien AND type = 'signalement' AND body NOT LIKE '%n°%'; IF v_n <> 5 THEN RAISE EXCEPTION 'l''administration devait être prévenue de chaque signalement (%)', v_n; END IF;
  ALTER TABLE public.profiles DISABLE TRIGGER USER; UPDATE public.profiles SET is_admin = false WHERE id = v_adrien; ALTER TABLE public.profiles ENABLE TRIGGER USER;
  RAISE NOTICE '✓ 083 : cinq signalements par jour, jamais de soi, l''administration prévenue';

  -- ── 6. L'annuaire et le pseudo ───────────────────────────────────────────────────────
  PERFORM public.essai_session(v_inconnu); SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_n FROM public.profiles; IF v_n <> 1 THEN RAISE EXCEPTION 'FAILLE : un inconnu lit % profils', v_n; END IF;
  RESET ROLE;
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_n FROM public.profiles WHERE id IN (v_flavien, v_caro, v_adrien, v_diane); IF v_n <> 4 THEN RAISE EXCEPTION 'soi, une amie, un co-membre et la propriétaire d''une cave partagée : 4 attendus, % lus', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.profiles WHERE id = v_inconnu; IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : le profil d''un inconnu est lisible'; END IF;
  UPDATE public.profiles SET avatar_url = 'meta://?u=flavien_083&avatar=preset%3Atastevin' WHERE id = v_flavien;
  RESET ROLE;
  SELECT avatar_url INTO v_txt FROM public.profiles WHERE id = v_flavien;
  IF v_txt IS DISTINCT FROM 'meta://?u=flavien_083&avatar=preset%3Atastevin' THEN RAISE EXCEPTION 'le pseudo a effacé la photo : %', v_txt; END IF;
  -- Les coordonnées, elles, restent retirées.
  UPDATE public.profiles SET avatar_url = 'meta://?u=flavien_083&p=0600000000&e=a%40b.fr&avatar=preset%3Agrappe' WHERE id = v_flavien;
  SELECT avatar_url INTO v_txt FROM public.profiles WHERE id = v_flavien;
  IF v_txt IS DISTINCT FROM 'meta://?u=flavien_083&avatar=preset%3Agrappe' THEN RAISE EXCEPTION 'coordonnées gardées : %', v_txt; END IF;
  PERFORM public.essai_session(v_inconnu); SET LOCAL ROLE authenticated;
  IF public.pseudo_disponible('@Flavien_083') THEN RAISE EXCEPTION 'pseudo pris annoncé libre'; END IF;
  IF NOT public.pseudo_disponible('inconnu_083') OR public.pseudo_disponible('ab') THEN RAISE EXCEPTION 'pseudo libre annoncé pris, ou trop court accepté'; END IF;
  BEGIN UPDATE public.profiles SET avatar_url = 'meta://?u=flavien_083' WHERE id = v_inconnu; RAISE EXCEPTION 'FAILLE : pseudo usurpé'; EXCEPTION WHEN unique_violation THEN NULL; END;
  -- L'app 88 passe par un upsert : le même refus, et son propre pseudo se réenregistre.
  BEGIN INSERT INTO public.profiles (id, display_name, avatar_url) VALUES (v_inconnu, 'Inconnu', 'meta://?u=flavien_083') ON CONFLICT (id) DO UPDATE SET avatar_url = EXCLUDED.avatar_url;
    RAISE EXCEPTION 'FAILLE : pseudo usurpé par un upsert'; EXCEPTION WHEN unique_violation THEN NULL; END;
  INSERT INTO public.profiles (id, display_name, avatar_url) VALUES (v_inconnu, 'Inconnu', 'meta://?u=inconnu_083') ON CONFLICT (id) DO UPDATE SET avatar_url = EXCLUDED.avatar_url;
  IF NOT public.pseudo_disponible('inconnu_083') THEN RAISE EXCEPTION 'son propre pseudo doit rester disponible pour soi'; END IF;
  RESET ROLE;
  RAISE NOTICE '✓ 083 : l''annuaire est fermé, un pseudo reste unique, il n''efface plus la photo';

  -- ── 7. Les journaux ──────────────────────────────────────────────────────────────────
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated;
  INSERT INTO public.app_diagnostic_logs (tag, level, message, user_id) VALUES ('E083', 'info', 'à moi', v_caro), ('E083', 'info', 'sans nom', NULL);
  BEGIN INSERT INTO public.app_diagnostic_logs (tag, level, message, user_id) VALUES ('E083', 'info', 'usurpé', v_flavien); RAISE EXCEPTION 'FAILLE : journal écrit au nom d''un autre'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', false); SET LOCAL ROLE anon;
  INSERT INTO public.app_diagnostic_logs (tag, level, message) VALUES ('E083', 'info', 'avant connexion');
  BEGIN INSERT INTO public.app_diagnostic_logs (tag, level, message, user_id) VALUES ('E083', 'info', 'usurpé', v_flavien); RAISE EXCEPTION 'FAILLE : journal anonyme au nom d''un autre'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  RAISE NOTICE '✓ 083 : un journal s''écrit sous son nom, ou sans nom';

  -- ── 8. Les fonctions ─────────────────────────────────────────────────────────────────
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_txt FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace LEFT JOIN pg_depend d ON d.objid = p.oid AND d.deptype = 'e'
   WHERE n.nspname = 'public' AND p.prosecdef AND p.prokind = 'f' AND d.objid IS NULL AND NOT EXISTS (SELECT 1 FROM unnest(coalesce(p.proconfig, '{}')) c WHERE c LIKE 'search_path=%');
  IF v_txt IS NOT NULL THEN RAISE EXCEPTION 'SECURITY DEFINER sans search_path : %', v_txt; END IF;
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_txt FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname IN ('get_wines_needing_revaluation', 'record_wine_valuation', 'est_bloque', 'sont_amis', 'entrer_par_invitation', 'demander_le_push', 'prevenir_du_partage', 'signalement_recu', 'pseudo_unique', 'invitation_intouchable', 'purger_donnees_utilisateur')
     AND (has_function_privilege('authenticated', p.oid, 'EXECUTE') OR has_function_privilege('anon', p.oid, 'EXECUTE'));
  IF v_txt IS NOT NULL THEN RAISE EXCEPTION 'FAILLE : fonctions internes appelables : %', v_txt; END IF;
  -- La console nominative, éteinte par la 083, est rallumée par 20261202014000 tant que dure la phase de test.
  SELECT count(*) INTO v_n FROM public.app_config WHERE cle = 'ia_session_obligatoire' AND valeur = 'true'::jsonb;
  IF v_n <> 1 THEN RAISE EXCEPTION 'l''IA n''est plus réservée aux sessions (%)', v_n; END IF;
  RAISE NOTICE '✓ 083 : chemins de recherche fixés, fonctions internes fermées, IA réservée aux sessions';
END $$;

DO $$
DECLARE
  v_flavien UUID := '00000000-0000-0000-0000-0000000f0083'; v_caro UUID := '00000000-0000-0000-0000-0000000c0083'; v_invite UUID := '00000000-0000-0000-0000-0000000b0083';
  v_vin UUID := gen_random_uuid(); v_log UUID := gen_random_uuid(); v_prop UUID; v_res JSONB; v_n INT; v_note NUMERIC; v_c JSONB;
BEGIN
  -- ── 9. Un verre, une ligne ───────────────────────────────────────────────────────────
  -- Caro a noté le verre elle-même (l'invitation à noter), puis accepte ce que Flavien propose.
  DELETE FROM public.tasting_log WHERE user_id = v_caro;
  INSERT INTO public.wines (id, name, producer, vintage) VALUES (v_vin, 'Côtes du Rhône ', 'jamet', 2024);
  INSERT INTO public.tasting_log (id, wine_id, user_id, rating, consumed_at, co_tasters) VALUES (v_log, v_vin, v_caro, 7, now() - INTERVAL '2 hours', '["Moi"]');
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated;
  v_prop := public.proposer_degustation(v_caro, '{"nom":"côtes du rhône","producteur":"Jamet","millesime":2024,"couleur":"red"}'::jsonb, 9.5, '{"nez":8}'::jsonb, NULL, 'Rôti', 'Chez nous', '["Moi","Adrien"]'::jsonb);
  RESET ROLE;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; v_res := public.accepter_degustation(v_prop); RESET ROLE;
  SELECT count(*) INTO v_n FROM public.tasting_log WHERE user_id = v_caro;
  SELECT rating, co_tasters INTO v_note, v_c FROM public.tasting_log WHERE id = v_log;
  IF v_n IS DISTINCT FROM 1 OR v_note IS DISTINCT FROM 7 THEN RAISE EXCEPTION 'un verre, une ligne, sa propre note : % ligne(s), note %', v_n, v_note; END IF;
  IF v_res ->> 'tasting_log_id' IS DISTINCT FROM v_log::text OR (v_res ->> 'deja')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'la ligne existante devait être rendue : %', v_res; END IF;
  IF jsonb_typeof(v_res -> 'questionnaire') IS DISTINCT FROM 'null' THEN RAISE EXCEPTION 'déjà notée par elle : les réponses de Flavien ne vont pas à son palais (%)', v_res -> 'questionnaire'; END IF;
  IF v_c IS DISTINCT FROM '["Adrien", "Flavien"]'::jsonb THEN RAISE EXCEPTION 'convives : %', v_c; END IF;
  -- Pas encore notée : la note proposée la remplit, les réponses servent.
  UPDATE public.tasting_log SET rating = NULL WHERE id = v_log;
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated; v_prop := public.proposer_degustation(v_caro, '{"nom":"Côtes du Rhône","producteur":"Jamet"}'::jsonb, 9.5, '{"nez":8}'::jsonb); RESET ROLE;
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; v_res := public.accepter_degustation(v_prop); RESET ROLE;
  SELECT rating INTO v_note FROM public.tasting_log WHERE id = v_log;
  IF v_note IS DISTINCT FROM 9.5 OR v_res -> 'questionnaire' ->> 'nez' IS DISTINCT FROM '8' THEN RAISE EXCEPTION 'note vide : % / %', v_note, v_res; END IF;
  -- Un autre millésime, un autre producteur, un autre soir : d'autres lignes.
  FOR v_n IN 1..3 LOOP
    PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated;
    v_prop := public.proposer_degustation(v_caro, (CASE v_n WHEN 1 THEN '{"nom":"Côtes du Rhône","producteur":"Jamet","millesime":2019}' WHEN 2 THEN '{"nom":"Côtes du Rhône","producteur":"Gangloff"}' ELSE '{"nom":"Côtes du Rhône","producteur":"Jamet","millesime":2024}' END)::jsonb, 6);
    RESET ROLE;
    IF v_n = 3 THEN UPDATE public.degustations_proposees SET degustee_le = now() - INTERVAL '3 days' WHERE id = v_prop; END IF;
    PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated; v_res := public.accepter_degustation(v_prop); RESET ROLE;
    IF (v_res ->> 'deja')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'cas % : deux vins différents confondus', v_n; END IF;
  END LOOP;
  SELECT count(*) INTO v_n FROM public.tasting_log WHERE user_id = v_caro; IF v_n <> 4 THEN RAISE EXCEPTION '4 lignes attendues, % trouvées', v_n; END IF;
  RAISE NOTICE '✓ 083 : accepter une dégustation complète la ligne du même verre, sans en créer une seconde';

  -- ── 10. Les favoris, les corrections ─────────────────────────────────────────────────
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated;
  INSERT INTO public.vins_favoris (cle) VALUES ('w:1'), ('w:2') ON CONFLICT DO NOTHING; INSERT INTO public.vins_favoris (cle) VALUES ('w:1') ON CONFLICT DO NOTHING;
  BEGIN INSERT INTO public.vins_favoris (user_id, cle) VALUES (v_flavien, 'w:9'); RAISE EXCEPTION 'FAILLE : favori écrit chez un autre'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  SELECT count(*) INTO v_n FROM public.vins_favoris; IF v_n <> 2 THEN RAISE EXCEPTION '2 favoris attendus, % lus', v_n; END IF;
  RESET ROLE;
  PERFORM public.essai_session(v_flavien); SET LOCAL ROLE authenticated; SELECT count(*) INTO v_n FROM public.vins_favoris; RESET ROLE;
  IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : favoris d''une autre lisibles'; END IF;
  PERFORM public.essai_session(v_invite, true); SET LOCAL ROLE authenticated;
  BEGIN INSERT INTO public.vins_favoris (cle) VALUES ('w:1'); RAISE EXCEPTION 'un invité ne garde pas de favori au serveur'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  SELECT count(*) INTO v_n FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'palais_utilisateur' AND column_name = 'corrections';
  IF v_n <> 1 THEN RAISE EXCEPTION 'palais_utilisateur.corrections manque'; END IF;
  RAISE NOTICE '✓ 083 : favoris et corrections, à soi seul';
END $$;

-- ── 11 bis. Une suite de scan ne sert qu'une fois, et seul le serveur la consomme ─────────
DO $$
DECLARE v_caro UUID := '00000000-0000-0000-0000-0000000c0083'; v_jti UUID := gen_random_uuid(); v_q JSONB;
BEGIN
  PERFORM public.essai_session(v_caro); SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.consommer_suite_de_scan(v_jti, v_caro); RAISE EXCEPTION 'FAILLE : une app consomme une suite'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM count(*) FROM public.suites_de_scan; RAISE EXCEPTION 'FAILLE : les suites sont lisibles'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  SET LOCAL ROLE service_role;
  IF public.consommer_suite_de_scan(v_jti, v_caro) IS DISTINCT FROM true THEN RAISE EXCEPTION 'première fois refusée'; END IF;
  IF public.consommer_suite_de_scan(v_jti, v_caro) IS DISTINCT FROM false THEN RAISE EXCEPTION 'FAILLE : une suite servie deux fois'; END IF;
  RESET ROLE;
  SELECT valeur INTO v_q FROM public.app_config WHERE cle = 'quotas_ia';
  IF (v_q -> 'fiche_recherche' ->> 'compte') IS DISTINCT FROM '5' OR (v_q -> 'voix' ->> 'anonyme') IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'plafonds : %', v_q; END IF;
  RAISE NOTICE '✓ 083 : une suite de scan ne sert qu''une fois ; les tâches chères ont leur plafond';
END $$;

-- ── 11. Le push signé ───────────────────────────────────────────────────────────────────
CREATE SCHEMA IF NOT EXISTS net; CREATE SCHEMA IF NOT EXISTS vault;
CREATE TABLE IF NOT EXISTS net.appels (url TEXT, body JSONB, headers JSONB, le TIMESTAMPTZ DEFAULT clock_timestamp());
CREATE OR REPLACE FUNCTION net.http_post(url TEXT, body JSONB, headers JSONB) RETURNS BIGINT LANGUAGE plpgsql AS $$ BEGIN INSERT INTO net.appels (url, body, headers) VALUES (url, body, headers); RETURN 1; END $$;
CREATE TABLE IF NOT EXISTS vault.decrypted_secrets (name TEXT, decrypted_secret TEXT);
GRANT USAGE ON SCHEMA net, vault TO PUBLIC; GRANT ALL ON net.appels, vault.decrypted_secrets TO PUBLIC;
INSERT INTO public.app_config (cle, valeur) VALUES ('push', '{"url": "https://exemple.test/envoyer-push", "actif": true}'::jsonb) ON CONFLICT (cle) DO NOTHING;
DO $$
DECLARE v_flavien UUID := '00000000-0000-0000-0000-0000000f0083'; v_diane UUID := '00000000-0000-0000-0000-0000000d0083'; v_h JSONB;
BEGIN
  DELETE FROM net.appels; DELETE FROM vault.decrypted_secrets;
  INSERT INTO public.user_notifications (user_id, actor_id, type, title, body) VALUES (v_diane, v_flavien, 'essai_push', 'T', 'B');
  SELECT headers INTO v_h FROM net.appels; IF v_h IS NULL OR v_h ? 'x-push-secret' THEN RAISE EXCEPTION 'sans secret au coffre, le push part comme avant : %', v_h; END IF;
  INSERT INTO vault.decrypted_secrets VALUES ('push_secret', 'essai-secret'); DELETE FROM net.appels;
  INSERT INTO public.user_notifications (user_id, actor_id, type, title, body) VALUES (v_diane, v_flavien, 'essai_push', 'T', 'B');
  SELECT headers INTO v_h FROM net.appels; IF v_h ->> 'x-push-secret' IS DISTINCT FROM 'essai-secret' THEN RAISE EXCEPTION 'le secret du coffre devait partir : %', v_h; END IF;
  DELETE FROM vault.decrypted_secrets; DELETE FROM public.user_notifications WHERE type = 'essai_push';
  RAISE NOTICE '✓ 083 : le push porte le secret du coffre, et part quand même s''il n''y en a pas';
END $$;

-- ── 12. Le rôle d'analyse ───────────────────────────────────────────────────────────────
DO $$
DECLARE v_n INT; v_caro UUID := '00000000-0000-0000-0000-0000000c0083';
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'chatmelier_feedback_ro') THEN RAISE NOTICE '  (rôle d''analyse absent de cette base)'; RETURN; END IF;
  INSERT INTO public.app_diagnostic_logs (tag, level, message) VALUES ('MENU_CHAT', 'info', 'question privée');
  SET LOCAL ROLE chatmelier_feedback_ro;
  BEGIN PERFORM count(*) FROM public.palais_utilisateur; RAISE EXCEPTION 'FAILLE : l''analyse lit les palais'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM tasting_notes FROM public.tasting_log LIMIT 1; RAISE EXCEPTION 'FAILLE : l''analyse lit les dégustations'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM id, wine_id, consumed_at FROM public.tasting_log LIMIT 1;
  SELECT count(*) INTO v_n FROM public.app_diagnostic_logs WHERE tag = 'MENU_CHAT'; IF v_n <> 0 THEN RAISE EXCEPTION 'FAILLE : l''analyse lit les questions au sommelier'; END IF;
  SELECT count(*) INTO v_n FROM public.app_diagnostic_logs WHERE tag = 'E083'; IF v_n < 1 THEN RAISE EXCEPTION 'l''analyse doit garder les journaux'; END IF;
  PERFORM count(*) FROM public.signalements;
  RESET ROLE;
  RAISE NOTICE '✓ 083 : l''analyse garde journaux et signalements, plus les palais ni les conversations';
END $$;
SELECT public.essai_session(NULL);

-- Ménage, par la vraie suppression de compte : elle doit passer pour chacun.
DO $$
DECLARE r UUID; v_n INT;
BEGIN
  FOREACH r IN ARRAY ARRAY['00000000-0000-0000-0000-0000000f0083', '00000000-0000-0000-0000-0000000c0083', '00000000-0000-0000-0000-0000000a0083',
                           '00000000-0000-0000-0000-0000000e0083', '00000000-0000-0000-0000-0000000d0083', '00000000-0000-0000-0000-0000000b0083']::UUID[] LOOP
    PERFORM public.purger_donnees_utilisateur(r);
  END LOOP;
  SELECT count(*) INTO v_n FROM auth.users WHERE id::text LIKE '%0083'; IF v_n <> 0 THEN RAISE EXCEPTION '% compte(s) restent', v_n; END IF;
  DELETE FROM public.app_diagnostic_logs WHERE tag IN ('E083', 'MENU_CHAT');
  RAISE NOTICE '✓ 083 : les six comptes d''essai se suppriment entièrement';
END $$;
