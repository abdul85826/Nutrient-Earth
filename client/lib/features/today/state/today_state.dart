import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/design_system/tokens/ne_tokens.dart';
import '../../../core/domain/ai_gateway/model_provider.dart';
import '../../../core/domain/answer_contract/universal_intelligence_answer.dart';
import '../../../core/domain/input_gateway/input_classification_gateway.dart';
import '../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../../../core/domain/personalization/user_profile_context.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/diurnal_service.dart';
import '../../../core/services/profile_repository.dart';
import '../../../core/services/task_repository.dart';
import '../../../core/services/telemetry_service.dart';
import '../../../core/services/research_pipeline_service.dart';
import '../../../core/domain/streak/qualifying_activity_models.dart';
import '../../../core/services/streak/streak_engine_service.dart';
import '../../../core/services/search/universal_intelligence_search_engine.dart';
import '../../onboarding/state/onboarding_journey_state.dart';

class DailyPlanTask {
  final String id;
  final String title;
  final String note;
  final String timeString;
  final bool isCompleted;
  final bool isUpNext;

  const DailyPlanTask({
    required this.id,
    required this.title,
    required this.note,
    required this.timeString,
    this.isCompleted = false,
    this.isUpNext = false,
  });

  DailyPlanTask copyWith({
    bool? isCompleted,
    bool? isUpNext,
  }) {
    return DailyPlanTask(
      id: id,
      title: title,
      note: note,
      timeString: timeString,
      isCompleted: isCompleted ?? this.isCompleted,
      isUpNext: isUpNext ?? this.isUpNext,
    );
  }
}

class TodayState {
  final DiurnalContext diurnal;
  final TelemetryData telemetry;
  final List<DailyPlanTask> tasks;
  final bool isTasksLoading;
  final String? tasksError;
  final bool isResearchLoading;
  final ResearchAnswer? activeAnswer;
  final UniversalIntelligenceAnswer? universalAnswer;
  final String? researchError;
  final bool feedbackSubmitted;
  final UserProfileContext? userProfile;
  final String? activeContextTopic;

  const TodayState({
    required this.diurnal,
    required this.telemetry,
    required this.tasks,
    this.isTasksLoading = false,
    this.tasksError,
    this.isResearchLoading = false,
    this.activeAnswer,
    this.universalAnswer,
    this.researchError,
    this.feedbackSubmitted = false,
    this.userProfile,
    this.activeContextTopic,
  });

  int get completedTaskCount => tasks.where((t) => t.isCompleted).length;
  int get totalTaskCount => tasks.length;
  String get counterLabel => '$completedTaskCount of $totalTaskCount completed';
  String get counterBadge => '$completedTaskCount of $totalTaskCount done';

  TodayState copyWith({
    DiurnalContext? diurnal,
    TelemetryData? telemetry,
    List<DailyPlanTask>? tasks,
    bool? isTasksLoading,
    String? tasksError,
    bool clearTasksError = false,
    bool? isResearchLoading,
    ResearchAnswer? activeAnswer,
    UniversalIntelligenceAnswer? universalAnswer,
    String? researchError,
    bool? feedbackSubmitted,
    UserProfileContext? userProfile,
    String? activeContextTopic,
    bool clearAnswers = false,
  }) {
    return TodayState(
      diurnal: diurnal ?? this.diurnal,
      telemetry: telemetry ?? this.telemetry,
      tasks: tasks ?? this.tasks,
      isTasksLoading: isTasksLoading ?? this.isTasksLoading,
      tasksError: clearTasksError ? null : (tasksError ?? this.tasksError),
      isResearchLoading: isResearchLoading ?? this.isResearchLoading,
      activeAnswer: clearAnswers ? null : (activeAnswer ?? this.activeAnswer),
      universalAnswer: clearAnswers ? null : (universalAnswer ?? this.universalAnswer),
      researchError: researchError,
      feedbackSubmitted: feedbackSubmitted ?? this.feedbackSubmitted,
      userProfile: userProfile ?? this.userProfile,
      activeContextTopic: activeContextTopic ?? this.activeContextTopic,
    );
  }
}

class TodayNotifier extends StateNotifier<TodayState> {
  final ProfileRepository _profileRepository;
  final TaskRepository _taskRepository;
  final StreakEngineService _streakEngineService;
  final UniversalIntelligenceSearchEngine _searchEngine;
  final String? userId;

  TodayNotifier({
    this.userId,
    ProfileRepository? profileRepository,
    TaskRepository? taskRepository,
    StreakEngineService? streakEngineService,
    UniversalIntelligenceSearchEngine? searchEngine,
  })  : _profileRepository = profileRepository ?? const SupabaseProfileRepository(),
        _taskRepository = taskRepository ?? const SupabaseTaskRepository(),
        _streakEngineService = streakEngineService ?? const SupabaseStreakEngineService(),
        _searchEngine = searchEngine ?? DefaultUniversalIntelligenceSearchEngine(),
        super(
          TodayState(
            diurnal: DiurnalService.getContext(),
            telemetry: TelemetryData(
              formattedTime: DateFormat('h:mm a').format(DateTime.now()),
              solarCondition: DiurnalService.getContext().solarCondition,
              aqi: 42,
              aqiLabel: 'Good AQI',
              aqiColor: NETokens.aqiGreen,
              temperatureCelsius: 0.0,
              weatherCondition: '',
              streakDays: 0,
              streakLabel: 'Fresh start',
              observationTime: DateTime.now(),
              isDefaultFallback: true,
            ),
            tasks: const [],
            isTasksLoading: true,
          ),
        ) {
    _initialize();
  }

  String? get _effectiveUserId {
    if (userId != null && userId!.trim().isNotEmpty) {
      return userId!.trim();
    }
    final fromState = state.userProfile?.userId.trim() ?? '';
    if (fromState.isNotEmpty) return fromState;
    return SupabaseConfig.client?.auth.currentUser?.id;
  }

  Future<void> _initialize() async {
    await Future.wait([
      loadUserProfile(),
      refreshTelemetry(),
      loadDailyTasks(),
    ]);
  }

  Future<void> loadDailyTasks() async {
    if (!mounted) return;
    state = state.copyWith(isTasksLoading: true, clearTasksError: true);
    try {
      final uid = _effectiveUserId;
      final tasks = await _taskRepository.getDailyTasks(userId: uid);
      if (!mounted) return;
      state = state.copyWith(
        tasks: tasks,
        isTasksLoading: false,
        clearTasksError: true,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        isTasksLoading: false,
        tasksError: 'Could not load your daily plan. Pull down or tap Retry.',
      );
    }
  }

  Future<void> generatePlanFromProfile() async {
    if (!mounted) return;
    state = state.copyWith(isTasksLoading: true, clearTasksError: true);
    try {
      final uid = _effectiveUserId;
      final profile = state.userProfile ??
          await _profileRepository.getCurrentUserProfile(explicitUserId: uid);
      if (!mounted) return;

      final signals = <String>[
        if (profile != null) ...profile.primaryGoals,
        if (profile != null) ...profile.knownConditions,
        if (profile != null) ...profile.difficulties,
        if (profile != null && profile.dietaryPreference.trim().isNotEmpty)
          profile.dietaryPreference,
      ];
      final goalSignal = signals.isNotEmpty ? signals.join(' ') : 'general metabolic wellness';
      final templates = OnboardingJourneyNotifier.generateGoalTailoredTasks(goalSignal);

      final existingTitles = state.tasks
          .map((t) => t.title.trim().toLowerCase())
          .toSet();
      final created = <DailyPlanTask>[...state.tasks];
      var persistedCount = 0;

      for (final template in templates) {
        if (existingTitles.contains(template.title.trim().toLowerCase())) {
          continue;
        }
        final saved = await _taskRepository.createTask(template, userId: uid);
        if (!mounted) return;
        if (saved != null) {
          created.add(saved);
          persistedCount++;
        }
      }

      if (persistedCount == 0 &&
          templates.isNotEmpty &&
          state.tasks.isEmpty &&
          SupabaseConfig.client?.auth.currentUser != null) {
        state = state.copyWith(
          isTasksLoading: false,
          tasksError: 'Unable to save daily plan tasks. Check your connection and retry.',
        );
        return;
      }

      state = state.copyWith(
        tasks: created,
        isTasksLoading: false,
        clearTasksError: true,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isTasksLoading: false,
        tasksError: 'Unable to generate daily plan right now.',
      );
    }
  }

  Future<void> loadUserProfile() async {
    try {
      final profile = await _profileRepository.getCurrentUserProfile(
        explicitUserId: _effectiveUserId,
      );
      if (!mounted) return;
      if (profile != null) {
        final diurnal = DiurnalService.getContext(preferredName: profile.displayName);
        state = state.copyWith(
          userProfile: profile,
          diurnal: diurnal,
        );
      }
    } catch (_) {
      // Offline/uninitialized fallback preserves current state cleanly
    }
  }

  Future<void> refreshTelemetry() async {
    if (!mounted) return;
    final name = state.userProfile?.displayName;
    final diurnal = DiurnalService.getContext(preferredName: name);
    final uid = _effectiveUserId;
    UserStreakSummary? streakSummary;
    if (uid != null && uid.isNotEmpty) {
      try {
        streakSummary = await _streakEngineService.getStreakSummary(
          userId: uid,
        );
      } catch (_) {}
    }

    final telemetry = await TelemetryService.getTelemetry(
      solarConditionOverride: diurnal.solarCondition,
      streakDaysOverride: streakSummary?.currentStreak ?? 0,
      streakLabelOverride: streakSummary?.streakLabel ?? 'Fresh start',
    );
    if (!mounted) return;
    final latestName = state.userProfile?.displayName ?? name;
    state = state.copyWith(
      diurnal: DiurnalService.getContext(preferredName: latestName),
      telemetry: telemetry,
    );
  }

  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async {
    final success = await _profileRepository.updateAvatar(
      skinTone: skinTone,
      avatarConfig: avatarConfig,
    );
    if (!mounted) return success;
    if (success) {
      await loadUserProfile();
    }
    return success;
  }

  Future<void> toggleTask(int index) async {
    if (!mounted || index < 0 || index >= state.tasks.length) return;
    final updatedList = List<DailyPlanTask>.from(state.tasks);
    final task = updatedList[index];
    final newStatus = !task.isCompleted;
    updatedList[index] = task.copyWith(isCompleted: newStatus);
    state = state.copyWith(tasks: updatedList, clearTasksError: true);

    final uid = _effectiveUserId;
    if (task.id.isNotEmpty) {
      final persisted = await _taskRepository.toggleTaskCompletion(
        task.id,
        newStatus,
        userId: uid,
      );
      if (!mounted) return;
      if (!persisted && SupabaseConfig.client?.auth.currentUser != null) {
        updatedList[index] = task;
        state = state.copyWith(
          tasks: updatedList,
          tasksError: 'Could not save task update. Check your connection and retry.',
        );
        return;
      }
    }

    if (uid != null && uid.isNotEmpty) {
      if (newStatus) {
        try {
          final streak = await _streakEngineService.recordActivity(
            userId: uid,
            activityType: QualifyingActivityType.dailyTaskCompleted,
            sourceRecordReference: task.id,
            metadata: {
              'task_title': task.title,
              'time_string': task.timeString,
            },
          );
          if (!mounted) return;
          state = state.copyWith(
            telemetry: state.telemetry.copyWith(
              streakDays: streak.currentStreak,
              streakLabel: streak.streakLabel,
            ),
          );
        } catch (_) {}
      } else {
        final remainingCompleted = updatedList.where((t) => t.isCompleted).length;
        try {
          UserStreakSummary updatedStreak;
          final service = _streakEngineService;
          if (service is SupabaseStreakEngineService) {
            updatedStreak = await service.revertTodayTaskQualification(
              userId: uid,
              remainingCompletedTasksToday: remainingCompleted,
            );
          } else if (service is InMemoryStreakEngineService) {
            updatedStreak = await service.revertTodayTaskQualification(
              userId: uid,
              remainingCompletedTasksToday: remainingCompleted,
            );
          } else {
            updatedStreak = await service.reconcileStreak(userId: uid);
          }
          if (!mounted) return;
          state = state.copyWith(
            telemetry: state.telemetry.copyWith(
              streakDays: updatedStreak.currentStreak,
              streakLabel: updatedStreak.streakLabel,
            ),
          );
        } catch (_) {}
      }
    }
  }

  Future<bool> addTask(DailyPlanTask task) async {
    final uid = _effectiveUserId;
    final created = await _taskRepository.createTask(task, userId: uid);
    if (!mounted) return created != null;
    if (created == null && SupabaseConfig.client?.auth.currentUser != null) {
      state = state.copyWith(
        tasksError: 'Could not save task right now. Check your connection and retry.',
      );
      return false;
    }
    final newTask = created ?? task;
    state = state.copyWith(tasks: [...state.tasks, newTask], clearTasksError: true);
    return true;
  }

  Future<void> submitUniversalInquiry(
    UniversalInputDescriptor descriptor, {
    UserProfileContext? userProfile,
  }) async {
    if (!mounted || state.isResearchLoading) return;

    state = state.copyWith(
      isResearchLoading: true,
      researchError: null,
      clearAnswers: true,
    );

    try {
      UserProfileContext? profile = userProfile;
      if (profile == null) {
        try {
          profile = await _profileRepository.getCurrentUserProfile();
        } catch (_) {
          profile = null;
        }
      }
      if (!mounted) return;

      UniversalIntelligenceAnswer universal;
      try {
        universal = await _searchEngine.executeSearch(
          inputDescriptor: descriptor,
          userProfile: profile,
          conversationSessionId: userId ?? 'guest_session',
        );
      } catch (_) {
        universal = await ResearchPipelineService.processUniversalInquiry(
          descriptor: descriptor,
          userProfile: profile,
          activeContextTopic: state.activeContextTopic,
        );
      }
      if (!mounted) return;
      final legacyAnswer = ResearchAnswer.fromUniversalAnswer(universal);

      final lower = descriptor.rawPayload.toLowerCase();
      String? newTopic = state.activeContextTopic;
      if (lower.contains('isabgol') || lower.contains('psyllium')) {
        newTopic = 'isabgol';
      } else if (lower.contains('egg')) {
        newTopic = 'egg';
      } else if (lower.contains('apple')) {
        newTopic = 'apple';
      }

      state = state.copyWith(
        isResearchLoading: false,
        activeAnswer: legacyAnswer,
        universalAnswer: universal,
        activeContextTopic: newTopic,
        researchError: universal.responseType == UniversalResponseType.error
            ? universal.heroAnswer
            : null,
      );
    } catch (e) {
      if (!mounted) return;
      final classified = AIProviderException.classify(e);
      state = state.copyWith(
        isResearchLoading: false,
        researchError: classified.category.userFriendlyMessage,
      );
    }
  }

  Future<void> submitResearch(
    String query, {
    String? imagePath,
    UserProfileContext? userProfile,
  }) async {
    if (query.trim().isEmpty) return;

    final descriptor = InputClassificationGateway.classifyRawInput(
      rawInput: query,
      sourceType: InputSourceType.userText,
    );

    await submitUniversalInquiry(descriptor, userProfile: userProfile);
  }

  void clearActiveAnswer() {
    state = state.copyWith(clearAnswers: true);
  }

  void submitFeedback(String text) {
    if (text.trim().isEmpty) return;
    state = state.copyWith(feedbackSubmitted: true);
  }

  void resetFeedback() {
    state = state.copyWith(feedbackSubmitted: false);
  }
}

final todayStateProvider = StateNotifierProvider<TodayNotifier, TodayState>((ref) {
  final user = ref.watch(currentUserProvider);
  final profileRepo = ref.watch(profileRepositoryProvider);
  final taskRepo = ref.watch(taskRepositoryProvider);
  final streakService = ref.watch(streakEngineServiceProvider);
  final searchEngine = ref.watch(universalIntelligenceSearchEngineProvider);
  return TodayNotifier(
    userId: user?.id,
    profileRepository: profileRepo,
    taskRepository: taskRepo,
    streakEngineService: streakService,
    searchEngine: searchEngine,
  );
});

final todayNotifierProvider = todayStateProvider;
