import 'dart:async';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'admob_config.dart';
import 'domain/reglages_de_la_pub.dart';
import 'pub_compilee.dart';
import '../../shared/utils/app_logger.dart';
import 'mesure_des_pubs.dart';
import 'package:uuid/uuid.dart';
import 'dart:io' show Platform;
import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart';

final admobServiceProvider = Provider<AdMobService>((ref) {
  return AdMobService();
});

/// Service responsible for initializing, preloading, and showing Google AdMob
/// Rewarded Video Ads and App Open Ads on mobile platforms, with automatic
/// background replenishment, deferred startup ads, and centralized logging.
class AdMobService {
  static final AdMobService _instance = AdMobService._internal();
  factory AdMobService() => _instance;
  AdMobService._internal();

  RewardedAd? _rewardedAd;
  DateTime? _rewardedLoadTime;
  bool _isAdLoading = false;
  bool _isInitialized = false;

  AppOpenAd? _appOpenAd;
  bool _isAppOpenAdLoading = false;
  bool _isShowingAppOpenAd = false;
  Completer<bool>? _appOpenCompleter;
  DateTime? _appStartTime;
  bool _hasShownStartupAd = false;
  bool _pendingStartupAd = false;
  DateTime? _lastPausedTime;
  DateTime? _appOpenLoadTime;
  DateTime? _lastAnyAdShowTime;
  static const String _prefKeyLastAnyAdShowTime = 'admob_last_any_ad_show_time';

  AppLifecycleListener? _lifecycleListener;
  bool Function()? _isPremiumChecker;

  /// Une vidéo récompensée expire une heure après son chargement : passé ce délai, Google
  /// refuse de l'afficher. On la tient pour périmée un peu avant.
  static const Duration _dureeDeVieDUneVideo = Duration(minutes: 55);

  bool get _videoPerimee =>
      _rewardedAd != null &&
      _rewardedLoadTime != null &&
      DateTime.now().difference(_rewardedLoadTime!) > _dureeDeVieDUneVideo;

  bool get isReady => _rewardedAd != null && !_videoPerimee;

  /// Une vidéo prête avant d'en avoir besoin (business plan, phase 0). Au restaurant, le
  /// réseau est souvent faible : on la charge dès l'ouverture des écrans qui la montreront,
  /// et on remplace celle qui a dépassé l'heure.
  void assurerUnePubPrete() {
    if (_videoPerimee) {
      _rewardedAd?.dispose();
      _rewardedAd = null;
      _rewardedLoadTime = null;
    }
    preloadRewardedAd();
  }
  bool get isAppOpenAdAvailable =>
      _appOpenAd != null &&
      _appOpenLoadTime != null &&
      DateTime.now().difference(_appOpenLoadTime!) < const Duration(hours: 4);

  DateTime? get lastAnyAdShowTime => _lastAnyAdShowTime;

  /// Records that an ad has just been displayed to the user and persists the timestamp.
  void recordAdShown() {
    final now = DateTime.now();
    _lastAnyAdShowTime = now;
    SharedPreferences.getInstance().then((prefs) {
      prefs.setInt(_prefKeyLastAnyAdShowTime, now.millisecondsSinceEpoch);
    }).catchError((_) {});
  }

  Future<void>? _initialisation;

  /// Le SDK est prêt, avec le consentement : avant cela, aucune pub ne se charge.
  bool get pret => _isInitialized;

  /// Prépare la pub : réglage de la console, consentement (RGPD), suivi d'Apple, SDK, dans cet
  /// ordre. Rien ne s'ouvre si la pub est coupée ; une seule préparation à la fois.
  ///
  /// À n'appeler qu'une fois l'âge légal déclaré (`PorteDeLAge`) : aucune fenêtre ne passe devant.
  Future<void> initialize() {
    if (_isInitialized) return Future.value();
    return _initialisation ??= _preparer().whenComplete(() {
      if (!_isInitialized) _initialisation = null;
    });
  }

  Future<void> _preparer() async {
    if (!AdMobConfig.isPlatformSupported) {
      AppLogger.debug('ADMOB', 'Pas de pub sur cet appareil');
      return;
    }
    await ReglagesDeLaPub.lecture;
    if (!ReglagesDeLaPub.pubActive) {
      AppLogger.info('ADMOB', 'Pub coupée : ni consentement, ni suivi, ni SDK');
      return;
    }

    _appStartTime = DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastMs = prefs.getInt(_prefKeyLastAnyAdShowTime);
      if (lastMs != null) {
        _lastAnyAdShowTime = DateTime.fromMillisecondsSinceEpoch(lastMs);
        AppLogger.debug('ADMOB', 'Restored lastAnyAdShowTime: $_lastAnyAdShowTime');
      }
    } catch (_) {}

    await _demanderLeConsentement();
    // Le formulaire a pu échouer (réseau) : ce que la personne a décidé la dernière fois vaut
    // encore, et Google seul sait si une pub peut partir. Dans le doute, aucune.
    var permis = false;
    try {
      permis = await ConsentInformation.instance.canRequestAds();
    } on MissingPluginException {
      AppLogger.debug('ADMOB', 'SDK absent de ce binaire');
      return;
    } catch (e) {
      AppLogger.warning('ADMOB', 'Consentement illisible : pas de pub ($e)');
    }
    if (!permis) {
      AppLogger.info('ADMOB', 'Pas de pub sans consentement');
      return;
    }
    await _initMobileAds();
  }

  /// Le formulaire de consentement (RGPD), s'il est dû. Rend la main dans tous les cas.
  Future<void> _demanderLeConsentement() async {
    final fini = Completer<void>();
    void finir() {
      if (!fini.isCompleted) fini.complete();
    }

    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () {
          ConsentForm.loadAndShowConsentFormIfRequired((FormError? erreur) {
            if (erreur != null) {
              AppLogger.warning('ADMOB', 'UMP ConsentForm error: ${erreur.message} (code: ${erreur.errorCode})');
            }
            finir();
          });
        },
        (FormError erreur) {
          AppLogger.warning('ADMOB', 'ConsentInfoUpdate failed: ${erreur.message} (code: ${erreur.errorCode})');
          finir();
        },
      );
    } on MissingPluginException {
      finir();
    } catch (e) {
      AppLogger.warning('ADMOB', 'Consentement non demandé : $e');
      finir();
    }
    // Une personne peut prendre son temps devant le formulaire ; on ne l'attend pas pour toujours.
    await fini.future.timeout(const Duration(minutes: 5), onTimeout: finir);
  }

  /// La personne a-t-elle refusé, dans le formulaire européen, qu'on range ou lise quoi que ce
  /// soit sur son téléphone (finalité 1 du cadre IAB) ? Alors on ne lui repose pas la question
  /// sous la forme du suivi d'Apple.
  Future<bool> _consentementRefuse() async {
    try {
      final brut = SharedPreferencesAsync();
      if (await brut.getInt('IABTCF_gdprApplies') != 1) return false;
      final finalites = await brut.getString('IABTCF_PurposeConsents') ?? '';
      return !finalites.startsWith('1');
    } catch (_) {
      // Illisible : on ne demande pas.
      return true;
    }
  }

  /// La demande de suivi d'Apple (ATT, 29/10), une fois le consentement réglé et avant la
  /// première pub : sans accord, l'iPhone ne sert que des pubs non personnalisées. Si le
  /// message d'explication du consentement (AdMob → Confidentialité et messages) l'a déjà
  /// posée, on ne la repose pas — iOS ne la montre de toute façon qu'une fois, et un refus
  /// ne change rien d'autre dans l'app.
  Future<void> _demanderLeSuiviSurIphone() async {
    // Sans la pub compilée, `Info.plist` n'a pas la phrase du suivi : la demander ferait planter iOS.
    if (kIsWeb || !Platform.isIOS || !PubCompilee.surIphone) return;
    try {
      if (await AppTrackingTransparency.trackingAuthorizationStatus != TrackingStatus.notDetermined) return;
      if (await _consentementRefuse()) {
        AppLogger.info('ADMOB', 'Consentement refusé : le suivi n\'est pas demandé');
        return;
      }
      // iOS l'ignore si l'app n'est pas encore active : un instant après le premier écran.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final reponse = await AppTrackingTransparency.requestTrackingAuthorization();
      AppLogger.info('ADMOB', 'Suivi publicitaire (ATT) : ${reponse.name}');
    } catch (e) {
      AppLogger.warning('ADMOB', 'Demande de suivi (ATT) impossible : $e');
    }
  }

  Future<void> _initMobileAds() async {
    if (_isInitialized) return;
    await _demanderLeSuiviSurIphone();
    try {
      if (AdMobConfig.testDeviceIds.isNotEmpty) {
        await MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(testDeviceIds: AdMobConfig.testDeviceIds),
        );
        AppLogger.debug('ADMOB', 'Configured testDeviceIds: ${AdMobConfig.testDeviceIds}');
      }
      final initStatus = await MobileAds.instance.initialize();
      _isInitialized = true;
      final adapterStatuses = initStatus.adapterStatuses.entries
          .map((e) => '${e.key}: ${e.value.state.name}')
          .join(', ');
      AppLogger.debug('ADMOB', 'MobileAds SDK initialized. Adapters: [$adapterStatuses]');
      preloadRewardedAd();
      preloadAppOpenAd();
    } on MissingPluginException {
      AppLogger.debug('ADMOB', 'SDK absent de ce binaire');
    } catch (e, st) {
      AppLogger.error('ADMOB', 'MobileAds initialization failed: $e', e, st);
    }
  }

  /// Displays the UMP Privacy Options form so users can review/update consent at any time.
  Future<void> showPrivacyOptionsForm({void Function(FormError? error)? onDismissed}) async {
    if (!ReglagesDeLaPub.pubActive) return;
    try {
      await ConsentForm.showPrivacyOptionsForm((FormError? formError) {
        if (formError != null) {
          debugPrint('[AdMobService] Error showing privacy options: ${formError.message}');
        }
        onDismissed?.call(formError);
      });
    } catch (e) {
      debugPrint('[AdMobService] showPrivacyOptionsForm failed: $e');
    }
  }

  /// Checks if privacy options button is required for current user jurisdiction.
  Future<bool> isPrivacyOptionsRequired() async {
    if (!ReglagesDeLaPub.pubActive) return false;
    try {
      final status = await ConsentInformation.instance.getPrivacyOptionsRequirementStatus();
      return status == PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  /// Ce que Google a payé pour cette pub (`onPaidEvent`), relié à son impression. Il ne
  /// vient que si « Revenus publicitaires au niveau des impressions » est activé dans AdMob,
  /// et parfois après la fermeture de la pub : il part alors seul, avec le même identifiant.
  void _mesurerLeRevenu(AdWithoutView ad, String idImpression, {required String format, required String emplacement}) {
    ad.onPaidEvent = (Ad _, double valeurMicros, PrecisionType precision, String devise) {
      MesureDesPubs.revenu(
        impressionId: idImpression,
        format: format,
        emplacement: emplacement,
        valeurMicros: valeurMicros,
        precision: switch (precision) {
          PrecisionType.precise => 'precise',
          PrecisionType.estimated => 'estimated',
          PrecisionType.publisherProvided => 'publisher_provided',
          _ => 'unknown',
        },
        devise: devise,
      );
    };
  }

  /// Preloads a rewarded ad in the background so it is instantly ready when the user initiates a scan.
  void preloadRewardedAd() {
    // Rien ne se charge avant le consentement et l'initialisation, ni quand la pub est coupée.
    if (!ReglagesDeLaPub.pubActive || !_isInitialized || _isAdLoading || _rewardedAd != null) {
      return;
    }

    final adUnitId = AdMobConfig.rewardedAdUnitId;
    if (adUnitId.isEmpty) return;

    _isAdLoading = true;
    AppLogger.debug('ADMOB', 'Preloading RewardedAd with ID: $adUnitId (testMode: ${AdMobConfig.useTestAds})');

    RewardedAd.load(
      adUnitId: adUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (RewardedAd ad) {
          AppLogger.debug('ADMOB', 'RewardedAd loaded successfully.');
          _rewardedAd = ad;
          _rewardedLoadTime = DateTime.now();
          _isAdLoading = false;
        },
        onAdFailedToLoad: (LoadAdError error) {
          AppLogger.info('ADMOB', 'RewardedAd failed to load: code=${error.code}, message=${error.message}, domain=${error.domain}');
          _rewardedAd = null;
          _isAdLoading = false;
        },
      ),
    );
  }

  /// Displays the preloaded Google AdMob Rewarded Video ad.
  /// Returns `true` if AdMob ad was launched.
  /// Returns `false` if AdMob is unavailable (Web, not preloaded, offline, etc.).
  /// [onAdFailedToShow] distingue la pub qui n'a pas pu s'afficher (la faute n'est pas à la
  /// personne) de celle qu'on a fermée avant la récompense. Sans lui, les deux aboutissent
  /// à [onAdDismissed], comme avant.
  Future<bool> showRewardedAd({
    required VoidCallback onRewardEarned,
    required VoidCallback onAdDismissed,
    VoidCallback? onAdFailedToShow,
    String emplacement = 'autre',
  }) async {
    if (_videoPerimee) assurerUnePubPrete();
    if (!ReglagesDeLaPub.pubActive) return false;
    if (_rewardedAd == null) {
      // Le revenu perdu sur un geste payant : on le compte (« Vidéo indisponible » dans les
      // journaux, par emplacement) pour savoir ce que coûte le réseau faible des restaurants.
      AppLogger.info('ADMOB', 'Vidéo indisponible : $emplacement');
      // Replenish for next time
      preloadRewardedAd();
      return false;
    }

    final ad = _rewardedAd!;
    _rewardedAd = null; // Consume the ad
    _rewardedLoadTime = null;

    bool userEarnedReward = false;
    final idImpression = const Uuid().v4();
    _mesurerLeRevenu(ad, idImpression, format: 'rewarded', emplacement: emplacement);

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (RewardedAd ad) {
        recordAdShown();
        MesureDesPubs.impression(format: 'rewarded', emplacement: emplacement, id: idImpression);
        AppLogger.info('ADMOB', 'RewardedAd showed full screen content.');
      },
      onAdDismissedFullScreenContent: (RewardedAd ad) {
        AppLogger.debug('ADMOB', 'RewardedAd dismissed full screen content. Reward earned: $userEarnedReward');
        ad.dispose();
        // Immediately replenish the inventory
        preloadRewardedAd();

        if (userEarnedReward) {
          onRewardEarned();
        } else {
          onAdDismissed();
        }
      },
      onAdFailedToShowFullScreenContent: (RewardedAd ad, AdError error) {
        AppLogger.warning('ADMOB', 'RewardedAd failed to show: code=${error.code}, message=${error.message}');
        ad.dispose();
        preloadRewardedAd();
        (onAdFailedToShow ?? onAdDismissed)();
      },
    );

    try {
      await ad.show(
        onUserEarnedReward: (AdWithoutView ad, RewardItem reward) {
          AppLogger.info('ADMOB', 'User earned reward from AdMob: ${reward.amount} ${reward.type}');
          userEarnedReward = true;
        },
      );
      return true;
    } catch (e, st) {
      AppLogger.error('ADMOB', 'Exception while showing RewardedAd: $e', e, st);
      preloadRewardedAd();
      return false;
    }
  }

  /// Plus de publicité à l'ouverture ni au retour dans l'app (V2.3 · G1, décision du 30/09).
  /// Elle surgissait au lancement et à chaque retour après 30 s d'absence — à table, au
  /// restaurant, au moment de montrer l'app à ses amis — pour environ 0,3 c€ l'affichage.
  /// Le code reste en place : repasser ce drapeau à vrai suffit à la rétablir.
  static const bool pubALOuverture = false;

  /// Preloads an App Open ad in the background.
  Future<bool> preloadAppOpenAd() {
    if (!pubALOuverture || !ReglagesDeLaPub.pubActive || !_isInitialized) {
      return Future.value(false);
    }
    if (isAppOpenAdAvailable) {
      return Future.value(true);
    }
    if (_isAppOpenAdLoading && _appOpenCompleter != null) {
      return _appOpenCompleter!.future;
    }

    final adUnitId = AdMobConfig.appOpenAdUnitId;
    if (adUnitId.isEmpty) return Future.value(false);

    _isAppOpenAdLoading = true;
    _appOpenCompleter = Completer<bool>();
    AppLogger.debug('ADMOB', 'Preloading AppOpenAd with ID: $adUnitId (testMode: ${AdMobConfig.useTestAds})');

    AppOpenAd.load(
      adUnitId: adUnitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (AppOpenAd ad) {
          AppLogger.debug('ADMOB', 'AppOpenAd loaded successfully.');
          _appOpenAd = ad;
          _appOpenLoadTime = DateTime.now();
          _isAppOpenAdLoading = false;
          if (_appOpenCompleter != null && !_appOpenCompleter!.isCompleted) {
            _appOpenCompleter!.complete(true);
          }

          // If the app just launched and user wanted startup ad, show it as soon as loaded!
          if (_pendingStartupAd && !_hasShownStartupAd && !_isShowingAppOpenAd) {
            final now = DateTime.now();
            final elapsedSinceStart = _appStartTime != null
                ? now.difference(_appStartTime!).inSeconds
                : 999;
            if (elapsedSinceStart <= 45) {
              AppLogger.debug('ADMOB', 'Displaying deferred startup AppOpenAd (${elapsedSinceStart}s after launch).');
              _pendingStartupAd = false;
              _hasShownStartupAd = true;
              showAppOpenAdIfAvailable();
            } else {
              _pendingStartupAd = false;
            }
          }
        },
        onAdFailedToLoad: (LoadAdError error) {
          AppLogger.info('ADMOB', 'AppOpenAd failed to load: code=${error.code}, message=${error.message}, domain=${error.domain}');
          _appOpenAd = null;
          _isAppOpenAdLoading = false;
          if (_appOpenCompleter != null && !_appOpenCompleter!.isCompleted) {
            _appOpenCompleter!.complete(false);
          }
        },
      ),
    );

    return _appOpenCompleter!.future;
  }

  /// Displays an App Open ad on app startup.
  /// If the ad is not yet loaded, waits up to [timeout] for it to load.
  /// If [timeout] elapses, the app displays immediately and the ad will
  /// pop up automatically as soon as loading finishes.
  Future<bool> showAppOpenAdOnLaunch({
    Duration timeout = const Duration(milliseconds: 2500),
    VoidCallback? onDismissed,
  }) async {
    if (!pubALOuverture) {
      onDismissed?.call();
      return false;
    }
    if (!AdMobConfig.isPlatformSupported) {
      onDismissed?.call();
      return false;
    }

    _appStartTime ??= DateTime.now();

    if (isAppOpenAdAvailable) {
      _hasShownStartupAd = true;
      _pendingStartupAd = false;
      return showAppOpenAdIfAvailable(onDismissed: onDismissed);
    }

    // Flag that we want to show a startup ad as soon as it's ready
    _pendingStartupAd = true;

    try {
      final loaded = await preloadAppOpenAd().timeout(
        timeout,
        onTimeout: () {
          AppLogger.debug('ADMOB', 'Startup ad not ready within initial ${timeout.inMilliseconds}ms. Continuing app launch; ad will display as soon as ready.');
          return false;
        },
      );
      if (loaded && isAppOpenAdAvailable && _pendingStartupAd) {
        _hasShownStartupAd = true;
        _pendingStartupAd = false;
        return await showAppOpenAdIfAvailable(onDismissed: onDismissed);
      }
    } catch (e) {
      AppLogger.warning('ADMOB', 'Error in showAppOpenAdOnLaunch: $e');
    }

    onDismissed?.call();
    return false;
  }

  /// Displays the preloaded App Open ad if available and not already showing.
  /// Returns `true` if an ad was displayed, `false` otherwise.
  Future<bool> showAppOpenAdIfAvailable({VoidCallback? onDismissed}) async {
    if (!isAppOpenAdAvailable || _isShowingAppOpenAd) {
      preloadAppOpenAd();
      onDismissed?.call();
      return false;
    }

    // Protection anti-spam : cooldown de 10 minutes depuis la dernière pub affichée (tous formats confondus)
    if (_lastAnyAdShowTime != null &&
        DateTime.now().difference(_lastAnyAdShowTime!) < const Duration(minutes: 10)) {
      final remainingSec = const Duration(minutes: 10).inSeconds -
          DateTime.now().difference(_lastAnyAdShowTime!).inSeconds;
      AppLogger.debug('ADMOB', 'AppOpenAd ignored: 10-minute cooldown active since last ad ($remainingSec s remaining).');
      onDismissed?.call();
      return false;
    }

    final completer = Completer<bool>();
    final ad = _appOpenAd!;
    _appOpenAd = null;
    final idImpression = const Uuid().v4();
    _mesurerLeRevenu(ad, idImpression, format: 'app_open', emplacement: 'ouverture');

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (ad) {
        _isShowingAppOpenAd = true;
        recordAdShown();
        MesureDesPubs.impression(format: 'app_open', emplacement: 'ouverture', id: idImpression);
        AppLogger.info('ADMOB', 'AppOpenAd showed full screen content.');
      },
      onAdDismissedFullScreenContent: (ad) {
        AppLogger.debug('ADMOB', 'AppOpenAd dismissed full screen content.');
        _isShowingAppOpenAd = false;
        ad.dispose();
        preloadAppOpenAd();
        onDismissed?.call();
        if (!completer.isCompleted) completer.complete(true);
      },
      onAdFailedToShowFullScreenContent: (ad, AdError error) {
        AppLogger.warning('ADMOB', 'AppOpenAd failed to show: code=${error.code}, message=${error.message}');
        _isShowingAppOpenAd = false;
        ad.dispose();
        preloadAppOpenAd();
        onDismissed?.call();
        if (!completer.isCompleted) completer.complete(false);
      },
    );

    try {
      await ad.show();
      return await completer.future;
    } catch (e, st) {
      AppLogger.error('ADMOB', 'Exception while showing AppOpenAd: $e', e, st);
      _isShowingAppOpenAd = false;
      preloadAppOpenAd();
      onDismissed?.call();
      return false;
    }
  }

  /// Starts listening to app lifecycle changes (onResume) to trigger App Open Ads
  /// when the user brings the app back to the foreground, if user is not premium.
  void startAppLifecycleObservation({required bool Function() isPremium}) {
    _isPremiumChecker = isPremium;
    if (!pubALOuverture || _lifecycleListener != null) return;
    _lifecycleListener = AppLifecycleListener(
      onPause: () {
        _lastPausedTime = DateTime.now();
      },
      onHide: () {
        _lastPausedTime ??= DateTime.now();
      },
      onResume: () {
        AppLogger.debug('ADMOB', 'App resumed from background. Checking AppOpenAd eligibility...');
        final premium = _isPremiumChecker?.call() ?? false;
        if (premium) return;

        // Check how long the app was paused
        final pausedAt = _lastPausedTime;
        _lastPausedTime = null;

        if (pausedAt != null) {
          final backgroundDuration = DateTime.now().difference(pausedAt);
          // Only show ad if the app was backgrounded for at least 30 seconds
          // to avoid showing ads when simply locking/unlocking or quickly switching apps
          if (backgroundDuration < const Duration(seconds: 30)) {
            AppLogger.debug('ADMOB', 'AppOpenAd skipped on resume: in background for only ${backgroundDuration.inSeconds}s (< 30s threshold).');
            return;
          }
        }

        // Multitasking check: Ensure no ad of any kind was shown in the last 10 minutes
        if (_lastAnyAdShowTime != null &&
            DateTime.now().difference(_lastAnyAdShowTime!) < const Duration(minutes: 10)) {
          final remainingSec = const Duration(minutes: 10).inSeconds -
              DateTime.now().difference(_lastAnyAdShowTime!).inSeconds;
          AppLogger.debug('ADMOB', 'AppOpenAd skipped on resume: an ad was shown within the last 10 minutes ($remainingSec s remaining).');
          return;
        }

        showAppOpenAdIfAvailable();
      },
    );
    AppLogger.debug('ADMOB', 'AppLifecycleListener registered for AppOpenAd.');
  }

  /// Disposes the lifecycle listener when tearing down.
  void disposeLifecycleListener() {
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
  }
}
