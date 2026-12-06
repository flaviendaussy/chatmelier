-- 06/12 (P0) : une fenêtre d'apogée vérifiée (sources_web) ou donnée par le sommelier (ia_sommelier) ne se réécrit
-- plus en douce depuis l'app. À 10 h 38 UTC, un iPhone en 1.15.0+88 a relancé l'ancien rattrapage local
-- (APOGEE_BACKFILL) et réécrit 11 vins recalculés la nuit (Pur Ju 2024 : 2025–2028 → 2027–2042), en laissant leur
-- source « ia_sommelier ».
--
-- Pour une requête de l'app (current_user = authenticated) sur un vin dont la source est sources_web ou
-- ia_sommelier, quand l'une des quatre années change :
--   * une apogée saisie par la personne (le champ dans user_overrides, colonne ou external_links) passe ;
--   * un changement des métadonnées de l'apogée dans la même écriture (source, date de calcul, note, confiance,
--     sources) passe : c'est une nouvelle vérification ;
--   * sinon, les quatre années restent celles d'avant, et la fenêtre proposée est mise de côté dans
--     external_links.apogee_en_attente : « Vérifier en ligne » (1.21) écrit la fenêtre PUIS ses métadonnées en
--     deux requêtes ; la seconde, dans les 10 minutes, applique la fenêtre mise de côté. L'ancien rattrapage n'écrit
--     jamais de métadonnées : sa fenêtre ne s'applique pas.
-- Le serveur (service_role, postgres : scripts, fonctions edge) n'est jamais concerné. Idempotente.

CREATE OR REPLACE FUNCTION public.wines_apogee_protegee()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE
  v_champs  text[] := ARRAY['ideal_drinking_start', 'ideal_drinking_end', 'peak_drinking_start', 'peak_drinking_end'];
  v_meta    text[] := ARRAY['apogee_source', 'apogee_calculee_le', 'apogee_note', 'apogee_confidence', 'apogee_sources'];
  v_fenetre boolean;
  v_meta_changee boolean;
  v_saisie  boolean;
  v_attente jsonb;
BEGIN
  IF current_user <> 'authenticated' THEN
    RETURN NEW;
  END IF;
  IF coalesce(OLD.external_links ->> 'apogee_source', '') NOT IN ('sources_web', 'ia_sommelier') THEN
    RETURN NEW;
  END IF;

  v_saisie := EXISTS (
    SELECT 1
      FROM jsonb_array_elements_text(
             CASE WHEN jsonb_typeof(to_jsonb(NEW.user_overrides)) = 'array' THEN to_jsonb(NEW.user_overrides) ELSE '[]'::jsonb END
             || CASE WHEN jsonb_typeof(NEW.external_links -> 'user_overrides') = 'array' THEN NEW.external_links -> 'user_overrides' ELSE '[]'::jsonb END
           ) AS o(champ)
     WHERE o.champ = ANY (v_champs));
  IF v_saisie THEN
    RETURN NEW;
  END IF;

  v_fenetre := (NEW.ideal_drinking_start, NEW.ideal_drinking_end, NEW.peak_drinking_start, NEW.peak_drinking_end)
               IS DISTINCT FROM (OLD.ideal_drinking_start, OLD.ideal_drinking_end, OLD.peak_drinking_start, OLD.peak_drinking_end);
  v_meta_changee := EXISTS (
    SELECT 1 FROM unnest(v_meta) AS m(cle)
     WHERE (NEW.external_links -> m.cle) IS DISTINCT FROM (OLD.external_links -> m.cle));

  IF v_fenetre AND NOT v_meta_changee THEN
    -- La fenêtre reste ; la proposée attend ses métadonnées.
    NEW.external_links := coalesce(NEW.external_links, '{}'::jsonb) || jsonb_build_object('apogee_en_attente', jsonb_build_object(
      'ideal_drinking_start', NEW.ideal_drinking_start, 'ideal_drinking_end', NEW.ideal_drinking_end,
      'peak_drinking_start', NEW.peak_drinking_start, 'peak_drinking_end', NEW.peak_drinking_end, 'le', now()));
    NEW.ideal_drinking_start := OLD.ideal_drinking_start;
    NEW.ideal_drinking_end   := OLD.ideal_drinking_end;
    NEW.peak_drinking_start  := OLD.peak_drinking_start;
    NEW.peak_drinking_end    := OLD.peak_drinking_end;
    RETURN NEW;
  END IF;

  v_attente := NEW.external_links -> 'apogee_en_attente';
  IF v_meta_changee AND NOT v_fenetre AND jsonb_typeof(v_attente) = 'object'
     AND (v_attente ->> 'le')::timestamptz > now() - interval '10 minutes' THEN
    NEW.ideal_drinking_start := (v_attente ->> 'ideal_drinking_start')::int;
    NEW.ideal_drinking_end   := (v_attente ->> 'ideal_drinking_end')::int;
    NEW.peak_drinking_start  := (v_attente ->> 'peak_drinking_start')::int;
    NEW.peak_drinking_end    := (v_attente ->> 'peak_drinking_end')::int;
  END IF;
  IF v_meta_changee AND NEW.external_links ? 'apogee_en_attente' THEN
    NEW.external_links := NEW.external_links - 'apogee_en_attente';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.wines_apogee_protegee() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS wines_apogee_protegee ON public.wines;
CREATE TRIGGER wines_apogee_protegee BEFORE UPDATE ON public.wines
  FOR EACH ROW EXECUTE FUNCTION public.wines_apogee_protegee();

-- Les 11 vins réécrits par l'ancien rattrapage (06/12, 10:38:47–10:38:50 UTC) : leur source ne dit plus vrai ; le
-- recalcul (`recalcul-apogees.yml`, seulement_sans_source) les reprend. Rejouée, la requête ne trouve plus rien
-- (updated_at a changé).
UPDATE public.wines
   SET external_links = external_links - 'apogee_source' - 'apogee_confidence' - 'apogee_note' - 'apogee_sources'
 WHERE updated_at >= '2026-12-06 10:38:47+00' AND updated_at <= '2026-12-06 10:38:50+00'
   AND external_links ->> 'apogee_source' IN ('sources_web', 'ia_sommelier');
