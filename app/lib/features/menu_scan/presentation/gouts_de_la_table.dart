import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../auth/data/carte_des_gouts_providers.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/domain/carte_des_gouts.dart';
import '../../auth/domain/courbe_de_gout.dart';
import '../../auth/domain/palais.dart';
import '../../auth/domain/taste_profile.dart';
import '../../auth/presentation/widgets/choix_de_famille.dart';
import '../../auth/presentation/widgets/courbes_de_gout.dart';
import '../../friends/data/friends_repository.dart' show friendsListProvider, palaisDesAmisProvider, vinsGoutesDUnAmiProvider;
import '../../journal/domain/tasting_entry.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';

/// Les goûts de la table (24/12, à la place de son radar) : une courbe par convive et, en doré, ce qui plaît à
/// tous — pour les rouges ou pour les blancs (par défaut, la couleur du vin recommandé). Toucher un prénom le
/// cache ou le remontre ; seul, sa courbe se remplit.
class GoutsDeLaTable extends ConsumerStatefulWidget {
  final List<GuestProfile> convives;
  final String? idLecteur;
  final String Function(GuestProfile) nomAffiche;
  final bool blancsParDefaut;

  const GoutsDeLaTable({
    super.key,
    required this.convives,
    required this.nomAffiche,
    this.idLecteur,
    this.blancsParDefaut = false,
  });

  static Future<void> show(
    BuildContext context, {
    required List<GuestProfile> convives,
    required String Function(GuestProfile) nomAffiche,
    String? idLecteur,
    bool blancsParDefaut = false,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => GoutsDeLaTable(convives: convives, nomAffiche: nomAffiche, idLecteur: idLecteur, blancsParDefaut: blancsParDefaut),
      );

  @override
  ConsumerState<GoutsDeLaTable> createState() => _GoutsDeLaTableState();
}

class _GoutsDeLaTableState extends ConsumerState<GoutsDeLaTable> {
  /// Le préfixe des amis assis par l'hôte (`guest_ami_<compte>`) : on sait à qui demander ses vins goûtés.
  static const _prefixeAmi = 'guest_ami_';

  late String _famille = widget.blancsParDefaut ? FamillesDeVins.blanc : FamillesDeVins.rouge;

  /// Qui ne boit pas ce soir ne compte pas dans ce qui plaît à tous.
  late final List<GuestProfile> _convives = [for (final g in widget.convives) if (!g.neBoitPas) g];
  final Set<String> _caches = {};

  /// La couleur d'une personne suit sa place à table, montrée ou non. La mienne reste la mienne.
  Color _couleurDe(GuestProfile g) {
    final autres = [for (final c in _convives) if (c.id != widget.idLecteur) c];
    return CouleursDesConvives.de(context, g.id == widget.idLecteur ? 0 : autres.indexOf(g) + 1);
  }

  /// Son palais : le sien pour soi, même assis sans profil (l'invité qui a rejoint avec ses curseurs a quand
  /// même un compte et un journal) ; celui qu'il a apporté sinon.
  TasteProfile? _profilDe(GuestProfile g) {
    if (g.tasteProfile != null) return g.tasteProfile;
    if (g.id == widget.idLecteur) {
      final profils = ref.watch(tasteProfilesListProvider).valueOrNull ?? const <TasteProfile>[];
      return profils.where((p) => p.isPrimary).firstOrNull;
    }
    // Un ami venu par le QR ou le code (03/12) : la table ne porte que ses curseurs ; son palais d'ami
    // donne ses plages, et ses vins goûtés dessinent sa courbe.
    final compte = _compteDUnAmi(g);
    if (compte == null) return null;
    final amis = ref.watch(palaisDesAmisProvider).valueOrNull ?? const <TasteProfile>[];
    return amis.where((p) => p.friendUserId == compte).firstOrNull;
  }

  /// Le compte d'un ami : assis par l'hôte (`guest_ami_<compte>`), ou venu par le QR sous le prénom d'un ami
  /// de la liste. Le serveur ne rend ses vins qu'à ses amis : un homonyme ne voit rien de plus.
  String? _compteDUnAmi(GuestProfile g) {
    if (g.id == widget.idLecteur) return null;
    if (g.id.startsWith(_prefixeAmi) && g.id.length > _prefixeAmi.length) return g.id.substring(_prefixeAmi.length);
    final nom = g.name.trim().toLowerCase();
    final amis = ref.watch(friendsListProvider).valueOrNull ?? const [];
    final memes = [for (final f in amis) if (f.displayName.trim().toLowerCase() == nom) f];
    return memes.length == 1 ? memes.single.friendUserId : null;
  }

  /// Sa carte des goûts : pour soi, son journal ; pour un ami, ses vins goûtés partagés. Nulle sinon.
  Map<String, AxeDeLaCarte>? _carteDe(GuestProfile g, TasteProfile profil) {
    if (g.id == widget.idLecteur) return ref.watch(maCarteDesGoutsProvider(_famille));
    final compte = _compteDUnAmi(g);
    if (compte == null) return null;
    final journal = ref.watch(vinsGoutesDUnAmiProvider(compte)).valueOrNull ?? const <TastingEntry>[];
    return journal.isEmpty ? null : CarteDesGouts.pour(profil, _famille, journal);
  }

  JeuDeCourbes _jeuDe(GuestProfile g) {
    final nom = widget.nomAffiche(g);
    final profil = _profilDe(g);
    if (profil != null) return JeuDeCourbes.duProfil(profil, _famille, nom: nom, couleur: _couleurDe(g), carte: _carteDe(g, profil));
    // Un invité sans compte : ses curseurs, ses aversions.
    return JeuDeCourbes(nom: nom, couleur: _couleurDe(g), courbes: CourbeDeGout.toutes(g.palaisPour(_famille), evite: g.dislikedCharacteristics));
  }

  void _basculer(String id, int montres) => setState(() {
        if (!_caches.remove(id) && montres > 1) _caches.add(id);
      });

  @override
  Widget build(BuildContext context) {
    final fr = Langue.estFr;
    final theme = Theme.of(context);
    final montres = [for (final g in _convives) if (!_caches.contains(g.id)) g];
    final jeux = [for (final g in montres) _jeuDe(g)];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(trSi(fr, 'Les goûts de la table', 'The table\'s tastes'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: ChoixDeFamille(famille: _famille, onChanged: (f) => setState(() => _famille = f)),
            ),
            if (_convives.length > 1) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in _convives)
                    FilterChip(
                      key: ValueKey('montrer-${g.id}'),
                      avatar: CircleAvatar(radius: 6, backgroundColor: _couleurDe(g)),
                      label: Text(widget.nomAffiche(g)),
                      selected: !_caches.contains(g.id),
                      showCheckmark: false,
                      selectedColor: _couleurDe(g).withValues(alpha: 0.2),
                      labelStyle: TextStyle(color: _caches.contains(g.id) ? theme.disabledColor : accentLisible(context, _couleurDe(g))),
                      onSelected: (_) => _basculer(g.id, montres.length),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            CourbesDeGout(
              jeux: jeux,
              colonnes: 2,
              complement: LegendeDesCourbes(jeux: jeux, avecNoms: false),
            ),
            const SizedBox(height: 12),
            Text(
              jeux.length > 1
                  ? trSi(fr, 'Un trait par convive : plus c\'est haut, plus ça lui plaît.', 'One line per guest: the higher it is, the more they like it.')
                  : trSi(fr, 'Plus la courbe est haute, plus ça lui plaît.', 'The higher the curve, the more it pleases.'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
