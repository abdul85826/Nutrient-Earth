---
name: ne-dart-performance
description: "Dart/Flutter performance: profiling, isolates, startup, rendering/jank, memory, battery and latency. Use when something is slow, janky, leaking, or before optimizing."
---

# Ne Dart Performance

## When to use
Dart/Flutter performance: profiling, isolates, startup, rendering/jank, memory, battery and latency. Use when something is slow, janky, leaking, or before optimizing.

## Load first
Load first: `ne-performance-audit` (measure-first rules), DevTools/timeline for the flow in question, `client/lib/core/services/telemetry_service.dart` if applicable.

## Procedure
1. Measure before optimizing: reproduce with profile build + DevTools timeline/memory; record baseline numbers and device/build mode.
2. Classify bottleneck (build/layout/paint, isolate contention, I/O, network, JSON, list rendering) before touching code; prefer const/pagination/backpack fixes over rewrites.
3. Use isolates only for proven CPU-bound work off the UI thread; keep isolate contracts typed and cancellable.
4. Re-measure after change; report before/after numbers — never claim improvement without evidence.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Baseline + post-change measurements, changed files, and regression test results.
