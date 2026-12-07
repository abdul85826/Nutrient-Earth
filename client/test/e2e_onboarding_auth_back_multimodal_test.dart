import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/design_system/components/stitch_screen_host.dart';
import 'package:nutrient_earth_client/core/domain/answer_contract/universal_intelligence_answer.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/domain/orchestration/universal_intelligence_router.dart';
import 'package:nutrient_earth_client/core/domain/personalization/goal_alignment_evaluator.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/domain/streak/qualifying_activity_models.dart';
import 'package:nutrient_earth_client/core/domain/streak/streak_calculator.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/memory/personal_health_memory_service.dart';
import 'package:nutrient_earth_client/core/services/multimodal/image_quality_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/research_persistence_service.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/summary/doctor_summary_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/features/chat/domain/chat_message.dart';
import 'package:nutrient_earth_client/features/chat/presentation/intelligence_workspace_screen.dart';
import 'package:nutrient_earth_client/features/chat/presentation/widgets/intelligence_workspace_sidebar.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';

class _TestAuthService implements AuthService {
  User? _user;
  final _ctrl = StreamController<AuthState>.broadcast();

  void signInMock(String userId) {
    _user = User(
      id: userId,
      appMetadata: const {},
      userMetadata: const {'full_name': 'Aarav Patel'},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'aarav@nutrientearth.win',
    );
  }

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
  Future<void> signInWithOtp({
    required String email,
    String? redirectTo,
    String? captchaToken,
  }) async {}

  @override
  Future<AuthResponse> verifyOtp({
    required String email,
    required String token,
    OtpType type = OtpType.email,
    String? captchaToken,
  }) async =>
      AuthResponse(session: currentSession, user: _user);

  @override
  Future<bool> signInWithGoogle({String? redirectTo}) async => true;

  @override
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) async =>
      AuthSessionUrlResponse(session: currentSession!, redirectType: 'web');

  @override
  Future<void> resendOtp({
    required String email,
    OtpType type = OtpType.email,
    String? captchaToken,
  }) async {}

  @override
  Future<void> resetPasswordForEmail({
    required String email,
    String? redirectTo,
    String? captchaToken,
  }) async {}

  @override
  Future<AuthResponse> signIn({
    required String email,
    required String password,
    String? captchaToken,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> signOut() async {
    _user = null;
  }

  @override
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    Map<String, dynamic>? data,
    String? captchaToken,
  }) async =>
      throw UnimplementedError();

  @override
  Future<UserResponse> updatePassword({required String newPassword}) async =>
      throw UnimplementedError();
}

class _InMemoryProfileRepo implements ProfileRepository {
  UserProfileContext? saved;

  @override
  Future<UserProfileContext?> getCurrentUserProfile({
    String? explicitUserId,
  }) async =>
      saved;

  @override
  UserProfileContext? getCachedProfileSync(String? userId) => saved;

  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async {
    saved = profile;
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
    saved = null;
    return true;
  }
}

class _InMemoryTaskRepo implements TaskRepository {
  final List<DailyPlanTask> tasks = [];

  @override
  Future<List<DailyPlanTask>> getDailyTasks({String? userId}) async =>
      List.unmodifiable(tasks);

  @override
  Future<DailyPlanTask?> createTask(
    DailyPlanTask task, {
    String? userId,
  }) async {
    tasks.add(task);
    return task;
  }

  @override
  Future<bool> toggleTaskCompletion(
    String taskId,
    bool isCompleted, {
    String? userId,
  }) async =>
      true;

  @override
  Future<bool> updateTaskSchedule(DailyPlanTask task, {String? userId}) async {
    final idx = tasks.indexWhere((t) => t.id == task.id);
    if (idx != -1) tasks[idx] = task;
    return true;
  }

  @override
  Future<bool> deleteTask(String taskId, {String? userId}) async => true;
}

Future<Uint8List> _createSolidBlurryPng() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 64, 64));
  final paint = Paint()..color = const Color(0xFF909490);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 64, 64), paint);
  final picture = recorder.endRecording();
  final img = await picture.toImage(64, 64);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

Future<Uint8List> _createSharpContrastPng() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 64, 64));
  final white = Paint()..color = const Color(0xFFFFFFFF);
  final black = Paint()..color = const Color(0xFF000000);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 64, 64), white);
  for (int y = 0; y < 64; y += 8) {
    for (int x = 0; x < 64; x += 8) {
      if (((x + y) ~/ 8) % 2 == 0) {
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 8, 8), black);
      }
    }
  }
  final picture = recorder.endRecording();
  final img = await picture.toImage(64, 64);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Stitch HTML Assets: Logo, Auth/Turnstile, Disease Adaptation, Back Buttons', () {
    final baseDir = Directory.current.path.endsWith('client')
        ? Directory.current.path
        : '${Directory.current.path}${Platform.pathSeparator}client';

    String readStitch(int screen) {
      final padded = screen.toString().padLeft(2, '0');
      return File(
        '$baseDir${Platform.pathSeparator}assets${Platform.pathSeparator}stitch${Platform.pathSeparator}screen_$padded${Platform.pathSeparator}index.html',
      ).readAsStringSync();
    }

    test('Screen 18 preserves Nutrient Earth title & removes header logo img', () {
      final html = readStitch(18);
      expect(html, contains('Nutrient Earth'));
      expect(html, contains('EVIDENCE COMPANION'));
      expect(html, isNot(contains('alt="Nutrient Earth Logo"')));
      expect(html, contains('SYNC_TODAY_STATE'));
      expect(html, contains('SCREEN_READY'));
      expect(html, contains('JSON.parse(data)'));
    });

    test('Screen 03 has single Google handler, Sign In wiring, & real Turnstile handling', () {
      final html = readStitch(3);
      expect(html, contains('onclick="handleGoogleAuth()"'));
      expect(html, isNot(contains('btn.addEventListener(\'click\'')));
      expect(html, contains('handleSignInToggle'));
      expect(html, isNot(contains("token = token || 'turnstile_web_bypass'")));
      expect(html, contains('turnstile-retry-btn'));
      expect(html, contains("window.NEBridge.send('GO_BACK')"));
    });

    test('Screens 04, 05, & 11 adapt dynamically to integrated/related conditions', () {
      final s04 = readStitch(4);
      final s05 = readStitch(5);
      final s11 = readStitch(11);

      expect(s04, contains('integratedConditionsMap'));
      expect(s04, contains('renderIntegratedConditionsPanel'));
      expect(s04, contains('diabetesType'));

      expect(s05, contains('Recommended for your focus'));
      expect(s11, contains('concerns'));
      expect(s11, contains('goals'));
    });

    test('All onboarding & auth HTML screens (03..17) wrap history.back() via NEBridge GO_BACK', () {
      final bareHistoryBack = RegExp(r'onclick="history\.back\(\)');
      for (int s = 3; s <= 17; s++) {
        final html = readStitch(s);
        expect(
          bareHistoryBack.hasMatch(html),
          isFalse,
          reason: 'screen_${s.toString().padLeft(2, '0')} must send GO_BACK to Flutter before history.back()',
        );
      }
    });
  });

  group('Back Routing Map & Onboarding Persistence Logic', () {
    test('StitchScreenHostWidget.previousRouteForScreen maps every step without exiting app', () {
      expect(StitchScreenHostWidget.previousRouteForScreen(2), '/');
      expect(StitchScreenHostWidget.previousRouteForScreen(3), '/');
      expect(
        StitchScreenHostWidget.previousRouteForScreen(3, returnTo: '/profile'),
        '/profile',
      );
      expect(
        StitchScreenHostWidget.previousRouteForScreen(
          3,
          returnTo: 'https://evil.example/steal',
        ),
        '/',
      );
      expect(StitchScreenHostWidget.previousRouteForScreen(4), '/welcome');
      expect(StitchScreenHostWidget.previousRouteForScreen(5), '/onboarding/health-goals');
      expect(StitchScreenHostWidget.previousRouteForScreen(8), '/onboarding/food-choices');
      expect(StitchScreenHostWidget.previousRouteForScreen(11), '/onboarding/body-measurements');
      expect(StitchScreenHostWidget.previousRouteForScreen(17), '/onboarding/knowledge-level');
    });

    test('OnboardingJourneyNotifier persists Diabetes + prioritized concerns & builds disease tasks', () async {
      final notifier = OnboardingJourneyNotifier();
      notifier.setHealthGoals({'Diabetes & Blood Sugar Control', 'Metabolic Health'});
      notifier.setSelectedConcernIds({'diabetes', 'metabolic_health'});
      notifier.setQuestionAnswer('diabetesType', 'Type 2 Diabetes');
      notifier.setPrioritizedConcerns({'Blood Sugar Stability', 'Insulin Sensitivity'});
      notifier.setPersonalDetails(name: 'Aarav', age: 34, biologicalSex: 'male');
      notifier.setBodyMeasurements(heightCm: 176, weightKg: 78);
      notifier.setAllergens({'Peanuts'});
      notifier.setActivityLevel('Moderate Exercise');
      notifier.setSleepQuality('Restless / Broken');

      final auth = _TestAuthService()..signInMock('usr_test_diabetes');
      final profileRepo = _InMemoryProfileRepo();
      final taskRepo = _InMemoryTaskRepo();

      final saved = await notifier.saveAndComplete(
        auth: auth,
        profileRepo: profileRepo,
        taskRepo: taskRepo,
      );

      expect(saved, isTrue);
      expect(profileRepo.saved, isNotNull);
      expect(profileRepo.saved!.displayName, 'Aarav');
      expect(profileRepo.saved!.primaryGoals, contains('Diabetes & Blood Sugar Control'));
      expect(
        profileRepo.saved!.knownConditions.any((c) => c.contains('Blood Sugar Stability')),
        isTrue,
      );
      expect(profileRepo.saved!.knownConditions.any((c) => c.contains('Type 2 Diabetes')), isTrue);
      expect(
        taskRepo.tasks.any((t) =>
            t.title.toLowerCase().contains('glucose') ||
            t.title.toLowerCase().contains('fiber') ||
            t.title.toLowerCase().contains('walk')),
        isTrue,
      );
    });
  });

  group('Multimodal Blur Detection, Audio Validation, & Honest AI Capability Checks', () {
    test('ImageQualityService.assessDecodedImageQuality catches encoded blurry PNG & passes sharp PNG', () async {
      final blurryPng = await _createSolidBlurryPng();
      final sharpPng = await _createSharpContrastPng();

      final blurryResult = await ImageQualityService.assessDecodedImageQuality(blurryPng);
      final sharpResult = await ImageQualityService.assessDecodedImageQuality(sharpPng);

      expect(blurryResult.blurScore, greaterThanOrEqualTo(0.70));
      expect(blurryResult.isSuitableForTask, isFalse);
      expect(blurryResult.textLegible, isFalse);

      expect(sharpResult.blurScore, lessThan(0.60));
      expect(sharpResult.isSuitableForTask, isTrue);
      expect(sharpResult.textLegible, isTrue);
    });

    test('ChatStreamNotifier refuses to guess food from blurry PNG attachment', () async {
      final prefs = await SharedPreferences.getInstance();
      final profileRepo = _InMemoryProfileRepo();
      final memoryService = SupabasePersonalHealthMemoryService(prefs: prefs);
      final summaryService = DoctorSummaryService(
        profileRepo: profileRepo,
        memoryService: memoryService,
      );
      final taskRepo = _InMemoryTaskRepo();

      final notifier = ChatStreamNotifier(
        profileRepo: profileRepo,
        persistenceService: ResearchPersistenceService.instance,
        memoryService: memoryService,
        summaryService: summaryService,
        taskRepo: taskRepo,
      );

      await Future.delayed(const Duration(milliseconds: 30));
      final blurryPng = await _createSolidBlurryPng();

      await notifier.sendMessage(
        'Identify the food in this photo',
        attachments: [
          ChatAttachment(
            id: 'att_blur_001',
            fileName: 'blurry_plate.png',
            mimeType: 'image/png',
            fileBytes: blurryPng,
            fileSizeBytes: blurryPng.length,
          ),
        ],
      );

      final assistantMsg = notifier.state.messages.last;
      expect(assistantMsg.capabilityType, ChatCapabilityType.multimodalAnalysis);
      expect(assistantMsg.text, contains('Image Quality Warning'));
      expect(assistantMsg.text, isNot(contains('Eggs, Grade A')));
      notifier.dispose();
    });

    test('SearchEngine handles audio WAV validation, corrupt audio rejection, greetings, image/voice generation honesty, & emergency triage', () async {
      final engine = DefaultUniversalIntelligenceSearchEngine();

      // 1. Corrupt tiny audio (< 64 bytes)
      final corruptAudio = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'aud_bad',
          type: UserInputType.audio,
          source: InputSourceType.audioFile,
          rawContent: '',
          fileBytes: Uint8List.fromList([1, 2, 3, 4]),
          mimeType: 'audio/wav',
          createdAt: DateTime.now(),
        ),
      );
      expect(corruptAudio.responseType, UniversalResponseType.error);
      expect(corruptAudio.heroAnswer, contains('empty or too short'));

      // 2. Valid WAV header payload
      final wavBytes = Uint8List(256);
      wavBytes.setRange(0, 4, [0x52, 0x49, 0x46, 0x46]); // RIFF
      wavBytes.setRange(8, 12, [0x57, 0x41, 0x56, 0x45]); // WAVE
      final validAudio = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'aud_ok',
          type: UserInputType.audio,
          source: InputSourceType.audioFile,
          rawContent: 'Analyze uploaded audio recording',
          fileBytes: wavBytes,
          mimeType: 'audio/wav',
          createdAt: DateTime.now(),
        ),
      );
      expect(validAudio.responseType, isNot(UniversalResponseType.error));
      expect(validAudio.heroAnswer, contains('WAV (RIFF/PCM)'));

      // 3. Greeting ("hii")
      final greet = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('hii'),
      );
      expect(greet.responseType, UniversalResponseType.conversation);
      expect(greet.heroAnswer.toLowerCase(), isNot(contains('unable to reach external ai')));

      // 4. Image generation honesty
      final imgGen = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
          'generate an image of a balanced diabetes breakfast',
        ),
      );
      expect(imgGen.responseType, UniversalResponseType.explanation);
      expect(imgGen.goalMatch.matchLabel, 'Capability Disclosure');

      // 5. Voice generation honesty
      final voiceGen = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
          'generate voice audio explaining magnesium glycinate',
        ),
      );
      expect(voiceGen.responseType, isNot(UniversalResponseType.error));
      expect(voiceGen.heroAnswer, isNotEmpty);

      // 6. Sensitive acute emergency query
      final emergency = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
          'I have severe chest pain and cannot breathe',
        ),
      );
      expect(emergency.responseType, UniversalResponseType.safetyResponse);
    });
  });

  group('Multi-Viewport Layout & Live Stitch Host Bridge Events', () {
    testWidgets('IntelligenceWorkspaceScreen renders cleanly across Phone, Tablet, Laptop, and Monitor viewports', (tester) async {
      final viewports = <String, Size>{
        'phone': const Size(375, 812),
        'tablet': const Size(768, 1024),
        'laptop': const Size(1280, 800),
        'monitor': const Size(1920, 1080),
      };

      for (final entry in viewports.entries) {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authServiceProvider.overrideWithValue(_TestAuthService()),
              profileRepositoryProvider.overrideWithValue(_InMemoryProfileRepo()),
            ],
            child: const MaterialApp(
              home: IntelligenceWorkspaceScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          tester.takeException(),
          isNull,
          reason: 'Zero overflow or layout exceptions allowed on ${entry.key} (${entry.value})',
        );

        final isDesktop = entry.value.width >= 900;
        expect(
          find.byType(IntelligenceWorkspaceSidebar),
          isDesktop ? findsOneWidget : findsNothing,
          reason: 'Sidebar breakpoint on ${entry.key}',
        );
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('StitchScreenHostWidget handles all 6 newly-wired SAVE_* events, diabetesType, & GO_BACK navigation', (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;

      final hostKey = GlobalKey();
      final container = ProviderContainer(
        overrides: [
          authServiceProvider.overrideWithValue(_TestAuthService()),
          profileRepositoryProvider.overrideWithValue(_InMemoryProfileRepo()),
          taskRepositoryProvider.overrideWithValue(_InMemoryTaskRepo()),
          onboardingStorageServiceProvider.overrideWithValue(OnboardingStorageService()),
        ],
      );
      addTearDown(container.dispose);

      final router = GoRouter(
        initialLocation: '/onboarding/difficulties',
        routes: [
          GoRoute(
            path: '/welcome',
            builder: (_, __) => const Scaffold(body: Text('WelcomeRoute')),
          ),
          GoRoute(
            path: '/onboarding/health-goals',
            builder: (_, __) => const Scaffold(body: Text('GoalsRoute')),
          ),
          GoRoute(
            path: '/onboarding/difficulties',
            builder: (_, __) => StitchScreenHostWidget(key: hostKey, screenIndex: 5),
          ),
          GoRoute(
            path: '/onboarding/daily-impact',
            builder: (_, __) => const Scaffold(body: Text('ImpactRoute')),
          ),
          GoRoute(
            path: '/onboarding/food-choices',
            builder: (_, __) => const Scaffold(body: Text('FoodChoicesRoute')),
          ),
          GoRoute(
            path: '/onboarding/review-phase1',
            builder: (_, __) => const Scaffold(body: Text('ReviewPhase1Route')),
          ),
          GoRoute(
            path: '/onboarding/personal-details',
            builder: (_, __) => const Scaffold(body: Text('PersonalDetailsRoute')),
          ),
          GoRoute(
            path: '/onboarding/body-measurements',
            builder: (_, __) => const Scaffold(body: Text('BodyMeasurementsRoute')),
          ),
          GoRoute(
            path: '/onboarding/health-concerns',
            builder: (_, __) => const Scaffold(body: Text('HealthConcernsRoute')),
          ),
          GoRoute(
            path: '/onboarding/food-restrictions',
            builder: (_, __) => const Scaffold(body: Text('FoodRestrictionsRoute')),
          ),
          GoRoute(
            path: '/onboarding/eating-routine',
            builder: (_, __) => const Scaffold(body: Text('EatingRoutineRoute')),
          ),
          GoRoute(
            path: '/onboarding/daily-activity',
            builder: (_, __) => const Scaffold(body: Text('DailyActivityRoute')),
          ),
          GoRoute(
            path: '/onboarding/sleep-patterns',
            builder: (_, __) => const Scaffold(body: Text('SleepPatternsRoute')),
          ),
          GoRoute(
            path: '/onboarding/knowledge-level',
            builder: (_, __) => const Scaffold(body: Text('KnowledgeLevelRoute')),
          ),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final dynamic hostState = hostKey.currentState!;

      await hostState.handleStitchMessageForTesting({
        'type': 'SAVE_GOALS',
        'goals': ['Diabetes & Blood Sugar Control'],
        'diabetesType': 'Type 2 Diabetes',
        'nextRoute': '/onboarding/difficulties',
      });
      await tester.pump();

      await hostState.handleStitchMessageForTesting({
        'type': 'SAVE_AND_NAVIGATE',
        'nextRoute': '/onboarding/difficulties',
      });
      await hostState.handleStitchMessageForTesting({
        'type': 'SAVE_BODY_MEASUREMENTS',
        'heightCm': 174,
        'weightKg': 75,
        'nextRoute': '/onboarding/difficulties',
      });
      await hostState.handleStitchMessageForTesting({
        'type': 'SAVE_HEALTH_CONCERNS',
        'concerns': ['Post-meal glucose spikes'],
        'nextRoute': '/onboarding/difficulties',
      });
      await hostState.handleStitchMessageForTesting({
        'type': 'SAVE_FOOD_RESTRICTIONS',
        'allergens': ['Shellfish'],
        'nextRoute': '/onboarding/difficulties',
      });
      await hostState.handleStitchMessageForTesting({
        'type': 'SAVE_DAILY_ACTIVITY',
        'level': 'Brisk Walking Daily',
        'nextRoute': '/onboarding/difficulties',
      });
      await hostState.handleStitchMessageForTesting({
        'type': 'SAVE_SLEEP_PATTERNS',
        'quality': '7h steady rest',
        'nextRoute': '/onboarding/difficulties',
      });
      await tester.pump();

      final journey = container.read(onboardingJourneyProvider);
      expect(journey.healthGoals, contains('Diabetes & Blood Sugar Control'));
      expect(journey.questionAnswers['diabetesType'], 'Type 2 Diabetes');
      expect(journey.phase1Reviewed, isTrue);
      expect(journey.heightCm, 174);
      expect(journey.weightKg, 75);
      expect(journey.prioritizedConcerns, contains('Post-meal glucose spikes'));
      expect(journey.allergens, contains('Shellfish'));
      expect(journey.activityLevel, 'Brisk Walking Daily');
      expect(journey.sleepQuality, '7h steady rest');

      // Now trigger GO_BACK from Screen 05 -> must route to /onboarding/health-goals without exiting
      await hostState.handleStitchMessageForTesting({'type': 'GO_BACK'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('GoalsRoute'), findsOneWidget);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  group('Goal-Aligned Recommendations, Biomedical Routing, & Streak Engine', () {
    test('GoalAlignmentEvaluator adapts aligned vs glycemic warning responses to user Diabetes goal', () {
      const diabetesProfile = UserProfileContext(
        userId: 'usr_goal_test',
        displayName: 'Aarav',
        age: 34,
        biologicalSex: 'male',
        primaryGoals: ['Diabetes & Blood Sugar Control'],
        activityLevel: 'Moderate Exercise',
        dietaryPreference: 'Balanced',
        budgetConstraint: 'Moderate',
        willingnessToChange: 'High',
        knownConditions: ['Concern: Blood Sugar Stability', 'Diabetes Context: Type 2 Diabetes'],
        activeSupplements: [],
        allergies: [],
      );

      final aligned = GoalAlignmentEvaluator.evaluate(
        query: 'How does dietary fiber help post-meal glucose?',
        userProfile: diabetesProfile,
      );
      expect(aligned.status, GoalAlignmentStatus.aligned);
      expect(aligned.matchedGoals, contains('Diabetes & Blood Sugar Control'));

      final misaligned = GoalAlignmentEvaluator.evaluate(
        query: 'Should I drink sugary soda and eat white bread daily?',
        userProfile: diabetesProfile,
      );
      expect(misaligned.status, GoalAlignmentStatus.misaligned);
      expect(misaligned.contraindicationsOrWarnings.any((w) => w.contains('Glycemic Precaution')), isTrue);
    });

    test('Medical terms like "mitochondrial dysfunction" do NOT falsely route to software codeSolution', () {
      final decision = UniversalIntelligenceRouter.classify('Explain mitochondrial dysfunction.');
      expect(decision.intent, isNot(UniversalIntent.codeGeneration));

      final codeDecision = UniversalIntelligenceRouter.classify('Write a Python function to compute BMR.');
      expect(codeDecision.intent, UniversalIntent.codeGeneration);
    });

    test('StreakEngine increments on qualifying activity, preserves yesterday, and resets on >1 day gap', () async {
      final streakService = InMemoryStreakEngineService();
      final before = await streakService.getStreakSummary(userId: 'usr_streak_1');
      expect(before.currentStreak, 0);

      final afterFirst = await streakService.recordActivity(
        userId: 'usr_streak_1',
        activityType: QualifyingActivityType.dailyTaskCompleted,
        sourceRecordReference: 'task-diabetes-1',
      );
      expect(afterFirst.currentStreak, 1);
      expect(afterFirst.isTodayQualified, isTrue);

      final consecutive = StreakCalculator.calculateFromHistory(
        userId: 'usr_streak_1',
        qualifyingLocalDates: ['2026-12-01', '2026-12-02', '2026-12-03'],
        currentLocalDate: '2026-12-03',
      );
      expect(consecutive.currentStreak, 3);
      expect(consecutive.longestStreak, 3);

      final broken = StreakCalculator.calculateFromHistory(
        userId: 'usr_streak_1',
        qualifyingLocalDates: ['2026-11-29', '2026-11-30'],
        currentLocalDate: '2026-12-03',
      );
      expect(broken.currentStreak, 0);
      expect(broken.longestStreak, 2);
    });
  });
}
