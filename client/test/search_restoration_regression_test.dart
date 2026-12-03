import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/ai_gateway_diagnostics.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/answer_contract/response_content_block.dart';
import 'package:nutrient_earth_client/core/domain/answer_contract/universal_intelligence_answer.dart';
import 'package:nutrient_earth_client/core/domain/evidence/scientific_evidence_contract.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/domain/orchestration/universal_intelligence_router.dart';
import 'package:nutrient_earth_client/core/domain/personalization/goal_alignment_evaluator.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_acquisition_registry.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_ayush_client.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_europe_pmc_client.dart';
import 'package:nutrient_earth_client/core/services/acquisition/direct_openalex_client.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/research_persistence_service.dart';
import 'package:nutrient_earth_client/core/services/research_pipeline_service.dart';
import 'package:nutrient_earth_client/core/services/search/response_relevance_gate.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/research_result_modal.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:nutrient_earth_client/core/services/summary/doctor_summary_service.dart';
import 'package:nutrient_earth_client/core/services/memory/personal_health_memory_service.dart';

class _StubAIProvider implements AIModelProvider {
  @override
  final String providerId;
  @override
  final String modelName;
  @override
  final bool supportsMultimodal;
  final Future<AIModelResponse> Function(AIModelRequest req) _handler;

  _StubAIProvider({
    required this.providerId,
    this.modelName = 'test-model',
    this.supportsMultimodal = false,
    required Future<AIModelResponse> Function(AIModelRequest req) handler,
  }) : _handler = handler;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) => _handler(request);
}

class _DelayedFakeSearchEngine implements UniversalIntelligenceSearchEngine {
  int callCount = 0;
  final Duration delay;

  _DelayedFakeSearchEngine({this.delay = const Duration(milliseconds: 120)});

  @override
  Future<UniversalIntelligenceAnswer> executeSearch({
    required UniversalInputDescriptor inputDescriptor,
    String? conversationSessionId,
    userProfile,
    List<ConversationTurn> conversationHistory = const [],
  }) async {
    callCount++;
    await Future<void>.delayed(delay);
    return UniversalIntelligenceAnswer(
      referenceId: 'MOCK-$callCount',
      detectedInputType: inputDescriptor.inputType,
      responseType: UniversalResponseType.explanation,
      query: inputDescriptor.rawPayload,
      heroAnswer: 'Answered ${inputDescriptor.rawPayload}',
      recommendation: 'Keep going.',
      detailedExplanation: 'Detailed answer for ${inputDescriptor.rawPayload}',
      goalMatch: const GoalMatchIndicator(
        status: GoalAlignmentStatus.neutral,
        matchLabel: 'Test',
        rationale: 'Test',
      ),
      evidence: const EvidenceProvenanceContainer.empty(),
      practicalSteps: const [],
      uncertaintyDisclaimer: '',
    );
  }
}

void main() {
  setUp(() {
    AIDiagnosticsRecorder.instance.clear();
  });

  group('Phase 15 Regression Suite — Error Classification & Diagnostics', () {
    test('Classifies HTTP status codes and sanitizes secrets in diagnostics', () {
      expect(AIProviderException.classifyHttpStatus(401), AIErrorCategory.aiProviderAuthenticationFailed);
      expect(AIProviderException.classifyHttpStatus(403), AIErrorCategory.aiProviderAuthenticationFailed);
      expect(AIProviderException.classifyHttpStatus(429), AIErrorCategory.aiProviderRateLimited);
      expect(AIProviderException.classifyHttpStatus(404), AIErrorCategory.aiProviderUnavailable);
      expect(AIProviderException.classifyHttpStatus(503), AIErrorCategory.aiProviderUnavailable);
      expect(AIProviderException.classifyHttpStatus(504), AIErrorCategory.aiRequestTimeout);
      expect(AIProviderException.classifyException(TimeoutException('timed out')), AIErrorCategory.aiRequestTimeout);
      expect(AIProviderException.classifyException(const SocketException('Failed host lookup')), AIErrorCategory.networkUnavailable);

      final scrubbed = AIProviderException.sanitizeErrorText(
        'Bearer gsk_secretToken123 failed at key=AIzaFakeSecretKey999 with sk-openrouter-abc',
      );
      expect(scrubbed, isNot(contains('gsk_secretToken123')));
      expect(scrubbed, isNot(contains('AIzaFakeSecretKey999')));
      expect(scrubbed, isNot(contains('sk-openrouter-abc')));
      expect(scrubbed, contains('Bearer [REDACTED]'));
      expect(scrubbed, contains('key=[REDACTED]'));
      expect(scrubbed, contains('[REDACTED_KEY]'));
    });

    test('AIModelRouter records RequestDiagnosticTrace on failure and surfaces accurate category', () async {
      final authFailRouter = AIModelRouter(
        groqProvider: _StubAIProvider(
          providerId: 'groq-cloud',
          handler: (_) async => throw const AIProviderException(
            providerId: 'groq-cloud',
            modelName: 'qwen/qwen3.8-27b',
            category: AIErrorCategory.aiProviderRateLimited,
            httpStatus: 429,
            sanitizedMessage: 'Rate limit reached (Bearer gsk_secretXYZ)',
          ),
        ),
        geminiProvider: _StubAIProvider(
          providerId: 'google-gemini',
          handler: (_) async => throw const AIProviderException(
            providerId: 'google-gemini',
            modelName: 'gemini-3.5-flash-lite',
            category: AIErrorCategory.aiRequestTimeout,
            httpStatus: 504,
            sanitizedMessage: 'Gateway timeout',
          ),
        ),
        openRouterProvider: _StubAIProvider(
          providerId: 'openrouter',
          handler: (_) async => throw const AIProviderException(
            providerId: 'openrouter',
            modelName: 'meta-llama/llama-3.3-70b-instruct',
            category: AIErrorCategory.aiProviderAuthenticationFailed,
            httpStatus: 401,
            sanitizedMessage: 'Invalid key',
          ),
        ),
        deepSeekProvider: _StubAIProvider(
          providerId: 'supabase-edge-function',
          handler: (_) async => throw const AIProviderException(
            providerId: 'supabase-edge-function',
            modelName: 'research-synthesizer',
            category: AIErrorCategory.aiProviderUnavailable,
            httpStatus: 404,
            sanitizedMessage: 'NOT_FOUND',
          ),
        ),
      );

      final res = await authFailRouter.routeAndExecute(
        const AIModelRequest(query: 'Explain dietary fibre', taskType: ModelTaskType.generalScientificResearch),
      );

      expect(res.hasProviderError, isTrue);
      expect(res.errorCategory, isNot(AIErrorCategory.none));

      final trace = AIDiagnosticsRecorder.instance.latestTrace;
      expect(trace, isNotNull);
      expect(trace!.attempts.length, 4);
      final summary = trace.toFormattedSummary();
      expect(summary, contains('groq-cloud'));
      expect(summary, contains('429'));
      expect(summary, isNot(contains('gsk_secretXYZ')));
    });
  });

  group('Phase 15 Regression Suite — Duplicate Suppression & Error UI Guard', () {
    test('ResponseRelevanceGate never duplicates error messages and strips fake suggestion chips', () {
      const errorMsg = 'The AI service is temporarily busy. Please try again shortly.';
      final rawError = UniversalIntelligenceAnswer(
        referenceId: 'ERR-1',
        detectedInputType: UserInputType.text,
        responseType: UniversalResponseType.error,
        query: 'What is diabetes?',
        heroAnswer: errorMsg,
        recommendation: 'Retry',
        detailedExplanation: errorMsg,
        goalMatch: const GoalMatchIndicator(
          status: GoalAlignmentStatus.insufficientInformation,
          matchLabel: 'Service Notice',
          rationale: 'Unavailable',
        ),
        evidence: const EvidenceProvenanceContainer.empty(),
        practicalSteps: const ['Suggested bogus step'],
        uncertaintyDisclaimer: 'Bogus disclaimer',
        blocks: const [
          TextBlock(content: errorMsg, calloutType: TextCalloutType.warning),
          InteractiveSuggestionsBlock(promptChips: ['Suggested Question?']),
        ],
      );

      final sanitized = ResponseRelevanceGate.validateAndSanitize(
        query: 'What is diabetes?',
        routing: UniversalIntelligenceRouter.classify('What is diabetes?'),
        rawAnswer: rawError,
      );

      expect(sanitized.responseType, UniversalResponseType.error);
      expect(sanitized.heroAnswer, errorMsg);
      expect(sanitized.detailedExplanation, isEmpty);
      expect(sanitized.blocks.length, 1);
      expect(sanitized.blocks.whereType<InteractiveSuggestionsBlock>(), isEmpty);

      final legacy = ResearchAnswer.fromUniversalAnswer(sanitized);
      expect(legacy.answerSummary, errorMsg);
    });

    testWidgets('ResearchResultModal renders error once, shows Retry button & Diagnostics dialog', (tester) async {
      bool retried = false;
      const errText = 'The AI service could not authenticate. Please contact support or check service configuration.';

      final trace = RequestDiagnosticTrace(
        requestId: 'REQ-TEST-1',
        timestamp: DateTime.utc(2026, 12, 3, 12, 0),
        selectedCapability: 'generalScientificResearch',
        provider: 'groq-cloud',
        model: 'qwen/qwen3.8-27b',
        apiStatus: 'FAILED',
        httpStatus: 401,
        latencyMs: 120,
        finalOutcome: 'FAILED',
        errorCategory: AIErrorCategory.aiProviderAuthenticationFailed,
      );
      AIDiagnosticsRecorder.instance.record(trace);

      final answer = ResearchAnswer.fromUniversalAnswer(
        UniversalIntelligenceAnswer(
          referenceId: 'ERR-UI-1',
          detectedInputType: UserInputType.text,
          responseType: UniversalResponseType.error,
          query: 'What is diabetes?',
          heroAnswer: errText,
          recommendation: 'Retry',
          detailedExplanation: '',
          goalMatch: const GoalMatchIndicator(
            status: GoalAlignmentStatus.insufficientInformation,
            matchLabel: 'Service Notice',
            rationale: 'Auth failed',
          ),
          evidence: const EvidenceProvenanceContainer.empty(),
          practicalSteps: const [],
          uncertaintyDisclaimer: '',
          blocks: const [
            TextBlock(content: errText, calloutType: TextCalloutType.warning),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  ResearchResultModal.show(
                    context,
                    answer,
                    onRetry: () => retried = true,
                  );
                },
                child: const Text('Open Modal'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Modal'));
      await tester.pumpAndSettle();

      // Error message shown strictly once, no fake suggestion chips
      expect(find.text(errText), findsOneWidget);
      expect(find.text('Is cast iron safe for acidic food?'), findsNothing);
      expect(find.text('Retry Inquiry'), findsOneWidget);

      // Diagnostics button opens trace modal
      await tester.tap(find.byTooltip('Request diagnostics'));
      await tester.pumpAndSettle();
      expect(find.text('Developer Request Diagnostics'), findsOneWidget);
      expect(find.textContaining('REQ-TEST-1'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Retry pops modal and invokes callback
      await tester.tap(find.text('Retry Inquiry'));
      await tester.pumpAndSettle();
      expect(retried, isTrue);
    });
  });

  group('Phase 15 Regression Suite — Real Routing, Comparisons, AYUSH & Literature', () {
    test('Non-curated comparison avoids Option A/B template and uses live AI router', () async {
      final router = AIModelRouter(
        groqProvider: _StubAIProvider(
          providerId: 'groq-cloud',
          handler: (req) async => const AIModelResponse(
            answerText: 'Brown rice retains the bran and germ layers with ~3.5g fiber per cup cooked, whereas white rice is milled and polished.',
            providerId: 'groq-cloud',
            modelName: 'qwen/qwen3.8-27b',
            latencyMs: 50,
            isFallback: false,
          ),
        ),
      );

      final engine = DefaultUniversalIntelligenceSearchEngine(modelRouter: router);
      final res = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('Compare brown rice and white rice.'),
      );

      expect(res.responseType, UniversalResponseType.comparison);
      expect(res.detailedExplanation, contains('bran and germ'));
      expect(res.detailedExplanation, isNot(contains('Option A')));
      expect(res.heroAnswer, isNot(contains('Rapid physiological uptake')));
    });

    test('DirectAyushClient parses valid AYUSH JSON/HTML payload and detects outage cleanly', () async {
      final mockHttp = MockClient((request) async {
        expect(request.url.toString(), contains('getFilter_Search_data'));
        return http.Response(
          jsonEncode([
            {
              'id': 10,
              'arp_id': '1710',
              'artid': '19655',
              'system': 'Ayurveda',
              'journal_details': '<a class="custom-dv-title" href="https://arp.ayush.gov.in/arp/research/19655">Clinical Evaluation of Curcuma longa in Osteoarthritis</a> Ayu Journal; 2021; 42(1): 12-18',
            }
          ]),
          200,
        );
      });

      final ayushClient = DirectAyushClient(httpClient: mockHttp);
      final outcome = await ayushClient.searchRecords('turmeric');
      expect(outcome.sourceAvailable, isTrue);
      expect(outcome.records.length, 1);
      expect(outcome.records.first.title, 'Clinical Evaluation of Curcuma longa in Osteoarthritis');
      expect(outcome.records.first.system, 'Ayurveda');

      final failingAyush = DirectAyushClient(
        httpClient: MockClient((_) async => http.Response('Service Unavailable', 503)),
      );
      final downOutcome = await failingAyush.searchRecords('turmeric');
      expect(downOutcome.sourceAvailable, isFalse);
      expect(downOutcome.records, isEmpty);
    });

    test('Scientific literature query fails honestly when EuropePMC & OpenAlex are unreachable', () async {
      final failingHttp = MockClient((_) async => throw const SocketException('Offline'));
      final registry = DirectAcquisitionRegistry(
        europePmc: DirectEuropePmcClient(httpClient: failingHttp),
        openAlex: DirectOpenAlexClient(httpClient: failingHttp),
        ayush: DirectAyushClient(httpClient: failingHttp),
      );
      final engine = DefaultUniversalIntelligenceSearchEngine(
        acquisitionRegistry: registry,
        modelRouter: AIModelRouter(
          groqProvider: _StubAIProvider(
            providerId: 'groq-cloud',
            handler: (_) async => const AIModelResponse(
              answerText: 'Should never invent citations',
              providerId: 'groq-cloud',
              modelName: 'test',
              latencyMs: 1,
              isFallback: false,
            ),
          ),
        ),
      );

      final res = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('Find current scientific evidence about dietary fibre.'),
      );

      expect(res.responseType, UniversalResponseType.error);
      expect(res.evidence.citations, isEmpty);
      expect(res.heroAnswer, contains('Scientific literature archives could not be reached'));
    });

    test('Duplicate submission lock prevents double execution in TodayNotifier & ChatStreamNotifier', () async {
      final delayedEngine = _DelayedFakeSearchEngine(delay: const Duration(milliseconds: 120));
      final todayNotifier = TodayNotifier(
        profileRepository: const SupabaseProfileRepository(),
        taskRepository: const SupabaseTaskRepository(),
        searchEngine: delayedEngine,
      );

      final f1 = todayNotifier.submitResearch('What is diabetes?');
      final f2 = todayNotifier.submitResearch('What is diabetes?');
      await Future.wait<void>([f1, f2]);

      expect(delayedEngine.callCount, 1);

      const profileRepo = SupabaseProfileRepository();
      const memoryService = SupabasePersonalHealthMemoryService();
      final chatNotifier = ChatStreamNotifier(
        profileRepo: profileRepo,
        persistenceService: ResearchPersistenceService.instance,
        memoryService: memoryService,
        summaryService: const DoctorSummaryService(
          profileRepo: profileRepo,
          memoryService: memoryService,
        ),
        taskRepo: const SupabaseTaskRepository(),
      );

      final c1 = chatNotifier.sendMessage('What is the weather in Tokyo?', attachments: const []);
      final c2 = chatNotifier.sendMessage('What is the weather in Tokyo?', attachments: const []);
      await Future.wait<void>([c1, c2]);

      // Only 1 user message + 1 assistant message should exist
      expect(chatNotifier.state.messages.where((m) => m.isUser).length, 1);
      expect(chatNotifier.state.isGenerating, isFalse);
    });
  });
}
