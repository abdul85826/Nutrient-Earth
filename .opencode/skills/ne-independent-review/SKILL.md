---
name: ne-independent-review
description: "Independent diff/code review in the CodeRabbit style: bug/regression detection, security/privacy, maintainability, test-quality — with severity and file references. Use to review any diff before declaring done (reviewer ≠ author)."
---

# Ne Independent Review

## When to use
Independent diff/code review in the CodeRabbit style: bug/regression detection, security/privacy, maintainability, test-quality — with severity and file references. Use to review any diff before declaring done (reviewer ≠ author).

## Load first
Load first: `git diff` for the change under review, surrounding code/tests, `AGENTS.md` constraints, specialist skills (ne-security-review, ne-qa-verification) as needed.

## Procedure
1. Review the actual diff line-by-line against: correctness, regression risk, auth/RLS/privacy, error handling, performance, accessibility, and test adequacy (tests assert behavior/context, not just rendering).
2. Every finding: severity (critical/major/minor/nit), file:line, concrete failure scenario, suggested fix. Distinguish verified defects from questions/assumptions.
3. Check WIP preservation (no unrelated churn, no drive-by refactors), provider/model preservation, and that tests actually executed (counts/commands), not merely compiled.
4. Do not claim an external CodeRabbit integration exists; this skill is the independent-review discipline itself. Fix findings in a fresh pass, then re-review the delta.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Review report: verdict (approve/request-changes), findings by severity with file refs, test-evidence check.
