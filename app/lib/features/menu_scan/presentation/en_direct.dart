import 'package:flutter/material.dart';

import '../../../shared/utils/app_motion.dart';
import '../../../shared/utils/langue.dart';

/// « En direct » : la pastille dorée de la table ouverte et suivie (02/12). Elle pulse une vingtaine de
/// secondes à l'ouverture, puis reste allumée ; immobile quand le téléphone demande moins d'animations.
class EnDirect extends StatefulWidget {
  final bool isFr;
  const EnDirect({super.key, required this.isFr});

  @override
  State<EnDirect> createState() => _EnDirectState();
}

class _EnDirectState extends State<EnDirect> with SingleTickerProviderStateMixin {
  late final AnimationController _pouls = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100), value: 1);
  bool _lance = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduit(context)) {
      _pouls
        ..stop()
        ..value = 1;
    } else if (!_lance) {
      _lance = true;
      _pouls.repeat(reverse: true, count: 19).whenComplete(() {
        if (mounted) _pouls.value = 1;
      });
    }
  }

  @override
  void dispose() {
    _pouls.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: Tween<double>(begin: 0.35, end: 1).animate(_pouls),
            child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFD4AF37), shape: BoxShape.circle)),
          ),
          const SizedBox(width: 5),
          Text(trSi(widget.isFr, 'En direct', 'Live'),
              style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      );
}
