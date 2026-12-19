// ==============================================================================
// Nutrient Earth — Persistent Next Action Engine (deterministic)
//
// Derives the single highest-priority next action from authorized personal
// data only: the user's own daily plan tasks, goals, and (when the caller
// supplies them) real health-sync freshness. No model output participates
// in urgency: [NextActionUrgency] is assigned by fixed rules below, and no
// rule produces a medical alert. Missing/unknown data yields no action
// rather than an invented one.
// ==============================================================================

import '../state/today_state.dart';
import 'daily_plan_scheduler.dart';

enum NextActionUrgency { now, today, later, information }

enum NextActionKind {
  missedHabit,
  dueHabit,
  upcomingHabit,
  generatePlan,
  completeProfile,
  staleHealthSync,
  readEvidence,
}

class NextAction {
  final NextActionKind kind;
  final NextActionUrgency urgency;
  final String title;
  final String whyNow;
  final String actionLabel;
  final String? evidenceLabel;
  final int? taskIndex;
  final String? goalLabel;
  final DateTime updatedAt;

  const NextAction({
    required this.kind,
    required this.urgency,
    required this.title,
    required this.whyNow,
    required this.actionLabel,
    this.evidenceLabel,
    this.taskIndex,
    this.goalLabel,
    required this.updatedAt,
  });

  /// Stable per-day identity used for dismiss/postpone persistence and
  /// notification de-duplication. Rolls over daily so a dismissed habit
  /// action reappears on a later day if still relevant.
  String fingerprintFor(DateTime day) {
    final d =
        '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final taskPart = taskIndex != null ? ':$taskIndex' : '';
    return '${kind.name}$taskPart|$d';
  }

  String get urgencyLabel {
    switch (urgency) {
      case NextActionUrgency.now:
        return 'Now';
      case NextActionUrgency.today:
        return 'Today';
      case NextActionUrgency.later:
        return 'Later';
      case NextActionUrgency.information:
        return 'Information';
    }
  }
}

class NextActionEngine {
  NextActionEngine._();

  /// Urgency lead window mirroring the plan scheduler's due-soon horizon.
  static const int dueSoonLeadMinutes = DailyPlanScheduler.dueSoonLeadMinutes;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static NextAction? derive({
    required TodayState state,
    required DateTime now,
    String? firstEvidenceTitle,
    DateTime? lastHealthSyncAt,
    bool healthPreviouslyConnected = false,
    Duration? healthSyncStaleAfter,
  }) {
    final profile = state.userProfile;
    final goalLabel = (profile != null && profile.primaryGoals.isNotEmpty)
        ? profile.primaryGoal
        : null;
    final schedule = DailyPlanScheduler.evaluate(
      state.tasks,
      now: now,
    );
    final nowMinutes = now.hour * 60 + now.minute;

    String goalSuffix() =>
        goalLabel != null && goalLabel.isNotEmpty ? ' · Goal: $goalLabel' : '';

    // 1. Essential profile incomplete (no goals yet): the only useful
    //    action is finishing the essentials. Never blocks on optional data.
    if (goalLabel == null || goalLabel.isEmpty) {
      return NextAction(
        kind: NextActionKind.completeProfile,
        urgency: NextActionUrgency.today,
        title: 'Finish setting your main goal',
        whyNow:
            'Your daily plan and recommendations are personalized around your main goal. Add it once and guidance becomes relevant to you.',
        actionLabel: 'Set my main goal',
        evidenceLabel: 'From your saved profile',
        updatedAt: now,
      );
    }

    // 2. Missed habits first (earliest scheduled wins).
    final missed = schedule.views
        .where((v) => v.bucket == DailyPlanTimeBucket.missed)
        .toList()
      ..sort(
        (a, b) => (a.scheduledMinutes ?? 1 << 30)
            .compareTo(b.scheduledMinutes ?? 1 << 30),
      );
    if (missed.isNotEmpty) {
      final view = missed.first;
      return NextAction(
        kind: NextActionKind.missedHabit,
        urgency: NextActionUrgency.now,
        title: view.task.title,
        whyNow:
            'Scheduled for ${view.task.timeString} and still open. Complete it now or reschedule — an accurate plan is easier to keep than a growing missed list.',
        actionLabel: 'Complete habit',
        evidenceLabel: 'From your daily plan${goalSuffix()}',
        taskIndex: view.index,
        goalLabel: goalLabel,
        updatedAt: now,
      );
    }

    // 3. Habit due now.
    final nowView = schedule.activeNowIndex != null
        ? schedule.views
            .where((v) => v.index == schedule.activeNowIndex)
            .firstOrNull
        : null;
    if (nowView != null) {
      return NextAction(
        kind: NextActionKind.dueHabit,
        urgency: NextActionUrgency.now,
        title: nowView.task.title,
        whyNow:
            'This is the habit scheduled for now (${nowView.task.timeString}).',
        actionLabel: 'Complete habit',
        evidenceLabel: 'From your daily plan${goalSuffix()}',
        taskIndex: nowView.index,
        goalLabel: goalLabel,
        updatedAt: now,
      );
    }

    // 4. Next upcoming habit today.
    final upcoming = schedule.views
        .where((v) => v.bucket == DailyPlanTimeBucket.upcoming)
        .toList()
      ..sort(
        (a, b) => (a.scheduledMinutes ?? 1 << 30)
            .compareTo(b.scheduledMinutes ?? 1 << 30),
      );
    if (upcoming.isNotEmpty) {
      final view = upcoming.first;
      final mins = view.scheduledMinutes;
      final soon = mins != null && (mins - nowMinutes) <= dueSoonLeadMinutes;
      return NextAction(
        kind: NextActionKind.upcomingHabit,
        urgency: soon ? NextActionUrgency.today : NextActionUrgency.later,
        title: view.task.title,
        whyNow: mins != null
            ? 'Coming up at ${DailyPlanScheduler.formatMinutesOfDay(mins)} (${view.task.timeString}).'
            : 'Scheduled for ${view.task.timeString} today.',
        actionLabel: 'Complete habit',
        evidenceLabel: 'From your daily plan${goalSuffix()}',
        taskIndex: view.index,
        goalLabel: goalLabel,
        updatedAt: now,
      );
    }

    // 5. No plan yet (and not still loading): offer generation.
    if (state.tasks.isEmpty && !state.isTasksLoading) {
      return NextAction(
        kind: NextActionKind.generatePlan,
        urgency: NextActionUrgency.today,
        title: 'Create today’s plan',
        whyNow:
            'No habits are scheduled yet. A short plan matched to “$goalLabel” gives today a clear starting point.',
        actionLabel: 'Create my plan',
        evidenceLabel: 'Generated from your saved goals',
        goalLabel: goalLabel,
        updatedAt: now,
      );
    }

    // 6. Previously-connected health sync has gone stale. Only ever based
    //    on a real last-sync timestamp; never invents readings.
    final staleAfter = healthSyncStaleAfter;
    if (healthPreviouslyConnected &&
        lastHealthSyncAt != null &&
        staleAfter != null &&
        now.isAfter(lastHealthSyncAt.add(staleAfter))) {
      return NextAction(
        kind: NextActionKind.staleHealthSync,
        urgency: NextActionUrgency.later,
        title: 'Reconnect health sync',
        whyNow:
            'Your connected health readings last synced ${lastHealthSyncAt.toIso8601String().substring(0, 10)}. Syncing refreshes what recommendations can use.',
        actionLabel: 'Review health sync',
        evidenceLabel: 'From your device sync status',
        updatedAt: now,
      );
    }

    // 7. Everything scheduled is done: point at the day's evidence.
    if (state.tasks.isNotEmpty &&
        state.completedTaskCount == state.totalTaskCount &&
        firstEvidenceTitle != null &&
        firstEvidenceTitle.isNotEmpty) {
      return NextAction(
        kind: NextActionKind.readEvidence,
        urgency: NextActionUrgency.information,
        title: firstEvidenceTitle,
        whyNow:
            'All of today’s habits are complete. This evidence piece matches your goal${goalLabel.isNotEmpty ? ' “$goalLabel”' : ''}.',
        actionLabel: 'Read evidence',
        evidenceLabel: 'Daily evidence for your goals',
        goalLabel: goalLabel,
        updatedAt: now,
      );
    }

    return null;
  }

  /// A postponement lasts until tomorrow morning (local), so dismissed-for-
  /// today actions return the next day instead of nagging the same day.
  static DateTime postponedUntilTomorrowMorning(DateTime now) {
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 8);
    return tomorrow;
  }

  static bool isSameDay(DateTime a, DateTime b) => _sameDay(a, b);
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
