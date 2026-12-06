// ==============================================================================
// Nutrient Earth — Time-Aware Daily Plan Scheduler
// Replaces flat static task rendering with genuine clock-aware scheduling:
// - At most ONE active task is highlighted as NOW when within its due window
// - Past uncompleted tasks beyond grace window surface as Missed (re-schedulable / skippable)
// - Future tasks remain cleanly separated into Full-Day view vs Now & Next view
// - Never mutates or fabricates completed streaks
// ==============================================================================

import '../state/today_state.dart';

enum DailyPlanTimeBucket {
  now,
  upcoming,
  missed,
  completed,
  skipped,
}

class ScheduledDailyTaskView {
  final int index;
  final DailyPlanTask task;
  final DailyPlanTimeBucket bucket;
  final int? scheduledMinutes;

  const ScheduledDailyTaskView({
    required this.index,
    required this.task,
    required this.bucket,
    this.scheduledMinutes,
  });

  bool get isDueOrUpcoming =>
      bucket == DailyPlanTimeBucket.now || bucket == DailyPlanTimeBucket.upcoming;
}

class DailyPlanScheduleSummary {
  final List<ScheduledDailyTaskView> views;
  final int? activeNowIndex;
  final int missedCount;
  final int upcomingCount;
  final int skippedCount;
  final int completedCount;

  const DailyPlanScheduleSummary({
    required this.views,
    this.activeNowIndex,
    required this.missedCount,
    required this.upcomingCount,
    required this.skippedCount,
    required this.completedCount,
  });

  List<ScheduledDailyTaskView> get focusViews => views
      .where(
        (v) =>
            v.bucket == DailyPlanTimeBucket.now ||
            v.bucket == DailyPlanTimeBucket.missed ||
            v.bucket == DailyPlanTimeBucket.upcoming,
      )
      .toList(growable: false);
}

class DailyPlanScheduler {
  DailyPlanScheduler._();

  static const int missedGraceMinutes = 90;
  static const int dueSoonLeadMinutes = 120;

  /// Parses time labels such as `8:00 AM`, `1:30 PM`, `19:00`, `Morning`,
  /// `Afternoon`, `Evening`, `Bedtime` into minutes since midnight `[0..1439]`.
  static int? parseTimeToMinutes(String rawTime) {
    final trimmed = rawTime.trim();
    if (trimmed.isEmpty) return null;

    final amPm = RegExp(
      r'^(\d{1,2})(?::(\d{2}))?\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (amPm != null) {
      var hour = int.tryParse(amPm.group(1)!) ?? 0;
      final minute = int.tryParse(amPm.group(2) ?? '0') ?? 0;
      final period = amPm.group(3)!.toUpperCase();
      if (hour < 1 || hour > 12 || minute < 0 || minute > 59) return null;
      if (period == 'AM') {
        if (hour == 12) hour = 0;
      } else {
        if (hour != 12) hour += 12;
      }
      return hour * 60 + minute;
    }

    final h24 = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(trimmed);
    if (h24 != null) {
      final hour = int.tryParse(h24.group(1)!) ?? 0;
      final minute = int.tryParse(h24.group(2)!) ?? 0;
      if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
      return hour * 60 + minute;
    }

    final lower = trimmed.toLowerCase();
    if (lower.contains('morning') || lower.contains('breakfast')) return 8 * 60 + 30;
    if (lower.contains('midday') || lower.contains('lunch') || lower.contains('noon')) {
      return 13 * 60;
    }
    if (lower.contains('afternoon')) return 15 * 60 + 30;
    if (lower.contains('evening') || lower.contains('dinner')) return 19 * 60;
    if (lower.contains('night') || lower.contains('sleep') || lower.contains('bed')) {
      return 21 * 60 + 30;
    }
    return null;
  }

  static String formatMinutesOfDay(int totalMinutes) {
    final normalized = totalMinutes.clamp(0, 23 * 60 + 59);
    final hour24 = normalized ~/ 60;
    final minute = normalized % 60;
    final period = hour24 >= 12 ? 'PM' : 'AM';
    var hour12 = hour24 % 12;
    if (hour12 == 0) hour12 = 12;
    final mm = minute.toString().padLeft(2, '0');
    return '$hour12:$mm $period';
  }

  /// Evaluates tasks strictly against [now] so at most ONE active task is `NOW`
  /// and overdue uncompleted tasks become `missed`.
  static DailyPlanScheduleSummary evaluate(
    List<DailyPlanTask> tasks, {
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final nowMinutes = clock.hour * 60 + clock.minute;

    final prelimBuckets = List<DailyPlanTimeBucket>.filled(
      tasks.length,
      DailyPlanTimeBucket.upcoming,
    );
    final parsedMinutes = List<int?>.filled(tasks.length, null);

    int? chosenNowIdx;
    int chosenDistance = 1 << 30;

    for (var i = 0; i < tasks.length; i++) {
      final task = tasks[i];
      if (task.isCompleted || task.status == DailyPlanTaskStatus.completed) {
        prelimBuckets[i] = DailyPlanTimeBucket.completed;
        continue;
      }
      if (task.status == DailyPlanTaskStatus.skipped) {
        prelimBuckets[i] = DailyPlanTimeBucket.skipped;
        continue;
      }

      final mins = parseTimeToMinutes(task.timeString);
      parsedMinutes[i] = mins;

      if (mins == null) {
        prelimBuckets[i] = DailyPlanTimeBucket.upcoming;
        // Anytime/unscheduled tasks only become NOW if no timed active task exists
        if (chosenNowIdx == null) {
          chosenNowIdx = i;
          chosenDistance = 10000;
        }
        continue;
      }

      final delta = mins - nowMinutes; // positive = in future, negative = in past
      if (delta < -missedGraceMinutes) {
        prelimBuckets[i] = DailyPlanTimeBucket.missed;
      } else {
        prelimBuckets[i] = DailyPlanTimeBucket.upcoming;
        if (delta <= dueSoonLeadMinutes) {
          final absDist = delta.abs();
          if (chosenNowIdx == null || absDist < chosenDistance) {
            chosenNowIdx = i;
            chosenDistance = absDist;
          }
        }
      }
    }

    if (chosenNowIdx != null &&
        prelimBuckets[chosenNowIdx] == DailyPlanTimeBucket.upcoming) {
      prelimBuckets[chosenNowIdx] = DailyPlanTimeBucket.now;
    } else {
      chosenNowIdx = null;
    }

    var missed = 0;
    var upcoming = 0;
    var skipped = 0;
    var completed = 0;
    final views = <ScheduledDailyTaskView>[];

    for (var i = 0; i < tasks.length; i++) {
      final bucket = prelimBuckets[i];
      switch (bucket) {
        case DailyPlanTimeBucket.missed:
          missed++;
          break;
        case DailyPlanTimeBucket.upcoming:
          upcoming++;
          break;
        case DailyPlanTimeBucket.skipped:
          skipped++;
          break;
        case DailyPlanTimeBucket.completed:
          completed++;
          break;
        case DailyPlanTimeBucket.now:
          break;
      }
      views.add(
        ScheduledDailyTaskView(
          index: i,
          task: tasks[i].copyWith(
            isUpNext: bucket == DailyPlanTimeBucket.now,
            status: bucket == DailyPlanTimeBucket.completed
                ? DailyPlanTaskStatus.completed
                : bucket == DailyPlanTimeBucket.skipped
                    ? DailyPlanTaskStatus.skipped
                    : bucket == DailyPlanTimeBucket.missed
                        ? DailyPlanTaskStatus.missed
                        : (tasks[i].status == DailyPlanTaskStatus.rescheduled
                            ? DailyPlanTaskStatus.rescheduled
                            : DailyPlanTaskStatus.scheduled),
          ),
          bucket: bucket,
          scheduledMinutes: parsedMinutes[i],
        ),
      );
    }

    return DailyPlanScheduleSummary(
      views: views,
      activeNowIndex: chosenNowIdx,
      missedCount: missed,
      upcomingCount: upcoming,
      skippedCount: skipped,
      completedCount: completed,
    );
  }

  /// Suggests the next reasonable slot >= 30 minutes after [now] on the same day
  /// (capped at 10:00 PM; falls back to tomorrow morning slot if already late night).
  static String suggestNextSlot({
    DateTime? now,
    List<DailyPlanTask> existingTasks = const [],
  }) {
    final clock = now ?? DateTime.now();
    final nowMinutes = clock.hour * 60 + clock.minute;
    var candidate = ((nowMinutes + 45) ~/ 30) * 30;
    if (candidate > 22 * 60) {
      return '8:30 AM';
    }
    final occupied = existingTasks
        .where((t) => !t.isCompleted && t.status != DailyPlanTaskStatus.skipped)
        .map((t) => parseTimeToMinutes(t.timeString))
        .whereType<int>()
        .toSet();
    while (occupied.contains(candidate) && candidate <= 22 * 60) {
      candidate += 30;
    }
    if (candidate > 22 * 60) {
      return '8:30 AM';
    }
    return formatMinutesOfDay(candidate);
  }
}
