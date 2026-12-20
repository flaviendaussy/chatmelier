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

  /// Retourne les identifiants de familles de badges festifs correspondant à [date].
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

    // Beaujolais Nouveau : 3ᵉ jeudi de novembre (+ vendredi et samedi de fête).
    final beauj = jeudiBeaujolaisNouveau(d.year);
    final diffBeauj = d.difference(beauj).inDays;
    if (diffBeauj >= 0 && diffBeauj <= 2) {
      resultat.add(beaujolais);
    }

    return resultat;
  }
}
