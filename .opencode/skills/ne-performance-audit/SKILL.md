---
name: ne-performance-audit
description: "Measure-first performance auditing: baselines, bottleneck classification, optimization verification. Use for slow screens/queries/APIs, bundle/startup issues, or any optimization claim."
---

# Ne Performance Audit

## When to use
Measure-first performance auditing: baselines, bottleneck classification, optimization verification. Use for slow screens/queries/APIs, bundle/startup issues, or any optimization claim.

## Load first
Load first: relevant telemetry/profiling entry points, `ne-dart-performance` for client, `ne-supabase-postgres` for queries, `ne-qa-verification`.

## Procedure
1. No optimization without a baseline: record metric, device/build, workload, and distribution (not just mean) before changing code.
2. Classify the bottleneck layer (render, isolate, I/O, network, DB, provider latency/cost) and fix only that layer.
3. Re-run the identical measurement after; publish before/after with variance. Revert changes that do not move the metric.
4. Watch total cost dimensions (time, memory, tokens/$) — see runaway-guard discipline for paid APIs.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Audit table: baseline → change → after, with verdict per optimization (kept/reverted).
