import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/services/learn_repository.dart';
import '../../chat/presentation/widgets/multimodal_intake_sheet.dart';
import '../domain/daily_plan_scheduler.dart';
import '../state/today_state.dart';
import 'widgets/header_bar.dart';
import 'widgets/dynamic_greeting_card.dart';
import 'widgets/telemetry_strip.dart';
import 'widgets/research_search_bar.dart';
import 'widgets/daily_plan_section.dart';
import 'widgets/learn_today_section.dart';
import 'widgets/feedback_banner.dart';
import 'widgets/today_drawer.dart';
import 'widgets/learn_detail_modal.dart';
import 'widgets/research_submission_helper.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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

  Future<void> _handleResearchSubmit(String query) async {
    await submitTextResearchQuery(context, ref, query);
  }

  Future<void> _handleCameraTap() async {
    await launchMultimodalResearchIntake(
      context,
      ref,
      mode: MultimodalIntakeMode.mediaOrDocument,
    );
  }

  Future<void> _handleVoiceTap() async {
    await launchMultimodalResearchIntake(
      context,
      ref,
      mode: MultimodalIntakeMode.audioOrVoice,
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

  void _handleViewEvidence(DailyPlanTask task) {
    _handleResearchSubmit('Evidence basis for ${task.title}: ${task.note}');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(todayStateProvider);
    final notifier = ref.read(todayStateProvider.notifier);

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: NETokens.background,
      drawer: TodayDrawer(
        onNewChat: () {
          _handleResearchSubmit('Explore personalized nutritional interventions');
        },
        onSelectHistory: (query) {
          _handleResearchSubmit(query);
        },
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
                    // 1. Header Bar with Menu, Monogram, and Profile
                    HeaderBar(
                      onMenuPressed: _openDrawer,
                      onProfilePressed: _openProfile,
                      onLogoPressed: () {
                        _scrollController.animateTo(
                          0,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut,
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // 2. Dynamic Personalized Greeting Card
                    DynamicGreetingCard(
                      diurnal: state.diurnal,
                      onAvatarTap: _openProfile,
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
                    const SizedBox(height: 16),

                    // 4. Botanical Research Search Bar & Suggestions
                    ResearchSearchBar(
                      isLoading: state.isResearchLoading,
                      onSubmit: _handleResearchSubmit,
                      onCameraTap: _handleCameraTap,
                      onVoiceTap: _handleVoiceTap,
                    ),
                    const SizedBox(height: 18),

                    // 5. Daily Plan Interactive Checklist Section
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
                        _handleResearchSubmit('Why this daily routine fits my $goalDesc goals');
                      },
                      onViewEvidenceTap: _handleViewEvidence,
                    ),
                    const SizedBox(height: 18),

                    // 6. Learn for Today Media Grid (Goal-matched & Peer-Reviewed)
                    Builder(
                      builder: (context) {
                        final profile = state.userProfile;
                        final learnItems = LearnRepository.getGoalMatchedItems(
                          goals: profile?.primaryGoals ?? const [],
                          conditions: profile?.knownConditions ?? const [],
                          difficulties: profile?.difficulties ?? const [],
                          limit: 3,
                        );
                        return LearnTodaySection(
                          items: learnItems,
                          onItemTap: (item) {
                            LearnDetailModal.show(
                              context,
                              item,
                              onAskAiTap: () => _handleResearchSubmit(
                                'Analyze evidence and takeaways for my goals: ${item.title}',
                              ),
                            );
                          },
                          onSeeAllTap: () {
                            _showAllLearnModal(
                              context,
                              goals: profile?.primaryGoals ?? const [],
                              conditions: profile?.knownConditions ?? const [],
                              difficulties: profile?.difficulties ?? const [],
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

  void _showAllLearnModal(
    BuildContext context, {
    List<String> goals = const [],
    List<String> conditions = const [],
    List<String> difficulties = const [],
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        final articles = LearnRepository.getArticles(
          goals: goals,
          conditions: conditions,
          difficulties: difficulties,
        );
        final videos = LearnRepository.getVideos(
          goals: goals,
          conditions: conditions,
          difficulties: difficulties,
        );

        return Container(
          decoration: const BoxDecoration(
            color: NETokens.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          child: SafeArea(
            child: DefaultTabController(
              length: 2,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: NETokens.borderDefault,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                    TabBar(
                      labelColor: NETokens.primary,
                      unselectedLabelColor: NETokens.textMuted,
                      indicatorColor: NETokens.emerald,
                      tabs: [
                        Tab(text: 'Articles (${articles.length})'),
                        Tab(text: 'Videos (${videos.length})'),
                      ],
                    ),
                  SizedBox(
                    height: 400,
                    child: TabBarView(
                      children: [
                        ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: articles.length,
                          itemBuilder: (context, index) {
                            final item = articles[index];
                            return ListTile(
                              dense: true,
                              title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                              subtitle: Text(item.description, style: const TextStyle(fontSize: 11)),
                              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 12),
                              onTap: () {
                                Navigator.pop(modalCtx);
                                LearnDetailModal.show(
                                  this.context,
                                  item,
                                  onAskAiTap: () => _handleResearchSubmit(
                                    'Analyze evidence and takeaways for my goals: ${item.title}',
                                  ),
                                );
                              },
                            );
                          },
                        ),
                        ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: videos.length,
                          itemBuilder: (context, index) {
                            final item = videos[index];
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.play_circle_fill_rounded, color: NETokens.emerald),
                              title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                              subtitle: Text('${item.duration ?? ""} • ${item.description}', style: const TextStyle(fontSize: 11)),
                              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 12),
                              onTap: () {
                                Navigator.pop(modalCtx);
                                LearnDetailModal.show(
                                  this.context,
                                  item,
                                  onAskAiTap: () => _handleResearchSubmit(
                                    'Analyze evidence and takeaways for my goals: ${item.title}',
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
