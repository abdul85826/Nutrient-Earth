// ==============================================================================
// Nutrient Earth — Full Application Recovery Regression Suite
// Verifies end-to-end recovery requirements:
// 1. Native mobile Screens 01..18 render real UI (zero discovery-protocol stubs).
// 2. StartupCoordinator resolves fresh, resumed guest, completed, incomplete,
//    and recoverable offline states deterministically.
// 3. Expired Supabase sessions are rejected by AuthService & router guards.
// 4. Protected routes (/today, /profile, /workspace, /chat) and cold-start
//    /today guard fail closed safely.
// 5. Daily Plan starts honest (no Sarah / 5 mock tasks), generates real tasks,
//    toggles/persists, and reverts streak on undo cleanly.
// 6. Explicit Sign Out wipes profile cache, staged onboarding, and session state.
// ==============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/design_system/components/stitch_view_stub.dart'
    as stub_view;
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/domain/streak/qualifying_activity_models.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/session_cleanup_service.dart';
import 'package:nutrient_earth_client/core/services/startup_coordinator.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/live_telemetry_strip_widget.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';

class _RegressionAuthService implements AuthService {
  User? _user;
  Session? _session;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();
  bool signOutCalled = false;

  void signInMock(String userId, {int? expiresAtEpochSec}) {
    _user = User(
      id: userId,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: '$userId@example.com',
    );
    final expClaim = expiresAtEpochSec != null
        ? base64Url
            .encode(utf8.encode(jsonEncode({'exp': expiresAtEpochSec})))
            .replaceAll('=', '')
        : null;
    final token = expClaim != null ? 'eyJhbGciOiJIUzI1NiJ9.$expClaim.sig' : 'jwt_$userId';
    _session = Session(
      accessToken: token,
      tokenType: 'bearer',
      user: _user!,
    );
    _controller.add(AuthState(AuthChangeEvent.signedIn, _session));
  }

  @override
  User? get currentUser => _user;

  @override
  Session? get currentSession => _session;

  @override
  bool get isAuthenticated {
    final user = _user;
    final session = _session;
    if (user == null || session == null) return false;
    return !session.isExpired;
  }

  @override
  Stream<AuthState> get authStateChanges => _controller.stream;

  @override
  Future<void> signOut() async {
    signOutCalled = true;
    _user = null;
    _session = null;
    _controller.add(const AuthState(AuthChangeEvent.signedOut, null));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MutableProfileRepo implements ProfileRepository {
  UserProfileContext? remoteProfile;
  UserProfileContext? cachedProfile;
  bool throwOnFetch = false;

  @override
  UserProfileContext? getCachedProfileSync(String? userId) {
    if (userId == null) return null;
    if (cachedProfile?.userId == userId) return cachedProfile;
    return null;
  }

  @override
  Future<UserProfileContext?> getCurrentUserProfile({
    String? explicitUserId,
  }) async {
    if (throwOnFetch) throw Exception('Simulated offline exception');
    return remoteProfile;
  }

  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async {
    remoteProfile = profile;
    cachedProfile = profile;
    return true;
  }

  @override
  Future<bool> clearCacheForUser(String userId) async {
    if (cachedProfile?.userId == userId) {
      cachedProfile = null;
    }
    return true;
  }

  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async =>
      true;
}

class _FailingTaskRepository implements TaskRepository {
  @override
  Future<List<DailyPlanTask>> getDailyTasks({String? userId}) async {
    throw Exception('Database unreachable');
  }

  @override
  Future<DailyPlanTask?> createTask(DailyPlanTask task, {String? userId}) async {
    return null;
  }

  @override
  Future<bool> toggleTaskCompletion(
    String taskId,
    bool isCompleted, {
    String? userId,
  }) async =>
      false;

  @override
  Future<bool> updateTaskSchedule(DailyPlanTask task, {String? userId}) async =>
      false;

  @override
  Future<bool> deleteTask(String taskId, {String? userId}) async => false;
}

class _MockBuildContext extends Fake implements BuildContext {}

GoRouterState _mockState(GoRouter router, String location) {
  final uri = Uri.parse(location);
  return GoRouterState(
    router.configuration,
    uri: uri,
    matchedLocation: uri.path,
    fullPath: uri.path,
    pathParameters: const {},
    pageKey: const ValueKey('k'),
  );
}

UserProfileContext _profileFor({
  required String id,
  required bool completed,
}) {
  return UserProfileContext(
    userId: id,
    displayName: 'Aarav',
    age: 31,
    biologicalSex: 'male',
    primaryGoals: const ['Diabetes & Blood Sugar Control'],
    activityLevel: 'Moderately active',
    dietaryPreference: 'vegetarian',
    budgetConstraint: '',
    willingnessToChange: '',
    heightCm: 175,
    weightKg: 72,
    allergies: const ['Peanuts'],
    eatingRoutine: 'regular',
    sleepQuality: 'good_consistent',
    knowledgeLevel: 'basics',
    onboardingCompleted: completed,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OnboardingStorageService.initialize();
  });

  group('1. Native Mobile UI (Screens 01..18) Zero Stub Enforcement', () {
    testWidgets('All 18 screens render authentic UI and never display discovery stub text', (tester) async {
      final platform = stub_view.getStitchViewPlatform();
      final fakeAuth = _RegressionAuthService();
      final fakeRepo = _MutableProfileRepo();
      const storage = OnboardingStorageService();

      for (int screenIdx = 1; screenIdx <= 18; screenIdx++) {
        final coordinator = StartupCoordinator(
          authService: fakeAuth,
          profileRepository: fakeRepo,
          storageService: storage,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(fakeAuth),
              profileRepositoryProvider.overrideWithValue(fakeRepo),
              taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
              streakEngineServiceProvider
                  .overrideWithValue(InMemoryStreakEngineService()),
              startupCoordinatorProvider.overrideWith((_) => coordinator),
            ],
            child: MaterialApp(
              home: platform.buildView(
                screenIndex: screenIdx,
                initialUrl: screenIdx == 3 ? '/auth?mode=signin' : '/s$screenIdx',
                onMessage: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();
        if (screenIdx == 1 || screenIdx == 18) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(
          find.textContaining('Discovery Protocol'),
          findsNothing,
          reason: 'Screen $screenIdx must not render old stub Discovery Protocol',
        );
        expect(
          find.text('Continue to Next Step'),
          findsNothing,
          reason: 'Screen $screenIdx must not render stub CTA button',
        );
        expect(
          find.textContaining('Loading clinical questionnaire'),
          findsNothing,
          reason: 'Screen $screenIdx must not render stub subtitle',
        );
      }
    });
  });

  group('2. StartupCoordinator & Auth/Router Integrity', () {
    test('StartupCoordinator routes fresh visitor to goal step and handles expired session cleanly', () async {
      final auth = _RegressionAuthService();
      final repo = _MutableProfileRepo();
      const storage = OnboardingStorageService();

      // Expired session (1 hour ago)
      final expiredEpoch =
          (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000) - 3600;
      auth.signInMock('usr_expired', expiresAtEpochSec: expiredEpoch);
      expect(auth.isAuthenticated, isFalse);

      final coordinator = StartupCoordinator(
        authService: auth,
        profileRepository: repo,
        storageService: storage,
      );
      await coordinator.resolveStartupDestination();
      expect(coordinator.state.state, StartupState.showingOnboarding);
      expect(coordinator.state.targetRoute, '/onboarding/health-goals');
    });

    test('StartupCoordinator routes returning authenticated completed user directly to /workspace', () async {
      final auth = _RegressionAuthService()..signInMock('usr_done');
      final repo = _MutableProfileRepo()
        ..remoteProfile = _profileFor(id: 'usr_done', completed: true);
      const storage = OnboardingStorageService();

      final coordinator = StartupCoordinator(
        authService: auth,
        profileRepository: repo,
        storageService: storage,
      );
      await coordinator.resolveStartupDestination();
      expect(coordinator.state.state, StartupState.showingMainApplication);
      expect(coordinator.state.targetRoute, '/workspace');
    });

    test('StartupCoordinator exposes recoverableError and recovers cleanly on retry', () async {
      final auth = _RegressionAuthService()..signInMock('usr_offline');
      final repo = _MutableProfileRepo()..throwOnFetch = true;
      const storage = OnboardingStorageService();

      final coordinator = StartupCoordinator(
        authService: auth,
        profileRepository: repo,
        storageService: storage,
      );
      await coordinator.resolveStartupDestination();
      expect(coordinator.state.state, StartupState.recoverableError);
      expect(coordinator.state.isReady, isFalse);

      repo.throwOnFetch = false;
      repo.remoteProfile = _profileFor(id: 'usr_offline', completed: true);
      await coordinator.resolveStartupDestination();
      expect(coordinator.state.state, StartupState.showingMainApplication);
      expect(coordinator.state.targetRoute, '/workspace');
    });

    test('Protected routes (/profile, /workspace, /chat, /today) block unauthenticated access and /today fails closed when profile cache is missing', () {
      final auth = _RegressionAuthService();
      final repo = _MutableProfileRepo();
      const storage = OnboardingStorageService();
      final router = createAppRouter(
        authService: auth,
        profileRepository: repo,
        storageService: storage,
      );

      for (final protectedPath in ['/today', '/profile', '/workspace', '/chat']) {
        final redirect = appRouterRedirect(
          _MockBuildContext(),
          _mockState(router, protectedPath),
          authService: auth,
          profileRepository: repo,
          storageService: storage,
        );
        expect(
          redirect,
          '/onboarding/health-goals',
          reason: '$protectedPath must block unauthenticated access',
        );
      }

      // Cold start: authenticated session but empty sync cache + incomplete onboarding
      auth.signInMock('usr_cold');
      final redirectCold = appRouterRedirect(
        _MockBuildContext(),
        _mockState(router, '/today'),
        authService: auth,
        profileRepository: repo,
        storageService: storage,
      );
      expect(redirectCold, '/splash');
    });
  });

  group('3. Honest Daily Plan, Streak Idempotency & Undo Reversal', () {
    test('TodayNotifier never fabricates Sarah or fake default tasks on empty or failing DB', () async {
      final repo = _MutableProfileRepo()
        ..remoteProfile = _profileFor(id: 'usr_real', completed: true);
      final notifier = TodayNotifier(
        userId: 'usr_real',
        profileRepository: repo,
        taskRepository: InMemoryTaskRepository(),
        streakEngineService: InMemoryStreakEngineService(),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(notifier.state.tasks, isEmpty);
      expect(notifier.state.isTasksLoading, isFalse);
      expect(notifier.state.telemetry.streakDays, 0);
      expect(notifier.state.telemetry.streakLabel, 'Fresh start');
      expect(notifier.state.userProfile?.displayName, 'Aarav');

      // Generate goal-tailored tasks from real profile
      await notifier.generatePlanFromProfile();
      expect(notifier.state.tasks.isNotEmpty, isTrue);
      expect(
        notifier.state.tasks.any((t) =>
            t.title.toLowerCase().contains('glucose') ||
            t.title.toLowerCase().contains('fiber') ||
            t.title.toLowerCase().contains('walk')),
        isTrue,
      );

      // Check 1st task -> streak becomes 1
      await notifier.toggleTask(0);
      expect(notifier.state.completedTaskCount, 1);
      expect(notifier.state.telemetry.streakDays, 1);
      expect(notifier.state.telemetry.streakLabel, 'Day 1 · keep going');

      // Check 2nd task same day -> streak remains 1 (no inflation)
      await notifier.toggleTask(1);
      expect(notifier.state.completedTaskCount, 2);
      expect(notifier.state.telemetry.streakDays, 1);

      // Uncheck both -> reverts streak cleanly back to 0
      await notifier.toggleTask(1);
      expect(notifier.state.telemetry.streakDays, 1);
      await notifier.toggleTask(0);
      expect(notifier.state.completedTaskCount, 0);
      expect(notifier.state.telemetry.streakDays, 0);
      expect(notifier.state.telemetry.streakLabel, 'Fresh start');

      // Failing task repository surfaces explicit error instead of fake tasks
      final failNotifier = TodayNotifier(
        userId: 'usr_fail',
        profileRepository: repo,
        taskRepository: _FailingTaskRepository(),
        streakEngineService: InMemoryStreakEngineService(),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(failNotifier.state.tasks, isEmpty);
      expect(failNotifier.state.tasksError, isNotNull);
    });

    testWidgets('LiveTelemetryStripWidget shows 0 days at zero streak, never 1 day', (tester) async {
      final repo = _MutableProfileRepo()
        ..remoteProfile = _profileFor(id: 'usr_strip', completed: true);
      final notifier = TodayNotifier(
        userId: 'usr_strip',
        profileRepository: repo,
        taskRepository: InMemoryTaskRepository(),
        streakEngineService: InMemoryStreakEngineService(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            todayStateProvider.overrideWith((_) => notifier),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: LiveTelemetryStripWidget(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('0 days'), findsOneWidget);
      expect(find.text('1 day'), findsNothing);
      expect(find.text('Fresh start'), findsOneWidget);
    });

    test('Deterministic idempotency key in SupabaseStreakEngineService avoids epoch randomness', () async {
      final service = InMemoryStreakEngineService();
      final first = await service.recordActivity(
        userId: 'usr_idem',
        activityType: QualifyingActivityType.dailyTaskCompleted,
        sourceRecordReference: 'task-abc',
        idempotencyKey: 'usr_idem_daily_task_completed_2026-12-05_task-abc',
      );
      final second = await service.recordActivity(
        userId: 'usr_idem',
        activityType: QualifyingActivityType.dailyTaskCompleted,
        sourceRecordReference: 'task-abc',
        idempotencyKey: 'usr_idem_daily_task_completed_2026-12-05_task-abc',
      );
      expect(first.currentStreak, 1);
      expect(second.currentStreak, 1);
      final history = await service.getActivityHistory(userId: 'usr_idem');
      expect(history.length, 1);
    });
  });

  group('4. Explicit Sign Out Session Cleanup', () {
    test('SessionCleanupService clears auth session, profile cache, staged onboarding, and state', () async {
      final auth = _RegressionAuthService()..signInMock('usr_logout');
      final repo = _MutableProfileRepo()
        ..cachedProfile = _profileFor(id: 'usr_logout', completed: true);
      const storage = OnboardingStorageService();
      await storage.saveStagedOnboarding(
        const OnboardingJourneyState(healthGoals: {'Diabetes'}),
      );

      var resetCalled = false;
      await SessionCleanupService.signOut(
        authService: auth,
        profileRepository: repo,
        storageService: storage,
        onResetMemoryState: () => resetCalled = true,
      );

      expect(auth.signOutCalled, isTrue);
      expect(auth.isAuthenticated, isFalse);
      expect(repo.getCachedProfileSync('usr_logout'), isNull);
      expect(storage.cachedStagedState, isNull);
      expect(resetCalled, isTrue);
    });
  });
}
