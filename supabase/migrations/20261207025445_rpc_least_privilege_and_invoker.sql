-- ==============================================================================
-- Migration: 20261207000001_rpc_least_privilege_and_invoker.sql
-- Description: Remediates Supabase Security Advisor 0029 warnings cleanly while
--   enforcing least privilege across RPC boundaries:
--   1. Switches client-invoked streak RPCs (record_qualifying_activity and
--      recalculate_user_streak) to SECURITY INVOKER so caller RLS on
--      user_activity_events and user_streaks is strictly enforced natively.
--   2. Scopes record_qualifying_activity idempotency lookups by user_id.
--   3. Restricts SECURITY DEFINER record_provenance_anchor_result strictly to
--      service_role (removing authenticated client access so callers cannot
--      self-attest blockchain anchor_status / tx_hash values).
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.record_qualifying_activity(
    p_event_type TEXT,
    p_local_date DATE,
    p_timezone_id TEXT DEFAULT 'UTC',
    p_event_data JSONB DEFAULT '{}'::jsonb,
    p_idempotency_key TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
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
        IF EXISTS (
            SELECT 1
            FROM public.user_activity_events
            WHERE user_id = v_user_id
              AND idempotency_key = p_idempotency_key
        ) THEN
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

CREATE OR REPLACE FUNCTION public.recalculate_user_streak(
    p_target_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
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

REVOKE EXECUTE ON FUNCTION public.record_qualifying_activity(TEXT, DATE, TEXT, JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_qualifying_activity(TEXT, DATE, TEXT, JSONB, TEXT) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.recalculate_user_streak(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.recalculate_user_streak(UUID) TO authenticated, service_role;

-- Enforce service_role-only execution for provenance anchor mutations
REVOKE EXECUTE ON FUNCTION public.record_provenance_anchor_result(pg_catalog.uuid, pg_catalog.text, pg_catalog.text, pg_catalog.text, pg_catalog.int8, pg_catalog.text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_provenance_anchor_result(pg_catalog.uuid, pg_catalog.text, pg_catalog.text, pg_catalog.text, pg_catalog.int8, pg_catalog.text) TO service_role;
