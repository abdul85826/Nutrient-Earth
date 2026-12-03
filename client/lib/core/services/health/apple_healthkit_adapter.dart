import 'package:flutter/foundation.dart';
import 'package:health/health.dart' as pkh;
import 'package:uuid/uuid.dart';

import '../../domain/health/health_data_types.dart';
import '../../domain/health/health_platform_adapter.dart';
import '../../domain/health/health_unit_converter.dart';

/// iOS Apple HealthKit infrastructure adapter.
/// Integrates with HealthKit via package:health.
class AppleHealthKitAdapter
    implements HealthPlatformAdapter, AdvancedHealthPlatformCapabilities {
  final pkh.Health _health;
  final Uuid _uuid;

  AppleHealthKitAdapter({pkh.Health? health, Uuid? uuid})
      : _health = health ?? pkh.Health(),
        _uuid = uuid ?? const Uuid();

  @override
  String get platformName => 'apple_healthkit';

  @override
  Future<bool> isPlatformSupported() async {
    return defaultTargetPlatform == TargetPlatform.iOS;
  }

  @override
  Future<bool> isHealthStoreAvailable() async {
    if (!await isPlatformSupported()) return false;
    try {
      // On iOS, HealthKit availability is guaranteed if running on real iOS device.
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isHealthStoreUpdateRequired() async => false;

  @override
  Future<void> installHealthStore() async {}

  @override
  Future<List<HealthDataType>> checkGrantedTypes(List<HealthDataType> types) async {
    if (!await isPlatformSupported()) return const [];
    try {
      await _health.configure();
      final pkhTypes = _mapDomainTypesToPlatform(types);
      if (pkhTypes.isEmpty) return types;
      final hasPerm = await _health.hasPermissions(pkhTypes);
      // On iOS, hasPermissions returns null for read-only types because Apple
      // intentionally conceals read denial from client apps.
      if (hasPerm == false) return const [];
      return types;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> isAuthorizationUndetermined(List<HealthDataType> types) async {
    if (!await isPlatformSupported()) return false;
    try {
      await _health.configure();
      final pkhTypes = _mapDomainTypesToPlatform(types);
      if (pkhTypes.isEmpty) return false;
      final hasPerm = await _health.hasPermissions(pkhTypes);
      return hasPerm == null;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<bool?> isHistoryAuthorized() async => true;

  @override
  Future<bool> requestHistoryAuthorization() async => true;

  @override
  Future<bool?> isBackgroundAuthorized() async => true;

  @override
  Future<bool> requestBackgroundAuthorization() async => true;

  @override
  Future<HealthIncrementalReadResult> readIncrementalChanges({
    required List<HealthDataType> types,
    required DateTime fallbackStartTime,
    required DateTime endTime,
    String? syncCursor,
  }) async {
    final records = await readRecords(
      types: types,
      startTime: fallbackStartTime,
      endTime: endTime,
      syncCursor: syncCursor,
    );
    return HealthIncrementalReadResult(
      records: records,
      nextSyncCursor: DateTime.now().toUtc().toIso8601String(),
    );
  }

  @override
  Future<bool> checkPermissions(List<HealthDataType> types) async {
    if (!await isPlatformSupported()) return false;
    try {
      await _health.configure();
      final pkhTypes = _mapDomainTypesToPlatform(types);
      if (pkhTypes.isEmpty) return true;
      final hasPerm = await _health.hasPermissions(pkhTypes);
      return hasPerm == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermissions(List<HealthDataType> types) async {
    if (!await isPlatformSupported()) return false;
    try {
      await _health.configure();
      final pkhTypes = _mapDomainTypesToPlatform(types);
      if (pkhTypes.isEmpty) return true;
      return await _health.requestAuthorization(pkhTypes);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<HealthRecord>> readRecords({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    String? syncCursor,
  }) async {
    if (!await isPlatformSupported()) return [];
    try {
      await _health.configure();
      final pkhTypes = _mapDomainTypesToPlatform(types);
      if (pkhTypes.isEmpty) return [];

      final dataPoints = await _health.getHealthDataFromTypes(
        types: pkhTypes,
        startTime: startTime,
        endTime: endTime,
      );

      final records = <HealthRecord>[];
      for (final dp in dataPoints) {
        final domainType = _mapPlatformTypeToDomain(dp.type);
        if (domainType == null) continue;

        final rawValue = _extractValue(dp);
        if (rawValue == null) continue;

        final rawUnit = dp.unitString;
        final normalizedVal = HealthUnitConverter.normalize(domainType, rawValue, rawUnit);
        if (normalizedVal == null) continue;

        // Determine source attribution (Apple Watch vs iPhone vs manual)
        final source = _resolveSourceType(dp);

        records.add(
          HealthRecord(
            id: _uuid.v4(),
            type: domainType,
            value: normalizedVal,
            unit: domainType.standardUnit,
            recordedAt: dp.dateFrom,
            endRecordedAt: dp.dateTo,
            source: source,
            sourcePlatform: platformName,
            deviceModel: dp.sourceName.isNotEmpty ? dp.sourceName : null,
            externalRecordId: dp.uuid.isNotEmpty ? dp.uuid : null,
            metadata: {
              'native_type': dp.type.name,
              'raw_unit': rawUnit,
              'raw_value': rawValue,
              'source_id': dp.sourceId,
              'source_name': dp.sourceName,
              'recording_method': dp.recordingMethod.name,
              if (dp.workoutSummary != null)
                'workout_summary': {
                  'activity_type': dp.workoutSummary!.workoutType,
                  'total_distance': dp.workoutSummary!.totalDistance,
                  'total_energy': dp.workoutSummary!.totalEnergyBurned,
                  'total_steps': dp.workoutSummary!.totalSteps,
                },
            },
          ),
        );
      }

      return records;
    } catch (e) {
      if (e is HealthAdapterException) rethrow;
      throw HealthAdapterException('Apple HealthKit read failed', e);
    }
  }

  @override
  Future<void> revokePermissions() async {
    // HealthKit does not support programmatic permission revocation from client apps.
    // Permissions must be managed by the user in Settings > Health > Data Access & Devices.
  }

  HealthDataSourceType _resolveSourceType(pkh.HealthDataPoint dp) {
    if (dp.recordingMethod == pkh.RecordingMethod.manual) {
      return HealthDataSourceType.userEntered;
    }
    final nameLower = dp.sourceName.toLowerCase();
    final idLower = dp.sourceId.toLowerCase();
    final combined = '$nameLower $idLower';
    if (combined.contains('watch') ||
        combined.contains('apple watch') ||
        combined.contains('garmin') ||
        combined.contains('fitbit') ||
        combined.contains('oura') ||
        combined.contains('whoop') ||
        combined.contains('polar') ||
        combined.contains('coros') ||
        combined.contains('suunto') ||
        combined.contains('withings')) {
      return HealthDataSourceType.wearable;
    }
    return HealthDataSourceType.deviceMeasured;
  }

  double? _extractValue(pkh.HealthDataPoint dp) {
    final v = dp.value;
    if (v is pkh.NumericHealthValue) {
      final num = v.numericValue.toDouble();
      return (num.isNaN || num.isInfinite) ? null : num;
    } else if (v is pkh.WorkoutHealthValue) {
      final duration = dp.dateTo.difference(dp.dateFrom).inMinutes;
      return duration > 0 ? duration.toDouble() : 1.0;
    } else if (dp.type == pkh.HealthDataType.SLEEP_ASLEEP ||
               dp.type == pkh.HealthDataType.SLEEP_IN_BED) {
      final duration = dp.dateTo.difference(dp.dateFrom).inMinutes;
      return duration >= 0 ? duration.toDouble() : null;
    }
    return null;
  }

  List<pkh.HealthDataType> _mapDomainTypesToPlatform(List<HealthDataType> types) {
    final result = <pkh.HealthDataType>[];
    for (final t in types) {
      switch (t) {
        case HealthDataType.steps:
          result.add(pkh.HealthDataType.STEPS);
          break;
        case HealthDataType.distance:
          result.add(pkh.HealthDataType.DISTANCE_WALKING_RUNNING);
          break;
        case HealthDataType.activeCalories:
          result.add(pkh.HealthDataType.ACTIVE_ENERGY_BURNED);
          break;
        case HealthDataType.heartRate:
          result.add(pkh.HealthDataType.HEART_RATE);
          break;
        case HealthDataType.restingHeartRate:
          result.add(pkh.HealthDataType.RESTING_HEART_RATE);
          break;
        case HealthDataType.sleep:
          result.add(pkh.HealthDataType.SLEEP_ASLEEP);
          break;
        case HealthDataType.workout:
          result.add(pkh.HealthDataType.WORKOUT);
          break;
        case HealthDataType.weight:
          result.add(pkh.HealthDataType.WEIGHT);
          break;
        case HealthDataType.height:
          result.add(pkh.HealthDataType.HEIGHT);
          break;
        case HealthDataType.bloodOxygen:
          result.add(pkh.HealthDataType.BLOOD_OXYGEN);
          break;
        case HealthDataType.bodyTemperature:
          result.add(pkh.HealthDataType.BODY_TEMPERATURE);
          break;
        case HealthDataType.water:
          result.add(pkh.HealthDataType.WATER);
          break;
      }
    }
    return result;
  }

  HealthDataType? _mapPlatformTypeToDomain(pkh.HealthDataType type) {
    switch (type) {
      case pkh.HealthDataType.STEPS:
        return HealthDataType.steps;
      case pkh.HealthDataType.DISTANCE_WALKING_RUNNING:
        return HealthDataType.distance;
      case pkh.HealthDataType.ACTIVE_ENERGY_BURNED:
        return HealthDataType.activeCalories;
      case pkh.HealthDataType.HEART_RATE:
        return HealthDataType.heartRate;
      case pkh.HealthDataType.RESTING_HEART_RATE:
        return HealthDataType.restingHeartRate;
      case pkh.HealthDataType.SLEEP_ASLEEP:
      case pkh.HealthDataType.SLEEP_IN_BED:
        return HealthDataType.sleep;
      case pkh.HealthDataType.WORKOUT:
        return HealthDataType.workout;
      case pkh.HealthDataType.WEIGHT:
        return HealthDataType.weight;
      case pkh.HealthDataType.HEIGHT:
        return HealthDataType.height;
      case pkh.HealthDataType.BLOOD_OXYGEN:
        return HealthDataType.bloodOxygen;
      case pkh.HealthDataType.BODY_TEMPERATURE:
        return HealthDataType.bodyTemperature;
      case pkh.HealthDataType.WATER:
        return HealthDataType.water;
      default:
        return null;
    }
  }
}
