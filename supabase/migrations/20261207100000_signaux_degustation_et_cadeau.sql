-- 07/12 (Cycle 1 · Palais V2.7) : persistance des signaux structurés de dégustation dans `tasting_log`
-- (fondation rejouable du Palais V3 + capture du score prédit avant apprentissage) et quantité offerte
-- (`gifted_quantity`) sur `bottles` afin qu'un don partiel conserve `quantity = 0` (zéro faux push
-- `activite_cave_ajout`, zéro réapparition dans les vues de stock) tout en gardant le nombre offert.
--
-- Rétro-compatible avec les versions d'app déjà installées (colonnes facultatives, nulles par défaut).
-- Aucun droit supplémentaire ouvert à `anon` ni à `chatmelier_feedback_ro`. Idempotente.

-- 1. Signaux structurés de dégustation & score prédit sur `public.tasting_log`
ALTER TABLE public.tasting_log
  ADD COLUMN IF NOT EXISTS sensory_signals JSONB,
  ADD COLUMN IF NOT EXISTS predicted_match_score NUMERIC(5,2),
  ADD COLUMN IF NOT EXISTS wine_vector_snapshot JSONB,
  ADD COLUMN IF NOT EXISTS surprise_reason TEXT;

COMMENT ON COLUMN public.tasting_log.sensory_signals IS
  'Signaux structurés du questionnaire ou de la gorgée (v, jugements, mesures, aromes, aime, aime_pas, racheter, accord_plat, moment).';
COMMENT ON COLUMN public.tasting_log.predicted_match_score IS
  'Pourcentage prédit pour le palais AVANT prise en compte de cette dégustation (boucle fermée de calibration).';
COMMENT ON COLUMN public.tasting_log.wine_vector_snapshot IS
  'Profil estimé du vin au jour de la dégustation (famille, axes 0..10, axes sûrs), figé pour rejouer le modèle.';
COMMENT ON COLUMN public.tasting_log.surprise_reason IS
  'Cause d''un écart surprenant entre prédit et réel (style_aromes, accord_plat, age_evolution, contexte_prix, autre).';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'tasting_log_predicted_match_check' AND conrelid = 'public.tasting_log'::regclass
  ) THEN
    ALTER TABLE public.tasting_log
      ADD CONSTRAINT tasting_log_predicted_match_check
      CHECK (predicted_match_score IS NULL OR (predicted_match_score >= 0 AND predicted_match_score <= 100));
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'tasting_log_sensory_signals_objet' AND conrelid = 'public.tasting_log'::regclass
  ) THEN
    ALTER TABLE public.tasting_log
      ADD CONSTRAINT tasting_log_sensory_signals_objet
      CHECK (sensory_signals IS NULL OR (jsonb_typeof(sensory_signals) = 'object' AND octet_length(sensory_signals::text) <= 16384));
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'tasting_log_wine_vector_objet' AND conrelid = 'public.tasting_log'::regclass
  ) THEN
    ALTER TABLE public.tasting_log
      ADD CONSTRAINT tasting_log_wine_vector_objet
      CHECK (wine_vector_snapshot IS NULL OR (jsonb_typeof(wine_vector_snapshot) = 'object' AND octet_length(wine_vector_snapshot::text) <= 4096));
  END IF;
  ALTER TABLE public.tasting_log DROP CONSTRAINT IF EXISTS tasting_log_surprise_reason_check;
  ALTER TABLE public.tasting_log
    ADD CONSTRAINT tasting_log_surprise_reason_check
    CHECK (surprise_reason IS NULL OR surprise_reason IN ('style_aromes', 'accord_plat', 'age_evolution', 'contexte_prix', 'autre'));
END $$;

-- 2. Nombre de bouteilles offertes sur `public.bottles` (pour les dons partiels avec `quantity = 0`)
ALTER TABLE public.bottles
  ADD COLUMN IF NOT EXISTS gifted_quantity INT;

COMMENT ON COLUMN public.bottles.gifted_quantity IS
  'Nombre de bouteilles offertes sur une ligne status = gifted (qui garde quantity = 0 hors du stock actif).';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'bottles_gifted_quantity_check' AND conrelid = 'public.bottles'::regclass
  ) THEN
    ALTER TABLE public.bottles
      ADD CONSTRAINT bottles_gifted_quantity_check
      CHECK (gifted_quantity IS NULL OR (gifted_quantity >= 1 AND gifted_quantity <= 999));
  END IF;
END $$;

-- 3. `accepter_degustation` : recopier aussi le questionnaire reçu dans `tasting_log.sensory_signals`
--    quand la personne n'avait pas encore noté le vin elle-même.
DO $$
BEGIN
  IF to_regclass('public.degustations_proposees') IS NULL THEN
    RETURN;
  END IF;

  EXECUTE $fn$
    CREATE OR REPLACE FUNCTION public.accepter_degustation(p_id UUID)
    RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
    AS $body$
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
      v_signaux  JSONB;
    BEGIN
      IF v_moi IS NULL THEN RAISE EXCEPTION 'session_requise'; END IF;
      SELECT * INTO d FROM public.degustations_proposees WHERE id = p_id AND pour_id = v_moi FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'proposition_introuvable'; END IF;
      IF d.statut <> 'a_accepter' THEN RAISE EXCEPTION 'deja_decidee'; END IF;

      SELECT coalesce(nullif(btrim(p.display_name), ''), 'Chatmelier') INTO v_auteur FROM public.profiles p WHERE p.id = d.auteur_id;
      SELECT coalesce(btrim(p.display_name), '') INTO v_moi_nom FROM public.profiles p WHERE p.id = v_moi;
      v_annee := CASE WHEN (d.vin ->> 'millesime') ~ '^[0-9]{4}$' THEN (d.vin ->> 'millesime')::int END;
      -- Normaliser le questionnaire reçu au schéma `SignauxDeDegustation` v1 (clés françaises)
      -- et filtrer strictement toute donnée personnelle du proposeur (`profile_id`, `profile_name`).
      IF jsonb_typeof(d.questionnaire) = 'object' AND octet_length(d.questionnaire::text) <= 16384 THEN
        v_signaux := jsonb_strip_nulls(jsonb_build_object(
          'v', 1,
          'express', coalesce((d.questionnaire -> 'express')::boolean, (d.questionnaire -> 'is_express_mode')::boolean, false),
          'jugements', CASE WHEN jsonb_typeof(d.questionnaire -> 'jugements') = 'object' THEN d.questionnaire -> 'jugements' END,
          'mesures', CASE
            WHEN jsonb_typeof(d.questionnaire -> 'mesures') = 'object' THEN d.questionnaire -> 'mesures'
            ELSE jsonb_strip_nulls(jsonb_build_object(
              'acidity', CASE WHEN jsonb_typeof(d.questionnaire -> 'acidity') = 'number' THEN d.questionnaire -> 'acidity' END,
              'tannins', CASE WHEN jsonb_typeof(d.questionnaire -> 'tannins') = 'number' THEN d.questionnaire -> 'tannins' END,
              'body', CASE WHEN jsonb_typeof(d.questionnaire -> 'body') = 'number' THEN d.questionnaire -> 'body' END,
              'oak', CASE WHEN jsonb_typeof(d.questionnaire -> 'oak') = 'number' THEN d.questionnaire -> 'oak' END,
              'mineralite', CASE WHEN jsonb_typeof(d.questionnaire -> 'mineralite') = 'number' THEN d.questionnaire -> 'mineralite' END,
              'effervescence', CASE WHEN jsonb_typeof(d.questionnaire -> 'effervescence') = 'number' THEN d.questionnaire -> 'effervescence' END
            ))
          END,
          'aromes', CASE
            WHEN jsonb_typeof(d.questionnaire -> 'aromes') = 'array' THEN d.questionnaire -> 'aromes'
            WHEN jsonb_typeof(d.questionnaire -> 'aromas') = 'array' THEN d.questionnaire -> 'aromas'
          END,
          'aromes_libres', CASE
            WHEN jsonb_typeof(d.questionnaire -> 'aromes_libres') = 'array' THEN d.questionnaire -> 'aromes_libres'
            WHEN jsonb_typeof(d.questionnaire -> 'custom_aromas') = 'array' THEN d.questionnaire -> 'custom_aromas'
          END,
          'aime', CASE
            WHEN jsonb_typeof(d.questionnaire -> 'aime') = 'array' THEN d.questionnaire -> 'aime'
            WHEN jsonb_typeof(d.questionnaire -> 'liked_most') = 'array' THEN d.questionnaire -> 'liked_most'
          END,
          'aime_pas', CASE
            WHEN jsonb_typeof(d.questionnaire -> 'aime_pas') = 'array' THEN d.questionnaire -> 'aime_pas'
            WHEN jsonb_typeof(d.questionnaire -> 'disliked_most') = 'array' THEN d.questionnaire -> 'disliked_most'
          END,
          'racheter', nullif(coalesce(d.questionnaire ->> 'racheter', d.questionnaire ->> 'would_buy_again', ''), ''),
          'accord_plat', nullif(coalesce(d.questionnaire ->> 'accord_plat', d.questionnaire ->> 'food_pairing_synergy', ''), ''),
          'moment', nullif(coalesce(d.questionnaire ->> 'moment', d.questionnaire ->> 'ideal_moment', ''), ''),
          'texture', nullif(coalesce(d.questionnaire ->> 'texture', d.questionnaire ->> 'mouthfeel_texture', ''), ''),
          'fruit', nullif(coalesce(d.questionnaire ->> 'fruit', d.questionnaire ->> 'fruit_profile', ''), '')
        ));
      ELSE
        v_signaux := NULL;
      END IF;

      SELECT coalesce(jsonb_agg(c ORDER BY c), '[]'::jsonb) INTO v_convives
        FROM (SELECT DISTINCT btrim(x) AS c
                FROM jsonb_array_elements_text(d.convives || to_jsonb(coalesce(v_auteur, 'Chatmelier'))) x
               WHERE btrim(x) <> '' AND btrim(x) <> coalesce(v_moi_nom, '')
                 AND lower(btrim(x)) NOT IN ('moi', 'me', 'yo', 'io')) t;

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
           SET rating          = coalesce(t.rating, d.note),
               rating_scale    = CASE WHEN t.rating IS NULL THEN 10 ELSE t.rating_scale END,
               fault           = coalesce(t.fault, d.defaut),
               food_paired     = coalesce(nullif(btrim(t.food_paired), ''), d.plat),
               location_name   = coalesce(nullif(btrim(t.location_name), ''), d.lieu),
               bottle_owner_name = coalesce(t.bottle_owner_name, d.proprietaire_nom),
               sensory_signals = coalesce(t.sensory_signals, CASE WHEN t.rating IS NULL THEN v_signaux ELSE NULL END),
               co_tasters      = (SELECT coalesce(jsonb_agg(DISTINCT c), '[]'::jsonb)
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
                                        consumed_at, co_tasters, bottle_owner_name, location_name, is_external, fault, sensory_signals)
        VALUES (v_log, v_vin, v_moi, d.note, 10, d.lieu, d.plat, nullif(d.vin ->> 'photo', ''), d.degustee_le, v_convives,
                d.proprietaire_nom, d.lieu, true, d.defaut, v_signaux);
      END IF;

      UPDATE public.degustations_proposees SET statut = 'acceptee', decidee_le = now(), tasting_log_id = v_log WHERE id = p_id;
      UPDATE public.user_notifications SET is_read = true
       WHERE user_id = v_moi AND type = 'degustation_a_accepter' AND data ->> 'degustation_id' = p_id::text;

      RETURN jsonb_build_object('tasting_log_id', v_log, 'wine_id', v_vin,
                                'questionnaire', CASE WHEN v_deja.id IS NOT NULL AND v_deja.rating IS NOT NULL THEN NULL ELSE d.questionnaire END,
                                'defaut', d.defaut, 'vin', d.vin, 'auteur', v_auteur, 'deja', v_deja.id IS NOT NULL);
    END;
    $body$;
  $fn$;

  REVOKE ALL ON FUNCTION public.accepter_degustation(UUID) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.accepter_degustation(UUID) TO authenticated;
END $$;
