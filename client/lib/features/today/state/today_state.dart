import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/design_system/tokens/ne_tokens.dart';
import '../../../core/domain/ai_gateway/model_provider.dart';
import '../../../core/domain/answer_contract/universal_intelligence_answer.dart';
import '../../../core/domain/input_gateway/input_classification_gateway.dart';
import '../../../core/domain/input_gateway/universal_input_descriptor.dart';
import '../../../core/domain/orchestration/conversation_topic_classifier.dart';
import '../../../core/domain/personalization/user_profile_context.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/diurnal_service.dart';
import '../../../core/services/feedback_repository.dart';
import '../../../core/services/profile_repository.dart';
import '../../../core/services/task_repository.dart';
import '../../../core/services/telemetry_service.dart';
import '../../../core/services/research_pipeline_service.dart';
import '../../../core/domain/streak/qualifying_activity_models.dart';
import '../../../core/services/streak/streak_engine_service.dart';
import '../../../core/services/search/universal_intelligence_search_engine.dart';
import '../../onboarding/state/onboarding_journey_state.dart';
import '../domain/daily_plan_scheduler.dart';

enum DailyPlanTaskStatus {
  scheduled,
  completed,
  missed,
  skipped,
  rescheduled,
}

class DailyPlanTask {
  final String id;
  final String title;
  final String note;
  final String timeString;
  final bool isCompleted;
  final bool isUpNext;
  final DailyPlanTaskStatus status;
  final String? goalCategory;

  const DailyPlanTask({
    required this.id,
    required this.title,
    required this.note,
    required this.timeString,
    bool isCompleted = false,
    this.isUpNext = false,
    DailyPlanTaskStatus? status,
    this.goalCategory,
  })  : isCompleted = isCompleted || status == DailyPlanTaskStatus.completed,
        status = status ??
            (isCompleted
                ? DailyPlanTaskStatus.completed
                : DailyPlanTaskStatus.scheduled);

  bool get isMissed => status == DailyPlanTaskStatus.missed;
  bool get isSkipped => status == DailyPlanTaskStatus.skipped;
  bool get isRescheduled => status == DailyPlanTaskStatus.rescheduled;

  DailyPlanTask copyWith({
    String? title,
    String? note,
    String? timeString,
    bool? isCompleted,
    bool? isUpNext,
    DailyPlanTaskStatus? status,
    String? goalCategory,
    bool clearGoalCategory = false,
  }) {
    final resolvedStatus = status ??
        (isCompleted == null
            ? this.status
            : (isCompleted
                ? DailyPlanTaskStatus.completed
                : (this.status == DailyPlanTaskStatus.completed
                    ? DailyPlanTaskStatus.scheduled
                    : this.status)));
    final resolvedCompleted =
        status != null ? status == DailyPlanTaskStatus.completed : (isCompleted ?? this.isCompleted);

    return DailyPlanTask(
      id: id,
      title: title ?? this.title,
      note: note ?? this.note,
      timeString: timeString ?? this.timeString,
      isCompleted: resolvedCompleted,
      isUpNext: isUpNext ?? this.isUpNext,
      status: resolvedStatus,
      goalCategory: clearGoalCategory ? null : (goalCategory ?? this.goalCategory),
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
  final String? feedbackError;
  final UserProfileContext? userProfile;
  final String? activeContextTopic;
  final bool showFullDaySchedule;
  final DateTime? lastScheduleEvaluatedAt;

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
    this.feedbackError,
    this.userProfile,
    this.activeContextTopic,
    this.showFullDaySchedule = true,
    this.lastScheduleEvaluatedAt,
  });

  DailyPlanScheduleSummary get scheduleSummary =>
      DailyPlanScheduler.evaluate(tasks, now: lastScheduleEvaluatedAt);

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
    String? feedbackError,
    bool clearFeedbackError = false,
    UserProfileContext? userProfile,
    String? activeContextTopic,
    bool clearActiveContextTopic = false,
    bool? showFullDaySchedule,
    DateTime? lastScheduleEvaluatedAt,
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
      feedbackError:
          clearFeedbackError ? null : (feedbackError ?? this.feedbackError),
      userProfile: userProfile ?? this.userProfile,
      activeContextTopic: clearActiveContextTopic
          ? null
          : (activeContextTopic ?? this.activeContextTopic),
      showFullDaySchedule: showFullDaySchedule ?? this.showFullDaySchedule,
      lastScheduleEvaluatedAt:
          lastScheduleEvaluatedAt ?? this.lastScheduleEvaluatedAt,
    );
  }
}

class TodayNotifier extends StateNotifier<TodayState> {
  final ProfileRepository _profileRepository;
  final TaskRepository _taskRepository;
  final StreakEngineService _streakEngineService;
  final UniversalIntelligenceSearchEngine _searchEngine;
  final FeedbackRepository _feedbackRepository;
  final DateTime Function() _clock;
  final String? userId;

  TodayNotifier({
    this.userId,
    ProfileRepository? profileRepository,
    TaskRepository? taskRepository,
    StreakEngineService? streakEngineService,
    UniversalIntelligenceSearchEngine? searchEngine,
    FeedbackRepository? feedbackRepository,
    DateTime Function()? clock,
  })  : _profileRepository = profileRepository ?? const SupabaseProfileRepository(),
        _taskRepository = taskRepository ?? const SupabaseTaskRepository(),
        _streakEngineService = streakEngineService ?? const SupabaseStreakEngineService(),
        _searchEngine = searchEngine ?? DefaultUniversalIntelligenceSearchEngine(),
        _feedbackRepository =
            feedbackRepository ?? const SupabaseFeedbackRepository(),
        _clock = clock ?? DateTime.now,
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
              aqiUnavailable: true,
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

  List<DailyPlanTask> _applySchedule(List<DailyPlanTask> rawTasks, DateTime now) {
    final summary = DailyPlanScheduler.evaluate(rawTasks, now: now);
    return summary.views.map((v) => v.task).toList(growable: false);
  }

  Future<void> loadDailyTasks() async {
    if (!mounted) return;
    state = state.copyWith(isTasksLoading: true, clearTasksError: true);
    try {
      final uid = _effectiveUserId;
      final tasks = await _taskRepository.getDailyTasks(userId: uid);
      if (!mounted) return;
      final now = _clock();
      state = state.copyWith(
        tasks: _applySchedule(tasks, now),
        lastScheduleEvaluatedAt: now,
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

      final now = _clock();
      state = state.copyWith(
        tasks: _applySchedule(created, now),
        lastScheduleEvaluatedAt: now,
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

  void toggleFullDaySchedule([bool? showFullDay]) {
    if (!mounted) return;
    state = state.copyWith(
      showFullDaySchedule: showFullDay ?? !state.showFullDaySchedule,
    );
  }

  void recalculatePlanNow() {
    if (!mounted) return;
    final now = _clock();
    state = state.copyWith(
      tasks: _applySchedule(state.tasks, now),
      lastScheduleEvaluatedAt: now,
    );
  }

  Future<bool> skipTask(int index) async {
    if (!mounted || index < 0 || index >= state.tasks.length) return false;
    final previousList = List<DailyPlanTask>.from(state.tasks);
    final updatedList = List<DailyPlanTask>.from(state.tasks);
    final target = updatedList[index];
    final skippedTask = target.copyWith(
      isCompleted: false,
      isUpNext: false,
      status: DailyPlanTaskStatus.skipped,
    );
    updatedList[index] = skippedTask;

    final now = _clock();
    final evaluated = _applySchedule(updatedList, now);
    state = state.copyWith(
      tasks: evaluated,
      lastScheduleEvaluatedAt: now,
      clearTasksError: true,
    );

    final uid = _effectiveUserId;
    if (skippedTask.id.isNotEmpty) {
      final persisted = await _taskRepository.updateTaskSchedule(
        evaluated[index],
        userId: uid,
      );
      if (!mounted) return persisted;
      if (!persisted && SupabaseConfig.client?.auth.currentUser != null) {
        state = state.copyWith(
          tasks: previousList,
          tasksError: 'Could not save skipped status. Check your connection and retry.',
        );
        return false;
      }
    }
    return true;
  }

  Future<bool> rescheduleTask(int index, {String? newTimeString}) async {
    if (!mounted || index < 0 || index >= state.tasks.length) return false;
    final previousList = List<DailyPlanTask>.from(state.tasks);
    final updatedList = List<DailyPlanTask>.from(state.tasks);
    final now = _clock();
    final chosenSlot =
        (newTimeString != null && newTimeString.trim().isNotEmpty)
            ? newTimeString.trim()
            : DailyPlanScheduler.suggestNextSlot(
                now: now,
                existingTasks: previousList,
              );

    final rescheduledTask = updatedList[index].copyWith(
      timeString: chosenSlot,
      isCompleted: false,
      isUpNext: false,
      status: DailyPlanTaskStatus.rescheduled,
    );
    updatedList[index] = rescheduledTask;

    final evaluated = _applySchedule(updatedList, now);
    state = state.copyWith(
      tasks: evaluated,
      lastScheduleEvaluatedAt: now,
      clearTasksError: true,
    );

    final uid = _effectiveUserId;
    if (rescheduledTask.id.isNotEmpty) {
      final persisted = await _taskRepository.updateTaskSchedule(
        evaluated[index],
        userId: uid,
      );
      if (!mounted) return persisted;
      if (!persisted && SupabaseConfig.client?.auth.currentUser != null) {
        state = state.copyWith(
          tasks: previousList,
          tasksError: 'Could not reschedule task right now. Check your connection and retry.',
        );
        return false;
      }
    }
    return true;
  }

  Future<void> toggleTask(int index) async {
    if (!mounted || index < 0 || index >= state.tasks.length) return;
    final previousList = List<DailyPlanTask>.from(state.tasks);
    final updatedList = List<DailyPlanTask>.from(state.tasks);
    final task = updatedList[index];
    final newStatus = !task.isCompleted;
    updatedList[index] = task.copyWith(
      isCompleted: newStatus,
      status: newStatus ? DailyPlanTaskStatus.completed : DailyPlanTaskStatus.scheduled,
    );
    final now = _clock();
    final evaluated = _applySchedule(updatedList, now);
    state = state.copyWith(
      tasks: evaluated,
      lastScheduleEvaluatedAt: now,
      clearTasksError: true,
    );

    final uid = _effectiveUserId;
    if (task.id.isNotEmpty) {
      final persisted = await _taskRepository.toggleTaskCompletion(
        task.id,
        newStatus,
        userId: uid,
      );
      if (!mounted) return;
      if (!persisted && SupabaseConfig.client?.auth.currentUser != null) {
        state = state.copyWith(
          tasks: previousList,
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
        await _revertTodayStreakIfUncompleted(uid, updatedList);
      }
    }
  }

  Future<void> _revertTodayStreakIfUncompleted(
    String uid,
    List<DailyPlanTask> updatedList,
  ) async {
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

  Future<bool> deleteTask(int index) async {
    if (!mounted || index < 0 || index >= state.tasks.length) return false;
    final previousList = List<DailyPlanTask>.from(state.tasks);
    final updatedList = List<DailyPlanTask>.from(state.tasks);
    final removedTask = updatedList.removeAt(index);

    final now = _clock();
    final evaluated = _applySchedule(updatedList, now);
    state = state.copyWith(
      tasks: evaluated,
      lastScheduleEvaluatedAt: now,
      clearTasksError: true,
    );

    final uid = _effectiveUserId;
    if (removedTask.id.isNotEmpty) {
      final persisted = await _taskRepository.deleteTask(
        removedTask.id,
        userId: uid,
      );
      if (!mounted) return persisted;
      if (!persisted && SupabaseConfig.client?.auth.currentUser != null) {
        state = state.copyWith(
          tasks: previousList,
          tasksError:
              'Could not delete habit right now. Check your connection and retry.',
        );
        return false;
      }
    }

    if (removedTask.isCompleted && uid != null && uid.isNotEmpty) {
      await _revertTodayStreakIfUncompleted(uid, updatedList);
    }
    return true;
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
    final now = _clock();
    state = state.copyWith(
      tasks: _applySchedule([...state.tasks, newTask], now),
      lastScheduleEvaluatedAt: now,
      clearTasksError: true,
    );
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
          // Bounded: a stalled profile fetch must not trap the loading state.
          profile = await _profileRepository
              .getCurrentUserProfile()
              .timeout(const Duration(seconds: 10));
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
      // Topic isolation: retain the transient topic only for genuine
      // follow-ups; a self-contained new question clears it so no stale
      // topic can leak into later independent inquiries.
      String? newTopic =
          ConversationTopicClassifier.isGenuineFollowUp(descriptor.rawPayload)
              ? state.activeContextTopic
              : null;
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
        clearActiveContextTopic: newTopic == null,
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

  Future<bool> submitFeedback(
    String text, {
    int rating = 1,
    String category = 'today_banner',
    String? messageId,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final uid = _effectiveUserId;
    if (uid == null || uid.trim().isEmpty) {
      if (mounted) {
        state = state.copyWith(
          feedbackSubmitted: false,
          feedbackError: 'Sign in required to save feedback to your research queue.',
        );
      }
      return false;
    }
    try {
      await _feedbackRepository.submitFeedback(
        userId: uid,
        feedbackText: trimmed,
        rating: rating,
        category: category,
        messageId: messageId,
      );
      if (!mounted) return true;
      state = state.copyWith(
        feedbackSubmitted: true,
        clearFeedbackError: true,
      );
      return true;
    } catch (_) {
      if (!mounted) return false;
      state = state.copyWith(
        feedbackSubmitted: false,
        feedbackError: 'Could not save feedback right now. Please check your connection and try again.',
      );
      return false;
    }
  }

  void resetFeedback() {
    state = state.copyWith(
      feedbackSubmitted: false,
      clearFeedbackError: true,
    );
  }
}

final todayStateProvider = StateNotifierProvider<TodayNotifier, TodayState>((ref) {
  final user = ref.watch(currentUserProvider);
  final profileRepo = ref.watch(profileRepositoryProvider);
  final taskRepo = ref.watch(taskRepositoryProvider);
  final streakService = ref.watch(streakEngineServiceProvider);
  final searchEngine = ref.watch(universalIntelligenceSearchEngineProvider);
  final feedbackRepo = ref.watch(feedbackRepositoryProvider);
  return TodayNotifier(
    userId: user?.id,
    profileRepository: profileRepo,
    taskRepository: taskRepo,
    streakEngineService: streakService,
    searchEngine: searchEngine,
    feedbackRepository: feedbackRepo,
  );
});

final todayNotifierProvider = todayStateProvider;
