// ==============================================================================
// Nutrient Earth — AI Gateway Error Classification & Developer Diagnostics
// Distinguishes authentication, rate-limit, model/endpoint unavailability,
// timeouts, search configuration gaps, and device network failures.
// Strictly sanitizes logs: never records API keys or raw private health data.
// ==============================================================================

enum AIErrorCategory {
  none('NONE'),
  aiProviderAuthenticationFailed('AI_PROVIDER_AUTHENTICATION_FAILED'),
  aiProviderRateLimited('AI_PROVIDER_RATE_LIMITED'),
  aiProviderUnavailable('AI_PROVIDER_UNAVAILABLE'),
  aiRequestTimeout('AI_REQUEST_TIMEOUT'),
  searchProviderNotConfigured('SEARCH_PROVIDER_NOT_CONFIGURED'),
  scientificSourceUnavailable('SCIENTIFIC_SOURCE_UNAVAILABLE'),
  networkUnavailable('NETWORK_UNAVAILABLE');

  final String code;
  const AIErrorCategory(this.code);

  String get userFriendlyMessage {
    switch (this) {
      case AIErrorCategory.none:
        return '';
      case AIErrorCategory.aiProviderAuthenticationFailed:
        return 'The AI service could not authenticate. Please contact support or check service configuration.';
      case AIErrorCategory.aiProviderRateLimited:
        return 'The AI service is temporarily busy. Please try again shortly.';
      case AIErrorCategory.aiProviderUnavailable:
        return 'The AI service is temporarily unavailable.';
      case AIErrorCategory.aiRequestTimeout:
        return 'The request took too long. Please try again.';
      case AIErrorCategory.searchProviderNotConfigured:
        return 'Live web search is not configured yet. You can still use available AI explanations.';
      case AIErrorCategory.scientificSourceUnavailable:
        return 'This scientific source is currently unavailable. No results from this source were verified.';
      case AIErrorCategory.networkUnavailable:
        return 'Your device could not connect to the service. Check your connection and retry.';
    }
  }
}

class AIProviderException implements Exception {
  final String providerId;
  final String modelName;
  final AIErrorCategory category;
  final int? httpStatus;
  final String sanitizedMessage;
  final int retryCount;

  const AIProviderException({
    required this.providerId,
    required this.modelName,
    required this.category,
    this.httpStatus,
    required this.sanitizedMessage,
    this.retryCount = 0,
  });

  static String sanitizeErrorText(String raw) {
    return raw
        .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9\-_\.]+', caseSensitive: false), 'Bearer [REDACTED]')
        .replaceAll(RegExp(r'key=[A-Za-z0-9\-_\.]+', caseSensitive: false), 'key=[REDACTED]')
        .replaceAll(RegExp(r'sk-[A-Za-z0-9\-_]+'), '[REDACTED_KEY]')
        .replaceAll(RegExp(r'gsk_[A-Za-z0-9\-_]+'), '[REDACTED_KEY]')
        .replaceAll(RegExp(r'AIza[A-Za-z0-9\-_]+'), '[REDACTED_KEY]');
  }

  static AIErrorCategory classifyHttpStatus(int statusCode, [String body = '']) {
    if (statusCode == 401 || statusCode == 403) {
      return AIErrorCategory.aiProviderAuthenticationFailed;
    }
    if (statusCode == 429) {
      return AIErrorCategory.aiProviderRateLimited;
    }
    if (statusCode == 408 || statusCode == 504) {
      return AIErrorCategory.aiRequestTimeout;
    }
    if (statusCode == 404 || statusCode >= 500) {
      return AIErrorCategory.aiProviderUnavailable;
    }
    if (body.toLowerCase().contains('api key') || body.toLowerCase().contains('unauthorized')) {
      return AIErrorCategory.aiProviderAuthenticationFailed;
    }
    return AIErrorCategory.aiProviderUnavailable;
  }

  static AIErrorCategory classifyException(Object error) {
    if (error is AIProviderException) return error.category;
    final msg = error.toString().toLowerCase();
    if (msg.contains('timeout') || msg.contains('timed out')) {
      return AIErrorCategory.aiRequestTimeout;
    }
    if (msg.contains('401') || msg.contains('403') || msg.contains('not configured') || msg.contains('unauthorized') || msg.contains('invalid api key')) {
      return AIErrorCategory.aiProviderAuthenticationFailed;
    }
    if (msg.contains('429') || msg.contains('rate limit') || msg.contains('too many requests')) {
      return AIErrorCategory.aiProviderRateLimited;
    }
    if (msg.contains('404') || msg.contains('model_not_found') || msg.contains('not_found') || msg.contains('500') || msg.contains('502') || msg.contains('503')) {
      return AIErrorCategory.aiProviderUnavailable;
    }
    if (msg.contains('socketexception') || msg.contains('failed host lookup') || msg.contains('connection refused') || msg.contains('network is unreachable') || msg.contains('xmlhttprequest error')) {
      return AIErrorCategory.networkUnavailable;
    }
    return AIErrorCategory.aiProviderUnavailable;
  }

  static AIProviderException classify(
    Object error, {
    String providerId = 'AI Gateway',
    String modelName = 'unknown',
  }) {
    if (error is AIProviderException) return error;
    return AIProviderException(
      providerId: providerId,
      modelName: modelName,
      category: classifyException(error),
      sanitizedMessage: sanitizeErrorText(error.toString()),
    );
  }

  @override
  String toString() => 'AIProviderException[$providerId/$modelName ${category.code} HTTP=$httpStatus]: $sanitizedMessage';
}

class ProviderAttemptDiagnostic {
  final String providerId;
  final String modelName;
  final String capability;
  final int? httpStatus;
  final int latencyMs;
  final int retryCount;
  final int? tokenUsage;
  final String parsingResult;
  final String validationResult;
  final AIErrorCategory errorCategory;
  final String? sanitizedError;
  final bool succeeded;

  const ProviderAttemptDiagnostic({
    required this.providerId,
    required this.modelName,
    required this.capability,
    this.httpStatus,
    required this.latencyMs,
    this.retryCount = 0,
    this.tokenUsage,
    this.parsingResult = 'n/a',
    this.validationResult = 'n/a',
    this.errorCategory = AIErrorCategory.none,
    this.sanitizedError,
    required this.succeeded,
  });

  Map<String, dynamic> toJson() => {
        'providerId': providerId,
        'modelName': modelName,
        'capability': capability,
        'httpStatus': httpStatus,
        'latencyMs': latencyMs,
        'retryCount': retryCount,
        'tokenUsage': tokenUsage,
        'parsingResult': parsingResult,
        'validationResult': validationResult,
        'errorCategory': errorCategory.code,
        'sanitizedError': sanitizedError,
        'succeeded': succeeded,
      };
}

class RequestDiagnosticTrace {
  final String requestId;
  final DateTime timestamp;
  final String selectedCapability;
  final String provider;
  final String model;
  final String? backendFunction;
  final String? retrievalProvider;
  final String apiStatus;
  final int? httpStatus;
  final int latencyMs;
  final int retryCount;
  final int? tokenUsage;
  final String parsingResult;
  final String validationResult;
  final String finalOutcome;
  final AIErrorCategory errorCategory;
  final List<ProviderAttemptDiagnostic> attempts;

  const RequestDiagnosticTrace({
    required this.requestId,
    required this.timestamp,
    required this.selectedCapability,
    required this.provider,
    required this.model,
    this.backendFunction,
    this.retrievalProvider,
    required this.apiStatus,
    this.httpStatus,
    required this.latencyMs,
    this.retryCount = 0,
    this.tokenUsage,
    this.parsingResult = 'ok',
    this.validationResult = 'ok',
    required this.finalOutcome,
    this.errorCategory = AIErrorCategory.none,
    this.attempts = const [],
  });

  Map<String, dynamic> toJson() => {
        'requestId': requestId,
        'timestamp': timestamp.toUtc().toIso8601String(),
        'selectedCapability': selectedCapability,
        'provider': provider,
        'model': model,
        'backendFunction': backendFunction ?? 'none',
        'retrievalProvider': retrievalProvider ?? 'none',
        'apiStatus': apiStatus,
        'httpStatus': httpStatus,
        'latencyMs': latencyMs,
        'retryCount': retryCount,
        'tokenUsage': tokenUsage,
        'parsingResult': parsingResult,
        'validationResult': validationResult,
        'finalOutcome': finalOutcome,
        'errorCategory': errorCategory.code,
        'attempts': attempts.map((a) => a.toJson()).toList(),
      };

  String toFormattedSummary() {
    final buf = StringBuffer()
      ..writeln('Request ID: $requestId')
      ..writeln('Timestamp: ${timestamp.toUtc().toIso8601String()}')
      ..writeln('Capability: $selectedCapability')
      ..writeln('Provider: $provider ($model)')
      ..writeln('Backend Function: ${backendFunction ?? 'none'}')
      ..writeln('Retrieval Source: ${retrievalProvider ?? 'none'}')
      ..writeln('API Status: $apiStatus (HTTP ${httpStatus ?? 'n/a'})')
      ..writeln('Latency: ${latencyMs}ms | Retries: $retryCount | Tokens: ${tokenUsage ?? 'n/a'}')
      ..writeln('Error Category: ${errorCategory.code}')
      ..writeln('Final Outcome: $finalOutcome');
    if (attempts.isNotEmpty) {
      buf.writeln('\nAttempt Trace (${attempts.length}):');
      for (var i = 0; i < attempts.length; i++) {
        final a = attempts[i];
        buf.writeln(
          '${i + 1}. ${a.providerId}/${a.modelName} -> ${a.succeeded ? 'OK' : a.errorCategory.code} '
          '(HTTP ${a.httpStatus ?? 'n/a'}, ${a.latencyMs}ms)',
        );
        if (a.sanitizedError != null && a.sanitizedError!.isNotEmpty) {
          buf.writeln('   ${AIProviderException.sanitizeErrorText(a.sanitizedError!)}');
        }
      }
    }
    return buf.toString().trim();
  }
}

class AIDiagnosticsRecorder {
  AIDiagnosticsRecorder._();
  static final AIDiagnosticsRecorder instance = AIDiagnosticsRecorder._();

  static const int maxHistory = 50;
  final List<RequestDiagnosticTrace> _traces = [];

  List<RequestDiagnosticTrace> get recentTraces => List.unmodifiable(_traces);
  RequestDiagnosticTrace? get latestTrace => _traces.isEmpty ? null : _traces.last;

  void record(RequestDiagnosticTrace trace) {
    _traces.add(trace);
    if (_traces.length > maxHistory) {
      _traces.removeAt(0);
    }
  }

  void clear() => _traces.clear();
}
