import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/personal_state/user_consent.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/domain/research/daily_research_models.dart';
import 'package:nutrient_earth_client/core/domain/workspace/workspace_models.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/feedback_repository.dart';
import 'package:nutrient_earth_client/core/services/health/health_integration_service.dart';
import 'package:nutrient_earth_client/core/services/health/unsupported_platform_adapter.dart';
import 'package:nutrient_earth_client/core/services/learn_repository.dart';
import 'package:nutrient_earth_client/core/services/memory/personal_health_memory_service.dart';
import 'package:nutrient_earth_client/core/services/personal_state/personal_data_foundation_service.dart';
import 'package:nutrient_earth_client/core/services/personal_state/personal_state_engine.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/research/daily_research_service.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/core/services/workspace/workspace_repository.dart';
import 'package:nutrient_earth_client/features/chat/presentation/widgets/intelligence_workspace_sidebar.dart';
import 'package:nutrient_earth_client/features/health_sync/state/health_sync_state.dart';
import 'package:nutrient_earth_client/features/profile/presentation/profile_screen.dart';
import 'package:nutrient_earth_client/features/profile/presentation/widgets/feedback_review_modal.dart';
import 'package:nutrient_earth_client/features/today/domain/daily_plan_scheduler.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/daily_plan_section.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/daily_research_feed_widget.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/learn_detail_modal.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestAuthService implements AuthService {
  final User? _user;
  _TestAuthService(this._user);

  @override
  User? get currentUser => _user;
  @override
  Session? get currentSession => null;
  @override
  bool get isAuthenticated => _user != null;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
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
  Future<void> signOut() async {}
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
  @override
  Future<AuthResponse> verifyOtp({
    required String email,
    required String token,
    OtpType type = OtpType.email,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
}

class _InMemoryProfileRepo implements ProfileRepository {
  UserProfileContext? stored;
  _InMemoryProfileRepo(this.stored);

  @override
  Future<bool> clearCacheForUser(String userId) async {
    if (stored?.userId == userId) stored = null;
    return true;
  }

  @override
  UserProfileContext? getCachedProfileSync(String? userId) {
    if (userId == null || stored?.userId != userId) return null;
    return stored;
  }

  @override
  Future<UserProfileContext?> getCurrentUserProfile({
    String? explicitUserId,
  }) async {
    if (explicitUserId != null && stored?.userId != explicitUserId) return null;
    return stored;
  }

  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async {
    stored = profile;
    return true;
  }

  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async {
    if (stored != null) {
      stored = stored!.copyWith(
        hasAvatar: true,
        skinTone: skinTone,
        avatarConfig: avatarConfig,
      );
    }
    return true;
  }
}

User _makeUser(String id, String email) => User(
      id: id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      email: email,
      createdAt: '2026-01-01T00:00:00.000Z',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('P1: Personal Health Intelligence Dashboard (/profile)', () {
    testWidgets('Signed-out user sees fail-closed sign-in prompt', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(_TestAuthService(null)),
            profileRepositoryProvider.overrideWithValue(_InMemoryProfileRepo(null)),
            taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
            streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Personal Health Dashboard'), findsOneWidget);
      expect(find.text('Sign in required to view your profile'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets(
      'Dashboard avoids /today duplication, computes honest BMI, persists edits & fail-closed consents',
      (tester) async {
        const uid = 'user-profile-1';
        final profile = UserProfileContext(
          userId: uid,
          displayName: 'Maya',
          age: 29,
          biologicalSex: 'female',
          heightCm: 170,
          weightKg: 65,
          primaryGoals: const ['Metabolic Health', 'Restorative Sleep'],
          dietaryPreference: 'Mediterranean balanced',
          activityLevel: 'Moderately active',
          onboardingCompleted: true,
        );
        final profileRepo = _InMemoryProfileRepo(profile);
        final foundation = SupabasePersonalDataFoundationService();
        final feedbackRepo = InMemoryFeedbackRepository();
        await feedbackRepo.submitFeedback(
          userId: uid,
          feedbackText: 'Please add ferritin absorption timing study.',
          category: 'topic_request',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(
                _TestAuthService(_makeUser(uid, 'maya@example.com')),
              ),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
              streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
              personalDataFoundationProvider.overrideWithValue(foundation),
              feedbackRepositoryProvider.overrideWithValue(feedbackRepo),
              healthIntegrationServiceProvider.overrideWithValue(
                HealthIntegrationService(
                  adapter: const UnsupportedPlatformAdapter(reason: 'TestHost'),
                ),
              ),
              personalHealthMemoryServiceProvider.overrideWithValue(
                SupabasePersonalHealthMemoryService(),
              ),
            ],
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(find.text('Personal Health Dashboard'), findsOneWidget);
        expect(find.text('Maya'), findsOneWidget);
        expect(find.text('22.5'), findsOneWidget); // 65 / (1.7^2) = 22.49 -> 22.5
        expect(find.text('My Feedback (1)'), findsOneWidget);

        // Must NOT duplicate /today hero sections
        expect(find.text('Your daily plan'), findsNothing);
        expect(find.text('Get answers. Know the evidence. Make better choices.'), findsNothing);
        expect(find.text('Good AQI'), findsNothing);

        // All ConsentScopes start strictly false (fail-closed)
        for (final scope in ConsentScope.values) {
          final tile = tester.widget<SwitchListTile>(
            find.byKey(Key('consent_switch_${scope.value}')),
          );
          expect(tile.value, isFalse);
        }

        // Granting one consent updates PersonalDataFoundationService cleanly
        final memTileFinder = find.byKey(
          Key('consent_switch_${ConsentScope.memoryStorage.value}'),
        );
        await tester.ensureVisible(memTileFinder);
        await tester.tap(memTileFinder);
        await tester.pumpAndSettle();
        expect(
          await foundation.checkConsent(userId: uid, scope: ConsentScope.memoryStorage),
          isTrue,
        );

        // Profile editor modal saves edited weight & updates persisted profile
        final editBtn = find.byKey(const Key('profile_edit_btn'));
        await tester.ensureVisible(editBtn);
        await tester.tap(editBtn);
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const Key('profile_edit_weight_field')), '68');
        await tester.ensureVisible(find.byKey(const Key('profile_edit_save_btn')));
        await tester.tap(find.byKey(const Key('profile_edit_save_btn')));
        await tester.pumpAndSettle();

        expect(profileRepo.stored?.weightKg, 68.0);
      },
    );
  });

  group('P1/P2: Feedback Persistence & Account Isolation', () {
    test('InMemoryFeedbackRepository enforces user scoping and rejects empty text', () async {
      final repo = InMemoryFeedbackRepository();
      await repo.submitFeedback(userId: 'user-a', feedbackText: 'Great glycemic guide');
      await repo.submitFeedback(
        userId: 'user-b',
        feedbackText: 'Add zinc study',
        rating: -1,
        category: 'topic_request',
      );

      final aList = await repo.getFeedbackHistory(userId: 'user-a');
      final bList = await repo.getFeedbackHistory(userId: 'user-b');
      expect(aList.length, 1);
      expect(aList.first.feedbackText, 'Great glycemic guide');
      expect(bList.length, 1);
      expect(bList.first.feedbackText, 'Add zinc study');

      expect(
        () => repo.submitFeedback(userId: 'user-a', feedbackText: '   '),
        throwsArgumentError,
      );
    });

    test('TodayNotifier.submitFeedback reports honest failure when unauthenticated', () async {
      final notifier = TodayNotifier(
        userId: null,
        profileRepository: _InMemoryProfileRepo(null),
        taskRepository: InMemoryTaskRepository(),
        streakEngineService: InMemoryStreakEngineService(),
        feedbackRepository: InMemoryFeedbackRepository(),
      );

      final saved = await notifier.submitFeedback('Please add morning hydration tips');
      expect(saved, isFalse);
      expect(notifier.state.feedbackSubmitted, isFalse);
      expect(notifier.state.feedbackError, isNotNull);
    });

    testWidgets('FeedbackReviewModal displays saved records and submits new requests', (tester) async {
      final repo = InMemoryFeedbackRepository();
      await repo.submitFeedback(
        userId: 'u-feed',
        feedbackText: 'Evening walk improved glucose',
        category: 'daily_plan',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [feedbackRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Scaffold(body: FeedbackReviewModal(userId: 'u-feed')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Evening walk improved glucose'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('feedback_modal_input')),
        'Include post-dinner timing citations',
      );
      await tester.tap(find.byKey(const Key('feedback_modal_submit_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Include post-dinner timing citations'), findsOneWidget);
      final saved = await repo.getFeedbackHistory(userId: 'u-feed');
      expect(saved.length, 2);
    });
  });

  group('P2: Time-Aware Daily Plan Scheduler & UI Controls', () {
    test('DailyPlanScheduler enforces single NOW highlight, detects missed tasks & reschedules', () {
      final clock = DateTime(2026, 12, 6, 14, 0); // 2:00 PM
      final tasks = [
        const DailyPlanTask(
          id: 't1',
          title: 'Morning water',
          note: 'Upon waking',
          timeString: '8:00 AM',
          isUpNext: true, // stale flag should be cleared because overdue (-6h)
        ),
        const DailyPlanTask(
          id: 't2',
          title: 'Post-lunch walk',
          note: '10 minutes',
          timeString: '1:30 PM',
          isUpNext: true,
        ),
        const DailyPlanTask(
          id: 't3',
          title: 'Magnesium greens dinner',
          note: 'Evening balance',
          timeString: '7:00 PM',
          isUpNext: true, // multiple true flags collapsed to single NOW
        ),
      ];

      final summary = DailyPlanScheduler.evaluate(tasks, now: clock);
      expect(summary.missedCount, 1);
      expect(summary.activeNowIndex, 1);
      expect(summary.views[0].bucket, DailyPlanTimeBucket.missed);
      expect(summary.views[1].bucket, DailyPlanTimeBucket.now);
      expect(summary.views[2].bucket, DailyPlanTimeBucket.upcoming);
      expect(
        summary.views.where((v) => v.task.isUpNext).length,
        1,
      );
    });

    test('TodayNotifier skipTask and rescheduleTask persist and update schedule invariants', () async {
      final fixedNow = DateTime(2026, 12, 6, 14, 0); // 2:00 PM
      final taskRepo = InMemoryTaskRepository({
        'u-plan': [
          const DailyPlanTask(
            id: 't1',
            title: 'Morning hydration',
            note: 'Base hydration',
            timeString: '8:00 AM',
          ),
          const DailyPlanTask(
            id: 't2',
            title: 'Midday protein meal',
            note: 'Steady energy',
            timeString: '1:30 PM',
          ),
        ],
      });

      final notifier = TodayNotifier(
        userId: 'u-plan',
        profileRepository: _InMemoryProfileRepo(null),
        taskRepository: taskRepo,
        streakEngineService: InMemoryStreakEngineService(),
        feedbackRepository: InMemoryFeedbackRepository(),
        clock: () => fixedNow,
      );

      await notifier.loadDailyTasks();
      expect(notifier.state.tasks[0].isMissed, isTrue);
      expect(notifier.state.tasks[1].isUpNext, isTrue);

      await notifier.rescheduleTask(0, newTimeString: '4:30 PM');
      expect(notifier.state.tasks[0].timeString, '4:30 PM');
      expect(notifier.state.tasks[0].isRescheduled, isTrue);

      await notifier.skipTask(1);
      expect(notifier.state.tasks[1].isSkipped, isTrue);
      expect(notifier.state.tasks[1].isUpNext, isFalse);

      final persisted = await taskRepo.getDailyTasks(userId: 'u-plan');
      expect(persisted[0].timeString, '4:30 PM');
      expect(persisted[0].isRescheduled, isTrue);
      expect(persisted[1].isSkipped, isTrue);
    });

    testWidgets('DailyPlanSection switches Full Day vs Now & Next and surfaces Missed actions', (tester) async {
      final fixedClock = DateTime(2026, 12, 6, 14, 0);
      var skippedIdx = -1;
      var rescheduledIdx = -1;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyPlanSection(
                evaluatedAt: fixedClock,
                counterLabel: '1 of 3 done',
                tasks: const [
                  DailyPlanTask(
                    id: 'a1',
                    title: 'Morning sun',
                    note: 'Completed early',
                    timeString: '7:30 AM',
                    isCompleted: true,
                  ),
                  DailyPlanTask(
                    id: 'a2',
                    title: 'Overdue lunch prep',
                    note: 'Missed earlier window',
                    timeString: '9:00 AM',
                  ),
                  DailyPlanTask(
                    id: 'a3',
                    title: 'Afternoon walk',
                    note: 'Active now',
                    timeString: '1:45 PM',
                  ),
                ],
                onToggleTask: (_) {},
                onSkipTask: (i) => skippedIdx = i,
                onRescheduleTask: (i) => rescheduledIdx = i,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 missed window'), findsOneWidget);
      expect(find.text('Morning sun'), findsOneWidget);
      expect(find.byKey(const Key('daily_task_now_2')), findsOneWidget);

      await tester.tap(find.byKey(const Key('daily_task_reschedule_1')));
      expect(rescheduledIdx, 1);

      await tester.tap(find.byKey(const Key('daily_task_skip_1')));
      expect(skippedIdx, 1);

      // Switch to Now & Next filter -> completed task hides
      await tester.tap(find.byKey(const Key('daily_plan_filter_focus')));
      await tester.pumpAndSettle();
      expect(find.text('Morning sun'), findsNothing);
      expect(find.text('Afternoon walk'), findsOneWidget);
    });
  });

  group('P1: Sidebar Projects & Saved Interactivity', () {
    testWidgets('Tapping a Project filters conversation list by projectId', (tester) async {
      final repo = SupabaseWorkspaceRepository();
      final project = await repo.createProject(
        userId: 'default_user',
        name: 'Glycemic Stability',
      );
      await repo.createConversation(
        userId: 'default_user',
        title: 'Oatmeal vs Eggs Breakfast',
        projectId: project.id,
      );
      await repo.createConversation(
        userId: 'default_user',
        title: 'Sleep Magnesium Question',
      );

      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(_TestAuthService(null)),
            workspaceRepositoryProvider.overrideWithValue(repo),
            healthIntegrationServiceProvider.overrideWithValue(
              HealthIntegrationService(
                adapter: const UnsupportedPlatformAdapter(reason: 'TestHost'),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: IntelligenceWorkspaceSidebar(isDrawer: false)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Oatmeal vs Eggs Breakfast'), findsOneWidget);

      await tester.tap(find.text('Projects'));
      await tester.pumpAndSettle();
      expect(find.text('Glycemic Stability'), findsOneWidget);

      await tester.tap(find.text('Glycemic Stability'));
      await tester.pumpAndSettle();

      expect(find.text('Project: Glycemic Stability'), findsOneWidget);
      expect(find.text('Oatmeal vs Eggs Breakfast'), findsOneWidget);
      expect(find.text('Sleep Magnesium Question'), findsNothing);
    });

    testWidgets('Tapping a Saved item opens inspection dialog with Explore in Chat and Remove', (tester) async {
      final repo = SupabaseWorkspaceRepository();
      await repo.saveItem(
        WorkspaceSavedItem.create(
          userId: 'default_user',
          title: 'Soluble Fiber Dosage Note',
          itemType: SavedItemType.answer,
          contentSnippet: '10-15g soluble fiber daily supports LDL & postprandial control.',
        ),
      );

      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(_TestAuthService(null)),
            workspaceRepositoryProvider.overrideWithValue(repo),
            healthIntegrationServiceProvider.overrideWithValue(
              HealthIntegrationService(
                adapter: const UnsupportedPlatformAdapter(reason: 'TestHost'),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: IntelligenceWorkspaceSidebar(isDrawer: false)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      expect(find.text('Soluble Fiber Dosage Note'), findsOneWidget);

      await tester.tap(find.text('Soluble Fiber Dosage Note'));
      await tester.pumpAndSettle();
      expect(find.text('Explore in Chat'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
    });
  });

  group('P2: Study Limitations on Curated & Daily Scientific Intelligence', () {
    test('Every curated LearnItem and DailyResearchArticle exposes explicit limitations', () {
      for (final item in LearnRepository.getAllKnownItems()) {
        expect(
          item.effectiveStudyLimitations.trim().isNotEmpty,
          isTrue,
          reason: '${item.id} must disclose study limitations',
        );
      }

      for (final tier in EvidenceStrength.values) {
        final article = DailyResearchArticle(
          id: 'art-${tier.name}',
          editionId: 'ed-1',
          orderIndex: 1,
          title: 'Sample',
          summaryEn: 'Summary',
          scientificTakeaway: 'Takeaway',
          actionableRecommendation: 'Action',
          evidenceStrength: tier,
          citationReference: 'Ref PMID: 35268055',
          matchedGoalCategory: GoalCategory.metabolicHealth,
          createdAt: DateTime(2026),
        );
        expect(article.effectiveStudyLimitations.trim().isNotEmpty, isTrue);
      }
    });

    testWidgets('LearnDetailModal and DailyResearchFeedWidget display study limitations cleanly', (tester) async {
      final item = LearnRepository.featuredItems.first;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LearnDetailModal(item: item),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('learn_detail_limitations_box')), findsOneWidget);
      expect(find.text('STUDY LIMITATIONS & CONTEXT'), findsOneWidget);
      expect(find.text(item.effectiveStudyLimitations), findsOneWidget);

      // Now test DailyResearchFeedWidget
      final service = SupabaseDailyResearchService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dailyResearchServiceProvider.overrideWithValue(service),
            profileRepositoryProvider.overrideWithValue(_InMemoryProfileRepo(null)),
            taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
            streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DailyResearchFeedWidget(userId: 'user-res-1'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final edition = await service.getTodayEdition(userId: 'user-res-1');
      final firstArticle = edition.articles.first;
      await tester.tap(find.text(firstArticle.title));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(Key('research_limitations_${firstArticle.id}')),
        findsOneWidget,
      );
      expect(find.text('Study Limitations & Context'), findsOneWidget);
    });
  });
}
