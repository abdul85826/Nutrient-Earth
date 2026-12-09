---
name: ne-engineering-lifecycle
description: "Unified engineering lifecycle for Nutrient Earth combining GSD planning, Roo-style role separation, and Ralph-style bounded iteration: DISCOVER→CLARIFY→PLAN→DECOMPOSE→IMPLEMENT→TEST→REVIEW→VERIFY→DOCUMENT. Use at the start of any non-trivial task."
---

# Ne Engineering Lifecycle

## When to use
Unified engineering lifecycle for Nutrient Earth combining GSD planning, Roo-style role separation, and Ralph-style bounded iteration: DISCOVER→CLARIFY→PLAN→DECOMPOSE→IMPLEMENT→TEST→REVIEW→VERIFY→DOCUMENT. Use at the start of any non-trivial task.

## Load first
Load first: `AGENTS.md`, `git status`/`git diff` (preserve WIP), relevant ne-* specialist skill for the domain.

## Procedure
1. DISCOVER: inspect repo, existing implementations, tests, and constraints before creating anything. CLARIFY: surface ambiguity/risk; ask instead of assuming on high-risk points.
2. PLAN+DECOMPOSE: atomic tasks with owner, file scope, dependencies, acceptance criteria, verification command (delegate to ne-task-decomposition). Roles stay separate: research/plan vs implement vs independent review — never self-approve your own diff.
3. IMPLEMENT one bounded task per iteration (Ralph: inspect→implement→test→review→record; max 3 retries per approach, then stop and escalate; no endless loops, no self-modification, no autonomous deploys). Avoid parallel agents editing the same files.
4. TEST targeted first, then broad regression; REVIEW the actual diff via ne-independent-review; VERIFY empirically; DOCUMENT outcomes/blockers honestly. Stop when acceptance criteria pass.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Task ledger + per-iteration record: hypothesis, change, tests run with results, review verdict, remaining blockers.
