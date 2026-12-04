/// Le contexte envoyé au sommelier du chat, compacté (1.20.0, gardé par Flavien le 03/12).
///
/// Avant, toutes les sections étaient mises bout à bout puis coupées net à 12 000 caractères : une grande
/// cave, beaucoup d'amis ou de longues notes faisaient tomber en entier ce qui venait après — souvent les
/// dernières dégustations, ce qui dit le mieux les goûts. Désormais chaque section a son budget, coupé à la
/// fin d'une ligne et marqué « … », et toutes arrivent, dans l'ordre d'importance. Ce qu'une section ne
/// dépense pas profite aux suivantes.
class ContexteDuSommelier {
  ContexteDuSommelier._();

  /// Le plafond total, celui d'avant : la fonction `chat` y est réglée.
  static const plafond = 12000;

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
}
