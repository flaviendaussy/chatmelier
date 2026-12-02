import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/providers/premium_provider.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../admob_service.dart';
import '../domain/reglages_de_la_pub.dart';
import '../mesure_des_pubs.dart';

/// Une carte « Annonce » dans une liste qu'on parcourt (modèle économique, 87).
///
/// Le seul format passif retenu par l'étude du 21/10 : aux taux prudents, la vidéo seule
/// ne couvre pas l'IA. Règles : dans les listes qu'on parcourt (le Journal), jamais à table,
/// jamais dans un classement de vins ni une recommandation ; marquée « Annonce » ; rien du
/// tout tant que le bloc natif AdMob n'est pas réglé dans la console, sur le web, en premium,
/// ou si la pub ne se charge pas — la liste reste alors telle quelle.
class AnnonceNative extends ConsumerStatefulWidget {
  /// Où la carte apparaît, pour la mesure (`journal`…).
  final String emplacement;

  const AnnonceNative({super.key, required this.emplacement});

  /// Faut-il glisser une carte après l'entrée [index] (0 = la première) d'une liste ?
  static bool apres(int index) {
    final n = ReglagesDeLaPub.actuels.annonceTousLes;
    return n > 0 &&
        ReglagesDeLaPub.pubActive &&
        AdMobService().pret &&
        ReglagesDeLaPub.actuels.uniteNative != null &&
        (index + 1) % n == 0;
  }

  @override
  ConsumerState<AnnonceNative> createState() => _AnnonceNativeState();
}

class _AnnonceNativeState extends ConsumerState<AnnonceNative> with AutomaticKeepAliveClientMixin {
  NativeAd? _annonce;
  bool _chargee = false;
  bool _demandee = false;
  final _idImpression = const Uuid().v4();

  /// Une annonce chargée reste : la liste la détruisait dès qu'elle sortait de l'écran, et en
  /// demandait une autre à chaque passage (des demandes sans impression, qu'AdMob pénalise).
  @override
  bool get wantKeepAlive => _chargee;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_demandee) return;
    _demandee = true;
    _demander(Theme.of(context));
  }

  void _demander(ThemeData theme) {
    final unite = ReglagesDeLaPub.actuels.uniteNative;
    // Pas avant le consentement et l'initialisation du SDK, ni quand la pub est coupée.
    if (unite == null || !ReglagesDeLaPub.pubActive || !AdMobService().pret || ref.read(premiumProvider)) return;
    _annonce = NativeAd(
      adUnitId: unite,
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.small,
        cornerRadius: 12,
        // Aux couleurs de l'app : le gabarit est blanc d'office, même en thème sombre.
        mainBackgroundColor: theme.colorScheme.surfaceContainerHighest,
        primaryTextStyle: NativeTemplateTextStyle(textColor: theme.colorScheme.onSurface),
        secondaryTextStyle: NativeTemplateTextStyle(textColor: theme.colorScheme.onSurfaceVariant),
        tertiaryTextStyle: NativeTemplateTextStyle(textColor: theme.colorScheme.onSurfaceVariant),
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: theme.colorScheme.onPrimary,
          backgroundColor: theme.colorScheme.primary,
        ),
      ),
      listener: NativeAdListener(
        onAdLoaded: (_) {
          if (!mounted) return;
          setState(() => _chargee = true);
          updateKeepAlive();
        },
        onAdFailedToLoad: (ad, erreur) {
          AppLogger.debug('ADMOB', 'Annonce native non chargée (${widget.emplacement}) : ${erreur.code}');
          ad.dispose();
          _annonce = null;
        },
        onAdImpression: (_) =>
            MesureDesPubs.impression(format: 'native', emplacement: widget.emplacement, id: _idImpression),
        onPaidEvent: (ad, valeurMicros, precision, devise) => MesureDesPubs.revenu(
          impressionId: _idImpression,
          format: 'native',
          emplacement: widget.emplacement,
          valeurMicros: valeurMicros,
          precision: switch (precision) {
            PrecisionType.precise => 'precise',
            PrecisionType.estimated => 'estimated',
            PrecisionType.publisherProvided => 'publisher_provided',
            _ => 'unknown',
          },
          devise: devise,
        ),
      ),
    )..load();
  }

  @override
  void dispose() {
    _annonce?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final annonce = _annonce;
    if (annonce == null || !_chargee) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      // Les marges de côté sont celles de la liste qui l'accueille.
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(
              // Le mot, et rien d'autre : une raison de la toucher serait une incitation au clic,
              // que les règles d'AdMob interdisent.
              tr('Annonce', 'Ad'),
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          // Les bornes qu'AdMob donne pour le gabarit « small ».
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 90, maxHeight: 200),
            child: SizedBox(height: 120, child: AdWidget(ad: annonce)),
          ),
        ],
      ),
    );
  }
}
