import 'dart:math' as math;
import 'dart:typed_data';

/// Allure de déplacement mesurée en temps réel pendant un balayage continu (V2) ou en AR (V3).
enum VitesseBalayage {
  immobile,
  ideale,
  tropVite,
}

/// Résultat instantané d'une trame analysée à ~5 Hz par [DetecteurBalayageRayon].
class DecisionBalayage {
  /// Déplacement horizontal cumulé depuis la dernière section capturée (en fraction de largeur d'écran).
  final double deplacementCumule;

  /// Vitesse instantanée estimée (en fraction de largeur d'écran par seconde).
  final double vitesseInstantanee;

  /// Indice de netteté (gradient spatial moyen sur la grille 96×128).
  final double nettete;

  /// Allure classée pour le bandeau de guidage utilisateur.
  final VitesseBalayage vitesse;

  /// Vrai lorsqu'il est temps de capturer la section haute définition suivante (V2).
  final bool declencherCapture;

  /// Vrai lorsque le téléphone est stabilisé et net depuis ≥ 400 ms (brique prête pour V3 Loupe AR).
  final bool estStablePourAr;

  const DecisionBalayage({
    required this.deplacementCumule,
    required this.vitesseInstantanee,
    required this.nettete,
    required this.vitesse,
    required this.declencherCapture,
    required this.estStablePourAr,
  });
}

/// Moteur 100 % Dart pur (< 2 ms par trame) qui analyse un flux caméra à ~5 Hz :
/// - Échantillonne la luminance `Y` en grille compacte `96×128` ;
/// - Mesure le déplacement horizontal par corrélation 1D sur 3 bandes horizontales ;
/// - Mesure la netteté instantanée pour rejeter le flou de bougé ;
/// - Déclenche automatiquement la capture de 2 à 5 sections non redondantes (V2 Balayage) ;
/// - Détecte aussi les pauses nettes (`estStablePourAr`) pour la future V3 Loupe AR Live.
class DetecteurBalayageRayon {
  static const int grilleW = 96;
  static const int grilleH = 128;
  static const int maxSections = 5;

  /// Déplacement cible (~70 % de largeur d'écran) pour couvrir l'allée avec ~30 % de recouvrement sûr.
  static const double seuilDeplacementMin = 0.68;
  static const double seuilDeplacementForce = 0.90;

  /// Vitesse en fraction de largeur/seconde au-delà de laquelle on conseille de ralentir.
  static const double seuilVitesseTropVite = 0.68;
  static const double seuilVitesseImmobile = 0.06;
  static const double seuilNetteteMinimale = 7.5;

  static const Duration delaiPremiereCapture = Duration(milliseconds: 550);
  static const Duration delaiSecoursCapture = Duration(milliseconds: 2800);
  static const Duration reposApresCapture = Duration(milliseconds: 750);
  static const Duration dureeStabiliteAr = Duration(milliseconds: 400);

  DateTime? _debut;
  DateTime? _derniereTrame;
  DateTime? _derniereCapture;
  DateTime? _debutStabilite;
  Uint8List? _precedente;
  double _deplacementCumule = 0.0;
  double _moyenneNettete = 0.0;
  int _nbTrames = 0;
  int _sectionsCapturees = 0;

  int get sectionsCapturees => _sectionsCapturees;
  double get deplacementCumule => _deplacementCumule;

  void reinitialiser() {
    _debut = null;
    _derniereTrame = null;
    _derniereCapture = null;
    _debutStabilite = null;
    _precedente = null;
    _deplacementCumule = 0.0;
    _moyenneNettete = 0.0;
    _nbTrames = 0;
    _sectionsCapturees = 0;
  }

  /// Signale qu'une capture haute-res vient d'être déclenchée (réinitialise le déplacement cumulé).
  void marquerCaptureEffectuee(DateTime quand) {
    _sectionsCapturees++;
    _derniereCapture = quand;
    _deplacementCumule = 0.0;
    _precedente = null;
  }

  /// Échantillonne un plan caméra brut (`YUV420` Android `pixelStride == 1`, ou `BGRA8888` iOS `pixelStride == 4`)
  /// en grille luminance `96×128` en Dart pur, en appliquant la rotation capteur (`0/90/180/270°` horaire).
  static Uint8List echantillonnerPlanY(
    Uint8List plan, {
    required int largeur,
    required int hauteur,
    required int bytesPerRow,
    int pixelStride = 1,
    int offsetCanal = 0,
    int rotationDegres = 0,
  }) {
    final out = Uint8List(grilleW * grilleH);
    if (largeur <= 0 || hauteur <= 0 || plan.isEmpty) return out;
    final len = plan.length;
    final rot = ((rotationDegres % 360) + 360) % 360;
    for (var gy = 0; gy < grilleH; gy++) {
      final dstBase = gy * grilleW;
      for (var gx = 0; gx < grilleW; gx++) {
        late final int sx;
        late final int sy;
        switch (rot) {
          case 90:
            sx = (gy * largeur) ~/ grilleH;
            sy = hauteur - 1 - ((gx * hauteur) ~/ grilleW);
          case 180:
            sx = largeur - 1 - ((gx * largeur) ~/ grilleW);
            sy = hauteur - 1 - ((gy * hauteur) ~/ grilleH);
          case 270:
            sx = largeur - 1 - ((gy * largeur) ~/ grilleH);
            sy = (gx * hauteur) ~/ grilleW;
          default:
            sx = (gx * largeur) ~/ grilleW;
            sy = (gy * hauteur) ~/ grilleH;
        }
        final idx = sy * bytesPerRow + sx * pixelStride + offsetCanal;
        if (idx >= 0 && idx < len) {
          out[dstBase + gx] = plan[idx];
        }
      }
    }
    return out;
  }

  /// Netteté spatiale (gradient moyen |dx| + |dy|) sur la grille `96×128`.
  static double calculerNettete(Uint8List grille) {
    if (grille.length < grilleW * grilleH) return 0.0;
    var somme = 0;
    var compte = 0;
    for (var r = 0; r < grilleH - 1; r++) {
      final base = r * grilleW;
      final suiv = (r + 1) * grilleW;
      for (var c = 0; c < grilleW - 1; c++) {
        final v = grille[base + c];
        somme += (grille[base + c + 1] - v).abs() + (grille[suiv + c] - v).abs();
        compte++;
      }
    }
    return compte > 0 ? somme / compte : 0.0;
  }

  /// Estime le décalage horizontal (fraction de largeur `-0.30..+0.30`) entre deux grilles consécutives
  /// par corrélation 1D médiane sur 3 bandes horizontales (haut, milieu, bas du rayon).
  static double estimerDeplacementHorizontal(Uint8List preced, Uint8List courant) {
    if (preced.length < grilleW * grilleH || courant.length < grilleW * grilleH) return 0.0;
    const maxShift = 28;
    const bandes = [(20, 50), (50, 80), (80, 110)];
    final shifts = <double>[];

    for (final (r0, r1) in bandes) {
      final a = _profilBande(preced, r0, r1);
      final b = _profilBande(courant, r0, r1);
      var bestS = 0;
      var bestVal = -double.infinity;
      for (var s = -maxShift; s <= maxShift; s++) {
        var dot = 0.0;
        final n = grilleW - s.abs();
        if (s >= 0) {
          for (var c = 0; c < n; c++) {
            dot += a[c + s] * b[c];
          }
        } else {
          for (var c = 0; c < n; c++) {
            dot += a[c] * b[c - s];
          }
        }
        final score = dot / math.max(1, n);
        if (score > bestVal) {
          bestVal = score;
          bestS = s;
        }
      }
      shifts.add(bestS / grilleW);
    }
    shifts.sort();
    return shifts[1];
  }

  static Float64List _profilBande(Uint8List grille, int r0, int r1) {
    final prof = Float64List(grilleW);
    final nbLignes = (r1 - r0).clamp(1, grilleH);
    var total = 0.0;
    for (var r = r0; r < r1; r++) {
      final base = r * grilleW;
      for (var c = 0; c < grilleW; c++) {
        final v = grille[base + c].toDouble();
        prof[c] += v;
        total += v;
      }
    }
    final moyenne = total / (grilleW * nbLignes);
    for (var c = 0; c < grilleW; c++) {
      prof[c] = prof[c] / nbLignes - moyenne;
    }
    return prof;
  }

  /// Traite une nouvelle trame échantillonnée et renvoie la décision de capture & de guidage.
  DecisionBalayage analyserTrame(Uint8List grille, DateTime maintenant) {
    _debut ??= maintenant;
    final nettete = calculerNettete(grille);
    _nbTrames++;
    _moyenneNettete = _nbTrames == 1 ? nettete : (_moyenneNettete * 0.8 + nettete * 0.2);

    var vitesseInst = 0.0;
    if (_precedente != null && _derniereTrame != null) {
      final dtSec = maintenant.difference(_derniereTrame!).inMilliseconds / 1000.0;
      if (dtSec > 0.02 && dtSec < 1.5) {
        final dx = estimerDeplacementHorizontal(_precedente!, grille).abs();
        _deplacementCumule += dx;
        vitesseInst = dx / dtSec;
      }
    }
    _precedente = grille;
    _derniereTrame = maintenant;

    final vitesse = vitesseInst < seuilVitesseImmobile
        ? VitesseBalayage.immobile
        : (vitesseInst > seuilVitesseTropVite ? VitesseBalayage.tropVite : VitesseBalayage.ideale);

    // Suivi de stabilité pour la future V3 Loupe AR Live.
    if (vitesse == VitesseBalayage.immobile && nettete >= seuilNetteteMinimale) {
      _debutStabilite ??= maintenant;
    } else {
      _debutStabilite = null;
    }
    final estStableAr =
        _debutStabilite != null && maintenant.difference(_debutStabilite!) >= dureeStabiliteAr;

    var declencher = false;
    if (_sectionsCapturees < maxSections) {
      final enRepos = _derniereCapture != null &&
          maintenant.difference(_derniereCapture!) < reposApresCapture;
      if (!enRepos) {
        if (_sectionsCapturees == 0) {
          final ecoule = maintenant.difference(_debut!);
          if ((ecoule >= delaiPremiereCapture && nettete >= seuilNetteteMinimale) ||
              ecoule >= const Duration(milliseconds: 1400)) {
            declencher = true;
          }
        } else {
          final depuisDerniere = maintenant.difference(_derniereCapture ?? _debut!);
          final assezNet = nettete >= math.max(seuilNetteteMinimale, _moyenneNettete * 0.82);
          final pretParDeplacement =
              (_deplacementCumule >= seuilDeplacementMin && assezNet && vitesse != VitesseBalayage.tropVite) ||
                  _deplacementCumule >= seuilDeplacementForce;
          final pretParSecours = depuisDerniere >= delaiSecoursCapture && _deplacementCumule >= 0.30;
          if (pretParDeplacement || pretParSecours) {
            declencher = true;
          }
        }
      }
    }

    return DecisionBalayage(
      deplacementCumule: _deplacementCumule,
      vitesseInstantanee: vitesseInst,
      nettete: nettete,
      vitesse: vitesse,
      declencherCapture: declencher,
      estStablePourAr: estStableAr,
    );
  }
}
