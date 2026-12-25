import 'package:flutter/material.dart';

import '../../../config/theme.dart';

/// La table, vue par l'hôte, par un invité ou au comptoir, a un fond prune quel que soit le thème du téléphone : ce qui
/// s'y pose se lit donc toujours en sombre. En thème clair, les pastilles des plats s'écrivaient en blanc sur gris
/// (24/12), après les axes en noir sur prune (03/12).
class FondDeTable extends StatelessWidget {
  final WidgetBuilder builder;
  const FondDeTable({super.key, required this.builder});

  static final ThemeData _sombre = AppTheme.darkTheme;

  @override
  Widget build(BuildContext context) => Theme(data: _sombre, child: Builder(builder: builder));
}
