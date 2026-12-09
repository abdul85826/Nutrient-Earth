// ==============================================================================
// Nutrient Earth — Research Persistence Service
// Manages durable storage of research inquiries and structured answers in Supabase
// tables (public.ai_conversations and public.ai_messages) enforcing Row Level Security.
// ==============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../domain/workspace/workspace_models.dart';
import 'research_pipeline_service.dart';

class ResearchPersistenceService {
  ResearchPersistenceService._({SupabaseClient? client}) : _customClient = client;

  final SupabaseClient? _customClient;

  static final ResearchPersistenceService instance = ResearchPersistenceService._();

  /// Testing factory allowing dependency injection of a specific authenticated Supabase client.
  @visibleForTesting
  factory ResearchPersistenceService.forClient(SupabaseClient client) =>
      ResearchPersistenceService._(client: client);

  SupabaseClient? get _client => _customClient ?? SupabaseConfig.client;

  /// Creates or ensures a conversation row exists in public.ai_conversations.
  /// Crucially, when [conversationId] is supplied (e.g. client-generated UUID),
  /// verifies/upserts the row with ignoreDuplicates so subsequent message inserts
  /// never fail foreign-key constraints and existing titles/pins are preserved.
  Future<String?> getOrCreateConversation({
    String? conversationId,
    required String title,
    List<String> categories = const [WorkspaceCategory.general],
  }) async {
    final client = _client;
    if (client == null) return null;

    final user = client.auth.currentUser;
    if (user == null) return null;

    final safeTitle = title.length > 80 ? '${title.substring(0, 77)}...' : title;

    try {
      if (conversationId != null && conversationId.trim().isNotEmpty) {
        final trimmedId = conversationId.trim();
        await client.from('ai_conversations').upsert(
          {
            'id': trimmedId,
            'user_id': user.id,
            'title': safeTitle,
            'categories': categories.isEmpty ? const [WorkspaceCategory.general] : categories,
          },
          onConflict: 'id',
          ignoreDuplicates: true,
        );
        return trimmedId;
      }

      final insertResponse = await client
          .from('ai_conversations')
          .insert({
            'user_id': user.id,
            'title': safeTitle,
            'categories': categories.isEmpty ? const [WorkspaceCategory.general] : categories,
          })
          .select('id')
          .single();

      return insertResponse['id'] as String?;
    } catch (_) {
      // Gracefully handle persistence errors (e.g. offline, network disconnect)
      return null;
    }
  }

  /// Persists a single user message idempotently immediately on submission so
  /// failed or interrupted AI generations never lose the user's message.
  Future<bool> persistUserMessage({
    required String conversationId,
    required String messageId,
    required String query,
    DateTime? createdAt,
    Map<String, dynamic> metadata = const {},
  }) async {
    final client = _client;
    if (client == null) return false;
    final user = client.auth.currentUser;
    if (user == null) return false;

    try {
      await getOrCreateConversation(conversationId: conversationId, title: query);
      await client.from('ai_messages').upsert(
        {
          'id': messageId,
          'conversation_id': conversationId,
          'user_id': user.id,
          'is_user': true,
          'content': query,
          'metadata': metadata,
          if (createdAt != null) 'created_at': createdAt.toUtc().toIso8601String(),
        },
        onConflict: 'id',
        ignoreDuplicates: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Persists a single assistant message idempotently with citations & metadata.
  Future<bool> persistAssistantMessage({
    required String conversationId,
    required String messageId,
    required String content,
    DateTime? createdAt,
    List<ResearchCitation> citations = const [],
    String? evidenceBadge,
    String? uncertaintyDisclaimer,
    List<String> practicalSteps = const [],
    String? evidenceGap,
    Map<String, dynamic> metadata = const {},
  }) async {
    final client = _client;
    if (client == null) return false;
    final user = client.auth.currentUser;
    if (user == null) return false;

    try {
      final sourcesJson = citations.map((c) => c.toJson()).toList();
      await client.from('ai_messages').upsert(
        {
          'id': messageId,
          'conversation_id': conversationId,
          'user_id': user.id,
          'is_user': false,
          'content': content,
          'sources': sourcesJson,
          'evidence_quality': evidenceBadge,
          'uncertainty': uncertaintyDisclaimer,
          'practical_next_steps': practicalSteps,
          'missing_information_questions': evidenceGap != null ? [evidenceGap] : const [],
          'metadata': metadata,
          if (createdAt != null) 'created_at': createdAt.toUtc().toIso8601String(),
        },
        onConflict: 'id',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static const String _conversationMetaColumns =
      'id, user_id, title, project_id, categories, is_category_manual, '
      'is_title_manual, context_summary, last_message_preview, is_pinned, '
      'is_archived, created_at, updated_at, last_activity_at';
  static const String _messageColumns =
      'id, conversation_id, user_id, is_user, content, sources, '
      'evidence_quality, uncertainty, practical_next_steps, '
      'missing_information_questions, attached_report_id, metadata, created_at';

  /// Loads metadata for a single conversation owned by the authenticated user.
  Future<Map<String, dynamic>?> loadConversationMetadata(String conversationId) async {
    final client = _client;
    if (client == null) return null;
    final user = client.auth.currentUser;
    if (user == null) return null;

    try {
      final data = await client
          .from('ai_conversations')
          .select(_conversationMetaColumns)
          .eq('id', conversationId)
          .eq('user_id', user.id)
          .maybeSingle();
      return data;
    } catch (_) {
      return null;
    }
  }

  /// Persists a user query message and the generated ResearchAnswer message in public.ai_messages.
  /// Enforces RLS with the authenticated user's uid.
  Future<bool> persistInquiryAndAnswer({
    required String conversationId,
    required String query,
    required ResearchAnswer answer,
  }) async {
    final client = _client;
    if (client == null) return false;

    final user = client.auth.currentUser;
    if (user == null) return false;

    try {
      // 1. Insert user query and AI answer messages atomically in a single statement
      final sourcesJson = answer.citations.map((c) => c.toJson()).toList();

      // Explicit distinct timestamps: rows in one INSERT share a single
      // NOW() (transaction timestamp), so created_at ordering of the
      // user/assistant pair would otherwise be nondeterministic.
      final baseTime = DateTime.now().toUtc();

      await client.from('ai_messages').insert([
        {
          'conversation_id': conversationId,
          'user_id': user.id,
          'is_user': true,
          'content': query,
          'created_at': baseTime.toIso8601String(),
        },
        {
          'conversation_id': conversationId,
          'user_id': user.id,
          'created_at':
              baseTime.add(const Duration(milliseconds: 1)).toIso8601String(),
          'is_user': false,
          'content': answer.answerSummary,
          'sources': sourcesJson,
          'evidence_quality': answer.evidenceBadge,
          'uncertainty': answer.uncertaintyDisclaimer,
          'practical_next_steps': answer.practicalSteps,
          'missing_information_questions': answer.evidenceGap != null ? [answer.evidenceGap!] : [],
        },
      ]);

      return true;
    } catch (_) {
      return false;
    }
  }

  /// Loads recent research conversation summaries for the authenticated user.
  Future<List<Map<String, dynamic>>> loadRecentConversations({
    int limit = 25,
    bool includeArchived = false,
  }) async {
    final client = _client;
    if (client == null) return const [];

    final user = client.auth.currentUser;
    if (user == null) return const [];

    try {
      var q = client
          .from('ai_conversations')
          .select('id, title, categories, is_pinned, is_archived, updated_at, last_message_preview, created_at')
          .eq('user_id', user.id);

      if (!includeArchived) {
        q = q.eq('is_archived', false);
      }

      final data = await q
          .order('is_pinned', ascending: false)
          .order('updated_at', ascending: false)
          .limit(limit);

      return List<Map<String, dynamic>>.from(data);
    } catch (_) {
      return const [];
    }
  }

  /// Loads messages for an active conversation owned by the authenticated user.
  Future<List<Map<String, dynamic>>> loadConversationMessages(
    String conversationId, {
    int limit = 200,
  }) async {
    final client = _client;
    if (client == null) return const [];

    final user = client.auth.currentUser;
    if (user == null) return const [];

    try {
      final data = await client
          .from('ai_messages')
          .select(_messageColumns)
          .eq('conversation_id', conversationId)
          .eq('user_id', user.id)
          .order('created_at', ascending: true)
          // Tie-breaks legacy pairs stored with one shared NOW() timestamp:
          // within the same instant the user message precedes the answer.
          .order('is_user', ascending: false)
          .limit(limit.clamp(1, 500));

      return List<Map<String, dynamic>>.from(data);
    } catch (_) {
      return const [];
    }
  }

  /// Deletes a conversation owned by the authenticated user.
  /// Due to ON DELETE CASCADE on the composite foreign key, associated messages are automatically deleted.
  Future<bool> deleteConversation(String conversationId) async {
    final client = _client;
    if (client == null) return false;

    final user = client.auth.currentUser;
    if (user == null) return false;

    try {
      await client
          .from('ai_conversations')
          .delete()
          .eq('id', conversationId)
          .eq('user_id', user.id);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final researchPersistenceServiceProvider = Provider<ResearchPersistenceService>((ref) {
  return ResearchPersistenceService.instance;
});
