// ==============================================================================
// Nutrient Earth — Model Provider Abstraction Layer
// Multi-provider LLM interface supporting Groq, Gemini, OpenRouter, Supabase Edge,
// and Deterministic Clinical Engine.
// RESILIENCE & PRIVACY DIRECTIVE: Cascading transparent failover, zero personal
// health data leakage to untrusted public endpoints, structured error classification.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../../config/app_config.dart';
import '../../config/supabase_config.dart';
import '../evidence/scientific_evidence_repository.dart';
import '../personalization/user_profile_context.dart';
import 'ai_gateway_diagnostics.dart';

export 'ai_gateway_diagnostics.dart';

enum ModelTaskType {
  generalScientificResearch,
  biochemicalMechanisms,
  multimodalMealScan,
  multimodalAudioInquiry,
  personalHealthConsultation,
}

const String kNutrientEarthSystemPrompt = '''
You are Nutrient Earth, an intelligent health, nutrition, and physiological science assistant.
Provide clear, accurate, natural, and direct answers in plain, everyday English.
- Always provide the direct answer in the very first sentence.
- If the user greets you or makes small talk, respond warmly, conversationally, and concisely in 1-2 sentences.
- If asked a general knowledge, food science, or health question, give a clear, direct, and factual explanation.
- Do not make up fake citations, fake PMIDs, or pretend clinical trials exist.
- Do not output artificial boilerplate, repetitive disclaimers, or rigid academic templates unless specifically requested.
- When explaining complex biological or nutritional concepts, break them down simply, clearly, and practically.
''';

class AIModelRequest {
  final String query;
  final ModelTaskType taskType;
  final UserProfileContext? userProfileContext;
  final bool containsPersonalHealthData;
  final String? multimodalImagePath;
  final String? multimodalAudioPath;
  final String? systemPromptOverride;
  final List<Map<String, String>> conversationHistory;
  final String? requestId;

  const AIModelRequest({
    required this.query,
    this.taskType = ModelTaskType.generalScientificResearch,
    this.userProfileContext,
    this.containsPersonalHealthData = false,
    this.multimodalImagePath,
    this.multimodalAudioPath,
    this.systemPromptOverride,
    this.conversationHistory = const [],
    this.requestId,
  });
}

class AIModelResponse {
  final String answerText;
  final String providerId;
  final String modelName;
  final int latencyMs;
  final bool isFallback;
  final int? tokenCount;
  final AIErrorCategory errorCategory;
  final int? httpStatus;
  final int retryCount;
  final Map<String, dynamic>? rawData;
  final RequestDiagnosticTrace? diagnosticTrace;

  const AIModelResponse({
    required this.answerText,
    required this.providerId,
    required this.modelName,
    required this.latencyMs,
    this.isFallback = false,
    this.tokenCount,
    this.errorCategory = AIErrorCategory.none,
    this.httpStatus,
    this.retryCount = 0,
    this.rawData,
    this.diagnosticTrace,
  });

  bool get hasProviderError => errorCategory != AIErrorCategory.none;
}

abstract class AIModelProvider {
  String get providerId;
  String get modelName;
  bool get supportsMultimodal;

  Future<AIModelResponse> generateResponse(AIModelRequest request);
}

List<Map<String, String>> _sanitizeHistory(List<Map<String, String>> history) {
  final out = <Map<String, String>>[];
  for (final turn in history) {
    final role = turn['role'];
    final content = turn['content']?.trim() ?? '';
    if ((role == 'user' || role == 'assistant') && content.isNotEmpty) {
      out.add({'role': role!, 'content': content});
    }
  }
  if (out.length > 6) {
    return out.sublist(out.length - 6);
  }
  return out;
}

/// 1. Groq Cloud Direct Provider (Verified Live Models: qwen/qwen3.8-27b / openai/gpt-oss-120b)
class GroqAIProvider implements AIModelProvider {
  final String? apiKeyOverride;
  final String? modelOverride;
  final http.Client? client;

  GroqAIProvider({
    this.apiKeyOverride,
    this.modelOverride,
    this.client,
  });

  @override
  String get providerId => 'groq-cloud';

  @override
  String get modelName => modelOverride ?? 'qwen/qwen3.8-27b';

  @override
  bool get supportsMultimodal => false;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    final apiKey = apiKeyOverride ?? AppConfig.groqApiKey;
    if (apiKey.trim().isEmpty) {
      throw const AIProviderException(
        providerId: 'groq-cloud',
        modelName: 'qwen/qwen3.8-27b',
        category: AIErrorCategory.aiProviderAuthenticationFailed,
        sanitizedMessage: 'Groq API Key is not configured in client runtime.',
      );
    }

    final stopwatch = Stopwatch()..start();
    final httpClient = client ?? http.Client();
    int retries = 0;

    try {
      final prompt = request.systemPromptOverride ?? kNutrientEarthSystemPrompt;
      final uri = Uri.parse('https://api.groq.com/openai/v1/chat/completions');
      final historyMsgs = _sanitizeHistory(request.conversationHistory);

      final body = jsonEncode({
        'model': modelName,
        'messages': [
          {'role': 'system', 'content': prompt},
          ...historyMsgs,
          {'role': 'user', 'content': request.query},
        ],
        'temperature': 0.3,
        'max_tokens': 1024,
      });

      final response = await httpClient.post(
        uri,
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
        },
        body: body,
      );

      if (response.statusCode == 200) {
        stopwatch.stop();
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final choices = data['choices'] as List<dynamic>?;
        final usage = data['usage'] as Map<String, dynamic>?;
        final totalTokens = (usage?['total_tokens'] as num?)?.toInt();
        if (choices != null && choices.isNotEmpty) {
          final firstChoice = choices.first as Map<String, dynamic>;
          final msg = firstChoice['message'] as Map<String, dynamic>?;
          final content = msg?['content'] as String? ?? '';
          if (content.trim().isNotEmpty) {
            return AIModelResponse(
              answerText: content.trim(),
              providerId: providerId,
              modelName: modelName,
              latencyMs: stopwatch.elapsedMilliseconds,
              tokenCount: totalTokens,
              httpStatus: 200,
              rawData: data,
            );
          }
        }
      }

      // Never retry authentication errors (401/403)
      if (response.statusCode == 401 || response.statusCode == 403) {
        stopwatch.stop();
        throw AIProviderException(
          providerId: providerId,
          modelName: modelName,
          category: AIErrorCategory.aiProviderAuthenticationFailed,
          httpStatus: response.statusCode,
          sanitizedMessage: AIProviderException.sanitizeErrorText('Groq HTTP ${response.statusCode}: ${response.body}'),
        );
      }

      // If the primary model failed with 404/400/503, attempt verified fallback model openai/gpt-oss-120b once
      if (response.statusCode != 200 && modelName != 'openai/gpt-oss-120b') {
        retries = 1;
        final fallbackBody = jsonEncode({
          'model': 'openai/gpt-oss-120b',
          'messages': [
            {'role': 'system', 'content': prompt},
            ...historyMsgs,
            {'role': 'user', 'content': request.query},
          ],
          'temperature': 0.3,
          'max_tokens': 1024,
        });

        final retryRes = await httpClient.post(
          uri,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          body: fallbackBody,
        );
        stopwatch.stop();

        if (retryRes.statusCode == 200) {
          final data = jsonDecode(utf8.decode(retryRes.bodyBytes)) as Map<String, dynamic>;
          final choices = data['choices'] as List<dynamic>?;
          final usage = data['usage'] as Map<String, dynamic>?;
          final totalTokens = (usage?['total_tokens'] as num?)?.toInt();
          if (choices != null && choices.isNotEmpty) {
            final firstChoice = choices.first as Map<String, dynamic>;
            final msg = firstChoice['message'] as Map<String, dynamic>?;
            final content = msg?['content'] as String? ?? '';
            if (content.trim().isNotEmpty) {
              return AIModelResponse(
                answerText: content.trim(),
                providerId: providerId,
                modelName: 'openai/gpt-oss-120b',
                latencyMs: stopwatch.elapsedMilliseconds,
                tokenCount: totalTokens,
                httpStatus: 200,
                retryCount: retries,
                rawData: data,
              );
            }
          }
        }

        throw AIProviderException(
          providerId: providerId,
          modelName: 'openai/gpt-oss-120b',
          category: AIProviderException.classifyHttpStatus(retryRes.statusCode, retryRes.body),
          httpStatus: retryRes.statusCode,
          retryCount: retries,
          sanitizedMessage: AIProviderException.sanitizeErrorText('Groq HTTP ${retryRes.statusCode}: ${retryRes.body}'),
        );
      }

      stopwatch.stop();
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyHttpStatus(response.statusCode, response.body),
        httpStatus: response.statusCode,
        sanitizedMessage: AIProviderException.sanitizeErrorText('Groq HTTP ${response.statusCode}: ${response.body}'),
      );
    } catch (e) {
      stopwatch.stop();
      if (e is AIProviderException) rethrow;
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyException(e),
        retryCount: retries,
        sanitizedMessage: AIProviderException.sanitizeErrorText(e.toString()),
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }
}

/// 2. Google Gemini Direct Provider (Verified Live Models: gemini-3.5-flash-lite / gemini-3.5-flash)
class GeminiAIProvider implements AIModelProvider {
  final String? apiKeyOverride;
  final String? modelOverride;
  final http.Client? client;

  GeminiAIProvider({
    this.apiKeyOverride,
    this.modelOverride,
    this.client,
  });

  @override
  String get providerId => 'google-gemini';

  @override
  String get modelName => modelOverride ?? 'gemini-3.5-flash-lite';

  @override
  bool get supportsMultimodal => true;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    final apiKey = apiKeyOverride ?? AppConfig.geminiApiKey;
    if (apiKey.trim().isEmpty) {
      throw const AIProviderException(
        providerId: 'google-gemini',
        modelName: 'gemini-3.5-flash-lite',
        category: AIErrorCategory.aiProviderAuthenticationFailed,
        sanitizedMessage: 'Gemini API Key is not configured in client runtime.',
      );
    }

    final stopwatch = Stopwatch()..start();
    final httpClient = client ?? http.Client();
    int retries = 0;

    try {
      final prompt = request.systemPromptOverride ?? kNutrientEarthSystemPrompt;
      final historyMsgs = _sanitizeHistory(request.conversationHistory);
      final contents = <Map<String, dynamic>>[
        for (final turn in historyMsgs)
          {
            'role': turn['role'] == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': turn['content']}
            ],
          },
        {
          'role': 'user',
          'parts': [
            {'text': request.query}
          ],
        }
      ];

      final body = jsonEncode({
        'systemInstruction': {
          'parts': [
            {'text': prompt}
          ]
        },
        'contents': contents,
        'generationConfig': {
          'temperature': 0.3,
          'maxOutputTokens': 1024,
        }
      });

      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent?key=$apiKey',
      );

      final response = await httpClient.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: body,
      );

      if (response.statusCode == 200) {
        stopwatch.stop();
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final candidates = data['candidates'] as List<dynamic>?;
        final usage = data['usageMetadata'] as Map<String, dynamic>?;
        final totalTokens = (usage?['totalTokenCount'] as num?)?.toInt();
        if (candidates != null && candidates.isNotEmpty) {
          final firstCandidate = candidates.first as Map<String, dynamic>;
          final contentMap = firstCandidate['content'] as Map<String, dynamic>?;
          final parts = contentMap?['parts'] as List<dynamic>?;
          if (parts != null && parts.isNotEmpty) {
            final text = (parts.first as Map<String, dynamic>)['text'] as String? ?? '';
            if (text.trim().isNotEmpty) {
              return AIModelResponse(
                answerText: text.trim(),
                providerId: providerId,
                modelName: modelName,
                latencyMs: stopwatch.elapsedMilliseconds,
                tokenCount: totalTokens,
                httpStatus: 200,
                rawData: data,
              );
            }
          }
        }
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        stopwatch.stop();
        throw AIProviderException(
          providerId: providerId,
          modelName: modelName,
          category: AIErrorCategory.aiProviderAuthenticationFailed,
          httpStatus: response.statusCode,
          sanitizedMessage: AIProviderException.sanitizeErrorText('Gemini HTTP ${response.statusCode}: ${response.body}'),
        );
      }

      if (response.statusCode != 200 && modelName != 'gemini-3.5-flash') {
        retries = 1;
        final fallbackUri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash:generateContent?key=$apiKey',
        );
        final retryRes = await httpClient.post(
          fallbackUri,
          headers: {'Content-Type': 'application/json'},
          body: body,
        );
        stopwatch.stop();
        if (retryRes.statusCode == 200) {
          final data = jsonDecode(utf8.decode(retryRes.bodyBytes)) as Map<String, dynamic>;
          final candidates = data['candidates'] as List<dynamic>?;
          final usage = data['usageMetadata'] as Map<String, dynamic>?;
          final totalTokens = (usage?['totalTokenCount'] as num?)?.toInt();
          if (candidates != null && candidates.isNotEmpty) {
            final firstCandidate = candidates.first as Map<String, dynamic>;
            final contentMap = firstCandidate['content'] as Map<String, dynamic>?;
            final parts = contentMap?['parts'] as List<dynamic>?;
            if (parts != null && parts.isNotEmpty) {
              final text = (parts.first as Map<String, dynamic>)['text'] as String? ?? '';
              if (text.trim().isNotEmpty) {
                return AIModelResponse(
                  answerText: text.trim(),
                  providerId: providerId,
                  modelName: 'gemini-3.5-flash',
                  latencyMs: stopwatch.elapsedMilliseconds,
                  tokenCount: totalTokens,
                  httpStatus: 200,
                  retryCount: retries,
                  rawData: data,
                );
              }
            }
          }
        }
        throw AIProviderException(
          providerId: providerId,
          modelName: 'gemini-3.5-flash',
          category: AIProviderException.classifyHttpStatus(retryRes.statusCode, retryRes.body),
          httpStatus: retryRes.statusCode,
          retryCount: retries,
          sanitizedMessage: AIProviderException.sanitizeErrorText('Gemini HTTP ${retryRes.statusCode}: ${retryRes.body}'),
        );
      }

      stopwatch.stop();
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyHttpStatus(response.statusCode, response.body),
        httpStatus: response.statusCode,
        sanitizedMessage: AIProviderException.sanitizeErrorText('Gemini HTTP ${response.statusCode}: ${response.body}'),
      );
    } catch (e) {
      stopwatch.stop();
      if (e is AIProviderException) rethrow;
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyException(e),
        retryCount: retries,
        sanitizedMessage: AIProviderException.sanitizeErrorText(e.toString()),
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }
}

/// 3. OpenRouter Direct Provider (Llama 3.3 70B Instruct / Qwen 2.5 72B Fallback)
class OpenRouterAIProvider implements AIModelProvider {
  final String? apiKeyOverride;
  final String? modelOverride;
  final http.Client? client;

  OpenRouterAIProvider({
    this.apiKeyOverride,
    this.modelOverride,
    this.client,
  });

  @override
  String get providerId => 'openrouter';

  @override
  String get modelName => modelOverride ?? 'meta-llama/llama-3.3-70b-instruct';

  @override
  bool get supportsMultimodal => false;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    final apiKey = apiKeyOverride ?? AppConfig.openRouterApiKey;
    if (apiKey.trim().isEmpty) {
      throw const AIProviderException(
        providerId: 'openrouter',
        modelName: 'meta-llama/llama-3.3-70b-instruct',
        category: AIErrorCategory.aiProviderAuthenticationFailed,
        sanitizedMessage: 'OpenRouter API Key is not configured in client runtime.',
      );
    }

    final stopwatch = Stopwatch()..start();
    final httpClient = client ?? http.Client();
    int retries = 0;

    try {
      final prompt = request.systemPromptOverride ?? kNutrientEarthSystemPrompt;
      final uri = Uri.parse('https://openrouter.ai/api/v1/chat/completions');
      final historyMsgs = _sanitizeHistory(request.conversationHistory);

      final body = jsonEncode({
        'model': modelName,
        'messages': [
          {'role': 'system', 'content': prompt},
          ...historyMsgs,
          {'role': 'user', 'content': request.query},
        ],
        'temperature': 0.3,
        'max_tokens': 1024,
      });

      final response = await httpClient.post(
        uri,
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
          'HTTP-Referer': 'https://nutrientearth.win',
          'X-Title': 'Nutrient Earth',
        },
        body: body,
      );

      if (response.statusCode == 200) {
        stopwatch.stop();
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final choices = data['choices'] as List<dynamic>?;
        final usage = data['usage'] as Map<String, dynamic>?;
        final totalTokens = (usage?['total_tokens'] as num?)?.toInt();
        if (choices != null && choices.isNotEmpty) {
          final firstChoice = choices.first as Map<String, dynamic>;
          final msg = firstChoice['message'] as Map<String, dynamic>?;
          final content = msg?['content'] as String? ?? '';
          if (content.trim().isNotEmpty) {
            return AIModelResponse(
              answerText: content.trim(),
              providerId: providerId,
              modelName: modelName,
              latencyMs: stopwatch.elapsedMilliseconds,
              tokenCount: totalTokens,
              httpStatus: 200,
              rawData: data,
            );
          }
        }
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        stopwatch.stop();
        throw AIProviderException(
          providerId: providerId,
          modelName: modelName,
          category: AIErrorCategory.aiProviderAuthenticationFailed,
          httpStatus: response.statusCode,
          sanitizedMessage: AIProviderException.sanitizeErrorText('OpenRouter HTTP ${response.statusCode}: ${response.body}'),
        );
      }

      // If primary model failed (e.g. 404/503/429), attempt verified fallback qwen/qwen-2.5-72b-instruct once
      if (response.statusCode != 200 && modelName != 'qwen/qwen-2.5-72b-instruct') {
        retries = 1;
        final fallbackBody = jsonEncode({
          'model': 'qwen/qwen-2.5-72b-instruct',
          'messages': [
            {'role': 'system', 'content': prompt},
            ...historyMsgs,
            {'role': 'user', 'content': request.query},
          ],
          'temperature': 0.3,
          'max_tokens': 1024,
        });

        final retryRes = await httpClient.post(
          uri,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
            'HTTP-Referer': 'https://nutrientearth.win',
            'X-Title': 'Nutrient Earth',
          },
          body: fallbackBody,
        );
        stopwatch.stop();

        if (retryRes.statusCode == 200) {
          final data = jsonDecode(utf8.decode(retryRes.bodyBytes)) as Map<String, dynamic>;
          final choices = data['choices'] as List<dynamic>?;
          final usage = data['usage'] as Map<String, dynamic>?;
          final totalTokens = (usage?['total_tokens'] as num?)?.toInt();
          if (choices != null && choices.isNotEmpty) {
            final firstChoice = choices.first as Map<String, dynamic>;
            final msg = firstChoice['message'] as Map<String, dynamic>?;
            final content = msg?['content'] as String? ?? '';
            if (content.trim().isNotEmpty) {
              return AIModelResponse(
                answerText: content.trim(),
                providerId: providerId,
                modelName: 'qwen/qwen-2.5-72b-instruct',
                latencyMs: stopwatch.elapsedMilliseconds,
                tokenCount: totalTokens,
                httpStatus: 200,
                retryCount: retries,
                rawData: data,
              );
            }
          }
        }

        throw AIProviderException(
          providerId: providerId,
          modelName: 'qwen/qwen-2.5-72b-instruct',
          category: AIProviderException.classifyHttpStatus(retryRes.statusCode, retryRes.body),
          httpStatus: retryRes.statusCode,
          retryCount: retries,
          sanitizedMessage: AIProviderException.sanitizeErrorText('OpenRouter HTTP ${retryRes.statusCode}: ${retryRes.body}'),
        );
      }

      stopwatch.stop();
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyHttpStatus(response.statusCode, response.body),
        httpStatus: response.statusCode,
        sanitizedMessage: AIProviderException.sanitizeErrorText('OpenRouter HTTP ${response.statusCode}: ${response.body}'),
      );
    } catch (e) {
      stopwatch.stop();
      if (e is AIProviderException) rethrow;
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyException(e),
        retryCount: retries,
        sanitizedMessage: AIProviderException.sanitizeErrorText(e.toString()),
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }
}

/// 4. Supabase Edge Function Provider (Research Synthesizer)
class DeepSeekEdgeProvider implements AIModelProvider {
  @override
  String get providerId => 'supabase-edge-function';

  @override
  String get modelName => 'research-synthesizer';

  @override
  bool get supportsMultimodal => false;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    final client = SupabaseConfig.client;
    if (client == null) {
      throw const AIProviderException(
        providerId: 'supabase-edge-function',
        modelName: 'research-synthesizer',
        category: AIErrorCategory.aiProviderUnavailable,
        sanitizedMessage: 'Supabase client uninitialized for edge inference.',
      );
    }

    final stopwatch = Stopwatch()..start();

    try {
      final response = await client.functions.invoke(
        'research-synthesizer',
        body: {
          'query': request.query,
          'taskType': request.taskType.name,
          'containsPersonalHealthData': request.containsPersonalHealthData,
          if (request.conversationHistory.isNotEmpty)
            'conversationHistory': _sanitizeHistory(request.conversationHistory),
          if (request.userProfileContext != null)
            'userContext': request.userProfileContext!.toAnonymizedEvaluationMap(),
        },
      );

      stopwatch.stop();

      if (response.status == 200 && response.data is Map<String, dynamic>) {
        final data = response.data as Map<String, dynamic>;
        final rawErrCat = data['errorCategory']?.toString();
        if (rawErrCat != null && rawErrCat.isNotEmpty) {
          throw AIProviderException(
            providerId: providerId,
            modelName: modelName,
            category: AIProviderException.classifyException(rawErrCat),
            httpStatus: 200,
            sanitizedMessage: 'Edge function reported upstream error category: $rawErrCat',
          );
        }

        final rawAnswer = data['answerSummary'] as String? ?? data['detailedExplanation'] as String? ?? data['quickAnswer'] as String?;
        final answer = rawAnswer?.trim() ?? '';
        if (answer.isEmpty) {
          throw const AIProviderException(
            providerId: 'supabase-edge-function',
            modelName: 'research-synthesizer',
            category: AIErrorCategory.aiProviderUnavailable,
            httpStatus: 200,
            sanitizedMessage: 'Edge function returned an empty answer payload.',
          );
        }

        return AIModelResponse(
          answerText: answer,
          providerId: data['provider']?.toString() ?? providerId,
          modelName: data['modelUsed']?.toString() ?? modelName,
          latencyMs: stopwatch.elapsedMilliseconds,
          httpStatus: 200,
          rawData: data,
        );
      }

      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyHttpStatus(response.status),
        httpStatus: response.status,
        sanitizedMessage: 'Edge function returned HTTP ${response.status}',
      );
    } catch (e) {
      stopwatch.stop();
      if (e is AIProviderException) rethrow;
      throw AIProviderException(
        providerId: providerId,
        modelName: modelName,
        category: AIProviderException.classifyException(e),
        sanitizedMessage: AIProviderException.sanitizeErrorText('Edge invocation failed: $e'),
      );
    }
  }
}

/// 5. Legacy Multimodal Adapter (Delegates to GeminiAIProvider)
class GeminiMultimodalProvider implements AIModelProvider {
  final bool enableDebugStub;
  final GeminiAIProvider _geminiProvider;

  GeminiMultimodalProvider({this.enableDebugStub = false})
      : _geminiProvider = GeminiAIProvider();

  @override
  String get providerId => 'gemini-flash-multimodal';

  @override
  String get modelName => 'gemini-3.5-flash-lite';

  @override
  bool get supportsMultimodal => true;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    try {
      return await _geminiProvider.generateResponse(request);
    } catch (e) {
      if (enableDebugStub) {
        final stopwatch = Stopwatch()..start();
        final synthesis = request.multimodalImagePath != null
            ? 'Meal scan analysis (simulated): whole food meal components detected.'
            : 'Scientific research inquiry (simulated): "${request.query}".';
        stopwatch.stop();
        return AIModelResponse(
          answerText: synthesis,
          providerId: providerId,
          modelName: modelName,
          latencyMs: stopwatch.elapsedMilliseconds,
          isFallback: true,
          rawData: const {'simulated': true, 'debugStub': true},
        );
      }
      rethrow;
    }
  }
}

/// 6. Deterministic Clinical Knowledge Engine (Offline & Privacy Provider)
class DeterministicClinicalKnowledgeProvider implements AIModelProvider {
  final AIErrorCategory? upstreamFailureCategory;

  DeterministicClinicalKnowledgeProvider({this.upstreamFailureCategory});

  @override
  String get providerId => 'deterministic-clinical-engine';

  @override
  String get modelName => 'NutrientEarth-Deterministic-v2026.1';

  @override
  bool get supportsMultimodal => false;

  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    final stopwatch = Stopwatch()..start();

    final searchResult = ScientificEvidenceRepository.searchEvidence(request.query);
    final claim = searchResult.claims.isNotEmpty ? searchResult.claims.first : null;

    final lower = request.query.toLowerCase().trim();
    final isGreeting = RegExp(
      r'^(hi+|hey+|hello+|howdy|hola|greetings|good\s+(morning|afternoon|evening))[!.,\s]*$',
      caseSensitive: false,
    ).hasMatch(lower);

    final buffer = StringBuffer();
    AIErrorCategory resultingError = AIErrorCategory.none;

    if (isGreeting) {
      buffer.writeln(
        'Hello! I am Nutrient Earth, your evidence-based health and nutrition intelligence companion. Ask me any question about nutrition, dietary science, cookware safety, or clinical health.',
      );
    } else if (claim != null) {
      buffer.writeln(claim.claimText);
      buffer.writeln();
      buffer.writeln('Physiological Mechanism: ${claim.physiologicalMechanism}');
      if (claim.clinicalTakeaway != null) {
        buffer.writeln();
        buffer.writeln('Clinical Recommendation: ${claim.clinicalTakeaway}');
      }
      if (searchResult.contradictoryFinding != null) {
        buffer.writeln();
        buffer.writeln('Contradictory / Nuanced Evidence: ${searchResult.contradictoryFinding}');
      }
    } else {
      resultingError = upstreamFailureCategory ?? AIErrorCategory.aiProviderUnavailable;
      buffer.writeln(resultingError.userFriendlyMessage);
    }

    stopwatch.stop();

    return AIModelResponse(
      answerText: buffer.toString().trim(),
      providerId: providerId,
      modelName: modelName,
      latencyMs: stopwatch.elapsedMilliseconds,
      isFallback: true,
      errorCategory: resultingError,
    );
  }
}
