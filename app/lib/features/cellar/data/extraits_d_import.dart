import 'dart:typed_data';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/utils/app_logger.dart';
import '../domain/extrait_de_liste.dart';
import '../domain/liste_de_cave.dart';
import '../domain/vin_importe.dart';

/// Garde un extrait des listes importées : une lecture ratée se rejoue sans redemander son fichier à la personne (25/12).
///
/// Il part avec le journal de diagnostic : lu par le seul éditeur, effacé avec le compte, et au bout de 180 jours.
/// `tool/feedback.sh --imports` les énumère, `--rejouer` en relit un avec le code du dépôt.
class ExtraitsDImport {
  ExtraitsDImport._();

  static const tag = 'EXTRAIT_IMPORT', _cle = 'extrait_d_import';

  /// Oui, sauf si la personne l'a refusé sur l'écran d'import.
  static Future<bool> accorde() async => (await SharedPreferences.getInstance()).getBool(_cle) ?? true;

  static Future<void> accorder(bool oui) async => (await SharedPreferences.getInstance()).setBool(_cle, oui);

  /// Le même fichier choisi deux fois de suite ne part qu'une fois.
  static (String, int)? _dernier;

  /// [lues] : ce que l'app a compris du fichier ; nul quand elle n'a pas su le lire.
  static Future<void> garder(Uint8List octets, String nom, {List<FeuilleComprise>? lues}) async {
    try {
      if (_dernier == (nom, octets.length) || !await accorde()) return;
      _dernier = (nom, octets.length);
      final feuilles = lues ?? const <FeuilleComprise>[];
      // « Cave · 1 », « Cave · 2 » : deux tableaux côte à côte sur la feuille « Cave ».
      String feuille(FeuilleComprise f) => f.nom.replaceFirst(RegExp(r' · \d+$'), '');
      final deVins = {for (final f in feuilles) if (f.vins.isNotEmpty && f.aPart != FeuilleAPart.pasDesVins) feuille(f)};
      final extrait = ExtraitDeListe.tirer(
        octets,
        nom: nom,
        aVoir: {
          for (final nom in {for (final f in feuilles) feuille(f)})
            nom: {
              for (final f in feuilles)
                if (feuille(f) == nom) ...[
                  for (final l in f.nonLues) l.ligne,
                  // Une couleur en doute est chose courante ; une quantité ou une année, non.
                  for (final v in f.vins)
                    if (v.ligne case final ligne? when v.doutes.any((d) => d != DouteDImport.couleur)) ligne,
                ],
            },
        },
        // Quand aucune n'a donné de vin, c'est peut-être la lecture qui est mauvaise : toutes comptent.
        aTaire: {if (deVins.isNotEmpty) for (final f in feuilles) if (!deVins.contains(feuille(f))) feuille(f)},
      );
      if (extrait == null) return;
      final court = nom.characters.takeLast(80).string;
      int total(int Function(FeuilleComprise f) de) => feuilles.fold(0, (s, f) => s + de(f));
      final bilan = lues == null
          ? 'illisible'
          : '${total((f) => f.feuille.lignes.length)} lignes, ${total((f) => f.vins.length)} vins, ${total((f) => f.nonLues.length)} sans vin';
      AppLogger.info(tag, '« $court » : $bilan ; ${extrait.lignes} lignes gardées',
          donnees: {'nom': court, 'octets': octets.length, 'lignes': extrait.lignes, 'extrait': extrait.texte});
      await AppLogger.flushToServer();
    } catch (e) {
      // Une aide pour nous, jamais une gêne pour la personne : son import continue.
      AppLogger.warning('EXCEL_IMPORT', 'Aucun extrait gardé', e);
    }
  }
}
