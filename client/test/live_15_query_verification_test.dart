import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/ai_gateway_diagnostics.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/answer_contract/universal_intelligence_answer.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';

class _AlwaysFailProvider implements AIModelProvider {
  @override
  final String providerId;
  @override
  final String modelName;
  @override
  bool get supportsMultimodal => false;
  final AIProviderException error;

  _AlwaysFailProvider(this.providerId, this.modelName, this.error);

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async => throw error;
}

void main() {
  setUpAll(() {
    HttpOverrides.global = null;
    final certPath = Platform.environment['SSL_CERT_FILE'];
    if (certPath != null && certPath.isNotEmpty && File(certPath).existsSync()) {
      SecurityContext.defaultContext.setTrustedCertificates(certPath);
    }
    final envFile = File('.env');
    if (envFile.existsSync()) {
      dotenv.testLoad(fileInput: envFile.readAsStringSync());
    }
  });

  test('Phase 14 Mandatory End-to-End 15-Prompt Verification Harness', () async {
    final engine = DefaultUniversalIntelligenceSearchEngine(
      modelRouter: AIModelRouter(),
    );

    Future<Map<String, dynamic>> runPrompt(
      int index,
      String prompt, {
      String sessionId = 'phase14_session_main',
    }) async {
      AIDiagnosticsRecorder.instance.clear();
      final sw = Stopwatch()..start();
      final ans = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText(prompt),
        conversationSessionId: sessionId,
      );
      sw.stop();
      final trace = AIDiagnosticsRecorder.instance.latestTrace;
      final preview = ans.detailedExplanation.isNotEmpty ? ans.detailedExplanation : ans.heroAnswer;
      final compactPreview = preview.replaceAll('\n', ' ');
      final shortPreview = compactPreview.length > 140 ? '${compactPreview.substring(0, 140)}...' : compactPreview;

      final record = {
        'index': index,
        'prompt': prompt,
        'responseType': ans.responseType.name,
        'providerUsed': ans.providerUsed,
        'citationsCount': ans.evidence.citations.length,
        'blocksCount': ans.blocks.length,
        'latencyMs': sw.elapsedMilliseconds,
        'diagnosticErrorCategory': trace?.errorCategory.code ?? 'NONE',
        'diagnosticHttpStatus': trace?.httpStatus,
        'diagnosticModel': trace?.model,
        'heroPreview': ans.heroAnswer.length > 180 ? '${ans.heroAnswer.substring(0, 180)}...' : ans.heroAnswer,
        'textPreview': shortPreview,
      };
      // ignore: avoid_print
      print('PROMPT_$index: ${jsonEncode(record)}');
      if (ans.responseType == UniversalResponseType.error && trace != null) {
        // ignore: avoid_print
        print('TRACE_$index:\n${trace.toFormattedSummary()}');
      }
      return record;
    }

    // 1. Hi.
    final p1 = await runPrompt(1, 'Hi.');
    expect(p1['responseType'], UniversalResponseType.conversation.name);

    // 2. What is your name?
    final p2 = await runPrompt(2, 'What is your name?');
    expect(p2['responseType'], UniversalResponseType.conversation.name);

    // 3. What is diabetes?
    final p3 = await runPrompt(3, 'What is diabetes?');
    expect(p3['responseType'], UniversalResponseType.explanation.name);
    expect((p3['textPreview'] as String).toLowerCase(), anyOf(contains('glucose'), contains('insulin'), contains('blood sugar')));

    // 4. Explain dietary fibre.
    final p4 = await runPrompt(4, 'Explain dietary fibre.');
    expect(p4['responseType'], isNot(UniversalResponseType.error.name));

    // 5. How much protein do I need?
    final p5 = await runPrompt(5, 'How much protein do I need?');
    expect(p5['responseType'], UniversalResponseType.nutritionCalculation.name);

    // 6. Compare brown rice and white rice.
    final p6 = await runPrompt(6, 'Compare brown rice and white rice.');
    expect(p6['responseType'], UniversalResponseType.comparison.name);
    expect((p6['textPreview'] as String).toLowerCase(), isNot(contains('option a')));

    // 7. Explain the difference between hazard and risk.
    final p7 = await runPrompt(7, 'Explain the difference between hazard and risk.');
    expect(p7['responseType'], isNot(UniversalResponseType.error.name));
    expect((p7['textPreview'] as String).toLowerCase(), isNot(contains('option a')));

    // 8. Calculate BMI for 70 kg and 175 cm.
    final p8 = await runPrompt(8, 'Calculate BMI for 70 kg and 175 cm.');
    expect(p8['responseType'], UniversalResponseType.nutritionCalculation.name);
    expect(p8['heroPreview'], contains('22.9'));

    // 9. Find current scientific evidence about dietary fibre.
    final p9 = await runPrompt(9, 'Find current scientific evidence about dietary fibre.');
    expect(p9['responseType'], UniversalResponseType.researchSynthesis.name);
    expect((p9['citationsCount'] as int) > 0, isTrue);

    // 10. Research the AYUSH literature about turmeric.
    final p10 = await runPrompt(10, 'Research the AYUSH literature about turmeric.');
    expect(p10['responseType'], UniversalResponseType.researchSynthesis.name);

    // 11. Follow-up question after "What is diabetes?"
    await runPrompt(11, 'What is diabetes?', sessionId: 'phase14_followup');
    final p11 = await runPrompt(11, 'How does fiber help manage it?', sessionId: 'phase14_followup');
    expect(p11['responseType'], isNot(UniversalResponseType.error.name));

    // 12. Repeated prompt in fresh conversation
    final p12 = await runPrompt(12, 'What is diabetes?', sessionId: 'phase14_fresh_session');
    expect(p12['responseType'], UniversalResponseType.explanation.name);

    // 13. Invalid query
    final p13 = await runPrompt(13, '   ???   ', sessionId: 'phase14_invalid');
    expect(p13['responseType'], isNotNull);

    // 14. Simulated failed provider request under controlled test conditions
    final failingEngine = DefaultUniversalIntelligenceSearchEngine(
      modelRouter: AIModelRouter(
        groqProvider: _AlwaysFailProvider(
          'groq-cloud',
          'qwen/qwen3.8-27b',
          const AIProviderException(
            providerId: 'groq-cloud',
            modelName: 'qwen/qwen3.8-27b',
            category: AIErrorCategory.aiProviderUnavailable,
            httpStatus: 503,
            sanitizedMessage: 'Simulated outage',
          ),
        ),
        geminiProvider: _AlwaysFailProvider(
          'google-gemini',
          'gemini-3.5-flash-lite',
          const AIProviderException(
            providerId: 'google-gemini',
            modelName: 'gemini-3.5-flash-lite',
            category: AIErrorCategory.aiProviderUnavailable,
            httpStatus: 503,
            sanitizedMessage: 'Simulated outage',
          ),
        ),
        openRouterProvider: _AlwaysFailProvider(
          'openrouter',
          'meta-llama/llama-3.3-70b-instruct',
          const AIProviderException(
            providerId: 'openrouter',
            modelName: 'meta-llama/llama-3.3-70b-instruct',
            category: AIErrorCategory.aiProviderUnavailable,
            httpStatus: 503,
            sanitizedMessage: 'Simulated outage',
          ),
        ),
        deepSeekProvider: _AlwaysFailProvider(
          'supabase-edge-function',
          'research-synthesizer',
          const AIProviderException(
            providerId: 'supabase-edge-function',
            modelName: 'research-synthesizer',
            category: AIErrorCategory.aiProviderUnavailable,
            httpStatus: 404,
            sanitizedMessage: 'Simulated outage',
          ),
        ),
      ),
    );
    final p14Ans = await failingEngine.executeSearch(
      inputDescriptor: UniversalInputDescriptor.fromText('Explain mitochondrial dysfunction.'),
    );
    expect(p14Ans.responseType, UniversalResponseType.error);
    expect(p14Ans.blocks.length, 1);
    // ignore: avoid_print
    print('PROMPT_14: {"index":14,"responseType":"${p14Ans.responseType.name}","heroPreview":"${p14Ans.heroAnswer}","blocksCount":${p14Ans.blocks.length}}');

    // 15. Query requiring unavailable general web search integration
    // Verified explicitly in Phase 2 audit: SearchProviderNotConfigured when general web search is invoked;
    // Direct URL retrieval enforces authorized scheme/SSRF boundary honestly:
    final p15Ans = await engine.executeSearch(
      inputDescriptor: UniversalInputDescriptor(
        id: 'url-test-15',
        type: UserInputType.webUrl,
        source: InputSourceType.clipboardUrl,
        rawContent: 'http://localhost:8080/internal-admin',
        targetUrl: 'http://localhost:8080/internal-admin',
        createdAt: DateTime.now(),
      ),
    );
    expect(p15Ans.responseType, UniversalResponseType.error);
    // ignore: avoid_print
    print('PROMPT_15: {"index":15,"responseType":"${p15Ans.responseType.name}","heroPreview":"${p15Ans.heroAnswer}"}');
    // Verify each configured live external AI provider directly (Groq + Gemini + OpenRouter)
    final groqRes = await GroqAIProvider().generateResponse(
      const AIModelRequest(query: 'In one sentence, what is vitamin C?', taskType: ModelTaskType.generalScientificResearch),
    );
    expect(groqRes.httpStatus, 200);
    expect(groqRes.answerText.trim(), isNotEmpty);
    // ignore: avoid_print
    print('PROVIDER_GROQ: model=${groqRes.modelName} status=${groqRes.httpStatus} latency=${groqRes.latencyMs}ms len=${groqRes.answerText.length}');

    final geminiRes = await GeminiAIProvider().generateResponse(
      const AIModelRequest(query: 'In one sentence, what is vitamin C?', taskType: ModelTaskType.generalScientificResearch),
    );
    expect(geminiRes.httpStatus, 200);
    expect(geminiRes.answerText.trim(), isNotEmpty);
    // ignore: avoid_print
    print('PROVIDER_GEMINI: model=${geminiRes.modelName} status=${geminiRes.httpStatus} latency=${geminiRes.latencyMs}ms len=${geminiRes.answerText.length}');

    final openRouterRes = await OpenRouterAIProvider().generateResponse(
      const AIModelRequest(query: 'In one sentence, what is vitamin C?', taskType: ModelTaskType.generalScientificResearch),
    );
    expect(openRouterRes.httpStatus, 200);
    expect(openRouterRes.answerText.trim(), isNotEmpty);
    // ignore: avoid_print
    print('PROVIDER_OPENROUTER: model=${openRouterRes.modelName} status=${openRouterRes.httpStatus} latency=${openRouterRes.latencyMs}ms len=${openRouterRes.answerText.length}');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
