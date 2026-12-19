// ==============================================================================
// Nutrient Earth — Auth & Turnstile Security Tests
// Verifies Turnstile challenge dialog lifecycle, mock-token rejection, and
// protected GoRouter route guards across unauthenticated vs authenticated state.
// ==============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/design_system/components/stitch_native_auth_welcome.dart';
import 'package:nutrient_earth_client/core/design_system/components/stitch_screen_host.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/features/auth/presentation/widgets/turnstile_challenge_dialog.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';

class _StubAuthService implements AuthService {
  String? lastOtpEmail;
  String? lastOtpCaptcha;
  String? lastResendEmail;
  int otpCalls = 0;
  int resendCalls = 0;
  int verifyCalls = 0;
  bool throwOnResend = false;
  Completer<AuthResponse>? verifyCompleter;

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
  }) async {
    resendCalls++;
    lastResendEmail = email;
    if (throwOnResend) {
      throw const AuthException('Rate limit exceeded');
    }
  }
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
  }) async {
    otpCalls++;
    lastOtpEmail = email;
    lastOtpCaptcha = captchaToken;
  }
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
  }) async {
    verifyCalls++;
    final completer = verifyCompleter;
    if (completer != null) {
      return completer.future;
    }
    throw const AuthException('Invalid OTP');
  }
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
        equals('/onboarding/health-goals'),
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
      expect(html, contains('mountTurnstileForOtpResend'));
      expect(html, contains('restoreResendButton'));
      expect(html, contains('__neConsumeTurnstileToken'));
      expect(html, contains('Complete the security check above, then tap Resend verification code.'));
      expect(html, contains("indexOf('Complete the security check')"));
    });

    test('TurnstileChallengeDialog script loads after bridge callbacks and maps errors cleanly', () {
      final dialogSrc = File('lib/features/auth/presentation/widgets/turnstile_challenge_dialog.dart').readAsStringSync();
      final readyIdx = dialogSrc.indexOf('window.neTurnstileReady = function');
      final failedIdx = dialogSrc.indexOf('window.neTurnstileFailed = function');
      final apiIdx = dialogSrc.indexOf('challenges.cloudflare.com/turnstile/v0/api.js');
      expect(readyIdx, greaterThan(0));
      expect(failedIdx, greaterThan(0));
      expect(apiIdx, greaterThan(readyIdx));
      expect(apiIdx, greaterThan(failedIdx));

      expect(
        TurnstileChallengeDialog.describeTurnstileError('script_load_failed'),
        contains('Could not load Cloudflare verification script'),
      );
      expect(
        TurnstileChallengeDialog.describeTurnstileError('110200'),
        contains('could not authorize domain'),
      );
      expect(
        TurnstileChallengeDialog.describeTurnstileError('110100'),
        contains('configuration error'),
      );
      expect(
        TurnstileChallengeDialog.describeTurnstileError('600010'),
        contains('WebView session'),
      );
    });

    testWidgets('StitchNativeAuthScreen enforces explicit 18+ opt-in before auth dispatch',
        (tester) async {
      final emitted = <Map<String, dynamic>>[];
      final hostCtrl = StreamController<Map<String, dynamic>>.broadcast();
      addTearDown(hostCtrl.close);

      await tester.pumpWidget(
        MaterialApp(
          home: StitchNativeAuthScreen(
            initialUrl: '/stitch/screen_03/index.html?mode=signup',
            onMessage: emitted.add,
            hostMessages: hostCtrl.stream,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ageTile = tester.widget<CheckboxListTile>(
        find.byKey(const Key('auth_age_checkbox')),
      );
      expect(ageTile.value, isFalse);

      await tester.tap(find.byKey(const Key('auth_google_btn')));
      await tester.pumpAndSettle();
      expect(emitted, isEmpty);
      expect(
        find.text('Please confirm you are 18 or older to continue.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('auth_age_checkbox')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('auth_google_btn')));
      // Busy state engages an indeterminate progress indicator; pump a
      // bounded number of frames instead of pumpAndSettle (never settles
      // while busy by design — host reply clears it in production).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(emitted.length, equals(1));
      expect(emitted.single['type'], equals('GOOGLE_SIGN_IN'));
    });

    testWidgets('StitchNativeAuthScreen handles OTP resend failure recovery and busy-mode switching',
        (tester) async {
      tester.view.physicalSize = const Size(390, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final emitted = <Map<String, dynamic>>[];
      final hostCtrl = StreamController<Map<String, dynamic>>.broadcast();
      addTearDown(hostCtrl.close);

      await tester.pumpWidget(
        MaterialApp(
          home: StitchNativeAuthScreen(
            initialUrl: '/stitch/screen_03/index.html?mode=signin',
            onMessage: emitted.add,
            hostMessages: hostCtrl.stream,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('auth_age_checkbox')));
      await tester.tap(find.byKey(const Key('auth_age_checkbox')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('auth_toggle_otp_btn')));
      await tester.tap(find.byKey(const Key('auth_toggle_otp_btn')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('auth_email_field')));
      await tester.enterText(
        find.byKey(const Key('auth_email_field')),
        "o'connor@example.com",
      );
      await tester.ensureVisible(find.byKey(const Key('auth_submit_btn')));
      await tester.tap(find.byKey(const Key('auth_submit_btn')));
      await tester.pump();
      expect(emitted.last['type'], equals('EMAIL_SIGN_IN'));
      expect(emitted.last['email'], equals("o'connor@example.com"));

      // While busy waiting for host response, mode switch is ignored cleanly
      await tester.ensureVisible(find.byKey(const Key('auth_mode_signup_tab')));
      await tester.tap(find.byKey(const Key('auth_mode_signup_tab')));
      await tester.pump();
      expect(find.text('Welcome back'), findsOneWidget);

      hostCtrl.add({
        'type': 'EMAIL_SENT_SUCCESS',
        'email': "o'connor@example.com",
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('auth_otp_field')), findsOneWidget);

      // Resend -> failure recovers busy state & displays error
      await tester.ensureVisible(find.text('Resend code'));
      await tester.tap(find.text('Resend code'));
      await tester.pump();
      expect(emitted.last['type'], equals('RESEND_OTP'));

      hostCtrl.add({
        'type': 'RESEND_FAILED',
        'error': 'Security verification cancelled.',
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('auth_error_banner')), findsOneWidget);
      expect(find.text('Security verification cancelled.'), findsOneWidget);

      // Resend again -> success clears error banner & restores non-busy state
      await tester.ensureVisible(find.text('Resend code'));
      await tester.tap(find.text('Resend code'));
      await tester.pump();
      hostCtrl.add({'type': 'RESEND_SUCCESS'});
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('auth_error_banner')), findsNothing);
      expect(find.text('A fresh verification code was sent to your inbox.'), findsOneWidget);

      // Mode switch while idle clears OTP state cleanly
      await tester.ensureVisible(find.byKey(const Key('auth_mode_signup_tab')));
      await tester.tap(find.byKey(const Key('auth_mode_signup_tab')));
      await tester.pumpAndSettle();
      expect(find.text('Save your health profile'), findsOneWidget);
      expect(find.byKey(const Key('auth_otp_field')), findsNothing);
    });

    testWidgets('StitchScreenHostWidget recovers loading state when Turnstile cancels and accepts apostrophe emails',
        (tester) async {
      dotenv.testLoad(
        fileInput: 'TURNSTILE_SITE_KEY=0x4AAAAAAF7pSMBIkjdSvcBE\n',
      );
      final stubAuth = _StubAuthService();
      final hostKey = GlobalKey();
      int challengePrompts = 0;

      TurnstileChallengeDialog.challengeOverrideForTesting = (
        context, {
        required String siteKey,
        String? actionLabel,
      }) async {
        challengePrompts++;
        // Cancel first prompt, succeed subsequent prompts
        return challengePrompts == 1 ? null : '0.valid_turnstile_token';
      };

      final container = ProviderContainer(
        overrides: [
          authServiceProvider.overrideWithValue(stubAuth),
          profileRepositoryProvider.overrideWithValue(_StubProfileRepo()),
          taskRepositoryProvider.overrideWithValue(InMemoryTaskRepository()),
          onboardingStorageServiceProvider.overrideWithValue(_StubStorage()),
        ],
      );
      addTearDown(container.dispose);

      final router = GoRouter(
        initialLocation: '/auth?mode=signin',
        routes: [
          GoRoute(
            path: '/auth',
            builder: (_, __) => StitchScreenHostWidget(
              key: hostKey,
              screenIndex: 3,
              authMode: 'signin',
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final dynamic hostState = hostKey.currentState!;

      // 1) Cancelled Turnstile must NOT leak loading state or invoke signInWithOtp
      await hostState.handleStitchMessageForTesting({
        'type': 'EMAIL_SIGN_IN',
        'email': "o'connor@example.com",
      });
      await tester.pump();
      expect(stubAuth.otpCalls, equals(0));

      // 2) Subsequent EMAIL_SIGN_IN proceeds cleanly with apostrophe email and verified token
      await hostState.handleStitchMessageForTesting({
        'type': 'EMAIL_SIGN_IN',
        'email': "o'connor@example.com",
      });
      await tester.pump();
      expect(stubAuth.otpCalls, equals(1));
      expect(stubAuth.lastOtpEmail, equals("o'connor@example.com"));
      expect(stubAuth.lastOtpCaptcha, equals('0.valid_turnstile_token'));

      // 3) RESEND_OTP executes and updates resend count
      await hostState.handleStitchMessageForTesting({
        'type': 'RESEND_OTP',
        'email': "o'connor@example.com",
      });
      await tester.pump();
      expect(stubAuth.resendCalls, equals(1));
      expect(stubAuth.lastResendEmail, equals("o'connor@example.com"));

      // 4) In-flight VERIFY_OTP blocks concurrent duplicate VERIFY_OTP / RESEND_OTP
      stubAuth.verifyCompleter = Completer<AuthResponse>();
      final firstVerify = hostState.handleStitchMessageForTesting({
        'type': 'VERIFY_OTP',
        'email': "o'connor@example.com",
        'token': '123456',
      });
      await tester.pump();
      await hostState.handleStitchMessageForTesting({
        'type': 'VERIFY_OTP',
        'email': "o'connor@example.com",
        'token': '123456',
      });
      await hostState.handleStitchMessageForTesting({
        'type': 'RESEND_OTP',
        'email': "o'connor@example.com",
      });
      expect(stubAuth.verifyCalls, equals(1));
      expect(stubAuth.resendCalls, equals(1));

      stubAuth.verifyCompleter!.completeError(const AuthException('Invalid token'));
      await firstVerify;
      await tester.pump();

      // 5) screen_03 Turnstile script generation & shared OTP state guards present in both copies
      final assetHtml = File('assets/stitch/screen_03/index.html').readAsStringSync();
      final webHtml = File('web/stitch/screen_03/index.html').readAsStringSync();
      expect(assetHtml, equals(webHtml));
      expect(assetHtml, contains('turnstileScriptGeneration'));
      expect(assetHtml, contains('__neAuthOtpState'));
      expect(assetHtml, isNot(contains('isVerifyingOtp')));
      expect(assetHtml, isNot(contains('isResendingOtp')));

      // 6) screen_02 mobile badge wrap & screen_17 basics label parity
      final screen02Asset = File('assets/stitch/screen_02/index.html').readAsStringSync();
      final screen02Web = File('web/stitch/screen_02/index.html').readAsStringSync();
      expect(screen02Asset, equals(screen02Web));
      expect(screen02Asset, contains('whitespace-normal sm:whitespace-nowrap'));

      final screen17Asset = File('assets/stitch/screen_17/index.html').readAsStringSync();
      final screen17Web = File('web/stitch/screen_17/index.html').readAsStringSync();
      expect(screen17Asset, equals(screen17Web));
      expect(screen17Asset, contains("'basics': 'I know the basics'"));
    });
  });
}
