-- L'état de la base après les migrations, en un tableau (lu par `supabase-deploy.yml`, en lecture seule ; se colle
-- aussi dans le SQL Editor). Une ligne par point : « tout est en place », ou « ❌ À REGARDER ».
-- Une migration qui ferme ou ouvre quelque chose ajoute ici sa ligne.
SELECT point, CASE WHEN fait THEN 'tout est en place' ELSE '❌ À REGARDER' END AS etat FROM (VALUES
  ('signaler et bloquer (081)',         to_regclass('public.blocages') IS NOT NULL AND to_regclass('public.signalements') IS NOT NULL
                                          AND to_regprocedure('public.bloquer(uuid)') IS NOT NULL),
  ('chaque compte a son profil (082)',  NOT EXISTS (SELECT 1 FROM auth.users u LEFT JOIN public.profiles p ON p.id = u.id WHERE p.id IS NULL)),
  ('chaque compte a sa cave (082)',     NOT EXISTS (SELECT 1 FROM auth.users u WHERE NOT coalesce(u.is_anonymous, false) AND u.created_at >= '2026-10-18'
                                          AND NOT EXISTS (SELECT 1 FROM public.cellar_members m WHERE m.user_id = u.id))),
  ('publicité coupée',                  EXISTS (SELECT 1 FROM public.app_config WHERE cle = 'politique_pub'
                                          AND valeur -> 'videos' = 'false'::jsonb AND valeur -> 'annonce_tous_les' = '0'::jsonb)),
  ('invitations réservées aux admins',  NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'cellar_invites' AND policyname LIKE 'Invited users%')),
  ('écritures directes fermées',        NOT has_table_privilege('authenticated', 'public.friendships', 'INSERT') AND NOT has_table_privilege('authenticated', 'public.user_notifications', 'INSERT')),
  ('annuaire fermé',                    NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'profiles' AND policyname LIKE 'Public profiles%')),
  ('blocage respecté partout',          (SELECT bool_and(position('est_bloque' IN pg_get_functiondef(p.oid)) > 0) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                                          WHERE n.nspname = 'public' AND p.proname IN ('proposer_degustation', 'palais_d_un_ami', 'inviter_a_noter', 'request_friend_cellar_access', 'signaler_ajout_en_cave', 'chercher_des_membres', 'vins_goutes_d_un_ami'))),
  ('chemins de recherche fixés',        NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace LEFT JOIN pg_depend d ON d.objid = p.oid AND d.deptype = 'e'
                                          WHERE n.nspname = 'public' AND p.prosecdef AND p.prokind = 'f' AND d.objid IS NULL
                                            AND NOT EXISTS (SELECT 1 FROM unnest(coalesce(p.proconfig, '{}')) c WHERE c LIKE 'search_path=%'))),
  -- La console nominative reste un choix de Flavien (Réglages) jusqu'à la sortie publique : pas contrôlée.
  ('coûts IA notables par le serveur',  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                                        WHERE n.nspname = 'public' AND p.proname = 'noter_couts_ia' AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE'))),
  ('IA réservée aux sessions',          EXISTS (SELECT 1 FROM app_config WHERE cle = 'ia_session_obligatoire' AND valeur = 'true'::jsonb)),
  ('facture de l''IA',                   to_regprocedure('public.consommer_suite_de_scan(uuid,uuid)') IS NOT NULL
                                          AND EXISTS (SELECT 1 FROM app_config WHERE cle = 'quotas_ia' AND valeur ? 'fiche_recherche')),
  ('ménage de nuit planifié',           CASE WHEN to_regclass('cron.job') IS NULL THEN true ELSE
                                          (xpath('/row/n/text()', query_to_xml('SELECT count(*) AS n FROM cron.job WHERE jobname IN (''chatmelier_purge_anonymes'', ''chatmelier_purge_tables'', ''chatmelier_menage'', ''chatmelier_durees'', ''purge-cartes-de-lieux'')', false, true, '')))[1]::text::int = 5 END),
  ('modèles : Hydrogen, pas 3.8 Flash', NOT EXISTS (SELECT 1 FROM app_config c, jsonb_each(c.valeur) t WHERE c.cle = 'modeles_ia'
                                          AND t.value ->> 'modele' ~ '^(gemini-3\.[5-8]-flash|flash)$')
                                          -- Le tableau lu tel quel : le contrôle, en lecture seule, n'a pas le droit d'appeler cout_ia_usd.
                                          AND EXISTS (SELECT 1 FROM tarifs_ia WHERE motif = '%hydrogen%' AND entree_usd = 1.50 AND sortie_usd = 7.50)),
  ('favoris et corrections',            to_regclass('public.vins_favoris') IS NOT NULL AND EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass('public.palais_utilisateur') AND attname = 'corrections' AND NOT attisdropped)),
  ('console fondateur, réservée',       to_regclass('public.admin_erreurs_acquittees') IS NOT NULL
                                          AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.admin_erreurs_acquittees'))
                                          AND NOT has_table_privilege('anon', 'public.admin_erreurs_acquittees', 'SELECT')
                                          AND to_regprocedure('public.admin_resume(integer)') IS NULL
                                          AND to_regprocedure('public.admin_sante_catalogue(integer,boolean,boolean)') IS NOT NULL),
  ('apogée vérifiée protégée',          EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'wines_apogee_protegee' AND tgrelid = 'public.wines'::regclass AND NOT tgisinternal)),
  ('signaux dégustation & cadeau',      (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'tasting_log'
                                          AND column_name IN ('sensory_signals', 'predicted_match_score', 'wine_vector_snapshot', 'surprise_reason')) = 4
                                          AND EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass('public.bottles') AND attname = 'gifted_quantity' AND NOT attisdropped)),
  ('palais v3',                         to_regclass('public.tasting_comparisons') IS NOT NULL
                                          AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.tasting_comparisons'))
                                          AND NOT has_table_privilege('anon', 'public.tasting_comparisons', 'SELECT')
                                          AND (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'wines'
                                                AND column_name IN ('sensory_vector', 'style_tags')) = 2),
  ('cycle 3 achat & cave proactive',    to_regclass('public.envies_vins') IS NOT NULL
                                          AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.envies_vins'))
                                          AND to_regclass('public.recits_des_vins') IS NOT NULL
                                          AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.recits_des_vins'))
                                          AND to_regprocedure('public.prix_communautaire_vin(uuid,text,text,integer)') IS NOT NULL
                                          AND NOT has_table_privilege('anon', 'public.envies_vins', 'SELECT')
                                          AND NOT has_table_privilege('anon', 'public.recits_des_vins', 'SELECT')
                                          AND NOT has_table_privilege('authenticated', 'public.recits_des_vins', 'INSERT')
                                          AND NOT has_table_privilege('authenticated', 'public.recits_des_vins', 'UPDATE')
                                          AND NOT has_table_privilege('authenticated', 'public.recits_des_vins', 'DELETE')
                                          AND NOT has_function_privilege('anon', 'public.prix_communautaire_vin(uuid,text,text,integer)', 'EXECUTE')
                                          AND EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass('public.cellars') AND attname = 'storage_condition' AND NOT attisdropped)
                                          AND EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass('public.bottles') AND attname = 'opened_at' AND NOT attisdropped)),
  ('journal sans lieu ni question',     EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'journal_sans_lieu' AND tgrelid = 'public.app_diagnostic_logs'::regclass AND NOT tgisinternal)
                                          AND NOT EXISTS (SELECT 1 FROM public.app_diagnostic_logs
                                                           WHERE (tag = 'NEARBY_PLACES' AND message LIKE 'Created new custom place %')
                                                              OR (tag = 'EXTERNAL_TASTING' AND message LIKE 'Remembered place: %')
                                                              OR (tag = 'CARTE_DU_LIEU' AND message LIKE 'Carte de « %')
                                                              OR (tag = 'CHAT_AI' AND message LIKE 'User asked Chatmelier%')
                                                              OR (tag = 'MENU_CHAT' AND message LIKE 'menu-chat answered% — Q : %'))),
  ('envies domaines & appellations',    (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'envies_vins'
                                          AND column_name IN ('type_envie', 'terroir_id', 'domaine_id', 'pays')) = 4),
  ('mémoire collective rayons',         to_regclass('public.catalogue_rayons_communautaire') IS NOT NULL
                                          AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.catalogue_rayons_communautaire'))
                                          AND NOT has_table_privilege('anon', 'public.catalogue_rayons_communautaire', 'SELECT')
                                          AND NOT has_table_privilege('authenticated', 'public.catalogue_rayons_communautaire', 'INSERT')
                                          AND has_table_privilege('authenticated', 'public.catalogue_rayons_communautaire', 'SELECT')
                                          AND to_regprocedure('public.rechercher_vin_rayon_par_ean(text)') IS NOT NULL
                                          AND to_regprocedure('public.charger_empreintes_rayons_populaires(integer,timestamp with time zone,text,text)') IS NOT NULL
                                          AND NOT has_function_privilege('anon', 'public.charger_empreintes_rayons_populaires(integer,timestamp with time zone,text,text)', 'EXECUTE')
                                          AND to_regprocedure('public.corriger_vin_rayon_client(text,text,text,text,integer,text,numeric,text)') IS NOT NULL
                                          AND NOT has_function_privilege('anon', 'public.corriger_vin_rayon_client(text,text,text,text,integer,text,numeric,text)', 'EXECUTE')),
  ('accès anticipés & cache plats',     to_regclass('public.acces_fonctionnalites') IS NOT NULL
                                          AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.acces_fonctionnalites'))
                                          AND NOT has_table_privilege('anon', 'public.acces_fonctionnalites', 'SELECT')
                                          AND NOT has_table_privilege('authenticated', 'public.acces_fonctionnalites', 'INSERT')
                                          AND to_regprocedure('public.admin_definir_fonctionnalite(uuid,text,boolean)') IS NOT NULL
                                          AND to_regclass('public.profils_plats_communautaires') IS NOT NULL
                                          AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.profils_plats_communautaires'))
                                          AND NOT has_table_privilege('anon', 'public.profils_plats_communautaires', 'SELECT')
                                          AND NOT has_table_privilege('authenticated', 'public.profils_plats_communautaires', 'INSERT')),
  ('testeurs sans limite',              (SELECT prosrc LIKE '%sans_limite%' AND prosrc LIKE '%est_admin()%' FROM pg_proc WHERE oid = to_regprocedure('public.consommer_quota_ia(text)'))
                                          AND has_function_privilege('authenticated', 'public.consommer_quota_ia(text)', 'EXECUTE'))
) AS v(point, fait);
