import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/taste_profile_service.dart';
import '../domain/taste_profile.dart';
import 'taste_profile_radar_screen.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/accent_lisible.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/valeurs_rangees.dart';
import '../../../shared/widgets/libere_a_la_fermeture.dart';

class TasteProfilesDialog extends ConsumerStatefulWidget {
  const TasteProfilesDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const TasteProfilesDialog(),
    );
  }

  @override
  ConsumerState<TasteProfilesDialog> createState() => _TasteProfilesDialogState();
}

class _TasteProfilesDialogState extends ConsumerState<TasteProfilesDialog> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final profilesAsync = ref.watch(tasteProfilesListProvider);
    String? rawName;
    try {
      final user = ref.watch(supabaseProvider).auth.currentUser;
      rawName = (user?.userMetadata?['display_name'] as String?)?.trim();
    } catch (_) {}
    // Sans nom renseigné, « Moi » tout court : jamais un prénom inventé.
    final userDisplayName = (rawName != null && rawName.isNotEmpty) ? rawName : '';

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B1622) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withAlpha(80),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.people_alt_outlined, color: Color(0xFF8B1E3F), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Profils de Goût & Co-Dégustateurs', 'Taste Profiles & Tasting Buddies'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      tr('Le Chatmelier personnalise ses conseils pour vous et vos proches', 'Chatmelier tailors its advice to you and the people you drink with'),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Spider Chart CTA Button
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF8B1E3F).withAlpha(20),
                foregroundColor: accentLisible(context, const Color(0xFF8B1E3F)),
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.area_chart_outlined, size: 20),
              label: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    tr('Courbes de goût', 'Taste curves'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const Icon(Icons.arrow_forward_ios, size: 12),
                ],
              ),
              onPressed: () {
                TasteProfileRadarScreen.show(context);
              },
            ),
          ),
          const Divider(height: 1),
          const SizedBox(height: 12),

          Expanded(
            child: profilesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text(tr('Erreur: {err}', 'Error: {err}', {'err': err}))),
              data: (profiles) {
                return ListView.builder(
                  itemCount: profiles.length,
                  itemBuilder: (context, index) {
                    final profile = profiles[index];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: profile.isPrimary
                              ? const Color(0xFF8B1E3F).withValues(alpha: 0.5)
                              : theme.dividerColor.withValues(alpha: 0.2),
                          width: profile.isPrimary ? 1.5 : 1.0,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: profile.isPrimary
                                      ? const Color(0xFF8B1E3F)
                                      : const Color(0xFFD4AF37),
                                  radius: 18,
                                  child: Text(
                                    profile.isPrimary && userDisplayName.isNotEmpty
                                        ? userDisplayName[0].toUpperCase()
                                        : (profile.name.isNotEmpty ? profile.name[0].toUpperCase() : '?'),
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            profile.isPrimary
                                                ? (userDisplayName.isEmpty
                                                    ? tr("Moi", "Me")
                                                    : '${tr("Moi", "Me")} ($userDisplayName)')
                                                : profile.name,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                          ),
                                          if (profile.isPrimary) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF8B1E3F).withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                tr('Principal', 'Main'),
                                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F))),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      if (profile.notes.isNotEmpty)
                                        Text(
                                          profile.notes,
                                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(tooltip: tr('Modifier', 'Edit'), 
                                  icon: const Icon(Icons.edit_outlined, size: 20),
                                  onPressed: () => _showEditProfileSheet(profile),
                                ),
                                if (!profile.isPrimary)
                                  IconButton(tooltip: tr('Supprimer', 'Delete'), 
                                    icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                                    onPressed: () async {
                                      final conteneur = ProviderScope.containerOf(context, listen: false);
                                      final service = conteneur.read(tasteProfileServiceProvider);
                                      await service.deleteProfile(profile.id);
                                      conteneur.invalidate(tasteProfilesListProvider);
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (profile.favoriteTypes.isNotEmpty || profile.favoriteRegions.isNotEmpty) ...[
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  ...valeursAfficheesUniques(profile.favoriteTypes).map((t) => _buildTag(t, const Color(0xFF8B1E3F))),
                                  ...valeursAfficheesUniques(profile.favoriteRegions).map((r) => _buildTag(r, const Color(0xFFD4AF37))),
                                  ...valeursAfficheesUniques(profile.favoriteGrapes).map((g) => _buildTag(g, const Color(0xFF2E7D32))),
                                ],
                              ),
                            ],
                            if (profile.dislikedCharacteristics.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(Icons.thumb_down_alt_outlined, size: 14, color: Colors.red),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      tr('Évite : {liste}', 'Avoids: {liste}', {'liste': valeursAfficheesUniques(profile.dislikedCharacteristics).join(', ')}),
                                      style: const TextStyle(fontSize: 11.5, color: Colors.red),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () => TasteProfileRadarScreen.show(context, initialProfileId: profile.id),
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    const Icon(Icons.area_chart_outlined, size: 15, color: Color(0xFF8B1E3F)),
                                    const SizedBox(width: 6),
                                    Text(
                                      tr('Voir ses courbes de goût', 'See their taste curves'),
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: accentLisible(context, const Color(0xFF8B1E3F))),
                                    ),
                                    const Spacer(),
                                    const Icon(Icons.arrow_forward_ios, size: 10, color: Color(0xFF8B1E3F)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF8B1E3F),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(tr('Ajouter un profil', 'Add a profile'), style: const TextStyle(fontWeight: FontWeight.bold)),
              onPressed: () => _showEditProfileSheet(null),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }

  Future<void> _showEditProfileSheet(TasteProfile? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    final typesCtrl = TextEditingController(text: existing?.favoriteTypes.join(', ') ?? '');
    final regionsCtrl = TextEditingController(text: existing?.favoriteRegions.join(', ') ?? '');
    final grapesCtrl = TextEditingController(text: existing?.favoriteGrapes.join(', ') ?? '');
    final dislikesCtrl = TextEditingController(text: existing?.dislikedCharacteristics.join(', ') ?? '');

    await showDialog(
      context: context,
      builder: (ctx) => LibereALaFermeture(
        controleurs: [nameCtrl, notesCtrl, typesCtrl, regionsCtrl, grapesCtrl, dislikesCtrl],
        child: AlertDialog(
          title: Text(existing == null ? tr('Nouveau profil', 'New profile') : '${tr("Modifier", "Edit")} ${existing.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: tr('Prénom / Nom *', 'First / Last Name *'), hintText: tr('ex. Papa, Maman…', 'e.g. Dad, Mom…')),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: typesCtrl,
                  decoration: InputDecoration(
                    labelText: tr('Types & Couleurs préférés (séparés par virgule)', 'Preferred Types & Colors (comma-separated)'),
                    hintText: tr('ex: Blanc sec, Rosé de Provence, Champagne', 'e.g. Dry white, Provence rosé, Champagne'),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: regionsCtrl,
                  decoration: InputDecoration(
                    labelText: tr('Régions & Terroirs aimés', 'Favorite Regions & Terroirs'),
                    hintText: tr('ex: Bourgogne, Rhône, Loire, Provence', 'e.g. Burgundy, Rhône, Loire, Provence'),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: grapesCtrl,
                  decoration: InputDecoration(
                    labelText: tr('Cépages favoris', 'Favorite Grape Varieties'),
                    hintText: 'ex: Pinot Noir, Chardonnay, Syrah',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dislikesCtrl,
                  decoration: InputDecoration(
                    labelText: tr("Ce qu'il / elle n'aime pas", "Dislikes / Aversions"),
                    hintText: tr('ex: Trop tannique, Boisé excessif', 'e.g. Too tannic, excessive oak'),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: tr('Notes & style général', 'Notes & general style'),
                    hintText: tr('ex: Aime les vins frais et fruités pour l\'apéritif...', 'e.g. Loves fresh and fruity wines for aperitif...'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Annuler', 'Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF8B1E3F),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final conteneur = ProviderScope.containerOf(context, listen: false);
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;

                List<String> parseList(String text) =>
                    text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

                final service = conteneur.read(tasteProfileServiceProvider);
                if (existing != null) {
                  await service.updateProfile(
                    existing.copyWith(
                      name: name,
                      favoriteTypes: parseList(typesCtrl.text),
                      favoriteRegions: parseList(regionsCtrl.text),
                      favoriteGrapes: parseList(grapesCtrl.text),
                      dislikedCharacteristics: parseList(dislikesCtrl.text),
                      notes: notesCtrl.text.trim(),
                    ),
                  );
                } else {
                  await service.addProfile(
                    name: name,
                    favoriteTypes: parseList(typesCtrl.text),
                    favoriteRegions: parseList(regionsCtrl.text),
                    favoriteGrapes: parseList(grapesCtrl.text),
                    dislikedCharacteristics: parseList(dislikesCtrl.text),
                    notes: notesCtrl.text.trim(),
                  );
                }

                conteneur.invalidate(tasteProfilesListProvider);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(tr('Enregistrer', 'Save')),
            ),
          ],
        ),
      ),
    );
  }
}
