-- ==============================================================================
-- Migration: 20261203000002_postgres_query_and_index_optimization.sql
-- Description: Production PostgreSQL Query, Index, RLS & Function Optimization
--              following Supabase Postgres Best Practices:
--   1. RLS InitPlan Optimization & Policy Consolidation:
--      - Wraps auth.uid() / auth.role() in scalar subselects ((SELECT auth.uid()))
--        to prevent per-row re-evaluation across all remaining tables & storage.
--      - Scopes user-owned RLS policies explicitly TO authenticated.
--      - Removes redundant multiple permissive SELECT policies alongside FOR ALL.
--      - Tightens app_installations USING (true) policy leak while preserving
--        anonymous device registration & authenticated claiming.
--   2. Missing Foreign Key, Composite, Partial & Covering Indexes:
--      - Adds indexes for unindexed FK constraints to prevent sequential scans
--        on JOINs and parent UPDATE/DELETE CASCADE/RESTRICT checks.
--      - Adds composite/partial/covering indexes aligned with active app queries
--        (health sync dedup, notifications inbox, bitemporal queries, chat hits).
--      - Drops superseded/duplicate GIN & B-tree indexes to cut write overhead.
--   3. Full-Text Search, Trigram & pgvector HNSW Optimization:
--      - Adds pg_trgm GIN indexes for food catalog ILIKE/trigram search.
--      - Rebuilds evidence_chunks HNSW & FTS indexes as partial active indexes
--        (WHERE is_retracted = false) and replaces linear similarity() predicates
--        in search_user_conversations with index-backed GIN trigram & @> checks.
--   4. SECURITY DEFINER Hardening & Search Path Isolation:
--      - Pins explicit immutable search_path and schema qualifications on legacy
--        RPCs and triggers, plus adds graph cycle & tenant ownership guards.
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. RLS InitPlan Optimization, Role Scoping & Duplicate Policy Consolidation
-- ------------------------------------------------------------------------------

-- 1a. public.profiles (20261020000001 & 20261026000001 used bare auth.uid())
DROP POLICY IF EXISTS "Users can view own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can insert own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can update own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can delete own profile" ON public.profiles;

CREATE POLICY "Users can view own profile"
    ON public.profiles FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can insert own profile"
    ON public.profiles FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update own profile"
    ON public.profiles FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can delete own profile"
    ON public.profiles FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

-- 1b. public.health_measurements (20261026000001 used bare auth.uid())
DROP POLICY IF EXISTS "Users can view own health measurements" ON public.health_measurements;
DROP POLICY IF EXISTS "Users can insert own health measurements" ON public.health_measurements;
DROP POLICY IF EXISTS "Users can update own health measurements" ON public.health_measurements;
DROP POLICY IF EXISTS "Users can delete own health measurements" ON public.health_measurements;

CREATE POLICY "Users can view own health measurements"
    ON public.health_measurements FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can insert own health measurements"
    ON public.health_measurements FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update own health measurements"
    ON public.health_measurements FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can delete own health measurements"
    ON public.health_measurements FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

-- 1c. public.health_reports (20261026000001 used bare auth.uid())
DROP POLICY IF EXISTS "Users can view own health reports" ON public.health_reports;
DROP POLICY IF EXISTS "Users can insert own health reports" ON public.health_reports;
DROP POLICY IF EXISTS "Users can update own health reports" ON public.health_reports;
DROP POLICY IF EXISTS "Users can delete own health reports" ON public.health_reports;

CREATE POLICY "Users can view own health reports"
    ON public.health_reports FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can insert own health reports"
    ON public.health_reports FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update own health reports"
    ON public.health_reports FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can delete own health reports"
    ON public.health_reports FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

-- 1d. storage.objects health-reports bucket (safely handle restricted shadow roles)
DO $$
BEGIN
    DROP POLICY IF EXISTS "Users can upload their own reports" ON storage.objects;
    DROP POLICY IF EXISTS "Users can view their own reports" ON storage.objects;
    DROP POLICY IF EXISTS "Users can update their own reports" ON storage.objects;
    DROP POLICY IF EXISTS "Users can delete their own reports" ON storage.objects;

    CREATE POLICY "Users can upload their own reports"
        ON storage.objects FOR INSERT
        TO authenticated
        WITH CHECK (
            bucket_id = 'health-reports'
            AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
        );

    CREATE POLICY "Users can view their own reports"
        ON storage.objects FOR SELECT
        TO authenticated
        USING (
            bucket_id = 'health-reports'
            AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
        );

    CREATE POLICY "Users can update their own reports"
        ON storage.objects FOR UPDATE
        TO authenticated
        USING (
            bucket_id = 'health-reports'
            AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
        )
        WITH CHECK (
            bucket_id = 'health-reports'
            AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
        );

    CREATE POLICY "Users can delete their own reports"
        ON storage.objects FOR DELETE
        TO authenticated
        USING (
            bucket_id = 'health-reports'
            AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
        );
EXCEPTION
    WHEN insufficient_privilege THEN
        RAISE NOTICE 'Skipping storage.objects policy recreation due to insufficient privilege.';
END $$;

-- 1e. public.user_daily_tasks (20261104000001 used bare auth.uid())
DROP POLICY IF EXISTS "Users can view their own daily tasks" ON public.user_daily_tasks;
DROP POLICY IF EXISTS "Users can insert their own daily tasks" ON public.user_daily_tasks;
DROP POLICY IF EXISTS "Users can update their own daily tasks" ON public.user_daily_tasks;
DROP POLICY IF EXISTS "Users can delete their own daily tasks" ON public.user_daily_tasks;

CREATE POLICY "Users can view their own daily tasks"
    ON public.user_daily_tasks FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can insert their own daily tasks"
    ON public.user_daily_tasks FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update their own daily tasks"
    ON public.user_daily_tasks FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can delete their own daily tasks"
    ON public.user_daily_tasks FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

-- 1f. public.user_activity_events & public.user_streaks (20261117000002)
DROP POLICY IF EXISTS "Users can access own activity events" ON public.user_activity_events;
DROP POLICY IF EXISTS "Users can view own activity events" ON public.user_activity_events;
DROP POLICY IF EXISTS "Users can insert own activity events" ON public.user_activity_events;

CREATE POLICY "Users can view own activity events"
    ON public.user_activity_events FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can insert own activity events"
    ON public.user_activity_events FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users can access own streaks" ON public.user_streaks;
DROP POLICY IF EXISTS "Users can view own streaks" ON public.user_streaks;
DROP POLICY IF EXISTS "Users can insert own streaks" ON public.user_streaks;
DROP POLICY IF EXISTS "Users can update own streaks" ON public.user_streaks;

CREATE POLICY "Users can view own streaks"
    ON public.user_streaks FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can insert own streaks"
    ON public.user_streaks FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update own streaks"
    ON public.user_streaks FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

-- 1g. Consolidate overlapping SELECT + FOR ALL policies (20261117000003)
DROP POLICY IF EXISTS "Users can manage own consents" ON public.user_consents;
DROP POLICY IF EXISTS "Users can insert own consents" ON public.user_consents;
DROP POLICY IF EXISTS "Users can update own consents" ON public.user_consents;
DROP POLICY IF EXISTS "Users can delete own consents" ON public.user_consents;

CREATE POLICY "Users can insert own consents"
    ON public.user_consents FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update own consents"
    ON public.user_consents FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can delete own consents"
    ON public.user_consents FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users can manage own baselines" ON public.personal_baselines;
DROP POLICY IF EXISTS "Users can insert own baselines" ON public.personal_baselines;
DROP POLICY IF EXISTS "Users can update own baselines" ON public.personal_baselines;
DROP POLICY IF EXISTS "Users can delete own baselines" ON public.personal_baselines;

CREATE POLICY "Users can insert own baselines"
    ON public.personal_baselines FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update own baselines"
    ON public.personal_baselines FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can delete own baselines"
    ON public.personal_baselines FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users can manage own state snapshots" ON public.personal_state_snapshots;
DROP POLICY IF EXISTS "Users can insert own state snapshots" ON public.personal_state_snapshots;
DROP POLICY IF EXISTS "Users can update own state snapshots" ON public.personal_state_snapshots;
DROP POLICY IF EXISTS "Users can delete own state snapshots" ON public.personal_state_snapshots;

CREATE POLICY "Users can insert own state snapshots"
    ON public.personal_state_snapshots FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can update own state snapshots"
    ON public.personal_state_snapshots FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users can delete own state snapshots"
    ON public.personal_state_snapshots FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

-- 1h. Product verification & multimodal tables (20261118000003 used bare auth.uid())
DROP POLICY IF EXISTS "Users read own content ingestions" ON public.content_ingestion_records;
DROP POLICY IF EXISTS "Users insert own content ingestions" ON public.content_ingestion_records;

CREATE POLICY "Users read own content ingestions"
    ON public.content_ingestion_records FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id OR user_id IS NULL);

CREATE POLICY "Users insert own content ingestions"
    ON public.content_ingestion_records FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id OR user_id IS NULL);

DROP POLICY IF EXISTS "Users read own video records" ON public.video_understanding_records;

CREATE POLICY "Users read own video records"
    ON public.video_understanding_records FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.content_ingestion_records r
            WHERE r.id = video_understanding_records.ingestion_id
              AND (r.user_id = (SELECT auth.uid()) OR r.user_id IS NULL)
        )
    );

DROP POLICY IF EXISTS "Users read own recommendations" ON public.recommendation_decisions;
DROP POLICY IF EXISTS "Users insert own recommendations" ON public.recommendation_decisions;

CREATE POLICY "Users read own recommendations"
    ON public.recommendation_decisions FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users insert own recommendations"
    ON public.recommendation_decisions FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users read own feedback" ON public.user_product_feedback;
DROP POLICY IF EXISTS "Users insert own feedback" ON public.user_product_feedback;

CREATE POLICY "Users read own feedback"
    ON public.user_product_feedback FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users insert own feedback"
    ON public.user_product_feedback FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

-- 1i. Lifecycle, Communication & Notifications tables (20261118000005)
-- Fix app_installations FOR ALL USING (true) leak + wrap auth.uid()
DROP POLICY IF EXISTS "Users read own installations" ON public.app_installations;
DROP POLICY IF EXISTS "Users insert/update own installations" ON public.app_installations;
DROP POLICY IF EXISTS "Users insert own or anonymous installations" ON public.app_installations;
DROP POLICY IF EXISTS "Users update own installations" ON public.app_installations;
DROP POLICY IF EXISTS "Anon update unclaimed installation" ON public.app_installations;
DROP POLICY IF EXISTS "Users delete own installations" ON public.app_installations;

CREATE POLICY "Users read own installations"
    ON public.app_installations FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Users insert own or anonymous installations"
    ON public.app_installations FOR INSERT
    TO authenticated, anon
    WITH CHECK ((SELECT auth.uid()) = user_id OR user_id IS NULL);

CREATE POLICY "Users update own installations"
    ON public.app_installations FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id OR user_id IS NULL)
    WITH CHECK ((SELECT auth.uid()) = user_id OR user_id IS NULL);

CREATE POLICY "Anon update unclaimed installation"
    ON public.app_installations FOR UPDATE
    TO anon
    USING (user_id IS NULL)
    WITH CHECK (user_id IS NULL);

CREATE POLICY "Users delete own installations"
    ON public.app_installations FOR DELETE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users manage own preferences" ON public.communication_preferences;
CREATE POLICY "Users manage own preferences"
    ON public.communication_preferences FOR ALL
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users manage own in-app notifications" ON public.in_app_notifications;
CREATE POLICY "Users manage own in-app notifications"
    ON public.in_app_notifications FOR ALL
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users manage deletion requests" ON public.account_deletion_requests;
CREATE POLICY "Users manage deletion requests"
    ON public.account_deletion_requests FOR ALL
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

-- ------------------------------------------------------------------------------
-- 2. Missing Foreign Key, Composite, Covering & Partial Indexes
-- ------------------------------------------------------------------------------

-- User-scoped clinical, sync, chat & memory tables
CREATE INDEX IF NOT EXISTS idx_health_reports_user_uploaded
    ON public.health_reports (user_id, uploaded_at DESC);

-- Replace partial unique indexes on personal_observations with standard NULLS DISTINCT
-- unique indexes so PostgREST onConflict upserts resolve without 42P10 errors.
DROP INDEX IF EXISTS public.idx_personal_obs_external_dedup;
CREATE UNIQUE INDEX IF NOT EXISTS idx_personal_obs_external_dedup
    ON public.personal_observations (user_id, source_provider, external_record_id);

DROP INDEX IF EXISTS public.idx_personal_obs_idempotency;
CREATE UNIQUE INDEX IF NOT EXISTS idx_personal_obs_idempotency
    ON public.personal_observations (user_id, idempotency_key);

CREATE INDEX IF NOT EXISTS idx_health_measurements_user_recorded_at
    ON public.health_measurements (user_id, recorded_at DESC)
    INCLUDE (source_platform, external_record_id);

CREATE INDEX IF NOT EXISTS idx_ai_messages_attached_report
    ON public.ai_messages (attached_report_id);

CREATE INDEX IF NOT EXISTS idx_provenance_conversation_user
    ON public.research_provenance_manifests (conversation_id, user_id);

CREATE INDEX IF NOT EXISTS idx_ai_messages_user_conv_created
    ON public.ai_messages (user_id, conversation_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_biomarker_observations_superseded
    ON public.biomarker_observations (superseded_by_id)
    WHERE superseded_by_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_bitemporal_versions_user_system_time
    ON public.bitemporal_fact_versions (user_id, recorded_at, superseded_at);

CREATE INDEX IF NOT EXISTS idx_bitemporal_versions_fact_version
    ON public.bitemporal_fact_versions (fact_id, version_number DESC);

CREATE INDEX IF NOT EXISTS idx_memory_deps_source_fact_active
    ON public.memory_dependencies (source_fact_id, dependent_entity_id)
    WHERE recomputation_status = 'valid';

CREATE INDEX IF NOT EXISTS idx_memory_deps_source_fact_dep
    ON public.memory_dependencies (source_fact_id, dependent_entity_id);

CREATE INDEX IF NOT EXISTS idx_memory_deps_source_version
    ON public.memory_dependencies (source_version_id)
    WHERE source_version_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_memory_events_version
    ON public.memory_lifecycle_events (version_id)
    WHERE version_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_memory_events_actor
    ON public.memory_lifecycle_events (actor_id)
    WHERE actor_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_ai_exec_user_created
    ON public.ai_execution_records (user_id, created_at DESC)
    WHERE user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_reading_sessions_article
    ON public.article_reading_sessions (article_id);

-- Product verification & feedback FKs
CREATE INDEX IF NOT EXISTS idx_product_assessments_formulation
    ON public.product_multidimensional_assessments (formulation_id);

CREATE INDEX IF NOT EXISTS idx_user_feedback_product
    ON public.user_product_feedback (product_id)
    WHERE product_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_user_feedback_assessment
    ON public.user_product_feedback (assessment_id)
    WHERE assessment_id IS NOT NULL;

-- Scientific knowledge graph, evidence integrity & food catalog FKs
CREATE INDEX IF NOT EXISTS idx_scientific_claims_publication
    ON public.scientific_claims (publication_id)
    WHERE publication_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_scientific_claims_crawled_doc
    ON public.scientific_claims (crawled_doc_id)
    WHERE crawled_doc_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_claim_contradictions_primary
    ON public.claim_contradictions (primary_claim_id);

CREATE INDEX IF NOT EXISTS idx_claim_contradictions_conflicting
    ON public.claim_contradictions (conflicting_claim_id);

CREATE INDEX IF NOT EXISTS idx_nutrient_transformations_op
    ON public.nutrient_transformation_rules (operation_id);

CREATE INDEX IF NOT EXISTS idx_botanical_herbs_monograph_source
    ON public.botanical_herbs (monograph_source_id)
    WHERE monograph_source_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_plant_compounds_provenance
    ON public.plant_compounds (provenance_source_id);

CREATE INDEX IF NOT EXISTS idx_compound_targets_source
    ON public.compound_targets (source_id);

CREATE INDEX IF NOT EXISTS idx_food_composition_source
    ON public.food_composition_items (source_id);

CREATE INDEX IF NOT EXISTS idx_safety_evidence_source
    ON public.safety_evidence_records (source_id);

CREATE INDEX IF NOT EXISTS idx_genetics_source
    ON public.genetics_records (source_id);

CREATE INDEX IF NOT EXISTS idx_grade_assessments_question
    ON public.evidence_assessments_grade (question_id)
    WHERE question_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_rec_deps_supporting_claim
    ON public.recommendation_dependencies (supporting_claim_id);

CREATE INDEX IF NOT EXISTS idx_rec_deps_identifier
    ON public.recommendation_dependencies (recommendation_identifier);

CREATE INDEX IF NOT EXISTS idx_change_events_publication
    ON public.knowledge_change_events (publication_id)
    WHERE publication_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_editorial_articles_claim
    ON public.scientific_editorial_articles (claim_id)
    WHERE claim_id IS NOT NULL;

-- Blockchain audit & communication FKs + inbox/release hot indexes
CREATE INDEX IF NOT EXISTS idx_batches_chain_protocol
    ON public.blockchain_batches (chain_id, protocol_version);

CREATE INDEX IF NOT EXISTS idx_batches_protocol
    ON public.blockchain_batches (protocol_version);

CREATE INDEX IF NOT EXISTS idx_tx_chain
    ON public.blockchain_transactions (chain_id);

CREATE INDEX IF NOT EXISTS idx_verification_logs_commitment
    ON public.verification_audit_logs (commitment_id)
    WHERE commitment_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_comm_events_installation
    ON public.communication_events (installation_id)
    WHERE installation_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_in_app_user_active_created
    ON public.in_app_notifications (user_id, created_at DESC)
    WHERE is_archived = false;

CREATE INDEX IF NOT EXISTS idx_in_app_user_unread
    ON public.in_app_notifications (user_id, created_at DESC)
    WHERE is_archived = false AND is_read = false;

CREATE INDEX IF NOT EXISTS idx_release_platform_build
    ON public.app_release_metadata (platform, build_number DESC)
    WHERE is_active = true;

-- Drop redundant/superseded indexes to reduce write amplification
DROP INDEX IF EXISTS public.idx_fts_ai_conversations_title;
DROP INDEX IF EXISTS public.idx_fts_ai_messages_content;
DROP INDEX IF EXISTS public.ai_conversations_user_id_idx;
DROP INDEX IF EXISTS public.idx_in_app_user;
DROP INDEX IF EXISTS public.idx_in_app_read;

-- ------------------------------------------------------------------------------
-- 3. Trigram Food Search & Partial HNSW / FTS Vector Indexes
-- ------------------------------------------------------------------------------

-- Enables GIN index scan for ILIKE '%query%' and similarity lookups on food catalogs
CREATE INDEX IF NOT EXISTS idx_food_ref_name_trgm
    ON public.food_reference_catalog USING GIN (food_name extensions.gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_food_comp_name_trgm
    ON public.food_composition_items USING GIN (food_name extensions.gin_trgm_ops);

-- Create partial HNSW, partial FTS, and partial retracted index on evidence_chunks
-- before dropping the unfiltered equivalents (zero-downtime index swap pattern)
CREATE INDEX IF NOT EXISTS idx_evidence_chunks_hnsw_active
    ON public.evidence_chunks
    USING hnsw (embedding extensions.vector_cosine_ops)
    WITH (m = 16, ef_construction = 64)
    WHERE is_retracted = false AND embedding IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_evidence_chunks_fts_active
    ON public.evidence_chunks
    USING gin (to_tsvector('english', chunk_content))
    WHERE is_retracted = false;

CREATE INDEX IF NOT EXISTS idx_evidence_chunks_retracted_true
    ON public.evidence_chunks (id)
    WHERE is_retracted = true;

DROP INDEX IF EXISTS public.idx_evidence_chunks_hnsw;
DROP INDEX IF EXISTS public.idx_evidence_chunks_fts;
DROP INDEX IF EXISTS public.idx_evidence_chunks_retracted;

-- ------------------------------------------------------------------------------
-- 4. RPC & Trigger Optimization + Security Search Path Hardening
-- ------------------------------------------------------------------------------

-- 4a. Hybrid Vector + FTS RRF search:
-- Uses inner subquery ORDER BY <=> LIMIT N so planner uses HNSW partial index cleanly,
-- parses tsquery once into a local variable, and clamps bounds safely.
CREATE OR REPLACE FUNCTION public.match_evidence_rrf(
    query_text TEXT,
    query_embedding extensions.vector(1536),
    match_count INT DEFAULT 5,
    rrf_k INT DEFAULT 60
)
RETURNS TABLE (
    id UUID,
    pmid TEXT,
    doi TEXT,
    title TEXT,
    authors_or_journal TEXT,
    publication_year INT,
    study_design TEXT,
    evidence_grade TEXT,
    chunk_content TEXT,
    is_retracted BOOLEAN,
    combined_score FLOAT8
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_match_count INT := LEAST(GREATEST(COALESCE(match_count, 5), 1), 50);
    v_rrf_k INT := GREATEST(COALESCE(rrf_k, 60), 1);
    v_clean_query TEXT := pg_catalog.btrim(COALESCE(query_text, ''));
    v_tsquery PG_CATALOG.TSQUERY;
BEGIN
    IF v_clean_query <> '' THEN
        v_tsquery := pg_catalog.plainto_tsquery('pg_catalog.english', v_clean_query);
        IF v_tsquery::text = '' THEN
            v_tsquery := NULL;
        END IF;
    END IF;

    RETURN QUERY
    WITH vector_matches AS (
        SELECT
            sub.id,
            pg_catalog.row_number() OVER () AS rank_vec
        FROM (
            SELECT ec.id
            FROM public.evidence_chunks ec
            WHERE query_embedding IS NOT NULL
              AND ec.is_retracted = false
              AND ec.embedding IS NOT NULL
            ORDER BY ec.embedding OPERATOR(extensions.<=>) query_embedding ASC
            LIMIT (v_match_count * 3)
        ) sub
    ),
    fts_matches AS (
        SELECT
            sub.id,
            pg_catalog.row_number() OVER () AS rank_fts
        FROM (
            SELECT ec.id
            FROM public.evidence_chunks ec
            WHERE v_tsquery IS NOT NULL
              AND ec.is_retracted = false
              AND pg_catalog.to_tsvector('pg_catalog.english', ec.chunk_content) @@ v_tsquery
            ORDER BY pg_catalog.ts_rank_cd(
                pg_catalog.to_tsvector('pg_catalog.english', ec.chunk_content),
                v_tsquery
            ) DESC
            LIMIT (v_match_count * 3)
        ) sub
    ),
    fused_scores AS (
        SELECT
            COALESCE(v.id, f.id) AS chunk_id,
            (
                COALESCE(1.0 / (v_rrf_k + v.rank_vec), 0.0)
                + COALESCE(1.0 / (v_rrf_k + f.rank_fts), 0.0)
            )::FLOAT8 AS rrf_score
        FROM vector_matches v
        FULL OUTER JOIN fts_matches f ON v.id = f.id
    )
    SELECT
        ec.id,
        ec.pmid,
        ec.doi,
        ec.title,
        ec.authors_or_journal,
        ec.publication_year,
        ec.study_design,
        ec.evidence_grade,
        ec.chunk_content,
        ec.is_retracted,
        fs.rrf_score AS combined_score
    FROM fused_scores fs
    JOIN public.evidence_chunks ec ON ec.id = fs.chunk_id
    ORDER BY fs.rrf_score DESC
    LIMIT v_match_count;
END;
$$;

-- 4b. Scoped Conversation Search RPC:
-- Replaces unindexable similarity(LEFT(...)) > threshold predicates with
-- GIN-indexed trigram % operator + GIN-indexed array @> containment check.
CREATE OR REPLACE FUNCTION public.search_user_conversations(
    p_query TEXT,
    p_include_archived BOOLEAN DEFAULT false,
    p_category TEXT DEFAULT NULL,
    p_limit INT DEFAULT 20,
    p_offset INT DEFAULT 0
)
RETURNS TABLE (
    conversation_id UUID,
    title TEXT,
    categories TEXT[],
    is_pinned BOOLEAN,
    is_archived BOOLEAN,
    updated_at TIMESTAMPTZ,
    matched_snippet TEXT,
    matched_message_id UUID,
    matched_source TEXT,
    relevance_score DOUBLE PRECISION
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_clean TEXT := pg_catalog.btrim(COALESCE(p_query, ''));
    v_like TEXT;
    v_tsquery PG_CATALOG.TSQUERY;
    v_safe_limit INT := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100);
    v_safe_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
    IF v_uid IS NULL OR v_clean = '' THEN
        RETURN;
    END IF;

    v_like := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(v_clean, '\', '\\'), '%', '\%'), '_', '\_') || '%';
    v_tsquery := pg_catalog.websearch_to_tsquery('pg_catalog.english', v_clean);
    IF v_tsquery::text = '' THEN
        v_tsquery := NULL;
    END IF;

    RETURN QUERY
    WITH message_hits AS (
        SELECT DISTINCT ON (m.conversation_id)
            m.conversation_id,
            m.id AS message_id,
            CASE
                WHEN v_tsquery IS NOT NULL THEN
                    COALESCE(
                        NULLIF(pg_catalog.ts_headline(
                            'pg_catalog.english',
                            m.content,
                            v_tsquery,
                            'MaxWords=22, MinWords=6, ShortWord=2, MaxFragments=1, StartSel=, StopSel='
                        ), ''),
                        pg_catalog.left(pg_catalog.regexp_replace(m.content, '\s+', ' ', 'g'), 160)
                    )
                ELSE
                    pg_catalog.left(pg_catalog.regexp_replace(m.content, '\s+', ' ', 'g'), 160)
            END AS snippet,
            (
                CASE WHEN m.content ILIKE v_like ESCAPE '\' THEN 50.0 ELSE 0.0 END
                + CASE WHEN v_tsquery IS NOT NULL THEN COALESCE(pg_catalog.ts_rank_cd(m.content_tsv, v_tsquery), 0.0) * 20.0 ELSE 0.0 END
                + COALESCE(extensions.similarity(pg_catalog.left(m.content, 500), v_clean), 0.0) * 10.0
            )::DOUBLE PRECISION AS msg_score
        FROM public.ai_messages m
        WHERE m.user_id = v_uid
          AND (
              (v_tsquery IS NOT NULL AND m.content_tsv @@ v_tsquery)
              OR m.content ILIKE v_like ESCAPE '\'
              OR (pg_catalog.length(v_clean) >= 3 AND m.content OPERATOR(extensions.%) v_clean)
          )
        ORDER BY m.conversation_id, msg_score DESC, m.created_at DESC
    )
    SELECT
        c.id AS conversation_id,
        c.title,
        c.categories,
        c.is_pinned,
        c.is_archived,
        c.updated_at,
        COALESCE(
            mh.snippet,
            c.last_message_preview,
            c.title
        ) AS matched_snippet,
        mh.message_id AS matched_message_id,
        CASE
            WHEN pg_catalog.lower(c.title) = pg_catalog.lower(v_clean) THEN 'exact_title'
            WHEN c.title ILIKE v_like ESCAPE '\' THEN 'title_phrase'
            WHEN mh.message_id IS NOT NULL THEN 'message_content'
            WHEN EXISTS (
                SELECT 1 FROM pg_catalog.unnest(c.categories) cat WHERE cat ILIKE v_like ESCAPE '\'
            ) THEN 'category'
            ELSE 'partial_match'
        END AS matched_source,
        (
            CASE WHEN pg_catalog.lower(c.title) = pg_catalog.lower(v_clean) THEN 100.0 ELSE 0.0 END
            + CASE WHEN c.title ILIKE v_like ESCAPE '\' THEN 75.0 ELSE 0.0 END
            + CASE WHEN v_tsquery IS NOT NULL THEN COALESCE(pg_catalog.ts_rank_cd(c.title_tsv, v_tsquery), 0.0) * 30.0 ELSE 0.0 END
            + COALESCE(mh.msg_score, 0.0)
            + COALESCE(extensions.similarity(c.title, v_clean), 0.0) * 15.0
            + CASE WHEN EXISTS (
                SELECT 1 FROM pg_catalog.unnest(c.categories) cat WHERE cat ILIKE v_like ESCAPE '\'
              ) THEN 8.0 ELSE 0.0 END
        )::DOUBLE PRECISION AS relevance_score
    FROM public.ai_conversations c
    LEFT JOIN message_hits mh ON mh.conversation_id = c.id
    WHERE c.user_id = v_uid
      AND (p_include_archived OR c.is_archived = false)
      AND (p_category IS NULL OR c.categories @> ARRAY[p_category])
      AND (
          (v_tsquery IS NOT NULL AND c.title_tsv @@ v_tsquery)
          OR c.title ILIKE v_like ESCAPE '\'
          OR (pg_catalog.length(v_clean) >= 3 AND c.title OPERATOR(extensions.%) v_clean)
          OR mh.message_id IS NOT NULL
          OR EXISTS (
              SELECT 1 FROM pg_catalog.unnest(c.categories) cat WHERE cat ILIKE v_like ESCAPE '\'
          )
      )
    ORDER BY
        relevance_score DESC,
        c.is_pinned DESC,
        c.updated_at DESC
    LIMIT v_safe_limit
    OFFSET v_safe_offset;
END;
$$;

-- 4c. Trigger & SECURITY DEFINER Search Path / Auth Hardening
CREATE OR REPLACE FUNCTION public.handle_updated_at_column()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at = pg_catalog.now();
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_health_sync_state_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at = pg_catalog.now();
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_avatar(
    p_skin_tone TEXT,
    p_avatar_config JSONB DEFAULT '{}'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID := (SELECT auth.uid());
    v_result JSONB;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    UPDATE public.profiles AS p
    SET
        has_avatar = TRUE,
        skin_tone = p_skin_tone,
        avatar_config = COALESCE(p_avatar_config, '{}'::jsonb),
        updated_at = pg_catalog.now()
    WHERE p.user_id = v_user_id
    RETURNING pg_catalog.to_jsonb(p.*) INTO v_result;

    RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_bitemporal_fact(
    p_user_id UUID,
    p_category TEXT,
    p_fact_key TEXT,
    p_title TEXT,
    p_fact_value JSONB,
    p_valid_from TIMESTAMPTZ,
    p_valid_to TIMESTAMPTZ DEFAULT NULL,
    p_provenance TEXT DEFAULT 'user_explicit',
    p_confidence NUMERIC DEFAULT 1.00,
    p_verification_status TEXT DEFAULT 'user_confirmed',
    p_source_reference JSONB DEFAULT NULL,
    p_change_reason TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_fact_id UUID;
    v_next_version INT;
    v_now TIMESTAMPTZ := pg_catalog.timezone('utc'::text, pg_catalog.now());
BEGIN
    IF v_uid IS NULL OR v_uid <> p_user_id THEN
        RAISE EXCEPTION 'Access denied. You can only record facts for your own profile.';
    END IF;

    INSERT INTO public.bitemporal_personal_facts (
        user_id, category, fact_key, title, current_value, is_active, updated_at
    )
    VALUES (
        p_user_id, p_category, p_fact_key, p_title, p_fact_value, true, v_now
    )
    ON CONFLICT (user_id, category, fact_key)
    DO UPDATE SET
        title = EXCLUDED.title,
        current_value = EXCLUDED.current_value,
        is_active = true,
        updated_at = v_now
    RETURNING id INTO v_fact_id;

    -- Uses idx_bitemporal_versions_fact_version for O(1) max lookup
    SELECT COALESCE(version_number, 0) + 1
    INTO v_next_version
    FROM public.bitemporal_fact_versions
    WHERE fact_id = v_fact_id
    ORDER BY version_number DESC
    LIMIT 1;

    IF v_next_version IS NULL THEN
        v_next_version := 1;
    END IF;

    UPDATE public.bitemporal_fact_versions
    SET superseded_at = v_now
    WHERE fact_id = v_fact_id
      AND superseded_at IS NULL
      AND (
          (p_valid_to IS NULL AND (valid_to IS NULL OR valid_to >= p_valid_from))
          OR
          (p_valid_to IS NOT NULL AND valid_from <= p_valid_to AND (valid_to IS NULL OR valid_to >= p_valid_from))
      );

    INSERT INTO public.bitemporal_fact_versions (
        fact_id,
        user_id,
        version_number,
        fact_value,
        valid_from,
        valid_to,
        recorded_at,
        superseded_at,
        confidence,
        provenance,
        source_reference,
        verification_status,
        change_reason
    )
    VALUES (
        v_fact_id,
        p_user_id,
        v_next_version,
        p_fact_value,
        p_valid_from,
        p_valid_to,
        v_now,
        NULL,
        p_confidence,
        p_provenance,
        p_source_reference,
        p_verification_status,
        p_change_reason
    );

    RETURN v_fact_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_reading_telemetry(
    p_user_id UUID,
    p_article_id UUID,
    p_dwell_delta_seconds INT,
    p_audio_delta_seconds INT,
    p_scroll_depth NUMERIC
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_session_id UUID;
    v_total_dwell INT;
    v_total_audio INT;
    v_max_scroll NUMERIC;
    v_is_verified BOOLEAN;
    v_now TIMESTAMPTZ := pg_catalog.timezone('utc'::text, pg_catalog.now());
BEGIN
    IF v_uid IS NULL OR v_uid <> p_user_id THEN
        RAISE EXCEPTION 'Access denied. You can only record reading telemetry for yourself.';
    END IF;

    INSERT INTO public.article_reading_sessions (
        user_id, article_id, dwell_time_seconds, audio_listen_seconds, scroll_depth_percent, updated_at
    )
    VALUES (
        p_user_id, p_article_id, GREATEST(0, p_dwell_delta_seconds), GREATEST(0, p_audio_delta_seconds), p_scroll_depth, v_now
    )
    ON CONFLICT (user_id, article_id)
    DO UPDATE SET
        dwell_time_seconds = public.article_reading_sessions.dwell_time_seconds + GREATEST(0, p_dwell_delta_seconds),
        audio_listen_seconds = public.article_reading_sessions.audio_listen_seconds + GREATEST(0, p_audio_delta_seconds),
        scroll_depth_percent = GREATEST(public.article_reading_sessions.scroll_depth_percent, p_scroll_depth),
        updated_at = v_now
    RETURNING id, dwell_time_seconds, audio_listen_seconds, scroll_depth_percent, is_verified_read
    INTO v_session_id, v_total_dwell, v_total_audio, v_max_scroll, v_is_verified;

    IF NOT v_is_verified AND (v_total_dwell >= 60 OR v_total_audio >= 60) THEN
        UPDATE public.article_reading_sessions
        SET is_verified_read = true,
            verified_at = v_now
        WHERE id = v_session_id;

        v_is_verified := true;
    END IF;

    RETURN pg_catalog.jsonb_build_object(
        'session_id', v_session_id,
        'dwell_time_seconds', v_total_dwell,
        'audio_listen_seconds', v_total_audio,
        'scroll_depth_percent', v_max_scroll,
        'is_verified_read', v_is_verified,
        'remaining_seconds_for_verification', GREATEST(0, 60 - v_total_dwell)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.adapt_movement_task_for_environment(
    p_task_id UUID,
    p_user_id UUID,
    p_is_weather_adverse BOOLEAN,
    p_air_quality_index INT,
    p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_task RECORD;
BEGIN
    IF v_uid IS NULL OR v_uid <> p_user_id THEN
        RAISE EXCEPTION 'Access denied. You can only adapt tasks for yourself.';
    END IF;

    SELECT * INTO v_task
    FROM public.movement_tasks
    WHERE id = p_task_id AND user_id = p_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Movement task not found.';
    END IF;

    IF v_task.is_outdoor_dependent AND (p_is_weather_adverse OR p_air_quality_index > 100) THEN
        UPDATE public.movement_tasks
        SET title = COALESCE(v_task.indoor_alternative_title, v_task.title || ' (Indoor Adaptation)'),
            description = COALESCE(v_task.indoor_alternative_description, v_task.description),
            adaptation_reason = p_reason,
            updated_at = pg_catalog.timezone('utc'::text, pg_catalog.now())
        WHERE id = p_task_id;
    END IF;

    RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_downstream_impact(p_root_node_id UUID, p_max_depth INT DEFAULT 5)
RETURNS TABLE (
    depth INT,
    node_id UUID,
    node_type TEXT,
    entity_id TEXT,
    entity_table TEXT,
    relationship_type TEXT
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
    WITH RECURSIVE impact_tree AS (
        SELECT
            1 AS depth,
            e.target_node_id AS node_id,
            n.node_type,
            n.entity_id,
            n.entity_table,
            e.relationship_type,
            ARRAY[p_root_node_id, e.target_node_id] AS visited_path
        FROM public.knowledge_lineage_edges e
        JOIN public.knowledge_lineage_nodes root ON root.id = p_root_node_id
        JOIN public.knowledge_lineage_nodes n ON n.id = e.target_node_id
        WHERE e.source_node_id = p_root_node_id
          AND (root.user_id = (SELECT auth.uid()) OR root.user_id IS NULL OR (SELECT auth.role()) = 'service_role')
          AND (n.user_id = (SELECT auth.uid()) OR n.user_id IS NULL OR (SELECT auth.role()) = 'service_role')

        UNION ALL

        SELECT
            it.depth + 1,
            e.target_node_id AS node_id,
            n.node_type,
            n.entity_id,
            n.entity_table,
            e.relationship_type,
            it.visited_path || e.target_node_id
        FROM impact_tree it
        JOIN public.knowledge_lineage_edges e ON e.source_node_id = it.node_id
        JOIN public.knowledge_lineage_nodes n ON n.id = e.target_node_id
        WHERE it.depth < LEAST(GREATEST(COALESCE(p_max_depth, 5), 1), 10)
          AND NOT (e.target_node_id = ANY(it.visited_path))
          AND (n.user_id = (SELECT auth.uid()) OR n.user_id IS NULL OR (SELECT auth.role()) = 'service_role')
    )
    SELECT DISTINCT ON (node_id)
        depth, node_id, node_type, entity_id, entity_table, relationship_type
    FROM impact_tree
    ORDER BY node_id, depth;
$$;

CREATE OR REPLACE FUNCTION public.trg_mark_memory_dependencies_stale()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    UPDATE public.memory_dependencies
    SET recomputation_status = 'stale_pending_recompute',
        invalidation_reason = 'Upstream fact superseded or corrected by event: ' || NEW.event_type,
        stale_at = pg_catalog.timezone('utc'::text, pg_catalog.now())
    WHERE source_fact_id = NEW.fact_id
      AND recomputation_status = 'valid';
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_qualifying_activity(
    p_event_type TEXT,
    p_local_date DATE,
    p_timezone_id TEXT DEFAULT 'UTC',
    p_event_data JSONB DEFAULT '{}'::jsonb,
    p_idempotency_key TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID := (SELECT auth.uid());
    v_streak RECORD;
    v_new_current INT;
    v_new_longest INT;
    v_new_total_days INT;
    v_already_qualified BOOLEAN := FALSE;
    v_is_qualifying BOOLEAN := TRUE;
    v_rule_version TEXT := 'v1.0.0';
    v_source_ref TEXT;
    v_now TIMESTAMPTZ := pg_catalog.now();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    v_source_ref := p_event_data->>'source_reference';

    IF p_event_type IN ('app_opened', 'screen_viewed', 'button_clicked', 'notification_received', 'view_evidence') THEN
        v_is_qualifying := FALSE;
    ELSIF p_event_type IN (
        'daily_task_completed', 'task_completed',
        'meal_logged', 'food_logged',
        'workout_logged', 'workout_completed', 'movement_logged',
        'lifestyle_activity_completed', 'milestone_verified',
        'learn_completed'
    ) THEN
        v_is_qualifying := TRUE;
    ELSE
        v_is_qualifying := FALSE;
    END IF;

    IF p_idempotency_key IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM public.user_activity_events WHERE idempotency_key = p_idempotency_key) THEN
            SELECT * INTO v_streak FROM public.user_streaks WHERE user_id = v_user_id;
            RETURN pg_catalog.jsonb_build_object(
                'status', 'duplicate_ignored',
                'current_streak', COALESCE(v_streak.current_streak, 0),
                'longest_streak', COALESCE(v_streak.longest_streak, 0),
                'last_qualifying_date', v_streak.last_qualifying_date,
                'qualified_activity_days', COALESCE(v_streak.qualified_activity_days, 0),
                'already_qualified_today', (v_streak.last_qualifying_date = p_local_date)
            );
        END IF;
    END IF;

    INSERT INTO public.user_activity_events (
        user_id,
        event_type,
        activity_type,
        event_data,
        local_date,
        user_local_date,
        timezone_id,
        iana_timezone,
        qualification_result,
        qualification_rule_version,
        source_record_reference,
        event_timestamp,
        created_at,
        idempotency_key
    ) VALUES (
        v_user_id,
        p_event_type,
        p_event_type,
        COALESCE(p_event_data, '{}'::jsonb),
        p_local_date,
        p_local_date,
        COALESCE(p_timezone_id, 'UTC'),
        COALESCE(p_timezone_id, 'UTC'),
        v_is_qualifying,
        v_rule_version,
        v_source_ref,
        v_now,
        v_now,
        p_idempotency_key
    );

    IF NOT v_is_qualifying THEN
        SELECT * INTO v_streak FROM public.user_streaks WHERE user_id = v_user_id;
        RETURN pg_catalog.jsonb_build_object(
            'status', 'non_qualifying_recorded',
            'current_streak', COALESCE(v_streak.current_streak, 0),
            'longest_streak', COALESCE(v_streak.longest_streak, 0),
            'last_qualifying_date', v_streak.last_qualifying_date,
            'qualified_activity_days', COALESCE(v_streak.qualified_activity_days, 0),
            'already_qualified_today', (v_streak.last_qualifying_date = p_local_date)
        );
    END IF;

    SELECT * INTO v_streak FROM public.user_streaks WHERE user_id = v_user_id FOR UPDATE;

    IF NOT FOUND THEN
        v_new_current := 1;
        v_new_longest := 1;
        v_new_total_days := 1;
        INSERT INTO public.user_streaks (
            user_id,
            current_streak,
            longest_streak,
            last_qualifying_date,
            qualified_activity_days,
            is_today_qualified,
            last_calculated_at,
            updated_at
        ) VALUES (
            v_user_id,
            v_new_current,
            v_new_longest,
            p_local_date,
            v_new_total_days,
            TRUE,
            v_now,
            v_now
        );
    ELSE
        v_new_total_days := COALESCE(v_streak.qualified_activity_days, 0);

        IF v_streak.last_qualifying_date = p_local_date THEN
            v_new_current := v_streak.current_streak;
            v_new_longest := v_streak.longest_streak;
            v_already_qualified := TRUE;

            UPDATE public.user_streaks
            SET is_today_qualified = TRUE,
                last_calculated_at = v_now,
                updated_at = v_now
            WHERE user_id = v_user_id;
        ELSIF v_streak.last_qualifying_date = (p_local_date - INTERVAL '1 day')::DATE THEN
            v_new_current := v_streak.current_streak + 1;
            v_new_longest := GREATEST(v_streak.longest_streak, v_new_current);
            v_new_total_days := v_new_total_days + 1;

            UPDATE public.user_streaks
            SET current_streak = v_new_current,
                longest_streak = v_new_longest,
                last_qualifying_date = p_local_date,
                qualified_activity_days = v_new_total_days,
                is_today_qualified = TRUE,
                last_calculated_at = v_now,
                updated_at = v_now
            WHERE user_id = v_user_id;
        ELSE
            v_new_current := 1;
            v_new_longest := GREATEST(v_streak.longest_streak, 1);
            v_new_total_days := v_new_total_days + 1;

            UPDATE public.user_streaks
            SET current_streak = v_new_current,
                longest_streak = v_new_longest,
                last_qualifying_date = p_local_date,
                qualified_activity_days = v_new_total_days,
                is_today_qualified = TRUE,
                last_calculated_at = v_now,
                updated_at = v_now
            WHERE user_id = v_user_id;
        END IF;
    END IF;

    RETURN pg_catalog.jsonb_build_object(
        'status', 'success',
        'current_streak', v_new_current,
        'longest_streak', v_new_longest,
        'last_qualifying_date', p_local_date,
        'qualified_activity_days', v_new_total_days,
        'already_qualified_today', v_already_qualified
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_user_streak(
    p_local_date DATE,
    p_timezone_id TEXT DEFAULT 'UTC'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID := (SELECT auth.uid());
    v_streak RECORD;
    v_effective_streak INT := 0;
    v_is_today_qualified BOOLEAN := FALSE;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    SELECT * INTO v_streak FROM public.user_streaks WHERE user_id = v_user_id;

    IF NOT FOUND THEN
        RETURN pg_catalog.jsonb_build_object(
            'current_streak', 0,
            'longest_streak', 0,
            'last_qualifying_date', NULL,
            'qualified_activity_days', 0,
            'is_today_qualified', FALSE
        );
    END IF;

    IF v_streak.last_qualifying_date = p_local_date THEN
        v_effective_streak := v_streak.current_streak;
        v_is_today_qualified := TRUE;
    ELSIF v_streak.last_qualifying_date = (p_local_date - INTERVAL '1 day')::DATE THEN
        v_effective_streak := v_streak.current_streak;
        v_is_today_qualified := FALSE;
    ELSE
        v_effective_streak := 0;
        v_is_today_qualified := FALSE;
    END IF;

    RETURN pg_catalog.jsonb_build_object(
        'current_streak', v_effective_streak,
        'longest_streak', v_streak.longest_streak,
        'last_qualifying_date', v_streak.last_qualifying_date,
        'qualified_activity_days', COALESCE(v_streak.qualified_activity_days, 0),
        'is_today_qualified', v_is_today_qualified
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.recalculate_user_streak(
    p_target_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller_id UUID := (SELECT auth.uid());
    v_caller_role TEXT := (SELECT auth.role());
    v_user_id UUID;
    v_r RECORD;
    v_curr INT := 0;
    v_longest INT := 0;
    v_total_days INT := 0;
    v_last_date DATE := NULL;
    v_prev_date DATE := NULL;
    v_now TIMESTAMPTZ := pg_catalog.now();
BEGIN
    v_user_id := COALESCE(p_target_user_id, v_caller_id);
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'User ID required';
    END IF;

    IF v_caller_role IS DISTINCT FROM 'service_role' AND (v_caller_id IS NULL OR v_caller_id <> v_user_id) THEN
        RAISE EXCEPTION 'Unauthorized: cannot recalculate another user streak'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    FOR v_r IN (
        SELECT DISTINCT user_local_date
        FROM public.user_activity_events
        WHERE user_id = v_user_id
          AND qualification_result = TRUE
          AND user_local_date IS NOT NULL
        ORDER BY user_local_date ASC
    ) LOOP
        v_total_days := v_total_days + 1;

        IF v_prev_date IS NULL THEN
            v_curr := 1;
            v_longest := 1;
        ELSIF v_r.user_local_date = (v_prev_date + INTERVAL '1 day')::DATE THEN
            v_curr := v_curr + 1;
            v_longest := GREATEST(v_longest, v_curr);
        ELSE
            v_curr := 1;
            v_longest := GREATEST(v_longest, 1);
        END IF;

        v_prev_date := v_r.user_local_date;
        v_last_date := v_r.user_local_date;
    END LOOP;

    INSERT INTO public.user_streaks (
        user_id,
        current_streak,
        longest_streak,
        last_qualifying_date,
        qualified_activity_days,
        is_today_qualified,
        last_calculated_at,
        updated_at
    ) VALUES (
        v_user_id,
        v_curr,
        v_longest,
        v_last_date,
        v_total_days,
        (v_last_date = CURRENT_DATE),
        v_now,
        v_now
    )
    ON CONFLICT (user_id) DO UPDATE SET
        current_streak = EXCLUDED.current_streak,
        longest_streak = EXCLUDED.longest_streak,
        last_qualifying_date = EXCLUDED.last_qualifying_date,
        qualified_activity_days = EXCLUDED.qualified_activity_days,
        is_today_qualified = EXCLUDED.is_today_qualified,
        last_calculated_at = v_now,
        updated_at = v_now;

    RETURN pg_catalog.jsonb_build_object(
        'status', 'recalculated',
        'current_streak', v_curr,
        'longest_streak', v_longest,
        'last_qualifying_date', v_last_date,
        'qualified_activity_days', v_total_days
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.update_avatar(TEXT, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_avatar(TEXT, JSONB) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.record_qualifying_activity(TEXT, DATE, TEXT, JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_qualifying_activity(TEXT, DATE, TEXT, JSONB, TEXT) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.get_user_streak(DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_streak(DATE, TEXT) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.recalculate_user_streak(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.recalculate_user_streak(UUID) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.record_bitemporal_fact(UUID, TEXT, TEXT, TEXT, JSONB, TIMESTAMPTZ, TIMESTAMPTZ, TEXT, NUMERIC, TEXT, JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_bitemporal_fact(UUID, TEXT, TEXT, TEXT, JSONB, TIMESTAMPTZ, TIMESTAMPTZ, TEXT, NUMERIC, TEXT, JSONB, TEXT) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.record_reading_telemetry(UUID, UUID, INT, INT, NUMERIC) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_reading_telemetry(UUID, UUID, INT, INT, NUMERIC) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.adapt_movement_task_for_environment(UUID, UUID, BOOLEAN, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adapt_movement_task_for_environment(UUID, UUID, BOOLEAN, INT, TEXT) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.get_downstream_impact(UUID, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_downstream_impact(UUID, INT) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.match_evidence_rrf(TEXT, extensions.vector, INT, INT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.match_evidence_rrf(TEXT, extensions.vector, INT, INT) TO anon, authenticated, service_role;
