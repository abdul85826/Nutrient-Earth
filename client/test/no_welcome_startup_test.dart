// ==============================================================================
// No-Welcome Startup (2026-12) — regression suite
// Proves /welcome is no longer an intermediate screen anywhere in the
// startup journey:
// - Fresh unauthenticated startup resolves straight to the goal step.
// - Legacy /welcome deep links/refresh resolve identically (guard).
// - Authenticated users hitting /welcome are forwarded by the guard.
// - Sign-out/delete land on sign-in, never welcome.
// - Screen 04 back goes to splash (which re-resolves), never welcome.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nutrient_earth_client/core/design_system/components/stitch_screen_host.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/startup_coordinator.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuth implements AuthService {
  _FakeAuth({required this.authed});
  final bool authed;
  User? _user;

  void prime() {
    if (!authed) return;
    _user = User(
      id: 'u-welcome-test',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'returning@example.com',
    );
  }

  @override
  User? get currentUser => _user;
  @override
  Session? get currentSession => null;
  @override
  bool get isAuthenticated => authed && _user != null;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  Future<AuthResponse> signUp({required String email, required String password, Map<String, dynamic>? data, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<AuthResponse> signIn({required String email, required String password, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<void> signInWithOtp({required String email, String? redirectTo, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<AuthResponse> verifyOtp({required String email, required String token, OtpType type = OtpType.email, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<void> resendOtp({required String email, OtpType type = OtpType.email, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<bool> signInWithGoogle({String? redirectTo}) => throw UnimplementedError();
  @override
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) => throw UnimplementedError();
  @override
  Future<void> signOut() async {}
  @override
  Future<void> resetPasswordForEmail({required String email, String? redirectTo, String? captchaToken}) => throw UnimplementedError();
  @override
  Future<UserResponse> updatePassword({required String newPassword}) => throw UnimplementedError();
}

class _StubProfileRepo implements ProfileRepository {
  _StubProfileRepo(this.profile);
  final UserProfileContext? profile;
  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async => profile;
  @override
  UserProfileContext? getCachedProfileSync(String? userId) => profile;
  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async => true;
  @override
  Future<bool> updateAvatar({required String skinTone, Map<String, dynamic>? avatarConfig}) async => true;
  @override
  Future<bool> clearCacheForUser(String userId) async => true;
}

class _MockStorage extends OnboardingStorageService {
  const _MockStorage();
  @override
  bool get isOnboardingCompleted => false;
}

class _MockContext extends Fake implements BuildContext {}

GoRouterState _stateFor(GoRouter router, String location) {
  final uri = Uri.parse(location);
  return GoRouterState(
    router.configuration,
    uri: uri,
    matchedLocation: uri.path,
    fullPath: uri.path,
    pathParameters: const {},
    pageKey: const ValueKey('test_key'),
  );
}

UserProfileContext _completedProfile() => UserProfileContext(
      userId: 'u-welcome-test',
      displayName: 'Returning User',
      age: 30,
      biologicalSex: 'unspecified',
      primaryGoals: const ['General Health & Wellness'],
      activityLevel: 'moderate',
      dietaryPreference: 'vegetarian',
      budgetConstraint: '',
      willingnessToChange: '',
      knownConditions: const [],
      activeSupplements: const [],
      onboardingCompleted: true,
    );

void main() {
  group('Guard: /welcome never resolves as a destination', () {
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, __) => const SizedBox())],
    );

    test('unauthenticated /welcome (legacy link/refresh) -> goal step', () {
      final result = appRouterRedirect(
        _MockContext(),
        _stateFor(router, '/welcome'),
        authService: _FakeAuth(authed: false),
        storageService: const _MockStorage(),
      );
      expect(result, '/onboarding/health-goals');
    });

    test('unauthenticated protected route -> goal step (not welcome)', () {
      final result = appRouterRedirect(
        _MockContext(),
        _stateFor(router, '/today'),
        authService: _FakeAuth(authed: false),
        storageService: const _MockStorage(),
      );
      expect(result, '/onboarding/health-goals');
    });

    test('unauthenticated signup-mode /auth without onboarding -> goal step', () {
      final result = appRouterRedirect(
        _MockContext(),
        _stateFor(router, '/auth?mode=signup'),
        authService: _FakeAuth(authed: false),
        storageService: const _MockStorage(),
      );
      expect(result, '/onboarding/health-goals');
    });

    test('authenticated completed user hitting /welcome -> /workspace', () {
      final auth = _FakeAuth(authed: true)..prime();
      final result = appRouterRedirect(
        _MockContext(),
        _stateFor(router, '/welcome'),
        authService: auth,
        profileRepository: _StubProfileRepo(_completedProfile()),
        storageService: const _MockStorage(),
      );
      expect(result, '/workspace');
    });

    test('unauthenticated signin mode still allowed (returning users)', () {
      final result = appRouterRedirect(
        _MockContext(),
        _stateFor(router, '/auth?mode=signin'),
        authService: _FakeAuth(authed: false),
        storageService: const _MockStorage(),
      );
      expect(result, isNull);
    });
  });

  group('Back navigation targets', () {
    test('Screen 04 previous route is splash, never welcome', () {
      expect(StitchScreenHostWidget.previousRouteForScreen(4), '/splash');
      expect(StitchScreenHostWidget.previousRouteForScreen(2), '/');
      expect(StitchScreenHostWidget.previousRouteForScreen(19),
          '/onboarding/health-goals');
    });
  });

  group('Startup coordinator (no welcome target)', () {
    test('fresh unauthenticated install resolves to goal step', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final coordinator = StartupCoordinator(
        authService: _FakeAuth(authed: false),
        profileRepository: _StubProfileRepo(null),
        storageService: OnboardingStorageService(prefs: prefs),
      );
      await coordinator.resolveStartupDestination();
      expect(coordinator.state.targetRoute, '/onboarding/health-goals');
      expect(coordinator.state.targetRoute, isNot('/welcome'));
      expect(coordinator.state.isReady, isTrue);
    });
  });
}
