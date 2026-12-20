/// Calendrier des grandes fêtes débloquant les badges « Fêtes & Saisons » lors d'une dégustation.
/// 100 % Dart pur : fonctionne sur toutes les années passées et futures (rétroactif sur le journal).
class FetesCalendrier {
  FetesCalendrier._();

  static const String noel = 'fete_noel';
  static const String nouvelAn = 'fete_nouvel_an';
  static const String saintValentin = 'fete_saint_valentin';
  static const String paques = 'fete_paques';
  static const String halloween = 'fete_halloween';
  static const String beaujolais = 'fete_beaujolais';

  /// Calcule le dimanche de Pâques (calendrier grégorien — algorithme de Meeus/Jones/Butcher).
  static DateTime dimancheDePaques(int annee) {
    final a = annee % 19;
    final b = annee ~/ 100;
    final c = annee % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final mois = (h + l - 7 * m + 114) ~/ 31;
    final jour = ((h + l - 7 * m + 114) % 31) + 1;
    return DateTime(annee, mois, jour);
  }

  /// Calcule le 3ᵉ jeudi de novembre (jour du Beaujolais Nouveau).
  static DateTime jeudiBeaujolaisNouveau(int annee) {
    final premierNov = DateTime(annee, 11, 1);
    final decalageJeudi = (DateTime.thursday - premierNov.weekday + 7) % 7;
    final premierJeudi = 1 + decalageJeudi;
    return DateTime(annee, 11, premierJeudi + 14);
  }

  static bool _memeJour(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  /// Retourne les identifiants de familles de badges festifs déclenchés par la date [date].
  ///
  /// Note : `fete_beaujolais` n'est pas déclenché par la date seule — il exige une
  /// dégustation d'un vin explicitement identifié comme Beaujolais Nouveau ([estBeaujolaisNouveau]).
  static Set<String> famillesPourDate(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    final resultat = <String>{};

    // Noël : réveillon (24), jour de Noël (25) et lendemain (26 décembre).
    if (d.month == 12 && (d.day >= 24 && d.day <= 26)) {
      resultat.add(noel);
    }

    // Saint-Sylvestre & Nouvel An : 31 décembre et 1er janvier.
    if ((d.month == 12 && d.day == 31) || (d.month == 1 && d.day == 1)) {
      resultat.add(nouvelAn);
    }

    // Saint-Valentin : 14 février.
    if (d.month == 2 && d.day == 14) {
      resultat.add(saintValentin);
    }

    // Pâques : dimanche et lundi de Pâques.
    final dimPaques = dimancheDePaques(d.year);
    final lunPaques = dimPaques.add(const Duration(days: 1));
    if (_memeJour(d, dimPaques) || _memeJour(d, lunPaques)) {
      resultat.add(paques);
    }

    // Halloween : 31 octobre.
    if (d.month == 10 && d.day == 31) {
      resultat.add(halloween);
    }

    return resultat;
  }

  /// Indique si le vin dégusté est bien un **Beaujolais Nouveau** (ou Beaujolais-Villages
  /// Nouveau / Beaujolais Primeur). Un autre vin — même bu le 3ᵉ jeudi de novembre, ou un
  /// cru du Beaujolais classique (Morgon, Fleurie, Brouilly…) — renvoie `false`.
  static bool estBeaujolaisNouveau({
    String? nom,
    String? producteur,
    String? appellation,
    String? region,
    String? cuvee,
    String? classification,
  }) {
    final texte = [nom, producteur, appellation, region, cuvee, classification]
        .whereType<String>()
        .join(' ')
        .toLowerCase()
        .replaceAll('é', 'e')
        .replaceAll('è', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('-', ' ')
        .replaceAll("'", ' ');
    if (!texte.contains('beaujolais')) return false;
    return RegExp(r'\b(nouveau|nouveaux|primeur|primeurs)\b').hasMatch(texte);
  }
}
