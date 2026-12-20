// ==============================================================================
// Next Action engine + store — deterministic derivation and per-account
// persistence. All expectations are rule-based; no model/LLM involved.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/diurnal_service.dart';
import 'package:nutrient_earth_client/core/services/telemetry_service.dart';
import 'package:nutrient_earth_client/features/today/domain/next_action_engine.dart';
import 'package:nutrient_earth_client/features/today/state/next_action_provider.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

TelemetryData _telemetry() => TelemetryData(
      formattedTime: '10:00 AM',
      solarCondition: 'Morning',
      aqi: 42,
      aqiLabel: 'Good AQI',
      aqiColor: Colors.green,
      temperatureCelsius: 22,
      weatherCondition: 'Partly cloudy',
      streakDays: 0,
      streakLabel: 'Fresh start',
      observationTime: DateTime(2026, 12, 15, 10),
      isDefaultFallback: true,
      aqiUnavailable: true,
    );

UserProfileContext _profile({List<String> goals = const ['Energy & Vitality']}) =>
    UserProfileContext(
      userId: 'usr_next_action',
      displayName: 'Sam',
      age: 34,
      primaryGoals: goals,
    );

TodayState _state({
  UserProfileContext? profile,
  List<DailyPlanTask> tasks = const [],
  bool loading = false,
}) {
  return TodayState(
    diurnal: DiurnalService.getContext(currentTime: DateTime(2026, 12, 15, 10)),
    telemetry: _telemetry(),
    tasks: tasks,
    isTasksLoading: loading,
    userProfile: profile ?? _profile(),
  );
}

DailyPlanTask _task(String id, String title, String time) => DailyPlanTask(
      id: id,
      title: title,
      note: '',
      timeString: time,
    );

void main() {
  final now = DateTime(2026, 12, 15, 10, 0);

  group('NextActionEngine.derive', () {
    test('no goals -> completeProfile (essential first)', () {
      final action = NextActionEngine.derive(
        state: _state(profile: _profile(goals: const [])),
        now: now,
      );
      expect(action, isNotNull);
      expect(action!.kind, NextActionKind.completeProfile);
      expect(action.urgency, NextActionUrgency.today);
    });

    test('missed habit wins over everything else', () {
      final action = NextActionEngine.derive(
        state: _state(tasks: [
          _task('t1', 'Morning walk', '8:00 AM'),
          _task('t2', 'Evening stretch', '6:00 PM'),
        ]),
        now: now,
      );
      expect(action!.kind, NextActionKind.missedHabit);
      expect(action.urgency, NextActionUrgency.now);
      expect(action.title, 'Morning walk');
    });

    test('near-future habit is due-now; far habit is later', () {
      // Scheduler promotes a single within-lead (120m) task to NOW bucket.
      final soon = NextActionEngine.derive(
        state: _state(tasks: [_task('t1', 'Lunch protein', '11:30 AM')]),
        now: now,
      );
      expect(soon!.kind, NextActionKind.dueHabit);
      expect(soon.urgency, NextActionUrgency.now);

      final later = NextActionEngine.derive(
        state: _state(tasks: [_task('t1', 'Evening stretch', '6:00 PM')]),
        now: now,
      );
      expect(later!.kind, NextActionKind.upcomingHabit);
      expect(later.urgency, NextActionUrgency.later);
    });

    test('empty plan with goals -> generatePlan (never while loading)', () {
      final action = NextActionEngine.derive(state: _state(), now: now);
      expect(action!.kind, NextActionKind.generatePlan);

      final loading = NextActionEngine.derive(
        state: _state(loading: true),
        now: now,
      );
      expect(loading, isNull);
    });

    test('stale sync only when previously connected with real timestamp', () {
      final tasks = [_task('t1', 'Walk', '9:00 AM').copyWith(isCompleted: true)];
      final staleAt = now.subtract(const Duration(days: 3));
      final stale = NextActionEngine.derive(
        state: _state(tasks: tasks),
        now: now,
        lastHealthSyncAt: staleAt,
        healthPreviouslyConnected: true,
        healthSyncStaleAfter: const Duration(hours: 48),
      );
      expect(stale!.kind, NextActionKind.staleHealthSync);

      final neverConnected = NextActionEngine.derive(
        state: _state(tasks: tasks),
        now: now,
        lastHealthSyncAt: staleAt,
        healthPreviouslyConnected: false,
        healthSyncStaleAfter: const Duration(hours: 48),
      );
      expect(neverConnected, isNull);
    });

    test('all habits complete -> evidence read action', () {
      final action = NextActionEngine.derive(
        state: _state(tasks: [
          _task('t1', 'Walk', '9:00 AM').copyWith(isCompleted: true),
        ]),
        now: now,
        firstEvidenceTitle: 'Fibre and glucose control: trial evidence',
      );
      expect(action!.kind, NextActionKind.readEvidence);
      expect(action.title, contains('Fibre'));
    });

    test('fingerprint rolls over daily', () {
      final action = NextActionEngine.derive(
        state: _state(tasks: [_task('t1', 'Walk', '8:00 AM')]),
        now: now,
      )!;
      final today = action.fingerprintFor(now);
      final tomorrow = action.fingerprintFor(now.add(const Duration(days: 1)));
      expect(today, isNot(equals(tomorrow)));
      expect(today, contains('2026-12-15'));
    });
  });

  group('NextActionStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('dismissal is scoped per account (hashed key isolation)', () async {
      final store = NextActionStore();
      await store.dismiss('usr_alpha', 'fp1');
      final alpha = await store.load('usr_alpha');
      final beta = await store.load('usr_beta');
      expect(alpha.dismissedFingerprints, contains('fp1'));
      expect(beta.dismissedFingerprints, isEmpty);
      expect(alpha.isSuppressed('fp1', now), isTrue);
      expect(beta.isSuppressed('fp1', now), isFalse);
    });

    test('postponement suppresses until the deadline only', () async {
      final store = NextActionStore();
      await store.postpone('usr_alpha', 'fp2', now.add(const Duration(hours: 2)));
      final loaded = await store.load('usr_alpha');
      expect(loaded.isSuppressed('fp2', now), isTrue);
      expect(
        loaded.isSuppressed('fp2', now.add(const Duration(hours: 3))),
        isFalse,
      );
    });
  });
}
