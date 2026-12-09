/// <reference path="../deno.d.ts" />
// ==============================================================================
// Nutrient Earth — Real Groq Server-Side Provider Adapter
// High-throughput, low-latency research synthesis and intent routing via Groq Cloud.
// RESILIENCE: Circuit breaker, bounded exponential retries, rate-limit 429 backoff.
// ==============================================================================

import {
  CircuitBreakerConfig,
  CircuitState,
  MultimodalMediaPayload,
  ResearchAnswerPayload,
  ResearchCitationPayload,
  SynthesizerRequest,
  AdapterOperationalMetrics,
} from './types.ts';
import { ServerHealthPrivacyGuard } from './health_privacy_guard.ts';
import {
  buildUnifiedSystemPrompt,
  isConversationalQuery,
  parseStructuredModelOutput,
  sanitizeVerifiedCitationsDetailed,
} from './json_extract.ts';

export class GroqCircuitBreakerOpenError extends Error {
  constructor(message = 'Groq circuit breaker is OPEN due to repeated failures or rate limiting.') {
    super(message);
    this.name = 'GroqCircuitBreakerOpenError';
  }
}

export class GroqSensitiveDataError extends Error {
  constructor(message = 'Personal health data cannot be routed to Groq.') {
    super(message);
    this.name = 'GroqSensitiveDataError';
  }
}

export class AudioValidationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'AudioValidationError';
  }
}

export class GroqProviderAdapter {
  private readonly apiKey: string;
  private readonly baseUrl: string;
  private readonly defaultModel: string;
  private readonly config: CircuitBreakerConfig;

  // Circuit breaker state
  private circuitState: CircuitState = 'CLOSED';
  private consecutiveFailures = 0;
  private lastFailureTime = 0;

  // Operational metrics
  private metrics: AdapterOperationalMetrics = {
    totalRequests: 0,
    successfulRequests: 0,
    failedRequests: 0,
    throttledRequests: 0,
    circuitState: 'CLOSED',
  };

  constructor(
    customConfig?: Partial<CircuitBreakerConfig>,
    envOverrides?: { apiKey?: string; defaultModel?: string }
  ) {
    this.apiKey = envOverrides?.apiKey ?? Deno.env.get('GROQ_API_KEY') ?? '';
    this.baseUrl = 'https://api.groq.com/openai/v1/chat/completions';
    this.defaultModel = envOverrides?.defaultModel ?? Deno.env.get('GROQ_MODEL_ID') ?? 'qwen/qwen3.8-27b';

    this.config = {
      failureThreshold: customConfig?.failureThreshold ?? 3,
      cooldownPeriodMs: customConfig?.cooldownPeriodMs ?? 45000, // 45s cooldown
      timeoutMs: customConfig?.timeoutMs ?? 12000,               // 12s timeout
      maxRetries: customConfig?.maxRetries ?? 1,                // max 1 bounded transient retry
    };
  }

  public isProviderAvailable(): boolean {
    if (!this.apiKey || this.apiKey.trim().length === 0) return false;
    this.updateCircuitState();
    return this.circuitState !== 'OPEN';
  }

  public getModelId(): string {
    return this.defaultModel;
  }

  public getCircuitState(): CircuitState {
    this.updateCircuitState();
    return this.circuitState;
  }

  public getMetrics(): Readonly<AdapterOperationalMetrics> {
    return { ...this.metrics, circuitState: this.getCircuitState() };
  }

  private static readonly MAX_AUDIO_BYTES = 10 * 1024 * 1024;
  private static readonly ALLOWED_AUDIO_MIME_TYPES = new Set([
    'audio/wav',
    'audio/wave',
    'audio/x-wav',
    'audio/mpeg',
    'audio/mp3',
    'audio/mp4',
    'audio/m4a',
    'audio/x-m4a',
    'audio/ogg',
    'audio/webm',
  ]);

  /**
   * Transcribes user audio via Groq Whisper (`whisper-large-v3`).
   * Validates media size & container strictly and never fabricates speech.
   */
  public async transcribeAudio(audio: MultimodalMediaPayload): Promise<string> {
    if (!this.apiKey || this.apiKey.trim().length === 0) {
      throw new Error('Groq API key is not configured for Whisper speech transcription.');
    }
    const rawB64 = (audio.base64Data || '').replace(/^data:[^;]+;base64,/, '').trim();
    if (!rawB64) {
      throw new AudioValidationError('Audio payload cannot be empty.');
    }

    const mime = (audio.mimeType || 'audio/wav').toLowerCase().split(';')[0].trim();
    if (!GroqProviderAdapter.ALLOWED_AUDIO_MIME_TYPES.has(mime)) {
      throw new AudioValidationError(`Unsupported audio MIME type: ${mime}`);
    }

    let bytes: Uint8Array;
    try {
      const bin = atob(rawB64);
      bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) {
        bytes[i] = bin.charCodeAt(i);
      }
    } catch {
      throw new AudioValidationError('Malformed base64 encoding in audio payload.');
    }

    if (bytes.length < 64) {
      throw new AudioValidationError(`Audio payload is too short (${bytes.length} bytes) to contain speech.`);
    }
    if (bytes.length > GroqProviderAdapter.MAX_AUDIO_BYTES) {
      throw new AudioValidationError('Audio payload exceeds maximum 10MB limit.');
    }

    const ext = mime.includes('wav')
      ? 'wav'
      : mime.includes('ogg')
      ? 'ogg'
      : mime.includes('webm')
      ? 'webm'
      : mime.includes('mp4') || mime.includes('m4a')
      ? 'm4a'
      : 'mp3';
    const fileName = audio.fileName?.trim() || `voice_inquiry.${ext}`;

    const formData = new FormData();
    formData.append('file', new Blob([bytes.buffer as ArrayBuffer], { type: mime }), fileName);
    formData.append('model', 'whisper-large-v3');
    formData.append('response_format', 'json');

    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), 18000);
    try {
      const response = await fetch('https://api.groq.com/openai/v1/audio/transcriptions', {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${this.apiKey}`,
          'User-Agent': 'NutrientEarth-EdgeGateway/1.0',
        },
        body: formData,
        signal: controller.signal,
      });
      clearTimeout(timeoutId);

      if (!response.ok) {
        const errBody = await response.text().catch(() => '');
        const err = new Error(`Groq Whisper HTTP ${response.status}: ${errBody.substring(0, 200)}`);
        (err as any).httpStatus = response.status;
        throw err;
      }

      const data = await response.json();
      const transcript = typeof data?.text === 'string' ? data.text.trim() : '';
      if (!transcript) {
        throw new AudioValidationError('No recognizable speech detected in the uploaded audio recording.');
      }
      return transcript;
    } catch (err) {
      clearTimeout(timeoutId);
      throw err;
    }
  }

  private updateCircuitState(): void {
    if (this.circuitState === 'OPEN') {
      const elapsed = Date.now() - this.lastFailureTime;
      if (elapsed >= this.config.cooldownPeriodMs) {
        this.circuitState = 'HALF_OPEN';
      }
    }
  }

  private recordSuccess(latencyMs: number): void {
    this.metrics.totalRequests += 1;
    this.metrics.successfulRequests += 1;
    this.metrics.lastLatencyMs = latencyMs;
    this.consecutiveFailures = 0;
    this.circuitState = 'CLOSED';
    this.metrics.circuitState = 'CLOSED';
  }

  private recordFailure(isThrottled = false): void {
    this.metrics.totalRequests += 1;
    this.metrics.failedRequests += 1;
    if (isThrottled) {
      this.metrics.throttledRequests += 1;
    }
    this.consecutiveFailures += 1;
    this.lastFailureTime = Date.now();
    this.metrics.lastFailureTime = this.lastFailureTime;

    if (this.circuitState === 'HALF_OPEN' || this.consecutiveFailures >= this.config.failureThreshold) {
      this.circuitState = 'OPEN';
      this.metrics.circuitState = 'OPEN';
    }
  }

  /**
   * Executes a structured research synthesis request against Groq.
   */
  public async synthesize(request: SynthesizerRequest, modelOverride?: string): Promise<ResearchAnswerPayload> {
    const startTime = Date.now();

    // 1. Pre-Execution Health Privacy Guardrail: isolate unauthenticated or raw clinical Rx/biomarker dumps
    const rawClinical = ServerHealthPrivacyGuard.containsClinicalRecordsOrRx(request.query);
    if (rawClinical || (request.containsPersonalHealthData === true && request.isAuthenticatedSession !== true)) {
      throw new GroqSensitiveDataError();
    }

    // 2. Circuit Breaker Evaluation
    this.updateCircuitState();
    if (this.circuitState === 'OPEN') {
      throw new GroqCircuitBreakerOpenError(
        `Groq circuit breaker is OPEN (${this.consecutiveFailures} consecutive failures). Cooldown active.`
      );
    }

    let modelToUse = modelOverride ?? this.defaultModel;
    const systemPrompt = buildUnifiedSystemPrompt(request, 'GROQ');
    const historyMessages = Array.isArray(request.conversationHistory)
      ? request.conversationHistory
          .filter((t) => t && (t.role === 'user' || t.role === 'assistant') && typeof t.content === 'string' && t.content.trim().length > 0)
          .slice(-8)
          .map((t) => ({ role: t.role, content: t.content.trim() }))
      : [];

    let attempts = 0;
    let lastError: Error | null = null;

    while (attempts <= this.config.maxRetries) {
      attempts++;
      const requestBody = {
        model: modelToUse,
        messages: [
          { role: 'system', content: systemPrompt },
          ...historyMessages,
          { role: 'user', content: request.query },
        ],
        response_format: { type: 'json_object' },
        temperature: 0.3,
        max_tokens: 1500,
      };
      const controller = new AbortController();
      const timeoutId = setTimeout(() => controller.abort(), this.config.timeoutMs);

      try {
        const response = await fetch(this.baseUrl, {
          method: 'POST',
          headers: {
            'Authorization': `Bearer ${this.apiKey}`,
            'Content-Type': 'application/json',
            'User-Agent': 'NutrientEarth-EdgeGateway/1.0',
          },
          body: JSON.stringify(requestBody),
          signal: controller.signal,
        });

        clearTimeout(timeoutId);

        if (response.status === 429) {
          const retryAfterSec = parseInt(response.headers.get('Retry-After') || '2', 10);
          this.recordFailure(true);
          if (attempts <= this.config.maxRetries) {
            await new Promise((r) => setTimeout(r, Math.min(retryAfterSec * 1000, 3000)));
            continue;
          }
          throw new Error(`Groq rate limit exceeded (HTTP 429). Retry-After: ${retryAfterSec}s`);
        }

        if (!response.ok) {
          const errorText = await response.text().catch(() => '');
          const isAuthFailure = response.status === 401 || response.status === 403;
          if (!isAuthFailure && attempts <= this.config.maxRetries && modelToUse !== 'openai/gpt-oss-120b') {
            modelToUse = 'openai/gpt-oss-120b';
            continue;
          }
          const err = new Error(`Groq HTTP ${response.status}: ${errorText.substring(0, 200)}`);
          (err as any).nonRetriable = isAuthFailure || response.status === 400 || response.status === 404;
          (err as any).httpStatus = response.status;
          throw err;
        }

        const data = await response.json();
        const contentStr = data.choices?.[0]?.message?.content;
        if (!contentStr || typeof contentStr !== 'string' || contentStr.trim().length === 0) {
          throw new Error('Groq returned empty response payload');
        }

        const parsed = parseStructuredModelOutput(contentStr);
        const latencyMs = Date.now() - startTime;
        const tokenUsage = typeof data.usage?.total_tokens === 'number' ? data.usage.total_tokens : undefined;
        this.recordSuccess(latencyMs);

        return this.mapToAnswerPayload(parsed, request, modelToUse, latencyMs, attempts - 1, tokenUsage);
      } catch (err: unknown) {
        clearTimeout(timeoutId);
        lastError = err instanceof Error ? err : new Error(String(err));
        if ((err as any)?.nonRetriable === true) {
          break;
        }

        // Retry transient network or 503 errors
        if (attempts <= this.config.maxRetries) {
          await new Promise((r) => setTimeout(r, 500 * Math.pow(2, attempts - 1)));
        }
      }
    }

    this.recordFailure(false);
    throw lastError ?? new Error('Groq invocation failed after retries');
  }

  private mapToAnswerPayload(
    parsed: Record<string, unknown>,
    request: SynthesizerRequest,
    model: string,
    latencyMs: number,
    retryCount: number,
    tokenUsage?: number
  ): ResearchAnswerPayload {
    const query = request.query;
    const isConversational = isConversationalQuery(request) ||
      String(parsed.domainCategory || '').toLowerCase().includes('assistant');

    const { kept: citations, dropped: provenanceDropped } = sanitizeVerifiedCitationsDetailed(
      parsed.citations,
      request.groundingContext,
    );
    if (provenanceDropped.length > 0) {
      console.log(JSON.stringify({ event: 'citation_provenance_dropped', dropped: provenanceDropped }));
    }
    const quick = String(parsed.quickAnswer || '').trim();
    const detailed = String(parsed.detailedExplanation || '').trim();
    const rawSummary = String(parsed.answerSummary || '').trim();
    const fullAnswer = detailed.length >= rawSummary.length && detailed.length > 0
      ? detailed
      : (rawSummary.length > 0 ? rawSummary : quick);

    return {
      contractVersion: '2026.3',
      query: query,
      referenceId: String(parsed.referenceId || `REF-GROQ-${Date.now().toString(36).toUpperCase()}`),
      domainCategory: String(parsed.domainCategory || (isConversational ? 'Nutrient Earth Assistant' : 'Nutritional Biochemistry')),
      quickAnswer: quick || undefined,
      detailedExplanation: fullAnswer || undefined,
      answerSummary: fullAnswer,
      evidenceBadge: isConversational ? '' : String(parsed.evidenceBadge || (citations.length > 0 ? 'PEER REVIEWED EVIDENCE' : '')),
      effectivenessAssessment: String(parsed.effectivenessAssessment || (isConversational ? 'neutral' : 'moderatelySupported')),
      comparisonCallout: parsed.comparisonCallout ? String(parsed.comparisonCallout) : undefined,
      comparisonIndex: typeof parsed.comparisonIndex === 'number' ? parsed.comparisonIndex : undefined,
      citations: citations,
      claims: Array.isArray(parsed.claims) ? parsed.claims : [],
      practicalSteps: Array.isArray(parsed.practicalSteps)
        ? parsed.practicalSteps.map(String)
        : [],
      uncertaintyDisclaimer: isConversational
        ? ''
        : String(parsed.uncertaintyDisclaimer || ''),
      provider: 'Groq Cloud High-Speed Inference',
      modelUsed: model,
      latencyMs: latencyMs,
      retryCount: retryCount,
      tokenUsage: tokenUsage,
      correlationId: request.correlationId,
      generatedAt: new Date().toISOString(),
    };
  }
}

