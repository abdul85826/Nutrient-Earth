---
name: ne-principal-architect
description: "Architecture decisions, boundaries, trade-offs and dependency mapping for Nutrient Earth. Use for system design, ADRs, module boundaries, cross-layer refactors, or evaluating new frameworks/libraries."
---

# Ne Principal Architect

## When to use
Architecture decisions, boundaries, trade-offs and dependency mapping for Nutrient Earth. Use for system design, ADRs, module boundaries, cross-layer refactors, or evaluating new frameworks/libraries.

## Load first
Load first: `AGENTS.md`, `client/lib/main.dart`, `client/lib/routing/app_router.dart`, `client/lib/core/{domain,services,config}`, `supabase/functions/research-synthesizer/model_registry.ts`, `vercel.json`, `scripts/build.js`.

## Procedure
1. Map current boundaries (client feature/domain/service layers, Edge adapters, Supabase) before proposing change; draw dependencies from imports, not assumptions.
2. State decision, alternatives, trade-offs, blast radius, migration/rollback path, and verification evidence. Prefer extending existing seams over new layers.
3. Record significant decisions as ADR-style notes in the task output (docs/ when requested); never impose a new architecture blindly.
4. Check the unified lifecycle skill `ne-engineering-lifecycle` for sequencing; delegate deep dives to specialist ne-* skills.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Design note or ADR draft with: context, decision, alternatives rejected, affected files, risks, verification plan. No code changes unless explicitly requested.
