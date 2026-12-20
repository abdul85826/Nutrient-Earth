# Nutrient Earth Onboarding — Problem Analysis, Screen Decision & UX Design

Companion to `COMPETITOR_RESEARCH.md`. Grounded in a code audit of the
canonical app (2026-12-12); no analytics exist today (telemetry service is
weather/AQI only), so abandonment causes below are ranked by code-evident
friction + category research, and marked for validation once events ship.

## 1. Current-state audit (verified in code)

- **14-step wizard** (Screens 04–17, `CanonicalOnboardingStep`): goals →
  difficulties → daily impact → food choices → phase-1 review → personal
  details → body measurements → health concerns → food restrictions →
  eating routine → daily activity → sleep → knowledge level → completion.
- **Hard gating today:** `AuthDestinationResolver.resolveFirstIncompleteStep`
  sends ANY authenticated user with an incomplete-looking profile back into
  the wizard — empty difficulties, empty daily impacts, missing display
  name, missing height+weight, empty concerns, empty allergies, or empty
  activity each bounce the user to that step instead of `/today`.
  `saveAndComplete` itself tolerates empties (null weight when skipped,
  empty lists) and sets `onboardingCompleted=true` — the *resolver*, not
  the saver, is the gate. A user who skips steps (Skip affordances exist:
  `skippedStepIndices`, weight-skip, daily-impact skip) can still be
  bounced back on next login. That is the single largest structural defect.
- **No analytics:** no onboarding events exist; completion/abandonment
  cannot currently be measured.
- **Strengths to keep:** staged persistence (`ne_staged_onboarding_v1`),
  profile-overwrite protection, custom-dietary resolution, Screen 04 search
  + related-domain suggestion, difficulties_note (no forced condition
  disclosure), weight-skip path.
- **In-flight work already aligned with this redesign** (uncommitted,
  preserved): NextAction engine/card/notifications, Botanical destination,
  Health/Continuous-Health destination, avatar studio.

## 2. Prioritized problems (evidence-ranked)

| # | Problem | Evidence | Severity |
|---|---|---|---|
| P1 | 14 mandatory-feeling steps before first value | Code audit; category research (long questionnaires = top abandonment theme) | Critical |
| P2 | Resolver bounces users back into wizard for *optional* empties (name/weight/concerns/allergies/activity) | `resolveFirstIncompleteStep` | Critical |
| P3 | Sensitive data (conditions, allergies, weight) asked upfront without per-feature justification visible | Steps 10–12 | High |
| P4 | Duplicated constructs: concerns vs goals vs difficulties overlap semantically | Steps 04/05/11 + `knownConditionsList` string-building | Medium |
| P5 | No measurement: cannot know completion/abandonment | Telemetry audit | High (instrument first) |
| P6 | Review screen (08) mid-flow adds a step with no new information | Canonical step 5 | Medium |

## 3. Screen-count decision

Alternatives scored (5=best) on cognitive load, time-to-value, goal
identification, personalization quality, activation, accessibility,
privacy, complexity:

| Option | Load | Speed | Goal ID | Pers. | Activation | A11y | Privacy | Complexity | Total |
|---|---|---|---|---|---|---|---|---|---|
| 1-screen (goal only) | 5 | 5 | 4 | 2 | 5 | 5 | 5 | 5 | 36 |
| 2-screen (goal + safety context) | 5 | 5 | 5 | 4 | 5 | 5 | 4 | 4 | 37 |
| 3-screen (+ optional profile) | 4 | 4 | 5 | 5 | 4 | 4 | 4 | 3 | 33 |
| 4-screen | 3 | 3 | 5 | 5 | 3 | 3 | 3 | 3 | 28 |
| Progressive, no fixed flow | 4 | 5 | 3 | 5 | 5 | 3 | 5 | 2 | 32 |
| Current 14-step | 1 | 1 | 5 | 5 | 1 | 2 | 1 | 2 | 18 |

**Decision: 2-screen initial onboarding + progressive personalization.**
Screen 1 captures the one thing that changes everything (primary goal,
multi-select with search — existing Screen 04). Screen 2 is a single
optional safety-context sheet (conditions/allergies/dietary pattern —
existing Screens 07/11/12 content merged, all skippable, “None of these”
resolves allergies explicitly). Everything else moves to contextual,
just-in-time requests. Returning users with *any* saved profile state go
straight to `/today`; the wizard becomes opt-in completion from Profile,
never a gate.

This satisfies the removal rule: deleting name/age/sex/height/weight/
activity/sleep/knowledge/eating-routine from initial flow does not change
the first Today experience (NextAction + goal-tailored tasks + articles
already derive from goals); each is requested later only at the moment a
calculation or feature needs it (BMI/BMR → measurements sheet; recipe
safety → allergies; training plans → activity/experience).

## 4. Exact retained questions (initial onboarding)

| Question (exact wording) | Required? | Destination | Feature affected | Safety | Timing | Why it cannot be removed |
|---|---|---|---|---|---|---|
| “What brings you here today?” (multi-select goals/focus areas + search + custom) | Required — at least one (or custom text) | `primaryGoals` (+concern ids) | Daily plan seeding, articles, NextAction, AI context | Diabetes-type follow-up only if diabetes selected (existing conditional) | Screen 1 | Without a goal there is no personalization; it is the product’s north-star input |
| “Anything we should be careful with?” — conditions (multi-select), allergies/intolerances (multi-select + custom), dietary pattern (None/Vegetarian/Vegan/Eggetarian/Pescatarian/Other+custom) | Optional — Skip or “None of these” | `knownConditions`, `allergies`, `dietaryPreference` | Recipe/meal safety filtering, AI guardrails, food intelligence | Yes — allergy/condition safety for recommendations | Screen 2 (skippable) | Removing it would make food/AI recommendations unsafe for allergic users; but it must never block entry |

Everything else (difficulties, daily impacts, name, age, sex, height,
weight, eating routine, activity, sleep, knowledge level) moves to
progressive personalization — see §6. Existing stored answers are never
asked twice (`hydrateFromProfile` already prevents re-asking).

## 5. Screen-by-screen design

**Entry (unchanged):** Splash (01) → Welcome (02) → Auth (03) as today.
Post-auth routing rule (new): profile exists (completed OR any saved
progress) → `/today`; no profile → Screen 1 below.

**Screen 1 — Goal (reuse Screen 04 UI/state):** search field, quick tags,
domain cards with related-domain suggestions, custom goal text, diabetes
conditional follow-up. Primary: Continue (disabled until ≥1 selection —
existing behavior). Secondary: “Skip for now” → creates minimal profile
(goal = General Health & Wellness) → `/today`. Progress shown as
“Step 1 of 2” (honest — no fake 14-step bar).

**Screen 2 — Safety context (merge of 07+11+12, all skippable):**
three stacked, collapsible groups (Conditions / Allergies & intolerances /
Dietary pattern) reusing existing controls and state setters; explicit
“None of these” sets the existing `Allergy: None reported` sentinel so the
resolver never re-asks. Primary: “Show my plan”. Secondary: Skip (same
destination). Microcopy: “Optional — helps us keep food and supplement
suggestions safe. You can add this anytime in your profile.”

**Arrival — first Today:** NextAction card (single clear next step),
goal-seeded tasks, Daily Articles (goal-matched), chat entry. Optional
profile completion surfaces contextually via NextAction `completeProfile`
kind (already implemented in-flight) — never as a gate.

**Removed from initial flow (still available later):** difficulties (05),
daily impact (06), phase-1 review (08), personal details (09), body
measurements (10), eating routine (13), daily activity (14), sleep
patterns (15), knowledge level (16). Their routes/state remain intact;
Profile editors already cover name/age/measurements/diet.

## 6. Progressive personalization strategy

| Field | Ask when | Rationale shown to user |
|---|---|---|
| Age, sex, height, weight | BMI/BMR/energy calculation, goal-match explanation | “Needed for your energy estimate” |
| Difficulties + daily impacts | Diary/check-in features, coaching plans | “Helps us spot patterns” |
| Eating routine, activity level, sleep | Meal/activity/sleep recommendations & wearable insights | “Times your plan to your day” |
| Knowledge depth | AI answer style (technical vs plain) | “Match explanation depth” |
| Botanical interests | Botanical destination onboarding card | “Personalize botanical picks” |
| Devices (Health Connect/HealthKit) | Continuous Health screen | “Connect to see your readings” |
| Notifications | After first NextAction exists | “Remind you about your next step” |

Consent rule: profile fields already stored are reused silently; health
memory/AI personalization still requires the existing consent ledger —
unchanged.

## 7. First-session experience (answers)

1. *Why today?* — NextAction card states one concrete next step derived
   from the chosen goal; daily plan tasks are seeded immediately.
2. *What can NE do?* — Today shows plan + articles + chat entry; drawer
   exposes Continuous Health, Botanical Library, AI workspace.
3. *Why return tomorrow?* — streak, NextAction progression, fresh daily
   articles (24h refresh), scheduled reminders (only after opt-in).

No fake readings: health destination shows real sync state/empty states.

## 8. Measurement (privacy-conscious)

Add `OnboardingAnalytics` (local structured log → existing telemetry sink
when one is wired; **no health answers in events**):
`onboarding_started`, `onboarding_goal_selected` (count only),
`onboarding_step_viewed` (step id), `onboarding_skipped` (screen),
`onboarding_completed`, `first_home_viewed`, `first_ai_interaction`,
`first_recommendation_viewed`, `first_action_completed`,
`notification_permission_requested/accepted`.
Metrics: completion rate, median time, per-step abandonment, time-to-first
action, D1/D7/D30 retention (requires backend aggregation — out of scope
for client-only change), optional-profile completion. No A/B test until
event volume justifies it.

## 9. Implementation & test plan (minimal, reuse-first)

1. `AuthDestinationResolver`: returning-user rule — any non-null profile
   (even incomplete) → `/today`, EXCEPT a profile that exists but has
   *never been presented completion* and has staged in-flight wizard
   progress? Decision: **any saved profile → /today**; wizard remains
   reachable via Profile (“Complete your profile”) and NextAction.
   `resolveFirstIncompleteStep` retained for the opt-in resume path only.
2. New-user path: no profile → Screen 04 (goal) → completion screen NEW
   short safety sheet (built from existing step widgets/state setters,
   route `/onboarding/safety`) → `/today` with a minimal profile saved via
   existing `saveAndComplete` (onboardingCompleted=true; empty optional
   fields already tolerated).
   - Skip on Screen 04: seed goal `General Health & Wellness`.
   - Skip on safety sheet: save with existing answers only.
3. Analytics events at the four funnel points (no PHI).
4. Tests: resolver (returning incomplete → /today; null → goals; skip
   paths), journey state (minimal save), widget (skip affordances,
   2-step header), existing onboarding suites updated where they asserted
   step-gating.

## 10. Risks & decisions needed

- R1: Existing tests assert step-gating (`onboarding_reordered_flow…`,
  resolver tests) — they must be updated deliberately, not weakened.
- R2: Web/native parity: Screen 04 HTML already supports goal toggling;
  safety sheet needs a web counterpart OR reuse native-only step with the
  host’s native fallback (existing pattern for Today). Decision: native
  widget + host routing works on web via the stub path used by Today.
- R3: Users mid-wizard with staged progress: staged state is preserved;
  next sign-in routes to `/today` with NextAction prompting completion —
  acceptable, documented.
- Open decision for product owner: keep “Continue disabled until a goal is
  chosen” vs allow empty-goal entry. Recommendation above keeps the
  requirement (it is the personalization contract) with a one-tap Skip
  that seeds a sensible default goal.
