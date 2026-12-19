// ==============================================================================
// Nutrient Earth — Authenticated Session, Persistence, Profile & Isolation Regressions
// Verifies fixes for:
// 1. SupabaseTaskRepository.evictTaskFromCache removes deleted task ID from offline cache.
// 2. currentProfileProvider reacts automatically when currentUserProvider switches accounts.
// 3. exploreStateProvider resets and reloads isolated state when currentUserProvider changes.
// 4. ProfileEditorModal invalidates currentProfileProvider so ProfileScreen reflects edits.
// 5. SessionCleanupService.signOut wipes feedback history & active conversation keys alongside
//    tasks, streak, and health memory without disturbing sibling accounts.
// 6. SupabaseWorkspaceRepository project & saved-item operations maintain user-scoped caches
//    cleanly when unauthenticated or offline.
// ==============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/domain/workspace/workspace_models.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/feedback_repository.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/profile_sync_service.dart';
import 'package:nutrient_earth_client/core/services/research_persistence_service.dart';
import 'package:nutrient_earth_client/core/services/session_cleanup_service.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/core/services/web_storage_cleanup.dart';
import 'package:nutrient_earth_client/core/services/workspace/workspace_repository.dart';
import 'package:nutrient_earth_client/features/chat/presentation/intelligence_workspace_screen.dart';
import 'package:nutrient_earth_client/features/explore/state/explore_state.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';
import 'package:nutrient_earth_client/features/profile/presentation/profile_screen.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';

class _TestAuthService implements AuthService {
  User? _user;
  Session? _session;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  void signInMock(String userId) {
    _user = User(
      id: userId,
      appMetadata: const {},
      userMetadata: const {'first_name': 'Member'},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: '$userId@example.com',
    );
    _session = Session(
      accessToken: 'jwt_$userId',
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
  bool get isAuthenticated => _user != null && _session != null;

  @override
  Stream<AuthState> get authStateChanges => _controller.stream;

  @override
  Future<void> signOut() async {
    _user = null;
    _session = null;
    _controller.add(const AuthState(AuthChangeEvent.signedOut, null));
  }

  void dispose() {
    _controller.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ScopedProfileRepository implements ProfileRepository {
  final _TestAuthService auth;
  final Map<String, UserProfileContext> store = {};

  _ScopedProfileRepository(this.auth);

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async {
    final targetId = explicitUserId ?? auth.currentUser?.id;
    if (targetId == null || targetId.trim().isEmpty) return null;
    return store[targetId];
  }

  @override
  UserProfileContext? getCachedProfileSync(String? userId) {
    if (userId == null) return null;
    return store[userId];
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

class _ScopedPersistenceService implements ResearchPersistenceService {
  final _TestAuthService auth;
  final Map<String, List<Map<String, dynamic>>> historyByUser;

  _ScopedPersistenceService(this.auth, this.historyByUser);

  @override
  Future<List<Map<String, dynamic>>> loadRecentConversations({
    int limit = 20,
    bool includeArchived = false,
  }) async {
    final uid = auth.currentUser?.id;
    if (uid == null) return const [];
    return List<Map<String, dynamic>>.from(
      (historyByUser[uid] ?? const []).take(limit),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UserProfileContext _sampleProfile(
  String userId, {
  required String name,
  required int age,
  String diet = 'Mediterranean',
}) {
  return UserProfileContext(
    userId: userId,
    displayName: name,
    age: age,
    biologicalSex: 'female',
    primaryGoals: const ['Metabolic Health'],
    activityLevel: 'Moderately active',
    dietaryPreference: diet,
    budgetConstraint: 'moderate',
    willingnessToChange: 'high',
    knownConditions: const [],
    activeSupplements: const [],
    allergies: const ['Peanuts'],
    heightCm: 168.0,
    weightKg: 62.0,
    eatingRoutine: 'I eat at regular times',
    sleepQuality: 'Good and consistent',
    knowledgeLevel: 'Comfortably informed',
    onboardingCompleted: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('SupabaseTaskRepository.evictTaskFromCache deletes only target task from user cache', () async {
    SharedPreferences.setMockInitialValues({
      'ne_daily_tasks_cache_usr_a': jsonEncode([
        {
          'id': 'task-1',
          'title': 'Drink water',
          'note': 'Morning',
          'scheduled_time': '08:00 AM',
          'is_completed': false,
          'is_up_next': true,
          'status': 'scheduled',
        },
        {
          'id': 'task-2',
          'title': 'Walk 15m',
          'note': 'After lunch',
          'scheduled_time': '01:00 PM',
          'is_completed': true,
          'is_up_next': false,
          'status': 'completed',
        },
      ]),
      'ne_daily_tasks_cache_usr_b': jsonEncode([
        {
          'id': 'task-1',
          'title': 'User B task',
          'note': 'Protected',
          'scheduled_time': '09:00 AM',
          'is_completed': false,
          'is_up_next': true,
          'status': 'scheduled',
        },
      ]),
    });

    const repo = SupabaseTaskRepository();
    await repo.evictTaskFromCache('usr_a', 'task-1');

    final prefs = await SharedPreferences.getInstance();
    final remainingA =
        jsonDecode(prefs.getString('ne_daily_tasks_cache_usr_a')!) as List<dynamic>;
    final remainingB =
        jsonDecode(prefs.getString('ne_daily_tasks_cache_usr_b')!) as List<dynamic>;

    expect(remainingA.map((e) => (e as Map)['id']), equals(['task-2']));
    expect(remainingB.map((e) => (e as Map)['id']), equals(['task-1']));
  });

  test('currentProfileProvider and exploreStateProvider react cleanly on user switch', () async {
    final auth = _TestAuthService();
    addTearDown(auth.dispose);
    final profileRepo = _ScopedProfileRepository(auth);
    profileRepo.store['usr_alice'] = _sampleProfile('usr_alice', name: 'Alice', age: 32);
    profileRepo.store['usr_bob'] = _sampleProfile('usr_bob', name: 'Bob', age: 44);

    final persistence = _ScopedPersistenceService(auth, {
      'usr_alice': [
        {'id': 'conv-a1', 'title': 'Alice magnesium note'}
      ],
      'usr_bob': [
        {'id': 'conv-b1', 'title': 'Bob potassium note'}
      ],
    });

    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        profileRepositoryProvider.overrideWithValue(profileRepo),
        researchPersistenceServiceProvider.overrideWithValue(persistence),
      ],
    );
    addTearDown(container.dispose);

    // Sign in Alice
    auth.signInMock('usr_alice');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final profileA = await container.read(currentProfileProvider.future);
    final exploreSub = container.listen(exploreStateProvider, (_, __) {});
    addTearDown(exploreSub.close);
    await container.read(exploreStateProvider.notifier).loadRecentHistory();

    expect(profileA?.displayName, 'Alice');
    expect(container.read(exploreStateProvider).recentHistory.first['id'], 'conv-a1');

    // Sign out & sign in Bob inside the same container
    await auth.signOut();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await container.read(currentProfileProvider.future), isNull);

    auth.signInMock('usr_bob');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final profileB = await container.read(currentProfileProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(profileB?.displayName, 'Bob');
    expect(container.read(exploreStateProvider).recentHistory.length, 1);
    expect(container.read(exploreStateProvider).recentHistory.first['id'], 'conv-b1');
  });

  testWidgets('ProfileEditorModal invalidates currentProfileProvider and refreshes ProfileScreen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final auth = _TestAuthService()..signInMock('usr_profile_edit');
    addTearDown(auth.dispose);
    final profileRepo = _ScopedProfileRepository(auth);
    profileRepo.store['usr_profile_edit'] =
        _sampleProfile('usr_profile_edit', name: 'Alice Initial', age: 32);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(profileRepo),
          taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
          streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
          feedbackRepositoryProvider.overrideWithValue(InMemoryFeedbackRepository()),
        ],
        child: const MaterialApp(
          home: ProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alice Initial'), findsOneWidget);
    expect(find.text('32 yrs'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile_edit_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('profile_edit_name_field')), 'Alice Updated');
    await tester.enterText(find.byKey(const Key('profile_edit_age_field')), '34');
    await tester.ensureVisible(find.byKey(const Key('profile_edit_save_btn')));
    await tester.tap(find.byKey(const Key('profile_edit_save_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Alice Updated'), findsOneWidget);
    expect(find.text('34 yrs'), findsOneWidget);
  });

  test('SessionCleanupService.signOut wipes feedback history and active conv keys safely', () async {
    SharedPreferences.setMockInitialValues({
      'ne_daily_tasks_cache_usr_clean': '[]',
      'ne_streak_cache_usr_clean': '{}',
      'ne_streak_idem_usr_clean': '["idem_1"]',
      'ne_streak_pending_usr_clean': '[{"id":"pending_1"}]',
      'ne_health_memory_usr_clean': '[]',
      'ne_feedback_history_usr_clean': '[]',
      'ne_active_conv_usr_clean': 'conv-123',
      'ne_msgs_usr_clean_conv1': '[{"text":"secret"}]',
      'ne_msgs_usr_clean_conv2': '[{"text":"secret2"}]',
      'ne_streak_idem_usr_other': '["idem_keep"]',
      'ne_streak_pending_usr_other': '[{"id":"pending_keep"}]',
      'ne_feedback_history_usr_other': '["keep"]',
      'ne_active_conv_usr_other': 'conv-keep',
      'ne_msgs_usr_other_conv1': '[{"text":"other-secret"}]',
    });

    final auth = _TestAuthService()..signInMock('usr_clean');
    addTearDown(auth.dispose);
    final profileRepo = _ScopedProfileRepository(auth);
    const storage = OnboardingStorageService();

    await SessionCleanupService.signOut(
      authService: auth,
      profileRepository: profileRepo,
      storageService: storage,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('ne_daily_tasks_cache_usr_clean'), isFalse);
    expect(prefs.containsKey('ne_streak_cache_usr_clean'), isFalse);
    expect(prefs.containsKey('ne_streak_idem_usr_clean'), isFalse);
    expect(prefs.containsKey('ne_streak_pending_usr_clean'), isFalse);
    expect(prefs.containsKey('ne_health_memory_usr_clean'), isFalse);
    expect(prefs.containsKey('ne_feedback_history_usr_clean'), isFalse);
    expect(prefs.containsKey('ne_active_conv_usr_clean'), isFalse);
    expect(prefs.containsKey('ne_msgs_usr_clean_conv1'), isFalse);
    expect(prefs.containsKey('ne_msgs_usr_clean_conv2'), isFalse);
    expect(prefs.getString('ne_streak_idem_usr_other'), '["idem_keep"]');
    expect(prefs.getString('ne_streak_pending_usr_other'), '[{"id":"pending_keep"}]');
    expect(prefs.getString('ne_feedback_history_usr_other'), '["keep"]');
    expect(prefs.getString('ne_active_conv_usr_other'), 'conv-keep');
    expect(prefs.getString('ne_msgs_usr_other_conv1'), '[{"text":"other-secret"}]');
  });

  test('SupabaseWorkspaceRepository isolates project & saved-item caches per user', () async {
    final repo = SupabaseWorkspaceRepository();
    final p1 = await repo.createProject(userId: 'usr_a', name: 'A Project');
    final s1 = WorkspaceSavedItem.create(
      userId: 'usr_a',
      title: 'A Paper',
      itemType: SavedItemType.researchPaper,
      contentSnippet: 'Snippet A',
      sourceReference: 'PMID: 1',
    );
    await repo.saveItem(s1);
    await repo.createProject(userId: 'usr_b', name: 'B Project');

    await repo.updateProject(projectId: p1.id, name: 'A Project Renamed');
    expect((await repo.getProjects(userId: 'usr_a')).single.name, 'A Project Renamed');

    await repo.deleteProject(p1.id);
    await repo.deleteSavedItem(s1.id);

    expect(await repo.getProjects(userId: 'usr_a'), isEmpty);
    expect(await repo.getSavedItems(userId: 'usr_a'), isEmpty);
    expect((await repo.getProjects(userId: 'usr_b')).single.name, 'B Project');
  });

  test('SupabaseTaskRepository.deleteTask preserves offline cache when remote deletion cannot run', () async {
    SharedPreferences.setMockInitialValues({
      'ne_daily_tasks_cache_usr_off': jsonEncode([
        {
          'id': 'task-1',
          'title': 'Hydrate',
          'note': 'AM',
          'scheduled_time': '08:00 AM',
          'is_completed': false,
          'is_up_next': true,
          'status': 'scheduled',
        },
        {
          'id': 'task-2',
          'title': 'Walk',
          'note': 'PM',
          'scheduled_time': '06:00 PM',
          'is_completed': false,
          'is_up_next': false,
          'status': 'scheduled',
        },
      ]),
    });

    const repo = SupabaseTaskRepository();
    final deleted = await repo.deleteTask('task-1', userId: 'usr_off');
    expect(deleted, isFalse);

    final prefs = await SharedPreferences.getInstance();
    final cached = jsonDecode(prefs.getString('ne_daily_tasks_cache_usr_off')!) as List<dynamic>;
    expect(cached.map((e) => (e as Map)['id']), equals(['task-1', 'task-2']));
  });

  test('ProfileSyncService preserves staged onboarding on failed remote write and clears on retry', () async {
    final prefs = await SharedPreferences.getInstance();
    final storage = OnboardingStorageService(prefs: prefs);
    const stagedState = OnboardingJourneyState(
      healthGoals: {'Metabolic Health'},
      dailyImpactsSkipped: true,
      dietaryPattern: 'vegan',
      firstName: 'Sam',
      age: 34,
      biologicalSex: 'female',
      heightCm: 172,
      strictlyNoRestrictions: true,
      eatingRoutine: 'regular',
      activityLevel: 'Moderately active',
      sleepQuality: 'good_consistent',
      knowledgeLevel: 'basics',
    );
    await storage.saveStagedOnboarding(stagedState);

    final notifier = OnboardingJourneyNotifier(stagedState);

    final verifiedUser = User(
      id: 'usr_sync_fail',
      appMetadata: const {},
      userMetadata: const {'first_name': 'Sam'},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'sam@example.com',
    );

    final failingRepo = SupabaseProfileRepository(
      prefs: prefs,
      remoteUpsertOverride: (_) async => throw Exception('503 DB unavailable'),
    );
    final failingSync = ProfileSyncService(
      storageService: storage,
      profileRepo: failingRepo,
      taskRepo: InMemoryTaskRepository(),
    );

    final firstAttempt = await failingSync.synchronizeStagedOnboarding(
      user: verifiedUser,
      notifier: notifier,
    );
    expect(firstAttempt, isFalse);
    expect(notifier.currentState.onboardingFinished, isFalse);
    expect(notifier.currentState.saveError, isNotNull);
    expect(failingRepo.getCachedProfileSync('usr_sync_fail'), isNull);
    expect(prefs.containsKey('ne_cached_profile_usr_sync_fail'), isFalse);
    expect(prefs.containsKey('ne_staged_onboarding_v1'), isTrue);
    expect((await storage.loadStagedOnboarding())?.healthGoals, contains('Metabolic Health'));

    // Retry when remote write succeeds
    Map<String, dynamic>? savedPayload;
    final recoveringRepo = SupabaseProfileRepository(
      prefs: prefs,
      remoteUpsertOverride: (payload) async {
        savedPayload = payload;
      },
    );
    final recoveringSync = ProfileSyncService(
      storageService: storage,
      profileRepo: recoveringRepo,
      taskRepo: InMemoryTaskRepository(),
    );

    final secondAttempt = await recoveringSync.synchronizeStagedOnboarding(
      user: verifiedUser,
      notifier: notifier,
    );
    expect(secondAttempt, isTrue);
    expect(savedPayload?['user_id'], 'usr_sync_fail');
    expect(recoveringRepo.getCachedProfileSync('usr_sync_fail')?.onboardingCompleted, isTrue);
    expect(prefs.containsKey('ne_cached_profile_usr_sync_fail'), isTrue);
    expect(prefs.containsKey('ne_staged_onboarding_v1'), isFalse);
  });

  test('buildSessionWebStorageCleanupKeys targets explicit Stitch session keys without leaking other users', () {
    final keys = buildSessionWebStorageCleanupKeys(userId: 'usr_alpha');
    expect(
      keys,
      containsAll([
        'nutrient_earth_selected_goals',
        'nutrient_earth_selected_difficulties',
        'nutrient_earth_daily_impacts',
        'nutrient_earth_diet_pattern',
        'nutrient_earth_allergens',
        'ne_daily_plan_tasks',
        'ne_avatar_created',
        'ne_avatar_skin_tone',
        'ne_avatar_created_usr_alpha',
        'ne_avatar_skin_tone_usr_alpha',
      ]),
    );
    expect(keys, isNot(contains('ne_avatar_created_usr_beta')));
    expect(keys, isNot(contains('config.json')));
  });

  testWidgets('/explore fails closed when unauthenticated and resolves IntelligenceWorkspaceScreen when authenticated', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final auth = _TestAuthService();
    addTearDown(auth.dispose);
    final profileRepo = _ScopedProfileRepository(auth);
    const storage = OnboardingStorageService();

    // Unauthenticated access redirects away from /explore -> /welcome
    final unauthRouter = createAppRouter(
      authService: auth,
      profileRepository: profileRepo,
      storageService: storage,
      initialLocation: '/explore',
    );
    addTearDown(unauthRouter.dispose);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('explore_unauth_scope'),
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
        child: MaterialApp.router(routerConfig: unauthRouter),
      ),
    );
    await tester.pumpAndSettle();
    expect(unauthRouter.routeInformationProvider.value.uri.path, equals('/onboarding/health-goals'));

    // Authenticated access renders IntelligenceWorkspaceScreen without GoRouter 404
    auth.signInMock('usr_explore_ok');
    profileRepo.store['usr_explore_ok'] =
        _sampleProfile('usr_explore_ok', name: 'Explorer', age: 30);

    final authRouter = createAppRouter(
      authService: auth,
      profileRepository: profileRepo,
      storageService: storage,
      initialLocation: '/explore',
    );
    addTearDown(authRouter.dispose);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('explore_auth_scope'),
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(profileRepo),
          taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
          streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
          workspaceRepositoryProvider.overrideWithValue(SupabaseWorkspaceRepository()),
        ],
        child: MaterialApp.router(routerConfig: authRouter),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(IntelligenceWorkspaceScreen), findsOneWidget);
    expect(find.text('Page Not Found'), findsNothing);
  });

  test('OnboardingJourneyState resolves custom dietary pattern instead of literal other and clears custom when switching to preset', () async {
    final prefs = await SharedPreferences.getInstance();
    final storage = OnboardingStorageService(prefs: prefs);
    final notifier = OnboardingJourneyNotifier();

    notifier.setHealthGoals({'Improve sleep quality and rhythm'});
    notifier.setDietaryPattern('other', custom: 'Mediterranean');
    notifier.setDailyImpactsSkipped(true);
    notifier.setPersonalDetails(name: 'Custom Dieter', age: 33, biologicalSex: 'female');
    notifier.setBodyMeasurements(heightCm: 175);
    notifier.setStrictlyNoRestrictions(true);
    notifier.setEatingRoutine('regular');
    notifier.setActivityLevel('Moderately active');
    notifier.setSleepQuality('good_consistent');
    notifier.setKnowledgeLevel('basics');
    expect(notifier.currentState.dietaryPattern, equals('other'));
    expect(notifier.currentState.customDietaryPattern, equals('Mediterranean'));
    expect(notifier.currentState.resolvedDietaryPreference, equals('Mediterranean'));
    await storage.saveStagedOnboarding(notifier.currentState);

    final verifiedUser = User(
      id: 'usr_new_custom_diet',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'newcustom@example.com',
    );
    Map<String, dynamic>? savedPayload;
    final repo = SupabaseProfileRepository(
      prefs: prefs,
      remoteFetchOverride: (_) async => null,
      remoteUpsertOverride: (payload) async {
        savedPayload = payload;
      },
    );
    final taskRepo = InMemoryTaskRepository();
    final syncService = ProfileSyncService(
      storageService: storage,
      profileRepo: repo,
      taskRepo: taskRepo,
    );

    final synced = await syncService.synchronizeStagedOnboarding(
      user: verifiedUser,
      notifier: notifier,
    );
    expect(synced, isTrue);
    expect(savedPayload?['dietary_preference'], equals('Mediterranean'));
    expect(savedPayload?['primary_goals'], equals(['Improve sleep quality and rhythm']));
    expect(prefs.containsKey('ne_staged_onboarding_v1'), isFalse);

    // Switching back to a preset clears custom text; hydrating a saved custom profile restores 'other' + custom
    notifier.hydrateFromProfile(_sampleProfile('usr_new_custom_diet', name: 'QA', age: 29, diet: 'Mediterranean'));
    expect(notifier.currentState.dietaryPattern, equals('other'));
    expect(notifier.currentState.customDietaryPattern, equals('Mediterranean'));
    notifier.setDietaryPattern('vegetarian');
    expect(notifier.currentState.resolvedDietaryPreference, equals('vegetarian'));
    expect(notifier.currentState.customDietaryPattern, isEmpty);
  });

  test('ProfileSyncService preserves existing completed profile and tasks during sign-in with staged onboarding', () async {
    final prefs = await SharedPreferences.getInstance();
    final storage = OnboardingStorageService(prefs: prefs);
    final auth = _TestAuthService();
    addTearDown(auth.dispose);
    auth.signInMock('usr_existing_alpha');

    final existingAlpha = _sampleProfile(
      'usr_existing_alpha',
      name: 'QA Alpha Preserved',
      age: 31,
      diet: 'pescatarian',
    );
    final profileRepo = _ScopedProfileRepository(auth);
    profileRepo.store['usr_existing_alpha'] = existingAlpha;
    final taskRepo = InMemoryTaskRepository({
      'usr_existing_alpha': [
        const DailyPlanTask(
          id: 'existing-task-1',
          title: 'Existing Alpha Habit',
          note: 'Keep intact',
          timeString: '9:00 AM',
        ),
      ],
    });

    // Simulate pre-auth staged onboarding collected on a second browser before signing into existing account
    const conflictingStaged = OnboardingJourneyState(
      healthGoals: {'Poor sleep or waking unrested'},
      dietaryPattern: 'vegetarian',
      firstName: 'Conflicting Beta',
      age: 42,
      biologicalSex: 'male',
      onboardingFinished: true,
    );
    await storage.saveStagedOnboarding(conflictingStaged);
    final notifier = OnboardingJourneyNotifier(conflictingStaged);

    final syncService = ProfileSyncService(
      storageService: storage,
      profileRepo: profileRepo,
      taskRepo: taskRepo,
    );
    final verifiedUser = User(
      id: 'usr_existing_alpha',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'alpha@example.com',
    );

    final synced = await syncService.synchronizeStagedOnboarding(
      user: verifiedUser,
      notifier: notifier,
    );
    expect(synced, isFalse);

    final afterSync = profileRepo.store['usr_existing_alpha']!;
    expect(afterSync.displayName, equals('QA Alpha Preserved'));
    expect(afterSync.age, equals(31));
    expect(afterSync.dietaryPreference, equals('pescatarian'));
    expect(afterSync.primaryGoals, equals(['Metabolic Health']));

    final tasksAfterSync = await taskRepo.getDailyTasks(userId: 'usr_existing_alpha');
    expect(tasksAfterSync.map((t) => t.title), equals(['Existing Alpha Habit']));

    // Notifier hydrated from authoritative server profile & stale staging wiped
    expect(notifier.currentState.firstName, equals('QA Alpha Preserved'));
    expect(notifier.currentState.dietaryPattern, equals('pescatarian'));
    expect(prefs.containsKey('ne_staged_onboarding_v1'), isFalse);
  });

  test('ProfileSyncService fails safe on transient remote profile lookup error without overwriting', () async {
    final prefs = await SharedPreferences.getInstance();
    final storage = OnboardingStorageService(prefs: prefs);
    const stagedState = OnboardingJourneyState(
      healthGoals: {'Metabolic Health'},
      firstName: 'Retry Safe',
      age: 35,
    );
    await storage.saveStagedOnboarding(stagedState);
    final notifier = OnboardingJourneyNotifier(stagedState);

    bool upsertCalled = false;
    final repo = SupabaseProfileRepository(
      prefs: prefs,
      remoteFetchOverride: (_) async => throw Exception('504 Gateway Timeout'),
      remoteUpsertOverride: (_) async {
        upsertCalled = true;
      },
    );
    final syncService = ProfileSyncService(
      storageService: storage,
      profileRepo: repo,
      taskRepo: InMemoryTaskRepository(),
    );
    final verifiedUser = User(
      id: 'usr_transient_err',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'retry@example.com',
    );

    final synced = await syncService.synchronizeStagedOnboarding(
      user: verifiedUser,
      notifier: notifier,
    );
    expect(synced, isFalse);
    expect(upsertCalled, isFalse);
    expect(prefs.containsKey('ne_staged_onboarding_v1'), isTrue);
    expect((await storage.loadStagedOnboarding())?.firstName, equals('Retry Safe'));
  });
}
