import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/health/health_data_types.dart';
import '../../domain/health/health_deduplication_engine.dart';
import '../../domain/health/health_platform_adapter.dart';
import 'android_health_connect_adapter.dart';
import 'apple_healthkit_adapter.dart';
import 'unsupported_platform_adapter.dart';

/// Central domain orchestration service for mobile health tracking.
/// Detects host platform via Flutter APIs, requests permissions,
/// handles incremental changes tokens & iOS undetermined read status,
/// normalizes metrics, deduplicates content, and syncs to Supabase.
class HealthIntegrationService {
  final HealthPlatformAdapter _adapter;
  final HealthDeduplicationEngine _deduplicator;
  final SupabaseClient? _supabaseClient;

  Future<HealthSyncResult>? _inFlightSync;
  bool _syncEnabled = true;
  bool _isDisconnected = false;
  bool _prefsLoaded = false;
  bool _iosAuthRequestedOnce = false;
  String? _syncCursor;

  HealthIntegrationService({
    HealthPlatformAdapter? adapter,
    HealthDeduplicationEngine? deduplicator,
    SupabaseClient? supabaseClient,
  })  : _adapter = adapter ?? _createPlatformAdapter(),
        _deduplicator = deduplicator ?? const HealthDeduplicationEngine(),
        _supabaseClient = supabaseClient;

  /// Detect platform strictly using Flutter Foundation APIs (defaultTargetPlatform).
  /// Never infers or assumes operating system based on authentication providers.
  static HealthPlatformAdapter _createPlatformAdapter() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidHealthConnectAdapter();
      case TargetPlatform.iOS:
        return AppleHealthKitAdapter();
      default:
        return UnsupportedPlatformAdapter(
          reason: 'TargetPlatform.${defaultTargetPlatform.name} is not a supported mobile health platform.',
        );
    }
  }

  /// The active adapter's platform identifier.
  String get activePlatformName => _adapter.platformName;

  /// Check whether health tracking is supported on the device.
  Future<bool> isSupported() async {
    return _adapter.isPlatformSupported();
  }

  /// Check whether Health Connect or HealthKit store is accessible.
  Future<bool> isHealthStoreAvailable() async {
    return _adapter.isHealthStoreAvailable();
  }

  /// True when Android Health Connect is installed but requires a Play update.
  Future<bool> isHealthStoreUpdateRequired() async {
    if (_adapter is AdvancedHealthPlatformCapabilities) {
      return (_adapter as AdvancedHealthPlatformCapabilities)
          .isHealthStoreUpdateRequired();
    }
    return false;
  }

  /// Open Play Store / OS prompt to install or update Health Connect.
  Future<void> installHealthStore() async {
    if (_adapter is AdvancedHealthPlatformCapabilities) {
      await (_adapter as AdvancedHealthPlatformCapabilities)
          .installHealthStore();
    }
  }

  Future<void> _ensurePrefsLoaded() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final prefix = 'ne_health_${activePlatformName}';
      _syncEnabled = prefs.getBool('${prefix}_enabled') ?? true;
      _isDisconnected = prefs.getBool('${prefix}_disconnected') ?? false;
      _iosAuthRequestedOnce = prefs.getBool('${prefix}_ios_req') ?? false;
      _syncCursor = prefs.getString('${prefix}_cursor');
    } catch (_) {}
  }

  Future<void> _saveBoolPref(String suffix, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('ne_health_${activePlatformName}_$suffix', value);
    } catch (_) {}
  }

  Future<void> _saveCursorPref(String? cursor) async {
    _syncCursor = cursor;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'ne_health_${activePlatformName}_cursor';
      if (cursor == null || cursor.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, cursor);
      }
    } catch (_) {}
  }

  Future<bool> isSyncEnabled() async {
    await _ensurePrefsLoaded();
    return _syncEnabled;
  }

  Future<bool> isDisconnected() async {
    await _ensurePrefsLoaded();
    return _isDisconnected;
  }

  Future<void> setSyncEnabled(bool enabled) async {
    await _ensurePrefsLoaded();
    _syncEnabled = enabled;
    if (enabled) _isDisconnected = false;
    await _saveBoolPref('enabled', enabled);
    if (enabled) await _saveBoolPref('disconnected', false);
    await _updateSyncState(
      status: enabled ? 'idle' : 'paused',
      totalSynced: 0,
      types: coreCategories,
      syncEnabled: enabled,
    );
  }

  Future<void> disconnect() async {
    await _ensurePrefsLoaded();
    _syncEnabled = false;
    _isDisconnected = true;
    _iosAuthRequestedOnce = false;
    await _saveBoolPref('enabled', false);
    await _saveBoolPref('disconnected', true);
    await _saveBoolPref('ios_req', false);
    await _saveCursorPref(null);
    try {
      await _adapter.revokePermissions();
    } catch (_) {}
    await _updateSyncState(
      status: 'disconnected',
      totalSynced: 0,
      types: coreCategories,
      syncEnabled: false,
      syncCursor: null,
    );
  }

  Future<bool?> isHistoryAuthorized() async {
    if (_adapter is AdvancedHealthPlatformCapabilities) {
      return (_adapter as AdvancedHealthPlatformCapabilities)
          .isHistoryAuthorized();
    }
    return null;
  }

  Future<bool> requestHistoryAuthorization() async {
    if (_adapter is AdvancedHealthPlatformCapabilities) {
      return (_adapter as AdvancedHealthPlatformCapabilities)
          .requestHistoryAuthorization();
    }
    return false;
  }

  Future<bool?> isBackgroundAuthorized() async {
    if (_adapter is AdvancedHealthPlatformCapabilities) {
      return (_adapter as AdvancedHealthPlatformCapabilities)
          .isBackgroundAuthorized();
    }
    return null;
  }

  Future<bool> requestBackgroundAuthorization() async {
    if (_adapter is AdvancedHealthPlatformCapabilities) {
      return (_adapter as AdvancedHealthPlatformCapabilities)
          .requestBackgroundAuthorization();
    }
    return false;
  }

  /// Check whether permissions are currently granted for the core categories.
  Future<bool> checkCorePermissions() async {
    return _adapter.checkPermissions(coreCategories);
  }

  /// Request permissions for core categories.
  Future<bool> requestCorePermissions() async {
    await _ensurePrefsLoaded();
    _isDisconnected = false;
    _syncEnabled = true;
    await _saveBoolPref('disconnected', false);
    await _saveBoolPref('enabled', true);

    final granted = await _adapter.requestPermissions(coreCategories);
    if (granted) return true;

    if (_adapter is AdvancedHealthPlatformCapabilities) {
      final cap = _adapter as AdvancedHealthPlatformCapabilities;
      if (await cap.isAuthorizationUndetermined(coreCategories)) {
        _iosAuthRequestedOnce = true;
        await _saveBoolPref('ios_req', true);
        return true;
      }
      final partial = await cap.checkGrantedTypes(coreCategories);
      return partial.isNotEmpty;
    }
    return false;
  }

  /// Core data categories supported by default in Nutrient Earth:
  /// steps, distance, active calories, heart rate, sleep, workouts.
  static const List<HealthDataType> coreCategories = [
    HealthDataType.steps,
    HealthDataType.distance,
    HealthDataType.activeCalories,
    HealthDataType.heartRate,
    HealthDataType.sleep,
    HealthDataType.workout,
    HealthDataType.restingHeartRate,
    HealthDataType.weight,
    HealthDataType.height,
  ];

  /// Synchronize health biometrics for the authenticated user.
  /// Single-flight guarded: concurrent callers await the active sync run.
  Future<HealthSyncResult> syncHealthData({
    List<HealthDataType> types = coreCategories,
    DateTime? startTime,
    DateTime? endTime,
    bool forceConnect = false,
  }) {
    if (_inFlightSync != null) {
      return _inFlightSync!;
    }
    final future = _executeSyncHealthData(
      types: types,
      startTime: startTime,
      endTime: endTime,
      forceConnect: forceConnect,
    );
    _inFlightSync = future;
    return future.whenComplete(() {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    });
  }

  Future<HealthSyncResult> _executeSyncHealthData({
    List<HealthDataType> types = coreCategories,
    DateTime? startTime,
    DateTime? endTime,
    bool forceConnect = false,
  }) async {
    await _ensurePrefsLoaded();
    if (forceConnect) {
      _isDisconnected = false;
      _syncEnabled = true;
      await _saveBoolPref('disconnected', false);
      await _saveBoolPref('enabled', true);
    }

    final now = DateTime.now();
    final isIncrementalDefaultWindow = startTime == null && endTime == null;
    final start = startTime ?? now.subtract(const Duration(days: 7));
    final end = endTime ?? now;

    // 1. Verify platform support
    if (!await isSupported()) {
      return HealthSyncResult.failure(
        'Platform "$activePlatformName" does not support native health tracking.',
        reason: HealthSyncFailureReason.unsupportedPlatform,
      );
    }

    // 1b. Respect explicit user pause/disconnect states
    if (_isDisconnected) {
      return HealthSyncResult.failure(
        'Health provider is disconnected. Tap Connect to re-authorize.',
        reason: HealthSyncFailureReason.disconnected,
      );
    }
    if (!_syncEnabled) {
      return HealthSyncResult.failure(
        'Health synchronization is paused. Enable sync to pull latest biometrics.',
        reason: HealthSyncFailureReason.syncPaused,
      );
    }

    // 2. Verify health store availability (including Android update required)
    if (await isHealthStoreUpdateRequired()) {
      return HealthSyncResult.failure(
        'Google Health Connect requires an update from Google Play before syncing.',
        reason: HealthSyncFailureReason.healthStoreUpdateRequired,
      );
    }
    if (!await isHealthStoreAvailable()) {
      return HealthSyncResult.failure(
        'Health platform store is not available or requires update on this device.',
        reason: HealthSyncFailureReason.healthStoreUnavailable,
      );
    }

    // 3. Ensure permissions are authorized (handling Android partial grants + iOS privacy)
    List<HealthDataType> effectiveTypes = List<HealthDataType>.from(types);
    bool partialPermissions = false;
    List<HealthDataType> grantedTypes = List<HealthDataType>.from(types);
    List<HealthDataType> missingTypes = const [];
    bool authorizationUndetermined = false;

    final hasPerm = await _adapter.checkPermissions(types);
    if (!hasPerm) {
      if (_adapter is AdvancedHealthPlatformCapabilities) {
        final cap = _adapter as AdvancedHealthPlatformCapabilities;
        final isUndetermined = await cap.isAuthorizationUndetermined(types);
        if (isUndetermined) {
          authorizationUndetermined = true;
          if (!_iosAuthRequestedOnce) {
            await _adapter.requestPermissions(types);
            _iosAuthRequestedOnce = true;
            await _saveBoolPref('ios_req', true);
          }
        } else {
          final requested = await _adapter.requestPermissions(types);
          final subset = await cap.checkGrantedTypes(types);
          if (subset.isNotEmpty && subset.length < types.length) {
            partialPermissions = true;
            grantedTypes = subset;
            missingTypes =
                types.where((t) => !subset.contains(t)).toList(growable: false);
            effectiveTypes = subset;
          } else if (!requested && subset.isEmpty) {
            await _updateSyncState(
              status: 'permission_denied',
              totalSynced: 0,
              types: types,
              errorMessage: 'User denied required health permissions.',
            );
            return HealthSyncResult.failure(
              'User denied required health permissions.',
              reason: HealthSyncFailureReason.permissionDenied,
              missingTypes: types,
            );
          } else if (subset.isNotEmpty) {
            grantedTypes = subset;
          }
        }
      } else {
        final requested = await _adapter.requestPermissions(types);
        if (!requested) {
          return HealthSyncResult.failure(
            'User denied required health permissions.',
            reason: HealthSyncFailureReason.permissionDenied,
            missingTypes: types,
          );
        }
      }
    }

    // 4. Read raw records (incremental changes token when supported & default window)
    List<HealthRecord> rawRecords;
    List<String> deletedRecordIds = const [];
    String? nextCursor = _syncCursor;
    bool cursorExpiredFallbackUsed = false;

    try {
      if (isIncrementalDefaultWindow &&
          _adapter is AdvancedHealthPlatformCapabilities) {
        final cap = _adapter as AdvancedHealthPlatformCapabilities;
        final incremental = await cap.readIncrementalChanges(
          types: effectiveTypes,
          fallbackStartTime: start,
          endTime: end,
          syncCursor: _syncCursor,
        );
        rawRecords = incremental.records;
        deletedRecordIds = incremental.deletedRecordIds;
        nextCursor = incremental.nextSyncCursor;
        cursorExpiredFallbackUsed = incremental.cursorExpiredFallbackUsed;
      } else {
        rawRecords = await _adapter.readRecords(
          types: effectiveTypes,
          startTime: start,
          endTime: end,
          syncCursor: _syncCursor,
        );
      }
    } on HealthAdapterException catch (e) {
      await _updateSyncState(
        status: 'error',
        totalSynced: 0,
        types: effectiveTypes,
        errorMessage: e.message,
      );
      return HealthSyncResult.failure(
        e.message,
        reason: HealthSyncFailureReason.adapterReadError,
      );
    } catch (e) {
      final msg = 'Failed to read records from health adapter: $e';
      await _updateSyncState(
        status: 'error',
        totalSynced: 0,
        types: effectiveTypes,
        errorMessage: msg,
      );
      return HealthSyncResult.failure(
        msg,
        reason: HealthSyncFailureReason.adapterReadError,
      );
    }

    if (nextCursor != null && nextCursor.isNotEmpty) {
      await _saveCursorPref(nextCursor);
    }

    // Apply upstream deletion tombstones cleanly in Supabase
    if (deletedRecordIds.isNotEmpty) {
      await _deleteRemovedRecordsFromSupabase(deletedRecordIds);
    }

    final bool? historyAuthorized = _adapter is AdvancedHealthPlatformCapabilities
        ? await (_adapter as AdvancedHealthPlatformCapabilities)
            .isHistoryAuthorized()
        : null;
    final bool? backgroundAuthorized =
        _adapter is AdvancedHealthPlatformCapabilities
            ? await (_adapter as AdvancedHealthPlatformCapabilities)
                .isBackgroundAuthorized()
            : null;

    // 5. Aggregate category metrics and record counts
    final categoryMetrics = <HealthDataType, double>{};
    final categoryCounts = <HealthDataType, int>{};
    final freshnessMap = <HealthDataType, DataFreshnessStatus>{};

    for (final type in types) {
      final recordsForType = rawRecords.where((r) => r.type == type).toList();
      if (recordsForType.isEmpty) {
        freshnessMap[type] = DataFreshnessStatus.unavailable;
      } else {
        DateTime? latest;
        for (final r in recordsForType) {
          if (latest == null || r.recordedAt.isAfter(latest)) {
            latest = r.recordedAt;
          }
        }
        freshnessMap[type] = DataFreshnessStatus.compute(latest);
      }
    }

    final todayStart = DateTime(now.year, now.month, now.day);
    final todayMetrics = <HealthDataType, double>{};
    final todayCounts = <HealthDataType, int>{};
    final metricSources = <HealthDataType, String>{};

    for (final r in rawRecords) {
      categoryCounts[r.type] = (categoryCounts[r.type] ?? 0) + 1;

      // Extract authentic provenance source
      final rawSourceName = (r.metadata['source_name'] as String?) ??
          (r.metadata['source_id'] as String?) ??
          r.deviceModel ??
          r.sourcePlatform;
      String friendlySource = 'Sensor';
      final lower = rawSourceName.toLowerCase();
      if (lower.contains('fit') && !lower.contains('fitness') && !lower.contains('fitbit')) {
        friendlySource = 'Google Fit';
      } else if (lower.contains('fitbit')) {
        friendlySource = 'Fitbit (via Health Connect)';
      } else if (lower.contains('garmin')) {
        friendlySource = 'Garmin Connect';
      } else if (lower.contains('oura')) {
        friendlySource = 'Oura Ring';
      } else if (lower.contains('whoop')) {
        friendlySource = 'WHOOP';
      } else if (lower.contains('apple watch')) {
        friendlySource = 'Apple Watch';
      } else if (lower.contains('fitness') || lower.contains('mi fitness')) {
        friendlySource = 'Mi Fitness';
      } else if (lower.contains('samsung') || lower.contains('shealth')) {
        friendlySource = 'Samsung Health';
      } else if (lower.contains('health connect') || lower.contains('healthdata')) {
        friendlySource = 'Health Connect';
      } else if (r.source == HealthDataSourceType.userEntered) {
        friendlySource = 'User Log';
      } else if (r.source == HealthDataSourceType.wearable) {
        friendlySource = 'Wearable Sensor';
      } else if (rawSourceName.isNotEmpty) {
        friendlySource = rawSourceName.split('.').last;
      }
      metricSources[r.type] = friendlySource;

      // 7-day cumulative window metric
      switch (r.type) {
        case HealthDataType.steps:
        case HealthDataType.distance:
        case HealthDataType.activeCalories:
        case HealthDataType.sleep:
        case HealthDataType.workout:
        case HealthDataType.water:
          categoryMetrics[r.type] = (categoryMetrics[r.type] ?? 0.0) + r.value;
          break;
        case HealthDataType.heartRate:
        case HealthDataType.restingHeartRate:
        case HealthDataType.weight:
        case HealthDataType.height:
        case HealthDataType.bloodOxygen:
        case HealthDataType.bodyTemperature:
          // Keep the latest recorded measurement
          categoryMetrics[r.type] = r.value;
          break;
      }

      // STRICT TODAY PARTITION: only records from midnight today onwards
      if (!r.recordedAt.isBefore(todayStart)) {
        todayCounts[r.type] = (todayCounts[r.type] ?? 0) + 1;
        switch (r.type) {
          case HealthDataType.steps:
          case HealthDataType.distance:
          case HealthDataType.activeCalories:
          case HealthDataType.sleep:
          case HealthDataType.workout:
          case HealthDataType.water:
            todayMetrics[r.type] = (todayMetrics[r.type] ?? 0.0) + r.value;
            break;
          case HealthDataType.heartRate:
          case HealthDataType.restingHeartRate:
          case HealthDataType.weight:
          case HealthDataType.height:
          case HealthDataType.bloodOxygen:
          case HealthDataType.bodyTemperature:
            todayMetrics[r.type] = r.value;
            break;
        }
      }
    }

    final isAuthenticated = _supabaseClient?.auth.currentUser != null;

    if (rawRecords.isEmpty) {
      await _updateSyncState(
        status: partialPermissions ? 'partial' : 'synced',
        totalSynced: 0,
        types: effectiveTypes,
        syncCursor: nextCursor,
        syncEnabled: _syncEnabled,
      );
      return HealthSyncResult(
        success: true,
        totalRead: 0,
        totalSynced: 0,
        duplicatesSkipped: 0,
        syncCursor: nextCursor,
        syncedAt: now,
        categoryMetrics: categoryMetrics,
        categoryCounts: categoryCounts,
        freshnessMap: freshnessMap,
        todayMetrics: todayMetrics,
        todayCounts: todayCounts,
        metricSources: metricSources,
        isAuthenticated: isAuthenticated,
        partialPermissions: partialPermissions,
        grantedTypes: grantedTypes,
        missingTypes: missingTypes,
        deletedRecordIds: deletedRecordIds,
        historyAuthorized: historyAuthorized,
        backgroundAuthorized: backgroundAuthorized,
        cursorExpiredFallbackUsed: cursorExpiredFallbackUsed,
        isAuthorizationUndetermined: authorizationUndetermined,
      );
    }

    // 6. Query existing external record IDs and fingerprints for deduplication within the window
    final existingExternalIds = await _fetchExistingExternalIds(start);
    final existingFingerprints = await _fetchExistingFingerprints(start);

    // 7. Deduplicate incoming batch
    final uniqueRecords = _deduplicator.deduplicateBatch(
      incoming: rawRecords,
      existingExternalIds: existingExternalIds,
      existingFingerprints: existingFingerprints,
    );

    final duplicatesCount = rawRecords.length - uniqueRecords.length;

    // 8. Persist to Supabase if client is available
    int persistedCount = 0;
    if (_supabaseClient != null && uniqueRecords.isNotEmpty) {
      try {
        persistedCount = await _persistRecordsToSupabase(uniqueRecords);
      } catch (e) {
        final errorMsg = 'Failed to persist health records to Supabase: $e';
        await _updateSyncState(
          status: 'error',
          totalSynced: 0,
          types: types,
          errorMessage: errorMsg,
        );
        return HealthSyncResult.failure(
          errorMsg,
          reason: HealthSyncFailureReason.persistenceError,
        );
      }
    } else {
      persistedCount = uniqueRecords.length;
    }

    // 9. Update sync state cursor
    await _updateSyncState(
      status: partialPermissions ? 'partial' : 'synced',
      totalSynced: persistedCount,
      types: effectiveTypes,
      syncCursor: nextCursor,
      syncEnabled: _syncEnabled,
    );

    return HealthSyncResult(
      success: true,
      totalRead: rawRecords.length,
      totalSynced: persistedCount,
      duplicatesSkipped: duplicatesCount,
      syncCursor: nextCursor,
      syncedAt: now,
      categoryMetrics: categoryMetrics,
      categoryCounts: categoryCounts,
      freshnessMap: freshnessMap,
      todayMetrics: todayMetrics,
      todayCounts: todayCounts,
      metricSources: metricSources,
      isAuthenticated: isAuthenticated,
      partialPermissions: partialPermissions,
      grantedTypes: grantedTypes,
      missingTypes: missingTypes,
      deletedRecordIds: deletedRecordIds,
      historyAuthorized: historyAuthorized,
      backgroundAuthorized: backgroundAuthorized,
      cursorExpiredFallbackUsed: cursorExpiredFallbackUsed,
      isAuthorizationUndetermined: false,
    );
  }

  /// Retrieve existing external record IDs to prevent re-inserting duplicates.
  Future<Set<String>> _fetchExistingExternalIds(DateTime start) async {
    if (_supabaseClient == null) return {};
    try {
      final user = _supabaseClient.auth.currentUser;
      if (user == null) return {};

      final ids = <String>{};
      const pageSize = 1000;
      int from = 0;
      bool hasMore = true;

      while (hasMore) {
        final res = await _supabaseClient
            .from('health_measurements')
            .select('source_platform, external_record_id')
            .eq('user_id', user.id)
            .gte('recorded_at', start.toUtc().toIso8601String())
            .not('external_record_id', 'is', null)
            .range(from, from + pageSize - 1);

        final list = res as List;
        for (final row in list) {
          final platform = row['source_platform'] as String?;
          final extId = row['external_record_id'] as String?;
          if (platform != null && extId != null) {
            ids.add('$platform:$extId');
          }
        }
        hasMore = list.length == pageSize;
        from += pageSize;
      }
      return ids;
    } catch (_) {
      return {};
    }
  }

  /// Retrieve existing fingerprints for temporal content deduplication within window.
  Future<Set<String>> _fetchExistingFingerprints(DateTime start) async {
    if (_supabaseClient == null) return {};
    try {
      final user = _supabaseClient.auth.currentUser;
      if (user == null) return {};

      final fingerprints = <String>{};
      const pageSize = 1000;
      int from = 0;
      bool hasMore = true;

      while (hasMore) {
        final res = await _supabaseClient
            .from('health_measurements')
            .select('metadata')
            .eq('user_id', user.id)
            .gte('recorded_at', start.toUtc().toIso8601String())
            .range(from, from + pageSize - 1);

        final list = res as List;
        for (final row in list) {
          final meta = row['metadata'];
          if (meta is Map<String, dynamic>) {
            final fp = meta['fingerprint'] as String?;
            if (fp != null && fp.isNotEmpty) {
              fingerprints.add(fp);
            }
          }
        }
        hasMore = list.length == pageSize;
        from += pageSize;
      }
      return fingerprints;
    } catch (_) {
      return {};
    }
  }

  /// Batch persist unique health records into Supabase `health_measurements`.
  Future<int> _persistRecordsToSupabase(List<HealthRecord> records) async {
    if (_supabaseClient == null) return 0;
    final user = _supabaseClient.auth.currentUser;
    if (user == null) return 0;

    final rows = records.map((r) {
      final meta = Map<String, dynamic>.from(r.metadata);
      meta['fingerprint'] = r.deterministicFingerprint;

      return {
        'user_id': user.id,
        'metric_name': r.type.name,
        'category': _mapTypeToCategory(r.type),
        'current_value': r.value,
        'unit': r.unit,
        'target_value': 0.0, // Baseline target
        'data_source': r.source.dbValue,
        'source_platform': r.sourcePlatform,
        'device_model': r.deviceModel,
        'external_record_id': r.externalRecordId,
        'recorded_at': r.recordedAt.toUtc().toIso8601String(),
        'end_recorded_at': r.endRecordedAt?.toUtc().toIso8601String(),
        'metadata': meta,
        'last_updated': DateTime.now().toUtc().toIso8601String(),
      };
    }).toList();

    try {
      // Upsert using the non-partial unique index (user_id, source_platform, external_record_id)
      await _supabaseClient.from('health_measurements').upsert(
        rows,
        onConflict: 'user_id, source_platform, external_record_id',
      );
      return rows.length;
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        // Unique conflict: attempt row-by-row insert skipping exact duplicates
        int saved = 0;
        for (final row in rows) {
          try {
            await _supabaseClient.from('health_measurements').insert(row);
            saved++;
          } on PostgrestException catch (inner) {
            if (inner.code != '23505') rethrow;
          }
        }
        return saved;
      }
      rethrow;
    }
  }

  /// Delete health records removed in Health Connect from Supabase.
  Future<void> _deleteRemovedRecordsFromSupabase(List<String> externalIds) async {
    if (_supabaseClient == null || externalIds.isEmpty) return;
    final user = _supabaseClient.auth.currentUser;
    if (user == null) return;
    try {
      await _supabaseClient
          .from('health_measurements')
          .delete()
          .eq('user_id', user.id)
          .eq('source_platform', activePlatformName)
          .inFilter('external_record_id', externalIds);
    } catch (_) {}
  }

  /// Update cursor and sync state in `health_sync_state`.
  Future<void> _updateSyncState({
    required String status,
    required int totalSynced,
    required List<HealthDataType> types,
    String? errorMessage,
    String? syncCursor,
    bool? syncEnabled,
  }) async {
    if (_supabaseClient == null) return;
    final user = _supabaseClient.auth.currentUser;
    if (user == null) return;

    try {
      final payload = <String, dynamic>{
        'user_id': user.id,
        'platform': activePlatformName,
        'last_synced_at': DateTime.now().toUtc().toIso8601String(),
        'metrics_synced': types.map((e) => e.name).toList(),
        'status': status,
        'error_message': errorMessage,
      };
      if (syncCursor != null) {
        payload['sync_cursor'] = syncCursor;
      }
      if (syncEnabled != null) {
        payload['sync_enabled'] = syncEnabled;
      }
      await _supabaseClient
          .from('health_sync_state')
          .upsert(payload, onConflict: 'user_id, platform');
    } catch (_) {}
  }

  String _mapTypeToCategory(HealthDataType type) {
    switch (type) {
      case HealthDataType.steps:
      case HealthDataType.distance:
      case HealthDataType.activeCalories:
      case HealthDataType.workout:
        return 'Activity';
      case HealthDataType.heartRate:
      case HealthDataType.restingHeartRate:
      case HealthDataType.bloodOxygen:
      case HealthDataType.bodyTemperature:
        return 'Cardiovascular & Vitals';
      case HealthDataType.sleep:
        return 'Recovery & Sleep';
      case HealthDataType.weight:
      case HealthDataType.height:
        return 'Body Composition';
      case HealthDataType.water:
        return 'Hydration';
    }
  }
}
