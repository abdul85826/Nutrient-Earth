// ==============================================================================
// Nutrient Earth — Intelligence Workspace Screen
// The integrated personal intelligence workspace:
// - Left: Persistent, collapsible IntelligenceWorkspaceSidebar (or Drawer on mobile)
// - Center: Multi-turn streaming intelligence dialogue with ChatMessageTile
// - Docked: UnifiedChatComposer supporting multimodal triggers
// - Top-Right: Direct link to Control Centre & Profile
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/design_system/components/back_priority.dart';
import '../../today/presentation/widgets/next_action_card.dart';
import '../../today/state/recommended_questions.dart';
import '../../workspace/presentation/unified_app_shell.dart';
import '../domain/chat_message.dart';
import '../domain/workspace_feature_context.dart';
import '../state/chat_stream_notifier.dart';
import 'widgets/chat_message_tile.dart';
import 'widgets/intelligence_workspace_sidebar.dart';
import 'widgets/multimodal_intake_sheet.dart';
import 'widgets/unified_chat_composer.dart';

class IntelligenceWorkspaceScreen extends ConsumerStatefulWidget {
  final String? initialQuery;

  const IntelligenceWorkspaceScreen({super.key, this.initialQuery});

  @override
  ConsumerState<IntelligenceWorkspaceScreen> createState() =>
      _IntelligenceWorkspaceScreenState();
}

class _IntelligenceWorkspaceScreenState
    extends ConsumerState<IntelligenceWorkspaceScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _composerController = TextEditingController();
  bool _isSidebarCollapsed = false;
  String? _lastDispatchedInitialQuery;

  @override
  void initState() {
    super.initState();
    _scheduleInitialTasks();
  }

  @override
  void didUpdateWidget(covariant IntelligenceWorkspaceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery) {
      _scheduleInitialTasks();
    }
  }

  void _scheduleInitialTasks() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chatState = ref.read(chatStreamProvider);
      _applyStagedComposerText(chatState.stagedComposerText);
      final q = widget.initialQuery?.trim();
      if (q != null && q.isNotEmpty && q != _lastDispatchedInitialQuery) {
        _lastDispatchedInitialQuery = q;
        ref.read(chatStreamProvider.notifier).sendMessage(q);
      }
    });
  }

  void _applyStagedComposerText(String? staged) {
    if (staged == null || staged.isEmpty) return;
    _composerController.text = staged;
    _composerController.selection = TextSelection.collapsed(
      offset: _composerController.text.length,
    );
    ref.read(chatStreamProvider.notifier).clearStagedComposerText();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _composerController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatStreamProvider);
    final auth = ref.watch(authServiceProvider);
    final user = auth.currentUser;

    // Trigger scroll when message count changes, and sync any staged feature prompt.
    ref.listen<ChatState>(chatStreamProvider, (prev, next) {
      if (next.messages.length != prev?.messages.length) {
        _scrollToBottom();
      }
      if (next.stagedComposerText != null &&
          next.stagedComposerText!.isNotEmpty &&
          next.stagedComposerText != prev?.stagedComposerText) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _applyStagedComposerText(
              ref.read(chatStreamProvider).stagedComposerText,
            );
          }
        });
      }
    });

    final shellScope = UnifiedShellScope.maybeOf(context);
    final insideShell = shellScope != null;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = shellScope?.isDesktop ?? (screenWidth >= 900);

    final mainRegion = Column(
      children: [
        // Top Workspace Navigation Bar
        _buildTopBar(context, isDesktop, user?.email, chatState, shellScope),
        const NextActionStrip(),

        // Conversation Message Stream
        Expanded(
          child: _buildConversationStream(chatState),
        ),

        // Docked Chat Composer + Optional Pending Feature Context Banner
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF8F5),
            border: Border(
              top: BorderSide(
                color: const Color(0xFF00251D).withOpacity(0.06),
              ),
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (chatState.pendingFeatureContext != null)
                    _buildPendingContextBanner(chatState.pendingFeatureContext!),
                  UnifiedChatComposer(
                    controller: _composerController,
                    isGenerating: chatState.isGenerating,
                    onStopTap: () {
                      ref.read(chatStreamProvider.notifier).stopGeneration();
                    },
                    onSubmitted: (text) =>
                        ref.read(chatStreamProvider.notifier).sendMessage(text),
                    onCameraTap: () => _handleMultimodalPicker(
                      context,
                      mode: MultimodalIntakeMode.mediaOrDocument,
                    ),
                    onVoiceTap: () => _handleMultimodalPicker(
                      context,
                      mode: MultimodalIntakeMode.audioOrVoice,
                    ),
                    onUrlTap: () {
                      _showTextPromptDialog(
                        context,
                        title: 'Analyze Article, PubMed URL, or DOI',
                        hint: 'https://pubmed.ncbi.nlm.nih.gov/...',
                        submitLabel: 'Fetch & Analyze',
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    if (insideShell) {
      return Material(
        color: const Color(0xFFFAF8F5),
        child: SafeArea(child: mainRegion),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (dismissKeyboardIfVisible()) return;
        if (!isDesktop && (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        if (context.canPop()) {
          context.pop();
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: const Color(0xFFFAF8F5), // Canonical Warm Cream
        drawer: isDesktop
            ? null
            : const Drawer(
                child: IntelligenceWorkspaceSidebar(isDrawer: true),
              ),
        body: SafeArea(
          child: Row(
            children: [
              // Persistent Desktop Sidebar (standalone fallback)
              if (isDesktop)
                IntelligenceWorkspaceSidebar(
                  isCollapsed: _isSidebarCollapsed,
                  onToggleCollapse: () {
                    setState(() => _isSidebarCollapsed = !_isSidebarCollapsed);
                  },
                ),
              // Main Intelligence Workspace Center Region
              Expanded(child: mainRegion),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPendingContextBanner(WorkspaceFeatureContext featureCtx) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF0EC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF00251D).withOpacity(0.14)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF00251D),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              featureCtx.source.badgeLabel,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  featureCtx.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF00251D),
                  ),
                ),
                if (featureCtx.subtitle.trim().isNotEmpty)
                  Text(
                    featureCtx.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF38675A),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove attached context',
            icon: const Icon(Icons.close, size: 16, color: Color(0xFF00251D)),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: () {
              ref.read(chatStreamProvider.notifier).clearPendingFeatureContext();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showTextPromptDialog(
    BuildContext context, {
    required String title,
    required String hint,
    required String submitLabel,
  }) async {
    final submitted = await showDialog<String>(
      context: context,
      builder: (_) => _TextPromptDialog(
        title: title,
        hint: hint,
        submitLabel: submitLabel,
      ),
    );
    if (submitted != null && submitted.isNotEmpty && mounted) {
      ref.read(chatStreamProvider.notifier).sendMessage(submitted);
    }
  }

  Widget _buildConversationStream(ChatState chatState) {
    if (chatState.isLoadingHistory) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Color(0xFF00251D),
            ),
            SizedBox(height: 12),
            Text(
              'Loading conversation history...',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF38675A),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (chatState.historyError != null && chatState.messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                size: 36,
                color: Color(0xFFBA1A1A),
              ),
              const SizedBox(height: 12),
              Text(
                chatState.historyError!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF00251D),
                ),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00251D),
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  ref
                      .read(chatStreamProvider.notifier)
                      .loadExistingConversation(chatState.activeConversationId);
                },
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Retry loading'),
              ),
            ],
          ),
        ),
      );
    }

    if (chatState.messages.isEmpty) {
      return _buildEmptyState(chatState);
    }

    return Column(
      children: [
        if (chatState.historyError != null)
          Material(
            color: const Color(0xFFFFF4E5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 16, color: Color(0xFF8A5300)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      chatState.historyError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF5D3A00),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      ref
                          .read(chatStreamProvider.notifier)
                          .loadExistingConversation(
                              chatState.activeConversationId);
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 16,
            ),
            itemCount: chatState.messages.length,
            itemBuilder: (context, index) {
              final msg = chatState.messages[index];
              return ChatMessageTile(
                message: msg,
                onActionItemToggled: (actionId) {
                  ref
                      .read(chatStreamProvider.notifier)
                      .toggleActionItem(msg.id, actionId);
                },
                onAcceptAllActions: () =>
                    ref.read(chatStreamProvider.notifier).acceptAllActionsToDailyPlan(msg.id),
                onRetry: () {
                  ref.read(chatStreamProvider.notifier).retryLastMessage();
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    bool isDesktop,
    String? email,
    ChatState chatState,
    UnifiedShellScope? shellScope,
  ) {
    final hasCustomTitle =
        chatState.activeConversationTitle.trim().isNotEmpty &&
            chatState.messages.isNotEmpty;
    final isCompact = MediaQuery.of(context).size.width < 520;
    final headerTitle = hasCustomTitle
        ? chatState.activeConversationTitle
        : (isCompact ? 'Workspace' : 'Personal Intelligence Workspace');

    return Container(
      height: 58,
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 10 : 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFF00251D).withOpacity(0.06),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                if (!isDesktop)
                  Builder(
                    builder: (ctx) => IconButton(
                      icon: const Icon(Icons.menu_rounded, color: Color(0xFF00251D)),
                      tooltip: 'Open Workspace Menu',
                      onPressed: () {
                        if (shellScope != null) {
                          shellScope.openDrawer();
                        } else {
                          Scaffold.of(ctx).openDrawer();
                        }
                      },
                    ),
                  ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    headerTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'serif',
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF00251D),
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Single central workspace: Today/Profile/Health/Botanical
          // live strictly in the left sidebar navigation (no duplicate top-right search).
          const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ChatState chatState) {
    final starterQuestions =
        recommendedQuestionsForProfile(chatState.userProfile);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF0EC),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF00251D).withOpacity(0.1),
                  ),
                ),
                child: const Icon(
                  Icons.psychology_outlined,
                  size: 28,
                  color: Color(0xFF00251D),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Continuous Body Intelligence',
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF00251D),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Explore nutritional calculations, lab biomarkers, research papers, '
                  'botanical safety, and personalized habit protocols grounded in your baseline state.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: const Color(0xFF00251D).withOpacity(0.65),
                    height: 1.4,
                  ),
                ),
              ),
              if (starterQuestions.isNotEmpty) ...[
                const SizedBox(height: 22),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: starterQuestions
                      .map(
                        (question) => ActionChip(
                          label: Text(
                            question,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF00251D),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          backgroundColor: Colors.white,
                          side: BorderSide(
                            color: const Color(0xFF00251D).withOpacity(0.14),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          onPressed: chatState.isGenerating
                              ? null
                              : () {
                                  ref
                                      .read(chatStreamProvider.notifier)
                                      .sendMessage(question);
                                },
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleMultimodalPicker(
    BuildContext context, {
    required MultimodalIntakeMode mode,
  }) async {
    final payload = await showMultimodalIntakeSheet(context, mode: mode);
    if (payload == null || !mounted) return;

    final promptText = payload.promptText.trim().isNotEmpty
        ? payload.promptText.trim()
        : (payload.inputType == UserInputType.barcode
            ? payload.promptText.trim()
            : 'Analyze attached ${payload.fileName ?? payload.inputType.name}');

    final attachments = <ChatAttachment>[
      if (payload.fileBytes != null || payload.fileName != null)
        ChatAttachment(
          id: 'att_${DateTime.now().millisecondsSinceEpoch}',
          fileName: payload.fileName ?? 'upload.bin',
          mimeType: payload.mimeType ?? 'application/octet-stream',
          fileBytes: payload.fileBytes,
          fileSizeBytes: payload.fileBytes?.length,
        ),
    ];

    await ref.read(chatStreamProvider.notifier).sendMessage(
          promptText,
          attachments: attachments,
        );
  }
}

class _TextPromptDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String submitLabel;

  const _TextPromptDialog({
    required this.title,
    required this.hint,
    required this.submitLabel,
  });

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardFirstPopScope(
      child: AlertDialog(
        title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        minLines: 1,
        decoration: InputDecoration(
          hintText: widget.hint,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.submitLabel),
        ),
        ],
      ),
    );
  }
}
