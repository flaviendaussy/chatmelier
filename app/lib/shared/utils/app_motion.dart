import 'package:flutter/widgets.dart';

/// Le mouvement de l'app, en un seul endroit (03/12) : quand le téléphone demande de réduire les
/// animations (accessibilité), rien ne pulse, rien ne glisse, rien ne tourne — les images restent fixes.
class AppMotion {
  AppMotion._();

  /// Vrai si le système demande moins de mouvement. Sans `MediaQuery` (essais, tout début), faux.
  static bool reduit(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Une durée, ou rien quand le mouvement est réduit.
  static Duration duree(BuildContext context, Duration d) => reduit(context) ? Duration.zero : d;
}
