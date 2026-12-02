-- 20261202020000 · Les personnes qu'on a bloquées, par leur nom (Lot 1.3, 01/12).
--
-- La 083 a fermé l'annuaire : on ne lit que le profil de ses amis et de ses co-membres, jamais celui d'une
-- personne bloquée. Pour débloquer quelqu'un, il faut pourtant le reconnaître. Cette fonction rend les
-- seuls blocages de la personne connectée, avec le nom affiché ; jamais qui l'a bloquée, elle.
--
-- Envoyée par supabase-deploy.yml, après la 083. Idempotente. Débloquer passe par la règle `blocages_lever` (081).
--
-- Vérification : SELECT * FROM public.mes_blocages();   -- vide dans le SQL Editor (aucune session)

CREATE OR REPLACE FUNCTION public.mes_blocages()
RETURNS TABLE (personne UUID, nom TEXT, depuis TIMESTAMPTZ)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT b.bloque, nullif(btrim(p.display_name), ''), b.cree_le
    FROM blocages b LEFT JOIN profiles p ON p.id = b.bloque
   WHERE b.bloqueur = auth.uid()
   ORDER BY b.cree_le DESC
   LIMIT 200;
$$;
REVOKE ALL ON FUNCTION public.mes_blocages() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mes_blocages() TO authenticated;

SELECT CASE WHEN to_regprocedure('public.mes_blocages()') IS NOT NULL
             AND NOT has_function_privilege('anon', 'public.mes_blocages()', 'EXECUTE')
            THEN 'tout est en place' ELSE '❌ À REGARDER' END AS etat;
