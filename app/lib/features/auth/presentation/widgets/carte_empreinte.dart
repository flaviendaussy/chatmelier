import 'package:flutter/material.dart';

import '../../../../shared/utils/langue.dart';
import '../../domain/carte_des_gouts.dart';
import '../../domain/empreinte_de_palais.dart';
import '../../domain/palais.dart';
import '../../domain/taste_profile.dart';
import 'courbes_de_gout.dart';

/// L'empreinte de palais, mise en carte pour être partagée (P5) : le palais d'une famille,
/// celle que la personne connaît le mieux sauf choix contraire (V2.6).
///
/// Format 4:5 (360 × 450, exporté ×3 en 1080 × 1350) : celui qu'Instagram et les
/// messageries affichent sans rogner. Fond sombre dans les deux thèmes de l'app : l'image
/// quitte l'app, elle doit se lire pareil partout.
class CarteEmpreinte extends StatelessWidget {
  static const Size taille = Size(360, 450);

  static const Color _or = Color(0xFFD4AF37);
  static const Color _fond = Color(0xFF1B1622);
  static const Color _fondBas = Color(0xFF2B1621);

  final String? nom;
  final TasteProfile profil;
  final String? famille;

  /// Sa carte des goûts pour la famille montrée (son propre palais) : ses vins dessinent ses courbes.
  final Map<String, AxeDeLaCarte>? carte;

  const CarteEmpreinte({super.key, required this.profil, this.nom, this.famille, this.carte});

  @override
  Widget build(BuildContext context) {
    final empreinte = EmpreinteDePalais.lire(profil, famille: famille);
    final titre = (nom != null && nom!.trim().isNotEmpty) ? nom!.trim() : tr('Mon palais', 'My palate');
    final aDecouvrir = empreinte.phraseADecouvrir;
    final jeu = JeuDeCourbes.duProfil(profil, empreinte.famille, nom: titre, couleur: CouleursDesConvives.moi, carte: carte);

    return Theme(
      data: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      child: SizedBox.fromSize(
        size: taille,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_fond, _fondBas],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${tr('EMPREINTE DE PALAIS', 'PALATE FINGERPRINT')} · ${FamillesDeVins.nomCourt(empreinte.famille).toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _or, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 2.2),
                      ),
                    ),
                    Image.asset('assets/images/logo_transparent_128.png', width: 26, height: 26),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  titre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w800, height: 1.1),
                ),
                const SizedBox(height: 10),
                // Les courbes prennent la place que les textes laissent : une phrase plus longue (l'anglais, une
                // grande police) les aplatit au lieu de faire déborder la carte.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, c) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        maxHeight: double.infinity,
                        child: CourbesDeGout(
                          jeux: [jeu],
                          colonnes: 2,
                          anime: false,
                          // Trois rangées, dix points entre deux ; un nom et ses bouts en prennent trente-cinq.
                          hauteur: ((c.maxHeight - 20) / 3 - 35).clamp(14.0, 48.0),
                          complement: Text(
                            tr('Plus c\'est haut, plus j\'aime.', 'The higher, the more I like it.'),
                            style: const TextStyle(color: Colors.white60, fontSize: 11.5, height: 1.3),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(height: 1, color: Colors.white12),
                const SizedBox(height: 10),
                Text(
                  empreinte.phraseAime,
                  style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
                if (aDecouvrir != null) ...[
                  const SizedBox(height: 3),
                  Text(aDecouvrir, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        // Une espace insécable avant « % » : « 28 » et « % » ne se séparent pas
                        // d'une ligne à l'autre.
                        empreinte.phraseBase.replaceAll(' %', '\u00a0%'),
                        maxLines: 2,
                        style: const TextStyle(color: Colors.white54, fontSize: 10.5, height: 1.25),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'chatmelier.github.io',
                      style: TextStyle(color: _or, fontSize: 10.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
