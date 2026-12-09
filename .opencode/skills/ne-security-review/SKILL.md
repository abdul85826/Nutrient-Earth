---
name: ne-security-review
description: "Independent security review for Nutrient Earth: threat modeling, authz/RLS, privacy, prompt injection, SSRF, secrets, supply chain. Use for security audits, diff reviews touching auth/data/network, or pre-release gates."
---

# Ne Security Review

## When to use
Independent security review for Nutrient Earth: threat modeling, authz/RLS, privacy, prompt injection, SSRF, secrets, supply chain. Use for security audits, diff reviews touching auth/data/network, or pre-release gates.

## Load first
Load first: `AGENTS.md`, `supabase/functions/_shared/security.ts`, `client/lib/core/config/{app_config,supabase_config}.dart`, `client/test/security_audit_test.dart`, storage/RLS migrations.

## Procedure
1. Review by STRIDE/OWASP: authn/authz, tenant isolation, injection (SQL/prompt/command), SSRF on user URLs, unsafe uploads, secret handling, dependency risk.
2. Verify secrets never reach client bundles/logs/prompts (config.json carries only publishable values; Edge holds provider/service keys). Cache keys hashed; no PHI in logs (debug-only previews noted).
3. Confirm web bridge origin validation (`stitch_view_web.dart`: host origin + iframe source match) and fail-closed guards remain intact.
4. Report findings with severity + file:line + concrete exploit scenario; no fix-by-disabling-controls. Delegate style review to ne-independent-review.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Findings list (severity, evidence, scenario, fix) or explicit clean bill with checks performed.
