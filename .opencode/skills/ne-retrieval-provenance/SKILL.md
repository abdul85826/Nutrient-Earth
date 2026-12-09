---
name: ne-retrieval-provenance
description: "Hybrid retrieval and provenance engineering: query decomposition, direct-source acquisition, reranking, claim-level citations, contradiction handling. Use for search/retrieval/evidence-pipeline changes."
---

# Ne Retrieval Provenance

## When to use
Hybrid retrieval and provenance engineering: query decomposition, direct-source acquisition, reranking, claim-level citations, contradiction handling. Use for search/retrieval/evidence-pipeline changes.

## Load first
Load first: `client/lib/core/services/search/`, `client/lib/core/services/acquisition/`, `client/lib/core/domain/evidence/{hybrid_retrieval_reranker,citation_validator}.dart`, `query_decomposition_service.dart`.

## Procedure
1. Decompose queries deterministically; resolve anaphora ONLY via ConversationTopicClassifier (see ne-ai-orchestration). Retrieval filters and cache keys must include query + user/goal scope.
2. Validate records before use: identifier presence (PMID/DOI syntax), retraction flags, source allowlists/SSRF rules; drop malformed records instead of guessing.
3. Attach claim-level provenance (source record + hash where available); surface contradictions rather than silently picking a winner.
4. Extract summaries extractively from source abstracts where possible; never let an LLM invent findings or links.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Retrieval change + provenance validation tests (malformed/retracted/partial records).
