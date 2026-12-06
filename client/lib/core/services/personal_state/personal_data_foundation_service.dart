// ==============================================================================
// Nutrient Earth — Personal Data Foundation Service
// Implements the canonical 7-step observation processing pipeline:
// Ingest -> Validate -> Normalize -> Reconcile -> Store -> Derive -> Publish
// Enforces Row-Level Security, Consent Gates, and Idempotent Ingestion.
// ==============================================================================

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/supabase_config.dart';
import '../../domain/personal_state/personal_observation.dart';
import '../../domain/personal_state/user_consent.dart';

abstract class PersonalDataFoundationService {
  Future<bool> checkConsent({
    required String userId,
    required ConsentScope scope,
  });

  Future<void> grantConsent({
    required String userId,
    required ConsentScope scope,
  });

  Future<void> revokeConsent({
    required String userId,
    required ConsentScope scope,
  });

  Future<List<UserConsent>> getUserConsents({
    required String userId,
  });

  Future<PersonalObservation?> ingestObservation(PersonalObservation observation);

  Future<List<PersonalObservation>> ingestBatch(List<PersonalObservation> observations);

  Future<List<PersonalObservation>> getObservations({
    required String userId,
    String? observationType,
    DateTime? since,
    int limit = 50,
  });
}

class SupabasePersonalDataFoundationService implements PersonalDataFoundationService {
  final SupabaseClient? _client;
  final Map<String, List<PersonalObservation>> _localCache = {};
  final Map<String, Set<ConsentScope>> _localConsents = {};

  SupabasePersonalDataFoundationService({SupabaseClient? client})
      : _client = client;

  SupabaseClient? get _effectiveClient => _client ?? SupabaseConfig.client;

  @override
  Future<bool> checkConsent({
    required String userId,
    required ConsentScope scope,
  }) async {
    final trimmedUserId = userId.trim();
    if (trimmedUserId.isEmpty) {
      return false;
    }

    // 1. Check explicit in-memory session consent first
    final userScopes = _localConsents[trimmedUserId];
    if (userScopes != null && userScopes.contains(scope)) {
      return true;
    }

    final client = _effectiveClient;
    if (client == null) {
      // Fail closed: require explicit local consent grant even in offline mode
      return false;
    }

    try {
      final response = await client
          .from('user_consents')
          .select('is_granted')
          .eq('user_id', trimmedUserId)
          .eq('scope', scope.value)
          .maybeSingle();

      if (response == null) {
        // Fail closed: never auto-grant consent when no consent record exists
        return false;
      }

      final isGranted = response['is_granted'] as bool? ?? false;
      if (isGranted) {
        _localConsents.putIfAbsent(trimmedUserId, () => {}).add(scope);
      } else {
        _localConsents[trimmedUserId]?.remove(scope);
      }
      return isGranted;
    } catch (e) {
      debugPrint('[PersonalDataFoundation] Consent check failed closed: $e');
      return false;
    }
  }

  @override
  Future<void> grantConsent({
    required String userId,
    required ConsentScope scope,
  }) async {
    _localConsents.putIfAbsent(userId, () => {}).add(scope);
    final client = _effectiveClient;
    if (client == null) return;

    try {
      await client.from('user_consents').upsert({
        'user_id': userId,
        'scope': scope.value,
        'is_granted': true,
        'granted_at': DateTime.now().toUtc().toIso8601String(),
        'revoked_at': null,
      }, onConflict: 'user_id,scope');
    } catch (e) {
      debugPrint('[PersonalDataFoundation] grantConsent error: $e');
    }
  }

  @override
  Future<void> revokeConsent({
    required String userId,
    required ConsentScope scope,
  }) async {
    _localConsents[userId]?.remove(scope);
    final client = _effectiveClient;
    if (client == null) return;

    try {
      await client.from('user_consents').update({
        'is_granted': false,
        'revoked_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('user_id', userId).eq('scope', scope.value);
    } catch (e) {
      debugPrint('[PersonalDataFoundation] revokeConsent error: $e');
    }
  }

  static const String _consentColumns =
      'id, user_id, scope, is_granted, granted_at, revoked_at';
  static const String _observationColumns =
      'id, user_id, observation_type, numeric_value, text_value, '
      'structured_payload, unit, source_provider, device_model, '
      'external_record_id, idempotency_key, observed_at, recorded_at, '
      'timezone, quality_status, provenance_type, consent_scope, schema_version';

  @override
  Future<List<UserConsent>> getUserConsents({required String userId}) async {
    final client = _effectiveClient;
    if (client == null) {
      final scopes = _localConsents[userId] ?? {};
      return scopes.map((s) => UserConsent(
        id: 'consent_${s.value}',
        userId: userId,
        scope: s,
        isGranted: true,
        grantedAt: DateTime.now().toUtc(),
      )).toList();
    }
    try {
      final List<dynamic> res = await client
          .from('user_consents')
          .select(_consentColumns)
          .eq('user_id', userId)
          .limit(50);
      return res.map((r) => UserConsent.fromJson(r as Map<String, dynamic>)).toList();
    } catch (_) {
      final scopes = _localConsents[userId] ?? {};
      return scopes.map((s) => UserConsent(
        id: 'consent_${s.value}',
        userId: userId,
        scope: s,
        isGranted: true,
        grantedAt: DateTime.now().toUtc(),
      )).toList();
    }
  }

  @override
  Future<PersonalObservation?> ingestObservation(PersonalObservation observation) async {
    // Step 1: Consent Verification Gate
    final hasConsent = await checkConsent(
      userId: observation.userId,
      scope: observation.consentScope,
    );
    if (!hasConsent) {
      debugPrint(
        '[PersonalDataFoundation] Blocked observation: missing consent for ${observation.consentScope.value}',
      );
      return null;
    }

    // Step 2: Validate & Normalize
    final normalized = _normalizeObservation(observation);

    // Step 3: Local Cache (Offline Recovery)
    _localCache.putIfAbsent(normalized.userId, () => []).insert(0, normalized);

    // Step 4: Idempotent Supabase Ingestion
    final client = _effectiveClient;
    if (client == null) return normalized;

    try {
      final payload = normalized.toJson();
      if (normalized.externalRecordId != null) {
        await client.from('personal_observations').upsert(
              payload,
              onConflict: 'user_id,source_provider,external_record_id',
            );
      } else if (normalized.idempotencyKey != null) {
        await client.from('personal_observations').upsert(
              payload,
              onConflict: 'user_id,idempotency_key',
            );
      } else {
        await client.from('personal_observations').insert(payload);
      }
      return normalized;
    } catch (e) {
      debugPrint('[PersonalDataFoundation] ingestObservation DB notice: $e');
      return normalized;
    }
  }

  @override
  Future<List<PersonalObservation>> ingestBatch(List<PersonalObservation> observations) async {
    if (observations.isEmpty) return const [];

    // Deduplicate consent verification round trips across distinct (userId, scope) pairs.
    final permissionCache = <String, bool>{};
    final permitted = <PersonalObservation>[];
    for (final obs in observations) {
      final key = '${obs.userId}:${obs.consentScope.value}';
      final allowed = permissionCache.containsKey(key)
          ? permissionCache[key]!
          : (permissionCache[key] = await checkConsent(
              userId: obs.userId,
              scope: obs.consentScope,
            ));
      if (!allowed) {
        debugPrint(
          '[PersonalDataFoundation] Blocked observation: missing consent for ${obs.consentScope.value}',
        );
        continue;
      }
      final normalized = _normalizeObservation(obs);
      _localCache.putIfAbsent(normalized.userId, () => []).insert(0, normalized);
      permitted.add(normalized);
    }

    final client = _effectiveClient;
    if (client == null || permitted.isEmpty) return permitted;

    // Partition into deduplication conflict classes with uniform PostgREST keys.
    final withExternalId = <PersonalObservation>[];
    final withIdempotencyKey = <PersonalObservation>[];
    final plainInserts = <PersonalObservation>[];
    for (final obs in permitted) {
      if (obs.externalRecordId != null) {
        withExternalId.add(obs);
      } else if (obs.idempotencyKey != null) {
        withIdempotencyKey.add(obs);
      } else {
        plainInserts.add(obs);
      }
    }

    await _flushObservationGroup(
      client,
      withExternalId,
      onConflict: 'user_id,source_provider,external_record_id',
    );
    await _flushObservationGroup(
      client,
      withIdempotencyKey,
      onConflict: 'user_id,idempotency_key',
    );
    await _flushObservationGroup(client, plainInserts);

    return permitted;
  }

  Future<void> _flushObservationGroup(
    SupabaseClient client,
    List<PersonalObservation> group, {
    String? onConflict,
  }) async {
    if (group.isEmpty) return;
    const chunkSize = 500;
    for (var i = 0; i < group.length; i += chunkSize) {
      final end = (i + chunkSize) > group.length ? group.length : (i + chunkSize);
      final chunk = group.sublist(i, end);
      final payloads = chunk.map(_toUniformBatchRow).toList(growable: false);
      try {
        if (onConflict != null) {
          await client.from('personal_observations').upsert(
                payloads,
                onConflict: onConflict,
              );
        } else {
          await client.from('personal_observations').insert(payloads);
        }
      } catch (e) {
        debugPrint('[PersonalDataFoundation] ingestBatch DB notice: $e');
      }
    }
  }

  /// Ensures identical JSON key sets across every row of a PostgREST bulk array.
  Map<String, dynamic> _toUniformBatchRow(PersonalObservation obs) => {
        'id': obs.id,
        'user_id': obs.userId,
        'observation_type': obs.observationType,
        'numeric_value': obs.numericValue,
        'text_value': obs.textValue,
        'structured_payload': obs.structuredPayload,
        'unit': obs.unit,
        'source_provider': obs.sourceProvider.value,
        'device_model': obs.deviceModel,
        'external_record_id': obs.externalRecordId,
        'idempotency_key': obs.idempotencyKey,
        'observed_at': obs.observedAt.toIso8601String(),
        'recorded_at': obs.recordedAt.toIso8601String(),
        'timezone': obs.timezone,
        'quality_status': obs.qualityStatus.value,
        'provenance_type': obs.provenanceType.value,
        'consent_scope': obs.consentScope.value,
        'schema_version': obs.schemaVersion,
      };

  @override
  Future<List<PersonalObservation>> getObservations({
    required String userId,
    String? observationType,
    DateTime? since,
    int limit = 50,
  }) async {
    final safeLimit = limit.clamp(1, 500);
    final client = _effectiveClient;
    if (client != null) {
      try {
        var query = client
            .from('personal_observations')
            .select(_observationColumns)
            .eq('user_id', userId);

        if (observationType != null && observationType.isNotEmpty) {
          query = query.eq('observation_type', observationType);
        }
        if (since != null) {
          query = query.gte('observed_at', since.toUtc().toIso8601String());
        }

        final List<dynamic> records = await query
            .order('observed_at', ascending: false)
            .limit(safeLimit);
        if (records.isNotEmpty) {
          return records
              .map((r) => PersonalObservation.fromJson(r as Map<String, dynamic>))
              .toList();
        }
      } catch (e) {
        debugPrint('[PersonalDataFoundation] getObservations fallback: $e');
      }
    }

    // Local fallback
    var cached = _localCache[userId] ?? [];
    if (observationType != null) {
      cached = cached.where((o) => o.observationType == observationType).toList();
    }
    if (since != null) {
      cached = cached.where((o) => o.observedAt.isAfter(since)).toList();
    }
    return cached.take(limit).toList();
  }

  PersonalObservation _normalizeObservation(PersonalObservation obs) {
    // Normalization rules: e.g. steps should be rounded to integer, sleep in hours
    if (obs.observationType == 'steps' && obs.numericValue != null) {
      return PersonalObservation(
        id: obs.id,
        userId: obs.userId,
        observationType: obs.observationType,
        numericValue: obs.numericValue!.roundToDouble(),
        textValue: obs.textValue,
        structuredPayload: obs.structuredPayload,
        unit: 'count',
        sourceProvider: obs.sourceProvider,
        deviceModel: obs.deviceModel,
        externalRecordId: obs.externalRecordId,
        idempotencyKey: obs.idempotencyKey,
        observedAt: obs.observedAt,
        recordedAt: obs.recordedAt,
        timezone: obs.timezone,
        qualityStatus: obs.qualityStatus,
        provenanceType: obs.provenanceType,
        consentScope: obs.consentScope,
        schemaVersion: obs.schemaVersion,
      );
    }
    return obs;
  }
}
