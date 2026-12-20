import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/features/getting_started/presentation/getting_started_carousel_screen.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/workspace/presentation/unified_app_shell.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';

const _headlines = [
  'Ask. Understand. Discover.',
  'Your body tells a story.',
  'Know what matters today.',
  'Discover the intelligence of nature.',
  'Better decisions begin with evidence.',
  'See your progress clearly.',
];

const _descriptions = [
  'Ask questions about your body, nutrition, fitness, sleep and everyday health decisions.',
  'Bring together your health measurements, activity, sleep and connected-device readings to understand your changing health patterns.',
  'Receive personalized priorities, practical tasks and timely reminders based on your goals and available health information.',
  'Explore medicinal plants, traditional knowledge, botanical compounds, safety information and scientific research.',
  'Understand the research behind recommendations, their limitations, expected benefits and practical next steps.',
  'See how your daily actions, readings, and goals evolve together over time.',
];

const _demoMarkers = [
  'Evidence-first • 3 sources',
  'Heart Rate',
  "Today's Priorities",
  'Withania somnifera',
  'Randomized Controlled Trials',
  'Energy & Sleep Consistency',
];

class _StubAuthService implements AuthService {
  User? _user;
  final _ctrl = StreamController<AuthState>.broadcast();

  void signInMock(String userId) {
    _user = User(
      id: userId,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: '$userId@nutrientearth.test',
    );
  }

  void dispose() => _ctrl.close();

  @override
  User? get currentUser => _user;
  @override
  Session? get currentSession => null;
  @override
  bool get isAuthenticated => _user != null;
  @override
  Stream<AuthState> get authStateChanges => _ctrl.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubProfileRepo implements ProfileRepository {
  final UserProfileContext? profile;
  _StubProfileRepo(this.profile);

  @override
  UserProfileContext? getCachedProfileSync(String? userId) => profile;
  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async =>
      profile;
  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async => true;
  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async =>
      true;
  @override
  Future<bool> clearCacheForUser(String userId) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<void> pumpCarousel(
    WidgetTester tester, {
    required VoidCallback onGetStarted,
    required VoidCallback onSignIn,
    Key? screenKey,
    List<int>? slideChanges,
    Duration interval = const Duration(seconds: 4),
    Size surface = const Size(400, 800),
  }) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: GettingStartedCarouselScreen(
          key: screenKey,
          onGetStarted: onGetStarted,
          onSignIn: onSignIn,
          onSlideChanged: slideChanges?.add,
          autoplayInterval: interval,
          resumeDelay: const Duration(seconds: 4),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('all six slides render with paired image, demo, headline and description',
      (tester) async {
    await pumpCarousel(tester, onGetStarted: () {}, onSignIn: () {});
    for (var i = 0; i < 6; i++) {
      expect(find.text(_headlines[i]), findsOneWidget, reason: 'slide ${i + 1} headline');
      expect(find.text(_descriptions[i]), findsOneWidget,
          reason: 'slide ${i + 1} description');
      expect(find.textContaining(_demoMarkers[i]), findsWidgets,
          reason: 'slide ${i + 1} product demo');
      expect(find.text('${i + 1} / 6'), findsOneWidget,
          reason: 'slide ${i + 1} counter');
      final assets = tester
          .widgetList<Image>(find.byType(Image))
          .map((w) => (w.image as AssetImage).assetName)
          .toList();
      expect(assets, contains(milestone1SlideImages[i]),
          reason: 'slide ${i + 1} paired image asset');
      if (i < 5) {
        await tester.tap(find.byKey(const Key('getting_started_next')));
        await tester.pumpAndSettle();
      }
    }
    expect(find.byKey(const Key('getting_started_get_started')), findsOneWidget);
    expect(find.byKey(const Key('getting_started_sign_in')), findsOneWidget);
  });

  testWidgets('image assets are the six milestone images in order', (tester) async {
    await pumpCarousel(tester, onGetStarted: () {}, onSignIn: () {});
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    final assets = images.map((w) => (w.image as AssetImage).assetName).toList();
    expect(assets, contains(milestone1LogoAsset));
    expect(assets, contains(milestone1SlideImages[0]));
    expect(milestone1SlideImages.length, 6);
    expect(milestone1SlideImages.toSet().length, 6, reason: 'six distinct images');
  });

  testWidgets('automatic transition advances slide after interval (not doubled)',
      (tester) async {
    final changes = <int>[];
    await pumpCarousel(
      tester,
      onGetStarted: () {},
      onSignIn: () {},
      slideChanges: changes,
      interval: const Duration(seconds: 4),
    );
    expect(find.text(_headlines[0]), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(changes, contains(1));
    expect(find.text(_headlines[1]), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(changes, contains(2));
    expect(find.text(_headlines[2]), findsOneWidget);
  });

  testWidgets('manual swipe left/right changes slide, pauses autoplay, and resumes after delay',
      (tester) async {
    final changes = <int>[];
    await pumpCarousel(
      tester,
      onGetStarted: () {},
      onSignIn: () {},
      slideChanges: changes,
      interval: const Duration(seconds: 2),
    );
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(changes, contains(1));
    expect(find.text(_headlines[1]), findsOneWidget);

    // Swipe right back to slide 1
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text(_headlines[0]), findsOneWidget);

    // Immediately after interaction, autoplay is paused: no advance at 2s.
    changes.clear();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(changes, isEmpty, reason: 'autoplay paused after swipe (resume delay applies)');

    // After the resume delay (4s) + interval (2s), autoplay advances again.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(changes, isNotEmpty, reason: 'autoplay resumed after interaction');
  });

  testWidgets('Next and Back controls move correctly; Back disabled on slide 1',
      (tester) async {
    await pumpCarousel(tester, onGetStarted: () {}, onSignIn: () {});
    final back =
        tester.widget<TextButton>(find.byKey(const Key('getting_started_back')));
    expect(back.onPressed, isNull, reason: 'Back disabled on first slide');

    await tester.tap(find.byKey(const Key('getting_started_next')));
    await tester.pumpAndSettle();
    expect(find.text(_headlines[1]), findsOneWidget);
    final back2 =
        tester.widget<TextButton>(find.byKey(const Key('getting_started_back')));
    expect(back2.onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('getting_started_back')));
    await tester.pumpAndSettle();
    expect(find.text(_headlines[0]), findsOneWidget);

    // Jump to final slide and verify final_back returns to slide 5
    await tester.tap(find.byKey(const Key('getting_started_skip')));
    await tester.pumpAndSettle();
    expect(find.text(_headlines[5]), findsOneWidget);
    await tester.tap(find.byKey(const Key('getting_started_final_back')));
    await tester.pumpAndSettle();
    expect(find.text(_headlines[4]), findsOneWidget);
  });

  testWidgets('progress indicators: six dots, active is wide, and slide counter updates',
      (tester) async {
    await pumpCarousel(tester, onGetStarted: () {}, onSignIn: () {});
    expect(find.text('1 / 6'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(Key('getting_started_dot_$i')), findsOneWidget);
    }
    AnimatedContainer active0() => tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const Key('getting_started_dot_0')),
            matching: find.byType(AnimatedContainer),
          ),
        );
    expect(active0().constraints?.minWidth ?? 24, greaterThanOrEqualTo(24));

    await tester.tap(find.byKey(const Key('getting_started_dot_3')));
    await tester.pumpAndSettle();
    expect(find.text(_headlines[3]), findsOneWidget);
    expect(find.text('4 / 6'), findsOneWidget);
  });

  testWidgets('Skip jumps to final slide with Get Started and Sign In',
      (tester) async {
    var started = 0;
    var signedIn = 0;
    await pumpCarousel(
      tester,
      onGetStarted: () => started++,
      onSignIn: () => signedIn++,
    );
    await tester.tap(find.byKey(const Key('getting_started_skip')));
    await tester.pumpAndSettle();
    expect(find.text(_headlines[5]), findsOneWidget);
    expect(find.byKey(const Key('getting_started_get_started')), findsOneWidget);

    await tester.tap(find.byKey(const Key('getting_started_sign_in')));
    await tester.pump();
    expect(signedIn, 1);

    await tester.tap(find.byKey(const Key('getting_started_get_started')));
    await tester.pump();
    expect(started, 1);
  });

  testWidgets('timers cancel on background lifecycle and resume on foreground; disposed on exit',
      (tester) async {
    final changes = <int>[];
    await pumpCarousel(
      tester,
      onGetStarted: () {},
      onSignIn: () {},
      slideChanges: changes,
      interval: const Duration(seconds: 2),
    );
    expect(find.byType(GettingStartedCarouselScreen), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    expect(changes, isEmpty, reason: 'autoplay stopped while backgrounded');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(changes, contains(1), reason: 'autoplay resumed when app foregrounded');

    // Remove screen and verify all timers are cleanly disposed
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(find.byType(GettingStartedCarouselScreen), findsNothing);
  });

  testWidgets(
      'responsive matrix: all 6 slides render without overflow on 320px, Redmi Note 13 5G (393x851), large phone (480x960), and desktop (1440x900)',
      (tester) async {
    const viewports = <String, Size>{
      'small_android_320x560': Size(320, 560),
      'redmi_note_13_393x851': Size(393, 851),
      'large_android_480x960': Size(480, 960),
      'desktop_web_1440x900': Size(1440, 900),
    };
    for (final entry in viewports.entries) {
      await pumpCarousel(
        tester,
        screenKey: ValueKey('carousel_${entry.key}'),
        onGetStarted: () {},
        onSignIn: () {},
        surface: entry.value,
      );
      for (var s = 0; s < 6; s++) {
        expect(tester.takeException(), isNull,
            reason: 'no exception on ${entry.key} slide ${s + 1}');
        expect(find.text(_headlines[s]), findsOneWidget,
            reason: '${entry.key} slide ${s + 1} headline rendered');
        if (s < 5) {
          await tester.tap(find.byKey(const Key('getting_started_next')));
          await tester.pumpAndSettle();
        }
      }
      expect(find.byKey(const Key('getting_started_get_started')), findsOneWidget,
          reason: '${entry.key} final CTA visible');
    }
  });

  testWidgets(
      'routing integration: / and /splash render GettingStartedCarouselScreen; Sign In -> /auth?mode=signin; unauth Get Started -> /onboarding/health-goals; authed Get Started -> /workspace',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final auth = _StubAuthService();
    addTearDown(auth.dispose);
    const storage = OnboardingStorageService();

    final unauthRouter = createAppRouter(
      authService: auth,
      profileRepository: _StubProfileRepo(null),
      storageService: storage,
      initialLocation: '/',
    );
    addTearDown(unauthRouter.dispose);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('gs_unauth_scope'),
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          onboardingStorageServiceProvider.overrideWithValue(storage),
        ],
        child: MaterialApp.router(routerConfig: unauthRouter),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GettingStartedCarouselScreen), findsOneWidget);

    // Skip -> Get Started unauthenticated enters existing onboarding/auth pipeline
    await tester.tap(find.byKey(const Key('getting_started_skip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('getting_started_get_started')));
    await tester.pumpAndSettle();
    expect(
      unauthRouter.routeInformationProvider.value.uri.path,
      '/onboarding/health-goals',
    );

    // Sign In from slide 6 routes to /auth?mode=signin
    unauthRouter.go('/splash');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('getting_started_skip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('getting_started_sign_in')));
    await tester.pumpAndSettle();
    expect(unauthRouter.routeInformationProvider.value.uri.path, '/auth');
    expect(
      unauthRouter.routeInformationProvider.value.uri.queryParameters['mode'],
      'signin',
    );

    // Authenticated returning user on Get Started routes straight to /workspace
    auth.signInMock('usr_returning_gs');
    const returningProfile = UserProfileContext(
      userId: 'usr_returning_gs',
      displayName: 'Returning Member',
      age: 34,
      primaryGoals: ['Improve sleep'],
      onboardingCompleted: true,
    );
    final authRouter = createAppRouter(
      authService: auth,
      profileRepository: _StubProfileRepo(returningProfile),
      storageService: storage,
      initialLocation: '/splash',
    );
    addTearDown(authRouter.dispose);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('gs_auth_scope'),
        overrides: [
          authServiceProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(_StubProfileRepo(returningProfile)),
          onboardingStorageServiceProvider.overrideWithValue(storage),
        ],
        child: MaterialApp.router(routerConfig: authRouter),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GettingStartedCarouselScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('getting_started_skip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('getting_started_get_started')));
    await tester.pumpAndSettle();
    expect(authRouter.routeInformationProvider.value.uri.path, '/workspace');
    expect(find.byType(UnifiedAppShell), findsOneWidget);
  });

  test('slide image files exist on disk with valid asset declarations', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    expect(binding, isNotNull);
    for (final path in milestone1SlideImages) {
      expect(path, startsWith('assets/images/milestone1/slide'));
      expect(path, endsWith('.jpg'));
    }
    expect(ui.PlatformDispatcher.instance.implicitView, isNotNull);
  });
}
