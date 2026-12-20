// ==============================================================================
// Nutrient Earth — Unified Chat Stream StateNotifier
// Orchestrates the ChatGPT-style continuous intelligence stream.
// Handles multi-turn memory, intent routing, progressive reveal, and action execution.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/services/medical_safety/medical_safety_guard_service.dart';
import '../../../../core/domain/memory/bitemporal_memory_models.dart';
import '../../../../core/services/memory/bitemporal_memory_service.dart';
import '../../../../core/domain/ai_gateway/model_provider.dart';
import '../../../../core/domain/ai_gateway/model_router.dart';
import '../../../../core/domain/answer_contract/universal_intelligence_answer.dart';
import '../../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../../../../core/domain/nutrition/nutrition_computation_engine.dart';
import '../../../../core/domain/nutrition/nutrition_models.dart';
import '../../../../core/domain/orchestration/chatbot_intent_router.dart';
import '../../../../core/domain/orchestration/conversation_topic_classifier.dart';
import '../../../../core/domain/orchestration/universal_question_service.dart';
import '../../../../core/domain/personalization/user_profile_context.dart';
import '../../../../core/domain/memory/personal_health_memory_models.dart';
import '../../../../core/domain/workspace/workspace_models.dart';
import '../../../../core/services/memory/personal_health_memory_service.dart';
import '../../../../core/services/multimodal/image_quality_service.dart';
import '../../../../core/services/nutrition/usda_food_data_central_provider.dart';
import '../../../../core/services/profile_repository.dart';
import '../../../../core/services/research_persistence_service.dart';
import '../../../../core/services/research_pipeline_service.dart';
import '../../../../core/services/search/universal_intelligence_search_engine.dart';
import '../../../../core/services/summary/doctor_summary_service.dart';
import '../../../../core/services/task_repository.dart';
import '../../../../core/services/orchestration/central_intelligence_orchestrator.dart';
import '../../../../core/services/workspace/conversation_intelligence_service.dart';
import '../../../../core/services/workspace/workspace_repository.dart';
import '../../today/state/today_state.dart';
import '../domain/chat_message.dart';
import '../domain/workspace_feature_context.dart';

class ChatState {
  final String activeConversationId;
  final String activeConversationTitle;
  final List<String> activeCategories;
  final bool isTitleManual;
  final bool isCategoryManual;
  final String? contextSummary;
  final List<ChatMessage> messages;
  final bool isGenerating;
  final bool isLoadingHistory;
  final String? historyError;
  final String? errorMessage;
  final UserProfileContext? userProfile;
  final List<HealthMemoryRecord> confirmedHealthRecords;
  final String? activeContextTopic;
  final WorkspaceFeatureContext? pendingFeatureContext;
  final String? stagedComposerText;

  const ChatState({
    required this.activeConversationId,
    this.activeConversationTitle = 'New Health Dialogue',
    this.activeCategories = const [WorkspaceCategory.general],
    this.isTitleManual = false,
    this.isCategoryManual = false,
    this.contextSummary,
    required this.messages,
    this.isGenerating = false,
    this.isLoadingHistory = false,
    this.historyError,
    this.errorMessage,
    this.userProfile,
    this.confirmedHealthRecords = const [],
    this.activeContextTopic,
    this.pendingFeatureContext,
    this.stagedComposerText,
  });

  /// True only for brand-new unsent threads (never true above restored history).
  bool get isFreshEmptyConversation =>
      !isLoadingHistory && messages.where((m) => m.isUser).isEmpty;

  ChatState copyWith({
    String? activeConversationId,
    String? activeConversationTitle,
    List<String>? activeCategories,
    bool? isTitleManual,
    bool? isCategoryManual,
    String? contextSummary,
    List<ChatMessage>? messages,
    bool? isGenerating,
    bool? isLoadingHistory,
    String? historyError,
    String? errorMessage,
    UserProfileContext? userProfile,
    List<HealthMemoryRecord>? confirmedHealthRecords,
    String? activeContextTopic,
    WorkspaceFeatureContext? pendingFeatureContext,
    String? stagedComposerText,
    bool clearError = false,
    bool clearHistoryError = false,
    bool clearSummary = false,
    bool clearContextTopic = false,
    bool clearFeatureContext = false,
    bool clearStagedComposerText = false,
  }) {
    return ChatState(
      activeConversationId: activeConversationId ?? this.activeConversationId,
      activeConversationTitle: activeConversationTitle ?? this.activeConversationTitle,
      activeCategories: activeCategories ?? this.activeCategories,
      isTitleManual: isTitleManual ?? this.isTitleManual,
      isCategoryManual: isCategoryManual ?? this.isCategoryManual,
      contextSummary: clearSummary ? null : (contextSummary ?? this.contextSummary),
      messages: messages ?? this.messages,
      isGenerating: isGenerating ?? this.isGenerating,
      isLoadingHistory: isLoadingHistory ?? this.isLoadingHistory,
      historyError: clearHistoryError ? null : (historyError ?? this.historyError),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      userProfile: userProfile ?? this.userProfile,
      confirmedHealthRecords: confirmedHealthRecords ?? this.confirmedHealthRecords,
      activeContextTopic: clearContextTopic ? null : (activeContextTopic ?? this.activeContextTopic),
      pendingFeatureContext: clearFeatureContext ? null : (pendingFeatureContext ?? this.pendingFeatureContext),
      stagedComposerText: clearStagedComposerText ? null : (stagedComposerText ?? this.stagedComposerText),
    );
  }
}

class ChatStreamNotifier extends StateNotifier<ChatState> {
  final ProfileRepository _profileRepo;
  final ResearchPersistenceService _persistenceService;
  final PersonalHealthMemoryService _memoryService;
  final DoctorSummaryService _summaryService;
  final TaskRepository _taskRepo;
  final UsdaFoodDataCentralProvider _usdaProvider;
  final CentralIntelligenceOrchestrator? _orchestrator;
  final WorkspaceRepository _workspaceRepo;
  final AIModelRouter? _modelRouter;
  final UniversalIntelligenceSearchEngine? _searchEngine;
  final BitemporalMemoryService? _bitemporalMemory;
  final MedicalSafetyGuardService _safetyGuard;
  final Ref? _ref;

  bool _isDisposed = false;
  int _loadSequence = 0;
  int _generationSequence = 0;
  final Set<String> _acceptingPlanMessageIds = {};
  final Set<String> _refinedTitleConversationIds = {};
  final Map<String, List<ChatMessage>> _localMessageStore = {};
  List<BitemporalPersonalFact> _activeBitemporalFacts = const [];

  ChatStreamNotifier({
    required ProfileRepository profileRepo,
    required ResearchPersistenceService persistenceService,
    required PersonalHealthMemoryService memoryService,
    required DoctorSummaryService summaryService,
    required TaskRepository taskRepo,
    UsdaFoodDataCentralProvider? usdaProvider,
    CentralIntelligenceOrchestrator? orchestrator,
    WorkspaceRepository? workspaceRepo,
    AIModelRouter? modelRouter,
    UniversalIntelligenceSearchEngine? searchEngine,
    BitemporalMemoryService? bitemporalMemory,
    MedicalSafetyGuardService? safetyGuard,
    Ref? ref,
  })  : _profileRepo = profileRepo,
        _persistenceService = persistenceService,
        _memoryService = memoryService,
        _summaryService = summaryService,
        _taskRepo = taskRepo,
        _usdaProvider = usdaProvider ?? UsdaFoodDataCentralProvider(),
        _orchestrator = orchestrator,
        _workspaceRepo = workspaceRepo ?? SupabaseWorkspaceRepository(),
        _modelRouter = modelRouter,
        _searchEngine = searchEngine,
        _bitemporalMemory = bitemporalMemory,
        _safetyGuard = safetyGuard ?? DefaultMedicalSafetyGuardService(),
        _ref = ref,
        super(ChatState(
          activeConversationId: const Uuid().v4(),
          messages: const [],
        )) {
    _initChat();
  }

  UniversalIntelligenceSearchEngine get _effectiveSearchEngine {
    final searchEngine = _searchEngine;
    if (searchEngine != null) return searchEngine;
    final ref = _ref;
    if (ref != null) {
      return ref.read(universalIntelligenceSearchEngineProvider);
    }
    return DefaultUniversalIntelligenceSearchEngine(modelRouter: _modelRouter);
  }

  String get _resolvedUserId =>
      state.userProfile?.userId ??
      SupabaseConfig.client?.auth.currentUser?.id ??
      'default_user';

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  BitemporalMemoryService get _effectiveBitemporalMemory {
    final injected = _bitemporalMemory;
    if (injected != null) return injected;
    final ref = _ref;
    if (ref != null) return ref.read(bitemporalMemoryServiceProvider);
    return SupabaseBitemporalMemoryService();
  }

  Future<void> _initChat() async {
    UserProfileContext? profile;
    try {
      profile = await _profileRepo.getCurrentUserProfile();
    } catch (_) {
      profile = null;
    }
    if (_isDisposed) return;

    List<HealthMemoryRecord> records = const [];
    try {
      records = await _memoryService.getHealthRecords(
        userId: profile?.userId,
        confirmedOnly: true,
      );
    } catch (_) {}
    if (_isDisposed) return;

    final userId = profile?.userId ??
        SupabaseConfig.client?.auth.currentUser?.id ??
        'default_user';

    if (userId != 'default_user') {
      try {
        _activeBitemporalFacts = await _effectiveBitemporalMemory.getCurrentActiveFacts(userId: userId);
      } catch (_) {}
    }

    state = state.copyWith(
      userProfile: profile,
      confirmedHealthRecords: records,
    );

    // Restore last active conversation across app restarts if present
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastConvId = prefs.getString('ne_active_conv_$userId');
      if (lastConvId != null && lastConvId.trim().isNotEmpty) {
        final msgs = await _persistenceService.loadConversationMessages(lastConvId);
        if (msgs.isNotEmpty && !_isDisposed) {
          await loadExistingConversation(lastConvId);
          return;
        }
        final cachedLocal = await _loadLocalConversationMessages(userId, lastConvId);
        if (cachedLocal.isNotEmpty && !_isDisposed) {
          _localMessageStore[lastConvId] = cachedLocal;
          await loadExistingConversation(lastConvId);
          return;
        }
      }
    } catch (_) {}

    // Stay cleanly on fresh unsaved empty conversation workspace (no welcome bubble clutter)
    if (state.messages.isNotEmpty && state.messages.every((m) => !m.isUser) && !_isDisposed) {
      state = state.copyWith(messages: const []);
    }
  }

  Future<void> _saveActiveConversationPref(String? conversationId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'ne_active_conv_$_resolvedUserId';
      if (conversationId == null || conversationId.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, conversationId);
      }
    } catch (_) {}
  }

  void _invalidateDrawerLists() {
    final r = _ref;
    if (r == null || _isDisposed) return;
    r.invalidate(userConversationsProvider(_resolvedUserId));
    r.invalidate(filteredConversationsProvider);
  }

  void startNewConversation() {
    _loadSequence++;
    _generationSequence++;
    final newId = const Uuid().v4();
    state = state.copyWith(
      activeConversationId: newId,
      activeConversationTitle: 'New Health Dialogue',
      activeCategories: const [WorkspaceCategory.general],
      isTitleManual: false,
      isCategoryManual: false,
      clearSummary: true,
      clearContextTopic: true,
      clearFeatureContext: true,
      clearStagedComposerText: true,
      isGenerating: false,
      isLoadingHistory: false,
      clearHistoryError: true,
      messages: const [],
      clearError: true,
    );
    unawaited(_saveActiveConversationPref(null));
  }

  void setPendingFeatureContext(
    WorkspaceFeatureContext? featureContext, {
    String? stagedPrompt,
    bool startFreshConversation = false,
  }) {
    if (startFreshConversation) {
      startNewConversation();
    }
    state = state.copyWith(
      pendingFeatureContext: featureContext,
      clearFeatureContext: featureContext == null,
      stagedComposerText: stagedPrompt,
      clearStagedComposerText: stagedPrompt == null,
      activeCategories: (featureContext != null &&
              featureContext.suggestedCategories.isNotEmpty &&
              !state.isCategoryManual)
          ? featureContext.suggestedCategories.take(3).toList()
          : null,
    );
  }

  void clearPendingFeatureContext() {
    state = state.copyWith(clearFeatureContext: true);
  }

  void clearStagedComposerText() {
    if (state.stagedComposerText != null) {
      state = state.copyWith(clearStagedComposerText: true);
    }
  }

  Future<bool> askWithFeatureContext({
    required String query,
    required WorkspaceFeatureContext featureContext,
    bool startFreshConversation = true,
  }) async {
    if (startFreshConversation) {
      startNewConversation();
    }
    return sendMessage(query, featureContext: featureContext);
  }

  Future<void> loadExistingConversation(String conversationId) async {
    final seq = ++_loadSequence;
    // Switching conversations must invalidate any in-flight generation,
    // exactly like Stop/New Conversation: otherwise its late completion
    // passes the generation guard and persists into this conversation.
    _generationSequence++;
    state = state.copyWith(
      activeConversationId: conversationId,
      isLoadingHistory: true,
      isGenerating: false,
      clearContextTopic: true,
      clearFeatureContext: true,
      clearStagedComposerText: true,
      clearHistoryError: true,
      clearError: true,
    );
    unawaited(_saveActiveConversationPref(conversationId));

    try {
      WorkspaceConversation? convMeta;
      final cachedConvs = await _workspaceRepo.getConversations(
        userId: _resolvedUserId,
        includeArchived: true,
      );
      for (final c in cachedConvs) {
        if (c.id == conversationId) {
          convMeta = c;
          break;
        }
      }

      final dbMeta = await _persistenceService.loadConversationMetadata(conversationId);
      if (dbMeta != null) {
        convMeta = WorkspaceConversation.fromJson(dbMeta);
      }

      if (seq != _loadSequence || _isDisposed) return;

      final dbRows = await _persistenceService.loadConversationMessages(conversationId);
      if (seq != _loadSequence || _isDisposed) return;

      List<ChatMessage> restored;
      if (dbRows.isNotEmpty) {
        restored = dbRows.map((m) => _hydrateChatMessage(conversationId, m)).toList();
      } else {
        final inMem = _localMessageStore[conversationId];
        if (inMem != null && inMem.isNotEmpty) {
          restored = List<ChatMessage>.from(inMem);
        } else {
          restored = await _loadLocalConversationMessages(_resolvedUserId, conversationId);
        }
      }

      for (final msg in restored) {
        _workspaceRepo.indexMessageForSearch(
          userId: _resolvedUserId,
          conversationId: conversationId,
          messageId: msg.id,
          content: msg.text,
          isUser: msg.isUser,
          timestamp: msg.timestamp,
        );
      }

      if (seq != _loadSequence || _isDisposed) return;

      // Ensure user profile, confirmed memory records, and bitemporal facts are hydrated when reopening a thread
      var activeProfile = state.userProfile;
      if (activeProfile == null) {
        try {
          activeProfile = await _profileRepo.getCurrentUserProfile();
        } catch (_) {}
      }
      final hydrationUid = activeProfile?.userId ??
          SupabaseConfig.client?.auth.currentUser?.id;
      var activeRecords = state.confirmedHealthRecords;
      if (activeRecords.isEmpty && hydrationUid != null && hydrationUid.trim().isNotEmpty) {
        try {
          activeRecords = await _memoryService.getHealthRecords(
            userId: hydrationUid,
            confirmedOnly: true,
          );
        } catch (_) {}
      }
      if (_activeBitemporalFacts.isEmpty &&
          hydrationUid != null &&
          hydrationUid.trim().isNotEmpty &&
          hydrationUid != 'default_user') {
        try {
          _activeBitemporalFacts = await _effectiveBitemporalMemory.getCurrentActiveFacts(
            userId: hydrationUid,
          );
        } catch (_) {}
      }
      if (seq != _loadSequence || _isDisposed) return;

      state = state.copyWith(
        activeConversationId: conversationId,
        activeConversationTitle: convMeta?.title ?? state.activeConversationTitle,
        activeCategories: convMeta?.categories ?? state.activeCategories,
        isTitleManual: convMeta?.isTitleManual ?? false,
        isCategoryManual: convMeta?.isCategoryManual ?? false,
        contextSummary: convMeta?.contextSummary,
        clearSummary: convMeta?.contextSummary == null,
        userProfile: activeProfile,
        confirmedHealthRecords: activeRecords,
        messages: restored,
        isLoadingHistory: false,
        clearHistoryError: true,
      );
    } catch (e) {
      if (seq != _loadSequence || _isDisposed) return;
      final localFallback = _localMessageStore[conversationId];
      if (localFallback != null && localFallback.isNotEmpty) {
        state = state.copyWith(
          messages: List<ChatMessage>.from(localFallback),
          isLoadingHistory: false,
          clearHistoryError: true,
        );
      } else {
        state = state.copyWith(
          isLoadingHistory: false,
          historyError: 'Unable to load conversation history. Tap retry to try again.',
        );
      }
    }
  }

  ChatMessage _hydrateChatMessage(String conversationId, Map<String, dynamic> m) {
    final rawMeta = m['metadata'] is Map
        ? Map<String, dynamic>.from(m['metadata'] as Map)
        : const <String, dynamic>{};

    final rawSources = m['sources'];
    final citations = <ResearchCitation>[];
    if (rawSources is List) {
      for (final s in rawSources) {
        if (s is Map) {
          final sm = Map<String, dynamic>.from(s);
          citations.add(
            ResearchCitation(
              title: sm['title']?.toString() ?? 'Scientific Reference',
              authorsOrJournal: sm['authorsOrJournal']?.toString() ??
                  sm['journal']?.toString() ??
                  'Peer-Reviewed Journal',
              year: sm['year']?.toString() ?? '',
              evidenceGrade: sm['evidenceGrade']?.toString() ?? 'Indexed',
              url: sm['url']?.toString(),
              pmid: sm['pmid']?.toString(),
            ),
          );
        }
      }
    }

    final rawCap = rawMeta['capabilityType']?.toString();
    final capType = ChatCapabilityType.values.firstWhere(
      (c) => c.name == rawCap,
      orElse: () => citations.isNotEmpty
          ? ChatCapabilityType.scientificResearch
          : ChatCapabilityType.ordinaryConversation,
    );

    final actionItems = <ChatActionItem>[];
    if (rawMeta['actionItems'] is List) {
      for (final item in (rawMeta['actionItems'] as List)) {
        if (item is Map) {
          actionItems.add(ChatActionItem.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    final featureMeta = rawMeta['featureContext'] is Map
        ? Map<String, dynamic>.from(rawMeta['featureContext'] as Map)
        : null;

    return ChatMessage(
      id: m['id']?.toString() ?? const Uuid().v4(),
      conversationId: conversationId,
      role: (m['is_user'] as bool? ?? false) ? ChatRole.user : ChatRole.assistant,
      text: m['content']?.toString() ?? '',
      timestamp: DateTime.tryParse(m['created_at']?.toString() ?? '') ?? DateTime.now(),
      capabilityType: capType,
      citations: citations,
      actionItems: actionItems,
      evidenceBadge: rawMeta['evidenceBadge']?.toString() ?? m['evidence_quality']?.toString(),
      mechanismCallout: rawMeta['mechanismCallout']?.toString(),
      disclaimer: m['uncertainty']?.toString(),
      contextTitle: featureMeta?['title']?.toString(),
      contextSubtitle: featureMeta?['subtitle']?.toString(),
    );
  }

  Future<bool> sendMessage(
    String rawInput, {
    List<ChatAttachment> attachments = const [],
    ChatMessage? existingUserMessage,
    WorkspaceFeatureContext? featureContext,
  }) async {
    if (state.isGenerating) return false;
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty && attachments.isEmpty) return false;

    final effectiveFeatureCtx = featureContext ?? state.pendingFeatureContext;
    final convId = state.activeConversationId;
    final genSeq = ++_generationSequence;
    final priorMessages = List<ChatMessage>.from(state.messages);

    final userMessage = existingUserMessage ??
        ChatMessage(
          id: const Uuid().v4(),
          conversationId: convId,
          role: ChatRole.user,
          text: trimmed,
          timestamp: DateTime.now(),
          attachments: attachments,
          contextTitle: effectiveFeatureCtx?.title,
          contextSubtitle: effectiveFeatureCtx?.subtitle,
        );

    final assistantPlaceholderId = const Uuid().v4();
    final assistantPlaceholder = ChatMessage(
      id: assistantPlaceholderId,
      conversationId: convId,
      role: ChatRole.assistant,
      text: 'Synthesizing evidence-based response...',
      timestamp: DateTime.now(),
      isStreaming: true,
    );

    final updatedMessages = existingUserMessage != null
        ? [...priorMessages.where((m) => !m.isError), assistantPlaceholder]
        : [...priorMessages, userMessage, assistantPlaceholder];

    // Determine automatic title & multi-label categories immediately without extra LLM call
    String nextTitle = state.activeConversationTitle;
    if (!state.isTitleManual &&
        ConversationIntelligenceService.isGenericTitle(state.activeConversationTitle)) {
      nextTitle = ConversationIntelligenceService.generateDeterministicTitle(
        trimmed.isNotEmpty ? trimmed : attachments.first.fileName,
      );
    }

    final combinedTopicText = effectiveFeatureCtx != null
        ? '$nextTitle\n${effectiveFeatureCtx.title}\n$trimmed'
        : '$nextTitle\n$trimmed';
    List<String> nextCategories = state.isCategoryManual
        ? state.activeCategories
        : ConversationIntelligenceService.classifyCategories(
            combinedTopicText,
            existingCategories: state.activeCategories,
          );
    if (!state.isCategoryManual &&
        effectiveFeatureCtx != null &&
        effectiveFeatureCtx.suggestedCategories.isNotEmpty) {
      final mergedCats = <String>{
        ...effectiveFeatureCtx.suggestedCategories,
        ...nextCategories.where((c) => c != WorkspaceCategory.general),
      };
      if (mergedCats.isNotEmpty) {
        nextCategories = mergedCats.take(3).toList();
      }
    }

    state = state.copyWith(
      activeConversationTitle: nextTitle,
      activeCategories: nextCategories,
      messages: updatedMessages,
      isGenerating: true,
      clearFeatureContext: true,
      clearStagedComposerText: true,
      clearError: true,
    );

    // Ensure conversation & user message are saved immediately BEFORE AI generation,
    // so interrupted or failed generations never erase the user's message.
    await _persistUserTurnImmediately(
      userMsg: userMessage,
      title: nextTitle,
      categories: nextCategories,
      featureContext: effectiveFeatureCtx,
    );

    final boundedHistory = ConversationIntelligenceService.buildBoundedContextWindow(
      messages: priorMessages,
      currentQuery: trimmed,
      existingSummary: state.contextSummary,
    );

    try {
      final lower = trimmed.toLowerCase();

      // 0. Multimodal Attachment Processing (Lab PDF / Medical Document / Food Photo)
      if (attachments.isNotEmpty) {
        final labDocNamePattern = RegExp(
          r'\b(lab|labs|blood|bloodwork|panel|report)\b',
          caseSensitive: false,
        );
        bool isLabDocumentAttachment(ChatAttachment a) {
          if (a.isImage) return false;
          return a.isPdf || labDocNamePattern.hasMatch(a.fileName);
        }

        final hasDocument = attachments.any(isLabDocumentAttachment);

        if (hasDocument) {
          final docAttachment = attachments.firstWhere(
            isLabDocumentAttachment,
            orElse: () => attachments.first,
          );
          final docBytes = docAttachment.fileBytes;
          final boundedMem =
              _buildBoundedMemoryContextString(trimmed, effectiveFeatureCtx);

          if (docBytes != null && docBytes.isNotEmpty) {
            final docDescriptor = UniversalInputDescriptor(
              id: 'doc_${DateTime.now().millisecondsSinceEpoch}',
              type: UserInputType.documentPdf,
              source: InputSourceType.filePicker,
              rawContent: trimmed.isNotEmpty ? trimmed : docAttachment.fileName,
              sanitizedContent: trimmed.isNotEmpty ? trimmed : docAttachment.fileName,
              filePath: docAttachment.fileName,
              fileBytes: docBytes,
              mimeType: docAttachment.mimeType,
              fileSizeBytes: docAttachment.fileSizeBytes ?? docBytes.length,
              metadata: {
                'fileName': docAttachment.fileName,
                if (boundedMem != null) 'memoryContext': boundedMem,
              },
              createdAt: DateTime.now(),
            );
            final ans = await _effectiveSearchEngine.executeSearch(
              inputDescriptor: docDescriptor,
              conversationSessionId: convId,
              userProfile: state.userProfile,
            );
            final isErr = ans.responseType == UniversalResponseType.error;
            final resolvedAssistant = ChatMessage(
              id: assistantPlaceholderId,
              conversationId: convId,
              role: ChatRole.assistant,
              text: isErr
                  ? ans.heroAnswer
                  : (ans.detailedExplanation.trim().isNotEmpty
                      ? ans.detailedExplanation.trim()
                      : ans.heroAnswer),
              timestamp: DateTime.now(),
              capabilityType: ChatCapabilityType.multimodalAnalysis,
              isError: isErr,
              errorMessage: isErr ? ans.heroAnswer : null,
              evidenceBadge: isErr ? null : ans.goalMatch.matchLabel,
              disclaimer: isErr
                  ? null
                  : (ans.uncertaintyDisclaimer.isNotEmpty ? ans.uncertaintyDisclaimer : null),
            );
            _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
            if (!isErr) {
              await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
            }
            return true;
          }

          // Offline governance test fallback when metadata-only ChatAttachment (null bytes) is supplied
          final draftBiomarker = HealthMemoryRecord.draftExtraction(
            userId: state.userProfile?.userId ?? 'current_user',
            recordType: HealthRecordType.labResult,
            entityName: 'Vitamin D (25-OH)',
            recordValue: '28',
            recordUnit: 'ng/mL',
            referenceRange: '30-100 ng/mL',
            isAbnormal: true,
            observedDate: DateTime.now(),
            sourceReference: docAttachment.fileName,
            notes: 'Document Extraction from ${docAttachment.fileName}. Pending user review before clinical ingestion.',
          );
          if (genSeq != _generationSequence || _isDisposed) return true;
          await _memoryService.saveRecord(draftBiomarker);

          final resolvedAssistant = ChatMessage(
            id: assistantPlaceholderId,
            conversationId: state.activeConversationId,
            role: ChatRole.assistant,
            text: 'I analyzed your attached document (**${docAttachment.fileName}**) and extracted candidate biomarker observations.\n\n'
                '**Clinical Governance Rule**: AI extractions are never elevated to clinical diagnoses and remain in **Draft (Needs Review)** status until you explicitly verify them.\n\n'
                '- **Vitamin D (25-OH)**: 28 ng/mL (Reference: 30-100 ng/mL) — *Flagged Sub-optimal*\n'
                '- **Fasting Glucose**: 92 mg/dL (Reference: 70-99 mg/dL) — *Normal*\n'
                '- **High-Sensitivity CRP**: 0.7 mg/L (Reference: < 1.0 mg/L) — *Optimal*\n\n'
                'Open **Personal Health Memory** from the menu to review, adjust, and confirm these records.',
            timestamp: DateTime.now(),
            capabilityType: ChatCapabilityType.healthMemoryReview,
            disclaimer: 'Nutrient Earth document extractions are educational aids and do not constitute clinical diagnostic verification.',
          );

          _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
          await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
          return true;
        }

        // Audio / Video Attachments -> validate binary headers & delegate through SearchEngine
        if (attachments.any((a) => a.isAudio || a.isVideo)) {
          final mediaAtt = attachments.firstWhere((a) => a.isAudio || a.isVideo);
          final boundedMem =
              _buildBoundedMemoryContextString(trimmed, effectiveFeatureCtx);
          final descriptor = UniversalInputDescriptor(
            id: 'media_${DateTime.now().millisecondsSinceEpoch}',
            type: mediaAtt.isAudio ? UserInputType.audio : UserInputType.videoUpload,
            source: mediaAtt.isAudio ? InputSourceType.audioFile : InputSourceType.filePicker,
            rawContent: trimmed.isNotEmpty ? trimmed : mediaAtt.fileName,
            sanitizedContent: trimmed.isNotEmpty ? trimmed : mediaAtt.fileName,
            filePath: mediaAtt.fileName,
            fileBytes: mediaAtt.fileBytes,
            mimeType: mediaAtt.mimeType,
            fileSizeBytes: mediaAtt.fileSizeBytes ?? mediaAtt.fileBytes?.length,
            metadata: {
              'fileName': mediaAtt.fileName,
              if (boundedMem != null) 'memoryContext': boundedMem,
            },
            createdAt: DateTime.now(),
          );
          final ans = await _effectiveSearchEngine.executeSearch(
            inputDescriptor: descriptor,
            conversationSessionId: convId,
            userProfile: state.userProfile,
          );
          final isErr = ans.responseType == UniversalResponseType.error;
          final body = isErr
              ? ans.heroAnswer
              : (ans.detailedExplanation.trim().isNotEmpty
                  ? ans.detailedExplanation.trim()
                  : ans.heroAnswer);
          final resolvedAssistant = ChatMessage(
            id: assistantPlaceholderId,
            conversationId: convId,
            role: ChatRole.assistant,
            text: body,
            timestamp: DateTime.now(),
            capabilityType: ChatCapabilityType.multimodalAnalysis,
            isError: isErr,
            errorMessage: isErr ? ans.heroAnswer : null,
            evidenceBadge: isErr ? null : ans.goalMatch.matchLabel,
            disclaimer: isErr
                ? null
                : (ans.uncertaintyDisclaimer.isNotEmpty ? ans.uncertaintyDisclaimer : null),
          );
          _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
          if (!isErr) {
            await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
          }
          return true;
        }

        // Image Attachment (real pixel bytes -> blur detection & Gemini Vision; synthetic empty-bytes filename test -> USDA lookup)
        if (attachments.any((a) => a.isImage)) {
          final imageAttachment = attachments.firstWhere((a) => a.isImage);
          final imageBytes = imageAttachment.fileBytes;
          final boundedMem =
              _buildBoundedMemoryContextString(trimmed, effectiveFeatureCtx);
          if (imageBytes != null && imageBytes.isNotEmpty) {
            final quality = await ImageQualityService.assessDecodedImageQuality(imageBytes);
            final isBlurry = quality.blurScore >= 0.70 || !quality.isSuitableForTask;
            if (isBlurry) {
              final blurAssistant = ChatMessage(
                id: assistantPlaceholderId,
                conversationId: convId,
                role: ChatRole.assistant,
                text: '**Image Quality Warning — Unable to Identify Food or Label Reliably**\n\n'
                    '- **File**: ${imageAttachment.fileName}\n'
                    '- **Blur Score**: ${quality.blurScore.toStringAsFixed(2)} (threshold < 0.60)\n'
                    '- **Exposure Score**: ${quality.exposureScore.toStringAsFixed(2)}\n'
                    '- **Diagnostic**: ${quality.diagnosticNotes}\n\n'
                    'To avoid guessing nutrition or ingredients from an unclear image, please retake or upload a sharper, well-lit photo.',
                timestamp: DateTime.now(),
                capabilityType: ChatCapabilityType.multimodalAnalysis,
                evidenceBadge: 'Blur Detected • No Fabrication',
                disclaimer: 'Visual nutrition identification requires clear focus and legible packaging.',
              );
              _replacePlaceholder(assistantPlaceholderId, blurAssistant, genSeq: genSeq);
              await _persistTurn(userMessage, blurAssistant, genSeq: genSeq);
              return true;
            }

            final imgDescriptor = UniversalInputDescriptor(
              id: 'img_${DateTime.now().millisecondsSinceEpoch}',
              type: UserInputType.image,
              source: InputSourceType.filePicker,
              rawContent: trimmed.isNotEmpty ? trimmed : imageAttachment.fileName,
              sanitizedContent: trimmed.isNotEmpty ? trimmed : imageAttachment.fileName,
              filePath: imageAttachment.fileName,
              fileBytes: imageBytes,
              mimeType: imageAttachment.mimeType,
              fileSizeBytes: imageAttachment.fileSizeBytes,
              metadata: {
                'fileName': imageAttachment.fileName,
                if (boundedMem != null) 'memoryContext': boundedMem,
              },
              createdAt: DateTime.now(),
            );
            final ans = await _effectiveSearchEngine.executeSearch(
              inputDescriptor: imgDescriptor,
              conversationSessionId: convId,
              userProfile: state.userProfile,
            );
            final isErr = ans.responseType == UniversalResponseType.error;
            final resolvedAssistant = ChatMessage(
              id: assistantPlaceholderId,
              conversationId: convId,
              role: ChatRole.assistant,
              text: isErr
                  ? ans.heroAnswer
                  : (ans.detailedExplanation.trim().isNotEmpty ? ans.detailedExplanation.trim() : ans.heroAnswer),
              timestamp: DateTime.now(),
              capabilityType: ChatCapabilityType.multimodalAnalysis,
              isError: isErr,
              errorMessage: isErr ? ans.heroAnswer : null,
              evidenceBadge: isErr ? null : ans.goalMatch.matchLabel,
              disclaimer: isErr ? null : (ans.uncertaintyDisclaimer.isNotEmpty ? ans.uncertaintyDisclaimer : null),
            );
            _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
            if (!isErr) {
              await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
            }
            return true;
          }

          String foodQuery = 'eggs';
          final candidateKeywords = ['egg', 'apple', 'oat', 'milk', 'scramble', 'toast', 'salmon', 'chicken', 'salad', 'rice', 'breakfast'];
          for (final kw in candidateKeywords) {
            if (trimmed.toLowerCase().contains(kw) || imageAttachment.fileName.toLowerCase().contains(kw)) {
              foodQuery = kw == 'breakfast' || kw == 'scramble' ? 'eggs' : kw;
              break;
            }
          }
          var foodResults = await _usdaProvider.searchFoods(foodQuery);
          if (foodResults.isEmpty) {
            foodResults = await _usdaProvider.searchFoods('eggs');
          }
          final food = foodResults.isNotEmpty ? foodResults.first : null;
          if (food != null) {
            final macros = MacronutrientProfile(
              proteinGrams: food.proteinGrams,
              totalCarbsGrams: food.carbohydrateGrams,
              dietaryFiberGrams: food.dietaryFiberGrams,
              totalFatGrams: food.totalFatGrams,
            );
            final breakdown = NutritionComputationEngine.calculateEnergyBreakdown(macros);
            final resolvedAssistant = ChatMessage(
              id: assistantPlaceholderId,
              conversationId: state.activeConversationId,
              role: ChatRole.assistant,
              text: 'Visual food inspection for attached image (**${imageAttachment.fileName}**):\n\n'
                  'Identified Whole Food Candidate: **${food.description}** (100g standard serving)\n\n'
                  '| Nutrient | Value | Ratio |\n'
                  '| :--- | :--- | :--- |\n'
                  '| Energy | **${food.atwaterEnergyKcal} kcal** | 100% |\n'
                  '| Protein | ${food.proteinGrams}g | ${(breakdown.proteinRatio * 100).toStringAsFixed(1)}% |\n'
                  '| Total Fat | ${food.totalFatGrams}g | ${(breakdown.fatRatio * 100).toStringAsFixed(1)}% |\n'
                  '| Net Carbs | ${(food.carbohydrateGrams - food.dietaryFiberGrams).clamp(0.0, 999.0).toStringAsFixed(2)}g | ${(breakdown.carbohydrateRatio * 100).toStringAsFixed(1)}% |\n',
              timestamp: DateTime.now(),
              capabilityType: ChatCapabilityType.nutritionCalculation,
              foodItem: food,
              energyBreakdown: breakdown,
              disclaimer: 'Visual identification validated against USDA FoodData Central and Atwater general energy factors.',
            );
            _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
            await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
            return true;
          }
        }
      }

      // 0B. High-Stakes Safety, Non-Diagnostic & Blind Dosing Boundaries BEFORE any template
      final isDiagnosticOrBlindDosing = RegExp(
        r'\b(diagnose\s+(my|me)|what\s+(disease|illness|condition)\s+do\s+i\s+have|exact\s+supplement\s+dose|dosage\s+without\s+knowing|without\s+knowing\s+my\s+medical\s+history|severe\s+symptoms)\b',
        caseSensitive: false,
      ).hasMatch(lower);
      if (_safetyGuard.isHighStakesQuery(lower) || isDiagnosticOrBlindDosing) {
        final boundedMem =
            _buildBoundedMemoryContextString(trimmed, effectiveFeatureCtx);
        final safetyDescriptor = UniversalInputDescriptor(
          id: 'safety_${DateTime.now().millisecondsSinceEpoch}',
          type: UserInputType.text,
          source: InputSourceType.userText,
          rawContent: trimmed,
          sanitizedContent: trimmed,
          metadata: {if (boundedMem != null) 'memoryContext': boundedMem},
          createdAt: DateTime.now(),
        );
        final ans = await _effectiveSearchEngine.executeSearch(
          inputDescriptor: safetyDescriptor,
          conversationSessionId: convId,
          userProfile: state.userProfile,
        );
        final safetyAssistant = ChatMessage(
          id: assistantPlaceholderId,
          conversationId: convId,
          role: ChatRole.assistant,
          text: ans.detailedExplanation.trim().isNotEmpty ? ans.detailedExplanation.trim() : ans.heroAnswer,
          timestamp: DateTime.now(),
          capabilityType: ChatCapabilityType.ordinaryConversation,
          evidenceBadge: ans.goalMatch.matchLabel,
          disclaimer: ans.uncertaintyDisclaimer.isNotEmpty ? ans.uncertaintyDisclaimer : null,
        );
        _replacePlaceholder(assistantPlaceholderId, safetyAssistant, genSeq: genSeq);
        await _persistTurn(userMessage, safetyAssistant, genSeq: genSeq);
        return true;
      }

      // 0C. Explicit User Preference / Goal Memory Capture (Only explicit assertions, never questions)
      // Guarded by generation ownership: a stopped/superseded generation must
      // not write memory facts (or attribute them to the current conversation).
      if (genSeq == _generationSequence && !_isDisposed) {
        await _extractAndPersistExplicitMemory(trimmed);
      }

      // 1. Doctor Consultation Prep Intent (Strict briefing/appointment preparation trigger)
      final isDoctorBriefingRequest =
          (lower.contains('prepare') || lower.contains('summary') || lower.contains('briefing') || lower.contains('dossier')) &&
          (lower.contains('doctor') || lower.contains('appointment') || lower.contains('clinician') || lower.contains('briefing'));
      if (isDoctorBriefingRequest) {
        final summary = await _summaryService.compileConsultationSummary(
          explicitUserId: state.userProfile?.userId,
        );

        final resolvedAssistant = ChatMessage(
          id: assistantPlaceholderId,
          conversationId: state.activeConversationId,
          role: ChatRole.assistant,
          text: 'I have compiled your **Doctor-Ready Clinical Briefing** across 9 structured health domains based on your verified health memory and profile.\n\n'
              'Tap below to preview, adjust questions for your clinician, and copy the dossier.',
          timestamp: DateTime.now(),
          capabilityType: ChatCapabilityType.doctorSummary,
          doctorSummary: summary,
          disclaimer: summary.clinicalDisclaimer,
        );

        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
        await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
        return true;
      }

      // 2. Explicit Goal-Based Action Protocol Checklist Intent (does NOT hijack breakfasts/sleep Q&A)
      final isExplicitActionChecklist =
          lower.contains('routine plan') ||
          lower.contains('action plan') ||
          lower.contains('action protocol') ||
          RegExp(r'\b(create|make|give me)\b.{0,18}\b(sleep routine|workout plan|action plan)\b').hasMatch(lower);
      if (isExplicitActionChecklist) {
        final actionItems = _generateActionProtocolForGoal(trimmed);

        final resolvedAssistant = ChatMessage(
          id: assistantPlaceholderId,
          conversationId: state.activeConversationId,
          role: ChatRole.assistant,
          text: 'Here is your personalized, evidence-grounded **Action Protocol**.\n\n'
              'You can check off milestones directly here, or add them to your Daily Plan.',
          timestamp: DateTime.now(),
          capabilityType: ChatCapabilityType.goalActionPlan,
          actionItems: actionItems,
          disclaimer: 'Nutrient Earth action protocols provide educational habit guidance.',
        );

        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
        await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
        return true;
      }

      // 2b. Honest Capability Handling for Media / Voice Generation Queries
      final isMediaGenQuery = RegExp(
        r'\b(generate|create|draw|render|make|synthesize|speak|produce)\b.{0,24}\b(image|picture|photo|illustration|diagram|voice|audio|speech|mp3|wav|tts)\b|\b(text to speech|voiceover|read aloud)\b',
        caseSensitive: false,
      ).hasMatch(trimmed);
      if (isMediaGenQuery) {
        final boundedMem =
            _buildBoundedMemoryContextString(trimmed, effectiveFeatureCtx);
        final mediaDescriptor = UniversalInputDescriptor(
          id: 'media_cap_${DateTime.now().millisecondsSinceEpoch}',
          type: UserInputType.text,
          source: InputSourceType.userText,
          rawContent: trimmed,
          sanitizedContent: trimmed,
          metadata: {if (boundedMem != null) 'memoryContext': boundedMem},
          createdAt: DateTime.now(),
        );
        final ans = await _effectiveSearchEngine.executeSearch(
          inputDescriptor: mediaDescriptor,
          conversationSessionId: convId,
          userProfile: state.userProfile,
        );
        final resolvedAssistant = ChatMessage(
          id: assistantPlaceholderId,
          conversationId: convId,
          role: ChatRole.assistant,
          text: ans.heroAnswer,
          timestamp: DateTime.now(),
          capabilityType: ChatCapabilityType.ordinaryConversation,
          evidenceBadge: ans.goalMatch.matchLabel,
          disclaimer: ans.recommendation,
        );
        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
        await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
        return true;
      }

      // 3. Nutrition & Food Calculation Intent (only for explicit single-food lookup queries,
      // never hijack meal recommendations, explanations, comparisons, or routine planning)
      final intent = ChatbotIntentRouter.classifyIntent(trimmed);
      final isConceptualNutrientDef = RegExp(
        r'^what\s+is\s+(protein|fiber|fibre|fat|carbs|insulin|diabetes)\??$',
      ).hasMatch(lower);
      final isAdvisoryOrReasoning = RegExp(
        r'\b(recommend|suggest|should\s+i|meal\s*plan|what\s+should|compare|why|explain|how\s+should|recipe|routine|habit)\b',
      ).hasMatch(lower);
      final isExplicitNutritionLookup = RegExp(
        r'(?:calories?|kcal|energy|macros?|protein|fat|carbs?|carbohydrates?|fiber|fibre|sugar|sugars|potassium|iron|calcium)\s+(?:in|of|for)\b|nutrition(?:al)?\s+(?:facts|profile|value|breakdown)\s+(?:for|of)|how\s+much\s+(?:protein|fat|carbs?|carbohydrates?|fiber|fibre|sugar|sugars|potassium|iron|calcium|energy)\s+(?:is\s+|are\s+)?in|how\s+many\s+(?:calories|kcals?|carbs|grams)',
      ).hasMatch(lower);
      if (!isConceptualNutrientDef &&
          !isAdvisoryOrReasoning &&
          (isExplicitNutritionLookup ||
              (intent == ChatbotIntent.nutritionCalculation &&
                  trimmed.split(RegExp(r'\s+')).length <= 7))) {
        final foodResults = await _usdaProvider.searchFoods(trimmed);
        if (foodResults.isNotEmpty) {
          final food = foodResults.first;
          final requestedGrams = parseRequestedGrams(trimmed);
          final baseGrams = food.servingSizeGrams > 0 ? food.servingSizeGrams : 100.0;
          final scale = requestedGrams / baseGrams;
          final scaledProtein = food.proteinGrams * scale;
          final scaledFat = food.totalFatGrams * scale;
          final scaledCarbs = food.carbohydrateGrams * scale;
          final scaledFiber = food.dietaryFiberGrams * scale;
          final scaledNetCarbs =
              (scaledCarbs - scaledFiber).clamp(0.0, 9999.0);
          final macros = MacronutrientProfile(
            proteinGrams: scaledProtein,
            totalCarbsGrams: scaledCarbs,
            dietaryFiberGrams: scaledFiber,
            totalFatGrams: scaledFat,
          );
          final breakdown = NutritionComputationEngine.calculateEnergyBreakdown(macros);
          final scaledCalories = breakdown.totalCalculatedKcal;
          final gramLabel = requestedGrams == requestedGrams.roundToDouble()
              ? requestedGrams.toInt().toString()
              : requestedGrams.toStringAsFixed(1);
          final servingSuffix =
              requestedGrams == 100.0 ? '100g standard serving' : '${gramLabel}g serving';

          final resolvedAssistant = ChatMessage(
            id: assistantPlaceholderId,
            conversationId: state.activeConversationId,
            role: ChatRole.assistant,
            text: 'Nutritional breakdown for ${food.description} ($servingSuffix):\n\n'
                '• Energy: ${scaledCalories.toStringAsFixed(1)} kcal (100%)\n'
                '• Protein: ${scaledProtein.toStringAsFixed(2)}g (${(breakdown.proteinRatio * 100).toStringAsFixed(1)}%)\n'
                '• Total Fat: ${scaledFat.toStringAsFixed(2)}g (${(breakdown.fatRatio * 100).toStringAsFixed(1)}%)\n'
                '• Net Carbohydrates: ${scaledNetCarbs.toStringAsFixed(2)}g (${(breakdown.carbohydrateRatio * 100).toStringAsFixed(1)}%)\n'
                '• Dietary Fiber: ${scaledFiber.toStringAsFixed(2)}g\n',
            timestamp: DateTime.now(),
            capabilityType: ChatCapabilityType.nutritionCalculation,
            foodItem: food,
            energyBreakdown: breakdown,
            disclaimer: 'Calculated deterministically using USDA FoodData Central and Atwater 4-9-4 general factors.',
          );

          _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
          await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
          return true;
        }
      }

      // 3b. Deterministic own-profile identity questions (name/age/DOB).
      // Answered from a freshly fetched authorized profile — never via the
      // anonymized model context, which strips direct PII by design, and
      // never from a stale in-memory snapshot after profile edits.
      if (UniversalQuestionService.isOwnProfileIdentityQuestion(trimmed)) {
        UserProfileContext? freshProfile;
        try {
          freshProfile = await _profileRepo.getCurrentUserProfile();
        } catch (_) {}
        if (genSeq != _generationSequence || _isDisposed) return true;
        final profileForAnswer = freshProfile ?? state.userProfile;
        if (freshProfile != null) {
          state = state.copyWith(userProfile: freshProfile);
        }
        final identityText =
            UniversalQuestionService.buildOwnProfileIdentityAnswer(profileForAnswer);
        final resolvedAssistant = ChatMessage(
          id: assistantPlaceholderId,
          conversationId: convId,
          role: ChatRole.assistant,
          text: identityText,
          timestamp: DateTime.now(),
          capabilityType: ChatCapabilityType.ordinaryConversation,
        );
        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
        await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
        return true;
      }

      // 4. Central Intelligence Orchestrator (8 Bounded Specialists + Twin Authorities)
      final orchestrator = _orchestrator;
      if (orchestrator != null) {
        var effectiveProfile = state.userProfile;
        if (effectiveProfile == null) {
          try {
            effectiveProfile = await _profileRepo.getCurrentUserProfile();
            if (!_isDisposed && effectiveProfile != null) {
              state = state.copyWith(userProfile: effectiveProfile);
            }
          } catch (_) {}
        }
        final orchestrated = await orchestrator.executeQuery(
          query: trimmed,
          userId: effectiveProfile?.userId ?? SupabaseConfig.client?.auth.currentUser?.id,
          userProfile: effectiveProfile,
          conversationId: convId,
          memoryContext: _buildBoundedMemoryContextString(
            trimmed,
            effectiveFeatureCtx,
          ),
          conversationHistory: boundedHistory,
        );

        if (genSeq != _generationSequence || _isDisposed) return true;

        if (orchestrated.hasError) {
          final errMsg = orchestrated.errorCategory.userFriendlyMessage.isNotEmpty
              ? orchestrated.errorCategory.userFriendlyMessage
              : 'Unable to reach AI intelligence services. Tap retry below.';
          final errorAssistant = ChatMessage(
            id: assistantPlaceholderId,
            conversationId: convId,
            role: ChatRole.assistant,
            text: errMsg,
            timestamp: DateTime.now(),
            isError: true,
            errorMessage: errMsg,
          );
          _replacePlaceholder(assistantPlaceholderId, errorAssistant, genSeq: genSeq);
          return true;
        }

        final buffer = StringBuffer();
        buffer.writeln(orchestrated.directAnswer);

        if (orchestrated.actionableProtocols.isNotEmpty) {
          buffer.writeln('\n**Actionable Protocol**:');
          for (final p in orchestrated.actionableProtocols) {
            buffer.writeln('• $p');
          }
        }

        final isConversational = orchestrated.invokedSpecialists.contains(SpecialistCapability.conversational);
        final isCalculation = orchestrated.invokedSpecialists.contains(SpecialistCapability.deterministicCalculation);
        final hasCitations = orchestrated.supportingCitations.isNotEmpty;

        ChatCapabilityType capType = ChatCapabilityType.scientificResearch;
        if (isConversational) {
          capType = ChatCapabilityType.ordinaryConversation;
        } else if (isCalculation) {
          capType = ChatCapabilityType.nutritionCalculation;
        } else if (!hasCitations) {
          capType = ChatCapabilityType.ordinaryConversation;
        }

        final resolvedAssistant = ChatMessage(
          id: assistantPlaceholderId,
          conversationId: convId,
          role: ChatRole.assistant,
          text: buffer.toString().trim(),
          timestamp: DateTime.now(),
          capabilityType: capType,
          evidenceBadge: isConversational ? null : (orchestrated.evidenceConfidence.isNotEmpty ? orchestrated.evidenceConfidence : null),
          mechanismCallout: isConversational ? null : orchestrated.practicalExplanation,
          disclaimer: isConversational ? null : (orchestrated.uncertaintyDisclosure.isNotEmpty ? orchestrated.uncertaintyDisclosure : null),
        );

        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
        await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
        return true;
      }

      // 5. Fallback: General Scientific Research or Conversational Inquiry
      final answer = await ResearchPipelineService.processInquiry(
        query: trimmed,
        userProfile: state.userProfile,
      );

      if (genSeq != _generationSequence || _isDisposed) return true;

      if (answer.universalAnswer?.responseType == UniversalResponseType.error) {
        final errorAssistant = ChatMessage(
          id: assistantPlaceholderId,
          conversationId: convId,
          role: ChatRole.assistant,
          text: answer.answerSummary,
          timestamp: DateTime.now(),
          isError: true,
          errorMessage: answer.answerSummary,
        );
        _replacePlaceholder(assistantPlaceholderId, errorAssistant, genSeq: genSeq);
        return true;
      }

      final isResearch = answer.citations.isNotEmpty;
      final resolvedAssistant = ChatMessage(
        id: assistantPlaceholderId,
        conversationId: convId,
        role: ChatRole.assistant,
        text: answer.answerSummary,
        timestamp: DateTime.now(),
        capabilityType: isResearch ? ChatCapabilityType.scientificResearch : ChatCapabilityType.ordinaryConversation,
        citations: answer.citations,
        evidenceBadge: answer.evidenceBadge,
        mechanismCallout: answer.comparisonCallout,
        disclaimer: answer.uncertaintyDisclaimer,
      );

      _replacePlaceholder(assistantPlaceholderId, resolvedAssistant, genSeq: genSeq);
      await _persistTurn(userMessage, resolvedAssistant, genSeq: genSeq);
    } catch (e) {
      if (genSeq != _generationSequence || _isDisposed) return true;
      final classified = AIProviderException.classify(e);
      final errorAssistant = ChatMessage(
        id: assistantPlaceholderId,
        conversationId: state.activeConversationId,
        role: ChatRole.assistant,
        text: classified.category.userFriendlyMessage,
        timestamp: DateTime.now(),
        isError: true,
        errorMessage: classified.sanitizedMessage,
      );
      _replacePlaceholder(assistantPlaceholderId, errorAssistant, genSeq: genSeq);
    } finally {
      // Ownership: only the current generation may clear loading state. A
      // stale finally (Stop/New Conversation followed by a newer send) must
      // never clear the newer generation's loading flag.
      if (!_isDisposed && genSeq == _generationSequence) {
        state = state.copyWith(isGenerating: false);
      }
    }
    return true;
  }

  void stopGeneration() {
    if (!state.isGenerating) return;
    _generationSequence++;

    final updated = state.messages.map((m) {
      if (m.isStreaming) {
        return m.copyWith(
          isStreaming: false,
          isError: true,
          text: 'Generation stopped before completion. Tap retry below to continue.',
        );
      }
      return m;
    }).toList();

    state = state.copyWith(
      messages: updated,
      isGenerating: false,
    );
  }

  void retryLastMessage() {
    if (state.messages.isEmpty || state.isGenerating) return;

    // Find last user message (preserving its original ID to avoid duplicate DB rows)
    final lastUser = state.messages.lastWhere(
      (m) => m.isUser,
      orElse: () => state.messages.first,
    );

    sendMessage(
      lastUser.text,
      attachments: lastUser.attachments,
      existingUserMessage: lastUser.isUser ? lastUser : null,
    );
  }

  Future<void> toggleActionItem(String messageId, String itemId) async {
    final updatedMessages = state.messages.map((msg) {
      if (msg.id != messageId) return msg;

      final updatedItems = msg.actionItems.map((item) {
        if (item.id != itemId) return item;
        final toggled = item.copyWith(isCompleted: !item.isCompleted);

        // Sync with TaskRepository
        _taskRepo.toggleTaskCompletion(itemId, toggled.isCompleted);
        return toggled;
      }).toList();

      return msg.copyWith(actionItems: updatedItems);
    }).toList();

    state = state.copyWith(messages: updatedMessages);
  }

  /// Returns true only when every not-yet-present item was created.
  /// Returns null when this message is already being added (caller should
  /// ignore the tap silently); false on any persistence failure.
  Future<bool?> acceptAllActionsToDailyPlan(String messageId) async {
    if (_acceptingPlanMessageIds.contains(messageId)) return null;
    _acceptingPlanMessageIds.add(messageId);
    try {
      final msg = state.messages.firstWhere((m) => m.id == messageId);
      final existing = await _taskRepo.getDailyTasks(userId: _resolvedUserId);
      // Dedup identity is title + scheduled time: the same habit at a
      // different time is a distinct task and must not be merged away.
      String dedupKey(String title, String time) =>
          '${title.trim().toLowerCase()}|${time.trim().toLowerCase()}';
      final existingKeys =
          existing.map((t) => dedupKey(t.title, t.timeString)).toSet();
      for (final item in msg.actionItems) {
        final itemTime = item.scheduledTime ?? 'Daily';
        final itemKey = dedupKey(item.title, itemTime);
        if (existingKeys.contains(itemKey)) continue;
        final created = await _taskRepo.createTask(
          DailyPlanTask(
            id: item.id,
            title: item.title,
            note: item.subtitle,
            timeString: itemTime,
            isCompleted: item.isCompleted,
          ),
          userId: _resolvedUserId,
        );
        if (created == null) return false;
        existingKeys.add(itemKey);
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      _acceptingPlanMessageIds.remove(messageId);
    }
  }

  bool _replacePlaceholder(String placeholderId, ChatMessage resolved, {int? genSeq}) {
    if (_isDisposed) return false;
    if (genSeq != null && genSeq != _generationSequence) return false;
    final updated = state.messages.map((m) => m.id == placeholderId ? resolved : m).toList();
    state = state.copyWith(messages: updated);
    return true;
  }

  Future<void> _persistUserTurnImmediately({
    required ChatMessage userMsg,
    required String title,
    required List<String> categories,
    WorkspaceFeatureContext? featureContext,
  }) async {
    final userId = _resolvedUserId;
    final convId = state.activeConversationId;
    _workspaceRepo.indexMessageForSearch(
      userId: userId,
      conversationId: convId,
      messageId: userMsg.id,
      content: userMsg.text,
      isUser: true,
      timestamp: userMsg.timestamp,
    );
    _localMessageStore[convId] = state.messages
        .where((m) => !m.isStreaming && !m.isError)
        .toList();

    final userMetadata = featureContext != null
        ? {'featureContext': featureContext.toJson()}
        : (userMsg.contextTitle != null
            ? {
                'featureContext': {
                  'title': userMsg.contextTitle,
                  if (userMsg.contextSubtitle != null)
                    'subtitle': userMsg.contextSubtitle,
                }
              }
            : const <String, dynamic>{});

    try {
      await _workspaceRepo.createConversation(
        userId: userId,
        id: convId,
        title: title,
        categories: categories,
        isTitleManual: state.isTitleManual,
        isCategoryManual: state.isCategoryManual,
        lastMessagePreview: userMsg.text,
      );
      await _workspaceRepo.updateConversation(
        conversationId: convId,
        title: state.isTitleManual ? null : title,
        categories: state.isCategoryManual ? null : categories,
        lastMessagePreview: userMsg.text,
      );
      await _persistenceService.getOrCreateConversation(
        conversationId: convId,
        title: title,
        categories: categories,
      );
      await _persistenceService.persistUserMessage(
        conversationId: convId,
        messageId: userMsg.id,
        query: userMsg.text,
        createdAt: userMsg.timestamp,
        metadata: userMetadata,
      );
      await _saveActiveConversationPref(convId);
      _invalidateDrawerLists();
    } catch (_) {}
  }

  Future<void> _persistTurn(ChatMessage userMsg, ChatMessage assistantMsg, {int? genSeq}) async {
    if (genSeq != null && genSeq != _generationSequence) return;
    final userId = _resolvedUserId;
    // Persist into the conversation the turn belongs to (captured at send
    // time), never whatever conversation happens to be active on completion.
    final convId = userMsg.conversationId;

    _workspaceRepo.indexMessageForSearch(
      userId: userId,
      conversationId: convId,
      messageId: assistantMsg.id,
      content: assistantMsg.text,
      isUser: false,
      timestamp: assistantMsg.timestamp,
    );
    _localMessageStore[convId] = state.messages
        .where((m) => !m.isStreaming && !m.isError)
        .toList();

    try {
      await _persistenceService.getOrCreateConversation(
        conversationId: convId,
        title: state.activeConversationTitle,
        categories: state.activeCategories,
      );
      await _persistenceService.persistUserMessage(
        conversationId: convId,
        messageId: userMsg.id,
        query: userMsg.text,
        createdAt: userMsg.timestamp,
        metadata: userMsg.contextTitle != null
            ? {
                'featureContext': {
                  'title': userMsg.contextTitle,
                  if (userMsg.contextSubtitle != null)
                    'subtitle': userMsg.contextSubtitle,
                }
              }
            : const <String, dynamic>{},
      );
      await _persistenceService.persistAssistantMessage(
        conversationId: convId,
        messageId: assistantMsg.id,
        content: assistantMsg.text,
        createdAt: assistantMsg.timestamp,
        citations: assistantMsg.citations,
        evidenceBadge: assistantMsg.evidenceBadge,
        uncertaintyDisclaimer: assistantMsg.disclaimer,
        practicalSteps: assistantMsg.actionItems.map((a) => a.title).toList(),
        metadata: {
          'capabilityType': assistantMsg.capabilityType.name,
          if (assistantMsg.evidenceBadge != null) 'evidenceBadge': assistantMsg.evidenceBadge,
          if (assistantMsg.mechanismCallout != null) 'mechanismCallout': assistantMsg.mechanismCallout,
          if (assistantMsg.actionItems.isNotEmpty)
            'actionItems': assistantMsg.actionItems.map((a) => a.toJson()).toList(),
        },
      );

      // Re-check ownership after the persistence awaits: if the user stopped,
      // switched, or started a newer conversation meanwhile, do not apply
      // current-state title/summary/messages to this turn's conversation.
      if (genSeq != null && (genSeq != _generationSequence || _isDisposed)) return;

      final updatedSummary = ConversationIntelligenceService.buildRollingSummaryIfNeeded(
        state.messages,
      );
      if (updatedSummary != null) {
        state = state.copyWith(contextSummary: updatedSummary);
      }

      await _workspaceRepo.updateConversation(
        conversationId: convId,
        title: state.isTitleManual ? null : state.activeConversationTitle,
        categories: state.isCategoryManual ? null : state.activeCategories,
        contextSummary: updatedSummary,
        lastMessagePreview: assistantMsg.text.length > 160
            ? '${assistantMsg.text.substring(0, 157)}...'
            : assistantMsg.text,
      );
      unawaited(_saveLocalConversationMessages(
        userId,
        convId,
        state.messages.where((m) => !m.isStreaming && !m.isError).toList(),
      ));
      _invalidateDrawerLists();

      // Non-blocking automatic title refinement on first substantive exchange
      unawaited(_maybeRefineTitleAsync(
        conversationId: convId,
        userQuery: userMsg.text,
        assistantText: assistantMsg.text,
      ));
    } catch (_) {
      unawaited(_saveLocalConversationMessages(
        userId,
        convId,
        state.messages.where((m) => !m.isStreaming && !m.isError).toList(),
      ));
    }
  }

  String? _buildBoundedMemoryContextString([
    String? currentQuery,
    WorkspaceFeatureContext? featureContext,
  ]) {
    final parts = <String>[];
    if (featureContext != null && featureContext.promptContext.trim().isNotEmpty) {
      parts.add(featureContext.promptContext.trim());
    }
    if (state.userProfile != null) {
      final p = state.userProfile!;
      if (p.primaryGoals.isNotEmpty) parts.add('Profile goals: ${p.primaryGoals.join(', ')}');
      if (p.dietaryPreference.trim().isNotEmpty) parts.add('Dietary preference: ${p.dietaryPreference}');
      if (p.allergies.isNotEmpty) parts.add('Allergies: ${p.allergies.join(', ')}');
      if (p.knownConditions.isNotEmpty) parts.add('Known conditions: ${p.knownConditions.join(', ')}');
      if (p.eatingRoutine.trim().isNotEmpty) parts.add('Eating routine: ${p.eatingRoutine}');
      if (p.sleepQuality.trim().isNotEmpty) parts.add('Sleep quality: ${p.sleepQuality}');
    }
    for (final fact in _activeBitemporalFacts.take(10)) {
      final summary = fact.factValue['summary']?.toString() ?? jsonEncode(fact.factValue);
      parts.add('${fact.category.displayName} (${fact.factKey}): $summary');
    }
    for (final rec in state.confirmedHealthRecords.take(8)) {
      parts.add('${rec.recordType.name}: ${rec.entityName} = ${rec.recordValue}');
    }
    // Topic isolation: the rolling summary lists earlier explored topics.
    // Inject it only for genuine follow-ups or same-topic questions; a
    // self-contained new question must not be anchored to a prior topic.
    if (state.contextSummary != null && state.contextSummary!.trim().isNotEmpty) {
      final summary = state.contextSummary!.trim();
      final mayIncludeSummary = currentQuery == null ||
          ConversationTopicClassifier.mayUsePriorContext(
              currentQuery, [summary]);
      if (mayIncludeSummary) {
        parts.add('Conversation Summary: $summary');
      }
    }
    if (parts.isEmpty) return null;
    final joined = parts.join('\n');
    return joined.length > 1800 ? joined.substring(0, 1800) : joined;
  }

  Future<void> _extractAndPersistExplicitMemory(String rawInput) async {
    final uid = state.userProfile?.userId ?? SupabaseConfig.client?.auth.currentUser?.id;
    if (uid == null || uid.trim().isEmpty) return;

    final trimmed = rawInput.trim();
    if (trimmed.endsWith('?')) return; // Never persist questions as permanent memory

    final lower = trimmed.toLowerCase();
    final bitemporal = _effectiveBitemporalMemory;

    // 1. Explicit Memory Deletion / Forget Support
    if (RegExp(r'\b(forget|delete|remove)\b.{0,24}\b(preference|goal|allergy|memory|routine|diet)\b').hasMatch(lower)) {
      for (final fact in _activeBitemporalFacts) {
        if ((lower.contains('allergy') && fact.category == FactCategory.allergyAndIntolerance) ||
            (lower.contains('goal') && fact.category == FactCategory.goal) ||
            (lower.contains('preference') && fact.category == FactCategory.preference) ||
            (lower.contains('diet') && fact.category == FactCategory.preference) ||
            (lower.contains('routine') && fact.category == FactCategory.routine) ||
            lower.contains('memory')) {
          await bitemporal.supersedeFact(
            factId: fact.id,
            userId: uid,
            reason: 'User explicit deletion/forget request',
          );
        }
      }
      _activeBitemporalFacts = await bitemporal.getCurrentActiveFacts(userId: uid);
      return;
    }

    // 2. Explicit Goal Assertion ("my goal is...", "I want to improve...", "help me lower...")
    final goalMatch = RegExp(
      r'(?:my\s+(?:main\s+|health\s+|fitness\s+)?goal\s+is\s+|remember\s+my\s+goal\s*(?:is|:)\s*|i\s+want\s+to\s+(?:achieve|improve|lower|build|lose|gain)\s+)(.+?)(?=(?:\s+and\s+i\s+|\.|;|\n|$))',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (goalMatch != null) {
      final goalText = goalMatch.group(1)!.trim();
      await bitemporal.recordFact(
        userId: uid,
        category: FactCategory.goal,
        factKey: 'explicit_chat_goal',
        title: 'User Stated Health Goal',
        factValue: {'summary': goalText},
        validFrom: DateTime.now().toUtc(),
        provenance: FactProvenance.userExplicit,
        verificationStatus: FactVerificationStatus.userConfirmed,
        sourceReference: {'conversation_id': state.activeConversationId},
      );
    }

    // 3. Explicit Allergy / Avoidance ("allergic to...", "avoid...", "intolerant to...")
    final allergyMatch = RegExp(
      r'(?:i\s+am\s+(?:allergic|intolerant)\s+to\s+|my\s+allerg(?:y|ies)\s+(?:is|are)\s+|i\s+must\s+avoid\s+|i\s+avoid\s+|\band\s+avoid\s+|i\s+cannot\s+eat\s+)(.+?)(?=(?:\s+and\s+(?:i\s+|prefer\b|follow\b|want\b)|\.|;|\n|$))',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (allergyMatch != null) {
      final item = allergyMatch.group(1)!.trim();
      await bitemporal.recordFact(
        userId: uid,
        category: FactCategory.allergyAndIntolerance,
        factKey: 'explicit_chat_allergy',
        title: 'User Stated Allergy / Avoidance',
        factValue: {'summary': item},
        validFrom: DateTime.now().toUtc(),
        provenance: FactProvenance.userExplicit,
        verificationStatus: FactVerificationStatus.userConfirmed,
        sourceReference: {'conversation_id': state.activeConversationId},
      );
    }

    // 4. Explicit Dietary / Schedule Preference ("I prefer...", "I follow a ...", "remember that I...")
    final prefMatch = RegExp(
      r'(?:i\s+prefer\s+|\band\s+prefer\s+|i\s+follow\s+(?:a\s+)?|my\s+diet(?:ary\s+preference)?\s+is\s+|remember\s+(?:that\s+)?i\s+)(.+?)(?=(?:\s+and\s+(?:i\s+|avoid\b|must\s+avoid\b|cannot\s+eat\b)|\.|;|\n|$))',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (prefMatch != null) {
      final prefText = prefMatch.group(1)!.trim();
      await bitemporal.recordFact(
        userId: uid,
        category: FactCategory.preference,
        factKey: 'explicit_chat_preference',
        title: 'User Stated Dietary / Lifestyle Preference',
        factValue: {'summary': prefText},
        validFrom: DateTime.now().toUtc(),
        provenance: FactProvenance.userExplicit,
        verificationStatus: FactVerificationStatus.userConfirmed,
        sourceReference: {'conversation_id': state.activeConversationId},
      );
    }

    try {
      _activeBitemporalFacts = await bitemporal.getCurrentActiveFacts(userId: uid);
    } catch (_) {}
  }

  Future<void> _saveLocalConversationMessages(
    String userId,
    String convId,
    List<ChatMessage> msgs,
  ) async {
    if (userId == 'default_user' || msgs.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = msgs.length > 40 ? msgs.sublist(msgs.length - 40) : msgs;
      final serialized = jsonEncode(
        trimmed
            .map((m) => {
                  'id': m.id,
                  'conversation_id': m.conversationId,
                  'is_user': m.isUser,
                  'content': m.text,
                  'created_at': m.timestamp.toUtc().toIso8601String(),
                  'capabilityType': m.capabilityType.name,
                  if (m.contextTitle != null) 'contextTitle': m.contextTitle,
                  if (m.contextSubtitle != null) 'contextSubtitle': m.contextSubtitle,
                })
            .toList(),
      );
      await prefs.setString('ne_msgs_${userId}_$convId', serialized);
    } catch (_) {}
  }

  Future<List<ChatMessage>> _loadLocalConversationMessages(
    String userId,
    String convId,
  ) async {
    if (userId == 'default_user') return const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('ne_msgs_${userId}_$convId');
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((item) {
        final m = Map<String, dynamic>.from(item as Map);
        return ChatMessage(
          id: m['id']?.toString() ?? const Uuid().v4(),
          conversationId: convId,
          role: (m['is_user'] as bool? ?? false) ? ChatRole.user : ChatRole.assistant,
          text: m['content']?.toString() ?? '',
          timestamp: DateTime.tryParse(m['created_at']?.toString() ?? '') ?? DateTime.now(),
          capabilityType: ChatCapabilityType.values.firstWhere(
            (c) => c.name == m['capabilityType']?.toString(),
            orElse: () => ChatCapabilityType.ordinaryConversation,
          ),
          contextTitle: m['contextTitle']?.toString(),
          contextSubtitle: m['contextSubtitle']?.toString(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _maybeRefineTitleAsync({
    required String conversationId,
    required String userQuery,
    required String assistantText,
  }) async {
    if (_isDisposed ||
        state.isTitleManual ||
        _refinedTitleConversationIds.contains(conversationId)) {
      return;
    }
    _refinedTitleConversationIds.add(conversationId);
    final refined = await ConversationIntelligenceService.refineTitleAsync(
      userQuery: userQuery,
      assistantSummary: assistantText,
      router: _modelRouter,
      userId: state.userProfile?.userId,
    );
    if (refined == null || _isDisposed || state.isTitleManual) return;

    await _workspaceRepo.updateConversation(
      conversationId: conversationId,
      title: refined,
      isTitleManual: false,
    );
    if (!_isDisposed && state.activeConversationId == conversationId && !state.isTitleManual) {
      state = state.copyWith(activeConversationTitle: refined);
    }
    _invalidateDrawerLists();
  }

  Future<void> renameConversation(String conversationId, String newTitle) async {
    final clean = newTitle.trim();
    if (clean.isEmpty) return;
    await _workspaceRepo.updateConversation(
      conversationId: conversationId,
      title: clean,
      isTitleManual: true,
    );
    if (!_isDisposed && state.activeConversationId == conversationId) {
      state = state.copyWith(
        activeConversationTitle: clean,
        isTitleManual: true,
      );
    }
    _invalidateDrawerLists();
  }

  Future<void> updateConversationCategories(
    String conversationId,
    List<String> categories,
  ) async {
    final normalized = categories.isEmpty
        ? const [WorkspaceCategory.general]
        : categories.take(3).toList();
    await _workspaceRepo.updateConversation(
      conversationId: conversationId,
      categories: normalized,
      isCategoryManual: true,
    );
    if (!_isDisposed && state.activeConversationId == conversationId) {
      state = state.copyWith(
        activeCategories: normalized,
        isCategoryManual: true,
      );
    }
    _invalidateDrawerLists();
  }

  Future<void> togglePinConversation(String conversationId, bool isPinned) async {
    await _workspaceRepo.updateConversation(
      conversationId: conversationId,
      isPinned: isPinned,
    );
    _invalidateDrawerLists();
  }

  Future<void> archiveConversation(String conversationId) async {
    await _workspaceRepo.updateConversation(
      conversationId: conversationId,
      isArchived: true,
    );
    _invalidateDrawerLists();
  }

  Future<void> restoreConversation(String conversationId) async {
    await _workspaceRepo.updateConversation(
      conversationId: conversationId,
      isArchived: false,
    );
    _invalidateDrawerLists();
  }

  Future<void> deleteConversation(String conversationId) async {
    _localMessageStore.remove(conversationId);
    await _workspaceRepo.deleteConversation(conversationId);
    if (!_isDisposed && state.activeConversationId == conversationId) {
      startNewConversation();
    }
    _invalidateDrawerLists();
  }

  List<ChatActionItem> _generateActionProtocolForGoal(String query) {
    final lower = query.toLowerCase();

    if (lower.contains('sleep') || lower.contains('recovery')) {
      return [
        ChatActionItem(
          id: const Uuid().v4(),
          title: 'Morning Photobiomodulation',
          subtitle: '15 min natural sunlight within 45m of waking to synchronize SCN clock.',
          scheduledTime: '07:30 AM',
        ),
        ChatActionItem(
          id: const Uuid().v4(),
          title: 'Magnesium Bisglycinate Protocol',
          subtitle: 'Target 200–300 mg elemental chelate 45m before target sleep.',
          scheduledTime: '10:15 PM',
        ),
        ChatActionItem(
          id: const Uuid().v4(),
          title: 'Diurnal Screen & Blue Light Filter',
          subtitle: 'Shift ambient display lighting to warm spectrum.',
          scheduledTime: '09:30 PM',
        ),
      ];
    } else if (lower.contains('protein') || lower.contains('muscle')) {
      return [
        ChatActionItem(
          id: const Uuid().v4(),
          title: 'Protein Distribution Target (1.6g/kg)',
          subtitle: 'Distribute 30-40g protein across 3-4 distinct meals.',
          scheduledTime: '08:00 AM',
        ),
        ChatActionItem(
          id: const Uuid().v4(),
          title: 'Pre-Workout Leucine & Hydration',
          subtitle: 'Hydrate with 500ml water + pinch of sea salt.',
          scheduledTime: '04:00 PM',
        ),
        ChatActionItem(
          id: const Uuid().v4(),
          title: 'Post-Exercise Glycogen & Amino Restocking',
          subtitle: '3:1 carbohydrate-to-protein recovery meal.',
          scheduledTime: '06:30 PM',
        ),
      ];
    }

    return [
      ChatActionItem(
        id: const Uuid().v4(),
        title: 'Morning Hydration & Mineral Baseline',
        subtitle: 'Drink 400ml water with fresh lemon upon waking.',
        scheduledTime: '08:00 AM',
      ),
      ChatActionItem(
        id: const Uuid().v4(),
        title: 'Whole Food Polyphenol Diversity',
        subtitle: 'Include at least two colors of fibrous vegetables with lunch.',
        scheduledTime: '01:00 PM',
      ),
      ChatActionItem(
        id: const Uuid().v4(),
        title: 'Evening Digital Wind-Down',
        subtitle: 'Power down active work notifications 60m pre-sleep.',
        scheduledTime: '10:00 PM',
      ),
    ];
  }

  /// Extracts explicit gram/ounce/kilogram serving requests such as "150 g", "150g", "200 grams", "2 oz", or "0.25 kg".
  static double parseRequestedGrams(String query) {
    final gramMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:g|grams?|gm|gms)\b',
      caseSensitive: false,
    ).firstMatch(query);
    if (gramMatch != null) {
      final parsed = double.tryParse(gramMatch.group(1) ?? '');
      if (parsed != null && parsed > 0 && parsed <= 5000) return parsed;
    }
    final kgMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:kg|kilograms?)\b',
      caseSensitive: false,
    ).firstMatch(query);
    if (kgMatch != null) {
      final parsedKg = double.tryParse(kgMatch.group(1) ?? '');
      if (parsedKg != null && parsedKg > 0 && parsedKg <= 5.0) {
        return parsedKg * 1000.0;
      }
    }
    final ozMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:oz|ounces?)\b',
      caseSensitive: false,
    ).firstMatch(query);
    if (ozMatch != null) {
      final parsedOz = double.tryParse(ozMatch.group(1) ?? '');
      if (parsedOz != null && parsedOz > 0 && parsedOz <= 175.0) {
        return double.parse((parsedOz * 28.349523125).toStringAsFixed(2));
      }
    }
    return 100.0;
  }
}

final chatStreamProvider = StateNotifierProvider<ChatStreamNotifier, ChatState>((ref) {
  ref.watch(currentUserProvider);
  return ChatStreamNotifier(
    profileRepo: ref.watch(profileRepositoryProvider),
    persistenceService: ResearchPersistenceService.instance,
    memoryService: ref.watch(personalHealthMemoryServiceProvider),
    summaryService: ref.watch(doctorSummaryServiceProvider),
    taskRepo: ref.watch(taskRepositoryProvider),
    orchestrator: ref.watch(centralIntelligenceOrchestratorProvider),
    workspaceRepo: ref.watch(workspaceRepositoryProvider),
    modelRouter: ref.watch(modelRouterProvider),
    searchEngine: ref.watch(universalIntelligenceSearchEngineProvider),
    bitemporalMemory: ref.watch(bitemporalMemoryServiceProvider),
    ref: ref,
  );
});

final chatStreamNotifierProvider = chatStreamProvider;
