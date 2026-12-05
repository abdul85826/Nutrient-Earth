// ==============================================================================
// Nutrient Earth — Session & Sign-Out Cleanup Service
// Ensures explicit sign-out clears Supabase auth tokens, per-user profile caches,
// staged onboarding data, and resets in-memory session state cleanly.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/onboarding/data/onboarding_storage_service.dart';
import '../../features/onboarding/state/onboarding_journey_state.dart';
import '../../features/today/state/today_state.dart';
import 'auth_service.dart';
import 'profile_repository.dart';
import 'startup_coordinator.dart';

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
    }

    await storageService.clearStagedOnboarding();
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
        container.invalidate(currentProfileProvider);
        container.invalidate(todayStateProvider);
      },
    );

    beforeNavigate?.call();

    if (router != null) {
      router.go('/welcome');
    }
  }
}
