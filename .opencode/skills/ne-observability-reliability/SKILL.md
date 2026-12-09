---
name: ne-observability-reliability
description: "Observability and reliability: structured logs, error taxonomy, diagnostics, correlation IDs, recovery paths. Use when adding/updating logging, error handling, retries, or health checks."
---

# Ne Observability Reliability

## When to use
Observability and reliability: structured logs, error taxonomy, diagnostics, correlation IDs, recovery paths. Use when adding/updating logging, error handling, retries, or health checks.

## Load first
Load first: `client/lib/core/domain/ai_gateway/ai_gateway_diagnostics.dart`, `client/lib/core/services/telemetry_service.dart`, Edge correlation-id handling in `research-synthesizer/index.ts`.

## Procedure
1. Log structure, not secrets: provider/model/latency/status/counts and correlation IDs are fine; queries/PHI only as minimized debug previews (debug-only), never in release paths or shared sinks.
2. Every failure path gets a typed category (AIErrorCategory, Edge error codes) and a user-safe message; diagnostics UI hidden in release.
3. Retries bounded with backoff/circuit breakers; preserve last-good state (e.g. previous daily-article set) on failure instead of blank screens.
4. Make failures observable without making them noisy: sampled, throttled, and linked by correlation ID across client→Edge.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Observability change + evidence that errors are classified, correlated, and PII-free.
