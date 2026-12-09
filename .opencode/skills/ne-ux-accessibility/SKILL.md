---
name: ne-ux-accessibility
description: "UX quality, interaction consistency, accessibility (WCAG 2.2) and responsive behavior for Nutrient Earth screens. Use for UI changes, design reviews, onboarding, or accessibility fixes."
---

# Ne Ux Accessibility

## When to use
UX quality, interaction consistency, accessibility (WCAG 2.2) and responsive behavior for Nutrient Earth screens. Use for UI changes, design reviews, onboarding, or accessibility fixes.

## Load first
Load first: `client/lib/core/design_system/{theme,tokens}`, `stitch_screen_host.dart` (web/native parity), existing native screens.

## Procedure
1. Preserve the 18-screen design system and visual language; fix defects with the smallest Material/spacing/typography change — no redesigns without authorization.
2. Check semantics/labels, focus order, keyboard traversal, touch targets, color contrast, text scaling, and overflow at constrained sizes (incl. bottom sheets/modals).
3. Keep web (iframe Stitch) and native implementations behaviorally identical; update both surfaces or neither.
4. Verify with widget tests at small viewports + overflow assertions; screenshot/device checks when available.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
UX/a11y findings or fixes with viewport/semantics evidence.
