import 'package:flutter/material.dart';

import 'menu_wine.dart';
import 'table_matchmaker.dart';
import '../../../shared/utils/langue.dart';

/// Une question par axe du goût (rouge ou pas, tannique ou pas, frais ou pas…), pour choisir à plusieurs.
///
/// Retour du 07/12 : « avant, ça demandait rouge ou blanc, tannique ou pas, frais ou pas… je le veux aussi
/// pour le choix à plusieurs ». Les questions sont celles du matchmaker seul (mêmes textes), mais rien n'est
/// écarté : chaque réponse rapproche ou éloigne chaque vin, et devient l'avis de la personne sur ce vin.
class QuestionDAxe {
  final String id;
  final Phrase titre;
  final Phrase sousTitre;
  final IconData icone;
  final Color couleur;

  /// Le vin a-t-il ce trait ?
  final bool Function(MenuWine) aLeTrait;

  /// La question parle-t-elle de ce vin ? Les tanins ne disent rien d'un blanc, le beurré rien d'un rouge.
  final bool Function(MenuWine) concerne;

  const QuestionDAxe({
    required this.id,
    required this.titre,
    required this.sousTitre,
    required this.icone,
    required this.couleur,
    required this.aLeTrait,
    this.concerne = _tous,
  });

  static bool _tous(MenuWine _) => true;

  /// Parmi ces vins, ceux qu'elle concerne se partagent-ils des deux côtés ?
  bool separe(Iterable<MenuWine> vins) {
    final c = vins.where(concerne);
    return c.any(aLeTrait) && c.any((w) => !aLeTrait(w));
  }

  /// L'écart entre les deux côtés : plus il est petit, plus la réponse apprend.
  int desequilibre(Iterable<MenuWine> vins) {
    final c = vins.where(concerne).toList();
    final oui = c.where(aLeTrait).length;
    return (oui - (c.length - oui)).abs();
  }
}

enum ReponseDAxe { oui, non, peuImporte }

class QuestionsParAxe {
  /// Cinq questions au plus : au-delà, la table attend.
  static const nombreMax = 5;

  static bool _couleur(QuestionDAxe q) => q.id == 'color_red' || q.id == 'sparkling' || q.id == 'rose';

  static final catalogue = <QuestionDAxe>[
    QuestionDAxe(
      id: 'color_red',
      titre: const Phrase('Envie de vin Rouge ce soir ?', 'Craving Red wine tonight?'),
      sousTitre: const Phrase('Pour accompagner viandes, charcuteries ou plats généreux.',
          'To pair with meats, charcuterie, or hearty dishes.'),
      icone: Icons.wine_bar,
      couleur: const Color(0xFF8B1E3F),
      aLeTrait: (w) => w.isRed,
    ),
    QuestionDAxe(
      id: 'sparkling',
      titre: const Phrase('Plutôt Bulles festives / Champagne ?', 'In the mood for Bubbles / Champagne?'),
      sousTitre: const Phrase('Pour l\'apéritif, les célébrations ou la fraîcheur pétillante.',
          'For aperitifs, celebrations, or crisp effervescence.'),
      icone: Icons.celebration,
      couleur: const Color(0xFFD4AF37),
      aLeTrait: (w) => w.isSparkling,
    ),
    QuestionDAxe(
      id: 'rose',
      titre: const Phrase('Une envie de Rosé frais & convivial ?', 'Fancy a fresh & crisp Rosé?'),
      sousTitre: const Phrase('Idéal pour la détente, cuisine méditerranéenne ou grillades légères.',
          'Ideal for relaxing, Mediterranean cuisine, or light grills.'),
      icone: Icons.wb_sunny_outlined,
      couleur: const Color(0xFFE91E63),
      aLeTrait: (w) => w.isRose,
    ),
    QuestionDAxe(
      id: 'tannins',
      titre: const Phrase('Amateur de Tannins & Structure ?', 'Looking for Tannins & Structure?'),
      sousTitre: const Phrase('Vins charpentés, corsés, matière dense (ex: Bordeaux, Cahors, Syrah).',
          'Full-bodied, bold wines with firm structure (e.g. Bordeaux, Cahors, Syrah).'),
      icone: Icons.fitness_center,
      couleur: const Color(0xFF5D4037),
      aLeTrait: (w) => w.metrics.tannins >= 5.0 || w.aLeGout('tannique'),
      concerne: (w) => w.isRed,
    ),
    QuestionDAxe(
      id: 'minerality',
      titre: const Phrase('Recherche de Minéralité & Vivacité ?', 'Seeking Minerality & Crisp Vivacity?'),
      sousTitre: const Phrase('Vins tendus, ciselés, salins (ex: Chablis, Sancerre, Muscadet, Riesling sec).',
          'Taut, saline, chiseled wines (e.g. Chablis, Sancerre, Muscadet, dry Riesling).'),
      icone: Icons.landscape,
      couleur: const Color(0xFF00897B),
      aLeTrait: (w) => w.metrics.minerality >= 5.5 || w.aLeGout('minéral') || w.metrics.acidity >= 6.5,
    ),
    QuestionDAxe(
      id: 'butteriness',
      titre: const Phrase('Caractère Beurré, Brioché & Gourmand ?', 'Rich Butteriness & Brioche Notes?'),
      sousTitre: const Phrase('Vins opulents avec élevage soigné (ex: Meursault, grands Chardonnay, Viognier).',
          'Opulent wines with gentle oak aging (e.g. Meursault, fine Chardonnay, Viognier).'),
      icone: Icons.bakery_dining,
      couleur: const Color(0xFFF57F17),
      aLeTrait: (w) => w.metrics.butteriness >= 4.0 || w.aLeGout('beurré') || w.aLeGout('rond'),
      concerne: (w) => w.isWhite,
    ),
    QuestionDAxe(
      id: 'light_fruity',
      titre: const Phrase('Fruit Frais, Légèreté & Digestibilité ?', 'Fresh Fruit, Lightness & Easy Drinking?'),
      sousTitre: const Phrase('Vins gouleyants et aériens, faciles à boire (ex: Pinot Noir léger, Gamay, Loire).',
          'Glou-glou, delicate wines with buoyant fruit (e.g. light Pinot Noir, Gamay, Loire).'),
      icone: Icons.eco_outlined,
      couleur: const Color(0xFF43A047),
      aLeTrait: (w) => w.aLeGout('léger') || w.aLeGout('fruité') || w.metrics.body <= 5.0,
      concerne: (w) => !w.isSparkling,
    ),
    QuestionDAxe(
      id: 'oak',
      titre: const Phrase('Notes Boisées, Toastées & Vanillées ?', 'Oaked, Toasty & Vanilla Notes?'),
      sousTitre: const Phrase('Élevage en barrique de chêne apportant complexité et rondeur.',
          'Oak barrel aging delivering depth and spicy warmth.'),
      icone: Icons.forest,
      couleur: const Color(0xFF8D6E63),
      aLeTrait: (w) => w.metrics.oak >= 5.0 || w.aLeGout('boisé'),
    ),
  ];

  /// À quel point ce vin répond à ces réponses, de −1 (tout contre) à 1 (tout pour) ; nul si aucune
  /// réponse ne le concerne (« peu importe » ne compte pas).
  static double? accord(MenuWine vin, Map<String, ReponseDAxe> reponses) {
    var somme = 0;
    var n = 0;
    for (final q in catalogue) {
      final r = reponses[q.id];
      if (r == null || r == ReponseDAxe.peuImporte || !q.concerne(vin)) continue;
      n++;
      somme += (r == ReponseDAxe.oui) == q.aLeTrait(vin) ? 1 : -1;
    }
    return n == 0 ? null : somme / n;
  }

  /// Le nombre de réponses (hors « peu importe ») qui parlent de ce vin.
  static int _reponsesQuiLeConcernent(MenuWine vin, Map<String, ReponseDAxe> reponses) => catalogue
      .where((q) => reponses[q.id] != null && reponses[q.id] != ReponseDAxe.peuImporte && q.concerne(vin))
      .length;

  /// Les vins que les réponses n'ont pas éloignés : c'est sur eux que porte la question suivante.
  static List<MenuWine> vinsEnJeu(List<MenuWine> vins, Map<String, ReponseDAxe> reponses) {
    final restent = vins.where((w) => (accord(w, reponses) ?? 0) >= 0).toList();
    return restent.isEmpty ? vins : restent;
  }

  /// La prochaine question : la couleur d'abord, puis celle qui partage le mieux les vins encore en jeu.
  static QuestionDAxe? prochaine(List<MenuWine> vins, Map<String, ReponseDAxe> reponses) {
    if (reponses.length >= nombreMax) return null;
    final enJeu = vinsEnJeu(vins, reponses);
    final possibles = catalogue.where((q) => !reponses.containsKey(q.id) && q.separe(enJeu)).toList();
    if (possibles.isEmpty) return null;
    final couleurs = possibles.where(_couleur).toList();
    final parmi = couleurs.isNotEmpty && reponses.length < 2 ? couleurs : possibles;
    parmi.sort((a, b) => a.desequilibre(enJeu).compareTo(b.desequilibre(enJeu)));
    return parmi.first;
  }

  /// L'avis que valent ces réponses sur ce vin. « J'adore » demande deux réponses en sa faveur : une seule
  /// couleur dite ne fait pas adorer tous les vins de cette couleur.
  static AvisDeTable? avis(MenuWine vin, Map<String, ReponseDAxe> reponses) {
    final a = accord(vin, reponses);
    if (a == null) return null;
    if (a >= 0.6 && _reponsesQuiLeConcernent(vin, reponses) >= 2) return AvisDeTable.adore;
    if (a >= 0.2) return AvisDeTable.ok;
    if (a > -0.6) return AvisDeTable.plutotPas;
    return AvisDeTable.non;
  }

  /// Les avis sur chaque vin que les réponses concernent, par clé de vin.
  static Map<String, AvisDeTable> avisSurLesVins(List<MenuWine> vins, Map<String, ReponseDAxe> reponses) => {
        for (final w in vins)
          if (avis(w, reponses) case final a?) w.cacheKey: a,
      };
}
