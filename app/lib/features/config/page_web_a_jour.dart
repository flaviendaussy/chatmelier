import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../shared/utils/app_logger.dart';
import '../../shared/utils/langue.dart';
import 'recharger_la_page.dart';

/// Une page web laissée ouverte n'apprenait jamais qu'une version plus récente était publiée.
///
/// « Le web se sert toujours de la dernière version » n'est vrai qu'au chargement. Un onglet gardé ouvert se
/// réveille tel quel : du 24 au 29/12, un testeur est resté sur la 1.30.0, avec l'import de cave qui échouait, alors
/// que la version réparée était en ligne. Quand l'onglet revient au premier plan, l'app compare son numéro à celui
/// que le site publie (`version.json`), et propose de recharger. Jamais d'elle-même : une saisie serait perdue.
class PageWebAJour extends StateNotifier<bool> {
  PageWebAJour({this.version = versionApp, bool? surLeWeb, Future<String?> Function()? lire, DateTime Function()? maintenant})
      : _surLeWeb = surLeWeb ?? kIsWeb,
        _lire = lire ?? _lireLeSite,
        _maintenant = maintenant ?? DateTime.now,
        super(false);

  final String version;
  final bool _surLeWeb;
  final Future<String?> Function() _lire;
  final DateTime Function() _maintenant;
  DateTime? _derniere;

  /// Deux retours sur l'onglet dans la même minute ne font pas deux lectures.
  static const entreDeuxLectures = Duration(minutes: 10);

  /// Le build d'une page : « 1.30.0+107-pages » → 107. Nul pour un build de développement.
  static int? build(String version) => switch (RegExp(r'\+(\d+)').firstMatch(version)?.group(1)) {
        final n? => int.tryParse(n),
        _ => null,
      };

  /// Le build que le site publie, d'après son `version.json`.
  static int? buildPublie(String? json) {
    if (json == null) return null;
    try {
      final m = jsonDecode(json);
      return m is Map ? int.tryParse('${m['build_number']}') : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _lireLeSite() async {
    // Le paramètre évite la copie que le navigateur garde.
    final adresse = adresseDuSite().resolve('version.json').replace(queryParameters: {'t': '${DateTime.now().millisecondsSinceEpoch}'});
    final r = await http.get(adresse).timeout(const Duration(seconds: 8));
    return r.statusCode == 200 ? r.body : null;
  }

  Future<void> verifier() async {
    final ici = build(version);
    if (!_surLeWeb || state || ici == null) return;
    final maintenant = _maintenant();
    final avant = _derniere;
    if (avant != null && maintenant.difference(avant) < entreDeuxLectures) return;
    _derniere = maintenant;
    try {
      final publie = buildPublie(await _lire());
      if (!mounted || publie == null || publie <= ici) return;
      AppLogger.info('VERSION', 'Page web en retard : $version ouverte, build $publie publié');
      state = true;
    } catch (_) {/* sans réseau : au prochain retour */}
  }

  void plusTard() => state = false;
}

final pageWebAJourProvider = StateNotifierProvider<PageWebAJour, bool>((ref) => PageWebAJour());

/// « Une nouvelle version est disponible », en haut de tous les onglets d'une page web en retard.
class AvecBandeauNouvelleVersion extends ConsumerStatefulWidget {
  final Widget child;
  const AvecBandeauNouvelleVersion({super.key, required this.child});

  @override
  ConsumerState<AvecBandeauNouvelleVersion> createState() => _AvecBandeauNouvelleVersionState();
}

class _AvecBandeauNouvelleVersionState extends ConsumerState<AvecBandeauNouvelleVersion> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(ref.read(pageWebAJourProvider.notifier).verifier());
  }

  @override
  Widget build(BuildContext context) {
    final enRetard = ref.watch(pageWebAJourProvider);
    // La même forme d'arbre avec et sans bandeau : l'écran du dessous garde son défilement.
    return Column(
      children: [
        if (enRetard) _bandeau(context) else const SizedBox.shrink(),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: enRetard, child: widget.child)),
      ],
    );
  }

  Widget _bandeau(BuildContext context) {
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final fond = sombre ? const Color(0xFF3A1723) : const Color(0xFFF8E7EC);
    final encre = sombre ? const Color(0xFFFFD6E0) : const Color(0xFF6B1530);
    return Material(
      key: const ValueKey('bandeau-nouvelle-version'),
      color: fond,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
          child: Row(
            children: [
              Icon(Icons.system_update_alt, size: 18, color: encre),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Une nouvelle version est disponible', 'A new version is available'),
                  style: TextStyle(fontSize: 12.5, color: encre),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: encre),
                onPressed: rechargerLaPage,
                child: Text(tr('Recharger', 'Reload')),
              ),
              IconButton(
                tooltip: tr('Plus tard', 'Later'),
                icon: Icon(Icons.close, size: 18, color: encre),
                onPressed: () => ref.read(pageWebAJourProvider.notifier).plusTard(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
