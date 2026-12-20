import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../shared/utils/langue.dart';
import '../data/atlas_providers.dart';
import '../domain/atlas_models.dart';
import '../domain/atlas_projection.dart';
import 'atlas_painter.dart';

/// Carte aperçu cliquable « Mon Atlas » affichée dans les Statistiques : montre la
/// silhouette en direct du planisphère gratté et ouvre la mappemonde plein écran en 1 tap.
class AtlasPreviewCard extends ConsumerWidget {
  const AtlasPreviewCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AtlasPalette.ardoise : AtlasPalette.parchemin;
    final geomAsync = ref.watch(atlasGeometriesProvider);
    final snapshotAsync = ref.watch(atlasSnapshotProvider);
    final snapshot = snapshotAsync.valueOrNull;

    final nPays = snapshot?.compter(AtlasGranularite.pays) ?? 0;
    final nAop = snapshot?.compter(AtlasGranularite.appellation) ?? 0;

    return InkWell(
      key: const Key('atlas_preview_card'),
      onTap: () => context.push('/atlas'),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: BoxDecoration(
          color: palette.ocean,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: palette.bordureChrome, width: 1.1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 6),
              child: Row(
                children: [
                  Icon(Icons.public_rounded, color: palette.enCave, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Mon Atlas à gratter', 'My Scratch-Off Atlas'),
                          style: GoogleFonts.playfairDisplay().copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: palette.texteLabel,
                          ),
                        ),
                        Text(
                          tr(
                            '{p} pays · {a} appellations explorées',
                            '{p} countries · {a} appellations explored',
                            {'p': '$nPays', 'a': '$nAop'},
                          ),
                          style: TextStyle(fontSize: 12, color: palette.texteLabelDiscret),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: palette.enCave.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.enCave.withValues(alpha: 0.55)),
                    ),
                    child: Text(
                      tr('Ouvrir →', 'Open →'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isDark ? palette.enCave : palette.goute,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AspectRatio(
              aspectRatio: AtlasProjection.aspectRatio,
              child: geomAsync.when(
                loading: () => Center(child: CircularProgressIndicator(strokeWidth: 2, color: palette.enCave)),
                error: (_, __) => const SizedBox.shrink(),
                data: (geom) => CustomPaint(
                  painter: AtlasMapPainter(
                    geom: geom,
                    snapshot: snapshot ??
                        const AtlasSnapshot(continents: {}, pays: {}, regions: {}, appellations: {}, domaines: []),
                    niveau: AtlasGranularite.pays,
                    palette: palette,
                    zoom: 1.0,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _point(palette.enCave, tr('En cave', 'In cellar'), palette),
                  const SizedBox(width: 14),
                  _point(palette.goute, tr('Goûté', 'Tasted'), palette),
                  const SizedBox(width: 14),
                  _point(palette.lesDeux, tr('Les deux', 'Both'), palette, bordure: palette.liseretLesDeux),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _point(Color col, String label, AtlasPalette palette, {Color? bordure}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: col,
            shape: BoxShape.circle,
            border: bordure != null ? Border.all(color: bordure, width: 1.2) : null,
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(fontSize: 11.5, color: palette.texteLabelDiscret, fontWeight: FontWeight.w500)),
      ],
    );
  }
}
