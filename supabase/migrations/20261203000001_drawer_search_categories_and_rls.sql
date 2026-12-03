-- ==============================================================================
-- Migration: 20261203000001_drawer_search_categories_and_rls.sql
-- Description: Production Hamburger Drawer Backend Support:
--   1. Enables pg_trgm for partial/fuzzy matching alongside English FTS.
--   2. Adds categories, manual lock flags (title & category), context_summary,
--      last_message_preview, and generated tsvector columns on ai_conversations
--      and ai_messages for incremental index maintenance.
--   3. Adds GIN + trigram indexes and message->conversation activity trigger.
--   4. Extends health_sync_state constraints for pause/disconnect/token expiry.
--   5. Adds SECURITY INVOKER search_user_conversations RPC with explicit ownership
--      enforcement and exact/phrase/FTS/partial/category ranking.
-- ==============================================================================

-- 1. Enable trigram similarity extension in extensions schema
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;

-- 2. Extend public.ai_conversations safely (preserving all existing rows)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_conversations' AND column_name = 'categories'
    ) THEN
        ALTER TABLE public.ai_conversations
            ADD COLUMN categories TEXT[] NOT NULL DEFAULT ARRAY['General']::TEXT[];
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_conversations' AND column_name = 'is_category_manual'
    ) THEN
        ALTER TABLE public.ai_conversations
            ADD COLUMN is_category_manual BOOLEAN NOT NULL DEFAULT false;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_conversations' AND column_name = 'is_title_manual'
    ) THEN
        ALTER TABLE public.ai_conversations
            ADD COLUMN is_title_manual BOOLEAN NOT NULL DEFAULT false;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_conversations' AND column_name = 'context_summary'
    ) THEN
        ALTER TABLE public.ai_conversations
            ADD COLUMN context_summary TEXT;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_conversations' AND column_name = 'last_message_preview'
    ) THEN
        ALTER TABLE public.ai_conversations
            ADD COLUMN last_message_preview TEXT;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_conversations' AND column_name = 'last_activity_at'
    ) THEN
        ALTER TABLE public.ai_conversations
            ADD COLUMN last_activity_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now());
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_conversations' AND column_name = 'title_tsv'
    ) THEN
        ALTER TABLE public.ai_conversations
            ADD COLUMN title_tsv TSVECTOR GENERATED ALWAYS AS (
                to_tsvector('english', COALESCE(title, ''))
            ) STORED;
    END IF;
END $$;

-- 3. Extend public.ai_messages safely (metadata + incremental stored tsvector)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_messages' AND column_name = 'metadata'
    ) THEN
        ALTER TABLE public.ai_messages
            ADD COLUMN metadata JSONB NOT NULL DEFAULT '{}'::jsonb;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'ai_messages' AND column_name = 'content_tsv'
    ) THEN
        ALTER TABLE public.ai_messages
            ADD COLUMN content_tsv TSVECTOR GENERATED ALWAYS AS (
                to_tsvector('english', COALESCE(content, ''))
            ) STORED;
    END IF;
END $$;

-- 4. Incremental Search & Listing Indexes
CREATE INDEX IF NOT EXISTS idx_ai_conversations_user_activity
    ON public.ai_conversations (user_id, is_archived, is_pinned DESC, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_ai_conversations_title_tsv
    ON public.ai_conversations USING GIN (title_tsv);

CREATE INDEX IF NOT EXISTS idx_ai_conversations_title_trgm
    ON public.ai_conversations USING GIN (title extensions.gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_ai_conversations_categories_gin
    ON public.ai_conversations USING GIN (categories);

CREATE INDEX IF NOT EXISTS idx_ai_messages_conv_created
    ON public.ai_messages (conversation_id, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_ai_messages_content_tsv
    ON public.ai_messages USING GIN (content_tsv);

CREATE INDEX IF NOT EXISTS idx_ai_messages_content_trgm
    ON public.ai_messages USING GIN (content extensions.gin_trgm_ops);

-- 5. Keep conversation activity timestamp & preview accurate automatically when messages persist
CREATE OR REPLACE FUNCTION public.sync_conversation_activity_on_message()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
BEGIN
    UPDATE public.ai_conversations
    SET
        updated_at = GREATEST(COALESCE(updated_at, NEW.created_at), NEW.created_at),
        last_activity_at = GREATEST(COALESCE(last_activity_at, NEW.created_at), NEW.created_at),
        last_message_preview = LEFT(regexp_replace(COALESCE(NEW.content, ''), '\s+', ' ', 'g'), 160)
    WHERE id = NEW.conversation_id
      AND user_id = NEW.user_id;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_conversation_activity ON public.ai_messages;
CREATE TRIGGER trg_sync_conversation_activity
    AFTER INSERT OR UPDATE OF content ON public.ai_messages
    FOR EACH ROW
    EXECUTE FUNCTION public.sync_conversation_activity_on_message();

-- 6. Extend health_sync_state for pause/disconnect toggles & changes token lifecycle
DO $$
BEGIN
    ALTER TABLE public.health_sync_state DROP CONSTRAINT IF EXISTS health_sync_state_status_check;
    ALTER TABLE public.health_sync_state ADD CONSTRAINT health_sync_state_status_check
        CHECK (status IN ('synced', 'syncing', 'paused', 'disconnected', 'error', 'revoked', 'unauthorized', 'partial'));

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'health_sync_state' AND column_name = 'sync_enabled'
    ) THEN
        ALTER TABLE public.health_sync_state
            ADD COLUMN sync_enabled BOOLEAN NOT NULL DEFAULT true;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'health_sync_state' AND column_name = 'changes_token_expires_at'
    ) THEN
        ALTER TABLE public.health_sync_state
            ADD COLUMN changes_token_expires_at TIMESTAMPTZ;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'health_sync_state' AND column_name = 'records_synced_total'
    ) THEN
        ALTER TABLE public.health_sync_state
            ADD COLUMN records_synced_total INT NOT NULL DEFAULT 0;
    END IF;
END $$;

-- 7. Scoped Combined Full-Text + Trigram + Category Search RPC (SECURITY INVOKER)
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
    v_clean TEXT := trim(COALESCE(p_query, ''));
    v_like TEXT;
    v_tsquery TSQUERY;
    v_safe_limit INT := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100);
    v_safe_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
    -- Strict authentication gate: unauthenticated callers return 0 rows
    IF v_uid IS NULL OR v_clean = '' THEN
        RETURN;
    END IF;

    -- Escape LIKE metacharacters so user input cannot inject arbitrary wildcard patterns
    v_like := '%' || replace(replace(replace(v_clean, '\', '\\'), '%', '\%'), '_', '\_') || '%';
    v_tsquery := websearch_to_tsquery('english', v_clean);

    RETURN QUERY
    WITH message_hits AS (
        SELECT DISTINCT ON (m.conversation_id)
            m.conversation_id,
            m.id AS message_id,
            CASE
                WHEN m.content ILIKE v_like ESCAPE '\' THEN
                    COALESCE(
                        NULLIF(ts_headline(
                            'english',
                            m.content,
                            COALESCE(v_tsquery, to_tsquery('english', '')),
                            'MaxWords=22, MinWords=6, ShortWord=2, MaxFragments=1, StartSel=, StopSel='
                        ), ''),
                        LEFT(regexp_replace(m.content, '\s+', ' ', 'g'), 160)
                    )
                ELSE
                    ts_headline(
                        'english',
                        m.content,
                        v_tsquery,
                        'MaxWords=22, MinWords=6, ShortWord=2, MaxFragments=1, StartSel=, StopSel='
                    )
            END AS snippet,
            (
                CASE WHEN m.content ILIKE v_like ESCAPE '\' THEN 50.0 ELSE 0.0 END
                + COALESCE(ts_rank_cd(m.content_tsv, v_tsquery), 0.0) * 20.0
                + COALESCE(extensions.similarity(LEFT(m.content, 500), v_clean), 0.0) * 10.0
            )::DOUBLE PRECISION AS msg_score
        FROM public.ai_messages m
        WHERE m.user_id = v_uid
          AND (
              m.content_tsv @@ v_tsquery
              OR m.content ILIKE v_like ESCAPE '\'
              OR extensions.similarity(LEFT(m.content, 500), v_clean) > 0.25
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
            WHEN lower(c.title) = lower(v_clean) THEN 'exact_title'
            WHEN c.title ILIKE v_like ESCAPE '\' THEN 'title_phrase'
            WHEN mh.message_id IS NOT NULL THEN 'message_content'
            WHEN EXISTS (
                SELECT 1 FROM unnest(c.categories) cat WHERE cat ILIKE v_like ESCAPE '\'
            ) THEN 'category'
            ELSE 'partial_match'
        END AS matched_source,
        (
            CASE WHEN lower(c.title) = lower(v_clean) THEN 100.0 ELSE 0.0 END
            + CASE WHEN c.title ILIKE v_like ESCAPE '\' THEN 75.0 ELSE 0.0 END
            + COALESCE(ts_rank_cd(c.title_tsv, v_tsquery), 0.0) * 30.0
            + COALESCE(mh.msg_score, 0.0)
            + COALESCE(extensions.similarity(c.title, v_clean), 0.0) * 15.0
            + CASE WHEN EXISTS (
                SELECT 1 FROM unnest(c.categories) cat WHERE cat ILIKE v_like ESCAPE '\'
              ) THEN 8.0 ELSE 0.0 END
        )::DOUBLE PRECISION AS relevance_score
    FROM public.ai_conversations c
    LEFT JOIN message_hits mh ON mh.conversation_id = c.id
    WHERE c.user_id = v_uid
      AND (p_include_archived OR c.is_archived = false)
      AND (p_category IS NULL OR p_category = ANY(c.categories))
      AND (
          c.title_tsv @@ v_tsquery
          OR c.title ILIKE v_like ESCAPE '\'
          OR extensions.similarity(c.title, v_clean) > 0.20
          OR mh.message_id IS NOT NULL
          OR EXISTS (
              SELECT 1 FROM unnest(c.categories) cat WHERE cat ILIKE v_like ESCAPE '\'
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

REVOKE ALL ON FUNCTION public.search_user_conversations(TEXT, BOOLEAN, TEXT, INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.search_user_conversations(TEXT, BOOLEAN, TEXT, INT, INT) FROM anon;
GRANT EXECUTE ON FUNCTION public.search_user_conversations(TEXT, BOOLEAN, TEXT, INT, INT) TO authenticated;
