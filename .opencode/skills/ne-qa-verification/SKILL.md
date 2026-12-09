---
name: ne-qa-verification
description: "QA and verification engineering for Nutrient Earth: unit/widget/integration/browser/API/device testing with empirical evidence. Use to validate any change or run regression gates."
---

# Ne Qa Verification

## When to use
QA and verification engineering for Nutrient Earth: unit/widget/integration/browser/API/device testing with empirical evidence. Use to validate any change or run regression gates.

## Load first
Load first: `client/test/` layout, `.github/workflows/deploy.yml` (CI runs only 2 files — run full non-live locally), `supabase/tests/`.

## Procedure
1. Test at meaningful behavioral boundaries: pure domain logic, captured backend request context, persistence/migration behavior, rendering at constrained sizes.
2. Use the official flutter entrypoint (PATH without WindowsApps entries on this machine — see ne-release-verification) with --no-pub for hermetic runs; never run live production API tests or mutate prod data.
3. Fake providers/clients at seams (AIModelRouter subclass, DirectEuropePmcClient subclass); SharedPreferences mock via setMockInitialValues + TestWidgetsFlutterBinding.
4. Report exact pass/fail counts and commands actually executed; flaky/env failures get root-caused, not hidden. Device claims require a connected device (adb devices).

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Test report: commands, counts, failures with stack traces/root causes, gaps/blockers.
