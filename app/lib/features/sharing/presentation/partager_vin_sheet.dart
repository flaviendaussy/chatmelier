import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../../shared/providers/supabase_provider.dart';
import '../../../shared/utils/langue.dart';
import '../domain/vin_partage.dart';

/// Feuille modale pour partager un vin avec un ami (par lien universel Chatmelier).
///
/// L'ami peut enregistrer le vin en 1 tap dans sa liste d'envies s'il a l'app, ou consulter
/// la fiche sur la page web légère avec un lien vers l'app / la webapp s'il ne l'a pas.
class PartagerVinSheet extends ConsumerStatefulWidget {
  final VinPartage vin;

  const PartagerVinSheet({super.key, required this.vin});

  /// Ouvre la feuille en pré-remplissant automatiquement le prénom de l'expéditeur connecté.
  static Future<void> montrer(BuildContext context, WidgetRef ref, {required VinPartage vin}) async {
    String? prenom = vin.partagePar;
    if (prenom == null || prenom.isEmpty) {
      try {
        final user = ref.read(supabaseProvider).auth.currentUser;
        final metaName = (user?.userMetadata?['display_name'] ??
                user?.userMetadata?['full_name'] ??
                user?.userMetadata?['name'])
            ?.toString()
            .trim();
        if (metaName != null && metaName.isNotEmpty) {
          prenom = metaName.split(RegExp(r'\s+')).first;
        }
      } catch (_) {}
    }
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PartagerVinSheet(vin: vin.copyWith(partagePar: prenom)),
    );
  }

  @override
  ConsumerState<PartagerVinSheet> createState() => _PartagerVinSheetState();
}

class _PartagerVinSheetState extends ConsumerState<PartagerVinSheet> {
  static const _bordeaux = Color(0xFF8B1E3F);
  static const _or = Color(0xFFD4AF37);

  late final TextEditingController _msgCtrl;
  late bool _inclureNote;
  late bool _inclureMillesime;

  @override
  void initState() {
    super.initState();
    _msgCtrl = TextEditingController(text: widget.vin.message ?? '');
    _inclureNote = widget.vin.note != null;
    _inclureMillesime = widget.vin.millesime != null;
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  VinPartage get _vinPrepare {
    final msg = _msgCtrl.text.trim();
    return widget.vin.copyWith(
      effacerMillesime: !_inclureMillesime,
      effacerNote: !_inclureNote,
      message: msg.isEmpty ? null : msg,
      effacerMessage: msg.isEmpty,
    );
  }

  Color _couleurType(String type) => switch (VinPartage.normaliserType(type)) {
        'white' => const Color(0xFFD4AF37),
        'rose' => const Color(0xFFD87A96),
        'sparkling' => const Color(0xFFE0C26B),
        'sweet' => const Color(0xFFC98B2B),
        'orange' => const Color(0xFFD47A37),
        _ => _bordeaux,
      };

  Future<void> _partager() async {
    final v = _vinPrepare;
    Navigator.of(context).pop();
    await Share.share(
      v.textePartage(),
      subject: tr('Découverte vin : {titre}', 'Wine discovery: {titre}', {'titre': v.titreComplet}),
    );
  }

  Future<void> _copierLien() async {
    final v = _vinPrepare;
    await Clipboard.setData(ClipboardData(text: v.lienWeb()));
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Lien du vin copié dans le presse-papiers.', 'Wine link copied to clipboard.'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final v = _vinPrepare;
    final accent = _couleurType(v.type);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1A1520) : const Color(0xFFFAF6F0),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: _or.withValues(alpha: 0.3)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  tr('Partager ce vin avec un ami', 'Share this wine with a friend'),
                  style: GoogleFonts.playfairDisplay().copyWith(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 12),

                // Carte d'aperçu du vin partagé
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF241D2D) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _or.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 6,
                        height: 62,
                        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(4)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v.titreComplet,
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            if (v.producteur != null)
                              Text(
                                v.producteur!,
                                style: theme.textTheme.bodyMedium?.copyWith(color: _or, fontWeight: FontWeight.w600),
                              ),
                            if (v.origine.isNotEmpty)
                              Text(
                                v.origine,
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                              ),
                            if (v.note != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                '★ ${aUneDecimale(v.note!)}/10',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _or),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Options rapides
                if (widget.vin.note != null || widget.vin.millesime != null)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (widget.vin.millesime != null)
                        FilterChip(
                          selected: _inclureMillesime,
                          label: Text(tr('Millésime {y}', 'Vintage {y}', {'y': '${widget.vin.millesime}'})),
                          onSelected: (sel) => setState(() => _inclureMillesime = sel),
                        ),
                      if (widget.vin.note != null)
                        FilterChip(
                          selected: _inclureNote,
                          label: Text(tr('Ma note ({n}/10)', 'My rating ({n}/10)', {'n': aUneDecimale(widget.vin.note!)})),
                          onSelected: (sel) => setState(() => _inclureNote = sel),
                        ),
                    ],
                  ),

                const SizedBox(height: 10),
                TextField(
                  key: const Key('partager_vin_message'),
                  controller: _msgCtrl,
                  maxLength: 240,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: tr('Un petit mot (optionnel)', 'A quick note (optional)'),
                    hintText: tr('Ex. Superbe sur un magret, à goûter absolument !', 'E.g. Amazing with duck breast, must try!'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    isDense: true,
                  ),
                ),

                const SizedBox(height: 6),
                Text(
                  tr(
                    'Votre ami pourra l\'enregistrer dans sa liste d\'envies en 1 geste — même sans l\'app (via la page web Chatmelier).',
                    'Your friend can save it to their wishlist in 1 tap — even without the app (via the Chatmelier web page).',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('partager_vin_copier'),
                        onPressed: _copierLien,
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: Text(tr('Copier le lien', 'Copy link')),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        key: const Key('partager_vin_envoyer'),
                        onPressed: _partager,
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: Text(tr('Partager le vin', 'Share wine')),
                        style: FilledButton.styleFrom(
                          backgroundColor: _bordeaux,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 46),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
