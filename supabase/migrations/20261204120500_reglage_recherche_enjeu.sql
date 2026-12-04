-- 04/12/2026 — La recherche automatique des vins à enjeu, réglable depuis la console ; le modèle de la
-- vérification en ligne de l'apogée (tâche `verifier_apogee` de taches-ia).
--
-- `scan_recherche_vins_a_enjeu` (oui/non) : absente, la recherche part d'elle-même pour un vin à enjeu
-- (scan-label) ; `false` la coupe. Elle rejoint la liste blanche de `reglage_invalide` et de
-- `admin_reglages` — les deux reprises telles qu'en production (077 et suivantes), une clé en plus.
-- `modeles_ia.verifier_apogee` : posée seulement si absente (un réglage choisi depuis la console reste).
-- Idempotente.

CREATE OR REPLACE FUNCTION public.reglage_invalide(p_cle text, p_valeur jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
BEGIN
  IF p_valeur IS NULL THEN
    RETURN 'valeur absente';
  END IF;
  CASE p_cle
    WHEN 'scan_etiquette_recherche', 'ia_session_obligatoire', 'admin_detail_nominatif', 'voix_naturelle',
         'scan_recherche_vins_a_enjeu' THEN
      IF jsonb_typeof(p_valeur) <> 'boolean' THEN
        RETURN 'oui ou non attendu';
      END IF;
    WHEN 'modeles_ia' THEN
      IF jsonb_typeof(p_valeur) <> 'object' THEN
        RETURN 'un réglage par tâche attendu';
      END IF;
      IF EXISTS (
        SELECT 1 FROM jsonb_each(p_valeur) t
         WHERE jsonb_typeof(t.value) <> 'object'
            OR coalesce(t.value ->> 'modele', '') !~ '^[a-z0-9][a-z0-9.-]{1,60}$'
            OR (t.value ? 'reflexion'
                AND jsonb_typeof(t.value -> 'reflexion') <> 'null'
                AND coalesce(t.value ->> 'reflexion', '') NOT IN ('minimal', 'low', 'medium', 'high'))
      ) THEN
        RETURN 'chaque tâche : un modèle (famille ou nom exact) et une réflexion minimal, low, medium, high ou vide';
      END IF;
    WHEN 'version_minimale_test', 'version_disponible' THEN
      IF jsonb_typeof(p_valeur) <> 'object'
         OR jsonb_typeof(p_valeur -> 'build') <> 'number'
         OR (p_valeur ->> 'build')::numeric < 0
         OR (p_valeur ->> 'build')::numeric <> trunc((p_valeur ->> 'build')::numeric)
         OR coalesce(p_valeur ->> 'lien', '') !~ '^https://' THEN
        RETURN 'un numéro de build entier (0 = aucune exigence) et un lien https';
      END IF;
      -- L'iPhone a sa propre exigence, facultative : sans elle, aucun iPhone n'est bloqué.
      IF p_valeur ? 'build_ios' AND (
           jsonb_typeof(p_valeur -> 'build_ios') <> 'number'
           OR (p_valeur ->> 'build_ios')::numeric < 0
           OR (p_valeur ->> 'build_ios')::numeric <> trunc((p_valeur ->> 'build_ios')::numeric)) THEN
        RETURN 'un build iPhone entier, ou rien';
      END IF;
      IF p_valeur ? 'lien_ios' AND coalesce(p_valeur ->> 'lien_ios', '') !~ '^(https|itms-beta)://' THEN
        RETURN 'un lien TestFlight (https:// ou itms-beta://)';
      END IF;
    WHEN 'ecpm_eur_estime' THEN
      IF jsonb_typeof(p_valeur) <> 'object' OR EXISTS (
        SELECT 1 FROM jsonb_each(p_valeur) t
         WHERE jsonb_typeof(t.value) <> 'number'
            OR (t.value #>> '{}')::numeric < 0 OR (t.value #>> '{}')::numeric > 200
      ) THEN
        RETURN 'un eCPM en euros par format, entre 0 et 200';
      END IF;
    WHEN 'quotas_ia' THEN
      IF jsonb_typeof(p_valeur) <> 'object' OR EXISTS (
        SELECT 1 FROM jsonb_each(p_valeur) t
         WHERE jsonb_typeof(t.value) <> 'object'
            OR jsonb_typeof(t.value -> 'compte') <> 'number'
            OR jsonb_typeof(t.value -> 'anonyme') <> 'number'
            OR (t.value ->> 'compte')::numeric NOT BETWEEN 0 AND 10000
            OR (t.value ->> 'anonyme')::numeric NOT BETWEEN 0 AND 10000
      ) THEN
        RETURN 'des limites par jour (compte, anonyme), entre 0 et 10 000';
      END IF;
    WHEN 'taux_de_change' THEN
      IF jsonb_typeof(p_valeur) <> 'object' OR EXISTS (
        SELECT 1 FROM jsonb_each(p_valeur) t
         WHERE t.key !~ '^[A-Z]{3}$'
            OR jsonb_typeof(t.value) <> 'number'
            OR (t.value #>> '{}')::numeric <= 0 OR (t.value #>> '{}')::numeric > 1000
      ) THEN
        RETURN 'un taux en euros par code de devise (GBP, USD…), positif';
      END IF;
    WHEN 'politique_pub' THEN
      -- Le modèle économique (077) : ce que l'IA offre chaque jour, ce qu'une vidéo débloque,
      -- les cartes « Annonce ». Des entiers raisonnables, des identifiants AdMob ou rien.
      IF jsonb_typeof(p_valeur) <> 'object' THEN
        RETURN 'un objet de réglages attendu';
      END IF;
      IF EXISTS (
        SELECT 1 FROM jsonb_each(p_valeur) t
         WHERE t.key IN ('chat_offerts', 'chat_par_video', 'questions_carte_offertes', 'soiree_heures',
                         'cote_offertes', 'annonce_tous_les')
           AND (jsonb_typeof(t.value) <> 'number' OR (t.value #>> '{}')::numeric NOT BETWEEN 0 AND 1000
                OR (t.value #>> '{}')::numeric <> trunc((t.value #>> '{}')::numeric))
      ) THEN
        RETURN 'des nombres entiers entre 0 et 1 000';
      END IF;
      IF EXISTS (
        SELECT 1 FROM jsonb_each(p_valeur) t
         WHERE t.key IN ('unite_native_android', 'unite_native_ios')
           AND jsonb_typeof(t.value) <> 'null'
           AND coalesce(t.value #>> '{}', '') !~ '^ca-app-pub-[0-9]{10,20}/[0-9]{6,12}$'
      ) THEN
        RETURN 'un identifiant de bloc AdMob (ca-app-pub-…/…) ou rien';
      END IF;
      IF p_valeur ? 'videos' AND jsonb_typeof(p_valeur -> 'videos') <> 'boolean' THEN
        RETURN '« videos » : oui ou non';
      END IF;
    WHEN 'push' THEN
      IF jsonb_typeof(p_valeur) <> 'object' OR coalesce(p_valeur ->> 'url', '') !~ '^https://'
         OR (p_valeur ? 'actif' AND jsonb_typeof(p_valeur -> 'actif') <> 'boolean') THEN
        RETURN 'une adresse https et « actif » oui ou non';
      END IF;
    ELSE
      RETURN 'réglage non modifiable depuis la console';
  END CASE;
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_reglages()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
BEGIN
  IF NOT public.est_admin() THEN
    RAISE EXCEPTION 'reserve_admin' USING HINT = 'Ces données demandent un compte administrateur.';
  END IF;
  RETURN jsonb_build_object(
    'reglages', coalesce((
      SELECT jsonb_object_agg(c.cle, jsonb_build_object('valeur', c.valeur, 'maj_le', c.maj_le))
        FROM public.app_config c
       WHERE c.cle IN ('modeles_ia', 'scan_etiquette_recherche', 'ia_session_obligatoire',
                       'admin_detail_nominatif', 'version_minimale_test', 'version_disponible', 'ecpm_eur_estime',
                       'quotas_ia', 'voix_naturelle', 'taux_de_change', 'politique_pub', 'push',
                       'scan_recherche_vins_a_enjeu')
    ), '{}'::jsonb),
    -- Les modèles réellement servis sur trente jours : de quoi choisir sans rien taper.
    'modeles_servis', coalesce((
      SELECT jsonb_agg(jsonb_build_object('modele', s.model, 'appels', s.n) ORDER BY s.n DESC)
        FROM (SELECT e.model, count(*) AS n
                FROM public.ai_cost_events e
               WHERE e.occurred_at >= now() - interval '30 days'
               GROUP BY e.model) s
    ), '[]'::jsonb),
    'journal', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'cle', j.cle, 'avant', j.avant, 'apres', j.apres, 'le', j.le,
               'par', public.admin_nom(j.par, p.display_name)) ORDER BY j.le DESC)
        FROM (SELECT * FROM public.journal_des_reglages ORDER BY le DESC LIMIT 40) j
        LEFT JOIN public.profiles p ON p.id = j.par
    ), '[]'::jsonb)
  );
END;
$function$;

UPDATE public.app_config
   SET valeur = valeur || jsonb_build_object('verifier_apogee', jsonb_build_object('modele', 'gemini-4-hydrogen', 'reflexion', 'medium'))
 WHERE cle = 'modeles_ia'
   AND jsonb_typeof(valeur) = 'object'
   AND NOT (valeur ? 'verifier_apogee');
