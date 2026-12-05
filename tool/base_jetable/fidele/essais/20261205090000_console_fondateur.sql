-- Console « vue fondateur » (05/12) : « Hors moi », tendances, suivi des erreurs, activation, santé du catalogue.
-- Base fidèle (schéma de production, sans données ; la migration y est déjà collée deux fois). D'autres essais
-- créent des comptes avant celui-ci : les chiffres se vérifient en écarts sur une première mesure.
-- Un administrateur (Chef), Axel (compte), Béa (arrivée il y a dix jours, revenue), un invité anonyme.
\set QUIET on
SET client_min_messages = notice;
SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, is_anonymous, raw_user_meta_data) VALUES
 ('00000000-0000-0000-0000-00000000cf01', 'chef@exemple.fr', false, '{"display_name":"Chef"}');
RESET ROLE;
UPDATE public.profiles SET is_admin = true WHERE id = '00000000-0000-0000-0000-00000000cf01';
INSERT INTO public.app_config (cle, valeur) VALUES
  ('admin_detail_nominatif', 'true'::jsonb),
  ('modeles_ia', '{"verifier_apogee": {"modele": "gemini-4-hydrogen", "reflexion": "medium"}, "cepages": {"modele": "flash"}}'::jsonb)
ON CONFLICT (cle) DO UPDATE SET valeur = EXCLUDED.valeur;

-- Ce que la console affiche « hors moi », en un objet (appelé par l'administrateur).
CREATE FUNCTION public.essai_mesure_console() RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'nouveaux', (SELECT sum(q.nouveaux) FROM public.admin_metriques_quotidiennes(30, true) q),
    'erreurs_jour', (SELECT sum(d.erreurs) FROM public.admin_erreurs_par_jour(30, true) d),
    'degustations', (SELECT r.valeur FROM public.admin_repartitions(30, true) r WHERE r.famille = 'geste' AND r.libelle = 'Dégustations'),
    'appels', public.admin_economie(30, true, true) -> 'appels_ia',
    'tendances', public.admin_tendances(30, true, false),
    'activation', public.admin_activation(30, true),
    'catalogue', public.admin_sante_catalogue(30, false, true),
    'verif', (SELECT x FROM jsonb_array_elements(public.admin_sante_catalogue(30, false, true) -> 'modeles') x
               WHERE x ->> 'tache' = 'verifier_apogee'));
$$;
GRANT EXECUTE ON FUNCTION public.essai_mesure_console() TO authenticated;
CREATE FUNCTION public.essai_ecart(p_avant jsonb, p_apres jsonb, p_chemin text[]) RETURNS numeric LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce((p_apres #>> p_chemin)::numeric, 0) - coalesce((p_avant #>> p_chemin)::numeric, 0);
$$;
GRANT EXECUTE ON FUNCTION public.essai_ecart(jsonb, jsonb, text[]) TO authenticated;

DO $$
BEGIN
  PERFORM public.essai_session('00000000-0000-0000-0000-00000000cf01'); SET LOCAL ROLE authenticated;
  PERFORM set_config('essai.avant', public.essai_mesure_console()::text, false);
  RESET ROLE;
END $$;

SET ROLE supabase_auth_admin;
INSERT INTO auth.users (id, email, is_anonymous, raw_user_meta_data, created_at) VALUES
 ('00000000-0000-0000-0000-00000000cf02', 'axel@exemple.fr', false, '{"display_name":"Axel"}', now()),
 ('00000000-0000-0000-0000-00000000cf03', 'bea@exemple.fr', false, '{"display_name":"Bea"}', now() - interval '10 days'),
 ('00000000-0000-0000-0000-00000000cf04', NULL, true, '{}', now());
RESET ROLE;

DO $$
DECLARE
  chef uuid := '00000000-0000-0000-0000-00000000cf01'; axel uuid := '00000000-0000-0000-0000-00000000cf02';
  bea uuid := '00000000-0000-0000-0000-00000000cf03';
  v_vin uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.wines (id, name, wine_type, created_by) VALUES (v_vin, 'Pouilly-Loché', 'white', axel);
  INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id)
    SELECT c.id, v_vin, axel, axel FROM public.cellars c WHERE c.owner_id = axel LIMIT 1;
  INSERT INTO public.bottles (cellar_id, wine_id, added_by, owner_id)
    SELECT c.id, v_vin, chef, chef FROM public.cellars c WHERE c.owner_id = chef LIMIT 1;
  INSERT INTO public.tasting_log (wine_id, user_id, rating) VALUES (v_vin, axel, 8), (v_vin, chef, 7);

  INSERT INTO public.app_diagnostic_logs (user_id, tag, level, message, app_version, platform, created_at) VALUES
    (chef, 'ESSAI', 'error', 'Boom 12 at x', '1.20.0+95', 'android', now() - interval '1 hour'),
    (axel, 'ESSAI', 'error', 'Boom 34 at x', '1.19.0+90', 'android', now() - interval '2 hours'),
    (axel, 'ESSAI', 'warning', 'Lent 5 s', '1.19.0+90', 'android', now() - interval '2 hours'),
    (axel, 'USER_FEEDBACK', 'info', 'Commentaire: ça plante | Capture: aucune | Annotations: non', '1.19.0+90', 'android', now() - interval '3 hours'),
    (bea, 'SYSTEM', 'info', 'Chatmelier app launched v1.20.0', '1.20.0+95', 'ios', now() - interval '2 days'),
    (bea, 'SYSTEM', 'info', 'Chatmelier app launched v1.20.0', '1.20.0+95', 'ios', now() - interval '30 hours');

  INSERT INTO public.ai_cost_events (event_id, user_id, occurred_at, platform, build_mode, feature, model, grounded,
                                     prompt_tokens, output_tokens, cost_usd, cost_eur) VALUES
    (gen_random_uuid(), axel, now() - interval '1 hour', 'android', 'release', 'scan_vision', 'gemini-4-hydrogen', false, 1000, 200, 0.002, 0.002),
    (gen_random_uuid(), axel, now() - interval '2 hours', 'android', 'release', 'scan_vision', 'gemini-4-hydrogen', false, 1000, 200, 0.002, 0.002),
    (gen_random_uuid(), axel, now() - interval '3 hours', 'android', 'release', 'scan_vision', 'gemini-4-hydrogen', false, 1000, 200, 0.002, 0.002),
    (gen_random_uuid(), axel, now() - interval '3 hours', 'android', 'release', 'scan_enrichment', 'gemini-4-hydrogen', false, 1000, 200, 0.002, 0.002),
    (gen_random_uuid(), axel, now() - interval '4 hours', 'android', 'release', 'verifier_apogee', 'gemini-4-hydrogen', true, 1000, 200, 0.002, 0.002),
    (gen_random_uuid(), axel, now() - interval '4 hours', 'android', 'release', 'verifier_apogee', 'gemini-3.8-flash', false, 1000, 200, 0.002, 0.002),
    (gen_random_uuid(), axel, now() - interval '40 days', 'android', 'release', 'scan_vision', 'gemini-4-hydrogen', false, 1000, 200, 0.002, 0.002),
    (gen_random_uuid(), chef, now() - interval '1 hour', 'android', 'release', 'scan_vision', 'gemini-4-hydrogen', false, 1000, 200, 0.002, 0.002);

  INSERT INTO public.wines (name, vintage, wine_type, ideal_drinking_start, ideal_drinking_end, external_links, decrite_par_serveur, updated_at) VALUES
    ('Vérifié', 2015, 'red', 2020, 2035, '{"apogee_source": "sources_web"}', true, now() - interval '1 day'),
    ('Sommelier', 2018, 'red', 2022, 2030, '{"apogee_source": "ia_sommelier"}', true, now() + interval '1 hour'),
    ('Brut sans année', NULL, 'sparkling', NULL, NULL, '{}', false, now()),
    ('Whisky', 2010, 'whisky', NULL, NULL, '{}', false, now()),
    ('Fenêtre absurde', 2016, 'red', 2010, 2020, '{"apogee_source": "estimation_style"}', false, now()),
    ('La mienne', 2016, 'red', 2010, 2020, '{"apogee_source": "utilisateur"}', false, now()),
    ('Sans source', 2019, 'red', 2022, 2028, '{}', false, now());
END $$;

DO $$
DECLARE
  chef uuid := '00000000-0000-0000-0000-00000000cf01'; axel uuid := '00000000-0000-0000-0000-00000000cf02';
  bea uuid := '00000000-0000-0000-0000-00000000cf03';
  avant jsonb := current_setting('essai.avant')::jsonb; apres jsonb;
  v jsonb; n int; m int; r record; c text;
BEGIN
  -- Les anciennes signatures ont disparu (sinon PostgREST hésiterait entre deux fonctions).
  IF to_regprocedure('public.admin_resume(integer)') IS NOT NULL OR to_regprocedure('public.admin_erreurs(integer)') IS NOT NULL
     OR to_regprocedure('public.admin_economie(integer, boolean)') IS NOT NULL
     OR to_regprocedure('public.admin_revenus_pub(integer, boolean)') IS NOT NULL THEN
    RAISE EXCEPTION 'Console : une ancienne signature est restée';
  END IF;
  IF has_function_privilege('anon', 'public.admin_resume(integer, boolean)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_occurrences(text, text, integer, boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Console : ouverte au rôle anon';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_activation(integer, boolean)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.admin_sante_catalogue(integer, boolean, boolean)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.admin_resume(integer, boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Console : droits d''exécution manquants';
  END IF;

  -- Une personne ordinaire : refusée partout.
  PERFORM public.essai_session(axel); SET LOCAL ROLE authenticated;
  BEGIN PERFORM public.admin_tendances(30); RAISE EXCEPTION 'Console : tendances ouvertes à tous';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'reserve_admin' THEN RAISE; END IF; END;
  BEGIN PERFORM public.admin_activation(30); RAISE EXCEPTION 'Console : activation ouverte à tous';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'reserve_admin' THEN RAISE; END IF; END;
  BEGIN PERFORM public.admin_sante_catalogue(30); RAISE EXCEPTION 'Console : santé du catalogue ouverte à tous';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'reserve_admin' THEN RAISE; END IF; END;
  BEGIN PERFORM public.admin_acquitter_erreur('ESSAI', 'Boom # at x', 'acquittee'); RAISE EXCEPTION 'Console : acquittement ouvert à tous';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'reserve_admin' THEN RAISE; END IF; END;
  RESET ROLE;
  RAISE NOTICE '✓ réservé aux administrateurs';

  PERFORM public.essai_session(chef); SET LOCAL ROLE authenticated;
  apres := public.essai_mesure_console();

  -- « Hors moi » : chaque chiffre ne bouge que des gestes d'Axel, de Béa et de l'invité.
  SELECT utilisateurs_total INTO n FROM public.admin_resume(30);
  SELECT utilisateurs_total INTO m FROM public.admin_resume(30, true);
  IF n - m <> 1 THEN RAISE EXCEPTION 'Hors moi : résumé % / %', n, m; END IF;
  IF EXISTS (SELECT 1 FROM public.admin_personnes(30, true) p WHERE p.user_id = chef) THEN
    RAISE EXCEPTION 'Hors moi : l''administrateur reste dans les personnes'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_personnes(30) p WHERE p.user_id = chef) THEN
    RAISE EXCEPTION 'Sans filtre : l''administrateur manque'; END IF;
  SELECT e.n INTO n FROM public.admin_erreurs(7) e WHERE e.tag = 'ESSAI' AND e.forme = 'Boom # at x';
  SELECT e.n INTO m FROM public.admin_erreurs(7, true) e WHERE e.tag = 'ESSAI' AND e.forme = 'Boom # at x';
  IF n <> 2 OR m <> 1 THEN RAISE EXCEPTION 'Hors moi : erreurs % / %', n, m; END IF;
  IF EXISTS (SELECT 1 FROM public.admin_usages(30, true) u WHERE u.user_id = chef) THEN
    RAISE EXCEPTION 'Hors moi : usages de l''administrateur'; END IF;
  v := public.admin_economie(30, true, true);
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v -> 'par_personne') x WHERE (x ->> 'user_id')::uuid = chef) THEN
    RAISE EXCEPTION 'Hors moi : économie par personne'; END IF;
  FOREACH c IN ARRAY ARRAY['nouveaux:3', 'erreurs_jour:1', 'degustations:1', 'appels:6'] LOOP
    IF public.essai_ecart(avant, apres, ARRAY[split_part(c, ':', 1)]) <> split_part(c, ':', 2)::numeric THEN
      RAISE EXCEPTION 'Hors moi : % a bougé de %', split_part(c, ':', 1), public.essai_ecart(avant, apres, ARRAY[split_part(c, ':', 1)]);
    END IF;
  END LOOP;
  v := public.admin_economie_detail(30, true, false);
  IF (v ->> 'prix_recherche_usd')::numeric <> 0.014 THEN RAISE EXCEPTION 'Prix de la recherche : %', v ->> 'prix_recherche_usd'; END IF;
  v := public.admin_revenus_pub(30, true, true);
  IF NOT v ? 'par_format' THEN RAISE EXCEPTION 'Revenus pub : %', v; END IF;
  RAISE NOTICE '✓ hors moi : résumé, personnes, erreurs, jours, métriques, usages, répartitions, économie';

  -- Les tendances.
  v := apres -> 'tendances';
  IF NOT (v ? 'actifs_precedent' AND v ? 'nouveaux_precedent' AND v ? 'degustations_precedent' AND v ? 'erreurs_precedent'
          AND v ? 'cout_ia_precedent' AND v -> 'aujourd_hui' ? 'actifs_24h' AND v -> 'aujourd_hui' ? 'scans_24h'
          AND v -> 'aujourd_hui' ? 'erreurs_24h' AND v -> 'aujourd_hui' ? 'cout_ia_24h') THEN
    RAISE EXCEPTION 'Tendances : clés manquantes %', v; END IF;
  IF public.essai_ecart(avant, apres, '{tendances,cout_ia_precedent}') <= 0 OR public.essai_ecart(avant, apres, '{tendances,cout_ia_courant}') <= 0
     OR public.essai_ecart(avant, apres, '{tendances,aujourd_hui,cout_ia_24h}') <= 0 THEN
    RAISE EXCEPTION 'Tendances : coûts %', v; END IF;
  IF public.essai_ecart(avant, apres, '{tendances,aujourd_hui,erreurs_24h}') <> 1 OR public.essai_ecart(avant, apres, '{tendances,erreurs_courant}') <> 1
     OR public.essai_ecart(avant, apres, '{tendances,aujourd_hui,actifs_24h}') <> 1 THEN
    RAISE EXCEPTION 'Tendances : erreurs ou actifs %', v; END IF;
  RAISE NOTICE '✓ tendances : période précédente et dernières 24 h';

  -- Le suivi des erreurs.
  PERFORM public.admin_acquitter_erreur('ESSAI', 'Boom # at x', 'corrigee', ' 1.20.0 ', 'Correctif du 05/12');
  SELECT * INTO r FROM public.admin_erreurs(7) e WHERE e.tag = 'ESSAI' AND e.forme = 'Boom # at x';
  IF r.statut_suivi IS DISTINCT FROM 'corrigee' OR r.version_corrigee IS DISTINCT FROM '1.20.0'
     OR r.note_suivi IS DISTINCT FROM 'Correctif du 05/12' OR r.reapparitions <> 0 THEN
    RAISE EXCEPTION 'Suivi : %', row_to_json(r); END IF;
  RESET ROLE;
  INSERT INTO public.app_diagnostic_logs (user_id, tag, level, message, app_version, platform, created_at) VALUES
    (axel, 'ESSAI', 'error', 'Boom 56 at x', '1.19.0+90', 'android', now() + interval '1 minute'),
    (axel, 'ESSAI', 'error', 'Boom 78 at x', '1.20.0+96', 'android', now() + interval '1 minute');
  -- Une heure de Paris sans fuseau : 1 h de plus au journal, mais 1 h AVANT le suivi en UTC réel (05/12).
  INSERT INTO public.app_diagnostic_logs (user_id, tag, level, message, app_version, platform, created_at, metadata) VALUES
    (axel, 'ESSAI', 'error', 'Boom 90 at x', '1.20.0+97', 'android', now() + interval '1 hour', '{"utc_offset_min": 120}');
  PERFORM public.essai_session(chef); SET LOCAL ROLE authenticated;
  SELECT * INTO r FROM public.admin_erreurs(7) e WHERE e.tag = 'ESSAI' AND e.forme = 'Boom # at x';
  IF r.reapparitions <> 1 THEN
    RAISE EXCEPTION 'Suivi : réapparitions % (seule la 1.20.0+96 compte ; l''heure de Paris d''avant le suivi, non)', r.reapparitions;
  END IF;
  PERFORM public.admin_acquitter_erreur('ESSAI', 'Lent # s', 'acquittee', '9.9.9', NULL, 'warning');
  IF (SELECT e.statut_suivi FROM public.admin_erreurs(7) e WHERE e.forme = 'Lent # s') IS DISTINCT FROM 'acquittee' THEN
    RAISE EXCEPTION 'Suivi : l''alerte acquittée ne se lit pas'; END IF;
  IF (SELECT a.version_corrigee FROM public.admin_erreurs_acquittees a WHERE a.forme = 'Lent # s') IS NOT NULL THEN
    RAISE EXCEPTION 'Suivi : une version sur une erreur seulement acquittée'; END IF;
  BEGIN PERFORM public.admin_acquitter_erreur('ESSAI', 'Lent # s', 'oubliee', NULL, NULL, 'warning'); RAISE EXCEPTION 'Suivi : statut inconnu accepté';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'statut_inconnu' THEN RAISE; END IF; END;
  PERFORM public.admin_acquitter_erreur('ESSAI', 'Boom # at x', 'rouvrir');
  SELECT * INTO r FROM public.admin_erreurs(7) e WHERE e.tag = 'ESSAI' AND e.forme = 'Boom # at x';
  IF r.statut_suivi IS NOT NULL THEN RAISE EXCEPTION 'Suivi : rouvrir n''a rien rouvert'; END IF;
  RESET ROLE;
  PERFORM public.essai_session(axel); SET LOCAL ROLE authenticated;
  IF EXISTS (SELECT 1 FROM public.admin_erreurs_acquittees) THEN RAISE EXCEPTION 'Suivi : lisible par une personne ordinaire'; END IF;
  BEGIN
    INSERT INTO public.admin_erreurs_acquittees (tag, forme, statut) VALUES ('X', 'y', 'acquittee');
    RAISE EXCEPTION 'Suivi : écrit par une personne ordinaire';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  RAISE NOTICE '✓ suivi des erreurs : corrigée, réapparition par version, acquittée, rouvrir, fermé aux autres';

  -- Les retours et les occurrences : qui, seulement en mode nominatif.
  PERFORM public.essai_session(chef); SET LOCAL ROLE authenticated;
  IF (SELECT rt.user_id FROM public.admin_retours(30) rt WHERE rt.commentaire = 'ça plante') IS DISTINCT FROM axel THEN
    RAISE EXCEPTION 'Retours : user_id absent en mode nominatif'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_occurrences('ESSAI', 'Boom # at x') o WHERE o.user_id = axel) THEN
    RAISE EXCEPTION 'Occurrences : user_id absent en mode nominatif'; END IF;
  IF (SELECT count(*) FROM public.admin_occurrences('ESSAI', 'Boom # at x', 30, false))
     - (SELECT count(*) FROM public.admin_occurrences('ESSAI', 'Boom # at x', 30, true)) <> 1 THEN
    RAISE EXCEPTION 'Occurrences : hors moi'; END IF;

  -- L'activation (hors moi) : Axel, Béa et l'invité sont arrivés sur la période.
  FOREACH c IN ARRAY ARRAY['arrives:3', 'comptes_crees:2', 'avec_bouteille:1', 'avec_degustation:1', 'eligibles_j7:1', 'revenus_j7:1'] LOOP
    IF public.essai_ecart(avant, apres, ARRAY['activation', split_part(c, ':', 1)]) <> split_part(c, ':', 2)::numeric THEN
      RAISE EXCEPTION 'Activation : % a bougé de %', split_part(c, ':', 1),
        public.essai_ecart(avant, apres, ARRAY['activation', split_part(c, ':', 1)]);
    END IF;
  END LOOP;
  v := apres -> 'activation' -> 'en_difficulte';
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v) x WHERE (x ->> 'user_id')::uuid = axel AND x ->> 'raison' = 'erreur')
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v) x
                     WHERE (x ->> 'user_id')::uuid = bea AND x ->> 'raison' = 'sans_bouteille' AND (x ->> 'ouvertures')::int = 2)
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v) x WHERE (x ->> 'user_id')::uuid = chef) THEN
    RAISE EXCEPTION 'Activation : en difficulté %', v; END IF;
  IF (public.admin_activation(30, false) ->> 'arrives')::int - (apres -> 'activation' ->> 'arrives')::int <> 1 THEN
    RAISE EXCEPTION 'Activation : sans filtre'; END IF;
  RAISE NOTICE '✓ activation : entonnoir et personnes en difficulté';

  -- La santé du catalogue.
  IF public.essai_ecart(avant, apres, '{catalogue,cache,scans_vision}') <> 3
     OR public.essai_ecart(avant, apres, '{catalogue,cache,hits_catalogue}') <> 2 THEN
    RAISE EXCEPTION 'Catalogue : cache %', apres -> 'catalogue' -> 'cache'; END IF;
  IF (public.admin_sante_catalogue(30, false, false) -> 'cache' ->> 'scans_vision')::int
     - (apres -> 'catalogue' -> 'cache' ->> 'scans_vision')::int <> 1 THEN
    RAISE EXCEPTION 'Catalogue : cache sans filtre'; END IF;
  FOREACH c IN ARRAY ARRAY['sources_web:1', 'ia_sommelier:1', 'estimation_style:1', 'utilisateur:1', 'sans_source:1',
                           'sans_apogee:3', 'anomalies:1', 'total:8'] LOOP
    IF public.essai_ecart(avant, apres, ARRAY['catalogue', 'apogees', split_part(c, ':', 1)]) <> split_part(c, ':', 2)::numeric THEN
      RAISE EXCEPTION 'Catalogue : apogées, % a bougé de %', split_part(c, ':', 1),
        public.essai_ecart(avant, apres, ARRAY['catalogue', 'apogees', split_part(c, ':', 1)]);
    END IF;
  END LOOP;
  IF public.essai_ecart(avant, apres, '{verif,appels}') <> 2 OR public.essai_ecart(avant, apres, '{verif,groundes}') <> 1
     OR public.essai_ecart(avant, apres, '{verif,relais}') <> 1 OR apres -> 'verif' ->> 'modele_principal' <> 'gemini-4-hydrogen' THEN
    RAISE EXCEPTION 'Catalogue : modèles %', apres -> 'verif'; END IF;
  IF (avant -> 'verif' ->> 'appels')::int = 0 AND (apres -> 'verif' ->> 'taux_relais')::numeric <> 0.5 THEN
    RAISE EXCEPTION 'Catalogue : taux de relais %', apres -> 'verif'; END IF;
  SELECT x INTO v FROM jsonb_array_elements(apres -> 'catalogue' -> 'modeles') x WHERE x ->> 'tache' = 'cepages';
  IF v -> 'relais' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'Catalogue : relais compté sur une famille %', v; END IF;
  v := apres -> 'catalogue' -> 'dernieres_fiches';
  IF jsonb_array_length(v) < 2 OR jsonb_array_length(v) > 10 OR (v -> 0 ->> 'name') <> 'Sommelier' THEN
    RAISE EXCEPTION 'Catalogue : dernières fiches %', v; END IF;
  RESET ROLE;
  RAISE NOTICE '✓ santé du catalogue : cache, apogées, relais, dernières fiches';

  -- Mode non nominatif : prénoms opacifiés, identifiants masqués.
  UPDATE public.app_config SET valeur = 'false'::jsonb WHERE cle = 'admin_detail_nominatif';
  PERFORM public.essai_session(chef); SET LOCAL ROLE authenticated;
  IF EXISTS (SELECT 1 FROM public.admin_retours(30) rt WHERE rt.user_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Non nominatif : user_id des retours'; END IF;
  IF EXISTS (SELECT 1 FROM public.admin_retours(30) rt WHERE rt.commentaire = 'ça plante' AND rt.qui = 'Axel') THEN
    RAISE EXCEPTION 'Non nominatif : prénom des retours'; END IF;
  IF EXISTS (SELECT 1 FROM public.admin_occurrences('ESSAI', 'Boom # at x') o WHERE o.user_id IS NOT NULL OR o.qui = 'Axel') THEN
    RAISE EXCEPTION 'Non nominatif : occurrences'; END IF;
  v := public.admin_activation(30, true);
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v -> 'en_difficulte') x
              WHERE x -> 'user_id' <> 'null'::jsonb OR x ->> 'prenom' IN ('Axel', 'Bea')) THEN
    RAISE EXCEPTION 'Non nominatif : activation %', v -> 'en_difficulte'; END IF;
  RESET ROLE;
  UPDATE public.app_config SET valeur = 'true'::jsonb WHERE cle = 'admin_detail_nominatif';
  RAISE NOTICE '✓ non nominatif : prénoms opacifiés, identifiants masqués';
END $$;

DROP FUNCTION public.essai_mesure_console();
DROP FUNCTION public.essai_ecart(jsonb, jsonb, text[]);
