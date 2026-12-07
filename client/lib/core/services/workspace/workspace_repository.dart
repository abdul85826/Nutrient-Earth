// ==============================================================================
// Nutrient Earth — Workspace Repository Service
// Powers the Intelligence Workspace:
// - Conversation History & Autosave
// - Research Projects & Groupings
// - Saved Intelligence Bookmarks
// - Universal Cross-Entity Search
// ==============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/supabase_config.dart';
import '../../domain/workspace/workspace_models.dart';

abstract class WorkspaceRepository {
  // Conversations
  Future<List<WorkspaceConversation>> getConversations({
    required String userId,
    String? projectId,
    String? category,
    bool includeArchived = false,
    bool archivedOnly = false,
    int limit = 50,
    int offset = 0,
  });

  Future<WorkspaceConversation> createConversation({
    required String userId,
    required String title,
    String? id,
    String? projectId,
    List<String> categories = const [WorkspaceCategory.general],
    bool isTitleManual = false,
    bool isCategoryManual = false,
    String? lastMessagePreview,
  });

  Future<void> updateConversation({
    required String conversationId,
    String? title,
    bool? isTitleManual,
    List<String>? categories,
    bool? isCategoryManual,
    String? contextSummary,
    String? lastMessagePreview,
    String? projectId,
    bool? isPinned,
    bool? isArchived,
  });

  Future<void> deleteConversation(String conversationId);

  /// Updates local message search cache for immediate message-content search
  /// in offline, test, or freshly-streamed sessions.
  void indexMessageForSearch({
    required String userId,
    required String conversationId,
    required String messageId,
    required String content,
    required bool isUser,
    required DateTime timestamp,
  });

  // Projects
  Future<List<WorkspaceProject>> getProjects({
    required String userId,
    bool includeArchived = false,
  });

  Future<WorkspaceProject> createProject({
    required String userId,
    required String name,
    String? description,
    String colorHex = '#00251D',
  });

  Future<void> updateProject({
    required String projectId,
    String? name,
    String? description,
    String? colorHex,
    bool? isArchived,
  });

  Future<void> deleteProject(String projectId);

  // Saved Intelligence
  Future<List<WorkspaceSavedItem>> getSavedItems({
    required String userId,
    String? projectId,
    SavedItemType? type,
  });

  Future<WorkspaceSavedItem> saveItem(WorkspaceSavedItem item);

  Future<void> deleteSavedItem(String itemId);

  // Universal Search
  Future<List<UniversalSearchResult>> searchEverything({
    required String userId,
    required String query,
    bool includeArchived = false,
    String? category,
    int limit = 20,
    int offset = 0,
  });
}

class _CachedMessageEntry {
  final String messageId;
  final String conversationId;
  final String content;
  final bool isUser;
  final DateTime timestamp;

  const _CachedMessageEntry({
    required this.messageId,
    required this.conversationId,
    required this.content,
    required this.isUser,
    required this.timestamp,
  });
}

class SupabaseWorkspaceRepository implements WorkspaceRepository {
  final SupabaseClient? _client;

  // Local fallback caches (strictly partitioned by userId)
  final Map<String, List<WorkspaceConversation>> _conversationsCache = {};
  final Map<String, Map<String, List<_CachedMessageEntry>>> _messagesCache = {};
  final Map<String, List<WorkspaceProject>> _projectsCache = {};
  final Map<String, List<WorkspaceSavedItem>> _savedItemsCache = {};

  SupabaseWorkspaceRepository({SupabaseClient? client})
      : _client = client;

  SupabaseClient? get _effectiveClient => _client ?? SupabaseConfig.client;

  @override
  void indexMessageForSearch({
    required String userId,
    required String conversationId,
    required String messageId,
    required String content,
    required bool isUser,
    required DateTime timestamp,
  }) {
    if (content.trim().isEmpty) return;
    final userMessages = _messagesCache.putIfAbsent(userId, () => {});
    final list = userMessages.putIfAbsent(conversationId, () => []);
    final existingIdx = list.indexWhere((m) => m.messageId == messageId);
    final entry = _CachedMessageEntry(
      messageId: messageId,
      conversationId: conversationId,
      content: content,
      isUser: isUser,
      timestamp: timestamp,
    );
    if (existingIdx != -1) {
      list[existingIdx] = entry;
    } else {
      list.add(entry);
    }
  }

  static const String _conversationColumns =
      'id, user_id, title, project_id, categories, is_category_manual, '
      'is_title_manual, context_summary, last_message_preview, is_pinned, '
      'is_archived, created_at, updated_at, last_activity_at';
  static const String _projectColumns =
      'id, user_id, name, description, color_hex, is_archived, created_at, updated_at';
  static const String _savedItemColumns =
      'id, user_id, project_id, title, item_type, content_snippet, payload, '
      'source_reference, created_at';

  // ----------------------------------------------------------------------------
  // Conversations
  // ----------------------------------------------------------------------------
  @override
  Future<List<WorkspaceConversation>> getConversations({
    required String userId,
    String? projectId,
    String? category,
    bool includeArchived = false,
    bool archivedOnly = false,
    int limit = 50,
    int offset = 0,
  }) async {
    final safeLimit = limit.clamp(1, 200);
    final safeOffset = offset < 0 ? 0 : offset;
    final client = _effectiveClient;
    if (client != null && client.auth.currentUser?.id == userId) {
      try {
        var q = client
            .from('ai_conversations')
            .select(_conversationColumns)
            .eq('user_id', userId);

        if (archivedOnly) {
          q = q.eq('is_archived', true);
        } else if (!includeArchived) {
          q = q.eq('is_archived', false);
        }
        if (projectId != null) {
          q = q.eq('project_id', projectId);
        }
        if (category != null && category.trim().isNotEmpty && category != 'All') {
          q = q.contains('categories', [category]);
        }

        final List<dynamic> res = await q
            .order('is_pinned', ascending: false)
            .order('updated_at', ascending: false)
            .range(safeOffset, safeOffset + safeLimit - 1);

        final items = res
            .map((r) => WorkspaceConversation.fromJson(r as Map<String, dynamic>))
            .toList();

        if (!archivedOnly && projectId == null && category == null && offset == 0) {
          _conversationsCache[userId] = items;
        }
        return items;
      } catch (e) {
        debugPrint('[WorkspaceRepo] getConversations fallback: $e');
      }
    }

    var cached = List<WorkspaceConversation>.from(_conversationsCache[userId] ?? const []);
    if (archivedOnly) {
      cached = cached.where((c) => c.isArchived).toList();
    } else if (!includeArchived) {
      cached = cached.where((c) => !c.isArchived).toList();
    }
    if (projectId != null) {
      cached = cached.where((c) => c.projectId == projectId).toList();
    }
    if (category != null && category.trim().isNotEmpty && category != 'All') {
      cached = cached.where((c) => c.categories.contains(category)).toList();
    }
    cached.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    if (offset >= cached.length) return const [];
    final end = (offset + limit).clamp(0, cached.length);
    return cached.sublist(offset, end);
  }

  @override
  Future<WorkspaceConversation> createConversation({
    required String userId,
    required String title,
    String? id,
    String? projectId,
    List<String> categories = const [WorkspaceCategory.general],
    bool isTitleManual = false,
    bool isCategoryManual = false,
    String? lastMessagePreview,
  }) async {
    final existingIdx = id != null
        ? (_conversationsCache[userId]?.indexWhere((c) => c.id == id) ?? -1)
        : -1;

    final item = WorkspaceConversation.create(
      id: id,
      userId: userId,
      title: title,
      projectId: projectId,
      categories: categories,
      isTitleManual: isTitleManual,
      isCategoryManual: isCategoryManual,
      lastMessagePreview: lastMessagePreview,
    );

    final list = _conversationsCache.putIfAbsent(userId, () => []);
    if (existingIdx != -1) {
      list[existingIdx] = item;
    } else {
      list.insert(0, item);
    }

    final client = _effectiveClient;
    if (client != null && client.auth.currentUser?.id == userId) {
      try {
        await client.from('ai_conversations').upsert(
          item.toJson(),
          onConflict: 'id',
          ignoreDuplicates: true,
        );
      } catch (e) {
        debugPrint('[WorkspaceRepo] createConversation DB notice: $e');
      }
    }

    return item;
  }

  @override
  Future<void> updateConversation({
    required String conversationId,
    String? title,
    bool? isTitleManual,
    List<String>? categories,
    bool? isCategoryManual,
    String? contextSummary,
    String? lastMessagePreview,
    String? projectId,
    bool? isPinned,
    bool? isArchived,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final updates = <String, dynamic>{
      'updated_at': nowUtc.toIso8601String(),
    };
    if (title != null) updates['title'] = title;
    if (isTitleManual != null) updates['is_title_manual'] = isTitleManual;
    if (categories != null) updates['categories'] = categories;
    if (isCategoryManual != null) updates['is_category_manual'] = isCategoryManual;
    if (contextSummary != null) updates['context_summary'] = contextSummary;
    if (lastMessagePreview != null) updates['last_message_preview'] = lastMessagePreview;
    if (projectId != null) updates['project_id'] = projectId;
    if (isPinned != null) updates['is_pinned'] = isPinned;
    if (isArchived != null) updates['is_archived'] = isArchived;

    final client = _effectiveClient;
    final authUserId = client?.auth.currentUser?.id;

    // Update local cache (strictly scoped when an authenticated user is active)
    final targetConvLists = authUserId != null
        ? [if (_conversationsCache[authUserId] != null) _conversationsCache[authUserId]!]
        : _conversationsCache.values;
    for (final list in targetConvLists) {
      final idx = list.indexWhere((c) => c.id == conversationId);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(
          title: title,
          isTitleManual: isTitleManual,
          categories: categories,
          isCategoryManual: isCategoryManual,
          contextSummary: contextSummary,
          lastMessagePreview: lastMessagePreview,
          projectId: projectId,
          isPinned: isPinned,
          isArchived: isArchived,
          updatedAt: nowUtc,
        );
      }
    }

    if (client != null && authUserId != null) {
      try {
        await client
            .from('ai_conversations')
            .update(updates)
            .eq('id', conversationId)
            .eq('user_id', authUserId);
      } catch (e) {
        debugPrint('[WorkspaceRepo] updateConversation DB notice: $e');
      }
    }
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    final client = _effectiveClient;
    final authUserId = client?.auth.currentUser?.id;

    final targetConvLists = authUserId != null
        ? [if (_conversationsCache[authUserId] != null) _conversationsCache[authUserId]!]
        : _conversationsCache.values;
    for (final list in targetConvLists) {
      list.removeWhere((c) => c.id == conversationId);
    }
    final targetMsgMaps = authUserId != null
        ? [if (_messagesCache[authUserId] != null) _messagesCache[authUserId]!]
        : _messagesCache.values;
    for (final map in targetMsgMaps) {
      map.remove(conversationId);
    }

    if (client != null && authUserId != null) {
      try {
        await client
            .from('ai_conversations')
            .delete()
            .eq('id', conversationId)
            .eq('user_id', authUserId);
      } catch (e) {
        debugPrint('[WorkspaceRepo] deleteConversation DB notice: $e');
      }
    }
  }

  // ----------------------------------------------------------------------------
  // Projects
  // ----------------------------------------------------------------------------
  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  @override
  Future<List<WorkspaceProject>> getProjects({
    required String userId,
    bool includeArchived = false,
  }) async {
    final client = _effectiveClient;
    if (client != null &&
        _uuidPattern.hasMatch(userId) &&
        client.auth.currentUser?.id == userId) {
      try {
        var q = client
            .from('workspace_projects')
            .select(_projectColumns)
            .eq('user_id', userId);

        if (!includeArchived) {
          q = q.eq('is_archived', false);
        }

        final List<dynamic> res = await q
            .order('updated_at', ascending: false)
            .limit(100);
        final items = res
            .map((r) => WorkspaceProject.fromJson(r as Map<String, dynamic>))
            .toList();

        _projectsCache[userId] = items;
        return items;
      } catch (e) {
        debugPrint('[WorkspaceRepo] getProjects fallback: $e');
      }
    }

    var cached = _projectsCache[userId] ?? [];
    if (!includeArchived) {
      cached = cached.where((p) => !p.isArchived).toList();
    }
    return cached;
  }

  @override
  Future<WorkspaceProject> createProject({
    required String userId,
    required String name,
    String? description,
    String colorHex = '#00251D',
  }) async {
    final item = WorkspaceProject.create(
      userId: userId,
      name: name,
      description: description,
      colorHex: colorHex,
    );

    _projectsCache.putIfAbsent(userId, () => []).insert(0, item);

    final client = _effectiveClient;
    final authUserId = client?.auth.currentUser?.id;
    if (client != null && authUserId != null && authUserId == userId) {
      try {
        await client.from('workspace_projects').insert(item.toJson());
      } catch (e) {
        debugPrint('[WorkspaceRepo] createProject DB notice: $e');
      }
    }

    return item;
  }

  @override
  Future<void> updateProject({
    required String projectId,
    String? name,
    String? description,
    String? colorHex,
    bool? isArchived,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final updates = <String, dynamic>{
      'updated_at': nowUtc.toIso8601String(),
    };
    if (name != null) updates['name'] = name;
    if (description != null) updates['description'] = description;
    if (colorHex != null) updates['color_hex'] = colorHex;
    if (isArchived != null) updates['is_archived'] = isArchived;

    final client = _effectiveClient;
    final authUserId = client?.auth.currentUser?.id;

    final targetProjectLists = authUserId != null
        ? [if (_projectsCache[authUserId] != null) _projectsCache[authUserId]!]
        : _projectsCache.values;
    for (final list in targetProjectLists) {
      final idx = list.indexWhere((p) => p.id == projectId);
      if (idx != -1) {
        final existing = list[idx];
        list[idx] = WorkspaceProject(
          id: existing.id,
          userId: existing.userId,
          name: name ?? existing.name,
          description: description ?? existing.description,
          colorHex: colorHex ?? existing.colorHex,
          isArchived: isArchived ?? existing.isArchived,
          createdAt: existing.createdAt,
          updatedAt: nowUtc,
        );
      }
    }

    if (client != null && authUserId != null) {
      try {
        await client
            .from('workspace_projects')
            .update(updates)
            .eq('id', projectId)
            .eq('user_id', authUserId);
      } catch (e) {
        debugPrint('[WorkspaceRepo] updateProject DB notice: $e');
      }
    }
  }

  @override
  Future<void> deleteProject(String projectId) async {
    final client = _effectiveClient;
    final authUserId = client?.auth.currentUser?.id;

    final targetProjectLists = authUserId != null
        ? [if (_projectsCache[authUserId] != null) _projectsCache[authUserId]!]
        : _projectsCache.values;
    for (final list in targetProjectLists) {
      list.removeWhere((p) => p.id == projectId);
    }

    if (client != null && authUserId != null) {
      try {
        await client
            .from('workspace_projects')
            .delete()
            .eq('id', projectId)
            .eq('user_id', authUserId);
      } catch (e) {
        debugPrint('[WorkspaceRepo] deleteProject DB notice: $e');
      }
    }
  }

  // ----------------------------------------------------------------------------
  // Saved Intelligence
  // ----------------------------------------------------------------------------
  @override
  Future<List<WorkspaceSavedItem>> getSavedItems({
    required String userId,
    String? projectId,
    SavedItemType? type,
  }) async {
    final client = _effectiveClient;
    if (client != null &&
        _uuidPattern.hasMatch(userId) &&
        client.auth.currentUser?.id == userId) {
      try {
        var q = client
            .from('workspace_saved_items')
            .select(_savedItemColumns)
            .eq('user_id', userId);

        if (projectId != null) {
          q = q.eq('project_id', projectId);
        }
        if (type != null) {
          q = q.eq('item_type', type.value);
        }

        final List<dynamic> res = await q
            .order('created_at', ascending: false)
            .limit(200);
        final items = res
            .map((r) => WorkspaceSavedItem.fromJson(r as Map<String, dynamic>))
            .toList();

        _savedItemsCache[userId] = items;
        return items;
      } catch (e) {
        debugPrint('[WorkspaceRepo] getSavedItems fallback: $e');
      }
    }

    var cached = _savedItemsCache[userId] ?? [];
    if (projectId != null) {
      cached = cached.where((s) => s.projectId == projectId).toList();
    }
    if (type != null) {
      cached = cached.where((s) => s.itemType == type).toList();
    }
    return cached;
  }

  @override
  Future<WorkspaceSavedItem> saveItem(WorkspaceSavedItem item) async {
    _savedItemsCache.putIfAbsent(item.userId, () => []).insert(0, item);

    final client = _effectiveClient;
    final authUserId = client?.auth.currentUser?.id;
    if (client != null && authUserId != null && authUserId == item.userId) {
      try {
        await client.from('workspace_saved_items').insert(item.toJson());
      } catch (e) {
        debugPrint('[WorkspaceRepo] saveItem DB notice: $e');
      }
    }

    return item;
  }

  @override
  Future<void> deleteSavedItem(String itemId) async {
    final client = _effectiveClient;
    final authUserId = client?.auth.currentUser?.id;

    final targetSavedLists = authUserId != null
        ? [if (_savedItemsCache[authUserId] != null) _savedItemsCache[authUserId]!]
        : _savedItemsCache.values;
    for (final list in targetSavedLists) {
      list.removeWhere((s) => s.id == itemId);
    }

    if (client != null && authUserId != null) {
      try {
        await client
            .from('workspace_saved_items')
            .delete()
            .eq('id', itemId)
            .eq('user_id', authUserId);
      } catch (e) {
        debugPrint('[WorkspaceRepo] deleteSavedItem DB notice: $e');
      }
    }
  }

  // ----------------------------------------------------------------------------
  // Universal Cross-Entity Search (Remote FTS/Trigram RPC + Local Fallback/Merge)
  // ----------------------------------------------------------------------------
  @override
  Future<List<UniversalSearchResult>> searchEverything({
    required String userId,
    required String query,
    bool includeArchived = false,
    String? category,
    int limit = 20,
    int offset = 0,
  }) async {
    final rawClean = query.trim();
    final clean = rawClean.toLowerCase();
    if (clean.isEmpty) return const [];

    final mergedByEntity = <String, UniversalSearchResult>{};

    // 1. Remote PostgreSQL Full-Text + Trigram Search RPC (SECURITY INVOKER)
    final client = _effectiveClient;
    if (client != null && client.auth.currentUser?.id == userId) {
      try {
        final dynamic rpcRes = await client.rpc(
          'search_user_conversations',
          params: {
            'p_query': rawClean,
            'p_include_archived': includeArchived,
            if (category != null && category.trim().isNotEmpty && category != 'All')
              'p_category': category,
            'p_limit': limit,
            'p_offset': offset,
          },
        );
        if (rpcRes is List) {
          for (final row in rpcRes) {
            if (row is! Map) continue;
            final map = Map<String, dynamic>.from(row);
            final convId = map['conversation_id']?.toString() ?? '';
            if (convId.isEmpty) continue;
            final catsRaw = map['categories'];
            final cats = catsRaw is List
                ? catsRaw.map((e) => e.toString()).toList()
                : const [WorkspaceCategory.general];
            final updatedAt = DateTime.tryParse(map['updated_at']?.toString() ?? '') ??
                DateTime.now().toUtc();
            mergedByEntity[convId] = UniversalSearchResult(
              id: 'res-conv-$convId',
              title: map['title']?.toString() ?? 'Untitled Conversation',
              snippet: map['matched_snippet']?.toString() ?? '',
              sourceType: SearchResultSourceType.conversation,
              entityId: convId,
              createdAt: updatedAt,
              categories: cats,
              isPinned: map['is_pinned'] == true,
              isArchived: map['is_archived'] == true,
              matchedMessageId: map['matched_message_id']?.toString(),
              matchedSource: map['matched_source']?.toString(),
              relevanceScore: (map['relevance_score'] as num?)?.toDouble() ?? 10.0,
            );
          }
        }
      } catch (e) {
        debugPrint('[WorkspaceRepo] search_user_conversations RPC fallback: $e');
      }
    }

    // 2. Search local cached conversations AND local message content
    final tokens = clean.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final convs = _conversationsCache[userId] ?? const [];
    final userMessagesByConv = _messagesCache[userId] ?? const {};

    for (final c in convs) {
      if (!includeArchived && c.isArchived) continue;
      if (category != null && category.isNotEmpty && category != 'All' && !c.categories.contains(category)) {
        continue;
      }

      final titleLower = c.title.toLowerCase();
      double score = 0.0;
      String? matchedSource;
      String snippet = c.lastMessagePreview ?? 'Conversation updated ${c.updatedAt.toIso8601String().split("T").first}';
      String? matchedMsgId;

      if (titleLower == clean) {
        score += 100.0;
        matchedSource = 'exact_title';
      } else if (titleLower.contains(clean)) {
        score += 75.0;
        matchedSource = 'title_phrase';
      } else if (tokens.every((t) => titleLower.contains(t))) {
        score += 40.0;
        matchedSource = 'partial_match';
      }

      // Search actual message content in this conversation
      final convMsgs = userMessagesByConv[c.id] ?? const [];
      for (final msg in convMsgs.reversed) {
        final msgLower = msg.content.toLowerCase();
        if (msgLower.contains(clean)) {
          final msgScore = 50.0;
          if (score == 0.0 || matchedMsgId == null) {
            snippet = _extractMatchSnippet(msg.content, clean);
            matchedMsgId = msg.messageId;
            matchedSource ??= 'message_content';
          }
          score += msgScore;
          break;
        } else if (tokens.every((t) => msgLower.contains(t))) {
          if (score == 0.0 || matchedMsgId == null) {
            snippet = _extractMatchSnippet(msg.content, tokens.first);
            matchedMsgId = msg.messageId;
            matchedSource ??= 'partial_match';
          }
          score += 22.0;
          break;
        }
      }

      // Search categories
      if (c.categories.any((cat) => cat.toLowerCase().contains(clean))) {
        score += 8.0;
        matchedSource ??= 'category';
      }

      if (score > 0.0) {
        final existing = mergedByEntity[c.id];
        if (existing == null || score > existing.relevanceScore) {
          mergedByEntity[c.id] = UniversalSearchResult(
            id: 'res-conv-${c.id}',
            title: c.title,
            snippet: snippet,
            sourceType: SearchResultSourceType.conversation,
            entityId: c.id,
            createdAt: c.updatedAt,
            categories: c.categories,
            isPinned: c.isPinned,
            isArchived: c.isArchived,
            matchedMessageId: matchedMsgId,
            matchedSource: matchedSource,
            relevanceScore: score,
          );
        }
      }
    }

    // 3. Also include local message matches for conversations not yet in _conversationsCache
    final convById = {for (final c in convs) c.id: c};
    for (final entry in userMessagesByConv.entries) {
      if (mergedByEntity.containsKey(entry.key) || convById.containsKey(entry.key)) {
        continue;
      }
      if (category != null && category.isNotEmpty && category != 'All') {
        continue;
      }
      for (final msg in entry.value.reversed) {
        final msgLower = msg.content.toLowerCase();
        if (msgLower.contains(clean) || tokens.every((t) => msgLower.contains(t))) {
          final score = msgLower.contains(clean) ? 50.0 : 20.0;
          mergedByEntity[entry.key] = UniversalSearchResult(
            id: 'res-conv-${entry.key}',
            title: 'Conversation',
            snippet: _extractMatchSnippet(msg.content, msgLower.contains(clean) ? clean : tokens.first),
            sourceType: SearchResultSourceType.conversation,
            entityId: entry.key,
            createdAt: msg.timestamp,
            matchedMessageId: msg.messageId,
            matchedSource: msgLower.contains(clean) ? 'message_content' : 'partial_match',
            relevanceScore: score,
          );
          break;
        }
      }
    }

    // 4. Local projects & saved items (when no category filter restricts conversations)
    final allResults = mergedByEntity.values.toList();
    if (offset == 0 && (category == null || category == 'All')) {
      final projects = _projectsCache[userId] ?? const [];
      for (final p in projects) {
        if (p.name.toLowerCase().contains(clean) ||
            (p.description != null && p.description!.toLowerCase().contains(clean))) {
          allResults.add(UniversalSearchResult(
            id: 'res-proj-${p.id}',
            title: p.name,
            snippet: p.description ?? 'Research project workspace',
            sourceType: SearchResultSourceType.project,
            entityId: p.id,
            createdAt: p.createdAt,
            relevanceScore: p.name.toLowerCase() == clean ? 90.0 : 45.0,
          ));
        }
      }

      final saved = _savedItemsCache[userId] ?? const [];
      for (final s in saved) {
        if (s.title.toLowerCase().contains(clean) ||
            s.contentSnippet.toLowerCase().contains(clean)) {
          allResults.add(UniversalSearchResult(
            id: 'res-saved-${s.id}',
            title: s.title,
            snippet: s.contentSnippet,
            sourceType: SearchResultSourceType.savedItem,
            entityId: s.id,
            createdAt: s.createdAt,
            relevanceScore: s.title.toLowerCase() == clean ? 90.0 : 40.0,
          ));
        }
      }
    }

    // Sort strictly by relevance descending, then pinned, then recency
    allResults.sort((a, b) {
      final scoreCmp = b.relevanceScore.compareTo(a.relevanceScore);
      if (scoreCmp != 0) return scoreCmp;
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });

    if (offset >= allResults.length) return const [];
    final end = (offset + limit).clamp(0, allResults.length);
    return allResults.sublist(offset, end);
  }

  static String _extractMatchSnippet(String content, String needleLower) {
    final normalized = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= 140) return normalized;
    final idx = normalized.toLowerCase().indexOf(needleLower);
    if (idx == -1) return '${normalized.substring(0, 137)}...';
    final start = (idx - 45).clamp(0, normalized.length);
    final end = (idx + needleLower.length + 75).clamp(start, normalized.length);
    final prefix = start > 0 ? '...' : '';
    final suffix = end < normalized.length ? '...' : '';
    return '$prefix${normalized.substring(start, end)}$suffix';
  }
}

// ------------------------------------------------------------------------------
// Riverpod Providers
// ------------------------------------------------------------------------------
class DrawerConversationFilter {
  final String userId;
  final String? projectId;
  final String? category;
  final bool archivedOnly;
  final int limit;

  const DrawerConversationFilter({
    required this.userId,
    this.projectId,
    this.category,
    this.archivedOnly = false,
    this.limit = 50,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DrawerConversationFilter &&
          runtimeType == other.runtimeType &&
          userId == other.userId &&
          projectId == other.projectId &&
          category == other.category &&
          archivedOnly == other.archivedOnly &&
          limit == other.limit;

  @override
  int get hashCode =>
      Object.hash(userId, projectId, category, archivedOnly, limit);
}

final workspaceRepositoryProvider = Provider<WorkspaceRepository>((ref) {
  return SupabaseWorkspaceRepository();
});

final userConversationsProvider = FutureProvider.family<List<WorkspaceConversation>, String>((ref, userId) async {
  final repo = ref.watch(workspaceRepositoryProvider);
  return repo.getConversations(userId: userId);
});

final filteredConversationsProvider =
    FutureProvider.family<List<WorkspaceConversation>, DrawerConversationFilter>((ref, filter) async {
  final repo = ref.watch(workspaceRepositoryProvider);
  return repo.getConversations(
    userId: filter.userId,
    projectId: filter.projectId,
    category: filter.category,
    includeArchived: filter.archivedOnly,
    archivedOnly: filter.archivedOnly,
    limit: filter.limit,
  );
});

final userProjectsProvider = FutureProvider.family<List<WorkspaceProject>, String>((ref, userId) async {
  final repo = ref.watch(workspaceRepositoryProvider);
  return repo.getProjects(userId: userId);
});

final userSavedItemsProvider = FutureProvider.family<List<WorkspaceSavedItem>, String>((ref, userId) async {
  final repo = ref.watch(workspaceRepositoryProvider);
  return repo.getSavedItems(userId: userId);
});
