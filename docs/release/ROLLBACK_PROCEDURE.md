# Rollback Procedure — Nutrient Earth

Two independent distribution systems (Vercel web, Android APK). There is no
atomic cross-platform rollback; roll back each side independently and record
the divergence window in `UNIFIED_RELEASE_REPORT.md`.

## Web (Vercel)

Known-good anchor: the last READY production deployment serving
`https://www.nutrientearth.win` (verify via `/version.json`).

1. Vercel dashboard → Project `nutrient-earth` → Deployments.
2. Identify the last READY deployment with the expected version.
3. Deployments → ⋯ → **Promote to Production** (instant alias switch; no rebuild).
   - API equivalent (requires VERCEL_TOKEN with project admin):
     `POST https://api.vercel.com/v9/projects/<PROJECT_ID>/promote`
     with `{"deploymentId": "<dpl_...>", "target": "production"}`.
4. Verify: `GET /version.json` reports the rolled-back version and
   `main.dart.js` markers match that release.
5. Record: previous deployment ID, restored deployment ID, timestamp, operator.

Notes:
- The GitHub Actions `vercel deploy --prebuilt --prod` path and the Vercel
  Git auto-deploy path must not both be allowed to promote. Until the Git
  integration is disabled in project settings (Phase 1), a push can race
  two deployments onto the alias — check which deployment the alias points
  to after any incident (`GET /version.json` is ground truth).

## Android (APK)

Known-good anchor: last published GitHub Release APK (e.g. `v1.0.1` asset,
SHA-256 recorded in that release) / installed version on device.

1. Users/tests: install the known-good APK in-place:
   `adb install -r NutrientEarth-<prev>.apk` (same signing certificate —
   never uninstall, never clear data).
2. GitHub: mark the bad release as pre-release or add a superseded notice;
   do not delete the asset (audit trail + checksum history).
3. Publish a fix-forward version (versionCode must increase monotonically;
   never reuse a versionCode).

## Data / backend

- No migrations were shipped with 1.0.1/1.0.2; the 33 applied migrations are
  additive. No rollback migration exists or is needed for these releases.
- Edge function `research-synthesizer`: redeploy the previous source revision
  with `supabase functions deploy research-synthesizer` from that commit.
  Verify with an unauthenticated probe (expect fail-closed 401).

## Verification after rollback

- Web: `/version.json` + bundle markers + one authenticated smoke journey.
- Android: package manager version, launch, sign-in screen renders, logcat
  free of fatal crashes.
- Record both sides in the unified report; divergence is acceptable only
  when explicitly documented.
