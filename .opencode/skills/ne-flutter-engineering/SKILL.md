---
name: ne-flutter-engineering
description: "Flutter/Dart engineering for Nutrient Earth: architecture, widget composition, Riverpod state, go_router navigation, lifecycle, responsive/accessible UI. Use for any client/lib feature, screen, widget, or state change."
---

# Ne Flutter Engineering

## When to use
Flutter/Dart engineering for Nutrient Earth: architecture, widget composition, Riverpod state, go_router navigation, lifecycle, responsive/accessible UI. Use for any client/lib feature, screen, widget, or state change.

## Load first
Load first: `client/lib/main.dart`, `client/lib/routing/app_router.dart`, `client/lib/core/design_system/`, the feature folder being changed, `client/pubspec.yaml`.

## Procedure
1. Follow existing layers: pure domain in `core/domain`, services in `core/services`, presentation+state in `features/<f>/presentation|state`. No business logic in widgets beyond presentation state.
2. Preserve the 18-screen design system (Stitch web iframe + native recreations in `stitch_view_*`); change both surfaces when a screen behavior changes.
3. State via Riverpod providers/notifiers; keep notifier lifecycle and conversation/user scoping explicit (see ne-ai-orchestration for topic isolation).
4. Responsive/accessible by default: test constrained sizes, overflow, keyboard/focus, semantics. Run `flutter analyze` and targeted widget tests.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Working Dart change + analyze/test evidence; note web/native parity impact.
