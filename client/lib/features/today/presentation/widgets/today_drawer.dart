import 'package:flutter/material.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../chat/presentation/widgets/intelligence_workspace_sidebar.dart';

/// Left hamburger drawer for the Today view backed by the live
/// [IntelligenceWorkspaceSidebar] conversation, search, category, and health store.
class TodayDrawer extends StatelessWidget {
  final VoidCallback onNewChat;
  final ValueChanged<String> onSelectHistory;
  final VoidCallback onProfileTap;

  const TodayDrawer({
    super.key,
    required this.onNewChat,
    required this.onSelectHistory,
    required this.onProfileTap,
  });

  @override
  Widget build(BuildContext context) {
    return Drawer(
      width: 312,
      backgroundColor: NETokens.background,
      elevation: 4,
      child: IntelligenceWorkspaceSidebar(
        isDrawer: true,
        navigateToWorkspaceOnSelect: true,
        onProfileTap: onProfileTap,
      ),
    );
  }
}
