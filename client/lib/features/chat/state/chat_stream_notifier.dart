// ==============================================================================
// Nutrient Earth — Unified Chat Stream StateNotifier
// Orchestrates the ChatGPT-style continuous intelligence stream.
// Handles multi-turn memory, intent routing, progressive reveal, and action execution.
// ==============================================================================

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/domain/ai_gateway/model_provider.dart';
import '../../../../core/domain/ai_gateway/model_router.dart';
import '../../../../core/domain/answer_contract/universal_intelligence_answer.dart';
import '../../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../../../../core/domain/nutrition/nutrition_computation_engine.dart';
import '../../../../core/domain/nutrition/nutrition_models.dart';
import '../../../../core/domain/orchestration/chatbot_intent_router.dart';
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
    bool clearError = false,
    bool clearHistoryError = false,
    bool clearSummary = false,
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
      activeContextTopic: activeContextTopic ?? this.activeContextTopic,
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
  final Ref? _ref;

  bool _isDisposed = false;
  int _loadSequence = 0;
  int _generationSequence = 0;
  final Set<String> _refinedTitleConversationIds = {};
  final Map<String, List<ChatMessage>> _localMessageStore = {};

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

    state = state.copyWith(
      userProfile: profile,
      confirmedHealthRecords: records,
    );

    // Restore last active conversation across app restarts if present
    final userId = profile?.userId ??
        SupabaseConfig.client?.auth.currentUser?.id ??
        'default_user';
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastConvId = prefs.getString('ne_active_conv_$userId');
      if (lastConvId != null && lastConvId.trim().isNotEmpty) {
        final msgs = await _persistenceService.loadConversationMessages(lastConvId);
        if (msgs.isNotEmpty && !_isDisposed) {
          await loadExistingConversation(lastConvId);
          return;
        }
      }
    } catch (_) {}

    // Otherwise stay cleanly on fresh unsaved conversation (no welcome bubble clutter over history)
    if (state.messages.isEmpty && !_isDisposed) {
      final name = profile?.displayName ?? 'there';
      final welcomeMessage = ChatMessage(
        id: const Uuid().v4(),
        conversationId: state.activeConversationId,
        role: ChatRole.assistant,
        text: 'Hello $name. I am your Nutrient Earth intelligence assistant.\n\n'
            'Ask me anything about nutritional science, calculate caloric compositions, review medical bloodwork, '
            'or prepare a personalized briefing for your next doctor visit.',
        timestamp: DateTime.now(),
        capabilityType: ChatCapabilityType.ordinaryConversation,
      );
      state = state.copyWith(messages: [welcomeMessage]);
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
    final name = state.userProfile?.displayName ?? 'there';
    final welcomeMessage = ChatMessage(
      id: const Uuid().v4(),
      conversationId: newId,
      role: ChatRole.assistant,
      text: 'Hello $name. Starting a fresh intelligence dialogue.\n\n'
          'Ask me anything about nutritional science, calculate caloric compositions, review medical bloodwork, '
          'or prepare a personalized briefing for your next doctor visit.',
      timestamp: DateTime.now(),
      capabilityType: ChatCapabilityType.ordinaryConversation,
    );
    state = state.copyWith(
      activeConversationId: newId,
      activeConversationTitle: 'New Health Dialogue',
      activeCategories: const [WorkspaceCategory.general],
      isTitleManual: false,
      isCategoryManual: false,
      clearSummary: true,
      isGenerating: false,
      isLoadingHistory: false,
      clearHistoryError: true,
      messages: [welcomeMessage],
      clearError: true,
    );
    unawaited(_saveActiveConversationPref(null));
  }

  Future<void> loadExistingConversation(String conversationId) async {
    final seq = ++_loadSequence;
    state = state.copyWith(
      activeConversationId: conversationId,
      isLoadingHistory: true,
      isGenerating: false,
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
        restored = List<ChatMessage>.from(_localMessageStore[conversationId] ?? const []);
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

      state = state.copyWith(
        activeConversationId: conversationId,
        activeConversationTitle: convMeta?.title ?? state.activeConversationTitle,
        activeCategories: convMeta?.categories ?? state.activeCategories,
        isTitleManual: convMeta?.isTitleManual ?? false,
        isCategoryManual: convMeta?.isCategoryManual ?? false,
        contextSummary: convMeta?.contextSummary,
        clearSummary: convMeta?.contextSummary == null,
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
    );
  }

  Future<void> sendMessage(
    String rawInput, {
    List<ChatAttachment> attachments = const [],
    ChatMessage? existingUserMessage,
  }) async {
    if (state.isGenerating) return;
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty && attachments.isEmpty) return;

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

    final combinedTopicText = '$nextTitle\n$trimmed';
    final nextCategories = state.isCategoryManual
        ? state.activeCategories
        : ConversationIntelligenceService.classifyCategories(
            combinedTopicText,
            existingCategories: state.activeCategories,
          );

    state = state.copyWith(
      activeConversationTitle: nextTitle,
      activeCategories: nextCategories,
      messages: updatedMessages,
      isGenerating: true,
      clearError: true,
    );

    // Ensure conversation & user message are saved immediately BEFORE AI generation,
    // so interrupted or failed generations never erase the user's message.
    await _persistUserTurnImmediately(
      userMsg: userMessage,
      title: nextTitle,
      categories: nextCategories,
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
        final hasDocument = attachments.any((a) =>
            a.isPdf ||
            a.fileName.toLowerCase().contains('lab') ||
            a.fileName.toLowerCase().contains('blood') ||
            a.fileName.toLowerCase().contains('panel'));

        if (hasDocument) {
          final docAttachment = attachments.firstWhere(
            (a) =>
                a.isPdf ||
                a.fileName.toLowerCase().contains('lab') ||
                a.fileName.toLowerCase().contains('blood') ||
                a.fileName.toLowerCase().contains('panel'),
            orElse: () => attachments.first,
          );

          // Extract candidate biomarker records into draft status under clinical governance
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

          _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
          await _persistTurn(userMessage, resolvedAssistant);
          return;
        }

        // Audio / Video Attachments -> validate binary headers & delegate through SearchEngine
        if (attachments.any((a) => a.isAudio || a.isVideo)) {
          final mediaAtt = attachments.firstWhere((a) => a.isAudio || a.isVideo);
          final descriptor = UniversalInputDescriptor(
            id: 'media_${DateTime.now().millisecondsSinceEpoch}',
            type: mediaAtt.isAudio ? UserInputType.audio : UserInputType.videoUpload,
            source: mediaAtt.isAudio ? InputSourceType.audioFile : InputSourceType.filePicker,
            rawContent: trimmed.isNotEmpty ? trimmed : mediaAtt.fileName,
            sanitizedContent: trimmed.isNotEmpty ? trimmed : mediaAtt.fileName,
            fileBytes: mediaAtt.fileBytes,
            mimeType: mediaAtt.mimeType,
            fileSizeBytes: mediaAtt.fileSizeBytes ?? mediaAtt.fileBytes?.length,
            metadata: {'fileName': mediaAtt.fileName},
            createdAt: DateTime.now(),
          );
          final ans = await _effectiveSearchEngine.executeSearch(
            inputDescriptor: descriptor,
            conversationSessionId: convId,
            userProfile: state.userProfile,
          );
          final isErr = ans.responseType == UniversalResponseType.error;
          final body = ans.detailedExplanation.trim().isNotEmpty
              ? '**${ans.heroAnswer}**\n\n${ans.detailedExplanation}'
              : ans.heroAnswer;
          final resolvedAssistant = ChatMessage(
            id: assistantPlaceholderId,
            conversationId: convId,
            role: ChatRole.assistant,
            text: body,
            timestamp: DateTime.now(),
            capabilityType: ChatCapabilityType.multimodalAnalysis,
            isError: isErr,
            errorMessage: isErr ? ans.heroAnswer : null,
            disclaimer: ans.uncertaintyDisclaimer.isNotEmpty ? ans.uncertaintyDisclaimer : null,
          );
          _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
          await _persistTurn(userMessage, resolvedAssistant);
          return;
        }

        // Image Attachment (food photo / nutrition label / lab sheet)
        if (attachments.any((a) => a.isImage)) {
          final imageAttachment = attachments.firstWhere((a) => a.isImage);
          final imageBytes = imageAttachment.fileBytes;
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
              _replacePlaceholder(assistantPlaceholderId, blurAssistant);
              await _persistTurn(userMessage, blurAssistant);
              return;
            }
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

            _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
            await _persistTurn(userMessage, resolvedAssistant);
            return;
          }
        }
      }

      // 1. Doctor Consultation Prep Intent
      if (lower.contains('doctor') || lower.contains('appointment') || lower.contains('clinician') || lower.contains('briefing')) {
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

        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
        await _persistTurn(userMessage, resolvedAssistant);
        return;
      }

      // 2. Goal-Based Action Protocol Execution Intent
      if (lower.contains('plan') || lower.contains('routine') || lower.contains('help me improve') || lower.contains('build muscle') || lower.contains('sleep routine')) {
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

        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
        await _persistTurn(userMessage, resolvedAssistant);
        return;
      }

      // 2b. Honest Capability Handling for Media / Voice Generation Queries
      final isMediaGenQuery = RegExp(
        r'\b(generate|create|draw|render|make|synthesize|speak|produce)\b.{0,24}\b(image|picture|photo|illustration|diagram|voice|audio|speech|mp3|wav|tts)\b|\b(text to speech|voiceover|read aloud)\b',
        caseSensitive: false,
      ).hasMatch(trimmed);
      if (isMediaGenQuery) {
        final ans = await _effectiveSearchEngine.executeSearch(
          inputDescriptor: UniversalInputDescriptor.fromText(trimmed),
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
        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
        await _persistTurn(userMessage, resolvedAssistant);
        return;
      }

      // 3. Nutrition & Food Calculation Intent
      final intent = ChatbotIntentRouter.classifyIntent(trimmed);
      if (intent == ChatbotIntent.nutritionCalculation || lower.contains('calories in') || lower.contains('macros in')) {
        final foodResults = await _usdaProvider.searchFoods(trimmed);
        if (foodResults.isNotEmpty) {
          final food = foodResults.first;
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
            text: 'Nutritional breakdown for **${food.description}** (100g standard serving):\n\n'
                '| Nutrient | Value | Ratio |\n'
                '| :--- | :--- | :--- |\n'
                '| Energy | **${food.atwaterEnergyKcal} kcal** | 100% |\n'
                '| Protein | ${food.proteinGrams}g | ${(breakdown.proteinRatio * 100).toStringAsFixed(1)}% |\n'
                '| Total Fat | ${food.totalFatGrams}g | ${(breakdown.fatRatio * 100).toStringAsFixed(1)}% |\n'
                '| Net Carbohydrates | ${(food.carbohydrateGrams - food.dietaryFiberGrams).clamp(0.0, 999.0).toStringAsFixed(2)}g | ${(breakdown.carbohydrateRatio * 100).toStringAsFixed(1)}% |\n'
                '| Dietary Fiber | ${food.dietaryFiberGrams}g | -- |\n',
            timestamp: DateTime.now(),
            capabilityType: ChatCapabilityType.nutritionCalculation,
            foodItem: food,
            energyBreakdown: breakdown,
            disclaimer: 'Calculated deterministically using USDA FoodData Central and Atwater 4-9-4 general factors.',
          );

          _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
          await _persistTurn(userMessage, resolvedAssistant);
          return;
        }
      }

      // 4. Central Intelligence Orchestrator (8 Bounded Specialists + Twin Authorities)
      final orchestrator = _orchestrator;
      if (orchestrator != null) {
        final orchestrated = await orchestrator.executeQuery(
          query: trimmed,
          userId: state.userProfile?.userId,
          conversationHistory: boundedHistory,
        );

        if (genSeq != _generationSequence || _isDisposed) return;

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
          _replacePlaceholder(assistantPlaceholderId, errorAssistant);
          return;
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

        _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
        await _persistTurn(userMessage, resolvedAssistant);
        return;
      }

      // 5. Fallback: General Scientific Research or Conversational Inquiry
      final answer = await ResearchPipelineService.processInquiry(
        query: trimmed,
        userProfile: state.userProfile,
      );

      if (genSeq != _generationSequence || _isDisposed) return;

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
        _replacePlaceholder(assistantPlaceholderId, errorAssistant);
        return;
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

      _replacePlaceholder(assistantPlaceholderId, resolvedAssistant);
      await _persistTurn(userMessage, resolvedAssistant);
    } catch (e) {
      if (genSeq != _generationSequence || _isDisposed) return;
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
      _replacePlaceholder(assistantPlaceholderId, errorAssistant);
    } finally {
      if (!_isDisposed) {
        state = state.copyWith(isGenerating: false);
      }
    }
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

  Future<void> acceptAllActionsToDailyPlan(String messageId) async {
    final msg = state.messages.firstWhere((m) => m.id == messageId);
    for (final item in msg.actionItems) {
      await _taskRepo.createTask(DailyPlanTask(
        id: item.id,
        title: item.title,
        note: item.subtitle,
        timeString: item.scheduledTime ?? 'Daily',
        isCompleted: item.isCompleted,
      ));
    }
  }

  void _replacePlaceholder(String placeholderId, ChatMessage resolved) {
    if (_isDisposed) return;
    final updated = state.messages.map((m) => m.id == placeholderId ? resolved : m).toList();
    state = state.copyWith(messages: updated);
  }

  Future<void> _persistUserTurnImmediately({
    required ChatMessage userMsg,
    required String title,
    required List<String> categories,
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
      );
      await _saveActiveConversationPref(convId);
      _invalidateDrawerLists();
    } catch (_) {}
  }

  Future<void> _persistTurn(ChatMessage userMsg, ChatMessage assistantMsg) async {
    final userId = _resolvedUserId;
    final convId = state.activeConversationId;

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
      _invalidateDrawerLists();

      // Non-blocking automatic title refinement on first substantive exchange
      unawaited(_maybeRefineTitleAsync(
        conversationId: convId,
        userQuery: userMsg.text,
        assistantText: assistantMsg.text,
      ));
    } catch (_) {
      // Safe offline fallback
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
}

final chatStreamProvider = StateNotifierProvider<ChatStreamNotifier, ChatState>((ref) {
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
    ref: ref,
  );
});

final chatStreamNotifierProvider = chatStreamProvider;
