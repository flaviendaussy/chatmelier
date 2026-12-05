import 'wine.dart';
import 'wine_service_advisor.dart';
import '../../scan/domain/scan_result.dart';

/// Les années d'apogée à enregistrer depuis la feuille de modification (05/12), en fonction pure.
///
/// - un spiritueux, une liqueur, un muté oxydatif, ou un vin devenu sans millésime sans années écrites :
///   aucune année (rien de figé) ;
/// - les années que la personne a touchées et qui tiennent (rien avant la vendange, une fin après le début)
///   deviennent les siennes, champ par champ — une saisie partielle valide reste la sienne ;
/// - ce qui manque se recalcule sur toute l'identité du vin, et ce calcul n'est jamais marqué « saisi » :
///   les anciennes années saisies qui ne valent plus sont retirées des champs protégés.
class ApogeeSaisie {
  final int? drinkStart;
  final int? peakStart;
  final int? peakEnd;
  final int? drinkEnd;

  /// Les champs protégés après l'enregistrement.
  final Set<String> overrides;

  /// Une partie des années vient du calcul.
  final bool calculee;

  /// Le vin n'a pas d'apogée à avoir.
  final bool sansFenetre;

  const ApogeeSaisie({
    required this.drinkStart,
    required this.peakStart,
    required this.peakEnd,
    required this.drinkEnd,
    required this.overrides,
    required this.calculee,
    required this.sansFenetre,
  });

  /// [avant] : le vin tel qu'ouvert ; [apres] : son identité telle que la feuille la renvoie (type, millésime,
  /// origine…) ; [textes] : ce qu'il y a dans les quatre champs, par clé de colonne.
  static ApogeeSaisie calculer({required Wine avant, required Wine apres, required Map<String, String> textes}) {
    String initiale(int? v) => v == null ? '' : '$v';
    final valeursAvant = {
      'ideal_drinking_start': avant.drinkStart,
      'peak_drinking_start': avant.peakStart,
      'peak_drinking_end': avant.peakEnd,
      'ideal_drinking_end': avant.drinkEnd,
    };
    final touchees = {
      for (final c in Apogee.champs)
        if ((textes[c] ?? '').trim() != initiale(valeursAvant[c])) c,
    };
    int? lu(String c) => int.tryParse((textes[c] ?? '').trim());
    int? drinkStart = lu('ideal_drinking_start');
    int? peakStart = lu('peak_drinking_start');
    int? peakEnd = lu('peak_drinking_end');
    int? drinkEnd = lu('ideal_drinking_end');
    final vintage = apres.vintage;
    final sansFenetre = apres.sansFenetreDeGarde;
    final valides = <String>{};
    var calculee = false;

    if (sansFenetre || (vintage == null && touchees.isEmpty)) {
      drinkStart = peakStart = peakEnd = drinkEnd = null;
    } else if (vintage != null) {
      if (drinkStart != null && drinkStart < vintage) drinkStart = null;
      if (drinkEnd != null && (drinkEnd < vintage || (drinkStart != null && drinkEnd < drinkStart))) drinkEnd = null;
      if (peakStart != null && peakStart < vintage) peakStart = null;
      if (peakEnd != null && peakEnd < vintage) peakEnd = null;
      for (final (champ, valeur) in [
        ('ideal_drinking_start', drinkStart),
        ('peak_drinking_start', peakStart),
        ('peak_drinking_end', peakEnd),
        ('ideal_drinking_end', drinkEnd),
      ]) {
        if (touchees.contains(champ) && valeur != null) valides.add(champ);
      }
      if (drinkStart == null || drinkEnd == null) {
        final f = WineOenologyAdvisor.computeDrinkingWindow(
          wineType: apres.type,
          vintage: vintage,
          country: apres.country,
          region: apres.region,
          subRegion: apres.subRegion,
          appellation: apres.appellation,
          classification: apres.classification,
          wineName: apres.name,
          producer: apres.producer,
          cuveeParcel: apres.cuveeParcel,
          grapes: [for (final g in apres.grapes) g.name],
          elevageType: apres.elevageType,
        );
        drinkStart ??= f.drinkStart;
        peakStart ??= f.peakStart;
        peakEnd ??= f.peakEnd;
        drinkEnd ??= f.drinkEnd;
        calculee = true;
      }
    } else {
      // Sans millésime, des années écrites : seulement elles, telles quelles.
      valides.addAll([for (final c in touchees) if (lu(c) != null) c]);
    }

    final overrides = {...avant.userOverrides};
    if (calculee || sansFenetre || (vintage == null && touchees.isEmpty)) {
      overrides.removeAll(Apogee.champs.where((c) => !valides.contains(c)));
    }
    overrides.addAll(valides);
    return ApogeeSaisie(
      drinkStart: drinkStart,
      peakStart: peakStart,
      peakEnd: peakEnd,
      drinkEnd: drinkEnd,
      overrides: overrides,
      calculee: calculee,
      sansFenetre: sansFenetre,
    );
  }
}

/// La fenêtre à enregistrer après un scan (05/12), en fonction pure : celle du scan si elle décrit CE
/// millésime et tient, avec sa vraie source ; sinon l'estimation locale ; jamais rien pour un spiritueux ou
/// un muté oxydatif. [millesimeSaisi] : le millésime a été écrit ou changé après le scan — le serveur
/// reprendra l'apogée avec lui.
class ApogeeDuScan {
  final Map<String, int>? fenetre;
  final Map<String, dynamic>? apogee;
  final bool millesimeSaisi;
  final bool sansFenetre;

  const ApogeeDuScan({required this.fenetre, required this.apogee, required this.millesimeSaisi, required this.sansFenetre});

  /// [vin] : l'identité telle qu'enregistrée (nom, type, millésime, origine, cuvée, cépages, élevage).
  static ApogeeDuScan calculer({required ScanResult? scan, required Wine vin}) {
    final vintage = vin.vintage;
    final sansFenetre = vin.sansFenetreDeGarde;
    Map<String, int>? fenetre;
    Map<String, dynamic>? apogee;
    if (scan != null && scan.vintage == vintage && !sansFenetre) {
      final lu = scan.toJson();
      fenetre = Apogee.fenetreValidee(lu,
          vintage: vintage, type: vin.type, appellation: vin.appellation, classification: scan.classification, elevageType: scan.elevageType);
      if (fenetre != null || (vintage == null && scan.gardeNmAns != null)) {
        final source = SourceApogee.depuis(scan.apogeeSource) ?? (scan.isVerifiedOnline ? SourceApogee.sourcesWeb : SourceApogee.iaSommelier);
        apogee = Apogee.metadonnees(lu, source: source == SourceApogee.utilisateur ? SourceApogee.iaSommelier : source);
      }
    }
    final millesimeSaisi = scan != null && vintage != null && scan.vintage != vintage && !sansFenetre;
    if (fenetre == null && vintage != null && !sansFenetre) {
      final f = WineOenologyAdvisor.computeDrinkingWindow(
        wineType: vin.type,
        vintage: vintage,
        country: vin.country,
        region: vin.region,
        subRegion: vin.subRegion,
        appellation: vin.appellation,
        classification: vin.classification,
        wineName: vin.name,
        producer: vin.producer,
        cuveeParcel: vin.cuveeParcel,
        grapes: [for (final g in vin.grapes) g.name],
        elevageType: vin.elevageType,
      );
      fenetre = {
        'ideal_drinking_start': f.drinkStart,
        'ideal_drinking_end': f.drinkEnd,
        'peak_drinking_start': f.peakStart,
        'peak_drinking_end': f.peakEnd,
      };
      apogee = Apogee.metadonnees(const {'apogee_confidence': 'faible'}, source: SourceApogee.estimationStyle);
    }
    return ApogeeDuScan(fenetre: fenetre, apogee: apogee, millesimeSaisi: millesimeSaisi, sansFenetre: sansFenetre);
  }
}
