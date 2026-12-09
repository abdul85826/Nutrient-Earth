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
import '../../config/supabase_config.dart';
import 'model_provider.dart';
import '../../domain/personal_state/user_consent.dart';
import '../../services/personal_state/personal_data_foundation_service.dart';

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
  final bool _hasCustomGroq;
  final bool _hasCustomGemini;
  final bool _hasCustomOpenRouter;
  final bool _hasCustomDeepSeek;
  final AiPersonalizationConsentChecker? _consentChecker;

  final Map<String, CachedModelEntry> _cache = {};
  static int _requestCounter = 0;

  /// True when an edge backend, client API key, or injected test provider is configured.
  bool get hasLiveOrCustomMultimodalBackend =>
      _hasCustomDeepSeek ||
      _hasCustomGemini ||
      _hasCustomGroq ||
      SupabaseConfig.isInitialized ||
      AppConfig.geminiApiKey.trim().isNotEmpty;

  AIModelRouter({
    AIModelProvider? groqProvider,
    AIModelProvider? geminiProvider,
    AIModelProvider? openRouterProvider,
    AIModelProvider? deepSeekProvider,
    AIModelProvider? deterministicProvider,
    AiPersonalizationConsentChecker? consentChecker,
    this.requestTimeout = const Duration(seconds: 15),
    this.cacheTtl = const Duration(minutes: 15),
  })  : _hasCustomGroq = groqProvider != null,
        _hasCustomGemini = geminiProvider != null,
        _hasCustomOpenRouter = openRouterProvider != null,
        _hasCustomDeepSeek = deepSeekProvider != null,
        _consentChecker = consentChecker,
        groqProvider = groqProvider ?? GroqAIProvider(consentChecker: consentChecker),
        geminiProvider = geminiProvider ?? GeminiAIProvider(consentChecker: consentChecker),
        openRouterProvider =
            openRouterProvider ?? OpenRouterAIProvider(consentChecker: consentChecker),
        deepSeekProvider =
            deepSeekProvider ?? DeepSeekEdgeProvider(consentChecker: consentChecker),
        deterministicProvider = deterministicProvider ?? DeterministicClinicalKnowledgeProvider();

  /// Evaluates whether a request can safely read/write cache entries.
  bool _isCacheable(AIModelRequest request, String? userId) {
    if (userId == null || userId.trim().isEmpty) return false;
    if (request.containsPersonalHealthData) return false;
    if (request.taskType == ModelTaskType.personalHealthConsultation) return false;
    if (request.userProfileContext != null) return false;
    if (request.memoryContext != null && request.memoryContext!.trim().isNotEmpty) return false;
    if (request.conversationHistory.isNotEmpty) return false;
    if (request.multimodalImagePath != null ||
        request.multimodalImageBase64 != null ||
        request.multimodalAudioPath != null ||
        request.multimodalAudioBase64 != null ||
        request.multimodalDocumentBase64 != null ||
        request.multimodalVideoBase64 != null) {
      return false;
    }
    return true;
  }

  /// Strips personal profile/memory fields before any provider (direct or
  /// Edge) can receive them unless explicit `ai_personalization` consent
  /// is granted for the authenticated user. Fail-closed on checker error
  /// or missing user identity. Inert when no checker is injected (legacy
  /// constructions); the Edge gate remains authoritative in production.
  Future<AIModelRequest> _applyAiPersonalizationConsentGate(
    AIModelRequest request,
    String? userId,
  ) async {
    return applyAiPersonalizationConsentGate(
      request,
      _consentChecker,
      userIdOverride: userId,
    );
  }

  static bool _containsRawClinicalPayload(String query) {
    final q = query.toLowerCase();
    return RegExp(
      r'\b(hba1c|mg/dl|mmol/l|rx\s*#|prescription\s+number|creatinine|egfr|tsh|ldl|hdl|triglycerides|fasting\s+blood\s+glucose\s+is|serum\s+[a-z]+\s+is)\b',
      caseSensitive: false,
    ).hasMatch(q);
  }

  /// Routes and generates response with multi-layer cascading fallback, accurate
  /// failure classification, and non-sensitive developer diagnostics.
  Future<AIModelResponse> routeAndExecute(AIModelRequest request, {String? userId}) async {
    var gated = await _applyAiPersonalizationConsentGate(request, userId);
    if (gated.userId == null && userId != null) {
      gated = requestWithUserId(gated, userId);
    }
    return _routeAndExecute(gated, userId: userId);
  }

  Future<AIModelResponse> _routeAndExecute(AIModelRequest request, {String? userId}) async {
    final totalWatch = Stopwatch()..start();
    final reqId = (request.correlationId?.isNotEmpty == true)
        ? request.correlationId!
        : (request.requestId?.isNotEmpty == true)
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

    // 2. Strict Privacy & Personalization Routing:
    // - Raw clinical lab/Rx payloads isolate locally in the deterministic engine.
    // - Unauthenticated personalized queries fail closed cleanly.
    // - Authenticated personalized queries execute exclusively on our first-party
    //   Supabase Edge Function (`research-synthesizer`), never direct public third-party keys.
    final hasRawClinical = _containsRawClinicalPayload(request.query) &&
        request.multimodalDocumentBase64 == null;
    final isAuthenticated = userId != null && userId.trim().isNotEmpty;
    final isPersonalized = request.containsPersonalHealthData ||
        request.taskType == ModelTaskType.personalHealthConsultation;

    if (hasRawClinical || (isPersonalized && (!isAuthenticated || (!_hasCustomDeepSeek && !SupabaseConfig.isInitialized)))) {
      final res = isPersonalized && !isAuthenticated && !hasRawClinical
          ? const AIModelResponse(
              answerText: 'Please sign in to access your personalized health profile and context memory.',
              providerId: 'deterministic-clinical-engine',
              modelName: 'NutrientEarth-Auth-Gate',
              latencyMs: 0,
              isFallback: true,
              errorCategory: AIErrorCategory.aiProviderAuthenticationFailed,
              httpStatus: 401,
            )
          : await deterministicProvider.generateResponse(request);
      totalWatch.stop();
      final trace = RequestDiagnosticTrace(
        requestId: reqId,
        timestamp: DateTime.now(),
        selectedCapability: capability,
        provider: res.providerId,
        model: res.modelName,
        apiStatus: 'privacy_isolated',
        httpStatus: res.httpStatus,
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
        httpStatus: res.httpStatus,
        diagnosticTrace: trace,
      );
    }

    if (isPersonalized && isAuthenticated) {
      return _executeCandidateList(
        request: request,
        candidates: [deepSeekProvider],
        reqId: reqId,
        capability: capability,
        attempts: attempts,
        totalWatch: totalWatch,
        cacheable: false,
        cacheKey: null,
      );
    }

    // 3. Multimodal Routing: Images, Audio, PDFs, and Videos route to multimodal-capable models
    final isMediaRequest = request.multimodalImagePath != null ||
        request.multimodalImageBase64 != null ||
        request.multimodalAudioPath != null ||
        request.multimodalAudioBase64 != null ||
        request.multimodalDocumentBase64 != null ||
        request.multimodalVideoBase64 != null;
    if (isMediaRequest) {
      final hasEdge = _hasCustomDeepSeek || SupabaseConfig.isInitialized;
      final hasAudioOnly = (request.multimodalAudioPath != null ||
              request.multimodalAudioBase64 != null) &&
          request.multimodalImageBase64 == null &&
          request.multimodalDocumentBase64 == null &&
          request.multimodalVideoBase64 == null;
      final hasGemini = _hasCustomGemini || AppConfig.geminiApiKey.trim().isNotEmpty;
      final multimodalCandidates = <AIModelProvider>[
        // Prefer authenticated Edge Function for server-side Whisper ASR + Gemini multimodal
        if (hasEdge &&
            (isAuthenticated ||
                hasAudioOnly ||
                request.multimodalDocumentBase64 != null ||
                request.multimodalVideoBase64 != null))
          deepSeekProvider,
        if (hasGemini && !hasAudioOnly) geminiProvider,
        if (hasEdge &&
            !isAuthenticated &&
            !hasAudioOnly &&
            request.multimodalDocumentBase64 == null &&
            request.multimodalVideoBase64 == null)
          deepSeekProvider,
      ];
      return _executeCandidateList(
        request: request,
        candidates: multimodalCandidates,
        reqId: reqId,
        capability: capability,
        attempts: attempts,
        totalWatch: totalWatch,
        cacheable: false,
        cacheKey: null,
      );
    }

    // 4. Ordered Cascading Multi-Model Stack:
    // - Only try direct client providers when configured or injected for tests.
    // - On mobile/web builds without embedded client secrets, route straight to
    //   first-party Supabase Edge Function (`research-synthesizer`).
    final hasGroq = _hasCustomGroq || AppConfig.groqApiKey.trim().isNotEmpty;
    final hasGemini = _hasCustomGemini || AppConfig.geminiApiKey.trim().isNotEmpty;
    final hasOpenRouter = _hasCustomOpenRouter || AppConfig.openRouterApiKey.trim().isNotEmpty;
    final hasEdge = _hasCustomDeepSeek || SupabaseConfig.isInitialized;

    final List<AIModelProvider> candidates = [];
    if (kIsWeb && !hasGroq && !hasGemini && !hasOpenRouter) {
      if (hasEdge) candidates.add(deepSeekProvider);
    } else if (hasOpenRouter) {
      if (hasOpenRouter) candidates.add(openRouterProvider);
      if (hasGroq) candidates.add(groqProvider);
      if (hasGemini) candidates.add(geminiProvider);
      if (hasEdge || candidates.isEmpty) candidates.add(deepSeekProvider);
    } else {
      if (hasGroq) candidates.add(groqProvider);
      if (hasGemini) candidates.add(geminiProvider);
      if (hasOpenRouter) candidates.add(openRouterProvider);
      if (hasEdge || candidates.isEmpty) candidates.add(deepSeekProvider);
    }

    return _executeCandidateList(
      request: request,
      candidates: candidates,
      reqId: reqId,
      capability: capability,
      attempts: attempts,
      totalWatch: totalWatch,
      cacheable: cacheable,
      cacheKey: cacheKey,
    );
  }

  Future<AIModelResponse> _executeCandidateList({
    required AIModelRequest request,
    required List<AIModelProvider> candidates,
    required String reqId,
    required String capability,
    required List<ProviderAttemptDiagnostic> attempts,
    required Stopwatch totalWatch,
    required bool cacheable,
    required String? cacheKey,
  }) async {
    AIErrorCategory? bestFailureCategory;
    int? lastHttpStatus;
    int totalRetries = 0;

    final isMultimodalRequest = request.multimodalImagePath != null ||
        request.multimodalImageBase64 != null ||
        request.multimodalAudioPath != null ||
        request.multimodalAudioBase64 != null ||
        request.multimodalDocumentBase64 != null ||
        request.multimodalVideoBase64 != null;
    final Duration effectiveTimeout;
    if (requestTimeout == const Duration(seconds: 15)) {
      effectiveTimeout = isMultimodalRequest
          ? const Duration(seconds: 30)
          : const Duration(seconds: 22);
    } else {
      effectiveTimeout = requestTimeout;
    }

    for (final provider in candidates) {
      final stepWatch = Stopwatch()..start();
      try {
        final response = await provider
            .generateResponse(request)
            .timeout(effectiveTimeout);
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
        debugPrint('[AIModelRouter] ${provider.providerId} failed ($cat HTTP=$httpStatus req=$reqId). Falling over...');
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
      'grounding_context': request.groundingContext ?? '',
    };
    final serialized = jsonEncode(payload);
    return sha256.convert(utf8.encode(serialized)).toString();
  }
}

final modelRouterProvider = Provider<AIModelRouter>((ref) {
  final foundation = SupabasePersonalDataFoundationService();
  return AIModelRouter(
    consentChecker: (userId) => foundation.checkConsent(
      userId: userId,
      scope: ConsentScope.aiPersonalization,
    ),
  );
});
