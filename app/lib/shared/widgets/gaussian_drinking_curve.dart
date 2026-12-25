import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../features/cellar/domain/aging_reference.dart';
import '../../features/cellar/domain/bottle.dart';
import '../../features/cellar/domain/bouteille_ouverte.dart';
import '../../features/cellar/domain/wine.dart';
import '../../features/cellar/domain/wine_service_advisor.dart';
import '../../shared/utils/langue.dart';
import '../utils/accent_lisible.dart';

/// La courbe de garde d'un vin (refaite le 04/12) : deux courbes sur le même axe du temps.
///
///  - la **cave fraîche** (12–14 °C), en trait plein sur un dégradé : la fenêtre du vin, ajustée au format
///    de la bouteille ;
///  - l'**appartement** (18–20 °C), en pointillés ambrés : le même vin gardé dans un placard s'ouvre plus tôt
///    et décline plus vite ([WineDrinkingWindowData.pourAppartement]).
///
/// Une légende les nomme, avec leurs années. Sous la légende, discrètement : d'où vient la fenêtre, la phrase
/// qui la justifie, et « Vérifier l'apogée en ligne » quand la fiche le permet.
class GaussianDrinkingCurve extends StatelessWidget {
  final Wine wine;

  /// La bouteille, quand on l'a : son format ajuste la fenêtre, et un vin sans millésime compte depuis son
  /// entrée en cave.
  final Bottle? bouteille;

  /// Condition de stockage de la cave (`'cellar_cool'`, `'wine_fridge'`, `'apartment'`) pour
  /// aligner le badge d'apogée sur la conservation réelle.
  final String? storageCondition;
  final double height;

  /// « Vérifier l'apogée en ligne » : nul, pas de bouton.
  final VoidCallback? onVerifierEnLigne;

  /// La vérification en cours : le bouton tourne.
  final bool verificationEnCours;

  /// « Préciser le millésime », quand on ne le connaît pas : nul, pas de bouton.
  final VoidCallback? onPreciserLeMillesime;

  const GaussianDrinkingCurve({
    super.key,
    required this.wine,
    this.bouteille,
    this.storageCondition,
    this.height = 200,
    this.onVerifierEnLigne,
    this.verificationEnCours = false,
    this.onPreciserLeMillesime,
  });

  /// La couleur des pointillés de l'appartement : un ambre-corail lisible sur fond clair comme sombre.
  static Color couleurAppartement(bool sombre) => sombre ? const Color(0xFFFFA36C) : const Color(0xFFD9620F);

  /// La fenêtre que la courbe dessine : la démonstration de l'apogée (E6) en tire sa
  /// légende, pour qu'elle dise exactement ce que la courbe montre.
  static WineDrinkingWindowData fenetreDe(Wine wine, {Bottle? bouteille}) =>
      bouteille?.fenetreEffective ?? wine.fenetreEffective;

  /// Assemblé sur plusieurs années, par métier : des bulles, un muté. Un vin tranquille, lui, a une vendange — c'est
  /// nous qui ne la connaissons pas.
  bool get _assemble => BouteilleOuverte.estEffervescent(wine) || wine.isFortified;

  /// La garde habituelle d'un vin dont on ignore l'année (24/12), en années après sa vendange : celle d'un millésime
  /// sans réputation particulière.
  static AgingProfile gardeHabituelle(Wine wine) => WineOenologyAdvisor.estimationLocale(
        couleur: AgingReference.couleurDe(wine.type),
        vintage: DateTime.now().year,
        country: wine.country,
        region: wine.region,
        subRegion: wine.subRegion,
        appellation: wine.appellation,
        classification: wine.classification,
        wineName: wine.name,
        producer: wine.producer,
        cuveeParcel: wine.cuveeParcel,
        grapes: [for (final g in wine.grapes) g.name],
        wineType: wine.type,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';

    if (wine.sansFenetreDeGarde) return _sansApogee(theme);
    // Un vin sans millésime : pas de vendange à mettre sur l'axe, une garde comptée depuis l'achat.
    if (wine.vintage == null || wine.vintage == 0) {
      return bouteille == null && !_assemble && wine.gardeNmAns == null
          ? _millesimeInconnu(theme, isDark)
          : _buildNonVintageView(context, theme, isDark);
    }

    final currentYear = DateTime.now().year;
    final cave = fenetreDe(wine, bouteille: bouteille);
    final appartement = cave.pourAppartement();
    final status = bouteille?.statutEn(currentYear, storageCondition: storageCondition) ?? wine.windowStatus;
    final (badgeText, statusDescription) = _textesDuStatut(status, isFr);
    final Color statusColor = status.color;
    final ambre = couleurAppartement(isDark);
    const bordeaux = Color(0xFF8B1E3F);
    final bordeauxLisible = isDark ? const Color(0xFFE07A95) : bordeaux;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Texte agrandi du téléphone : le titre passe à la ligne, le badge reste entier.
            Expanded(
              child: Row(
                children: [
                  const Icon(Icons.auto_graph, size: 18, color: bordeaux),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      tr('Courbe de Maturité & Apogée', 'Maturity & Drinking Window Curve'),
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withAlpha(25),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: statusColor.withAlpha(100)),
              ),
              child: Text(
                badgeText,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentLisible(context, statusColor)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Le lecteur d'écran lit ce que les deux courbes dessinent (03/12, 04/12).
        Semantics(
          image: true,
          label: tr(
              'Courbe de garde : en cave fraîche, à boire de {debut} à {fin}, apogée de {pic1} à {pic2} ; en appartement, apogée de {apic1} à {apic2}, jusqu\'en {afin} ; nous sommes en {annee}.',
              'Drinking curve: in a cool cellar, drink from {debut} to {fin}, peak from {pic1} to {pic2}; in an apartment, peak from {apic1} to {apic2}, until {afin}; it is now {annee}.',
              {
                'debut': cave.drinkStart,
                'fin': cave.drinkEnd,
                'pic1': cave.peakStart,
                'pic2': cave.peakEnd,
                'apic1': appartement.peakStart,
                'apic2': appartement.peakEnd,
                'afin': appartement.drinkEnd,
                'annee': currentYear,
              }),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: CustomPaint(
              painter: _GaussianCurvePainter(
                cave: cave,
                appartement: appartement,
                currentYear: currentYear,
                primaryColor: bordeaux,
                goldColor: const Color(0xFFD4AF37),
                couleurAppartement: ambre,
                isDark: isDark,
                isFr: isFr,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _ligneDeLegende(
          key: const ValueKey('legende-cave'),
          echantillon: _Echantillon(couleur: bordeauxLisible, pointille: false),
          texte: tr('Cave fraîche (12–14 °C) · Apogée {p1}–{p2} (jusqu\'en {fin})',
              'Cool cellar (12–14 °C) · Peak {p1}–{p2} (until {fin})',
              {'p1': cave.peakStart, 'p2': cave.peakEnd, 'fin': cave.drinkEnd}),
          theme: theme,
        ),
        const SizedBox(height: 4),
        _ligneDeLegende(
          key: const ValueKey('legende-appartement'),
          echantillon: _Echantillon(couleur: ambre, pointille: true),
          texte: tr('Appartement (18–20 °C) · Apogée {p1}–{p2} (jusqu\'en {fin})',
              'Apartment (18–20 °C) · Peak {p1}–{p2} (until {fin})',
              {'p1': appartement.peakStart, 'p2': appartement.peakEnd, 'fin': appartement.drinkEnd}),
          theme: theme,
        ),
        if (cave.format != null && bouteille != null) ...[
          const SizedBox(height: 4),
          Text(
            tr('Ajusté pour {format}', 'Adjusted for {format}',
                {'format': isFr ? bouteille!.sizeObject.shortNameFr : bouteille!.sizeObject.shortNameEn}),
            key: const ValueKey('ajuste-pour-format'),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontStyle: FontStyle.italic),
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withAlpha(50),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusDescription,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        _origine(theme, cave),
      ],
    );
  }

  /// D'où vient la fenêtre, la phrase qui la justifie, et la vérification en ligne : discret.
  Widget _origine(ThemeData theme, WineDrinkingWindowData f) {
    final style = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                switch (f.source) {
                  SourceApogee.utilisateur => Icons.edit_outlined,
                  SourceApogee.sourcesWeb => Icons.verified_outlined,
                  SourceApogee.iaSommelier => Icons.auto_awesome_outlined,
                  SourceApogee.estimationStyle => Icons.straighten,
                },
                size: 14,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(f.source.libelle.texte, key: const ValueKey('source-apogee'), style: style)),
            ],
          ),
          if (f.note != null) ...[
            const SizedBox(height: 2),
            Text(f.note!, key: const ValueKey('note-apogee'), style: style?.copyWith(fontStyle: FontStyle.italic)),
          ],
          // Déjà vérifiée en ligne depuis moins d'un an : pas de bouton (10/12).
          if (onVerifierEnLigne != null && f.source != SourceApogee.utilisateur && !Apogee.verifieeRecemment(wine.liensExternes))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('verifier-apogee-en-ligne'),
                style: TextButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 4)),
                onPressed: verificationEnCours ? null : onVerifierEnLigne,
                icon: verificationEnCours
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.travel_explore, size: 16),
                label: Text(tr('Vérifier l\'apogée en ligne', 'Check the drinking window online')),
              ),
            ),
        ],
      ),
    );
  }

  static Widget _ligneDeLegende({required Key key, required _Echantillon echantillon, required String texte, required ThemeData theme}) =>
      Row(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 22, height: 10, child: CustomPaint(painter: echantillon)),
          const SizedBox(width: 8),
          Expanded(child: Text(texte, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
        ],
      );

  static (String, String) _textesDuStatut(DrinkWindowStatus status, bool isFr) => switch (status) {
        DrinkWindowStatus.tooYoung => (
            tr('TROP JEUNE', 'TOO YOUNG'),
            tr('Trop jeune pour être apprécié à son plein potentiel. Laisser reposer en cave.', 'Too young to be enjoyed at its full potential. Let it rest in cellar.'),
          ),
        DrinkWindowStatus.aging => (
            tr('EN GARDE', 'AGING'),
            tr('En période de garde et d\'élevage. Le vin affine ses tanins et sa complexité.', 'In aging and maturation phase. The wine is softening its tannins and developing complexity.'),
          ),
        DrinkWindowStatus.inPeak => (
            tr('À L\'APOGÉE ✨', 'AT PEAK ✨'),
            tr('Actuellement dans sa fenêtre d\'apogée idéale ! Équilibre parfait. 🍷', 'Currently in its ideal drinking peak! Perfect balance. 🍷'),
          ),
        DrinkWindowStatus.drinkSoon => (
            tr('À BOIRE ⏰', 'DRINK SOON ⏰'),
            tr('À consommer prochainement pour profiter de toute sa fraîcheur et de son fruit.', 'Consume soon to enjoy all of its freshness and fruit expression.'),
          ),
        DrinkWindowStatus.pastPeak => (
            tr('PASSÉ L\'APOGÉE ⚠️', 'PAST PEAK ⚠️'),
            tr('Apogée dépassée. À déguster sans tarder pour apprécier les arômes tertiaires.', 'Past peak. Taste without delay to appreciate tertiary aromas.'),
          ),
        DrinkWindowStatus.notApplicable => (
            tr('SANS APOGÉE', 'NO PEAK'),
            tr('Il se boit quand on l\'ouvre : pas d\'apogée à attendre.', 'Drink it whenever you open it: there is no peak to wait for.'),
          ),
      };

  /// Un spiritueux, une liqueur, un muté oxydatif : rien à attendre.
  Widget _sansApogee(ThemeData theme) => Container(
        key: const ValueKey('sans-apogee'),
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withAlpha(60),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          tr('Sans apogée : un spiritueux, une liqueur ou un vin muté oxydatif se boit quand on l\'ouvre.',
              'No peak: a spirit, a liqueur or an oxidative fortified wine is ready whenever you open it.'),
          style: theme.textTheme.bodySmall,
        ),
      );

  /// L'année n'est pas connue : ni « prêt à boire », ni courbe. Ce qu'un vin comme lui demande d'habitude, et de quoi
  /// préciser (24/12 : un chablis cherché par son nom s'affichait « assemblage du chef de cave »).
  Widget _millesimeInconnu(ThemeData theme, bool isDark) {
    final g = gardeHabituelle(wine);
    const or = Color(0xFFD4AF37);
    final bornes = {'debut': math.max(1, g.debut), 'fin': math.max(2, g.fin), 'p1': math.max(1, g.picDebut), 'p2': g.picFin};
    return Container(
      key: const ValueKey('millesime-inconnu'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1A24) : const Color(0xFFFBF8F5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: or.withValues(alpha: 0.35), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Sa garde dépend de son millésime', 'Its ageing depends on the vintage'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 6),
          Text(
            bornes['p1']! < bornes['p2']!
                ? tr('En général, il se boit de {debut} à {fin} ans après la vendange, au mieux entre {p1} et {p2} ans.',
                    'It is usually drunk {debut} to {fin} years after the harvest, at its best between {p1} and {p2} years.', bornes)
                : tr('En général, il se boit de {debut} à {fin} ans après la vendange, au mieux vers {p1} ans.',
                    'It is usually drunk {debut} to {fin} years after the harvest, at its best around {p1} years.', bornes),
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          if (onPreciserLeMillesime != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('preciser-le-millesime'),
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: onPreciserLeMillesime,
              icon: const Icon(Icons.edit_calendar_outlined, size: 18),
              label: Text(tr('Préciser le millésime', 'Add the vintage')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNonVintageView(BuildContext context, ThemeData theme, bool isDark) {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    const goldColor = Color(0xFFD4AF37);
    const burgColor = Color(0xFF8B1E3F);
    // Lisible en thème sombre (05/12).
    final bordeauxLisible = isDark ? const Color(0xFFE07A95) : burgColor;
    // La garde d'un vin sans millésime compte depuis son entrée en cave (04/12) : plus d'années figées.
    final f = fenetreDe(wine, bouteille: bouteille);
    final garde = f.drinkEnd - f.drinkStart;
    final status = bouteille?.windowStatus ?? DrinkWindowStatus.inPeak;
    final (badge, _) = _textesDuStatut(status, isFr);
    final couleurDuBadge = status == DrinkWindowStatus.inPeak ? Colors.green : status.color;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Le titre est celui de la section qui accueille la courbe (fiche de la bouteille,
        // dégustation) : le répéter ici poussait « Prêt à boire » hors de la carte (Caro,
        // 04/10).
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: couleurDuBadge.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: couleurDuBadge.withValues(alpha: 0.5)),
          ),
          child: Text(
            status == DrinkWindowStatus.inPeak ? tr('PRÊT À BOIRE ✨', 'READY TO DRINK ✨') : badge,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accentLisible(context, couleurDuBadge)),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1A24) : const Color(0xFFFBF8F5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: goldColor.withValues(alpha: 0.35), width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: goldColor.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Text('🍾', style: TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          garde == 1
                              ? tr('Sans millésime · À boire d\'ici 1 an après achat', 'Non-vintage · Drink within 1 year of purchase')
                              : tr('Sans millésime · À boire d\'ici {n} ans après achat', 'Non-vintage · Drink within {n} years of purchase', {'n': garde}),
                          key: const ValueKey('garde-sans-millesime'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        if (_assemble)
                          Text(
                            tr('Assemblage équilibré multi-années', 'Balanced multi-vintage blend'),
                            style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : Colors.black54),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _assemble
                    ? tr('Par définition, les champagnes et vins non millésimés sont commercialisés à leur parfait équilibre par le chef de cave. Ils sont prêts à être savourés dès aujourd\'hui sans nécessiter de garde prolongée.', 'By definition, non-vintage champagnes and wines are released at their perfect balance by the cellar master. They are ready to be enjoyed today without requiring extended cellar aging.')
                    : tr('Faute de millésime, sa garde se compte depuis l\'achat. Si vous trouvez son année, ajoutez-la : l\'estimation sera bien plus juste.', 'Without a vintage, its ageing is counted from the purchase. If you find the year, add it: the estimate will be far more accurate.'),
                style: TextStyle(fontSize: 12, height: 1.4, color: isDark ? Colors.white.withValues(alpha: 0.9) : Colors.black87),
              ),
              const SizedBox(height: 14),

              // 2 Insight badges
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: burgColor.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: burgColor.withValues(alpha: 0.2)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Dégustation Idéale', 'Ideal Tasting'), style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: bordeauxLisible)),
                          const SizedBox(height: 2),
                          // Passée sa garde, il ne se dit plus « dès à présent » (05/12).
                          Text(
                              status == DrinkWindowStatus.pastPeak
                                  ? tr('Sans attendre', 'Without delay')
                                  : status == DrinkWindowStatus.drinkSoon
                                      ? tr('Bientôt', 'Soon')
                                      : tr('Dès à présent', 'Ready now'),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: goldColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: goldColor.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Potentiel de cave', 'Cellar Potential'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: goldColor)),
                          const SizedBox(height: 2),
                          Text(
                            bouteille == null
                                ? (garde == 1 ? tr('1 an après l\'achat', '1 year after purchase') : tr('{n} ans après l\'achat', '{n} years after purchase', {'n': garde}))
                                : tr('Jusqu\'en {fin}', 'Until {fin}', {'fin': f.drinkEnd}),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        _origine(theme, f),
      ],
    );
  }
}

/// Un bout de trait de la légende : plein pour la cave, pointillé pour l'appartement.
class _Echantillon extends CustomPainter {
  final Color couleur;
  final bool pointille;
  const _Echantillon({required this.couleur, required this.pointille});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = couleur
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!pointille) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
      return;
    }
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _Echantillon old) => old.couleur != couleur || old.pointille != pointille;
}

/// Les bords gauches d'étiquettes centrées sur [centres] et larges de [largeurs], rangées
/// dans l'ordre entre [debut] et [fin] sans se chevaucher (au moins [ecart] entre deux) ;
/// nul si elles n'y tiennent pas.
///
/// Les étiquettes qui se touchent forment une grappe, placée pour que chacune s'écarte le
/// moins possible de son année : deux voisines se partagent le décalage, au lieu que la
/// seconde le prenne tout entier.
@visibleForTesting
List<double>? placerSansChevauchement(
  List<double> centres,
  List<double> largeurs,
  double debut,
  double fin, {
  double ecart = 4,
}) {
  final n = centres.length;
  // Chaque grappe : [première, dernière] étiquette.
  final grappes = <List<int>>[
    for (var i = 0; i < n; i++) [i, i],
  ];
  double largeur(List<int> g) {
    var w = ecart * (g[1] - g[0]);
    for (var i = g[0]; i <= g[1]; i++) {
      w += largeurs[i];
    }
    return w;
  }

  // Le bord gauche qui minimise les écarts au carré entre chaque étiquette et son année.
  double gauche(List<int> g) {
    var somme = 0.0;
    var decalage = 0.0;
    for (var i = g[0]; i <= g[1]; i++) {
      somme += centres[i] - decalage - largeurs[i] / 2;
      decalage += largeurs[i] + ecart;
    }
    final w = largeur(g);
    return (somme / (g[1] - g[0] + 1)).clamp(debut, math.max(debut, fin - w));
  }

  var fusion = true;
  while (fusion) {
    fusion = false;
    for (var k = 0; k + 1 < grappes.length; k++) {
      if (gauche(grappes[k]) + largeur(grappes[k]) + ecart > gauche(grappes[k + 1]) + 1e-9) {
        grappes[k] = [grappes[k][0], grappes[k + 1][1]];
        grappes.removeAt(k + 1);
        fusion = true;
        break;
      }
    }
  }

  final gauches = List<double>.filled(n, 0);
  for (final g in grappes) {
    if (largeur(g) > fin - debut) return null;
    var x = gauche(g);
    for (var i = g[0]; i <= g[1]; i++) {
      gauches[i] = x;
      x += largeurs[i] + ecart;
    }
  }
  return gauches;
}

class _GaussianCurvePainter extends CustomPainter {
  final WineDrinkingWindowData cave;
  final WineDrinkingWindowData appartement;
  final int currentYear;
  final Color primaryColor;
  final Color goldColor;
  final Color couleurAppartement;
  final bool isDark;
  final bool isFr;

  _GaussianCurvePainter({
    required this.cave,
    required this.appartement,
    required this.currentYear,
    required this.primaryColor,
    required this.goldColor,
    required this.couleurAppartement,
    required this.isDark,
    this.isFr = true,
  });

  /// La cloche d'une fenêtre : centrée sur son apogée, large de sa durée.
  static double cloche(WineDrinkingWindowData f, double year) {
    final center = (f.peakStart + f.peakEnd) / 2.0;
    final span = math.max(1.0, (f.drinkEnd - f.drinkStart) / 2.0);
    final sigma = span / 2.0;
    return math.exp(-math.pow(year - center, 2) / (2 * math.pow(sigma, 2)));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final vintage = cave.vintage;
    final startYear = math.min(vintage, currentYear - 1);
    // Filet de sécurité (05/12) : la courbe ne se coupe jamais avant la fin de la garde.
    final endYear = math.max(cave.drinkEnd + 4, math.max(cave.maxYear, currentYear + 2));
    final totalYears = endYear - startYear;
    if (totalYears <= 0) return;

    const double paddingLeft = 10;
    const double paddingRight = 10;
    const double paddingTop = 25;
    const double paddingBottom = 30;

    final double graphWidth = size.width - paddingLeft - paddingRight;
    final double graphHeight = size.height - paddingTop - paddingBottom;
    final double baselineY = paddingTop + graphHeight;

    double yearToX(double year) => paddingLeft + ((year - startYear) / totalYears) * graphWidth;
    double hauteur(WineDrinkingWindowData f, double year) => baselineY - (cloche(f, year) * (graphHeight * 0.85));

    // 1. La zone dorée de l'apogée en cave.
    var peakStartX = yearToX(cave.peakStart.toDouble()).clamp(paddingLeft, size.width - paddingRight).toDouble();
    var peakEndX = yearToX(cave.peakEnd.toDouble()).clamp(paddingLeft, size.width - paddingRight).toDouble();
    // Un pic d'un an garde une bande visible (05/12).
    if (peakEndX - peakStartX < 4) {
      final milieu = (peakStartX + peakEndX) / 2;
      peakStartX = milieu - 2;
      peakEndX = milieu + 2;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(peakStartX, paddingTop - 10, peakEndX, baselineY), const Radius.circular(6)),
      Paint()
        ..color = goldColor.withAlpha(isDark ? 35 : 25)
        ..style = PaintingStyle.fill,
    );

    const int steps = 80;
    Path trace(WineDrinkingWindowData f) {
      final path = Path();
      for (int i = 0; i <= steps; i++) {
        final double year = startYear + (totalYears * (i / steps));
        final x = yearToX(year);
        final y = hauteur(f, year);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      return path;
    }

    // 2. La cave fraîche : dégradé et trait plein.
    final courbeCave = trace(cave);
    final remplissage = Path.from(courbeCave)
      ..lineTo(paddingLeft + graphWidth, baselineY)
      ..lineTo(paddingLeft, baselineY)
      ..close();
    canvas.drawPath(
      remplissage,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [primaryColor.withAlpha(isDark ? 90 : 60), primaryColor.withAlpha(5)],
        ).createShader(Rect.fromLTWH(0, paddingTop, size.width, graphHeight))
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      courbeCave,
      Paint()
        ..color = isDark ? const Color(0xFFE07A95) : primaryColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // 3. L'apogée en cave, en or.
    final peakPath = Path();
    var peakStarted = false;
    for (int i = 0; i <= steps; i++) {
      final double year = startYear + (totalYears * (i / steps));
      if (year < cave.peakStart || year > cave.peakEnd) continue;
      final x = yearToX(year);
      final y = hauteur(cave, year);
      if (!peakStarted) {
        peakPath.moveTo(x, y);
        peakStarted = true;
      } else {
        peakPath.lineTo(x, y);
      }
    }
    canvas.drawPath(
      peakPath,
      Paint()
        ..color = goldColor
        ..strokeWidth = 3.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    // Un pic d'un an : un repère doré au sommet, que le tracé seul ne montrerait pas.
    if (cave.peakStart == cave.peakEnd) {
      final x = yearToX(cave.peakStart.toDouble());
      canvas.drawCircle(Offset(x, hauteur(cave, cave.peakStart.toDouble())), 4, Paint()..color = goldColor);
    }

    // 4. L'appartement : pointillés ambrés, par-dessus.
    final pointille = Paint()
      ..color = couleurAppartement
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final metrique in trace(appartement).computeMetrics()) {
      for (var d = 0.0; d < metrique.length; d += 9) {
        canvas.drawPath(metrique.extractPath(d, math.min(d + 5, metrique.length)), pointille);
      }
    }

    // 5. Aujourd'hui : un trait vertical et le point sur la courbe de la cave.
    final double curX = yearToX(currentYear.toDouble());
    if (curX >= paddingLeft && curX <= size.width - paddingRight) {
      final linePaint = Paint()
        ..color = isDark ? Colors.white70 : Colors.black87
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      for (var y = paddingTop; y < baselineY; y += 7) {
        canvas.drawLine(Offset(curX, y), Offset(curX, math.min(y + 4, baselineY)), linePaint);
      }
      final curY = hauteur(cave, currentYear.toDouble());
      canvas.drawCircle(Offset(curX, curY), 5, Paint()..color = primaryColor);
      canvas.drawCircle(Offset(curX, curY), 2.5, Paint()..color = Colors.white);
      final aujourdhui = TextPainter(
        text: TextSpan(
          text: '$currentYear',
          style: TextStyle(color: isDark ? Colors.white : Colors.black, fontSize: 10, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      // Dans le cadre, même tout au bord (05/12).
      final gauche = (curX - aujourdhui.width / 2).clamp(0.0, math.max(0.0, size.width - aujourdhui.width)).toDouble();
      aujourdhui.paint(canvas, Offset(gauche, paddingTop - 16));
    }

    // 6. Les années de l'axe — récolte, début, apogée, fin de l'apogée, fin — sans se chevaucher : trop
    // proches, elles s'écartent tant que la place le permet ; sinon la moins utile cède, la récolte d'abord
    // (le millésime est déjà sur la fiche). Une même année ne porte qu'une étiquette.
    final etiquettes = <(int annee, double x, TextPainter tp, int rang)>[];
    void etiquette(int yr, String label, int rang, {bool isGold = false}) {
      final x = yearToX(yr.toDouble());
      if (x < paddingLeft - 5 || x > size.width - paddingRight + 5) return;
      final meme = etiquettes.indexWhere((e) => e.$1 == yr);
      if (meme >= 0) {
        if (etiquettes[meme].$4 >= rang) return;
        etiquettes.removeAt(meme);
      }
      final tp = TextPainter(
        text: TextSpan(
          text: '$yr\n$label',
          style: TextStyle(
            color: isGold ? goldColor : (isDark ? Colors.white60 : Colors.black54),
            fontSize: 9,
            fontWeight: isGold ? FontWeight.bold : FontWeight.normal,
            height: 1.1,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
      etiquettes.add((yr, x, tp, rang));
    }

    etiquette(vintage, tr('Récolte', 'Vintage'), 1);
    if (cave.drinkStart != vintage) etiquette(cave.drinkStart, tr('Début', 'Start'), 2);
    etiquette(cave.peakStart, tr('Apogée ✨', 'Peak ✨'), 4, isGold: true);
    if (cave.peakEnd != cave.peakStart) etiquette(cave.peakEnd, tr('Fin apogée', 'Peak ends'), 3, isGold: true);
    // La fin compte plus que le début (05/12) : à l'étroit, le début cède d'abord.
    if (cave.drinkEnd != cave.peakEnd) etiquette(cave.drinkEnd, tr('Fin', 'End'), 3);
    etiquettes.sort((a, b) => a.$2.compareTo(b.$2));

    while (etiquettes.isNotEmpty) {
      final gauches = placerSansChevauchement(
        [for (final e in etiquettes) e.$2],
        [for (final e in etiquettes) e.$3.width],
        0,
        size.width,
      );
      if (gauches != null) {
        for (var i = 0; i < etiquettes.length; i++) {
          etiquettes[i].$3.paint(canvas, Offset(gauches[i], baselineY + 5));
        }
        break;
      }
      // La moins utile cède : le rang le plus bas, et à rang égal la plus précoce.
      var faible = 0;
      for (var i = 1; i < etiquettes.length; i++) {
        if (etiquettes[i].$4 < etiquettes[faible].$4) faible = i;
      }
      etiquettes.removeAt(faible);
    }
  }

  @override
  bool shouldRepaint(covariant _GaussianCurvePainter old) =>
      old.cave.drinkStart != cave.drinkStart ||
      old.cave.drinkEnd != cave.drinkEnd ||
      old.cave.peakStart != cave.peakStart ||
      old.cave.peakEnd != cave.peakEnd ||
      old.cave.vintage != cave.vintage ||
      old.appartement.drinkEnd != appartement.drinkEnd ||
      old.currentYear != currentYear ||
      old.isDark != isDark ||
      old.isFr != isFr;
}
