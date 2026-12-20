# Nutrient Earth — Product Transformation Ledger

Baseline: `e9e97fe` (production). Status: **implemented locally, UNCOMMITTED, not pushed, not deployed.**
All changes below are in the working tree on top of `e9e97fe`, preserving concurrent WIP
(own-profile identity answers, DOB parsing, keyboard-first sheet back handling).

## Phase 1 — Architecture audit & simplified navigation — DONE (local)
- Audit findings: see final report (headers, sidebar stubs, undersized targets, unlabeled controls).
- Left-sidebar app navigation added (Today / Health / Botanical Library / Intelligence),
  full rows on expanded sidebar, icon rail when collapsed, drawer-safe (pop-then-go).
- Removed redundant right-side header actions: Today profile circle (HeaderBar), Workspace
  “Today Plan” + “Control Centre” pill. Profile stays in sidebar footer (single account area),
  greeting avatar is now display-only. Sidebar middle restructured to one scroll region
  (shrink-wrapped paginated lists) so short screens scroll instead of overflowing.
- HeaderBar: 48dp labeled menu button, static center brand (no hidden tap action).

## Phase 2 — Simplified onboarding + persistent Next Action — DONE (local)
- Onboarding classification: essential = goals, daily-impact answered/skipped, name/age,
  allergies explicitly answered (safety), activity context. Progressive (skippable now,
  completable later): dietary pattern, eating routine, sleep, evidence-depth preference.
  Explicit “Skip for now” added (native) to food choices / eating / sleep / knowledge;
  host persists `skipStep` markers; web empty-continue on those steps now also records skip.
- Completion gate (`ProfileSyncService`) and resume resolver aligned to essential-only set;
  dietary/eating/sleep/knowledge empties fall through to completion review (no loops).
- Progressive completion: `ProfileCompletionChecklist` in Profile + Health Record tab,
  deep-linking to existing onboarding steps with `returnTo`.
- Next Action: deterministic engine (`next_action_engine.dart`) deriving one action from
  real tasks/goals/sync freshness only (missed → due → upcoming → generate plan →
  stale sync → evidence). Urgency is rule-assigned; no LLM involvement, no medical alerts.
  Per-account hashed SharedPreferences store for dismiss/postpone/notify fingerprints.
  UI: `NextActionCard` on Today, `NextActionStrip` on Workspace/Health/Botanical.
  Primary actions reuse existing notifiers (toggle/generate/navigate/research).

## Phase 3 — Unified Health — DONE (local)
- New `/health` destination, two tabs:
  - Continuous Readings: only metrics present in synced state, with value/unit,
    today-vs-latest label, source, freshness, record count, last-sync time.
    No invented readings/trends; connect/manage reuses existing `HealthSyncCard`.
  - Personal Health Record: profile/goals/conditions (prefix-decoded)/lifestyle/
    measurements from the existing profile, each labeled user-provided (not clinically
    verified), plus the progressive-completion checklist.

## Phase 4 — Botanical Library — DONE (local)
- New `/botanical` destination: live Europe PMC search (existing
  `DirectEuropePmcClient`), retracted records filtered out, evidence class derived
  only from record publication types, detail sheet with abstract/PMID/DOI and an
  explicit “natural does not mean safe” safety note, launch-failure feedback.
- Traditional millets from the existing `TraditionalLivingIntelligenceService`,
  labeled as app traditional-living profiles (culinary/preparation use; not proof of
  safety/effectiveness), with “Find studies” deep-linking into live search.
- Saved entries per account (SHA-256-hashed key), Saved filter. No fabricated plants,
  compounds, doses, or interactions: absent fields are shown as absent.

## Phase 5 — Proactive intelligence & notifications — DONE (local), OS E2E pending device
- Deterministic Next Action derivation (above) + in-app dispatch via the existing
  `CentralCommunicationEngine` (quiet hours, frequency caps, channel/category
  preferences, idempotency), de-duped by persisted fingerprint.
- OS-level local notifications implemented with `flutter_local_notifications ^20.1.0`
  (maintained, verified publisher; requires Flutter ≥3.44 — project is 3.47.1;
  AGP 8.11.1 ≥ 8.6.0 minimum for v20; Gradle 8.14; compileSdk 36 ≥ 35):
  `NextActionNotificationScheduler` + `FlutterLocalNotificationGateway`
  (inexact scheduling — no exact-alarm permission declared), just-in-time permission
  request from the card gesture only, quiet-hours deferral (offset-aware math),
  stable fingerprint ids (replace-not-duplicate), cancellation on dismiss/postpone,
  deep link `/today` via launch payload + tap callback consumed by Today.
  Android: POST_NOTIFICATIONS + RECEIVE_BOOT_COMPLETED + VIBRATE, boot/action
  receivers, desugaring + WindowManager guard (known Flutter desugaring crash fix),
  keep.xml for the launcher icon. iOS: AppDelegate registrant callback +
  UNUserNotificationCenter delegate (foreground presentation via plugin defaults).
  Provider passes health context only with `health_read` consent and reloads on
  account switch. Medical alerts remain outside this logic (engine has no such rule).
- Verified: unit/widget tests with a fake gateway (quiet-hours math, dedup ids,
  cancel, permission gating, urgency gating). NOT yet verified on a real device:
  actual OS delivery, permission prompt, scheduled fire — requires emulator/device
  pass with the new APK (built; install pending a calm emulator window).

## Phase 6 — QA — IN PROGRESS
- Passed locally: analyze clean (pre-transformation tree), deterministic suite 812/812
  (pre-transformation), resolver suite incl. new steps, Today/hamburger/reordered/
  web-live suites after navigation changes, new Next Action + checklist/botanical tests.
- Pending at ledger time: `global_sheet_back_navigation_test` isolated re-runs,
  full deterministic re-run, builds. Emulator: final APK installed/launched clean
  pre-restart (semantics verified); emulator died with host restarts and Pixel_10
  re-boot crashed in swiftshader — device re-verification pending. Physical Redmi
  still disconnected. Browsers: Chrome (prod + local final welcome), Edge (splash),
  Chrome Android (prod splash) verified in prior turns; Firefox not installed,
  Safari unavailable on Windows host.

## Migrations / schema
- None. No new tables/columns/providers. `date_of_birth` is parsed when present in
  JSON but the profiles schema still stores age (WIP already in tree).
- New local-only storage: SharedPreferences keys `ne_next_action_v1_<sha256(userId)>`,
  `ne_botanical_saved_v1_<sha256(userId)>` — hashed, per-account, no PHI beyond the
  user’s own saved botanical references on their device.

## Avatar Studio (added post-ledger)
- New separate feature `features/avatar_studio/` + Edge Function
  `supabase/functions/avatar-studio/index.ts` (typechecks clean): strict CORS,
  verified JWT (401 unauthenticated), per-IP/per-user rate limits, bounded body,
  `ai_personalization` consent gate (fail closed), prompt bounds, server-side-only
  `GEMINI_API_KEY`, output stored under the caller's Storage folder, linked to the
  profile via the existing guarded `update_my_avatar_profile` RPC. No key ever
  reaches the client. Route `/avatar-studio`, entry from Profile identity card.
- Client service maps server codes to honest guidance (incl. the
  NOT_CONFIGURED 503 path until the owner sets the Edge secret + deploys +
  creates the `avatars` bucket). Widget tests cover empty-prompt, consent-failure,
  success, and idea-chip flows with a fake service. Real generation is **BLOCKED**
  (not deployed; secret/bucket are owner-side) — not claimed as working.

## Acceptance verification (this session, exact tree)
- Scoped analyze (47 touched Dart files): **clean**. Full-tree analyze retains
  77 pre-existing baseline errors in ignored `scratch/` + stale blockchain test.
- Full deterministic suite: **878/878 passed** (86 files; `live_15` excluded as
  environmentally variable; `phase1_interaction_reliability_test` 15/15 confirms
  the earlier UX-audit P0s were in fact fixed at `e9e97fe` — the transformation
  report's P0 list was written against `7b954cb` and is superseded).
- Release APK built from final tree: 75,403,157 B,
  SHA-256 `5d41882bdfa226ac117e3777f537dff0138bf0870949b872d7c795d3e34a1181`.
  Previous transformation APK (`efe974f5…`) was emulator-installed/launched clean.

## Known residuals (honest)
- Web (HTML) onboarding still lacks inline validation (host no longer fabricates;
  empty submits leave essential fields unset and are caught by sync/resume logic).
- Step-3 daily-impact native item sourcing (Step-1 concerns vs Step-2 difficulties)
  unchanged — needs a dedicated fix slice.
- Remaining UX-audit items not in `e9e97fe` and not in this slice: web parity above,
  terminology unification, routeless-path handling, compact-sidebar tab selection.
- OS notification *delivery* and Avatar generation *end-to-end* are implemented
  and unit/widget-tested but not device/server-verified (see Phase 5 + Avatar).
- Everything above is uncommitted working-tree state on `e9e97fe`; nothing pushed/deployed.
