import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/utils/langue.dart';
import '../../sommelier/domain/guest_matcher_engine.dart';
import '../domain/fin_de_soiree.dart';
import '../domain/food_pairing_engine.dart';
import '../domain/menu_table_matcher_engine.dart';
import '../domain/menu_wine.dart';

/// La table en quatre temps (maquette validée par Flavien le 02/12) : les morceaux que l'écran de l'hôte et
/// celui de l'invité partagent, pour qu'ils montrent la même chose — le même choix, le même chiffre, les
/// mêmes lignes « À table », le même « Ce soir, on boit ».

const orDeLaTable = Color(0xFFD4AF37);
const _bordeaux = Color(0xFF8B1E3F);
const _fondHeros = LinearGradient(
  colors: [Color(0xFF3A1526), Color(0xFF1E1925)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// Un visage pour un score sur 100 : se lit d'un coup d'œil, sans chiffre à comparer.
String visageDuScore(num score) => score >= 80 ? '😊' : score >= 65 ? '🙂' : score >= 50 ? '😐' : '😕';

/// Le nom d'un vin, millésime compris quand le nom ne le porte pas déjà.
String nomDuVin(MenuWine w) => w.vintage != null && !w.name.contains('${w.vintage}') ? '${w.name} ${w.vintage}' : w.name;

/// « Rouge · Beaujolais · Gamay » : la couleur, l'appellation (ou la région), deux cépages au plus.
String detailsDuVin(MenuWine w, bool isFr) {
  final couleur = w.isSparkling
      ? trSi(isFr, 'Bulles', 'Sparkling')
      : w.isRose
          ? trSi(isFr, 'Rosé', 'Rosé')
          : w.isWhite
              ? trSi(isFr, 'Blanc', 'White')
              : w.isRed
                  ? trSi(isFr, 'Rouge', 'Red')
                  : null;
  return [
    couleur,
    (w.appellation?.trim().isNotEmpty ?? false) ? w.appellation : w.region,
    if (w.grapes.isNotEmpty) w.grapes.take(2).join(', '),
  ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' · ');
}

String? _couleurPubliee(Object? couleur, bool isFr) => switch (couleur) {
      'red' => trSi(isFr, 'Rouge', 'Red'),
      'white' => trSi(isFr, 'Blanc', 'White'),
      'rose' => trSi(isFr, 'Rosé', 'Rosé'),
      'sparkling' => trSi(isFr, 'Bulles', 'Sparkling'),
      'dessert' => trSi(isFr, 'Liquoreux', 'Sweet'),
      _ => null,
    };

/// Une bouteille telle que l'écran la montre, d'où qu'elle vienne : le moteur (chez l'hôte), ou le
/// résultat que l'hôte a publié (chez l'invité, qui affiche ce chiffre-là sans rien recalculer).
class ChoixAffiche {
  final String cle;
  final String nom;
  final String? prix;
  final String details;
  final int accord;
  final bool apogee;
  final String raison;

  /// Comme le journal : red, white, rose, sparkling, dessert (le radar s'ouvre sur sa famille).
  final String? couleur;

  /// Prénom → score sur 100, dans l'ordre de la table.
  final List<(String, int)> scores;
  final List<String> alertes;

  /// Les alertes que la raison ne dit pas déjà (le moteur y glisse la première).
  Iterable<String> get alertesHorsRaison => alertes.where((a) => !raison.contains(a));

  const ChoixAffiche({
    required this.cle,
    required this.nom,
    required this.accord,
    this.prix,
    this.details = '',
    this.apogee = false,
    this.raison = '',
    this.couleur,
    this.scores = const [],
    this.alertes = const [],
  });

  factory ChoixAffiche.duMoteur(MenuTableMatchResult m, {required bool isFr, required String? Function(String id) nomDe}) {
    final w = m.menuWine;
    return ChoixAffiche(
      cle: w.cacheKey,
      nom: nomDuVin(w),
      prix: w.bottlePrice != null ? w.formaterPrix(w.bottlePrice!) : null,
      details: detailsDuVin(w, isFr),
      accord: m.harmonyScore.round(),
      apogee: w.maturite == 'inPeak',
      raison: m.consensusRationale,
      couleur: couleurPourLeJournal(w),
      scores: [
        for (final e in m.guestScores.entries)
          if (nomDe(e.key) case final nom?) (nom, e.value.round()),
      ],
      alertes: m.aversionAlerts,
    );
  }

  /// Une ligne du podium publié par l'hôte (`ResultatDeTable.publier`), ou `null` si elle est illisible.
  static ChoixAffiche? publie(Map<String, dynamic> p, {required bool isFr, required String langue, List<MenuWine> carte = const []}) {
    final cle = p['cle']?.toString();
    final nom = p['nom']?.toString();
    final accord = p['accord'];
    if (cle == null || nom == null || nom.trim().isEmpty || accord is! num) return null;
    final w = carte.where((v) => v.cacheKey == cle).firstOrNull;
    final millesime = p['millesime'];
    final raisons = p['raisons'];
    final scores = p['scores'];
    return ChoixAffiche(
      cle: cle,
      nom: w != null ? nomDuVin(w) : (millesime != null && !nom.contains('$millesime') ? '$nom $millesime' : nom),
      prix: p['prix']?.toString(),
      details: w != null ? detailsDuVin(w, isFr) : (_couleurPubliee(p['couleur'], isFr) ?? ''),
      accord: accord.round(),
      apogee: w?.maturite == 'inPeak',
      raison: (raisons is Map ? raisons[langue]?.toString() : null) ?? p['raison']?.toString() ?? '',
      couleur: p['couleur']?.toString() ?? (w == null ? null : couleurPourLeJournal(w)),
      scores: [
        if (scores is Map)
          for (final e in scores.entries)
            if (e.value is num) (e.key.toString(), (e.value as num).round()),
      ],
    );
  }
}

class PastilleDeTable extends StatelessWidget {
  final String texte;
  final Color couleur;
  const PastilleDeTable(this.texte, {super.key, this.couleur = orDeLaTable});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: couleur.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
        child: Text(texte, style: TextStyle(color: couleur, fontWeight: FontWeight.bold, fontSize: 12)),
      );
}

/// La bouteille mise en avant : nom et prix (le nom se replie, le prix reste), couleur et appellation,
/// « 71 % d'accord », la raison en une phrase, un visage par convive. [action] : le bouton de l'hôte.
class CarteHerosDuChoix extends StatelessWidget {
  final ChoixAffiche choix;
  final bool isFr;
  final bool cave;
  final Widget? action;

  /// Sous la carte de l'invité, à la place du bouton : qui valide.
  final String? pied;

  const CarteHerosDuChoix({super.key, required this.choix, required this.isFr, this.cave = false, this.action, this.pied});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: _fondHeros,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: orDeLaTable),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(choix.nom, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
              ),
              if (choix.prix != null) ...[
                const SizedBox(width: 10),
                Text(choix.prix!, style: const TextStyle(color: orDeLaTable, fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ],
          ),
          if (choix.details.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(choix.details, style: const TextStyle(color: Colors.white60, fontSize: 12))),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              PastilleDeTable(trSi(isFr, '{n} % d\'accord', '{n}% match', {'n': choix.accord})),
              if (cave && choix.apogee) PastilleDeTable(trSi(isFr, 'À son apogée', 'At its peak'), couleur: const Color(0xFF66BB6A)),
            ]),
          ),
          if (choix.raison.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(choix.raison, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.35)),
            ),
          if (choix.scores.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (nom, score) in choix.scores)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFF2A2232), borderRadius: BorderRadius.circular(999)),
                    child: Text('${visageDuScore(score)} $nom $score', style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
              ],
            ),
          ],
          for (final alerte in choix.alertesHorsRaison)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('⚠ $alerte', style: const TextStyle(color: Color(0xFFFFB74D), fontSize: 11, height: 1.3)),
            ),
          if (action != null) ...[const SizedBox(height: 14), SizedBox(width: double.infinity, child: action)],
          if (action == null && pied != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(pied!, style: const TextStyle(color: Colors.white54, fontSize: 12, fontStyle: FontStyle.italic)),
            ),
        ],
      ),
    );
  }
}

/// « Le choix de la table » : la carte héros, qui change en glissant quand le classement change
/// (immobile si le téléphone coupe les animations), puis les autres choix repliés.
class LeChoixDeLaTable extends StatelessWidget {
  final ChoixAffiche heros;
  final bool isFr;
  final bool cave;
  final String? budget;
  final Widget? action;
  final String? pied;
  final Widget? autres;

  const LeChoixDeLaTable({
    super.key,
    required this.heros,
    required this.isFr,
    this.cave = false,
    this.budget,
    this.action,
    this.pied,
    this.autres,
  });

  @override
  Widget build(BuildContext context) {
    final animer = !MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                cave
                    ? trSi(isFr, 'La bouteille de la table', 'The table\'s bottle')
                    : trSi(isFr, 'Le choix de la table', 'The table\'s choice'),
                style: const TextStyle(color: orDeLaTable, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1.1),
              ),
            ),
            if (budget != null && budget!.trim().isNotEmpty) ...[
              const SizedBox(width: 8),
              PastilleDeTable(budget!),
            ],
          ],
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: animer ? const Duration(milliseconds: 450) : Duration.zero,
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (enfant, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(sizeFactor: animation, alignment: Alignment.topCenter, child: enfant),
          ),
          child: KeyedSubtree(
            key: ValueKey(heros.cle),
            child: CarteHerosDuChoix(choix: heros, isFr: isFr, cave: cave, action: action, pied: pied),
          ),
        ),
        if (autres != null) autres!,
      ],
    );
  }
}

/// « Autres choix (n) », replié : les autres bouteilles, « À deux bouteilles », l'avis vin par vin.
class AutresChoixDeLaTable extends StatelessWidget {
  final int n;
  final bool isFr;
  final List<Widget> enfants;

  const AutresChoixDeLaTable({super.key, required this.n, required this.isFr, required this.enfants});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        iconColor: orDeLaTable,
        collapsedIconColor: Colors.white54,
        title: Text(trSi(isFr, 'Autres choix ({n})', 'Other choices ({n})', {'n': n}), style: const TextStyle(color: Colors.white70, fontSize: 13)),
        children: enfants,
      ),
    );
  }
}

/// Une autre bouteille, en petit : nom, prix, accord, la raison, un visage par convive. [action] : celui de l'hôte.
class CarteAutreChoix extends StatelessWidget {
  final ChoixAffiche choix;
  final bool isFr;
  final Widget? action;
  const CarteAutreChoix({super.key, required this.choix, required this.isFr, this.action});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F1626),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(choix.nom, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
              ),
              if (choix.prix != null) ...[
                const SizedBox(width: 8),
                Text(choix.prix!, style: const TextStyle(color: orDeLaTable, fontWeight: FontWeight.bold)),
              ],
            ],
          ),
          if (choix.details.isNotEmpty) Text(choix.details, style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
          const SizedBox(height: 6),
          PastilleDeTable(trSi(isFr, '{n} % d\'accord', '{n}% match', {'n': choix.accord})),
          if (choix.raison.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(choix.raison, maxLines: 4, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.3)),
            ),
          for (final alerte in choix.alertesHorsRaison)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('⚠ $alerte', style: const TextStyle(color: Color(0xFFFFB74D), fontSize: 11, height: 1.3)),
            ),
          if (choix.scores.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  for (final (nom, score) in choix.scores)
                    Text('${visageDuScore(score)} $nom $score', style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                ],
              ),
            ),
          if (action != null) Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(top: 6), child: action)),
        ],
      ),
    );
  }
}

/// « À deux bouteilles », telle que l'hôte l'a publiée.
class PhraseDeLaPaire extends StatelessWidget {
  final String phrase;
  final bool isFr;
  const PhraseDeLaPaire({super.key, required this.phrase, required this.isFr});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF241B2D),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: orDeLaTable.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('🍷🍷 ${trSi(isFr, 'À deux bouteilles', 'With two bottles')}',
                style: const TextStyle(color: orDeLaTable, fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 4),
            Text(phrase, style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.3)),
          ],
        ),
      );
}

/// Le temps 4, pour toute la table : « Ce soir, on boit » et un gros bouton pour noter.
class CeSoirOnBoit extends StatelessWidget {
  final List<VinChoisi> vins;
  final Map<String, double> notes;
  final bool isFr;
  final bool cave;

  /// L'hôte, dans sa cave : il débouche la bouteille (ce qui la sort du stock) avant de la noter.
  final bool deboucher;
  final ValueChanged<VinChoisi> onNoter;

  /// Seul l'hôte revient sur le choix.
  final VoidCallback? onChangerDAvis;

  const CeSoirOnBoit({
    super.key,
    required this.vins,
    required this.notes,
    required this.isFr,
    required this.onNoter,
    this.cave = false,
    this.deboucher = false,
    this.onChangerDAvis,
  });

  String _libelle(VinChoisi v) {
    final note = notes[v.cle];
    if (note != null) {
      return trSi(isFr, 'Noté {n}/10', 'Rated {n}/10', {'n': note % 1 == 0 ? note.toStringAsFixed(0) : note.toStringAsFixed(1)});
    }
    return deboucher ? trSi(isFr, 'Déboucher et noter', 'Open and rate') : trSi(isFr, 'Noter ce vin', 'Rate this wine');
  }

  @override
  Widget build(BuildContext context) {
    final forme = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return Container(
      key: const ValueKey('ce-soir'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(gradient: _fondHeros, borderRadius: BorderRadius.circular(18), border: Border.all(color: orDeLaTable)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(cave ? trSi(isFr, 'Ce soir, on ouvre', 'Tonight we open') : trSi(isFr, 'Ce soir, on boit', 'Tonight we drink'),
              style: const TextStyle(color: orDeLaTable, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1.1)),
          for (final (i, v) in vins.indexed) ...[
            SizedBox(height: i == 0 ? 6 : 16),
            Text(v.libelle,
                style: TextStyle(color: Colors.white, fontSize: i == 0 ? 20 : 16, fontWeight: FontWeight.w800, height: 1.2)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: i == 0
                  ? FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: _bordeaux, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: forme),
                      onPressed: () => onNoter(v),
                      icon: Icon(notes[v.cle] == null ? Icons.star_rate_rounded : Icons.check_circle_rounded),
                      label: Text(_libelle(v), style: const TextStyle(fontWeight: FontWeight.bold)),
                    )
                  : OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: orDeLaTable, side: const BorderSide(color: orDeLaTable), padding: const EdgeInsets.symmetric(vertical: 12), shape: forme),
                      onPressed: () => onNoter(v),
                      icon: Icon(notes[v.cle] == null ? Icons.star_rate_rounded : Icons.check_circle_rounded, size: 18),
                      label: Text(_libelle(v)),
                    ),
            ),
          ],
          if (onChangerDAvis != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white60),
                onPressed: onChangerDAvis,
                child: Text(trSi(isFr, 'Changer d\'avis', 'Change our mind')),
              ),
            ),
        ],
      ),
    );
  }
}

/// « Arthur vient d'arriver à table ».
class BandeauDArrivee extends StatelessWidget {
  final String texte;
  const BandeauDArrivee(this.texte, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('arrivee'),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: orDeLaTable.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: orDeLaTable),
        ),
        child: Row(children: [
          const Icon(Icons.waving_hand_rounded, color: orDeLaTable, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(texte, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13))),
        ]),
      );
}

/// L'en-tête du bloc « À table (n) » : le radar de la table, et inviter.
class EnTeteATable extends StatelessWidget {
  final int n;
  final bool isFr;
  final VoidCallback onRadar;
  final VoidCallback? onInviter;

  const EnTeteATable({super.key, required this.n, required this.isFr, required this.onRadar, this.onInviter});

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(foregroundColor: orDeLaTable, visualDensity: VisualDensity.compact);
    return Row(
      children: [
        Expanded(
          child: Text(trSi(isFr, 'À table ({n})', 'At the table ({n})', {'n': n}),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
        ),
        TextButton.icon(
          key: const ValueKey('voir-le-radar'),
          style: style,
          onPressed: onRadar,
          icon: const Icon(Icons.radar_rounded, size: 18),
          label: Text(trSi(isFr, 'Radar', 'Radar')),
        ),
        if (onInviter != null)
          TextButton.icon(
            key: const ValueKey('inviter'),
            style: style,
            onPressed: onInviter,
            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
            label: Text(trSi(isFr, 'Inviter', 'Invite')),
          ),
      ],
    );
  }
}

/// Ce qu'on peut faire d'une ligne : rien, la modifier (la sienne), ou ouvrir son menu (l'hôte, sur un autre).
enum GesteDeLaLigne { aucun, modifier, menu }

/// Une ligne « À table » : avatar, prénom, ses goûts en mots, son plat. Halo doré à son arrivée,
/// puis un badge « Nouveau » quelques secondes. Un crayon discret sur la sienne, un ⋮ chez l'hôte : on voit
/// qu'on peut la toucher (03/12).
class LigneDeConvive extends StatelessWidget {
  final GuestProfile convive;
  final String nom;
  final bool isFr;
  final bool moi;
  final bool halo;
  final bool nouveau;
  final VoidCallback? onTap;
  final GesteDeLaLigne geste;

  const LigneDeConvive({
    super.key,
    required this.convive,
    required this.nom,
    required this.isFr,
    this.moi = false,
    this.halo = false,
    this.nouveau = false,
    this.onTap,
    this.geste = GesteDeLaLigne.aucun,
  });

  @override
  Widget build(BuildContext context) {
    final plat = convive.plat;
    final animer = !MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: animer ? const Duration(milliseconds: 600) : Duration.zero,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: halo ? orDeLaTable.withValues(alpha: 0.16) : const Color(0xFF1F1626),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: halo ? orDeLaTable : Colors.white12, width: halo ? 1.5 : 1),
      ),
      // Le fond est celui de la ligne (halo compris) : un Material transparent garde les effets du toucher.
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          onTap: onTap,
          leading: CircleAvatar(
            radius: 17,
            backgroundColor: _bordeaux,
            child: Text(nom.isNotEmpty ? nom[0].toUpperCase() : '?',
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  moi ? trSi(isFr, '{nom} (vous)', '{nom} (you)', {'nom': nom}) : nom,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              if (nouveau) ...[
                const SizedBox(width: 6),
                PastilleDeTable(trSi(isFr, 'Nouveau', 'New')),
              ],
            ],
          ),
          subtitle: Text(
            convive.neBoitPas ? trSi(isFr, 'Ne boit pas ce soir', 'Not drinking tonight') : GuestProfile.archetypeAffiche(convive.archetype, isFr),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (plat != null) Text(FoodPairingEngine.emoji(plat), style: const TextStyle(fontSize: 20)),
              if (geste == GesteDeLaLigne.modifier)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(Icons.edit_outlined, size: 18, color: Colors.white54,
                      semanticLabel: trSi(isFr, 'Mes goûts et mon plat', 'My tastes and my dish')),
                )
              else if (geste == GesteDeLaLigne.menu)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Icon(Icons.more_vert_rounded, size: 20, color: Colors.white54,
                      semanticLabel: trSi(isFr, 'Options', 'Options')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les arrivées à table, pour l'hôte comme pour l'invité : à chaque lecture du serveur, un prénom jamais
/// vu (après la première lecture) s'annonce — bandeau ~3 s et vibration, halo doré ~1,5 s, « Nouveau » ~4 s.
mixin ArriveesALaTable<T extends StatefulWidget> on State<T> {
  final Set<String> _enHalo = {};
  final Set<String> _nouveaux = {};
  final List<Timer> _minuteries = [];
  Timer? _finDeLAnnonce;
  String? _annonce;
  Set<String>? _connus;

  String? get annonceDArrivee => _annonce;
  bool enHalo(String nom) => _enHalo.contains(nom.trim().toLowerCase());
  bool estNouveau(String nom) => _nouveaux.contains(nom.trim().toLowerCase());

  /// À chaque sondage : la table telle que le serveur la voit. La première lecture ne fait que
  /// mémoriser (ceux qui étaient déjà là ne « viennent » pas d'arriver), même vide ; [moi] ne s'annonce pas.
  void noterLesConvives(Iterable<String> noms, {required bool isFr, Iterable<String> moi = const []}) {
    final lus = {for (final n in noms) n.trim().toLowerCase(): n.trim()};
    final connus = _connus;
    _connus = {...?connus, ...lus.keys};
    if (connus == null) return;
    final exclus = {for (final m in moi) m.trim().toLowerCase()};
    for (final e in lus.entries) {
      if (!connus.contains(e.key) && !exclus.contains(e.key)) annoncerLArrivee(e.value, isFr: isFr);
    }
  }

  /// Un prénom qu'on a assis soi-même (un ami, à la main) : il est déjà là, il ne s'annonce pas.
  void dejaConnu(String nom) => (_connus ??= {}).add(nom.trim().toLowerCase());

  void annoncerLArrivee(String nom, {required bool isFr}) {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    final cle = nom.trim().toLowerCase();
    setState(() {
      _enHalo.add(cle);
      _nouveaux.add(cle);
      _annonce = trSi(isFr, '{nom} vient d\'arriver à table', '{nom} just joined the table', {'nom': nom.trim()});
    });
    _finDeLAnnonce?.cancel();
    _finDeLAnnonce = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _annonce = null);
    });
    _minuteries
      ..removeWhere((m) => !m.isActive)
      ..add(Timer(const Duration(milliseconds: 1500), () {
        if (mounted) setState(() => _enHalo.remove(cle));
      }))
      ..add(Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _nouveaux.remove(cle));
      }));
  }

  @override
  void dispose() {
    _finDeLAnnonce?.cancel();
    for (final m in _minuteries) {
      m.cancel();
    }
    super.dispose();
  }
}
