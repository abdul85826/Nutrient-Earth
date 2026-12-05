// ==============================================================================
// Nutrient Earth — Streak Engine Service
// Authoritative server-backed user streak engine with timezone awareness,
// immutable qualifying activity history, and offline fallback resiliency.
// ==============================================================================

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/supabase_config.dart';
import '../../domain/streak/qualifying_activity_models.dart';
import '../../domain/streak/streak_calculator.dart';

abstract class StreakEngineService {
  Future<UserStreakSummary> recordActivity({
    required String userId,
    required QualifyingActivityType activityType,
    String? sourceRecordReference,
    Map<String, dynamic>? metadata,
    String? idempotencyKey,
    String? ianaTimezone,
  });

  Future<UserStreakSummary> getStreakSummary({
    required String userId,
    String? ianaTimezone,
  });

  Future<UserStreakSummary> reconcileStreak({
    required String userId,
  });

  Future<List<QualifyingActivityEvent>> getActivityHistory({
    required String userId,
    int limit = 50,
  });
}

class SupabaseStreakEngineService implements StreakEngineService {
  final SharedPreferences? _prefs;

  const SupabaseStreakEngineService([this._prefs]);

  static const String _streakCachePrefix = 'ne_streak_cache_';
  static const String _offlineIdemPrefix = 'ne_streak_idem_';
  static const String _pendingSyncPrefix = 'ne_streak_pending_';

  String _resolveTimezoneDescriptor(String? explicitTimezone) {
    if (explicitTimezone != null && explicitTimezone.trim().isNotEmpty) {
      return explicitTimezone.trim();
    }
    final localNow = DateTime.now();
    final offset = localNow.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absMin = offset.inMinutes.abs();
    final hh = (absMin ~/ 60).toString().padLeft(2, '0');
    final mm = (absMin % 60).toString().padLeft(2, '0');
    final tzName = localNow.timeZoneName.trim();
    return tzName.isNotEmpty ? '$tzName (UTC$sign$hh:$mm)' : 'UTC$sign$hh:$mm';
  }

  @override
  Future<UserStreakSummary> recordActivity({
    required String userId,
    required QualifyingActivityType activityType,
    String? sourceRecordReference,
    Map<String, dynamic>? metadata,
    String? idempotencyKey,
    String? ianaTimezone,
  }) async {
    final tz = _resolveTimezoneDescriptor(ianaTimezone);
    final nowUtc = DateTime.now().toUtc();
    final localDate = StreakCalculator.formatLocalDate(nowUtc);
    final refPart = (sourceRecordReference != null && sourceRecordReference.trim().isNotEmpty)
        ? sourceRecordReference.trim()
        : 'daily';
    final key = idempotencyKey ?? '${userId}_${activityType.wireName}_${localDate}_$refPart';

    final client = SupabaseConfig.client;
    if (client != null && client.auth.currentUser != null) {
      try {
        await _flushPendingOfflineEvents(userId);
        Future<Map<String, dynamic>?> invokeRecord(String effectiveKey) async {
          final payload = <String, dynamic>{
            'p_event_type': activityType.wireName,
            'p_local_date': localDate,
            'p_timezone_id': tz,
            'p_event_data': {
              ...?metadata,
              'source_reference': sourceRecordReference,
            },
            'p_idempotency_key': effectiveKey,
          };
          final res = await client.rpc('record_qualifying_activity', params: payload);
          return res is Map ? Map<String, dynamic>.from(res) : null;
        }

        var response = await invokeRecord(key);
        final isAlreadyQualifiedToday = response != null &&
            (response['already_qualified_today'] == true ||
                response['is_today_qualified'] == true) &&
            ((response['current_streak'] as num?)?.toInt() ?? 0) > 0;
        final needsRecheck = response != null &&
            activityType.isEligibleForStreak &&
            (response['is_today_qualified'] == false ||
                (response['status'] == 'duplicate_ignored' &&
                    !isAlreadyQualifiedToday));
        if (needsRecheck) {
          // If an earlier task check was revoked and user re-checked the same task today,
          // re-record under a fresh cycle key so today's qualification is restored accurately.
          // Also covers SQL `already_qualified_today: null` when last_qualifying_date was reverted to NULL.
          response = await invokeRecord('${key}_recheck_${nowUtc.millisecondsSinceEpoch}');
        }

        if (response != null) {
          final currentStreak = (response['current_streak'] as num?)?.toInt() ?? 0;
          final qualified = (response['is_today_qualified'] as bool?) ??
              (currentStreak > 0 || response['already_qualified_today'] == true);
          final summary = UserStreakSummary(
            userId: userId,
            currentStreak: currentStreak,
            longestStreak: (response['longest_streak'] as num?)?.toInt() ?? currentStreak,
            lastQualifyingDate: response['last_qualifying_date']?.toString() ??
                (qualified ? localDate : null),
            qualifiedActivityDays: (response['qualified_activity_days'] as num?)?.toInt() ??
                (qualified ? 1 : 0),
            isTodayQualified: qualified,
            lastCalculatedAt: DateTime.now().toUtc(),
          );
          await _cacheSummary(summary);
          await _markOfflineIdem(userId, localDate, key);
          return summary;
        }
      } catch (e) {
        debugPrint('[StreakEngine] Supabase RPC failed; queuing offline qualifying event: $e');
      }
    }

    // Queue offline qualifying event for automatic sync upon reconnect & update local cache
    if (activityType.isEligibleForStreak) {
      await _enqueuePendingOfflineEvent(
        userId: userId,
        event: {
          'activity_type': activityType.wireName,
          'local_date': localDate,
          'timezone_id': tz,
          'source_reference': sourceRecordReference,
          'metadata': metadata ?? const {},
          'idempotency_key': key,
        },
      );
    }
    return _recordOffline(
      userId: userId,
      activityType: activityType,
      localDate: localDate,
      tz: tz,
      idempotencyKey: key,
      sourceRef: sourceRecordReference,
    );
  }

  /// Reverts today's streak qualification when the user unchecks all completed tasks for today.
  Future<UserStreakSummary> revertTodayTaskQualification({
    required String userId,
    required int remainingCompletedTasksToday,
    String? ianaTimezone,
  }) async {
    if (remainingCompletedTasksToday > 0) {
      return getStreakSummary(userId: userId, ianaTimezone: ianaTimezone);
    }

    final now = DateTime.now().toUtc();
    final localDate = StreakCalculator.formatLocalDate(now);

    final history = await getActivityHistory(userId: userId, limit: 30);
    final nonTaskToday = history.any(
      (e) =>
          e.userLocalDate == localDate &&
          e.qualificationResult &&
          e.activityType != QualifyingActivityType.dailyTaskCompleted,
    );
    if (nonTaskToday) {
      return getStreakSummary(userId: userId, ianaTimezone: ianaTimezone);
    }

    final cached = await _getCachedSummary(userId);
    final previousDates = history
        .where((e) => e.qualificationResult && e.userLocalDate != localDate)
        .map((e) => e.userLocalDate)
        .toList();

    final yesterdayDate = StreakCalculator.formatLocalDate(
      now.subtract(const Duration(days: 1)),
    );
    final decrementedStreak = cached != null
        ? (cached.currentStreak - 1).clamp(0, 10000)
        : 0;

    final rebuilt = previousDates.isNotEmpty
        ? StreakCalculator.calculateFromHistory(
            userId: userId,
            qualifyingLocalDates: previousDates,
            currentLocalDate: localDate,
          )
        : (cached != null && cached.lastQualifyingDate == localDate
            ? UserStreakSummary(
                userId: userId,
                currentStreak: decrementedStreak,
                longestStreak: cached.longestStreak,
                lastQualifyingDate: decrementedStreak > 0 ? yesterdayDate : null,
                qualifiedActivityDays: (cached.qualifiedActivityDays - 1).clamp(0, 10000),
                isTodayQualified: false,
                lastCalculatedAt: now,
              )
            : UserStreakSummary.initial(userId));

    await _cacheSummary(rebuilt);
    await _clearOfflineIdemForDate(userId, localDate);

    final client = SupabaseConfig.client;
    if (client != null && client.auth.currentUser != null) {
      try {
        await client.from('user_streaks').update({
          'current_streak': rebuilt.currentStreak,
          'last_qualifying_date': rebuilt.lastQualifyingDate,
          'qualified_activity_days': rebuilt.qualifiedActivityDays,
          'is_today_qualified': false,
          'updated_at': now.toIso8601String(),
        }).eq('user_id', userId);
      } catch (e) {
        debugPrint('[StreakEngine] Revert streak update note: $e');
      }
    }

    return rebuilt;
  }

  @override
  Future<UserStreakSummary> getStreakSummary({
    required String userId,
    String? ianaTimezone,
  }) async {
    final tz = _resolveTimezoneDescriptor(ianaTimezone);
    final now = DateTime.now().toUtc();
    final localDate = StreakCalculator.formatLocalDate(now);

    final client = SupabaseConfig.client;
    if (client != null && client.auth.currentUser != null) {
      try {
        await _flushPendingOfflineEvents(userId);
        final response = await client.rpc(
          'get_user_streak',
          params: {
            'p_local_date': localDate,
            'p_timezone_id': tz,
          },
        );
        if (response != null && response is Map) {
          final summary = UserStreakSummary(
            userId: userId,
            currentStreak: (response['current_streak'] as num?)?.toInt() ?? 0,
            longestStreak: (response['longest_streak'] as num?)?.toInt() ?? 0,
            lastQualifyingDate: response['last_qualifying_date']?.toString(),
            qualifiedActivityDays: (response['qualified_activity_days'] as num?)?.toInt() ?? 0,
            isTodayQualified: response['is_today_qualified'] == true,
            lastCalculatedAt: DateTime.now().toUtc(),
          );
          await _cacheSummary(summary);
          return summary;
        }
      } catch (e) {
        debugPrint('[StreakEngine] Get streak RPC note: $e');
      }
    }

    // Cached or default state
    final cached = await _getCachedSummary(userId);
    if (cached != null) {
      final effectiveStreak = StreakCalculator.evaluateCurrentStreak(
        recordedStreak: cached.currentStreak,
        lastQualifyingDate: cached.lastQualifyingDate,
        currentLocalDate: localDate,
      );
      return cached.copyWith(
        currentStreak: effectiveStreak,
        isTodayQualified: (cached.lastQualifyingDate == localDate),
      );
    }

    return UserStreakSummary.initial(userId);
  }

  @override
  Future<UserStreakSummary> reconcileStreak({
    required String userId,
  }) async {
    final client = SupabaseConfig.client;
    if (client != null && client.auth.currentUser != null) {
      try {
        final response = await client.rpc('recalculate_user_streak', params: {
          'p_target_user_id': userId,
        });
        if (response != null && response is Map) {
          final now = DateTime.now().toUtc();
          final localDate = StreakCalculator.formatLocalDate(now);
          final summary = UserStreakSummary(
            userId: userId,
            currentStreak: (response['current_streak'] as num?)?.toInt() ?? 0,
            longestStreak: (response['longest_streak'] as num?)?.toInt() ?? 0,
            lastQualifyingDate: response['last_qualifying_date']?.toString(),
            qualifiedActivityDays: (response['qualified_activity_days'] as num?)?.toInt() ?? 0,
            isTodayQualified: (response['last_qualifying_date']?.toString() == localDate),
            lastCalculatedAt: DateTime.now().toUtc(),
          );
          await _cacheSummary(summary);
          return summary;
        }
      } catch (e) {
        debugPrint('[StreakEngine] Reconcile RPC note: $e');
      }
    }

    return getStreakSummary(userId: userId);
  }

  @override
  Future<List<QualifyingActivityEvent>> getActivityHistory({
    required String userId,
    int limit = 50,
  }) async {
    final client = SupabaseConfig.client;
    if (client == null) return const [];

    try {
      final data = await client
          .from('user_activity_events')
          .select()
          .eq('user_id', userId)
          .eq('qualification_result', true)
          .order('user_local_date', ascending: false)
          .limit(limit);

      final list = (data as List<dynamic>?) ?? [];
      return list.map((item) => QualifyingActivityEvent.fromJson(Map<String, dynamic>.from(item as Map))).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<UserStreakSummary> _recordOffline({
    required String userId,
    required QualifyingActivityType activityType,
    required String localDate,
    required String tz,
    required String idempotencyKey,
    String? sourceRef,
  }) async {
    if (!activityType.isEligibleForStreak) {
      return getStreakSummary(userId: userId, ianaTimezone: tz);
    }

    final existingKeys = await _getOfflineIdemKeys(userId, localDate);
    final cached = await _getCachedSummary(userId) ?? UserStreakSummary.initial(userId);
    if (existingKeys.contains(idempotencyKey) && cached.lastQualifyingDate == localDate) {
      return cached;
    }
    int newCurrent;
    int newLongest;
    int newTotalDays = cached.qualifiedActivityDays;

    if (cached.lastQualifyingDate == localDate) {
      newCurrent = cached.currentStreak;
      newLongest = cached.longestStreak;
    } else if (cached.lastQualifyingDate != null &&
        StreakCalculator.areConsecutiveDays(cached.lastQualifyingDate!, localDate)) {
      newCurrent = cached.currentStreak + 1;
      newLongest = newCurrent > cached.longestStreak ? newCurrent : cached.longestStreak;
      newTotalDays += 1;
    } else {
      newCurrent = 1;
      newLongest = cached.longestStreak > 0 ? cached.longestStreak : 1;
      newTotalDays += 1;
    }

    final updated = UserStreakSummary(
      userId: userId,
      currentStreak: newCurrent,
      longestStreak: newLongest,
      lastQualifyingDate: localDate,
      qualifiedActivityDays: newTotalDays,
      isTodayQualified: true,
      lastCalculatedAt: DateTime.now().toUtc(),
    );

    await _cacheSummary(updated);
    await _markOfflineIdem(userId, localDate, idempotencyKey);
    return updated;
  }

  Future<List<String>> _getOfflineIdemKeys(String userId, String localDate) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      return prefs.getStringList('$_offlineIdemPrefix${userId}_$localDate') ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _markOfflineIdem(String userId, String localDate, String key) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final list = List<String>.from(
        prefs.getStringList('$_offlineIdemPrefix${userId}_$localDate') ?? const [],
      );
      if (!list.contains(key)) {
        list.add(key);
        await prefs.setStringList('$_offlineIdemPrefix${userId}_$localDate', list);
      }
    } catch (_) {}
  }

  Future<void> _clearOfflineIdemForDate(String userId, String localDate) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.remove('$_offlineIdemPrefix${userId}_$localDate');
      final pendingKey = '$_pendingSyncPrefix$userId';
      final raw = prefs.getString(pendingKey);
      if (raw != null && raw.isNotEmpty) {
        final list = List<Map<String, dynamic>>.from(
          (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
        list.removeWhere(
          (e) =>
              e['local_date'] == localDate &&
              (e['activity_type'] == QualifyingActivityType.dailyTaskCompleted.wireName ||
                  e['activity_type'] == 'task_completed'),
        );
        if (list.isEmpty) {
          await prefs.remove(pendingKey);
        } else {
          await prefs.setString(pendingKey, jsonEncode(list));
        }
      }
    } catch (_) {}
  }

  Future<void> _cacheSummary(UserStreakSummary summary) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString('$_streakCachePrefix${summary.userId}', jsonEncode(summary.toJson()));
    } catch (_) {}
  }

  Future<void> _enqueuePendingOfflineEvent({
    required String userId,
    required Map<String, dynamic> event,
  }) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final key = '$_pendingSyncPrefix$userId';
      final raw = prefs.getString(key);
      final list = raw != null
          ? List<Map<String, dynamic>>.from(
              (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)),
            )
          : <Map<String, dynamic>>[];
      final idem = event['idempotency_key']?.toString();
      if (idem != null && list.any((e) => e['idempotency_key'] == idem)) {
        return;
      }
      list.add(event);
      await prefs.setString(key, jsonEncode(list));
    } catch (_) {}
  }

  Future<void> _flushPendingOfflineEvents(String userId) async {
    final client = SupabaseConfig.client;
    if (client == null || client.auth.currentUser == null) return;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final key = '$_pendingSyncPrefix$userId';
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return;
      final list = List<Map<String, dynamic>>.from(
        (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      if (list.isEmpty) return;
      list.sort((a, b) => (a['local_date']?.toString() ?? '').compareTo(b['local_date']?.toString() ?? ''));
      final remaining = <Map<String, dynamic>>[];
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        try {
          await client.rpc('record_qualifying_activity', params: {
            'p_event_type': item['activity_type']?.toString() ?? 'daily_task_completed',
            'p_local_date': item['local_date']?.toString() ?? StreakCalculator.formatLocalDate(DateTime.now().toUtc()),
            'p_timezone_id': item['timezone_id']?.toString() ?? 'UTC',
            'p_event_data': {
              if (item['metadata'] is Map) ...Map<String, dynamic>.from(item['metadata'] as Map),
              'source_reference': item['source_reference'],
              'synced_from_offline_queue': true,
            },
            'p_idempotency_key': item['idempotency_key']?.toString(),
          });
        } catch (_) {
          remaining.addAll(list.sublist(i));
          break;
        }
      }
      if (remaining.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, jsonEncode(remaining));
      }
    } catch (_) {}
  }

  Future<UserStreakSummary?> _getCachedSummary(String userId) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final str = prefs.getString('$_streakCachePrefix$userId');
      if (str != null) {
        return UserStreakSummary.fromJson(jsonDecode(str) as Map<String, dynamic>);
      }
    } catch (_) {}
    return null;
  }
}

/// In-memory implementation for isolated, hermetic unit tests.
class InMemoryStreakEngineService implements StreakEngineService {
  final Map<String, List<QualifyingActivityEvent>> _events = {};
  final Map<String, UserStreakSummary> _streaks = {};

  @override
  Future<UserStreakSummary> recordActivity({
    required String userId,
    required QualifyingActivityType activityType,
    String? sourceRecordReference,
    Map<String, dynamic>? metadata,
    String? idempotencyKey,
    String? ianaTimezone,
  }) async {
    final tz = ianaTimezone ?? 'UTC';
    final now = DateTime.now().toUtc();
    final localDate = StreakCalculator.formatLocalDate(now);

    // Idempotency check
    if (idempotencyKey != null) {
      final userEvents = _events[userId] ?? [];
      if (userEvents.any((e) => e.idempotencyKey == idempotencyKey)) {
        return _streaks[userId] ?? UserStreakSummary.initial(userId);
      }
    }

    final isEligible = activityType.isEligibleForStreak;

    final event = QualifyingActivityEvent(
      id: 'event-${DateTime.now().millisecondsSinceEpoch}-${_events[userId]?.length ?? 0}',
      userId: userId,
      activityType: activityType,
      eventTimestampUtc: now,
      userLocalDate: localDate,
      ianaTimezone: tz,
      qualificationResult: isEligible,
      sourceRecordReference: sourceRecordReference,
      createdAt: now,
      idempotencyKey: idempotencyKey,
    );

    _events.putIfAbsent(userId, () => []).add(event);

    if (!isEligible) {
      return _streaks[userId] ?? UserStreakSummary.initial(userId);
    }

    final current = _streaks[userId] ?? UserStreakSummary.initial(userId);
    int newCurrent;
    int newLongest;
    int newTotal = current.qualifiedActivityDays;

    if (current.lastQualifyingDate == localDate) {
      newCurrent = current.currentStreak;
      newLongest = current.longestStreak;
    } else if (current.lastQualifyingDate != null &&
        StreakCalculator.areConsecutiveDays(current.lastQualifyingDate!, localDate)) {
      newCurrent = current.currentStreak + 1;
      newLongest = newCurrent > current.longestStreak ? newCurrent : current.longestStreak;
      newTotal += 1;
    } else {
      newCurrent = 1;
      newLongest = current.longestStreak > 0 ? current.longestStreak : 1;
      newTotal += 1;
    }

    final updated = UserStreakSummary(
      userId: userId,
      currentStreak: newCurrent,
      longestStreak: newLongest,
      lastQualifyingDate: localDate,
      qualifiedActivityDays: newTotal,
      isTodayQualified: true,
      lastCalculatedAt: now,
    );

    _streaks[userId] = updated;
    return updated;
  }

  @override
  Future<UserStreakSummary> getStreakSummary({
    required String userId,
    String? ianaTimezone,
  }) async {
    final now = DateTime.now().toUtc();
    final localDate = StreakCalculator.formatLocalDate(now);
    final summary = _streaks[userId] ?? UserStreakSummary.initial(userId);

    final effectiveStreak = StreakCalculator.evaluateCurrentStreak(
      recordedStreak: summary.currentStreak,
      lastQualifyingDate: summary.lastQualifyingDate,
      currentLocalDate: localDate,
    );

    return summary.copyWith(
      currentStreak: effectiveStreak,
      isTodayQualified: (summary.lastQualifyingDate == localDate),
    );
  }

  @override
  Future<UserStreakSummary> reconcileStreak({
    required String userId,
  }) async {
    final events = _events[userId] ?? [];
    final qualifyingDates = events
        .where((e) => e.qualificationResult)
        .map((e) => e.userLocalDate)
        .toList();

    final now = DateTime.now().toUtc();
    final localDate = StreakCalculator.formatLocalDate(now);

    final rebuilt = StreakCalculator.calculateFromHistory(
      userId: userId,
      qualifyingLocalDates: qualifyingDates,
      currentLocalDate: localDate,
    );

    _streaks[userId] = rebuilt;
    return rebuilt;
  }

  Future<UserStreakSummary> revertTodayTaskQualification({
    required String userId,
    required int remainingCompletedTasksToday,
    String? ianaTimezone,
  }) async {
    if (remainingCompletedTasksToday > 0) {
      return getStreakSummary(userId: userId, ianaTimezone: ianaTimezone);
    }
    final now = DateTime.now().toUtc();
    final localDate = StreakCalculator.formatLocalDate(now);
    final list = _events[userId];
    if (list != null) {
      list.removeWhere(
        (e) =>
            e.userLocalDate == localDate &&
            e.activityType == QualifyingActivityType.dailyTaskCompleted,
      );
    }
    return reconcileStreak(userId: userId);
  }

  @override
  Future<List<QualifyingActivityEvent>> getActivityHistory({
    required String userId,
    int limit = 50,
  }) async {
    final list = _events[userId] ?? [];
    return list.reversed.take(limit).toList();
  }
}

final streakEngineServiceProvider = Provider<StreakEngineService>((ref) {
  return const SupabaseStreakEngineService();
});
