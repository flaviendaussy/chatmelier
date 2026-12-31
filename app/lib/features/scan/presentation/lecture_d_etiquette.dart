import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/premium_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/services/accord_ia.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../badges/data/compteur_de_scans.dart';
import '../../monetization/admob_service.dart';
import '../../monetization/domain/politique_pub.dart';
import '../../monetization/domain/reglages_de_la_pub.dart';
import '../../monetization/proposer_une_video.dart';
import '../../offline/data/connectivity_service.dart';
import '../../offline/presentation/sync_provider.dart';
import '../data/etiquettes_en_attente.dart';
import '../data/scan_service.dart';
import '../domain/mode_de_scan.dart';
import '../domain/scan_result.dart';
import 'demander_la_couleur.dart';

/// Comment une lecture d'étiquette s'est terminée.
enum IssueDeLecture {
  lue,
  horsLigne,

  /// Pas de réseau, et la photo est gardée : elle se lira à son retour.
  gardee,

  /// La vidéo qui finance la lecture a été déclinée.
  declinee,

  /// La vidéo a été fermée avant la fin : la lecture ne vaut pas.
  interrompue,
  echec,
}

/// Lire une étiquette pour « Consulter » et « Déguster » (05/12), comme l'écran d'ajout : la vidéo quand la
/// politique de la pub la demande (rien tant que la pub est coupée, ni pendant l'inventaire offert), la lecture
/// pendant qu'elle passe, puis la lecture en deux temps — [onLecture] dès que l'étiquette est lue (nom,
/// domaine, millésime), le résultat entier quand la description est arrivée.
class LectureDEtiquette {
  LectureDEtiquette._();

  static Future<({ScanResult? resultat, IssueDeLecture issue, String? erreur})> lire(
    BuildContext context,
    WidgetRef ref, {
    required String imagePath,
    Uint8List? imageBytes,
    required ModeDeScan mode,
    void Function(ScanResult lu)? onLecture,
  }) async {
    // Pris avant tout `await`, comme les autres.
    final attente = ref.read(etiquettesEnAttenteProvider.notifier);
    Future<({ScanResult? resultat, IssueDeLecture issue, String? erreur})> sansReseau() async => (
          resultat: null,
          issue: await attente.garder(octets: imageBytes, chemin: imagePath, mode: mode) ? IssueDeLecture.gardee : IssueDeLecture.horsLigne,
          erreur: null,
        );
    // Lue : consultée, elle n'attend plus ; à ajouter ou à noter, elle attend l'enregistrement.
    void lueALEcran(ScanResult r) => unawaited(mode == ModeDeScan.consulter
        ? attente.ranger(octets: imageBytes, chemin: imagePath)
        : attente.noterLue(r, octets: imageBytes, chemin: imagePath));

    var enLigne = ref.read(isOnlineProvider);
    if (!enLigne) enLigne = await ref.read(connectivityServiceProvider).checkConnection();
    if (!enLigne) return sansReseau();
    if (!context.mounted) return (resultat: null, issue: IssueDeLecture.echec, erreur: null);

    final supabase = ref.read(supabaseProvider);
    final uid = supabase.auth.currentUser?.id;
    final langue = Localizations.localeOf(context).languageCode;
    final premium = ref.read(premiumProvider);
    // Pris avant tout `await` (14/12) : si la personne quitte l'écran pendant les 5-8 s d'analyse,
    // `ref.read` après retour jetait « Cannot use "ref" after the widget was disposed ».
    final compteurScans = ref.read(compteurDeScansProvider.notifier);
    var interrompue = false;
    // Pendant une vidéo, l'étiquette lue attend qu'elle soit validée : rien ne s'affiche sous une vidéo qu'on
    // pourrait fermer (le contournement que l'écran d'ajout ferme déjà).
    var videoValidee = true;
    ScanResult? luEnAttente;
    // La question de la couleur attend la fin de la vidéo : rien ne s'affiche dessous.
    final finDeLaVideo = Completer<void>();
    Future<ScanResult> lecture() => ScanService(supabase).analyzeBottleImage(
          imagePath: imagePath,
          imageBytes: imageBytes,
          languageCode: langue,
          onLecture: (lu) {
            if (interrompue) return;
            if (videoValidee) {
              onLecture?.call(lu);
            } else {
              luEnAttente = lu;
            }
          },
          demanderLaCouleur: (lu) async {
            if (!videoValidee) await finDeLaVideo.future;
            return interrompue || !context.mounted ? null : DemanderLaCouleur.montrer(context, lu);
          },
        );

    try {
      final dejaFaits = await PolitiquePub.scansEtiquette(uid);
      final pub = AdMobService();
      final montrer = ReglagesDeLaPub.pubActive &&
          PolitiquePub.doitMontrer(emplacement: 'scan_etiquette', premium: premium, scansEtiquetteDejaFaits: dejaFaits);
      if (!montrer || !pub.isReady) {
        final r = await lecture();
        unawaited(PolitiquePub.compterUnScanEtiquette(uid));
        unawaited(compteurScans.noterUnScan());
        lueALEcran(r);
        return (resultat: r, issue: IssueDeLecture.lue, erreur: null);
      }

      if (!context.mounted) return (resultat: null, issue: IssueDeLecture.echec, erreur: null);
      final regarder = await ProposerUneVideo.demander(
        context,
        titre: tr('Lire cette étiquette', 'Read this label'),
        explication: tr(
            'Vos {n} premières étiquettes étaient offertes. Au-delà, une courte vidéo finance chaque lecture : pendant qu\'elle passe, Chatmelier lit l\'étiquette.',
            'Your first {n} labels were free. After that, a short video pays for each reading: while it plays, Chatmelier reads the label.',
            {'n': PolitiquePub.scansDInventaireSansPub}),
        renoncer: tr('Annuler', 'Cancel'),
      );
      if (!regarder) return (resultat: null, issue: IssueDeLecture.declinee, erreur: null);

      // La lecture part pendant la vidéo (jamais après) ; seule une vidéo coupée la rend caduque.
      videoValidee = false;
      final enCours = lecture();
      final fin = Completer<void>();
      void finir() {
        if (!fin.isCompleted) fin.complete();
      }

      final montree = await pub.showRewardedAd(
        emplacement: 'scan_etiquette',
        onRewardEarned: finir,
        onAdFailedToShow: finir,
        onAdDismissed: () {
          interrompue = true;
          finir();
        },
      );
      if (!montree) finir();
      await fin.future;
      if (!interrompue) videoValidee = true;
      finDeLaVideo.complete();
      if (interrompue) {
        unawaited(enCours.then((_) {}, onError: (_) {}));
        return (resultat: null, issue: IssueDeLecture.interrompue, erreur: null);
      }
      if (luEnAttente != null) onLecture?.call(luEnAttente!);
      final r = await enCours;
      unawaited(PolitiquePub.compterUnScanEtiquette(uid));
      unawaited(compteurScans.noterUnScan());
      lueALEcran(r);
      return (resultat: r, issue: IssueDeLecture.lue, erreur: null);
    } on EtiquetteSansReseau {
      return sansReseau();
    } catch (e, pile) {
      AppLogger.error('SCAN_LECTURE', 'Lecture d\'étiquette impossible', e, pile);
      final phrase = e is ErreurDite && e.phrase == AccordIa.refus ? AccordIa.refus : messageDErreur(e);
      return (resultat: null, issue: IssueDeLecture.echec, erreur: phrase);
    }
  }

  /// Ce que l'écran dit quand la lecture n'a rien rendu.
  static String explication(IssueDeLecture issue, String? erreur) => switch (issue) {
        IssueDeLecture.horsLigne => tr('Hors ligne : la lecture de l\'étiquette demande du réseau.',
            'Offline: reading the label needs a connection.'),
        IssueDeLecture.gardee => tr('Pas de réseau : la photo est gardée, Chatmelier la lira dès qu\'il revient.',
            'No connection: the photo is saved, Chatmelier will read it as soon as it\'s back.'),
        IssueDeLecture.declinee => tr('Lecture annulée.', 'Reading cancelled.'),
        IssueDeLecture.interrompue => tr('Vidéo interrompue : l\'étiquette n\'a pas été lue.',
            'Video interrupted: the label was not read.'),
        _ => tr('L\'étiquette n\'a pas pu être lue ({e}).', 'The label could not be read ({e}).', {'e': erreur ?? '—'}),
      };
}
