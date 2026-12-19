// ==============================================================================
// Nutrient Earth — OS local-notification scheduling for Next Actions
//
// Wraps flutter_local_notifications behind a small facade so scheduling
// decisions (quiet hours, dedup, cancellation, deep links) stay unit-testable
// without platform channels. Rules:
// - Only deterministic NextAction urgencies now/today may schedule; the
//   engine never produces medical alerts, and neither does this layer.
// - Quiet hours (from CommunicationPreferencesEntity) defer fire times to
//   the end of the quiet window instead of dropping or violating them.
// - One pending notification per fingerprint-day (stable id from the
//   fingerprint hash) — scheduling the same action again replaces, never
//   duplicates; dismiss/postpone/complete cancels it.
// - Payloads carry only the internal route (no PHI).
// ==============================================================================

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/domain/communication/communication_models.dart';
import 'next_action_engine.dart';

abstract class LocalNotificationGateway {
  Future<bool> initialize({required void Function(String? route) onTap});
  Future<bool?> requestPermission();
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  });
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String payload,
  });
  Future<void> cancel(int id);
  Future<String?> launchPayload();
}

/// Production gateway backed by flutter_local_notifications (Android/iOS/
/// macOS; on web the plugin exists but scheduling is unsupported by
/// browsers, which the facade handles via permission checks).
class FlutterLocalNotificationGateway implements LocalNotificationGateway {
  final FlutterLocalNotificationsPlugin _plugin;

  FlutterLocalNotificationGateway([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String _androidIcon = '@mipmap/ic_launcher';
  static const String _channelId = 'next_actions';
  static const String _channelName = 'Next actions';

  NotificationDetails get _details => const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'Your next best action from Nutrient Earth',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      );

  @override
  Future<bool> initialize({required void Function(String? route) onTap}) async {
    try {
      tzdata.initializeTimeZones();
    } catch (_) {
      // Already initialized (re-entrant calls) — harmless.
    }
    final result = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_androidIcon),
        iOS: DarwinInitializationSettings(
          // Permission is requested just-in-time from user interaction,
          // never during initialize.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) => onTap(response.payload),
    );
    return result ?? true;
  }

  @override
  Future<bool?> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      return android.requestNotificationsPermission();
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return ios.requestPermissions(alert: true, badge: true, sound: true);
    }
    return null;
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  }) async {
    // Inexact scheduling: no SCHEDULE_EXACT_ALARM permission is declared,
    // so exact alarms must never be requested.
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(when, tz.local),
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) async {
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: _details,
      payload: payload,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<String?> launchPayload() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.notificationResponse?.payload;
  }
}

class NextActionNotificationScheduler {
  final LocalNotificationGateway _gateway;
  final DateTime Function() _clock;
  final Set<int> _scheduledIds = <int>{};

  NextActionNotificationScheduler(
    this._gateway, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Stable 31-bit id derived from the action fingerprint (dedup key):
  /// rescheduling the same fingerprint-day replaces the pending notice.
  static int idForFingerprint(String fingerprint) {
    var hash = 0;
    for (final unit in fingerprint.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash;
  }

  static bool _isSchedulable(NextAction action) =>
      action.urgency == NextActionUrgency.now ||
      action.urgency == NextActionUrgency.today;

  /// Defer [when] out of quiet hours (local wall-clock in [offset]).
  static DateTime adjustedForQuietHours(
    DateTime when,
    CommunicationPreferencesEntity prefs, {
    required int timezoneOffsetMinutes,
  }) {
    var candidate = when;
    for (var attempt = 0; attempt < 3; attempt++) {
      // isInQuietHours evaluates the instant's UTC clock shifted by
      // [timezoneOffsetMinutes]; pass the instant itself (not a
      // UTC-rebased wall clock) so +offset lands on local wall time.
      if (!prefs.isInQuietHours(
        candidate,
        timezoneOffsetMinutes: timezoneOffsetMinutes,
      )) {
        return candidate;
      }
      final endParts = prefs.quietHoursEnd.split(':');
      final endHour = int.tryParse(endParts.first) ?? 7;
      final endMinute =
          endParts.length > 1 ? int.tryParse(endParts[1]) ?? 0 : 0;
      final localUtc =
          candidate.toUtc().add(Duration(minutes: timezoneOffsetMinutes));
      var nextLocalUtc = DateTime.utc(
        localUtc.year,
        localUtc.month,
        localUtc.day,
        endHour,
        endMinute,
      );
      if (!nextLocalUtc.isAfter(localUtc)) {
        nextLocalUtc = nextLocalUtc.add(const Duration(days: 1));
      }
      candidate = nextLocalUtc
          .subtract(Duration(minutes: timezoneOffsetMinutes))
          .toLocal();
    }
    return candidate;
  }

  /// Schedules (or replaces) the OS notification for [action].
  /// Returns true when a notification is pending afterwards.
  /// [when] defaults to immediate for now-urgent actions, next morning
  /// (08:00 local) for today-urgent ones.
  Future<bool> schedule({
    required NextAction action,
    required CommunicationPreferencesEntity prefs,
    required int timezoneOffsetMinutes,
    DateTime? when,
    bool permissionGranted = true,
  }) async {
    if (!_isSchedulable(action) || !permissionGranted) return false;
    if (!prefs.isChannelEnabled(CommunicationChannel.inApp) &&
        !prefs.channelPushEnabled) {
      // Local notifications follow the push channel preference.
      return false;
    }
    final now = _clock();
    final fireAtRaw = when ??
        (action.urgency == NextActionUrgency.now
            ? now
            : NextActionEngine.postponedUntilTomorrowMorning(now));
    final fireAt = adjustedForQuietHours(
      fireAtRaw,
      prefs,
      timezoneOffsetMinutes: timezoneOffsetMinutes,
    );
    final id = idForFingerprint(action.fingerprintFor(now));
    try {
      if (fireAt.isAfter(now.add(const Duration(minutes: 1)))) {
        await _gateway.zonedSchedule(
          id: id,
          title: action.title,
          body: action.whyNow,
          when: fireAt,
          payload: '/today',
        );
      } else {
        await _gateway.showNow(
          id: id,
          title: action.title,
          body: action.whyNow,
          payload: '/today',
        );
      }
      _scheduledIds.add(id);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelFor(NextAction action, DateTime now) async {
    final id = idForFingerprint(action.fingerprintFor(now));
    _scheduledIds.remove(id);
    try {
      await _gateway.cancel(id);
    } catch (_) {
      // Cancellation is best-effort; a stale notice self-expires with the
      // fingerprint roll-over.
    }
  }

  Future<void> cancelAll() async {
    for (final id in _scheduledIds.toList()) {
      try {
        await _gateway.cancel(id);
      } catch (_) {}
    }
    _scheduledIds.clear();
  }

  Set<int> get scheduledIds => Set.unmodifiable(_scheduledIds);
}
