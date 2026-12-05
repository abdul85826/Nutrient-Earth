-- ==============================================================================
-- Migration: 20261203000003_advisor_remediation_and_fk_indexes.sql
-- Description: Remediates remaining live Supabase Performance & Security Advisor
--              findings detected after applying 20261106..20261203000002:
--   1. Indexes the remaining 4 unindexed foreign keys reported by advisor
--      0001_unindexed_foreign_keys:
--        - public.clinical_trials_catalog(source_id)
--        - public.idempotency_keys(user_id)
--        - public.product_identifiers(variant_id)
--        - public.scientific_publications(source_id)
--   2. Adds explicit RLS policies for tables flagged by rls_enabled_no_policy:
--        - public.communication_events
--        - public.communication_suppressions
--        - public.recommendation_dependencies
--        - public.research_questions
--   3. Revokes direct EXECUTE on trigger function
--      public.trg_mark_memory_dependencies_stale() from PUBLIC, anon, and
--      authenticated so PostgREST does not expose trigger RPC invocation.
-- ==============================================================================

-- 1. Cover remaining foreign keys
CREATE INDEX IF NOT EXISTS idx_clinical_trials_source
    ON public.clinical_trials_catalog (source_id);

CREATE INDEX IF NOT EXISTS idx_idempotency_user
    ON public.idempotency_keys (user_id);

CREATE INDEX IF NOT EXISTS idx_product_identifiers_variant
    ON public.product_identifiers (variant_id);

CREATE INDEX IF NOT EXISTS idx_scientific_pub_source
    ON public.scientific_publications (source_id);

-- 2. Explicit RLS policies for tables with RLS enabled and no policies
DROP POLICY IF EXISTS "Users can view own communication events" ON public.communication_events;
DROP POLICY IF EXISTS "Users can insert own communication events" ON public.communication_events;
DROP POLICY IF EXISTS "Service role full access for communication events" ON public.communication_events;

CREATE POLICY "Users can view own communication events"
    ON public.communication_events FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can insert own communication events"
    ON public.communication_events FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Service role full access for communication events"
    ON public.communication_events FOR ALL
    TO service_role
    USING (true)
    WITH CHECK (true);

DROP POLICY IF EXISTS "Service role full access for communication suppressions" ON public.communication_suppressions;
CREATE POLICY "Service role full access for communication suppressions"
    ON public.communication_suppressions FOR ALL
    TO service_role
    USING (true)
    WITH CHECK (true);

DROP POLICY IF EXISTS "Public read for recommendation dependencies" ON public.recommendation_dependencies;
DROP POLICY IF EXISTS "Service role full access for recommendation dependencies" ON public.recommendation_dependencies;
CREATE POLICY "Public read for recommendation dependencies"
    ON public.recommendation_dependencies FOR SELECT
    TO authenticated, anon
    USING (true);

CREATE POLICY "Service role full access for recommendation dependencies"
    ON public.recommendation_dependencies FOR ALL
    TO service_role
    USING (true)
    WITH CHECK (true);

DROP POLICY IF EXISTS "Public read for research questions" ON public.research_questions;
DROP POLICY IF EXISTS "Service role full access for research questions" ON public.research_questions;
CREATE POLICY "Public read for research questions"
    ON public.research_questions FOR SELECT
    TO authenticated, anon
    USING (true);

CREATE POLICY "Service role full access for research questions"
    ON public.research_questions FOR ALL
    TO service_role
    USING (true)
    WITH CHECK (true);

-- 3. Revoke direct API/RPC execution on SECURITY DEFINER trigger function
REVOKE ALL ON FUNCTION public.trg_mark_memory_dependencies_stale() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.trg_mark_memory_dependencies_stale() TO service_role;
