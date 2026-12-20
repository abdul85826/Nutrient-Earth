// ==============================================================================
// Nutrient Earth — Auth Destination Resolver
// Resolves post-authentication navigation destination based on the user's
// verified, persisted onboarding status across Web, Android, and iOS.
// Rules (2-screen onboarding, 2026-12):
// - No profile at all -> /onboarding/health-goals (Screen 04, goal pick)
// - ANY saved profile (completed OR partially filled) -> /workspace (Central AI Workspace).
//   Optional fields complete progressively via NextAction/Profile — they
//   NEVER bounce a returning user back into the wizard.
// - resolveFirstIncompleteStep is retained ONLY for opt-in profile
//   completion resume, not as an entry gate.
// ==============================================================================

import 'package:flutter/foundation.dart';
import '../domain/personalization/user_profile_context.dart';
import 'profile_repository.dart';

class AuthDestinationResolver {
  const AuthDestinationResolver._();

  static const Set<String> _allowedReturnPrefixes = {
    '/today',
    '/profile',
    '/health',
    '/botanical',
    '/avatar-studio',
    '/workspace',
    '/chat',
    '/onboarding',
    '/processing-view',
    '/answer-experience',
    '/explore',
    '/research',
  };

  /// Validates and normalizes `returnTo` so only internal, non-looping
  /// application routes are accepted across auth and onboarding flows.
  static String? sanitizeReturnTo(String? rawReturnTo) {
    if (rawReturnTo == null || rawReturnTo.trim().isEmpty) return null;
    final String decoded;
    try {
      decoded = Uri.decodeComponent(rawReturnTo.trim());
    } catch (_) {
      return null;
    }
    if (!decoded.startsWith('/') ||
        decoded.startsWith('//') ||
        decoded.contains('://')) {
      return null;
    }
    final parsed = Uri.tryParse(decoded);
    if (parsed == null || parsed.hasScheme || parsed.hasAuthority) {
      return null;
    }
    final path = parsed.path;
    if (path.isEmpty ||
        path == '/' ||
        path == '/splash' ||
        path.startsWith('/auth') ||
        path.startsWith('/welcome') ||
        path.startsWith('/onboarding/completion')) {
      return null;
    }
    final isAllowed = _allowedReturnPrefixes.any(
      (prefix) => path == prefix || path.startsWith('$prefix/'),
    );
    return isAllowed ? decoded : null;
  }

  /// Resolves the canonical destination route for an authenticated user.
  static Future<String> resolveDestination({
    required ProfileRepository profileRepository,
    required String userId,
    String? returnTo,
  }) async {
    // 1. Honor valid, safe internal returnTo parameters if specified.
    final safeReturnTo = sanitizeReturnTo(returnTo);
    if (safeReturnTo != null) {
      return safeReturnTo;
    }

    // 2. Query persisted profile context (Supabase remote first, local cache fallback)
    try {
      final profile = await profileRepository.getCurrentUserProfile(explicitUserId: userId);

      // New account: No profile record exists yet -> 2-screen onboarding
      if (profile == null) {
        debugPrint('[AuthDestinationResolver] New account detected for user $userId -> /onboarding/health-goals');
        return '/onboarding/health-goals';
      }

      // Returning account (completed OR partial): always enter the central workspace.
      // Optional fields are completed progressively (NextAction/Profile);
      // gating on empty optional fields is what trapped returning users
      // in the 14-step wizard.
      debugPrint(
          '[AuthDestinationResolver] Returning account for user $userId (completed=${profile.onboardingCompleted}) -> /workspace');
      return '/workspace';
    } catch (e) {
      debugPrint('[AuthDestinationResolver] Error fetching profile: $e -> fallback to /onboarding/health-goals');
      return '/onboarding/health-goals';
    }
  }

  /// Evaluates profile attributes sequentially to determine the first incomplete onboarding screen.
  static String resolveFirstIncompleteStep(UserProfileContext? profile) {
    if (profile == null) {
      return '/onboarding/health-goals';
    }
    if (profile.primaryGoals.isEmpty) {
      return '/onboarding/health-goals'; // Screen 04
    }
    if (profile.difficulties.isEmpty && profile.dailyImpacts.isEmpty) {
      return '/onboarding/difficulties'; // Screen 05
    }
    if (profile.dailyImpacts.isEmpty) {
      return '/onboarding/daily-impact'; // Screen 06
    }
    if (profile.displayName.isEmpty || profile.displayName == 'User') {
      return '/onboarding/personal-details'; // Screen 09
    }
    if (profile.heightCm == null && profile.weightKg == null) {
      return '/onboarding/body-measurements'; // Screen 10
    }
    if (profile.knownConditions.isEmpty) {
      return '/onboarding/health-concerns'; // Screen 11
    }
    if (profile.allergies.isEmpty &&
        !profile.knownConditions.contains('Allergy: None reported')) {
      return '/onboarding/food-restrictions'; // Screen 12
    }
    if (profile.activityLevel.isEmpty) {
      return '/onboarding/activity'; // Screen 14 (essential context)
    }
    // Eating routine, sleep, knowledge depth, and dietary pattern are
    // progressive-profile fields: empty means "complete later", not
    // "resume onboarding here".
    // Every step answered but not yet marked complete: resume at the
    // final review so the user confirms instead of looping to Step 1.
    return '/onboarding/completion'; // Screen 17
  }
}

