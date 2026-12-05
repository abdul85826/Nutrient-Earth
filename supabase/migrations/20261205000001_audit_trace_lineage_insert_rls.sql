-- ==============================================================================
-- Migration: 20261205000001_audit_trace_lineage_insert_rls.sql
-- Purpose  : Least-privilege client write (INSERT/UPDATE) RLS policies for the
--            authenticated user on forensic traceability, lineage, and
--            reproducible AI execution audit tables. Eliminates 42501 Forbidden
--            on legitimate owner writes while strictly preventing cross-tenant,
--            null-owner, and anonymous writes.
-- ==============================================================================

-- 1. public.forensic_traces — allow actor to update status/end_time/duration on own trace
DROP POLICY IF EXISTS "Users can update own forensic traces" ON public.forensic_traces;
CREATE POLICY "Users can update own forensic traces"
    ON public.forensic_traces
    FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = actor_id)
    WITH CHECK ((SELECT auth.uid()) = actor_id);

-- 2. public.trace_spans — allow authenticated owner of parent trace to insert/upsert spans
DROP POLICY IF EXISTS "Users can insert spans of own traces" ON public.trace_spans;
CREATE POLICY "Users can insert spans of own traces"
    ON public.trace_spans
    FOR INSERT
    TO authenticated
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM public.forensic_traces t
            WHERE t.trace_id = trace_spans.trace_id
              AND t.actor_id = (SELECT auth.uid())
        )
    );

DROP POLICY IF EXISTS "Users can update spans of own traces" ON public.trace_spans;
CREATE POLICY "Users can update spans of own traces"
    ON public.trace_spans
    FOR UPDATE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.forensic_traces t
            WHERE t.trace_id = trace_spans.trace_id
              AND t.actor_id = (SELECT auth.uid())
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM public.forensic_traces t
            WHERE t.trace_id = trace_spans.trace_id
              AND t.actor_id = (SELECT auth.uid())
        )
    );

-- 3. public.knowledge_lineage_nodes — strictly scoped to authenticated owner (user_id = auth.uid())
DROP POLICY IF EXISTS "Users can insert own lineage nodes" ON public.knowledge_lineage_nodes;
CREATE POLICY "Users can insert own lineage nodes"
    ON public.knowledge_lineage_nodes
    FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users can update own lineage nodes" ON public.knowledge_lineage_nodes;
CREATE POLICY "Users can update own lineage nodes"
    ON public.knowledge_lineage_nodes
    FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

-- 4. public.knowledge_lineage_edges — strictly require BOTH source and target nodes owned by caller
DROP POLICY IF EXISTS "Users can insert lineage edges for own nodes" ON public.knowledge_lineage_edges;
CREATE POLICY "Users can insert lineage edges for own nodes"
    ON public.knowledge_lineage_edges
    FOR INSERT
    TO authenticated
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM public.knowledge_lineage_nodes s
            WHERE s.id = knowledge_lineage_edges.source_node_id
              AND s.user_id = (SELECT auth.uid())
        )
        AND EXISTS (
            SELECT 1
            FROM public.knowledge_lineage_nodes t
            WHERE t.id = knowledge_lineage_edges.target_node_id
              AND t.user_id = (SELECT auth.uid())
        )
    );

DROP POLICY IF EXISTS "Users can update lineage edges for own nodes" ON public.knowledge_lineage_edges;
CREATE POLICY "Users can update lineage edges for own nodes"
    ON public.knowledge_lineage_edges
    FOR UPDATE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.knowledge_lineage_nodes s
            WHERE s.id = knowledge_lineage_edges.source_node_id
              AND s.user_id = (SELECT auth.uid())
        )
        AND EXISTS (
            SELECT 1
            FROM public.knowledge_lineage_nodes t
            WHERE t.id = knowledge_lineage_edges.target_node_id
              AND t.user_id = (SELECT auth.uid())
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM public.knowledge_lineage_nodes s
            WHERE s.id = knowledge_lineage_edges.source_node_id
              AND s.user_id = (SELECT auth.uid())
        )
        AND EXISTS (
            SELECT 1
            FROM public.knowledge_lineage_nodes t
            WHERE t.id = knowledge_lineage_edges.target_node_id
              AND t.user_id = (SELECT auth.uid())
        )
    );

-- 5. public.ai_execution_records — strictly scoped to authenticated owner (user_id = auth.uid())
DROP POLICY IF EXISTS "Users can insert own AI execution records" ON public.ai_execution_records;
CREATE POLICY "Users can insert own AI execution records"
    ON public.ai_execution_records
    FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users can update own AI execution records" ON public.ai_execution_records;
CREATE POLICY "Users can update own AI execution records"
    ON public.ai_execution_records
    FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);
