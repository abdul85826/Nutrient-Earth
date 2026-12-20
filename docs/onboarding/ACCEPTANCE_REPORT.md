# Onboarding Redesign — Acceptance Report (2026-12-20)

## Decision
2-screen initial onboarding (goal → optional safety context) + progressive
personalization. Returning users with any saved profile enter `/today`;
optional fields never gate entry. Full rationale:
`ONBOARDING_DESIGN.md`; competitor evidence: `COMPETITOR_RESEARCH.md`.

## Implemented (uncommitted — no push/deploy without approval)

- `core/services/auth_destination_resolver.dart` — entry gate removed:
  null profile → goals; ANY saved profile → `/today`.
  `resolveFirstIncompleteStep` retained for opt-in profile completion.
- `features/onboarding/domain/canonical_onboarding_step.dart` — new
  `safetyContext` step (stage 19, “STEP 2 OF 2”, progress 1.0).
- `core/design_system/components/stitch_native_onboarding_screens.dart` —
  new `_SafetyContextStep` (pathology concerns, allergies + custom,
  dietary pattern; Skip emits same message), Screen 04 Skip-for-now
  (seeds General Health & Wellness) + goal-selected analytics.
- `core/design_system/components/stitch_screen_host.dart` —
  `SAVE_GOALS` default route → `/onboarding/safety`; new
  `SAVE_SAFETY_CONTEXT` handler applying existing setters then reusing
  `COMPLETE_ONBOARDING`; back-nav includes 19; analytics completion event.
- `routing/app_router.dart` — `/onboarding/safety` → Screen 19 host.
- `core/design_system/components/stitch_view_web.dart` — stage 19 renders
  natively on web (no Stitch artboard; same pattern as Today).
- `core/services/onboarding_analytics.dart` (new) — privacy-conscious
  funnel events (counts/step ids only, no health answers).
- `features/today/presentation/today_screen.dart` — `first_home_viewed`
  (imports + initState hook only; pre-existing in-flight Today/next-action
  work in this file was preserved untouched).
- Tests: `test/two_screen_onboarding_test.dart` (8 tests).

## Verification (executed)

- `flutter analyze --no-pub`: **No issues found**
- New journey suite: **8/8 pass** (routing ×4, safety primary/skip/allergy
  exclusivity, goal skip default)
- Targeted onboarding/auth suites: **77/77 pass**
- Full non-live suite (84 files): **857/857 pass**
- Web release build: **success**; bundle contains safety-step markers and
  the SAVE_SAFETY_CONTEXT contract.

## Acceptance criteria mapping

| # | Criterion | Status |
|---|---|---|
| 1 | Competitor research with credible sources | DONE (`COMPETITOR_RESEARCH.md`, live-fetched ratings; counts labelled) |
| 2 | Screen vs question counts distinguished | DONE (verified ratings; competitor counts explicitly not claimed) |
| 3 | Optimal length justified | DONE (scored alternatives → 2 screens) |
| 4 | Every retained question documented | DONE (design doc §4 table) |
| 5 | Unnecessary questions removed from initial flow | DONE (11 steps → progressive) |
| 6 | Existing data preserved | DONE (no schema/data changes; hydrate/overwrite guards intact) |
| 7 | New users enter without irrelevant fields | DONE (goal + optional safety only) |
| 8 | Returning users not re-onboarded | DONE (resolver change + tests) |
| 9 | Skips don't break auth/navigation | DONE (skip tests; minimal profile saves) |
| 10 | Personalization with incomplete profiles | DONE (existing tolerant savers + NextAction) |
| 11 | Consent/authorization intact | DONE (no consent/RLS changes) |
| 12 | Automated journey tests | DONE (8 new + suites rerun) |
| 13 | Analyze + regression pass | DONE (above) |
| 14 | Limitations documented | DONE (below) |

## Limitations & honest gaps

- Screen 04 header still reads from the canonical 14-step enum
  (“STEP 1 OF 14”) on the native scaffold — the safety step correctly says
  “STEP 2 OF 2”. Renumbering Screen 04 for the initial flow is a follow-up
  (kept minimal to avoid churning unrelated in-flight onboarding tests).
- Web Screen 04 (Stitch HTML) still routes Continue → difficulties in the
  HTML layer; the native/web-parity follow-up is to point the HTML
  Continue at `/onboarding/safety` and add its Skip. Native + widget
  tests cover the Dart path; HTML parity is **not** claimed complete.
- Analytics sink is a structured debug log (no backend wired); retention
  metrics need backend aggregation (out of scope, noted in design doc).
- No commit/push/deploy performed (per instructions). Version bump for a
  release containing this change should accompany the eventual commit.
- Pre-existing unrelated WIP in the tree (avatar studio, botanical,
  health, next-action, benchmark doc) was preserved untouched.
