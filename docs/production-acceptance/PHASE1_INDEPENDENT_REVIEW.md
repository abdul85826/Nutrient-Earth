# Phase 1 — Independent Code Review (read-only)

**Date:** 2026-12-15 · **Diff reviewed:** uncommitted working tree vs HEAD `39075bc` (22 tracked files + 3 new lib files; includes prior search/navigation programme changes interleaved — Phase 1 items reviewed in depth, prior-programme items reviewed where they interact).
**Reviewer runs:** `flutter analyze` clean; phase1 + unified_chat + benchmark_phase1 + today_screen suites re-run independently: all pass. Full suite was 827/827 at implementation; not re-run wholesale for this review.
**No code was modified during this review.**

## CRITICAL
None found.

## HIGH

### H1 — Cross-conversation contamination via `loadExistingConversation`
- **Where:** `chat_stream_notifier.dart:324` (`loadExistingConversation` bumps `_loadSequence` only, never `_generationSequence`), `:1344` (`_persistTurn` uses `state.activeConversationId` at call time).
- **Impact:** Generation in conversation A completes after the user opens conversation B (drawer switch) **but before any new send in B** (sequence still current). `_replacePlaceholder` no-ops (placeholder absent in B), but `_persistTurn` passes its guard and writes A's user+assistant turns **into B** (and indexes them for B's search). Data-integrity corruption across the user's own conversations; also pollutes B's history restore.
- **Recommended correction:** bump `_generationSequence` in `loadExistingConversation` (mirror `startNewConversation:295`), and defense-in-depth: `_persistTurn` should use `userMsg.conversationId` (captured at send) instead of current state. Add regression test: delayed generation in A → load B → complete → B unchanged, A turn persisted only in A.

### H2 — Composer wipes text typed during generation
- **Where:** `unified_chat_composer.dart:68-76` (`_handleSubmit` awaits `onSubmitted`, which for the workspace caller is `sendMessage` — it completes only when generation *finishes* — then unconditionally `_controller.clear()`).
- **Impact:** text the user types as their next draft while an answer streams is deleted when the previous generation completes. This is the same input-loss class Phase 1 targeted, through the new acceptance path.
- **Recommended correction:** snapshot submitted text; after await, clear only if `_controller.text.trim() == snapshot`. Add widget test: submit (delayed acceptance) → type new draft → complete → draft preserved.

## MEDIUM

### M1 — Stale document branch still saves a draft health record after Stop/New Conversation
- **Where:** `chat_stream_notifier.dart:665` (`_memoryService.saveRecord(draftBiomarker)` runs before the seq-guarded `_replacePlaceholder`).
- **Impact:** stopping a document generation does not stop the side effect; a draft biomarker record is silently saved for a cancelled analysis.
- **Correction:** check `genSeq == _generationSequence` before `saveRecord` (and before any other pre-replace side effects), or move the save behind the guarded replace.

### M2 — Daily-Plan dedup over-merges legitimate distinct tasks, still reports success
- **Where:** `chat_stream_notifier.dart:1260` (skip when normalized title already exists).
- **Impact:** two distinct action items sharing a title (e.g. "Walk 10 minutes" morning vs evening, different subtitles/times) → second silently skipped while the method returns `true` and the tile shows "Added to Daily Plan". Success feedback overstates what was added.
- **Correction:** dedup key should include scheduled time (title+time), and/or return/report partialadds distinctly. At minimum, don't return blanket `true` when items were skipped for duplication — or document title-level dedup as intended product semantics in code + test the same-title/different-time case.

### M3 — Confirmation coverage gaps (sidebar + health disconnect untested)
- **Where:** `intelligence_workspace_sidebar.dart` (project/saved-item confirms), `health_sync_card.dart` (disconnect confirm).
- **Impact:** cancel-preserves/confirm-once behavior verified only for daily-plan delete (widget test) and by code reading elsewhere. A regression (e.g. dialog popping twice, double-invoke) would ship undetected.
- **Correction:** widget tests for sidebar delete flows and health disconnect (cancel + confirm + single invocation).

### M4 — Lifecycle coverage gaps for the two HIGH findings
- No test covers load-existing-conversation during generation (H1) or draft-typed-during-generation (H2); stop-during-`_persistUserTurnImmediately` path also untested. The implemented tests cover the happy ownership paths (stop, stale finally, new conversation, duplicate submit) well.

## LOW

### L1 — Engine cache rollback can evict a newer concurrent update
- **Where:** `central_communication_engine.dart` `updatePreferences` (cache set pre-write; failure removes key).
- **Impact:** two overlapping engine-level updates: older failure arriving after newer success removes the newer cache entry. Self-heals on next fetch; unreachable from the modal (`_isSaving` serializes). Correction (optional): only remove if cache entry is identical to the failed object.

### L2 — Uncaught repository exceptions in new confirmation handlers
- **Where:** sidebar `deleteProject`/`deleteSavedItem` awaits, health `disconnect()` in the new confirm handler.
- **Impact:** a throwing repository surfaces as an unhandled async error; UI already confirmed, no feedback. Pre-existing pattern (rename path likewise), noted for completeness. Correction: try/catcharound the operation with an error SnackBar.

### L3 — Preferences modal spins forever if load ever throws
- **Where:** `communication_preferences_modal.dart` `_loadPreferences` (no catch; `_isLoading` never cleared on throw). Current engine never throws (internal catch → defaults), so unreachable today. Correction: catch → clear loading + error state.

### L4 — URL-dialog send is fire-and-forget
- **Where:** `intelligence_workspace_screen.dart:186` (dialog submit ignores `sendMessage` result). If generation were somehow active when the dialog submits, the URL is silently dropped. Practically unreachable now (URL button disabled during generation; dialog is modal). Correction (optional): surface the existing error SnackBar pattern on `false`.

### L5 — Router completion signal trusts device-local staged storage (informational)
- **Where:** `app_router.dart` effective-completion change (prior programme, in this diff). Grants only *routing* past onboarding screens; all data access remains behind auth + RLS + authoritative profile fetch at startup. No security boundary crossed. Noted so the change is a conscious decision, not an oversight.

## Verified sound (per review checklist)
1. **Sequence ownership:** all 16 `_replacePlaceholder` and 13 `_persistTurn` sites in `sendMessage` are genSeq-guarded; `finally` ownership correct (modulo H1/M1 paths above).
2. **Stale responses:** placeholder overwrites prevented everywhere; persistence prevented except H1 window and M1 side effect.
3. **Stop/New Conversation:** both bump sequence; stop rewrites placeholder synchronously; new-conversation discards late results (tested).
4. **Future<bool> callers:** workspace composer returns the future; retry/sidebar/URL callers ignore it safely (acceptance happens synchronously before first await); tests updated to the new signatures.
5. **Composer rejection preservation:** rejected submissions never clear (tested) — except H2's post-completion clear.
6. **Dedup:** in-flight guard + repeat-call idempotence verified; over-merge caveat = M2.
7. **Clipboard:** awaited, success only after completion, failure reported, streaming placeholders disabled (tested incl. platform-channel failure injection).
8. **Confirmations:** all four actions distinguish cancel (no-op) from confirm (single execution); saved-item detail dialog's existing Remove step retained.
9. **Preferences rollback:** selections preserved on failure, modal stays open, success only on confirmed write (tested); concurrent-update eviction = L1.
10. **Auth/consent/RLS/isolation:** no schema/RLS/auth changes in diff; consent suites (benchmark_phase1 B23/B24) pass on independent re-run; Edge server-side consent gate untouched by Phase 1 (its `personalizationConsented` client flag from the prior programme was correctly reverted by the implementer rather than double-gating).

## Scope check
No new dependencies or state-management frameworks; no production config, schema, or environment changes; Edge diff is one prompt rule line (code only). The diff also contains the prior search/navigation programme's uncommitted work — flagged here because review of "Phase 1 only" boundaries should not silently absorb it into approval.
