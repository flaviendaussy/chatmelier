-- Le journal de diagnostic ne garde ni position, ni nom de lieu privé (25/12/2026).
--
-- Jusqu'à la 1.32.1, l'app y écrivait la position exacte et le nom d'un lieu personnel quand on le mémorisait
-- (« Chez mes parents »), et le nom de la cave reconnue. La page de confidentialité dit pourtant la localisation
-- « pas conservée ». L'app ne l'écrit plus ; ce déclencheur l'ôte aussi de ce que les versions d'avant envoient encore,
-- et nettoie ce qui est déjà là. Les lignes restent, avec leur date, leur version et leur compte : seul le texte change.
-- Idempotente.

CREATE OR REPLACE FUNCTION public.journal_sans_lieu()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.message := CASE
    WHEN NEW.message LIKE 'Created new custom place %' THEN 'Lieu personnel mémorisé'
    WHEN NEW.message LIKE 'Updated custom place %' THEN 'Lieu personnel revu'
    WHEN NEW.message LIKE 'Matched cellar % by Wi-Fi SSID%' THEN 'Cave reconnue par le Wi-Fi'
    WHEN NEW.message LIKE 'Matched cellar % by GPS%' THEN 'Cave reconnue par la position'
    ELSE NEW.message
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.journal_sans_lieu() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS journal_sans_lieu ON public.app_diagnostic_logs;
CREATE TRIGGER journal_sans_lieu
  BEFORE INSERT OR UPDATE OF message ON public.app_diagnostic_logs
  FOR EACH ROW WHEN (NEW.tag IN ('NEARBY_PLACES', 'LOCATION'))
  EXECUTE FUNCTION public.journal_sans_lieu();

-- Ce qui est déjà écrit repasse par le même déclencheur.
UPDATE public.app_diagnostic_logs SET message = message
 WHERE tag IN ('NEARBY_PLACES', 'LOCATION')
   AND (message LIKE 'Created new custom place %' OR message LIKE 'Updated custom place %' OR message LIKE 'Matched cellar %');
