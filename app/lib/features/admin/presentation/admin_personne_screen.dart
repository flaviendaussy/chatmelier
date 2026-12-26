import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/auth_provider.dart';
import '../data/admin_personnes_service.dart';
import '../domain/admin_personnes.dart';
import '../domain/console_fondateur.dart';
import 'admin_onglets.dart';

/// Une personne : ce qu'elle a fait, jour après jour, et ce qu'elle a demandé au
/// sommelier — questions et réponses.
class AdminPersonneScreen extends ConsumerWidget {
  final Personne personne;
  const AdminPersonneScreen({super.key, required this.personne});

  static Future<void> ouvrir(BuildContext context, Personne p) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminPersonneScreen(personne: p)));

  /// Ouvre la fiche d'une personne vue ailleurs (un retour, une occurrence, une ligne d'économie, l'activation,
  /// 05/12) : cherchée dans la liste des personnes par identifiant, sinon par prénom (opacifié compris, il est
  /// propre à chacun) ; à défaut, une fiche minimale par l'identifiant.
  static Future<void> ouvrirDepuis(BuildContext context, WidgetRef ref, {String? userId, required String prenom}) async {
    Personne? trouvee;
    try {
      final personnes = await ref.read(adminPersonnesProvider.future);
      trouvee = personnes.where((p) => userId != null && p.userId == userId).firstOrNull;
      // Un identifiant précis ne se remplace jamais par un homonyme : le prénom ne sert qu'en mode opacifié.
      if (trouvee == null && userId == null) {
        final memePrenom = personnes.where((p) => p.prenom == prenom).toList();
        if (memePrenom.length == 1) trouvee = memePrenom.single;
      }
    } catch (_) {
      // La liste n'a pas pu se lire : l'identifiant suffit pour ouvrir la fiche.
    }
    trouvee ??= userId == null ? null : Personne(userId: userId, prenom: prenom);
    if (!context.mounted) return;
    if (trouvee == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fiche de « $prenom » introuvable sur cette période.')));
      return;
    }
    await ouvrir(context, trouvee);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = personne;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(p.prenom),
          bottom: const TabBar(tabs: [Tab(text: 'Fil'), Tab(text: 'Conversations')]),
        ),
        body: Column(
          children: [
            const BandeauModeTest(),
            _EnTete(personne: p),
            _AccesBetaPersonne(personne: p),
            const Divider(height: 1),
            Expanded(
              child: TabBarView(
                children: [
                  _Fil(userId: p.userId),
                  _Conversations(userId: p.userId),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EnTete extends StatelessWidget {
  final Personne personne;
  const _EnTete({required this.personne});

  @override
  Widget build(BuildContext context) {
    final p = personne;
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (p.anonyme) 'Compte anonyme',
              if (p.arriveLe != null) 'arrivé le ${dateCourte(p.arriveLe!)}',
              if (p.plateforme != null) p.plateforme!,
              if (p.version != null) p.version!,
            ].join(' · '),
            style: TextStyle(fontSize: 12, color: gris),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Compteur(icone: Icons.wine_bar, valeur: p.degustations, libelle: 'dégustations'),
              Compteur(icone: Icons.inventory_2_outlined, valeur: p.bouteilles, libelle: 'bouteilles'),
              Compteur(icone: Icons.photo_camera_outlined, valeur: p.scansEtiquette, libelle: 'étiquettes'),
              Compteur(icone: Icons.menu_book_outlined, valeur: p.scansCarte, libelle: 'cartes'),
              Compteur(icone: Icons.chat_bubble_outline, valeur: p.messages, libelle: 'questions'),
              Compteur(icone: Icons.groups_outlined, valeur: p.tables, libelle: 'tables'),
              Compteur(icone: Icons.search, valeur: p.recherches, libelle: 'vins cherchés'),
              Compteur(icone: Icons.login, valeur: p.ouvertures, libelle: 'ouvertures'),
              Compteur(icone: Icons.error_outline, valeur: p.erreurs, libelle: 'erreurs', alerte: p.erreurs > 0),
            ],
          ),
        ],
      ),
    );
  }
}

class _Fil extends ConsumerStatefulWidget {
  final String userId;
  const _Fil({required this.userId});

  @override
  ConsumerState<_Fil> createState() => _FilState();
}

class _FilState extends ConsumerState<_Fil> {
  FiltreDuFil _filtre = FiltreDuFil.tout;

  static const _icones = {
    'degustation': (Icons.wine_bar, Color(0xFF8B1E3F)),
    'bouteille': (Icons.inventory_2_outlined, Color(0xFF6D4C41)),
    'question': (Icons.chat_bubble_outline, Color(0xFF1565C0)),
    'chat_carte': (Icons.forum_outlined, Color(0xFF1565C0)),
    'table': (Icons.groups_outlined, Color(0xFF00897B)),
    'retour': (Icons.campaign_outlined, Color(0xFFD4AF37)),
    'scan_carte': (Icons.menu_book_outlined, Color(0xFF5E35B1)),
    'scan_etiquette': (Icons.photo_camera_outlined, Color(0xFF5E35B1)),
    'usage': (Icons.touch_app_outlined, Color(0xFF546E7A)),
    'erreur': (Icons.error_outline, Color(0xFFC62828)),
    'alerte': (Icons.warning_amber_rounded, Color(0xFFEF6C00)),
    // Tout ce que fait la personne, pas seulement ce qu'elle enregistre (072).
    'ouverture': (Icons.login, Color(0xFF546E7A)),
    'recherche': (Icons.search, Color(0xFF5E35B1)),
    'connexion': (Icons.person_outline, Color(0xFF546E7A)),
    'lieu': (Icons.place_outlined, Color(0xFF00897B)),
    'reseau': (Icons.wifi_off, Color(0xFF546E7A)),
    'geste': (Icons.touch_app_outlined, Color(0xFF546E7A)),
  };

  @override
  Widget build(BuildContext context) {
    return ref.watch(adminFilProvider(widget.userId)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => MessageDEchec(erreur: '$e'),
          data: (tous) {
            if (tous.isEmpty) {
              return const Center(child: Text('Rien sur cette période.', style: TextStyle(color: Colors.grey)));
            }
            final evenements = tous.where(_filtre.garde).toList();
            final puces = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  for (final f in FiltreDuFil.values) ...[
                    ChoiceChip(
                      label: Text('${f.libelle} (${tous.where(f.garde).length})'),
                      selected: _filtre == f,
                      onSelected: (_) => setState(() => _filtre = f),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            );
            return ListView.builder(
              padding: const EdgeInsets.only(bottom: 32),
              itemCount: evenements.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return evenements.isEmpty
                      ? Column(children: [
                          puces,
                          const Padding(
                            padding: EdgeInsets.all(32),
                            child: Text('Rien de ce genre sur cette période.', style: TextStyle(color: Colors.grey)),
                          ),
                        ])
                      : puces;
                }
                final i = index - 1;
                final e = evenements[i];
                final jour = e.quand == null ? '—' : dateLongue(e.quand!);
                // Le jour de l'événement d'avant, relu à chaque fois : le constructeur paresseux ne garde rien.
                String jourDe(EvenementDuFil x) => x.quand == null ? '—' : dateLongue(x.quand!);
                final nouveauJour = i == 0 || jour != jourDe(evenements[i - 1]);
                final (icone, couleur) = _icones[e.genre] ?? (Icons.circle_outlined, Colors.grey);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (nouveauJour)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                        child: Text(jour, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ),
                    ListTile(
                      dense: true,
                      leading: Icon(icone, color: couleur, size: 20),
                      title: Text(e.titre, style: const TextStyle(fontSize: 13)),
                      subtitle: Text(
                        [if (e.quand != null) heure(e.quand!), if ((e.detail ?? '').isNotEmpty) e.detail!].join(' · '),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
  }
}

class _Conversations extends ConsumerWidget {
  final String userId;
  const _Conversations({required this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(adminConversationsProvider(userId)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => MessageDEchec(erreur: '$e'),
          data: (messages) {
            if (messages.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Aucune question au sommelier de la cave sur trois mois.\n'
                    'Les questions sur une carte de restaurant sont dans le fil.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              );
            }
            // Du plus ancien au plus récent, comme une conversation se lit.
            final ordre = messages.reversed.toList();
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
              itemCount: ordre.length,
              itemBuilder: (context, i) => _Bulle(message: ordre[i]),
            );
          },
        );
  }
}

class _AccesBetaPersonne extends ConsumerStatefulWidget {
  final Personne personne;
  const _AccesBetaPersonne({required this.personne});

  @override
  ConsumerState<_AccesBetaPersonne> createState() => _AccesBetaPersonneState();
}

class _AccesBetaPersonneState extends ConsumerState<_AccesBetaPersonne> {
  final Set<String> _enCours = <String>{};

  Future<void> _basculer(String code, String titre, bool actif) async {
    if (_enCours.contains(code)) return;
    setState(() => _enCours.add(code));
    try {
      await ref.read(adminPersonnesServiceProvider).definirFonctionnalite(
            widget.personne.userId,
            code,
            actif: actif,
          );
      ref.invalidate(adminFonctionnalitesPersonneProvider(widget.personne.userId));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            actif
                ? '$titre offert à ${widget.personne.prenom}.'
                : '$titre retiré à ${widget.personne.prenom}.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible de modifier l\'accès : $e'),
          backgroundColor: const Color(0xFFC62828),
        ),
      );
    } finally {
      if (mounted) setState(() => _enCours.remove(code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final acces = ref.watch(adminFonctionnalitesPersonneProvider(widget.personne.userId));
    final actifs = acces.valueOrNull ?? const <String>{};
    final nbActifs = actifs.length;

    return ExpansionTile(
      key: const Key('admin_acces_beta_tile'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      dense: true,
      leading: Icon(
        Icons.science_outlined,
        size: 19,
        color: nbActifs > 0 ? const Color(0xFFC9A84C) : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(
        nbActifs > 0 ? 'Accès anticipés ($nbActifs actif${nbActifs > 1 ? 's' : ''})' : 'Accès anticipés (bêta)',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      subtitle: const Text(
        'Offrir ou retirer des fonctionnalités en avant-première',
        style: TextStyle(fontSize: 11.5),
      ),
      children: [
        if (acces.hasError)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              'Migration des accès anticipés non appliquée ou indisponible.',
              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.error),
            ),
          )
        else
          for (final f in FonctionnaliteBeta.toutes)
            SwitchListTile.adaptive(
              key: Key('admin_beta_${f.code}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(f.titre, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: Text(f.description, style: const TextStyle(fontSize: 11.5)),
              value: actifs.contains(f.code),
              onChanged: (acces.isLoading || _enCours.contains(f.code))
                  ? null
                  : (v) => _basculer(f.code, f.titre, v),
            ),
      ],
    );
  }
}

class _Bulle extends StatelessWidget {
  final MessageDeConversation message;
  const _Bulle({required this.message});

  @override
  Widget build(BuildContext context) {
    final m = message;
    final schema = Theme.of(context).colorScheme;
    return Align(
      alignment: m.deLaPersonne ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: m.deLaPersonne ? const Color(0xFF8B1E3F).withValues(alpha: 0.14) : schema.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.contenu, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 4),
            Text(
              [if (m.quand != null) '${dateCourte(m.quand!)} ${heure(m.quand!)}', if (m.cave != null) m.cave!]
                  .join(' · '),
              style: TextStyle(fontSize: 10.5, color: schema.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
