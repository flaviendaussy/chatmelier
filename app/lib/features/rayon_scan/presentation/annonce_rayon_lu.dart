import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/navigator_keys.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/utils/usage.dart';
import '../data/reprise_rayon.dart';
import '../domain/rayon_scanne.dart';

/// « Réseau revenu : votre rayon est lu », avec « Voir » (31/12).
class AnnonceRayonLu {
  AnnonceRayonLu._();

  static void ecouter(BuildContext context, WidgetRef ref) {
    ref.listen<RayonScanne?>(repriseRayonProvider, (_, rayon) {
      if (rayon == null) return;
      final n = rayon.bouteilles.length;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(n > 1
            ? tr('Réseau revenu : votre rayon est lu, {n} vins', 'Back online: your shelf has been read, {n} wines', {'n': n})
            : tr('Réseau revenu : votre rayon est lu', 'Back online: your shelf has been read')),
        duration: const Duration(seconds: 8),
        persist: false,
        showCloseIcon: true,
        action: SnackBarAction(
          label: tr('Voir', 'View'),
          onPressed: () {
            final ctx = rootNavigatorKey.currentContext;
            if (ctx == null) return;
            Usage.trace('rayon_repris');
            unawaited(GoRouter.of(ctx).push('/scan/rayon/result', extra: rayon));
          },
        ),
      ));
    });
  }
}
