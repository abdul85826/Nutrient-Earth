// ==============================================================================
// Nutrient Earth — Shared Edge Function Security Utilities
// Enforces explicit CORS origin allowlists, strict JWT extraction, and
// bounded sliding-window rate limiting with zero arbitrary origin reflection.
// ==============================================================================

const EXACT_ALLOWED_ORIGINS = new Set<string>([
  'https://www.nutrientearth.win',
  'https://nutrientearth.win',
  'https://www.nutrientearth.com',
  'https://nutrientearth.com',
]);

const LOCAL_DEV_ORIGIN_PATTERN = /^http:\/\/(localhost|127\.0\.0\.1)(:\d{1,5})?$/;

function getConfiguredExtraOrigins(): Set<string> {
  const raw = Deno.env.get('ALLOWED_CORS_ORIGINS') || '';
  const extra = new Set<string>();
  for (const part of raw.split(',')) {
    const trimmed = part.trim();
    if (trimmed) extra.add(trimmed);
  }
  return extra;
}

export function isOriginAllowed(origin: string): boolean {
  if (!origin) return true; // Native mobile / non-browser request without Origin header
  if (EXACT_ALLOWED_ORIGINS.has(origin)) return true;
  if (LOCAL_DEV_ORIGIN_PATTERN.test(origin)) return true;
  return getConfiguredExtraOrigins().has(origin);
}

export function buildStrictCorsHeaders(
  req: Request,
  allowedMethods = 'POST, OPTIONS',
): { headers: Record<string, string>; originAllowed: boolean; origin: string } {
  const origin = (req.headers.get('Origin') || '').trim();
  const originAllowed = isOriginAllowed(origin);

  const headers: Record<string, string> = {
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-correlation-id',
    'Access-Control-Allow-Methods': allowedMethods,
    'Vary': 'Origin',
  };

  if (origin && originAllowed) {
    headers['Access-Control-Allow-Origin'] = origin;
  }

  return { headers, originAllowed, origin };
}

export function forbiddenOriginResponse(
  headers: Record<string, string>,
  correlationId: string,
): Response {
  return new Response(
    JSON.stringify({
      error: 'Forbidden: Request origin is not authorized.',
      code: 'CORS_ORIGIN_FORBIDDEN',
      correlationId,
    }),
    {
      status: 403,
      headers: { ...headers, 'Content-Type': 'application/json' },
    },
  );
}

export function extractBearerJwt(
  req: Request,
  supabaseAnonKey: string,
): string | null {
  const authHeader = (req.headers.get('Authorization') || '').trim();
  if (!authHeader.toLowerCase().startsWith('bearer ')) {
    return null;
  }
  const token = authHeader.substring(7).trim();
  if (
    !token ||
    token.length < 20 ||
    (supabaseAnonKey && token === supabaseAnonKey) ||
    token.startsWith('sb_publishable_')
  ) {
    return null;
  }
  return token;
}

export function extractClientIp(req: Request): string {
  const cfIp = req.headers.get('cf-connecting-ip')?.trim();
  if (cfIp) return cfIp;
  const xff = req.headers.get('x-forwarded-for')?.split(',')[0]?.trim();
  if (xff) return xff;
  return 'unknown';
}

interface RateBucket {
  timestamps: number[];
}

const MAX_RATE_BUCKETS = 500;
const rateBuckets = new Map<string, RateBucket>();

export function checkSlidingRateLimit(
  bucketKey: string,
  maxRequests: number,
  windowMs: number,
  nowMs = Date.now(),
): { allowed: boolean; retryAfterSeconds: number } {
  const cutoff = nowMs - windowMs;
  const existing = rateBuckets.get(bucketKey);
  const recent = existing ? existing.timestamps.filter((ts) => ts > cutoff) : [];

  if (recent.length >= maxRequests) {
    rateBuckets.set(bucketKey, { timestamps: recent });
    const oldest = recent[0];
    const retryAfterSeconds = Math.max(1, Math.ceil((oldest + windowMs - nowMs) / 1000));
    return { allowed: false, retryAfterSeconds };
  }

  recent.push(nowMs);
  if (rateBuckets.size >= MAX_RATE_BUCKETS && !rateBuckets.has(bucketKey)) {
    const firstKey = rateBuckets.keys().next().value;
    if (firstKey !== undefined) {
      rateBuckets.delete(firstKey);
    }
  }
  rateBuckets.set(bucketKey, { timestamps: recent });
  return { allowed: true, retryAfterSeconds: 0 };
}

export function rateLimitExceededResponse(
  headers: Record<string, string>,
  retryAfterSeconds: number,
  correlationId: string,
): Response {
  return new Response(
    JSON.stringify({
      error: 'Too many requests. Please wait briefly and try again.',
      code: 'RATE_LIMITED',
      errorCategory: 'RATE_LIMITED',
      retryAfterSeconds,
      correlationId,
    }),
    {
      status: 429,
      headers: {
        ...headers,
        'Content-Type': 'application/json',
        'Retry-After': String(retryAfterSeconds),
      },
    },
  );
}

export async function readBoundedJsonBody<T extends Record<string, unknown>>(
  req: Request,
  maxBytes: number,
  headers: Record<string, string>,
  correlationId: string,
): Promise<{ data?: T; errorResponse?: Response }> {
  const declaredLenHeader = req.headers.get('content-length');
  if (declaredLenHeader) {
    const declaredLen = Number(declaredLenHeader);
    if (Number.isFinite(declaredLen) && declaredLen > maxBytes) {
      return {
        errorResponse: new Response(
          JSON.stringify({
            error: 'Payload Too Large: Request body exceeds permitted limit.',
            code: 'PAYLOAD_TOO_LARGE',
            correlationId,
          }),
          { status: 413, headers: { ...headers, 'Content-Type': 'application/json' } },
        ),
      };
    }
  }

  let rawText = '';
  try {
    rawText = await req.text();
  } catch {
    return {
      errorResponse: new Response(
        JSON.stringify({ error: 'Bad Request: Unable to read request body.', correlationId }),
        { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
      ),
    };
  }

  const actualBytes = new TextEncoder().encode(rawText).byteLength;
  if (actualBytes > maxBytes) {
    return {
      errorResponse: new Response(
        JSON.stringify({
          error: 'Payload Too Large: Request body exceeds permitted limit.',
          code: 'PAYLOAD_TOO_LARGE',
          correlationId,
        }),
        { status: 413, headers: { ...headers, 'Content-Type': 'application/json' } },
      ),
    };
  }

  if (!rawText.trim()) {
    return { data: {} as T };
  }

  try {
    const parsed = JSON.parse(rawText);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return {
        errorResponse: new Response(
          JSON.stringify({ error: 'Bad Request: JSON object body required.', correlationId }),
          { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
        ),
      };
    }
    return { data: parsed as T };
  } catch {
    return {
      errorResponse: new Response(
        JSON.stringify({ error: 'Bad Request: Invalid JSON syntax.', correlationId }),
        { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } },
      ),
    };
  }
}
