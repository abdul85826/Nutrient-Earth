import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/services/learn_repository.dart';
import '../../../../core/services/onboarding_analytics.dart';
import '../../chat/domain/workspace_feature_context.dart';
import '../../chat/presentation/workspace_navigation_helper.dart';
import '../../workspace/presentation/unified_app_shell.dart';
import '../domain/daily_plan_scheduler.dart';
import '../domain/next_action_engine.dart';
import '../state/next_action_provider.dart';
import '../state/today_state.dart';
import 'widgets/header_bar.dart';
import 'widgets/dynamic_greeting_card.dart';
import 'widgets/next_action_card.dart';
import 'widgets/telemetry_strip.dart';
import 'widgets/daily_plan_section.dart';
import 'widgets/learn_today_section.dart';
import 'widgets/feedback_banner.dart';
import 'widgets/today_drawer.dart';
import 'widgets/learn_detail_modal.dart';
import '../../profile/presentation/widgets/avatar_state_switcher.dart';
import '../../profile/presentation/widgets/feedback_review_modal.dart';

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollController = ScrollController();

  bool _firstHomeFired = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_firstHomeFired) {
      _firstHomeFired = true;
      OnboardingAnalytics.firstHomeViewed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(todayStateProvider.notifier).refreshTelemetry();
    }
  }

  void _openDrawer() {
    final shellScope = UnifiedShellScope.maybeOf(context);
    if (shellScope != null) {
      shellScope.openDrawer();
      return;
    }
    _scaffoldKey.currentState?.openDrawer();
  }

  void _openProfile() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/profile');
      return;
    }
    final state = ref.read(todayStateProvider);
    final name = state.userProfile?.displayName.trim() ?? '';
    final goal = state.userProfile?.primaryGoal.trim() ?? '';
    final summary = name.isNotEmpty
        ? (goal.isNotEmpty ? 'Profile: $name • Active Goal: $goal' : 'Profile: $name')
        : 'Sign in to customize your profile and nutrition goals.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(summary),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showAddTaskDialog() async {
    final titleCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final timeCtrl = TextEditingController(text: '9:00 AM');

    String? titleError;
    final created = await showDialog<DailyPlanTask>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: NETokens.background,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NETokens.radiusLg)),
          title: const Text(
            'Add daily habit',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: NETokens.primary),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('add_task_title_field'),
                controller: titleCtrl,
                onChanged: (_) {
                  if (titleError != null) {
                    setDialogState(() => titleError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Habit title',
                  hintText: 'e.g. Post-lunch 12-minute walk',
                  errorText: titleError,
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('add_task_time_field'),
                controller: timeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Time slot',
                  hintText: 'e.g. 1:30 PM',
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('add_task_note_field'),
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Optional note',
                  hintText: 'Why or how much',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel', style: TextStyle(color: NETokens.textMuted)),
            ),
            FilledButton(
              key: const Key('add_task_confirm_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: NETokens.deepGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) {
                  setDialogState(() => titleError = 'Please enter a habit title.');
                  return;
                }
                Navigator.of(dialogCtx).pop(
                  DailyPlanTask(
                    id: 'task_${DateTime.now().millisecondsSinceEpoch}',
                    title: title,
                    note: noteCtrl.text.trim(),
                    timeString: timeCtrl.text.trim().isEmpty ? 'Daily' : timeCtrl.text.trim(),
                  ),
                );
              },
              child: const Text('Add habit'),
            ),
          ],
        ),
      ),
    );

    if (created != null && mounted) {
      await ref.read(todayStateProvider.notifier).addTask(created);
    }
  }

  void _handleTaskWorkspaceQuery(
    DailyPlanTask task, {
    required bool isWhy,
  }) {
    final goals =
        ref.read(todayStateProvider).userProfile?.primaryGoals ?? const [];
    final featureContext = WorkspaceFeatureContext.fromDailyAction(
      taskTitle: task.title,
      timeString: task.timeString,
      note: task.note,
      statusLabel: task.status.name,
      goals: goals,
    );
    final query = isWhy
        ? 'Why was "${task.title}" recommended for my daily plan?'
        : 'What is the scientific evidence for "${task.title}"?';
    WorkspaceNavigationHelper.askInWorkspace(
      context,
      ref,
      query: query,
      featureContext: featureContext,
    );
  }

  void _handleViewEvidence(DailyPlanTask task) {
    _handleTaskWorkspaceQuery(task, isWhy: false);
  }

  void _handleNextActionPrimary(NextAction action) {
    final notifier = ref.read(todayStateProvider.notifier);
    switch (action.kind) {
      case NextActionKind.missedHabit:
      case NextActionKind.dueHabit:
      case NextActionKind.upcomingHabit:
        final index = action.taskIndex;
        if (index != null) notifier.toggleTask(index);
        break;
      case NextActionKind.generatePlan:
        notifier.generatePlanFromProfile();
        break;
      case NextActionKind.completeProfile:
        context.go('/onboarding/health-goals');
        break;
      case NextActionKind.staleHealthSync:
        context.go('/health');
        break;
      case NextActionKind.readEvidence:
        WorkspaceNavigationHelper.askInWorkspace(
          context,
          ref,
          query: 'Analyze evidence and takeaways for my goals: ${action.title}',
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(todayStateProvider);
    final notifier = ref.read(todayStateProvider.notifier);
    final nextAction = ref.watch(nextActionProvider);
    final tapRoute = ref.watch(nextActionTapRouteProvider);
    final insideShell = UnifiedShellScope.maybeOf(context) != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(nextActionProvider.notifier).maybeNotifyCurrent();
      // Consume a pending notification-tap deep link exactly once.
      if (tapRoute != null && tapRoute.startsWith('/')) {
        ref.read(nextActionTapRouteProvider.notifier).state = null;
        if (tapRoute != '/today') context.go(tapRoute);
      }
    });

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: NETokens.background,
      drawer: insideShell
          ? null
          : TodayDrawer(
              onProfileTap: _openProfile,
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: RefreshIndicator(
              color: NETokens.emerald,
              onRefresh: () async {
                await notifier.refreshTelemetry();
                await notifier.loadDailyTasks();
              },
              child: SingleChildScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Header Bar: left navigation only (account lives in
                    //    the left sidebar; no duplicate right-side profile)
                    HeaderBar(
                      onMenuPressed: _openDrawer,
                    ),
                    const SizedBox(height: 12),
                    if (nextAction != null) ...[
                      NextActionCard(
                        action: nextAction,
                        onPrimary: () => _handleNextActionPrimary(nextAction),
                        onPostpone: () async {
                          // Just-in-time OS permission (user gesture only);
                          // denial never breaks the app — the in-app card
                          // remains the primary surface.
                          await ref
                              .read(nextActionProvider.notifier)
                              .requestNotificationPermission();
                          await ref
                              .read(nextActionProvider.notifier)
                              .postponeCurrent();
                        },
                        onDismiss: () => ref
                            .read(nextActionProvider.notifier)
                            .dismissCurrent(),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // 2. Dynamic Personalized Greeting Card (avatar is
                    //    display-only; profile access is in the sidebar)
                    DynamicGreetingCard(
                      diurnal: state.diurnal,
                      avatarWidget: state.userProfile?.hasAvatar == true
                          ? const AvatarStateSwitcher(size: 100.0)
                          : null,
                    ),
                    const SizedBox(height: 12),

                    // 3. Environmental & Physiological Telemetry Strip
                    TelemetryStrip(
                      telemetry: state.telemetry,
                      onRefresh: () => notifier.refreshTelemetry(),
                    ),
                    const SizedBox(height: 18),

                    // 4. Daily Plan Interactive Checklist Section
                    DailyPlanSection(
                      tasks: state.tasks,
                      counterLabel: state.counterBadge,
                      goalLabel: (state.userProfile != null &&
                              state.userProfile!.primaryGoals.isNotEmpty)
                          ? state.userProfile!.primaryGoal
                          : null,
                      isLoading: state.isTasksLoading,
                      errorMessage: state.tasksError,
                      evaluatedAt: state.lastScheduleEvaluatedAt,
                      onToggleTask: (index) {
                        notifier.toggleTask(index);
                      },
                      onSkipTask: (index) async {
                        await notifier.skipTask(index);
                      },
                      onDeleteTask: (index) async {
                        await notifier.deleteTask(index);
                      },
                      onRescheduleTask: (index) async {
                        if (index < 0 || index >= state.tasks.length) return;
                        final task = state.tasks[index];
                        final suggested = DailyPlanScheduler.suggestNextSlot(
                          existingTasks: state.tasks,
                        );
                        await _promptRescheduleTask(index, task, suggested);
                      },
                      onRetryTap: () {
                        notifier.loadDailyTasks();
                      },
                      onGeneratePlanTap: () {
                        notifier.generatePlanFromProfile();
                      },
                      onAddTaskTap: _showAddTaskDialog,
                      onWhyRoutineTap: () {
                        final goals = state.userProfile?.primaryGoals ?? const [];
                        final goalDesc = goals.isNotEmpty
                            ? goals.join(', ')
                            : 'overall metabolic wellness';
                        WorkspaceNavigationHelper.askInWorkspace(
                          context,
                          ref,
                          query: 'Why this daily routine fits my $goalDesc goals',
                          featureContext: WorkspaceFeatureContext.fromDailyAction(
                            taskTitle: 'Daily Routine Plan',
                            note: 'Routine personalization for $goalDesc',
                            goals: goals,
                          ),
                        );
                      },
                      onWhyTaskTap: (task) =>
                          _handleTaskWorkspaceQuery(task, isWhy: true),
                      onViewEvidenceTap: _handleViewEvidence,
                    ),
                    const SizedBox(height: 18),

                    // 6. Daily Articles (exactly five, 24h-cached, goal-personalized)
                    Builder(
                      builder: (context) {
                        final profile = state.userProfile;
                        final goals = profile?.primaryGoals ?? const <String>[];
                        final conditions =
                            profile?.knownConditions ?? const <String>[];
                        final difficulties =
                            profile?.difficulties ?? const <String>[];
                        final syncFallback = LearnRepository.getDailyArticlesSync(
                          goals: goals,
                          conditions: conditions,
                          difficulties: difficulties,
                        );
                        return FutureBuilder<List<LearnItem>>(
                          future: LearnRepository.fetchDailyArticles(
                            userId: profile?.userId ?? 'guest_user',
                            goals: goals,
                            conditions: conditions,
                            difficulties: difficulties,
                          ),
                          initialData: syncFallback,
                          builder: (context, snapshot) {
                            final items = snapshot.data ?? syncFallback;
                            return LearnTodaySection(
                              items: items,
                              onItemTap: (item) {
                                LearnDetailModal.show(
                                  context,
                                  item,
                                  onAskAiTap: () =>
                                      WorkspaceNavigationHelper.askInWorkspace(
                                    context,
                                    ref,
                                    query:
                                        'Analyze evidence and takeaways for my goals: ${item.title}',
                                    featureContext:
                                        WorkspaceFeatureContext.fromDailyArticle(
                                      item: item,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 18),

                    // 7. Ambient User Feedback Footer
                    FeedbackBanner(
                      isSubmitted: state.feedbackSubmitted,
                      errorMessage: state.feedbackError,
                      onSubmit: (feedback) async {
                        final saved = await notifier.submitFeedback(feedback);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              saved
                                  ? 'Feedback recorded for the research team.'
                                  : (ref.read(todayStateProvider).feedbackError ??
                                      'Could not save feedback.'),
                            ),
                            backgroundColor:
                                saved ? NETokens.emerald : NETokens.error,
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                      onViewHistoryTap: () {
                        final uid = ref.read(currentUserProvider)?.id;
                        if (uid == null || uid.trim().isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Sign in to review your submitted feedback.'),
                            ),
                          );
                          return;
                        }
                        FeedbackReviewModal.show(context, userId: uid);
                      },
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _promptRescheduleTask(
    int index,
    DailyPlanTask task,
    String suggestedSlot,
  ) async {
    final timeController = TextEditingController(text: suggestedSlot);
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Reschedule habit'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              task.title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: timeController,
              decoration: const InputDecoration(
                labelText: 'New time window',
                hintText: 'e.g. 4:30 PM',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogCtx).pop(timeController.text.trim()),
            child: const Text('Save time'),
          ),
        ],
      ),
    );
    timeController.dispose();
    if (!mounted || chosen == null || chosen.isEmpty) return;
    await ref.read(todayStateProvider.notifier).rescheduleTask(
          index,
          newTimeString: chosen,
        );
  }
}
