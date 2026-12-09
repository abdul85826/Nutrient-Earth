---
name: ne-scientific-evidence
description: "Scientific evidence quality for Nutrient Earth: evidence grading, human vs preclinical separation, causality vs association, limitations and uncertainty. Use for research answers, claims, citations, articles, or health guidance content."
---

# Ne Scientific Evidence

## When to use
Scientific evidence quality for Nutrient Earth: evidence grading, human vs preclinical separation, causality vs association, limitations and uncertainty. Use for research answers, claims, citations, articles, or health guidance content.

## Load first
Load first: `client/lib/core/domain/evidence/`, `client/lib/core/services/evidence/`, personal-health separation in `core/domain/memory/`, existing limitation/provenance types.

## Procedure
1. Never fabricate studies, journals, authors, PMIDs/DOIs, or URLs. Cite only identifiers returned by retrieval (Europe PMC/PubMed/etc.) and link to them.
2. Distinguish human RCT/meta-analysis/cohort evidence from animal/in-vitro; association ≠ causation; state population, dose/duration limits, and uncertainty honestly.
3. Keep personal health records isolated from shared scientific knowledge; anonymize before any public/shared use.
4. LLM output is synthesis over verified sources, not a source. If evidence is thin, say so with qualifications instead of inventing balance.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Evidence-backed content with provenance (source, id, link), design caveat, and uncertainty statement.
