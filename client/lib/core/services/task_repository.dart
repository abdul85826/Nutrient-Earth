// ==============================================================================
// Nutrient Earth — Authentic Daily Task Repository
// Manages genuine user daily plan tasks with Supabase persistence and RLS isolation.
// Strictly enforces zero fabricated tasks for fresh user accounts.
// ==============================================================================

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../../features/today/state/today_state.dart';

abstract class TaskRepository {
  Future<List<DailyPlanTask>> getDailyTasks({String? userId});
  Future<DailyPlanTask?> createTask(DailyPlanTask task, {String? userId});
  Future<bool> toggleTaskCompletion(String taskId, bool isCompleted, {String? userId});
  Future<bool> updateTaskSchedule(DailyPlanTask task, {String? userId});
  Future<bool> deleteTask(String taskId, {String? userId});
}

class SupabaseTaskRepository implements TaskRepository {
  const SupabaseTaskRepository();

  static const String _taskColumns =
      'id, title, note, scheduled_time, is_completed, is_up_next, goal_category';
  static const String _taskCachePrefix = 'ne_daily_tasks_cache_';
  static const String _statusMetaPrefix = 'ne_status:';

  static String? _encodeGoalCategory(DailyPlanTask task) {
    final cleanCategory = task.goalCategory?.trim();
    if (task.status == DailyPlanTaskStatus.scheduled ||
        task.status == DailyPlanTaskStatus.completed) {
      return (cleanCategory == null || cleanCategory.isEmpty) ? null : cleanCategory;
    }
    return '$_statusMetaPrefix${task.status.name}|${cleanCategory ?? ''}';
  }

  static DailyPlanTaskStatus _parseStatusName(
    String? rawName, {
    required bool isCompleted,
  }) {
    if (isCompleted) return DailyPlanTaskStatus.completed;
    final clean = rawName?.trim();
    if (clean == null || clean.isEmpty) return DailyPlanTaskStatus.scheduled;
    for (final value in DailyPlanTaskStatus.values) {
      if (value.name == clean) return value;
    }
    return DailyPlanTaskStatus.scheduled;
  }

  static DailyPlanTask _taskFromMap(
    Map<String, dynamic> map, {
    DailyPlanTask? fallback,
  }) {
    final isCompleted = map['is_completed'] == true;
    final rawMeta = map['goal_category']?.toString();
    String? parsedCategory = rawMeta;
    String? statusToken = map['status']?.toString();

    if (rawMeta != null && rawMeta.startsWith(_statusMetaPrefix)) {
      final body = rawMeta.substring(_statusMetaPrefix.length);
      final sepIdx = body.indexOf('|');
      if (sepIdx >= 0) {
        statusToken ??= body.substring(0, sepIdx);
        final catPart = body.substring(sepIdx + 1).trim();
        parsedCategory = catPart.isEmpty ? null : catPart;
      }
    } else if (parsedCategory != null && parsedCategory.trim().isEmpty) {
      parsedCategory = null;
    }

    return DailyPlanTask(
      id: map['id']?.toString() ?? fallback?.id ?? '',
      title: map['title']?.toString() ?? fallback?.title ?? '',
      note: map['note']?.toString() ?? fallback?.note ?? '',
      timeString: map['scheduled_time']?.toString() ?? fallback?.timeString ?? '',
      isCompleted: isCompleted,
      isUpNext: map['is_up_next'] == true,
      status: _parseStatusName(statusToken, isCompleted: isCompleted),
      goalCategory: parsedCategory ?? fallback?.goalCategory,
    );
  }

  static Map<String, dynamic> _cacheJsonForTask(DailyPlanTask t) => {
        'id': t.id,
        'title': t.title,
        'note': t.note,
        'scheduled_time': t.timeString,
        'is_completed': t.isCompleted,
        'is_up_next': t.isUpNext,
        'status': t.status.name,
        if (t.goalCategory != null) 'goal_category': t.goalCategory,
      };

  Future<void> _saveCachedTasks(String userId, List<DailyPlanTask> tasks) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonEncode(tasks.map(_cacheJsonForTask).toList());
      await prefs.setString('$_taskCachePrefix$userId', raw);
    } catch (_) {}
  }

  Future<List<DailyPlanTask>?> _loadCachedTasks(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_taskCachePrefix$userId');
      if (raw == null || raw.isEmpty) return null;
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => _taskFromMap(Map<String, dynamic>.from(item as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<DailyPlanTask>> getDailyTasks({String? userId}) async {
    final client = SupabaseConfig.client;
    if (client == null) return const [];

    final targetUserId = userId ?? client.auth.currentUser?.id;
    if (targetUserId == null) return const [];

    try {
      final data = await client
          .from('user_daily_tasks')
          .select(_taskColumns)
          .eq('user_id', targetUserId)
          .order('created_at', ascending: true)
          .limit(200);

      final list = (data as List<dynamic>?) ?? [];
      final tasks = list
          .map((item) => _taskFromMap(Map<String, dynamic>.from(item as Map)))
          .toList();
      await _saveCachedTasks(targetUserId, tasks);
      return tasks;
    } catch (_) {
      final cached = await _loadCachedTasks(targetUserId);
      if (cached != null) return cached;
      rethrow;
    }
  }

  @override
  Future<DailyPlanTask?> createTask(DailyPlanTask task, {String? userId}) async {
    final client = SupabaseConfig.client;
    if (client == null) return null;

    final targetUserId = userId ?? client.auth.currentUser?.id;
    if (targetUserId == null) return null;

    try {
      final encodedCategory = _encodeGoalCategory(task);
      final inserted = await client.from('user_daily_tasks').insert({
        'user_id': targetUserId,
        'title': task.title,
        'note': task.note,
        'scheduled_time': task.timeString,
        'is_completed': task.isCompleted,
        'is_up_next': task.isUpNext,
        if (encodedCategory != null) 'goal_category': encodedCategory,
      }).select(_taskColumns).maybeSingle();

      if (inserted != null) {
        final created = _taskFromMap(
          Map<String, dynamic>.from(inserted as Map),
          fallback: task,
        );
        final cached = await _loadCachedTasks(targetUserId);
        if (cached != null) {
          await _saveCachedTasks(targetUserId, [...cached, created]);
        }
        return created;
      }
      return task;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> toggleTaskCompletion(String taskId, bool isCompleted, {String? userId}) async {
    final client = SupabaseConfig.client;
    if (client == null) return false;

    final targetUserId = userId ?? client.auth.currentUser?.id;
    if (targetUserId == null) return false;

    try {
      await client
          .from('user_daily_tasks')
          .update({'is_completed': isCompleted, 'updated_at': DateTime.now().toIso8601String()})
          .eq('id', taskId)
          .eq('user_id', targetUserId);
      final cached = await _loadCachedTasks(targetUserId);
      if (cached != null) {
        await _saveCachedTasks(
          targetUserId,
          cached
              .map((t) => t.id == taskId ? t.copyWith(isCompleted: isCompleted) : t)
              .toList(),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> updateTaskSchedule(DailyPlanTask task, {String? userId}) async {
    final client = SupabaseConfig.client;
    if (client == null) return false;

    final targetUserId = userId ?? client.auth.currentUser?.id;
    if (targetUserId == null || task.id.trim().isEmpty) return false;

    try {
      await client
          .from('user_daily_tasks')
          .update({
            'scheduled_time': task.timeString,
            'is_completed': task.isCompleted,
            'is_up_next': task.isUpNext,
            'goal_category': _encodeGoalCategory(task),
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('id', task.id)
          .eq('user_id', targetUserId);
      final cached = await _loadCachedTasks(targetUserId);
      if (cached != null) {
        await _saveCachedTasks(
          targetUserId,
          cached.map((t) => t.id == task.id ? task : t).toList(),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Evicts a single task from the per-user offline task cache.
  Future<void> evictTaskFromCache(String targetUserId, String taskId) async {
    final cached = await _loadCachedTasks(targetUserId);
    if (cached == null) return;
    await _saveCachedTasks(
      targetUserId,
      cached.where((t) => t.id != taskId).toList(),
    );
  }

  @override
  Future<bool> deleteTask(String taskId, {String? userId}) async {
    final client = SupabaseConfig.client;
    if (client == null) return false;

    final targetUserId = userId ?? client.auth.currentUser?.id;
    if (targetUserId == null) return false;

    try {
      await client
          .from('user_daily_tasks')
          .delete()
          .eq('id', taskId)
          .eq('user_id', targetUserId);
      await evictTaskFromCache(targetUserId, taskId);
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// In-memory implementation for isolated testing without live Supabase instances.
class InMemoryTaskRepository implements TaskRepository {
  final Map<String, List<DailyPlanTask>> _storage = {};

  InMemoryTaskRepository([Map<String, List<DailyPlanTask>>? initialData]) {
    if (initialData != null) {
      _storage.addAll(initialData);
    }
  }

  @override
  Future<List<DailyPlanTask>> getDailyTasks({String? userId}) async {
    final key = userId ?? 'default_user';
    return List.unmodifiable(_storage[key] ?? []);
  }

  @override
  Future<DailyPlanTask?> createTask(DailyPlanTask task, {String? userId}) async {
    final key = userId ?? 'default_user';
    _storage.putIfAbsent(key, () => []);
    _storage[key]!.add(task);
    return task;
  }

  @override
  Future<bool> toggleTaskCompletion(String taskId, bool isCompleted, {String? userId}) async {
    final key = userId ?? 'default_user';
    final tasks = _storage[key];
    if (tasks == null) return false;

    final idx = tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return false;

    tasks[idx] = tasks[idx].copyWith(isCompleted: isCompleted);
    return true;
  }

  @override
  Future<bool> updateTaskSchedule(DailyPlanTask task, {String? userId}) async {
    final key = userId ?? 'default_user';
    final tasks = _storage[key];
    if (tasks == null) return false;

    final idx = tasks.indexWhere((t) => t.id == task.id);
    if (idx == -1) return false;

    tasks[idx] = task;
    return true;
  }

  @override
  Future<bool> deleteTask(String taskId, {String? userId}) async {
    final key = userId ?? 'default_user';
    final tasks = _storage[key];
    if (tasks == null) return false;

    tasks.removeWhere((t) => t.id == taskId);
    return true;
  }
}

final taskRepositoryProvider = Provider<TaskRepository>((ref) {
  return const SupabaseTaskRepository();
});
