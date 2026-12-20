/// <reference path="../deno.d.ts" />
// ==============================================================================
// Supabase Edge Function: avatar-studio
// Server-side AI Super Avatar Studio image generation.
//
// Security posture (mirrors research-synthesizer):
// - Strict CORS allowlist, verified user JWT required (401 without),
//   per-IP + per-user sliding rate limits, bounded JSON bodies.
// - The image-provider credential (GEMINI_API_KEY) is read server-side only
//   and never returned to or exposed in client code.
// - Requires explicit ai_personalization consent (fail closed).
// - Generated images are stored in the `avatars` Storage bucket under the
//   caller's own folder and referenced from public.profiles.avatar_config
//   via the existing guarded RPC; clients never write storage directly.
// ==============================================================================

import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import {
  buildStrictCorsHeaders,
  checkSlidingRateLimit,
  extractBearerJwt,
  extractClientIp,
  forbiddenOriginResponse,
  rateLimitExceededResponse,
  readBoundedJsonBody,
} from '../_shared/security.ts';

const BUCKET = 'avatars';
const MAX_PROMPT_CHARS = 500;
const ALLOWED_SKIN_TONES = new Set(['#F6E3CE', '#EAC9A8', '#E0AC69', '#C68642', '#8D5524', '#5C3836']);

function jsonResponse(
  body: Record<string, unknown>,
  status: number,
  headers: Record<string, string>,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...headers, 'Content-Type': 'application/json' },
  });
}

function base64ToBytes(base64: string): Uint8Array {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

serve(async (req: Request) => {
  const { headers: corsHeaders, originAllowed } =
    buildStrictCorsHeaders(req, 'POST, OPTIONS');
  const correlationId =
    req.headers.get('x-correlation-id')?.trim() || crypto.randomUUID();

  if (!originAllowed) {
    return forbiddenOriginResponse(corsHeaders, correlationId);
  }
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return jsonResponse(
      { error: 'Method Not Allowed. Use POST.', correlationId },
      405,
      corsHeaders,
    );
  }

  const clientIp = extractClientIp(req);
  const preAuthLimit = checkSlidingRateLimit(
    `avatar_ip:${clientIp}`,
    30,
    60_000,
  );
  if (!preAuthLimit.allowed) {
    return rateLimitExceededResponse(
      corsHeaders,
      preAuthLimit.retryAfterSeconds,
      correlationId,
    );
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';
  const supabaseAnonKey = Deno.env.get('SUPABASE_ANON_KEY') || '';
  const token = extractBearerJwt(req, supabaseAnonKey);
  if (!token) {
    return jsonResponse(
      {
        error: 'Unauthorized: Valid authenticated user session required.',
        code: 'AUTH_REQUIRED',
        correlationId,
      },
      401,
      corsHeaders,
    );
  }

  const supabase = createClient(supabaseUrl, supabaseAnonKey, {
    auth: { persistSession: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });

  const { data: userData, error: userErr } = await supabase.auth.getUser(token);
  const userId = userData?.user?.id ?? null;
  if (userErr || !userId) {
    return jsonResponse(
      {
        error: 'Unauthorized: Session invalid or expired. Please sign in again.',
        code: 'AUTH_SESSION_INVALID',
        correlationId,
      },
      401,
      corsHeaders,
    );
  }

  const userLimit = checkSlidingRateLimit(`avatar_user:${userId}`, 6, 60_000);
  if (!userLimit.allowed) {
    return rateLimitExceededResponse(
      corsHeaders,
      userLimit.retryAfterSeconds,
      correlationId,
    );
  }

  const { data: body, errorResponse } = await readBoundedJsonBody<
    Record<string, unknown>
  >(req, 64 * 1024, corsHeaders, correlationId);
  if (errorResponse) return errorResponse;
  if (!body) {
    return jsonResponse(
      { error: 'Invalid request body.', code: 'BAD_REQUEST', correlationId },
      400,
      corsHeaders,
    );
  }

  // Consent gate (fail closed): avatar generation is personalized AI use.
  const { data: consent } = await supabase
    .from('user_consents')
    .select('is_granted')
    .eq('user_id', userId)
    .eq('scope', 'ai_personalization')
    .maybeSingle();
  if (!consent || consent.is_granted !== true) {
    return jsonResponse(
      {
        error:
          'Avatar generation requires personalized AI consent. Enable it in Profile → Privacy, Consent & Feedback Controls.',
        code: 'CONSENT_REQUIRED',
        correlationId,
      },
      403,
      corsHeaders,
    );
  }

  const promptRaw = typeof body.prompt === 'string' ? body.prompt.trim() : '';
  const skinToneRaw =
    typeof body.skinTone === 'string' ? body.skinTone.trim() : '';
  if (!promptRaw) {
    return jsonResponse(
      { error: 'A prompt describing the avatar is required.', code: 'BAD_REQUEST', correlationId },
      400,
      corsHeaders,
    );
  }
  if (promptRaw.length > MAX_PROMPT_CHARS) {
    return jsonResponse(
      { error: `Prompt must be ${MAX_PROMPT_CHARS} characters or fewer.`, code: 'BAD_REQUEST', correlationId },
      400,
      corsHeaders,
    );
  }
  const skinTone = ALLOWED_SKIN_TONES.has(skinToneRaw) ? skinToneRaw : '#E0AC69';

  const apiKey = Deno.env.get('GEMINI_API_KEY') || '';
  if (!apiKey) {
    return jsonResponse(
      {
        error: 'Avatar generation is not configured on the server yet.',
        code: 'NOT_CONFIGURED',
        correlationId,
      },
      503,
      corsHeaders,
    );
  }

  const fullPrompt =
    `Create a friendly, tasteful illustrated avatar portrait for a health companion app. ` +
    `Style: soft painterly illustration, warm natural tones, centered bust portrait, plain soft background, no text. ` +
    `Skin tone: ${skinTone}. Subject and attire: ${promptRaw}`;

  let imageBytes: Uint8Array | null = null;
  let mimeType = 'image/png';
  try {
    const upstream = await fetch(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-image:generateContent',
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': apiKey,
        },
        body: JSON.stringify({
          contents: [{ parts: [{ text: fullPrompt }] }],
          generationConfig: { responseModalities: ['TEXT', 'IMAGE'] },
        }),
      },
    );
    if (!upstream.ok) {
      return jsonResponse(
        {
          error: 'Image provider unavailable. Please try again shortly.',
          code: 'PROVIDER_UNAVAILABLE',
          correlationId,
        },
        502,
        corsHeaders,
      );
    }
    const payload = await upstream.json();
    const parts = payload?.candidates?.[0]?.content?.parts ?? [];
    for (const part of parts) {
      const inline = part?.inlineData;
      if (inline?.data) {
        imageBytes = base64ToBytes(String(inline.data));
        mimeType = String(inline.mimeType || 'image/png');
        break;
      }
    }
  } catch (_) {
    return jsonResponse(
      {
        error: 'Image provider unavailable. Please try again shortly.',
        code: 'PROVIDER_UNAVAILABLE',
        correlationId,
      },
      502,
      corsHeaders,
    );
  }

  if (!imageBytes || imageBytes.length === 0) {
    return jsonResponse(
      {
        error: 'The image provider did not return an image. Try a different description.',
        code: 'NO_IMAGE',
        correlationId,
      },
      502,
      corsHeaders,
    );
  }

  const ext = mimeType.includes('jpeg') ? 'jpg' : 'png';
  const storagePath = `${userId}/avatar_${Date.now()}.${ext}`;
  const { error: uploadError } = await supabase.storage
    .from(BUCKET)
    .upload(storagePath, imageBytes, {
      contentType: mimeType,
      upsert: true,
    });
  if (uploadError) {
    return jsonResponse(
      {
        error: 'Generated avatar could not be saved. Please try again.',
        code: 'STORAGE_FAILED',
        correlationId,
      },
      502,
      corsHeaders,
    );
  }

  const { data: publicUrlData } = supabase.storage
    .from(BUCKET)
    .getPublicUrl(storagePath);
  const publicUrl = publicUrlData?.publicUrl ?? null;

  // Persist onto the caller's profile via the existing guarded RPC so the
  // avatar survives across devices. Best-effort: the image itself is
  // already stored and returned.
  const { error: rpcError } = await supabase.rpc('update_my_avatar_profile', {
    p_skin_tone: skinTone,
    p_avatar_config: {
      generatedAvatarPath: storagePath,
      generatedAvatarUrl: publicUrl,
      generatedAt: new Date().toISOString(),
      studio: 'ai_super_avatar_v1',
    },
  });
  if (rpcError) {
    return jsonResponse(
      {
        error: 'Avatar generated but could not be linked to your profile.',
        code: 'PROFILE_LINK_FAILED',
        generatedAvatarPath: storagePath,
        correlationId,
      },
      207,
      corsHeaders,
    );
  }

  return jsonResponse(
    {
      ok: true,
      generatedAvatarPath: storagePath,
      generatedAvatarUrl: publicUrl,
      skinTone,
      correlationId,
    },
    200,
    corsHeaders,
  );
});
