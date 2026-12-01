-- Mêmes droits que le SQL Editor de Supabase : BYPASSRLS, pas superutilisateur, pas propriétaire d'auth.users.
CREATE ROLE postgres LOGIN BYPASSRLS CREATEROLE CREATEDB NOSUPERUSER; GRANT anon, authenticated, service_role TO postgres;
GRANT ALL ON SCHEMA public TO postgres; GRANT USAGE ON SCHEMA auth, extensions, storage, cron TO postgres;
DO $$ DECLARE r RECORD; BEGIN
  FOR r IN SELECT c.relname, c.relkind FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relkind IN ('r','S') LOOP
    EXECUTE format('ALTER %s public.%I OWNER TO postgres', CASE r.relkind WHEN 'S' THEN 'SEQUENCE' ELSE 'TABLE' END, r.relname); END LOOP;
  FOR r IN SELECT p.oid::regprocedure AS f FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace LEFT JOIN pg_depend d ON d.objid=p.oid AND d.deptype='e'
           WHERE n.nspname='public' AND d.objid IS NULL AND p.prokind='f' LOOP EXECUTE format('ALTER FUNCTION %s OWNER TO postgres', r.f); END LOOP;
END $$;
GRANT SELECT, INSERT, UPDATE, DELETE, REFERENCES, TRIGGER, TRUNCATE ON auth.users TO postgres;
ALTER TABLE auth.users OWNER TO supabase_auth_admin; GRANT USAGE ON SCHEMA public TO supabase_auth_admin;
