// ==============================================================================
// Nutrient Earth — Central Task-Based AI Model Router
// Routes requests dynamically across Groq, Gemini, OpenRouter, Supabase Edge,
// and Deterministic Clinical Engine.
// Enforces PII isolation, timeouts, cascading failover, accurate error
// classification, developer diagnostics, and authorization-aware caching.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import 'ai_gateway_diagnostics.dart';
import 'model_provider.dart';

class CachedModelEntry {
  final AIModelResponse response;
  final DateTime cachedAt;

  const CachedModelEntry({
    required this.response,
    required this.cachedAt,
  });

  bool isExpired(Duration ttl) => DateTime.now().difference(cachedAt) > ttl;
}

class AIModelRouter {
  final AIModelProvider groqProvider;
  final AIModelProvider geminiProvider;
  final AIModelProvider openRouterProvider;
  final AIModelProvider deepSeekProvider;
  final AIModelProvider deterministicProvider;
  final Duration requestTimeout;
  final Duration cacheTtl;

  final Map<String, CachedModelEntry> _cache = {};
  static int _requestCounter = 0;

  AIModelRouter({
    AIModelProvider? groqProvider,
    AIModelProvider? geminiProvider,
    AIModelProvider? openRouterProvider,
    AIModelProvider? deepSeekProvider,
    AIModelProvider? deterministicProvider,
    this.requestTimeout = const Duration(seconds: 12),
    this.cacheTtl = const Duration(minutes: 15),
  })  : groqProvider = groqProvider ?? GroqAIProvider(),
        geminiProvider = geminiProvider ?? GeminiAIProvider(),
        openRouterProvider = openRouterProvider ?? OpenRouterAIProvider(),
        deepSeekProvider = deepSeekProvider ?? DeepSeekEdgeProvider(),
        deterministicProvider = deterministicProvider ?? DeterministicClinicalKnowledgeProvider();

  /// Evaluates whether a request can safely read/write cache entries.
  bool _isCacheable(AIModelRequest request, String? userId) {
    if (userId == null || userId.trim().isEmpty) return false;
    if (request.containsPersonalHealthData) return false;
    if (request.taskType == ModelTaskType.personalHealthConsultation) return false;
    if (request.userProfileContext != null) return false;
    if (request.conversationHistory.isNotEmpty) return false;
    if (request.multimodalImagePath != null || request.multimodalAudioPath != null) return false;
    return true;
  }

  /// Routes and generates response with multi-layer cascading fallback, accurate
  /// failure classification, and non-sensitive developer diagnostics.
  Future<AIModelResponse> routeAndExecute(AIModelRequest request, {String? userId}) async {
    final totalWatch = Stopwatch()..start();
    final reqId = request.requestId?.isNotEmpty == true
        ? request.requestId!
        : 'req_${DateTime.now().millisecondsSinceEpoch}_${++_requestCounter}';
    final capability = request.taskType.name;
    final attempts = <ProviderAttemptDiagnostic>[];

    final cacheable = _isCacheable(request, userId);
    final cacheKey = cacheable ? _computeCacheKey(request, userId!) : null;

    // 1. Authorization-aware caching check
    if (cacheable && cacheKey != null) {
      final cached = _cache[cacheKey];
      if (cached != null && !cached.isExpired(cacheTtl)) {
        totalWatch.stop();
        final trace = RequestDiagnosticTrace(
          requestId: reqId,
          timestamp: DateTime.now(),
          selectedCapability: capability,
          provider: cached.response.providerId,
          model: cached.response.modelName,
          apiStatus: 'cache_hit',
          httpStatus: cached.response.httpStatus ?? 200,
          latencyMs: totalWatch.elapsedMilliseconds,
          finalOutcome: 'success_cached',
        );
        AIDiagnosticsRecorder.instance.record(trace);
        return AIModelResponse(
          answerText: cached.response.answerText,
          providerId: cached.response.providerId,
          modelName: cached.response.modelName,
          latencyMs: cached.response.latencyMs,
          isFallback: cached.response.isFallback,
          tokenCount: cached.response.tokenCount,
          errorCategory: cached.response.errorCategory,
          httpStatus: cached.response.httpStatus,
          rawData: cached.response.rawData,
          diagnosticTrace: trace,
        );
      }
    }

    // 2. Strict Privacy Routing: Personal health signals & consultations NEVER go to public LLMs
    final isProtected = request.containsPersonalHealthData ||
        request.taskType == ModelTaskType.personalHealthConsultation;
    if (isProtected) {
      final res = await deterministicProvider.generateResponse(request);
      totalWatch.stop();
      final trace = RequestDiagnosticTrace(
        requestId: reqId,
        timestamp: DateTime.now(),
        selectedCapability: capability,
        provider: res.providerId,
        model: res.modelName,
        apiStatus: 'privacy_isolated',
        latencyMs: totalWatch.elapsedMilliseconds,
        finalOutcome: res.hasProviderError ? 'fallback_error' : 'success_private_deterministic',
        errorCategory: res.errorCategory,
      );
      AIDiagnosticsRecorder.instance.record(trace);
      return AIModelResponse(
        answerText: res.answerText,
        providerId: res.providerId,
        modelName: res.modelName,
        latencyMs: res.latencyMs,
        isFallback: res.isFallback,
        errorCategory: res.errorCategory,
        diagnosticTrace: trace,
      );
    }

    // 3. Multimodal Routing: Images and Voice route to multimodal-capable models
    if (request.multimodalImagePath != null || request.multimodalAudioPath != null) {
      final stepWatch = Stopwatch()..start();
      try {
        final response = await geminiProvider
            .generateResponse(request)
            .timeout(requestTimeout);
        stepWatch.stop();
        totalWatch.stop();
        attempts.add(ProviderAttemptDiagnostic(
          providerId: response.providerId,
          modelName: response.modelName,
          capability: capability,
          httpStatus: response.httpStatus ?? 200,
          latencyMs: stepWatch.elapsedMilliseconds,
          retryCount: response.retryCount,
          tokenUsage: response.tokenCount,
          parsingResult: 'ok',
          validationResult: 'ok',
          succeeded: true,
        ));
        final trace = RequestDiagnosticTrace(
          requestId: reqId,
          timestamp: DateTime.now(),
          selectedCapability: capability,
          provider: response.providerId,
          model: response.modelName,
          apiStatus: 'ok',
          httpStatus: response.httpStatus ?? 200,
          latencyMs: totalWatch.elapsedMilliseconds,
          retryCount: response.retryCount,
          tokenUsage: response.tokenCount,
          finalOutcome: 'success',
          attempts: attempts,
        );
        AIDiagnosticsRecorder.instance.record(trace);
        return AIModelResponse(
          answerText: response.answerText,
          providerId: response.providerId,
          modelName: response.modelName,
          latencyMs: response.latencyMs,
          tokenCount: response.tokenCount,
          httpStatus: response.httpStatus ?? 200,
          retryCount: response.retryCount,
          rawData: response.rawData,
          diagnosticTrace: trace,
        );
      } catch (e) {
        stepWatch.stop();
        final cat = AIProviderException.classifyException(e);
        attempts.add(ProviderAttemptDiagnostic(
          providerId: geminiProvider.providerId,
          modelName: geminiProvider.modelName,
          capability: capability,
          httpStatus: e is AIProviderException ? e.httpStatus : null,
          latencyMs: stepWatch.elapsedMilliseconds,
          errorCategory: cat,
          sanitizedError: AIProviderException.sanitizeErrorText(e.toString()),
          succeeded: false,
        ));
        debugPrint('[AIModelRouter] Multimodal model failed ($cat): Falling over...');
        return _executeFallback(
          request: request,
          reqId: reqId,
          capability: capability,
          attempts: attempts,
          totalWatch: totalWatch,
          primaryCategory: cat,
        );
      }
    }

    // 4. Ordered Cascading Multi-Model Stack:
    // - On Web without client-side API keys (production security design), prioritize Supabase Edge Function first.
    // - On native/test/CLI with configured client keys, try Groq -> Gemini -> OpenRouter -> Supabase Edge
    //   (and promote OpenRouter when active and preferred).
    final hasGroq = AppConfig.groqApiKey.trim().isNotEmpty;
    final hasGemini = AppConfig.geminiApiKey.trim().isNotEmpty;
    final hasOpenRouter = AppConfig.openRouterApiKey.trim().isNotEmpty;

    final List<AIModelProvider> candidates;
    if (kIsWeb && !hasGroq && !hasGemini && !hasOpenRouter) {
      candidates = [
        deepSeekProvider,
        groqProvider,
        geminiProvider,
        openRouterProvider,
      ];
    } else if (hasOpenRouter) {
      candidates = [
        openRouterProvider,
        groqProvider,
        geminiProvider,
        deepSeekProvider,
      ];
    } else {
      candidates = [
        groqProvider,
        geminiProvider,
        openRouterProvider,
        deepSeekProvider,
      ];
    }

    AIErrorCategory? bestFailureCategory;
    int? lastHttpStatus;
    int totalRetries = 0;

    for (final provider in candidates) {
      final stepWatch = Stopwatch()..start();
      try {
        final response = await provider
            .generateResponse(request)
            .timeout(requestTimeout);
        stepWatch.stop();

        if (response.answerText.trim().isNotEmpty) {
          totalRetries += response.retryCount;
          totalWatch.stop();
          attempts.add(ProviderAttemptDiagnostic(
            providerId: response.providerId,
            modelName: response.modelName,
            capability: capability,
            httpStatus: response.httpStatus ?? 200,
            latencyMs: stepWatch.elapsedMilliseconds,
            retryCount: response.retryCount,
            tokenUsage: response.tokenCount,
            parsingResult: 'ok',
            validationResult: 'ok',
            succeeded: true,
          ));

          final isEdge = provider.providerId == 'supabase-edge-function';
          final trace = RequestDiagnosticTrace(
            requestId: reqId,
            timestamp: DateTime.now(),
            selectedCapability: capability,
            provider: response.providerId,
            model: response.modelName,
            backendFunction: isEdge ? 'research-synthesizer' : null,
            apiStatus: 'ok',
            httpStatus: response.httpStatus ?? 200,
            latencyMs: totalWatch.elapsedMilliseconds,
            retryCount: totalRetries,
            tokenUsage: response.tokenCount,
            finalOutcome: 'success',
            attempts: attempts,
          );
          AIDiagnosticsRecorder.instance.record(trace);

          final enriched = AIModelResponse(
            answerText: response.answerText,
            providerId: response.providerId,
            modelName: response.modelName,
            latencyMs: response.latencyMs,
            isFallback: false,
            tokenCount: response.tokenCount,
            httpStatus: response.httpStatus ?? 200,
            retryCount: totalRetries,
            rawData: response.rawData,
            diagnosticTrace: trace,
          );

          if (cacheable && cacheKey != null) {
            _cache[cacheKey] = CachedModelEntry(response: enriched, cachedAt: DateTime.now());
          }
          return enriched;
        }
      } catch (e) {
        stepWatch.stop();
        final cat = AIProviderException.classifyException(e);
        final httpStatus = e is AIProviderException ? e.httpStatus : null;
        final retries = e is AIProviderException ? e.retryCount : 0;
        totalRetries += retries;

        // Prioritize actionable failure categories over client-missing-key noise
        bestFailureCategory = _selectMoreInformativeError(bestFailureCategory, cat, httpStatus);
        if (httpStatus != null) lastHttpStatus = httpStatus;

        attempts.add(ProviderAttemptDiagnostic(
          providerId: provider.providerId,
          modelName: provider.modelName,
          capability: capability,
          httpStatus: httpStatus,
          latencyMs: stepWatch.elapsedMilliseconds,
          retryCount: retries,
          parsingResult: 'failed',
          validationResult: 'n/a',
          errorCategory: cat,
          sanitizedError: AIProviderException.sanitizeErrorText(e.toString()),
          succeeded: false,
        ));
        debugPrint('[AIModelRouter] ${provider.providerId} failed ($cat HTTP=$httpStatus). Falling over...');
        continue;
      }
    }

    // 5. All External Providers Failed -> Deterministic Fallback or Structured Error
    return _executeFallback(
      request: request,
      reqId: reqId,
      capability: capability,
      attempts: attempts,
      totalWatch: totalWatch,
      primaryCategory: bestFailureCategory ?? AIErrorCategory.aiProviderUnavailable,
      lastHttpStatus: lastHttpStatus,
      totalRetries: totalRetries,
    );
  }

  Future<AIModelResponse> _executeFallback({
    required AIModelRequest request,
    required String reqId,
    required String capability,
    required List<ProviderAttemptDiagnostic> attempts,
    required Stopwatch totalWatch,
    required AIErrorCategory primaryCategory,
    int? lastHttpStatus,
    int totalRetries = 0,
  }) async {
    final fallbackEngine = deterministicProvider is DeterministicClinicalKnowledgeProvider
        ? DeterministicClinicalKnowledgeProvider(upstreamFailureCategory: primaryCategory)
        : deterministicProvider;

    final fallbackResponse = await fallbackEngine.generateResponse(request);
    totalWatch.stop();

    final finalErr = fallbackResponse.errorCategory != AIErrorCategory.none
        ? fallbackResponse.errorCategory
        : AIErrorCategory.none;

    final trace = RequestDiagnosticTrace(
      requestId: reqId,
      timestamp: DateTime.now(),
      selectedCapability: capability,
      provider: fallbackResponse.providerId,
      model: fallbackResponse.modelName,
      apiStatus: finalErr == AIErrorCategory.none ? 'deterministic_fallback' : finalErr.code,
      httpStatus: lastHttpStatus,
      latencyMs: totalWatch.elapsedMilliseconds,
      retryCount: totalRetries,
      parsingResult: finalErr == AIErrorCategory.none ? 'ok' : 'error',
      validationResult: finalErr == AIErrorCategory.none ? 'ok' : 'upstream_failed',
      finalOutcome: finalErr == AIErrorCategory.none ? 'deterministic_resolved' : 'failed_${finalErr.code}',
      errorCategory: finalErr,
      attempts: attempts,
    );
    AIDiagnosticsRecorder.instance.record(trace);

    return AIModelResponse(
      answerText: fallbackResponse.answerText,
      providerId: fallbackResponse.providerId,
      modelName: fallbackResponse.modelName,
      latencyMs: fallbackResponse.latencyMs,
      isFallback: true,
      errorCategory: finalErr,
      httpStatus: lastHttpStatus,
      retryCount: totalRetries,
      diagnosticTrace: trace,
    );
  }

  AIErrorCategory _selectMoreInformativeError(
    AIErrorCategory? current,
    AIErrorCategory next,
    int? httpStatus,
  ) {
    if (current == null) return next;
    // Prefer real upstream errors (rate limit, timeout, network, HTTP 404/5xx) over "missing key in browser"
    if (next == AIErrorCategory.networkUnavailable ||
        next == AIErrorCategory.aiRequestTimeout ||
        next == AIErrorCategory.aiProviderRateLimited) {
      return next;
    }
    if (httpStatus != null && next == AIErrorCategory.aiProviderUnavailable) {
      return next;
    }
    return current;
  }

  void clearCache() {
    _cache.clear();
  }

  String _computeCacheKey(AIModelRequest request, String userId) {
    final payload = {
      'user_id': userId,
      'task_type': request.taskType.name,
      'query': request.query.trim().toLowerCase(),
      'system_prompt_override': request.systemPromptOverride ?? '',
    };
    final serialized = jsonEncode(payload);
    return sha256.convert(utf8.encode(serialized)).toString();
  }
}

final modelRouterProvider = Provider<AIModelRouter>((ref) {
  return AIModelRouter();
});
