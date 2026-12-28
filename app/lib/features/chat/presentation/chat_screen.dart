import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/providers/cellar_provider.dart';
import '../../../shared/utils/responsive_layout.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/data/taste_profile_service.dart';
import '../../auth/presentation/taste_profiles_dialog.dart';
import '../data/chat_service.dart';
import '../domain/chat_message.dart';
import '../domain/sujet_de_chat.dart';
import 'chat_bubble.dart';
import 'chatmelier_thinking_indicator.dart';
import '../../offline/presentation/chatmelier_offline_antenna_widget.dart';
import '../../offline/presentation/sync_provider.dart';
import '../../offline/data/connectivity_service.dart';
import '../../../shared/utils/langue.dart';
import '../../../shared/providers/premium_provider.dart';
import '../../../shared/providers/supabase_provider.dart';
import '../../monetization/domain/credits_ia.dart';
import '../../monetization/passer_par_une_video.dart';
import '../../../shared/utils/usage.dart';
import '../../../shared/utils/message_derreur.dart';
import '../../../shared/widgets/decor_noel.dart';

class ChatScreen extends ConsumerStatefulWidget {
  /// Le vin d'où la conversation est ouverte (V2.5 · F4) : sa propre conversation, son
  /// accueil, son bandeau. Nul pour le chat général.
  final SujetDeChat? sujet;

  /// Une question à poser dès l'ouverture (« demander au sommelier » depuis une autre
  /// feuille).
  final String? questionInitiale;

  /// Mode fenêtre flottante intégrée (façon Messenger) : en-tête compact avec boutons
  /// agrandir (`⤢`) et replier (`✕`), sans `Scaffold` plein écran.
  final bool enFenetreFlottante;
  final VoidCallback? onFermer;
  final VoidCallback? onAgrandir;

  const ChatScreen({
    super.key,
    this.sujet,
    this.questionInitiale,
    this.enFenetreFlottante = false,
    this.onFermer,
    this.onAgrandir,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final List<ChatMessage> _messages = [];
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final GlobalKey _lastMessageKey = GlobalKey();
  bool _isLoading = false;
  bool _initialized = false;
  bool _showScrollToBottom = false;

  @override
  void initState() {
    super.initState();
    Usage.trace('sommelier');
    _scrollController.addListener(_onScroll);
    _loadHistory();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final current = _scrollController.offset;
    final isFar = max - current > 120;
    if (isFar != _showScrollToBottom) {
      setState(() => _showScrollToBottom = isFar);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _ajouterMessageAccueil();
      final question = widget.questionInitiale?.trim();
      if (question != null && question.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _sendMessage(question);
        });
      }
    }
  }

  /// Le message d'ouverture, celui qu'on revoit aussi après avoir effacé la conversation.
  void _ajouterMessageAccueil() {
    if (_messages.isEmpty) {
      final sujet = widget.sujet;
      if (sujet != null) {
        _messages.add(ChatMessage(
          id: 'bottle_welcome',
          role: 'assistant',
          content: sujet.accueil,
          createdAt: DateTime.now(),
        ));
      } else {
        final l10n = AppLocalizations.of(context);
        _messages.add(ChatMessage(
          id: 'welcome',
          role: 'assistant',
          content: l10n?.chatGreeting ??
              'Bonjour ! Je suis Chatmelier. Posez-moi vos questions sur les accords mets-vins, l\'apogée de vos bouteilles, ou demandez-moi des recommandations basées sur votre cave actuelle.',
          createdAt: DateTime.now(),
        ));
      }
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Efface la conversation, après avoir dit ce que cela change vraiment.
  ///
  /// L'historique n'est pas décoratif : il est réinjecté dans chaque requête. « Effacer »
  /// veut donc dire que l'IA repart de zéro, et c'est ce qu'il faut annoncer.
  Future<void> _confirmerEffacementConversation({required bool isFr}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trSi(isFr, 'Effacer la conversation ?', 'Clear conversation?')),
        content: Text(trSi(isFr, 'Vos échanges seront supprimés, et le sommelier repartira de zéro : il ne se ' 'souviendra plus de ce qui a été dit.', 'Your messages will be deleted, and the sommelier will start over: it will no ' 'longer remember what was said.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(trSi(isFr, 'Annuler', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(trSi(isFr, 'Effacer', 'Clear')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final cellarId = ref.read(currentCellarIdProvider);
    try {
      await ref.read(chatServiceProvider).clearChatHistory(cellarId, sujet: widget.sujet);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trSi(isFr, 'La conversation n\'a pas pu être effacée. Réessayez une fois connecté.', 'The conversation could not be cleared. Try again once online.')),
      ));
      return;
    }
    if (!mounted) return;
    setState(() {
      _messages.clear();
      _ajouterMessageAccueil();
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(trSi(isFr, 'Conversation effacée.', 'Conversation cleared.')),
    ));
  }

  Future<void> _loadHistory() async {
    String? cellarId = ref.read(currentCellarIdProvider);
    if (cellarId == null) {
      try {
        final cellars = await ref.read(userCellarsProvider.future);
        if (cellars.isNotEmpty) {
          final first = cellars.first;
          final cMap = first['cellars'];
          cellarId = (cMap is Map ? cMap['id']?.toString() : null) ?? first['cellar_id']?.toString();
          if (cellarId != null && mounted) {
            ref.read(currentCellarIdProvider.notifier).state = cellarId;
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    try {
      final service = ref.read(chatServiceProvider);
      final history = await service.getChatHistory(cellarId, sujet: widget.sujet);
      if (history.isNotEmpty && mounted) {
        setState(() {
          final suite = historiqueAvantLEchange(_messages, history);
          _messages
            ..clear()
            ..addAll(suite);
        });
        _scrollToBottom();
      }
    } catch (_) {
      // Keep welcome message if no history or error
    }
  }

  void _scrollToBottom({bool alignToStart = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (alignToStart) {
        if (_lastMessageKey.currentContext != null) {
          Scrollable.ensureVisible(
            _lastMessageKey.currentContext!,
            alignment: 0.0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        } else {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_lastMessageKey.currentContext != null) {
              Scrollable.ensureVisible(
                _lastMessageKey.currentContext!,
                alignment: 0.0,
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOut,
              );
            }
          });
        }
      } else {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? presetText]) async {
    final conteneur = ProviderScope.containerOf(context, listen: false);
    final text = (presetText ?? _textController.text).trim();
    if (text.isEmpty || _isLoading) return;

    // Un « hors ligne » peut dater de quelques secondes : on revérifie avant de le dire.
    var isOnline = conteneur.read(isOnlineProvider);
    if (!isOnline) isOnline = await conteneur.read(connectivityServiceProvider).checkConnection();
    if (!mounted) return;
    if (!isOnline) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: ChatmelierOfflineAntennaWidget(
              title: tr('Chatmelier est hors-ligne', 'Chatmelier is offline'),
              message: tr('L\'IA Chatmelier requiert une connexion internet pour vous conseiller et analyser votre cave. Vos bouteilles et statistiques restent consultables hors-ligne.', 'Chatmelier\'s AI needs an internet connection to advise you and analyse your cellar. Your bottles and statistics stay available offline.'),
              onRetry: () async {
                final online = await conteneur.read(connectivityServiceProvider).checkConnection();
                if (online && mounted && ctx.mounted) {
                  Navigator.pop(ctx);
                  _sendMessage(presetText ?? text);
                }
              },
            ),
          ),
        ),
      );
      return;
    }

    // Le modèle économique (87) : quelques questions offertes par jour, puis une courte
    // vidéo choisie pour en ouvrir d'autres. Refusée : la question reste dans la case.
    final uid = conteneur.read(supabaseProvider).auth.currentUser?.id;
    final autorise = await PasserParUneVideo.autoriser(context,
        geste: GesteIa.chat, premium: conteneur.read(premiumProvider), uid: uid);
    if (!autorise || !mounted) return;

    if (presetText == null) _textController.clear();

    final userMsg = ChatMessage(
      id: DateTime.now().toIso8601String(),
      role: 'user',
      content: text,
      createdAt: DateTime.now(),
    );

    final assistantMsg = ChatMessage(
      id: '${DateTime.now().toIso8601String()}_ai',
      role: 'assistant',
      content: '',
      createdAt: DateTime.now(),
    );

    // Ce qui a été dit avant cette question, pour un sommelier qui s'en souvient.
    final avant = List.of(_messages);
    setState(() {
      _messages.add(userMsg);
      _messages.add(assistantMsg);
      _isLoading = true;
    });
    _scrollToBottom();

    var cellarId = conteneur.read(currentCellarIdProvider);
    if (cellarId == null) {
      final cellars = conteneur.read(userCellarsProvider).value;
      if (cellars != null && cellars.isNotEmpty) {
        final first = cellars.first;
        final cMap = first['cellars'];
        cellarId = (cMap is Map ? cMap['id']?.toString() : null) ?? first['cellar_id']?.toString();
        if (cellarId != null) {
          conteneur.read(currentCellarIdProvider.notifier).state = cellarId;
        }
      }
    }
    final service = conteneur.read(chatServiceProvider);
    final langCode = Localizations.localeOf(context).languageCode;

    try {
      final stream = service.sendMessageStream(text, cellarId, languageCode: langCode, sujet: widget.sujet, historique: avant);
      var compte = false;
      await for (final chunk in stream) {
        // Une réponse arrive : la question compte parmi celles du jour.
        if (!compte && chunk.trim().isNotEmpty) {
          compte = true;
          unawaited(CreditsIa.compterUnGeste(uid, GesteIa.chat));
        }
        if (!mounted) break;
        // Smooth typewriter pacing so user can naturally read AI stream
        final words = chunk.split(' ');
        for (int w = 0; w < words.length; w++) {
          if (!mounted) break;
          final word = words[w] + (w < words.length - 1 ? ' ' : '');
          setState(() {
            final idx = _messages.indexWhere((m) => m.id == assistantMsg.id);
            if (idx != -1) {
              _messages[idx] = ChatMessage(
                id: assistantMsg.id,
                role: 'assistant',
                content: _messages[idx].content + word,
                createdAt: assistantMsg.createdAt,
              );
            }
          });
          if (!_showScrollToBottom) {
            _scrollToBottom();
          }
          if (words.length > 1) {
            await Future.delayed(const Duration(milliseconds: 22));
          }
        }
      }
    } catch (e) {
      if (mounted) {
        final isFr = langCode == 'fr';
        setState(() {
          final idx = _messages.indexWhere((m) => m.id == assistantMsg.id);
          final errorMsg = trSi(isFr, 'Désolé, une erreur est survenue lors de la communication avec Chatmelier : {e}', 'Sorry, I encountered an issue connecting to the cellar knowledge base: {e}', {'e': messageDErreur(e)});
          if (idx != -1) {
            if (_messages[idx].content.isEmpty) {
              _messages[idx] = ChatMessage(
                id: assistantMsg.id,
                role: 'assistant',
                content: errorMsg,
                createdAt: assistantMsg.createdAt,
              );
            }
          }
        });
        _scrollToBottom();
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          final idx = _messages.indexWhere((m) => m.id == assistantMsg.id);
          if (idx != -1 && _messages[idx].content.trim().isEmpty) {
            _messages.removeAt(idx);
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final isLargeScreen = Responsive.isTabletOrDesktop(context);
    final profiles = ref.watch(tasteProfilesListProvider).value ?? [];
    final names = profiles.map((p) => p.name).where((n) => n.trim().isNotEmpty && n != 'Moi').toList();
    final profileTooltip = names.isNotEmpty
        ? (trSi(isFr, 'Profils de Goût ({v1})', 'Taste Profiles ({v1})', {'v1': names.take(2).join(' & ')}))
        : (trSi(isFr, 'Profils de Goût & Invités', 'Taste Profiles & Guests'));

    final isFrTitle = Localizations.localeOf(context).languageCode == 'fr';
    if (widget.enFenetreFlottante) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Material(
        color: Colors.transparent,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF222233) : const Color(0xFFF4EEE5),
                border: Border(
                  bottom: BorderSide(
                    color: Theme.of(context).dividerColor.withValues(alpha: isDark ? 0.16 : 0.22),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isDark ? const Color(0xFF2D2732) : const Color(0xFFFFFDFA),
                      border: Border.all(
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.85),
                        width: 1.2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const ChatmelierSeasonalLogo(size: 22, fit: BoxFit.contain),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.sujet?.titre ?? trSi(isFrTitle, 'Sommelier', 'Sommelier'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'CormorantGaramond',
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            height: 1.05,
                          ),
                        ),
                        Text(
                          trSi(isFrTitle, 'Connaît votre cave et vos goûts', 'Knows your cellar & palate'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: isDark ? const Color(0xFF6BE39B) : const Color(0xFF1F7A46),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.people_outline, color: Color(0xFFD4AF37), size: 20),
                    tooltip: profileTooltip,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => TasteProfilesDialog.show(context),
                  ),
                  PopupMenuButton<String>(
                    tooltip: isFrTitle ? 'Plus d\'options' : 'More options',
                    icon: const Icon(Icons.more_vert, size: 19),
                    onSelected: (v) {
                      if (v == 'effacer') _confirmerEffacementConversation(isFr: isFrTitle);
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'effacer',
                        child: Row(
                          children: [
                            const Icon(Icons.delete_sweep_outlined, size: 20),
                            const SizedBox(width: 12),
                            Text(isFrTitle ? 'Effacer la conversation' : 'Clear conversation'),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (widget.onAgrandir != null)
                    IconButton(
                      key: const Key('chat_flottant_agrandir'),
                      icon: const Icon(Icons.open_in_full_rounded, size: 18),
                      tooltip: trSi(isFrTitle, 'Plein écran', 'Full screen'),
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onAgrandir,
                    ),
                  if (widget.onFermer != null)
                    IconButton(
                      key: const Key('chat_flottant_fermer'),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      tooltip: trSi(isFrTitle, 'Replier', 'Collapse'),
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onFermer,
                    ),
                ],
              ),
            ),
            Expanded(child: _buildMobileLayout()),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: widget.sujet == null
            ? Text(l10n?.chatTitle ?? 'Chatmelier IA')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Chatmelier'),
                  Text(widget.sujet!.titre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
                ],
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.people_outline, color: Color(0xFFD4AF37)),
            tooltip: profileTooltip,
            onPressed: () => TasteProfilesDialog.show(context),
          ),
          PopupMenuButton<String>(
            tooltip: isFrTitle ? 'Plus d\'options' : 'More options',
            onSelected: (v) {
              if (v == 'effacer') _confirmerEffacementConversation(isFr: isFrTitle);
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'effacer',
                child: Row(
                  children: [
                    const Icon(Icons.delete_sweep_outlined, size: 20),
                    const SizedBox(width: 12),
                    Text(isFrTitle ? 'Effacer la conversation' : 'Clear conversation'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: isLargeScreen ? _buildLargeScreenLayout() : _buildMobileLayout(),
    );
  }

  /// 📱 Mobile Layout: Single-column chat stream with bottom input and chips
  Widget _buildMobileLayout() {
    final l10n = AppLocalizations.of(context);
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final profiles = ref.watch(tasteProfilesListProvider).value ?? [];
    final names = profiles.map((p) => p.name).where((n) => n.trim().isNotEmpty && n != 'Moi').toList();
    // Suggestion adressée aux convives enregistrés. Nulle s'il n'y en a aucun : le repli
    // précédent était une chaîne FRANÇAISE CODÉE EN DUR, affichée juste à côté de la
    // version traduite de la même question — un anglophone voyait donc « What should I
    // drink tonight? » suivi de « Quel vin ouvrir ce soir ? ». Deux fois la même chose,
    // en deux langues.
    final String? duoChipText = l10n == null
        ? null
        : (names.length >= 2
            ? l10n.chatChipDuo(names[0], names[1])
            : (names.length == 1 ? l10n.chatChipSolo(names[0]) : null));

    final isOnline = ref.watch(isOnlineProvider);

    return Column(
      children: [
        if (widget.sujet != null) _bandeauDuSujet(widget.sujet!),
        if (!isOnline)
          Container(
            color: Colors.amber.shade900.withValues(alpha: 0.9),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.wifi_off, color: Colors.white, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trSi(isFr, 'Mode Hors-Ligne : Chatmelier recherche du réseau...', 'Offline Mode: Chatmelier is looking for network...'),
                    style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ),
                InkWell(
                  onTap: () => ref.read(connectivityServiceProvider).checkConnection(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      trSi(isFr, 'Tester', 'Retry'),
                      style: const TextStyle(color: Colors.white, decoration: TextDecoration.underline, fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(16),
                itemCount: _messages.length + (_suitesVisibles ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == _messages.length) return _suites();
                  final msg = _messages[index];
                  return ChatBubble(
                    key: index == _messages.length - 1 ? _lastMessageKey : null,
                    isUser: msg.isUser,
                    text: msg.content,
                  );
                },
              ),
              if (_showScrollToBottom)
                Positioned(
                  bottom: 12,
                  right: 16,
                  child: FloatingActionButton.small(
                    onPressed: () => _scrollToBottom(alignToStart: true),
                    backgroundColor: const Color(0xFF8B1E3F),
                    foregroundColor: Colors.white,
                    elevation: 4,
                    tooltip: tr('Aller tout en bas', 'Scroll to the bottom'),
                    child: const Icon(Icons.arrow_downward, size: 20),
                  ),
                ),
            ],
          ),
        ),
        if (_isLoading && (_messages.isEmpty || _messages.last.role != 'assistant' || _messages.last.content.isEmpty))
          const ChatmelierThinkingIndicator(),
        // Suggestion Chips
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: widget.sujet != null
                ? [
                    // Les questions qu'on pose d'un vin précis (V2.5 · F4).
                    _buildChip(tr('⏰ Quand l\'ouvrir ?', '⏰ When should I open it?')),
                    _buildChip(tr('🍽️ Avec quel plat ?', '🍽️ What should I eat with it?')),
                    _buildChip(tr('🌡️ Comment le servir ?', '🌡️ How should I serve it?')),
                    _buildChip(tr('🗺️ Que raconte son terroir ?', '🗺️ What does its terroir say?')),
                  ]
                : _caveVide()
                    // Une cave vide (03/12) : rien à ouvrir ni à son apogée ; les questions du restaurant, du
                    // magasin et des débuts.
                    ? [
                        _buildChip(tr('🛒 Un bon rouge à moins de 15 € ?', '🛒 A good red under €15?')),
                        _buildChip(tr('🍽️ Que boire avec un poisson au restaurant ?', '🍽️ What to drink with fish when eating out?')),
                        _buildChip(tr('🥂 Quel vin pour un apéritif ?', '🥂 Which wine for pre-dinner drinks?')),
                        _buildChip(tr('🍷 Par quoi commencer une cave ?', '🍷 How do I start a cellar?')),
                      ]
                    : [
                        if (duoChipText != null) _buildChip(duoChipText),
                        _buildChip(l10n?.chatChipTonight ?? '🍾 Que devrais-je boire ce soir ?'),
                        _buildChip(l10n?.chatChipSteak ?? '🥩 Quel vin servir avec une viande rouge ?'),
                        _buildChip(l10n?.chatChipSeafood ?? '🐟 Quel blanc ouvrir pour un poisson ?'),
                        _buildChip(l10n?.chatChipPeak ?? '⏰ Quelles bouteilles sont à leur apogée ?'),
                      ],
          ),
        ),
        const Divider(height: 1),
        _buildInputBar(),
      ],
    );
  }

  /// 💻 Tablet & Desktop Layout: 2-Column Split Workspace
  Widget _buildLargeScreenLayout() {
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final isOnline = ref.watch(isOnlineProvider);

    return Row(
      children: [
        // Main Column: Chat Conversation Stream
        Expanded(
          flex: 6,
          child: Column(
            children: [
              if (widget.sujet != null) _bandeauDuSujet(widget.sujet!),
              if (!isOnline)
                Container(
                  color: Colors.amber.shade900.withValues(alpha: 0.9),
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.wifi_off, color: Colors.white, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          trSi(isFr, 'Mode Hors-Ligne : Chatmelier recherche du réseau...', 'Offline Mode: Chatmelier is looking for network...'),
                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                      InkWell(
                        onTap: () => ref.read(connectivityServiceProvider).checkConnection(),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(trSi(isFr, 'Tester', 'Retry'), style: const TextStyle(color: Colors.white, decoration: TextDecoration.underline, fontSize: 12)),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    ListView.builder(
                      controller: _scrollController,
                      padding:
                          const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                      itemCount: _messages.length + (_suitesVisibles ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _messages.length) return _suites();
                        final msg = _messages[index];
                        return ChatBubble(
                          key: index == _messages.length - 1 ? _lastMessageKey : null,
                          isUser: msg.isUser,
                          text: msg.content,
                        );
                      },
                    ),
                    if (_showScrollToBottom)
                      Positioned(
                        bottom: 16,
                        right: 24,
                        child: FloatingActionButton.small(
                          onPressed: () => _scrollToBottom(alignToStart: true),
                          backgroundColor: const Color(0xFF8B1E3F),
                          foregroundColor: Colors.white,
                          elevation: 4,
                          tooltip: tr('Aller tout en bas', 'Scroll to the bottom'),
                          child: const Icon(Icons.arrow_downward, size: 20),
                        ),
                      ),
                  ],
                ),
              ),
              if (_isLoading && (_messages.isEmpty || _messages.last.role != 'assistant' || _messages.last.content.isEmpty))
                const ChatmelierThinkingIndicator(),
              const Divider(height: 1),
              _buildInputBar(),
            ],
          ),
        ),

        // Vertical Separator
        const VerticalDivider(width: 1, thickness: 1),

        // Right Contextual Panel: Inspirations & Live Cellar Inspector
        SizedBox(
          width: 340,
          child: _buildContextSidebar(),
        ),
      ],
    );
  }

  /// Le vin de la conversation, en tête : on n'est pas dans le chat général (Flavien, 13/10 :
  /// « une interface qui rappelle en partie l'item »).
  Widget _bandeauDuSujet(SujetDeChat sujet) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const ValueKey('bandeau-du-sujet'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF8B1E3F).withValues(alpha: isDark ? 0.25 : 0.08),
        border: Border(bottom: BorderSide(color: const Color(0xFF8B1E3F).withValues(alpha: 0.25))),
      ),
      child: Row(
        children: [
          const Icon(Icons.wine_bar, color: Color(0xFF8B1E3F), size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sujet.titre,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                Text(
                  [
                    if (sujet.sousTitre != null) sujet.sousTitre!,
                    tr('Conversation propre à ce vin', 'A conversation just for this wine'),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.black54),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    final l10n = AppLocalizations.of(context);

    return SafeArea(
      top: false,
      bottom: !widget.enFenetreFlottante,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: widget.enFenetreFlottante ? 10 : 16,
          vertical: widget.enFenetreFlottante ? 8 : 10,
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textController,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText:
                      l10n?.chatInputHint ?? 'Demander un conseil à Chatmelier...',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: 10),
            IconButton.filled(tooltip: tr('Envoyer', 'Send'), 
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFF8B1E3F),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(12),
              ),
              onPressed: _isLoading ? null : () => _sendMessage(),
              icon: const Icon(Icons.send, size: 20),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContextSidebar() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isFr = Localizations.localeOf(context).languageCode == 'fr';
    final cellarId = ref.watch(currentCellarIdProvider);
    final bottlesAsync = ref.watch(bottlesProvider(cellarId));
    final profiles = ref.watch(tasteProfilesListProvider).value ?? [];
    final names = profiles.map((p) => p.name).where((n) => n.trim().isNotEmpty && n != 'Moi').toList();

    return Container(
      color: isDark ? const Color(0xFF16151B) : const Color(0xFFFAF7F5),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Section 1: Suggestions Rapides
          Row(
            children: [
              const Icon(Icons.auto_awesome, color: Color(0xFFD4AF37), size: 18),
              const SizedBox(width: 8),
              Text(
                tr('INSPIRATIONS SOMMELIER', 'SOMMELIER IDEAS'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildSidebarPromptCard(
            title: names.length >= 2
                ? tr('Soirée {v1} & {v2} 🍷', 'An evening with {v1} & {v2} 🍷', {'v1': names[0], 'v2': names[1]})
                : (names.length == 1 ? tr('Soirée {v1} & moi 🍷', 'An evening with {v1} 🍷', {'v1': names[0]}) : tr('Inspiration du Soir 🍷', 'Tonight\'s idea 🍷')),
            subtitle: tr('Conseil sur-mesure pour vos profils de goût', 'Tailored to your palate profiles'),
            prompt: names.length >= 2
                ? tr('Que me conseilles-tu d\'ouvrir ce soir parmi mes bouteilles qui plaira à la fois à {v1} et à {v2} ?', 'Which of my bottles should I open tonight to please both {v1} and {v2}?', {'v1': names[0], 'v2': names[1]})
                : (names.length == 1
                    ? tr('Que me conseilles-tu d\'ouvrir ce soir parmi mes bouteilles qui plaira à la fois à {v1} et à moi ?', 'Which of my bottles should I open tonight that both {v1} and I will enjoy?', {'v1': names[0]})
                    : tr('Que me conseilles-tu d\'ouvrir ce soir parmi mes bouteilles pour passer un excellent moment ?', 'Which of my bottles should I open tonight for a great evening?')),
          ),
          _buildSidebarPromptCard(
            title: tr('Apogées prioritaires ⏰', 'Drink these first ⏰'),
            subtitle: tr('Les vins à boire sans tarder', 'Wines to drink soon'),
            prompt: tr('Quelles sont les bouteilles de ma cave actuellement à leur apogée ou à boire rapidement ?', 'Which bottles in my cellar are at their peak right now, or should be drunk soon?'),
          ),
          _buildSidebarPromptCard(
            title: tr('Accord Viande Rouge 🥩', 'Red meat pairing 🥩'),
            subtitle: tr('Sélection de rouges tanniques ou soyeux', 'Firm or silky reds'),
            prompt: tr('Quel vin de ma cave serait idéal pour accompagner une belle pièce de bœuf ou des grillades ?', 'Which wine from my cellar would be ideal with a fine cut of beef or grilled meat?'),
          ),
          _buildSidebarPromptCard(
            title: tr('Accord Poisson / Crustacés 🐟', 'Fish & shellfish pairing 🐟'),
            subtitle: tr('Sélection de blancs minéraux ou ronds', 'Mineral or rounder whites'),
            prompt: tr('Quel vin blanc de ma cave ouvrir pour accompagner un poisson ou des fruits de mer ?', 'Which white from my cellar should I open with fish or seafood?'),
          ),
          _buildSidebarPromptCard(
            title: tr('Plateau de Fromages 🧀', 'Cheese board 🧀'),
            subtitle: tr('Accords blancs & rouges affinés', 'White & red pairings'),
            prompt: tr('Quels vins de ma cave suggères-tu pour un accord parfait avec un plateau de fromages variés ?', 'Which wines from my cellar would you suggest with a mixed cheese board?'),
          ),

          const SizedBox(height: 18),
          Divider(color: theme.dividerColor.withValues(alpha: 0.2)),
          const SizedBox(height: 12),

          // Section 2: Ma Cave en Direct (Interrogation Rapide)
          Row(
            children: [
              const Icon(Icons.wine_bar, color: Color(0xFF8B1E3F), size: 18),
              const SizedBox(width: 8),
              Text(
                tr('MA CAVE EN DIRECT', 'ASK ABOUT MY CELLAR'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          bottlesAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            error: (_, __) => const SizedBox.shrink(),
            data: (bottles) {
              if (bottles.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    trSi(isFr, 'Aucune bouteille enregistrée dans cette cave.', 'No bottles recorded in this cellar.'),
                    style: TextStyle(
                        fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                  ),
                );
              }

              return Column(
                children: bottles.take(10).map((b) {
                  final wine = b.wine;
                  final name = wine?.name ?? 'Vin';
                  final vintage = wine?.vintage?.toString() ?? '';
                  final region = wine?.region ?? '';

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: theme.cardColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: theme.dividerColor.withValues(alpha: 0.15),
                      ),
                    ),
                    child: ListTile(
                      dense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                      title: Text(
                        '$name $vintage'.trim(),
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        region,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: const Icon(Icons.chat_bubble_outline,
                          size: 16, color: Color(0xFF8B1E3F)),
                      onTap: () {
                        _sendMessage(
                          tr('Que penses-tu de mon {name} {vintage} ({region}) ? Donne-moi son apogée estimée, son profil gustatif et les meilleurs accords mets-vins.', 'What do you think of my {name} {vintage} ({region})? Give me its estimated peak, its taste profile and the best food pairings.', {'name': name, 'vintage': vintage, 'region': region}),
                        );
                      },
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarPromptCard({
    required String title,
    required String subtitle,
    required String prompt,
  }) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.15),
        ),
      ),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
              fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
        ),
        trailing: Icon(Icons.arrow_forward_ios, size: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
        onTap: _isLoading ? null : () => _sendMessage(prompt),
      ),
    );
  }

  /// La cave est-elle vide ? Faux tant qu'on ne sait pas : on garde les questions de la cave.
  bool _caveVide() {
    try {
      final cave = ref.watch(bottlesProvider(ref.watch(currentCellarIdProvider))).valueOrNull;
      return cave != null && !cave.any((b) => b.quantity > 0);
    } catch (_) {
      return false;
    }
  }

  /// Sous la dernière réponse du sommelier, la suite qu'on lui demande le plus (03/12) : un geste au lieu
  /// d'une phrase à taper. Pas sous l'accueil, ni pendant qu'il écrit.
  bool get _suitesVisibles => suitesDuSommelierVisibles(_messages, enCours: _isLoading);

  Widget _suites() {
    Widget suite(String libelle, String question) => ActionChip(
          avatar: const Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: Color(0xFF8B1E3F)),
          label: Text(libelle, style: const TextStyle(fontSize: 12.5)),
          onPressed: _isLoading ? null : () => _sendMessage(question),
        );
    return Padding(
      key: const ValueKey('suites-du-sommelier'),
      padding: const EdgeInsets.only(top: 2, bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          suite(tr('Carafage ?', 'Decant it?'), tr('Faut-il le carafer, et combien de temps ?', 'Should I decant it, and for how long?')),
          suite(tr('Une autre idée ?', 'Another idea?'), tr('Tu aurais une autre idée ?', 'Do you have another idea?')),
          suite(tr('Plus léger ?', 'Something lighter?'), tr('Et quelque chose de plus léger ?', 'And something lighter?')),
        ],
      ),
    );
  }

  Widget _buildChip(String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onPressed: _isLoading ? null : () => _sendMessage(label),
      ),
    );
  }
}

/// L'historique arrive après l'écran (02/12) : une question posée avant la fin du chargement, et la
/// réponse qui s'écrit, restent à l'écran, après l'historique ; seules les bulles d'accueil s'effacent.
/// Avant, l'historique remplaçait tout, et l'échange en cours disparaissait.
@visibleForTesting
List<ChatMessage> historiqueAvantLEchange(List<ChatMessage> ecran, List<ChatMessage> historique) {
  final dejaLa = {for (final m in historique) m.id};
  return [
    ...historique,
    for (final m in ecran)
      if (m.id != 'welcome' && m.id != 'bottle_welcome' && !dejaLa.contains(m.id)) m,
  ];
}

/// Les suites (« Carafage ? », « Une autre idée ? », « Plus léger ? ») se montrent sous une vraie réponse du
/// sommelier : pas sous l'accueil, ni sous une question, ni pendant qu'il écrit (03/12).
@visibleForTesting
bool suitesDuSommelierVisibles(List<ChatMessage> messages, {required bool enCours}) {
  if (enCours || messages.isEmpty) return false;
  final dernier = messages.last;
  return !dernier.isUser && dernier.content.trim().isNotEmpty && dernier.id != 'welcome' && dernier.id != 'bottle_welcome';
}
