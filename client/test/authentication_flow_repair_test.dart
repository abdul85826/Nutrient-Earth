// ==============================================================================
// Authentication Flow Repair — regression suite
// Covers: loading always resets (failure/cancel/timeout), duplicate-tap
// guard, OAuth cancellation, callback failure UI, expired-session routing.
// Provider-success routing and profile preservation/idempotency are covered
// by auth_destination_resolver_test / onboarding + isolation suites (rerun
// alongside this file). No live network: Supabase is initialized against a
// MockClient and GoogleSignIn is faked at the plugin seam.
// ==============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nutrient_earth_client/core/design_system/components/stitch_native_auth_welcome.dart';
import 'package:nutrient_earth_client/core/design_system/components/stitch_screen_host.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/features/auth/presentation/auth_callback_screen.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _HangingGoogleSignIn extends GoogleSignIn {
  _HangingGoogleSignIn() : super(scopes: const []);

  @override
  Future<GoogleSignInAccount?> signIn() =>
      Completer<GoogleSignInAccount?>().future;

  @override
  Future<GoogleSignInAccount?> signOut() async => null;
}

class _CancellingGoogleSignIn extends GoogleSignIn {
  _CancellingGoogleSignIn() : super(scopes: const []);

  @override
  Future<GoogleSignInAccount?> signIn() async => null;

  @override
  Future<GoogleSignInAccount?> signOut() async => null;
}

class _ExpiredSessionAuthService implements AuthService {
  _ExpiredSessionAuthService() {
    _user = User(
      id: 'expired-user-id',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'expired@example.com',
    );
    String b64(Map<String, dynamic> m) =>
        base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
    _session = Session(
      accessToken:
          '${b64({'alg': 'none', 'typ': 'JWT'})}.${b64({'exp': 1, 'sub': 'expired-user-id'})}.test',
      tokenType: 'bearer',
      expiresIn: 1,
      refreshToken: 'expired-refresh',
      user: _user!,
    );
  }

  User? _user;
  Session? _session;

  @override
  User? get currentUser => _user;

  @override
  Session? get currentSession => _session;

  @override
  bool get isAuthenticated =>
      _user != null && _session != null && !_session!.isExpired;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  Future<AuthResponse> signUp({required String email, required String password, Map<String, dynamic>? data, String? captchaToken}) =>
      throw UnimplementedError();

  @override
  Future<AuthResponse> signIn({required String email, required String password, String? captchaToken}) =>
      throw UnimplementedError();

  @override
  Future<void> signInWithOtp({required String email, String? redirectTo, String? captchaToken}) async {}

  @override
  Future<AuthResponse> verifyOtp({required String email, required String token, OtpType type = OtpType.email, String? captchaToken}) =>
      throw UnimplementedError();

  @override
  Future<void> resendOtp({required String email, OtpType type = OtpType.email, String? captchaToken}) async {}

  @override
  Future<bool> signInWithGoogle({String? redirectTo}) async => false;

  @override
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) =>
      throw UnimplementedError();

  @override
  Future<void> signOut() async {}

  @override
  Future<void> resetPasswordForEmail({required String email, String? redirectTo, String? captchaToken}) async {}

  @override
  Future<UserResponse> updatePassword({required String newPassword}) =>
      throw UnimplementedError();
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

void main() {
  group('Auth screen widget lifecycle (host-message driven)', () {
    late StreamController<Map<String, dynamic>> hostMessages;
    late List<Map<String, dynamic>> sent;

    setUp(() {
      hostMessages = StreamController<Map<String, dynamic>>();
      sent = [];
    });

    tearDown(() async {
      await hostMessages.close();
    });

    Future<void> pumpAuth(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: StitchNativeAuthScreen(
            initialUrl: 'https://www.nutrientearth.win/auth?mode=signin',
            onMessage: sent.add,
            hostMessages: hostMessages.stream,
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> fillValidForm(WidgetTester tester) async {
      await tester.enterText(find.byKey(const Key('auth_email_field')), 'user@example.com');
      await tester.enterText(find.byKey(const Key('auth_password_field')), 'password123');
      await tester.ensureVisible(find.byKey(const Key('auth_age_checkbox')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('auth_age_checkbox')));
      await tester.pump();
    }

    testWidgets('email submit: busy blocks duplicate taps, failure message resets loading', (tester) async {
      await pumpAuth(tester);
      await fillValidForm(tester);

      await tester.ensureVisible(find.byKey(const Key('auth_submit_btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('auth_submit_btn')));
      await tester.pump();

      expect(sent.length, equals(1));
      expect(sent.single['type'], equals('EMAIL_PASSWORD_SIGN_IN'));
      final busyButton = tester.widget<FilledButton>(find.byKey(const Key('auth_submit_btn')));
      expect(busyButton.onPressed, isNull, reason: 'submit must be disabled while authenticating');

      // Duplicate tap while busy must not emit a second auth request.
      await tester.tap(find.byKey(const Key('auth_submit_btn')), warnIfMissed: false);
      await tester.pump();
      expect(sent.length, equals(1));

      hostMessages.add({
        'type': 'PASSWORD_AUTH_FAILED',
        'error': 'Incorrect email or password. Please check your credentials and try again.',
      });
      await tester.pump();

      final recovered = tester.widget<FilledButton>(find.byKey(const Key('auth_submit_btn')));
      expect(recovered.onPressed, isNotNull, reason: 'loading must reset after failure');
      expect(find.byKey(const Key('auth_error_banner')), findsOneWidget);
      expect(find.textContaining('Incorrect email or password'), findsWidgets);
    });

    testWidgets('google tap: busy set, failure resets, launched-browser resets without error', (tester) async {
      await pumpAuth(tester);
      await tester.tap(find.byKey(const Key('auth_age_checkbox')));
      await tester.pump();

      await tester.tap(find.byKey(const Key('auth_google_btn')));
      await tester.pump();
      expect(sent.any((m) => m['type'] == 'GOOGLE_SIGN_IN'), isTrue);

      // Host reports failure: widget must surface it (host overlay owns the
      // in-flight loading state for Google; the widget shows the outcome).
      hostMessages.add({'type': 'GOOGLE_AUTH_FAILED', 'error': 'Google sign-in was cancelled.'});
      await tester.pump();
      expect(find.textContaining('cancelled'), findsWidgets);

      // Second attempt: browser-launched branch shows info guidance, no error.
      await tester.tap(find.byKey(const Key('auth_google_btn')));
      await tester.pump();
      hostMessages.add({'type': 'GOOGLE_AUTH_LAUNCHED'});
      await tester.pump();
      expect(find.textContaining('Complete sign-in in your browser'), findsWidgets);
    });

    testWidgets('google tap engages busy immediately and blocks duplicates (exact P0 regression)', (tester) async {
      await pumpAuth(tester);
      await tester.tap(find.byKey(const Key('auth_age_checkbox')));
      await tester.pump();

      await tester.tap(find.byKey(const Key('auth_google_btn')));
      await tester.pump();
      expect(sent.where((m) => m['type'] == 'GOOGLE_SIGN_IN').length, 1);

      final busyButton = tester.widget<OutlinedButton>(find.byKey(const Key('auth_google_btn')));
      expect(busyButton.onPressed, isNull,
          reason: 'Google button must engage busy state immediately (parity with email flows)');

      await tester.tap(find.byKey(const Key('auth_google_btn')), warnIfMissed: false);
      await tester.pump();
      expect(sent.where((m) => m['type'] == 'GOOGLE_SIGN_IN').length, 1,
          reason: 'duplicate taps while authenticating must be suppressed');
    });
  });

  group('Session-settlement reconciliation after native Google returns', () {
    test('watchdog bound exceeds the interactive chooser budget (never fires mid-flow)', () {
      // SupabaseAuthService defaults: 45s chooser + 30s token exchange.
      // The host watchdog (90s) must sit strictly above the chooser budget.
      expect(StitchScreenHostWidget.authWatchdogDurationForTest,
          greaterThan(const Duration(seconds: 45)));
    });
  });

  group('OAuth callback screen failure state', () {
    testWidgets('provider error shows recoverable error with return action (never spinner-forever)', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: AuthCallbackScreen(
              error: 'access_denied',
              errorDescription: 'The user cancelled the flow',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('cancelled'), findsWidgets);
      expect(find.text('Return to Sign In'), findsOneWidget);
    });
  });

  group('SupabaseAuthService native Google timeouts/cancellation', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
        httpClient: MockClient((_) async => http.Response('{}', 404)),
      );
    });

    test('hanging native sign-in times out as recoverable AuthException instead of hanging', () async {
      final service = SupabaseAuthService(
        googleSignIn: _HangingGoogleSignIn(),
        googleSignInTimeout: const Duration(milliseconds: 60),
      );
      await expectLater(
        service.signInWithGoogle(),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('timed out'),
        )),
      );
    });

    test('native cancellation returns false (no throw, no phantom session)', () async {
      final service = SupabaseAuthService(
        googleSignIn: _CancellingGoogleSignIn(),
        googleSignInTimeout: const Duration(seconds: 5),
      );
      expect(await service.signInWithGoogle(), isFalse);
      expect(service.currentUser, isNull);
    });
  });

  group('Expired session routing', () {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const SizedBox()),
      ],
    );

    test('expired session on protected route redirects to welcome', () {
      final result = appRouterRedirect(
        _MockContext(),
        _stateFor(router, '/today'),
        authService: _ExpiredSessionAuthService(),
        storageService: const _MockStorage(),
      );
      expect(result, equals('/onboarding/health-goals'));
    });

    test('expired session may still reach sign-in explicitly', () {
      final result = appRouterRedirect(
        _MockContext(),
        _stateFor(router, '/auth?mode=signin'),
        authService: _ExpiredSessionAuthService(),
        storageService: const _MockStorage(),
      );
      expect(result, isNull);
    });
  });
}
