# Phase 1 — Critical Interaction Reliability (P0) Report

**Date:** 2026-12-15 · **Tree:** HEAD `39075bc` (unpushed `45d6997`/`39075bc` preserved) + uncommitted changes below. **No commit/push/deploy.** Concurrent untracked files (`.opencode/`, `docs/release/*`) untouched.

## Root causes & fixes

### 1. Chat composer input loss (`unified_chat_composer.dart`, `intelligence_workspace_screen.dart`, `chat_stream_notifier.dart`)
Composer cleared text unconditionally after calling `onSubmitted`, while the notifier silently rejected submissions during generation (`if (isGenerating) return`) — typed input vanished. Attach/voice/URL buttons stayed live during generation and their payloads were discarded by the same guard.
**Fix:** acceptance contract — `onSubmitted` now returns `Future<bool>` (accepted = generation started; `sendMessage` returns false at its guards, true otherwise); composer clears/unfocuses only on acceptance. Camera/voice/URL actions are disabled while generating with "Stop the current response first" tooltips; the text field stays editable so drafts are preserved, never discarded.

### 2. Generation lifecycle ownership (`chat_stream_notifier.dart`)
`_replacePlaceholder` and `_persistTurn` had no generation check on most async paths (16 + 13 call sites), so a completion arriving after Stop/New Conversation overwrote the stopped placeholder and persisted into the wrong conversation. The `finally` block cleared `isGenerating` unconditionally, so a stale finally could clear a newer generation's loading state and allow overlapping sends.
**Fix:** generation-sequence ownership everywhere — `_replacePlaceholder(..., genSeq:)` and `_persistTurn(..., genSeq:)` no-op when stale; `finally` clears loading only when `genSeq == _generationSequence`. Stop and New Conversation already bumped the sequence; they now actually invalidate all late paths. Duplicate sends return false immediately.

### 3. Add to Daily Plan & clipboard (`chat_message_tile.dart`, notifier)
Add-to-Daily-Plan fired unawaited creates with a simultaneous false-success SnackBar in the workspace caller; repeat taps duplicated tasks. Copy showed success without awaiting `Clipboard.setData`, and was offered on streaming placeholders.
**Fix:** tile is now Stateful with an in-flight guard; it awaits `acceptAllActionsToDailyPlan` (returns `true`/`false`/`null`-in-progress; notifier dedups by in-flight set + existing-title check) and shows success only on confirmed creation, failure otherwise. Copy awaits the clipboard operation, reports failure honestly, and is disabled on streaming placeholders. The workspace caller's premature SnackBar was removed (tile owns feedback now).

### 4. Destructive confirmations
Delete Project and Delete Saved Item (list trailing button) deleted instantly; health Disconnect fired immediately; daily-plan Delete fired immediately (both row variants). **Fix:** shared confirmation dialogs (Cancel preserves data; confirm performs exactly once) at all four sites. The saved-item detail dialog already required an explicit Remove tap and is unchanged.

### 5. Communication preferences (`communication_preferences_modal.dart`, `central_communication_engine.dart`)
Save was tappable during initial load (late-field crash risk), controls stayed editable during save, and `updatePreferences` swallowed remote errors (optimistic cache + `catch (_) {}`) while the modal always showed success and popped.
**Fix:** Save disabled while loading or saving; all controls disabled during save; engine now returns `Future<bool>` (true only on confirmed upsert or local-only mode; optimistic cache rolled back on failure); modal shows success/pop only on `true`, otherwise stays open with selections preserved and an error SnackBar.

## Today toggle failure — separate investigation (concluded)
At pristine HEAD `39075bc` (this task's Today changes stashed), the undo-toggle assertion still failed: after completing a task, the row re-layouts and sits at y≈−7.5 in the 800×600 test viewport, so the test's second bare tap missed hit-testing entirely (log warning confirms offset outside root bounds). Toggle logic, scheduler, and repository are correct (first tap passed; counter logic verified by reading). **Fix applied to the test only:** scroll the row into view (`ensureVisible`) before the undo tap — same assertion strength, mirrors a real user scrolling the row into view. The delete sub-assertion was updated for the new mandated confirmation (now also asserts the task survives until confirmed). No app behavior was changed to hide this.

## Tests (executed)
- New `test/phase1_interaction_reliability_test.dart` — **12/12**: duplicate submission rejected, Stop→late completion discarded, stale-finally ownership, New Conversation invalidation, Add-to-Plan concurrent+repeat dedup, composer accept/preserve + disabled actions while generating, clipboard disabled-on-streaming + failure/success honesty, daily-plan delete confirmation (cancel/confirm-once), communication-preferences load/save integrity.
- `flutter analyze --no-pub`: **No issues**.
- Full deterministic suite (78 files, 3 live-provider suites excluded by verified file list): **827/827 passed**, including the previously failing `today_screen_test` toggle flow.

## Deliberately unchanged / remaining
No new state-management framework; no schema/RLS/auth changes; Edge code untouched this phase; no commits (all changes uncommitted for review, on top of preserved `45d6997`/`39075bc`). Remaining known items outside Phase 1 scope: `skipStep()` dead recording (noted last phase), duplicate Vercel triggers (separate approval track), physical-device interaction verification (device disconnected; MIUI blocks shell tap injection).
