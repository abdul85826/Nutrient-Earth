---
name: ne-dependency-audit
description: "Dependency health for Nutrient Earth: vulnerabilities, licensing, compatibility, update strategy for pub/gradle/npm deps. Use before upgrades or when builds break on version gates."
---

# Ne Dependency Audit

## When to use
Dependency health for Nutrient Earth: vulnerabilities, licensing, compatibility, update strategy for pub/gradle/npm deps. Use before upgrades or when builds break on version gates.

## Load first
Load first: `client/pubspec.yaml`+lock, `client/android/settings.gradle.kts`, root `package.json`, `supabase/functions/` (Deno — no package.json), Flutter minimums from build errors.

## Procedure
1. Prefer minimum-version alignment over latest-chasing: upgrade only what the toolchain requires (e.g. Gradle/AGP/Kotlin minimums), one layer at a time with a rebuild between steps.
2. Check license compatibility (MIT/Apache-2.0/BSD preferred), maintenance activity, and known advisories before adding anything; no new deps for what platform/existing deps already do.
3. After any bump: analyze + targeted tests + relevant build (web/apk) before/without touching lockfiles unnecessarily (--no-pub runs keep lock stable).
4. Record pin, rationale (error text), and rollback (previous pin) in the change report.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Dependency audit table: package, current→proposed, license, reason, verification evidence.
