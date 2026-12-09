---
description: Run the Nutrient Earth baseline gate (analyze + targeted tests + full non-live suite) and report exact results. No code changes.
---

Run the baseline verification gate for the current working tree in `D:\Documents\NE_App\Nutrient_Earth`:

1. `git status --short` and note preserved WIP (never reset/stash/revert it).
2. Flutter analyze (`--no-pub`). On this machine run `flutter.bat` with WindowsApps removed from PATH.
3. Targeted tests for the change area, then all non-live tests (`test/**/*_test.dart` excluding `live_*`/`*_real_*`).
4. Report: commands actually executed, exact pass/fail counts, failure root causes, and blockers. Never claim tests that did not run. Do not commit, push, deploy, or touch production data.
