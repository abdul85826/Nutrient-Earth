import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/personal_state/personal_observation.dart';
import 'package:nutrient_earth_client/core/domain/personal_state/user_consent.dart';
import 'package:nutrient_earth_client/core/services/personal_state/personal_data_foundation_service.dart';

File _resolveRepoFile(String relativePath) {
  final direct = File(relativePath);
  if (direct.existsSync()) return direct;
  final parent = File('../$relativePath');
  if (parent.existsSync()) return parent;
  return direct;
}

void main() {
  group('Supabase Postgres Optimization Migration Verification', () {
    late String sql;

    setUpAll(() {
      final file = _resolveRepoFile(
        'supabase/migrations/20261203000002_postgres_query_and_index_optimization.sql',
      );
      expect(
        file.existsSync(),
        isTrue,
        reason: 'Optimization migration file must exist in supabase/migrations/',
      );
      sql = file.readAsStringSync();
    });

    test('Wraps auth calls in scalar subselects (initPlan caching)', () {
      expect(sql, contains('(SELECT auth.uid())'));

      // Extract CREATE POLICY blocks and verify none evaluate bare auth.uid()
      final policyRegex = RegExp(
        r'CREATE POLICY\b[\s\S]*?;',
        caseSensitive: false,
      );
      final policies = policyRegex.allMatches(sql).map((m) => m.group(0)!).toList();
      expect(policies.length, greaterThanOrEqualTo(25));

      final bareAuthUid = RegExp(r'(?<!SELECT\s)auth\.uid\(\)', caseSensitive: false);
      for (final policy in policies) {
        final cleaned = policy.replaceAll(
          RegExp(r'\(\s*SELECT\s+auth\.uid\(\)\s*\)', caseSensitive: false),
          '__CACHED_UID__',
        );
        expect(
          bareAuthUid.hasMatch(cleaned),
          isFalse,
          reason: 'Policy must cache auth.uid() via (SELECT auth.uid()): $policy',
        );
      }
    });

    test('Consolidates duplicate permissive policies & closes app_installations USING (true)', () {
      expect(sql, contains('DROP POLICY IF EXISTS "Users can manage own consents" ON public.user_consents;'));
      expect(sql, contains('DROP POLICY IF EXISTS "Users can manage own baselines" ON public.personal_baselines;'));
      expect(sql, contains('DROP POLICY IF EXISTS "Users can manage own state snapshots" ON public.personal_state_snapshots;'));
      expect(sql, contains('DROP POLICY IF EXISTS "Users insert/update own installations" ON public.app_installations;'));
      expect(sql, isNot(contains('FOR ALL TO authenticated, anon USING (true)')));
    });

    test('Creates idempotent FK, covering, composite, trigram, and partial HNSW indexes', () {
      const expectedIndexes = [
        'idx_health_reports_user_uploaded',
        'idx_personal_obs_external_dedup',
        'idx_personal_obs_idempotency',
        'idx_health_measurements_user_recorded_at',
        'idx_ai_messages_attached_report',
        'idx_provenance_conversation_user',
        'idx_ai_messages_user_conv_created',
        'idx_biomarker_observations_superseded',
        'idx_bitemporal_versions_user_system_time',
        'idx_bitemporal_versions_fact_version',
        'idx_memory_deps_source_fact_active',
        'idx_memory_deps_source_fact_dep',
        'idx_ai_exec_user_created',
        'idx_reading_sessions_article',
        'idx_product_assessments_formulation',
        'idx_claim_contradictions_primary',
        'idx_claim_contradictions_conflicting',
        'idx_in_app_user_active_created',
        'idx_in_app_user_unread',
        'idx_release_platform_build',
        'idx_food_ref_name_trgm',
        'idx_food_comp_name_trgm',
        'idx_evidence_chunks_hnsw_active',
        'idx_evidence_chunks_fts_active',
        'idx_evidence_chunks_retracted_true',
      ];
      for (final idx in expectedIndexes) {
        expect(sql, contains(idx), reason: 'Expected index $idx in migration');
      }

      // Drops redundant superseded indexes to avoid unnecessary write overhead
      expect(sql, contains('DROP INDEX IF EXISTS public.idx_fts_ai_conversations_title;'));
      expect(sql, contains('DROP INDEX IF EXISTS public.idx_fts_ai_messages_content;'));
      expect(sql, contains('DROP INDEX IF EXISTS public.ai_conversations_user_id_idx;'));
      expect(sql, contains('DROP INDEX IF EXISTS public.idx_evidence_chunks_hnsw;'));
    });

    test('Pins search_path on all replaced RPCs and trigger functions', () {
      const hardenedFunctions = [
        'public.match_evidence_rrf',
        'public.search_user_conversations',
        'public.handle_updated_at_column',
        'public.set_health_sync_state_updated_at',
        'public.update_avatar',
        'public.record_bitemporal_fact',
        'public.record_reading_telemetry',
        'public.adapt_movement_task_for_environment',
        'public.get_downstream_impact',
        'public.trg_mark_memory_dependencies_stale',
        'public.record_qualifying_activity',
        'public.get_user_streak',
        'public.recalculate_user_streak',
      ];
      for (final fn in hardenedFunctions) {
        expect(sql, contains('CREATE OR REPLACE FUNCTION $fn('));
      }
      expect(sql, contains('SET search_path = \'\''));
      expect(sql, contains('c.categories @> ARRAY[p_category]'));
      expect(sql, contains('OPERATOR(extensions.%)'));
      expect(sql, contains('OPERATOR(extensions.<=>)'));
    });

    test('Live advisor remediation migration covers remaining FKs, RLS policies & trigger grants', () {
      final advisorFile = _resolveRepoFile(
        'supabase/migrations/20261203000003_advisor_remediation_and_fk_indexes.sql',
      );
      expect(advisorFile.existsSync(), isTrue);
      final advisorSql = advisorFile.readAsStringSync();
      expect(advisorSql, contains('idx_clinical_trials_source'));
      expect(advisorSql, contains('idx_idempotency_user'));
      expect(advisorSql, contains('idx_product_identifiers_variant'));
      expect(advisorSql, contains('idx_scientific_pub_source'));
      expect(advisorSql, contains('ON public.communication_events'));
      expect(advisorSql, contains('ON public.communication_suppressions'));
      expect(advisorSql, contains('ON public.recommendation_dependencies'));
      expect(advisorSql, contains('ON public.research_questions'));
      expect(advisorSql, contains('REVOKE ALL ON FUNCTION public.trg_mark_memory_dependencies_stale() FROM PUBLIC, anon, authenticated;'));

      final rpcPrivFile = _resolveRepoFile(
        'supabase/migrations/20261207025445_rpc_least_privilege_and_invoker.sql',
      );
      expect(rpcPrivFile.existsSync(), isTrue);
      final rpcPrivSql = rpcPrivFile.readAsStringSync();
      expect(rpcPrivSql, contains('SECURITY INVOKER'));
      expect(rpcPrivSql, contains('WHERE user_id = v_user_id'));
      expect(
        rpcPrivSql,
        contains('REVOKE EXECUTE ON FUNCTION public.record_provenance_anchor_result(pg_catalog.uuid, pg_catalog.text, pg_catalog.text, pg_catalog.text, pg_catalog.int8, pg_catalog.text) FROM PUBLIC, anon, authenticated;'),
      );
      expect(
        rpcPrivSql,
        contains('GRANT EXECUTE ON FUNCTION public.record_provenance_anchor_result(pg_catalog.uuid, pg_catalog.text, pg_catalog.text, pg_catalog.text, pg_catalog.int8, pg_catalog.text) TO service_role;'),
      );
    });

    test('All indexes in 20261203000002 use IF NOT EXISTS or DROP IF EXISTS', () {
      final createIndexLines = sql
          .split('\n')
          .map((l) => l.trim())
          .where((l) => RegExp(r'^CREATE\s+(UNIQUE\s+)?INDEX\b', caseSensitive: false).hasMatch(l))
          .toList();
      expect(createIndexLines, isNotEmpty);
      for (final line in createIndexLines) {
        expect(
          line.toUpperCase(),
          contains('IF NOT EXISTS'),
          reason: 'Index statement must be idempotent: $line',
        );
      }
    });
  });

  group('PersonalDataFoundationService Batch Ingestion Optimization', () {
    test('ingestBatch normalizes, respects revoked consents, and preserves all permitted observations', () async {
      final service = SupabasePersonalDataFoundationService();
      const userId = 'batch-opt-user-1';
      await service.grantConsent(userId: userId, scope: ConsentScope.healthRead);
      await service.revokeConsent(userId: userId, scope: ConsentScope.environmentRead);

      final now = DateTime.now().toUtc();
      final batch = [
        PersonalObservation.observed(
          userId: userId,
          observationType: 'steps',
          numericValue: 8421.7,
          unit: 'steps',
          sourceProvider: ObservationSourceProvider.androidHealthConnect,
          externalRecordId: 'step-batch-1',
          observedAt: now,
          consentScope: ConsentScope.healthRead,
        ),
        PersonalObservation.observed(
          userId: userId,
          observationType: 'aqi',
          numericValue: 45,
          sourceProvider: ObservationSourceProvider.openMeteo,
          observedAt: now,
          consentScope: ConsentScope.environmentRead, // revoked -> blocked
        ),
        PersonalObservation.derived(
          userId: userId,
          observationType: 'recovery_index',
          numericValue: 0.88,
          observedAt: now,
          consentScope: ConsentScope.healthRead,
        ),
      ];

      final saved = await service.ingestBatch(batch);
      expect(saved.length, equals(2));
      expect(saved.first.numericValue, equals(8422.0)); // normalized steps rounded
      expect(saved.any((o) => o.observationType == 'aqi'), isFalse);

      final fetched = await service.getObservations(userId: userId, limit: 10);
      expect(fetched.length, equals(2));
    });
  });
}
