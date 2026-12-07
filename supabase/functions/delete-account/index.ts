/// <reference path="../deno.d.ts" />
// ==============================================================================
// Supabase Edge Function: delete-account
// Permanent, cryptographically authenticated user account & data deletion.
// 1. Verifies caller JWT via Supabase Auth (never trusts client-supplied userId)
// 2. Requires explicit `{ confirm: "DELETE" }` confirmation body
// 3. Purges user files from `health-reports` storage bucket
// 4. Deletes RESTRICT-constrained clinical records, allergies, medications,
//    biomarkers, app installations, and memory tables scoped to `user.id`
// 5. Deletes `auth.users` identity via Admin API (cascading all remaining FKs)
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

async function purgeUserStorageFolder(
  adminClient: ReturnType<typeof createClient>,
  bucket: string,
  prefix: string
): Promise<number> {
  let removedCount = 0;
  let offset = 0;
  const pageSize = 100;

  while (true) {
    const { data: items, error } = await adminClient.storage
      .from(bucket)
      .list(prefix, { limit: pageSize, offset });

    if (error || !items || items.length === 0) {
      break;
    }

    const filePaths: string[] = [];
    for (const item of items) {
      if (!item.name) continue;
      const fullPath = `${prefix}/${item.name}`;
      if (item.id == null) {
        // Folder entry: recurse into subfolder
        removedCount += await purgeUserStorageFolder(adminClient, bucket, fullPath);
      } else {
        filePaths.push(fullPath);
      }
    }

    if (filePaths.length > 0) {
      const { error: removeErr } = await adminClient.storage.from(bucket).remove(filePaths);
      if (removeErr) {
        throw new Error(`Failed removing storage files in ${bucket}: ${removeErr.message}`);
      }
      removedCount += filePaths.length;
    }

    if (items.length < pageSize) {
      break;
    }
    offset += pageSize;
  }

  return removedCount;
}

serve(async (req: Request) => {
  const { headers: corsHeaders, originAllowed } = buildStrictCorsHeaders(req, 'POST, OPTIONS');
  const correlationId = req.headers.get('x-correlation-id')?.trim() || crypto.randomUUID();

  if (!originAllowed) {
    return forbiddenOriginResponse(corsHeaders, correlationId);
  }

  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return new Response(
      JSON.stringify({ error: 'Method Not Allowed. Use POST.', correlationId }),
      { status: 405, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
    );
  }

  try {
    const clientIp = extractClientIp(req);
    const ipLimit = checkSlidingRateLimit(`del_ip:${clientIp}`, 15, 15 * 60_000);
    if (!ipLimit.allowed) {
      return rateLimitExceededResponse(corsHeaders, ipLimit.retryAfterSeconds, correlationId);
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';
    const supabaseAnonKey = Deno.env.get('SUPABASE_ANON_KEY') || '';
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';

    if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
      return new Response(
        JSON.stringify({ error: 'Server account deletion service is misconfigured.', correlationId }),
        { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
      );
    }

    const token = extractBearerJwt(req, supabaseAnonKey);
    if (!token) {
      return new Response(
        JSON.stringify({ error: 'Unauthorized: Valid authenticated user session required.', correlationId }),
        { status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
      );
    }

    const userClient = createClient(supabaseUrl, supabaseAnonKey, {
      auth: { persistSession: false },
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const { data: userData, error: userErr } = await userClient.auth.getUser(token);
    const user = userData?.user;
    if (userErr || !user || !user.id) {
      return new Response(
        JSON.stringify({ error: 'Unauthorized: Session expired or invalid.', correlationId }),
        { status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
      );
    }

    const parsedBody = await readBoundedJsonBody<Record<string, unknown>>(
      req,
      64 * 1024,
      corsHeaders,
      correlationId,
    );
    if (parsedBody.errorResponse) {
      return parsedBody.errorResponse;
    }
    const body = parsedBody.data ?? {};
    if (body?.confirm !== 'DELETE') {
      return new Response(
        JSON.stringify({ error: 'Confirmation required: send { "confirm": "DELETE" }.', correlationId }),
        { status: 400, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
      );
    }

    const userId = user.id;
    const userLimit = checkSlidingRateLimit(`del_user:${userId}`, 5, 15 * 60_000);
    if (!userLimit.allowed) {
      return rateLimitExceededResponse(corsHeaders, userLimit.retryAfterSeconds, correlationId);
    }

    const adminClient = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // 1. Purge user-uploaded files in private `health-reports` bucket (`<userId>/...`)
    const storageObjectsRemoved = await purgeUserStorageFolder(adminClient, 'health-reports', userId);

    // 2. Delete ON DELETE RESTRICT tables referencing `auth.users(id)` and non-cascading rows
    const userScopedTables = [
      'biomarker_observations',
      'clinical_records',
      'user_allergies',
      'user_medications',
      'app_installations',
      'knowledge_lineage_edges',
      'knowledge_lineage_nodes',
      'ai_execution_records',
      'trace_spans',
    ];

    for (const table of userScopedTables) {
      const { error: delErr } = await adminClient
        .from(table)
        .delete()
        .eq('user_id', userId);
      if (delErr) {
        // Ignore undefined_table if optional audit table wasn't created in an environment;
        // fail closed on real RESTRICT FK table errors so auth.admin.deleteUser isn't half-run.
        const msg = (delErr.message || '').toLowerCase();
        const isMissingTable = delErr.code === '42P01' || delErr.code === 'PGRST205' || msg.includes('could not find the table');
        const isMissingCol = delErr.code === '42703' || msg.includes('column') && msg.includes('does not exist');
        if (!isMissingTable && !isMissingCol) {
          throw new Error(`Failed purging ${table}: ${delErr.message}`);
        }
      }
    }

    // Also clear any rows where user was recorded as actor_id
    for (const actorTable of ['knowledge_change_events', 'verification_audit_logs']) {
      await adminClient.from(actorTable).update({ actor_id: null }).eq('actor_id', userId).then(() => {}, () => {});
    }

    // 3. Delete Supabase Auth user (cascades all ON DELETE CASCADE user tables:
    //    profiles, user_daily_tasks, ai_conversations, ai_messages, bitemporal_personal_facts,
    //    personal_health_memory, health_reports, communication_preferences, etc.)
    const { error: authDelErr } = await adminClient.auth.admin.deleteUser(userId);
    if (authDelErr) {
      throw new Error(`Auth account removal failed: ${authDelErr.message}`);
    }

    console.log(JSON.stringify({
      event: 'account_deleted_permanently',
      correlationId,
      userTag: userId.slice(0, 8),
      storageObjectsRemoved,
      deletedAt: new Date().toISOString(),
    }));

    return new Response(
      JSON.stringify({
        deleted: true,
        userId,
        storageObjectsRemoved,
        deletedAt: new Date().toISOString(),
        correlationId,
      }),
      { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
    );
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    console.error(`[delete-account] Error (${correlationId}): ${message}`);
    return new Response(
      JSON.stringify({
        error: 'Unable to complete account deletion right now. No partial sign-out was forced.',
        correlationId,
      }),
      { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
    );
  }
});
