-- 07/12 : `recits_des_vins` (migration 20261221100000) restait inscriptible par `authenticated` (privilèges par
-- défaut du schéma public) ; seul le serveur l'écrit. La lecture reste ouverte aux comptes. Idempotente.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.recits_des_vins FROM authenticated;
GRANT SELECT ON TABLE public.recits_des_vins TO authenticated;
GRANT ALL ON TABLE public.recits_des_vins TO service_role;
