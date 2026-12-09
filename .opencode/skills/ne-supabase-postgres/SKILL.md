---
name: ne-supabase-postgres
description: "Supabase/PostgreSQL engineering: schema design, idempotent migrations, RLS, indexes, tenant isolation, query performance. Use for supabase/migrations/**, schema, or data-access changes."
---

# Ne Supabase Postgres

## When to use
Supabase/PostgreSQL engineering: schema design, idempotent migrations, RLS, indexes, tenant isolation, query performance. Use for supabase/migrations/**, schema, or data-access changes.

## Load first
Load first: `supabase/migrations/` (latest relevant), `supabase/tests/`, `supabase/scripts/*rls*`, `AGENTS.md` security section.

## Procedure
1. Every user-data table: RLS enabled + owner-scoped policies (auth.uid() = user_id or equivalent), explicit WITH CHECK on writes; storage policies scoped by folder = uid.
2. Migrations must be idempotent (IF NOT EXISTS / drop-if-exists policies), ordered by timestamp, and backward compatible with existing data; never edit an applied migration.
3. Index FKs and hot query paths (see 20261203 optimization migrations); check advisor-style issues (RLS policy performance, unused indexes) before/after.
4. Never expose service-role keys to clients; Edge Functions verify caller JWT and run under RLS. No destructive prod operations without explicit authorization.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Migration SQL + RLS/policy rationale + verification query/test evidence (local/shadow only).
