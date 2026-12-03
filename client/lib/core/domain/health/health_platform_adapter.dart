import 'health_data_types.dart';

/// Common abstraction for operating system health data providers.
/// Enables identical contract execution across Android Health Connect,
/// Apple HealthKit, and test harnesses.
abstract class HealthPlatformAdapter {
  /// The canonical platform identifier (e.g. 'android_health_connect', 'apple_healthkit').
  String get platformName;

  /// Check whether this platform is supported on the current device.
  Future<bool> isPlatformSupported();

  /// Check whether the platform health store (Health Connect / HealthKit) is installed and available.
  Future<bool> isHealthStoreAvailable();

  /// Check whether permissions are currently granted for the given data types.
  Future<bool> checkPermissions(List<HealthDataType> types);

  /// Request access permissions from the user for the given data types.
  Future<bool> requestPermissions(List<HealthDataType> types);

  /// Fetch health records across the requested time range or incremental cursor.
  Future<List<HealthRecord>> readRecords({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    String? syncCursor,
  });

  /// Revoke or reset granted health permissions.
  Future<void> revokePermissions();
}

/// Optional platform capabilities (Android Health Connect changes tokens,
/// history/background access, partial permission introspection, and store updates;
/// iOS HealthKit undetermined read-permission handling).
abstract class AdvancedHealthPlatformCapabilities {
  /// True when Health Connect exists on Android but requires an APK/Play update.
  Future<bool> isHealthStoreUpdateRequired();

  /// Open Play Store / system screen to install or update Health Connect.
  Future<void> installHealthStore();

  /// Returns the subset of [types] currently permitted, where determinable.
  Future<List<HealthDataType>> checkGrantedTypes(List<HealthDataType> types);

  /// True when the OS intentionally obscures read permission denial (iOS HealthKit).
  Future<bool> isAuthorizationUndetermined(List<HealthDataType> types);

  /// Whether >30 day historical read permission is authorized (Android Health Connect).
  Future<bool?> isHistoryAuthorized();

  /// Request >30 day historical read permission where supported.
  Future<bool> requestHistoryAuthorization();

  /// Whether background health sync permission is authorized (Android Health Connect).
  Future<bool?> isBackgroundAuthorized();

  /// Request background health sync permission where supported.
  Future<bool> requestBackgroundAuthorization();

  /// Read incremental changes since [syncCursor], falling back safely to [fallbackStartTime]..[endTime]
  /// if no cursor exists or the cursor expired.
  Future<HealthIncrementalReadResult> readIncrementalChanges({
    required List<HealthDataType> types,
    required DateTime fallbackStartTime,
    required DateTime endTime,
    String? syncCursor,
  });
}

