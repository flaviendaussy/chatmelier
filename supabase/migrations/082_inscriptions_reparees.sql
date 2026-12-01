-- 082 · Les inscriptions et le partage de cave réparés (30/11).
--
-- Depuis la 074 (18/10), toute inscription sans nom dans ses métadonnées — lien ou code
-- e-mail, invité du QR, Apple — échouait en silence : `user_name` valait NULL (le COALESCE
-- s'arrêtait sur '' avant d'atteindre l'e-mail), `profiles.display_name` est obligatoire, et
-- l'EXCEPTION annulait le profil AVEC la cave. Le compte naissait sans profil : ni cave, ni
-- bouteille, ni journal, ni ami, ni table, ni mémoire du sommelier (Axel, 29/11).
--
-- Ici : le nom n'est jamais vide ; profil, cave et invitations se font séparément ; un échec
-- se lit dans les journaux (tag INSCRIPTION) ; les comptes déjà abîmés sont réparés ; l'app
-- peut demander à réparer le sien.
--
-- À coller dans le SQL Editor. Idempotente. Ne supprime aucune donnée.
--
-- Vérification (doit rendre 0, 0) :
--   SELECT (SELECT count(*) FROM auth.users u LEFT JOIN public.profiles p ON p.id = u.id WHERE p.id IS NULL) AS sans_profil,
--          (SELECT count(*) FROM auth.users u WHERE NOT coalesce(u.is_anonymous, false) AND u.created_at >= '2026-10-18'
--             AND NOT EXISTS (SELECT 1 FROM public.cellar_members m WHERE m.user_id = u.id)) AS sans_cave;

-- 1. Le nom de départ : celui qu'on a choisi, sinon le prénom, sinon un nom neutre. Jamais
--    l'adresse : `profiles` est lisible par tous.
CREATE OR REPLACE FUNCTION public.nom_de_depart(p_meta JSONB, p_anonyme BOOLEAN)
RETURNS TEXT LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$
  SELECT coalesce(
    nullif(btrim(p_meta ->> 'display_name'), ''),
    nullif(split_part(btrim(coalesce(nullif(btrim(p_meta ->> 'name'), ''), p_meta ->> 'full_name', '')), ' ', 1), ''),
    CASE WHEN coalesce(p_anonyme, false) THEN 'Invité' ELSE 'Amateur de Vin' END);
$$;

-- 2. Ce qu'un compte doit avoir. Chaque étape se protège seule : une étape qui échoue
--    n'emporte pas les autres, et laisse une trace.
CREATE OR REPLACE FUNCTION public.preparer_le_compte(p_id UUID, p_email TEXT, p_meta JSONB, p_anonyme BOOLEAN)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, extensions
AS $$
DECLARE
  v_profil BOOLEAN := false;
  v_cave   UUID;
  v_n      INTEGER;
BEGIN
  BEGIN
    INSERT INTO profiles (id, display_name, default_currency)
    VALUES (p_id, nom_de_depart(p_meta, p_anonyme), 'EUR')
    ON CONFLICT (id) DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_profil := v_n > 0;
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO app_diagnostic_logs (user_id, platform, tag, level, message)
    VALUES (p_id, 'serveur', 'INSCRIPTION', 'error', 'Profil non créé : ' || left(SQLERRM, 300));
    RETURN jsonb_build_object('profil', false, 'erreur', SQLSTATE);
  END;

  -- Une cave, pour un vrai compte qui n'en a aucune. Un invité n'en a pas besoin (039).
  IF NOT coalesce(p_anonyme, false)
     AND NOT EXISTS (SELECT 1 FROM cellar_members m WHERE m.user_id = p_id)
     AND NOT EXISTS (SELECT 1 FROM cellars c WHERE c.owner_id = p_id) THEN
    BEGIN
      INSERT INTO cellars (owner_id, name) VALUES (p_id, 'Ma Cave') RETURNING id INTO v_cave;
      INSERT INTO cellar_members (cellar_id, user_id, role) VALUES (v_cave, p_id, 'admin')
      ON CONFLICT (cellar_id, user_id) DO NOTHING;
    EXCEPTION WHEN OTHERS THEN
      v_cave := NULL;
      INSERT INTO app_diagnostic_logs (user_id, platform, tag, level, message)
      VALUES (p_id, 'serveur', 'INSCRIPTION', 'error', 'Cave non créée : ' || left(SQLERRM, 300));
    END;
  END IF;

  IF p_email IS NOT NULL THEN
    BEGIN
      UPDATE cellar_invites SET invited_user_id = p_id
       WHERE lower(invited_email) = lower(p_email) AND status = 'pending' AND invited_user_id IS NULL;
    EXCEPTION WHEN OTHERS THEN
      INSERT INTO app_diagnostic_logs (user_id, platform, tag, level, message)
      VALUES (p_id, 'serveur', 'INSCRIPTION', 'error', 'Invitations non reliées : ' || left(SQLERRM, 300));
    END;
  END IF;

  RETURN jsonb_build_object('profil', v_profil, 'cave', v_cave);
END;
$$;
REVOKE ALL ON FUNCTION public.preparer_le_compte(UUID, TEXT, JSONB, BOOLEAN) FROM PUBLIC, anon, authenticated;

-- 3. À l'inscription. Le déclencheur on_auth_user_created existe déjà ; on n'y touche pas
--    (auth.users n'appartient pas au SQL Editor).
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth, extensions
AS $$
BEGIN
  PERFORM public.preparer_le_compte(NEW.id, NEW.email, NEW.raw_user_meta_data, coalesce(NEW.is_anonymous, false));
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- Jamais au prix de l'inscription.
  RAISE WARNING 'handle_new_user error: %', SQLERRM;
  RETURN NEW;
END;
$$;

-- 4. Un invité qui devient un vrai compte reçoit sa cave.
CREATE OR REPLACE FUNCTION public.compte_converti()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth, extensions
AS $$
BEGIN
  PERFORM public.preparer_le_compte(NEW.id, NEW.email, NEW.raw_user_meta_data, false);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'compte_converti error: %', SQLERRM;
  RETURN NEW;
END;
$$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
                 WHERE n.nspname = 'auth' AND c.relname = 'users' AND t.tgname = 'on_auth_user_converted') THEN
    CREATE TRIGGER on_auth_user_converted AFTER UPDATE OF is_anonymous ON auth.users
      FOR EACH ROW WHEN (OLD.is_anonymous AND NOT NEW.is_anonymous) EXECUTE FUNCTION public.compte_converti();
  END IF;
END $$;

-- 5. Le filet : l'app demande à réparer le sien (à la connexion, ou après un 23503).
CREATE OR REPLACE FUNCTION public.assurer_mon_compte()
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth, extensions
AS $$
DECLARE u RECORD;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'session_requise'; END IF;
  SELECT x.id, x.email, x.raw_user_meta_data, x.is_anonymous INTO u FROM auth.users x WHERE x.id = auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'compte_introuvable'; END IF;
  RETURN public.preparer_le_compte(u.id, u.email, u.raw_user_meta_data, coalesce(u.is_anonymous, false));
END;
$$;
REVOKE ALL ON FUNCTION public.assurer_mon_compte() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assurer_mon_compte() TO authenticated;

-- 6. Créer une cave, c'est en devenir membre : en une fois, pour toutes les versions de l'app.
--    (En deux envois, une coupure entre les deux laissait une cave où l'on ne peut rien ranger.)
CREATE OR REPLACE FUNCTION public.proprietaire_membre_de_sa_cave()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  INSERT INTO cellar_members (cellar_id, user_id, role) VALUES (NEW.id, NEW.owner_id, 'admin')
  ON CONFLICT (cellar_id, user_id) DO NOTHING;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS cave_avec_son_proprietaire ON public.cellars;
CREATE TRIGGER cave_avec_son_proprietaire AFTER INSERT ON public.cellars
  FOR EACH ROW EXECUTE FUNCTION public.proprietaire_membre_de_sa_cave();

-- 7. La conversation sans cave : la règle RLS la permettait déjà, la colonne l'interdisait.
ALTER TABLE public.chat_messages ALTER COLUMN cellar_id DROP NOT NULL;

-- 8. La console : « Anonyme a015 » désignait un compte sans nom, pas un compte anonyme.
CREATE OR REPLACE FUNCTION public.admin_nom(p_id UUID, p_prenom TEXT)
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT CASE
    WHEN public.admin_nominatif()
      THEN coalesce(nullif(trim(p_prenom), ''), 'Sans nom ' || left(p_id::text, 4))
    ELSE 'Personne ' || left(md5(p_id::text), 6)
  END;
$$;

-- 9. Les comptes abîmés depuis le 18/10 : leur profil, et une cave à qui n'en a aucune.
DO $$
DECLARE u RECORD; v_profils INTEGER := 0; v_caves INTEGER := 0; r JSONB;
BEGIN
  FOR u IN
    SELECT x.id, x.email, x.raw_user_meta_data, coalesce(x.is_anonymous, false) AS anonyme
      FROM auth.users x LEFT JOIN public.profiles p ON p.id = x.id
     WHERE p.id IS NULL
        OR (x.created_at >= '2026-10-18' AND NOT coalesce(x.is_anonymous, false)
            AND NOT EXISTS (SELECT 1 FROM public.cellar_members m WHERE m.user_id = x.id))
  LOOP
    r := public.preparer_le_compte(u.id, u.email, u.raw_user_meta_data, u.anonyme);
    IF (r ->> 'profil')::boolean THEN v_profils := v_profils + 1; END IF;
    IF r ->> 'cave' IS NOT NULL THEN v_caves := v_caves + 1; END IF;
  END LOOP;
  RAISE NOTICE '082 : % profil(s) et % cave(s) créés', v_profils, v_caves;
END $$;

-- 10. Et les caves dont le propriétaire n'est pas membre (créées à moitié).
INSERT INTO public.cellar_members (cellar_id, user_id, role)
SELECT c.id, c.owner_id, 'admin' FROM public.cellars c
 WHERE NOT EXISTS (SELECT 1 FROM public.cellar_members m WHERE m.cellar_id = c.id AND m.user_id = c.owner_id)
ON CONFLICT (cellar_id, user_id) DO NOTHING;

-- 11. Partager une cave par lien, voir et retirer ses invitations : les règles lisaient
--     auth.users, que l'app n'a pas le droit de lire (« permission denied for table users »).
--     L'adresse se lit dans le jeton de la session.
DROP POLICY IF EXISTS "Users can see their own invites." ON public.cellar_invites;
CREATE POLICY "Users can see their own invites." ON public.cellar_invites FOR SELECT USING (
  invited_user_id = auth.uid() OR lower(invited_email) = lower(auth.jwt() ->> 'email')
  OR invited_by = auth.uid() OR is_cellar_admin(cellar_id, auth.uid()));
DROP POLICY IF EXISTS "Invited users can respond to invites." ON public.cellar_invites;
CREATE POLICY "Invited users can respond to invites." ON public.cellar_invites FOR UPDATE USING (
  invited_user_id = auth.uid() OR lower(invited_email) = lower(auth.jwt() ->> 'email')
  OR is_cellar_admin(cellar_id, auth.uid()));

-- 12. Le résultat, affiché par le SQL Editor : 0 et 0.
SELECT (SELECT count(*) FROM auth.users u LEFT JOIN public.profiles p ON p.id = u.id WHERE p.id IS NULL) AS sans_profil,
       (SELECT count(*) FROM auth.users u WHERE NOT coalesce(u.is_anonymous, false) AND u.created_at >= '2026-10-18'
          AND NOT EXISTS (SELECT 1 FROM public.cellar_members m WHERE m.user_id = u.id)) AS sans_cave;
