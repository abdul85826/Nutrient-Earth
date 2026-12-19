// ==============================================================================
// Nutrient Earth — Session & Sign-Out Cleanup Service
// Ensures explicit sign-out clears Supabase auth tokens, per-user profile caches,
// staged onboarding data, and resets in-memory session state cleanly.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/chat/state/chat_stream_notifier.dart';
import '../../features/explore/state/explore_state.dart';
import '../../features/living_avatar/application/controllers/living_avatar_controller.dart';
import '../../features/onboarding/data/onboarding_storage_service.dart';
import '../../features/onboarding/state/onboarding_journey_state.dart';
import '../../features/today/state/today_state.dart';
import '../config/supabase_config.dart';
import 'auth_service.dart';
import 'lifecycle/user_account_lifecycle_service.dart';
import 'profile_repository.dart';
import 'startup_coordinator.dart';
import 'web_storage_cleanup.dart';
import 'workspace/workspace_repository.dart';

class SessionCleanupService {
  SessionCleanupService._();

  static Future<void> signOut({
    required AuthService authService,
    required ProfileRepository profileRepository,
    required OnboardingStorageService storageService,
    VoidCallback? onResetMemoryState,
  }) async {
    final userId = authService.currentUser?.id;
    try {
      await authService.signOut();
    } catch (e) {
      debugPrint('[SessionCleanupService] Auth signOut warning: $e');
    }

    if (userId != null && userId.trim().isNotEmpty) {
      final cleanId = userId.trim();
      SupabaseProfileRepository.clearMemoryCacheForUser(cleanId);
      await profileRepository.clearCacheForUser(cleanId);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('ne_daily_tasks_cache_$cleanId');
        await prefs.remove('ne_streak_cache_$cleanId');
        await prefs.remove('ne_streak_idem_$cleanId');
        await prefs.remove('ne_streak_pending_$cleanId');
        await prefs.remove('ne_health_memory_$cleanId');
        await prefs.remove('ne_feedback_history_$cleanId');
        await prefs.remove('ne_active_conv_$cleanId');
        final msgPrefix = 'ne_msgs_${cleanId}_';
        for (final key in prefs.getKeys().toList()) {
          if (key.startsWith(msgPrefix)) {
            await prefs.remove(key);
          }
        }
      } catch (_) {}
    }

    await storageService.clearStagedOnboarding();
    await clearStitchSessionWebStorage(userId: userId);
    onResetMemoryState?.call();
  }

  static Future<void> confirmAndSignOut(
    BuildContext context,
    WidgetRef ref, {
    VoidCallback? beforeNavigate,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFFFAF8F5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Sign out of Nutrient Earth?',
          style: TextStyle(
            color: Color(0xFF00251D),
            fontWeight: FontWeight.w700,
          ),
        ),
        content: const Text(
          'Your saved health profile stays securely stored in your account. Signing out clears your local session on this device.',
          style: TextStyle(color: Color(0xFF38675A), height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF4F6359)),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0B2B26),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final authService = ref.read(authServiceProvider);
    final profileRepository = ref.read(profileRepositoryProvider);
    final storageService = ref.read(onboardingStorageServiceProvider);
    final journeyNotifier = ref.read(onboardingJourneyProvider.notifier);
    final startupNotifier = ref.read(startupCoordinatorProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final router = GoRouter.maybeOf(context);

    await signOut(
      authService: authService,
      profileRepository: profileRepository,
      storageService: storageService,
        onResetMemoryState: () {
          journeyNotifier.reset();
          startupNotifier.resetNavigation();
          container.invalidate(workspaceRepositoryProvider);
          container.invalidate(currentProfileProvider);
          container.invalidate(todayStateProvider);
          container.invalidate(chatStreamProvider);
          container.invalidate(exploreStateProvider);
          container.invalidate(livingAvatarControllerProvider);
        },
    );

    beforeNavigate?.call();

    if (router != null) {
      router.go('/auth?mode=signin');
    }
  }

  /// Guides user through an explicit confirmation (`DELETE`), invokes server-side
  /// permanent erasure (`delete-account`), clears local caches, and redirects to `/welcome`.
  static Future<void> confirmAndDeleteAccount(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final controller = TextEditingController();
    bool isValidPhrase = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFFFAF8F5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Delete Account Permanently?',
            style: TextStyle(
              color: Color(0xFF9E2A2B),
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This permanently erases your login credentials, health profile, daily plan tasks, streak history, '
                'chat conversations, health memory, and uploaded files. This action cannot be undone.',
                style: TextStyle(color: Color(0xFF38675A), fontSize: 13.5, height: 1.45),
              ),
              const SizedBox(height: 14),
              const Text(
                'Type DELETE to confirm:',
                style: TextStyle(
                  color: Color(0xFF00251D),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('delete_account_confirm_input'),
                controller: controller,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'DELETE',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
                onChanged: (val) => setDialogState(
                  () => isValidPhrase = val.trim() == 'DELETE',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: Color(0xFF4F6359))),
            ),
            FilledButton(
              key: const Key('delete_account_execute_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF9E2A2B),
                foregroundColor: Colors.white,
              ),
              onPressed: isValidPhrase ? () => Navigator.of(dialogCtx).pop(true) : null,
              child: const Text('Delete Permanently'),
            ),
          ],
        ),
      ),
    );

    controller.dispose();
    if (confirmed != true || !context.mounted) return;

    final client = SupabaseConfig.client;
    if (client == null || client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Active internet and signed-in session required to delete your account.'),
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Deleting account and erasing data...'),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      await DefaultUserAccountLifecycleService.executeLiveAccountDeletion(client: client);
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop(); // close spinner

      final authService = ref.read(authServiceProvider);
      final profileRepository = ref.read(profileRepositoryProvider);
      final storageService = ref.read(onboardingStorageServiceProvider);
      final journeyNotifier = ref.read(onboardingJourneyProvider.notifier);
      final startupNotifier = ref.read(startupCoordinatorProvider.notifier);
      final container = ProviderScope.containerOf(context, listen: false);
      final router = GoRouter.maybeOf(context);

      await signOut(
        authService: authService,
        profileRepository: profileRepository,
        storageService: storageService,
        onResetMemoryState: () {
          journeyNotifier.reset();
          startupNotifier.resetNavigation();
          container.invalidate(workspaceRepositoryProvider);
          container.invalidate(currentProfileProvider);
          container.invalidate(todayStateProvider);
          container.invalidate(chatStreamProvider);
          container.invalidate(exploreStateProvider);
          container.invalidate(livingAvatarControllerProvider);
        },
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your account and data have been permanently deleted.')),
        );
      }
      router?.go('/auth?mode=signin');
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // close spinner
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF9E2A2B),
            content: Text('Account deletion failed: $e'),
          ),
        );
      }
    }
  }
}
