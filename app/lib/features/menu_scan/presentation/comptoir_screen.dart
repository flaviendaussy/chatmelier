import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/services/sondage_espace.dart';
import '../../../shared/utils/app_logger.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../../shared/widgets/note_sur_dix.dart';
import '../../../shared/widgets/stylized_chatmelier_qr.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../data/degustation_en_cours.dart';
import '../data/menu_table_session_manager.dart';
import '../data/table_session_service.dart';
import '../domain/comptoir.dart';
import '../domain/fin_de_soiree.dart';
import '../domain/menu_wine.dart';
import 'note_d_un_geste_sheet.dart';
import '../../../shared/utils/usage.dart';
import 'fond_de_table.dart';

/// Le comptoir à plusieurs (V2.3 · J4) : autour d'une ardoise, chacun note chaque verre
/// d'un geste sur son téléphone, et le comptoir dit à la fin qui a aimé quoi.
///
/// Même primitive que la table : une session au code court, que les amis rejoignent par
/// le QR (page invité légère) ; les notes voyagent dans le profil de chacun
/// (`GuestProfile.verres`). Chaque note entre aussi au journal de celui qui l'a donnée.
class ComptoirScreen extends ConsumerStatefulWidget {
  final ScannedMenu ardoise;

  /// Un comptoir déjà ouvert par quelqu'un d'autre, que l'on rejoint (l'invité qui a l'app, 03/12) ;
  /// nul : on ouvre le sien.
  final String? codeExistant;

  /// Le prénom sous lequel on est déjà assis à ce comptoir (« Rejoindre une table »).
  final String? nomAssis;

  /// La dégustation que l'hôte reprend : même code, même place, mêmes notes.
  final DegustationEnCours? reprise;

  const ComptoirScreen({super.key, required this.ardoise, this.codeExistant, this.nomAssis, this.reprise});

  @override
  ConsumerState<ComptoirScreen> createState() => _ComptoirScreenState();
}

class _ComptoirScreenState extends ConsumerState<ComptoirScreen> {
  static const _or = Color(0xFFD4AF37);

  String? _code;
  bool _ouverture = true;

  /// L'hôte, assis à son propre comptoir, avec ses notes.
  GuestProfile? _moi;
  List<GuestProfile> _convives = const [];
  SondageEspace? _sondage;
  bool _connexionPerdue = false;

  /// Une dégustation à plusieurs, chez soi (31/12) : les notes se cachent jusqu'à la révélation.
  bool get _degustation => widget.ardoise.notesCachees;
  bool get _hote => widget.codeExistant == null;

  /// L'hôte note ses propres bouteilles : elles entrent à son journal en sortant de sa cave.
  bool get _mesBouteilles => _hote && widget.ardoise.cave;
  late final Set<String> _sorties = {...?widget.reprise?.sorties};
  bool _revelation = false;

  /// La table ouverte : réessayer après une coupure n'en ouvre pas une seconde.
  TableOuverte? _table;

  /// Une note partie pendant une coupure (une cave capte mal) repart dès que la table répond.
  bool _aRenvoyer = false;

  /// Le verre → sa dégustation au journal : changer de note corrige celle-là.
  final _auJournal = <String, String>{};

  @override
  void initState() {
    super.initState();
    Usage.trace('comptoir');
    WidgetsBinding.instance.addPostFrameCallback((_) => _ouvrir());
  }

  @override
  void dispose() {
    _sondage?.arreter();
    super.dispose();
  }

  Future<void> _ouvrir() async {
    final service = ref.read(tableSessionServiceProvider);
    try {
      final code = widget.codeExistant ??
          widget.reprise?.code ??
          (_table ??= await service.ouvrir(restaurantName: widget.ardoise.restaurantName, menu: widget.ardoise)).code;
      final moi = await _sAsseoir(code);
      if (!mounted) return;
      setState(() {
        _code = code;
        _moi = moi;
        _ouverture = false;
      });
      _garder();
      _sondage = SondageEspace(
        etiquette: 'Comptoir $code',
        tache: _rafraichir,
        surAlerte: (alerte) {
          if (mounted) setState(() => _connexionPerdue = alerte);
        },
      )..demarrer();
    } catch (e) {
      AppLogger.warning('COMPTOIR', widget.codeExistant == null ? 'Ouverture du comptoir impossible : $e' : 'Comptoir ${widget.codeExistant} injoignable : $e');
      if (mounted) setState(() => _ouverture = false);
    }
  }

  /// L'hôte pourra revenir à cette dégustation si l'app se ferme.
  void _garder() {
    final code = _code;
    final moi = _moi;
    final fin = _table?.expireLe ?? widget.reprise?.expireLe;
    if (!_degustation || !_hote || code == null || moi == null || fin == null) return;
    unawaited(DegustationEnCours(code: code, nom: moi.name, carte: widget.ardoise, expireLe: fin, sorties: {..._sorties}).garder());
  }

  /// L'hôte s'assoit sous son prénom et avec son vrai palais, comme à table.
  Future<GuestProfile> _sAsseoir(String code) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final profils = await conteneur.read(tasteProfilesListProvider.future);
    final principal = profils.firstWhere((p) => p.isPrimary, orElse: () => profils.first);
    final userId = conteneur.read(currentUserProvider)?.id;
    final compte = userId == null ? null : await conteneur.read(authRepositoryProvider).getProfile(userId);
    final dejaAssis = (widget.reprise?.nom ?? widget.nomAssis)?.trim();
    final prenom = dejaAssis != null && dejaAssis.isNotEmpty
        ? dejaAssis
        : (compte?.displayName.trim().isNotEmpty ?? false)
            ? compte!.displayName.trim()
            : principal.name;
    final service = conteneur.read(tableSessionServiceProvider);
    // Sa place, s'il en a déjà une (03/12) : ses verres notés, « Je ne bois pas », son plat restent.
    final place = await TableSessionService.placeDe(service, code, prenom);
    // Déjà assis (« Rejoindre une table », un lien) : on reprend sa place telle quelle, sans se rasseoir
    // une seconde fois par-dessus.
    if (place != null && dejaAssis != null && dejaAssis.isNotEmpty) return place;
    // Reprise sans retrouver sa place : le réseau manque, ou la table est finie. S'y rasseoir effacerait ses notes.
    if (widget.reprise != null) throw const TableSessionException(EchecDeTable.introuvable, 'place non retrouvée');
    final moi = TableSessionService.avecLaPlace(GuestProfile.fromTasteProfile(principal).copie(name: prenom), place)!;
    await service.rejoindre(code: code, nom: prenom, profil: moi);
    return moi;
  }

  Future<bool> _rafraichir() async {
    final code = _code;
    if (code == null) return false;
    final lus = await ref.read(tableSessionServiceProvider).lireConvives(code);
    if (lus == null) return false;
    if (mounted) setState(() => _convives = lus);
    if (_aRenvoyer) await _envoyerMaPlace();
    return true;
  }

  /// Les convives tels qu'affichés : ceux du serveur, et l'hôte avec ses dernières notes
  /// même avant le prochain passage du sondage.
  List<GuestProfile> get _autour {
    final moi = _moi;
    if (moi == null) return _convives;
    return [
      moi,
      for (final c in _convives)
        if (c.name.toLowerCase() != moi.name.toLowerCase()) c,
    ];
  }

  Future<void> _noter(MenuWine vin) async {
    final moi = _moi;
    final donnee = await NoteDUnGesteSheet.show(
      context,
      vin: VinChoisi.depuisLaCarte(vin),
      restaurant: widget.ardoise.restaurantName,
      convives: _lesAutres,
      auJournal: !_mesBouteilles,
      note: moi?.verres[vin.cacheKey],
      idDegustation: _auJournal[vin.cacheKey],
    );
    if (donnee == null || moi == null || !mounted) return;
    if (donnee.idDegustation case final id?) _auJournal[vin.cacheKey] = id;
    final avecLaNote = moi.copie(verres: {...moi.verres, vin.cacheKey: donnee.note});
    setState(() => _moi = avecLaNote);
    if (await _envoyerMaPlace()) _sondage?.relancer();
  }

  Future<bool> _envoyerMaPlace() async {
    final moi = _moi;
    final code = _code;
    if (moi == null || code == null || !mounted) return false;
    try {
      await ref.read(tableSessionServiceProvider).rejoindre(code: code, nom: moi.name, profil: moi);
      _aRenvoyer = false;
      return true;
    } catch (e) {
      _aRenvoyer = true;
      AppLogger.warning('COMPTOIR', 'Notes non transmises au comptoir $code : $e');
      return false;
    }
  }

  List<String> get _lesAutres => [for (final c in _autour) if (c.name != _moi?.name) c.name];

  /// Tout se révèle ensemble, chez chacun, au prochain passage du sondage (six secondes au plus).
  Future<void> _reveler(List<String> enRetard) async {
    final moi = _moi;
    final code = _code;
    if (moi == null || code == null || _revelation) return;
    if (enRetard.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Révéler maintenant ?', 'Reveal now?')),
          content: Text(tr('Il manque encore des notes de {noms}.', 'Some ratings are still missing from {noms}.', {'noms': enRetard.join(', ')})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Attendre', 'Wait'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Révéler', 'Reveal'))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _revelation = true);
    try {
      final revelee = (_moi ?? moi).copie(revele: true);
      await ref.read(tableSessionServiceProvider).rejoindre(code: code, nom: revelee.name, profil: revelee);
      Usage.trace('degustation_revelee');
      if (mounted) setState(() => _moi = revelee.copie(verres: _moi?.verres));
      _sondage?.relancer();
    } catch (e) {
      AppLogger.warning('COMPTOIR', 'Révélation non transmise ($code) : $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Les notes n\'ont pas pu être révélées : vérifiez la connexion et réessayez.',
              'The ratings could not be revealed: check your connection and try again.')),
        ));
      }
    } finally {
      if (mounted) setState(() => _revelation = false);
    }
  }

  /// La bouteille de l'hôte sort de sa cave et entre à son journal, avec sa note et ses convives déjà mis.
  Future<void> _sortirDeLaCave(MenuWine vin) async {
    final note = _moi?.verres[vin.cacheKey];
    final sortie = await context.push<bool>('/checkout?bottleId=${vin.id}&retour=1${note == null ? '' : '&note=$note'}', extra: _lesAutres);
    if (sortie != true || !mounted) return;
    setState(() => _sorties.add(vin.id));
    _garder();
  }

  /// Notées ce soir, et pas encore sorties de la cave : leur note n'est pas au journal.
  List<MenuWine> get _aSortir => !_mesBouteilles
      ? const []
      : [for (final v in widget.ardoise.wines) if ((_moi?.verres.containsKey(v.cacheKey) ?? false) && !_sorties.contains(v.id)) v];

  Future<void> _quitter() async {
    final n = _aSortir.length;
    final partir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Quitter la dégustation ?', 'Leave the tasting?')),
        content: Text(n > 1
            ? tr('{n} bouteilles notées ne sont pas encore sorties de votre cave : vos notes ne seront pas au journal.',
                '{n} rated bottles are still in your cellar: your ratings will not be in your journal.', {'n': n})
            : tr('Une bouteille notée n\'est pas encore sortie de votre cave : votre note ne sera pas au journal.',
                'One rated bottle is still in your cellar: your rating will not be in your journal.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Quitter', 'Leave'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Rester', 'Stay'))),
        ],
      ),
    );
    if (partir == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _aSortir.isEmpty,
        onPopInvokedWithResult: (parti, _) {
          if (!parti) unawaited(_quitter());
        },
        child: FondDeTable(builder: _ecran),
      );

  /// Où en sont les notes, tant qu'elles sont cachées ; l'hôte les révèle d'ici.
  Widget _attente(BilanDuComptoir bilan) {
    final a = BilanDuComptoir.avancement(bilan, _autour);
    final enRetard = [
      for (final c in _autour)
        if (!c.neBoitPas && bilan.verres.any((v) => !v.notes.containsKey(c.name))) c.name,
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF2A1A22),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _or.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(Icons.visibility_off_outlined, color: _or, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('{n} notes sur {total}', '{n} of {total} ratings', {'n': a.donnees, 'total': a.attendues}),
                style: const TextStyle(color: _or, fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            _hote
                ? tr('Personne ne voit les notes des autres. Révélez-les quand tout le monde a goûté.',
                    'Nobody sees the others\' ratings. Reveal them once everyone has tasted.')
                : tr('Personne ne voit les notes des autres. L\'hôte les révèle à la fin.',
                    'Nobody sees the others\' ratings. The host reveals them at the end.'),
            style: const TextStyle(color: Colors.white70, height: 1.35),
          ),
          if (_hote) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('reveler-les-notes'),
              style: FilledButton.styleFrom(
                backgroundColor: _or,
                foregroundColor: const Color(0xFF2B1D0E),
                disabledBackgroundColor: Colors.white12,
                disabledForegroundColor: Colors.white54,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _revelation || !bilan.verres.any((v) => v.notes.length >= 2) ? null : () => unawaited(_reveler(enRetard)),
              icon: const Icon(Icons.visibility_outlined),
              label: Text(tr('Révéler les notes', 'Reveal the ratings')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ecran(BuildContext context) {
    final bilan = BilanDuComptoir.dresser(widget.ardoise.wines, _autour);
    final visibles = BilanDuComptoir.notesVisibles(widget.ardoise, _autour);
    final phrases = visibles ? bilan.enPhrases(degustation: _degustation) : const <String>[];
    final code = _code;
    final lien = code == null ? '' : MenuTableSessionManager.buildQrUrl(sessionId: code, menu: widget.ardoise, code: code);
    return Scaffold(
      backgroundColor: const Color(0xFF140F1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF140F1A),
        foregroundColor: Colors.white,
        title: Text(_degustation
            ? widget.ardoise.restaurantName
            : tr('Le comptoir · {bar}', 'The bar · {bar}', {'bar': widget.ardoise.restaurantName})),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (_connexionPerdue)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                        _degustation
                            ? tr('Connexion perdue avec la dégustation.', 'Lost the connection to the tasting.')
                            : tr('Connexion perdue avec le comptoir.', 'Lost the connection to the bar.'),
                        style: const TextStyle(color: Colors.orangeAccent)),
                  ),
                  TextButton(onPressed: () => _sondage?.relancer(), child: Text(tr('Réessayer', 'Try again'))),
                ],
              ),
            ),
          if (_ouverture)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (code == null) ...[
            Text(
              _degustation
                  ? tr('La dégustation n\'a pas pu s\'ouvrir : vérifiez la connexion et réessayez.',
                      'The tasting could not be opened: check your connection and try again.')
                  : tr('Le comptoir n\'a pas pu s\'ouvrir : vérifiez la connexion et réessayez.',
                      'The bar could not be opened: check your connection and try again.'),
              style: const TextStyle(color: Colors.white70),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: _or),
                onPressed: () {
                  setState(() => _ouverture = true);
                  unawaited(_ouvrir());
                },
                icon: const Icon(Icons.refresh),
                label: Text(tr('Réessayer', 'Try again')),
              ),
            ),
          ]
          // Révélées, les notes prennent la place du QR : plus personne n'a à rejoindre.
          else if (!_degustation || !visibles) ...[
            Center(
              child: StylizedChatmelierQr(
                sessionId: code,
                title: _degustation
                    ? tr('DÉGUSTATION À PLUSIEURS', 'GROUP TASTING')
                    : tr('LE COMPTOIR CHATMELIER', 'CHATMELIER BAR'),
                icon: _degustation ? Icons.wine_bar_rounded : Icons.local_bar_rounded,
                customUrl: lien,
                shareMessage: _degustation
                    ? tr('Rejoins la dégustation sur Chatmelier et note les vins avec nous ! Code : {code} — {lien}',
                        'Join the tasting on Chatmelier and rate the wines with us! Code: {code} — {lien}', {'code': code, 'lien': lien})
                    : tr('Rejoins le comptoir sur Chatmelier pour noter les verres avec nous ! Code : {code} — {lien}',
                        'Join the bar on Chatmelier and rate the glasses with us! Code: {code} — {lien}', {'code': code, 'lien': lien}),
                shareSubject: _degustation
                    ? tr('Dégustation Chatmelier — code {code}', 'Chatmelier tasting — code {code}', {'code': code})
                    : tr('Comptoir Chatmelier — code {code}', 'Chatmelier bar — code {code}', {'code': code}),
                size: 200,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Chacun scanne le code, et note chaque verre d\'un geste.', 'Everyone scans the code and rates each glass in one tap.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 16),
          if (phrases.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: const Color(0xFF2A1A22),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _or),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Qui a aimé quoi', 'Who liked what'),
                      style: const TextStyle(color: _or, fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 6),
                  for (final p in phrases)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(p, style: const TextStyle(color: Colors.white, height: 1.35)),
                    ),
                ],
              ),
            ),
          if (!visibles && code != null) _attente(bilan),
          for (final v in bilan.verres) _carteDuVerre(v, visibles),
        ],
      ),
    );
  }

  Widget _carteDuVerre(VerreDuComptoir v, bool visibles) {
    final moi = _moi;
    final maNote = moi?.verres[v.vin.cacheKey];
    final autres = {
      for (final e in v.notes.entries)
        if (e.key != moi?.name) e.key: e.value,
    };
    final prix = v.vin.glassPrices.isNotEmpty
        ? '${v.vin.formaterPrix(v.vin.glassPrices.first.price)}/${v.vin.glassPrices.first.format}'
        : (v.vin.bottlePrice != null ? v.vin.formaterPrix(v.vin.bottlePrice!) : '');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F1626),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _or.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  BilanDuComptoir.nomDuVin(v.vin),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              if (prix.isNotEmpty) Text(prix, style: const TextStyle(color: _or, fontWeight: FontWeight.bold)),
            ],
          ),
          if (v.vin.producer.trim().isNotEmpty)
            Text(v.vin.producer, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          if (autres.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final e in autres.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFF2A1E33), borderRadius: BorderRadius.circular(20)),
                    child: Text(visibles ? VerreDuComptoir.noteDe(e.key, e.value) : '✓ ${e.key}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: maNote != null
                ? TextButton(
                    // Sortie de la cave, sa note est au journal : c'est là qu'elle se change.
                    onPressed: _sorties.contains(v.vin.id) ? null : () => _noter(v.vin),
                    child: Text(
                        _sorties.contains(v.vin.id)
                            ? surDix(maNote)
                            : tr('{note} · changer', '{note} · change', {'note': surDix(maNote)}),
                        style: const TextStyle(color: _or, fontWeight: FontWeight.bold)),
                  )
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _or,
                      side: const BorderSide(color: _or),
                    ),
                    onPressed: _code == null ? null : () => _noter(v.vin),
                    child: Text(tr('Le noter d\'un geste', 'Rate it in one tap')),
                  ),
          ),
          if (_mesBouteilles && maNote != null)
            Align(
              alignment: Alignment.centerLeft,
              child: _sorties.contains(v.vin.id)
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Text(tr('✓ Sortie de votre cave', '✓ Out of your cellar'),
                          style: const TextStyle(color: Colors.white60, fontSize: 13)),
                    )
                  : TextButton.icon(
                      key: ValueKey('sortir-${v.vin.id}'),
                      style: TextButton.styleFrom(foregroundColor: Colors.white70),
                      onPressed: () => unawaited(_sortirDeLaCave(v.vin)),
                      icon: const Icon(Icons.outbox_outlined, size: 18),
                      label: Text(tr('Sortir de ma cave', 'Take out of my cellar')),
                    ),
            ),
        ],
      ),
    );
  }
}
