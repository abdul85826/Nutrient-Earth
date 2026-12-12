# Unified Release Baseline — Nutrient Earth

Recorded 2026-12-12 from live inspection (git, GitHub API, production probes, ADB). No changes made during Phase 0.

## Verified facts

### Source
- Branch `main`, HEAD = origin/main = `3e9ea39da63410259a3428bd844cc63559e99b51` (“fix(auth): repair Google sign-in session reconciliation”).
- Working tree: 1 modified unrelated doc (`docs/production-acceptance/benchmark_phase1/BENCHMARK_PHASE1.md`), 1 untracked harness config (`.opencode/opencode.jsonc`). Nothing else pending.
- Version in canonical `client/pubspec.yaml`: **1.0.1+3**. (Root `pubspec.yaml` is gitignored; canonical app is `client/`.)

### Production web (currently serving)
- `https://www.nutrientearth.win` → HTTP 200.
- `version.json` → version **1.0.0**, build **2** → serving the `d0723d4`-era release (markers: topic-authority + daily-articles present; auth-repair marker “Confirming your sign-in” absent).
- Last *successful* production pipeline: run 48289661697 (`d0723d4`, 2026-12-09) and run 48339237931 (`d3d49f4`, 2026-12-09) — Actions prebuilt path succeeded for those SHAs.

### Deployments of 3e9ea39 (all failed)
Every push produces **two** Vercel deployments (duplicate triggers):
1. GitHub Actions prebuilt (`vercel deploy --prebuilt --prod`): run 48699522180 (push) **failure**; run 48701977181 (workflow_dispatch retry) **failure**. Deployment IDs: `BPiBS9kcf1pKRTUuGoJFFJJ53Tsz`, `DBoV2yxwum3yRAXiY8XR5mX3oEpz`. Failure signature: upload OK → “Building…” ~5 min → exit 1, no error text in step log. Reported by user as `BUILD_FAILED / Resource provisioning failed` at 02:37 / 02:39 / 02:58 UTC.
2. Vercel GitHub auto-deploy (`dynamic` run 48699521353): commit-status `Vercel` = **failure**, deployment `zkcmCxcWKXAztuVQRHtCjEFAMCPM` (created 2026-12-11T02:37:02Z). Its “prebuild success” check is only the prebuild phase — the deployment itself failed. Production alias never pointed at it (production still serves 1.0.0+2).

### Android
- Installed on Redmi 2312DRAABG was `1.0.0+2` (signature `4e194a9c`); device currently **not attached** (`adb devices` empty after daemon restart).
- Verified 1.0.1+3 APK (built locally from this tree) is published: GitHub Release `v1.0.1`, asset 72,785,117 bytes, SHA-256 `b7373c6e20fc6bffb7cb4d76295f5c530f48b22d0b097ca02b3af95a9a34d620`. USB install was blocked by `INSTALL_FAILED_USER_RESTRICTED`.

### Supabase
- Project `cccwussgyxsfggjownem`: all 33 migrations applied remotely, none pending (verified earlier via CLI). Edge `research-synthesizer` deployed; unauthenticated probe → 401 fail-closed.

## Hypotheses (unproven)

- H1: Vercel-side provisioning/resource failure specific to the 2026-12-11 window (all three 3e9ea39 attempts failed; earlier SHAs succeeded same day). Needs Vercel build-log evidence to confirm — dashboard log is the authoritative source and is not readable without Vercel auth.
- H2: Something in 3e9ea39’s diff (701 insertions, mostly Dart/test) affects Vercel’s *Git-side* build — but the Actions prebuilt path compiles Flutter in CI (succeeded) and uploads a finished bundle, so a code-driven Vercel build failure is unlikely to explain the prebuilt failures. H1 remains primary.
- H3: Duplicate triggers (Actions + Git auto) double-deploy every push; whichever finishes last wins the alias if both succeed — a correctness hazard for release identity, independent of H1.

## Failures recorded

| Deployment | Path | Result | Evidence |
|---|---|---|---|
| BPiBS9kcf1pKRTUuGoJFFJJ53Tsz | Actions prebuilt (push) | BUILD_FAILED (~02:39Z) | Run 48699522180 step 15 |
| zkcmCxcWKXAztuVQRHtCjEFAMCPM | Vercel Git auto | failure (02:37Z) | Commit status on 3e9ea39 |
| DBoV2yxwum3yRAXiY8XR5mX3oEpz | Actions prebuilt (dispatch) | BUILD_FAILED (~03:03Z) | Run 48701977181 step 15 |

## Unresolved blockers

- B1 (external): Vercel build-log root cause — needs dashboard access or support ticket (deployment IDs above are the escalation artifacts).
- B2 (device): Redmi not attached; USB install blocked last session by device policy.
- B3 (manual): live Google tap-through still requires the device owner’s hand.

## Phase plan

- Phase 1: single authoritative deploy path (keep Actions prebuilt; disable Vercel Git auto production deploys via project settings — requires Vercel dashboard or API token with project admin; documented, not yet executed).
- Phase 2: version bump to 1.0.2+4 with generated `release-manifest.json` (commit, version, checksums) committed alongside.
- Phase 3: rebuild both artifacts from the new commit; verify (aapt badging, web markers, secret scan).
- Phase 4: device/browser matrix as available (Redmi if reattached; Chrome/Edge/Windows via flutter devices; agents for web personas subject to model-quota limits).
- Phase 5–8: auth acceptance, gates A–F, repair loop, coordinated release + rollback docs.
