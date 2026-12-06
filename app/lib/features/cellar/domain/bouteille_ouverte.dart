import '../../../shared/utils/langue.dart';
import '../../../shared/utils/sans_accents.dart';
import 'bottle.dart';
import 'wine.dart';

/// État de fraîcheur d'une bouteille entamée (Cycle 3 · Pilotage proactif de la cave).
class EtatBouteilleOuverte {
  final Bottle bouteille;
  final int joursEcoules;
  final int dureeConseilleeJours;
  final int joursRestants;

  const EtatBouteilleOuverte({
    required this.bouteille,
    required this.joursEcoules,
    required this.dureeConseilleeJours,
    required this.joursRestants,
  });

  bool get estExpiree => joursRestants < 0;
  bool get estUrgente => joursRestants <= 1;

  /// Pilule concise localisée : « Entamée · il y a 2 j · encore 3 j » ou « À finir aujourd'hui ».
  String get libelleCourt {
    final depuis = joursEcoules <= 0
        ? tr('aujourd\'hui', 'today')
        : tr('il y a {j} j', '{j}d ago', {'j': joursEcoules});
    if (estExpiree) {
      return tr('Entamée · {depuis} · à vérifier', 'Opened · {depuis} · check freshness', {'depuis': depuis});
    }
    if (joursRestants == 0) {
      return tr('Entamée · à finir aujourd\'hui', 'Opened · finish today');
    }
    return tr(
      'Entamée · {depuis} · encore {r} j',
      'Opened · {depuis} · {r}d left',
      {'depuis': depuis, 'r': joursRestants},
    );
  }
}

/// Règles œnologiques de conservation après ouverture selon le style du vin et le mode
/// de préservation (`cork`, `vacuvin`, `coravin`).
class BouteilleOuverte {
  BouteilleOuverte._();

  static const modeBouchon = 'cork';
  static const modeVacuVin = 'vacuvin';
  static const modeCoravin = 'coravin';

  static String libelleMode(String? mode) => switch (mode) {
        modeVacuVin => tr('Pompe à vide (Vacu Vin)', 'Vacuum pump (Vacu Vin)'),
        modeCoravin => 'Coravin',
        _ => tr('Rebouchée (au frais)', 'Recorked (chilled)'),
      };

  static bool estEffervescent(Wine? wine) {
    final type = sansAccents(wine?.type ?? '').trim();
    return type.contains('sparkl') ||
        type.contains('champ') ||
        type.contains('bull') ||
        type.contains('efferv');
  }

  /// Durée conseillée en jours après ouverture :
  /// - Effervescents : 2 j (le vide ou le Coravin ne préservent pas les bulles).
  /// - Coravin sur vin tranquille : 30 j.
  /// - Mutés / liquoreux : 14 j (16 j sous vide).
  /// - Blanc / rosé / rouge léger (Pinot, Gamay, Beaujolais) : 3 j (5 j sous vide).
  /// - Rouge structuré : 5 j (7 j sous vide).
  static int dureeConseilleeJours(Wine? wine, {String? preservationMode}) {
    final type = sansAccents(wine?.type ?? '').trim();
    if (estEffervescent(wine)) return 2;

    if (preservationMode == modeCoravin) return 30;

    final estMuteOuDoux = (wine?.isFortified ?? false) ||
        type.contains('fortif') ||
        type.contains('mute') ||
        type.contains('sweet') ||
        type.contains('dessert') ||
        type.contains('liquoreux') ||
        type.contains('moelleux');
    final bonusVide = preservationMode == modeVacuVin ? 2 : 0;
    if (estMuteOuDoux) return 14 + bonusVide;

    final estRouge = type == 'red' || type.contains('rouge');
    if (estRouge) {
      final cepages = sansAccents((wine?.grapes ?? const []).map((g) => g.name).join(' '));
      final region = sansAccents('${wine?.region ?? ''} ${wine?.appellation ?? ''}');
      final estLeger = cepages.contains('pinot noir') ||
          cepages.contains('gamay') ||
          cepages.contains('poulsard') ||
          cepages.contains('trousseau') ||
          region.contains('beaujolais') ||
          region.contains('sancerre') ||
          region.contains('jura');
      return (estLeger ? 3 : 5) + bonusVide;
    }

    // Blancs, rosés, orange.
    return 3 + bonusVide;
  }

  /// Calcule l'état d'une bouteille entamée, ou `null` si elle n'est pas entamée.
  static EtatBouteilleOuverte? evaluer(Bottle bottle, {DateTime? maintenant}) {
    if (!bottle.estEntamee || bottle.openedAt == null) return null;
    final ref = maintenant ?? DateTime.now();
    final ecoules = ref.difference(bottle.openedAt!).inDays;
    final joursEcoules = ecoules < 0 ? 0 : ecoules;
    final duree = dureeConseilleeJours(bottle.wine, preservationMode: bottle.preservationMode);
    return EtatBouteilleOuverte(
      bouteille: bottle,
      joursEcoules: joursEcoules,
      dureeConseilleeJours: duree,
      joursRestants: duree - joursEcoules,
    );
  }

  /// Toutes les bouteilles entamées de la cave, triées de la plus urgente à la moins urgente.
  static List<EtatBouteilleOuverte> listerEntamees(List<Bottle> bouteilles, {DateTime? maintenant}) {
    final out = <EtatBouteilleOuverte>[
      for (final b in bouteilles)
        if (evaluer(b, maintenant: maintenant) case final e?) e,
    ]..sort((a, b) => a.joursRestants.compareTo(b.joursRestants));
    return out;
  }
}
