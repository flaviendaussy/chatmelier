import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../cellar/domain/bottle.dart';
import '../../cellar/domain/bouteille_ouverte.dart';
import '../../cellar/presentation/choisir_ensemble.dart';
import '../../cellar/presentation/deguster_a_plusieurs.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/widgets/notification_bell_button.dart';
import '../../friends/data/friends_repository.dart';
import '../../friends/domain/user_notification.dart';
import '../../cellar/presentation/cellar_food_pairing_sheet.dart';
import '../../journal/domain/meme_verre.dart';
import '../../journal/domain/tasting_entry.dart';
import '../../journal/presentation/journal_screen.dart' show mesDegustationsProvider;
import '../../journal/data/degustations_ignorees_store.dart';
import '../../journal/domain/degustations_a_noter.dart';
import '../../journal/presentation/tasting_questionnaire_sheet.dart';
import '../../../shared/providers/auth_provider.dart';
import '../../menu_scan/data/recent_menus_store.dart';
import '../../menu_scan/domain/menu_wine.dart';
import '../../menu_scan/presentation/cartes_deja_lues.dart';
import '../../menu_scan/presentation/join_table_sheet.dart';
import '../../rayon_scan/data/rayons_recents_store.dart';
import '../../rayon_scan/domain/rayon_scanne.dart';
import '../../notifications/presentation/noter_une_invitation.dart';
import '../../prise_en_main/presentation/cibles_du_projecteur.dart';

/// L'onglet « Ce soir » (V2.3 · E1) : ce qu'on fait d'un vin ce soir, dehors ou à la maison.
///
/// Trois portes d'abord (24/12) : son nom, une bouteille, une carte. L'écran avait onze entrées de même taille, dont
/// quatre pour photographier : on photographie, et c'est la fiche qui demande si on la boit, l'achète ou la range.
class CeSoirScreen extends ConsumerWidget {
  const CeSoirScreen({super.key});

  static const _bordeaux = Color(0xFF8B1E3F);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // La carte de ce soir se rouvre d'ici ; les plus anciennes, sous « Une carte des vins ».
    final carteDuSoir = (ref.watch(recentMenusProvider).valueOrNull ?? const <ScannedMenu>[])
        .where((c) => DateTime.now().difference(c.scannedAt) < const Duration(hours: 18))
        .firstOrNull;
    // Un rayon scanné dans les 4 dernières heures (en magasin) se rouvre sans rescanner (admin ou accès bêta offert).
    final accesRayon = ref.watch(accesScanRayonProvider).value ?? false;
    final rayonRecent = accesRayon
        ? (ref.watch(rayonsRecentsProvider).valueOrNull ?? const <RayonScanne>[])
            .where((r) => DateTime.now().difference(r.scanneLe) < const Duration(hours: 4))
            .firstOrNull
        : null;
    // Les vins qu'un ami nous invite à noter, et pas encore notés : en tête de l'écran, pas
    // seulement dans la boîte (Flavien, 22/10 : « la notif doit être inratable »).
    final notees = ref.watch(invitationsNoteesProvider).valueOrNull ?? const {};
    final journal = ref.watch(mesDegustationsProvider).valueOrNull ?? const <TastingEntry>[];
    final aNoter = [
      for (final n in ref.watch(userNotificationsProvider).valueOrNull ?? const <UserNotification>[])
        if (n.type == 'invitation_a_noter' &&
            n.data['vin'] is Map &&
            notees[n.id]?.terminee != true &&
            !_dejaNote(n, journal) &&
            DateTime.now().difference(n.createdAt) < const Duration(hours: 18))
          n,
    ];

    // Une cave vide (03/12) : « À la maison » se replie en une ligne. Tant qu'on ne sait pas, rien ne bouge.
    List<Bottle>? cave;
    try {
      cave = ref.watch(bottlesProvider(ref.watch(currentCellarIdProvider))).valueOrNull;
    } catch (_) {
      cave = null; // sans préférences lisibles (un écran isolé) : comme une cave qu'on ne connaît pas encore
    }
    final caveVide = cave != null && !cave.any((b) => b.quantity > 0);
    final entamees = cave == null ? const <EtatBouteilleOuverte>[] : BouteilleOuverte.listerEntamees(cave);
    final ignoreesANoter = ref.watch(degustationsIgnoreesANoterProvider).valueOrNull ?? const <String>{};
    final aNoterMoi = degustationsANoter(
      journal,
      moi: ref.watch(monIdentifiantProvider),
      jours: 14,
      ignorees: ignoreesANoter,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Ce soir', 'Tonight')),
        // La cloche de la boîte, ici aussi (Caro, 22/10).
        actions: const [NotificationBellButton()],
      ),
      // Une colonne plutôt qu'une liste paresseuse : l'écran est court, et « Me montrer » doit
      // pouvoir éclairer une tuile du bas, qu'une liste ne construit qu'en y arrivant (E6).
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final n in aNoter.take(3)) ...[
                  _InvitationANoter(notification: n),
                  const SizedBox(height: 10),
                ],
                if (carteDuSoir != null) ...[
                  _Ligne(
                    key: const ValueKey('rouvrir-la-carte'),
                    icone: Icons.menu_book_outlined,
                    couleur: isDark ? Colors.teal.shade200 : Colors.teal.shade700,
                    titre: tr('Rouvrir « {restaurantName} »', 'Reopen “{restaurantName}”',
                        {'restaurantName': carteDuSoir.restaurantName}),
                    sousTitre: CartesDejaLues.detail(carteDuSoir),
                    fond: isDark ? const Color(0xFF1F2A2A) : const Color(0xFFE8F4F2),
                    onTap: () => context.push('/scan/menu/result', extra: carteDuSoir),
                  ),
                  const SizedBox(height: 10),
                ],
                if (rayonRecent != null) ...[
                  _Ligne(
                    key: const ValueKey('rouvrir-le-rayon'),
                    icone: Icons.storefront_outlined,
                    couleur: accentLisible(context, const Color(0xFFC9A84C)),
                    titre: rayonRecent.nomMagasin != null && rayonRecent.nomMagasin!.trim().isNotEmpty
                        ? tr('Rouvrir le rayon « {m} »', 'Reopen “{m}” shelf', {'m': rayonRecent.nomMagasin!})
                        : tr('Rouvrir le rayon scanné', 'Reopen scanned shelf'),
                    sousTitre: tr('{n} vins analysés', '{n} wines analyzed', {'n': rayonRecent.bouteilles.length}),
                    fond: isDark ? const Color(0xFF28231B) : const Color(0xFFFAF4E4),
                    onTap: () => context.push('/scan/rayon/result', extra: rayonRecent),
                  ),
                  const SizedBox(height: 10),
                ],
                // Pilule discrète si une bouteille est déjà entamée en cave (Cycle 3 · Cave proactive).
                if (entamees.isNotEmpty) ...[
                  _Ligne(
                    key: const ValueKey('bouteille-entamee'),
                    icone: Icons.wine_bar_outlined,
                    couleur: accentLisible(
                      context,
                      entamees.first.estUrgente ? const Color(0xFFC62828) : _bordeaux,
                    ),
                    titre: entamees.first.bouteille.wine?.name ?? tr('Bouteille entamée', 'Opened bottle'),
                    sousTitre: entamees.length > 1
                        ? '${entamees.first.libelleCourt} · ${entamees.length == 2 ? tr('+1 autre', '+1 more') : tr('+{n} autres', '+{n} more', {'n': entamees.length - 1})}'
                        : entamees.first.libelleCourt,
                    fond: isDark ? const Color(0xFF2B1C24) : const Color(0xFFFCEEF2),
                    onTap: () => context.push('/bottle/${entamees.first.bouteille.id}'),
                  ),
                  const SizedBox(height: 10),
                ],
                // Les vins retenus pour être notés plus tard (05/12, « Déguster ») : une ligne discrète.
                if (aNoterMoi.isNotEmpty) ...[
                  _Ligne(
                    key: const ValueKey('vins-a-noter'),
                    icone: Icons.rate_review_outlined,
                    couleur: accentLisible(context, const Color(0xFFE65100)),
                    titre: aNoterMoi.length == 1
                        ? tr('1 vin dégusté à noter', '1 tasted wine to rate')
                        : tr('{n} vins dégustés à noter', '{n} tasted wines to rate', {'n': aNoterMoi.length}),
                    sousTitre: aNoterMoi.length == 1
                        ? (aNoterMoi.first.wineName ?? '')
                        : tr('Dans votre journal', 'In your journal'),
                    fond: isDark ? const Color(0xFF2E2318) : const Color(0xFFFFF3E8),
                    onTap: () => _noterLesVinsRetenus(context, ref, aNoterMoi),
                  ),
                  const SizedBox(height: 10),
                ],
                _ChampDeRecherche(key: CiblesDuProjecteur.chercherUnVin, onTap: () => context.push('/recherche')),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        // La photo d'abord ; la fiche demande ensuite si on la déguste ou si on l'ajoute à sa cave.
                        child: _GrandeTuile(
                          key: CiblesDuProjecteur.vinBuDehors,
                          icone: Icons.wine_bar_outlined,
                          titre: tr('Une bouteille', 'A bottle'),
                          sousTitre: tr('bue, à acheter, à ranger', 'drunk, to buy, to store'),
                          onTap: () => context.push('/scan?mode=consulter'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        // Une carte ou une ardoise : c'est le même scan (22/10).
                        child: _GrandeTuile(
                          key: CiblesDuProjecteur.scannerLaCarte,
                          icone: Icons.menu_book_outlined,
                          titre: tr('Une carte des vins', 'A wine list'),
                          sousTitre: tr('photo, récente, autour', 'photo, recent, nearby'),
                          onTap: () => context.push('/scan/menu'),
                        ),
                      ),
                    ],
                  ),
                ),
                if (accesRayon) ...[
                  const SizedBox(height: 10),
                  _Ligne(
                    key: const ValueKey('scanner-un-rayon'),
                    icone: Icons.storefront_outlined,
                    couleur: accentLisible(context, _bordeaux),
                    titre: tr('Un rayon', 'A wine aisle'),
                    sousTitre: tr('supermarché, caviste — test interne', 'supermarket, wine shop — internal test'),
                    fond: isDark ? const Color(0xFF231D22) : const Color(0xFFFAF6F1),
                    onTap: () => context.push('/scan/rayon'),
                  ),
                ],
                const SizedBox(height: 18),
                _Titre(tr('À la maison', 'At home')),
                if (caveVide)
                  _Ligne(
                    key: const ValueKey('cave-vide'),
                    icone: Icons.inventory_2_outlined,
                    couleur: accentLisible(context, _bordeaux),
                    titre: tr('Votre cave est encore vide', 'Your cellar is still empty'),
                    sousTitre: tr('Ajoutez vos bouteilles : je vous dirai quand les ouvrir, et laquelle avec votre plat',
                        'Add your bottles: I\'ll tell you when to open them, and which one goes with your dish'),
                    fond: isDark ? const Color(0xFF2B1E22) : const Color(0xFFFBF0F2),
                    onTap: () => context.go('/'),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: _Bouton(
                          icone: Icons.liquor_outlined,
                          titre: tr('Ouvrir', 'Open'),
                          explication: tr('Ouvrir une bouteille', 'Open a bottle'),
                          onTap: () => context.push('/checkout'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Bouton(
                          key: CiblesDuProjecteur.platALaMaison,
                          icone: Icons.restaurant_outlined,
                          titre: tr('Mon plat', 'My dish'),
                          explication: tr('Quel vin pour mon plat ?', 'Which wine for my dish?'),
                          onTap: () => _accordDeMaCave(context, ref),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 14),
                // En grand texte, le lien passe à la ligne.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _Titre(tr('À plusieurs', 'Together'), dessous: 0),
                    // Les amis à portée de main (03/12) : leurs goûts servent à table comme à la maison.
                    TextButton(
                      key: const ValueKey('amis-et-proches'),
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => context.push('/friends'),
                      child: Text(tr('Amis & proches', 'Friends & close ones')),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    // Sans bouteille, il n'y a rien à choisir ensemble.
                    if (!caveVide) ...[
                      Expanded(
                        child: _Bouton(
                          icone: Icons.groups_2_outlined,
                          titre: tr('Choisir ensemble', 'Choose together'),
                          explication: tr('Parmi vos bouteilles, avec vos amis : chacun vote sur son téléphone',
                              'From your bottles, with your friends: everyone votes on their phone'),
                          onTap: () async {
                            final (bouteilles, nom) = _maCave(ref);
                            await ChoisirEnsemble.ouvrir(context, ref, bouteilles: bouteilles, nomDeLaCave: nom);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: _Bouton(
                        icone: Icons.qr_code_2,
                        titre: caveVide ? tr('Rejoindre une table', 'Join a table') : tr('Rejoindre', 'Join'),
                        explication: tr('Rejoindre une table avec son code', 'Join a table with its code'),
                        onTap: () => JoinTableSheet.show(context),
                      ),
                    ),
                  ],
                ),
                if (!caveVide) ...[
                  const SizedBox(height: 10),
                  _Bouton(
                    key: const ValueKey('deguster-a-plusieurs'),
                    icone: Icons.wine_bar_outlined,
                    titre: tr('Déguster à plusieurs', 'Taste together'),
                    explication: tr('Chacun note en secret sur son téléphone, puis tout se révèle',
                        'Everyone rates in secret on their phone, then it all comes out'),
                    onTap: () async {
                      final (bouteilles, nom) = _maCave(ref);
                      await DegusterAPlusieurs.ouvrir(context, ref, bouteilles: bouteilles, nomDeLaCave: nom);
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Le vin de cette invitation a déjà sa note au journal, par un autre chemin (la dégustation que
  /// l'ami proposait, acceptée) : on ne le redemande pas.
  /// Un seul vin : son questionnaire ; plusieurs : le journal, où ils attendent en tête.
  static Future<void> _noterLesVinsRetenus(BuildContext context, WidgetRef ref, List<TastingEntry> vins) async {
    if (vins.length > 1) {
      context.go('/journal');
      return;
    }
    final e = vins.single;
    await TastingQuestionnaireSheet.show(
      context,
      wineName: e.wineName ?? '',
      vintage: e.vintage,
      producer: e.producer,
      region: e.region,
      wineType: e.wineType,
      wineGrapes: e.cepages.isEmpty ? null : e.cepages,
      wineId: e.wineId,
      tastingLogId: e.id,
      lieu: e.locationName,
      dejaAuJournal: true,
    );
    ref.invalidate(mesDegustationsProvider);
  }

  static bool _dejaNote(UserNotification n, List<TastingEntry> journal) {
    final vin = n.data['vin'] as Map;
    final annee = vin['millesime'];
    return MemeVerre.dejaAuJournal(journal,
            nom: '${vin['nom'] ?? ''}',
            producteur: vin['producteur']?.toString(),
            millesime: annee is num ? annee.toInt() : int.tryParse('${annee ?? ''}'),
            quand: n.createdAt)
        ?.rating !=
        null;
  }

  void _accordDeMaCave(BuildContext context, WidgetRef ref) {
    final (bouteilles, nom) = _maCave(ref);
    CellarFoodPairingSheet.show(context, bottles: bouteilles, cellarName: nom);
  }

  /// Les bouteilles de la cave choisie, et son nom.
  static (List<Bottle>, String) _maCave(WidgetRef ref) {
    final caveId = ref.read(currentCellarIdProvider);
    final bouteilles = ref.read(bottlesProvider(caveId)).valueOrNull ?? <Bottle>[];
    var nom = tr('Ma cave', 'My cellar');
    for (final item in ref.read(userCellarsProvider).valueOrNull ?? const []) {
      final c = item['cellars'];
      if (c is Map && c['id']?.toString() == caveId) {
        final n = c['name']?.toString() ?? '';
        if (n.isNotEmpty && n != 'Ma Cave' && n != 'My Cellar') nom = n;
        break;
      }
    }
    return (bouteilles, nom);
  }
}

/// « Caro vous invite à noter l'Ungrafted Muscat » : un geste, et les questions.
class _InvitationANoter extends StatelessWidget {
  final UserNotification notification;
  const _InvitationANoter({required this.notification});

  @override
  Widget build(BuildContext context) {
    const bordeaux = Color(0xFF8B1E3F);
    final vin = notification.data['vin'] as Map;
    final ami = notification.actorName?.trim();
    final nomDuVin = '${vin['nom'] ?? ''}${vin['millesime'] != null ? ' ${vin['millesime']}' : ''}';
    return Material(
      color: bordeaux,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => noterUneInvitation(context, notification),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.rate_review_outlined, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (ami == null || ami.isEmpty)
                          ? tr('Un vin à noter', 'A wine to rate')
                          : tr('{ami} vous invite à noter', '{ami} invites you to rate', {'ami': ami}),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    Text(nomDuVin, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 12.5)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: Text(tr('Noter', 'Rate'), style: const TextStyle(color: bordeaux, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Titre extends StatelessWidget {
  final String texte;
  final double dessous;
  const _Titre(this.texte, {this.dessous = 10});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: dessous),
        child: Text(
          texte.toUpperCase(),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.8,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
}

/// Un champ qui n'en est pas un : on le touche, et la recherche s'ouvre en grand, clavier prêt.
class _ChampDeRecherche extends StatelessWidget {
  final VoidCallback onTap;
  const _ChampDeRecherche({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('chercher-un-vin'),
      color: couleurs.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.search, color: couleurs.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Un vin, un domaine, un cépage…', 'A wine, an estate, a grape…'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: couleurs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les deux grandes portes : une bouteille, une carte.
class _GrandeTuile extends StatelessWidget {
  final IconData icone;
  final String titre;
  final String sousTitre;
  final VoidCallback onTap;

  const _GrandeTuile({super.key, required this.icone, required this.titre, required this.sousTitre, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final (fond, bord, encre, accent) = sombre
        ? (const Color(0xFF33202A), const Color(0xFF7D3B57), const Color(0xFFF8DCE6), const Color(0xFFF0A3BF))
        : (const Color(0xFFFBEAF0), const Color(0xFFED93B1), const Color(0xFF72243E), const Color(0xFF993556));
    return Material(
      color: fond,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: bord)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icone, size: 34, color: accent),
              const SizedBox(height: 10),
              Text(titre,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.2, color: encre)),
              const SizedBox(height: 4),
              Text(sousTitre, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.25, color: accent)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un raccourci : une icône et deux mots.
class _Bouton extends StatelessWidget {
  final IconData icone;
  final String titre;

  /// La phrase entière, pour qui appuie longtemps et pour les lecteurs d'écran.
  final String explication;
  final VoidCallback onTap;

  const _Bouton({super.key, required this.icone, required this.titre, required this.explication, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Tooltip(
      message: explication,
      child: Material(
        color: Theme.of(context).cardColor,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12), side: BorderSide(color: couleurs.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
            child: Row(
              children: [
                Icon(icone, size: 22, color: accentLisible(context, const Color(0xFF8B1E3F))),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(titre, maxLines: 2, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.15)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ce qui attend la personne ce soir : une ligne, en tête.
class _Ligne extends StatelessWidget {
  final IconData icone;
  final Color couleur;
  final String titre;
  final String sousTitre;
  final Color fond;
  final VoidCallback onTap;

  const _Ligne({
    super.key,
    required this.icone,
    required this.couleur,
    required this.titre,
    required this.sousTitre,
    required this.fond,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: fond,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icone, size: 20, color: couleur),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    Text(sousTitre,
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
