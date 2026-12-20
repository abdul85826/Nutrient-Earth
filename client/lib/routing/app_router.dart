// ==============================================================================
// Nutrient Earth — App Router (GoRouter)
// Production router connecting all 18 authentic Stitch screens via StitchScreenHostWidget.
// ==============================================================================

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/supabase_config.dart';
import '../core/design_system/components/stitch_screen_host.dart';
import '../core/services/auth_destination_resolver.dart';
import '../core/services/auth_service.dart';
import '../core/services/profile_repository.dart';
import '../features/auth/presentation/auth_callback_screen.dart';
import '../features/avatar_studio/presentation/avatar_studio_screen.dart';
import '../features/botanical/presentation/botanical_library_screen.dart';
import '../features/chat/presentation/intelligence_workspace_screen.dart';
import '../features/getting_started/presentation/getting_started_carousel_screen.dart';
import '../features/health/presentation/health_screen.dart';
import '../features/onboarding/data/onboarding_storage_service.dart';
import '../features/onboarding/state/onboarding_journey_state.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/workspace/presentation/unified_app_shell.dart';

/// Listens to a Stream and notifies GoRouter to re-evaluate route guards
class GoRouterRefreshStream extends ChangeNotifier {
  StreamSubscription<dynamic>? _subscription;

  GoRouterRefreshStream(Stream<dynamic> stream) {
    _subscription = stream.asBroadcastStream().listen(
      (_) => notifyListeners(),
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

Listenable? _buildAuthRefreshListenable() {
  final client = SupabaseConfig.client;
  if (client != null && SupabaseConfig.isInitialized) {
    return GoRouterRefreshStream(client.auth.onAuthStateChange);
  }
  return null;
}

/// Explicitly validates `returnTo` query parameters so only safe, internal,
/// non-looping application paths are honored after authentication.
@visibleForTesting
String? sanitizeInternalReturnTo(String? rawReturnTo) =>
    AuthDestinationResolver.sanitizeReturnTo(rawReturnTo);

/// Route redirect guard for App Router
String? appRouterRedirect(
  BuildContext context,
  GoRouterState state, {
  AuthService? authService,
  ProfileRepository? profileRepository,
  OnboardingStorageService? storageService,
  OnboardingJourneyState Function()? onboardingStateProvider,
}) {
  final effectiveAuth = authService ?? (SupabaseConfig.isInitialized ? const SupabaseAuthService() : null);
  final effectiveProfile = profileRepository ?? (SupabaseConfig.isInitialized ? const SupabaseProfileRepository() : null);
  final effectiveStorage = storageService ?? const OnboardingStorageService();

  // When backend is not initialized (e.g. offline testing, mocking, or unit tests without auth), allow direct navigation
  // while still folding removed duplicate workspace/search aliases to /workspace.
  if (effectiveAuth == null) {
    final path = state.uri.path;
    if (path == '/chat' || path == '/explore' || path == '/research') {
      final q = state.uri.queryParameters['q']?.trim();
      if (q != null && q.isNotEmpty) {
        return '/workspace?q=${Uri.encodeComponent(q)}';
      }
      return '/workspace';
    }
    return null;
  }

  final isAuthenticated = effectiveAuth.isAuthenticated;
  final path = state.uri.path;

  // 1. Always allow OAuth callback processing
  if (path == '/auth/callback' || path == '/login-callback') {
    return null;
  }

  // 2. Intercept OAuth or Magic Link redirect landing with code, error, or hash tokens anywhere
  final hasCode = state.uri.queryParameters.containsKey('code') ||
      (kIsWeb && Uri.base.queryParameters.containsKey('code'));
  final hasError = state.uri.queryParameters.containsKey('error') ||
      (kIsWeb && Uri.base.queryParameters.containsKey('error'));
  final hasHashToken = kIsWeb &&
      (Uri.base.fragment.contains('access_token') ||
          Uri.base.fragment.contains('type=magiclink') ||
          Uri.base.fragment.contains('type=recovery') ||
          Uri.base.fragment.contains('type=signup') ||
          Uri.base.fragment.contains('error='));

  if (path != '/auth/callback' &&
      path != '/login-callback' &&
      (hasCode || hasError || hasHashToken)) {
    final query = state.uri.query.isNotEmpty
        ? state.uri.query
        : (kIsWeb ? Uri.base.query : '');
    return '/auth/callback${query.isNotEmpty ? '?$query' : ''}';
  }

  // Helper: Determine whether the user has completed all onboarding questions
  bool hasCompletedOnboardingFlow() {
    if (onboardingStateProvider != null) {
      final s = onboardingStateProvider();
      if (s.onboardingFinished) return true;
    }
    if (effectiveStorage.isOnboardingCompleted) {
      return true;
    }
    return false;
  }

  // 3. Protected Route Rules:
  // Today Hub, Profile, Workspace, Explore, Multimodal processing & answer routes require authentication
  const protectedRoutes = {
    '/today',
    '/profile',
    '/health',
    '/botanical',
    '/avatar-studio',
    '/workspace',
    '/chat',
    '/processing-view',
    '/answer-experience',
    '/explore',
    '/research',
  };
  final isProtected = protectedRoutes.contains(path) || path.startsWith('/today/');

  if (!isAuthenticated && isProtected) {
    if (hasCompletedOnboardingFlow()) {
      final returnTo = Uri.encodeComponent(state.uri.toString());
      return '/auth?mode=signup&returnTo=$returnTo';
    }
    // No welcome intermediate: fresh visitors go straight to goal pick.
    return '/onboarding/health-goals';
  }

  // Legacy /welcome deep links & browser refresh land correctly:
  // unauthenticated -> goal pick; authenticated -> forwarded by rule 5.
  if (!isAuthenticated && path == '/welcome') {
    return '/onboarding/health-goals';
  }

  // 4. Authentication Route Rules for Unauthenticated Users:
  // Authentication (/auth) cannot be reached before required onboarding completion,
  // except for returning users signing into an existing account (mode=signin).
  if (!isAuthenticated && path == '/auth') {
    final mode = state.uri.queryParameters['mode'] ?? 'signup';
    if (mode == 'signin') {
      // Returning user logging in: allowed
      return null;
    }
    // New registration or default access: requires completed onboarding
    if (!hasCompletedOnboardingFlow()) {
      return '/onboarding/health-goals';
    }
    return null;
  }

  // 5. Authenticated Users Route Enforcement:
  if (isAuthenticated) {
    final currentUser = effectiveAuth.currentUser;
    final cachedProfile = currentUser != null ? effectiveProfile?.getCachedProfileSync(currentUser.id) : null;
    // Effective completion: DB/cache flag OR preserved journey/storage signal.
    // Trusting the cached flag alone bounces completed users (skipped optional
    // steps / remote-sync lag) back into onboarding on every go('/today').
    final onboardingCompleted =
        (cachedProfile?.onboardingCompleted ?? false) || hasCompletedOnboardingFlow();

    // Authenticated user attempting to access /today or /workspace without completed profile is routed to their first incomplete step.
    // On cold start when synchronous cache is empty and onboarding isn't completed in-memory, route via splash coordinator
    // so remote profile state is fetched rather than failing open into an unpersonalized workspace.
    if (path == '/today' || path == '/workspace') {
      if (cachedProfile != null && !onboardingCompleted) {
        return AuthDestinationResolver.resolveFirstIncompleteStep(cachedProfile);
      }
      if (cachedProfile == null && !hasCompletedOnboardingFlow()) {
        return '/splash';
      }
    }

    // Legacy search & duplicate chat routes collapse into the ONE central /workspace.
    if (path == '/chat' ||
        path == '/explore' ||
        path == '/research' ||
        path == '/processing-view' ||
        path == '/answer-experience') {
      final q = state.uri.queryParameters['q']?.trim();
      if (q != null && q.isNotEmpty) {
        return '/workspace?q=${Uri.encodeComponent(q)}';
      }
      return '/workspace';
    }

    // Authenticated users navigating to /auth or /welcome are automatically redirected forward.
    // Accounts that already finished onboarding also skip /onboarding/completion straight to /workspace,
    // while incomplete authenticated accounts must be allowed into Step 14 (/onboarding/completion)
    // to finish saving their profile.
    if (path == '/auth' ||
        path == '/welcome' ||
        (path == '/onboarding/completion' && onboardingCompleted)) {
      final safeReturnTo = sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']);
      if (safeReturnTo != null) {
        return safeReturnTo;
      }
      return onboardingCompleted
          ? '/workspace'
          : AuthDestinationResolver.resolveFirstIncompleteStep(cachedProfile);
    }

    // Generic /onboarding alias for authenticated users
    if (path == '/onboarding') {
      return onboardingCompleted
          ? '/workspace'
          : AuthDestinationResolver.resolveFirstIncompleteStep(cachedProfile);
    }
  }

  return null;
}

/// Post-carousel entry for Get Started / Skip: authenticated users resolve
/// to their existing destination (Workspace or first incomplete onboarding
/// step); unauthenticated visitors enter the signed-out auth flow, whose
/// guard routes them into onboarding completion first.
Future<void> _goAfterGettingStarted(
  BuildContext context, {
  AuthService? authService,
  ProfileRepository? profileRepository,
}) async {
  final user = authService?.currentUser ?? SupabaseConfig.client?.auth.currentUser;
  if (user != null) {
    try {
      final repo = profileRepository ?? const SupabaseProfileRepository();
      final destination = await AuthDestinationResolver.resolveDestination(
        profileRepository: repo,
        userId: user.id,
      );
      if (context.mounted) context.go(destination);
      return;
    } catch (_) {
      // Fall through to the signed-out entry below.
    }
  }
  if (context.mounted) context.go('/auth?mode=signup');
}

/// Fallback for protected-but-routeless paths: land on the central Workspace
/// (authenticated) or the goal step (unauthenticated) instead of the raw
/// GoRouter error page, then redirect. No welcome intermediate.
class _RoutelessPathFallback extends StatelessWidget {
  final bool authenticated;

  const _RoutelessPathFallback({required this.authenticated});

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) {
        context.go(authenticated ? '/workspace' : '/onboarding/health-goals');
      }
    });
    return authenticated
        ? const IntelligenceWorkspaceScreen()
        : const StitchScreenHostWidget(screenIndex: 4);
  }
}

/// Factory function to create GoRouter instance
GoRouter createAppRouter({
  AuthService? authService,
  ProfileRepository? profileRepository,
  OnboardingStorageService? storageService,
  OnboardingJourneyState Function()? onboardingStateProvider,
  Listenable? refreshListenable,
  String initialLocation = '/splash',
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: refreshListenable,
    redirect: (BuildContext context, GoRouterState state) => appRouterRedirect(
      context,
      state,
      authService: authService,
      profileRepository: profileRepository,
      storageService: storageService,
      onboardingStateProvider: onboardingStateProvider,
    ),
    // Protected-but-routeless paths (/processing-view, /answer-experience,
    // /research, /today/*) land here instead of the raw GoRouter error page.
    errorBuilder: (context, state) => _RoutelessPathFallback(
      authenticated: authService?.currentUser != null,
    ),
    routes: [
      // Milestone 1: native six-slide Getting Started carousel (replaces the
      // screen-01 splash HTML at the canonical entry). Entry actions reuse
      // the established destination resolution: authenticated users forward
      // via AuthDestinationResolver; unauthenticated Get Started/Skip go to
      // the signed-out auth entry (guard completes onboarding routing), and
      // returning users use the sign-in flow directly.
      GoRoute(
        path: '/',
        builder: (context, state) => GettingStartedCarouselScreen(
          onGetStarted: () => _goAfterGettingStarted(
            context,
            authService: authService,
            profileRepository: profileRepository,
          ),
          onSignIn: () => context.go('/auth?mode=signin'),
        ),
      ),
      GoRoute(
        path: '/splash',
        builder: (context, state) => GettingStartedCarouselScreen(
          onGetStarted: () => _goAfterGettingStarted(
            context,
            authService: authService,
            profileRepository: profileRepository,
          ),
          onSignIn: () => context.go('/auth?mode=signin'),
        ),
      ),

      // Screen 02 (Welcome) removed from the startup journey (2026-12):
      // /welcome is handled entirely by the redirect guard above so deep
      // links, refreshes, and back-stack entries resolve to the goal step
      // (unauthenticated) or the authenticated destination. No route is
      // registered for it here.

      // Screen 03: Authentication Trust Verification
      GoRoute(
        path: '/auth',
        builder: (context, state) => StitchScreenHostWidget(
          key: ValueKey('stitch_auth_${state.uri.queryParameters['mode'] ?? 'signup'}'),
          screenIndex: 3,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
          authMode: state.uri.queryParameters['mode'],
        ),
      ),
      GoRoute(
        path: '/auth/verify-email',
        builder: (context, state) => StitchScreenHostWidget(
          key: ValueKey('stitch_verify_${state.uri.queryParameters['mode'] ?? 'signup'}'),
          screenIndex: 3,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
          authMode: state.uri.queryParameters['mode'],
        ),
      ),
      GoRoute(
        path: '/auth/callback',
        builder: (context, state) => AuthCallbackScreen(
          code: state.uri.queryParameters['code'],
          error: state.uri.queryParameters['error'],
          errorDescription: state.uri.queryParameters['error_description'],
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/login-callback',
        builder: (context, state) => AuthCallbackScreen(
          code: state.uri.queryParameters['code'],
          error: state.uri.queryParameters['error'],
          errorDescription: state.uri.queryParameters['error_description'],
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 04: Health Goals Conditions Discovery
      GoRoute(
        path: '/onboarding/health-goals',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 4,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/goals',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 4,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const StitchScreenHostWidget(screenIndex: 4),
      ),

      // Screen 05: Practical Difficulties & Functional Challenges
      GoRoute(
        path: '/onboarding/practical-difficulties',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 5,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/difficulties',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 5,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 06: Daily Impact Rating
      GoRoute(
        path: '/onboarding/daily-impact',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 6,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/impact',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 6,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 07: Food Choices & Dietary Profile
      GoRoute(
        path: '/onboarding/food-choices',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 7,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 08: Review Health Profile Phase 1 Checkpoint
      GoRoute(
        path: '/onboarding/review-phase1',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 8,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 09: Personal Details
      GoRoute(
        path: '/onboarding/personal-details',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 9,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 10: Body Measurements
      GoRoute(
        path: '/onboarding/body-measurements',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 10,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/measurements',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 10,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 11: Health Concerns (What Would You Like Help With)
      GoRoute(
        path: '/onboarding/health-concerns',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 11,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/concerns',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 11,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 12: Food Restrictions & Allergies
      GoRoute(
        path: '/onboarding/food-restrictions',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 12,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/restrictions',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 12,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 13: Eating Routine
      GoRoute(
        path: '/onboarding/eating-routine',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 13,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 14: Daily Activity Level
      GoRoute(
        path: '/onboarding/daily-activity',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 14,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/activity',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 14,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 15: Sleep Patterns & Recovery
      GoRoute(
        path: '/onboarding/sleep-patterns',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 15,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/sleep',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 15,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 16: Knowledge Level (Fitness & Nutrition)
      GoRoute(
        path: '/onboarding/knowledge-level',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 16,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),
      GoRoute(
        path: '/onboarding/knowledge',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 16,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Screen 17: Profile Completion (Your Journey Starts Here)
      GoRoute(
        path: '/onboarding/completion',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 17,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Optional safety context (2-screen onboarding step 2, virtual stage 19)
      GoRoute(
        path: '/onboarding/safety',
        builder: (context, state) => StitchScreenHostWidget(
          screenIndex: 19,
          returnTo: sanitizeInternalReturnTo(state.uri.queryParameters['returnTo']),
        ),
      ),

      // Persistent Unified Application Shell:
      // Keeps the left sidebar & conversation workspace continuous across
      // /workspace (central AI conversation) and feature destinations.
      ShellRoute(
        builder: (context, state, child) => UnifiedAppShell(child: child),
        routes: [
          GoRoute(
            path: '/workspace',
            builder: (context, state) => IntelligenceWorkspaceScreen(
              initialQuery: state.uri.queryParameters['q'],
            ),
          ),
          GoRoute(
            path: '/today',
            builder: (context, state) =>
                const StitchScreenHostWidget(screenIndex: 18),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
          GoRoute(
            path: '/health',
            builder: (context, state) => const HealthScreen(),
          ),
          GoRoute(
            path: '/botanical',
            builder: (context, state) => const BotanicalLibraryScreen(),
          ),
          GoRoute(
            path: '/avatar-studio',
            builder: (context, state) => const AvatarStudioScreen(),
          ),
        ],
      ),
    ],
  );
}

/// Reactive Riverpod Provider for GoRouter
final appRouterProvider = Provider<GoRouter>((ref) {
  final authService = ref.watch(authServiceProvider);
  final profileRepository = ref.watch(profileRepositoryProvider);
  final storageService = ref.watch(onboardingStorageServiceProvider);
  final refreshNotifier = GoRouterRefreshStream(authService.authStateChanges);
  ref.onDispose(refreshNotifier.dispose);

  return createAppRouter(
    authService: authService,
    profileRepository: profileRepository,
    storageService: storageService,
    onboardingStateProvider: () => ref.read(onboardingJourneyProvider),
    refreshListenable: refreshNotifier,
  );
});

/// Default singleton appRouter instance for backward compatibility & tests
final appRouter = createAppRouter(
  refreshListenable: _buildAuthRefreshListenable(),
);
