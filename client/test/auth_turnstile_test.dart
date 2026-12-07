// ==============================================================================
// Nutrient Earth — Auth & Turnstile Security Tests
// Verifies Turnstile challenge dialog lifecycle, mock-token rejection, and
// protected GoRouter route guards across unauthenticated vs authenticated state.
// ==============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/features/auth/presentation/widgets/turnstile_challenge_dialog.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';

class _StubAuthService implements AuthService {
  @override
  User? get currentUser => null;
  @override
  Session? get currentSession => null;
  @override
  bool get isAuthenticated => false;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) =>
      throw UnimplementedError();
  @override
  Future<void> resetPasswordForEmail({
    required String email,
    String? redirectTo,
    String? captchaToken,
  }) async {}
  @override
  Future<void> resendOtp({
    required String email,
    OtpType type = OtpType.email,
    String? captchaToken,
  }) async {}
  @override
  Future<AuthResponse> signIn({
    required String email,
    required String password,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<bool> signInWithGoogle({String? redirectTo}) async => false;
  @override
  Future<void> signInWithOtp({
    required String email,
    String? redirectTo,
    String? captchaToken,
  }) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    Map<String, dynamic>? data,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
  @override
  Future<UserResponse> updatePassword({required String newPassword}) =>
      throw UnimplementedError();
  @override
  Future<AuthResponse> verifyOtp({
    required String email,
    required String token,
    OtpType type = OtpType.email,
    String? captchaToken,
  }) =>
      throw UnimplementedError();
}

class _StubProfileRepo implements ProfileRepository {
  @override
  Future<bool> clearCacheForUser(String userId) async => true;
  @override
  UserProfileContext? getCachedProfileSync(String? userId) => null;
  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async =>
      null;
  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async => true;
  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async =>
      true;
}

class _StubStorage extends OnboardingStorageService {
  @override
  Future<OnboardingJourneyState?> loadStagedOnboarding() async => null;
}

void main() {
  tearDown(() {
    TurnstileChallengeDialog.challengeOverrideForTesting = null;
  });

  group('Turnstile & Auth Route Security', () {
    testWidgets('TurnstileChallengeDialog.show returns verified token without hanging',
        (tester) async {
      TurnstileChallengeDialog.challengeOverrideForTesting = (
        context, {
        required String siteKey,
        String? actionLabel,
      }) async {
        expect(siteKey, equals('0x4AAAAAAF7pSMBIkjdSvcBE'));
        return 'real.turnstile.token.payload';
      };

      String? capturedToken;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                capturedToken = await TurnstileChallengeDialog.show(
                  context,
                  siteKey: '0x4AAAAAAF7pSMBIkjdSvcBE',
                  actionLabel: 'Verify sign-in',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(capturedToken, equals('real.turnstile.token.payload'));
    });

    testWidgets('TurnstileChallengeDialog returns null cleanly when siteKey is empty',
        (tester) async {
      String? capturedToken = 'sentinel';
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                capturedToken = await TurnstileChallengeDialog.show(
                  context,
                  siteKey: '',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(capturedToken, isNull);
    });

    testWidgets('Unauthenticated access to protected routes redirects cleanly',
        (tester) async {
      final router = createAppRouter(
        authService: _StubAuthService(),
        profileRepository: _StubProfileRepo(),
        storageService: _StubStorage(),
        onboardingStateProvider: () => const OnboardingJourneyState(),
        initialLocation: '/today',
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        isNot(equals('/today')),
      );
      expect(
        router.routeInformationProvider.value.uri.path,
        equals('/welcome'),
      );
    });

    test('SupabaseAuthService strips placeholder and oversized CAPTCHA tokens', () {
      expect(SupabaseAuthService.normalizeCaptchaToken(null), isNull);
      expect(SupabaseAuthService.normalizeCaptchaToken('   '), isNull);
      expect(SupabaseAuthService.normalizeCaptchaToken('bypass_token'), isNull);
      expect(SupabaseAuthService.normalizeCaptchaToken('turnstile_web_bypass'), isNull);
      expect(SupabaseAuthService.normalizeCaptchaToken('resend_request'), isNull);
      expect(SupabaseAuthService.normalizeCaptchaToken('cf_turnstile_auto_pass'), isNull);
      expect(SupabaseAuthService.normalizeCaptchaToken('a' * 5000), isNull);
      expect(
        SupabaseAuthService.normalizeCaptchaToken(' 0.cf_valid_token '),
        equals('0.cf_valid_token'),
      );
    });

    test('Web Screen 03 Turnstile lifecycle handles error codes, retry, and layout readiness', () {
      final html = File('assets/stitch/screen_03/index.html').readAsStringSync();
      expect(html, contains('turnstileLayoutAttempts'));
      expect(html, contains('turnstileTimeoutCount <= 1'));
      expect(html, contains('reloadTurnstileApiScript'));
      expect(html, contains('Please complete the security check above before continuing.'));
      expect(html, contains('describeTurnstileError'));
      expect(
        RegExp(r'function restoreEmailSubmitButton\(\) \{[^}]*submitBtn\.disabled = false;')
            .hasMatch(html),
        isTrue,
      );
    });
  });
}
