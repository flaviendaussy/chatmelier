import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/chat/presentation/chat_screen.dart';
import '../utils/langue.dart';
import '../utils/responsive_layout.dart';
import 'decor_noel.dart';

/// Indique si la fenêtre flottante intégrée du chat sommelier est actuellement ouverte.
final chatFlottantOuvertProvider = StateProvider<bool>((ref) => false);

/// Bouton **A2** du chat sommelier : médaillon rond charbon/or (ou parchemin en thème clair)
/// portant le visage officiel de Chatmelier + pilule bordeaux crème en **Cormorant Garamond**.
class BoutonBulleChatA2 extends ConsumerWidget {
  final VoidCallback? onTap;

  const BoutonBulleChatA2({super.key, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const or = Color(0xFFD4AF37);

    return Semantics(
      button: true,
      label: tr('Ouvrir le chat sommelier', 'Open sommelier chat'),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('bulle_chat_sommelier_a2'),
          customBorder: const CircleBorder(),
          onTap: onTap ??
              () {
                final ouvert = ref.read(chatFlottantOuvertProvider);
                ref.read(chatFlottantOuvertProvider.notifier).state = !ouvert;
              },
          child: SizedBox(
            width: 56,
            height: 59,
            child: Stack(
              alignment: Alignment.topCenter,
              clipBehavior: Clip.none,
              children: [
                // Médaillon rond 52×52
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: const Alignment(-0.30, -0.44),
                      radius: 0.95,
                      colors: isDark
                          ? const [Color(0xFF3C353E), Color(0xFF211E26)]
                          : const [Color(0xFFFFFDFA), Color(0xFFEFE3CF)],
                    ),
                    border: Border.all(
                      color: or.withValues(alpha: 0.88),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isDark
                            ? Colors.black.withValues(alpha: 0.52)
                            : const Color(0xFF1E1418).withValues(alpha: 0.20),
                        blurRadius: isDark ? 16 : 14,
                        offset: const Offset(0, 6),
                      ),
                      BoxShadow(
                        color: or.withValues(alpha: isDark ? 0.12 : 0.16),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: const Padding(
                    padding: EdgeInsets.only(bottom: 2),
                    child: ChatmelierSeasonalLogo(
                      size: 38,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                // Pilule bordeaux crème en Cormorant Garamond chevauchant le bas
                Positioned(
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9.5, vertical: 2.2),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF9B2447), Color(0xFF731632)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: or.withValues(alpha: 0.72),
                        width: 1.15,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.28),
                          blurRadius: 7,
                          offset: const Offset(0, 2.5),
                        ),
                      ],
                    ),
                    child: const Text(
                      'Chat',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontFamily: 'CormorantGaramond',
                        fontSize: 11.8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.45,
                        height: 1.05,
                        color: Color(0xFFFAF5EC),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Superpose une **fenêtre flottante intégrée façon Messenger** par-dessus l'interface
/// courante, avec conversation persistante d'un onglet à l'autre.
class OverlayChatSommelierFlottant extends ConsumerStatefulWidget {
  final Widget child;
  final bool grandEcran;

  const OverlayChatSommelierFlottant({
    super.key,
    required this.child,
    required this.grandEcran,
  });

  @override
  ConsumerState<OverlayChatSommelierFlottant> createState() =>
      _OverlayChatSommelierFlottantState();
}

class _OverlayChatSommelierFlottantState extends ConsumerState<OverlayChatSommelierFlottant> {
  bool _dejaOuvert = false;

  void _fermer() {
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(chatFlottantOuvertProvider.notifier).state = false;
  }

  void _agrandir() {
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(chatFlottantOuvertProvider.notifier).state = false;
    context.push('/chat');
  }

  @override
  Widget build(BuildContext context) {
    final ouvert = ref.watch(chatFlottantOuvertProvider);
    if (ouvert && !_dejaOuvert) {
      _dejaOuvert = true;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mq = MediaQuery.of(context);
    final isMobile = !widget.grandEcran && Responsive.isMobile(context);
    final keyboardBottom = mq.viewInsets.bottom;
    final topPad = mq.padding.top;
    final bottomNavReserve = isMobile ? (84.0 + mq.padding.bottom) : 20.0;
    final bottomPos = keyboardBottom > 0 ? (keyboardBottom + 10.0) : bottomNavReserve;
    final hauteurDispo = (mq.size.height - topPad - bottomPos - 24.0).clamp(240.0, isMobile ? 490.0 : 560.0);

    return Stack(
      children: [
        widget.child,
        // Voile flouté cliquable pour replier d'un tap à l'extérieur
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !ouvert,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: ouvert ? 1.0 : 0.0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _fermer,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 3.0, sigmaY: 3.0),
                  child: Container(
                    color: isDark
                        ? const Color(0xFF08080E).withValues(alpha: 0.52)
                        : const Color(0xFF1E1418).withValues(alpha: 0.24),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Fenêtre flottante intégrée (montée paresseusement puis conservée en mémoire)
        if (_dejaOuvert)
          Positioned(
            left: isMobile ? 12 : null,
            right: isMobile ? 12 : 20,
            bottom: bottomPos,
            width: isMobile ? null : 400,
            height: hauteurDispo,
            child: IgnorePointer(
              ignoring: !ouvert,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                opacity: ouvert ? 1.0 : 0.0,
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  scale: ouvert ? 1.0 : 0.92,
                  alignment: Alignment.bottomRight,
                  child: Container(
                    key: const Key('fenetre_chat_flottante'),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A1A26) : Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xFFD4AF37).withValues(alpha: isDark ? 0.36 : 0.45),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.22),
                          blurRadius: 34,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ChatScreen(
                      enFenetreFlottante: true,
                      onFermer: _fermer,
                      onAgrandir: _agrandir,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
