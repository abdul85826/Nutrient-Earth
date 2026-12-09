# Nutrient Earth — OpenCode Skills Inventory

Installed/verified 2026-12-09. OpenCode v2.5.0. No application source was modified by this setup.

## Locations

- Global skills (ecosystem): `C:\Users\admin\.agents\skills\` (~1,856 dirs pre-existing; this build discovers it)
- Global config: `C:\Users\admin\.config\opencode\` (only `service.json` pre-existing; skills intentionally not duplicated here)
- Project skills: `.opencode\skills\` (this directory's parent) — 18 `ne-*` skills
- Project agents: `.opencode\agents\` — 3 (ne-principal-architect, ne-qa-lead, ne-security-reviewer), read-restricted
- Project commands: `.opencode\commands\` — verify-baseline, review-diff
- Pre-existing project skills: `.agents\skills\` (30, untouched)

## Upstream installs (this run)

Source: https://github.com/mattpocock/skills @ 1fffdf0c54d934d4cde43044cdf7477ec5284dfd, MIT.
Provenance: `~/.agents/skills/matt-pocock-provenance.md`.

Installed (previously missing, verbatim): to-spec, to-tickets, wayfinder,
implement-spec, code-review, pr, research, retro, writing-for-agents, wizard,
to-questionnaire, wait-what.
Already present and preserved (adapted snapshots, not overwritten): grill-me,
grill-with-docs, grilling, domain-modeling, implement, tdd, diagnosing-bugs,
codebase-design, prototype, improve-codebase-architecture, handoff, teach,
ask-matt, triage, setup-matt-pocock-skills.

## Nutrient Earth project skills (custom, this run)

ne-principal-architect, ne-task-decomposition, ne-flutter-engineering,
ne-dart-performance, ne-backend-engineering, ne-supabase-postgres,
ne-ai-orchestration, ne-scientific-evidence, ne-retrieval-provenance,
ne-security-review, ne-performance-audit, ne-qa-verification,
ne-ux-accessibility, ne-observability-reliability, ne-release-verification,
ne-dependency-audit, ne-engineering-lifecycle (GSD+Roo+Ralph unified),
ne-independent-review (CodeRabbit-style; no CodeRabbit service connected).

## Repository classification (metadata fetched 2026-12-09 via GitHub API)

- INSTALL: mattpocock/skills (MIT, 343k stars) — done above.
- REFERENCE ONLY (libraries/frameworks, not skills — do not embed): flutter,
  riverpod, supabase, langgraph, crewAI, dify, n8n, transformers, vllm,
  litellm (NOASSERTION), langfuse (NOASSERTION), pgvector (NOASSERTION),
  biopython (NOASSERTION), playwright, semgrep (LGPL-2.1), gitleaks, OWASP ASVS.
- REFERENCE/ADAPT later (skill collections overlapping existing ecosystem):
  obra/superpowers (MIT), addyosmani/agent-skills (MIT), google/skills
  (Apache-2.0), anthropics/skills (no license asserted — caution),
  getsentry/skills (Apache-2.0, specialist), osmontero/opencode-skills
  (MIT, 20 stars, native OpenCode — pilot candidate).
- REJECT/BLOCKED: RooCodeInc/Roo-Code (archived; methodology captured in
  ne-engineering-lifecycle), microsoft/autogen (archived),
  ImpeccableAI/Impeccable (404 — does not exist; pbakaus/impeccable is the
  real Apache-2.0 repo), RalphGraph (ambiguous name; multiple unrelated
  Ralph harnesses found — RefoundAI/ralph, RalphDex, gralph — none canonical;
  Ralph-style bounded iteration implemented as method, no package installed).

## Verification (2026-12-09)

- 18/18 project skills: valid frontmatter, name == directory, no global/project ID overlap.
- 12 newly installed upstream skills: valid frontmatter (all checked).
- Global pre-existing ecosystem: 1,801/1,856 dirs fully valid; remaining issues
  (weak descriptions, 2 non-skill container dirs) pre-date this setup and were
  intentionally left untouched.
- Discovery: this OpenCode session live-discovered newly installed global
  skills (code-review, pr, research, wizard, writing-for-agents) and all 18
  project ne-* skills without restart. Representative loads succeeded for:
  grill-me, to-spec, tdd, diagnosing-bugs, code-review,
  improve-codebase-architecture, ne-principal-architect, ne-security-review,
  ne-qa-verification.
- Agents: created per documented format; this CLI build exposes no
  `agent list` subcommand, so agent discovery is unverified via CLI.
- No application source files modified by skills setup (`.opencode/` additions only).
