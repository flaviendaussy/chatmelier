-- Le journal de diagnostic, suite : ce que la passe d'avant (20261225180000) ne connaissait pas (25/12/2026).
--
-- En vérifiant la production après elle, il restait :
--   * des noms de lieux sous d'autres étiquettes : le lieu retenu pour une dégustation, le restaurant dont on dépose
--     la carte, le caviste et sa ville. La 1.32.1 les écrit encore, l'app corrigée non ;
--   * les questions posées au sommelier : à la cave jusqu'au 03/10, à une carte jusqu'à la 1.15. La page de
--     confidentialité dit le journal « sans le contenu de vos questions ».
-- Même déclencheur, étendu. Les lignes restent, avec leur date, leur version et leur compte : seul le texte change, et la
-- console compte toujours les réponses du sommelier de la carte (« menu-chat answered… »). Idempotente.

CREATE OR REPLACE FUNCTION public.journal_sans_lieu()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.message := CASE
    -- Les lieux
    WHEN NEW.message LIKE 'Created new custom place %' THEN 'Lieu personnel mémorisé'
    WHEN NEW.message LIKE 'Updated custom place %' THEN 'Lieu personnel revu'
    WHEN NEW.message LIKE 'Matched cellar % by Wi-Fi SSID%' THEN 'Cave reconnue par le Wi-Fi'
    WHEN NEW.message LIKE 'Matched cellar % by GPS%' THEN 'Cave reconnue par la position'
    WHEN NEW.message LIKE 'Remembered place: %' THEN 'Lieu retenu pour une dégustation'
    WHEN NEW.message LIKE 'Saved wine merchant: %' THEN 'Caviste enregistré'
    WHEN NEW.message LIKE 'Carte de « %' THEN regexp_replace(NEW.message, '^Carte de « .* » déposée', 'Carte d''un lieu déposée')
    WHEN NEW.message LIKE 'Dépôt de la carte de « %' THEN regexp_replace(NEW.message, '^Dépôt de la carte de « .* » impossible', 'Dépôt de la carte d''un lieu impossible')
    WHEN NEW.message LIKE 'Carte du lieu %' THEN regexp_replace(NEW.message, '^Carte du lieu .*? illisible', 'Carte d''un lieu illisible')
    -- Les questions au sommelier
    WHEN NEW.message LIKE 'User asked Chatmelier%' THEN 'Question au sommelier'
    WHEN NEW.message LIKE 'menu-chat answered%' THEN split_part(NEW.message, ' — Q : ', 1)
    ELSE NEW.message
  END;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.journal_sans_lieu() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS journal_sans_lieu ON public.app_diagnostic_logs;
CREATE TRIGGER journal_sans_lieu
  BEFORE INSERT OR UPDATE OF message ON public.app_diagnostic_logs
  FOR EACH ROW WHEN (NEW.tag IN ('NEARBY_PLACES', 'LOCATION', 'EXTERNAL_TASTING', 'MERCHANTS', 'CARTE_DU_LIEU', 'CHAT_AI', 'MENU_CHAT'))
  EXECUTE FUNCTION public.journal_sans_lieu();

-- Ce qui est déjà écrit repasse par le même déclencheur.
UPDATE public.app_diagnostic_logs SET message = message
 WHERE (tag = 'EXTERNAL_TASTING' AND message LIKE 'Remembered place: %')
    OR (tag = 'MERCHANTS' AND message LIKE 'Saved wine merchant: %')
    OR (tag = 'CARTE_DU_LIEU' AND (message LIKE 'Carte de « %' OR message LIKE 'Dépôt de la carte de « %' OR message LIKE 'Carte du lieu %'))
    OR (tag = 'CHAT_AI' AND message LIKE 'User asked Chatmelier%')
    OR (tag = 'MENU_CHAT' AND message LIKE 'menu-chat answered% — Q : %');
