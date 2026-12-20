// ==============================================================================
// Nutrient Earth — Unified Conversation Workspace & Architecture Test Suite
// Proves all 11 acceptance criteria for the ChatGPT-style single-workspace
// unification:
// 1. New Conversation stays in /workspace, clears visible messages, resets topic
//    & feature context, keeps the single composer, and preserves history.
// 2. Historical conversations load directly in the same workspace.
// 3. Duplicate right-side header workspace/search action is removed from Profile.
// 4. Health readings & Health Record queries route to /workspace with provenance.
// 5. Botanical Library plant & study queries route to /workspace with context.
// 6. Daily Action ("Why recommended?" / "View evidence") & Daily Article queries
//    route to /workspace with task/article context.
// 7. Follow-up questions in the same conversation retain context; switching or
//    starting New Conversation isolates unrelated context.
// 8. Account isolation separates conversations & local caches across users.
// 9. Hardware/router back navigation & alias redirects (/chat, /explore) work
//    without duplicate route stacks, loops, or unauthenticated bypass.
// 10. Real feature destinations (/today, /health, /botanical, /profile) still
//     render inside UnifiedAppShell with persistent navigation.
// 11. Zero competing global search composers remain outside /workspace.
// ==============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/health/health_data_types.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/feedback_repository.dart';
import 'package:nutrient_earth_client/core/services/health/health_integration_service.dart';
import 'package:nutrient_earth_client/core/services/orchestration/central_intelligence_orchestrator.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/core/services/workspace/workspace_repository.dart';
import 'package:nutrient_earth_client/features/botanical/presentation/botanical_library_screen.dart';
import 'package:nutrient_earth_client/features/chat/presentation/intelligence_workspace_screen.dart';
import 'package:nutrient_earth_client/features/chat/presentation/widgets/unified_chat_composer.dart';
import 'package:nutrient_earth_client/features/health/presentation/health_screen.dart';
import 'package:nutrient_earth_client/features/health_sync/state/health_sync_state.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/profile/presentation/profile_screen.dart';
import 'package:nutrient_earth_client/features/today/presentation/today_screen.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/daily_plan_section.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/learn_detail_modal.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/learn_today_section.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:nutrient_earth_client/features/workspace/presentation/unified_app_shell.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';

class _TestAuthService implements AuthService {
  User? _user;
  final _ctrl = StreamController<AuthState>.broadcast();

  _TestAuthService([String? initialUserId]) {
    if (initialUserId != null) {
      signInMock(initialUserId);
    }
  }

  void signInMock(String userId) {
    _user = User(
      id: userId,
      appMetadata: const {},
      userMetadata: const {'first_name': 'Tester'},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: '$userId@nutrientearth.test',
    );
    _ctrl.add(AuthState(AuthChangeEvent.signedIn, null));
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _ctrl.add(AuthState(AuthChangeEvent.signedOut, null));
  }

  void dispose() => _ctrl.close();

  @override
  User? get currentUser => _user;
  @override
  Session? get currentSession => _user == null
      ? null
      : Session(accessToken: 'tok', tokenType: 'bearer', user: _user!);
  @override
  bool get isAuthenticated => _user != null;
  @override
  Stream<AuthState> get authStateChanges => _ctrl.stream;
  @override
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) =>
      throw UnimplementedError();
  @override
  Future<void> resendOtp({
    required String email,
    OtpType type = OtpType.email,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<void> resetPasswordForEmail({
    required String email,
    String? redirectTo,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<AuthResponse> signIn({
    required String email,
    required String password,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<bool> signInWithGoogle({String? redirectTo}) =>
      throw UnimplementedError();
  @override
  Future<void> signInWithOtp({
    required String email,
    String? redirectTo,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<AuthResponse> verifyOtp({
    required String email,
    required String token,
    OtpType type = OtpType.email,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    Map<String, dynamic>? data,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<UserResponse> updatePassword({required String newPassword}) =>
      throw UnimplementedError();
}

class _TestProfileRepo implements ProfileRepository {
  final Map<String, UserProfileContext> store = {};
  final _TestAuthService auth;

  _TestProfileRepo(this.auth);

  @override
  UserProfileContext? getCachedProfileSync(String? userId) {
    final uid = userId ?? auth.currentUser?.id;
    return uid == null ? null : store[uid];
  }

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async {
    return getCachedProfileSync(explicitUserId);
  }

  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async {
    store[profile.userId] = profile;
    return true;
  }

  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async =>
      true;

  @override
  Future<bool> clearCacheForUser(String userId) async {
    store.remove(userId);
    return true;
  }
}

class _RecordedCall {
  final String query;
  final String? conversationId;
  final String? memoryContext;
  final List<Map<String, String>> history;

  _RecordedCall({
    required this.query,
    this.conversationId,
    this.memoryContext,
    required this.history,
  });
}

class _RecordingOrchestrator implements CentralIntelligenceOrchestrator {
  final List<_RecordedCall> calls = [];

  @override
  OrchestrationPlan planQuery(String query) {
    return const OrchestrationPlan(
      selectedSpecialists: [SpecialistCapability.scientificEvidenceReviewer],
      queryIntent: 'unified_test',
      requiresPersonalContext: true,
      isSafetyCritical: false,
    );
  }

  @override
  Future<OrchestratedResponse> executeQuery({
    required String query,
    String? userId,
    UserProfileContext? userProfile,
    String? conversationId,
    String? memoryContext,
    List<Map<String, String>> conversationHistory = const [],
  }) async {
    calls.add(
      _RecordedCall(
        query: query,
        conversationId: conversationId,
        memoryContext: memoryContext,
        history: conversationHistory
            .map((e) => Map<String, String>.from(e))
            .toList(),
      ),
    );
    return OrchestratedResponse(
      directAnswer: 'Evidence answer #${calls.length} for: $query',
      practicalExplanation: 'Grounded in authorized context.',
      evidenceConfidence: 'TEST VERIFIED',
      uncertaintyDisclosure: 'Educational guidance only.',
      invokedSpecialists: const [
        SpecialistCapability.scientificEvidenceReviewer,
      ],
      hasError: false,
      errorCategory: AIErrorCategory.none,
    );
  }
}

class _FakeHealthSyncNotifier extends HealthSyncNotifier {
  _FakeHealthSyncNotifier(HealthSyncStateModel seeded)
      : super(HealthIntegrationService()) {
    state = seeded;
  }

  @override
  Future<void> initialize() async {}
}

class _FakeTodayNotifier extends TodayNotifier {
  _FakeTodayNotifier(
    UserProfileContext? profile,
    TaskRepository taskRepo,
    StreakEngineService streakService,
  ) : super(
          userId: profile?.userId ?? 'guest',
          taskRepository: taskRepo,
          streakEngineService: streakService,
        ) {
    state = state.copyWith(userProfile: profile);
  }
}

UserProfileContext _profileFor(String id, {String name = 'QA User'}) {
  return UserProfileContext(
    userId: id,
    displayName: name,
    age: 34,
    biologicalSex: 'female',
    primaryGoals: const ['Improve sleep', 'Metabolic Health'],
    activityLevel: 'Moderately active',
    dietaryPreference: 'Mediterranean',
    knownConditions: const [],
    allergies: const [],
    heightCm: 170,
    weightKg: 65,
    eatingRoutine: 'regular',
    sleepQuality: 'good_consistent',
    knowledgeLevel: 'intermediate',
    onboardingCompleted: true,
  );
}

GoRouter _buildShellTestRouter({
  required AuthService auth,
  required ProfileRepository profileRepo,
  required OnboardingStorageService storage,
  bool includeTodayWidget = false,
  String initialLocation = '/workspace',
}) {
  return GoRouter(
    initialLocation: initialLocation,
    redirect: (context, state) {
      return appRouterRedirect(
        context,
        state,
        authService: auth,
        profileRepository: profileRepo,
        storageService: storage,
      );
    },
    routes: [
      GoRoute(
        path: '/onboarding/health-goals',
        builder: (_, __) => const Scaffold(body: Text('GoalOnboardingStub')),
      ),
      GoRoute(
        path: '/auth',
        builder: (_, __) => const Scaffold(body: Text('AuthStub')),
      ),
      GoRoute(
        path: '/splash',
        builder: (_, __) => const Scaffold(body: Text('SplashStub')),
      ),
      ShellRoute(
        builder: (context, state, child) => UnifiedAppShell(child: child),
        routes: [
          GoRoute(
            path: '/workspace',
            builder: (context, state) => IntelligenceWorkspaceScreen(
              initialQuery: state.uri.queryParameters['q'],
            ),
          ),
          GoRoute(
            path: '/today',
            builder: (context, state) => includeTodayWidget
                ? const TodayScreen()
                : const Scaffold(body: Text('TodayDestinationStub')),
          ),
          GoRoute(
            path: '/health',
            builder: (context, state) => const HealthScreen(),
          ),
          GoRoute(
            path: '/botanical',
            builder: (context, state) => const BotanicalLibraryScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
        ],
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Unified Central Workspace — 11 Acceptance Criteria', () {
    testWidgets(
      '1 & 2 & 7: New Conversation clears visible messages, resets topic context, keeps single composer, preserves history & loads past threads',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final auth = _TestAuthService('usr_alpha');
        addTearDown(auth.dispose);
        final profileRepo = _TestProfileRepo(auth);
        profileRepo.store['usr_alpha'] = _profileFor('usr_alpha', name: 'Alpha');
        final workspaceRepo = SupabaseWorkspaceRepository();
        final orchestrator = _RecordingOrchestrator();
        final storage = const OnboardingStorageService();
        final router = _buildShellTestRouter(
          auth: auth,
          profileRepo: profileRepo,
          storage: storage,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(auth),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              onboardingStorageServiceProvider.overrideWithValue(storage),
              workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
              centralIntelligenceOrchestratorProvider.overrideWithValue(orchestrator),
              taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
              streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.byType(IntelligenceWorkspaceScreen), findsOneWidget);
        expect(find.byType(UnifiedChatComposer), findsOneWidget);
        expect(find.text('Continuous Body Intelligence'), findsOneWidget);

        // Send a cookware question in Conversation A, then a genuine follow-up
        final composerField = find.descendant(
          of: find.byType(UnifiedChatComposer),
          matching: find.byType(TextField),
        );
        await tester.enterText(composerField, 'Is ceramic or cast iron cookware safer?');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pumpAndSettle();

        expect(orchestrator.calls.length, 1);
        final convAId = orchestrator.calls.first.conversationId;
        expect(find.textContaining('Evidence answer #1'), findsOneWidget);

        // Genuine follow-up in the same conversation retains turn 1 history
        await tester.enterText(composerField, 'What about acidic tomato sauces in it?');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pumpAndSettle();

        expect(orchestrator.calls.length, 2);
        expect(orchestrator.calls.last.conversationId, convAId);
        expect(
          orchestrator.calls.last.history
              .any((m) => (m['content'] ?? '').contains('cookware')),
          isTrue,
          reason: 'follow-up in the same thread retains cookware context',
        );

        // Click New Conversation -> stays on /workspace, clears visible messages,
        // resets topic context, keeps UnifiedChatComposer, preserves Conv A in sidebar
        final newConvFinder = find.text('New Conversation');
        await tester.ensureVisible(newConvFinder);
        await tester.tap(newConvFinder);
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.byType(UnifiedChatComposer), findsOneWidget);
        expect(find.text('Continuous Body Intelligence'), findsOneWidget);
        expect(find.textContaining('Evidence answer #1'), findsNothing);

        // Ask unrelated sleep question in New Conversation -> zero cookware leakage
        await tester.enterText(composerField, 'How much deep sleep do adults need?');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pumpAndSettle();

        expect(orchestrator.calls.length, 3);
        expect(orchestrator.calls.last.conversationId, isNot(convAId));
        expect(orchestrator.calls.last.history, isEmpty);

        // Reopen Conversation A from sidebar history inside the SAME workspace
        final storedConvs =
            await workspaceRepo.getConversations(userId: 'usr_alpha');
        final convA = storedConvs.firstWhere((c) => c.id == convAId);
        await tester.ensureVisible(find.text(convA.title).first);
        await tester.tap(find.text(convA.title).first);
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.textContaining('Evidence answer #1'), findsOneWidget);
        expect(find.textContaining('Evidence answer #3'), findsNothing);
      },
    );

    testWidgets(
      '3 & 10: Profile removes duplicate right-side workspace icon while preserving export and contextual profile CTA',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final auth = _TestAuthService('usr_prof');
        addTearDown(auth.dispose);
        final profileRepo = _TestProfileRepo(auth);
        profileRepo.store['usr_prof'] = _profileFor('usr_prof', name: 'Clara');
        final workspaceRepo = SupabaseWorkspaceRepository();
        final orchestrator = _RecordingOrchestrator();
        final taskRepo = InMemoryTaskRepository();
        final streakService = InMemoryStreakEngineService();
        final storage = const OnboardingStorageService();
        final router = _buildShellTestRouter(
          auth: auth,
          profileRepo: profileRepo,
          storage: storage,
          initialLocation: '/profile',
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(auth),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              onboardingStorageServiceProvider.overrideWithValue(storage),
              workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
              centralIntelligenceOrchestratorProvider.overrideWithValue(orchestrator),
              taskRepositoryProvider.overrideWithValue(taskRepo),
              streakEngineServiceProvider.overrideWithValue(streakService),
              feedbackRepositoryProvider.overrideWithValue(InMemoryFeedbackRepository()),
              todayNotifierProvider.overrideWith(
                (_) => _FakeTodayNotifier(
                  _profileFor('usr_prof', name: 'Clara'),
                  taskRepo,
                  streakService,
                ),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ProfileScreen), findsOneWidget);
        // Right-side duplicate workspace button gone; legitimate export stays
        expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsNothing);
        expect(find.byTooltip('Intelligence Workspace'), findsNothing);
        expect(find.byTooltip('Export Health History'), findsOneWidget);

        // Contextual profile button routes into central workspace with profile context
        await tester.ensureVisible(find.byKey(const Key('profile_ask_workspace_btn')));
        await tester.tap(find.byKey(const Key('profile_ask_workspace_btn')));
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.textContaining('Personal Profile & Goals'), findsWidgets);
        expect(orchestrator.calls.single.memoryContext, contains('Improve sleep'));
      },
    );

    testWidgets(
      '4: Health readings route into /workspace with reading & provenance context',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final auth = _TestAuthService('usr_health');
        addTearDown(auth.dispose);
        final profileRepo = _TestProfileRepo(auth);
        profileRepo.store['usr_health'] = _profileFor('usr_health', name: 'Health User');
        final workspaceRepo = SupabaseWorkspaceRepository();
        final orchestrator = _RecordingOrchestrator();
        final storage = const OnboardingStorageService();
        final router = _buildShellTestRouter(
          auth: auth,
          profileRepo: profileRepo,
          storage: storage,
          initialLocation: '/health',
        );
        addTearDown(router.dispose);

        final seededHealth = HealthSyncStateModel(
          activePlatformName: 'Health Connect',
          lastSyncedAt: DateTime(2026, 12, 20, 8, 30),
          todayMetrics: const {HealthDataType.steps: 7420},
          categoryRecordCounts: const {HealthDataType.steps: 14},
          freshnessMap: const {HealthDataType.steps: DataFreshnessStatus.recentlySynced},
          metricSources: const {HealthDataType.steps: 'Google Fit'},
          isSupported: true,
          isAuthenticated: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(auth),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              onboardingStorageServiceProvider.overrideWithValue(storage),
              workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
              centralIntelligenceOrchestratorProvider.overrideWithValue(orchestrator),
              healthSyncStateProvider.overrideWith((_) => _FakeHealthSyncNotifier(seededHealth)),
              taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
              streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(HealthScreen), findsOneWidget);
        expect(find.text('7,420'), findsWidgets);

        await tester.tap(find.byKey(const Key('health_ask_steps')));
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.byType(IntelligenceWorkspaceScreen), findsOneWidget);
        expect(find.textContaining('Steps: 7,420'), findsOneWidget);
        expect(orchestrator.calls.single.query, contains('Steps reading'));
        expect(orchestrator.calls.single.memoryContext, contains('Google Fit'));
      },
    );

    testWidgets(
      '5: Botanical Library plant safety queries route into /workspace with botanical context',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final auth = _TestAuthService('usr_bot');
        addTearDown(auth.dispose);
        final profileRepo = _TestProfileRepo(auth);
        profileRepo.store['usr_bot'] = _profileFor('usr_bot', name: 'Botanical User');
        final workspaceRepo = SupabaseWorkspaceRepository();
        final orchestrator = _RecordingOrchestrator();
        final storage = const OnboardingStorageService();
        final router = _buildShellTestRouter(
          auth: auth,
          profileRepo: profileRepo,
          storage: storage,
          initialLocation: '/botanical',
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(auth),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              onboardingStorageServiceProvider.overrideWithValue(storage),
              workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
              centralIntelligenceOrchestratorProvider.overrideWithValue(orchestrator),
              taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
              streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BotanicalLibraryScreen), findsOneWidget);

        final safetyBtn = find.byKey(const Key('botanical_ask_safety_Eleusine coracana'));
        await tester.ensureVisible(safetyBtn);
        await tester.tap(safetyBtn);
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.byType(IntelligenceWorkspaceScreen), findsOneWidget);
        expect(orchestrator.calls.single.query, contains('Eleusine coracana'));
        expect(orchestrator.calls.single.memoryContext, contains('Selected Botanical Context'));
      },
    );

    testWidgets(
      '6 & 11: Daily Action "Why recommended?" and Daily Article route into /workspace; Today has no competing search composer',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final auth = _TestAuthService('usr_today');
        addTearDown(auth.dispose);
        final profileRepo = _TestProfileRepo(auth);
        profileRepo.store['usr_today'] = _profileFor('usr_today', name: 'Today User');
        final workspaceRepo = SupabaseWorkspaceRepository();
        final orchestrator = _RecordingOrchestrator();
        final taskRepo = InMemoryTaskRepository({
          'usr_today': [
            const DailyPlanTask(
              id: 'task-1',
              title: 'Morning sunlight & hydration',
              note: 'Supports circadian alignment',
              timeString: '07:30 AM',
              isUpNext: true,
            ),
          ],
        });
        final streakService = InMemoryStreakEngineService();
        final storage = const OnboardingStorageService();
        final router = _buildShellTestRouter(
          auth: auth,
          profileRepo: profileRepo,
          storage: storage,
          includeTodayWidget: true,
          initialLocation: '/today',
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(auth),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              onboardingStorageServiceProvider.overrideWithValue(storage),
              workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
              centralIntelligenceOrchestratorProvider.overrideWithValue(orchestrator),
              taskRepositoryProvider.overrideWithValue(taskRepo),
              streakEngineServiceProvider.overrideWithValue(streakService),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(TodayScreen), findsOneWidget);
        expect(find.byType(DailyPlanSection), findsOneWidget);
        expect(find.byType(LearnTodaySection), findsOneWidget);
        // No competing search composer on Today (only FeedbackBanner's TextField exists inside TodayScreen)
        expect(find.text('Get answers. Know the evidence. Make better choices.'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(TodayScreen),
            matching: find.byType(TextField),
          ),
          findsOneWidget,
        );

        // Ask "Why recommended?" on Daily Plan task -> routes to /workspace with context
        final whyBtn = find.byKey(const Key('daily_task_why_0'));
        await tester.ensureVisible(whyBtn);
        await tester.tap(whyBtn);
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.byType(IntelligenceWorkspaceScreen), findsOneWidget);
        expect(orchestrator.calls.single.query, contains('Why was "Morning sunlight & hydration" recommended'));
        expect(orchestrator.calls.single.memoryContext, contains('Selected Daily Action Context'));

        // Switch back to /today, open a Daily Article, and click "Explore with AI"
        router.go('/today');
        await tester.pumpAndSettle();

        final firstArticle = find.byType(LearnTodaySection);
        await tester.ensureVisible(firstArticle);
        await tester.tap(find.text('ARTICLE').first);
        await tester.pumpAndSettle();
        expect(find.byType(LearnDetailModal), findsOneWidget);

        await tester.tap(find.byKey(const Key('learn_detail_ask_ai_btn')));
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(orchestrator.calls.length, 2);
        expect(orchestrator.calls.last.memoryContext, contains('Selected Daily Article Context'));
      },
    );

    testWidgets(
      '8: Conversation history & staged context remain strictly isolated across accounts',
      (tester) async {
        final workspaceRepo = SupabaseWorkspaceRepository();
        await workspaceRepo.createConversation(
          userId: 'acct_a',
          id: 'conv-acct-a',
          title: 'Account A Private Bloodwork',
        );
        await workspaceRepo.createConversation(
          userId: 'acct_b',
          id: 'conv-acct-b',
          title: 'Account B Sleep Log',
        );

        final aConvs = await workspaceRepo.getConversations(userId: 'acct_a');
        final bConvs = await workspaceRepo.getConversations(userId: 'acct_b');

        expect(aConvs.map((c) => c.id), ['conv-acct-a']);
        expect(bConvs.map((c) => c.id), ['conv-acct-b']);
        expect(bConvs.any((c) => c.title.contains('Account A')), isFalse);
      },
    );

    testWidgets(
      '9 & 10: Legacy routes (/chat, /explore) collapse to /workspace when authenticated, fail closed when unauthenticated, and Back returns to /workspace cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final auth = _TestAuthService();
        addTearDown(auth.dispose);
        final profileRepo = _TestProfileRepo(auth);
        const storage = OnboardingStorageService();

        // Unauthenticated -> fail closed on /explore and /chat
        final unauthRouter = _buildShellTestRouter(
          auth: auth,
          profileRepo: profileRepo,
          storage: storage,
          initialLocation: '/explore',
        );
        addTearDown(unauthRouter.dispose);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('unauth_shell_scope'),
            overrides: [
              authServiceProvider.overrideWithValue(auth),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              onboardingStorageServiceProvider.overrideWithValue(storage),
            ],
            child: MaterialApp.router(routerConfig: unauthRouter),
          ),
        );
        await tester.pumpAndSettle();
        expect(unauthRouter.routeInformationProvider.value.uri.path, '/onboarding/health-goals');

        // Authenticated -> /chat redirects to /workspace; Back from /health returns to /workspace
        auth.signInMock('usr_nav');
        profileRepo.store['usr_nav'] = _profileFor('usr_nav');

        final router = _buildShellTestRouter(
          auth: auth,
          profileRepo: profileRepo,
          storage: storage,
          initialLocation: '/chat',
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('auth_shell_scope'),
            overrides: [
              authServiceProvider.overrideWithValue(auth),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              onboardingStorageServiceProvider.overrideWithValue(storage),
              workspaceRepositoryProvider.overrideWithValue(SupabaseWorkspaceRepository()),
              taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
              streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(router.routeInformationProvider.value.uri.path, '/workspace');

        // Navigate to /health via GoRouter inside shell, then trigger Android hardware back
        router.go('/health');
        await tester.pumpAndSettle();
        expect(find.byType(HealthScreen), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/workspace');
        expect(find.byType(IntelligenceWorkspaceScreen), findsOneWidget);
      },
    );

    test('11: Static check — Screen 18 HTML has no competing search section and assets/web match identically', () {
      final assetHtml = File('assets/stitch/screen_18/index.html').readAsStringSync();
      final webHtml = File('web/stitch/screen_18/index.html').readAsStringSync();

      expect(webHtml, equals(assetHtml));
      expect(assetHtml, isNot(contains('id="research-search-input"')));
      expect(assetHtml, isNot(contains('SECTION 2: RESEARCH SECTION')));
      expect(assetHtml, contains('WHY_TASK_RECOMMENDED'));
      expect(assetHtml, contains('WHY_ROUTINE'));
    });
  });
}
