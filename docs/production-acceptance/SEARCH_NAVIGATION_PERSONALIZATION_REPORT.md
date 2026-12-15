# Search, Navigation, Onboarding Context & Personalized AI — Repair Report

**Date:** 2026-12-15 · **Tree:** HEAD `39075bc` (baseline `7b954cb` + 2 concurrent-session commits) + uncommitted changes below. **No commit/push/deploy made** (per §9). Concurrent untracked files (`.opencode/`, `docs/release/*`) untouched.

## 1. Root causes discovered

**Back → onboarding (critical):** three compounding causes.
1. `app_router.dart` `/today` guard trusted only `cachedProfile.onboardingCompleted` when a cached profile existed, ignoring the journey/storage completion signals (`hasCompletedOnboardingFlow`) that the null-cache branch honored. A stale/false cached flag (memory-cache only, populated by partial step saves) bounced completed users into `resolveFirstIncompleteStep`.
2. `ProfileSyncService._isOnboardingComplete` required `heightCm != null` and non-empty dietary preference — both legitimately skippable (explicit Skip affordances; 7b954cb removed preselected defaults). Staged-sync therefore never marked skippers complete in the DB, feeding cause 1 forever via workspace Back (`go('/today')` re-enters the guard).
3. Back handling had no keyboard-dismiss priority anywhere, and at the Today root Back was dead (`canPop:false` + fallthrough no-op) instead of exiting.

**Search:** submit via keyboard ignored `isLoading` (only the arrow button was guarded; notifier guard silently dropped duplicates); Profile fetch in `submitUniversalInquiry` had no timeout (loading could hang); no FocusNode/unfocus handling; suggestion chips were three hardcoded generic strings for every user.

**Context/consent:** client router+providers already gate personal context on `ai_personalization` consent (Phase 1 work), and Edge (d3d49f4) checks the `user_consents` row server-side fail-closed before merging DB context. Remaining gaps were prompt-level: no best-option reasoning rule, and app/product questions fell through to the generative model with no verified product source.

**Duplicate search bars:** audited — native `ResearchSearchBar` exists only on Today (home) ✓; workspace has the chat composer (distinct conversation input, kept) and sidebar conversation-history search (legitimate screen-specific filter, kept); web `screen_18` search is the home screen's own search on web ✓. No duplicate global search bars found to remove.

## 2. Files changed (uncommitted)

- `client/lib/routing/app_router.dart` — effective completion = cached flag **or** journey/storage signal.
- `client/lib/core/services/profile_sync_service.dart` — sync gate no longer requires height/dietary (skip-aware, matching `saveAndComplete` semantics).
- `client/lib/core/design_system/components/back_priority.dart` (new) — shared keyboard-dismiss helper.
- `client/lib/core/design_system/components/stitch_screen_host.dart` — keyboard-first back; exit app at root instead of dead back.
- `client/lib/features/chat/presentation/intelligence_workspace_screen.dart`, `.../profile/presentation/profile_screen.dart` — keyboard-first back.
- `client/lib/features/today/presentation/widgets/research_search_bar.dart` — FocusNode, unfocus on submit/outside-tap, loading guards on submit+chips, `suggestions` param.
- `client/lib/features/today/state/recommended_questions.dart` (new) — deterministic goal/context-based questions with daily rotation + generic fallback.
- `client/lib/features/today/presentation/today_screen.dart` — wires personalized suggestions from loaded profile.
- `client/lib/features/today/state/today_state.dart` — 10 s bound on profile fetch so loading always terminates.
- `client/lib/core/domain/ai_gateway/model_provider.dart` — best-option reasoning bullet in client system prompt.
- `client/lib/core/services/search/universal_intelligence_search_engine.dart` — deterministic product/own-profile FAQ intercept (before ambiguity; yields to deterministic calculators).
- `supabase/functions/research-synthesizer/json_extract.ts` — rule 9: best-option reasoning (Edge code change only; **not deployed** per §9 — deploy via normal Edge release when approved).
- `client/test/search_navigation_personalization_test.dart` (new, 13 tests), `client/test/today_screen_test.dart` (chip expectation updated to new fallback).

## 3. Navigation behavior — before/after
Before: Back on Today root = dead; keyboard stayed up (back consumed nowhere near text fields consistently); Workspace Back → `go('/today')` → guard could bounce to an onboarding step (stale cache / skip-gated sync).
After: **keyboard → drawer → pop/home → exit** priority at host (idx18 drawer, all host screens), workspace, and profile. `/today` guard honors any authoritative completion signal (DB flag, journey state, staged storage). Onboarding completion persists via existing mechanisms (remote profile `onboarding_completed` on save success + staged SharedPreferences + account cache) — no new storage introduced, no in-memory-only reliance added.

## 4. Search behavior — before/after
Before: keyboard-submit during loading silently dropped by notifier guard; chips always tappable; generic chips; keyboard remained after submit; profile-fetch hang could trap loading.
After: submit/chips inert while loading (spinner replaces arrow); keyboard unfocuses on submit and on outside tap; answer modal (bottom sheet, barrier-dismiss, back pops it) preserves `activeAnswer` in state; duplicate submissions prevented at widget + notifier; profile fetch bounded at 10 s; errors surface via existing SnackBar+Retry; Today scroll/state untouched by modal dismissal.

## 5. Onboarding context data flow (verified by trace)
Onboarding answers → `OnboardingJourneyState` (staged SharedPreferences, 48 h window) → `saveAndComplete` builds `UserProfileContext` (goals, difficulties+note, daily impacts, dietary, name/age/sex, height/weight, conditions, allergies, eating routine, activity, sleep, knowledge) → `ProfileRepository.saveUserProfile` (remote upsert authoritative; account-scoped cache) → chat/today load via `getCurrentUserProfile` → `AIModelRequest.userProfileContext` → anonymized map to Edge, where server-side fetch (profiles + confirmed memory + bitemporal facts, RLS as user) merges **only with granted `ai_personalization` consent** (fail-closed, d3d49f4). Gaps fixed here: sync gate no longer strands skippers as incomplete. Remaining known limit: `skipStep()` is never called by UI (skip affordances set field-level flags instead) — sync gate now tolerates that; field-level resolver still treats untouched required fields as incomplete for genuinely unfinished users, which is correct.

## 6. Personalized recommendations
`recommendedQuestionsForProfile` maps goals/conditions/difficulties keywords to question pools (muscle, sleep, weight/metabolic, gut, heart, energy), de-duplicates, rotates daily by date+user seed, falls back to a generic trio with no meaningful context. Chips submit through the normal search path. No consent change: questions derive from the same profile already powering Today's personalized plan; AI use of that profile remains consent-gated downstream.

## 7. Product knowledge implementation
Deterministic intercept in `UniversalIntelligenceSearchEngine` (no model call, no fabricated citations, conversational contract preserved): app overview/what-it-does, personalization how-it-works (consent), where health data lives, device connect (mobile Health Connect/Apple Health; web unavailable — matches `profile_screen._formatPhoneSensorSummary`), recommendations location, evidence evaluation (honest: indexed studies labelled as such, not proven trials), stored-data/export/delete pointers, goal-changing how-to. Own-profile questions answer **only** from the supplied stored profile (listed fields) or state nothing is stored — never invent values. Calculator-shaped queries explicitly yield to deterministic handlers (guard + narrowed own-data patterns).

## 8. Tests executed (actual results)
- `flutter analyze --no-pub`: **No issues**.
- New `search_navigation_personalization_test.dart`: **13/13** (router bounce regression ×2, recommendations ×5, FAQ ×4 incl. model-not-called + no-fabrication, search-bar loading guards ×2).
- Targeted suites (auth routes, verified intelligence runtime, Phase 1 benchmark/consent, search restoration, onboarding flows, profile cache, grounding, literature integrity): **all pass**.
- Full canonical suite (72 files, 3 live suites excluded): **814 passed, 1 failed**. The single failure (`today_screen_test` undo-toggle at line 328→326 at HEAD) **reproduces identically at pristine HEAD `39075bc` with all my Today changes stashed** — pre-existing regression from intervening commits, not caused by this task; reported, not chased.
- Physical device: **not verified** — phone disconnected at session start (`adb devices` empty at final check), and MIUI blocks shell tap injection (`INJECT_EVENTS`), so interactive back/search verification on hardware remains outstanding.

## 9. Remaining defects
- Pre-existing `today_screen_test` undo-toggle failure at HEAD (above).
- Edge prompt rule 9 + consent behavior are code-only until the next approved Edge deploy (no deploy performed per §9).
- `skipStep()` recording is dead code; sync-gate tolerance substitutes for it — wiring skip recording + resolver skip-awareness is a possible follow-up.
- Web `screen_18` HTML search/back behavior was audited by trace only (no browser run this session); hardware-back history traversal on Flutter web deserves a device/browser pass.
- Duplicate-trigger/deployment architecture unchanged (separate approval track).

## 10. Blocked items
Physical-device verification (no device connected; input injection blocked by MIUI when it was); live-model QA of FAQ/best-option answers (deterministic unit proof only; OpenRouter QA credits exhausted for persona runs, Groq/Gemini server keys exist in Edge env but no deployment triggered); Edge deploy (prohibited this task).
