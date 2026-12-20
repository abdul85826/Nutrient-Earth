# Device & Browser Compatibility Matrix — Nutrient Earth

Status key: VERIFIED = actually executed on that target this programme;
BLOCKED = target unavailable/policy-blocked; NOT TESTED = not run.
Never mark a target VERIFIED without running it there.

## Android

| Target | Coverage | Status | Evidence / notes |
|---|---|---|---|
| Redmi Note 13 5G (2312DRAABG, Android 15/API 35, HyperOS) | Install/upgrade-in-place, launch, welcome/sign-in render | PARTIAL | 1.0.0+2 launched & screenshot-verified earlier; 1.0.1 USB install blocked by `INSTALL_FAILED_USER_RESTRICTED`; 1.0.2 install pending device reattach + install permission |
| Redmi Note 13 5G — Google OAuth tap-through | Full live journey | BLOCKED (manual) | `adb shell input` denied (`INJECT_EVENTS`); requires device owner's tap |
| Pixel (emulator `Pixel_10` AVD, available) | Repeatable automated coverage | NOT TESTED this programme | Emulator exists locally; not yet booted in this programme |
| Samsung One UI | — | NOT TESTED | No Samsung device available |
| Lower-memory Android / API 26 floor | — | NOT TESTED | No such device/emulator configured |

## Web browsers (Flutter Web target)

| Browser | Coverage | Status |
|---|---|---|
| Chrome desktop (Windows) | Device discovery only | NOT TESTED (journey) |
| Edge desktop (Windows) | Device discovery only | NOT TESTED (journey) |
| Chrome (web) / Edge (web) via flutter devices | Discovery only | NOT TESTED (journey) |
| Firefox desktop | — | NOT TESTED (not installed/discovered) |
| Safari macOS/iOS | — | NOT TESTED (unavailable on Windows host) |

## Mobile-agent web personas (deployed site, GitHub-hosted)

| Persona | Device emulated | Status |
|---|---|---|
| tom (en-GB, iPhone SE WebKit) | Run 48291910891 | EXECUTED — report + 5 screenshots collected; welcome-button finding classified (see unified report) |
| amelie (fr-FR dark, Pixel 7 Chrome) | Runs 48292396760, 48292915469 | FAILED — OpenRouter 402 (free-tier concurrency/credit) |
| lena (de-DE, reduced motion) | Run 48293616668 dispatch interrupted | NOT COMPLETED |
| arjun (en-IN, increased contrast) | — | NOT RUN (quota) |

## Backend / integration

| Surface | Coverage | Status |
|---|---|---|
| Supabase migrations | `migration list --linked` | VERIFIED — 33/33 applied, none pending |
| Edge `research-synthesizer` | Unauthenticated probe | VERIFIED — fail-closed 401 + correlation ID |
| RLS / cross-account isolation | Code + SQL tests in repo | VERIFIED (code-level); live multi-account probe NOT TESTED (no test accounts authorized) |
