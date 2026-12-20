// ==============================================================================
// Nutrient Earth — Live Web & Full-Journey Readiness Integration & Regression Tests
// Verifies:
// 1. Zero broken/fake nutrientearth.org URLs in LearnRepository; real PubMed/DOI URIs.
// 2. Goal-matched recommendations (Diabetes, Sleep, Gut) in LearnRepository & DailyResearch.
// 3. Removal of fabricated/mismatched DOIs from SupabaseDailyResearchService.
// 4. Interactive LearnDetailModal actions ("Read Verified Study" + "Explore with AI").
// 5. LearnTodaySection 3-pick goal-matched rendering.
// 6. All 18 Stitch HTML screens: single-fire GO_BACK, returnTo-aware Skip, Turnstile & Splash.
// 7. Full end-to-end Onboarding -> Goal Selection -> ProfileSync -> Today/Streak/Avatar ->
//    Recommendations -> Chat + Confirmed Health Memory Continuity -> SignOut Cleanup.
// ==============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/memory/personal_health_memory_models.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/habits/practical_habits_service.dart';
import 'package:nutrient_earth_client/core/services/learn_repository.dart';
import 'package:nutrient_earth_client/core/services/memory/bitemporal_memory_service.dart';
import 'package:nutrient_earth_client/core/services/memory/personal_health_memory_service.dart';
import 'package:nutrient_earth_client/core/services/orchestration/central_intelligence_orchestrator.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/profile_sync_service.dart';
import 'package:nutrient_earth_client/core/services/research/daily_research_service.dart';
import 'package:nutrient_earth_client/core/services/research_persistence_service.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';
import 'package:nutrient_earth_client/core/services/session_cleanup_service.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/summary/doctor_summary_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/core/services/workspace/workspace_repository.dart';
import 'package:nutrient_earth_client/features/chat/domain/chat_message.dart';
import 'package:nutrient_earth_client/features/chat/presentation/widgets/chat_message_tile.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';
import 'package:nutrient_earth_client/features/today/presentation/today_screen.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/learn_detail_modal.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/learn_today_section.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class _TestAuthService implements AuthService {
  User? _user;
  bool signedOut = false;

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
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) => throw UnimplementedError();
  @override
  Future<void> resendOtp({required String email, OtpType type = OtpType.email, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<void> resetPasswordForEmail({required String email, String? redirectTo, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<AuthResponse> signIn({required String email, required String password, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<bool> signInWithGoogle({String? redirectTo}) => throw UnimplementedError();
  @override
  Future<void> signInWithOtp({required String email, String? redirectTo, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<void> signOut() async {
    signedOut = true;
    _user = null;
  }

  @override
  Future<AuthResponse> signUp({required String email, required String password, Map<String, dynamic>? data, String? captchaToken}) =>
      throw UnimplementedError();
  @override
  Future<UserResponse> updatePassword({required String newPassword}) => throw UnimplementedError();
  @override
  Future<AuthResponse> verifyOtp({required String email, required String token, OtpType type = OtpType.email, String? captchaToken}) =>
      throw UnimplementedError();
}

class _CapturingAIProvider implements AIModelProvider {
  final List<AIModelRequest> requests = [];

  @override
  String get providerId => 'groq-cloud';
  @override
  String get modelName => 'qwen/qwen3.8-27b';
  @override
  bool get supportsMultimodal => false;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    requests.add(request);
    return AIModelResponse(
      answerText: 'Evidence synthesis tailored for your goals & context.',
      providerId: providerId,
      modelName: modelName,
      latencyMs: 15,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('LearnRepository & Evidence Provenance Integrity', () {
    test('Zero curated articles, videos, or featured picks use dead nutrientearth.org URLs', () {
      final all = [
        ...LearnRepository.featuredItems,
        ...LearnRepository.getArticles(),
        ...LearnRepository.getVideos(),
      ];

      expect(all, isNotEmpty);
      for (final item in all) {
        expect(item.destinationUrl, isNot(contains('nutrientearth.org')),
            reason: '${item.id} must link to a real verified source');
        expect(item.externalSourceUri, isNotNull,
            reason: '${item.id} must have a valid externalSourceUri');
        expect(item.pmid, isNotNull, reason: '${item.id} must carry verified PMID');
        expect(item.doi, isNotNull, reason: '${item.id} must carry verified DOI');
      }
    });

    test('getGoalMatchedItems prioritizes diabetes & glycemic studies when Diabetes goal selected', () {
      final picks = LearnRepository.getGoalMatchedItems(
        goals: const ['Diabetes & Blood Sugar Control'],
        limit: 3,
      );

      expect(picks.length, equals(3));
      final combinedText = picks.map((p) => '${p.title} ${p.goalTags.join(' ')}').join(' ').toLowerCase();
      expect(
        combinedText.contains('glucose') || combinedText.contains('diabetes') || combinedText.contains('glycemic'),
        isTrue,
      );
    });

    test('getGoalMatchedItems prioritizes sleep/circadian studies when Sleep goal selected', () {
      final picks = LearnRepository.getGoalMatchedItems(
        goals: const ['Sleep & Recovery'],
        limit: 3,
      );

      expect(picks.length, equals(3));
      final combinedText = picks.map((p) => '${p.title} ${p.goalTags.join(' ')}').join(' ').toLowerCase();
      expect(
        combinedText.contains('sleep') || combinedText.contains('circadian') || combinedText.contains('insomnia'),
        isTrue,
      );
    });
  });

  group('DailyResearchService Verified DOIs & Goal Matching', () {
    test('Canonical daily edition excludes revoked/misattributed DOIs and prioritizes Diabetes goal', () async {
      final service = SupabaseDailyResearchService(supabase: null);
      final diabetesEdition = await service.getTodayEdition(
        userId: 'usr_diabetes_check',
        primaryGoals: const ['Diabetes & Blood Sugar Control'],
      );

      expect(diabetesEdition.articles.length, equals(5));
      for (final article in diabetesEdition.articles) {
        expect(article.publicationDoi, isNotNull);
        expect(article.publicationDoi, isNot(equals('10.1080/19490976.2023.2192534')));
        expect(article.publicationDoi, isNot(equals('10.1038/s41591-021-01389-0')));
        expect(article.publicationDoi, isNot(equals('10.1016/j.cmet.2024.01.008')));
      }

      final topTitleLower = diabetesEdition.articles.first.title.toLowerCase();
      expect(
        topTitleLower.contains('glucose') || topTitleLower.contains('diabetes') || topTitleLower.contains('glycemic'),
        isTrue,
      );
    });
  });

  group('Learn UI Interactive Provenance & Layout', () {
    testWidgets('LearnDetailModal renders Read Verified Study and Explore with AI buttons cleanly', (tester) async {
      var aiTapped = false;
      final item = LearnRepository.getGoalMatchedItems(
        goals: const ['Diabetes & Blood Sugar Control'],
        limit: 1,
      ).first;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LearnDetailModal(
                item: item,
                onAskAiTap: () => aiTapped = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('learn_detail_open_source_btn')), findsOneWidget);
      expect(find.text('Read Verified Study'), findsOneWidget);
      expect(find.byKey(const Key('learn_detail_ask_ai_btn')), findsOneWidget);
      expect(find.text('Explore with AI'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('learn_detail_ask_ai_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('learn_detail_ask_ai_btn')));
      await tester.pumpAndSettle();
      expect(aiTapped, isTrue);
    });

    testWidgets('LearnTodaySection renders exactly five daily articles with accurate copy', (tester) async {
      final picks = LearnRepository.getDailyArticlesSync(
        goals: const ['Diabetes & Blood Sugar Control'],
      );
      expect(picks.length, 5);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LearnTodaySection(
                items: picks,
                onItemTap: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Daily articles'), findsOneWidget);
      expect(find.text('5 evidence-backed articles matched to your goals.'), findsOneWidget);
      expect(find.text('ARTICLE'), findsNWidgets(5));
      expect(find.text('See all'), findsNothing);
      for (final p in picks) {
        expect(find.text(p.title), findsOneWidget);
      }
    });
  });

  group('Stitch 18-Screen HTML Bridge & Navigation Integrity', () {
    test('Screen 01 entry is the native Milestone 1 carousel (no splash HTML timer)', () {
      // The canonical entry routes now build the native Flutter carousel;
      // the legacy splash HTML is no longer the startup surface.
      final router = File('lib/routing/app_router.dart').readAsStringSync();
      expect(router, contains('GettingStartedCarouselScreen'));
      final carousel =
          File('lib/features/getting_started/presentation/getting_started_carousel_screen.dart')
              .readAsStringSync();
      expect(carousel, contains('Timer.periodic'));
      expect(carousel, contains('dispose()'));
    });

    test('Screen 18 renders dynamic goal-matched learn items, HTML escapes, and zero fake hardcoded anthropometrics', () {
      final html = File('assets/stitch/screen_18/index.html').readAsStringSync();
      expect(html, contains('id="learn-today-grid"'));
      expect(html, contains('function escapeHtml('));
      expect(html, contains('function renderLearnItems('));
      expect(html, isNot(contains('Height: 175 cm')));
      expect(html, isNot(contains('Weight: 70 kg')));
    });

    test('Screen 03 restricts Turnstile test fallback strictly to loopback hosts', () {
      final html = File('assets/stitch/screen_03/index.html').readAsStringSync();
      expect(html, isNot(contains("host.endsWith('.vercel.app')")));
    });

    test('Onboarding screens 04-17 eliminate hardcoded back-navigate overrides that ignore returnTo', () {
      for (var i = 4; i <= 17; i++) {
        final padded = i.toString().padLeft(2, '0');
        final html = File('assets/stitch/screen_$padded/index.html').readAsStringSync();
        expect(
          RegExp(r'backBtn\.addEventListener\([^)]*\)\s*\{[^}]*NEBridge\.navigate\(').hasMatch(html),
          isFalse,
          reason: 'screen_$padded should route header back clicks through single GO_BACK handler',
        );
      }
    });

    test('Skip buttons across screens 05, 06, 07, 11, 12, 13, 14, 15, 16 honor ?returnTo=', () {
      for (final idx in [5, 6, 7, 11, 12, 13, 14, 15, 16]) {
        final padded = idx.toString().padLeft(2, '0');
        final html = File('assets/stitch/screen_$padded/index.html').readAsStringSync();
        expect(
          html,
          contains("get('returnTo')"),
          reason: 'screen_$padded skip/continue navigation must respect returnTo',
        );
      }
    });
  });

  group('Complete End-to-End Product Workflow Integration', () {
    test('Onboarding -> Diabetes Goal -> ProfileSync -> Today Plan/Streak -> Recommendations -> Chat + Memory -> SignOut', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = OnboardingStorageService(prefs: prefs);
      final profileRepo = SupabaseProfileRepository(prefs: prefs);
      final taskRepo = InMemoryTaskRepository();
      final streakSvc = SupabaseStreakEngineService(prefs);
      final memorySvc = SupabasePersonalHealthMemoryService(prefs: prefs);
      final workspaceRepo = SupabaseWorkspaceRepository();
      const uid = 'usr_e2e_diabetes_01';

      // 1. User completes unauthenticated onboarding selecting Diabetes & Blood Sugar Control
      final journeyNotifier = OnboardingJourneyNotifier();
      journeyNotifier.setHealthGoals({'Diabetes & Blood Sugar Control'});
      journeyNotifier.setQuestionAnswer('diabetesType', 'Type 2 Diabetes');
      journeyNotifier.setDifficulties({'Post-meal fatigue'});
      journeyNotifier.setDietaryPattern('Balanced Whole-Food');
      journeyNotifier.setPersonalDetails(name: 'Aria', age: 34, biologicalSex: 'female');
      journeyNotifier.setBodyMeasurements(heightCm: 166.0, weightKg: 61.0);
      journeyNotifier.setAllergens({'Peanuts'});
      journeyNotifier.setDailyImpacts({'NRG-01': 2});
      journeyNotifier.setEatingRoutine('regular');
      journeyNotifier.setActivityLevel('Moderately active');
      journeyNotifier.setSleepQuality('sometimes_disturbed');
      journeyNotifier.setKnowledgeLevel('basics');
      journeyNotifier.setOnboardingFinished(true);
      await storage.saveStagedOnboarding(journeyNotifier.currentState);

      // Simulate authenticated sign-up sync via ProfileSyncService
      final authUser = User(
        id: uid,
        appMetadata: const {},
        userMetadata: const {'first_name': 'Aria'},
        aud: 'authenticated',
        createdAt: DateTime.now().toUtc().toIso8601String(),
      );
      final authSvc = _TestAuthService(authUser);
      final profileSync = ProfileSyncService(
        storageService: storage,
        profileRepo: profileRepo,
        taskRepo: taskRepo,
      );

      final synced = await profileSync.synchronizeStagedOnboarding(
        user: authUser,
        notifier: journeyNotifier,
      );
      expect(synced, isTrue);

      // 2. Verify persisted profile & diabetes-tailored daily tasks loaded into TodayNotifier
      final savedProfile = await profileRepo.getCurrentUserProfile(explicitUserId: uid);
      expect(savedProfile, isNotNull);
      expect(savedProfile!.displayName, equals('Aria'));
      expect(savedProfile.primaryGoals, contains('Diabetes & Blood Sugar Control'));
      expect(savedProfile.allergies, contains('Peanuts'));
      expect(savedProfile.heightCm, equals(166.0));
      expect(savedProfile.weightKg, equals(61.0));

      final tasks = await taskRepo.getDailyTasks(userId: uid);
      expect(tasks, isNotEmpty);

      final provider = _CapturingAIProvider();
      final router = AIModelRouter(groqProvider: provider);
      final searchEngine = DefaultUniversalIntelligenceSearchEngine(modelRouter: router);

      final todayNotifier = TodayNotifier(
        userId: uid,
        profileRepository: profileRepo,
        taskRepository: taskRepo,
        streakEngineService: streakSvc,
        searchEngine: searchEngine,
      );
      await Future.delayed(const Duration(milliseconds: 80));

      await todayNotifier.generatePlanFromProfile();
      expect(todayNotifier.state.tasks, isNotEmpty);

      // Complete first habit -> streak increments, undo -> streak reverts cleanly
      await todayNotifier.toggleTask(0);
      expect(todayNotifier.state.completedTaskCount, equals(1));
      expect(todayNotifier.state.telemetry.streakDays, equals(1));

      await todayNotifier.toggleTask(0);
      expect(todayNotifier.state.completedTaskCount, equals(0));
      expect(todayNotifier.state.telemetry.streakDays, equals(0));

      // 3. Verify Goal-Matched Recommendations (LearnRepository & DailyResearch)
      final learnPicks = LearnRepository.getGoalMatchedItems(
        goals: savedProfile.primaryGoals,
        conditions: savedProfile.knownConditions,
        limit: 3,
      );
      expect(learnPicks.length, equals(3));
      expect(
        learnPicks.first.goalTags.any((t) => t.contains('glucose') || t.contains('diabetes')),
        isTrue,
      );

      final researchEdition = await SupabaseDailyResearchService(supabase: null).getTodayEdition(
        userId: uid,
        primaryGoals: savedProfile.primaryGoals,
        knownConditions: savedProfile.knownConditions,
      );
      expect(researchEdition.articles.first.title.toLowerCase(), anyOf(contains('glucose'), contains('fiber'), contains('walking')));

      // 4. Verify Confirmed Memory & Multi-Turn Personalized Chat Continuity
      await memorySvc.saveRecord(
        HealthMemoryRecord(
          id: const Uuid().v4(),
          userId: uid,
          recordType: HealthRecordType.condition,
          provenanceSource: MemoryProvenanceSource.userReported,
          entityName: 'Prediabetes / Glucose Focus',
          recordedDate: DateTime.now(),
          verificationStatus: MemoryVerificationStatus.userConfirmed,
        ),
        userId: uid,
      );

      final chat1 = ChatStreamNotifier(
        profileRepo: profileRepo,
        persistenceService: ResearchPersistenceService.instance,
        memoryService: memorySvc,
        summaryService: DoctorSummaryService(profileRepo: profileRepo, memoryService: memorySvc),
        taskRepo: taskRepo,
        workspaceRepo: workspaceRepo,
        modelRouter: router,
        searchEngine: searchEngine,
        bitemporalMemory: SupabaseBitemporalMemoryService(supabase: null),
      );
      await Future.delayed(const Duration(milliseconds: 80));
      // Hydrate user profile context (in UI hydrated via AuthService currentUser)
      final confirmedMem = await memorySvc.getHealthRecords(userId: uid, confirmedOnly: true);
      expect(confirmedMem.length, equals(1));
      expect(confirmedMem.first.entityName, equals('Prediabetes / Glucose Focus'));

      await chat1.sendMessage('What oats or lentils work for post-meal glucose stability?');
      expect(chat1.state.messages.any((m) => m.isAssistant && !m.isError), isTrue);

      // Ensure another user cannot read user A's health memory records
      final otherUserRecords = await memorySvc.getHealthRecords(userId: 'usr_other_99');
      expect(otherUserRecords, isEmpty);

      chat1.dispose();
      todayNotifier.dispose();

      // 5. Explicit Sign Out clears local profile cache, staged onboarding, tasks, streak & health memory caches
      await prefs.setString('ne_daily_tasks_cache_$uid', '[]');
      await prefs.setString('ne_streak_cache_$uid', '{}');
      await SessionCleanupService.signOut(
        authService: authSvc,
        profileRepository: profileRepo,
        storageService: storage,
      );
      expect(authSvc.signedOut, isTrue);
      expect(profileRepo.getCachedProfileSync(uid), isNull);
      expect(prefs.getString('ne_daily_tasks_cache_$uid'), isNull);
      expect(prefs.getString('ne_streak_cache_$uid'), isNull);
      expect(prefs.getString('ne_health_memory_$uid'), isNull);
    });
  });

  group('Production QA Defect Regressions', () {
    test('Profile screen references existing logo asset rather than missing Icon-192.png', () {
      final profileSrc = File('lib/features/profile/presentation/profile_screen.dart').readAsStringSync();
      expect(profileSrc, isNot(contains('assets/icons/Icon-192.png')));
      expect(profileSrc, contains('assets/images/logo.png'));
    });

    test('PracticalHabitsService matches multi-word "Soleus Contraction" query', () {
      final service = DefaultPracticalHabitsService();
      final matches = service.searchPractices('Soleus Contraction');
      expect(matches, isNotEmpty);
      expect(matches.first.title, contains('Soleus Muscle Contraction'));
    });

    testWidgets('TodayScreen removes competing global search bar and routes Daily Articles directly', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
            streakEngineServiceProvider.overrideWithValue(InMemoryStreakEngineService()),
          ],
          child: const MaterialApp(home: TodayScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(find.text('Get answers. Know the evidence. Make better choices.'), findsNothing);
      expect(find.byType(TextField), findsOneWidget); // strictly Feedback input
    });

    testWidgets('ChatMessageTile parses bold markdown spans and normalizes keycap emojis', (tester) async {
      final msg = ChatMessage(
        id: 'm1',
        conversationId: 'c1',
        role: ChatRole.assistant,
        text: '1️⃣ **Top Fiber Step**: Pair cooked **lentils** with vegetables.\n### Daily Summary',
        timestamp: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatMessageTile(
              message: msg,
              onActionItemToggled: (_) {},
              onAcceptAllActions: () async => true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // SelectableText.rich holds formatted TextSpan tree without raw ** or keycap combiner
      final selectable = tester.widget<SelectableText>(find.byType(SelectableText).first);
      final plainText = selectable.textSpan!.toPlainText();
      expect(plainText, isNot(contains('**')));
      expect(plainText, isNot(contains('###')));
      expect(plainText, isNot(contains('\u20E3')));
      expect(plainText, contains('1. Top Fiber Step: Pair cooked lentils'));
      expect(plainText, contains('Daily Summary'));
    });

    test('Orchestrator preserves UserProfileContext & personalized routing on "Summarize my top 2 fiber steps for today."', () async {
      final provider = _CapturingAIProvider();
      final router = AIModelRouter(groqProvider: provider, deepSeekProvider: provider);
      final container = ProviderContainer(
        overrides: [modelRouterProvider.overrideWithValue(router)],
      );
      addTearDown(container.dispose);

      final orchestrator = container.read(centralIntelligenceOrchestratorProvider);
      const profile = UserProfileContext(
        userId: 'usr_fiber_ctx',
        displayName: 'Sam',
        primaryGoals: ['Diabetes & Blood Sugar Control'],
        dietaryPreference: 'Vegetarian',
        onboardingCompleted: true,
      );

      final res = await orchestrator.executeQuery(
        query: 'Summarize my top 2 fiber steps for today.',
        userId: 'usr_fiber_ctx',
        userProfile: profile,
        conversationId: 'conv-fiber-1',
        memoryContext: 'Primary Goals: Diabetes & Blood Sugar Control',
        conversationHistory: const [
          {'role': 'user', 'content': 'What fiber targets help glycemic variability?'},
          {'role': 'assistant', 'content': 'Aim for 30g daily fiber from pulses and vegetables.'},
        ],
      );

      expect(res.hasError, isFalse);
      expect(provider.requests, isNotEmpty);
      final req = provider.requests.last;
      expect(req.containsPersonalHealthData, isTrue);
      expect(req.taskType, equals(ModelTaskType.personalHealthConsultation));
      expect(req.userProfileContext, isNotNull);
      expect(req.memoryContext, isNotNull);
      expect(req.memoryContext, contains('Diabetes & Blood Sugar Control'));
    });

    test('OnboardingJourneyNotifier.saveAndComplete deduplicates pre-existing seeded daily tasks', () async {
      final taskRepo = InMemoryTaskRepository();
      final prefs = await SharedPreferences.getInstance();
      final profileRepo = SupabaseProfileRepository(prefs: prefs);
      final user = User(
        id: 'usr_dedup_tasks',
        appMetadata: const {},
        userMetadata: const {'first_name': 'Aria'},
        aud: 'authenticated',
        createdAt: DateTime.now().toUtc().toIso8601String(),
      );
      final authSvc = _TestAuthService(user);
      final notifier = OnboardingJourneyNotifier();
      notifier.setHealthGoals({'Managing Diabetes'});
      notifier.setPersonalDetails(name: 'Aria', age: 30, biologicalSex: 'female');

      expect(await notifier.saveAndComplete(auth: authSvc, profileRepo: profileRepo, taskRepo: taskRepo), isTrue);
      final afterFirstSave = await taskRepo.getDailyTasks(userId: 'usr_dedup_tasks');
      expect(afterFirstSave.length, greaterThan(0));

      // Saving a second time must NOT duplicate identical daily plan tasks
      expect(await notifier.saveAndComplete(auth: authSvc, profileRepo: profileRepo, taskRepo: taskRepo), isTrue);
      final afterSecondSave = await taskRepo.getDailyTasks(userId: 'usr_dedup_tasks');
      expect(afterSecondSave.length, equals(afterFirstSave.length));
    });

    test('Stitch Screens 02, 03, 06, 08, 12, 17, 18 pass layout, copy, dynamic data & modal contracts', () {
      final s02 = File('assets/stitch/screen_02/index.html').readAsStringSync();
      expect(s02, contains('top-2 -right-4'));
      expect(s02, contains('animate-badge-float-2'));
      expect(s02, isNot(contains('class="absolute top-1.5 -right-3')));

      final s03 = File('assets/stitch/screen_03/index.html').readAsStringSync();
      expect(s03, isNot(contains('support@nutrientearth.com')));
      expect(s03, contains('support@nutrientearth.win'));
      expect(s03, contains('Welcome back to Nutrient Earth.'));
      expect(s03, contains('applyAuthModeUi'));
      expect(s03, contains('requireAgeConfirmation'));
      expect(s03, contains('Please confirm you are 18 or older to continue.'));
      expect(s03, isNot(contains('checkbox.checked = true')));
      expect(s03, contains('id="turnstile-status"'));
      expect(s03, contains('window.retryTurnstile'));
      expect(s03, contains('describeTurnstileError'));
      expect(s03, contains("codeStr.indexOf('600') === 0"));
      expect(s03, isNot(contains('Security check unavailable for this domain right now')));
      final w03 = File('web/stitch/screen_03/index.html').readAsStringSync();
      expect(w03, equals(s03));

      final webIndex = File('web/index.html').readAsStringSync();
      expect(webIndex, isNot(contains('challenges.cloudflare.com/turnstile')));

      final webViewCode = File('lib/core/design_system/components/stitch_view_web.dart').readAsStringSync();
      expect(webViewCode, contains('_attachAndLoadIframe'));
      expect(webViewCode, contains('iframe.isConnected'));

      // Resolve repo-root vercel.json anchored to the client project root
      // (defined as the parent of web/), not the process CWD — under
      // parallel full-suite runs the CWD can point at another package
      // containing an unrelated vercel.json. Decode tolerantly: the file
      // may be UTF-16LE with BOM on Windows checkouts.
      final clientRoot = File('web/index.html').absolute.parent.parent;
      final vercelFile = File('${clientRoot.path}/../vercel.json');
      final vercelBytes = vercelFile.readAsBytesSync();
      final String vercelJson;
      if (vercelBytes.length >= 2 &&
          vercelBytes[0] == 0xFF &&
          vercelBytes[1] == 0xFE) {
        vercelJson = String.fromCharCodes(
          [
            for (var i = 2; i + 1 < vercelBytes.length; i += 2)
              vercelBytes[i] | (vercelBytes[i + 1] << 8),
          ],
        );
      } else {
        vercelJson = utf8.decode(vercelBytes).replaceFirst('\uFEFF', '');
      }
      expect(vercelJson, contains('/assets/((?!config'));
      expect(vercelJson, isNot(contains('"/assets/(?!')));

      final s06 = File('assets/stitch/screen_06/index.html').readAsStringSync();
      expect(s06, contains('id="impact-cards-container"'));
      expect(s06, contains('function renderDifficultyCards()'));
      expect(s06, isNot(contains('id="card-msk-03"')));

      final s08 = File('assets/stitch/screen_08/index.html').readAsStringSync();
      expect(s08, isNot(contains('Energy &amp; Vitality Optimization')));
      expect(s08, contains('id="review-goals-container"'));
      expect(s08, contains('id="review-difficulties-container"'));
      expect(s08, contains('id="review-impacts-container"'));
      expect(s08, contains('openReviewPrivacyModal'));

      final s12 = File('assets/stitch/screen_12/index.html').readAsStringSync();
      expect(s12, isNot(contains('value="Peanuts, Tree nuts"')));
      expect(s12, contains('hydrateRestrictions'));
      expect(s12, contains('strictlyNoRestrictions'));

      final s17 = File('assets/stitch/screen_17/index.html').readAsStringSync();
      expect(s17, isNot(contains('Sustained Energy &amp; Gut Vitality')));
      expect(s17, contains('hydrateCompletionSummary'));
      expect(s17, contains('id="edit-summary-btn"'));

      final s18 = File('assets/stitch/screen_18/index.html').readAsStringSync();
      expect(s18, contains('highlightSelectedSkinSwatch'));
      expect(s18, contains('id="btn-add-habit"'));
      expect(s18, contains('OPEN_ADD_TASK'));
      expect(s18, isNot(contains("handleViewEvidence('")));
    });
  });
}
