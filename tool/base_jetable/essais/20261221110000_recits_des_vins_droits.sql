DO $$
BEGIN
  IF has_table_privilege('authenticated', 'public.recits_des_vins', 'INSERT')
     OR has_table_privilege('authenticated', 'public.recits_des_vins', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.recits_des_vins', 'DELETE')
     OR NOT has_table_privilege('authenticated', 'public.recits_des_vins', 'SELECT') THEN
    RAISE EXCEPTION 'recits_des_vins : droits de authenticated';
  END IF;
  RAISE NOTICE '✓ recits_des_vins : lecture seule pour les comptes';
END $$;
