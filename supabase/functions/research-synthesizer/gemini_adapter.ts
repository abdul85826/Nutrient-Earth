/// <reference path="../deno.d.ts" />
// ==============================================================================
// Nutrient Earth — Real Gemini Server-Side Multimodal Provider Adapter
// Supports live text research synthesis, food plate image scanning, and nutritional extraction.
// DIRECTIVE: Explicit uncertainty scoring, strict image validation, zero fabricated nutrition.
// ==============================================================================

import {
  CircuitBreakerConfig,
  CircuitState,
  FoodAnalysisPayload,
  MultimodalImagePayload,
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

export class GeminiCircuitBreakerOpenError extends Error {
  constructor(message = 'Gemini circuit breaker is OPEN due to repeated failures.') {
    super(message);
    this.name = 'GeminiCircuitBreakerOpenError';
  }
}

export class GeminiValidationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'GeminiValidationError';
  }
}

export class GeminiSensitiveDataError extends Error {
  constructor(message = 'Personal health data cannot be routed to Gemini without approved safeguards.') {
    super(message);
    this.name = 'GeminiSensitiveDataError';
  }
}

export class GeminiProviderAdapter {
  private readonly apiKey: string;
  private readonly baseUrl: string;
  private readonly defaultModel: string;
  private readonly config: CircuitBreakerConfig;

  // Media validation constraints
  private static readonly MAX_IMAGE_SIZE_BYTES = 10 * 1024 * 1024; // 10MB
  private static readonly MAX_DOCUMENT_SIZE_BYTES = 12 * 1024 * 1024; // 12MB
  private static readonly MAX_VIDEO_SIZE_BYTES = 15 * 1024 * 1024; // 15MB
  private static readonly ALLOWED_MIME_TYPES = new Set(['image/jpeg', 'image/png', 'image/webp']);
  private static readonly ALLOWED_DOC_MIME_TYPES = new Set(['application/pdf']);
  private static readonly ALLOWED_VIDEO_MIME_TYPES = new Set([
    'video/mp4',
    'video/webm',
    'video/quicktime',
  ]);

  // Circuit breaker state
  private circuitState: CircuitState = 'CLOSED';
  private consecutiveFailures = 0;
  private lastFailureTime = 0;

  // Metrics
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
    this.apiKey = envOverrides?.apiKey ?? Deno.env.get('GEMINI_API_KEY') ?? '';
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta/models';
    this.defaultModel = envOverrides?.defaultModel ?? Deno.env.get('GEMINI_MODEL_ID') ?? 'gemini-3.5-flash-lite';

    this.config = {
      failureThreshold: customConfig?.failureThreshold ?? 3,
      cooldownPeriodMs: customConfig?.cooldownPeriodMs ?? 60000,
      timeoutMs: customConfig?.timeoutMs ?? 12000, // 12s for multimodal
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
    if (isThrottled) this.metrics.throttledRequests += 1;
    this.consecutiveFailures += 1;
    this.lastFailureTime = Date.now();
    this.metrics.lastFailureTime = this.lastFailureTime;

    if (this.circuitState === 'HALF_OPEN' || this.consecutiveFailures >= this.config.failureThreshold) {
      this.circuitState = 'OPEN';
      this.metrics.circuitState = 'OPEN';
    }
  }

  /**
   * Validates image, PDF document, or video MIME type, payload structure, and size.
   */
  public static validateMediaPayload(
    media: MultimodalMediaPayload | MultimodalImagePayload,
    allowedMimes: Set<string>,
    maxBytes: number,
    label: string
  ): string {
    if (!media.base64Data || media.base64Data.trim().length === 0) {
      throw new GeminiValidationError(`${label} base64 data cannot be empty.`);
    }

    const mime = (media.mimeType || '').toLowerCase().split(';')[0].trim();
    if (!allowedMimes.has(mime)) {
      throw new GeminiValidationError(`Unsupported ${label.toLowerCase()} MIME type: ${media.mimeType}.`);
    }

    const cleanBase64 = media.base64Data.replace(/^data:[^;]+;base64,/, '').trim();
    const estimatedBytes = Math.ceil((cleanBase64.length * 3) / 4);
    if (estimatedBytes < 16) {
      throw new GeminiValidationError(`${label} payload is empty or corrupted.`);
    }
    if (estimatedBytes > maxBytes) {
      throw new GeminiValidationError(
        `${label} size (${(estimatedBytes / (1024 * 1024)).toFixed(1)}MB) exceeds maximum allowed ${Math.round(maxBytes / (1024 * 1024))}MB limit.`
      );
    }
    return cleanBase64;
  }

  public static validateImagePayload(image: MultimodalImagePayload): void {
    GeminiProviderAdapter.validateMediaPayload(
      image,
      GeminiProviderAdapter.ALLOWED_MIME_TYPES,
      GeminiProviderAdapter.MAX_IMAGE_SIZE_BYTES,
      'Image'
    );
  }

  public static validateDocumentPayload(doc: MultimodalMediaPayload): void {
    GeminiProviderAdapter.validateMediaPayload(
      doc,
      GeminiProviderAdapter.ALLOWED_DOC_MIME_TYPES,
      GeminiProviderAdapter.MAX_DOCUMENT_SIZE_BYTES,
      'PDF document'
    );
  }

  public static validateVideoPayload(video: MultimodalMediaPayload): void {
    GeminiProviderAdapter.validateMediaPayload(
      video,
      GeminiProviderAdapter.ALLOWED_VIDEO_MIME_TYPES,
      GeminiProviderAdapter.MAX_VIDEO_SIZE_BYTES,
      'Video'
    );
  }

  /**
   * Synthesizes text or analyzes a meal plate image using Gemini API.
   */
  public async synthesize(request: SynthesizerRequest, modelOverride?: string): Promise<ResearchAnswerPayload> {
    const startTime = Date.now();

    // 1. Privacy Guardrail Check
    const rawClinical = ServerHealthPrivacyGuard.containsClinicalRecordsOrRx(request.query);
    if (rawClinical || (request.containsPersonalHealthData === true && request.isAuthenticatedSession !== true)) {
      throw new GeminiSensitiveDataError();
    }

    // 2. Circuit Breaker Check
    this.updateCircuitState();
    if (this.circuitState === 'OPEN') {
      throw new GeminiCircuitBreakerOpenError(
        `Gemini circuit breaker is OPEN due to repeated upstream failures.`
      );
    }

    // 3. Multimodal Payload Validation
    if (request.image) {
      GeminiProviderAdapter.validateImagePayload(request.image);
    }
    if (request.document) {
      GeminiProviderAdapter.validateDocumentPayload(request.document);
    }
    if (request.video) {
      GeminiProviderAdapter.validateVideoPayload(request.video);
    }

    let modelToUse = modelOverride ?? this.defaultModel;
    const isMediaAttachment = Boolean(request.image || request.document || request.video);
    const systemPrompt = isMediaAttachment ? undefined : buildUnifiedSystemPrompt(request, 'GEMINI');

    const userParts: Array<Record<string, unknown>> = [];
    if (request.document) {
      const cleanBase64 = GeminiProviderAdapter.validateMediaPayload(
        request.document,
        GeminiProviderAdapter.ALLOWED_DOC_MIME_TYPES,
        GeminiProviderAdapter.MAX_DOCUMENT_SIZE_BYTES,
        'PDF document'
      );
      userParts.push({
        inlineData: {
          mimeType: 'application/pdf',
          data: cleanBase64,
        },
      });
      userParts.push({
        text: `Analyze this uploaded PDF document for the Nutrient Earth scientific & health intelligence platform.
User request: ${request.query}
Instructions:
- Extract concrete numerical values, reference ranges, study design, sample size (N), outcomes, and methodological limitations directly from the PDF.
- If any pages, tables, or values are illegible, incomplete, or missing, explicitly note the limitation instead of guessing.
- NEVER fabricate PMIDs, DOIs, lab readings, or study statistics that do not appear in the document.
Respond ONLY with valid JSON matching:
{
  "referenceId": "REF-DOC-ANALYSIS",
  "domainCategory": "Document & Clinical PDF Extraction",
  "quickAnswer": "<Direct 1-sentence summary of document findings>",
  "detailedExplanation": "<Structured extraction of key findings, numeric values/units, methodology, and context>",
  "answerSummary": "<Summary of primary findings and limitations>",
  "evidenceBadge": "DOCUMENT ANALYSIS",
  "studyLimitations": "<Limitations or unclear sections noted in the PDF>",
  "citations": [],
  "practicalSteps": ["<Actionable next check or question for clinician/research review>"],
  "uncertaintyDisclaimer": "Document extractions summarize uploaded text and do not replace clinical diagnosis or independent peer review."
}`,
      });
    } else if (request.video) {
      const cleanBase64 = GeminiProviderAdapter.validateMediaPayload(
        request.video,
        GeminiProviderAdapter.ALLOWED_VIDEO_MIME_TYPES,
        GeminiProviderAdapter.MAX_VIDEO_SIZE_BYTES,
        'Video'
      );
      userParts.push({
        inlineData: {
          mimeType: request.video.mimeType,
          data: cleanBase64,
        },
      });
      userParts.push({
        text: `Analyze this uploaded health/nutrition video for the Nutrient Earth platform.
User request: ${request.query}
Instructions:
- Identify spoken and visual health/nutrition claims made in the video.
- Distinguish established human clinical consensus from unsupported or exaggerated claims.
- Explicitly note audio/visual quality limits or unverified claims rather than inventing evidence.
- NEVER fabricate fake PMIDs or DOIs.
Respond ONLY with valid JSON matching:
{
  "referenceId": "REF-VIDEO-AUDIT",
  "domainCategory": "Multimodal Video Claim & Evidence Audit",
  "quickAnswer": "<1-sentence direct assessment of the video's main claims>",
  "detailedExplanation": "<Detailed breakdown of claims heard/seen in the video and scientific accuracy>",
  "answerSummary": "<Overall evidence-based summary>",
  "evidenceBadge": "MULTIMODAL VIDEO AUDIT",
  "studyLimitations": "<Audio/video limits or lack of cited clinical evidence in clip>",
  "citations": [],
  "practicalSteps": ["<Practical evidence-based guidance or verification step>"],
  "uncertaintyDisclaimer": "Video audits evaluate claims presented in uploaded clips for educational review and are not medical advice."
}`,
      });
    } else if (request.image) {
      const cleanBase64 = request.image.base64Data.replace(/^data:image\/[a-z]+;base64,/, '');
      userParts.push({
        inlineData: {
          mimeType: request.image.mimeType,
          data: cleanBase64,
        },
      });

      const foodPrompt = `Analyze this food or nutrition label image scientifically for the Nutrient Earth clinical platform.
User prompt: ${request.query}
Identify visible ingredients, estimate total meal weight (grams), macronutrient breakdown, and key micronutrients.
CRITICAL NUTRITIONAL HONESTY & ACCURACY:
- If portion sizes, hidden fats, or ingredients are ambiguous, explicitly state uncertainties in "uncertaintyNotes" and mark portionConfidence as "low" or "medium".
- NEVER invent or fabricate precise nutrient counts for foods that cannot be identified with reasonable certainty.

Respond ONLY with a valid JSON object matching this schema:
{
  "referenceId": "REF-MEAL-SCAN",
  "domainCategory": "Multimodal Food Recognition & Nutrient Analysis",
  "quickAnswer": "<1 sentence identification of meal components>",
  "detailedExplanation": "<Detailed breakdown of ingredients, culinary preparation, and metabolic impacts>",
  "answerSummary": "<Full nutritional overview>",
  "evidenceBadge": "COMPUTER VISION • DIETARY ASSESSMENT",
  "foodAnalysis": {
    "identifiedFood": "<Primary dish name>",
    "confidenceScore": 0.85,
    "estimatedPortionGrams": 350,
    "portionConfidence": "medium",
    "calories": 480,
    "proteinGrams": 32,
    "carbohydrateGrams": 45,
    "fatGrams": 18,
    "fiberGrams": 6,
    "micronutrients": [
      { "name": "Potassium", "amount": 620, "unit": "mg" },
      { "name": "Magnesium", "amount": 55, "unit": "mg" }
    ],
    "uncertaintyNotes": "<Disclose visual limitations, e.g. unmeasured cooking oils or portion depth>",
    "healthObservations": ["<High protein density supports recovery>"]
  },
  "citations": [],
  "practicalSteps": ["<Meal optimization suggestion>"],
  "uncertaintyDisclaimer": "Visual nutritional estimations are approximate and intended for educational reference, not clinical dosing."
}`;
      userParts.push({ text: foodPrompt });
    } else {
      userParts.push({ text: request.query });
    }

    const historyContents = Array.isArray(request.conversationHistory)
      ? request.conversationHistory
          .filter((t) => t && (t.role === 'user' || t.role === 'assistant') && typeof t.content === 'string' && t.content.trim().length > 0)
          .slice(-8)
          .map((t) => ({ role: t.role === 'assistant' ? 'model' : 'user', parts: [{ text: t.content.trim() }] }))
      : [];

    const requestBody: Record<string, unknown> = {
      ...(systemPrompt ? { systemInstruction: { parts: [{ text: systemPrompt }] } } : {}),
      contents: [...historyContents, { role: 'user', parts: userParts }],
      generationConfig: {
        temperature: 0.2,
        maxOutputTokens: 2048,
        responseMimeType: 'application/json',
      },
    };

    let attempts = 0;
    let lastError: Error | null = null;
    const effectiveTimeoutMs = isMediaAttachment
      ? Math.max(this.config.timeoutMs, 25000)
      : this.config.timeoutMs;

    while (attempts <= this.config.maxRetries) {
      attempts++;
      const url = `${this.baseUrl}/${modelToUse}:generateContent?key=${this.apiKey}`;
      const controller = new AbortController();
      const timeoutId = setTimeout(() => controller.abort(), effectiveTimeoutMs);

      try {
        const response = await fetch(url, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(requestBody),
          signal: controller.signal,
        });

        clearTimeout(timeoutId);

        if (response.status === 429) {
          this.recordFailure(true);
          if (attempts <= this.config.maxRetries) {
            await new Promise((r) => setTimeout(r, 2000 * attempts));
            continue;
          }
          throw new Error('Gemini API rate limit exceeded (HTTP 429).');
        }

        if (!response.ok) {
          const errBody = await response.text().catch(() => '');
          const isAuthFailure = response.status === 401 || response.status === 403;
          if (!isAuthFailure && attempts <= this.config.maxRetries && modelToUse !== 'gemini-3.5-flash') {
            modelToUse = 'gemini-3.5-flash';
            continue;
          }
          const err = new Error(`Gemini HTTP ${response.status}: ${errBody.substring(0, 250)}`);
          (err as any).nonRetriable = isAuthFailure || response.status === 400 || response.status === 404;
          (err as any).httpStatus = response.status;
          throw err;
        }

        const data = await response.json();
        const candidateText = data.candidates?.[0]?.content?.parts?.[0]?.text;
        if (!candidateText || typeof candidateText !== 'string' || candidateText.trim().length === 0) {
          throw new Error('Gemini returned empty candidate content');
        }

        const parsed = parseStructuredModelOutput(candidateText);
        const latencyMs = Date.now() - startTime;
        const tokenUsage = typeof data.usageMetadata?.totalTokenCount === 'number'
          ? data.usageMetadata.totalTokenCount
          : undefined;
        this.recordSuccess(latencyMs);

        return this.mapToAnswerPayload(parsed, request, modelToUse, latencyMs, attempts - 1, tokenUsage);
      } catch (err: unknown) {
        clearTimeout(timeoutId);
        lastError = err instanceof Error ? err : new Error(String(err));
        if ((err as any)?.nonRetriable === true) {
          break;
        }
        if (attempts <= this.config.maxRetries) {
          await new Promise((r) => setTimeout(r, 600 * Math.pow(2, attempts - 1)));
        }
      }
    }

    this.recordFailure(false);
    throw lastError ?? new Error('Gemini invocation failed after retries');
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
    const foodAnalysis = parsed.foodAnalysis as FoodAnalysisPayload | undefined;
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
      referenceId: String(parsed.referenceId || `REF-GEMINI-${Date.now().toString(36).toUpperCase()}`),
      domainCategory: String(parsed.domainCategory || (isConversational ? 'Nutrient Earth Assistant' : 'Multimodal Nutritional Assessment')),
      quickAnswer: quick || undefined,
      detailedExplanation: fullAnswer || undefined,
      answerSummary: fullAnswer,
      evidenceBadge: isConversational ? '' : String(parsed.evidenceBadge || (citations.length > 0 ? 'PEER REVIEWED EVIDENCE' : '')),
      effectivenessAssessment: String(parsed.effectivenessAssessment || (isConversational ? 'neutral' : 'stronglySupported')),
      citations: citations,
      claims: Array.isArray(parsed.claims) ? (parsed.claims as any) : [],
      foodAnalysis: foodAnalysis,
      practicalSteps: Array.isArray(parsed.practicalSteps)
        ? parsed.practicalSteps.map(String)
        : [],
      uncertaintyDisclaimer: isConversational
        ? ''
        : String(parsed.uncertaintyDisclaimer || ''),
      provider: 'Google Gemini Multimodal AI',
      modelUsed: model,
      latencyMs: latencyMs,
      retryCount: retryCount,
      tokenUsage: tokenUsage,
      correlationId: request.correlationId,
      generatedAt: new Date().toISOString(),
    };
  }
}

