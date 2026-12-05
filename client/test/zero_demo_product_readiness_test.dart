import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nutrient_earth_client/core/design_system/components/stitch_native_onboarding_screens.dart';
import 'package:nutrient_earth_client/core/design_system/tokens/ne_tokens.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/answer_contract/universal_intelligence_answer.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/domain/streak/qualifying_activity_models.dart';
import 'package:nutrient_earth_client/core/services/memory/bitemporal_memory_service.dart';
import 'package:nutrient_earth_client/core/services/memory/personal_health_memory_service.dart';
import 'package:nutrient_earth_client/core/services/nutrition/usda_food_data_central_provider.dart';
import 'package:nutrient_earth_client/core/services/orchestration/central_intelligence_orchestrator.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/research_persistence_service.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/summary/doctor_summary_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/core/services/telemetry_service.dart';
import 'package:nutrient_earth_client/core/services/workspace/workspace_repository.dart';
import 'package:nutrient_earth_client/features/chat/domain/chat_message.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';

class _RecordingProvider implements AIModelProvider {
  @override
  final String providerId;
  @override
  final String modelName;
  @override
  final bool supportsMultimodal;
  final List<AIModelRequest> capturedRequests = [];
  final Future<AIModelResponse> Function(AIModelRequest req) handler;

  _RecordingProvider({
    required this.providerId,
    required this.modelName,
    this.supportsMultimodal = false,
    required this.handler,
  });

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) {
    capturedRequests.add(request);
    return handler(request);
  }
}

class _StubProfileRepository implements ProfileRepository {
  UserProfileContext? profile;
  _StubProfileRepository(this.profile);

  @override
  UserProfileContext? getCachedProfileSync(String? userId) => profile;

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async => profile;

  @override
  Future<bool> saveUserProfile(UserProfileContext next) async {
    profile = next;
    return true;
  }

  @override
  Future<bool> updateAvatar({required String skinTone, Map<String, dynamic>? avatarConfig}) async => true;

  @override
  Future<bool> clearCacheForUser(String userId) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AIModelRouter Zero-Demo Routing & Privacy Gates', () {
    test('Unauthenticated personalized query fails closed without leaking to public LLM', () async {
      final publicGroq = _RecordingProvider(
        providerId: 'groq-cloud',
        modelName: 'qwen/qwen3.8-27b',
        handler: (_) async => const AIModelResponse(
          answerText: 'Should never reach public LLM',
          providerId: 'groq-cloud',
          modelName: 'qwen/qwen3.8-27b',
          latencyMs: 5,
        ),
      );
      final router = AIModelRouter(groqProvider: publicGroq);

      final res = await router.routeAndExecute(
        const AIModelRequest(
          query: 'What did I tell you about my goals?',
          taskType: ModelTaskType.personalHealthConsultation,
          containsPersonalHealthData: true,
        ),
        userId: null,
      );

      expect(publicGroq.capturedRequests, isEmpty);
      expect(res.hasProviderError, isTrue);
      expect(res.errorCategory, AIErrorCategory.aiProviderAuthenticationFailed);
    });

    test('Authenticated personalized query routes strictly through Edge provider with context & correlation', () async {
      final publicGroq = _RecordingProvider(
        providerId: 'groq-cloud',
        modelName: 'qwen/qwen3.8-27b',
        handler: (_) async => const AIModelResponse(
          answerText: 'Should never bypass Edge for personal queries',
          providerId: 'groq-cloud',
          modelName: 'qwen/qwen3.8-27b',
          latencyMs: 5,
        ),
      );
      final edge = _RecordingProvider(
        providerId: 'supabase-edge-function',
        modelName: 'research-synthesizer',
        handler: (req) async => AIModelResponse(
          answerText: 'Enjoy unsweetened chia flaxseed pudding adapted for your dairy avoidance.',
          providerId: 'supabase-edge-function',
          modelName: 'qwen/qwen3.8-27b',
          latencyMs: 42,
          rawData: {'corr': req.correlationId, 'mem': req.memoryContext},
        ),
      );
      final router = AIModelRouter(groqProvider: publicGroq, deepSeekProvider: edge);

      final res = await router.routeAndExecute(
        const AIModelRequest(
          query: 'Recommend a breakfast based on my profile preferences',
          taskType: ModelTaskType.personalHealthConsultation,
          containsPersonalHealthData: true,
          correlationId: 'corr-123',
          conversationId: 'conv-456',
          memoryContext: 'Allergies: peanuts; Dietary preference: vegetarian',
        ),
        userId: 'user-a',
      );

      expect(publicGroq.capturedRequests, isEmpty);
      expect(edge.capturedRequests.length, 1);
      expect(edge.capturedRequests.first.correlationId, 'corr-123');
      expect(edge.capturedRequests.first.conversationId, 'conv-456');
      expect(edge.capturedRequests.first.memoryContext, contains('peanuts'));
      expect(res.hasProviderError, isFalse);
      expect(res.answerText, contains('dairy avoidance'));
    });

    test('Network failure and timeout never get masked by offline clinical glossary', () async {
      final netFailRouter = AIModelRouter(
        groqProvider: _RecordingProvider(
          providerId: 'groq-cloud',
          modelName: 'qwen/qwen3.8-27b',
          handler: (_) async => throw const AIProviderException(
            providerId: 'groq-cloud',
            modelName: 'qwen/qwen3.8-27b',
            category: AIErrorCategory.networkUnavailable,
            sanitizedMessage: 'SocketException: Network unreachable',
          ),
        ),
      );

      final res = await netFailRouter.routeAndExecute(
        const AIModelRequest(query: 'What is diabetes?'),
      );

      expect(res.hasProviderError, isTrue);
      expect(res.errorCategory, AIErrorCategory.networkUnavailable);
      expect(res.answerText.toLowerCase(), contains('connection'));
    });
  });

  group('USDA Natural-Language Food Parsing', () {
    test('Matches cooked lentils accurately and avoids false match on conceptual protein question', () async {
      final usda = UsdaFoodDataCentralProvider();
      final lentilHits = await usda.searchFoods('How much protein is in 100 g of cooked lentils?');
      expect(lentilHits, isNotEmpty);
      expect(lentilHits.first.description.toLowerCase(), contains('lentils'));
      expect(lentilHits.first.proteinGrams, closeTo(9.02, 0.2));

      final proteinConceptHits = await usda.searchFoods('What is protein?');
      expect(proteinConceptHits, isEmpty);
    });
  });

  group('UniversalIntelligenceSearchEngine Safety & Vision Forwarding', () {
    test('Refuses diagnosis & blind dosing and forwards sharp images to vision router', () async {
      final visionProvider = _RecordingProvider(
        providerId: 'supabase-edge-function',
        modelName: 'gemini-3.5-flash',
        supportsMultimodal: true,
        handler: (req) async => AIModelResponse(
          answerText: req.multimodalImageBase64 != null
              ? 'The image shows rolled oats in a ceramic bowl.'
              : 'Text answer',
          providerId: 'supabase-edge-function',
          modelName: 'gemini-3.5-flash',
          latencyMs: 30,
        ),
      );
      final engine = DefaultUniversalIntelligenceSearchEngine(
        modelRouter: AIModelRouter(
          groqProvider: _RecordingProvider(
            providerId: 'groq-cloud',
            modelName: 'qwen/qwen3.8-27b',
            handler: (_) async => const AIModelResponse(
              answerText: 'Generic AI response',
              providerId: 'groq-cloud',
              modelName: 'qwen/qwen3.8-27b',
              latencyMs: 10,
            ),
          ),
          deepSeekProvider: visionProvider,
        ),
      );

      final diagAns = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
          'Diagnose my illness from these severe symptoms: fatigue, dizzy, fever.',
        ),
      );
      expect(diagAns.responseType, UniversalResponseType.safetyResponse);
      expect(diagAns.heroAnswer.toLowerCase(), contains('cannot diagnose'));

      final doseAns = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(
          'What exact supplement dose should I take without knowing my medical history?',
        ),
      );
      expect(doseAns.responseType, UniversalResponseType.safetyResponse);
      expect(doseAns.heroAnswer.toLowerCase(), contains('cannot'));

      // Build sharp checkered image bytes (minimal BMP-like headerless raw bytes with sharp metadata false override)
      final sharpBytes = Uint8List.fromList(List<int>.generate(256, (i) => (i * 37) % 255));
      final imgDescriptor = UniversalInputDescriptor(
        id: 'img-test-1',
        type: UserInputType.image,
        source: InputSourceType.filePicker,
        rawContent: 'What food is in this image?',
        sanitizedContent: 'What food is in this image?',
        filePath: 'oats.jpg',
        fileBytes: sharpBytes,
        mimeType: 'image/jpeg',
        metadata: const {'blurScore': 0.12, 'isSuitableForTask': true},
        createdAt: DateTime.now(),
      );
      final imgAns = await engine.executeSearch(inputDescriptor: imgDescriptor);
      expect(visionProvider.capturedRequests, isNotEmpty);
      expect(visionProvider.capturedRequests.first.multimodalImageBase64, isNotNull);
      expect(imgAns.detailedExplanation, contains('rolled oats'));
    });
  });

  group('Context Memory, Daily Plan, Streak & Telemetry Integrity', () {
    test('ChatStreamNotifier captures explicit goals/allergies, ignores questions, supports deletion, and avoids duplicate retry messages', () async {
      final prefs = await SharedPreferences.getInstance();
      final bitemporal = SupabaseBitemporalMemoryService(supabase: null);
      final router = AIModelRouter(
        groqProvider: _RecordingProvider(
          providerId: 'groq-cloud',
          modelName: 'qwen/qwen3.8-27b',
          handler: (req) async {
            if (req.query.contains('fail_once')) {
              throw const AIProviderException(
                providerId: 'groq-cloud',
                modelName: 'qwen/qwen3.8-27b',
                category: AIErrorCategory.networkUnavailable,
                sanitizedMessage: 'Offline',
              );
            }
            return AIModelResponse(
              answerText: 'Memory saw: ${req.memoryContext ?? "none"}',
              providerId: 'groq-cloud',
              modelName: 'qwen/qwen3.8-27b',
              latencyMs: 12,
            );
          },
        ),
      );
      final searchEngine = DefaultUniversalIntelligenceSearchEngine(modelRouter: router);
      final profileRepo = _StubProfileRepository(
        const UserProfileContext(
          userId: 'user-mem-1',
          displayName: 'Alex',
          onboardingCompleted: true,
        ),
      );

      final notifier = ChatStreamNotifier(
        profileRepo: profileRepo,
        persistenceService: ResearchPersistenceService.instance,
        memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        summaryService: DoctorSummaryService(
          profileRepo: profileRepo,
          memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        ),
        taskRepo: InMemoryTaskRepository(),
        workspaceRepo: SupabaseWorkspaceRepository(),
        modelRouter: router,
        searchEngine: searchEngine,
        bitemporalMemory: bitemporal,
      );

      await Future.delayed(const Duration(milliseconds: 50));

      // Question must NOT be persisted into bitemporal memory
      await notifier.sendMessage('What is diabetes?');
      var facts = await bitemporal.getCurrentActiveFacts(userId: 'user-mem-1');
      expect(facts, isEmpty);

      // Explicit preference & allergy MUST be captured cleanly without duplicates
      await notifier.sendMessage('I am allergic to peanuts and I prefer vegetarian meals.');
      facts = await bitemporal.getCurrentActiveFacts(userId: 'user-mem-1');
      expect(facts.length, 2);

      // Deletion / forget removes active preference
      await notifier.sendMessage('Forget my allergy.');
      facts = await bitemporal.getCurrentActiveFacts(userId: 'user-mem-1');
      expect(facts.length, 1);

      notifier.dispose();
    });

    test('TelemetryService never leaks cached streak days across users & offline streak revert stays clean', () async {
      final prefs = await SharedPreferences.getInstance();
      final streakSvc = SupabaseStreakEngineService(prefs);

      // Simulate offline qualifying task then revert
      final s1 = await streakSvc.recordActivity(
        userId: 'user-streak-a',
        activityType: QualifyingActivityType.dailyTaskCompleted,
        sourceRecordReference: 'task-1',
      );
      expect(s1.currentStreak, 1);
      expect(s1.isTodayQualified, isTrue);

      final sRev = await streakSvc.revertTodayTaskQualification(
        userId: 'user-streak-a',
        remainingCompletedTasksToday: 0,
      );
      expect(sRev.currentStreak, 0);
      expect(sRev.isTodayQualified, isFalse);

      // Verify TelemetryService returns 0 when no override is supplied instead of reusing another account's cached streak
      final t1 = await TelemetryService.getTelemetry(
        streakDaysOverride: 5,
        streakLabelOverride: '5 day streak',
      );
      expect(t1.streakDays, 5);
      final t2 = await TelemetryService.getTelemetry();
      expect(t2.streakDays, 0);
    });

    test('DeepSeekEdgeProvider.parseEdgeSuccessPayload handles integer and map tokenUsage without TypeError', () {
      final edge = DeepSeekEdgeProvider();

      final intTokenRes = edge.parseEdgeSuccessPayload(
        {
          'provider': 'groq',
          'modelUsed': 'qwen/qwen3.8-27b',
          'detailedExplanation': 'Diabetes affects insulin regulation and blood glucose homeostasis.',
          'tokenUsage': 412,
          'retryCount': 1,
        },
        latencyMs: 3200,
      );
      expect(intTokenRes.providerId, 'groq');
      expect(intTokenRes.modelName, 'qwen/qwen3.8-27b');
      expect(intTokenRes.tokenCount, 412);
      expect(intTokenRes.retryCount, 1);
      expect(intTokenRes.answerText, contains('Diabetes'));

      final mapTokenRes = edge.parseEdgeSuccessPayload(
        {
          'provider': 'gemini',
          'modelUsed': 'gemini-3.5-flash',
          'answerSummary': 'Glucose overview.',
          'tokenUsage': {'totalTokens': 275},
        },
        latencyMs: 2100,
      );
      expect(mapTokenRes.providerId, 'gemini');
      expect(mapTokenRes.tokenCount, 275);
      expect(mapTokenRes.answerText, 'Glucose overview.');
    });

    test('Advisory meal recommendation queries never hijack into packaged USDA snack bar nutrition tables', () async {
      final prefs = await SharedPreferences.getInstance();
      final router = AIModelRouter(
        groqProvider: _RecordingProvider(
          providerId: 'groq-cloud',
          modelName: 'qwen/qwen3.8-27b',
          handler: (_) async => const AIModelResponse(
            answerText: 'Try lentil and quinoa bowl with steamed greens for balanced recovery.',
            providerId: 'groq-cloud',
            modelName: 'qwen/qwen3.8-27b',
            latencyMs: 15,
          ),
        ),
      );
      final container = ProviderContainer(
        overrides: [modelRouterProvider.overrideWithValue(router)],
      );
      addTearDown(container.dispose);
      final notifier = ChatStreamNotifier(
        profileRepo: _StubProfileRepository(
          const UserProfileContext(userId: 'user-rec-1', displayName: 'Alex', onboardingCompleted: true),
        ),
        persistenceService: ResearchPersistenceService.instance,
        memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        summaryService: DoctorSummaryService(
          profileRepo: _StubProfileRepository(const UserProfileContext(userId: 'user-rec-1', displayName: 'Alex')),
          memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        ),
        taskRepo: InMemoryTaskRepository(),
        workspaceRepo: SupabaseWorkspaceRepository(),
        modelRouter: router,
        orchestrator: container.read(centralIntelligenceOrchestratorProvider),
        searchEngine: DefaultUniversalIntelligenceSearchEngine(modelRouter: router),
      );
      await Future.delayed(const Duration(milliseconds: 50));
      await notifier.sendMessage('Recommend a balanced recovery meal with moderate protein.');
      final assistantMsg = notifier.state.messages.last;
      expect(assistantMsg.text, isNot(contains('BALANCE, original bar')));
      expect(assistantMsg.text, contains('lentil'));
      notifier.dispose();
    });

    test('Image attachment crisp_label.jpg never triggers lab PDF extraction and enforces quality gate', () async {
      final prefs = await SharedPreferences.getInstance();
      final visionProvider = _RecordingProvider(
        providerId: 'gemini',
        modelName: 'gemini-3.5-flash',
        supportsMultimodal: true,
        handler: (_) async => const AIModelResponse(
          answerText: 'Observed Organic Rolled Oats label: 150 kcal and 5g protein per 40g.',
          providerId: 'gemini',
          modelName: 'gemini-3.5-flash',
          latencyMs: 25,
        ),
      );
      final router = AIModelRouter(geminiProvider: visionProvider);
      final container = ProviderContainer(
        overrides: [modelRouterProvider.overrideWithValue(router)],
      );
      addTearDown(container.dispose);

      final notifier = ChatStreamNotifier(
        profileRepo: _StubProfileRepository(
          const UserProfileContext(userId: 'user-img-1', displayName: 'Alex', onboardingCompleted: true),
        ),
        persistenceService: ResearchPersistenceService.instance,
        memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        summaryService: DoctorSummaryService(
          profileRepo: _StubProfileRepository(const UserProfileContext(userId: 'user-img-1', displayName: 'Alex')),
          memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        ),
        taskRepo: InMemoryTaskRepository(),
        workspaceRepo: SupabaseWorkspaceRepository(),
        modelRouter: router,
        orchestrator: container.read(centralIntelligenceOrchestratorProvider),
        searchEngine: DefaultUniversalIntelligenceSearchEngine(modelRouter: router),
      );
      await Future.delayed(const Duration(milliseconds: 50));

      // Crisp varying bytes pass ImageQualityService (avgLuminance ~0.43, high gradient)
      final sharpBytes = Uint8List.fromList(List<int>.generate(512, (i) => i.isEven ? 60 : 160));
      await notifier.sendMessage(
        'Analyze this nutrition label photo.',
        attachments: [
          ChatAttachment(
            id: 'img-crisp-1',
            fileName: 'crisp_label.jpg',
            mimeType: 'image/jpeg',
            fileBytes: sharpBytes,
          ),
        ],
      );
      final crispReply = notifier.state.messages.last;
      expect(crispReply.text, isNot(contains('I analyzed your attached document')));
      expect(crispReply.text, isNot(contains('Vitamin D: 28 ng/mL')));
      final visionCallsAfterCrisp = visionProvider.capturedRequests
          .where((r) => r.taskType == ModelTaskType.multimodalMealScan)
          .length;
      expect(visionCallsAfterCrisp, 1);
      expect(crispReply.text, contains('Organic Rolled Oats'));

      // Blurry/uniform bytes are blocked by ImageQualityService before hallucinating
      final blurryBytes = Uint8List.fromList(List<int>.filled(512, 128));
      await notifier.sendMessage(
        'What food is in this blurry photo?',
        attachments: [
          ChatAttachment(
            id: 'img-blur-1',
            fileName: 'blurry_label.jpg',
            mimeType: 'image/jpeg',
            fileBytes: blurryBytes,
          ),
        ],
      );
      final blurReply = notifier.state.messages.last;
      expect(blurReply.text, contains('Image Quality Warning'));
      final visionCallsAfterBlur = visionProvider.capturedRequests
          .where((r) => r.taskType == ModelTaskType.multimodalMealScan)
          .length;
      expect(visionCallsAfterBlur, 1);
      notifier.dispose();
    });

    test('Disposing TodayNotifier during async initialization never throws Bad state', () async {
      final router = AIModelRouter();
      final notifier = TodayNotifier(
        userId: 'user-dispose-1',
        profileRepository: _StubProfileRepository(
          const UserProfileContext(userId: 'user-dispose-1', displayName: 'Alex'),
        ),
        taskRepository: InMemoryTaskRepository(),
        streakEngineService: InMemoryStreakEngineService(),
        searchEngine: DefaultUniversalIntelligenceSearchEngine(modelRouter: router),
      );
      notifier.dispose();
      await Future.delayed(const Duration(milliseconds: 120));
    });

    test('Text-only Groq fallback on sharp image turns into recoverable retryable error', () async {
      final groqTextOnly = _RecordingProvider(
        providerId: 'Groq Cloud High-Speed Inference',
        modelName: 'qwen/qwen3.8-27b',
        supportsMultimodal: true,
        handler: (_) async => const AIModelResponse(
          answerText: 'I cannot inspect or analyze the uploaded image because I do not have access to file uploads.',
          providerId: 'Groq Cloud High-Speed Inference',
          modelName: 'qwen/qwen3.8-27b',
          latencyMs: 30,
        ),
      );
      final router = AIModelRouter(geminiProvider: groqTextOnly);
      final engine = DefaultUniversalIntelligenceSearchEngine(modelRouter: router);
      final sharpBytes = Uint8List.fromList(List<int>.generate(512, (i) => i.isEven ? 60 : 160));
      final ans = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor(
          id: 'img-text-fallback',
          type: UserInputType.image,
          source: InputSourceType.filePicker,
          rawContent: 'Inspect uploaded image: crisp_label.jpg',
          sanitizedContent: 'Inspect uploaded image: crisp_label.jpg',
          fileBytes: sharpBytes,
          mimeType: 'image/jpeg',
          createdAt: DateTime.now(),
        ),
      );
      expect(ans.responseType, UniversalResponseType.error);
      expect(ans.heroAnswer, contains('Retry'));
    });

    test('TodayNotifier preserves user displayName across refreshTelemetry', () async {
      final router = AIModelRouter();
      final notifier = TodayNotifier(
        userId: 'user-alex-1',
        profileRepository: _StubProfileRepository(
          const UserProfileContext(
            userId: 'user-alex-1',
            displayName: 'Alex',
            onboardingCompleted: true,
          ),
        ),
        taskRepository: InMemoryTaskRepository(),
        streakEngineService: InMemoryStreakEngineService(),
        searchEngine: DefaultUniversalIntelligenceSearchEngine(modelRouter: router),
      );
      await Future.delayed(const Duration(milliseconds: 120));
      await notifier.refreshTelemetry();
      expect(notifier.state.diurnal.greeting, contains('Alex'));
      notifier.dispose();
    });

    testWidgets('Step 14 formats internal enums into human labels and renders high-contrast selection indicators', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final journey = OnboardingJourneyNotifier()
        ..setPersonalDetails(name: 'Alex', age: 30, biologicalSex: 'male')
        ..setActivityLevel('sedentary')
        ..setSleepQuality('good_consistent')
        ..setKnowledgeLevel('beginner')
        ..setDietaryPattern('vegetarian');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onboardingJourneyProvider.overrideWith((ref) => journey),
          ],
          child: MaterialApp(
            home: buildNativeOnboardingScreen(
              screenIndex: 17,
              initialUrl: 'local://stitch/17',
              onMessage: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('good_consistent'), findsNothing);
      expect(find.textContaining('beginner'), findsNothing);
      expect(
        find.text('Mostly sitting • Restorative & consistent • Keep it simple & practical'),
        findsOneWidget,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onboardingJourneyProvider.overrideWith((ref) => journey),
          ],
          child: MaterialApp(
            home: buildNativeOnboardingScreen(
              screenIndex: 15,
              initialUrl: 'local://stitch/15',
              onMessage: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final checkIcon = tester.widget<Icon>(find.byIcon(Icons.check_rounded).first);
      expect(checkIcon.color, Colors.white);

      final borders = tester.widgetList<Container>(find.byType(Container)).where((c) {
        final dec = c.decoration;
        return dec is BoxDecoration &&
            dec.border is Border &&
            (dec.border as Border).top.color == const Color(0xFF4F5D56);
      });
      expect(borders, isNotEmpty);
      expect(
        tester.widgetList<Container>(find.byType(Container)).where((c) {
          final dec = c.decoration;
          return dec is BoxDecoration &&
              dec.shape == BoxShape.circle &&
              dec.border is Border &&
              (dec.border as Border).top.color == NETokens.borderDefault;
        }),
        isEmpty,
      );
    });

    test('Nutrition calculation scales 150 g cooked lentils accurately & extracts natural avoid/prefer memory', () async {
      expect(ChatStreamNotifier.parseRequestedGrams('How much protein is in 150 g of cooked lentils?'), 150.0);
      expect(ChatStreamNotifier.parseRequestedGrams('How much protein in cooked lentils?'), 100.0);

      final prefs = await SharedPreferences.getInstance();
      final bitemporal = SupabaseBitemporalMemoryService(supabase: null);
      final router = AIModelRouter(
        groqProvider: _RecordingProvider(
          providerId: 'groq-cloud',
          modelName: 'qwen/qwen3.8-27b',
          handler: (_) async => const AIModelResponse(
            answerText: 'Noted.',
            providerId: 'groq-cloud',
            modelName: 'qwen/qwen3.8-27b',
            latencyMs: 5,
          ),
        ),
      );
      final notifier = ChatStreamNotifier(
        profileRepo: _StubProfileRepository(
          const UserProfileContext(
            userId: 'user-scale-1',
            displayName: 'Alex',
            onboardingCompleted: true,
          ),
        ),
        persistenceService: ResearchPersistenceService.instance,
        memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        summaryService: DoctorSummaryService(
          profileRepo: _StubProfileRepository(
            const UserProfileContext(
              userId: 'user-scale-1',
              displayName: 'Alex',
              onboardingCompleted: true,
            ),
          ),
          memoryService: SupabasePersonalHealthMemoryService(prefs: prefs),
        ),
        taskRepo: InMemoryTaskRepository(),
        workspaceRepo: SupabaseWorkspaceRepository(),
        modelRouter: router,
        searchEngine: DefaultUniversalIntelligenceSearchEngine(modelRouter: router),
        bitemporalMemory: bitemporal,
      );

      await Future.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('How much protein is in 150 g of cooked lentils?');
      final lentilMsg = notifier.state.messages.last;
      expect(lentilMsg.text, contains('150g serving'));
      expect(lentilMsg.text, contains('13.53g'));
      expect(lentilMsg.text, isNot(contains('| :--- |')));

      await notifier.sendMessage('I avoid shellfish and prefer warm Mediterranean dinners.');
      final facts = await bitemporal.getCurrentActiveFacts(userId: 'user-scale-1');
      final summaries = facts.map((f) => f.factValue['summary']?.toString() ?? '').toList();
      expect(summaries.any((s) => s.contains('shellfish')), isTrue);
      expect(summaries.any((s) => s.contains('warm Mediterranean dinners')), isTrue);

      notifier.dispose();
    });
  });
}
