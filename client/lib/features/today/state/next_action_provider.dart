// ==============================================================================
// Nutrient Earth — Persistent Next Action store + provider
//
// Persists per-account dismissal/postponement/notification state in
// SharedPreferences under a SHA-256-hashed user key (never the raw user id),
// and derives the current action deterministically via [NextActionEngine]
// from the live Today + health-sync state. Notification dispatch reuses the
// existing CentralCommunicationEngine in-app channel, which enforces quiet
// hours, frequency caps, consent/channel preferences, and idempotency.
// ==============================================================================

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../../core/config/supabase_config.dart';
import '../../../core/domain/communication/communication_models.dart';
import '../../../core/domain/personal_state/user_consent.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/communication/central_communication_engine.dart';
import '../../../core/services/learn_repository.dart';
import '../../../core/services/lifecycle/installation_lifecycle_service.dart';
import '../../../core/services/personal_state/personal_data_foundation_service.dart';
import '../../health_sync/state/health_sync_state.dart';
import '../domain/next_action_engine.dart';
import '../domain/next_action_notification_scheduler.dart';
import 'today_state.dart';

class NextActionPreferences {
  final Set<String> dismissedFingerprints;
  final Map<String, DateTime> postponedUntil;
  final String? lastNotifiedFingerprint;

  const NextActionPreferences({
    this.dismissedFingerprints = const {},
    this.postponedUntil = const {},
    this.lastNotifiedFingerprint,
  });

  bool isSuppressed(String fingerprint, DateTime now) {
    if (dismissedFingerprints.contains(fingerprint)) return true;
    final until = postponedUntil[fingerprint];
    return until != null && until.isAfter(now);
  }
}

class NextActionStore {
  static const String _prefix = 'ne_next_action_v1_';

  Future<String> _keyFor(String userId) async {
    final digest = sha256.convert(utf8.encode(userId));
    return '$_prefix$digest';
  }

  Future<NextActionPreferences> load(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(await _keyFor(userId));
      if (raw == null || raw.isEmpty) return const NextActionPreferences();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final dismissed = (decoded['dismissed'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet();
      final postponed = <String, DateTime>{};
      final rawPostponed =
          decoded['postponed'] as Map<String, dynamic>? ?? const {};
      rawPostponed.forEach((key, value) {
        final parsed = DateTime.tryParse(value.toString());
        if (parsed != null) postponed[key] = parsed;
      });
      return NextActionPreferences(
        dismissedFingerprints: dismissed,
        postponedUntil: postponed,
        lastNotifiedFingerprint: decoded['lastNotified'] as String?,
      );
    } catch (_) {
      return const NextActionPreferences();
    }
  }

  Future<void> _save(String userId, NextActionPreferences value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      await _keyFor(userId),
      jsonEncode({
        'dismissed': value.dismissedFingerprints.toList(),
        'postponed': value.postponedUntil
            .map((key, dt) => MapEntry(key, dt.toIso8601String())),
        'lastNotified': value.lastNotifiedFingerprint,
      }),
    );
  }

  Future<NextActionPreferences> dismiss(
    String userId,
    String fingerprint,
  ) async {
    final current = await load(userId);
    final updated = NextActionPreferences(
      dismissedFingerprints: {...current.dismissedFingerprints, fingerprint},
      postponedUntil: current.postponedUntil,
      lastNotifiedFingerprint: current.lastNotifiedFingerprint,
    );
    await _save(userId, updated);
    return updated;
  }

  Future<NextActionPreferences> postpone(
    String userId,
    String fingerprint,
    DateTime until,
  ) async {
    final current = await load(userId);
    final updated = NextActionPreferences(
      dismissedFingerprints: current.dismissedFingerprints,
      postponedUntil: {...current.postponedUntil, fingerprint: until},
      lastNotifiedFingerprint: current.lastNotifiedFingerprint,
    );
    await _save(userId, updated);
    return updated;
  }

  Future<NextActionPreferences> setLastNotified(
    String userId,
    String fingerprint,
  ) async {
    final current = await load(userId);
    final updated = NextActionPreferences(
      dismissedFingerprints: current.dismissedFingerprints,
      postponedUntil: current.postponedUntil,
      lastNotifiedFingerprint: fingerprint,
    );
    await _save(userId, updated);
    return updated;
  }
}

final nextActionStoreProvider = Provider<NextActionStore>(
  (ref) => NextActionStore(),
);

/// Route opened when a local notification is tapped (set by the app shell
/// once the router exists; null-safe before that).
final nextActionTapRouteProvider = StateProvider<String?>((ref) => null);

final localNotificationGatewayProvider = Provider<LocalNotificationGateway>(
  (ref) => FlutterLocalNotificationGateway(),
);

final nextActionSchedulerProvider = Provider<NextActionNotificationScheduler>(
  (ref) => NextActionNotificationScheduler(
    ref.watch(localNotificationGatewayProvider),
  ),
);

class NextActionNotifier extends StateNotifier<NextAction?> {
  final Ref _ref;
  NextActionPreferences _prefs = const NextActionPreferences();
  bool _loaded = false;
  bool _notifyInFlight = false;

  bool _healthConsented = false;
  bool _schedulerInitialized = false;
  bool? _osPermissionGranted;

  NextActionNotifier(this._ref) : super(null) {
    _ref.listen<TodayState>(todayStateProvider, (_, __) => _recompute());
    _ref.listen<HealthSyncStateModel>(
      healthSyncStateProvider,
      (_, __) => _recompute(),
    );
    _ref.listen<User?>(
      currentUserProvider,
      (previous, next) {
        if (previous?.id != next?.id) {
          _loaded = false;
          _healthConsented = false;
          _load();
        }
      },
    );
    _load();
    _initializeScheduler();
  }

  String? get _userId => _ref.read(currentUserProvider)?.id;

  Future<void> _initializeScheduler() async {
    if (_schedulerInitialized) return;
    _schedulerInitialized = true;
    try {
      final gateway = _ref.read(localNotificationGatewayProvider);
      await gateway.initialize(
        onTap: (route) {
          if (route != null && route.startsWith('/')) {
            _ref.read(nextActionTapRouteProvider.notifier).state = route;
          }
        },
      );
      final launchRoute = await gateway.launchPayload();
      if (launchRoute != null && launchRoute.startsWith('/')) {
        _ref.read(nextActionTapRouteProvider.notifier).state = launchRoute;
      }
    } catch (_) {
      // Local notifications are best-effort; in-app surfaces remain primary.
    }
  }

  /// Requests OS notification permission. Call only from a user gesture
  /// (e.g. the Next Action card's Remind action), never automatically.
  Future<bool> requestNotificationPermission() async {
    if (_osPermissionGranted != null) return _osPermissionGranted!;
    try {
      _osPermissionGranted =
          await _ref.read(localNotificationGatewayProvider).requestPermission();
    } catch (_) {
      _osPermissionGranted = false;
    }
    return _osPermissionGranted ?? false;
  }

  Future<void> _load() async {
    final uid = _userId;
    if (uid != null && uid.isNotEmpty) {
      _prefs = await _ref.read(nextActionStoreProvider).load(uid);
      // Health-derived actions (stale sync) require explicit health-read
      // consent. The consent service fails closed (no record = no grant),
      // including offline; task/goal actions do not depend on it.
      try {
        _healthConsented = await SupabasePersonalDataFoundationService()
            .checkConsent(userId: uid, scope: ConsentScope.healthRead);
      } catch (_) {
        _healthConsented = false;
      }
    } else {
      _prefs = const NextActionPreferences();
      _healthConsented = false;
    }
    _loaded = true;
    _recompute();
  }

  void _recompute() {
    if (!_loaded) return;
    final uid = _userId;
    if (uid == null || uid.isEmpty) {
      state = null;
      return;
    }
    final today = _ref.read(todayStateProvider);
    // Health sync state is best-effort context: on platforms/tests where
    // the health platform is unavailable, treat sync as never connected
    // rather than failing the whole derivation.
    DateTime? lastSyncAt;
    var previouslyConnected = false;
    try {
      final health = _ref.read(healthSyncStateProvider);
      lastSyncAt = health.lastSyncedAt;
      previouslyConnected =
          health.lastSyncedAt != null || health.totalRecordsSynced > 0;
    } catch (_) {
      lastSyncAt = null;
      previouslyConnected = false;
    }
    final now = DateTime.now();
    final profile = today.userProfile;
    String? firstEvidenceTitle;
    try {
      final items = LearnRepository.getDailyArticlesSync(
        goals: profile?.primaryGoals ?? const [],
        conditions: profile?.knownConditions ?? const [],
        difficulties: profile?.difficulties ?? const [],
      );
      if (items.isNotEmpty) firstEvidenceTitle = items.first.title;
    } catch (_) {
      firstEvidenceTitle = null;
    }
    final action = NextActionEngine.derive(
      state: today,
      now: now,
      firstEvidenceTitle: firstEvidenceTitle,
      // Without health-read consent, health-sync context is invisible to
      // derivation (fail closed, matching the consent service).
      lastHealthSyncAt: _healthConsented ? lastSyncAt : null,
      healthPreviouslyConnected: _healthConsented && previouslyConnected,
      healthSyncStaleAfter: const Duration(hours: 48),
    );
    if (action == null ||
        _prefs.isSuppressed(action.fingerprintFor(now), now)) {
      state = null;
      return;
    }
    state = action;
  }

  Future<void> dismissCurrent() async {
    final uid = _userId;
    final action = state;
    if (uid == null || action == null) return;
    await _ref
        .read(nextActionSchedulerProvider)
        .cancelFor(action, DateTime.now());
    _prefs = await _ref
        .read(nextActionStoreProvider)
        .dismiss(uid, action.fingerprintFor(DateTime.now()));
    _recompute();
  }

  Future<void> postponeCurrent() async {
    final uid = _userId;
    final action = state;
    if (uid == null || action == null) return;
    final now = DateTime.now();
    await _ref.read(nextActionSchedulerProvider).cancelFor(action, now);
    _prefs = await _ref.read(nextActionStoreProvider).postpone(
          uid,
          action.fingerprintFor(now),
          NextActionEngine.postponedUntilTomorrowMorning(now),
        );
    _recompute();
  }

  /// Best-effort in-app notification for a *new* actionable fingerprint.
  /// The communication engine enforces quiet hours, frequency caps,
  /// channel/category preferences, and idempotency; failures are swallowed
  /// because the persistent in-app action bar remains the primary surface.
  Future<void> maybeNotifyCurrent() async {
    if (_notifyInFlight) return;
    final uid = _userId;
    final action = state;
    if (uid == null || action == null) return;
    if (action.urgency != NextActionUrgency.now &&
        action.urgency != NextActionUrgency.today) {
      return;
    }
    final fingerprint = action.fingerprintFor(DateTime.now());
    if (_prefs.lastNotifiedFingerprint == fingerprint) return;
    _notifyInFlight = true;
    try {
      final engine = DefaultCentralCommunicationEngine(
        supabase: SupabaseConfig.client,
        installationService: DefaultInstallationLifecycleService(
          supabase: SupabaseConfig.client,
        ),
      );
      final prefs = await engine.getPreferences(uid);
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final result = await engine.dispatchCommunication(
        userId: uid,
        channel: CommunicationChannel.inApp,
        category: CommunicationCategory.goalReminder,
        idempotencyKey: 'next_action_$fingerprint',
        title: action.title,
        body: action.whyNow,
        deepLink: '/today',
        timezoneOffsetMinutes: offsetMinutes,
      );
      // OS-level local notification (best-effort, permission-gated): only
      // when the user previously granted it — never prompt implicitly here.
      if (result.success && _osPermissionGranted == true) {
        await _ref.read(nextActionSchedulerProvider).schedule(
              action: action,
              prefs: prefs,
              timezoneOffsetMinutes: offsetMinutes,
              permissionGranted: true,
            );
      }
      _prefs =
          await _ref.read(nextActionStoreProvider).setLastNotified(uid, fingerprint);
    } catch (_) {
      // Best-effort only.
    } finally {
      _notifyInFlight = false;
    }
  }
}

final nextActionProvider =
    StateNotifierProvider<NextActionNotifier, NextAction?>(
  (ref) => NextActionNotifier(ref),
);
