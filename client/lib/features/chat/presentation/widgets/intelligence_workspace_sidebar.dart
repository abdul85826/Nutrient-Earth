// ==============================================================================
// Nutrient Earth — Intelligence Workspace Persistent Sidebar & Hamburger Drawer
// Responsive, accessible left-sidebar and mobile drawer for:
// - New Conversation initiation
// - Debounced Full-Text & Content Search (Conversations, Messages, Projects, Saved)
// - Category Filtering & Multi-Label Categorization
// - Conversation Lifecycle (Pin, Rename, Categorize, Archive, Restore, Delete)
// - Research Projects & Saved Intelligence
// - Live Connected Devices & Health Integration + Separate Environment Link
// ==============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/components/back_priority.dart';
import '../../../../core/domain/health/health_data_types.dart';
import '../../../../core/domain/workspace/workspace_models.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/services/session_cleanup_service.dart';
import '../../../../core/services/workspace/workspace_repository.dart';
import '../../../health_sync/presentation/widgets/health_sync_modal.dart';
import '../../../health_sync/state/health_sync_state.dart';
import '../../state/chat_stream_notifier.dart';

class IntelligenceWorkspaceSidebar extends ConsumerStatefulWidget {
  final bool isDrawer;
  final VoidCallback? onToggleCollapse;
  final bool isCollapsed;
  final bool navigateToWorkspaceOnSelect;
  final VoidCallback? onProfileTap;

  const IntelligenceWorkspaceSidebar({
    super.key,
    this.isDrawer = false,
    this.onToggleCollapse,
    this.isCollapsed = false,
    this.navigateToWorkspaceOnSelect = false,
    this.onProfileTap,
  });

  @override
  ConsumerState<IntelligenceWorkspaceSidebar> createState() =>
      _IntelligenceWorkspaceSidebarState();
}

class _IntelligenceWorkspaceSidebarState
    extends ConsumerState<IntelligenceWorkspaceSidebar> {
  static const int _pageSize = 30;
  static const int _searchPageSize = 20;

  int _selectedWorkspaceTab = 0; // 0: Chats, 1: Projects, 2: Saved
  String? _selectedCategory; // null = All
  String? _selectedProjectFilterId;
  String? _selectedProjectFilterName;
  bool _showArchived = false;
  int _conversationLimit = _pageSize;

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  int _searchSequence = 0;
  bool _isSearching = false;
  bool _isSearchLoading = false;
  String? _searchError;
  int _searchLimit = _searchPageSize;
  List<UniversalSearchResult> _searchResults = const [];

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchQueryChanged(String rawQuery) {
    final trimmed = rawQuery.trim();
    _searchDebounce?.cancel();

    if (trimmed.isEmpty) {
      ++_searchSequence;
      setState(() {
        _isSearching = false;
        _isSearchLoading = false;
        _searchError = null;
        _searchLimit = _searchPageSize;
        _searchResults = const [];
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _isSearchLoading = true;
      _searchError = null;
    });

    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      _executeSearch(trimmed, resetLimit: true);
    });
  }

  Future<void> _executeSearch(
    String query, {
    bool resetLimit = false,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return;

    final requestSeq = ++_searchSequence;
    if (resetLimit) {
      _searchLimit = _searchPageSize;
    }

    final userId = ref.read(authServiceProvider).currentUser?.id ?? 'default_user';
    final repo = ref.read(workspaceRepositoryProvider);

    try {
      final results = await repo.searchEverything(
        userId: userId,
        query: clean,
        includeArchived: _showArchived,
        category: _selectedCategory,
        limit: _searchLimit,
        offset: 0,
      );

      if (!mounted || requestSeq != _searchSequence) return;
      setState(() {
        _isSearching = true;
        _isSearchLoading = false;
        _searchError = null;
        _searchResults = results;
      });
    } catch (e) {
      if (!mounted || requestSeq != _searchSequence) return;
      setState(() {
        _isSearchLoading = false;
        _searchError = 'Search failed. Please retry.';
      });
    }
  }

  void _refreshConversationProviders(String userId) {
    ref.invalidate(userConversationsProvider(userId));
    ref.invalidate(filteredConversationsProvider);
  }

  void _openConversation(String conversationId) {
    ref.read(chatStreamProvider.notifier).loadExistingConversation(conversationId);
    if (widget.isDrawer && mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    final router = GoRouter.maybeOf(context);
    if (router != null && mounted) {
      if (router.state.matchedLocation != '/workspace') {
        router.go('/workspace');
      }
    }
  }

  void _startNewConversation() {
    ref.read(chatStreamProvider.notifier).startNewConversation();
    if (widget.isDrawer && mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    final router = GoRouter.maybeOf(context);
    if (router != null && mounted) {
      if (router.state.matchedLocation != '/workspace') {
        router.go('/workspace');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authServiceProvider);
    final user = auth.currentUser;
    final userId = user?.id ?? 'default_user';
    final activeConversationId = ref.watch(
      chatStreamProvider.select((s) => s.activeConversationId),
    );

    final filter = DrawerConversationFilter(
      userId: userId,
      projectId: _selectedProjectFilterId,
      category: _selectedCategory,
      archivedOnly: _showArchived,
      limit: _conversationLimit,
    );

    final convsAsync = ref.watch(filteredConversationsProvider(filter));
    final projectsAsync = ref.watch(userProjectsProvider(userId));
    final savedAsync = ref.watch(userSavedItemsProvider(userId));

    final isCompact = widget.isCollapsed && !widget.isDrawer;

    return Container(
      width: isCompact ? 72 : 308,
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5F0),
        border: Border(
          right: BorderSide(
            color: const Color(0xFF00251D).withOpacity(0.08),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            _buildHeader(isCompact),
            if (isCompact) ...[
              _buildCompactNavigation(),
              _buildCompactActions(),
              Expanded(child: _buildCompactIconList()),
            ] else
              // Single scroll region for navigation + workspace content +
              // connected section: short screens scroll instead of
              // overflowing, and the conversation list adaps via
              // shrink-wrapped paginated lists inside it.
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildAppNavigation(),
                      _buildPrimaryActions(userId),
                      const SizedBox(height: 8),
                      _buildWorkspaceTabBar(),
                      if (_selectedWorkspaceTab == 0) ...[
                        const SizedBox(height: 8),
                        _buildCategoryFilterRow(),
                      ],
                      const Divider(height: 12, color: Color(0x1400251D)),
                      if (_isSearching)
                        _buildSearchResultsList(shrinkWrap: true)
                      else
                        _buildSelectedTabContent(
                          convsAsync,
                          projectsAsync,
                          savedAsync,
                          activeConversationId,
                          userId,
                          filter,
                          shrinkWrap: true,
                        ),
                      const Divider(height: 12, color: Color(0x1400251D)),
                      _buildConnectedIntelligenceSection(),
                    ],
                  ),
                ),
              ),
            _buildAccountFooter(user?.email, isCompact),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool isCompact) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 12 : 16,
        vertical: 12,
      ),
      child: Row(
        mainAxisAlignment:
            isCompact ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              mainAxisAlignment:
                  isCompact ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: Color(0xFF00251D),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Text(
                      'NE',
                      style: TextStyle(
                        color: Color(0xFFB8EADA),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
                if (!isCompact) ...[
                  const SizedBox(width: 10),
                  const Flexible(
                    child: Text(
                      'Nutrient Earth',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF00251D),
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!isCompact && widget.onToggleCollapse != null)
            IconButton(
              icon: const Icon(Icons.menu_open, size: 20, color: Color(0xFF38675A)),
              tooltip: 'Collapse sidebar',
              onPressed: widget.onToggleCollapse,
            )
          else if (!isCompact && widget.isDrawer)
            IconButton(
              icon: const Icon(Icons.close, size: 20, color: Color(0xFF38675A)),
              tooltip: 'Close menu',
              onPressed: () => Navigator.of(context).pop(),
            ),
        ],
      ),
    );
  }

  void _goToAppRoute(String route) {
    if (widget.isDrawer && mounted) {
      Navigator.of(context).pop();
    }
    context.go(route);
  }

  Widget _buildAppNavigation() {
    // Null-safe for router-less embedding (tests/previews): no selection.
    final location =
        GoRouter.maybeOf(context)?.state.matchedLocation ?? '';
    final workspaceSelected = location == '/workspace' ||
        location == '/chat' ||
        location == '/explore';
    // Single horizontally-scrollable row (48dp targets) so the drawer
    // column never overflows on short screens: destinations stay one tap
    // away without pushing the conversation list off-screen.
    Widget navItem(IconData icon, String label, String route, bool selected) {
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          key: Key('sidebar_nav_$route'),
          onTap: () => _goToAppRoute(route),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFFEAF0EC) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected
                      ? const Color(0xFF00251D)
                      : const Color(0xFF38675A),
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: const Color(0xFF00251D),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            navItem(Icons.wb_sunny_outlined, 'Today', '/today',
                location == '/today'),
            navItem(Icons.monitor_heart_outlined, 'Health', '/health',
                location == '/health'),
            navItem(Icons.spa_outlined, 'Botanical Library', '/botanical',
                location == '/botanical'),
            navItem(Icons.auto_awesome_outlined, 'Intelligence',
                '/workspace', workspaceSelected),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactNavigation() {
    IconButton navButton(IconData icon, String label, String route) {
      return IconButton(
        key: Key('sidebar_nav_compact_$route'),
        icon: Icon(icon, size: 21, color: const Color(0xFF00251D)),
        tooltip: label,
        onPressed: () => _goToAppRoute(route),
      );
    }

    return Column(
      children: [
        navButton(Icons.wb_sunny_outlined, 'Today', '/today'),
        navButton(Icons.monitor_heart_outlined, 'Health', '/health'),
        navButton(Icons.spa_outlined, 'Botanical Library', '/botanical'),
        navButton(Icons.auto_awesome_outlined, 'Intelligence', '/workspace'),
      ],
    );
  }

  Widget _buildPrimaryActions(String userId) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        children: [
          ElevatedButton.icon(
            key: const Key('sidebar_new_conversation_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00251D),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(44),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text(
              'New Conversation',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            onPressed: _startNewConversation,
          ),
          const SizedBox(height: 8),
          Container(
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x1F00251D)),
            ),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchController,
              builder: (context, value, _) {
                return TextField(
                  controller: _searchController,
                  onChanged: _onSearchQueryChanged,
                  style: const TextStyle(fontSize: 13, color: Color(0xFF00251D)),
                  decoration: InputDecoration(
                    hintText: 'Search chats, messages & tags...',
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: const Color(0xFF00251D).withOpacity(0.45),
                    ),
                    prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF38675A)),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchController.clear();
                              _onSearchQueryChanged('');
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 9),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactActions() {
    return Column(
      children: [
        IconButton(
          icon: const Icon(Icons.add_circle, color: Color(0xFF00251D), size: 28),
          tooltip: 'New Conversation',
          onPressed: _startNewConversation,
        ),
        if (widget.onToggleCollapse != null)
          IconButton(
            icon: const Icon(Icons.chevron_right, size: 22, color: Color(0xFF38675A)),
            tooltip: 'Expand sidebar',
            onPressed: widget.onToggleCollapse,
          ),
      ],
    );
  }

  Widget _buildWorkspaceTabBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Container(
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: const Color(0xFFEAF0EC),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            _buildTabItem(0, 'Chats', Icons.chat_bubble_outline),
            _buildTabItem(1, 'Projects', Icons.folder_outlined),
            _buildTabItem(2, 'Saved', Icons.bookmark_outline),
          ],
        ),
      ),
    );
  }

  Widget _buildTabItem(int index, String label, IconData icon) {
    final isSelected = _selectedWorkspaceTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedWorkspaceTab = index),
        child: Container(
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.04),
                      blurRadius: 2,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 13,
                    color: isSelected ? const Color(0xFF00251D) : const Color(0xFF38675A),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected ? const Color(0xFF00251D) : const Color(0xFF38675A),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryFilterRow() {
    final categories = <String?>[null, ...WorkspaceCategory.all];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final cat = categories[index];
          final label = cat ?? 'All';
          final isSelected = _selectedCategory == cat;
          return ChoiceChip(
            label: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : const Color(0xFF00251D),
              ),
            ),
            selected: isSelected,
            showCheckmark: false,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
            labelPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
            selectedColor: const Color(0xFF00251D),
            backgroundColor: const Color(0xFFEAF0EC),
            side: BorderSide.none,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            onSelected: (_) {
              setState(() {
                _selectedCategory = cat;
                _conversationLimit = _pageSize;
              });
              if (_isSearching && _searchController.text.trim().isNotEmpty) {
                _executeSearch(_searchController.text, resetLimit: true);
              }
            },
          );
        },
      ),
    );
  }

  Widget _buildSelectedTabContent(
    AsyncValue<List<WorkspaceConversation>> convsAsync,
    AsyncValue<List<WorkspaceProject>> projectsAsync,
    AsyncValue<List<WorkspaceSavedItem>> savedAsync,
    String activeId,
    String userId,
    DrawerConversationFilter filter, {
    bool shrinkWrap = false,
  }) {
    switch (_selectedWorkspaceTab) {
      case 0:
        return convsAsync.when(
          data: (items) => _buildConversationsList(
            items,
            activeId,
            userId,
            shrinkWrap: shrinkWrap,
          ),
          loading: () => _tabPlaceholder(
            shrinkWrap,
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (e, _) => _tabPlaceholder(
            shrinkWrap,
            Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Unable to load conversations.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF00251D)),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => ref.invalidate(filteredConversationsProvider(filter)),
                      icon: const Icon(Icons.refresh, size: 15),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      case 1:
        return projectsAsync.when(
          data: (projects) =>
              _buildProjectsList(projects, userId, shrinkWrap: shrinkWrap),
          loading: () => _tabPlaceholder(
            shrinkWrap,
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (e, _) => _tabPlaceholder(
            shrinkWrap,
            Center(
              child: TextButton.icon(
                onPressed: () => ref.invalidate(userProjectsProvider(userId)),
                icon: const Icon(Icons.refresh, size: 15),
                label: const Text('Retry projects'),
              ),
            ),
          ),
        );
      case 2:
        return savedAsync.when(
          data: (saved) =>
              _buildSavedItemsList(saved, userId, shrinkWrap: shrinkWrap),
          loading: () => _tabPlaceholder(
            shrinkWrap,
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (e, _) => _tabPlaceholder(
            shrinkWrap,
            Center(
              child: TextButton.icon(
                onPressed: () => ref.invalidate(userSavedItemsProvider(userId)),
                icon: const Icon(Icons.refresh, size: 15),
                label: const Text('Retry saved items'),
              ),
            ),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _tabPlaceholder(bool shrinkWrap, Widget child) {
    // Centers need bounded height inside the outer scroll region.
    return shrinkWrap ? SizedBox(height: 160, child: child) : child;
  }

  Widget _buildConversationsList(
    List<WorkspaceConversation> items,
    String activeId,
    String userId, {
    bool shrinkWrap = false,
  }) {
    final pinned = items.where((c) => c.isPinned).toList();
    final recents = items.where((c) => !c.isPinned).toList();
    final canLoadMore = items.length >= _conversationLimit;

    return ListView(
      shrinkWrap: shrinkWrap,
      physics:
          shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      children: [
        if (_selectedProjectFilterId != null)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFE2EDE5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.folder_open, size: 14, color: Color(0xFF00251D)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Project: ${_selectedProjectFilterName ?? _selectedProjectFilterId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF00251D),
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => setState(() {
                    _selectedProjectFilterId = null;
                    _selectedProjectFilterName = null;
                  }),
                  child: const Icon(Icons.close, size: 15, color: Color(0xFF38675A)),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _showArchived ? 'ARCHIVED CHATS' : 'CONVERSATIONS',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF6B8E83),
                  letterSpacing: 0.8,
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  setState(() {
                    _showArchived = !_showArchived;
                    _conversationLimit = _pageSize;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _showArchived ? Icons.chat_bubble_outline : Icons.archive_outlined,
                        size: 13,
                        color: const Color(0xFF38675A),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _showArchived ? 'Active' : 'Archived',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF38675A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
            child: Text(
              _showArchived
                  ? 'No archived conversations.'
                  : _selectedCategory != null
                      ? 'No conversations in "$_selectedCategory".'
                      : 'No conversations yet.\nStart a dialogue to explore your body intelligence.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: const Color(0xFF00251D).withOpacity(0.55),
                height: 1.4,
              ),
            ),
          )
        else ...[
          if (pinned.isNotEmpty) ...[
            _buildSectionHeader('PINNED'),
            ...pinned.map((c) => _buildConversationTile(c, c.id == activeId, userId)),
            const SizedBox(height: 6),
          ],
          if (recents.isNotEmpty) ...[
            if (pinned.isNotEmpty) _buildSectionHeader('RECENT'),
            ...recents.map((c) => _buildConversationTile(c, c.id == activeId, userId)),
          ],
          if (canLoadMore)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TextButton(
                onPressed: () {
                  setState(() {
                    _conversationLimit += _pageSize;
                  });
                },
                child: const Text(
                  'Load more conversations',
                  style: TextStyle(fontSize: 12, color: Color(0xFF38675A)),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, top: 8, bottom: 4),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: Color(0xFF6B8E83),
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildConversationTile(
    WorkspaceConversation conv,
    bool isActive,
    String userId,
  ) {
    final primaryCategory = conv.categories.isNotEmpty
        ? conv.categories.first
        : WorkspaceCategory.general;
    final dateText = _formatRelativeDate(conv.lastActivityAt);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        color: isActive ? const Color(0xFFEAF0EC) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: isActive
            ? Border.all(color: const Color(0xFF00251D).withOpacity(0.14))
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        leading: Icon(
          conv.isArchived
              ? Icons.inventory_2_outlined
              : conv.isPinned
                  ? Icons.push_pin
                  : Icons.chat_bubble_outline,
          size: 15,
          color: isActive ? const Color(0xFF00251D) : const Color(0xFF38675A),
        ),
        title: Text(
          conv.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
            color: const Color(0xFF00251D),
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2EDE5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    primaryCategory,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF00251D),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  dateText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF6B8E83),
                  ),
                ),
              ),
            ],
          ),
        ),
        trailing: PopupMenuButton<String>(
          icon: const Icon(Icons.more_horiz, size: 16, color: Color(0xFF6B8E83)),
          tooltip: 'Conversation options',
          onSelected: (action) async {
            final notifier = ref.read(chatStreamProvider.notifier);
            if (action == 'rename') {
              await _promptRenameConversation(conv, userId);
            } else if (action == 'categories') {
              await _promptSelectCategories(conv, userId);
            } else if (action == 'pin') {
              await notifier.togglePinConversation(conv.id, !conv.isPinned);
              _refreshConversationProviders(userId);
            } else if (action == 'archive') {
              await notifier.archiveConversation(conv.id);
              _refreshConversationProviders(userId);
            } else if (action == 'restore') {
              await notifier.restoreConversation(conv.id);
              _refreshConversationProviders(userId);
            } else if (action == 'delete') {
              await _confirmDeleteConversation(conv, userId);
            }
          },
          itemBuilder: (context) => [
            const PopupMenuItem(
              value: 'rename',
              child: Text('Rename'),
            ),
            const PopupMenuItem(
              value: 'categories',
              child: Text('Edit categories'),
            ),
            PopupMenuItem(
              value: 'pin',
              child: Text(conv.isPinned ? 'Unpin' : 'Pin to top'),
            ),
            if (!conv.isArchived)
              const PopupMenuItem(
                value: 'archive',
                child: Text('Archive'),
              )
            else
              const PopupMenuItem(
                value: 'restore',
                child: Text('Restore to chats'),
              ),
            const PopupMenuItem(
              value: 'delete',
              child: Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
        onTap: () => _openConversation(conv.id),
        ),
      ),
    );
  }

  Widget _buildProjectsList(
    List<WorkspaceProject> projects,
    String userId, {
    bool shrinkWrap = false,
  }) {
    return ListView(
      shrinkWrap: shrinkWrap,
      physics:
          shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionHeader('RESEARCH PROJECTS'),
              IconButton(
                icon: const Icon(Icons.add, size: 18, color: Color(0xFF00251D)),
                tooltip: 'Create Project',
                onPressed: () => _promptCreateProject(userId),
              ),
            ],
          ),
        ),
        if (projects.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Text(
                'No research projects yet.\nCreate workspaces to organize your investigations.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: const Color(0xFF00251D).withOpacity(0.5),
                ),
              ),
            ),
          ),
        ...projects.map(
          (p) => Material(color: Colors.transparent, child: ListTile(
            dense: true,
            leading: Icon(
              Icons.folder,
              color: Color(int.parse(p.colorHex.replaceFirst('#', '0xFF'))),
              size: 18,
            ),
            title: Text(
              p.name,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: p.description != null
                ? Text(
                    p.description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  )
                : const Text(
                    'Tap to filter chats or manage project',
                    style: TextStyle(fontSize: 10.5, color: Color(0xFF6B8E83)),
                  ),
            trailing: PopupMenuButton<String>(
              icon: const Icon(Icons.more_horiz, size: 16, color: Color(0xFF6B8E83)),
              tooltip: 'Project options',
              onSelected: (action) async {
                if (action == 'filter') {
                  setState(() {
                    _selectedProjectFilterId = p.id;
                    _selectedProjectFilterName = p.name;
                    _selectedWorkspaceTab = 0;
                    _conversationLimit = _pageSize;
                  });
                } else if (action == 'assign_current') {
                  final activeId = ref.read(chatStreamProvider).activeConversationId;
                  await ref.read(workspaceRepositoryProvider).updateConversation(
                        conversationId: activeId,
                        projectId: p.id,
                      );
                  _refreshConversationProviders(userId);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Added current conversation to "${p.name}".')),
                    );
                  }
                } else if (action == 'rename') {
                  final newName = await showDialog<String>(
                    context: context,
                    builder: (_) => _TextInputDialog(
                      title: 'Rename Project',
                      initialValue: p.name,
                      hintText: 'Project name',
                      submitLabel: 'Save',
                      maxLength: 80,
                    ),
                  );
                  if (newName != null && newName.trim().isNotEmpty) {
                    await ref.read(workspaceRepositoryProvider).updateProject(
                          projectId: p.id,
                          name: newName.trim(),
                        );
                    ref.invalidate(userProjectsProvider(userId));
                  }
                } else if (action == 'delete') {
                  final confirmed = await _confirmDestructive(
                    'Delete project?',
                    '“${p.name}” will be removed. Chats in it stay in your history without the project label.',
                    confirmLabel: 'Delete project',
                  );
                  if (!confirmed || !mounted) return;
                  await ref.read(workspaceRepositoryProvider).deleteProject(p.id);
                  if (_selectedProjectFilterId == p.id) {
                    setState(() {
                      _selectedProjectFilterId = null;
                      _selectedProjectFilterName = null;
                    });
                  }
                  ref.invalidate(userProjectsProvider(userId));
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'filter', child: Text('View project chats')),
                PopupMenuItem(value: 'assign_current', child: Text('Link current chat here')),
                PopupMenuItem(value: 'rename', child: Text('Rename project')),
                PopupMenuItem(value: 'delete', child: Text('Delete project', style: TextStyle(color: Colors.red))),
              ],
            ),
            onTap: () {
              setState(() {
                _selectedProjectFilterId = p.id;
                _selectedProjectFilterName = p.name;
                _selectedWorkspaceTab = 0;
                _conversationLimit = _pageSize;
              });
            },
          ),
          ),
        ),
      ],
    );
  }

  /// Confirmation for destructive actions. Cancel preserves everything;
     /// a confirmed action runs exactly once from the call site.
     Future<bool> _confirmDestructive(
       String title,
       String message, {
       required String confirmLabel,
     }) async {
       final confirmed = await showDialog<bool>(
         context: context,
         builder: (ctx) => AlertDialog(
           title: Text(title),
           content: Text(message),
           actions: [
             TextButton(
               onPressed: () => Navigator.of(ctx).pop(false),
               child: const Text('Cancel'),
             ),
             FilledButton(
               style: FilledButton.styleFrom(
                 backgroundColor: const Color(0xFF9E2A2B),
                 foregroundColor: Colors.white,
               ),
               onPressed: () => Navigator.of(ctx).pop(true),
               child: Text(confirmLabel),
             ),
           ],
         ),
       );
       return confirmed ?? false;
     }

     Widget _buildSavedItemsList(
    List<WorkspaceSavedItem> saved,
    String userId, {
    bool shrinkWrap = false,
  }) {
    if (saved.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Text(
            'No saved intelligence yet.\nBookmark key insights, reports, and calculations.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: const Color(0xFF00251D).withOpacity(0.5),
            ),
          ),
        ),
      );
    }

    return ListView(
      shrinkWrap: shrinkWrap,
      physics:
          shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      children: [
        _buildSectionHeader('SAVED INTELLIGENCE'),
        ...saved.map(
          (s) => Material(color: Colors.transparent, child: ListTile(
            dense: true,
            leading: const Icon(Icons.bookmark, size: 16, color: Color(0xFF38675A)),
            title: Text(
              s.title,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              s.contentSnippet,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, size: 16, color: Colors.grey),
              onPressed: () async {
                final confirmed = await _confirmDestructive(
                  'Delete saved item?',
                  '“${s.title}” will be removed from your saved intelligence.',
                  confirmLabel: 'Delete',
                );
                if (!confirmed || !mounted) return;
                await ref.read(workspaceRepositoryProvider).deleteSavedItem(s.id);
                ref.invalidate(userSavedItemsProvider(userId));
              },
            ),
            onTap: () => _openSavedItemDialog(s, userId),
          ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchResultsList({bool shrinkWrap = false}) {
    if (_isSearchLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00251D)),
            SizedBox(height: 8),
            Text(
              'Searching conversations and messages...',
              style: TextStyle(fontSize: 11, color: Color(0xFF38675A)),
            ),
          ],
        ),
      );
    }

    if (_searchError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _searchError!,
                style: const TextStyle(fontSize: 12, color: Color(0xFFBA1A1A)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => _executeSearch(_searchController.text, resetLimit: true),
                icon: const Icon(Icons.refresh, size: 15),
                label: const Text('Retry search'),
              ),
            ],
          ),
        ),
      );
    }

    if (_searchResults.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Text(
            'No matching conversations or messages found.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: const Color(0xFF00251D).withOpacity(0.55),
            ),
          ),
        ),
      );
    }

    final canLoadMore = _searchResults.length >= _searchLimit;

    return ListView.builder(
      shrinkWrap: shrinkWrap,
      physics:
          shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      itemCount: _searchResults.length + (canLoadMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _searchResults.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextButton(
              onPressed: () {
                setState(() {
                  _searchLimit += _searchPageSize;
                });
                _executeSearch(_searchController.text, resetLimit: false);
              },
              child: const Text(
                'Load more results',
                style: TextStyle(fontSize: 12, color: Color(0xFF38675A)),
              ),
            ),
          );
        }

        final res = _searchResults[index];
        final categoryLabel = res.categories.isNotEmpty ? res.categories.first : null;
        final sourceTag = res.matchedSource == 'message_content'
            ? 'Message match'
            : res.matchedSource == 'category'
                ? 'Category'
                : res.matchedSource == 'title'
                    ? 'Title'
                    : null;

        return Material(
          color: Colors.transparent,
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          leading: Icon(
            res.sourceType == SearchResultSourceType.conversation
                ? (res.isPinned ? Icons.push_pin : Icons.chat_bubble)
                : res.sourceType == SearchResultSourceType.project
                    ? Icons.folder
                    : Icons.bookmark,
            size: 16,
            color: const Color(0xFF38675A),
          ),
          title: Text(
            res.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Color(0xFF00251D),
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (res.snippet.isNotEmpty)
                Text(
                  res.snippet,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF414845)),
                ),
              const SizedBox(height: 3),
              Wrap(
                spacing: 6,
                runSpacing: 2,
                children: [
                  if (categoryLabel != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2EDE5),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        categoryLabel,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF00251D),
                        ),
                      ),
                    ),
                  if (sourceTag != null)
                    Text(
                      sourceTag,
                      style: const TextStyle(fontSize: 10, color: Color(0xFF38675A)),
                    ),
                  Text(
                    _formatRelativeDate(res.createdAt),
                    style: const TextStyle(fontSize: 10, color: Color(0xFF6B8E83)),
                  ),
                ],
              ),
            ],
          ),
          onTap: () {
            if (res.sourceType == SearchResultSourceType.conversation) {
              _openConversation(res.entityId);
            } else if (res.sourceType == SearchResultSourceType.project) {
              setState(() {
                _searchController.clear();
                _isSearching = false;
                _selectedWorkspaceTab = 1;
              });
            } else {
              setState(() {
                _searchController.clear();
                _isSearching = false;
                _selectedWorkspaceTab = 2;
              });
            }
          },
          ),
        );
      },
    );
  }

  Widget _buildCompactIconList() {
    return Column(
      children: [
        IconButton(
          icon: const Icon(Icons.chat_bubble_outline, size: 20, color: Color(0xFF38675A)),
          tooltip: 'Conversations',
          onPressed: widget.onToggleCollapse,
        ),
        IconButton(
          icon: const Icon(Icons.folder_outlined, size: 20, color: Color(0xFF38675A)),
          tooltip: 'Projects',
          onPressed: widget.onToggleCollapse,
        ),
        IconButton(
          icon: const Icon(Icons.bookmark_outline, size: 20, color: Color(0xFF38675A)),
          tooltip: 'Saved Items',
          onPressed: widget.onToggleCollapse,
        ),
      ],
    );
  }

  Widget _buildConnectedIntelligenceSection() {
    final healthState = ref.watch(healthSyncStateProvider);
    final statusBadge = _formatHealthStatusBadge(healthState);
    final platformSubtitle = _formatHealthPlatformSubtitle(healthState);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader('CONNECTED INTELLIGENCE'),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => showHealthSyncModal(context),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.watch_outlined, size: 16, color: Color(0xFF38675A)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Connected Devices & Health',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF00251D),
                          ),
                        ),
                        Text(
                          platformSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF6B8E83),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2EDE5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      statusBadge,
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF00251D),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: () {
              if (widget.isDrawer && mounted) {
                Navigator.of(context).pop();
              }
              context.go('/today');
            },
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.air_outlined, size: 16, color: Color(0xFF38675A)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Environment Monitoring (Open-Meteo)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF00251D),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatHealthStatusBadge(HealthSyncStateModel s) {
    switch (s.status) {
      case HealthSyncStatus.synced:
        return 'Synced';
      case HealthSyncStatus.partiallyAvailable:
        return 'Partial';
      case HealthSyncStatus.paused:
        return 'Paused';
      case HealthSyncStatus.disconnected:
        return 'Disconnected';
      case HealthSyncStatus.authorizationUndetermined:
        return 'Check Health';
      case HealthSyncStatus.updateRequired:
        return 'Update HC';
      case HealthSyncStatus.syncing:
      case HealthSyncStatus.checkingPermissions:
      case HealthSyncStatus.requestingPermissions:
        return 'Syncing';
      case HealthSyncStatus.permissionDenied:
        return 'Permission needed';
      case HealthSyncStatus.unsupported:
        return 'Mobile only';
      case HealthSyncStatus.error:
        return 'Issue';
      case HealthSyncStatus.notConnected:
      case HealthSyncStatus.idle:
        return s.isSupported ? 'Ready' : 'Desktop/Web';
    }
  }

  String _formatHealthPlatformSubtitle(HealthSyncStateModel s) {
    if (!s.isSupported) {
      return 'Android Health Connect / Apple HealthKit (unsupported here)';
    }
    if (s.isDisconnected) {
      return 'Disconnected · tap to reconnect';
    }
    if (!s.syncEnabled || s.status == HealthSyncStatus.paused) {
      return 'Sync paused · tap to resume';
    }
    if (s.lastSyncedAt != null) {
      return '${s.activePlatformName} · ${_formatRelativeDate(s.lastSyncedAt!)}';
    }
    return s.activePlatformName == 'apple_healthkit'
        ? 'Apple HealthKit & Watch'
        : 'Health Connect & Wearables';
  }

  Widget _buildAccountFooter(String? email, bool isCompact) {
    void handleProfileTap() {
      if (widget.isDrawer && mounted) {
        Navigator.of(context).pop();
      }
      if (widget.onProfileTap != null) {
        widget.onProfileTap!();
      } else {
        context.go('/profile');
      }
    }

    void handleSignOutTap() {
      SessionCleanupService.confirmAndSignOut(
        context,
        ref,
        beforeNavigate: () {
          if (widget.isDrawer && mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        },
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 8 : 14,
        vertical: 10,
      ),
      child: isCompact
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.person_outline, size: 22, color: Color(0xFF00251D)),
                  tooltip: 'Profile',
                  onPressed: handleProfileTap,
                ),
                IconButton(
                  key: const Key('drawer_sign_out_btn'),
                  icon: const Icon(Icons.logout_rounded, size: 20, color: Color(0xFF9E2A2B)),
                  tooltip: 'Sign out',
                  onPressed: handleSignOutTap,
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: handleProfileTap,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF0EC),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: const Color(0xFF00251D),
                          child: Text(
                            (email != null && email.isNotEmpty)
                                ? email[0].toUpperCase()
                                : 'N',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Health Dashboard',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF00251D),
                                ),
                              ),
                              Text(
                                email ?? 'Account Profile',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF38675A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFF38675A)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  key: const Key('drawer_sign_out_btn'),
                  onTap: handleSignOutTap,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE3D5D2)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.logout_rounded, size: 15, color: Color(0xFF9E2A2B)),
                        SizedBox(width: 6),
                        Text(
                          'Sign out',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF9E2A2B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _promptRenameConversation(
    WorkspaceConversation conv,
    String userId,
  ) async {
    final newTitle = await showDialog<String>(
      context: context,
      builder: (_) => _TextInputDialog(
        title: 'Rename Conversation',
        initialValue: conv.title,
        hintText: 'Enter conversation title',
        submitLabel: 'Save',
        maxLength: 80,
      ),
    );

    if (newTitle != null && newTitle.isNotEmpty) {
      await ref.read(chatStreamProvider.notifier).renameConversation(conv.id, newTitle);
      _refreshConversationProviders(userId);
    }
  }

  Future<void> _promptSelectCategories(
    WorkspaceConversation conv,
    String userId,
  ) async {
    final selected = List<String>.from(conv.categories);
    final confirmed = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Edit Categories', style: TextStyle(fontFamily: 'serif')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select up to 3 categories:',
                    style: TextStyle(fontSize: 12, color: Color(0xFF38675A)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: WorkspaceCategory.all.map((cat) {
                      final isChosen = selected.contains(cat);
                      return FilterChip(
                        label: Text(cat, style: const TextStyle(fontSize: 11.5)),
                        selected: isChosen,
                        selectedColor: const Color(0xFFE2EDE5),
                        onSelected: (checked) {
                          setDialogState(() {
                            if (checked) {
                              if (selected.length < 3 && !selected.contains(cat)) {
                                selected.add(cat);
                              }
                            } else {
                              selected.remove(cat);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00251D),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(ctx).pop(selected),
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != null) {
      await ref
          .read(chatStreamProvider.notifier)
          .updateConversationCategories(conv.id, confirmed);
      _refreshConversationProviders(userId);
    }
  }

  Future<void> _confirmDeleteConversation(
    WorkspaceConversation conv,
    String userId,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Conversation?'),
        content: Text('Delete "${conv.title}"? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ref.read(chatStreamProvider.notifier).deleteConversation(conv.id);
      _refreshConversationProviders(userId);
    }
  }

  Future<void> _openSavedItemDialog(
    WorkspaceSavedItem item,
    String userId,
  ) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFAF8F5),
        title: Text(
          item.title,
          style: const TextStyle(fontFamily: 'serif', fontSize: 18, color: Color(0xFF00251D)),
        ),
        content: SingleChildScrollView(
          child: Text(
            item.contentSnippet,
            style: const TextStyle(fontSize: 13, height: 1.45, color: Color(0xFF1B1C19)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('delete'),
            child: const Text('Remove', style: TextStyle(color: Color(0xFF9E2A2B))),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00251D),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop('explore'),
            child: const Text('Explore in Chat'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'delete') {
      await ref.read(workspaceRepositoryProvider).deleteSavedItem(item.id);
      ref.invalidate(userSavedItemsProvider(userId));
    } else if (action == 'explore') {
      ref.read(chatStreamProvider.notifier).startNewConversation();
      if (widget.isDrawer && mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      final router = GoRouter.maybeOf(context);
      if (router != null && mounted && router.state.matchedLocation != '/workspace') {
        router.go('/workspace');
      }
      unawaited(
        ref.read(chatStreamProvider.notifier).sendMessage(
          'Follow up on my saved research note "${item.title}": ${item.contentSnippet}',
        ),
      );
    }
  }

  Future<void> _promptCreateProject(String userId) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _TextInputDialog(
        title: 'Create Research Project',
        initialValue: '',
        hintText: 'e.g. Metabolic Health & Fiber Protocol',
        submitLabel: 'Create',
      ),
    );

    if (name != null && name.isNotEmpty) {
      await ref.read(workspaceRepositoryProvider).createProject(
            userId: userId,
            name: name,
          );
      ref.invalidate(userProjectsProvider(userId));
    }
  }

  static String _formatRelativeDate(DateTime dateTime) {
    final now = DateTime.now();
    final local = dateTime.toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(date).inDays;

    if (diffDays <= 0) {
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return 'Today · $hh:$mm';
    }
    if (diffDays == 1) return 'Yesterday';
    if (diffDays < 7) return '${diffDays}d ago';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[local.month - 1]} ${local.day}';
  }
}

class _TextInputDialog extends StatefulWidget {
  final String title;
  final String initialValue;
  final String hintText;
  final String submitLabel;
  final int? maxLength;

  const _TextInputDialog({
    required this.title,
    required this.initialValue,
    required this.hintText,
    required this.submitLabel,
    this.maxLength,
  });

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardFirstPopScope(
      child: AlertDialog(
        title: Text(widget.title, style: const TextStyle(fontFamily: 'serif')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        decoration: InputDecoration(hintText: widget.hintText),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00251D),
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.submitLabel),
        ),
        ],
      ),
    );
  }
}
