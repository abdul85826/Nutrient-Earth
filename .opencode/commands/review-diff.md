---
description: Independently review the current diff (CodeRabbit-style) via the ne-independent-review skill — bugs, security, maintainability, test quality, with severity and file references.
---

Independently review the current uncommitted diff in `D:\Documents\NE_App\Nutrient_Earth` (optionally scoped to: $ARGUMENTS):

1. Load the `ne-independent-review` skill; involve `ne-security-review` for auth/RLS/privacy/network changes.
2. Read the actual diff line-by-line plus surrounding code and tests. Confirm pre-existing WIP is preserved and unrelated churn is absent.
3. Report verdict with findings by severity (critical/major/minor/nit), each with file:line, concrete failure scenario, and suggested fix. Verify test-evidence claims (commands + counts) rather than trusting the diff.
4. Make no edits, commits, pushes, or deployments during review.
