// ==============================================================================
// Nutrient Earth — Authenticated User Feedback Repository
// Persists categorized feedback directly to public.user_intelligence_feedback
// with strict auth.uid() == user_id ownership enforcement and user-scoped offline recovery.
// ==============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/supabase_config.dart';

class FeedbackRecord {
  final String id;
  final String userId;
  final String? messageId;
  final int rating;
  final String category;
  final String feedbackText;
  final DateTime createdAt;
  final bool persistedRemotely;

  const FeedbackRecord({
    required this.id,
    required this.userId,
    this.messageId,
    required this.rating,
    required this.category,
    required this.feedbackText,
    required this.createdAt,
    this.persistedRemotely = true,
  });

  String get statusLabel =>
      persistedRemotely ? 'Recorded in Research Queue' : 'Saved Locally (Pending Sync)';

  factory FeedbackRecord.fromJson(
    Map<String, dynamic> json, {
    bool persistedRemotely = true,
  }) {
    return FeedbackRecord(
      id: json['id']?.toString() ?? const Uuid().v4(),
      userId: json['user_id']?.toString() ?? '',
      messageId: json['message_id']?.toString(),
      rating: (json['rating'] as num?)?.toInt() ?? 1,
      category: json['category']?.toString() ?? 'general',
      feedbackText: json['feedback_text']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now().toUtc(),
      persistedRemotely:
          (json['persisted_remotely'] as bool?) ?? persistedRemotely,
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'user_id': userId,
        if (messageId != null) 'message_id': messageId,
        'rating': rating,
        'category': category,
        'feedback_text': feedbackText,
        'created_at': createdAt.toUtc().toIso8601String(),
        'persisted_remotely': persistedRemotely,
      };
}

abstract class FeedbackRepository {
  Future<FeedbackRecord> submitFeedback({
    required String userId,
    required String feedbackText,
    int rating = 1,
    String category = 'general',
    String? messageId,
  });

  Future<List<FeedbackRecord>> getFeedbackHistory({
    required String userId,
    int limit = 50,
  });
}

class SupabaseFeedbackRepository implements FeedbackRepository {
  static const String _cachePrefix = 'ne_feedback_history_';

  const SupabaseFeedbackRepository();

  Future<void> _saveCached(String userId, List<FeedbackRecord> records) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(records.map((r) => r.toCacheJson()).toList());
      await prefs.setString('$_cachePrefix$userId', encoded);
    } catch (_) {}
  }

  Future<List<FeedbackRecord>> _loadCached(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_cachePrefix$userId');
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => FeedbackRecord.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<FeedbackRecord> submitFeedback({
    required String userId,
    required String feedbackText,
    int rating = 1,
    String category = 'general',
    String? messageId,
  }) async {
    final trimmedUserId = userId.trim();
    final cleanText = feedbackText.trim();
    if (trimmedUserId.isEmpty) {
      throw StateError('Authentication required to submit feedback.');
    }
    if (cleanText.isEmpty) {
      throw ArgumentError('Feedback text cannot be empty.');
    }

    final normalizedRating = rating == -1 ? -1 : 1;
    final normalizedCategory =
        category.trim().isEmpty ? 'general' : category.trim();

    final client = SupabaseConfig.client;
    final authUserId = client?.auth.currentUser?.id.trim();

    if (client != null && authUserId != null) {
      if (authUserId != trimmedUserId) {
        throw StateError('Cross-account feedback submission is forbidden.');
      }
      final payload = <String, dynamic>{
        'user_id': trimmedUserId,
        'rating': normalizedRating,
        'category': normalizedCategory,
        'feedback_text': cleanText,
        if (messageId != null && messageId.trim().isNotEmpty)
          'message_id': messageId.trim(),
      };
      final inserted = await client
          .from('user_intelligence_feedback')
          .insert(payload)
          .select('id, user_id, message_id, rating, category, feedback_text, created_at')
          .single();

      final record = FeedbackRecord.fromJson(
        Map<String, dynamic>.from(inserted),
        persistedRemotely: true,
      );
      final cached = await _loadCached(trimmedUserId);
      await _saveCached(trimmedUserId, [
        record,
        ...cached.where((r) => r.id != record.id),
      ]);
      return record;
    }

    throw StateError('Authenticated backend session required to submit feedback.');
  }

  @override
  Future<List<FeedbackRecord>> getFeedbackHistory({
    required String userId,
    int limit = 50,
  }) async {
    final trimmedUserId = userId.trim();
    if (trimmedUserId.isEmpty) return const [];

    final client = SupabaseConfig.client;
    final authUserId = client?.auth.currentUser?.id.trim();

    if (client != null && authUserId == trimmedUserId) {
      final rows = await client
          .from('user_intelligence_feedback')
          .select('id, user_id, message_id, rating, category, feedback_text, created_at')
          .eq('user_id', trimmedUserId)
          .order('created_at', ascending: false)
          .limit(limit);
      final records = (rows as List<dynamic>)
          .map(
            (e) => FeedbackRecord.fromJson(
              Map<String, dynamic>.from(e as Map),
              persistedRemotely: true,
            ),
          )
          .toList();
      await _saveCached(trimmedUserId, records);
      return records;
    }

    return _loadCached(trimmedUserId);
  }
}

class InMemoryFeedbackRepository implements FeedbackRepository {
  final Map<String, List<FeedbackRecord>> _store = {};

  @override
  Future<FeedbackRecord> submitFeedback({
    required String userId,
    required String feedbackText,
    int rating = 1,
    String category = 'general',
    String? messageId,
  }) async {
    final cleanText = feedbackText.trim();
    if (userId.trim().isEmpty) {
      throw StateError('User ID required.');
    }
    if (cleanText.isEmpty) {
      throw ArgumentError('Feedback text cannot be empty.');
    }
    final record = FeedbackRecord(
      id: const Uuid().v4(),
      userId: userId.trim(),
      messageId: messageId,
      rating: rating == -1 ? -1 : 1,
      category: category.trim().isEmpty ? 'general' : category.trim(),
      feedbackText: cleanText,
      createdAt: DateTime.now().toUtc(),
      persistedRemotely: true,
    );
    _store.putIfAbsent(userId.trim(), () => []).insert(0, record);
    return record;
  }

  @override
  Future<List<FeedbackRecord>> getFeedbackHistory({
    required String userId,
    int limit = 50,
  }) async {
    return List.unmodifiable((_store[userId.trim()] ?? const []).take(limit));
  }
}

final feedbackRepositoryProvider = Provider<FeedbackRepository>((ref) {
  return const SupabaseFeedbackRepository();
});
