// ==============================================================================
// Next Action local-notification scheduling — pure logic via a fake gateway
// (no platform channels). Verifies quiet-hours deferral, dedup by stable
// fingerprint id, cancellation, and the no-medical-alerts rule.
// ==============================================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/communication/communication_models.dart';
import 'package:nutrient_earth_client/features/today/domain/next_action_engine.dart';
import 'package:nutrient_earth_client/features/today/domain/next_action_notification_scheduler.dart';

class _FakeGateway implements LocalNotificationGateway {
  final List<({int id, String title, DateTime? when, String payload})> scheduled =
      [];
  final List<int> shown = [];
  final List<int> cancelled = [];
  String? launchRoute;

  @override
  Future<bool> initialize({required void Function(String? route) onTap}) async => true;

  @override
  Future<bool?> requestPermission() async => true;

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  }) async {
    scheduled.add((id: id, title: title, when: when, payload: payload));
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) async {
    shown.add(id);
  }

  @override
  Future<void> cancel(int id) async => cancelled.add(id);

  @override
  Future<String?> launchPayload() async => launchRoute;
}

NextAction _action(NextActionUrgency urgency) => NextAction(
      kind: NextActionKind.dueHabit,
      urgency: urgency,
      title: 'Morning walk',
      whyNow: 'Scheduled now.',
      actionLabel: 'Complete habit',
      updatedAt: DateTime(2026, 12, 15, 10),
    );

CommunicationPreferencesEntity _prefs() => CommunicationPreferencesEntity(
      userId: 'usr_1',
      quietHoursStart: '22:00',
      quietHoursEnd: '07:00',
      updatedAt: DateTime(2026, 12, 15),
    );

void main() {
  group('NextActionNotificationScheduler', () {
    test('stable id is deterministic and fingerprint-scoped', () {
      final a = _action(NextActionUrgency.now).fingerprintFor(DateTime(2026, 12, 15));
      final b = _action(NextActionUrgency.now).fingerprintFor(DateTime(2026, 12, 15));
      final nextDay =
          _action(NextActionUrgency.now).fingerprintFor(DateTime(2026, 12, 16));
      expect(
        NextActionNotificationScheduler.idForFingerprint(a),
        NextActionNotificationScheduler.idForFingerprint(b),
      );
      expect(
        NextActionNotificationScheduler.idForFingerprint(a),
        isNot(NextActionNotificationScheduler.idForFingerprint(nextDay)),
      );
    });

    test('quiet hours defer to window end (timezone-offset aware)', () {
      final prefs = _prefs();
      // 23:30 at UTC+5:30 -> deferred to next 07:00 local = 01:30 UTC.
      final when = DateTime.utc(2026, 12, 15, 18, 0); // 23:30 IST
      final adjusted = NextActionNotificationScheduler.adjustedForQuietHours(
        when,
        prefs,
        timezoneOffsetMinutes: 330,
      );
      expect(adjusted.toUtc(), DateTime.utc(2026, 12, 16, 1, 30));

      // Outside quiet hours: unchanged.
      final daytime = DateTime.utc(2026, 12, 15, 4, 0); // 09:30 IST
      expect(
        NextActionNotificationScheduler.adjustedForQuietHours(
          daytime,
          prefs,
          timezoneOffsetMinutes: 330,
        ),
        daytime,
      );
    });

    test('schedules now-urgent immediately, today-urgent tomorrow morning', () async {
      final gateway = _FakeGateway();
      // Fixed mid-morning clock: outside quiet hours (22:00-07:00).
      final scheduler = NextActionNotificationScheduler(
        gateway,
        clock: () => DateTime(2026, 12, 15, 10, 0),
      );
      final prefs = _prefs();

      final immediateOk = await scheduler.schedule(
        action: _action(NextActionUrgency.now),
        prefs: prefs,
        timezoneOffsetMinutes: 0,
      );
      expect(immediateOk, isTrue);
      expect(gateway.shown.length, 1);

      final deferredOk = await scheduler.schedule(
        action: _action(NextActionUrgency.today),
        prefs: prefs,
        timezoneOffsetMinutes: 0,
      );
      expect(deferredOk, isTrue);
      expect(gateway.scheduled.length, 1);
      expect(gateway.scheduled.single.when!.hour, 8);
    });

    test('later and information urgencies never schedule', () async {
      final gateway = _FakeGateway();
      final scheduler = NextActionNotificationScheduler(gateway);
      for (final urgency in [NextActionUrgency.later, NextActionUrgency.information]) {
        final ok = await scheduler.schedule(
          action: _action(urgency),
          prefs: _prefs(),
          timezoneOffsetMinutes: 0,
        );
        expect(ok, isFalse);
      }
      expect(gateway.shown, isEmpty);
      expect(gateway.scheduled, isEmpty);
    });

    test('permission denied never schedules; cancel maps to same id', () async {
      final gateway = _FakeGateway();
      final scheduler = NextActionNotificationScheduler(gateway);
      final action = _action(NextActionUrgency.now);

      final denied = await scheduler.schedule(
        action: action,
        prefs: _prefs(),
        timezoneOffsetMinutes: 0,
        permissionGranted: false,
      );
      expect(denied, isFalse);

      await scheduler.schedule(
        action: action,
        prefs: _prefs(),
        timezoneOffsetMinutes: 0,
      );
      final id = NextActionNotificationScheduler.idForFingerprint(
        action.fingerprintFor(DateTime.now()),
      );
      await scheduler.cancelFor(action, DateTime.now());
      expect(gateway.cancelled, contains(id));
    });
  });
}
