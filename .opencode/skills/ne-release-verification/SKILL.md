---
name: ne-release-verification
description: "Release verification for Nutrient Earth: build validation (web/Android), environment repair, deployment verification, rollback readiness. Use for pre-release gates or build failures."
---

# Ne Release Verification

## When to use
Release verification for Nutrient Earth: build validation (web/Android), environment repair, deployment verification, rollback readiness. Use for pre-release gates or build failures.

## Load first
Load first: `scripts/build.js`, `vercel.json`, `.github/workflows/deploy.yml`, `client/android/{settings.gradle.kts,gradle.properties,gradle/wrapper/}`.

## Procedure
1. This machine: run flutter via `flutter.bat` with WindowsApps removed from PATH (Store pwsh alias is Access-Denied to cmd children); SDK 3.47.1/Dart 3.13.1 is healthy — do not reinstall or change versions to chase alias failures.
2. Align Android pins only to Flutter minimums when required (Gradle ≥8.14, AGP ≥8.11.1, Kotlin ≥2.2.20); keep `android.newDsl=false` on AGP 8.x.
3. Gate order: analyze → targeted tests → full non-live tests → web build → Android release build. Record artifact sizes/dates as evidence.
4. No deploy/push/commit without explicit authorization. Verify production only via authorized channels; local build success ≠ deployed.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Gate checklist with command outputs, artifact paths/sizes, and explicit go/no-go.
