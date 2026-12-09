---
name: ne-task-decomposition
description: "Convert large objectives into small, testable, independently verifiable tasks with dependencies and acceptance criteria. Use for planning features, repairs, migrations, or multi-file changes."
---

# Ne Task Decomposition

## When to use
Convert large objectives into small, testable, independently verifiable tasks with dependencies and acceptance criteria. Use for planning features, repairs, migrations, or multi-file changes.

## Load first
Load first: `ne-engineering-lifecycle`, existing task/issue conventions in repo (`docs/`, `.gsd/` if present), `AGENTS.md`.

## Procedure
1. Restate the objective, non-goals, and constraints; identify user-visible behavior and backend contracts.
2. Decompose into atomic tasks (one behavior, one owner, explicit file scope, dependencies, acceptance criteria, verification command). Order by dependency; mark parallel-safe tasks.
3. Cap task size so each is reviewable and testable in one iteration; split anything touching auth+UI+schema together.
4. Record tasks in the repo's existing ledger convention — do not invent a database or task service.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Task list with id, scope/files, dependencies, acceptance criteria, verification command per task.
