import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/utils/accent_lisible.dart';
import '../../../../shared/utils/langue.dart';
import 'accord_de_l_extrait.dart';
import 'imports_precedents.dart';

/// Avant de choisir une liste : d'où elle peut venir, et les imports ratés à retirer d'abord.
class AccueilDeLImport extends StatelessWidget {
  final String cellarId;

  /// Pourquoi le dernier fichier choisi ne s'est pas lu, et quoi faire.
  final String? souci;
  final VoidCallback onChoisir;
  final VoidCallback onColler;

  const AccueilDeLImport({super.key, required this.cellarId, required this.onChoisir, required this.onColler, this.souci});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.colorScheme.onSurfaceVariant, rouge = accentLisible(context, const Color(0xFF8B1E3F));
    const forme = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14)));
    return LayoutBuilder(
      builder: (context, place) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: place.maxHeight - 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ImportsPrecedents(cellarId: cellarId, rates: true),
              if (souci case final texte?)
                Container(
                  key: const ValueKey('fichier-refuse'),
                  margin: const EdgeInsets.only(bottom: 28),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, size: 20, color: theme.colorScheme.onErrorContainer),
                      const SizedBox(width: 10),
                      Expanded(child: Text(texte, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4))),
                    ],
                  ),
                ),
              Icon(Icons.table_chart_outlined, size: 56, color: rouge),
              const SizedBox(height: 16),
              Text(tr('Toute votre cave en une fois', 'Your whole cellar in one go'),
                  textAlign: TextAlign.center, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(
                tr('Excel, LibreOffice, CSV ou simple texte : l\'app retrouve vos colonnes et reconnaît vos vins. Vous vérifiez la liste avant qu\'elle entre en cave.',
                    'Excel, LibreOffice, CSV or plain text: the app finds your columns and recognises your wines. You check the list before it goes into the cellar.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: gris, height: 1.45),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const ValueKey('choisir-un-fichier'),
                onPressed: onChoisir,
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8B1E3F), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16), shape: forme),
                icon: const Icon(Icons.file_upload_outlined, size: 22),
                label: Text(tr('Choisir un fichier', 'Choose a file'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const ValueKey('coller-une-liste'),
                onPressed: onColler,
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: forme),
                icon: const Icon(Icons.content_paste, size: 20),
                label: Text(tr('Coller une liste', 'Paste a list')),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                key: const Key('excel_vers_vivino'),
                onPressed: () => context.push('/cellar/import-vivino?cellarId=$cellarId'),
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: forme),
                icon: const Icon(Icons.download_for_offline_outlined, size: 20),
                label: Text(tr('J\'ai mon export Vivino', 'I have my Vivino export')),
              ),
              const SizedBox(height: 14),
              Text(
                tr('Avec Google Sheets : Fichier, Télécharger, Microsoft Excel.', 'With Google Sheets: File, Download, Microsoft Excel.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: gris, height: 1.4),
              ),
              const SizedBox(height: 22),
              const AccordDeLExtrait(),
              ImportsPrecedents(cellarId: cellarId, rates: false),
            ],
          ),
        ),
      ),
    );
  }
}

/// Coller sa liste plutôt que d'en faire un fichier : un tableau copié garde ses colonnes, une note ses lignes.
class CollerUneListe extends StatefulWidget {
  const CollerUneListe({super.key});

  static Future<String?> montrer(BuildContext context) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (_) => const CollerUneListe(),
      );

  @override
  State<CollerUneListe> createState() => _CollerUneListeState();
}

class _CollerUneListeState extends State<CollerUneListe> {
  final _texte = TextEditingController();

  @override
  void dispose() {
    _texte.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Coller une liste', 'Paste a list'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            tr('Copiez votre tableau avec ses titres, depuis Excel, Google Sheets, Numbers ou une note. Un vin par ligne.',
                'Copy your table with its headers, from Excel, Google Sheets, Numbers or a note. One wine per line.'),
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('liste-collee'),
            controller: _texte,
            autofocus: true,
            autocorrect: false,
            minLines: 6,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            style: theme.textTheme.bodyMedium,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: tr('Domaine Tempier, Bandol 2019, 6 bouteilles', 'Domaine Tempier, Bandol 2019, 6 bottles'),
            ),
          ),
          const SizedBox(height: 14),
          ValueListenableBuilder(
            valueListenable: _texte,
            builder: (_, valeur, __) => FilledButton(
              key: const ValueKey('lire-la-liste'),
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF8B1E3F), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: valeur.text.trim().length < 4 ? null : () => Navigator.of(context).pop(valeur.text),
              child: Text(tr('Lire cette liste', 'Read this list')),
            ),
          ),
        ],
      ),
    );
  }
}
