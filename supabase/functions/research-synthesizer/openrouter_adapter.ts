/// <reference path="../deno.d.ts" />
// ==============================================================================
// Nutrient Earth — Real OpenRouter Server-Side Provider Adapter
// High-resilience fallback research synthesis via OpenRouter.
// RESILIENCE: Circuit breaker, bounded retries, rate-limit 429 backoff.
// ==============================================================================

import {
  CircuitBreakerConfig,
  CircuitState,
  ResearchAnswerPayload,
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

export class OpenRouterCircuitBreakerOpenError extends Error {
  constructor(message = 'OpenRouter circuit breaker is OPEN due to repeated failures.') {
    super(message);
    this.name = 'OpenRouterCircuitBreakerOpenError';
  }
}

export class OpenRouterSensitiveDataError extends Error {
  constructor(message = 'Personal health data cannot be routed to public LLM endpoints.') {
    super(message);
    this.name = 'OpenRouterSensitiveDataError';
  }
}

export class OpenRouterProviderAdapter {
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
    this.apiKey =
      envOverrides?.apiKey ??
      Deno.env.get('OPENROUTER_API_KEY_SUPER') ??
      Deno.env.get('OPENROUTER_API_KEY') ??
      Deno.env.get('OPENROUTER_API_KEY_ULTRA') ??
      '';
    this.baseUrl = 'https://openrouter.ai/api/v1/chat/completions';
    this.defaultModel =
      envOverrides?.defaultModel ??
      Deno.env.get('OPENROUTER_MODEL_ID') ??
      'meta-llama/llama-3.3-70b-instruct';

    this.config = {
      failureThreshold: customConfig?.failureThreshold ?? 3,
      cooldownPeriodMs: customConfig?.cooldownPeriodMs ?? 45000,
      timeoutMs: customConfig?.timeoutMs ?? 12000,
      maxRetries: customConfig?.maxRetries ?? 1,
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

  public async synthesize(request: SynthesizerRequest, modelOverride?: string): Promise<ResearchAnswerPayload> {
    const startTime = Date.now();

    const rawClinical = ServerHealthPrivacyGuard.containsClinicalRecordsOrRx(request.query);
    if (rawClinical || (request.containsPersonalHealthData === true && request.isAuthenticatedSession !== true)) {
      throw new OpenRouterSensitiveDataError();
    }

    this.updateCircuitState();
    if (this.circuitState === 'OPEN') {
      throw new OpenRouterCircuitBreakerOpenError(
        `OpenRouter circuit breaker is OPEN (${this.consecutiveFailures} consecutive failures).`
      );
    }

    let modelToUse = modelOverride ?? this.defaultModel;
    const systemPrompt = buildUnifiedSystemPrompt(request, 'OR');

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
            'HTTP-Referer': 'https://nutrientearth.win',
            'X-Title': 'Nutrient Earth Intelligence',
          },
          body: JSON.stringify(requestBody),
          signal: controller.signal,
        });

        clearTimeout(timeoutId);

        if (response.status === 429) {
          this.recordFailure(true);
          lastError = new Error('OpenRouter 429: Rate limited');
          if (attempts <= this.config.maxRetries && modelToUse !== 'qwen/qwen-2.5-72b-instruct') {
            modelToUse = 'qwen/qwen-2.5-72b-instruct';
            await new Promise((r) => setTimeout(r, 800 * attempts));
            continue;
          }
          throw lastError;
        }

        if (!response.ok) {
          const errorText = await response.text().catch(() => '');
          const isAuthFailure = response.status === 401 || response.status === 403;
          if (!isAuthFailure && attempts <= this.config.maxRetries && modelToUse !== 'qwen/qwen-2.5-72b-instruct') {
            modelToUse = 'qwen/qwen-2.5-72b-instruct';
            continue;
          }
          this.recordFailure();
          const err = new Error(`OpenRouter HTTP ${response.status}: ${errorText.substring(0, 200)}`);
          (err as any).nonRetriable = isAuthFailure || response.status === 400 || response.status === 404;
          (err as any).httpStatus = response.status;
          throw err;
        }

        const data = await response.json();
        const contentStr = data?.choices?.[0]?.message?.content;
        if (!contentStr || typeof contentStr !== 'string') {
          this.recordFailure();
          throw new Error('OpenRouter returned an empty choices payload.');
        }

        const parsed = parseStructuredModelOutput(contentStr);
        const latencyMs = Date.now() - startTime;
        const tokenUsage = typeof data.usage?.total_tokens === 'number' ? data.usage.total_tokens : undefined;
        const isConversational = isConversationalQuery(request);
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
        this.recordSuccess(latencyMs);

        return {
          contractVersion: '2026.3',
          query: request.query,
          referenceId: String(parsed.referenceId || `REF-OR-${Date.now()}`),
          domainCategory: String(parsed.domainCategory || (isConversational ? 'Nutrient Earth Assistant' : 'Health Intelligence')),
          quickAnswer: quick || undefined,
          detailedExplanation: fullAnswer || undefined,
          answerSummary: fullAnswer,
          evidenceBadge: isConversational ? '' : String(parsed.evidenceBadge || (citations.length > 0 ? 'PEER REVIEWED EVIDENCE' : '')),
          effectivenessAssessment: String(parsed.effectivenessAssessment || 'neutral'),
          citations,
          claims: Array.isArray(parsed.claims) ? (parsed.claims as any) : [],
          practicalSteps: Array.isArray(parsed.practicalSteps) ? parsed.practicalSteps.map(String) : [],
          uncertaintyDisclaimer: isConversational ? '' : String(parsed.uncertaintyDisclaimer || ''),
          provider: 'OpenRouter Gateway',
          modelUsed: modelToUse,
          latencyMs,
          retryCount: attempts - 1,
          tokenUsage,
          correlationId: request.correlationId,
          generatedAt: new Date().toISOString(),
        };
      } catch (e: any) {
        clearTimeout(timeoutId);
        lastError = e;
        if (e?.nonRetriable === true) {
          break;
        }
        if (e.name === 'AbortError') {
          this.recordFailure();
          lastError = new Error(`OpenRouter timeout exceeded (${this.config.timeoutMs}ms)`);
        }
      }
    }

    throw lastError ?? new Error('OpenRouter inference failed after retries.');
  }
}
