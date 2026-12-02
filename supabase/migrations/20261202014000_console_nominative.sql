-- =============================================================================
-- La console nominative, rallumée (02/12/2026)
-- =============================================================================
-- Retour de Flavien le 02/12 : « je ne vois plus les noms ici !!! ». La 083 (§ 10) avait éteint
-- `admin_detail_nominatif` avec les autres ouvertures de la phase de test : la console montrait
-- « Personne a1b2c3 » au lieu des prénoms, et plus les conversations (même interrupteur, 044).
--
-- La phase de test continue : l'app n'est pas encore sortie publiquement (App Store en attente,
-- Play Store en piste interne). L'interrupteur se rallume, l'IA reste réservée aux sessions.
--
-- À la sortie publique, l'éteindre de nouveau : Console → Réglages → « Console nominative »
-- (admin_regler), ou une migration. Les conversations ne sont promises, dans la politique de
-- confidentialité, qu'à la mémoire du sommelier (A_FAIRE § 6).
-- =============================================================================

INSERT INTO public.app_config (cle, valeur) VALUES ('admin_detail_nominatif', 'true'::jsonb)
ON CONFLICT (cle) DO UPDATE SET valeur = EXCLUDED.valeur, maj_le = now()
 WHERE public.app_config.valeur IS DISTINCT FROM EXCLUDED.valeur;
