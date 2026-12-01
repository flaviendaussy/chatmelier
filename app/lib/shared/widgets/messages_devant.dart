import 'package:flutter/material.dart';

/// Un dialogue dont les messages s'affichent **devant** lui (30/11).
///
/// Un SnackBar lancé depuis un dialogue s'affiche sur l'écran du dessous, derrière le voile :
/// Axel voyait dépasser « Erreur » sans pouvoir la lire. Ici, le dialogue a son propre
/// `ScaffoldMessenger` ; toucher le voile le ferme toujours, s'il se ferme ainsi.
Future<T?> montrerAvecMessages<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) =>
    showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (_) => ScaffoldMessenger(
        child: Builder(
          builder: (ctx) => Scaffold(
            backgroundColor: Colors.transparent,
            resizeToAvoidBottomInset: false,
            body: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: barrierDismissible ? () => Navigator.of(ctx).maybePop() : null,
                  ),
                ),
                Builder(builder: builder),
              ],
            ),
          ),
        ),
      ),
    );
