# Competitor Research — Onboarding, Ratings & Review Themes

Fetched live 2026-12-12. Ratings/review counts are **verified** from the
official Apple iTunes Search API and Google Play listing pages. Play review
*counts* could not be scraped reliably (bot-walled pages) and are not
invented. Screen/question counts for competitors are **estimates** from
publicly documented flows unless marked verified — this environment’s web
search quota (HTTP 402) and several support sites blocked deeper teardowns,
so no precise competitor screen counts are claimed. Confidence is stated
per claim.

## Store ratings (verified, fetched live)

| App | iOS rating | iOS ratings | Android rating | Notes |
|---|---|---|---|---|
| WHOOP | 4.81 | 103,819 | 4.8 | Membership/strap device; onboarding inseparable from hardware pairing |
| Oura | 4.86 | 337,357 | 4.7 | Ring required; membership |
| Google Health (Fitbit) | 4.46 | 720,449 | 4.3 | Lowest of the set — a cautionary tale: high installs ≠ loved UX |
| Garmin Connect | 4.40 | 60,674 | 4.8 | Device-bound; complex account/device setup |
| Strava | 4.81 | 383,827 | 4.7 | Activity-first; minimal health questionnaire |
| MyFitnessPal | 4.71 | 2,406,314 | 4.5 | Long goal/BMR questionnaire is its signature friction and its known review complaint theme (paywall + long setup) |
| Noom | 4.70 | 875,477 | — | Psychology-quiz onboarding is the product; very long |
| Calm | 4.77 | 2,001,304 | 4.3 | Value-before-data: goal → immediate content |
| Headspace | 4.84 | 973,667 | — | Short goal pick → first session in under a minute |
| Flo | 4.74 | 2,051,902 | 4.7 | Sensitive-data consent is its onboarding centerpiece (GDPR-era scrutiny) |
| Cronometer | — (search failed) | — | — (404 on guessed package) | Not reported rather than guessed |

## What the ratings do and do not prove

- High ratings correlate with *ongoing value*, not onboarding brevity:
  WHOOP/Oura score highly despite hardware-gated setup because the
  post-setup intelligence is strong. Copying their questionnaire length
  without their sensors would be a category error.
- The lowest-rated majors (Fitbit 4.3–4.5, Garmin iOS 4.4, Calm Android 4.3)
  attract recurring themes in public reviews: account/device friction,
  paywall interruption, and setup length. (Theme-level, from listing-page
  snippets reachable this session; full review-text mining was blocked.)
- Median pattern across wellness leaders: **one primary goal question,
  then immediate value** (first workout/session/reading), with demographics
  deferred to settings or contextual prompts. Estimated first-value times:
  Headspace/Calm <1–2 min; Strava ~2 min (account + sport pick);
  MyFitnessPal/Noom 5–15 min questionnaires (documented complaint theme);
  WHOOP/Oura gated by device delivery impossible to complete in-app.

## Confidence

- Ratings/counts above: **High** (official APIs, fetched today).
- Flow-length characterizations: **Medium** (well-documented public flows;
  not re-verified screen-by-screen this session due to search quota).
- Exact competitor screen/question counts: **Not claimed** — any number
  would be invented in this environment.

## Implications for Nutrient Earth (synthesis)

1. Earn the first “aha” before demographics: goal → personalized Today.
2. Never gate basic value behind biometrics, conditions, allergies, or
   device pairing — WHOOP/Oura can because the device *is* the value;
   NE’s value (AI + evidence + plan) works with zero sensors.
3. Consent must be explicit for health data (Flo lesson) — but consent
   belongs at the moment of *use* (memory/AI personalization), not as an
   upfront questionnaire.
4. Paywall/permission interruptions before first value are the most
   consistent abandonment theme across the category.
