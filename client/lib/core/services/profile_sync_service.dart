// ==============================================================================
// Nutrient Earth — Profile Synchronization Service
// Idempotently synchronizes unauthenticated onboarding answers to Supabase
// public.profiles and seeds goal-tailored tasks in public.user_daily_tasks.
// Enforces server-verified user identity, clinical safety constraints,
// and clean purging of local staging upon successful synchronization.
// ==============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/personalization/user_profile_context.dart';
import '../../features/onboarding/data/onboarding_storage_service.dart';
import '../../features/onboarding/state/onboarding_journey_state.dart';
import 'auth_service.dart';
import 'profile_repository.dart';
import 'task_repository.dart';

class ProfileSyncService {
  final OnboardingStorageService _storageService;
  final ProfileRepository _profileRepo;
  final TaskRepository _taskRepo;

  const ProfileSyncService({
    required OnboardingStorageService storageService,
    required ProfileRepository profileRepo,
    required TaskRepository taskRepo,
  })  : _storageService = storageService,
        _profileRepo = profileRepo,
        _taskRepo = taskRepo;

  /// Idempotently synchronizes staged onboarding state to the authenticated profile.
  /// Persistence & recovery contract:
  /// - Never overwrites an already completed account profile (`existing.onboardingCompleted == true`):
  ///   preserves server data, hydrates `notifier` from the existing profile, and clears stale staging.
  /// - If the authoritative profile check fails over the network, staged onboarding is left intact
  ///   and `false` is returned without writing.
  /// - Local staged onboarding (`ne_staged_onboarding_v1`) is cleared ONLY when
  ///   an existing profile is preserved OR `notifier.saveAndComplete` confirms `saveUserProfile` succeeded.
  /// - If the authoritative remote write fails, staged onboarding storage and
  ///   `OnboardingJourneyNotifier` state remain intact for safe retry, and `false` is returned.
  Future<bool> synchronizeStagedOnboarding({
    required User user,
    required OnboardingJourneyNotifier notifier,
  }) async {
    try {
      // 0. Never overwrite an existing user's completed profile during sign-in/OAuth callback.
      UserProfileContext? existingProfile;
      if (_profileRepo is SupabaseProfileRepository) {
        final status = await _profileRepo.fetchAuthoritativeProfileStatus(user.id);
        if (status.remoteError) {
          debugPrint(
            '[ProfileSyncService] Authoritative profile lookup failed for ${user.id}. Preserving staged onboarding safely.',
          );
          return false;
        }
        existingProfile = status.profile;
      } else {
        existingProfile = await _profileRepo.getCurrentUserProfile(
          explicitUserId: user.id,
        );
      }

      if (existingProfile != null && existingProfile.onboardingCompleted) {
        await _storageService.clearStagedOnboarding();
        notifier.hydrateFromProfile(existingProfile);
        debugPrint(
          '[ProfileSyncService] Existing completed profile found for ${user.id}. Preserved server profile and cleared staged buffer.',
        );
        return false;
      }

      // 1. Check in-memory state or load staged state from secure local storage
      var currentState = notifier.currentState;
      if (currentState.healthGoals.isEmpty) {
        final staged = await _storageService.loadStagedOnboarding();
        if (staged != null && staged.healthGoals.isNotEmpty) {
          notifier.hydrate(staged);
          currentState = staged;
        }
      }

      // If no onboarding data was collected (e.g. standard returning login), skip sync
      if (currentState.healthGoals.isEmpty && currentState.difficulties.isEmpty) {
        debugPrint('[ProfileSyncService] No staged onboarding answers found for user ${user.id}. Skipping sync.');
        return false;
      }

      // Partial (paused/interrupted) onboarding must never be marked complete:
      // preserve staged answers untouched so resume can continue from them.
      if (!_isOnboardingComplete(currentState)) {
        debugPrint('[ProfileSyncService] Staged onboarding incomplete for user ${user.id}. Preserving staged answers without marking complete.');
        return false;
      }

      debugPrint('[ProfileSyncService] Synchronizing staged onboarding for user ${user.id}...');

      // 2. Perform atomic profile persistence with verified server user id
      final success = await notifier.saveAndComplete(
        auth: _FixedUserAuthService(user),
        profileRepo: _profileRepo,
        taskRepo: _taskRepo,
      );

      if (success) {
        // 3. Securely wipe local staging storage and reset notifier state upon successful account synchronization
        await _storageService.clearStagedOnboarding();
        notifier.reset();
        debugPrint('[ProfileSyncService] Staged onboarding successfully synchronized and local buffer purged.');
        return true;
      } else {
        debugPrint('[ProfileSyncService] Failed to synchronize profile: ${notifier.currentState.saveError}');
        return false;
      }
    } catch (e) {
      debugPrint('[ProfileSyncService] Synchronization error: $e');
      return false;
    }
  }

  /// A staged journey may only be persisted as a completed profile when
  /// every *essential* step carries an explicit answer (or an explicit skip
  /// where the step offers one): main goal, daily-impact answered/skipped,
  /// basic profile (name, age), allergies explicitly answered (safety), and
  /// existing activity context. Dietary pattern, eating routine, sleep, and
  /// evidence-depth preference are progressive-profile fields (skippable now,
  /// completable later from Profile/Health) and do not gate completion.
  /// Difficulties/concerns may legitimately be empty (answered "none" /
  /// skipped via Continue), so they are not gated.
  static bool _isOnboardingComplete(OnboardingJourneyState s) {
    final restrictionsAnswered = s.allergens.isNotEmpty ||
        s.strictlyNoRestrictions ||
        s.customAllergen.trim().isNotEmpty;
    // Steps with explicit skip affordances (measurements, food choices,
    // eating routine, sleep, knowledge depth) count as answered when
    // skipped, matching saveAndComplete semantics; requiring them here
    // permanently strands skippers as "incomplete".
    return s.healthGoals.isNotEmpty &&
        (s.dailyImpacts.isNotEmpty || s.dailyImpactsSkipped) &&
        s.firstName.trim().isNotEmpty &&
        s.age > 0 &&
        restrictionsAnswered &&
        s.activityLevel.isNotEmpty;
  }
}

/// Helper adapter ensuring saveAndComplete uses the verified authenticated User
class _FixedUserAuthService implements AuthService {
  final User _user;
  const _FixedUserAuthService(this._user);

  @override
  User? get currentUser => _user;

  @override
  Session? get currentSession => null;

  @override
  bool get isAuthenticated => true;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) => throw UnimplementedError();

  @override
  Future<void> resendOtp({required String email, OtpType type = OtpType.email, String? captchaToken}) => throw UnimplementedError();

  @override
  Future<void> resetPasswordForEmail({
    required String email,
    String? redirectTo,
    String? captchaToken,
  }) =>
      throw UnimplementedError();

  @override
  Future<AuthResponse> signIn({
    required String email,
    required String password,
    String? captchaToken,
  }) =>
      throw UnimplementedError();

  @override
  Future<bool> signInWithGoogle({String? redirectTo}) => throw UnimplementedError();

  @override
  Future<void> signInWithOtp({required String email, String? redirectTo, String? captchaToken}) => throw UnimplementedError();

  @override
  Future<void> signOut() => throw UnimplementedError();

  @override
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    Map<String, dynamic>? data,
    String? captchaToken,
  }) =>
      throw UnimplementedError();

  @override
  Future<UserResponse> updatePassword({required String newPassword}) => throw UnimplementedError();

  @override
  Future<AuthResponse> verifyOtp({required String email, required String token, OtpType type = OtpType.email, String? captchaToken}) => throw UnimplementedError();
}

final profileSyncServiceProvider = Provider<ProfileSyncService>((ref) {
  return ProfileSyncService(
    storageService: ref.watch(onboardingStorageServiceProvider),
    profileRepo: ref.watch(profileRepositoryProvider),
    taskRepo: ref.watch(taskRepositoryProvider),
  );
});

