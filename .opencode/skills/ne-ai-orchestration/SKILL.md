---
name: ne-ai-orchestration
description: "AI orchestration for Nutrient Earth: provider-independent routing, fallback cascades, conversation-topic isolation, deterministic execution, privacy guarding. Use for model_router, model_provider, orchestrator, or Edge synthesizer changes."
---

# Ne Ai Orchestration

## When to use
AI orchestration for Nutrient Earth: provider-independent routing, fallback cascades, conversation-topic isolation, deterministic execution, privacy guarding. Use for model_router, model_provider, orchestrator, or Edge synthesizer changes.

## Load first
Load first: `client/lib/core/domain/ai_gateway/{model_provider,model_router}.dart`, `client/lib/core/domain/orchestration/conversation_topic_classifier.dart`, `supabase/functions/research-synthesizer/{index,model_registry,json_extract}.ts`.

## Procedure
1. Preserve configured providers/models and routing order (privacy→deterministic, media→Gemini, Groq→Gemini→OpenRouter→deterministic on Edge; client cascade mirrors it).
2. Topic isolation is mandatory: prior context (history window, rolling summary, referenced entity) attaches ONLY to genuine follow-ups per ConversationTopicClassifier; latest message is authoritative. Never silently inject the last topic into standalone questions.
3. PHI/raw clinical payloads never go to public endpoints unauthenticated; personalized queries run only via authenticated Edge path. Keep circuit breakers, timeouts, structured error categories.
4. Verify actual backend request context in tests (captured AIModelRequest query/history), not just UI output.

## Nutrient Earth non-negotiables (always apply)
- Preserve the existing 18 application screens, Flutter architecture (Riverpod + go_router, `client/lib/core` + `client/lib/features`), authentication, Supabase RLS/tenant isolation, and configured AI providers/models (Groq, Gemini, OpenRouter, Supabase Edge `research-synthesizer`, deterministic engine). Never swap providers/models without explicit authorization.
- Preserve all uncommitted user WIP. Inspect `git status`/`git diff` before editing; never reset, stash, or silently revert others' changes.
- No secrets, API keys, user IDs, or personal health data in prompts, logs, cache keys, URLs, or reports. No PHI in shared caches or public requests.
- No fake citations, fabricated research, placeholder production functionality, or invented test results.
- No production DB writes, account deletion, commits, pushes, or deployments without explicit authorization. Stop and escalate for high-risk or ambiguous changes.
- Smallest complete change; reuse existing services/widgets/migrations. Verify empirically (tests/analyze/builds) before claiming success; separate verified facts from assumptions.
- Personal health records stay isolated from shared scientific knowledge. Never weaken RLS/auth/security to make tests pass.

## Verification & output
Routing/context change + captured-request test evidence for standalone vs follow-up scenarios.
