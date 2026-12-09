# Nutrient Earth — Production Acceptance Master Report

**Date:** 2026-12-09 · **App commit audited:** `d0723d4` · **QA repo commit after repair:** `4398303`
**Method:** static code audit (5 parallel read-only audits) + empirical execution (Flutter analyze/test, Linux-container Python suites, live HTTP/API probes, decrypted persona artifacts). Findings are labelled **VERIFIED** (executed), **CODE-TRACED** (read in source, not executed live), or **UNKNOWN/BLOCKED**.

---

## 0. Baseline (verified externally)

- Live site `https://www.nutrientearth.win` → 200; `/welcome` → 200.
- Edge Functions `research-synthesizer`, `delete-account` → 401 unauthenticated (deployed, auth-gated; not 404). REST → 401 without key.
- Main-repo CI run `48289661697` on `d0723d4` → success (pre-programme).
- Canonical package is **`client/`** (CI builds/analyzes/tests there). Root `lib/`+`test/` are gitignored mirrors; running suites from root produces false path failures (`../vercel.json`, `../../blockchain/…`).
- **Concurrent session warning:** a second OpenCode session edited this tree during the programme (17:50–17:56 local): Flutter pin in `deploy.yml`, the message-timestamp fix (adopted + verified here), `client/pubspec.lock` bumps (**not** adopted/staged by this programme), `.opencode/opencode.jsonc`. No unknown work was overwritten.

---

## 1. Domain & capability map (CODE-TRACED unless noted)

| Capability | Class | Evidence |
|---|---|---|
| Router + auth redirect guard (36 routes) | IMPLEMENTED | `lib/routing/app_router.dart:56-195` (client/lib mirror) |
| Splash/welcome/auth (Google, email, OTP, Turnstile) | IMPLEMENTED_BUT_UNVERIFIED (live) | host handlers `stitch_screen_host.dart:826-1433`; persona screenshots reached auth |
| Onboarding steps 4–17 | IMPLEMENTED, resume logic PARTIAL | resume cannot target steps 13–17 (`auth_destination_resolver.dart:103-132`) |
| Today hub (native idx18) | IMPLEMENTED | `today_screen.dart` |
| Workspace/chat (`/workspace=/chat=/explore` same widget) | IMPLEMENTED_BUT_UNVERIFIED | duplicate destinations; no mode differentiation |
| Profile + editor/export/memory/consents | IMPLEMENTED_BUT_UNVERIFIED | `profile_screen.dart` |
| Daily Articles (exactly 5, Europe PMC, extractive, 24h cache) | IMPLEMENTED | `learn_repository.dart:933-1216`; suite green |
| Topic isolation (deterministic classifier gates) | IMPLEMENTED | `conversation_topic_classifier.dart:74-138` + 5 gate sites; suite green |
| Generic chat answers | **No retrieval** — LLM + profile context only | search engine bypasses planner RAG decision |
| Literature handler (EuropePMC+OpenAlex) | PARTIAL | titles/authors/year/PMID/DOI only; **abstract discarded**; retraction now filtered (fixed §11) |
| AYUSH handler | IMPLEMENTED (handler-scoped) | `direct_ayush_client.dart` |
| User-URL fetch/summarize | IMPLEMENTED | `web_retrieval_service.dart` (SSRF hardened §11) |
| Manual barcode (8–14 digit) | PARTIAL | hardcoded 3-product catalog; no scanner plugin |
| Product recommendation engine | DEAD CODE | `GovernedRecommendationEngine` has no production caller; hardcoded citations |
| Health Connect / HealthKit sync | IMPLEMENTED_BUT_UNVERIFIED (device) | `health` pkg; adapters present; web unsupported |
| Direct wearables (Fitbit/Garmin/Oura…) | MISSING | OS health-store bridge only |
| Blockchain provenance anchoring | MOCK_OR_DEMO + BROKEN remote | simulated tx hash; inserts denied by RLS (SELECT-only tables) |
| Notifications centre sheet | UI_ONLY (unreachable) | zero `.show` callers |
| `/processing-view`, `/answer-experience`, `/research` | BROKEN → FIXED §11 | routeless protected paths |
| DeepSeek provider | DEAD | adapter never imported |

## 2. Screen & interaction inventory (summary)

36 GoRoutes in one file; screens 1–18 hosted via Stitch bridge (native Flutter or web iframe). No reachable native button was found with a missing handler (0 `onPressed: null`, 0 empty callbacks, 0 TODO/FIXME in `lib/`). Dead surface is concentrated in: unreachable sheet (above), 7 orphan Today widgets, unused design-system components, dead `TodayDrawer.onNewChat/onSelectHistory` parameters (sidebar has its own), silent unknown-bridge-message drop (`stitch_screen_host.dart:1946-1951`).

Navigation defects (CODE-TRACED): duplicate destinations (9 alias pairs; workspace/chat/explore identical); three labels for Profile; logo means 3 things; system back no-ops at roots (`PopScope(canPop:false)` on all idx 1–18); back from onboarding step 4 can trigger sign-out prompt; profile back fallback differs by auth state.

## 3. Database & data inventory (CODE-TRACED + locally VERIFIED)

- **33 migrations, 116 public tables, 229 indexes** (full replay simulation + **VERIFIED**: all 30 pending migrations applied cleanly to the local stack on top of the 3 already applied → 116 tables).
- RLS enabled on all 116; 219 final policies. Owner-scoped CRUD for user tables; public-read catalogs are SELECT-only `USING(true)` (intended, but exposes full rows incl. unpublished claims/docs).
- **Flag:** `verification_audit_logs` allows anon INSERT `WITH CHECK(true)` — anyone can forge audit rows. **Migration fix required (separate reviewed production plan; not applied remotely by this programme).**
- 1 storage bucket `health-reports` (private, 15 MB, pdf/png/jpeg, owner-folder policies).
- SECURITY DEFINER reduced to 2 (both execution-restricted to service_role); all other RPCs INVOKER + least-privilege grants.
- **Client writes silently denied by final RLS** (best-effort try/catch masks them): `cryptographic_commitments`, `blockchain_batches`, `kg_entities/kg_relationships`, `transactional_outbox`, `memory_dependencies/lifecycle_events`, `communication_suppressions`, `app_release_metadata`. Local in-memory behaviour continues, so failures are invisible to users — P1 data-integrity backlog, needs policy-or-client decision per table.
- No down migrations; rollback = manual reversal/PITR. Migrations are replay-safe except early bare `CREATE POLICY` files.

## 4. AI model & provider inventory (CODE-TRACED — actual routing)

Chat path: `chat_stream_notifier.dart` → `UniversalIntelligenceSearchEngine` (media/safety) or `CentralIntelligenceOrchestrator` (text) → client `model_router.dart` cascade.

- **Prod web (no client keys): Edge only** → `research-synthesizer` → Groq `qwen/qwen3.8-27b` (fallback `gpt-oss-120b`) → Gemini `gemini-3.5-flash-lite` (fallback `gemini-3.5-flash`) → OpenRouter `llama-3.3-70b-instruct` (fallback `qwen-2.5-72b`) → deterministic knowledge provider.
- With client keys present the cascade inverts to direct-provider-first (**latent risk**, §13).
- Media: Gemini (server-side) for image/doc/video; Groq Whisper for audio.
- **Critical gap:** `DeepSeekEdgeProvider` (misnamed Edge wrapper) does **not forward `systemPromptOverride`** — handler-injected grounding (literature list, AYUSH, fetched-page excerpt, personalized-planning prompt) is **lost on the Edge path**, i.e. in production web. Fix requires client+Edge change and live verification (blocked, §16). P1, deferred with plan (§11).
- Token caps: direct providers 1024 @ temp 0.3; Edge Groq/OpenRouter 1500, Gemini 2048. No embedding task exists anywhere; no reranker model (lexical scorer exists but is dead code).

## 5. RAG & evidence pipeline map

Discovery: EuropePMC + OpenAlex (literature handler only) · PubMed/ClinicalTrials/PubChem/OpenFoodFacts clients exist but **dead** (registry with no callers) · Crossref/Semantic Scholar **MISSING** · general web search **MISSING** · AYUSH implemented.
Crawl: user-URL fetch with HTTPS/DNS-SSRF/robots/5 MB caps (hardened §11); `UniversalResearchEngine.fetchAndExtractUrl` is a stub returning null over a hardcoded corpus.
Full-text: **MISSING** for literature (no efetch/PMC; abstracts discarded in handler).
Dedup: DOI/title only. Classification/appraisal (RoB/GRADE/human-vs-preclinical): services exist but **not in runtime path**; live records get `unspecified` design. Contradiction engine: dead code; Edge relies on prompt instruction.
Index: pgvector `evidence_chunks` + `match_evidence_rrf` exist in DB; **no producer or consumer in app code** (dead schema).
Citation validation: **format-only everywhere reachable** (PMID/DOI regex; format-valid fabricated PMID passes). `processInquiry` computes a valid subset but returns the original answer regardless. Retraction: filtered in daily articles; **was missing in literature handler — fixed §11**. Human/animal/in-vitro separation: **not enforced on live results**.

## 6. Product intelligence evaluation

Barcode: checksum-verified but only against a hardcoded 3-product catalog; unknown → honest uncertainty (good); catalog hits get one hardcoded PMID citation regardless of product (relevance risk). Separate identity-resolver card: hardcoded 4-item seed. Ingredient parsing: canned magnesium/isabgol answers; USDA real for explicit nutrition queries. **Fabricated-fallback risk:** metadata-only image attachments (no bytes) return fully hardcoded nutrition/lab/meal tables presented as analysis — reachable only via metadata-only attachments (real intake always sends bytes); P1 guard recommended (refuse/clarify instead). Prices/availability: NOT_IMPLEMENTED (no commerce provider; no fabricated prices in traced paths; free-text LLM could still invent).
`GovernedRecommendationEngine` is dead code with hardcoded citations — never wire it up as-is.

## 7. Personalization & planning evaluation

Goals/profile in `profiles`; daily plans are **deterministic templates** (keyword branches, no LLM), stored in `user_daily_tasks` (status encoded in `goal_category`). Goal is not conflated with willingness in plan generation UI flow (plan presented, editable). Streak = reward mechanism with idempotency keys + offline queue with rollback; **completion is self-report** (client-flippable, local cache forgeable) — integrity limit, documented. No points/XP currency exists. Personal context injection: Edge re-fetches profile/memory server-side per authenticated request; **no per-field consent-scope check was found in the chat path** (boundary = authentication + raw-clinical regex), despite a consent model existing — P1 privacy gap to close deliberately.

## 8. Sensor & wearable capability matrix

Health Connect (Android) + HealthKit (iOS) via `health` package: steps/distance/calories/HR/resting HR/sleep/exercise/weight/height; incremental sync token; dedup + upsert to `health_measurements`. **Not verified on a physical device in this programme (BLOCKED: no device).** Web: unsupported. Direct vendor APIs (Fitbit/Garmin/Oura/Whoop), CGM, Bluetooth sensors: **MISSING**. Blood-oxygen/temp/water mapped in adapters but not in core sync categories/permissions.

## 9. Multimodal capability matrix

| Capability | Verdict |
|---|---|
| Image understanding | SUPPORTED (Gemini; blur gate ≥0.70; ≤10 MB Edge) — no-bytes fallback fabricates tables (see §6) |
| Audio Q&A | PARTIALLY_SUPPORTED (Whisper via Edge only; web mic blocked) |
| PDF understanding | SUPPORTED (Gemini inline ≤12 MB; no local OCR) |
| Video understanding | PARTIALLY_SUPPORTED (≤15 MB at search layer; claim artifact uses hardcoded keyword claims) |
| Social video URL | BLOCKED/PARTIAL (YouTube ID parsed, no transcript fetch; IG/TikTok explicit-unavailable) |
| Barcode scan | PARTIALLY_SUPPORTED (manual entry, hardcoded catalog) |
| Web URL summary | SUPPORTED (SSRF/robots; excerpt now framed untrusted §11) |
| Image generation / TTS / video generation | NOT_IMPLEMENTED (explicit guards say so — honest) |
| DOCX/other docs | NOT_IMPLEMENTED |

iOS: mic usage description present; **no `NSCameraUsageDescription`** in Info.plist (camera likely blocked on iOS) — P2.

## 10. UX audit (summary)

Reachable native buttons all traced to real handlers (no dead buttons found in reachable screens; persona "welcome buttons dead" claim is **refuted as a universal defect** — source-wired, and Amelie's screenshots reached auth; likely agent tap-coordinate error, confidence medium-high). Remaining UX classifications: KEEP core flows; FIX routeless-path error page (§11), avatar false-button semantics (§11), sidebar/drawer dead params (defer); SIMPLIFY duplicate aliases + workspace/chat/explore triple-route (defer, needs analytics); REMOVE or wire orphan widgets + notification sheet (defer); touch targets <48dp in ~15 places (header 40, search submit 34, feedback 24, composer 36–44) — P2 sweep; no text-scaler clamp (good) but fixed-height buttons risk clipping at 200% (P2).

## 11. Repairs made (verified, with regression evidence)

| # | Defect (severity) | Fix | Regression evidence |
|---|---|---|---|
| R1 | QA CI: `scripts/android/shim/adb` mode 100644 → EACCES in 4 e2e tests, both Python jobs (P1 CI) | git mode → 100755 (commit `4398303` in QA repo, **pushed; Tests run `48302208974` GREEN both jobs incl. shellcheck**) | Linux containers 3.9/3.13: before FAILED errors=4 → after OK 288 tests |
| R2 | User/assistant message pair shares one INSERT `now()` → nondeterministic reload order (P1) — *fix authored by concurrent session, adopted + verified here* | explicit created_at, answer +1 ms (`research_persistence_service.dart`) | `research_persistence_e2e_test.dart` 8/8 vs local migrated DB |
| R3 | SSRF: redirects followed blindly; web IPv6 private ranges unchecked (P2 security) | manual redirect loop re-validating scheme+DNS+robots per hop (max 5); IPv6 literal checks fc00::/7, fe80::/10, 2001:db8::/32, v4-mapped (`web_retrieval_service.dart`) | `web_retrieval_service_test.dart` green in target run |
| R4 | Retracted papers citable via literature handler (P1 evidence integrity) | skip `hasRetraction` records (`universal_intelligence_search_engine.dart`) | search suites green |
| R5 | Fetched page text injected as system instructions (prompt injection, MEDIUM) | delimited BEGIN/END UNTRUSTED PAGE TEXT + ignore-instructions framing at the call site | search suites green; live-model verification BLOCKED (§16) |
| R6 | Avatar announced as enabled button when inert (P3 a11y) | `button/enabled` follow `onTap != null`; action hint only when tappable | `living_avatar_engine_test.dart` green |
| R7 | Routeless protected paths → raw GoRouter error page (P2) | `errorBuilder` fallback → Today (auth) / Welcome (anon) | `supabase_auth_protected_routes_test.dart` green |
| R8 | Latent: provider key could ship in web bundle (HIGH-1 conditional) | CI bundle pattern scan in deploy workflow (`gsk_…|AIza…|sk-or-…` → fail) + **verified current deployed bundle clean** (0 key values; config.json keys are public only) | live bundle scan 2026-12-09 |

Not fixed here (documented backlog, §16): Edge `systemPromptOverride` loss (P1), format-only citation validation (P1), dead RAG components/wiring (P1/P2), silent RLS-denied writes (P1 data integrity), `verification_audit_logs` anon-insert policy (migration plan needed), consent-scope enforcement in chat context (P1 privacy), no-bytes fabricated multimodal fallbacks (P1), live-suite guards (`live_15_query_verification_test.dart` calls real providers unguarded — will spend credits/fail on 402; recommend env-gating it).

## 12. Test & defect matrix (VERIFIED execution)

- Canonical package `client/`: `flutter analyze` **clean**; full non-live suite **758 passed / 0 failed** (72 files; 3 live-named suites excluded — they call real providers). Root-mirror run: 746 passed, 10 failures all explained (wrong CWD for 3 path suites; 7 local-DB e2e failing on stale local schema).
- Local Supabase: applied remaining 30 migrations cleanly (33 total, 116 tables); e2e isolation suite then 8/8 (after R2).
- QA repo (Python): 288 tests OK on 3.9.25 + 3.13.18 in Linux containers; CI green post-fix (R1).
- Persona evidence (mobile-agent-testers, decrypted): Tom single finished 13 turns/$0.28; Arjun finished 14/$0.30; Amelie ×2 singles + Lena single died on OpenRouter **402 billing_error** mid-run (no reports); parallel run: only Arjun finished. No journey beyond welcome/auth was reached by any persona.

## 13. Security & privacy findings

Sound (verified in code + live probes): Edge JWT auth (anon keys rejected), service-role only in delete-account after JWT + confirm, strict CORS, bounded bodies, rate limits; sanitized returnTo (no open redirect); storage owner-folder policies; Stitch bridge origin checks; no analytics SDKs in client; no hardcoded secrets in source; `.env` untracked; deployed bundle contains **no** provider key values.
Open: HIGH-1 latent (mitigated R8; remove client-side provider-key paths entirely as follow-up and rotate any key ever embedded in a dev build); MEDIUM-1 prompt injection (mitigated R5 at web-page site; literature/AYUSH/memory overrides still unframed — same treatment recommended); MEDIUM-2 SSRF TOCTOU residual DNS-rebinding window on native (redirect vector closed R3; IP-pinning needs dart:io connection factory, web unaffected by browser CORS); LOW: spoofable `x-forwarded-for` rate limiting per-isolate, 18+ gate UI-only (DB `age>=0`), PHI fragments in debug logs (release-stripped).

## 14. Performance & cost findings

- Chat: sequential provider attempts (22 s text / 30 s media each) can stack to minutes worst-case; title refinement has a 6 s wrapper. Edge: circuit breakers + 429 backoff present.
- Persona QA spend ≈ $1.24 across decrypted runs, dominated by Claude-Code-over-OpenRouter context/tool overhead per turn (screenshots), not model tokens alone; 402 message ("exceed available credits given in-flight requests") hit even single sequential runs late in the session — key balance is the binding constraint, not parallelism alone.
- No cost/latency instrumentation numbers were fabricated; live latency/cost measurement is BLOCKED (§16).

## 15. Deployment & production acceptance

- **QA repository:** shim fix committed `4398303` and pushed under programme authorization; Tests workflow `48302208974` **success** on both jobs (all steps). Acceptance: PASS.
- **Main app:** gates passed locally (analyze clean; 758/758 canonical tests; web release build OK; bundle scan clean). Deployed 2026-12-09 as commits `d719195` (fixes R2–R7 + lockfile alignment), `d3f3eb4` (Flutter 3.47.1 pin + bundle key-scan guard), `14b4865` (this report + benchmark). Production CI/CD run `48303008334` **success** (all 15 steps incl. Vercel deploy). Live verification: `main.dart.js` = 4,580,356 bytes (identical size to the verified local release build), zero provider-key patterns, `config.json` public keys only, site 200, Edge Function endpoints still 401 unauthenticated. Untracked concurrent-session files (`.opencode/opencode.jsonc`, `.tmp_*.py`) were deliberately excluded.
- No production data was mutated; no accounts deleted; no migrations applied remotely (local Supabase only).

## 16. Remaining risks & blocked capabilities

| Item | Status |
|---|---|
| Live-model E2E (chat quality, Edge override path, literature grounding, QA-006/007/009/015 benchmark cases) | **BLOCKED_BY_EXTERNAL_DEPENDENCY** — OpenRouter 402; needs topped-up key, then single-persona/single-request runs |
| Persona journeys beyond welcome/auth (onboarding→Today→chat→articles) | BLOCKED (402) + welcome-tap behaviour needs one no-model browser tap-through to close definitively |
| Physical Android/iOS device + Health Connect verification | BLOCKED (no device) |
| iOS camera permission description missing | CODE-TRACED P2 |
| Edge grounding-forwarding fix (R5 companion) | P1 deferred — needs client+Edge change, live verification, injection-framing applied consistently first |
| Citation live validation (PMID/DOI lookup, retraction at generation time) | P1 backlog — format-only today |
| Silent RLS-denied writes (§3) + `verification_audit_logs` policy | P1 backlog — needs reviewed migration plan (forward-only; no down-migrations exist) |
| Consent-scope enforcement for personalization context | P1 privacy backlog |
| No-bytes multimodal fabricated fallbacks | P1 guard backlog |
| Benchmark dataset (`qa-benchmark.json`, 20 cases) | Created; execution BLOCKED pending credits — **no accuracy score is claimed** |

*Verified facts, code-traced claims, and unknowns are labelled as such throughout. Nothing above manufactures a score, a citation, or a successful run.*
