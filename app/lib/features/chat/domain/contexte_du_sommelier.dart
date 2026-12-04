import '../../../shared/utils/sans_accents.dart';
import '../../friends/domain/friend.dart';

/// Le contexte envoyé au sommelier du chat, compacté (1.20.0, gardé par Flavien le 03/12).
///
/// Avant, toutes les sections étaient mises bout à bout puis coupées net à 12 000 caractères : une grande
/// cave, beaucoup d'amis ou de longues notes faisaient tomber en entier ce qui venait après — souvent les
/// dernières dégustations, ce qui dit le mieux les goûts. Désormais chaque section a son budget, coupé à la
/// fin d'une ligne et marqué « … », et toutes arrivent, dans l'ordre d'importance. Ce qu'une section ne
/// dépense pas profite aux suivantes, sans dépasser le plafond.
///
/// 04/12 : le plafond descend à 7 000 caractères (environ 40 % de jetons d'entrée en moins), et les amis
/// n'arrivent que lorsque la question les concerne ([selectionnerAmis]).
class ContexteDuSommelier {
  ContexteDuSommelier._();

  /// Le plafond total (04/12 ; 12 000 avant). La fonction `chat` accepte jusqu'à 12 000 : rien à y changer.
  static const plafond = 7000;

  /// La marque d'une section raccourcie.
  static const coupe = '…';

  /// [sections] : (texte, budget) dans l'ordre d'importance. Les sections vides disparaissent.
  static String compacter(List<(String, int)> sections, {int total = plafond}) {
    final pleines = [for (final s in sections) if (s.$1.trim().isNotEmpty) (s.$1.trim(), s.$2)];
    if (pleines.isEmpty) return '';
    final disponible = total - 2 * (pleines.length - 1);
    // 1. Chacune, jusqu'à son budget.
    final parts = [for (final (texte, budget) in pleines) texte.length < budget ? texte.length : budget];
    // 2. Ce qui reste va, dans l'ordre d'importance, à celles qu'il a fallu raccourcir.
    var reste = disponible - parts.fold<int>(0, (n, p) => n + p);
    for (var i = 0; i < pleines.length && reste > 0; i++) {
      final manque = pleines[i].$1.length - parts[i];
      if (manque <= 0) continue;
      final ajout = manque < reste ? manque : reste;
      parts[i] += ajout;
      reste -= ajout;
    }
    // 3. Au-delà du plafond (des budgets trop généreux), les dernières cèdent d'abord.
    var exces = parts.fold<int>(0, (n, p) => n + p) - disponible;
    for (var i = pleines.length - 1; i >= 0 && exces > 0; i--) {
      final retrait = parts[i] < exces ? parts[i] : exces;
      parts[i] -= retrait;
      exces -= retrait;
    }
    return [
      for (var i = 0; i < pleines.length; i++)
        if (couper(pleines[i].$1, parts[i]) case final garde when garde.isNotEmpty) garde,
    ].join('\n\n');
  }

  /// [texte] tenu en [budget] caractères, coupé à la fin d'une ligne (sinon d'un mot), marqué « … ».
  static String couper(String texte, int budget) {
    if (texte.length <= budget) return texte;
    if (budget <= coupe.length + 1) return '';
    final limite = budget - coupe.length - 1;
    var fin = texte.lastIndexOf('\n', limite);
    if (fin < limite ~/ 2) fin = texte.lastIndexOf(' ', limite);
    if (fin <= 0) fin = limite;
    return '${texte.substring(0, fin).trimRight()}\n$coupe';
  }

  /// Une note de dégustation tenue en une ligne courte.
  static String noteCourte(String? note, {int longueur = 140}) {
    final n = (note ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return n.length <= longueur ? n : '${n.substring(0, longueur).trimRight()}…';
  }

  /// Les mots d'une question qui se pose à plusieurs : un repas, des invités, un cadeau (français, anglais,
  /// espagnol, italien ; sans accents).
  static final _social = RegExp(
    r'\b(amis?|amies?|copains?|copines?|proches?|invite(e|es|s)?|inviter|convives?|diner|diners|repas|soiree|soirees|table|'
    r'cadeaux?|offrir|ensemble|'
    r'friends?|guests?|dinner|dinners|party|parties|gifts?|group|groups|together|'
    r'amig[oa]s?|invitad[oa]s?|cena|cenas|fiesta|regalos?|juntos|'
    r'amic[aoi]|amiche|ospit[ei]|festa|insieme)\b',
  );

  /// Les amis dont le sommelier a besoin pour [message] (04/12) : ceux qu'il nomme (prénom, nom affiché ou
  /// pseudo, sans égard aux majuscules ni aux accents) ; sinon tous, si la question se pose à plusieurs ;
  /// sinon aucun — « Que boire avec un saumon ? » n'a que faire des fiches des amis.
  ///
  /// Un ami qui porte le nom d'un vin (Margaux) arrive aussi quand on parle du vin : quelques lignes de trop,
  /// jamais une de moins.
  static List<Friend> selectionnerAmis(String message, List<Friend> amis) {
    if (amis.isEmpty) return const [];
    final m = sansAccents(message);
    bool cite(String nom) {
      final n = sansAccents(nom).replaceAll('@', '').trim();
      // « Ami », le nom par défaut d'un profil sans nom, ne nomme personne : c'est le mot de tous.
      if (n.length < 2 || _social.hasMatch(n)) return false;
      return RegExp('(?<![a-z0-9])${RegExp.escape(n)}(?![a-z0-9])').hasMatch(m);
    }

    final nommes = [
      for (final a in amis)
        if (cite(a.displayName) || cite(a.displayName.trim().split(RegExp(r'\s+')).first) || cite(a.username)) a,
    ];
    if (nommes.isNotEmpty) return nommes;
    return _social.hasMatch(m) ? amis : const [];
  }
}
