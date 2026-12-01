-- La publicité s'arrête, sur toutes les versions installées (décision de Flavien, 01/12/2026).
--
-- Les pages légales de la 1.16.0 disent qu'il n'y en a pas ; la 1.15.0 (Android) montrait encore deux vidéos.
-- `politique_pub` (077) : `videos` coupe les vidéos, `annonce_tous_les` à 0 coupe l'annonce du journal. Le reste
-- du réglage (ce qui est offert chaque jour) ne bouge pas. Idempotente.
--
-- Le jour où elle revient : console de l'app → Réglages, ou une migration avec
-- '{"videos": true, "annonce_tous_les": 12}' — et `python3 tool/pub_ios.py activer` pour l'iPhone.

UPDATE public.app_config
   SET valeur = valeur || '{"videos": false, "annonce_tous_les": 0}'::jsonb, maj_le = now()
 WHERE cle = 'politique_pub'
   AND NOT (valeur @> '{"videos": false, "annonce_tous_les": 0}'::jsonb);
