import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/domain/health/health_data_types.dart';
import '../../../core/domain/personal_state/user_consent.dart';
import '../../../core/services/health/health_integration_service.dart';
import '../../../core/services/personal_state/personal_data_foundation_service.dart';
import '../../../core/services/personal_state/personal_state_engine.dart';

/// State representation for health synchronization.
class HealthSyncStateModel {
  final HealthSyncStatus status;
  final DateTime? lastSyncedAt;
  final int totalRecordsSynced;
  final int totalRecordsRead;
  final String activePlatformName;
  final String? errorMessage;
  final Map<HealthDataType, double> latestMetrics;
  final Map<HealthDataType, int> categoryRecordCounts;
  final Map<HealthDataType, DataFreshnessStatus> freshnessMap;
  final Map<HealthDataType, double> todayMetrics;
  final Map<HealthDataType, int> todayCounts;
  final Map<HealthDataType, String> metricSources;
  final bool isSupported;
  final bool isAuthenticated;
  final bool syncEnabled;
  final bool isDisconnected;
  final bool partialPermissions;
  final List<HealthDataType> grantedTypes;
  final List<HealthDataType> missingTypes;
  final bool? historyAuthorized;
  final bool? backgroundAuthorized;
  final bool isAuthorizationUndetermined;

  const HealthSyncStateModel({
    this.status = HealthSyncStatus.idle,
    this.lastSyncedAt,
    this.totalRecordsSynced = 0,
    this.totalRecordsRead = 0,
    required this.activePlatformName,
    this.errorMessage,
    this.latestMetrics = const {},
    this.categoryRecordCounts = const {},
    this.freshnessMap = const {},
    this.todayMetrics = const {},
    this.todayCounts = const {},
    this.metricSources = const {},
    this.isSupported = false,
    this.isAuthenticated = false,
    this.syncEnabled = true,
    this.isDisconnected = false,
    this.partialPermissions = false,
    this.grantedTypes = const [],
    this.missingTypes = const [],
    this.historyAuthorized,
    this.backgroundAuthorized,
    this.isAuthorizationUndetermined = false,
  });

  HealthSyncStateModel copyWith({
    HealthSyncStatus? status,
    DateTime? lastSyncedAt,
    int? totalRecordsSynced,
    int? totalRecordsRead,
    String? activePlatformName,
    String? errorMessage,
    bool clearErrorMessage = false,
    Map<HealthDataType, double>? latestMetrics,
    Map<HealthDataType, int>? categoryRecordCounts,
    Map<HealthDataType, DataFreshnessStatus>? freshnessMap,
    Map<HealthDataType, double>? todayMetrics,
    Map<HealthDataType, int>? todayCounts,
    Map<HealthDataType, String>? metricSources,
    bool? isSupported,
    bool? isAuthenticated,
    bool? syncEnabled,
    bool? isDisconnected,
    bool? partialPermissions,
    List<HealthDataType>? grantedTypes,
    List<HealthDataType>? missingTypes,
    bool? historyAuthorized,
    bool? backgroundAuthorized,
    bool? isAuthorizationUndetermined,
  }) {
    return HealthSyncStateModel(
      status: status ?? this.status,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      totalRecordsSynced: totalRecordsSynced ?? this.totalRecordsSynced,
      totalRecordsRead: totalRecordsRead ?? this.totalRecordsRead,
      activePlatformName: activePlatformName ?? this.activePlatformName,
      errorMessage: clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      latestMetrics: latestMetrics ?? this.latestMetrics,
      categoryRecordCounts: categoryRecordCounts ?? this.categoryRecordCounts,
      freshnessMap: freshnessMap ?? this.freshnessMap,
      todayMetrics: todayMetrics ?? this.todayMetrics,
      todayCounts: todayCounts ?? this.todayCounts,
      metricSources: metricSources ?? this.metricSources,
      isSupported: isSupported ?? this.isSupported,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      syncEnabled: syncEnabled ?? this.syncEnabled,
      isDisconnected: isDisconnected ?? this.isDisconnected,
      partialPermissions: partialPermissions ?? this.partialPermissions,
      grantedTypes: grantedTypes ?? this.grantedTypes,
      missingTypes: missingTypes ?? this.missingTypes,
      historyAuthorized: historyAuthorized ?? this.historyAuthorized,
      backgroundAuthorized: backgroundAuthorized ?? this.backgroundAuthorized,
      isAuthorizationUndetermined:
          isAuthorizationUndetermined ?? this.isAuthorizationUndetermined,
    );
  }
}

/// Riverpod StateNotifier orchestrating health sync flows.
class HealthSyncNotifier extends StateNotifier<HealthSyncStateModel> {
  final HealthIntegrationService _service;
  final PersonalDataFoundationService? _dataFoundation;

  HealthSyncNotifier(
    this._service, {
    PersonalDataFoundationService? dataFoundation,
  })  : _dataFoundation = dataFoundation,
        super(HealthSyncStateModel(activePlatformName: _service.activePlatformName)) {
    initialize();
  }

  Future<void> _recordConsentChange({required bool granted}) async {
    final foundation = _dataFoundation;
    final uid = SupabaseConfig.client?.auth.currentUser?.id.trim();
    if (foundation == null || uid == null || uid.isEmpty) return;
    if (granted) {
      await foundation.grantConsent(userId: uid, scope: ConsentScope.healthRead);
    } else {
      await foundation.revokeConsent(userId: uid, scope: ConsentScope.healthRead);
    }
  }

  Future<void> initialize() async {
    final supported = await _service.isSupported();
    final disconnected = await _service.isDisconnected();
    final syncEnabled = await _service.isSyncEnabled();
    final updateReq = supported ? await _service.isHealthStoreUpdateRequired() : false;
    final historyAuth = supported ? await _service.isHistoryAuthorized() : null;
    final bgAuth = supported ? await _service.isBackgroundAuthorized() : null;

    HealthSyncStatus initialStatus;
    if (!supported) {
      initialStatus = HealthSyncStatus.unsupported;
    } else if (disconnected) {
      initialStatus = HealthSyncStatus.disconnected;
    } else if (!syncEnabled) {
      initialStatus = HealthSyncStatus.paused;
    } else if (updateReq) {
      initialStatus = HealthSyncStatus.updateRequired;
    } else {
      initialStatus = HealthSyncStatus.notConnected;
    }

    if (!mounted) return;
    state = state.copyWith(
      isSupported: supported,
      isDisconnected: disconnected,
      syncEnabled: syncEnabled,
      historyAuthorized: historyAuth,
      backgroundAuthorized: bgAuth,
      status: initialStatus,
    );
  }

  Future<void> sync({bool forceConnect = false}) async {
    state = state.copyWith(
      status: HealthSyncStatus.syncing,
      clearErrorMessage: true,
    );

    try {
      final result = await _service.syncHealthData(forceConnect: forceConnect);
      if (!mounted) return;

      if (result.success) {
        final nextStatus = result.partialPermissions
            ? HealthSyncStatus.partiallyAvailable
            : (result.isAuthorizationUndetermined && result.totalRead == 0)
                ? HealthSyncStatus.authorizationUndetermined
                : HealthSyncStatus.synced;

        final preserveExistingSummary =
            result.totalRead == 0 &&
            state.lastSyncedAt != null &&
            result.deletedRecordIds.isEmpty &&
            result.syncCursor != null;

        state = state.copyWith(
          status: nextStatus,
          lastSyncedAt: result.syncedAt,
          totalRecordsSynced: state.totalRecordsSynced + result.totalSynced,
          totalRecordsRead:
              preserveExistingSummary ? state.totalRecordsRead : result.totalRead,
          latestMetrics:
              preserveExistingSummary ? state.latestMetrics : result.categoryMetrics,
          categoryRecordCounts: preserveExistingSummary
              ? state.categoryRecordCounts
              : result.categoryCounts,
          freshnessMap:
              preserveExistingSummary ? state.freshnessMap : result.freshnessMap,
          todayMetrics:
              preserveExistingSummary ? state.todayMetrics : result.todayMetrics,
          todayCounts:
              preserveExistingSummary ? state.todayCounts : result.todayCounts,
          metricSources:
              preserveExistingSummary ? state.metricSources : result.metricSources,
          isAuthenticated: result.isAuthenticated,
          syncEnabled: true,
          isDisconnected: false,
          partialPermissions: result.partialPermissions,
          grantedTypes: result.grantedTypes,
          missingTypes: result.missingTypes,
          historyAuthorized: result.historyAuthorized,
          backgroundAuthorized: result.backgroundAuthorized,
          isAuthorizationUndetermined: result.isAuthorizationUndetermined,
          clearErrorMessage: true,
        );
      } else {
        final status = switch (result.failureReason) {
          HealthSyncFailureReason.permissionDenied => HealthSyncStatus.permissionDenied,
          HealthSyncFailureReason.unsupportedPlatform => HealthSyncStatus.unsupported,
          HealthSyncFailureReason.healthStoreUpdateRequired => HealthSyncStatus.updateRequired,
          HealthSyncFailureReason.syncPaused => HealthSyncStatus.paused,
          HealthSyncFailureReason.disconnected => HealthSyncStatus.disconnected,
          HealthSyncFailureReason.authorizationUndetermined => HealthSyncStatus.authorizationUndetermined,
          _ => HealthSyncStatus.error,
        };
        state = state.copyWith(
          status: status,
          errorMessage: result.errorMessage,
          missingTypes: result.missingTypes,
        );
      }
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        status: HealthSyncStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  Future<bool> requestPermissions() async {
    state = state.copyWith(
      status: HealthSyncStatus.requestingPermissions,
      clearErrorMessage: true,
    );
    final granted = await _service.requestCorePermissions();
    if (!mounted) return granted;

    if (granted) {
      await _recordConsentChange(granted: true);
      if (!mounted) return granted;
      state = state.copyWith(
        status: HealthSyncStatus.idle,
        syncEnabled: true,
        isDisconnected: false,
      );
      await sync(forceConnect: true);
      return true;
    } else {
      state = state.copyWith(
        status: HealthSyncStatus.permissionDenied,
        errorMessage: 'Health permissions were not granted by the user.',
      );
      return false;
    }
  }

  Future<void> toggleSyncEnabled(bool enabled) async {
    await _service.setSyncEnabled(enabled);
    if (!mounted) return;
    if (enabled) {
      state = state.copyWith(
        syncEnabled: true,
        isDisconnected: false,
        status: HealthSyncStatus.idle,
        clearErrorMessage: true,
      );
      await sync(forceConnect: true);
    } else {
      state = state.copyWith(
        syncEnabled: false,
        status: HealthSyncStatus.paused,
        clearErrorMessage: true,
      );
    }
  }

  Future<void> disconnect() async {
    await _service.disconnect();
    await _recordConsentChange(granted: false);
    if (!mounted) return;
    state = state.copyWith(
      status: HealthSyncStatus.disconnected,
      syncEnabled: false,
      isDisconnected: true,
      totalRecordsSynced: 0,
      totalRecordsRead: 0,
      latestMetrics: const {},
      categoryRecordCounts: const {},
      freshnessMap: const {},
      todayMetrics: const {},
      todayCounts: const {},
      metricSources: const {},
      partialPermissions: false,
      grantedTypes: const [],
      missingTypes: const [],
      clearErrorMessage: true,
    );
  }

  Future<void> installOrUpdateStore() async {
    await _service.installHealthStore();
    await initialize();
  }

  Future<void> requestHistoryAccess() async {
    final granted = await _service.requestHistoryAuthorization();
    if (!mounted) return;
    state = state.copyWith(historyAuthorized: granted);
  }

  Future<void> requestBackgroundAccess() async {
    final granted = await _service.requestBackgroundAuthorization();
    if (!mounted) return;
    state = state.copyWith(backgroundAuthorized: granted);
  }
}

/// Provider for the HealthIntegrationService singleton.
final healthIntegrationServiceProvider = Provider<HealthIntegrationService>((ref) {
  SupabaseClient? client;
  try {
    client = Supabase.instance.client;
  } catch (_) {}

  return HealthIntegrationService(supabaseClient: client);
});

/// Provider for the HealthSyncNotifier.
final healthSyncStateProvider =
    StateNotifierProvider<HealthSyncNotifier, HealthSyncStateModel>((ref) {
  final service = ref.watch(healthIntegrationServiceProvider);
  final foundation = ref.watch(personalDataFoundationProvider);
  return HealthSyncNotifier(service, dataFoundation: foundation);
});
