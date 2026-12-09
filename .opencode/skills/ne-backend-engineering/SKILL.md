---
name: ne-backend-engineering
description: "Backend/API engineering for Nutrient Earth Edge Functions and services: validation, authentication, structured errors, rate limits, reliability. Use for supabase/functions/** or backend/** changes."
---

# Ne Backend Engineering

## When to use
Backend/API engineering for Nutrient Earth Edge Functions and services: validation, authentication, structured errors, rate limits, reliability. Use for supabase/functions/** or backend/** changes.

## Load first
Load first: `supabase/functions/_shared/security.ts`, the target function's `index.ts`, `supabase/config.toml` (`verify_jwt`), existing adapters' error/result types.

## Procedure
1. Enforce the existing security spine from `_shared/security.ts`: origin allowlist, bearer-JWT extraction (reject anon/publishable keys), per-IP/per-user sliding rate limits, bounded JSON body parsing. Never weaken.
2. Validate every input server-side (types, lengths, enums); fail closed with structured error codes + correlation IDs; never trust client-supplied userId/claims.
3. Preserve provider routing/models in `research-synthesizer` (`model_registry.ts`); add typed adapters behind the existing interfaces.
4. Verify with `tsc --noEmit` against the function tsconfig plus targeted tests; no production deploys without authorization.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Typed backend change + tsc/test evidence; error-contract notes.
