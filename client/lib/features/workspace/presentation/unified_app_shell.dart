// ==============================================================================
// Nutrient Earth — Persistent Unified Application Shell
// Hosts ONE persistent sidebar / mobile drawer and preserves workspace,
// navigation, scroll, and conversation state across all authenticated routes:
// - /workspace (central & only AI conversation workspace)
// - /today     (Daily Actions & Articles)
// - /health    (Continuous Readings & Health Record)
// - /botanical (Botanical Library)
// - /profile   (Profile & Account Settings)
// - /avatar-studio
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design_system/components/back_priority.dart';
import '../../chat/presentation/widgets/intelligence_workspace_sidebar.dart';

class UnifiedShellScope extends InheritedWidget {
  final bool isDesktop;
  final bool isSidebarCollapsed;
  final VoidCallback openDrawer;
  final VoidCallback toggleSidebarCollapse;

  const UnifiedShellScope({
    super.key,
    required this.isDesktop,
    required this.isSidebarCollapsed,
    required this.openDrawer,
    required this.toggleSidebarCollapse,
    required super.child,
  });

  static UnifiedShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<UnifiedShellScope>();
  }

  @override
  bool updateShouldNotify(covariant UnifiedShellScope oldWidget) {
    return isDesktop != oldWidget.isDesktop ||
        isSidebarCollapsed != oldWidget.isSidebarCollapsed;
  }
}

class UnifiedAppShell extends StatefulWidget {
  final Widget child;

  const UnifiedAppShell({
    super.key,
    required this.child,
  });

  @override
  State<UnifiedAppShell> createState() => _UnifiedAppShellState();
}

class _UnifiedAppShellState extends State<UnifiedAppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isSidebarCollapsed = false;

  void _openDrawer() {
    _scaffoldKey.currentState?.openDrawer();
  }

  void _toggleSidebarCollapse() {
    setState(() => _isSidebarCollapsed = !_isSidebarCollapsed);
  }

  void _handleBack(bool isDesktop) {
    if (!mounted) return;
    if (dismissKeyboardIfVisible()) return;
    if (!isDesktop && (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
      _scaffoldKey.currentState?.closeDrawer();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
        return;
      }
      final currentPath = router.state.matchedLocation;
      if (currentPath != '/workspace') {
        router.go('/workspace');
        return;
      }
    }
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack(isDesktop);
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: const Color(0xFFFAF8F5),
        drawer: isDesktop
            ? null
            : const Drawer(
                width: 312,
                child: IntelligenceWorkspaceSidebar(isDrawer: true),
              ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Row(
            children: [
              if (isDesktop)
                IntelligenceWorkspaceSidebar(
                  isCollapsed: _isSidebarCollapsed,
                  onToggleCollapse: _toggleSidebarCollapse,
                ),
              Expanded(
                child: UnifiedShellScope(
                  isDesktop: isDesktop,
                  isSidebarCollapsed: _isSidebarCollapsed,
                  openDrawer: _openDrawer,
                  toggleSidebarCollapse: _toggleSidebarCollapse,
                  child: widget.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
